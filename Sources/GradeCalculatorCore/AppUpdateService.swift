import Foundation
import Observation

public enum UpdateCheckError: LocalizedError, Sendable {
    case offline, rateLimited, noReleaseFound, invalidResponse, disallowedURL
    case serverError(Int, String?)
    public var errorDescription: String? {
        switch self {
        case .offline: return AppLocalization.pick("Không thể kết nối mạng.", "Unable to connect to the network.")
        case .rateLimited: return AppLocalization.pick("GitHub đang giới hạn số lần kiểm tra.", "GitHub rate limit reached for update checks.")
        case .noReleaseFound: return AppLocalization.pick("Không tìm thấy bản phát hành.", "No release found.")
        case .invalidResponse: return AppLocalization.pick("Phản hồi cập nhật không hợp lệ.", "Invalid update response.")
        case .disallowedURL: return AppLocalization.pick("Địa chỉ tải xuống không được phép.", "Download URL is not allowed.")
        case .serverError(let code, let message):
            let suffix = message.map { ": \($0)" } ?? ""
            return AppLocalization.pick("Máy chủ báo lỗi \(code)\(suffix).", "Server returned error \(code)\(suffix).")
        }
    }
}
public enum RemoteReleaseFetchResult: Sendable, Equatable {
    case notModified
    case fetched(ReleaseUpdateInfo, etag: String?)
}
public protocol UpdateRemoteClient: Sendable {
    func fetchLatestRelease(etag: String?) async throws -> RemoteReleaseFetchResult
    func fetchLatestRelease(etag: String?, includePrereleases: Bool) async throws -> RemoteReleaseFetchResult
}

public extension UpdateRemoteClient {
    func fetchLatestRelease(etag: String?, includePrereleases: Bool) async throws -> RemoteReleaseFetchResult {
        try await fetchLatestRelease(etag: etag)
    }
}

private final class AllowedHostRedirectDelegate: NSObject, URLSessionTaskDelegate, Sendable {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                    completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        completionHandler(request.url.map(UpdateSecurityPolicy.isAllowedDownloadURL) == true ? request : nil)
    }
}

public struct GitHubReleaseHTTPClient: UpdateRemoteClient {
    private let session: URLSession
    public init(session: URLSession = .shared) { self.session = session }

    private struct Asset: Decodable {
        let name: String
        let browser_download_url: URL
        let size: Int64
        let digest: String?
        var hash: String? {
            guard let digest, digest.lowercased().hasPrefix("sha256:") else { return nil }
            let hash = String(digest.dropFirst(7))
            return hash.count == 64 && hash.allSatisfy(\.isHexDigit) ? hash.lowercased() : nil
        }
        var artifact: UpdateArtifact { .init(filename: name, url: browser_download_url, size: size, sha256: hash) }
    }
    private struct Release: Decodable {
        let tag_name: String
        let name: String?
        let body: String?
        let html_url: URL
        let published_at: Date?
        let draft: Bool
        let prerelease: Bool
        let assets: [Asset]
    }
    private func request(_ url: URL, etag: String? = nil, accept: String = "application/vnd.github+json") async throws -> (Data, HTTPURLResponse) {
        guard UpdateSecurityPolicy.isAllowedDownloadURL(url) else { throw UpdateCheckError.disallowedURL }
        var request = URLRequest(url: url)
        request.setValue(accept, forHTTPHeaderField: "Accept")
        request.setValue("HANUStudentDashboard/\(AppVersion.current().shortString)", forHTTPHeaderField: "User-Agent")
        if let etag { request.setValue(etag, forHTTPHeaderField: "If-None-Match") }
        do {
            let delegate = AllowedHostRedirectDelegate()
            let (data, response) = try await session.data(for: request, delegate: delegate)
            guard let response = response as? HTTPURLResponse else { throw UpdateCheckError.invalidResponse }
            guard let finalURL = response.url, UpdateSecurityPolicy.isAllowedDownloadURL(finalURL) else { throw UpdateCheckError.disallowedURL }
            switch response.statusCode {
            case 200, 304: return (data, response)
            case 403, 429: throw UpdateCheckError.rateLimited
            case 404: throw UpdateCheckError.noReleaseFound
            default: throw UpdateCheckError.serverError(response.statusCode, nil)
            }
        } catch is CancellationError { throw CancellationError() }
        catch let error as UpdateCheckError { throw error }
        catch { throw UpdateCheckError.offline }
    }
    public func fetchLatestRelease(etag: String? = nil) async throws -> RemoteReleaseFetchResult {
        try await fetchLatestRelease(etag: etag, includePrereleases: false)
    }

