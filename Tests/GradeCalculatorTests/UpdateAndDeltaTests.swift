import Foundation
import Testing
@testable import GradeCalculatorCore

@Suite struct UpdateAndDeltaTests {
@Test func updateVersionAndSecurity() throws {
    #expect(try #require(AppVersion(parsing: "0.1.9")) < #require(AppVersion(parsing: "0.1.10")))
    #expect(AppVersion(parsing: "v0.1.2", build: 7)?.displayString == "0.1.2 (Build 7)")
    #expect(AppVersion(parsing: "0.2.0-beta.1", build: 8)?.releaseString == "0.2.0-beta.1")
    #expect(AppVersion(parsing: "0.2.0-beta.1", build: 8)?.shortString == "0.2.0")
    #expect(AppVersion(parsing: "0.2.0-beta.1", build: 8)?.displayString == "0.2.0-beta.1 (Build 8)")
    #expect(try #require(AppVersion(parsing: "0.1.2-beta")) < #require(AppVersion(parsing: "0.1.2")))
    #expect(AppVersion(parsing: "0.1.2+abc")?.shortString == "0.1.2")
    #expect(try #require(AppVersion(parsing: "0.1.2-rc.2+abc")) < #require(AppVersion(parsing: "0.1.2-rc.10")))
    #expect(try #require(AppVersion(parsing: "0.1.2-rc.10")) < #require(AppVersion(parsing: "0.1.2")))
    #expect(try #require(AppVersion(parsing: "0.1.2", build: 6)) < #require(AppVersion(parsing: "0.1.2", build: 7)))
    let withoutBuild = try #require(AppVersion(parsing: "0.3.0"))
    let withBuild = try #require(AppVersion(parsing: "0.3.0", build: 12))
    #expect(withoutBuild < withBuild)
    #expect(withoutBuild != withBuild)
    #expect(!withBuild.isNewerRelease(than: withoutBuild))
    #expect(!withoutBuild.isNewerRelease(than: withBuild))
    #expect(UpdateSecurityPolicy.isAllowedDownloadURL(try #require(URL(string: "https://github.com/file"))))
    #expect(UpdateSecurityPolicy.isAllowedDownloadURL(try #require(URL(string: "https://github.com.example.org/file"))) == false)
    #expect(UpdateSecurityPolicy.isSafeRelativePath("../evil") == false)
    #expect(UpdateCrypto.sha256Hex(of: Data("abc".utf8)) == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
}

@Test func ipaSourceURLsAndDeepLinksRespectChannelAndMainBranch() throws {
    let stableSource = "https://raw.githubusercontent.com/hobk-116/hanu-grade-calculator/main/source.json"
    let betaSource = "https://raw.githubusercontent.com/hobk-116/hanu-grade-calculator/main/source-beta.json"
    #expect(AppReleaseConfig.ipaSourceURL(includeBeta: false).absoluteString == stableSource)
    #expect(AppReleaseConfig.ipaSourceURL(includeBeta: true).absoluteString == betaSource)
    #expect(AppReleaseConfig.ipaSourceDeepLinkURL(for: .feather, includeBeta: false).absoluteString == "feather://source/\(stableSource)")
    #expect(AppReleaseConfig.ipaSourceDeepLinkURL(for: .feather, includeBeta: true).absoluteString == "feather://source/\(betaSource)")
    #expect(AppReleaseConfig.ipaSourceDeepLinkURL(for: .altStore, includeBeta: false).absoluteString == "altstore://source?url=\(stableSource)")
    #expect(AppReleaseConfig.ipaSourceDeepLinkURL(for: .altStore, includeBeta: true).absoluteString == "altstore://source?url=\(betaSource)")
    #expect(AppReleaseConfig.ipaSourceDeepLinkURL(for: .sideStore, includeBeta: false).absoluteString == "sidestore://source?url=\(stableSource)")
    #expect(AppReleaseConfig.ipaSourceDeepLinkURL(for: .sideStore, includeBeta: true).absoluteString == "sidestore://source?url=\(betaSource)")
}

@Test func preparedUpdateIdentityRequiresReleaseBuildAndChannel() throws {
    let beta = try #require(AppVersion(parsing: "0.3.0-beta.2", build: 12))
    let identity = PreparedUpdateIdentity(version: beta, includeBetaUpdates: true)
    let url = AppReleaseConfig.releasesPageURL
    func release(_ version: AppVersion) -> ReleaseUpdateInfo {
        ReleaseUpdateInfo(version: version, tagName: "v\(version.releaseString)", title: "", notes: "", releasePageURL: url)
    }
    #expect(identity.matches(release: release(beta), includeBetaUpdates: true))
    #expect(!identity.matches(release: release(beta), includeBetaUpdates: false))
    #expect(!identity.matches(release: nil, includeBetaUpdates: true))
    #expect(!identity.matches(release: release(try #require(AppVersion(parsing: "0.3.0-beta.2", build: 13))), includeBetaUpdates: true))
    #expect(!identity.matches(release: release(try #require(AppVersion(parsing: "0.3.0-beta.2"))), includeBetaUpdates: true))
    #expect(!identity.matches(release: release(try #require(AppVersion(parsing: "0.3.0", build: 12))), includeBetaUpdates: true))
}

@Test func multiVersionChangelogCollection() throws {
    let current = try #require(AppVersion(parsing: "0.1.0"))
    let v010 = ReleaseChangelogBuilder.RawRelease(version: current, title: "0.1.0", notes: "Old")
    let v011 = ReleaseChangelogBuilder.RawRelease(version: try #require(AppVersion(parsing: "0.1.1")), title: "0.1.1", notes: "Patch 1")
    let v012 = ReleaseChangelogBuilder.RawRelease(version: try #require(AppVersion(parsing: "0.1.2")), title: "0.1.2", notes: "Patch 2")
    let v020 = ReleaseChangelogBuilder.RawRelease(version: try #require(AppVersion(parsing: "0.2.0")), title: "0.2.0", notes: "Minor")
    let v100Beta = ReleaseChangelogBuilder.RawRelease(version: try #require(AppVersion(parsing: "1.0.0-beta.1")), title: "1.0.0-beta.1", notes: "Beta", isPrerelease: true)
    let v100 = ReleaseChangelogBuilder.RawRelease(version: try #require(AppVersion(parsing: "1.0.0")), title: "1.0.0", notes: "Major")

    let latestInfo = ReleaseUpdateInfo(
        version: v100.version,
        tagName: "v1.0.0",
        title: "1.0.0",
        notes: "Major manifest notes",
        releasePageURL: try #require(URL(string: "https://github.com/hobk-116/hanu-grade-calculator/releases/tag/v1.0.0"))
    )

    let entries = ReleaseChangelogBuilder.collectEntries(
        currentVersion: current,
        latestInfo: latestInfo,
        candidates: [v010, v011, v012, v020, v100Beta, v100]
    )

    #expect(entries.map(\.version.shortString) == ["1.0.0", "0.2.0", "0.1.2", "0.1.1"])
    #expect(entries.map(\.kind) == [.major, .minor, .patch, .patch])
    #expect(entries.first?.notes == "Major manifest notes")
}

@Test @MainActor func currentSemesterSelection() throws {
    let start = Date(timeIntervalSince1970: 1_800_000_000)
    let old = Semester(name: "Cũ", academicYear: "2026", startDate: start.addingTimeInterval(-500_000), endDate: start.addingTimeInterval(500_000))
    let recent = Semester(name: "Mới", academicYear: "2026", startDate: start.addingTimeInterval(-100_000), endDate: start.addingTimeInterval(500_000))
    let tempURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: tempURL) }
    let suite = UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let store = GradeStore(storageURL: tempURL, bookmarkDefaults: defaults)
    store.data.semesters = [old, recent]
    #expect(store.currentSemester(referenceDate: start)?.id == recent.id)
    #expect(store.currentSemester(referenceDate: start, preferredID: old.id)?.id == old.id)
    #expect(recent.contains(date: start))
    #expect(recent.formattedDateRange != nil)
}

private actor StubUpdateClient: UpdateRemoteClient {
    var results: [RemoteReleaseFetchResult]
    var calls: [String?] = []
    init(_ results: [RemoteReleaseFetchResult]) { self.results = results }
    func fetchLatestRelease(etag: String?) async throws -> RemoteReleaseFetchResult {
        calls.append(etag)
        return results.removeFirst()
    }
}

private actor DelayedChannelClient: UpdateRemoteClient {
    private var waiting: CheckedContinuation<RemoteReleaseFetchResult, Never>?
    private(set) var channels: [Bool] = []
    func fetchLatestRelease(etag: String?) async throws -> RemoteReleaseFetchResult {
        try await fetchLatestRelease(etag: etag, includePrereleases: false)
    }
    func fetchLatestRelease(etag: String?, includePrereleases: Bool) async throws -> RemoteReleaseFetchResult {
        channels.append(includePrereleases)
        if channels.count == 1 {
            return await withCheckedContinuation { waiting = $0 }
        }
        return .notModified
    }
    func ready() -> Bool { waiting != nil }
    func finish(_ result: RemoteReleaseFetchResult) { waiting?.resume(returning: result); waiting = nil }
}

@Test(arguments: [false, true], [false, true])
@MainActor func changingChannelInvalidatesInFlightCheck(initial: Bool, oldResponseIsNotModified: Bool) async throws {
    let suite = UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let client = DelayedChannelClient()
    let current = try #require(AppVersion(parsing: "0.1.0"))
    let checker = AppUpdateChecker(userDefaults: defaults, client: client, currentVersion: current)
    checker.includeBetaUpdates = initial
    let task = Task { await checker.checkForUpdates(manual: true) }
    let deadline = ContinuousClock.now + .seconds(5)
    while !(await client.ready()) {
        guard ContinuousClock.now < deadline else {
            task.cancel()
            await client.finish(.notModified)
            Issue.record("Update check did not reach the client")
            return
        }
        await Task.yield()
    }
    checker.includeBetaUpdates = !initial
    let release = ReleaseUpdateInfo(version: try #require(AppVersion(parsing: "1.0.0-beta.1")), tagName: "v1.0.0-beta.1", title: "Beta", notes: "", releasePageURL: AppReleaseConfig.releasesPageURL)
    await client.finish(oldResponseIsNotModified ? .notModified : .fetched(release, etag: "old"))
    await task.value
    #expect(checker.state == .idle)
    #expect(checker.lastCheckedAt == nil)
    #expect(defaults.string(forKey: "HANUStudentDashboard.updates.etag") == nil)
    await checker.checkForUpdates(manual: false)
    #expect(await client.channels == [initial, !initial, !initial])
}

private struct FailingUpdateClient: UpdateRemoteClient {
    let error: UpdateCheckError
    func fetchLatestRelease(etag: String?) async throws -> RemoteReleaseFetchResult {
        throw error
    }
}

@Test(arguments: [UpdateCheckError.rateLimited, .offline])
@MainActor func manualUpdateFailuresAreNotUpToDate(error: UpdateCheckError) async throws {
        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let checker = AppUpdateChecker(userDefaults: defaults, client: FailingUpdateClient(error: error))
        await checker.checkForUpdates(manual: true)
        guard case .failed(let message) = checker.state else {
            Issue.record("Kiểm tra thủ công phải báo lỗi.")
            return
        }
        #expect(message == error.localizedDescription)
}

@Test @MainActor func updateCheckerRetriesAndThrottles() async throws {
    let version = try #require(AppVersion(parsing: "0.1.3"))
    let release = ReleaseUpdateInfo(version: version, tagName: "v0.1.3", title: "Bản mới", notes: "", releasePageURL: AppReleaseConfig.releasesPageURL)
    let client = StubUpdateClient([.notModified, .fetched(release, etag: "abc"), .fetched(release, etag: "abc")])
    let suite = UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let checker = AppUpdateChecker(userDefaults: defaults, client: client, currentVersion: try #require(AppVersion(parsing: "0.1.2")), now: { Date(timeIntervalSince1970: 100_000) })
    await checker.checkForUpdates(manual: true)
    #expect(checker.hasUnignoredUpdate)
    checker.skipVersion("0.1.3")
    #expect(checker.hasUnignoredUpdate == false)
    await checker.checkForUpdates(manual: false)
    #expect(await client.calls.count == 2)
    await checker.checkForUpdates(manual: true)
    #expect(await client.calls.count == 3)
}

private final class ReleaseURLProtocol: URLProtocol, @unchecked Sendable {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var releaseData = Data()
    nonisolated(unsafe) private static var manifestData = Data()
    nonisolated(unsafe) private static var manifestAccept: String?
    nonisolated(unsafe) private static var manifestFails = false

    static func configure(release: Data, manifest: Data, failManifest: Bool = false) {
        lock.lock()
        defer { lock.unlock() }
        releaseData = release
        manifestData = manifest
        manifestAccept = nil
        manifestFails = failManifest
    }

    static func acceptHeader() -> String? {
        lock.lock()
        defer { lock.unlock() }
        return manifestAccept
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        guard let url = request.url,
              let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: ["ETag": "abc"]) else {
            client?.urlProtocol(self, didFailWithError: URLError(.badURL))
            return
        }
        Self.lock.lock()
        let isManifest = url.lastPathComponent == "update-manifest.json"
        let data = isManifest ? Self.manifestData : Self.releaseData
        let fails = isManifest && Self.manifestFails
        if isManifest { Self.manifestAccept = request.value(forHTTPHeaderField: "Accept") }
        Self.lock.unlock()
        if fails {
            client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet))
            return
        }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

@Test func githubReleaseManifestAndInference() async throws {
    let base = "https://github.com/hobk-116/hanu-grade-calculator/releases/download/v0.1.3/"
    let full = "HANUStudentDashboard-0.1.3-macOS.zip"
    let delta = "HANUStudentDashboard-0.1.2-to-0.1.3-macOS.delta.zip"
    let ipa = "HANUStudentDashboard-0.1.3.ipa"
    let digest = String(repeating: "a", count: 64)
    func asset(_ name: String) -> [String: Any] {
        ["name": name, "browser_download_url": base + name, "size": 123, "digest": "sha256:" + digest]
    }
    let release: [String: Any] = [
        "tag_name": "v0.1.3", "name": "Bản mới", "body": "Ghi chú",
        "html_url": AppReleaseConfig.releasesPageURL.absoluteString,
        "draft": false, "prerelease": false,
        "assets": [asset(delta), asset(full), asset(ipa), asset("update-manifest.json")]
    ]
    let artifact: (String) -> [String: Any] = { ["filename": $0, "url": base + $0, "size": 123] }
    var deltaArtifact = artifact(delta)
    deltaArtifact["fromVersion"] = "0.1.2"
    deltaArtifact["fromBuild"] = 6
    var manifest: [String: Any] = [
        "schemaVersion": 1, "version": "0.1.3", "build": 8,
        "releasePageURL": AppReleaseConfig.releasesPageURL.absoluteString,
        "macOS": ["fullArchive": artifact(full), "deltas": [deltaArtifact]],
        "iOS": ["ipa": artifact(ipa)]
    ]
    let releaseData = try JSONSerialization.data(withJSONObject: release)
    let configuration = URLSessionConfiguration.ephemeral
    configuration.protocolClasses = [ReleaseURLProtocol.self]
    let session = URLSession(configuration: configuration)
    defer { session.invalidateAndCancel() }
    let client = GitHubReleaseHTTPClient(session: session)
    ReleaseURLProtocol.configure(release: releaseData, manifest: try JSONSerialization.data(withJSONObject: manifest))
    guard case let .fetched(info, _) = try await client.fetchLatestRelease(etag: nil) else {
        Issue.record("Thiếu bản phát hành"); return
    }
    #expect(info.version.shortString == "0.1.3")
    #expect(info.version.build == 8)
    #expect(info.macFullArchive?.filename == full)
    #expect(info.macFullArchive?.sha256 == digest)
    #expect(info.iosIPA?.sha256 == digest)
    #expect(info.macDeltas.first?.sha256 == digest)
    #expect(info.macDeltas.first?.fromBuild == 6)
    #expect(ReleaseURLProtocol.acceptHeader() == "application/json, */*")

    manifest["macOS"] = ["fullArchive": NSNull(), "deltas": []]
    ReleaseURLProtocol.configure(release: releaseData, manifest: try JSONSerialization.data(withJSONObject: manifest))
    guard case let .fetched(preserved, etag) = try await client.fetchLatestRelease(etag: nil) else {
        Issue.record("Thiếu bản phát hành"); return
    }
    #expect(preserved.macFullArchive?.filename == full)
    #expect(etag == "abc")
    ReleaseURLProtocol.configure(release: releaseData, manifest: Data(), failManifest: true)
    guard case let .fetched(_, failedETag) = try await client.fetchLatestRelease(etag: nil) else {
        Issue.record("Thiếu bản phát hành"); return
    }
    #expect(failedETag == nil)

    manifest["version"] = "0.1.4"
    ReleaseURLProtocol.configure(release: releaseData, manifest: try JSONSerialization.data(withJSONObject: manifest))
    guard case let .fetched(inferred, _) = try await client.fetchLatestRelease(etag: nil) else {
        Issue.record("Thiếu bản phát hành dự phòng"); return
    }
    #expect(inferred.version.shortString == "0.1.3")
    #expect(inferred.version.build == nil)
    #expect(inferred.macFullArchive?.filename == full)
    #expect(inferred.macDeltas.count == 1)
    #expect(inferred.macDeltas.first?.fromVersion == "0.1.2")
    #expect(inferred.macDeltas.first?.filename == delta)

    // Các trường hợp chạy tuần tự trong cùng test vì URLProtocol dùng stub chung.
    for (tagVersion, otherVersions) in [
        ("0.1.3-beta.3", ["0.1.3", "0.1.3-beta.2"]),
        ("0.1.3", ["0.1.3-beta.3"])
    ] {
        for manifestVersion in [tagVersion] + otherVersions {
            let matchingDelta = "HANUStudentDashboard-0.1.2-to-\(tagVersion)-macOS.delta.zip"
            let wrongDeltas = otherVersions.map { "HANUStudentDashboard-0.1.2-to-\($0)-macOS.delta.zip" }
            let isBeta = tagVersion.contains("-")
            var betaRelease = release
            betaRelease["prerelease"] = isBeta
            betaRelease["tag_name"] = "v\(tagVersion)"
            betaRelease["assets"] = ([matchingDelta] + wrongDeltas + [full, "update-manifest.json"]).map(asset)
            var betaManifest = manifest
            betaManifest["version"] = manifestVersion
            betaManifest["macOS"] = ["fullArchive": NSNull(), "deltas": []]
            ReleaseURLProtocol.configure(
                release: try JSONSerialization.data(withJSONObject: isBeta ? [betaRelease] as Any : betaRelease as Any),
                manifest: try JSONSerialization.data(withJSONObject: betaManifest)
            )
            guard case let .fetched(result, resultETag) = try await client.fetchLatestRelease(etag: nil, includePrereleases: isBeta) else {
                Issue.record("Thiếu bản phát hành \(tagVersion)"); continue
            }
            #expect(result.version.releaseString == tagVersion)
            if manifestVersion == tagVersion {
                #expect(result.version.build == 8)
                #expect(resultETag == "abc")
            } else {
                #expect(result.version.build == nil)
                #expect(resultETag == nil)
                #expect(result.macDeltas.map(\.filename) == [matchingDelta])
            }
        }
    }
}

#if os(macOS)
@Test func deltaPatchBundleAndErrors() throws {
    let fm = FileManager.default
    let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? fm.removeItem(at: root) }
    let old = root.appendingPathComponent("old.app")
    let new = root.appendingPathComponent("new.app")
    let delta = root.appendingPathComponent("delta")
    try fm.createDirectory(at: delta, withIntermediateDirectories: true)

    func write(_ data: Data, _ path: String, in directory: URL) throws {
        let url = directory.appendingPathComponent(path)
        try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url)
    }
    let plist = try PropertyListSerialization.data(fromPropertyList: [
        "CFBundleIdentifier": AppReleaseConfig.macBundleIdentifier,
        "CFBundleShortVersionString": "0.1.3",
        "CFBundleVersion": "8",
        "CFBundleExecutable": "GradeCalculator"
    ], format: .xml, options: 0)
    let oldBinary = Data("old executable".utf8)
    let newBinary = Data("new executable".utf8)
    let resource = Data("unchanged".utf8)
    let added = Data("added".utf8)
    try write(plist, "Contents/Info.plist", in: old)
    try write(plist, "Contents/Info.plist", in: new)
    try write(resource, "Contents/Resources/shared", in: old)
    try write(resource, "Contents/Resources/shared", in: new)
    try write(oldBinary, "Contents/MacOS/GradeCalculator", in: old)
    try write(newBinary, "Contents/MacOS/GradeCalculator", in: new)
    try write(added, "Contents/Resources/added", in: new)
    try write(Data("removed".utf8), "Contents/Resources/removed", in: old)
    try write(newBinary, "binary", in: delta)
    try write(added, "added", in: delta)
    let hash: (Data) -> String = { UpdateCrypto.sha256Hex(of: $0) }
    let bsdiff = "/opt/homebrew/bin/bsdiff"
    let useBsdiff = fm.isExecutableFile(atPath: bsdiff) && fm.isExecutableFile(atPath: "/usr/bin/bspatch")
    if useBsdiff {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: bsdiff)
        process.arguments = [old.appendingPathComponent("Contents/MacOS/GradeCalculator").path,
                             new.appendingPathComponent("Contents/MacOS/GradeCalculator").path,
                             delta.appendingPathComponent("binary.patch").path]
        try process.run()
        process.waitUntilExit()
        #expect(process.terminationStatus == 0)
    }
    let entries: [DeltaEntry] = [
        .init(relativePath: "Contents/Info.plist", op: .copy, sourceSHA256: hash(plist), targetSHA256: hash(plist)),
        .init(relativePath: "Contents/Resources/shared", op: .copy, sourceSHA256: hash(resource), targetSHA256: hash(resource)),
        .init(relativePath: "Contents/MacOS/GradeCalculator", op: useBsdiff ? .bspatch : .replace,
              patchPath: useBsdiff ? "binary.patch" : nil, payloadPath: useBsdiff ? nil : "binary",
              sourceSHA256: hash(oldBinary), targetSHA256: hash(newBinary), permissions: 0o755),
        .init(relativePath: "Contents/Resources/added", op: .replace, payloadPath: "added", targetSHA256: hash(added))
    ]
    func apply(_ entries: [DeltaEntry], stage: String, bspatchPath: String = "/usr/bin/bspatch") throws -> URL {
        let manifest = DeltaManifest(formatVersion: 1, fromVersion: "0.1.2", toVersion: "0.1.3", appBundleName: "Grade Calculator.app", entries: entries)
        try JSONEncoder().encode(manifest).write(to: delta.appendingPathComponent("delta-manifest.json"))
        let staged = root.appendingPathComponent(stage)
        _ = try MacDeltaPatcher.applyDelta(deltaDirectory: delta, sourceAppURL: old, stagingAppURL: staged, expectedVersion: "0.1.3", bspatchPath: bspatchPath)
        return staged
    }
    let staged = try apply(entries, stage: "staged.app")
    try MacDeltaPatcher.validateAppBundle(at: staged, expectedBundleID: AppReleaseConfig.macBundleIdentifier, expectedBuild: 8)
    #expect(throws: DeltaPatchError.self) {
        try MacDeltaPatcher.validateAppBundle(at: staged, expectedBundleID: AppReleaseConfig.macBundleIdentifier, expectedBuild: 9)
    }
    for entry in entries {
        #expect(try Data(contentsOf: staged.appendingPathComponent(entry.relativePath)) == Data(contentsOf: new.appendingPathComponent(entry.relativePath)))
    }
    let attributes = try fm.attributesOfItem(atPath: staged.appendingPathComponent("Contents/MacOS/GradeCalculator").path)
    #expect((attributes[.posixPermissions] as? NSNumber)?.intValue == 0o755)
    #expect(fm.fileExists(atPath: staged.appendingPathComponent("Contents/Resources/removed").path) == false)
    var invalid = entries
    invalid[0].sourceSHA256 = String(repeating: "0", count: 64)
    do { _ = try apply(invalid, stage: "source.app"); Issue.record("Thiếu lỗi sourceHashMismatch") }
    catch DeltaPatchError.sourceHashMismatch(_) {} catch { Issue.record("Sai lỗi: \(error)") }
    invalid = entries
    invalid[0].targetSHA256 = String(repeating: "0", count: 64)
    do { _ = try apply(invalid, stage: "target.app"); Issue.record("Thiếu lỗi targetHashMismatch") }
    catch DeltaPatchError.targetHashMismatch(_) {} catch { Issue.record("Sai lỗi: \(error)") }
    invalid = entries
    invalid[0].relativePath = "../evil"
    do { _ = try apply(invalid, stage: "unsafe.app"); Issue.record("Thiếu lỗi unsafePath") }
    catch DeltaPatchError.unsafePath("../evil") {} catch { Issue.record("Sai lỗi: \(error)") }
    try write(Data("patch".utf8), "binary.patch", in: delta)
    invalid = [DeltaEntry(relativePath: "Contents/MacOS/GradeCalculator", op: .bspatch, patchPath: "binary.patch", sourceSHA256: hash(oldBinary), targetSHA256: hash(newBinary))]
    do { _ = try apply(invalid, stage: "missing-bspatch.app", bspatchPath: "/no/such/bspatch"); Issue.record("Thiếu lỗi bspatchUnavailable") }
    catch DeltaPatchError.bspatchUnavailable {} catch { Issue.record("Sai lỗi: \(error)") }
}

@Test func zipRejectsSymlinkBeforeExtraction() throws {
    let fm = FileManager.default
    let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try fm.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: root) }
    try fm.createSymbolicLink(atPath: root.appendingPathComponent("link").path, withDestinationPath: "/tmp")
    let zip = root.appendingPathComponent("unsafe.zip")
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
    process.currentDirectoryURL = root
    process.arguments = ["-y", zip.path, "link"]
    try process.run()
    process.waitUntilExit()
    #expect(process.terminationStatus == 0)
    let destination = root.appendingPathComponent("extracted")
    do {
        try MacDeltaPatcher.extractZip(at: zip, to: destination)
        Issue.record("Không từ chối symlink")
    } catch DeltaPatchError.unsafePath(_) {
    } catch {
        Issue.record("Sai lỗi: \(error)")
    }
    #expect(fm.fileExists(atPath: destination.path) == false)
}
#endif

