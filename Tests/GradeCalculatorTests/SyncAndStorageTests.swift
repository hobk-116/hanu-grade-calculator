import Foundation
import Testing
@testable import GradeCalculatorCore

@Suite("Storage Sync Tests")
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

    @Test("Nhập không vượt khóa bảo vệ dữ liệu")
    @MainActor
    func importRespectsPersistenceLock() async throws {
        let root = try makeIsolatedDir("locked_import")
        let (defaults, suite) = try makeIsolatedDefaults()
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: root)
        }
        let source = GradeStore(storageURL: root.appendingPathComponent("source/store.json"), bookmarkDefaults: defaults)
        _ = source.addSemester(name: "New", academicYear: "2026")
        let target = GradeStore(storageURL: root.appendingPathComponent("target/store.json"), bookmarkDefaults: defaults)
        _ = target.addSemester(name: "Old", academicYear: "2025")
        target.isPersistenceLocked = true
        let error = await target.importStoreFileAsync(from: root.appendingPathComponent("source/store.json"))
        #expect(error != nil)
        #expect(target.isPersistenceLocked)
        #expect(target.data.semesters.map(\.name) == ["Old"])
    }

    @Test("Nhập dừng khi không thể tạo bản sao lưu")
    @MainActor
    func importStopsWhenBackupFails() async throws {
        let root = try makeIsolatedDir("backup_failure")
        let (defaults, suite) = try makeIsolatedDefaults()
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: root)
        }
        let sourceURL = root.appendingPathComponent("source/store.json")
        let source = GradeStore(storageURL: sourceURL, bookmarkDefaults: defaults)
        _ = source.addSemester(name: "New", academicYear: "2026")
        let targetDir = root.appendingPathComponent("target")
        let target = GradeStore(storageURL: targetDir.appendingPathComponent("store.json"), bookmarkDefaults: defaults)
        _ = target.addSemester(name: "Old", academicYear: "2025")
        try FileManager.default.removeItem(at: targetDir)
        try Data("block directory".utf8).write(to: targetDir)
        let error = await target.importStoreFileAsync(from: sourceURL)
        #expect(error != nil)
        #expect(target.data.semesters.map(\.name) == ["Old"])
    }
}