    public func fetchLatestRelease(etag: String? = nil, includePrereleases: Bool) async throws -> RemoteReleaseFetchResult {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601

        let targetRelease: Release
        let responseETag: String?
        var cachedReleaseList: [Release]?

        if includePrereleases {
            let (data, response) = try await request(AppReleaseConfig.releasesAPIURL, etag: etag)
            if response.statusCode == 304 { return .notModified }
            guard let list = try? decoder.decode([Release].self, from: data) else {
                throw UpdateCheckError.invalidResponse
            }
            cachedReleaseList = list
            guard let best = list
                .compactMap({ item -> (Release, AppVersion)? in
                    guard !item.draft,
                          let version = AppVersion(parsing: item.tag_name),
                          UpdateSecurityPolicy.isAllowedDownloadURL(item.html_url) else { return nil }
                    return (item, version)
                })
                .max(by: { $0.1 < $1.1 })?.0 else {
                throw UpdateCheckError.noReleaseFound
            }
            targetRelease = best
            responseETag = response.value(forHTTPHeaderField: "ETag")
        } else {
            let (data, response) = try await request(AppReleaseConfig.latestReleaseAPIURL, etag: etag)
            if response.statusCode == 304 { return .notModified }
            guard let release = try? decoder.decode(Release.self, from: data), !release.draft,
                  AppVersion(parsing: release.tag_name) != nil,
                  UpdateSecurityPolicy.isAllowedDownloadURL(release.html_url) else { throw UpdateCheckError.invalidResponse }
            targetRelease = release
            responseETag = response.value(forHTTPHeaderField: "ETag")
        }

        let (info, manifestLoaded) = await buildReleaseInfo(
            from: targetRelease,
            cachedReleaseList: cachedReleaseList,
            includePrereleases: includePrereleases,
            decoder: decoder
        )
        return .fetched(info, etag: manifestLoaded ? responseETag : nil)
    }