@Test @MainActor func betaChannelDefaultAndChangelogPrereleaseFiltering() async throws {
    final class ChannelCapturingClient: UpdateRemoteClient, @unchecked Sendable {
        var calls: [(etag: String?, includePrereleases: Bool)] = []
        let release: ReleaseUpdateInfo
        init(release: ReleaseUpdateInfo) { self.release = release }
        func fetchLatestRelease(etag: String?) async throws -> RemoteReleaseFetchResult {
            try await fetchLatestRelease(etag: etag, includePrereleases: false)
        }
        func fetchLatestRelease(etag: String?, includePrereleases: Bool) async throws -> RemoteReleaseFetchResult {
            calls.append((etag, includePrereleases))
            return .fetched(release, etag: includePrereleases ? "beta-etag" : "stable-etag")
        }
    }

    let suite = UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }

    let stableCurrent = try #require(AppVersion(parsing: "0.2.3", build: 11))
    let betaCurrent = try #require(AppVersion(parsing: "0.3.0-beta.2", build: 13))
    let betaTarget = try #require(AppVersion(parsing: "0.3.0-beta.3", build: 14))
    let release = ReleaseUpdateInfo(
        version: betaTarget,
        tagName: "v0.3.0-beta.3",
        title: "Beta 3",
        notes: "Beta notes",
        releasePageURL: AppReleaseConfig.releasesPageURL
    )
    let client = ChannelCapturingClient(release: release)

    let stableChecker = AppUpdateChecker(userDefaults: defaults, prefix: "test.stable", client: client, currentVersion: stableCurrent)
    #expect(stableChecker.includeBetaUpdates == false)

    let betaChecker = AppUpdateChecker(userDefaults: defaults, prefix: "test.beta", client: client, currentVersion: betaCurrent)
    #expect(betaChecker.includeBetaUpdates == true)

    await betaChecker.checkForUpdates(manual: true)
    #expect(client.calls.last?.includePrereleases == true)
    #expect(betaChecker.availableRelease?.version == betaTarget)

    betaChecker.includeBetaUpdates = false
    await betaChecker.checkForUpdates(manual: true)
    #expect(client.calls.last?.etag == nil)
    #expect(client.calls.last?.includePrereleases == false)

    let entries = ReleaseChangelogBuilder.collectEntries(
        currentVersion: try #require(AppVersion(parsing: "0.3.0-beta.1")),
        latestInfo: release,
        candidates: [
            .init(version: betaCurrent, title: "Beta 2", notes: "B2", isPrerelease: true),
            .init(version: betaTarget, title: "Beta 3", notes: "B3", isPrerelease: true)
        ],
        includePrereleases: true
    )
    #expect(entries.map(\.version.releaseString) == ["0.3.0-beta.3", "0.3.0-beta.2"])
}

