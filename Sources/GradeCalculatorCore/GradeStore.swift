import Foundation
import Observation

@MainActor
@Observable
public final class GradeStore {
    public var data: AppData
    public var selectedCourseID: UUID?
    public var selectedSemesterID: UUID?
    public var storageWarning: String?
    public private(set) var isPersistenceLocked: Bool = false

    public private(set) var storageMode: StorageLocationMode
    public private(set) var lastSyncedAt: Date?
    public private(set) var syncStatusMessage: String?
    public var pendingSyncConflict: PendingSyncConflict?

    public private(set) var gistID: String = ""
    public private(set) var isGistSyncConfigured: Bool = false
    public private(set) var isGistSyncing: Bool = false
    public private(set) var gistLastSyncedAt: Date?
    public private(set) var gistStatusMessage: String?

    public var activeStorageURL: URL { storageURL }

    private var undoStack: [AppData] = []
    private let maxUndoCount = 30
    public var canUndo: Bool { !undoStack.isEmpty }

    private let localDefaultURL: URL
    private var storageURL: URL
    private let bookmarkStorage: SyncedFolderBookmarkStorage
    private let gistMetadata: GistSyncMetadataStorage
    private let gistTokenStorage: any GistTokenStorage
    private let gistClient: any GistRemoteClient
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder

    private var activeLease: SyncResourceLease?
    private var stagedConflictLease: SyncResourceLease?
    private var lastKnownDiskData: Data?
    private var lastSyncedGistData: Data?
    private var reloadDebounceTask: Task<Void, Never>?
    private var gistPushDebounceTask: Task<Void, Never>?