    private func buildReleaseInfo(
        from release: Release,
        cachedReleaseList: [Release]?,
        includePrereleases: Bool,
        decoder: JSONDecoder
    ) async -> (ReleaseUpdateInfo, Bool) {
        let version = AppVersion(parsing: release.tag_name)!
        let assets = release.assets.filter { UpdateSecurityPolicy.isAllowedDownloadURL($0.browser_download_url) }
        let full = assets.first { $0.name.hasSuffix("-macOS.zip") && !$0.name.hasSuffix(".delta.zip") }?.artifact
        let ipa = assets.first { $0.name.hasSuffix(".ipa") }?.artifact
        let deltas: [DeltaUpdateArtifact] = assets.compactMap { asset in
            let prefix = "HANUStudentDashboard-"
            let suffix = "-macOS.delta.zip"
            guard asset.name.hasPrefix(prefix), asset.name.hasSuffix(suffix) else { return nil }
            let middle = asset.name.dropFirst(prefix.count).dropLast(suffix.count)
            let parts = middle.components(separatedBy: "-to-")
            guard parts.count == 2, AppVersion(parsing: parts[0]) != nil,
                  AppVersion(parsing: parts[1])?.releaseString == version.releaseString else { return nil }
            return DeltaUpdateArtifact(fromVersion: parts[0], filename: asset.name, url: asset.browser_download_url, size: asset.size, sha256: asset.hash)
        }
        var info = ReleaseUpdateInfo(version: version, tagName: release.tag_name, title: release.name ?? release.tag_name,
                                     notes: release.body ?? "", releasePageURL: release.html_url, publishedAt: release.published_at,
                                     macFullArchive: full, macDeltas: deltas, iosIPA: ipa)
        var manifestLoaded = !release.assets.contains { $0.name == "update-manifest.json" }
        if let asset = assets.first(where: { $0.name == "update-manifest.json" }),
           let (manifestData, _) = try? await request(asset.browser_download_url, accept: "application/json, */*"),
           let manifest = try? decoder.decode(UpdateManifest.self, from: manifestData),
           manifest.schemaVersion == 1,
           let manifestVersion = AppVersion(parsing: manifest.version, build: manifest.build),
           manifestVersion.releaseString == version.releaseString,
           UpdateSecurityPolicy.isAllowedDownloadURL(manifest.releasePageURL),
           [manifest.macOS?.fullArchive?.url, manifest.iOS?.ipa?.url].compactMap({ $0 }).allSatisfy(UpdateSecurityPolicy.isAllowedDownloadURL),
           (manifest.macOS?.deltas ?? []).allSatisfy({ UpdateSecurityPolicy.isAllowedDownloadURL($0.url) }) {
            manifestLoaded = true
            info.version = manifestVersion
            info.releasePageURL = manifest.releasePageURL
            info.notes = manifest.notes ?? info.notes
            info.publishedAt = manifest.publishedAt ?? info.publishedAt
            info.macFullArchive = manifest.macOS?.fullArchive ?? info.macFullArchive
            info.iosIPA = manifest.iOS?.ipa ?? info.iosIPA
            info.macDeltas = manifest.macOS?.deltas ?? info.macDeltas
            if let filename = info.macFullArchive?.filename, info.macFullArchive?.sha256 == nil {
                info.macFullArchive?.sha256 = assets.first { $0.name == filename }?.hash
            }
            if let filename = info.iosIPA?.filename, info.iosIPA?.sha256 == nil {
                info.iosIPA?.sha256 = assets.first { $0.name == filename }?.hash
            }
            for index in info.macDeltas.indices where info.macDeltas[index].sha256 == nil {
                info.macDeltas[index].sha256 = assets.first { $0.name == info.macDeltas[index].filename }?.hash
            }
        }
        let currentVersion = AppVersion.current()
        if info.version.isNewerRelease(than: currentVersion) {
            var releaseList = cachedReleaseList
            if releaseList == nil,
               let (listData, listResponse) = try? await request(AppReleaseConfig.releasesAPIURL),
               listResponse.statusCode == 200 {
                releaseList = try? decoder.decode([Release].self, from: listData)
            }
            let rawReleases: [ReleaseChangelogBuilder.RawRelease] = (releaseList ?? []).compactMap { item in
                guard let v = AppVersion(parsing: item.tag_name) else { return nil }
                return ReleaseChangelogBuilder.RawRelease(
                    version: v,
                    title: item.name ?? item.tag_name,
                    notes: item.body ?? "",
                    publishedAt: item.published_at,
                    isDraft: item.draft,
                    isPrerelease: item.prerelease
                )
            }
            info.changelogEntries = ReleaseChangelogBuilder.collectEntries(
                currentVersion: currentVersion,
                latestInfo: info,
                candidates: rawReleases,
                includePrereleases: includePrereleases
            )
        }
        return (info, manifestLoaded)
    }
}