@Test @MainActor func cachedUpdateRestoresOnLaunchAndRefreshesAfterUpgrade() async throws {
    final class TrackingClient: UpdateRemoteClient, @unchecked Sendable {
        var etags: [String?] = []
        let result: RemoteReleaseFetchResult
        init(result: RemoteReleaseFetchResult) { self.result = result }
        func fetchLatestRelease(etag: String?) async throws -> RemoteReleaseFetchResult {
            etags.append(etag)
            return result
        }
    }

    let suite = UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }

    let v012 = try #require(AppVersion(parsing: "0.1.2", build: 6))
    let v013 = try #require(AppVersion(parsing: "0.1.3", build: 7))
    let release013 = ReleaseUpdateInfo(
        version: v013,
        tagName: "v0.1.3",
        title: "0.1.3",
        notes: "New",
        releasePageURL: AppReleaseConfig.releasesPageURL
    )
    let client1 = TrackingClient(result: .fetched(release013, etag: "etag-013"))
    let checker1 = AppUpdateChecker(userDefaults: defaults, client: client1, currentVersion: v012, now: { Date(timeIntervalSince1970: 1_000) })
    await checker1.checkForUpdates(manual: true)
    #expect(checker1.availableRelease == release013)

    let checker2 = AppUpdateChecker(userDefaults: defaults, client: client1, currentVersion: v012, now: { Date(timeIntervalSince1970: 1_005) })
    #expect(checker2.state == .updateAvailable(release013))
    #expect(checker2.hasUnignoredUpdate)

    let client3 = TrackingClient(result: .fetched(release013, etag: "etag-013"))
    let checker3 = AppUpdateChecker(userDefaults: defaults, client: client3, currentVersion: v013, now: { Date(timeIntervalSince1970: 1_010) })
    #expect(checker3.availableRelease == nil)
    #expect(checker3.state == .idle)
    await checker3.checkForUpdates(manual: false)
    #expect(client3.etags == [nil])
    #expect(checker3.state == .upToDate(Date(timeIntervalSince1970: 1_010)))
}

