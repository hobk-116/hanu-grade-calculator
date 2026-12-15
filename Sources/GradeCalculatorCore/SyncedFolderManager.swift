import Foundation
import os

public enum StorageLocationMode: Equatable, Sendable {
    case localDefault
    case syncedFolder(name: String, folderURL: URL)

    public var isSynced: Bool {
        if case .syncedFolder = self { return true }
        return false
    }

    public var displayName: String {
        switch self {
        case .localDefault:
            return AppLocalization.pick("Lưu cục bộ trên thiết bị", "Saved locally on device")
        case .syncedFolder(let name, _):
            return name
        }
    }

    public var folderURL: URL? {
        switch self {
        case .localDefault:
            return nil
        case .syncedFolder(_, let url):
            return url
        }
    }
}

public enum SyncConflictResolution: Sendable {
    case useRemote
    case overwriteRemoteWithLocal
    case mergeBoth
}

public struct PendingSyncConflict: Equatable, Sendable {
    public let folderURL: URL
    public let folderName: String
    public let localData: AppData
    public let remoteData: AppData

    public init(folderURL: URL, folderName: String, localData: AppData, remoteData: AppData) {
        self.folderURL = folderURL
        self.folderName = folderName
        self.localData = localData
        self.remoteData = remoteData
    }

    public var localSummary: String {
        localData.briefSummary
    }

    public var remoteSummary: String {
        remoteData.briefSummary
    }
}

public extension AppData {
    var isEffectivelyEmpty: Bool {
        semesters.isEmpty && standardPreset == .defaultPreset && gamifyPreset == .defaultPreset
    }

    var totalCourseCount: Int {
        semesters.reduce(0) { $0 + $1.courses.count }
    }

    var briefSummary: String {
        AppLocalization.pick(
            "\(semesters.count) kỳ học, \(totalCourseCount) môn học",
            "\(semesters.count) semesters, \(totalCourseCount) courses"
        )
    }
}

/// Quản lý Security-Scoped Bookmark lưu quyền truy cập thư mục đồng bộ (iCloud Drive / Files).
public struct SyncedFolderBookmarkStorage: @unchecked Sendable {
    private let userDefaults: UserDefaults
    private let bookmarkKey: String
    private let disabledDefaultKey: String

    public init(
        userDefaults: UserDefaults = .standard,
        bookmarkKey: String = "GradeCalculator.syncedFolderBookmark"
    ) {
        self.userDefaults = userDefaults
        self.bookmarkKey = bookmarkKey
        self.disabledDefaultKey = "\(bookmarkKey).disabledDefault"
    }

    public var isDefaultAutoSyncDisabled: Bool {
        get { userDefaults.bool(forKey: disabledDefaultKey) }
        nonmutating set { userDefaults.set(newValue, forKey: disabledDefaultKey) }
    }

    public func hasBookmark() -> Bool {
        userDefaults.data(forKey: bookmarkKey) != nil
    }

    public func saveBookmark(for folderURL: URL) throws {
        #if os(macOS)
        let data: Data
        do {
            data = try folderURL.bookmarkData(
                options: [.withSecurityScope],
                includingResourceValuesForKeys: nil,
                relativeTo: nil
            )
        } catch {
            // Bản macOS chưa bật App Sandbox có thể không hỗ trợ withSecurityScope ở một số đường dẫn.
            data = try folderURL.bookmarkData(
                options: [],
                includingResourceValuesForKeys: nil,
                relativeTo: nil
            )
        }
        userDefaults.set(data, forKey: bookmarkKey)
        #else
        let didStart = folderURL.startAccessingSecurityScopedResource()
        defer {
            if didStart {
                folderURL.stopAccessingSecurityScopedResource()
            }
        }
        let data = try folderURL.bookmarkData(
            options: [],
            includingResourceValuesForKeys: nil,
            relativeTo: nil
        )
        userDefaults.set(data, forKey: bookmarkKey)
        #endif
    }