public enum UpdateCheckState: Equatable, Sendable {
    case idle, checking, upToDate(Date), updateAvailable(ReleaseUpdateInfo), failed(String)
}
@MainActor @Observable public final class AppUpdateChecker {
    public let currentVersion: AppVersion
    public private(set) var state: UpdateCheckState = .idle
    public var autoCheckEnabled: Bool { didSet { defaults.set(autoCheckEnabled, forKey: key("autoCheckEnabled")) } }
    public var includeBetaUpdates: Bool {
        didSet {
            defaults.set(includeBetaUpdates, forKey: key("includeBetaUpdates"))
            if oldValue != includeBetaUpdates {
                checkGeneration += 1
                manualInFlight = false
                state = .idle
                lastCheckedAt = nil
                defaults.removeObject(forKey: key("lastCheckedAt"))
                defaults.removeObject(forKey: key("etag"))
                defaults.removeObject(forKey: key("cachedReleaseData"))
            }
        }
    }
    public private(set) var skippedVersion: String?
    public private(set) var lastCheckedAt: Date?
    public var availableRelease: ReleaseUpdateInfo? {
        if case .updateAvailable(let release) = state { return release }
        return nil
    }
    public var hasUnignoredUpdate: Bool {
        availableRelease.map { $0.version.releaseString != skippedVersion && $0.version.shortString != skippedVersion } ?? false
    }
    private let defaults: UserDefaults
    private let prefix: String
    private let client: any UpdateRemoteClient
    private let now: () -> Date
    private var checkGeneration = 0
    private var manualInFlight = false
    private func key(_ name: String) -> String { "\(prefix).\(name)" }
    public init(userDefaults: UserDefaults = .standard, prefix: String = "HANUStudentDashboard.updates",
                client: any UpdateRemoteClient = GitHubReleaseHTTPClient(), currentVersion: AppVersion = .current(),
                now: @escaping () -> Date = Date.init) {
        self.defaults = userDefaults; self.prefix = prefix; self.client = client; self.currentVersion = currentVersion; self.now = now
        self.autoCheckEnabled = userDefaults.object(forKey: "\(prefix).autoCheckEnabled") as? Bool ?? true
        self.includeBetaUpdates = userDefaults.object(forKey: "\(prefix).includeBetaUpdates") as? Bool ?? currentVersion.isPrerelease
        self.skippedVersion = userDefaults.string(forKey: "\(prefix).skippedVersion")
        self.lastCheckedAt = userDefaults.object(forKey: "\(prefix).lastCheckedAt") as? Date
    }
    public func checkForUpdates(manual: Bool) async {
        if manualInFlight { return }
        if !manual && (!autoCheckEnabled || lastCheckedAt.map({ now().timeIntervalSince($0) < 21_600 }) == true) { return }
        checkGeneration += 1
        let generation = checkGeneration
        let previous = state
        if manual { manualInFlight = true; state = .checking }
        defer { if manual && generation == checkGeneration { manualInFlight = false } }
        do {
            var result = try await client.fetchLatestRelease(
                etag: defaults.string(forKey: key("etag")),
                includePrereleases: includeBetaUpdates
            )
            guard generation == checkGeneration else { return }
            if case .notModified = result {
                if let data = defaults.data(forKey: key("cachedReleaseData")),
                   let release = try? JSONDecoder().decode(ReleaseUpdateInfo.self, from: data) {
                    result = .fetched(release, etag: defaults.string(forKey: key("etag")))
                } else {
                    result = try await client.fetchLatestRelease(etag: nil, includePrereleases: includeBetaUpdates)
                }
            }
            guard generation == checkGeneration else { return }
            guard case .fetched(let release, let etag) = result else { throw UpdateCheckError.invalidResponse }
            defaults.set(try JSONEncoder().encode(release), forKey: key("cachedReleaseData"))
            defaults.set(etag, forKey: key("etag"))
            let checked = now()
            lastCheckedAt = checked
            defaults.set(checked, forKey: key("lastCheckedAt"))
            state = release.version.isNewerRelease(than: currentVersion) ? .updateAvailable(release) : .upToDate(checked)
        } catch {
            guard generation == checkGeneration else { return }
            if manual { state = .failed(error.localizedDescription) }
            else if case .failed = previous { state = .idle }
            else if case .checking = previous { state = .idle }
            else { state = previous }
        }
    }
    public func preferredMacDelta(for release: ReleaseUpdateInfo) -> DeltaUpdateArtifact? {
        let matchesVersion: (DeltaUpdateArtifact) -> Bool = {
            $0.fromVersion == self.currentVersion.releaseString
        }
        if let build = currentVersion.build,
           let exact = release.macDeltas.first(where: { matchesVersion($0) && $0.fromBuild == build }) {
            return exact
        }
        return release.macDeltas.first { matchesVersion($0) && $0.fromBuild == nil }
    }
    public func skipVersion(_ version: String) {
        skippedVersion = version; defaults.set(version, forKey: key("skippedVersion"))
    }
    public func clearSkippedVersion() {
        skippedVersion = nil; defaults.removeObject(forKey: key("skippedVersion"))
    }
}
