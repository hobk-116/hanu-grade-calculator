#if os(macOS)
import Foundation
import CryptoKit
import IOKit

/// Kho lưu bí mật cục bộ trên macOS: lưu tách biệt khỏi store.json và UserDefaults,
/// mã hóa AES-256-GCM bằng khóa dẫn xuất từ Hardware UUID của máy Mac với quyền tệp 0600.
/// Tránh hoàn toàn hộp thoại hỏi mật khẩu của macOS Legacy Keychain khi ứng dụng tự ký/cập nhật.
enum MacLocalSecretStorage {
    private static func secretsDirectoryURL() -> URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        return appSupport
            .appendingPathComponent("HANUStudentDashboard", isDirectory: true)
            .appendingPathComponent(".secrets", isDirectory: true)
    }

    private static func fileURL(service: String, account: String) -> URL {
        let digest = SHA256.hash(data: Data("\(service)::\(account)".utf8))
        let hex = digest.map { String(format: "%02x", $0) }.joined()
        return secretsDirectoryURL().appendingPathComponent("\(hex).bin", isDirectory: false)
    }

    private static func hardwareUUID() -> String {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPlatformExpertDevice"))
        guard service != 0 else { return Host.current().localizedName ?? "macos-local" }
        defer { IOObjectRelease(service) }
        if let uuid = IORegistryEntryCreateCFProperty(service, kIOPlatformUUIDKey as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? String,
           !uuid.isEmpty {
            return uuid
        }
        return Host.current().localizedName ?? "macos-local"
    }

    private static func derivedKey(service: String, account: String) -> SymmetricKey {
        let inputKey = SymmetricKey(data: Data("hanu-grade-mac-secret::\(hardwareUUID())".utf8))
        let salt = Data("com.local.hanustudentdashboard.mac-secret.v1".utf8)
        let info = Data("\(service)::\(account)".utf8)
        return HKDF<SHA256>.deriveKey(inputKeyMaterial: inputKey, salt: salt, info: info, outputByteCount: 32)
    }

    static func save(_ plaintext: Data, service: String, account: String) throws {
        let dir = secretsDirectoryURL()
        let fm = FileManager.default
        if !fm.fileExists(atPath: dir.path) {
            try fm.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        } else {
            try? fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: dir.path)
        }

        let key = derivedKey(service: service, account: account)
        let sealed = try AES.GCM.seal(plaintext, using: key)
        guard let combined = sealed.combined else {
            throw CocoaError(.fileWriteUnknown)
        }

        let targetURL = fileURL(service: service, account: account)
        try combined.write(to: targetURL, options: .atomic)
        try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: targetURL.path)
    }

    static func load(service: String, account: String) throws -> Data? {
        let targetURL = fileURL(service: service, account: account)
        guard FileManager.default.fileExists(atPath: targetURL.path) else {
            return nil
        }
        let combined = try Data(contentsOf: targetURL)
        let key = derivedKey(service: service, account: account)
        let box = try AES.GCM.SealedBox(combined: combined)
        return try AES.GCM.open(box, using: key)
    }

    static func delete(service: String, account: String) throws {
        let targetURL = fileURL(service: service, account: account)
        guard FileManager.default.fileExists(atPath: targetURL.path) else {
            return
        }
        try FileManager.default.removeItem(at: targetURL)
    }
}
#endif
