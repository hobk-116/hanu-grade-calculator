import Foundation
import Network
import Security

public enum CloudSyncTrigger: Sendable, Equatable {
    case manual, pullToRefresh, automatic, reconnect, foreground
}

public enum CloudSyncAttentionReason: Sendable, Equatable {
    case storageLocked, sessionExpired
    case payloadTooLarge(estimatedBytes: Int, limitBytes: Int)
    case repeatedConflict, rollbackDetected, serverError(String)
}

public enum CloudSyncVisualState: Sendable, Equatable {
    case disabled, synced, syncing, pendingUpload(isRetrying: Bool)
    case offlineClean, offlinePending, attention(CloudSyncAttentionReason)

    public var showsToolbarIndicator: Bool {
        switch self {
        case .disabled, .synced: false
        default: true
        }
    }
}

public struct CloudSyncTimingConfig: Sendable {
    public var pollInterval: Duration
    public var pushDebounce: Duration
    public var reconnectDebounce: Duration
    public var backoffSteps: [Duration]

    public init(
        pollInterval: Duration = .seconds(4),
        pushDebounce: Duration = .milliseconds(600),
        reconnectDebounce: Duration = .milliseconds(1500),
        backoffSteps: [Duration] = [.seconds(5), .seconds(15), .seconds(30), .seconds(60)]
    ) {
        self.pollInterval = pollInterval
        self.pushDebounce = pushDebounce
        self.reconnectDebounce = reconnectDebounce
        self.backoffSteps = backoffSteps
    }

    public static let `default` = CloudSyncTimingConfig()
}

public protocol CloudNetworkMonitoring: Sendable {
    func start(onChange: @escaping @Sendable (Bool) -> Void)
    func stop()
}

public final class SystemCloudNetworkMonitor: CloudNetworkMonitoring, @unchecked Sendable {
    private let lock = NSLock()
    private let queue = DispatchQueue(label: "HANUStudentDashboard.networkMonitor")
    private var monitor: NWPathMonitor?

    public init() {}

    public func start(onChange: @escaping @Sendable (Bool) -> Void) {
        lock.lock()
        defer { lock.unlock() }
        guard monitor == nil else { return }
        let monitor = NWPathMonitor()
        monitor.pathUpdateHandler = { path in onChange(path.status == .satisfied) }
        self.monitor = monitor
        monitor.start(queue: queue)
    }

    public func stop() {
        lock.lock()
        defer { lock.unlock() }
        monitor?.cancel()
        monitor = nil
    }
}

// MARK: - Cloud Sync Config & Errors

public enum CloudSyncConfig {
    public static let maxEncryptedVaultBytes = 2 * 1024 * 1024
    public static let maxPlaintextVaultBytes = maxEncryptedVaultBytes - CloudSyncCrypto.vaultEncryptionOverheadBytes
    public static let defaultServerURLString = "https://hanu-grade-sync.vuthanhlong-nh.workers.dev"

    public static var defaultServerURL: URL {
        if let envValue = ProcessInfo.processInfo.environment["GRADE_CALCULATOR_CLOUD_SYNC_URL"]?
            .trimmingCharacters(in: .whitespacesAndNewlines),
           !envValue.isEmpty,
           let envURL = validatedServerURL(from: envValue) {
            return envURL
        }
        return URL(string: defaultServerURLString)!
    }

    public static func validatedServerURL(from raw: String) -> URL? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, var components = URLComponents(string: trimmed) else {
            return nil
        }
        let scheme = components.scheme?.lowercased()
        let host = components.host?.lowercased() ?? ""
        let isLocalhost = host == "127.0.0.1" || host == "localhost" || host == "::1"
        guard scheme == "https" || (scheme == "http" && isLocalhost) else {
            return nil
        }
        guard components.user == nil, components.password == nil, !host.isEmpty else {
            return nil
        }
        if components.path == "/" {
            components.path = ""
        } else if components.path.hasSuffix("/") {
            components.path = String(components.path.dropLast())
        }
        components.query = nil
        components.fragment = nil
        return components.url
    }
}

public enum CloudSyncError: LocalizedError, Sendable {
    case invalidServerURL
    case notSignedIn
    case invalidEmail
    case passwordTooShort
    case missingTwoFactorCode
    case invalidCredentials
    case emailAlreadyRegistered
    case twoFactorRequired(challengeToken: String)
    case invalidTwoFactorCode
    case rateLimited(retryAfterSeconds: Int?)
    case unauthorized
    case invalidLinkToken
    case payloadTooLarge
    case rollbackDetected
    case invalidResponse
    case serverError(statusCode: Int, message: String?)

