import Foundation
import Observation

@MainActor
@Observable
public final class GradeStore {
    public var data: AppData {
        didSet { if data != oldValue { mutationGeneration &+= 1 } }
    }
    public var language: AppLanguage {
        didSet {
            guard language != oldValue else { return }
            languageDefaults.set(language.rawValue, forKey: languageKey)
            AppLocalization.currentLanguage = language
        }
    }
    public var selectedCourseID: UUID?
    public var selectedSemesterID: UUID?
    public var storageWarning: String?
    public internal(set) var isPersistenceLocked: Bool = false

    public internal(set) var storageMode: StorageLocationMode
    public internal(set) var lastSyncedAt: Date?
    public internal(set) var syncStatusMessage: String?
    public var pendingSyncConflict: PendingSyncConflict?

    public internal(set) var gistID: String = ""
    public internal(set) var isGistSyncConfigured: Bool = false
    public internal(set) var isGistSyncing: Bool = false
    public internal(set) var gistLastSyncedAt: Date?
    public internal(set) var gistStatusMessage: String?

    public var activeStorageURL: URL { storageURL }

    var undoStack: [AppData] = []
    private let maxUndoCount = 30
    public var canUndo: Bool { !undoStack.isEmpty }

    let localDefaultURL: URL
    var storageURL: URL
    let bookmarkStorage: SyncedFolderBookmarkStorage
    let gistMetadata: GistSyncMetadataStorage
    let gistTokenStorage: any GistTokenStorage
    let gistClient: any GistRemoteClient
    let languageDefaults: UserDefaults
    let languageKey: String
    let encoder: JSONEncoder
    let decoder: JSONDecoder

    var activeLease: SyncResourceLease?
    var stagedConflictLease: SyncResourceLease?
    var lastKnownDiskData: Data?
    var lastSyncedGistData: Data?
    var reloadDebounceTask: Task<Void, Never>?
    var gistPushDebounceTask: Task<Void, Never>?
    var mutationGeneration: UInt64 = 0
    var gistGeneration: UInt64 = 0
    var isGistDisconnecting = false

    public func L(_ vietnamese: String, _ english: String) -> String {
        language.pick(vietnamese, english)
    }

