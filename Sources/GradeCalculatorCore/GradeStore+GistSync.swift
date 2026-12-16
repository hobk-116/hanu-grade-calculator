import Foundation

public extension GradeStore {
    func refreshGistTokenStatus() async {
        let expectedID = gistID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !expectedID.isEmpty else {
            isGistSyncConfigured = false
            return
        }
        let generation = gistGeneration
        do {
            let hasToken = try await gistTokenStorage.loadToken() != nil
            guard gistID == expectedID, generation == gistGeneration else { return }
            isGistSyncConfigured = hasToken
        } catch {
            guard generation == gistGeneration else { return }
            gistStatusMessage = error.localizedDescription
        }
    }

    /// Kết nối đồng bộ hai chiều qua GitHub Secret Gist.
    /// Nếu để trống Gist ID, ứng dụng sẽ tự tìm Secret Gist cũ hoặc tạo mới.
    @discardableResult
    func configureAndSyncGist(token rawToken: String, gistID rawGistID: String? = nil) async -> String? {
        guard !isPersistenceLocked else {
            return L("Đang tạm khóa ghi dữ liệu để bảo vệ tệp gốc bị lỗi.", "Data writing is locked to protect the corrupted original file.")
        }
        guard !isGistSyncing, !isGistDisconnecting else { return nil }
        isGistSyncing = true
        defer { isGistSyncing = false }
        let generation = gistGeneration
        let trimmedToken = rawToken.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanedInputID = Self.extractGistID(from: rawGistID ?? "")

        do {
            let effectiveToken: String
            if trimmedToken.isEmpty {
                effectiveToken = try await gistTokenStorage.loadToken() ?? ""
            } else {
                effectiveToken = trimmedToken
            }
            guard generation == gistGeneration else { return nil }
            guard !effectiveToken.isEmpty else { throw GistSyncError.missingToken }
            var targetID = cleanedInputID
            if targetID.isEmpty {
                if let existingID = try await gistClient.findExistingSyncGist(token: effectiveToken) {
                    targetID = existingID
                }
            }

            guard generation == gistGeneration else { return nil }
            let localBytes = try encoder.encode(data)
            let localGeneration = mutationGeneration

            if targetID.isEmpty {
                let created = try await gistClient.createSecretGist(storeJSON: localBytes, token: effectiveToken)
                guard generation == gistGeneration else { return nil }
                try await gistTokenStorage.saveToken(effectiveToken)
                guard generation == gistGeneration else { return nil }
                applyGistConnectedState(gistID: created.gistID, etag: created.etag, syncedData: localBytes)
                if localGeneration != mutationGeneration {
                    lastSyncedGistData = nil
                    scheduleGistAutoPush()
                }
                gistStatusMessage = L(
                    "Đã tạo Secret Gist mới và đồng bộ \(data.briefSummary).",
                    "Created a new Secret Gist and synced \(data.briefSummary)."
                )
                return nil
            }

            let fetchResult = try await gistClient.fetchGist(
                gistID: targetID,
                token: effectiveToken,
                ifNoneMatch: nil
            )
            guard generation == gistGeneration, localGeneration == mutationGeneration else {
                return L("Dữ liệu đã thay đổi trong khi đồng bộ; hãy thử lại.", "Data changed during sync; please try again.")
            }

            guard case .updated(let snapshot) = fetchResult else {
                try await gistTokenStorage.saveToken(effectiveToken)
                guard generation == gistGeneration else { return nil }
                applyGistConnectedState(gistID: targetID, etag: gistMetadata.lastETag, syncedData: localBytes)
                if localGeneration != mutationGeneration {
                    lastSyncedGistData = nil
                    scheduleGistAutoPush()
                }
                gistStatusMessage = L("Đã kết nối GitHub Gist.", "Connected to GitHub Gist.")
                return nil
            }

            let remoteDecoded = try decoder.decode(AppData.self, from: snapshot.contentData)
            let remoteData = Self.sanitizeLoadedData(remoteDecoded).data

            let hasLocalData = !data.isEffectivelyEmpty
            let hasRemoteData = !remoteData.isEffectivelyEmpty

            if !hasLocalData && hasRemoteData {
                applyRemoteGistData(remoteData)
                let savedBytes = try encoder.encode(data)
                let appliedGeneration = mutationGeneration
                try await gistTokenStorage.saveToken(effectiveToken)
                guard generation == gistGeneration else { return nil }
                applyGistConnectedState(gistID: snapshot.gistID, etag: snapshot.etag, syncedData: savedBytes)
                if appliedGeneration != mutationGeneration {
                    lastSyncedGistData = nil
                    scheduleGistAutoPush()
                }
                gistStatusMessage = L(
                    "Đã kết nối GitHub Gist và tải \(data.briefSummary).",
                    "Connected to GitHub Gist and downloaded \(data.briefSummary)."
                )
                return nil
            } else if hasLocalData && !hasRemoteData {
                let updated = try await gistClient.updateGist(
                    gistID: snapshot.gistID,
                    storeJSON: localBytes,
                    token: effectiveToken
                )
                guard generation == gistGeneration else { return nil }
                try await gistTokenStorage.saveToken(effectiveToken)
                guard generation == gistGeneration else { return nil }
                applyGistConnectedState(gistID: updated.gistID, etag: updated.etag, syncedData: localBytes)
                if localGeneration != mutationGeneration {
                    lastSyncedGistData = nil
                    scheduleGistAutoPush()
                }
                gistStatusMessage = L(
                    "Đã kết nối GitHub Gist và tải lên \(data.briefSummary).",
                    "Connected to GitHub Gist and uploaded \(data.briefSummary)."
                )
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
                let appliedGeneration = mutationGeneration
                let updated = try await gistClient.updateGist(
                    gistID: snapshot.gistID,
                    storeJSON: mergedBytes,
                    token: effectiveToken
                )
                guard generation == gistGeneration else { return nil }
                try await gistTokenStorage.saveToken(effectiveToken)
                guard generation == gistGeneration else { return nil }
                applyGistConnectedState(gistID: updated.gistID, etag: updated.etag, syncedData: mergedBytes)
                if appliedGeneration != mutationGeneration {
                    lastSyncedGistData = nil
                    scheduleGistAutoPush()
                }
                gistStatusMessage = L(
                    "Đã gộp dữ liệu hai máy và đồng bộ lên GitHub Gist (\(merged.briefSummary)).",
                    "Merged data from both devices and synced to GitHub Gist (\(merged.briefSummary))."
                )
                return nil
            } else {
                try await gistTokenStorage.saveToken(effectiveToken)
                guard generation == gistGeneration else { return nil }
                applyGistConnectedState(gistID: snapshot.gistID, etag: snapshot.etag, syncedData: localBytes)
                if localGeneration != mutationGeneration {
                    lastSyncedGistData = nil
                    scheduleGistAutoPush()
                }
                gistStatusMessage = L(
                    "Đã kết nối GitHub Gist (dữ liệu hai máy đang khớp).",
                    "Connected to GitHub Gist (data is in sync across devices)."
                )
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
    func syncWithGistNow() async -> String? {
        guard isGistSyncConfigured, !gistID.isEmpty, !isPersistenceLocked else { return nil }
        guard !isGistSyncing, !isGistDisconnecting else { return nil }
        isGistSyncing = true
        defer { isGistSyncing = false }

        do {
            let generation = gistGeneration
            guard let token = try await gistTokenStorage.loadToken(), !token.isEmpty else {
                throw GistSyncError.missingToken
            }
            guard generation == gistGeneration else { return nil }
            let localBytes = try encoder.encode(data)
            let localGeneration = mutationGeneration
            let localChanged = (lastSyncedGistData == nil) || (localBytes != lastSyncedGistData)

            let fetchResult = try await gistClient.fetchGist(
                gistID: gistID,
                token: token,
                ifNoneMatch: gistMetadata.lastETag
            )
            guard generation == gistGeneration, localGeneration == mutationGeneration else {
                return L("Dữ liệu đã thay đổi trong khi đồng bộ; hãy thử lại.", "Data changed during sync; please try again.")
            }

            switch fetchResult {
            case .notModified:
                if localChanged {
                    let updated = try await gistClient.updateGist(
                        gistID: gistID,
                        storeJSON: localBytes,
                        token: token
                    )
                    guard generation == gistGeneration, localGeneration == mutationGeneration else {
                        return L("Dữ liệu đã thay đổi trong khi đồng bộ; hãy thử lại.", "Data changed during sync; please try again.")
                    }
                    applyGistConnectedState(gistID: updated.gistID, etag: updated.etag, syncedData: localBytes)
                    gistStatusMessage = L("Đã đồng bộ thay đổi lên GitHub Gist.", "Synced changes to GitHub Gist.")
                } else {
                    let now = Date()
                    gistLastSyncedAt = now
                    gistMetadata.lastSyncedAt = now
                    gistStatusMessage = L("Dữ liệu đã là bản mới nhất trên GitHub Gist.", "Data is already up to date on GitHub Gist.")
                }
                return nil

            case .updated(let snapshot):
                let remoteDecoded = try decoder.decode(AppData.self, from: snapshot.contentData)
                let remoteData = Self.sanitizeLoadedData(remoteDecoded).data

                if remoteData == data {
                    applyGistConnectedState(gistID: snapshot.gistID, etag: snapshot.etag, syncedData: localBytes)
                    gistStatusMessage = L("Dữ liệu đã khớp với GitHub Gist.", "Data matches GitHub Gist.")
                    return nil
                }

                if !localChanged || (lastSyncedGistData == nil && data.isEffectivelyEmpty) {
                    applyRemoteGistData(remoteData)
                    let savedBytes = try encoder.encode(data)
                    applyGistConnectedState(gistID: snapshot.gistID, etag: snapshot.etag, syncedData: savedBytes)
                    gistStatusMessage = L(
                        "Đã tải dữ liệu mới nhất từ GitHub Gist (\(data.briefSummary)).",
                        "Downloaded latest data from GitHub Gist (\(data.briefSummary))."
                    )
                    return nil
                }

                // Cả hai máy cùng có thay đổi -> sao lưu cục bộ rồi gộp ba chiều an toàn và đẩy lên Gist.
                _ = CoordinatedFileIO.writeBackup(
                    data: localBytes,
                    prefix: "gist-conflict",
                    in: storageURL.deletingLastPathComponent()
                )
                let baseData = lastSyncedGistData.flatMap { try? decoder.decode(AppData.self, from: $0) }
                let merged = AppDataMerger.mergeThreeWay(base: baseData, local: data, remote: remoteData)
                applyRemoteGistData(merged)
                let mergedBytes = try encoder.encode(merged)
                let appliedGeneration = mutationGeneration
                let updated = try await gistClient.updateGist(
                    gistID: snapshot.gistID,
                    storeJSON: mergedBytes,
                    token: token
                )
                guard generation == gistGeneration, appliedGeneration == mutationGeneration else {
                    return L("Dữ liệu đã thay đổi trong khi đồng bộ; hãy thử lại.", "Data changed during sync; please try again.")
                }
                applyGistConnectedState(gistID: updated.gistID, etag: updated.etag, syncedData: mergedBytes)
                gistStatusMessage = L(
                    "Đã gộp thay đổi từ hai máy và cập nhật GitHub Gist.",
                    "Merged changes from both devices and updated GitHub Gist."
                )
                return nil
            }
        } catch {
            let message = error.localizedDescription
            gistStatusMessage = message
            return message
        }
    }

    func disconnectGistSync() {
        Task { _ = await disconnectGistSyncAsync() }
    }

    @discardableResult
    func disconnectGistSyncAsync() async -> String? {
        guard !isGistDisconnecting else { return nil }
        isGistDisconnecting = true
        defer { isGistDisconnecting = false }
        gistGeneration &+= 1
        gistPushDebounceTask?.cancel()
        gistPushDebounceTask = nil
        do {
            try await gistTokenStorage.deleteToken()
        } catch {
            gistStatusMessage = error.localizedDescription
            return error.localizedDescription
        }
        gistMetadata.clear()
        gistID = ""
        isGistSyncConfigured = false
        gistLastSyncedAt = nil
        lastSyncedGistData = nil
        gistStatusMessage = L(
            "Đã ngắt đồng bộ GitHub Gist. Dữ liệu hiện có trên máy vẫn được giữ nguyên.",
            "Disconnected GitHub Gist sync. Your local data remains intact."
        )
        return nil
    }
}

extension GradeStore {
    func scheduleGistAutoPush() {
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
}
