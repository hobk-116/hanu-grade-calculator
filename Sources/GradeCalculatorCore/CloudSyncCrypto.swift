import CommonCrypto
import CryptoKit
import Foundation

public struct DerivedMasterSecrets: Sendable, Equatable {
    public let authVerifier: Data
    public let kek: Data

    public init(authVerifier: Data, kek: Data) {
        self.authVerifier = authVerifier
        self.kek = kek
    }
}

public struct QuickLinkPayload: Sendable, Equatable {
    public let serverURL: URL
    public let linkToken: String
    public let transportKey: Data

    public init(serverURL: URL, linkToken: String, transportKey: Data) {
        self.serverURL = serverURL
        self.linkToken = linkToken
        self.transportKey = transportKey
    }
}

public enum CloudSyncCryptoError: LocalizedError, Sendable {
    case invalidPassword
    case invalidSalt
    case keyDerivationFailed(Int32)
    case randomGenerationFailed(OSStatus)
    case invalidCiphertextFormat
    case revisionMismatch(expected: Int, actual: Int)
    case invalidQuickLinkURI

    public var errorDescription: String? {
        switch self {
        case .invalidPassword:
            return AppLocalization.pick("Mật khẩu không hợp lệ.", "Invalid password.")
        case .invalidSalt:
            return AppLocalization.pick("Thông số mã hóa từ máy chủ không hợp lệ.", "Invalid encryption parameters from server.")
        case .keyDerivationFailed(let status):
            return AppLocalization.pick("Không thể tạo khóa mã hóa (mã \(status)).", "Could not derive encryption key (code \(status)).")
        case .randomGenerationFailed(let status):
            return AppLocalization.pick("Không thể sinh khóa ngẫu nhiên an toàn (mã \(status)).", "Could not generate secure random bytes (code \(status)).")
        case .invalidCiphertextFormat:
            return AppLocalization.pick("Dữ liệu đồng bộ bị hỏng hoặc không đúng khóa giải mã.", "Sync payload is corrupted or uses a different encryption key.")
        case .revisionMismatch(let expected, let actual):
            return AppLocalization.pick(
                "Phiên bản dữ liệu không khớp (kỳ vọng \(expected), thực tế \(actual)).",
                "Data revision mismatch (expected \(expected), got \(actual))."
            )
        case .invalidQuickLinkURI:
            return AppLocalization.pick("Mã liên kết nhanh không hợp lệ.", "Invalid quick-link code.")
        }
    }
}

public enum CloudSyncCrypto {
    public static let vaultEncryptionOverheadBytes = 41
    public static let defaultPBKDF2Iterations = 600_000
    public static let minPBKDF2Iterations = 100_000
    public static let maxPBKDF2Iterations = 2_000_000
    private static let magicBytes: [UInt8] = [0x48, 0x47, 0x43, 0x31] // "HGC1"
    private static let formatVersion: UInt8 = 1

