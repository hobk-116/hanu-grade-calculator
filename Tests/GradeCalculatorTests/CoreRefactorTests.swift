import Foundation
import Testing
@testable import GradeCalculatorCore

@Suite struct CoreRefactorTests {
    @Test @MainActor func preferredDeltaAndSkippedPrerelease() async throws {
        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let version = try #require(AppVersion(parsing: "0.2.0-beta.1", build: 8))
        #expect(version.shortString == "0.2.0")
        #expect(version.releaseString == "0.2.0-beta.1")
        #expect(version.displayString == "0.2.0-beta.1 (Build 8)")
        let url = AppReleaseConfig.releasesPageURL
        let deltas = [nil, 6, 7].map {
            DeltaUpdateArtifact(fromVersion: "0.1.2", fromBuild: $0, filename: "\($0 ?? 0)", url: url, size: 1)
        }
        let release = ReleaseUpdateInfo(version: version, tagName: "v0.2.0-beta.1", title: "", notes: "", releasePageURL: url, macDeltas: deltas)
        let client = SingleReleaseClient(release: release)
        let checker = AppUpdateChecker(userDefaults: defaults, client: client, currentVersion: try #require(AppVersion(parsing: "0.1.2", build: 7)))
        #expect(checker.preferredMacDelta(for: release)?.fromBuild == 7)
        await checker.checkForUpdates(manual: true)
        #expect(checker.hasUnignoredUpdate)
        checker.skipVersion(release.version.releaseString)
        #expect(checker.hasUnignoredUpdate == false)
    }

    @Test(arguments: [
        ("https://github.com/x", true), ("https://api.github.com/x", true),
        ("https://objects.githubusercontent.com/x", true),
        ("https://release-assets.githubusercontent.com/x", true),
        ("http://github.com/x", false), ("https://github.com.evil.test/x", false),
        ("https://user@github.com/x", false), ("https://github.com:444/x", false)
    ])
    func downloadURL(item: (String, Bool)) throws {
        let url = try #require(URL(string: item.0))
        #expect(UpdateSecurityPolicy.isAllowedDownloadURL(url) == item.1)
    }

    @Test(arguments: [
        ("Contents/MacOS/app", true), ("../evil", false), ("a/../b", false),
        ("/absolute", false), ("a//b", false), ("a/./b", false), ("a\\b", false), ("", false)
    ])
    func relativePath(item: (String, Bool)) {
        #expect(UpdateSecurityPolicy.isSafeRelativePath(item.0) == item.1)
    }

    @Test @MainActor func sanitizeInvalidNumbers() {
        var course = Course(name: "Môn", components: [
            GradeComponent(name: "nan", weightPercent: .nan, score: .nan),
            GradeComponent(name: "inf", weightPercent: .infinity, score: .infinity),
            GradeComponent(name: "low", weightPercent: -1, score: -2),
            GradeComponent(name: "high", weightPercent: 200, score: 12)
        ])
        course.gamifyBaseXP = -20
        course.gamifyItems = [GamifyXPItem(title: "invalid", xp: -.infinity), GamifyXPItem(title: "negative", xp: -5)]
        let data = AppData(semesters: [Semester(name: "Kỳ", academicYear: "", courses: [course])])
        let clean = GradeStore.sanitizeLoadedData(data).data.semesters[0].courses[0]
        #expect(clean.components.map(\.score) == [nil, nil, 0, 10])
        #expect(clean.components.map(\.weightPercent) == [nil, nil, 0, 100])
        #expect(clean.gamifyBaseXP == 0)
        #expect(clean.gamifyItems.map(\.xp) == [0, 0])
    }

    @Test(arguments: [GradingMode.standard, .custom])
    func mergeKeepsEditedCourse(mode: GradingMode) {
        let id = UUID()
        let semID = UUID()
        let local = Course(id: id, name: "Đã sửa", mode: mode,
                           components: [GradeComponent(name: "Điểm", weightPercent: 100, score: 8)])
        var remote = Course(id: id, name: "Cũ", mode: .gamify, components: [])
        remote.lastGamifyXPUpdatedAt = Date()
        let merged = AppDataMerger.merge(
            local: AppData(semesters: [Semester(id: semID, name: "Kỳ", academicYear: "", courses: [local])]),
            remote: AppData(semesters: [Semester(id: semID, name: "Kỳ", academicYear: "", courses: [remote])]))
        #expect(merged.semesters[0].courses[0].name == "Đã sửa")
        #expect(merged.semesters[0].courses[0].mode == mode)
    }

    @Test func formattingAndDates() {
        #expect(GradeFormatter.formatScore(8.5, locale: AppLanguage.vietnamese.locale) == "8,5")
        #expect(GradeFormatter.formatScore(8.5, locale: AppLanguage.english.locale) == "8.5")
        #expect(GradeFormatter.formatClassSummary(lecturer: " An ", room: " C1 ") == "An (C1)")
        #expect(GradeFormatter.formatClassSummary(lecturer: nil, room: " ") == nil)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let date = Date(timeIntervalSince1970: 1_800_000_000)
        let semester = Semester(name: "Kỳ", academicYear: "", endDate: date)
        #expect(semester.hasEnded(referenceDate: date, calendar: calendar) == false)
        #expect(semester.hasEnded(referenceDate: date.addingTimeInterval(86_400), calendar: calendar))
        var preset = GamifyPreset(tiers: [])
        preset.appendNewTier()
        #expect(preset.tiers.count == 1)
        #expect(preset.tiers[0].minXP == 1)
        preset.appendNewTier()
        #expect(preset.tiers.count == 2)
        #expect(preset.tiers[0].maxXP == 20)
        #expect(preset.tiers[1].minXP == 21)
    }

    @Test func largeXPThreshold() throws {
        let tier = GamifyTierConfig(title: "Lớn", minXP: 0, maxXP: 1_000_000, minGrade: 0, maxGrade: 10, colorHex: "#000000")
        let preset = GamifyPreset(tiers: [tier], passingXP: 0)
        let hint = try #require(GradeCalculatorEngine.calculateGamify(xp: 0, preset: preset).gradeAHint)
        let number = hint
            .replacingOccurrences(of: "Cần ", with: "")
            .replacingOccurrences(of: " exp nữa để đạt A", with: "")
            .replacingOccurrences(of: "Need ", with: "")
            .replacingOccurrences(of: " more XP for A", with: "")
        let xp = try #require(GradeFormatter.parseNumber(number))
        #expect(xp > 800_000)
        #expect(GradeCalculatorEngine.calculateGamify(xp: xp, preset: preset).grade >= 8.5)
        #expect(GradeCalculatorEngine.calculateGamify(xp: xp - 0.1, preset: preset).grade < 8.5)
    }

    @Test @MainActor func manualCheckNotOverwritten() async throws {
        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let version = try #require(AppVersion(parsing: "0.2.0-beta.1", build: 8))
        let release = ReleaseUpdateInfo(version: version, tagName: "v0.2.0-beta.1", title: "", notes: "", releasePageURL: AppReleaseConfig.releasesPageURL)
        let client = PausedReleaseClient(release: release)
        let checker = AppUpdateChecker(userDefaults: defaults, client: client, currentVersion: try #require(AppVersion(parsing: "0.1.2")))
        let task = Task { await checker.checkForUpdates(manual: true) }
        await client.waitUntilStarted()
        await checker.checkForUpdates(manual: false)
        #expect(checker.state == .checking)
        await client.complete()
        await task.value
        #expect(checker.availableRelease == release)
        #expect(await client.calls == 1)
    }

    @Test(arguments: ["304", "401", "403", "404", "429", "untrusted", "insecure"])
    func gistHTTP(caseID: String) async throws {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [GistTestProtocol.self]
        let session = URLSession(configuration: configuration)
        defer { session.invalidateAndCancel() }
        let client = GitHubGistHTTPClient(session: session)
        do {
            let result = try await client.fetchGist(gistID: caseID, token: "test-token", ifNoneMatch: "\"v1\"")
            #expect(caseID == "304")
            #expect(result == .notModified)
        } catch let error as GistSyncError {
            switch (caseID, error) {
            case ("401", .unauthorized), ("403", .forbiddenMissingScope), ("404", .gistNotFound),
                 ("429", .serverError(statusCode: 429, message: _)),
                 ("untrusted", .invalidResponse), ("insecure", .invalidResponse): break
            default: Issue.record("Sai lỗi cho \(caseID): \(error)")
            }
        }
    }

    @Test @MainActor func filtersAndSorting() throws {
        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        let store = GradeStore(storageURL: url, bookmarkDefaults: defaults, enableBookmarkRestore: false)
        let high = Course(name: "Z", components: [GradeComponent(name: "Điểm", weightPercent: 100, score: 9)])
        let low = Course(name: "A", components: [GradeComponent(name: "Điểm", weightPercent: 100, score: 3)])
        let empty = Course(name: "B", components: [GradeComponent(name: "Điểm", weightPercent: 100)])
        let semester = Semester(name: "Kỳ", academicYear: "", courses: [high, low, empty])
        func names(_ filter: CourseFilter, _ order: CourseSortOrder) -> [String] {
            store.filteredAndSortedCourses(in: semester, filter: filter, sortOrder: order).map(\.name)
        }
        #expect(names(.all, .defaultOrder) == ["Z", "A", "B"])
        #expect(names(.all, .scoreDesc) == ["Z", "A", "B"])
        #expect(names(.all, .scoreAsc) == ["B", "A", "Z"])
        #expect(names(.all, .nameAsc) == ["A", "B", "Z"])
        #expect(names(.incomplete, .defaultOrder) == ["B"])
        #expect(names(.needsAttention, .defaultOrder) == ["A"])
        #expect(names(.gradeA, .defaultOrder) == ["Z"])
    }

    @Test @MainActor func deletionAndUndo() throws {
        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        let store = GradeStore(storageURL: url, bookmarkDefaults: defaults, enableBookmarkRestore: false)
        let semester = store.addSemester(name: "Kỳ", academicYear: "")
        let course = try #require(store.addCourse(toSemesterID: semester.id, name: "Môn", code: "", group: "", subGroup: "", mode: .standard))
        store.selectCourse(id: course.id)
        store.deleteCourse(id: course.id)
        #expect(store.course(for: course.id) == nil)
        #expect(store.selectedCourseID == nil)
        #expect(store.selectedSemesterID == semester.id)
        store.undo()
        #expect(store.course(for: course.id) != nil)
        store.selectCourse(id: course.id)
        store.deleteSemester(id: semester.id)
        #expect(store.semester(for: semester.id) == nil)
        #expect(store.selectedCourseID == nil)
        store.undo()
        #expect(store.semester(for: semester.id) != nil)
        #expect(store.course(for: course.id) != nil)
    }

    @Test @MainActor func localizationAndRankSplit() throws {
        let previousLanguage = AppLocalization.currentLanguage
        defer { AppLocalization.currentLanguage = previousLanguage }

        #expect(AppLocalization.systemDefaultLanguage(preferredLanguages: ["vi-VN", "en-US"]) == .vietnamese)
        #expect(AppLocalization.systemDefaultLanguage(preferredLanguages: ["en-US", "vi-VN"]) == .english)
        #expect(AppLocalization.systemDefaultLanguage(preferredLanguages: ["ja-JP"]) == .english)

        let defaultsTiers = GamifyPreset.defaultPreset.tiers
        #expect(defaultsTiers.map { $0.localizedTitle(for: .vietnamese) } == ["Nhựa", "Đồng", "Vàng", "Kim cương", "Tinh anh", "Thách đấu"])
        #expect(defaultsTiers.map { $0.localizedTitle(for: .english) } == ["Plastic", "Bronze", "Gold", "Diamond", "Elite", "Challenger"])

        let customTier = GamifyTierConfig(title: "Huyền thoại", minXP: 200, maxXP: nil, minGrade: 10, maxGrade: 10, colorHex: "#FF0000")
        #expect(customTier.localizedTitle(for: .english) == "Huyền thoại")
        #expect(customTier.localizedTitle(for: .vietnamese) == "Huyền thoại")

        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        #expect(AppLocalization.loadLanguage(from: defaults, preferredLanguages: ["en-US"]) == .english)
        #expect(AppLocalization.loadLanguage(from: defaults, preferredLanguages: ["vi-VN"]) == .vietnamese)

        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        let store = GradeStore(storageURL: url, bookmarkDefaults: defaults, enableBookmarkRestore: false)
        let semester = store.addSemester(name: "Học kỳ 1", academicYear: "2026-2027")
        _ = store.addCourse(toSemesterID: semester.id, name: "Lập trình Swift", code: "INT101", group: "01", subGroup: "01", mode: .standard)
        store.language = .english
        #expect(AppLocalization.loadLanguage(from: defaults) == .english)
        #expect(store.data.semesters.first?.name == "Học kỳ 1")
        #expect(store.data.semesters.first?.courses.first?.name == "Lập trình Swift")
    }
}

private struct SingleReleaseClient: UpdateRemoteClient {
    let release: ReleaseUpdateInfo
    func fetchLatestRelease(etag: String?) async throws -> RemoteReleaseFetchResult {
        .fetched(release, etag: nil)
    }
}

private actor PausedReleaseClient: UpdateRemoteClient {
    let release: ReleaseUpdateInfo
    var calls = 0
    var started: CheckedContinuation<Void, Never>?
    var pending: CheckedContinuation<RemoteReleaseFetchResult, Never>?
    init(release: ReleaseUpdateInfo) { self.release = release }
    func fetchLatestRelease(etag: String?) async throws -> RemoteReleaseFetchResult {
        calls += 1
        return await withCheckedContinuation { continuation in
            pending = continuation
            started?.resume()
            started = nil
        }
    }
    func waitUntilStarted() async {
        if pending != nil { return }
        await withCheckedContinuation { started = $0 }
    }
    func complete() {
        pending?.resume(returning: .fetched(release, etag: nil))
        pending = nil
    }
}

private final class GistTestProtocol: URLProtocol, @unchecked Sendable {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        guard let url = request.url,
              request.value(forHTTPHeaderField: "Authorization") == "Bearer test-token",
              request.value(forHTTPHeaderField: "If-None-Match") == "\"v1\"" else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }
        let key = url.lastPathComponent
        let status = Int(key) ?? 200
        guard let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil) else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }
        let raw = key == "insecure" ? "http://gist.githubusercontent.com/a" : "https://evil.example/a"
        let body = #"{"id":"abc","files":{"store.json":{"truncated":true,"raw_url":"\#(raw)"}}}"#
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}