    public init(
        storageURL: URL? = nil,
        bookmarkDefaults: UserDefaults = .standard,
        bookmarkKey: String = "GradeCalculator.syncedFolderBookmark",
        enableBookmarkRestore: Bool? = nil,
        gistTokenStorage: any GistTokenStorage = KeychainGistTokenStorage(),
        gistClient: any GistRemoteClient = GitHubGistHTTPClient(),
        gistMetadataPrefix: String = "GradeCalculator.gistSync",
        languageKey: String = AppLocalization.defaultDefaultsKey
    ) {
        self.languageDefaults = bookmarkDefaults
        self.languageKey = languageKey
        let initialLanguage = AppLocalization.loadLanguage(from: bookmarkDefaults, key: languageKey)
        self.language = initialLanguage
        AppLocalization.currentLanguage = initialLanguage

        let defaultLocal = storageURL ?? Self.defaultStorageURL()
        self.localDefaultURL = defaultLocal
        self.bookmarkStorage = SyncedFolderBookmarkStorage(
            userDefaults: bookmarkDefaults,
            bookmarkKey: bookmarkKey
        )
        self.gistMetadata = GistSyncMetadataStorage(
            userDefaults: bookmarkDefaults,
            prefix: gistMetadataPrefix
        )
        self.gistTokenStorage = gistTokenStorage
        self.gistClient = gistClient

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        self.encoder = encoder
        self.decoder = JSONDecoder()

        let shouldRestoreBookmark = enableBookmarkRestore ?? (storageURL == nil)
        var resolvedURL = defaultLocal
        var resolvedMode: StorageLocationMode = .localDefault
        var initialLease: SyncResourceLease?
        var startupWarning: String?

        if shouldRestoreBookmark, bookmarkStorage.hasBookmark() {
            do {
                if let resolved = try bookmarkStorage.resolveBookmark() {
                    let folderURL = resolved.url
                    let lease = SyncResourceLease(
                        folderURL: folderURL,
                        didStartSecurityScope: resolved.didStartSecurityScope
                    )
                    let fileURL = CoordinatedFileIO.storeURL(in: folderURL)
                    resolvedURL = fileURL
                    resolvedMode = .syncedFolder(name: folderURL.lastPathComponent, folderURL: folderURL)
                    initialLease = lease
                }
            } catch {
                startupWarning = initialLanguage.pick(
                    "Không thể mở lại thư mục đồng bộ trước đó (\(error.localizedDescription)). Đang tạm dùng dữ liệu cục bộ.",
                    "Could not reopen the previous sync folder (\(error.localizedDescription)). Temporarily using local data."
                )
            }
        }

        self.storageURL = resolvedURL
        self.storageMode = resolvedMode
        self.activeLease = initialLease

        let loadResult = Self.loadData(from: resolvedURL, decoder: decoder, presenter: nil)
        self.data = loadResult.data
        self.lastKnownDiskData = loadResult.rawData
        self.storageWarning = [startupWarning, loadResult.warning]
            .compactMap { $0 }
            .joined(separator: " ")
            .nilIfEmpty
        self.isPersistenceLocked = loadResult.lockPersistence
        self.lastSyncedAt = resolvedMode.isSynced ? Date() : nil
        let initialSemester = Self.resolveCurrentSemester(in: loadResult.data.semesters, referenceDate: Date(), preferredID: nil, calendar: .current)
        self.selectedSemesterID = initialSemester?.id
        self.selectedCourseID = nil

        let savedGistID = gistMetadata.gistID.trimmingCharacters(in: .whitespacesAndNewlines)
        if !savedGistID.isEmpty {
            self.gistID = savedGistID
            self.gistLastSyncedAt = gistMetadata.lastSyncedAt
            self.lastSyncedGistData = loadResult.rawData
        }

        if case .syncedFolder(_, let folderURL) = resolvedMode {
            startMonitoring(folderURL: folderURL)
        } else if storageURL == nil,
                  shouldRestoreBookmark,
                  !bookmarkStorage.isDefaultAutoSyncDisabled,
                  let defaultFolder = Self.defaultMacICloudDriveFolderURL() {
            if !FileManager.default.fileExists(atPath: defaultFolder.path) {
                try? FileManager.default.createDirectory(at: defaultFolder, withIntermediateDirectories: true)
            }
            if FileManager.default.fileExists(atPath: defaultFolder.path) {
                _ = connectSyncedFolder(defaultFolder, persistBookmark: true)
            }
        }
    }

    public static func defaultMacICloudDriveFolderURL() -> URL? {
        #if os(macOS)
        let cloudDocs = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs", isDirectory: true)
        guard FileManager.default.fileExists(atPath: cloudDocs.path) else { return nil }
        return cloudDocs.appendingPathComponent("Grade Calculator", isDirectory: true)
        #else
        return nil
        #endif
    }

