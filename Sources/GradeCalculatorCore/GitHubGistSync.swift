import Foundation
import Security

public enum GistSyncError: LocalizedError, Sendable {
    case missingToken
    case invalidGistID
    case unauthorized
    case forbiddenMissingScope
    case gistNotFound
    case missingStoreFileInGist
    case invalidResponse
    case serverError(statusCode: Int, message: String?)

    public var errorDescription: String? {
        switch self {
        case .missingToken:
            return AppLocalization.pick("Chưa có GitHub Token để đồng bộ.", "Missing GitHub Token for sync.")
        case .invalidGistID:
            return AppLocalization.pick("Gist ID không hợp lệ.", "Invalid Gist ID.")
        case .unauthorized:
            return AppLocalization.pick(
                "GitHub Token không hợp lệ hoặc đã hết hạn. Hãy kiểm tra hoặc tạo token mới.",
                "GitHub Token is invalid or expired. Please check or generate a new token."
            )
        case .forbiddenMissingScope:
            return AppLocalization.pick(
                "GitHub Token thiếu quyền gist. Hãy cấp quyền gist khi tạo token.",
                "GitHub Token is missing the 'gist' scope. Please grant gist permission when creating the token."
            )
        case .gistNotFound:
            return AppLocalization.pick(
                "Không tìm thấy Gist theo ID đã nhập hoặc token không có quyền truy cập Gist này.",
                "Gist not found for the entered ID, or token lacks access."
            )
        case .missingStoreFileInGist:
            return AppLocalization.pick("Gist đã chọn không chứa tệp store.json.", "Selected Gist does not contain store.json.")
        case .invalidResponse:
            return AppLocalization.pick("Phản hồi từ GitHub không hợp lệ.", "Invalid response from GitHub.")
        case .serverError(let statusCode, let message):
            if let message, !message.isEmpty {
                return AppLocalization.pick("Lỗi GitHub (\(statusCode)): \(message)", "GitHub error (\(statusCode)): \(message)")
            }
            return AppLocalization.pick("Lỗi kết nối GitHub (mã \(statusCode)).", "GitHub connection error (code \(statusCode)).")
        }
    }
}

public struct GistSnapshot: Sendable, Equatable {
    public let gistID: String
    public let contentData: Data
    public let etag: String?
    public let updatedAt: String?

    public init(gistID: String, contentData: Data, etag: String? = nil, updatedAt: String? = nil) {
        self.gistID = gistID
        self.contentData = contentData
        self.etag = etag
        self.updatedAt = updatedAt
    }
}

public enum GistFetchResult: Sendable, Equatable {
    case notModified
    case updated(GistSnapshot)
}

public protocol GistTokenStorage: Sendable {
    func saveToken(_ token: String) async throws
    func loadToken() async throws -> String?
    func deleteToken() async throws
}

public struct KeychainError: LocalizedError, Sendable {
    public let status: OSStatus
    public init(status: OSStatus) { self.status = status }
    public var errorDescription: String? {
        "Lỗi Keychain (mã \(status)): \(SecCopyErrorMessageString(status, nil) as String? ?? "Không xác định")"
    }
}

/// Lưu GitHub Personal Access Token trong Apple Keychain (tách biệt khỏi UserDefaults và tệp store.json).
public actor KeychainGistTokenStorage: GistTokenStorage {
    private let service: String
    private let account: String
    private var isLoaded = false
    private var cachedToken: String?
    private var didUserDenyAccess = false

    public init(
        service: String = "com.local.hanustudentdashboard.gist-sync",
        account: String = "github-token"
    ) {
        self.service = service
        self.account = account
    }

    public func saveToken(_ token: String) throws {
        let trimmed = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let data = trimmed.data(using: .utf8), !trimmed.isEmpty else {
            throw GistSyncError.missingToken
        }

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
        cachedToken = trimmed
        isLoaded = true
        didUserDenyAccess = false
    }

    public func loadToken() throws -> String? {
        if didUserDenyAccess { return nil }
        if isLoaded { return cachedToken }

        #if os(macOS)
        guard let data = try MacLocalSecretStorage.load(service: service, account: account) else {
            cachedToken = nil
            isLoaded = true
            return nil
        }
        guard let token = String(data: data, encoding: .utf8), !token.isEmpty else {
            throw KeychainError(status: errSecDecode)
        }
        cachedToken = token
        isLoaded = true
        return token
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
        if status == errSecItemNotFound {
            cachedToken = nil
            isLoaded = true
            return nil
        }
        if status == errSecUserCanceled || status == errSecAuthFailed || status == errSecInteractionNotAllowed {
            didUserDenyAccess = true
            cachedToken = nil
            isLoaded = true
            return nil
        }
        guard status == errSecSuccess else { throw KeychainError(status: status) }
        guard let data = item as? Data,
              let token = String(data: data, encoding: .utf8),
              !token.isEmpty else {
            throw KeychainError(status: errSecDecode)
        }
        cachedToken = token
        isLoaded = true
        return token
        #endif
    }

    public func deleteToken() throws {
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
        cachedToken = nil
        isLoaded = true
        didUserDenyAccess = false
    }
}