    public static func normalizeEmail(_ email: String) -> String {
        email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    public static func randomBytes(count: Int) throws -> Data {
        var bytes = [UInt8](repeating: 0, count: count)
        let status = SecRandomCopyBytes(kSecRandomDefault, count, &bytes)
        guard status == errSecSuccess else {
            throw CloudSyncCryptoError.randomGenerationFailed(status)
        }
        return Data(bytes)
    }

    /// Chạy PBKDF2-HMAC-SHA256 (600.000 vòng) ngoài MainActor để không làm khựng giao diện.
    public static func deriveMasterSecrets(
        password: String,
        salt: Data,
        iterations: Int = defaultPBKDF2Iterations
    ) async throws -> DerivedMasterSecrets {
        guard !password.isEmpty else {
            throw CloudSyncCryptoError.invalidPassword
        }
        guard !salt.isEmpty, (minPBKDF2Iterations...maxPBKDF2Iterations).contains(iterations) else {
            throw CloudSyncCryptoError.invalidSalt
        }

        return try await Task.detached(priority: .userInitiated) {
            try deriveMasterSecretsSync(password: password, salt: salt, iterations: iterations)
        }.value
    }

    public static func deriveMasterSecretsSync(
        password: String,
        salt: Data,
        iterations: Int
    ) throws -> DerivedMasterSecrets {
        guard let passwordData = password.data(using: .utf8), !passwordData.isEmpty else {
            throw CloudSyncCryptoError.invalidPassword
        }
        var masterBytes = [UInt8](repeating: 0, count: 32)
        let status: Int32 = passwordData.withUnsafeBytes { passRaw in
            salt.withUnsafeBytes { saltRaw in
                let passPtr = passRaw.bindMemory(to: Int8.self).baseAddress
                let saltPtr = saltRaw.bindMemory(to: UInt8.self).baseAddress
                return CCKeyDerivationPBKDF(
                    CCPBKDFAlgorithm(kCCPBKDF2),
                    passPtr,
                    passwordData.count,
                    saltPtr,
                    salt.count,
                    CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256),
                    UInt32(iterations),
                    &masterBytes,
                    masterBytes.count
                )
            }
        }
        guard status == kCCSuccess else {
            throw CloudSyncCryptoError.keyDerivationFailed(status)
        }

        let masterKey = SymmetricKey(data: masterBytes)
        let authKey = HKDF<SHA256>.deriveKey(
            inputKeyMaterial: masterKey,
            info: Data("hgc-auth-verifier-v1".utf8),
            outputByteCount: 32
        )
        let kek = HKDF<SHA256>.deriveKey(
            inputKeyMaterial: masterKey,
            info: Data("hgc-kek-v1".utf8),
            outputByteCount: 32
        )

        let authData = authKey.withUnsafeBytes { Data($0) }
        let kekData = kek.withUnsafeBytes { Data($0) }
        return DerivedMasterSecrets(authVerifier: authData, kek: kekData)
    }

    public static func wrapDEK(_ dek: Data, with kek: Data, emailNormalized: String) throws -> String {
        guard dek.count == 32, kek.count == 32 else {
            throw CloudSyncCryptoError.invalidCiphertextFormat
        }
        let aad = Data("hgc-dek-wrap-v1:\(normalizeEmail(emailNormalized))".utf8)
        let sealed = try AES.GCM.seal(dek, using: SymmetricKey(data: kek), authenticating: aad)
        guard let combined = sealed.combined else {
            throw CloudSyncCryptoError.invalidCiphertextFormat
        }
        return combined.base64EncodedString()
    }

    public static func unwrapDEK(_ wrappedBase64: String, with kek: Data, emailNormalized: String) throws -> Data {
        guard kek.count == 32, let combined = Data(base64Encoded: wrappedBase64) else {
            throw CloudSyncCryptoError.invalidCiphertextFormat
        }
        let box = try AES.GCM.SealedBox(combined: combined)
        let aad = Data("hgc-dek-wrap-v1:\(normalizeEmail(emailNormalized))".utf8)
        let dek = try AES.GCM.open(box, using: SymmetricKey(data: kek), authenticating: aad)
        guard dek.count == 32 else {
            throw CloudSyncCryptoError.invalidCiphertextFormat
        }
        return dek
    }

    /// Định dạng nhị phân: "HGC1" (4B) + version (1B) + revision UInt64 BE (8B) + AES-GCM combined (12B nonce + ciphertext + 16B tag).
    public static func encryptVault(
        _ plaintext: Data,
        dek: Data,
        userID: String,
        revision: Int
    ) throws -> Data {
        guard dek.count == 32, revision >= 1 else {
            throw CloudSyncCryptoError.invalidCiphertextFormat
        }
        let aad = vaultAAD(userID: userID, revision: revision)
        let sealed = try AES.GCM.seal(plaintext, using: SymmetricKey(data: dek), authenticating: aad)
        guard let combined = sealed.combined else {
            throw CloudSyncCryptoError.invalidCiphertextFormat
        }

        var result = Data(capacity: 13 + combined.count)
        result.append(contentsOf: magicBytes)
        result.append(formatVersion)
        var revBE = UInt64(revision).bigEndian
        withUnsafeBytes(of: &revBE) { result.append(contentsOf: $0) }
        result.append(combined)
        return result
    }