    public var errorDescription: String? {
        switch self {
        case .invalidServerURL:
            return AppLocalization.pick(
                "Địa chỉ máy chủ đồng bộ không hợp lệ (chỉ hỗ trợ HTTPS).",
                "Invalid sync server URL (HTTPS required)."
            )
        case .notSignedIn:
            return AppLocalization.pick(
                "Bạn chưa đăng nhập tài khoản đồng bộ đám mây.",
                "You are not signed in to Cloud Sync."
            )
        case .invalidEmail:
            return AppLocalization.pick("Email không đúng định dạng.", "Invalid email address.")
        case .passwordTooShort:
            return AppLocalization.pick(
                "Mật khẩu cần ít nhất 8 ký tự.",
                "Password must be at least 8 characters."
            )
        case .missingTwoFactorCode:
            return AppLocalization.pick("Vui lòng nhập mã xác thực 2FA hoặc mã khôi phục.", "Please enter your 2FA code or recovery code.")
        case .invalidCredentials:
            return AppLocalization.pick("Email hoặc mật khẩu không đúng.", "Incorrect email or password.")
        case .emailAlreadyRegistered:
            return AppLocalization.pick("Email này đã được đăng ký.", "This email is already registered.")
        case .twoFactorRequired:
            return AppLocalization.pick("Tài khoản này yêu cầu mã xác thực 2 lớp (2FA).", "Two-factor authentication code required.")
        case .invalidTwoFactorCode:
            return AppLocalization.pick("Mã xác thực 2FA không đúng hoặc đã hết hạn.", "Invalid or expired 2FA code.")
        case .rateLimited(let seconds):
            if let seconds, seconds > 0 {
                let mins = max(1, (seconds + 59) / 60)
                return AppLocalization.pick(
                    "Thử sai quá nhiều lần. Vui lòng thử lại sau khoảng \(mins) phút.",
                    "Too many failed attempts. Please try again in about \(mins) minute(s)."
                )
            }
            return AppLocalization.pick(
                "Thử sai quá nhiều lần. Tài khoản tạm khóa một lát.",
                "Too many failed attempts. Please wait a moment before trying again."
            )
        case .unauthorized:
            return AppLocalization.pick(
                "Phiên đăng nhập đã hết hạn. Vui lòng đăng nhập lại.",
                "Your sync session has expired. Please sign in again."
            )
        case .invalidLinkToken:
            return AppLocalization.pick(
                "Mã QR liên kết nhanh đã hết hạn hoặc đã được sử dụng.",
                "Quick-link QR code has expired or was already used."
            )
        case .payloadTooLarge:
            return AppLocalization.pick(
                "Dữ liệu vượt quá giới hạn 2 MB của máy chủ đồng bộ.",
                "Data exceeds the 2 MB cloud sync limit."
            )
        case .rollbackDetected:
            return AppLocalization.pick(
                "Phát hiện phiên bản dữ liệu từ máy chủ cũ hơn bản đã đồng bộ trước đó. Đã chặn nạp để bảo vệ dữ liệu.",
                "Detected an older vault revision from the server than previously synced. Blocked load to protect your data."
            )
        case .invalidResponse:
            return AppLocalization.pick(
                "Phản hồi từ máy chủ đồng bộ không hợp lệ.",
                "Invalid response from sync server."
            )
        case .serverError(let statusCode, let message):
            if let message, !message.isEmpty {
                return AppLocalization.pick(
                    "Lỗi máy chủ đồng bộ (\(statusCode)): \(message)",
                    "Sync server error (\(statusCode)): \(message)"
                )
            }
            return AppLocalization.pick(
                "Lỗi máy chủ đồng bộ (mã \(statusCode)).",
                "Sync server error (code \(statusCode))."
            )
        }
    }
}

// MARK: - Cloud Sync Domain Models

public struct CloudSyncSecrets: Sendable, Equatable {
    public let sessionToken: String
    public let dek: Data

    public init(sessionToken: String, dek: Data) {
        self.sessionToken = sessionToken
        self.dek = dek
    }
}

public struct CloudKDFParams: Sendable, Equatable {
    public let kdfSalt: Data
    public let kdfIterations: Int

    public init(kdfSalt: Data, kdfIterations: Int) {
        self.kdfSalt = kdfSalt
        self.kdfIterations = kdfIterations
    }
}

public struct CloudAuthSession: Sendable, Equatable {
    public let sessionToken: String
    public let userID: String
    public let email: String
    public let totpEnabled: Bool
    public let wrappedDEK: String

    public init(sessionToken: String, userID: String, email: String, totpEnabled: Bool, wrappedDEK: String) {
        self.sessionToken = sessionToken
        self.userID = userID
        self.email = email
        self.totpEnabled = totpEnabled
        self.wrappedDEK = wrappedDEK
    }
}