    public func resolveBookmark() throws -> (url: URL, didStartSecurityScope: Bool)? {
        guard let data = userDefaults.data(forKey: bookmarkKey) else {
            return nil
        }

        var isStale = false
        #if os(macOS)
        let url: URL
        do {
            url = try URL(
                resolvingBookmarkData: data,
                options: [.withSecurityScope],
                relativeTo: nil,
                bookmarkDataIsStale: &isStale
            )
        } catch {
            url = try URL(
                resolvingBookmarkData: data,
                options: [],
                relativeTo: nil,
                bookmarkDataIsStale: &isStale
            )
        }
        let didStart = url.startAccessingSecurityScopedResource()
        if isStale {
            try? saveBookmark(for: url)
        }
        return (url, didStart)
        #else
        let url = try URL(
            resolvingBookmarkData: data,
            options: [],
            relativeTo: nil,
            bookmarkDataIsStale: &isStale
        )
        let didStart = url.startAccessingSecurityScopedResource()
        if isStale {
            if let refreshed = try? url.bookmarkData(
                options: [],
                includingResourceValuesForKeys: nil,
                relativeTo: nil
            ) {
                userDefaults.set(refreshed, forKey: bookmarkKey)
            }
        }
        return (url, didStart)
        #endif
    }

    public func clearBookmark() {
        userDefaults.removeObject(forKey: bookmarkKey)
    }
}

/// Đọc và ghi tệp store.json an toàn bằng NSFileCoordinator, có kích hoạt tải tệp từ iCloud Drive khi cần.
public enum CoordinatedFileIO {
    public static let storeFileName = "store.json"

    public static func storeURL(in folderURL: URL) -> URL {
        folderURL.appendingPathComponent(storeFileName, isDirectory: false)
    }

    public static func ubiquitousPlaceholderURL(for fileURL: URL) -> URL {
        fileURL
            .deletingLastPathComponent()
            .appendingPathComponent(".\(fileURL.lastPathComponent).icloud")
    }

    public static func triggerUbiquitousDownloadIfNeeded(at fileURL: URL) {
        let fm = FileManager.default
        let placeholderURL = ubiquitousPlaceholderURL(for: fileURL)

        if fm.fileExists(atPath: placeholderURL.path) {
            try? fm.startDownloadingUbiquitousItem(at: placeholderURL)
        }

        if let values = try? fileURL.resourceValues(forKeys: [.ubiquitousItemDownloadingStatusKey]),
           values.ubiquitousItemDownloadingStatus != .current {
            try? fm.startDownloadingUbiquitousItem(at: fileURL)
        } else if !fm.fileExists(atPath: fileURL.path) {
            try? fm.startDownloadingUbiquitousItem(at: fileURL)
        }
    }

    public static func coordinatedRead(
        at fileURL: URL,
        presenter: NSFilePresenter? = nil
    ) throws -> Data? {
        triggerUbiquitousDownloadIfNeeded(at: fileURL)

        var coordError: NSError?
        var innerError: Error?
        var resultData: Data?

        let coordinator = NSFileCoordinator(filePresenter: presenter)
        coordinator.coordinate(readingItemAt: fileURL, options: [], error: &coordError) { coordinatedURL in
            guard FileManager.default.fileExists(atPath: coordinatedURL.path) else {
                let placeholder = ubiquitousPlaceholderURL(for: coordinatedURL)
                if FileManager.default.fileExists(atPath: placeholder.path) {
                    innerError = NSError(
                        domain: "GradeCalculator.Sync",
                        code: 1001,
                        userInfo: [
                            NSLocalizedDescriptionKey: AppLocalization.pick(
                                "Tệp store.json trên iCloud Drive chưa tải xong về thiết bị. Hãy chờ tải xong rồi thử lại.",
                                "store.json on iCloud Drive has not finished downloading. Please wait and try again."
                            )
                        ]
                    )
                } else {
                    resultData = nil
                }
                return
            }
            do {
                resultData = try Data(contentsOf: coordinatedURL)
            } catch {
                innerError = error
            }
        }

        if let coordError { throw coordError }
        if let innerError { throw innerError }
        return resultData
    }