    public static func defaultStorageURL() -> URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        return appSupport
            .appendingPathComponent("GradeCalculator", isDirectory: true)
            .appendingPathComponent("store.json")
    }

    static func loadData(
        from url: URL,
        decoder: JSONDecoder,
        presenter: NSFilePresenter?
    ) -> (data: AppData, rawData: Data?, warning: String?, lockPersistence: Bool) {
        do {
            guard let raw = try CoordinatedFileIO.coordinatedRead(at: url, presenter: presenter) else {
                return (AppData(), nil, nil, false)
            }
            let decoded = try decoder.decode(AppData.self, from: raw)
            let sanitized = sanitizeLoadedData(decoded)
            return (sanitized.data, raw, sanitized.warning, false)
        } catch {
            guard FileManager.default.fileExists(atPath: url.path) else {
                return (
                    AppData(),
                    nil,
                    AppLocalization.pick(
                        "Không thể truy cập tệp dữ liệu: \(error.localizedDescription)",
                        "Could not access data file: \(error.localizedDescription)"
                    ),
                    true
                )
            }
            // Chỉ mở khóa ghi khi sao lưu được bản gốc; nếu sao lưu lỗi, khóa ghi để không mất dữ liệu gốc.
            let timestamp = Int(Date().timeIntervalSince1970)
            let backupURL = url.deletingLastPathComponent()
                .appendingPathComponent("store.corrupt-\(timestamp)-\(UUID().uuidString.prefix(6)).json")
            do {
                try FileManager.default.copyItem(at: url, to: backupURL)
                return (
                    AppData(),
                    nil,
                    AppLocalization.pick(
                        "Không đọc được dữ liệu cũ. Đã sao lưu bản gốc tại \(backupURL.lastPathComponent).",
                        "Could not read old data. Original backup saved at \(backupURL.lastPathComponent)."
                    ),
                    false
                )
            } catch {
                return (
                    AppData(),
                    nil,
                    AppLocalization.pick(
                        "Không đọc được dữ liệu cũ và không thể sao lưu bản gốc (\(error.localizedDescription)). Đã tạm khóa tự động ghi đè để bảo vệ dữ liệu.",
                        "Could not read old data or back up the original file (\(error.localizedDescription)). Auto-save has been locked to protect your data."
                    ),
                    true
                )
            }
        }
    }

    @discardableResult
    public func save() -> String? {
        save(triggerGistPush: true)
    }

    @discardableResult
    func save(triggerGistPush: Bool) -> String? {
        guard !isPersistenceLocked else {
            return L(
                "Đang tạm khóa ghi đè để bảo vệ tệp dữ liệu gốc bị lỗi.",
                "Overwriting is locked to protect the corrupted original data file."
            )
        }
        do {
            let currentData = data
            let previousDiskData = lastKnownDiskData
            let isSynced = storageMode.isSynced
            let folder = storageURL.deletingLastPathComponent()
            let encoder = self.encoder
            let decoder = self.decoder

            var mergedReplacement: AppData?
            var didConflictMerge = false

            let writtenData: Data
            if isSynced {
                writtenData = try CoordinatedFileIO.coordinatedReadModifyWrite(
                    at: storageURL,
                    presenter: activeLease?.presenter
                ) { existingDiskData in
                    if let existingDiskData,
                       let previousDiskData,
                       existingDiskData != previousDiskData,
                       let decodedRemote = try? decoder.decode(AppData.self, from: existingDiskData) {
                        let sanitizedRemote = Self.sanitizeLoadedData(decodedRemote).data
                        if sanitizedRemote != currentData {
                            _ = CoordinatedFileIO.writeBackup(
                                data: existingDiskData,
                                prefix: "conflict",
                                in: folder
                            )
                            let merged = AppDataMerger.merge(local: currentData, remote: sanitizedRemote)
                            mergedReplacement = merged
                            didConflictMerge = true
                            return try encoder.encode(merged)
                        }
                    }
                    return try encoder.encode(currentData)
                }
            } else {
                let encoded = try encoder.encode(currentData)
                try CoordinatedFileIO.coordinatedWrite(
                    encoded,
                    to: storageURL,
                    presenter: activeLease?.presenter
                )
                writtenData = encoded
            }

            if let mergedReplacement {
                self.data = mergedReplacement
                reconcileSelectionAfterReload()
            }
            lastKnownDiskData = writtenData
            if isSynced {
                lastSyncedAt = Date()
                if didConflictMerge {
                    syncStatusMessage = L(
                        "Phát hiện thay đổi từ thiết bị khác trước khi lưu, đã tự gộp an toàn và tạo bản sao lưu.",
                        "Detected changes from another device before saving; safely merged and created a backup."
                    )
                }
            }
            if triggerGistPush && isGistSyncConfigured {
                scheduleGistAutoPush()
            }
            return nil
        } catch {
            let message = L(
                "Không thể lưu dữ liệu: \(error.localizedDescription)",
                "Could not save data: \(error.localizedDescription)"
            )
            storageWarning = message
            return message
        }
    }

    public func unlockPersistenceAndSave() {
        isPersistenceLocked = false
        _ = save()
    }

    /// Tạo tệp tạm store.json để xuất ra Files / iCloud Drive (dùng chế độ bản sao trên iOS).
    public func exportStoreSnapshotURL() throws -> URL {
        let bytes = try encoder.encode(data)
        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(CoordinatedFileIO.storeFileName, isDirectory: false)
        try bytes.write(to: tempURL, options: .atomic)
        return tempURL
    }

    // MARK: - Selection & Undo

    public func selectSemester(id: UUID) {
        selectedSemesterID = id
        selectedCourseID = nil
    }

    public func selectCourse(id: UUID) {
        selectedCourseID = id
        selectedSemesterID = semester(containingCourseID: id)?.id
    }

    public func semester(for id: UUID?) -> Semester? {
        guard let id else { return nil }
        return data.semesters.first { $0.id == id }
    }

    public func undo() {
        guard let previous = undoStack.popLast() else { return }
        data = previous
        reconcileSelectionAfterReload()
        _ = save()
    }

    func recordUndoSnapshot(_ snapshot: AppData) {
        if undoStack.last == snapshot { return }
        undoStack.append(snapshot)
        if undoStack.count > maxUndoCount {
            undoStack.removeFirst(undoStack.count - maxUndoCount)
        }
    }

    // MARK: - Helpers

    public func weightedSummary(for course: Course) -> WeightedGradeSummary {
        GradeCalculatorEngine.calculateWeighted(
            components: course.components,
            passingScore: data.standardPreset.passingScore,
            gradeATargetScore: data.standardPreset.gradeATargetScore
        )
    }

    public func gamifySummary(for course: Course) -> GamifyGradeSummary {
        GradeCalculatorEngine.calculateGamify(
            xp: course.totalXP,
            preset: data.gamifyPreset,
            gradeATargetScore: data.standardPreset.gradeATargetScore
        )
    }

    public func semesterGPASummary(for semester: Semester) -> GPASummary {
        GradeCalculatorEngine.calculateGPA(
            courses: semester.courses,
            standardPreset: data.standardPreset,
            gamifyPreset: data.gamifyPreset
        )
    }

    public func cumulativeGPASummary() -> GPASummary {
        let allCourses = data.semesters.flatMap(\.courses)
        return GradeCalculatorEngine.calculateGPA(
            courses: allCourses,
            standardPreset: data.standardPreset,
            gamifyPreset: data.gamifyPreset
        )
    }

    /// Snapshot standardPreset trước khi mở inout trên data.semesters để tránh Swift simultaneous access trap.
    func mutateCourse(_ courseID: UUID, _ body: (inout Course, StandardPreset) -> Void) {
        let standardPresetSnapshot = data.standardPreset
        for sIdx in data.semesters.indices {
            if let cIdx = data.semesters[sIdx].courses.firstIndex(where: { $0.id == courseID }) {
                let beforeCourse = data.semesters[sIdx].courses[cIdx]
                let beforeData = data
                body(&data.semesters[sIdx].courses[cIdx], standardPresetSnapshot)
                if data.semesters[sIdx].courses[cIdx] != beforeCourse {
                    recordUndoSnapshot(beforeData)
                    _ = save()
                }
                return
            }
        }
    }

    func mutateCourseRaw(_ courseID: UUID, _ body: (inout Course, StandardPreset) -> Void) {
        let standardPresetSnapshot = data.standardPreset
        for sIdx in data.semesters.indices {
            if let cIdx = data.semesters[sIdx].courses.firstIndex(where: { $0.id == courseID }) {
                body(&data.semesters[sIdx].courses[cIdx], standardPresetSnapshot)
                return
            }
        }
    }
}

private extension String {
    var nilIfEmpty: String? {
        isEmpty ? nil : self
    }
}
