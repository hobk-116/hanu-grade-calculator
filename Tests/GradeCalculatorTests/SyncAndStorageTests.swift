import Foundation
import Testing
@testable import GradeCalculatorCore

@Suite("Synced Folder & Storage Tests")
struct SyncAndStorageTests {

    private func makeIsolatedDir(_ label: String) throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("grade_sync_\(label)_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private func makeIsolatedDefaults() -> (defaults: UserDefaults, suiteName: String) {
        let suite = "com.local.gradecalculator.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        return (defaults, suite)
    }

    @Test("Kết nối thư mục đồng bộ trống từ Mac giữ nguyên tệp cục bộ gốc và đồng bộ hai chiều với iPhone")
    @MainActor
    func migrateFromMacAndTwoWaySync() throws {
        let root = try makeIsolatedDir("twoway")
        defer { try? FileManager.default.removeItem(at: root) }

        let macLocalURL = root.appendingPathComponent("mac_local/store.json")
        let iosLocalURL = root.appendingPathComponent("ios_local/store.json")
        let sharedFolder = root.appendingPathComponent("iCloudDrive/GradeCalculator", isDirectory: true)
        try FileManager.default.createDirectory(at: sharedFolder, withIntermediateDirectories: true)

        let (macDefaults, macSuite) = makeIsolatedDefaults()
        let (iosDefaults, iosSuite) = makeIsolatedDefaults()
        defer {
            macDefaults.removePersistentDomain(forName: macSuite)
            iosDefaults.removePersistentDomain(forName: iosSuite)
        }

        // 1. Tạo dữ liệu sẵn có trên Mac gồm 2 kỳ học (giống trường hợp thực tế)
        let macStore = GradeStore(storageURL: macLocalURL, bookmarkDefaults: macDefaults, enableBookmarkRestore: false)
        let sem1 = macStore.addSemester(name: "Fall 2026", academicYear: "2026-2027")
        let sem2 = macStore.addSemester(name: "Spring 2027", academicYear: "2026-2027")
        let stdCourse = try #require(
            macStore.addCourse(
                toSemesterID: sem1.id,
                name: "Cấu trúc dữ liệu",
                code: "INT2203",
                group: "01",
                subGroup: "02",
                hasLecture: true,
                hasPractice: true,
                lectureLecturer: "TS. A",
                lectureRoom: "C802",
                practiceLecturer: "ThS. B",
                practiceRoom: "C402",
                mode: .standard,
                credits: 3
            )
        )
        macStore.updateComponentScore(courseID: stdCourse.id, componentID: stdCourse.components[0].id, score: 9.5)
        let gamifyCourse = try #require(
            macStore.addCourse(
                toSemesterID: sem2.id,
                name: "Thiết kế giao diện",
                code: "INT3110",
                group: "02",
                subGroup: "",
                mode: .gamify,
                credits: 3
            )
        )
        macStore.setGamifyBaseXP(courseID: gamifyCourse.id, xp: 67.5)

        let originalMacLocalBytes = try Data(contentsOf: macLocalURL)

        // 2. Mac kết nối sang thư mục đồng bộ trống -> sao chép sang thư mục chung và giữ nguyên tệp cục bộ gốc
        #expect(macStore.connectSyncedFolder(sharedFolder, persistBookmark: true) == nil)
        #expect(macStore.storageMode.isSynced == true)
        #expect(macStore.pendingSyncConflict == nil)
        #expect(FileManager.default.fileExists(atPath: CoordinatedFileIO.storeURL(in: sharedFolder).path))
        #expect(try Data(contentsOf: macLocalURL) == originalMacLocalBytes)

        // 3. iPhone ban đầu trống, kết nối vào cùng thư mục -> nạp đủ 2 kỳ học ngay lập tức
        let iosStore = GradeStore(storageURL: iosLocalURL, bookmarkDefaults: iosDefaults, enableBookmarkRestore: false)
        #expect(iosStore.data.semesters.isEmpty)
        #expect(iosStore.connectSyncedFolder(sharedFolder, persistBookmark: true) == nil)
        #expect(iosStore.data.semesters.count == 2)
        #expect(iosStore.course(for: gamifyCourse.id)?.totalXP == 67.5)
        #expect(iosStore.course(for: stdCourse.id)?.practiceRoom == "C402")

        // 4. iPhone sửa XP (cộng thêm 12.5 XP) -> Mac gọi reloadFromDiskIfChanged sẽ nhận ngay
        iosStore.selectCourse(id: gamifyCourse.id)
        iosStore.adjustGamifyBaseXP(courseID: gamifyCourse.id, delta: 12.5)
        #expect(iosStore.course(for: gamifyCourse.id)?.totalXP == 80.0)

        macStore.selectCourse(id: stdCourse.id)
        let macReloaded = macStore.reloadFromDiskIfChanged()
        #expect(macReloaded == true)
        #expect(macStore.course(for: gamifyCourse.id)?.totalXP == 80.0)
        // Bảo toàn vùng chọn hiện tại trên Mac nếu môn đó vẫn tồn tại
        #expect(macStore.selectedCourseID == stdCourse.id)
        // Gọi lại lần 2 khi file chưa đổi -> không nạp thừa
        #expect(macStore.reloadFromDiskIfChanged() == false)

        // 5. Mac ngắt kết nối và quay về bản cục bộ gốc -> vẫn giữ nguyên 2 kỳ học ban đầu trên Mac
        #expect(macStore.disconnectSyncedFolder(copySyncedDataToLocal: false) == nil)
        #expect(macStore.storageMode == .localDefault)
        #expect(macStore.data.semesters.count == 2)
        #expect(macStore.course(for: gamifyCourse.id)?.totalXP == 67.5)
    }

    @Test("Phát hiện xung đột khi nối hai bản dữ liệu khác nhau, tạo sao lưu và hỗ trợ đủ 3 phương án giải quyết")
    @MainActor
    func conflictDetectionBackupAndResolution() throws {
        let root = try makeIsolatedDir("conflict")
        defer { try? FileManager.default.removeItem(at: root) }

        let sharedFolder = root.appendingPathComponent("Shared", isDirectory: true)
        try FileManager.default.createDirectory(at: sharedFolder, withIntermediateDirectories: true)

        // Chuẩn bị sẵn 1 kỳ học trong thư mục đồng bộ
        let seedStore = GradeStore(storageURL: CoordinatedFileIO.storeURL(in: sharedFolder), enableBookmarkRestore: false)
        let remoteSem = seedStore.addSemester(name: "Remote Fall", academicYear: "2026-2027")
        _ = seedStore.addCourse(toSemesterID: remoteSem.id, name: "Môn từ iCloud", code: "REM101", group: "", subGroup: "", mode: .standard)

        // Trường hợp 1: Gộp dữ liệu hai bên (mergeBoth)
        let local1URL = root.appendingPathComponent("local1/store.json")
        let store1 = GradeStore(storageURL: local1URL, enableBookmarkRestore: false)
        let localSem = store1.addSemester(name: "Local Spring", academicYear: "2026-2027")
        _ = store1.addCourse(toSemesterID: localSem.id, name: "Môn trên máy", code: "LOC101", group: "", subGroup: "", mode: .standard)

        #expect(store1.connectSyncedFolder(sharedFolder, persistBookmark: false) == nil)
        let conflict1 = try #require(store1.pendingSyncConflict)
        #expect(conflict1.localData.semesters.count == 1)
        #expect(conflict1.remoteData.semesters.count == 1)

        #expect(store1.resolvePendingSyncConflict(.mergeBoth, persistBookmark: false) == nil)
        #expect(store1.pendingSyncConflict == nil)
        #expect(store1.data.semesters.count == 2)
        let sharedBackups = try FileManager.default.contentsOfDirectory(atPath: sharedFolder.path).filter { $0.contains("store.backup-") }
        #expect(sharedBackups.count >= 1)

        // Trường hợp 2: Dùng bản từ thư mục đồng bộ (useRemote)
        let local2URL = root.appendingPathComponent("local2/store.json")
        let store2 = GradeStore(storageURL: local2URL, enableBookmarkRestore: false)
        _ = store2.addSemester(name: "Chỉ có cục bộ", academicYear: "2025-2026")
        #expect(store2.connectSyncedFolder(sharedFolder, persistBookmark: false) == nil)
        #expect(store2.pendingSyncConflict != nil)
        #expect(store2.resolvePendingSyncConflict(.useRemote, persistBookmark: false) == nil)
        #expect(store2.data.semesters.count == 2)
        let local2Backups = try FileManager.default.contentsOfDirectory(atPath: local2URL.deletingLastPathComponent().path).filter { $0.contains("store.backup-") }
        #expect(local2Backups.count == 1)

        // Trường hợp 3: Ghi đè thư mục bằng bản cục bộ (overwriteRemoteWithLocal) kèm sao lưu bản cũ trên thư mục
        let local3URL = root.appendingPathComponent("local3/store.json")
        let store3 = GradeStore(storageURL: local3URL, enableBookmarkRestore: false)
        _ = store3.addSemester(name: "Bản thay thế", academicYear: "2027-2028")
        #expect(store3.connectSyncedFolder(sharedFolder, persistBookmark: false) == nil)
        #expect(store3.pendingSyncConflict != nil)
        #expect(store3.resolvePendingSyncConflict(.overwriteRemoteWithLocal, persistBookmark: false) == nil)
        #expect(store3.data.semesters.map(\.name) == ["Bản thay thế"])
        let sharedBackupsAfterOverwrite = try FileManager.default.contentsOfDirectory(atPath: sharedFolder.path).filter { $0.contains("store.backup-") }
        #expect(sharedBackupsAfterOverwrite.count >= 2)
    }

    @Test("Chống mất dữ liệu khi thiết bị kia ghi trước lúc thiết bị này kịp nạp lại")
    @MainActor
    func preWriteConflictMergeSafety() throws {
        let root = try makeIsolatedDir("prewrite")
        defer { try? FileManager.default.removeItem(at: root) }

        let sharedFolder = root.appendingPathComponent("Shared", isDirectory: true)
        try FileManager.default.createDirectory(at: sharedFolder, withIntermediateDirectories: true)

        let macStore = GradeStore(storageURL: root.appendingPathComponent("mac/store.json"), enableBookmarkRestore: false)
        let sem = macStore.addSemester(name: "Spring 2027", academicYear: "2026-2027")
        #expect(macStore.connectSyncedFolder(sharedFolder, persistBookmark: false) == nil)

        let iosStore = GradeStore(storageURL: root.appendingPathComponent("ios/store.json"), enableBookmarkRestore: false)
        #expect(iosStore.connectSyncedFolder(sharedFolder, persistBookmark: false) == nil)

        // iPhone thêm môn B và ghi xuống đĩa trước
        let courseB = try #require(
            iosStore.addCourse(toSemesterID: sem.id, name: "Môn từ iPhone", code: "IOS201", group: "", subGroup: "", mode: .standard)
        )

        // Mac chưa kịp nạp lại nhưng thêm môn A và lưu -> phải tự phát hiện file trên đĩa đã đổi, tạo bản conflict backup và gộp cả 2 môn
        let courseA = try #require(
            macStore.addCourse(toSemesterID: sem.id, name: "Môn từ Mac", code: "MAC101", group: "", subGroup: "", mode: .standard)
        )

        #expect(macStore.course(for: courseA.id) != nil)
        #expect(macStore.course(for: courseB.id) != nil)
        let conflictFiles = try FileManager.default.contentsOfDirectory(atPath: sharedFolder.path).filter { $0.contains("store.conflict-") }
        #expect(conflictFiles.count == 1)
    }

    @Test("Lưu và khôi phục Security-Scoped Bookmark qua lần khởi chạy mới")
    @MainActor
    func bookmarkPersistenceRoundTrip() throws {
        let root = try makeIsolatedDir("bookmark")
        defer { try? FileManager.default.removeItem(at: root) }

        let sharedFolder = root.appendingPathComponent("GradeSyncVault", isDirectory: true)
        try FileManager.default.createDirectory(at: sharedFolder, withIntermediateDirectories: true)

        let (defaults, suite) = makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }

        let firstLaunch = GradeStore(
            storageURL: root.appendingPathComponent("local/store.json"),
            bookmarkDefaults: defaults,
            enableBookmarkRestore: true
        )
        let sem = firstLaunch.addSemester(name: "Fall 2027", academicYear: "2027-2028")
        _ = firstLaunch.addCourse(toSemesterID: sem.id, name: "Lập trình di động", code: "MOB301", group: "", subGroup: "", mode: .gamify)
        #expect(firstLaunch.connectSyncedFolder(sharedFolder, persistBookmark: true) == nil)

        // Mô phỏng mở lại ứng dụng ở lần chạy sau
        let secondLaunch = GradeStore(
            storageURL: root.appendingPathComponent("local/store.json"),
            bookmarkDefaults: defaults,
            enableBookmarkRestore: true
        )
        #expect(secondLaunch.storageMode.isSynced == true)
        #expect(secondLaunch.storageMode.displayName == "GradeSyncVault")
        #expect(secondLaunch.data.semesters.count == 1)
        #expect(secondLaunch.data.semesters.first?.courses.first?.name == "Lập trình di động")
    }

    @Test("Kết nối đồng bộ bất đồng bộ và nhập trực tiếp tệp store.json không chặn MainActor")
    @MainActor
    func asyncConnectAndDirectImport() async throws {
        let root = try makeIsolatedDir("async_import")
        defer { try? FileManager.default.removeItem(at: root) }

        let sharedFolder = root.appendingPathComponent("Grade Calculator", isDirectory: true)
        try FileManager.default.createDirectory(at: sharedFolder, withIntermediateDirectories: true)

        let macStore = GradeStore(storageURL: root.appendingPathComponent("mac/store.json"), enableBookmarkRestore: false)
        let sem = macStore.addSemester(name: "Fall 2026", academicYear: "2026-2027")
        _ = macStore.addCourse(toSemesterID: sem.id, name: "Mạng máy tính", code: "INT3301", group: "", subGroup: "", mode: .standard)
        #expect(await macStore.connectSyncedFolderAsync(sharedFolder, persistBookmark: false) == nil)

        let iosStore = GradeStore(storageURL: root.appendingPathComponent("ios/store.json"), enableBookmarkRestore: false)
        #expect(await iosStore.connectSyncedFolderAsync(sharedFolder, persistBookmark: false) == nil)
        #expect(iosStore.data.semesters.count == 1)
        #expect(iosStore.data.semesters.first?.courses.first?.name == "Mạng máy tính")

        // Nhập trực tiếp tệp store.json vào một store cục bộ đang có dữ liệu cũ -> tạo sao lưu và nạp dữ liệu mới
        let standaloneURL = root.appendingPathComponent("standalone/store.json")
        let standaloneStore = GradeStore(storageURL: standaloneURL, enableBookmarkRestore: false)
        _ = standaloneStore.addSemester(name: "Kỳ cũ", academicYear: "2025-2026")
        let importErr = await standaloneStore.importStoreFileAsync(from: CoordinatedFileIO.storeURL(in: sharedFolder))
        #expect(importErr == nil)
        #expect(standaloneStore.data.semesters.map(\.name) == ["Fall 2026"])
        let backups = try FileManager.default.contentsOfDirectory(atPath: standaloneURL.deletingLastPathComponent().path).filter { $0.contains("store.backup-") }
        #expect(backups.count == 1)
    }

    @Test("Không ghi đè khi tệp store.json trên iCloud Drive đang ở trạng thái placeholder chưa tải xong")
    @MainActor
    func evictedICloudPlaceholderDoesNotOverwrite() async throws {
        let root = try makeIsolatedDir("icloud_placeholder")
        defer { try? FileManager.default.removeItem(at: root) }

        let sharedFolder = root.appendingPathComponent("Grade Calculator", isDirectory: true)
        try FileManager.default.createDirectory(at: sharedFolder, withIntermediateDirectories: true)

        let placeholderURL = sharedFolder.appendingPathComponent(".store.json.icloud")
        try Data("placeholder".utf8).write(to: placeholderURL)

        let iosStore = GradeStore(storageURL: root.appendingPathComponent("ios/store.json"), enableBookmarkRestore: false)
        _ = iosStore.addSemester(name: "Local Only", academicYear: "2026-2027")

        let err = await iosStore.connectSyncedFolderAsync(sharedFolder, persistBookmark: false)
        #expect(err != nil)
        #expect(iosStore.storageMode == .localDefault)
        #expect(!FileManager.default.fileExists(atPath: CoordinatedFileIO.storeURL(in: sharedFolder).path))
    }

    @Test("Đồng bộ hai chiều qua GitHub Secret Gist: tự tạo, tự tìm Gist, gộp xung đột và giữ kín token")
    @MainActor
    func gitHubGistTwoWaySyncAndMerge() async throws {
        let root = try makeIsolatedDir("gist_sync")
        defer { try? FileManager.default.removeItem(at: root) }

        let remoteServer = InMemoryGistClient()
        let macTokens = InMemoryGistTokenStorage()
        let iosTokens = InMemoryGistTokenStorage()
        let (macDefaults, macSuite) = makeIsolatedDefaults()
        let (iosDefaults, iosSuite) = makeIsolatedDefaults()
        defer {
            macDefaults.removePersistentDomain(forName: macSuite)
            iosDefaults.removePersistentDomain(forName: iosSuite)
        }

        let macURL = root.appendingPathComponent("mac/store.json")
        let iosURL = root.appendingPathComponent("ios/store.json")

        let macStore = GradeStore(
            storageURL: macURL,
            bookmarkDefaults: macDefaults,
            enableBookmarkRestore: false,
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
        #expect(!macStore.gistID.isEmpty)

        // Xác nhận token không bao giờ bị ghi vào store.json hay UserDefaults
        let savedJSON = try String(contentsOf: macURL, encoding: .utf8)
        #expect(!savedJSON.contains(secretToken))
        #expect(macDefaults.dictionaryRepresentation().values.contains { "\($0)".contains(secretToken) } == false)

        // iPhone kết nối chỉ với cùng token (không nhập Gist ID) -> tự tìm đúng Secret Gist và tải dữ liệu về
        let iosStore = GradeStore(
            storageURL: iosURL,
            bookmarkDefaults: iosDefaults,
            enableBookmarkRestore: false,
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
        iosStore.disconnectGistSync()
        #expect(iosStore.isGistSyncConfigured == false)
        #expect(iosTokens.loadToken() == nil)
        #expect(iosStore.data.totalCourseCount == 3)
    }
}

private final class InMemoryGistTokenStorage: GistTokenStorage, @unchecked Sendable {
    private let lock = NSLock()
    private var token: String?

    func saveToken(_ token: String) throws {
        lock.lock()
        defer { lock.unlock() }
        self.token = token
    }

    func loadToken() -> String? {
        lock.lock()
        defer { lock.unlock() }
        return token
    }

    func deleteToken() {
        lock.lock()
        defer { lock.unlock() }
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