@Test @MainActor func autoCheckCooldownMinIntervalAndConcurrentDeduplication() async throws {
    actor PausedAutoCheckClient: UpdateRemoteClient {
        let release: ReleaseUpdateInfo
        private(set) var calls = 0
        private var startContinuation: CheckedContinuation<Void, Never>?
        private var releaseContinuation: CheckedContinuation<Void, Never>?

        init(release: ReleaseUpdateInfo) { self.release = release }

        func waitUntilStarted() async {
            if releaseContinuation != nil { return }
            await withCheckedContinuation { startContinuation = $0 }
        }

        func complete() {
            releaseContinuation?.resume()
            releaseContinuation = nil
        }

        func fetchLatestRelease(etag: String?) async throws -> RemoteReleaseFetchResult {
            calls += 1
            startContinuation?.resume()
            startContinuation = nil
            await withCheckedContinuation { releaseContinuation = $0 }
            return .fetched(release, etag: "etag-\(calls)")
        }
    }

    let suite = UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }

    var currentTime = Date(timeIntervalSince1970: 10_000)
    let v012 = try #require(AppVersion(parsing: "0.1.2"))
    let v013 = try #require(AppVersion(parsing: "0.1.3"))
    let release = ReleaseUpdateInfo(version: v013, tagName: "v0.1.3", title: "0.1.3", notes: "", releasePageURL: AppReleaseConfig.releasesPageURL)
    let client = PausedAutoCheckClient(release: release)
    let checker = AppUpdateChecker(
        userDefaults: defaults,
        client: client,
        currentVersion: v012,
        now: { currentTime },
        autoCheckInterval: 300
    )

    let firstTask = Task { await checker.checkForUpdates(manual: false) }
    await client.waitUntilStarted()
    await checker.checkForUpdates(manual: false)
    #expect(await client.calls == 1)
    await client.complete()
    await firstTask.value

    currentTime = Date(timeIntervalSince1970: 10_299)
    await checker.checkForUpdates(manual: false)
    #expect(await client.calls == 1)

    currentTime = Date(timeIntervalSince1970: 10_300)
    let secondTask = Task { await checker.checkForUpdates(manual: false) }
    await client.waitUntilStarted()
    await client.complete()
    await secondTask.value
    #expect(await client.calls == 2)

    currentTime = Date(timeIntervalSince1970: 10_360)
    let thirdTask = Task { await checker.checkForUpdates(manual: false, minInterval: 60) }
    await client.waitUntilStarted()
    await client.complete()
    await thirdTask.value
    #expect(await client.calls == 3)
}

