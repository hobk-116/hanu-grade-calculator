import Foundation
import Testing
@testable import GradeCalculatorCore

@Suite("Storage & Gist Sync Tests")
struct SyncAndStorageTests {

    private func makeIsolatedDir(_ label: String) throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("grade_sync_\(label)_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private func makeIsolatedDefaults() throws -> (defaults: UserDefaults, suiteName: String) {
        let suite = "com.local.gradecalculator.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        return (defaults, suite)
    }

    @Test("Nhập trực tiếp tệp store.json tạo sao lưu và nạp dữ liệu mới")
    @MainActor
    func directImportStoreFile() async throws {
        let root = try makeIsolatedDir("async_import")
        defer { try? FileManager.default.removeItem(at: root) }

        let sourceURL = root.appendingPathComponent("source/store.json")
        let sourceStore = GradeStore(storageURL: sourceURL)
        let sem = sourceStore.addSemester(name: "Fall 2026", academicYear: "2026-2027")
        _ = sourceStore.addCourse(toSemesterID: sem.id, name: "Mạng máy tính", code: "INT3301", group: "", subGroup: "", mode: .standard)

        // Nhập trực tiếp tệp store.json vào một store cục bộ đang có dữ liệu cũ -> tạo sao lưu và nạp dữ liệu mới
        let standaloneURL = root.appendingPathComponent("standalone/store.json")
        let standaloneStore = GradeStore(storageURL: standaloneURL)
        _ = standaloneStore.addSemester(name: "Kỳ cũ", academicYear: "2025-2026")
        let importErr = await standaloneStore.importStoreFileAsync(from: sourceURL)
        #expect(importErr == nil)
        #expect(standaloneStore.data.semesters.map(\.name) == ["Fall 2026"])
        let backups = try FileManager.default.contentsOfDirectory(atPath: standaloneURL.deletingLastPathComponent().path).filter { $0.contains("store.backup-") }
        #expect(backups.count == 1)
    }

    @Test("Đồng bộ hai chiều qua GitHub Secret Gist: tự tạo, tự tìm Gist, gộp xung đột và giữ kín token")
    @MainActor
    func gitHubGistTwoWaySyncAndMerge() async throws {
        let root = try makeIsolatedDir("gist_sync")
        defer { try? FileManager.default.removeItem(at: root) }

        let remoteServer = InMemoryGistClient()
        let macTokens = InMemoryGistTokenStorage()
        let iosTokens = InMemoryGistTokenStorage()
        let (macDefaults, macSuite) = try makeIsolatedDefaults()
        let (iosDefaults, iosSuite) = try makeIsolatedDefaults()
        defer {
            macDefaults.removePersistentDomain(forName: macSuite)
            iosDefaults.removePersistentDomain(forName: iosSuite)
        }

        let macURL = root.appendingPathComponent("mac/store.json")
        let iosURL = root.appendingPathComponent("ios/store.json")

        let macStore = GradeStore(
            storageURL: macURL,
            bookmarkDefaults: macDefaults,
            gistTokenStorage: macTokens,
            gistClient: remoteServer
        )
        let sem = macStore.addSemester(name: "Fall 2026", academicYear: "2026-2027")
        let macCourse = try #require(
            macStore.addCourse(toSemesterID: sem.id, name: "Môn trên Mac", code: "MAC101", group: "", subGroup: "", mode: .standard)
        )

        // Mac kết nối chỉ với token -> tự tạo Secret Gist mới
        let secretToken = "ghp_test_secret_token_123456"
        #expect(await macStore.configureAndSyncGist(token: secretToken, gistID: nil) == nil)
        #expect(macStore.isGistSyncConfigured == true)
        #expect(macStore.gistID.isEmpty == false)

        // Xác nhận token không bao giờ bị ghi vào store.json hay UserDefaults
        let savedJSON = try String(contentsOf: macURL, encoding: .utf8)
        #expect(savedJSON.contains(secretToken) == false)
        #expect(macDefaults.dictionaryRepresentation().values.contains { "\($0)".contains(secretToken) } == false)