    public init(
        storageURL: URL? = nil,
        bookmarkDefaults: UserDefaults = .standard,
        bookmarkKey: String = "GradeCalculator.syncedFolderBookmark",
        enableBookmarkRestore: Bool? = nil,
        gistTokenStorage: any GistTokenStorage = KeychainGistTokenStorage(),
        gistClient: any GistRemoteClient = GitHubGistHTTPClient(),
        gistMetadataPrefix: String = "GradeCalculator.gistSync"
    ) {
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
                startupWarning = "Không thể mở lại thư mục đồng bộ trước đó (\(error.localizedDescription)). Đang tạm dùng dữ liệu cục bộ."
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
        if !savedGistID.isEmpty, gistTokenStorage.loadToken() != nil {
            self.gistID = savedGistID
            self.isGistSyncConfigured = true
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

    private static func loadData(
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
                    "Không thể truy cập tệp dữ liệu: \(error.localizedDescription)",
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
                    "Không đọc được dữ liệu cũ. Đã sao lưu bản gốc tại \(backupURL.lastPathComponent).",
                    false
                )
            } catch {
                return (
                    AppData(),
                    nil,
                    "Không đọc được dữ liệu cũ và không thể sao lưu bản gốc (\(error.localizedDescription)). Đã tạm khóa tự động ghi đè để bảo vệ dữ liệu.",
                    true
                )
            }
        }
    }

    private static func sanitizeLoadedData(_ raw: AppData) -> (data: AppData, warning: String?) {
        var clean = raw
        var warnings: [String] = []

        if clean.standardPreset.validate() != nil {
            clean.standardPreset = .defaultPreset
            warnings.append("Preset Mặc định trong tệp lưu không hợp lệ nên đã khôi phục về gốc.")
        }
        if clean.gamifyPreset.validate() != nil {
            clean.gamifyPreset = .defaultPreset
            warnings.append("Preset Gamify trong tệp lưu không hợp lệ nên đã khôi phục về gốc.")
        } else {
            clean.gamifyPreset.tiers.sort { $0.minXP < $1.minXP }
        }

        for sIdx in clean.semesters.indices {
            for cIdx in clean.semesters[sIdx].courses.indices {
                if let credits = clean.semesters[sIdx].courses[cIdx].credits {
                    clean.semesters[sIdx].courses[cIdx].credits = credits > 0 ? min(20, max(1, credits)) : nil
                }
                if let delta = clean.semesters[sIdx].courses[cIdx].lastGamifyXPDelta {
                    clean.semesters[sIdx].courses[cIdx].lastGamifyXPDelta = delta.isFinite ? (delta * 10).rounded() / 10.0 : nil
                }
                clean.semesters[sIdx].courses[cIdx].gamifyBaseXP = clean.semesters[sIdx].courses[cIdx].gamifyBaseXP.isFinite
                    ? (min(Course.maxXPValue, max(0, clean.semesters[sIdx].courses[cIdx].gamifyBaseXP)) * 10).rounded() / 10.0
                    : 0
                for iIdx in clean.semesters[sIdx].courses[cIdx].gamifyItems.indices {
                    let rawItemXP = clean.semesters[sIdx].courses[cIdx].gamifyItems[iIdx].xp
                    clean.semesters[sIdx].courses[cIdx].gamifyItems[iIdx].xp = rawItemXP.isFinite
                        ? (min(Course.maxXPValue, max(0, rawItemXP)) * 10).rounded() / 10.0
                        : 0
                }
                for compIdx in clean.semesters[sIdx].courses[cIdx].components.indices {
                    if let weight = clean.semesters[sIdx].courses[cIdx].components[compIdx].weightPercent {
                        clean.semesters[sIdx].courses[cIdx].components[compIdx].weightPercent = weight.isFinite
                            ? min(100, max(0, weight))
                            : nil
                    }
                    if let score = clean.semesters[sIdx].courses[cIdx].components[compIdx].score {
                        clean.semesters[sIdx].courses[cIdx].components[compIdx].score = score.isFinite
                            ? min(10, max(0, score))
                            : nil
                    }
                }
            }
        }

        let joinedWarning = warnings.isEmpty ? nil : warnings.joined(separator: " ")
        return (clean, joinedWarning)
    }

    @discardableResult
    public func save() -> String? {
        save(triggerGistPush: true)
    }

    @discardableResult
    private func save(triggerGistPush: Bool) -> String? {
        guard !isPersistenceLocked else {
            return "Đang tạm khóa ghi đè để bảo vệ tệp dữ liệu gốc bị lỗi."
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
                    syncStatusMessage = "Phát hiện thay đổi từ thiết bị khác trước khi lưu, đã tự gộp an toàn và tạo bản sao lưu."
                }
            }
            if triggerGistPush && isGistSyncConfigured {
                scheduleGistAutoPush()
            }
            return nil
        } catch {
            let message = "Không thể lưu dữ liệu: \(error.localizedDescription)"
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

    // MARK: - GitHub Secret Gist Sync

    /// Kết nối đồng bộ hai chiều qua GitHub Secret Gist.
    /// Nếu để trống Gist ID, ứng dụng sẽ tự tìm Secret Gist cũ hoặc tạo mới.
    @discardableResult
    public func configureAndSyncGist(token rawToken: String, gistID rawGistID: String? = nil) async -> String? {
        guard !isPersistenceLocked else {
            return "Đang tạm khóa ghi dữ liệu để bảo vệ tệp gốc bị lỗi."
        }

        let trimmedToken = rawToken.trimmingCharacters(in: .whitespacesAndNewlines)
        let effectiveToken = trimmedToken.isEmpty ? (gistTokenStorage.loadToken() ?? "") : trimmedToken
        guard !effectiveToken.isEmpty else {
            return GistSyncError.missingToken.localizedDescription
        }

        let cleanedInputID = Self.extractGistID(from: rawGistID ?? "")
        isGistSyncing = true
        defer { isGistSyncing = false }

        do {
            var targetID = cleanedInputID
            if targetID.isEmpty {
                if let existingID = try await gistClient.findExistingSyncGist(token: effectiveToken) {
                    targetID = existingID
                }
            }

            let localBytes = try encoder.encode(data)

            if targetID.isEmpty {
                let created = try await gistClient.createSecretGist(storeJSON: localBytes, token: effectiveToken)
                try gistTokenStorage.saveToken(effectiveToken)
                applyGistConnectedState(gistID: created.gistID, etag: created.etag, syncedData: localBytes)
                gistStatusMessage = "Đã tạo Secret Gist mới và đồng bộ \(data.briefSummary)."
                return nil
            }

            let fetchResult = try await gistClient.fetchGist(
                gistID: targetID,
                token: effectiveToken,
                ifNoneMatch: nil
            )

            guard case .updated(let snapshot) = fetchResult else {
                try gistTokenStorage.saveToken(effectiveToken)
                applyGistConnectedState(gistID: targetID, etag: gistMetadata.lastETag, syncedData: localBytes)
                gistStatusMessage = "Đã kết nối GitHub Gist."
                return nil
            }

            let remoteDecoded = try decoder.decode(AppData.self, from: snapshot.contentData)
            let remoteData = Self.sanitizeLoadedData(remoteDecoded).data

            let hasLocalData = !data.isEffectivelyEmpty
            let hasRemoteData = !remoteData.isEffectivelyEmpty

            if !hasLocalData && hasRemoteData {
                applyRemoteGistData(remoteData)
                let savedBytes = try encoder.encode(data)
                try gistTokenStorage.saveToken(effectiveToken)
                applyGistConnectedState(gistID: snapshot.gistID, etag: snapshot.etag, syncedData: savedBytes)
                gistStatusMessage = "Đã kết nối GitHub Gist và tải \(data.briefSummary)."
                return nil
            } else if hasLocalData && !hasRemoteData {
                let updated = try await gistClient.updateGist(
                    gistID: snapshot.gistID,
                    storeJSON: localBytes,
                    token: effectiveToken
                )
                try gistTokenStorage.saveToken(effectiveToken)
                applyGistConnectedState(gistID: updated.gistID, etag: updated.etag, syncedData: localBytes)
                gistStatusMessage = "Đã kết nối GitHub Gist và tải lên \(data.briefSummary)."
                return nil
            } else if hasLocalData && hasRemoteData && remoteData != data {
                _ = CoordinatedFileIO.writeBackup(
                    data: localBytes,
                    prefix: "gist-backup",
                    in: storageURL.deletingLastPathComponent()
                )
                let merged = AppDataMerger.merge(local: data, remote: remoteData)
                applyRemoteGistData(merged)
                let mergedBytes = try encoder.encode(merged)
                let updated = try await gistClient.updateGist(
                    gistID: snapshot.gistID,
                    storeJSON: mergedBytes,
                    token: effectiveToken
                )
                try gistTokenStorage.saveToken(effectiveToken)
                applyGistConnectedState(gistID: updated.gistID, etag: updated.etag, syncedData: mergedBytes)
                gistStatusMessage = "Đã gộp dữ liệu hai máy và đồng bộ lên GitHub Gist (\(merged.briefSummary))."
                return nil
            } else {
                try gistTokenStorage.saveToken(effectiveToken)
                applyGistConnectedState(gistID: snapshot.gistID, etag: snapshot.etag, syncedData: localBytes)
                gistStatusMessage = "Đã kết nối GitHub Gist (dữ liệu hai máy đang khớp)."
                return nil
            }
        } catch {
            let message = error.localizedDescription
            gistStatusMessage = message
            return message
        }
    }

    /// Đồng bộ hai chiều tức thì với GitHub Secret Gist (kéo, gộp nếu xung đột, rồi đẩy nếu có thay đổi).
    @discardableResult
    public func syncWithGistNow() async -> String? {
        guard isGistSyncConfigured, !gistID.isEmpty, !isPersistenceLocked else { return nil }
        guard !isGistSyncing else { return nil }
        guard let token = gistTokenStorage.loadToken(), !token.isEmpty else {
            let msg = GistSyncError.missingToken.localizedDescription
            gistStatusMessage = msg
            return msg
        }

        isGistSyncing = true
        defer { isGistSyncing = false }

        do {
            let localBytes = try encoder.encode(data)
            let localChanged = (lastSyncedGistData == nil) || (localBytes != lastSyncedGistData)

            let fetchResult = try await gistClient.fetchGist(
                gistID: gistID,
                token: token,
                ifNoneMatch: gistMetadata.lastETag
            )

            switch fetchResult {
            case .notModified:
                if localChanged {
                    let updated = try await gistClient.updateGist(
                        gistID: gistID,
                        storeJSON: localBytes,
                        token: token
                    )
                    applyGistConnectedState(gistID: updated.gistID, etag: updated.etag, syncedData: localBytes)
                    gistStatusMessage = "Đã đồng bộ thay đổi lên GitHub Gist."
                } else {
                    let now = Date()
                    gistLastSyncedAt = now
                    gistMetadata.lastSyncedAt = now
                    gistStatusMessage = "Dữ liệu đã là bản mới nhất trên GitHub Gist."
                }
                return nil

            case .updated(let snapshot):
                let remoteDecoded = try decoder.decode(AppData.self, from: snapshot.contentData)
                let remoteData = Self.sanitizeLoadedData(remoteDecoded).data

                if remoteData == data {
                    applyGistConnectedState(gistID: snapshot.gistID, etag: snapshot.etag, syncedData: localBytes)
                    gistStatusMessage = "Dữ liệu đã khớp với GitHub Gist."
                    return nil
                }

                if !localChanged || data.isEffectivelyEmpty {
                    applyRemoteGistData(remoteData)
                    let savedBytes = try encoder.encode(data)
                    applyGistConnectedState(gistID: snapshot.gistID, etag: snapshot.etag, syncedData: savedBytes)
                    gistStatusMessage = "Đã tải dữ liệu mới nhất từ GitHub Gist (\(data.briefSummary))."
                    return nil
                }

                // Cả hai máy cùng có thay đổi -> sao lưu cục bộ rồi gộp an toàn và đẩy lên Gist.
                _ = CoordinatedFileIO.writeBackup(
                    data: localBytes,
                    prefix: "gist-conflict",
                    in: storageURL.deletingLastPathComponent()
                )
                let merged = AppDataMerger.merge(local: data, remote: remoteData)
                applyRemoteGistData(merged)
                let mergedBytes = try encoder.encode(merged)
                let updated = try await gistClient.updateGist(
                    gistID: snapshot.gistID,
                    storeJSON: mergedBytes,
                    token: token
                )
                applyGistConnectedState(gistID: updated.gistID, etag: updated.etag, syncedData: mergedBytes)
                gistStatusMessage = "Đã gộp thay đổi từ hai máy và cập nhật GitHub Gist."
                return nil
            }
        } catch {
            let message = error.localizedDescription
            gistStatusMessage = message
            return message
        }
    }

    public func disconnectGistSync() {
        gistPushDebounceTask?.cancel()
        gistPushDebounceTask = nil
        gistTokenStorage.deleteToken()
        gistMetadata.clear()
        gistID = ""
        isGistSyncConfigured = false
        gistLastSyncedAt = nil
        lastSyncedGistData = nil
        gistStatusMessage = "Đã ngắt đồng bộ GitHub Gist. Dữ liệu hiện có trên máy vẫn được giữ nguyên."
    }

    private func scheduleGistAutoPush() {
        gistPushDebounceTask?.cancel()
        gistPushDebounceTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(1200))
            guard !Task.isCancelled else { return }
            _ = await self?.syncWithGistNow()
        }
    }

    private func applyRemoteGistData(_ newData: AppData) {
        self.data = newData
        self.undoStack.removeAll()
        self.isPersistenceLocked = false
        reconcileSelectionAfterReload()
        _ = save(triggerGistPush: false)
    }

    private func applyGistConnectedState(gistID: String, etag: String?, syncedData: Data) {
        let now = Date()
        self.gistID = gistID
        self.isGistSyncConfigured = true
        self.gistLastSyncedAt = now
        self.lastSyncedGistData = syncedData
        gistMetadata.gistID = gistID
        gistMetadata.lastETag = etag
        gistMetadata.lastSyncedAt = now
    }

    private static func extractGistID(from input: String) -> String {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        if let url = URL(string: trimmed), url.scheme?.hasPrefix("http") == true {
            let last = url.lastPathComponent.trimmingCharacters(in: .whitespacesAndNewlines)
            if !last.isEmpty && last != "/" {
                return last
            }
        }
        return trimmed
    }

    // MARK: - Synced Folder (iCloud Drive / Files)

    /// Kết nối thư mục dùng chung (ví dụ iCloud Drive/Grade Calculator) theo mô hình Obsidian.
    /// Không bao giờ âm thầm ghi đè khi cả hai bên cùng có dữ liệu khác nhau.
    @discardableResult
    public func connectSyncedFolder(
        _ folderURL: URL,
        persistBookmark: Bool = true
    ) -> String? {
        bookmarkStorage.isDefaultAutoSyncDisabled = false
        if case .syncedFolder(_, let currentFolder) = storageMode,
           currentFolder.standardizedFileURL == folderURL.standardizedFileURL {
            _ = reloadFromDiskIfChanged()
            syncStatusMessage = "Đã đồng bộ với thư mục \(folderURL.lastPathComponent)."
            return nil
        }

        // Giữ nguyên URL gốc do trình chọn hệ thống cấp để không làm mất security-scoped token trên iOS.
        let didStart = folderURL.startAccessingSecurityScopedResource()
        let candidateLease = SyncResourceLease(
            folderURL: folderURL,
            didStartSecurityScope: didStart
        )
        let targetFileURL = CoordinatedFileIO.storeURL(in: folderURL)

        let remoteRaw: Data?
        do {
            remoteRaw = try CoordinatedFileIO.coordinatedRead(at: targetFileURL, presenter: nil)
        } catch {
            candidateLease.release()
            let message = "Không thể truy cập thư mục đồng bộ: \(error.localizedDescription)"
            storageWarning = message
            return message
        }

        return finishConnectingSyncedFolder(
            folderURL: folderURL,
            candidateLease: candidateLease,
            remoteRaw: remoteRaw,
            persistBookmark: persistBookmark
        )
    }

    /// Phiên bản bất đồng bộ cho giao diện iOS/macOS: chạy đọc tệp iCloud ngoài MainActor để không treo hộp thoại chọn thư mục.
    @discardableResult
    public func connectSyncedFolderAsync(
        _ folderURL: URL,
        persistBookmark: Bool = true
    ) async -> String? {
        bookmarkStorage.isDefaultAutoSyncDisabled = false
        if case .syncedFolder(_, let currentFolder) = storageMode,
           currentFolder.standardizedFileURL == folderURL.standardizedFileURL {
            let reloaded = await reloadFromDiskIfChangedAsync()
            if reloaded {
                syncStatusMessage = "Đã nạp bản dữ liệu mới từ thư mục \(folderURL.lastPathComponent)."
            } else {
                syncStatusMessage = "Đang đồng bộ với thư mục \(folderURL.lastPathComponent)."
            }
            return nil
        }

        let didStart = folderURL.startAccessingSecurityScopedResource()
        let candidateLease = SyncResourceLease(
            folderURL: folderURL,
            didStartSecurityScope: didStart
        )
        let targetFileURL = CoordinatedFileIO.storeURL(in: folderURL)

        let readResult: Result<Data?, Error> = await Task.detached(priority: .userInitiated) {
            do {
                let data = try CoordinatedFileIO.coordinatedRead(at: targetFileURL, presenter: nil)
                return .success(data)
            } catch {
                return .failure(error)
            }
        }.value

        switch readResult {
        case .failure(let error):
            candidateLease.release()
            let message = "Không thể truy cập thư mục đồng bộ: \(error.localizedDescription)"
            storageWarning = message
            return message
        case .success(let remoteRaw):
            return finishConnectingSyncedFolder(
                folderURL: folderURL,
                candidateLease: candidateLease,
                remoteRaw: remoteRaw,
                persistBookmark: persistBookmark
            )
        }
    }

    private func finishConnectingSyncedFolder(
        folderURL: URL,
        candidateLease: SyncResourceLease,
        remoteRaw: Data?,
        persistBookmark: Bool
    ) -> String? {
        var remoteData: AppData?
        if let remoteRaw {
            do {
                let decoded = try decoder.decode(AppData.self, from: remoteRaw)
                remoteData = Self.sanitizeLoadedData(decoded).data
            } catch {
                candidateLease.release()
                let message = "Tệp store.json trong thư mục đã chọn không đúng định dạng nên chưa thể kết nối."
                storageWarning = message
                return message
            }
        }

        let hasLocalData = !data.isEffectivelyEmpty
        let hasRemoteData = remoteData.map { !$0.isEffectivelyEmpty } ?? false

        if hasLocalData, let remoteData, hasRemoteData, remoteData != data {
            // Cả hai bên cùng có dữ liệu khác nhau -> yêu cầu người dùng chọn phương án an toàn.
            stagedConflictLease?.release()
            stagedConflictLease = candidateLease
            pendingSyncConflict = PendingSyncConflict(
                folderURL: folderURL,
                folderName: folderURL.lastPathComponent,
                localData: data,
                remoteData: remoteData
            )
            return nil
        }

        if persistBookmark {
            do {
                try bookmarkStorage.saveBookmark(for: folderURL)
            } catch {
                candidateLease.release()
                let message = "Không thể lưu quyền truy cập lâu dài cho thư mục đồng bộ: \(error.localizedDescription)"
                storageWarning = message
                return message
            }
        }

        activateSyncedFolder(
            folderURL: folderURL,
            lease: candidateLease
        )

        if let remoteData, hasRemoteData {
            self.data = remoteData
            self.lastKnownDiskData = remoteRaw
            self.undoStack.removeAll()
            self.isPersistenceLocked = false
            reconcileSelectionAfterReload()
            self.lastSyncedAt = Date()
            self.syncStatusMessage = "Đã nạp dữ liệu từ thư mục \(folderURL.lastPathComponent)."
            return nil
        } else {
            // Thư mục đồng bộ chưa có dữ liệu -> sao chép dữ liệu hiện tại sang (giữ nguyên tệp cục bộ gốc).
            self.lastKnownDiskData = nil
            self.isPersistenceLocked = false
            let saveError = save()
            if saveError == nil {
                self.syncStatusMessage = "Đã sao chép dữ liệu hiện tại sang thư mục \(folderURL.lastPathComponent)."
            }
            return saveError
        }
    }

    /// Nạp dữ liệu một lần từ một tệp store.json bất kỳ (tự tạo bản sao lưu dữ liệu hiện có trước khi thay).
    @discardableResult
    public func importStoreFileAsync(from fileURL: URL) async -> String? {
        let didStart = fileURL.startAccessingSecurityScopedResource()
        defer {
            if didStart {
                fileURL.stopAccessingSecurityScopedResource()
            }
        }

        let readResult: Result<Data?, Error> = await Task.detached(priority: .userInitiated) {
            do {
                let raw = try CoordinatedFileIO.coordinatedRead(at: fileURL, presenter: nil)
                return .success(raw)
            } catch {
                return .failure(error)
            }
        }.value

        let raw: Data
        switch readResult {
        case .failure(let error):
            let message = "Không thể đọc tệp đã chọn: \(error.localizedDescription)"
            storageWarning = message
            return message
        case .success(let maybeRaw):
            guard let existing = maybeRaw else {
                let message = "Không tìm thấy nội dung trong tệp đã chọn."
                storageWarning = message
                return message
            }
            raw = existing
        }

        do {
            let decoded = try decoder.decode(AppData.self, from: raw)
            let sanitized = Self.sanitizeLoadedData(decoded).data
            if !data.isEffectivelyEmpty, let currentBytes = try? encoder.encode(data) {
                _ = CoordinatedFileIO.writeBackup(
                    data: currentBytes,
                    prefix: "backup",
                    in: storageURL.deletingLastPathComponent()
                )
            }
            recordUndoSnapshot(data)
            self.data = sanitized
            self.isPersistenceLocked = false
            reconcileSelectionAfterReload()
            let saveErr = save()
            if saveErr == nil {
                syncStatusMessage = "Đã nhập \(sanitized.briefSummary) từ tệp \(fileURL.lastPathComponent)."
            }
            return saveErr
        } catch {
            let message = "Tệp \(fileURL.lastPathComponent) không đúng định dạng store.json."
            storageWarning = message
            return message
        }
    }

    @discardableResult
    public func resolvePendingSyncConflict(
        _ resolution: SyncConflictResolution,
        persistBookmark: Bool = true
    ) -> String? {
        guard let conflict = pendingSyncConflict else { return nil }
        let folderURL = conflict.folderURL
        let lease = stagedConflictLease ?? SyncResourceLease(
            folderURL: folderURL,
            didStartSecurityScope: folderURL.startAccessingSecurityScopedResource()
        )
        stagedConflictLease = nil
        pendingSyncConflict = nil

        if persistBookmark {
            do {
                try bookmarkStorage.saveBookmark(for: folderURL)
            } catch {
                lease.release()
                let message = "Không thể lưu quyền truy cập lâu dài cho thư mục đồng bộ: \(error.localizedDescription)"
                storageWarning = message
                return message
            }
        }

        let localFolder = localDefaultURL.deletingLastPathComponent()
        let localEncoded = try? encoder.encode(conflict.localData)
        let remoteEncoded = try? encoder.encode(conflict.remoteData)

        activateSyncedFolder(folderURL: folderURL, lease: lease)
        self.undoStack.removeAll()
        self.isPersistenceLocked = false

        switch resolution {
        case .useRemote:
            if let localEncoded {
                _ = CoordinatedFileIO.writeBackup(data: localEncoded, prefix: "backup", in: localFolder)
            }
            self.data = conflict.remoteData
            self.lastKnownDiskData = try? CoordinatedFileIO.coordinatedRead(
                at: storageURL,
                presenter: activeLease?.presenter
            )
            reconcileSelectionAfterReload()
            self.lastSyncedAt = Date()
            self.syncStatusMessage = "Đã nạp dữ liệu từ thư mục \(conflict.folderName) (đã sao lưu bản cục bộ cũ)."
            return nil

        case .overwriteRemoteWithLocal:
            if let remoteEncoded {
                _ = CoordinatedFileIO.writeBackup(data: remoteEncoded, prefix: "backup", in: folderURL)
            }
            self.data = conflict.localData
            self.lastKnownDiskData = nil
            let err = save()
            if err == nil {
                self.syncStatusMessage = "Đã ghi dữ liệu hiện tại lên \(conflict.folderName) (đã sao lưu bản cũ trên thư mục đồng bộ)."
            }
            return err

        case .mergeBoth:
            if let localEncoded {
                _ = CoordinatedFileIO.writeBackup(data: localEncoded, prefix: "backup", in: localFolder)
            }
            if let remoteEncoded {
                _ = CoordinatedFileIO.writeBackup(data: remoteEncoded, prefix: "backup", in: folderURL)
            }
            self.data = AppDataMerger.merge(local: conflict.localData, remote: conflict.remoteData)
            self.lastKnownDiskData = nil
            reconcileSelectionAfterReload()
            let err = save()
            if err == nil {
                self.syncStatusMessage = "Đã gộp dữ liệu hai bên vào \(conflict.folderName) và tạo bản sao lưu an toàn."
            }
            return err
        }
    }

    public func cancelPendingSyncConflict() {
        stagedConflictLease?.release()
        stagedConflictLease = nil
        pendingSyncConflict = nil
    }

    /// Ngắt kết nối thư mục đồng bộ để quay lại tệp cục bộ mặc định (ví dụ ~/Library/Application Support/GradeCalculator/store.json).
    @discardableResult
    public func disconnectSyncedFolder(copySyncedDataToLocal: Bool = false) -> String? {
        reloadDebounceTask?.cancel()
        reloadDebounceTask = nil
        activeLease?.release()
        activeLease = nil
        bookmarkStorage.clearBookmark()
        bookmarkStorage.isDefaultAutoSyncDisabled = true

        let syncedSnapshot = data
        storageMode = .localDefault
        storageURL = localDefaultURL
        lastKnownDiskData = nil
        lastSyncedAt = nil
        isPersistenceLocked = false

        if copySyncedDataToLocal {
            if let existingLocal = try? Data(contentsOf: localDefaultURL),
               let encodedSnapshot = try? encoder.encode(syncedSnapshot),
               existingLocal != encodedSnapshot {
                _ = CoordinatedFileIO.writeBackup(
                    data: existingLocal,
                    prefix: "backup",
                    in: localDefaultURL.deletingLastPathComponent()
                )
            }
            self.data = syncedSnapshot
            let err = save()
            if err == nil {
                syncStatusMessage = "Đã chuyển về lưu cục bộ và mang theo bản dữ liệu mới nhất."
            }
            return err
        } else {
            let loadResult = Self.loadData(from: localDefaultURL, decoder: decoder, presenter: nil)
            self.data = loadResult.data
            self.lastKnownDiskData = loadResult.rawData
            self.storageWarning = loadResult.warning
            self.isPersistenceLocked = loadResult.lockPersistence
            self.undoStack.removeAll()
            reconcileSelectionAfterReload()
            syncStatusMessage = "Đã quay về sử dụng dữ liệu cục bộ sẵn có trên máy."
            return nil
        }
    }

    /// Kiểm tra và tự nạp lại store.json nếu thiết bị kia vừa cập nhật.
    @discardableResult
    public func reloadFromDiskIfChanged() -> Bool {
        guard !isPersistenceLocked else { return false }
        do {
            guard let raw = try CoordinatedFileIO.coordinatedRead(
                at: storageURL,
                presenter: activeLease?.presenter
            ) else {
                return false
            }

            if raw == lastKnownDiskData {
                if storageMode.isSynced {
                    lastSyncedAt = Date()
                }
                return false
            }

            let decoded = try decoder.decode(AppData.self, from: raw)
            let sanitized = Self.sanitizeLoadedData(decoded)
            lastKnownDiskData = raw
            if storageMode.isSynced {
                lastSyncedAt = Date()
            }

            if sanitized.data != self.data {
                self.data = sanitized.data
                self.undoStack.removeAll()
                reconcileSelectionAfterReload()
                if storageMode.isSynced {
                    syncStatusMessage = "Đã cập nhật dữ liệu mới từ thư mục đồng bộ."
                }
                return true
            }
            return false
        } catch {
            return false
        }
    }

    /// Phiên bản bất đồng bộ cho UI: đọc tệp iCloud ngoài MainActor rồi mới áp dụng nếu có thay đổi.
    @discardableResult
    public func reloadFromDiskIfChangedAsync() async -> Bool {
        guard !isPersistenceLocked else { return false }
        let fileURL = storageURL
        let presenter = activeLease?.presenter

        let raw: Data? = await Task.detached(priority: .userInitiated) {
            try? CoordinatedFileIO.coordinatedRead(at: fileURL, presenter: presenter)
        }.value

        guard let raw else { return false }
        if raw == lastKnownDiskData {
            if storageMode.isSynced {
                lastSyncedAt = Date()
            }
            return false
        }

        guard let decoded = try? decoder.decode(AppData.self, from: raw) else {
            return false
        }
        let sanitized = Self.sanitizeLoadedData(decoded)
        lastKnownDiskData = raw
        if storageMode.isSynced {
            lastSyncedAt = Date()
        }

        if sanitized.data != self.data {
            self.data = sanitized.data
            self.undoStack.removeAll()
            reconcileSelectionAfterReload()
            if storageMode.isSynced {
                syncStatusMessage = "Đã cập nhật dữ liệu mới từ thư mục đồng bộ."
            }
            return true
        }
        return false
    }

    private func activateSyncedFolder(folderURL: URL, lease: SyncResourceLease) {
        reloadDebounceTask?.cancel()
        reloadDebounceTask = nil
        activeLease?.release()
        activeLease = lease
        storageMode = .syncedFolder(name: folderURL.lastPathComponent, folderURL: folderURL)
        storageURL = CoordinatedFileIO.storeURL(in: folderURL)
        startMonitoring(folderURL: folderURL)
    }

    private func startMonitoring(folderURL: URL) {
        guard let lease = activeLease else { return }
        let presenter = StoreFilePresenter(folderURL: folderURL) { [weak self] in
            Task { @MainActor [weak self] in
                self?.scheduleDebouncedReload()
            }
        }
        lease.attachPresenter(presenter)
    }

    private func scheduleDebouncedReload() {
        reloadDebounceTask?.cancel()
        reloadDebounceTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled else { return }
            _ = await self?.reloadFromDiskIfChangedAsync()
        }
    }

    private func reconcileSelectionAfterReload() {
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
        if let selectedCourseID, course(for: selectedCourseID) != nil {
            selectedSemesterID = semester(containingCourseID: selectedCourseID)?.id
        } else {
            self.selectedCourseID = nil
            if let selectedSemesterID, semester(for: selectedSemesterID) == nil {
                self.selectedSemesterID = data.semesters.first?.id
            } else if selectedSemesterID == nil {
                self.selectedSemesterID = data.semesters.first?.id
            }
        }
        _ = save()
    }

    private func recordUndoSnapshot(_ snapshot: AppData) {
        if undoStack.last == snapshot { return }
        undoStack.append(snapshot)
        if undoStack.count > maxUndoCount {
            undoStack.removeFirst(undoStack.count - maxUndoCount)
        }
    }

    // MARK: - Semesters

    @discardableResult
    public func addSemester(name: String, academicYear: String, startDate: Date? = nil, endDate: Date? = nil) -> Semester {
        recordUndoSnapshot(data)
        let semester = Semester(
            name: name.trimmingCharacters(in: .whitespacesAndNewlines),
            academicYear: academicYear.trimmingCharacters(in: .whitespacesAndNewlines),
            startDate: startDate,
            endDate: endDate
        )
        data.semesters.append(semester)
        selectedSemesterID = semester.id
        selectedCourseID = nil
        _ = save()
        return semester
    }

    public func updateSemester(id: UUID, name: String, academicYear: String) {
        guard let semester = data.semesters.first(where: { $0.id == id }) else { return }
        updateSemester(id: id, name: name, academicYear: academicYear, startDate: semester.startDate, endDate: semester.endDate)
    }

    public func updateSemester(id: UUID, name: String, academicYear: String, startDate: Date?, endDate: Date?) {
        guard let idx = data.semesters.firstIndex(where: { $0.id == id }) else { return }
        recordUndoSnapshot(data)
        data.semesters[idx].name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        data.semesters[idx].academicYear = academicYear.trimmingCharacters(in: .whitespacesAndNewlines)
        let range = Semester.normalizedDateRange(start: startDate, end: endDate)
        data.semesters[idx].startDate = range.start
        data.semesters[idx].endDate = range.end
        _ = save()
    }

    public func currentSemester(referenceDate: Date = Date(), preferredID: UUID? = nil, calendar: Calendar = .current) -> Semester? {
        Self.resolveCurrentSemester(in: data.semesters, referenceDate: referenceDate, preferredID: preferredID, calendar: calendar)
    }

    private static func resolveCurrentSemester(
        in semesters: [Semester],
        referenceDate: Date,
        preferredID: UUID?,
        calendar: Calendar
    ) -> Semester? {
        if let preferredID, let preferred = semesters.first(where: { $0.id == preferredID }) {
            return preferred
        }
        let matching = semesters.filter { $0.contains(date: referenceDate, calendar: calendar) }
        if !matching.isEmpty {
            return matching.max { ($0.startDate ?? .distantPast) < ($1.startDate ?? .distantPast) }
        }
        return semesters.filter { $0.startDate != nil }.min {
            abs($0.startDate!.timeIntervalSince(referenceDate)) < abs($1.startDate!.timeIntervalSince(referenceDate))
        } ?? semesters.first
    }

    public func deleteSemester(id: UUID) {
        guard data.semesters.contains(where: { $0.id == id }) else { return }
        recordUndoSnapshot(data)
        if let semester = data.semesters.first(where: { $0.id == id }),
           let selectedCourseID,
           semester.courses.contains(where: { $0.id == selectedCourseID }) {
            self.selectedCourseID = nil
        }
        data.semesters.removeAll { $0.id == id }
        if selectedSemesterID == id {
            selectedSemesterID = data.semesters.first?.id
        }
        if selectedCourseID == nil && selectedSemesterID == nil {
            selectedCourseID = data.semesters.first?.courses.first?.id
            selectedSemesterID = data.semesters.first?.id
        }
        _ = save()
    }

    // MARK: - Courses

    public func course(for id: UUID?) -> Course? {
        guard let id else { return nil }
        for semester in data.semesters {
            if let found = semester.courses.first(where: { $0.id == id }) {
                return found
            }
        }
        return nil
    }

    public func semester(containingCourseID courseID: UUID?) -> Semester? {
        guard let courseID else { return nil }
        return data.semesters.first { semester in
            semester.courses.contains { $0.id == courseID }
        }
    }

    @discardableResult
    public func addCourse(
        toSemesterID semesterID: UUID,
        name: String,
        code: String,
        group: String,
        subGroup: String,
        lecturer: String = "",
        room: String = "",
        hasLecture: Bool? = nil,
        hasPractice: Bool? = nil,
        lectureLecturer: String? = nil,
        lectureRoom: String? = nil,
        practiceLecturer: String? = nil,
        practiceRoom: String? = nil,
        mode: GradingMode,
        customComponents: [GradeComponent]? = nil,
        credits: Int? = nil
    ) -> Course? {
        guard let idx = data.semesters.firstIndex(where: { $0.id == semesterID }) else { return nil }
        recordUndoSnapshot(data)

        let initialComponents: [GradeComponent]
        switch mode {
        case .standard, .gamify:
            initialComponents = data.standardPreset.makeStandardComponents()
        case .custom:
            if let customComponents, !customComponents.isEmpty {
                initialComponents = customComponents
            } else {
                initialComponents = data.standardPreset.makeCustomComponents()
            }
        }

        let normalizedCredits = credits.flatMap { $0 > 0 ? min(20, max(1, $0)) : nil }
        let resolvedHasLecture = hasLecture ?? true
        let resolvedHasPractice = hasPractice ?? false
        let cleanLecLecturer = (lectureLecturer ?? (resolvedHasLecture ? lecturer : "")).trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanLecRoom = (lectureRoom ?? (resolvedHasLecture ? room : "")).trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanPracLecturer = (practiceLecturer ?? (!resolvedHasLecture && resolvedHasPractice ? lecturer : "")).trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanPracRoom = (practiceRoom ?? (!resolvedHasLecture && resolvedHasPractice ? room : "")).trimmingCharacters(in: .whitespacesAndNewlines)

        let course = Course(
            name: name.trimmingCharacters(in: .whitespacesAndNewlines),
            code: code.trimmingCharacters(in: .whitespacesAndNewlines),
            group: group.trimmingCharacters(in: .whitespacesAndNewlines),
            subGroup: subGroup.trimmingCharacters(in: .whitespacesAndNewlines),
            lecturer: lecturer.trimmingCharacters(in: .whitespacesAndNewlines),
            room: room.trimmingCharacters(in: .whitespacesAndNewlines),
            hasLecture: resolvedHasLecture,
            hasPractice: resolvedHasPractice,
            lectureLecturer: cleanLecLecturer,
            lectureRoom: cleanLecRoom,
            practiceLecturer: cleanPracLecturer,
            practiceRoom: cleanPracRoom,
            mode: mode,
            components: initialComponents,
            gamifyBaseXP: 0,
            gamifyItems: [],
            credits: normalizedCredits
        )

        data.semesters[idx].courses.append(course)
        selectCourse(id: course.id)
        _ = save()
        return course
    }

    public func updateCourseFromForm(
        courseID: UUID,
        name: String,
        code: String,
        group: String,
        subGroup: String,
        lecturer: String = "",
        room: String = "",
        hasLecture: Bool? = nil,
        hasPractice: Bool? = nil,
        lectureLecturer: String? = nil,
        lectureRoom: String? = nil,
        practiceLecturer: String? = nil,
        practiceRoom: String? = nil,
        mode: GradingMode,
        customComponents: [GradeComponent]? = nil,
        credits: Int? = nil
    ) {
        let snapshot = data
        applyCourseMetadata(
            courseID: courseID,
            name: name,
            code: code,
            group: group,
            subGroup: subGroup,
            lecturer: lecturer,
            room: room,
            hasLecture: hasLecture,
            hasPractice: hasPractice,
            lectureLecturer: lectureLecturer,
            lectureRoom: lectureRoom,
            practiceLecturer: practiceLecturer,
            practiceRoom: practiceRoom,
            credits: credits
        )

        if let existing = course(for: courseID), existing.mode != mode {
            applyCourseMode(courseID: courseID, mode: mode)
        }

        if mode == .custom, let customComponents, !customComponents.isEmpty {
            mutateCourseRaw(courseID) { course, _ in
                let oldComponents = course.components
                var usedOldIDs = Set<UUID>()
                var merged: [GradeComponent] = []
                for item in customComponents {
                    var updated = item
                    if let matchedByID = oldComponents.first(where: { $0.id == item.id }) {
                        updated.score = matchedByID.score
                        usedOldIDs.insert(matchedByID.id)
                    } else if let matchedByName = oldComponents.first(where: {
                        !usedOldIDs.contains($0.id) &&
                        $0.name.localizedCaseInsensitiveCompare(item.name) == .orderedSame
                    }) {
                        updated.score = matchedByName.score
                        usedOldIDs.insert(matchedByName.id)
                    }
                    merged.append(updated)
                }
                course.components = merged
            }
        }

        if data != snapshot {
            recordUndoSnapshot(snapshot)
            _ = save()
        }
    }

    public func updateCourseMetadata(
        courseID: UUID,
        name: String,
        code: String,
        group: String,
        subGroup: String,
        lecturer: String = "",
        room: String = "",
        hasLecture: Bool? = nil,
        hasPractice: Bool? = nil,
        lectureLecturer: String? = nil,
        lectureRoom: String? = nil,
        practiceLecturer: String? = nil,
        practiceRoom: String? = nil,
        credits: Int? = nil
    ) {
        mutateCourse(courseID) { course, _ in
            Self.writeMetadata(
                to: &course,
                name: name,
                code: code,
                group: group,
                subGroup: subGroup,
                lecturer: lecturer,
                room: room,
                hasLecture: hasLecture,
                hasPractice: hasPractice,
                lectureLecturer: lectureLecturer,
                lectureRoom: lectureRoom,
                practiceLecturer: practiceLecturer,
                practiceRoom: practiceRoom,
                credits: credits
            )
        }
    }

    private func applyCourseMetadata(
        courseID: UUID,
        name: String,
        code: String,
        group: String,
        subGroup: String,
        lecturer: String,
        room: String,
        hasLecture: Bool?,
        hasPractice: Bool?,
        lectureLecturer: String?,
        lectureRoom: String?,
        practiceLecturer: String?,
        practiceRoom: String?,
        credits: Int?
    ) {
        mutateCourseRaw(courseID) { course, _ in
            Self.writeMetadata(
                to: &course,
                name: name,
                code: code,
                group: group,
                subGroup: subGroup,
                lecturer: lecturer,
                room: room,
                hasLecture: hasLecture,
                hasPractice: hasPractice,
                lectureLecturer: lectureLecturer,
                lectureRoom: lectureRoom,
                practiceLecturer: practiceLecturer,
                practiceRoom: practiceRoom,
                credits: credits
            )
        }
    }

    private static func writeMetadata(
        to course: inout Course,
        name: String,
        code: String,
        group: String,
        subGroup: String,
        lecturer: String,
        room: String,
        hasLecture: Bool?,
        hasPractice: Bool?,
        lectureLecturer: String?,
        lectureRoom: String?,
        practiceLecturer: String?,
        practiceRoom: String?,
        credits: Int?
    ) {
        let normalizedCredits = credits.flatMap { $0 > 0 ? min(20, max(1, $0)) : nil }
        course.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        course.code = code.trimmingCharacters(in: .whitespacesAndNewlines)
        course.group = group.trimmingCharacters(in: .whitespacesAndNewlines)
        course.subGroup = subGroup.trimmingCharacters(in: .whitespacesAndNewlines)
        course.credits = normalizedCredits

        if let hasLecture { course.hasLecture = hasLecture }
        if let hasPractice { course.hasPractice = hasPractice }

        if let lectureLecturer {
            course.lectureLecturer = lectureLecturer.trimmingCharacters(in: .whitespacesAndNewlines)
        } else if !lecturer.isEmpty && course.hasLecture {
            course.lectureLecturer = lecturer.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if let lectureRoom {
            course.lectureRoom = lectureRoom.trimmingCharacters(in: .whitespacesAndNewlines)
        } else if !room.isEmpty && course.hasLecture {
            course.lectureRoom = room.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if let practiceLecturer {
            course.practiceLecturer = practiceLecturer.trimmingCharacters(in: .whitespacesAndNewlines)
        } else if !lecturer.isEmpty && !course.hasLecture && course.hasPractice {
            course.practiceLecturer = lecturer.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if let practiceRoom {
            course.practiceRoom = practiceRoom.trimmingCharacters(in: .whitespacesAndNewlines)
        } else if !room.isEmpty && !course.hasLecture && course.hasPractice {
            course.practiceRoom = room.trimmingCharacters(in: .whitespacesAndNewlines)
        }

        course.lecturer = (course.hasLecture && !course.lectureLecturer.isEmpty)
            ? course.lectureLecturer
            : (course.hasPractice ? course.practiceLecturer : lecturer.trimmingCharacters(in: .whitespacesAndNewlines))
        course.room = (course.hasLecture && !course.lectureRoom.isEmpty)
            ? course.lectureRoom
            : (course.hasPractice ? course.practiceRoom : room.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    public func deleteCourse(id: UUID) {
        guard course(for: id) != nil else { return }
        recordUndoSnapshot(data)
        let parentSemesterID = semester(containingCourseID: id)?.id
        for idx in data.semesters.indices {
            data.semesters[idx].courses.removeAll { $0.id == id }
        }
        if selectedCourseID == id {
            selectedCourseID = nil
            selectedSemesterID = parentSemesterID ?? data.semesters.first?.id
        }
        _ = save()
    }

    @discardableResult
    public func duplicateCourse(id: UUID) -> Course? {
        for sIdx in data.semesters.indices {
            if let cIdx = data.semesters[sIdx].courses.firstIndex(where: { $0.id == id }) {
                recordUndoSnapshot(data)
                let original = data.semesters[sIdx].courses[cIdx]
                let copiedComponents = original.components.map {
                    GradeComponent(
                        id: UUID(),
                        name: $0.name,
                        weightPercent: $0.weightPercent,
                        weightPlaceholder: $0.weightPlaceholder,
                        score: $0.score
                    )
                }
                let copiedItems = original.gamifyItems.map {
                    GamifyXPItem(id: UUID(), title: $0.title, xp: $0.xp)
                }
                let duplicate = Course(
                    id: UUID(),
                    name: "\(original.name) (Bản sao)",
                    code: original.code,
                    group: original.group,
                    subGroup: original.subGroup,
                    lecturer: original.lecturer,
                    room: original.room,
                    hasLecture: original.hasLecture,
                    hasPractice: original.hasPractice,
                    lectureLecturer: original.lectureLecturer,
                    lectureRoom: original.lectureRoom,
                    practiceLecturer: original.practiceLecturer,
                    practiceRoom: original.practiceRoom,
                    mode: original.mode,
                    components: copiedComponents,
                    gamifyBaseXP: original.gamifyBaseXP,
                    gamifyItems: copiedItems,
                    credits: original.credits,
                    lastGamifyXPDelta: nil,
                    lastGamifyXPUpdatedAt: nil
                )
                data.semesters[sIdx].courses.insert(duplicate, at: cIdx + 1)
                selectCourse(id: duplicate.id)
                _ = save()
                return duplicate
            }
        }
        return nil
    }

    public func moveCourse(courseID: UUID, toSemesterID targetSemesterID: UUID, atIndex: Int? = nil) {
        guard let targetSIdx = data.semesters.firstIndex(where: { $0.id == targetSemesterID }) else { return }
        for sIdx in data.semesters.indices {
            if let cIdx = data.semesters[sIdx].courses.firstIndex(where: { $0.id == courseID }) {
                if sIdx == targetSIdx && atIndex == nil {
                    return
                }
                recordUndoSnapshot(data)
                let moved = data.semesters[sIdx].courses.remove(at: cIdx)
                if let atIndex {
                    let adjusted = (sIdx == targetSIdx && atIndex > cIdx) ? atIndex - 1 : atIndex
                    let clampedIndex = min(data.semesters[targetSIdx].courses.count, max(0, adjusted))
                    data.semesters[targetSIdx].courses.insert(moved, at: clampedIndex)
                } else {
                    data.semesters[targetSIdx].courses.append(moved)
                }
                if selectedCourseID == courseID {
                    selectedSemesterID = targetSemesterID
                }
                _ = save()
                return
            }
        }
    }

    public func reorderCourses(inSemesterID semesterID: UUID, fromOffsets: IndexSet, toOffset: Int) {
        guard let sIdx = data.semesters.firstIndex(where: { $0.id == semesterID }),
              !fromOffsets.isEmpty else { return }
        let sortedOffsets = fromOffsets.sorted()
        guard let first = sortedOffsets.first, let last = sortedOffsets.last,
              first >= 0, last < data.semesters[sIdx].courses.count else { return }

        recordUndoSnapshot(data)
        var courses = data.semesters[sIdx].courses
        let movingItems = sortedOffsets.map { courses[$0] }
        let removedBeforeDestination = sortedOffsets.filter { $0 < toOffset }.count
        for index in sortedOffsets.reversed() {
            courses.remove(at: index)
        }
        let insertIndex = min(courses.count, max(0, toOffset - removedBeforeDestination))
        courses.insert(contentsOf: movingItems, at: insertIndex)
        data.semesters[sIdx].courses = courses
        _ = save()
    }

    // MARK: - Mode & Components

    public func setCourseMode(courseID: UUID, mode: GradingMode) {
        mutateCourse(courseID) { course, standardPreset in
            applyModeTransition(on: &course, to: mode, standardPreset: standardPreset)
        }
    }

    private func applyCourseMode(courseID: UUID, mode: GradingMode) {
        mutateCourseRaw(courseID) { course, standardPreset in
            applyModeTransition(on: &course, to: mode, standardPreset: standardPreset)
        }
    }

    private func applyModeTransition(on course: inout Course, to mode: GradingMode, standardPreset: StandardPreset) {
        guard course.mode != mode else { return }
        course.mode = mode

        switch mode {
        case .standard:
            let oldComponents = course.components
            var rebuilt = standardPreset.makeStandardComponents()
            var usedOldIndices = Set<Int>()

            // Bước 1: khớp chính xác theo tên (mỗi đầu điểm cũ chỉ dùng tối đa 1 lần).
            for idx in rebuilt.indices {
                if let oldIdx = oldComponents.indices.first(where: { candidateIdx in
                    !usedOldIndices.contains(candidateIdx) &&
                    oldComponents[candidateIdx].name.localizedCaseInsensitiveCompare(rebuilt[idx].name) == .orderedSame
                }) {
                    rebuilt[idx].score = oldComponents[oldIdx].score
                    usedOldIndices.insert(oldIdx)
                }
            }

            // Bước 2: fallback theo vị trí chỉ cho đầu điểm chưa được ghép.
            for idx in rebuilt.indices where rebuilt[idx].score == nil {
                if idx < oldComponents.count && !usedOldIndices.contains(idx) {
                    rebuilt[idx].score = oldComponents[idx].score
                    usedOldIndices.insert(idx)
                }
            }

            course.components = rebuilt

        case .custom:
            // Bảo toàn tên, trọng số và thứ tự Custom hiện có; chỉ khởi tạo khi chưa có đầu điểm nào.
            if course.components.isEmpty {
                course.components = standardPreset.makeCustomComponents()
            }

        case .gamify:
            break
        }
    }

    public func addComponent(toCourseID courseID: UUID, name: String = "Đầu điểm mới") {
        mutateCourse(courseID) { course, _ in
            let newItem = GradeComponent(
                name: name,
                weightPercent: nil,
                weightPlaceholder: "0",
                score: nil
            )
            course.components.append(newItem)
            if course.mode == .standard {
                course.mode = .custom
            }
        }
    }

    public func removeComponent(courseID: UUID, componentID: UUID) {
        mutateCourse(courseID) { course, _ in
            guard course.components.count > 1 else { return }
            course.components.removeAll { $0.id == componentID }
            if course.mode == .standard {
                course.mode = .custom
            }
        }
    }

    @discardableResult
    public func moveComponent(courseID: UUID, from sourceID: UUID, to targetID: UUID) -> Bool {
        guard sourceID != targetID else { return false }
        var didMove = false
        mutateCourse(courseID) { course, standardPreset in
            guard let fromIndex = course.components.firstIndex(where: { $0.id == sourceID }),
                  let toIndex = course.components.firstIndex(where: { $0.id == targetID }) else {
                return
            }
            let moved = course.components.remove(at: fromIndex)
            course.components.insert(moved, at: toIndex)
            didMove = true
            if course.mode == .standard && !GradeCalculatorEngine.matchesStandardPreset(components: course.components, preset: standardPreset) {
                course.mode = .custom
            }
        }
        return didMove
    }

    public func restoreCourseSnapshot(_ snapshot: Course) {
        mutateCourse(snapshot.id) { course, _ in
            course.mode = snapshot.mode
            course.components = snapshot.components
            course.gamifyBaseXP = snapshot.gamifyBaseXP
            course.gamifyItems = snapshot.gamifyItems
            course.lastGamifyXPDelta = snapshot.lastGamifyXPDelta
            course.lastGamifyXPUpdatedAt = snapshot.lastGamifyXPUpdatedAt
        }
    }

    @discardableResult
    public func moveComponentToEnd(courseID: UUID, from sourceID: UUID) -> Bool {
        var didMove = false
        mutateCourse(courseID) { course, standardPreset in
            guard let fromIndex = course.components.firstIndex(where: { $0.id == sourceID }),
                  fromIndex < course.components.count - 1 else {
                return
            }
            let moved = course.components.remove(at: fromIndex)
            course.components.append(moved)
            didMove = true
            if course.mode == .standard && !GradeCalculatorEngine.matchesStandardPreset(components: course.components, preset: standardPreset) {
                course.mode = .custom
            }
        }
        return didMove
    }

    public func updateComponentName(courseID: UUID, componentID: UUID, name: String) {
        mutateCourse(courseID) { course, standardPreset in
            guard let idx = course.components.firstIndex(where: { $0.id == componentID }) else { return }
            guard course.components[idx].name != name else { return }
            course.components[idx].name = name
            if course.mode == .standard && !GradeCalculatorEngine.matchesStandardPreset(components: course.components, preset: standardPreset) {
                course.mode = .custom
            }
        }
    }

    public func updateComponentWeight(courseID: UUID, componentID: UUID, weightPercent: Double?) {
        mutateCourse(courseID) { course, standardPreset in
            guard let idx = course.components.firstIndex(where: { $0.id == componentID }) else { return }
            let clamped = weightPercent.map { min(100, max(0, $0)) }
            guard course.components[idx].weightPercent != clamped else { return }
            course.components[idx].weightPercent = clamped
            if course.mode == .standard && !GradeCalculatorEngine.matchesStandardPreset(components: course.components, preset: standardPreset) {
                course.mode = .custom
            }
        }
    }

    public func updateComponentScore(courseID: UUID, componentID: UUID, score: Double?) {
        mutateCourse(courseID) { course, _ in
            guard let idx = course.components.firstIndex(where: { $0.id == componentID }) else { return }
            let clamped = score.map { min(10, max(0, $0)) }
            guard course.components[idx].score != clamped else { return }
            course.components[idx].score = clamped
        }
    }

    // MARK: - Gamify XP

    public func setGamifyBaseXP(courseID: UUID, xp: Double) {
        mutateCourse(courseID) { course, _ in
            let safeXP = xp.isFinite ? (min(Course.maxXPValue, max(0, xp)) * 10).rounded() / 10.0 : 0
            guard abs(course.gamifyBaseXP - safeXP) > 0.0001 else { return }
            applyGamifyChange(to: &course) { $0.gamifyBaseXP = safeXP }
        }
    }

    public func adjustGamifyBaseXP(courseID: UUID, delta: Double) {
        mutateCourse(courseID) { course, _ in
            let adjusted = course.gamifyBaseXP + delta
            let safeXP = (min(Course.maxXPValue, max(0, adjusted)) * 10).rounded() / 10.0
            guard abs(course.gamifyBaseXP - safeXP) > 0.0001 else { return }
            applyGamifyChange(to: &course) { $0.gamifyBaseXP = safeXP }
        }
    }

    public func addGamifyItem(courseID: UUID, title: String, xp: Double) {
        mutateCourse(courseID) { course, _ in
            let safeXP = xp.isFinite ? (min(Course.maxXPValue, max(0, xp)) * 10).rounded() / 10.0 : 0
            let item = GamifyXPItem(
                title: title.trimmingCharacters(in: .whitespacesAndNewlines),
                xp: safeXP
            )
            applyGamifyChange(to: &course) { $0.gamifyItems.append(item) }
        }
    }

    public func updateGamifyItem(courseID: UUID, itemID: UUID, title: String, xp: Double) {
        mutateCourse(courseID) { course, _ in
            guard let idx = course.gamifyItems.firstIndex(where: { $0.id == itemID }) else { return }
            let safeXP = xp.isFinite ? (min(Course.maxXPValue, max(0, xp)) * 10).rounded() / 10.0 : 0
            applyGamifyChange(to: &course) {
                $0.gamifyItems[idx].title = title
                $0.gamifyItems[idx].xp = safeXP
            }
        }
    }

    public func removeGamifyItem(courseID: UUID, itemID: UUID) {
        mutateCourse(courseID) { course, _ in
            guard course.gamifyItems.contains(where: { $0.id == itemID }) else { return }
            applyGamifyChange(to: &course) {
                $0.gamifyItems.removeAll { $0.id == itemID }
            }
        }
    }

    private func applyGamifyChange(to course: inout Course, _ change: (inout Course) -> Void) {
        let oldTotal = course.totalXP
        change(&course)
        let delta = ((course.totalXP - oldTotal) * 10).rounded() / 10.0
        if abs(delta) >= 0.05 {
            course.lastGamifyXPDelta = delta
            course.lastGamifyXPUpdatedAt = Date()
        }
    }

    // MARK: - Presets

    @discardableResult
    public func updateStandardPreset(_ preset: StandardPreset) -> String? {
        if let error = preset.validate() {
            return error
        }
        recordUndoSnapshot(data)
        data.standardPreset = preset
        return save()
    }

    @discardableResult
    public func resetStandardPreset() -> String? {
        recordUndoSnapshot(data)
        data.standardPreset = .defaultPreset
        return save()
    }

    @discardableResult
    public func updateGamifyPreset(_ preset: GamifyPreset) -> String? {
        if let error = preset.validate() {
            return error
        }
        recordUndoSnapshot(data)
        var sorted = preset
        sorted.tiers = preset.tiers.sorted { $0.minXP < $1.minXP }
        data.gamifyPreset = sorted
        return save()
    }

    @discardableResult
    public func resetGamifyPreset() -> String? {
        recordUndoSnapshot(data)
        data.gamifyPreset = .defaultPreset
        return save()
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
    private func mutateCourse(_ courseID: UUID, _ body: (inout Course, StandardPreset) -> Void) {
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

    private func mutateCourseRaw(_ courseID: UUID, _ body: (inout Course, StandardPreset) -> Void) {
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