    public static func coordinatedWrite(
        _ data: Data,
        to fileURL: URL,
        presenter: NSFilePresenter? = nil
    ) throws {
        let folder = fileURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

        var coordError: NSError?
        var innerError: Error?

        let coordinator = NSFileCoordinator(filePresenter: presenter)
        coordinator.coordinate(writingItemAt: fileURL, options: .forReplacing, error: &coordError) { coordinatedURL in
            do {
                try data.write(to: coordinatedURL, options: .atomic)
            } catch {
                innerError = error
            }
        }

        if let coordError { throw coordError }
        if let innerError { throw innerError }
    }

    public static func coordinatedReadModifyWrite(
        at fileURL: URL,
        presenter: NSFilePresenter? = nil,
        transform: (Data?) throws -> Data
    ) throws -> Data {
        let folder = fileURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

        var coordError: NSError?
        var innerError: Error?
        var writtenData = Data()

        let coordinator = NSFileCoordinator(filePresenter: presenter)
        coordinator.coordinate(writingItemAt: fileURL, options: .forReplacing, error: &coordError) { coordinatedURL in
            do {
                let existing: Data?
                if FileManager.default.fileExists(atPath: coordinatedURL.path) {
                    existing = try Data(contentsOf: coordinatedURL)
                } else if FileManager.default.fileExists(atPath: ubiquitousPlaceholderURL(for: coordinatedURL).path) {
                    throw NSError(
                        domain: "GradeCalculator.Sync",
                        code: 1002,
                        userInfo: [
                            NSLocalizedDescriptionKey: AppLocalization.pick(
                                "Tệp store.json trên iCloud Drive chưa tải xong nên tạm dừng ghi để tránh mất dữ liệu.",
                                "store.json on iCloud Drive has not finished downloading; writing paused to prevent data loss."
                            )
                        ]
                    )
                } else {
                    existing = nil
                }
                let output = try transform(existing)
                try output.write(to: coordinatedURL, options: .atomic)
                writtenData = output
            } catch {
                innerError = error
            }
        }

        if let coordError { throw coordError }
        if let innerError { throw innerError }
        return writtenData
    }

    @discardableResult
    public static func writeBackup(
        data: Data,
        prefix: String,
        in folderURL: URL
    ) -> URL? {
        let timestamp = Int(Date().timeIntervalSince1970)
        let fileName = "store.\(prefix)-\(timestamp)-\(UUID().uuidString.prefix(6)).json"
        let backupURL = folderURL.appendingPathComponent(fileName)
        do {
            try FileManager.default.createDirectory(at: folderURL, withIntermediateDirectories: true)
            try data.write(to: backupURL, options: .atomic)
            return backupURL
        } catch {
            return nil
        }
    }
}

/// Lắng nghe thay đổi tệp store.json trong thư mục đồng bộ từ thiết bị khác.
final class StoreFilePresenter: NSObject, NSFilePresenter, @unchecked Sendable {
    let presentedItemURL: URL?
    let presentedItemOperationQueue: OperationQueue
    private let targetFileName: String
    private let onExternalChange: @Sendable () -> Void

    init(
        folderURL: URL,
        targetFileName: String = CoordinatedFileIO.storeFileName,
        onExternalChange: @escaping @Sendable () -> Void
    ) {
        self.presentedItemURL = folderURL
        self.targetFileName = targetFileName
        self.onExternalChange = onExternalChange

        let queue = OperationQueue()
        queue.name = "com.local.gradecalculator.filepresenter"
        queue.maxConcurrentOperationCount = 1
        self.presentedItemOperationQueue = queue
        super.init()
    }

    func presentedItemDidChange() {
        onExternalChange()
    }

    func presentedSubitemDidChange(at url: URL) {
        let name = url.lastPathComponent
        if name == targetFileName || name == ".\(targetFileName).icloud" {
            onExternalChange()
        }
    }

    func presentedSubitem(at oldURL: URL, didMoveTo newURL: URL) {
        let name = newURL.lastPathComponent
        if name == targetFileName || oldURL.lastPathComponent == targetFileName {
            onExternalChange()
        }
    }
}

/// Quản lý vòng đời quyền security-scoped và NSFilePresenter an toàn với Swift 6 deinit.
final class SyncResourceLease: @unchecked Sendable {
    let folderURL: URL
    private let didStartSecurityScope: Bool
    private struct State {
        var presenter: StoreFilePresenter?
        var isStopped = false
    }
    private let state = OSAllocatedUnfairLock(initialState: State())
    var presenter: StoreFilePresenter? { state.withLock { $0.presenter } }

