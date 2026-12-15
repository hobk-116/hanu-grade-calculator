import Foundation

enum SyncedFolderIO {
    static func read(at url: URL, presenter: StoreFilePresenter?) async -> Result<Data?, Error> {
        do {
            try Task.checkCancellation()
            let data = try CoordinatedFileIO.coordinatedRead(at: url, presenter: presenter)
            try Task.checkCancellation()
            return .success(data)
        } catch {
            return .failure(error)
        }
    }
}

public extension GradeStore {
    /// Kết nối thư mục dùng chung (ví dụ iCloud Drive/Grade Calculator) theo mô hình Obsidian.
    /// Không bao giờ âm thầm ghi đè khi cả hai bên cùng có dữ liệu khác nhau.
    @discardableResult
    func connectSyncedFolder(
        _ folderURL: URL,
        persistBookmark: Bool = true
    ) -> String? {
        bookmarkStorage.isDefaultAutoSyncDisabled = false
        if case .syncedFolder(_, let currentFolder) = storageMode,
           currentFolder.standardizedFileURL == folderURL.standardizedFileURL {
            _ = reloadFromDiskIfChanged()
            syncStatusMessage = L(
                "Đã đồng bộ với thư mục \(folderURL.lastPathComponent).",
                "Synced with folder \(folderURL.lastPathComponent)."
            )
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
            let message = L(
                "Không thể truy cập thư mục đồng bộ: \(error.localizedDescription)",
                "Could not access sync folder: \(error.localizedDescription)"
            )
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
    func connectSyncedFolderAsync(
        _ folderURL: URL,
        persistBookmark: Bool = true
    ) async -> String? {
        bookmarkStorage.isDefaultAutoSyncDisabled = false
        if case .syncedFolder(_, let currentFolder) = storageMode,
           currentFolder.standardizedFileURL == folderURL.standardizedFileURL {
            let reloaded = await reloadFromDiskIfChangedAsync()
            if reloaded {
                syncStatusMessage = L(
                    "Đã nạp bản dữ liệu mới từ thư mục \(folderURL.lastPathComponent).",
                    "Loaded new data from folder \(folderURL.lastPathComponent)."
                )
            } else {
                syncStatusMessage = L(
                    "Đang đồng bộ với thư mục \(folderURL.lastPathComponent).",
                    "Syncing with folder \(folderURL.lastPathComponent)."
                )
            }
            return nil
        }

        let didStart = folderURL.startAccessingSecurityScopedResource()
        let candidateLease = SyncResourceLease(
            folderURL: folderURL,
            didStartSecurityScope: didStart
        )
        let targetFileURL = CoordinatedFileIO.storeURL(in: folderURL)

        let readResult = await SyncedFolderIO.read(at: targetFileURL, presenter: nil)

        switch readResult {
        case .failure(let error):
            candidateLease.release()
            let message = L(
                "Không thể truy cập thư mục đồng bộ: \(error.localizedDescription)",
                "Could not access sync folder: \(error.localizedDescription)"
            )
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

    /// Nạp dữ liệu một lần từ một tệp store.json bất kỳ (tự tạo bản sao lưu dữ liệu hiện có trước khi thay).
    @discardableResult
    func importStoreFileAsync(from fileURL: URL) async -> String? {
        let didStart = fileURL.startAccessingSecurityScopedResource()
        defer {
            if didStart {
                fileURL.stopAccessingSecurityScopedResource()
            }
        }

        let readResult = await SyncedFolderIO.read(at: fileURL, presenter: nil)

        let raw: Data
        switch readResult {
        case .failure(let error):
            let message = L(
                "Không thể đọc tệp đã chọn: \(error.localizedDescription)",
                "Could not read the selected file: \(error.localizedDescription)"
            )
            storageWarning = message
            return message
        case .success(let maybeRaw):
            guard let existing = maybeRaw else {
                let message = L("Không tìm thấy nội dung trong tệp đã chọn.", "No content found in the selected file.")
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
                syncStatusMessage = L(
                    "Đã nhập \(sanitized.briefSummary) từ tệp \(fileURL.lastPathComponent).",
                    "Imported \(sanitized.briefSummary) from \(fileURL.lastPathComponent)."
                )
            }
            return saveErr
        } catch {
            let message = L(
                "Tệp \(fileURL.lastPathComponent) không đúng định dạng store.json.",
                "File \(fileURL.lastPathComponent) is not a valid store.json format."
            )
            storageWarning = message
            return message
        }
    }

    @discardableResult
    func resolvePendingSyncConflict(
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
                let message = L(
                    "Không thể lưu quyền truy cập lâu dài cho thư mục đồng bộ: \(error.localizedDescription)",
                    "Could not save persistent access permission for sync folder: \(error.localizedDescription)"
                )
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
            self.syncStatusMessage = L(
                "Đã nạp dữ liệu từ thư mục \(conflict.folderName) (đã sao lưu bản cục bộ cũ).",
                "Loaded data from \(conflict.folderName) (previous local copy backed up)."
            )
            return nil

        case .overwriteRemoteWithLocal:
            if let remoteEncoded {
                _ = CoordinatedFileIO.writeBackup(data: remoteEncoded, prefix: "backup", in: folderURL)
            }
            self.data = conflict.localData
            self.lastKnownDiskData = nil
            let err = save()
            if err == nil {
                self.syncStatusMessage = L(
                    "Đã ghi dữ liệu hiện tại lên \(conflict.folderName) (đã sao lưu bản cũ trên thư mục đồng bộ).",
                    "Uploaded current data to \(conflict.folderName) (previous remote copy backed up)."
                )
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
                self.syncStatusMessage = L(
                    "Đã gộp dữ liệu hai bên vào \(conflict.folderName) và tạo bản sao lưu an toàn.",
                    "Merged both copies into \(conflict.folderName) with safety backups."
                )
            }
            return err
        }
    }

    @discardableResult
    func resolvePendingSyncConflictAsync(
        _ resolution: SyncConflictResolution,
        persistBookmark: Bool = true
    ) async -> String? {
        guard !Task.isCancelled else { return nil }
        return resolvePendingSyncConflict(resolution, persistBookmark: persistBookmark)
    }

    func cancelPendingSyncConflict() {
        stagedConflictLease?.release()
        stagedConflictLease = nil
        pendingSyncConflict = nil
    }

    /// Ngắt kết nối thư mục đồng bộ để quay lại tệp cục bộ mặc định (ví dụ ~/Library/Application Support/GradeCalculator/store.json).
    @discardableResult
    func disconnectSyncedFolder(copySyncedDataToLocal: Bool = false) -> String? {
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
                syncStatusMessage = L(
                    "Đã chuyển về lưu cục bộ và mang theo bản dữ liệu mới nhất.",
                    "Switched to local storage while keeping your latest data."
                )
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
            syncStatusMessage = L(
                "Đã quay về sử dụng dữ liệu cục bộ sẵn có trên máy.",
                "Switched back to existing local data on this device."
            )
            return nil
        }
    }

    @discardableResult
    func disconnectSyncedFolderAsync(copySyncedDataToLocal: Bool = false) async -> String? {
        guard !Task.isCancelled else { return nil }
        return disconnectSyncedFolder(copySyncedDataToLocal: copySyncedDataToLocal)
    }

    /// Kiểm tra và tự nạp lại store.json nếu thiết bị kia vừa cập nhật.
    @discardableResult
    func reloadFromDiskIfChanged() -> Bool {
        guard !isPersistenceLocked else { return false }
        do {
            guard let raw = try CoordinatedFileIO.coordinatedRead(
                at: storageURL,
                presenter: activeLease?.presenter
            ) else {
                return false
            }
            return applyDiskDataIfChanged(raw)
        } catch {
            storageWarning = L("Không thể đọc dữ liệu: \(error.localizedDescription)", "Could not read data: \(error.localizedDescription)")
            return false
        }
    }

    /// Phiên bản bất đồng bộ cho UI: đọc tệp iCloud ngoài MainActor rồi mới áp dụng nếu có thay đổi.
    @discardableResult
    func reloadFromDiskIfChangedAsync() async -> Bool {
        guard !isPersistenceLocked else { return false }
        let fileURL = storageURL
        let presenter = activeLease?.presenter
        let initialMutation = mutationGeneration

        let result = await SyncedFolderIO.read(at: fileURL, presenter: presenter)

        guard !Task.isCancelled,
              fileURL == storageURL,
              !isPersistenceLocked,
              initialMutation == mutationGeneration else { return false }
        let raw: Data
        do {
            guard let bytes = try result.get() else { return false }
            raw = bytes
        } catch {
            storageWarning = L("Không thể đọc dữ liệu: \(error.localizedDescription)", "Could not read data: \(error.localizedDescription)")
            return false
        }
        return applyDiskDataIfChanged(raw)
    }
}

extension GradeStore {
    private func applyDiskDataIfChanged(_ raw: Data) -> Bool {
        if raw == lastKnownDiskData {
            if storageMode.isSynced {
                lastSyncedAt = Date()
            }
            return false
        }

        let decoded: AppData
        do {
            decoded = try decoder.decode(AppData.self, from: raw)
        } catch {
            storageWarning = L("Không thể đọc dữ liệu: \(error.localizedDescription)", "Could not read data: \(error.localizedDescription)")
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
                syncStatusMessage = L(
                    "Đã cập nhật dữ liệu mới từ thư mục đồng bộ.",
                    "Updated with new data from sync folder."
                )
            }
            return true
        }
        return false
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
                let message = L(
                    "Tệp store.json trong thư mục đã chọn không đúng định dạng nên chưa thể kết nối.",
                    "The store.json file in the selected folder is invalid and cannot be connected."
                )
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
                let message = L(
                    "Không thể lưu quyền truy cập lâu dài cho thư mục đồng bộ: \(error.localizedDescription)",
                    "Could not save persistent access permission for sync folder: \(error.localizedDescription)"
                )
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
            self.syncStatusMessage = L(
                "Đã nạp dữ liệu từ thư mục \(folderURL.lastPathComponent).",
                "Loaded data from folder \(folderURL.lastPathComponent)."
            )
            return nil
        } else {
            // Thư mục đồng bộ chưa có dữ liệu -> sao chép dữ liệu hiện tại sang (giữ nguyên tệp cục bộ gốc).
            self.lastKnownDiskData = nil
            self.isPersistenceLocked = false
            let saveError = save()
            if saveError == nil {
                self.syncStatusMessage = L(
                    "Đã sao chép dữ liệu hiện tại sang thư mục \(folderURL.lastPathComponent).",
                    "Copied current data to folder \(folderURL.lastPathComponent)."
                )
            }
            return saveError
        }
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

    func startMonitoring(folderURL: URL) {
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
}