public protocol GistRemoteClient: Sendable {
    func findExistingSyncGist(token: String) async throws -> String?
    func createSecretGist(storeJSON: Data, token: String) async throws -> GistSnapshot
    func fetchGist(gistID: String, token: String, ifNoneMatch: String?) async throws -> GistFetchResult
    func updateGist(gistID: String, storeJSON: Data, token: String) async throws -> GistSnapshot
}

private final class GistRedirectDelegate: NSObject, URLSessionTaskDelegate, Sendable {
    static func isTrusted(_ url: URL) -> Bool {
        url.scheme?.lowercased() == "https"
            && url.user == nil && url.password == nil
            && (url.port == nil || url.port == 443)
            && ["gist.githubusercontent.com", "api.github.com"].contains(url.host?.lowercased() ?? "")
    }

    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                    completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        completionHandler(request.url.map(Self.isTrusted) == true ? request : nil)
    }
}

public struct GitHubGistHTTPClient: GistRemoteClient {
    public static let syncGistDescription = "HANU Student Dashboard Sync Data"
    public static let storeFileName = CoordinatedFileIO.storeFileName

    private let session: URLSession
    private let baseURL: URL

    public init(
        session: URLSession = .shared,
        baseURL: URL = URL(string: "https://api.github.com")!
    ) {
        self.session = session
        self.baseURL = baseURL
    }

    public func findExistingSyncGist(token: String) async throws -> String? {
        var components = URLComponents(url: baseURL.appendingPathComponent("gists"), resolvingAgainstBaseURL: false)
        components?.queryItems = [URLQueryItem(name: "per_page", value: "30")]
        guard let url = components?.url else { throw GistSyncError.invalidResponse }

        let request = makeRequest(url: url, method: "GET", token: token)
        let (data, http) = try await perform(request)
        try validateStatus(http, data: data)

        let list = try JSONDecoder().decode([GistSummaryDTO].self, from: data)
        if let match = list.first(where: { item in
            item.isPublic == false &&
            item.description == Self.syncGistDescription &&
            item.files[Self.storeFileName] != nil
        }) {
            return match.id
        }
        return nil
    }

    public func createSecretGist(storeJSON: Data, token: String) async throws -> GistSnapshot {
        guard let contentString = String(data: storeJSON, encoding: .utf8) else {
            throw GistSyncError.invalidResponse
        }

        let url = baseURL.appendingPathComponent("gists")
        let payload = CreateGistPayload(
            description: Self.syncGistDescription,
            isPublic: false,
            files: [Self.storeFileName: GistFileContentPayload(content: contentString)]
        )
        var request = makeRequest(url: url, method: "POST", token: token)
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(payload)

        let (data, http) = try await perform(request)
        try validateStatus(http, data: data)

        return try await snapshot(from: data, response: http, token: token)
    }

    public func fetchGist(gistID: String, token: String, ifNoneMatch: String?) async throws -> GistFetchResult {
        let cleanID = try Self.validatedID(gistID)

        let url = baseURL.appendingPathComponent("gists").appendingPathComponent(cleanID)
        var request = makeRequest(url: url, method: "GET", token: token)
        if let ifNoneMatch, !ifNoneMatch.isEmpty {
            request.setValue(ifNoneMatch, forHTTPHeaderField: "If-None-Match")
        }

        let (data, http) = try await perform(request)
        if http.statusCode == 304 {
            return .notModified
        }
        try validateStatus(http, data: data)

        return .updated(try await snapshot(from: data, response: http, token: token))
    }

    public func updateGist(gistID: String, storeJSON: Data, token: String) async throws -> GistSnapshot {
        let cleanID = try Self.validatedID(gistID)
        guard let contentString = String(data: storeJSON, encoding: .utf8) else {
            throw GistSyncError.invalidResponse
        }

        let url = baseURL.appendingPathComponent("gists").appendingPathComponent(cleanID)
        let payload = UpdateGistPayload(
            files: [Self.storeFileName: GistFileContentPayload(content: contentString)]
        )
        var request = makeRequest(url: url, method: "PATCH", token: token)
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(payload)

        let (data, http) = try await perform(request)
        try validateStatus(http, data: data)

        return try await snapshot(from: data, response: http, token: token)
    }

    private static func validatedID(_ id: String) throws -> String {
        let clean = id.trimmingCharacters(in: .whitespacesAndNewlines)
        guard clean.range(of: "^[A-Za-z0-9_-]+$", options: .regularExpression) != nil else {
            throw GistSyncError.invalidGistID
        }
        return clean
    }