public enum CloudLoginResult: Sendable, Equatable {
    case authenticated(CloudAuthSession)
    case requires2FA(challengeToken: String)
}

public struct CloudTwoFactorSetup: Sendable, Equatable {
    public let otpauthURI: String
    public let manualSecret: String

    public init(otpauthURI: String, manualSecret: String) {
        self.otpauthURI = otpauthURI
        self.manualSecret = manualSecret
    }
}

public struct CloudLinkTokenResult: Sendable, Equatable {
    public let linkToken: String
    public let expiresAt: Int64

    public init(linkToken: String, expiresAt: Int64) {
        self.linkToken = linkToken
        self.expiresAt = expiresAt
    }
}

public struct CloudLinkExchangeResult: Sendable, Equatable {
    public let sessionToken: String
    public let userID: String
    public let email: String
    public let totpEnabled: Bool
    public let encryptedPayload: String

    public init(sessionToken: String, userID: String, email: String, totpEnabled: Bool, encryptedPayload: String) {
        self.sessionToken = sessionToken
        self.userID = userID
        self.email = email
        self.totpEnabled = totpEnabled
        self.encryptedPayload = encryptedPayload
    }
}

public struct CloudVaultSnapshot: Sendable, Equatable {
    public let ciphertext: Data
    public let etag: String
    public let revision: Int

    public init(ciphertext: Data, etag: String, revision: Int) {
        self.ciphertext = ciphertext
        self.etag = etag
        self.revision = revision
    }
}

public enum CloudVaultFetchResult: Sendable, Equatable {
    case notFound
    case notModified
    case updated(CloudVaultSnapshot)
}

public enum CloudVaultPutResult: Sendable, Equatable {
    case updated(etag: String, revision: Int)
    case conflict(current: CloudVaultSnapshot?)
}

// MARK: - Keychain Secret Storage

public protocol CloudSyncSecretStorage: Sendable {
    func saveSecrets(_ secrets: CloudSyncSecrets) async throws
    func loadSecrets() async throws -> CloudSyncSecrets?
    func deleteSecrets() async throws
}