@Test @MainActor func rateLimitedAutoCheckBacksOffWhileManualStillRuns() async throws {
    actor CountingFailingClient: UpdateRemoteClient {
        private(set) var calls = 0
        var shouldFail = true
        func setShouldFail(_ value: Bool) { shouldFail = value }
        func fetchLatestRelease(etag: String?) async throws -> RemoteReleaseFetchResult {
            calls += 1
            if shouldFail { throw UpdateCheckError.rateLimited }
            return .fetched(
                ReleaseUpdateInfo(version: AppVersion(major: 0, minor: 1, patch: 3), tagName: "v0.1.3", title: "0.1.3", notes: "", releasePageURL: AppReleaseConfig.releasesPageURL),
                etag: "ok"
            )
        }
    }

    let suite = UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }

    var currentTime = Date(timeIntervalSince1970: 20_000)
    let client = CountingFailingClient()
    let checker = AppUpdateChecker(
        userDefaults: defaults,
        client: client,
        currentVersion: try #require(AppVersion(parsing: "0.1.2")),
        now: { currentTime },
        autoCheckInterval: 300
    )

    await checker.checkForUpdates(manual: false)
    #expect(await client.calls == 1)

    currentTime = Date(timeIntervalSince1970: 20_600)
    await checker.checkForUpdates(manual: false)
    #expect(await client.calls == 1)

    await checker.checkForUpdates(manual: true)
    #expect(await client.calls == 2)
    guard case .failed = checker.state else {
        Issue.record("Kiểm tra thủ công khi rate-limit phải báo lỗi.")
        return
    }

    await client.setShouldFail(false)
    currentTime = Date(timeIntervalSince1970: 20_600 + 900)
    await checker.checkForUpdates(manual: false)
    #expect(await client.calls == 3)
    #expect(checker.hasUnignoredUpdate)
}