    init(folderURL: URL, didStartSecurityScope: Bool) {
        self.folderURL = folderURL
        self.didStartSecurityScope = didStartSecurityScope
    }

    func attachPresenter(_ presenter: StoreFilePresenter) {
        state.withLock { state in
            guard !state.isStopped else { return }
            if let previous = state.presenter { NSFileCoordinator.removeFilePresenter(previous) }
            state.presenter = presenter
            NSFileCoordinator.addFilePresenter(presenter)
        }
    }

    func detachPresenter() {
        state.withLock { state in
            if let presenter = state.presenter {
                NSFileCoordinator.removeFilePresenter(presenter)
                state.presenter = nil
            }
        }
    }

    func release() {
        state.withLock { state in
            guard !state.isStopped else { return }
            state.isStopped = true
            if let presenter = state.presenter {
                NSFileCoordinator.removeFilePresenter(presenter)
                state.presenter = nil
            }
            if didStartSecurityScope {
                folderURL.stopAccessingSecurityScopedResource()
            }
        }
    }

    deinit {
        release()
    }
}

/// Gộp dữ liệu hai chiều không làm mất kỳ học hay môn học khi phát sinh xung đột.
public enum AppDataMerger {
    public static func merge(local: AppData, remote: AppData) -> AppData {
        var mergedSemesters = local.semesters

        for remoteSemester in remote.semesters {
            if let existingIndex = mergedSemesters.firstIndex(where: { $0.id == remoteSemester.id }) {
                if mergedSemesters[existingIndex].startDate == nil && mergedSemesters[existingIndex].endDate == nil {
                    mergedSemesters[existingIndex].startDate = remoteSemester.startDate
                    mergedSemesters[existingIndex].endDate = remoteSemester.endDate
                }
                var mergedCourses = mergedSemesters[existingIndex].courses
                for remoteCourse in remoteSemester.courses {
                    if let courseIdx = mergedCourses.firstIndex(where: { $0.id == remoteCourse.id }) {
                        mergedCourses[courseIdx] = pickRicherCourse(
                            local: mergedCourses[courseIdx],
                            remote: remoteCourse
                        )
                    } else {
                        mergedCourses.append(remoteCourse)
                    }
                }
                mergedSemesters[existingIndex].courses = mergedCourses
                if mergedSemesters[existingIndex].academicYear.isEmpty && !remoteSemester.academicYear.isEmpty {
                    mergedSemesters[existingIndex].academicYear = remoteSemester.academicYear
                }
            } else {
                mergedSemesters.append(remoteSemester)
            }
        }

        let standardPreset = (local.standardPreset == .defaultPreset && remote.standardPreset != .defaultPreset)
            ? remote.standardPreset
            : local.standardPreset

        let gamifyPreset = (local.gamifyPreset == .defaultPreset && remote.gamifyPreset != .defaultPreset)
            ? remote.gamifyPreset
            : local.gamifyPreset

        return AppData(
            semesters: mergedSemesters,
            standardPreset: standardPreset,
            gamifyPreset: gamifyPreset
        )
    }

    private static func pickRicherCourse(local: Course, remote: Course) -> Course {
        if local == remote { return local }

        if local.mode == .gamify && remote.mode == .gamify {
            if let localDate = local.lastGamifyXPUpdatedAt, let remoteDate = remote.lastGamifyXPUpdatedAt {
                if remoteDate > localDate { return remote }
                if localDate > remoteDate { return local }
            } else if remote.lastGamifyXPUpdatedAt != nil && local.lastGamifyXPUpdatedAt == nil {
                return remote
            }
        }

        let localScoreCount = local.components.filter { $0.score != nil }.count
        let remoteScoreCount = remote.components.filter { $0.score != nil }.count
        if remoteScoreCount != localScoreCount {
            return remoteScoreCount > localScoreCount ? remote : local
        }

        if remote.totalXP != local.totalXP {
            return remote.totalXP > local.totalXP ? remote : local
        }

        return local
    }
}