/// Lưu thông tin phiên tách khỏi UserDefaults và store.json trong kho cục bộ trên macOS và Keychain trên iOS.
public actor KeychainCloudSyncSecretStorage: CloudSyncSecretStorage {
    private struct StoredBundle: Codable {
        let sessionToken: String
        let dek: Data
    }

    private let service: String
    private let bundleAccount: String
    private let sessionAccount: String
    private let dekAccount: String

    private var isLoaded = false
    private var cachedSecrets: CloudSyncSecrets?
    private var didUserDenyAccess = false

    public init(
        service: String = "com.local.hanustudentdashboard.cloud-sync",
        bundleAccount: String = "vault-bundle",
        sessionAccount: String = "session-token",
        dekAccount: String = "vault-dek"
    ) {
        self.service = service
        self.bundleAccount = bundleAccount
        self.sessionAccount = sessionAccount
        self.dekAccount = dekAccount
    }

    public func saveSecrets(_ secrets: CloudSyncSecrets) throws {
        guard !secrets.sessionToken.isEmpty,
              secrets.dek.count == 32 else {
            throw CloudSyncError.notSignedIn
        }
        let encoded = try JSONEncoder().encode(StoredBundle(sessionToken: secrets.sessionToken, dek: secrets.dek))
        try upsertItem(data: encoded, account: bundleAccount)
        try? deleteItem(account: sessionAccount)
        try? deleteItem(account: dekAccount)
        cachedSecrets = secrets
        isLoaded = true
        didUserDenyAccess = false
    }

    public func loadSecrets() throws -> CloudSyncSecrets? {
        if didUserDenyAccess { return nil }
        if isLoaded { return cachedSecrets }

        do {
            if let bundleData = try loadItem(account: bundleAccount),
               let bundle = try? JSONDecoder().decode(StoredBundle.self, from: bundleData),
               !bundle.sessionToken.isEmpty,
               bundle.dek.count == 32 {
                let secrets = CloudSyncSecrets(sessionToken: bundle.sessionToken, dek: bundle.dek)
                cachedSecrets = secrets
                isLoaded = true
                return secrets
            }

            // Tương thích ngược: đọc cặp item cũ (session-token + vault-dek) nếu có rồi gộp sang 1 item duy nhất.
            guard let tokenData = try loadItem(account: sessionAccount),
                  let token = String(data: tokenData, encoding: .utf8),
                  !token.isEmpty,
                  let dek = try loadItem(account: dekAccount),
                  dek.count == 32 else {
                cachedSecrets = nil
                isLoaded = true
                return nil
            }
            let secrets = CloudSyncSecrets(sessionToken: token, dek: dek)
            let encoded = try JSONEncoder().encode(StoredBundle(sessionToken: token, dek: dek))
            try upsertItem(data: encoded, account: bundleAccount)
            guard try loadItem(account: bundleAccount) == encoded else {
                throw CocoaError(.fileReadCorruptFile)
            }
            try? deleteItem(account: sessionAccount)
            try? deleteItem(account: dekAccount)
            cachedSecrets = secrets
            isLoaded = true
            return secrets
        } catch let error as KeychainError where Self.isUserDeniedStatus(error.status) {
            didUserDenyAccess = true
            cachedSecrets = nil
            isLoaded = true
            return nil
        }
    }

    public func deleteSecrets() throws {
        try deleteItem(account: bundleAccount)
        try deleteItem(account: sessionAccount)
        try deleteItem(account: dekAccount)
        cachedSecrets = nil
        isLoaded = true
        didUserDenyAccess = false
    }

    private static func isUserDeniedStatus(_ status: OSStatus) -> Bool {
        status == errSecUserCanceled || status == errSecAuthFailed || status == errSecInteractionNotAllowed
    }

    private func upsertItem(data: Data, account: String) throws {
        #if os(macOS)
        try MacLocalSecretStorage.save(data, service: service, account: account)
        #else
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        var attributes = query
        attributes[kSecValueData as String] = data
        var update: [String: Any] = [kSecValueData as String: data]
        attributes[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        update[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        let addStatus = SecItemAdd(attributes as CFDictionary, nil)
        let status = addStatus == errSecDuplicateItem
            ? SecItemUpdate(query as CFDictionary, update as CFDictionary)
            : addStatus
        guard status == errSecSuccess else {
            throw KeychainError(status: status)
        }
        #endif
    }

    private func loadItem(account: String) throws -> Data? {
        #if os(macOS)
        return try MacLocalSecretStorage.load(service: service, account: account)
        #else
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess else { throw KeychainError(status: status) }
        guard let data = item as? Data else {
            throw KeychainError(status: errSecDecode)
        }
        return data
        #endif
    }

    private func deleteItem(account: String) throws {
        #if os(macOS)
        try MacLocalSecretStorage.delete(service: service, account: account)
        #else
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw KeychainError(status: status)
        }
        #endif
    }
}

private struct KeychainError: LocalizedError, Sendable {
    let status: OSStatus

    var errorDescription: String? {
        if let message = SecCopyErrorMessageString(status, nil) as String? {
            return AppLocalization.pick("Lỗi Keychain (\(status)): \(message)", "Keychain error (\(status)): \(message)")
        }
        return AppLocalization.pick("Lỗi Keychain (\(status)).", "Keychain error (\(status)).")
    }
}

// MARK: - Cloudflare Vault HTTP Client

public protocol CloudVaultRemoteClient: Sendable {
    func fetchKDFParams(serverURL: URL, email: String) async throws -> CloudKDFParams
    func register(
        serverURL: URL,
        email: String,
        kdfSalt: Data,
        kdfIterations: Int,
        authVerifier: Data,
        wrappedDEK: String
    ) async throws -> CloudAuthSession
    func login(serverURL: URL, email: String, authVerifier: Data) async throws -> CloudLoginResult
    func verifyLogin2FA(serverURL: URL, challengeToken: String, code: String) async throws -> CloudAuthSession
    func logout(serverURL: URL, sessionToken: String, deleteVault: Bool) async throws
    func setup2FA(serverURL: URL, sessionToken: String) async throws -> CloudTwoFactorSetup
    func confirm2FA(serverURL: URL, sessionToken: String, code: String) async throws -> [String]
    func disable2FA(serverURL: URL, sessionToken: String, code: String) async throws
    func createLinkToken(serverURL: URL, sessionToken: String, encryptedPayload: String) async throws -> CloudLinkTokenResult
    func exchangeLinkToken(serverURL: URL, linkToken: String) async throws -> CloudLinkExchangeResult
    func fetchVault(serverURL: URL, sessionToken: String, ifNoneMatch: String?) async throws -> CloudVaultFetchResult
    func putVault(
        serverURL: URL,
        sessionToken: String,
        ciphertext: Data,
        ifMatch: String?,
        ifNoneMatchStar: Bool
    ) async throws -> CloudVaultPutResult
    func deleteVault(serverURL: URL, sessionToken: String) async throws
}

public struct CloudflareVaultHTTPClient: CloudVaultRemoteClient {
    private let session: URLSession

    public init(session: URLSession = .shared) {
        self.session = session
    }

    public func fetchKDFParams(serverURL: URL, email: String) async throws -> CloudKDFParams {
        let payload = KDFParamsRequestDTO(email: email)
        let (data, http) = try await sendJSON(
            url: endpoint(serverURL, "/v1/auth/kdf-params"),
            method: "POST",
            sessionToken: nil,
            body: payload
        )
        try validateStatus(http, data: data)
        let dto = try JSONDecoder().decode(KDFParamsResponseDTO.self, from: data)
        guard let salt = Data(base64Encoded: dto.kdfSalt), !salt.isEmpty else {
            throw CloudSyncError.invalidResponse
        }
        return CloudKDFParams(kdfSalt: salt, kdfIterations: dto.kdfIterations)
    }

    public func register(
        serverURL: URL,
        email: String,
        kdfSalt: Data,
        kdfIterations: Int,
        authVerifier: Data,
        wrappedDEK: String
    ) async throws -> CloudAuthSession {
        let payload = RegisterRequestDTO(
            email: email,
            kdfSalt: kdfSalt.base64EncodedString(),
            kdfIterations: kdfIterations,
            authVerifier: authVerifier.base64EncodedString(),
            wrappedDek: wrappedDEK
        )
        let (data, http) = try await sendJSON(
            url: endpoint(serverURL, "/v1/auth/register"),
            method: "POST",
            sessionToken: nil,
            body: payload
        )
        try validateStatus(http, data: data)
        let dto = try JSONDecoder().decode(AuthSessionResponseDTO.self, from: data)
        return dto.toDomain()
    }

    public func login(serverURL: URL, email: String, authVerifier: Data) async throws -> CloudLoginResult {
        let payload = LoginRequestDTO(email: email, authVerifier: authVerifier.base64EncodedString())
        let (data, http) = try await sendJSON(
            url: endpoint(serverURL, "/v1/auth/login"),
            method: "POST",
            sessionToken: nil,
            body: payload
        )
        try validateStatus(http, data: data)
        let dto = try JSONDecoder().decode(LoginResponseDTO.self, from: data)
        if dto.requires2FA == true {
            guard let challenge = dto.challengeToken, !challenge.isEmpty else {
                throw CloudSyncError.invalidResponse
            }
            return .requires2FA(challengeToken: challenge)
        }
        guard let sessionToken = dto.sessionToken,
              let userId = dto.userId,
              let email = dto.email,
              let wrappedDek = dto.wrappedDek else {
            throw CloudSyncError.invalidResponse
        }
        return .authenticated(CloudAuthSession(
            sessionToken: sessionToken,
            userID: userId,
            email: email,
            totpEnabled: dto.totpEnabled ?? false,
            wrappedDEK: wrappedDek
        ))
    }

    public func verifyLogin2FA(serverURL: URL, challengeToken: String, code: String) async throws -> CloudAuthSession {
        let payload = Login2FARequestDTO(challengeToken: challengeToken, code: code)
        let (data, http) = try await sendJSON(
            url: endpoint(serverURL, "/v1/auth/login/2fa"),
            method: "POST",
            sessionToken: nil,
            body: payload
        )
        try validateStatus(http, data: data)
        let dto = try JSONDecoder().decode(AuthSessionResponseDTO.self, from: data)
        return dto.toDomain()
    }

    public func logout(serverURL: URL, sessionToken: String, deleteVault: Bool) async throws {
        let payload = LogoutRequestDTO(deleteVault: deleteVault)
        let (data, http) = try await sendJSON(
            url: endpoint(serverURL, "/v1/auth/logout"),
            method: "POST",
            sessionToken: sessionToken,
            body: payload
        )
        if http.statusCode == 401 { return }
        try validateStatus(http, data: data)
    }

    public func setup2FA(serverURL: URL, sessionToken: String) async throws -> CloudTwoFactorSetup {
        let (data, http) = try await sendJSON(
            url: endpoint(serverURL, "/v1/auth/2fa/setup"),
            method: "POST",
            sessionToken: sessionToken,
            body: EmptyRequestDTO()
        )
        try validateStatus(http, data: data)
        let dto = try JSONDecoder().decode(TwoFactorSetupResponseDTO.self, from: data)
        return CloudTwoFactorSetup(otpauthURI: dto.otpauthUri, manualSecret: dto.manualSecret)
    }

    public func confirm2FA(serverURL: URL, sessionToken: String, code: String) async throws -> [String] {
        let (data, http) = try await sendJSON(
            url: endpoint(serverURL, "/v1/auth/2fa/confirm"),
            method: "POST",
            sessionToken: sessionToken,
            body: TwoFactorCodeRequestDTO(code: code)
        )
        try validateStatus(http, data: data)
        let dto = try JSONDecoder().decode(TwoFactorConfirmResponseDTO.self, from: data)
        return dto.recoveryCodes
    }

    public func disable2FA(serverURL: URL, sessionToken: String, code: String) async throws {
        let (data, http) = try await sendJSON(
            url: endpoint(serverURL, "/v1/auth/2fa/disable"),
            method: "POST",
            sessionToken: sessionToken,
            body: TwoFactorCodeRequestDTO(code: code)
        )
        try validateStatus(http, data: data)
    }

    public func createLinkToken(serverURL: URL, sessionToken: String, encryptedPayload: String) async throws -> CloudLinkTokenResult {
        let (data, http) = try await sendJSON(
            url: endpoint(serverURL, "/v1/auth/link-token"),
            method: "POST",
            sessionToken: sessionToken,
            body: CreateLinkTokenRequestDTO(encryptedPayload: encryptedPayload)
        )
        try validateStatus(http, data: data)
        let dto = try JSONDecoder().decode(CreateLinkTokenResponseDTO.self, from: data)
        return CloudLinkTokenResult(linkToken: dto.linkToken, expiresAt: dto.expiresAt)
    }

    public func exchangeLinkToken(serverURL: URL, linkToken: String) async throws -> CloudLinkExchangeResult {
        let (data, http) = try await sendJSON(
            url: endpoint(serverURL, "/v1/auth/link-exchange"),
            method: "POST",
            sessionToken: nil,
            body: ExchangeLinkTokenRequestDTO(linkToken: linkToken)
        )
        try validateStatus(http, data: data)
        let dto = try JSONDecoder().decode(ExchangeLinkTokenResponseDTO.self, from: data)
        return CloudLinkExchangeResult(
            sessionToken: dto.sessionToken,
            userID: dto.userId,
            email: dto.email,
            totpEnabled: dto.totpEnabled,
            encryptedPayload: dto.encryptedPayload
        )
    }

    public func fetchVault(serverURL: URL, sessionToken: String, ifNoneMatch: String?) async throws -> CloudVaultFetchResult {
        var request = makeBaseRequest(url: endpoint(serverURL, "/v1/vault"), method: "GET", sessionToken: sessionToken)
        if let ifNoneMatch, !ifNoneMatch.isEmpty {
            request.setValue(ifNoneMatch, forHTTPHeaderField: "If-None-Match")
        }
        let (data, http) = try await perform(request)
        if http.statusCode == 304 {
            return .notModified
        }
        if http.statusCode == 404 {
            return .notFound
        }
        try validateStatus(http, data: data)
        guard let etag = http.value(forHTTPHeaderField: "ETag"),
              let revStr = http.value(forHTTPHeaderField: "X-Vault-Revision"),
              let revision = Int(revStr) else {
            throw CloudSyncError.invalidResponse
        }
        return .updated(CloudVaultSnapshot(ciphertext: data, etag: etag, revision: revision))
    }

    public func putVault(
        serverURL: URL,
        sessionToken: String,
        ciphertext: Data,
        ifMatch: String?,
        ifNoneMatchStar: Bool
    ) async throws -> CloudVaultPutResult {
        var request = makeBaseRequest(url: endpoint(serverURL, "/v1/vault"), method: "PUT", sessionToken: sessionToken)
        request.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
        if ifNoneMatchStar {
            request.setValue("*", forHTTPHeaderField: "If-None-Match")
        } else if let ifMatch, !ifMatch.isEmpty {
            request.setValue(ifMatch, forHTTPHeaderField: "If-Match")
        }
        request.httpBody = ciphertext

        let (data, http) = try await perform(request)
        if http.statusCode == 409 {
            if http.value(forHTTPHeaderField: "X-Vault-Missing") == "1" {
                return .conflict(current: nil)
            }
            if let etag = http.value(forHTTPHeaderField: "ETag"),
               let revStr = http.value(forHTTPHeaderField: "X-Vault-Revision"),
               let revision = Int(revStr),
               !data.isEmpty {
                return .conflict(current: CloudVaultSnapshot(ciphertext: data, etag: etag, revision: revision))
            }
            return .conflict(current: nil)
        }
        try validateStatus(http, data: data)
        let dto = try JSONDecoder().decode(PutVaultResponseDTO.self, from: data)
        return .updated(etag: dto.etag, revision: dto.revision)
    }

    public func deleteVault(serverURL: URL, sessionToken: String) async throws {
        let request = makeBaseRequest(url: endpoint(serverURL, "/v1/vault"), method: "DELETE", sessionToken: sessionToken)
        let (data, http) = try await perform(request)
        try validateStatus(http, data: data)
    }

    private func endpoint(_ baseURL: URL, _ path: String) -> URL {
        let trimmed = path.hasPrefix("/") ? String(path.dropFirst()) : path
        return baseURL.appendingPathComponent(trimmed)
    }

    private func makeBaseRequest(url: URL, method: String, sessionToken: String?) -> URLRequest {
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.timeoutInterval = 15
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("HANU-Grade-Calculator", forHTTPHeaderField: "User-Agent")
        if let sessionToken, !sessionToken.isEmpty {
            request.setValue("Bearer \(sessionToken)", forHTTPHeaderField: "Authorization")
        }
        return request
    }

    private func sendJSON<T: Encodable>(
        url: URL,
        method: String,
        sessionToken: String?,
        body: T
    ) async throws -> (Data, HTTPURLResponse) {
        var request = makeBaseRequest(url: url, method: method, sessionToken: sessionToken)
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(body)
        return try await perform(request)
    }

    private func perform(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw CloudSyncError.invalidResponse
        }
        return (data, http)
    }

    private func validateStatus(_ http: HTTPURLResponse, data: Data) throws {
        if (200...299).contains(http.statusCode) {
            return
        }
        let errorDTO = try? JSONDecoder().decode(WorkerErrorDTO.self, from: data)
        let code = errorDTO?.error ?? ""
        switch http.statusCode {
        case 400:
            switch code {
            case "invalid_email": throw CloudSyncError.invalidEmail
            case "invalid_code", "invalid_2fa_code": throw CloudSyncError.invalidTwoFactorCode
            case "invalid_link", "invalid_link_token": throw CloudSyncError.invalidLinkToken
            default: throw CloudSyncError.serverError(statusCode: 400, message: errorDTO?.message ?? errorDTO?.error)
            }
        case 401:
            switch code {
            case "invalid_credentials": throw CloudSyncError.invalidCredentials
            case "invalid_code", "invalid_2fa_code": throw CloudSyncError.invalidTwoFactorCode
            case "invalid_link", "invalid_link_token": throw CloudSyncError.invalidLinkToken
            default: throw CloudSyncError.unauthorized
            }
        case 409:
            if code == "email_exists" {
                throw CloudSyncError.emailAlreadyRegistered
            }
            throw CloudSyncError.serverError(statusCode: 409, message: errorDTO?.message ?? errorDTO?.error)
        case 413:
            throw CloudSyncError.payloadTooLarge
        case 429:
            let retryAfter = errorDTO?.retryAfterSeconds ?? http.value(forHTTPHeaderField: "Retry-After").flatMap(Int.init)
            throw CloudSyncError.rateLimited(retryAfterSeconds: retryAfter)
        default:
            throw CloudSyncError.serverError(statusCode: http.statusCode, message: errorDTO?.message ?? errorDTO?.error)
        }
    }
}