private final class ParallelReleaseURLProtocol: URLProtocol, @unchecked Sendable {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var responses: [String: Data] = [:]
    nonisolated(unsafe) private static var capturedCachePolicies: [URLRequest.CachePolicy] = []
    nonisolated(unsafe) private static var capturedTimeouts: [TimeInterval] = []

    static func configure(_ map: [String: Data]) {
        lock.lock()
        defer { lock.unlock() }
        responses = map
        capturedCachePolicies = []
        capturedTimeouts = []
    }

    static func recordedRequests() -> ([URLRequest.CachePolicy], [TimeInterval]) {
        lock.lock()
        defer { lock.unlock() }
        return (capturedCachePolicies, capturedTimeouts)
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        guard let url = request.url,
              let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: ["ETag": "parallel-etag"]) else {
            client?.urlProtocol(self, didFailWithError: URLError(.badURL))
            return
        }
        Self.lock.lock()
        Self.capturedCachePolicies.append(request.cachePolicy)
        Self.capturedTimeouts.append(request.timeoutInterval)
        let data = Self.responses[url.absoluteString]
        Self.lock.unlock()
        guard let data else {
            client?.urlProtocol(self, didFailWithError: URLError(.fileDoesNotExist))
            return
        }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

@Test func stableReleaseLoadsManifestAndChangelogInParallel() async throws {
    let base = "https://github.com/hobk-116/hanu-grade-calculator/releases/download/v99.0.0/"
    let full = "HANUStudentDashboard-99.0.0-macOS.zip"
    let manifestURL = base + "update-manifest.json"
    let digest = String(repeating: "b", count: 64)
    let latestRelease: [String: Any] = [
        "tag_name": "v99.0.0",
        "name": "99.0.0",
        "body": "Latest body",
        "html_url": AppReleaseConfig.releasesPageURL.absoluteString,
        "draft": false,
        "prerelease": false,
        "assets": [
            ["name": full, "browser_download_url": base + full, "size": 456, "digest": "sha256:" + digest],
            ["name": "update-manifest.json", "browser_download_url": manifestURL, "size": 100]
        ]
    ]
    let olderRelease: [String: Any] = [
        "tag_name": "v98.0.0",
        "name": "98.0.0",
        "body": "Older body",
        "html_url": AppReleaseConfig.releasesPageURL.absoluteString,
        "draft": false,
        "prerelease": false,
        "assets": []
    ]
    let manifest: [String: Any] = [
        "schemaVersion": 1,
        "version": "99.0.0",
        "build": 999,
        "releasePageURL": AppReleaseConfig.releasesPageURL.absoluteString,
        "notes": "Manifest notes",
        "macOS": ["fullArchive": ["filename": full, "url": base + full, "size": 456], "deltas": []]
    ]

    ParallelReleaseURLProtocol.configure([
        AppReleaseConfig.latestReleaseAPIURL.absoluteString: try JSONSerialization.data(withJSONObject: latestRelease),
        manifestURL: try JSONSerialization.data(withJSONObject: manifest),
        AppReleaseConfig.releasesAPIURL.absoluteString: try JSONSerialization.data(withJSONObject: [latestRelease, olderRelease])
    ])

    let configuration = URLSessionConfiguration.ephemeral
    configuration.protocolClasses = [ParallelReleaseURLProtocol.self]
    let session = URLSession(configuration: configuration)
    defer { session.invalidateAndCancel() }

    let client = GitHubReleaseHTTPClient(session: session)
    guard case let .fetched(info, etag) = try await client.fetchLatestRelease(etag: nil, includePrereleases: false) else {
        Issue.record("Không lấy được bản phát hành song song")
        return
    }
    #expect(etag == "parallel-etag")
    #expect(info.version.build == 999)
    #expect(info.notes == "Manifest notes")
    #expect(info.changelogEntries.map(\.version.shortString) == ["99.0.0", "98.0.0"])
    let (policies, timeouts) = ParallelReleaseURLProtocol.recordedRequests()
    #expect(policies.count == 3)
    #expect(policies.allSatisfy { $0 == .reloadIgnoringLocalCacheData })
    #expect(timeouts.allSatisfy { $0 == 15 })
}
}