        // iPhone kết nối chỉ với cùng token (không nhập Gist ID) -> tự tìm đúng Secret Gist và tải dữ liệu về
        let iosStore = GradeStore(
            storageURL: iosURL,
            bookmarkDefaults: iosDefaults,
            gistTokenStorage: iosTokens,
            gistClient: remoteServer
        )
        #expect(await iosStore.configureAndSyncGist(token: secretToken, gistID: "") == nil)
        #expect(iosStore.gistID == macStore.gistID)
        #expect(iosStore.course(for: macCourse.id)?.name == "Môn trên Mac")

        // Hai máy cùng thêm môn khác nhau khi chưa kịp đồng bộ -> sync phải gộp an toàn cả 2 môn
        let iosCourse = try #require(
            iosStore.addCourse(toSemesterID: sem.id, name: "Môn trên iPhone", code: "IOS202", group: "", subGroup: "", mode: .gamify)
        )
        #expect(await iosStore.syncWithGistNow() == nil)

        let secondMacCourse = try #require(
            macStore.addCourse(toSemesterID: sem.id, name: "Môn thêm trên Mac", code: "MAC102", group: "", subGroup: "", mode: .standard)
        )
        #expect(await macStore.syncWithGistNow() == nil)

        #expect(macStore.course(for: macCourse.id) != nil)
        #expect(macStore.course(for: iosCourse.id) != nil)
        #expect(macStore.course(for: secondMacCourse.id) != nil)

        // iPhone kéo lại bản đã gộp -> thấy đủ cả 3 môn
        #expect(await iosStore.syncWithGistNow() == nil)
        #expect(iosStore.course(for: secondMacCourse.id)?.name == "Môn thêm trên Mac")
        #expect(iosStore.data.totalCourseCount == 3)

        // Ngắt kết nối Gist -> xóa token khỏi storage nhưng giữ nguyên dữ liệu trên máy
        #expect(await iosStore.disconnectGistSyncAsync() == nil)
        #expect(iosStore.isGistSyncConfigured == false)
        #expect(await iosTokens.loadToken() == nil)
        #expect(iosStore.data.totalCourseCount == 3)
    }
}

private actor InMemoryGistTokenStorage: GistTokenStorage {
    private var token: String?

    func saveToken(_ token: String) throws {
        self.token = token
    }

    func loadToken() -> String? {
        return token
    }

    func deleteToken() {
        token = nil
    }
}

private actor InMemoryGistClient: GistRemoteClient {
    private var storedGistID: String?
    private var storedContent: Data?
    private var revision: Int = 0

    func findExistingSyncGist(token: String) async throws -> String? {
        storedGistID
    }

    func createSecretGist(storeJSON: Data, token: String) async throws -> GistSnapshot {
        revision += 1
        let id = "mockgist\(revision)"
        storedGistID = id
        storedContent = storeJSON
        return GistSnapshot(gistID: id, contentData: storeJSON, etag: "\"v\(revision)\"", updatedAt: "2026-12-14T16:00:00Z")
    }

    func fetchGist(gistID: String, token: String, ifNoneMatch: String?) async throws -> GistFetchResult {
        guard gistID == storedGistID, let storedContent else {
            throw GistSyncError.gistNotFound
        }
        let currentTag = "\"v\(revision)\""
        if ifNoneMatch == currentTag {
            return .notModified
        }
        return .updated(GistSnapshot(gistID: gistID, contentData: storedContent, etag: currentTag, updatedAt: "2026-12-14T16:00:00Z"))
    }

    func updateGist(gistID: String, storeJSON: Data, token: String) async throws -> GistSnapshot {
        guard gistID == storedGistID else {
            throw GistSyncError.gistNotFound
        }
        revision += 1
        storedContent = storeJSON
        return GistSnapshot(gistID: gistID, contentData: storeJSON, etag: "\"v\(revision)\"", updatedAt: "2026-12-14T16:01:00Z")
    }
}