/// Lưu metadata và bản chụp dữ liệu học tập làm mốc gộp trong UserDefaults, tách biệt khỏi token và khóa giải mã.
// MARK: - Sync Metadata Storage

public struct CloudSyncMetadataStorage: @unchecked Sendable {
    private let userDefaults: UserDefaults
    private let prefix: String

    public init(
        userDefaults: UserDefaults = .standard,
        prefix: String = "HANUStudentDashboard.cloudSync"
    ) {
        self.userDefaults = userDefaults
        self.prefix = prefix
    }

    public var serverURLString: String? {
        get { userDefaults.string(forKey: "\(prefix).serverURL") }
        nonmutating set {
            if let newValue, !newValue.isEmpty {
                userDefaults.set(newValue, forKey: "\(prefix).serverURL")
            } else {
                userDefaults.removeObject(forKey: "\(prefix).serverURL")
            }
        }
    }

    public var userID: String {
        get { userDefaults.string(forKey: "\(prefix).userID") ?? "" }
        nonmutating set { userDefaults.set(newValue, forKey: "\(prefix).userID") }
    }

    public var userEmail: String {
        get { userDefaults.string(forKey: "\(prefix).userEmail") ?? "" }
        nonmutating set { userDefaults.set(newValue, forKey: "\(prefix).userEmail") }
    }