    public static func decryptVault(
        _ payload: Data,
        dek: Data,
        userID: String,
        expectedRevision: Int
    ) throws -> Data {
        // Header 13 byte + tối thiểu 28 byte AES-GCM (12B nonce + 16B tag).
        guard dek.count == 32, payload.count >= 41 else {
            throw CloudSyncCryptoError.invalidCiphertextFormat
        }
        guard payload.prefix(4).elementsEqual(magicBytes), payload[4] == formatVersion else {
            throw CloudSyncCryptoError.invalidCiphertextFormat
        }
        let revSlice = payload[5..<13]
        let revValue = revSlice.reduce(UInt64(0)) { ($0 << 8) | UInt64($1) }
        guard let actualRevision = Int(exactly: revValue) else {
            throw CloudSyncCryptoError.invalidCiphertextFormat
        }
        guard actualRevision == expectedRevision else {
            throw CloudSyncCryptoError.revisionMismatch(expected: expectedRevision, actual: actualRevision)
        }

        let boxData = payload.subdata(in: 13..<payload.count)
        let box = try AES.GCM.SealedBox(combined: boxData)
        let aad = vaultAAD(userID: userID, revision: expectedRevision)
        return try AES.GCM.open(box, using: SymmetricKey(data: dek), authenticating: aad)
    }

    private static func vaultAAD(userID: String, revision: Int) -> Data {
        Data("hgc-vault-v1:\(userID):\(revision)".utf8)
    }

    public static func encryptQuickLinkDEK(_ dek: Data, transportKey: Data) throws -> String {
        guard dek.count == 32, transportKey.count == 32 else {
            throw CloudSyncCryptoError.invalidCiphertextFormat
        }
        let aad = Data("hgc-qr-link-v1".utf8)
        let sealed = try AES.GCM.seal(dek, using: SymmetricKey(data: transportKey), authenticating: aad)
        guard let combined = sealed.combined else {
            throw CloudSyncCryptoError.invalidCiphertextFormat
        }
        return combined.base64EncodedString()
    }

    public static func decryptQuickLinkDEK(_ encryptedBase64: String, transportKey: Data) throws -> Data {
        guard transportKey.count == 32, let combined = Data(base64Encoded: encryptedBase64) else {
            throw CloudSyncCryptoError.invalidCiphertextFormat
        }
        let box = try AES.GCM.SealedBox(combined: combined)
        let aad = Data("hgc-qr-link-v1".utf8)
        let dek = try AES.GCM.open(box, using: SymmetricKey(data: transportKey), authenticating: aad)
        guard dek.count == 32 else {
            throw CloudSyncCryptoError.invalidCiphertextFormat
        }
        return dek
    }

    public static func makeQuickLinkURI(serverURL: URL, linkToken: String, transportKey: Data) -> String {
        let serverB64 = base64URLEncode(Data(serverURL.absoluteString.utf8))
        let keyB64 = base64URLEncode(transportKey)
        var components = URLComponents()
        components.scheme = "hanugrade"
        components.host = "link"
        components.queryItems = [
            URLQueryItem(name: "s", value: serverB64),
            URLQueryItem(name: "t", value: linkToken),
            URLQueryItem(name: "k", value: keyB64)
        ]
        return components.string ?? ""
    }

    public static func parseQuickLinkURI(_ raw: String) throws -> QuickLinkPayload {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let components = URLComponents(string: trimmed),
              components.scheme?.lowercased() == "hanugrade",
              components.host?.lowercased() == "link",
              let items = components.queryItems else {
            throw CloudSyncCryptoError.invalidQuickLinkURI
        }
        var map: [String: String] = [:]
        for item in items {
            guard let value = item.value, map[item.name] == nil else {
                throw CloudSyncCryptoError.invalidQuickLinkURI
            }
            map[item.name] = value
        }
        guard let serverB64 = map["s"],
              let token = map["t"], !token.isEmpty,
              let keyB64 = map["k"],
              let serverData = base64URLDecode(serverB64),
              let serverStr = String(data: serverData, encoding: .utf8),
              let serverURL = URL(string: serverStr),
              let keyData = base64URLDecode(keyB64),
              keyData.count == 32 else {
            throw CloudSyncCryptoError.invalidQuickLinkURI
        }
        return QuickLinkPayload(serverURL: serverURL, linkToken: token, transportKey: keyData)
    }

    public static func base64URLEncode(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    public static func base64URLDecode(_ text: String) -> Data? {
        var base64 = text
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        let remainder = base64.count % 4
        if remainder != 0 {
            base64.append(String(repeating: "=", count: 4 - remainder))
        }
        return Data(base64Encoded: base64)
    }
}
