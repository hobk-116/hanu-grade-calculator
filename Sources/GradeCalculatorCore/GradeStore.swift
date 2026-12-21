import Foundation
import Observation

public enum PrimaryNavigationSection: String, Equatable, Sendable {
    case dashboard
    case schedule
    case curriculum
}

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
    public var activeSection: PrimaryNavigationSection = .dashboard
    public var selectedCourseID: UUID?
    public var selectedSemesterID: UUID?
    public var storageWarning: String?
    public internal(set) var isPersistenceLocked: Bool = false

    public internal(set) var isCloudSyncConfigured: Bool = false
    public internal(set) var cloudUserEmail: String = ""
    public internal(set) var isCloud2FAEnabled: Bool = false
    public internal(set) var isCloudSyncing: Bool = false
    public internal(set) var cloudLastSyncedAt: Date?
    public internal(set) var cloudStatusMessage: String?
    public internal(set) var cloudServerURL: URL
    public internal(set) var isNetworkReachable = true
    public internal(set) var cloudHasPendingChanges: Bool
    public internal(set) var cloudNeedsReauth: Bool
    public internal(set) var cloudPayloadByteCount = 0
    public internal(set) var cloudPayloadServerRejected = false
    public internal(set) var cloudAttentionReason: CloudSyncAttentionReason?
    public internal(set) var cloudIsRetryingTransientError = false

    public var isCloudPayloadTooLarge: Bool {
        cloudPayloadByteCount > CloudSyncConfig.maxEncryptedVaultBytes || cloudPayloadServerRejected
    }

    public var cloudSyncState: CloudSyncVisualState {
        if !isCloudSyncConfigured && !cloudNeedsReauth { return .disabled }
        if isPersistenceLocked { return .attention(.storageLocked) }
        if cloudNeedsReauth { return .attention(.sessionExpired) }
        if isCloudPayloadTooLarge {
            return .attention(.payloadTooLarge(estimatedBytes: cloudPayloadByteCount, limitBytes: CloudSyncConfig.maxEncryptedVaultBytes))
        }
        if !isNetworkReachable { return cloudHasPendingChanges ? .offlinePending : .offlineClean }
        if let cloudAttentionReason { return .attention(cloudAttentionReason) }
        if isCloudSyncing { return .syncing }
        if cloudHasPendingChanges || cloudIsRetryingTransientError {
            return .pendingUpload(isRetrying: cloudIsRetryingTransientError)
        }
        return .synced
    }

    public var activeStorageURL: URL { storageURL }

    var undoStack: [AppData] = []
    private let maxUndoCount = 30
    public var canUndo: Bool { !undoStack.isEmpty }

    let storageURL: URL
    let cloudMetadata: CloudSyncMetadataStorage
    let cloudSecretStorage: any CloudSyncSecretStorage
    let cloudClient: any CloudVaultRemoteClient
    let languageDefaults: UserDefaults
    let languageKey: String
    let encoder: JSONEncoder
    let decoder: JSONDecoder
    let networkMonitor: (any CloudNetworkMonitoring)?
    let cloudSyncTiming: CloudSyncTimingConfig
    let nowProvider: @Sendable () -> ContinuousClock.Instant
    var hasObservedInitialNetworkStatus = false
    var isNetworkMonitorActive = false
    var networkMonitorGeneration: UInt64 = 0
    var cloudReconnectTask: Task<Void, Never>?
    var consecutiveTransientFailures = 0
    var networkBackoffUntil: ContinuousClock.Instant?
    var rateLimitUntil: ContinuousClock.Instant?

    var cloudPushDebounceTask: Task<Void, Never>?
    var cloudPollTask: Task<Void, Never>?
    public internal(set) var mutationGeneration: UInt64 = 0
    var cloudSyncGeneration: UInt64 = 0
    var isCloudSyncInFlight = false
    var cloudSyncPendingFollowUp = false
    var isForegroundSyncActive = false

    public func L(_ vietnamese: String, _ english: String) -> String {
        language.pick(vietnamese, english)
    }

    public init(
        storageURL: URL? = nil,
        bookmarkDefaults: UserDefaults = .standard,
        languageKey: String = AppLocalization.defaultDefaultsKey,
        cloudSecretStorage: any CloudSyncSecretStorage = KeychainCloudSyncSecretStorage(),
        cloudClient: any CloudVaultRemoteClient = CloudflareVaultHTTPClient(),
        cloudMetadataPrefix: String = "HANUStudentDashboard.cloudSync",
        defaultCloudServerURL: URL? = nil,
        networkMonitor: (any CloudNetworkMonitoring)? = SystemCloudNetworkMonitor(),
        cloudSyncTiming: CloudSyncTimingConfig = .default,
        nowProvider: @escaping @Sendable () -> ContinuousClock.Instant = { ContinuousClock.now }
    ) {
        self.languageDefaults = bookmarkDefaults
        self.languageKey = languageKey
        let initialLanguage = AppLocalization.loadLanguage(from: bookmarkDefaults, key: languageKey)
        self.language = initialLanguage
        AppLocalization.currentLanguage = initialLanguage

        let isUsingDefaultStorage = (storageURL == nil)
        let resolvedURL = storageURL ?? Self.defaultStorageURL()
        self.storageURL = resolvedURL
        let cloudMeta = CloudSyncMetadataStorage(
            userDefaults: bookmarkDefaults,
            prefix: cloudMetadataPrefix
        )
        self.cloudMetadata = cloudMeta
        self.cloudHasPendingChanges = cloudMeta.hasPendingChanges
        self.cloudNeedsReauth = cloudMeta.needsReauth
        self.networkMonitor = networkMonitor
        self.cloudSyncTiming = cloudSyncTiming
        self.nowProvider = nowProvider
        self.cloudSecretStorage = cloudSecretStorage
        self.cloudClient = cloudClient
        if let savedServer = cloudMeta.serverURLString,
           let validated = CloudSyncConfig.validatedServerURL(from: savedServer) {
            self.cloudServerURL = validated
        } else {
            self.cloudServerURL = defaultCloudServerURL ?? CloudSyncConfig.defaultServerURL
        }
        self.cloudUserEmail = cloudMeta.userEmail
        self.isCloud2FAEnabled = cloudMeta.is2FAEnabled
        self.cloudLastSyncedAt = cloudMeta.lastSyncedAt

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        self.encoder = encoder
        self.decoder = JSONDecoder()

        var migrationWarning: String?
        var migrationLocked = false
        if isUsingDefaultStorage {
            let migration = Self.migrateLegacyStoreIfNeeded(
                from: Self.legacyStorageURL(),
                to: resolvedURL,
                decoder: decoder
            )
            migrationWarning = migration.warning
            migrationLocked = migration.lockPersistence
        }

        let loadResult = Self.loadData(from: resolvedURL, decoder: decoder, presenter: nil)
        self.data = loadResult.data
        if let loadWarning = loadResult.warning, let migrationWarning {
            self.storageWarning = "\(migrationWarning) \(loadWarning)"
        } else {
            self.storageWarning = loadResult.warning ?? migrationWarning
        }
        self.isPersistenceLocked = loadResult.lockPersistence || migrationLocked
        let initialSemester = Self.resolveCurrentSemester(in: loadResult.data.semesters, referenceDate: Date(), preferredID: nil, calendar: .current)
        self.selectedSemesterID = initialSemester?.id
        self.selectedCourseID = nil
        self.activeSection = .dashboard

        if autoCompleteEndedGamifyCourses() {
            _ = save(triggerCloudPush: false)
        }
        cloudPayloadByteCount = ((try? encoder.encode(data).count) ?? 0) + CloudSyncCrypto.vaultEncryptionOverheadBytes
    }

    deinit { networkMonitor?.stop() }

    public static func defaultStorageURL() -> URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        return appSupport
            .appendingPathComponent("HANUStudentDashboard", isDirectory: true)
            .appendingPathComponent("store.json")
    }

    public static func legacyStorageURL() -> URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        return appSupport
            .appendingPathComponent("GradeCalculator", isDirectory: true)
            .appendingPathComponent("store.json")
    }

    /// Di chuyển 1 lần (chỉ sao chép, giữ nguyên bản cũ làm dự phòng) khi chuyển từ GradeCalculator sang HANUStudentDashboard.
    /// Ghi độc quyền (.withoutOverwriting) trong phối hợp tệp để không bao giờ ghi đè store.json đích vừa được tạo song song.
    @discardableResult
    public static func migrateLegacyStoreIfNeeded(
        from legacyURL: URL,
        to targetURL: URL,
        decoder: JSONDecoder = JSONDecoder()
    ) -> (didMigrate: Bool, warning: String?, lockPersistence: Bool) {
        let fm = FileManager.default
        guard !fm.fileExists(atPath: targetURL.path),
              fm.fileExists(atPath: legacyURL.path) else {
            return (false, nil, false)
        }

        do {
            guard let raw = try CoordinatedFileIO.coordinatedRead(at: legacyURL, presenter: nil) else {
                return (false, nil, false)
            }
            _ = try decoder.decode(AppData.self, from: raw)

            let folder = targetURL.deletingLastPathComponent()
            try fm.createDirectory(at: folder, withIntermediateDirectories: true)

            var coordError: NSError?
            var writeError: Error?
            var alreadyExists = false

            let coordinator = NSFileCoordinator(filePresenter: nil)
            coordinator.coordinate(writingItemAt: targetURL, options: [], error: &coordError) { coordinatedURL in
                do {
                    try raw.write(to: coordinatedURL, options: .withoutOverwriting)
                } catch let err as CocoaError where err.code == .fileWriteFileExists {
                    alreadyExists = true
                } catch {
                    writeError = error
                }
            }

            if alreadyExists {
                return (false, nil, false)
            }
            if let coordError { throw coordError }
            if let writeError { throw writeError }
            return (true, nil, false)
        } catch {
            let warning = AppLocalization.pick(
                "Phát hiện tệp dữ liệu cũ từ Tính điểm nhưng không thể di chuyển an toàn (\(error.localizedDescription)). Đã tạm khóa tự động ghi đè để bảo vệ dữ liệu.",
                "Found legacy Grade Calculator data but could not migrate safely (\(error.localizedDescription)). Auto-save has been locked to protect your data."
            )
            return (false, warning, true)
        }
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
        save(triggerCloudPush: true)
    }

    @discardableResult
    func save(triggerCloudPush: Bool = true) -> String? {
        guard !isPersistenceLocked else {
            return L(
                "Đang tạm khóa ghi đè để bảo vệ tệp dữ liệu gốc bị lỗi.",
                "Overwriting is locked to protect the corrupted original data file."
            )
        }
        do {
            let encoded = try encoder.encode(data)
            try CoordinatedFileIO.coordinatedWrite(
                encoded,
                to: storageURL,
                presenter: nil
            )
            cloudPayloadByteCount = encoded.count + CloudSyncCrypto.vaultEncryptionOverheadBytes
            if cloudPayloadByteCount <= CloudSyncConfig.maxEncryptedVaultBytes {
                cloudPayloadServerRejected = false
            }
            if triggerCloudPush && isNetworkReachable {
                consecutiveTransientFailures = 0
                networkBackoffUntil = nil
                cloudIsRetryingTransientError = false
            }
            if triggerCloudPush && (isCloudSyncConfigured || cloudNeedsReauth || !cloudMetadata.userID.isEmpty) {
                setCloudPendingChanges(true)
                if isCloudSyncConfigured && !cloudNeedsReauth && isNetworkReachable && !isCloudPayloadTooLarge {
                    scheduleCloudAutoPush()
                }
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

    /// Tạo tệp tạm store.json để xuất ra Files (dùng chế độ bản sao trên iOS).
    public func exportStoreSnapshotURL() throws -> URL {
        let bytes = try encoder.encode(data)
        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(CoordinatedFileIO.storeFileName, isDirectory: false)
        try bytes.write(to: tempURL, options: .atomic)
        return tempURL
    }

    /// Nạp dữ liệu một lần từ một tệp store.json bất kỳ (tự tạo bản sao lưu dữ liệu hiện có trước khi thay).
    @discardableResult
    public func importStoreFileAsync(from fileURL: URL) async -> String? {
        guard !isPersistenceLocked else {
            return L("Đang khóa ghi để bảo vệ dữ liệu gốc.", "Writing is locked to protect the original data.")
        }
        let didStart = fileURL.startAccessingSecurityScopedResource()
        defer {
            if didStart {
                fileURL.stopAccessingSecurityScopedResource()
            }
        }

        let raw: Data
        do {
            guard let existing = try CoordinatedFileIO.coordinatedRead(at: fileURL, presenter: nil) else {
                let message = L("Không tìm thấy nội dung trong tệp đã chọn.", "No content found in the selected file.")
                storageWarning = message
                return message
            }
            raw = existing
        } catch {
            let message = L(
                "Không thể đọc tệp đã chọn: \(error.localizedDescription)",
                "Could not read the selected file: \(error.localizedDescription)"
            )
            storageWarning = message
            return message
        }

        do {
            let decoded = try decoder.decode(AppData.self, from: raw)
            let sanitized = Self.sanitizeLoadedData(decoded).data
            if !data.isEffectivelyEmpty {
                guard let currentBytes = try? encoder.encode(data),
                      CoordinatedFileIO.writeBackup(
                          data: currentBytes,
                          prefix: "backup",
                          in: storageURL.deletingLastPathComponent()
                      ) != nil else {
                    let message = L("Không thể sao lưu dữ liệu hiện tại.", "Could not back up the current data.")
                    storageWarning = message
                    return message
                }
            }
            recordUndoSnapshot(data)
            self.data = sanitized
            reconcileSelectionAfterReload()
            return save()
        } catch {
            let message = L(
                "Tệp \(fileURL.lastPathComponent) không đúng định dạng store.json.",
                "File \(fileURL.lastPathComponent) is not a valid store.json format."
            )
            storageWarning = message
            return message
        }
    }

    func reconcileSelectionAfterReload() {
        if let selectedCourseID, course(for: selectedCourseID) != nil {
            selectedSemesterID = semester(containingCourseID: selectedCourseID)?.id
        } else {
            selectedCourseID = nil
            if let selectedSemesterID, semester(for: selectedSemesterID) != nil {
                return
            }
            selectedSemesterID = data.semesters.first?.id
        }
    }

    // MARK: - Selection & Undo

    public func selectDashboard() {
        activeSection = .dashboard
    }

    public func selectSchedule() {
        activeSection = .schedule
    }

    public func selectSemester(id: UUID) {
        activeSection = .curriculum
        selectedSemesterID = id
        selectedCourseID = nil
    }

    public func selectCourse(id: UUID) {
        activeSection = .curriculum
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
            gamifyPreset: data.gamifyPreset,
            completedOnly: true
        )
    }

    public func cumulativeGPASummary() -> GPASummary {
        let allCourses = data.semesters.flatMap(\.courses)
        return GradeCalculatorEngine.calculateGPA(
            courses: allCourses,
            standardPreset: data.standardPreset,
            gamifyPreset: data.gamifyPreset,
            completedOnly: true,
            isCumulative: true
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