    public var is2FAEnabled: Bool {
        get { userDefaults.bool(forKey: "\(prefix).is2FAEnabled") }
        nonmutating set { userDefaults.set(newValue, forKey: "\(prefix).is2FAEnabled") }
    }

    public var lastETag: String? {
        get { userDefaults.string(forKey: "\(prefix).etag") }
        nonmutating set { userDefaults.set(newValue, forKey: "\(prefix).etag") }
    }

    public var lastRevision: Int {
        get { userDefaults.integer(forKey: "\(prefix).lastRevision") }
        nonmutating set { userDefaults.set(newValue, forKey: "\(prefix).lastRevision") }
    }

    public var lastSyncedAt: Date? {
        get { userDefaults.object(forKey: "\(prefix).lastSyncedAt") as? Date }
        nonmutating set { userDefaults.set(newValue, forKey: "\(prefix).lastSyncedAt") }
    }

    public var hasPendingChanges: Bool {
        get { userDefaults.bool(forKey: "\(prefix).hasPendingChanges") }
        nonmutating set { userDefaults.set(newValue, forKey: "\(prefix).hasPendingChanges") }
    }

    public var needsReauth: Bool {
        get { userDefaults.bool(forKey: "\(prefix).needsReauth") }
        nonmutating set { userDefaults.set(newValue, forKey: "\(prefix).needsReauth") }
    }