    private func snapshot(from data: Data, response: HTTPURLResponse, token: String) async throws -> GistSnapshot {
        let dto = try JSONDecoder().decode(GistDetailDTO.self, from: data)
        return GistSnapshot(gistID: dto.id, contentData: try await extractStoreData(from: dto, token: token),
                            etag: response.value(forHTTPHeaderField: "ETag"), updatedAt: dto.updatedAt)
    }

    private func makeRequest(url: URL, method: String, token: String) -> URLRequest {
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.timeoutInterval = 20
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")
        request.setValue("HANU-Grade-Calculator", forHTTPHeaderField: "User-Agent")
        return request
    }

    private func perform(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw GistSyncError.invalidResponse
        }
        return (data, http)
    }

    private func validateStatus(_ http: HTTPURLResponse, data: Data) throws {
        switch http.statusCode {
        case 200...299:
            return
        case 401:
            throw GistSyncError.unauthorized
        case 403:
            throw GistSyncError.forbiddenMissingScope
        case 404:
            throw GistSyncError.gistNotFound
        default:
            let message = (try? JSONDecoder().decode(GitHubErrorDTO.self, from: data))?.message
            throw GistSyncError.serverError(statusCode: http.statusCode, message: message)
        }
    }

    private func extractStoreData(from dto: GistDetailDTO, token: String) async throws -> Data {
        guard let file = dto.files[Self.storeFileName] else {
            throw GistSyncError.missingStoreFileInGist
        }
        if file.truncated == true, let rawURLString = file.rawURL, let rawURL = URL(string: rawURLString) {
            guard GistRedirectDelegate.isTrusted(rawURL) else { throw GistSyncError.invalidResponse }
            let req = makeRequest(url: rawURL, method: "GET", token: token)
            let (rawData, response) = try await session.data(for: req, delegate: GistRedirectDelegate())
            guard let http = response as? HTTPURLResponse,
                  let finalURL = http.url, GistRedirectDelegate.isTrusted(finalURL) else {
                throw GistSyncError.invalidResponse
            }
            try validateStatus(http, data: rawData)
            return rawData
        }
        guard let content = file.content, let data = content.data(using: .utf8) else {
            throw GistSyncError.missingStoreFileInGist
        }
        return data
    }
}

private struct CreateGistPayload: Encodable {
    let description: String
    let isPublic: Bool
    let files: [String: GistFileContentPayload]

    enum CodingKeys: String, CodingKey {
        case description
        case isPublic = "public"
        case files
    }
}

private struct UpdateGistPayload: Encodable {
    let files: [String: GistFileContentPayload]
}

private struct GistFileContentPayload: Encodable {
    let content: String
}

private struct GistSummaryDTO: Decodable {
    let id: String
    let description: String?
    let isPublic: Bool?
    let files: [String: GistFileMarkerDTO]

    enum CodingKeys: String, CodingKey {
        case id
        case description
        case isPublic = "public"
        case files
    }
}

private struct GistFileMarkerDTO: Decodable {
    let filename: String?
}

private struct GistDetailDTO: Decodable {
    let id: String
    let updatedAt: String?
    let files: [String: GistFileDetailDTO]

    enum CodingKeys: String, CodingKey {
        case id
        case updatedAt = "updated_at"
        case files
    }
}

private struct GistFileDetailDTO: Decodable {
    let content: String?
    let truncated: Bool?
    let rawURL: String?

    enum CodingKeys: String, CodingKey {
        case content
        case truncated
        case rawURL = "raw_url"
    }
}

private struct GitHubErrorDTO: Decodable {
    let message: String?
}

/// Lưu metadata không nhạy cảm của cấu hình đồng bộ GitHub Gist trong UserDefaults.
public struct GistSyncMetadataStorage: @unchecked Sendable {
    private let userDefaults: UserDefaults
    private let prefix: String

    public init(
        userDefaults: UserDefaults = .standard,
        prefix: String = "HANUStudentDashboard.gistSync"
    ) {
        self.userDefaults = userDefaults
        self.prefix = prefix
    }

    public var gistID: String {
        get { userDefaults.string(forKey: "\(prefix).gistID") ?? "" }
        nonmutating set { userDefaults.set(newValue, forKey: "\(prefix).gistID") }
    }

    public var lastETag: String? {
        get { userDefaults.string(forKey: "\(prefix).etag") }
        nonmutating set { userDefaults.set(newValue, forKey: "\(prefix).etag") }
    }

    public var lastSyncedAt: Date? {
        get { userDefaults.object(forKey: "\(prefix).lastSyncedAt") as? Date }
        nonmutating set { userDefaults.set(newValue, forKey: "\(prefix).lastSyncedAt") }
    }

    public func clear() {
        userDefaults.removeObject(forKey: "\(prefix).gistID")
        userDefaults.removeObject(forKey: "\(prefix).etag")
        userDefaults.removeObject(forKey: "\(prefix).lastSyncedAt")
    }
}