    /// Bản sao AppData dùng để gộp dữ liệu, được xóa khi đăng xuất.
    public var baselineSnapshotData: Data? {
        get { userDefaults.data(forKey: "\(prefix).baselineSnapshot") }
        nonmutating set {
            if let newValue {
                userDefaults.set(newValue, forKey: "\(prefix).baselineSnapshot")
            } else {
                userDefaults.removeObject(forKey: "\(prefix).baselineSnapshot")
            }
        }
    }

    public func clearSessionMetadata(keepServerURL: Bool = true) {
        if !keepServerURL {
            userDefaults.removeObject(forKey: "\(prefix).serverURL")
        }
        userDefaults.removeObject(forKey: "\(prefix).userID")
        userDefaults.removeObject(forKey: "\(prefix).userEmail")
        userDefaults.removeObject(forKey: "\(prefix).is2FAEnabled")
        userDefaults.removeObject(forKey: "\(prefix).etag")
        userDefaults.removeObject(forKey: "\(prefix).lastRevision")
        userDefaults.removeObject(forKey: "\(prefix).lastSyncedAt")
        userDefaults.removeObject(forKey: "\(prefix).hasPendingChanges")
        userDefaults.removeObject(forKey: "\(prefix).needsReauth")
        userDefaults.removeObject(forKey: "\(prefix).baselineSnapshot")
    }
}

// MARK: - Wire DTOs

private struct EmptyRequestDTO: Encodable {}

private struct KDFParamsRequestDTO: Encodable {
    let email: String
}

private struct KDFParamsResponseDTO: Decodable {
    let kdfSalt: String
    let kdfIterations: Int
}

private struct RegisterRequestDTO: Encodable {
    let email: String
    let kdfSalt: String
    let kdfIterations: Int
    let authVerifier: String
    let wrappedDek: String
}

private struct LoginRequestDTO: Encodable {
    let email: String
    let authVerifier: String
}

private struct LoginResponseDTO: Decodable {
    let requires2FA: Bool?
    let challengeToken: String?
    let sessionToken: String?
    let userId: String?
    let email: String?
    let totpEnabled: Bool?
    let wrappedDek: String?
}

private struct Login2FARequestDTO: Encodable {
    let challengeToken: String
    let code: String
}

private struct LogoutRequestDTO: Encodable {
    let deleteVault: Bool
}

private struct AuthSessionResponseDTO: Decodable {
    let sessionToken: String
    let userId: String
    let email: String
    let totpEnabled: Bool?
    let wrappedDek: String

    func toDomain() -> CloudAuthSession {
        CloudAuthSession(
            sessionToken: sessionToken,
            userID: userId,
            email: email,
            totpEnabled: totpEnabled ?? false,
            wrappedDEK: wrappedDek
        )
    }
}

private struct TwoFactorSetupResponseDTO: Decodable {
    let otpauthUri: String
    let manualSecret: String
}

private struct TwoFactorCodeRequestDTO: Encodable {
    let code: String
}

private struct TwoFactorConfirmResponseDTO: Decodable {
    let recoveryCodes: [String]
}

private struct CreateLinkTokenRequestDTO: Encodable {
    let encryptedPayload: String
}

private struct CreateLinkTokenResponseDTO: Decodable {
    let linkToken: String
    let expiresAt: Int64
}

private struct ExchangeLinkTokenRequestDTO: Encodable {
    let linkToken: String
}

private struct ExchangeLinkTokenResponseDTO: Decodable {
    let sessionToken: String
    let userId: String
    let email: String
    let totpEnabled: Bool
    let encryptedPayload: String
}

private struct PutVaultResponseDTO: Decodable {
    let etag: String
    let revision: Int
}

private struct WorkerErrorDTO: Decodable {
    let error: String?
    let message: String?
    let retryAfterSeconds: Int?
}
