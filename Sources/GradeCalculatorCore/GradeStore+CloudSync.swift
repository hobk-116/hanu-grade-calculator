import Foundation

public enum CloudLoginOutcome: Sendable, Equatable {
    case signedIn
    case requires2FA(challengeToken: String)
    case failed(String)
}

public extension GradeStore {
    func refreshCloudSyncStatus() async {
        let syncGen = cloudSyncGeneration
        let storedUserID = cloudMetadata.userID.trimmingCharacters(in: .whitespacesAndNewlines)
        cloudUserEmail = cloudMetadata.userEmail
        isCloud2FAEnabled = cloudMetadata.is2FAEnabled
        cloudLastSyncedAt = cloudMetadata.lastSyncedAt
        if cloudMetadata.needsReauth {
            isCloudSyncConfigured = false
            setCloudNeedsReauth(true)
            if isForegroundSyncActive { startNetworkMonitoring() }
            return
        }
        guard !storedUserID.isEmpty else {
            isCloudSyncConfigured = false
            return
        }
        do {
            let secrets = try await cloudSecretStorage.loadSecrets()
            guard syncGen == cloudSyncGeneration else { return }
            isCloudSyncConfigured = secrets != nil
            if isCloudSyncConfigured && isForegroundSyncActive {
                startNetworkMonitoring()
                startCloudPollingLoop()
            }
        } catch {
            guard syncGen == cloudSyncGeneration else { return }
            isCloudSyncConfigured = false
            cloudStatusMessage = error.localizedDescription
        }
    }

    @discardableResult
    func updateCloudServerURL(_ raw: String) -> String? {
        guard !isCloudSyncConfigured && !cloudNeedsReauth else {
            return L(
                "Vui lòng đăng xuất đồng bộ đám mây trước khi đổi địa chỉ máy chủ.",
                "Please sign out of Cloud Sync before changing the server URL."
            )
        }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            let fallback = CloudSyncConfig.defaultServerURL
            cloudServerURL = fallback
            cloudMetadata.serverURLString = nil
            cloudStatusMessage = L(
                "Đã đặt lại máy chủ đồng bộ về mặc định.",
                "Reset sync server URL to default."
            )
            return nil
        }
        guard let validated = CloudSyncConfig.validatedServerURL(from: trimmed) else {
            return CloudSyncError.invalidServerURL.localizedDescription
        }
        cloudServerURL = validated
        cloudMetadata.serverURLString = validated.absoluteString
        cloudStatusMessage = L(
            "Đã cập nhật địa chỉ máy chủ đồng bộ.",
            "Updated sync server URL."
        )
        return nil
    }

    @discardableResult
    func registerCloudAccount(email rawEmail: String, password: String) async -> String? {
        let email = CloudSyncCrypto.normalizeEmail(rawEmail)
        guard Self.isValidEmailFormat(email) else {
            let msg = CloudSyncError.invalidEmail.localizedDescription
            cloudStatusMessage = msg
            return msg
        }
        guard password.count >= 8 else {
            let msg = CloudSyncError.passwordTooShort.localizedDescription
            cloudStatusMessage = msg
            return msg
        }
        guard !isPersistenceLocked else {
            let msg = L(
                "Đang tạm khóa ghi dữ liệu để bảo vệ tệp gốc bị lỗi.",
                "Overwriting is temporarily locked to protect the corrupted local file."
            )
            cloudStatusMessage = msg
            return msg
        }

        cloudSyncGeneration &+= 1
        let syncGen = cloudSyncGeneration
        prepareCloudSignIn()
        isCloudSyncing = true
        defer { if syncGen == cloudSyncGeneration { isCloudSyncing = false } }

        do {
            let salt = try CloudSyncCrypto.randomBytes(count: 16)
            let iterations = CloudSyncCrypto.defaultPBKDF2Iterations
            let secrets = try await CloudSyncCrypto.deriveMasterSecrets(
                password: password,
                salt: salt,
                iterations: iterations
            )
            guard syncGen == cloudSyncGeneration else { return nil }

            let dek = try CloudSyncCrypto.randomBytes(count: 32)
            let wrappedDEK = try CloudSyncCrypto.wrapDEK(dek, with: secrets.kek, emailNormalized: email)
            let session = try await cloudClient.register(
                serverURL: cloudServerURL,
                email: email,
                kdfSalt: salt,
                kdfIterations: iterations,
                authVerifier: secrets.authVerifier,
                wrappedDEK: wrappedDEK
            )
            guard syncGen == cloudSyncGeneration else { return nil }

            try await finalizeCloudSignIn(session: session, dek: dek, expectedSyncGen: syncGen)
            guard syncGen == cloudSyncGeneration else { return nil }

            let syncErr = await syncWithCloudNow(trigger: .manual)
            guard syncGen == cloudSyncGeneration else { return nil }
            startPollingAfterSignIn()
            if let syncErr {
                cloudStatusMessage = syncErr
            } else {
                cloudStatusMessage = L(
                    "Đã tạo tài khoản và đồng bộ \(data.briefSummary) lên đám mây.",
                    "Account created and synced \(data.briefSummary) to the cloud."
                )
            }
            return syncErr
        } catch {
            guard syncGen == cloudSyncGeneration else { return nil }
            let msg = error.localizedDescription
            cloudStatusMessage = msg
            return msg
        }
    }

    func loginCloudAccount(email rawEmail: String, password: String) async -> CloudLoginOutcome {
        let email = CloudSyncCrypto.normalizeEmail(rawEmail)
        guard Self.isValidEmailFormat(email) else {
            let msg = CloudSyncError.invalidEmail.localizedDescription
            cloudStatusMessage = msg
            return .failed(msg)
        }
        guard !password.isEmpty else {
            let msg = CloudSyncCryptoError.invalidPassword.localizedDescription
            cloudStatusMessage = msg
            return .failed(msg)
        }

        cloudSyncGeneration &+= 1
        let syncGen = cloudSyncGeneration
        prepareCloudSignIn()
        isCloudSyncing = true
        defer { if syncGen == cloudSyncGeneration { isCloudSyncing = false } }

        do {
            let kdf = try await cloudClient.fetchKDFParams(serverURL: cloudServerURL, email: email)
            guard syncGen == cloudSyncGeneration else { return .failed("") }

            let derived = try await CloudSyncCrypto.deriveMasterSecrets(
                password: password,
                salt: kdf.kdfSalt,
                iterations: kdf.kdfIterations
            )
            guard syncGen == cloudSyncGeneration else { return .failed("") }

            let result = try await cloudClient.login(
                serverURL: cloudServerURL,
                email: email,
                authVerifier: derived.authVerifier
            )
            guard syncGen == cloudSyncGeneration else { return .failed("") }

            switch result {
            case .requires2FA(let challengeToken):
                cloudStatusMessage = CloudSyncError.twoFactorRequired(challengeToken: challengeToken).localizedDescription
                return .requires2FA(challengeToken: challengeToken)

            case .authenticated(let session):
                let dek = try CloudSyncCrypto.unwrapDEK(
                    session.wrappedDEK,
                    with: derived.kek,
                    emailNormalized: session.email
                )
                try await finalizeCloudSignIn(session: session, dek: dek, expectedSyncGen: syncGen)
                guard syncGen == cloudSyncGeneration else { return .failed("") }
                let syncErr = await syncWithCloudNow(trigger: .manual)
                guard syncGen == cloudSyncGeneration else { return .failed("") }
                startPollingAfterSignIn()
                if let syncErr {
                    cloudStatusMessage = syncErr
                    return .failed(syncErr)
                }
                cloudStatusMessage = L(
                    "Đã đăng nhập và đồng bộ \(data.briefSummary).",
                    "Signed in and synced \(data.briefSummary)."
                )
                return .signedIn
            }
        } catch {
            guard syncGen == cloudSyncGeneration else { return .failed("") }
            let msg = error.localizedDescription
            cloudStatusMessage = msg
            return .failed(msg)
        }
    }

    @discardableResult
    func verifyCloudLogin2FA(
        email rawEmail: String,
        password: String,
        challengeToken: String,
        code: String
    ) async -> String? {
        let trimmedCode = code.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedCode.isEmpty else {
            let msg = CloudSyncError.missingTwoFactorCode.localizedDescription
            cloudStatusMessage = msg
            return msg
        }

        let email = CloudSyncCrypto.normalizeEmail(rawEmail)
        let syncGen = cloudSyncGeneration
        prepareCloudSignIn()
        isCloudSyncing = true
        defer { if syncGen == cloudSyncGeneration { isCloudSyncing = false } }

        do {
            let kdf = try await cloudClient.fetchKDFParams(serverURL: cloudServerURL, email: email)
            guard syncGen == cloudSyncGeneration else { return nil }

            let derived = try await CloudSyncCrypto.deriveMasterSecrets(
                password: password,
                salt: kdf.kdfSalt,
                iterations: kdf.kdfIterations
            )
            guard syncGen == cloudSyncGeneration else { return nil }

            let session = try await cloudClient.verifyLogin2FA(
                serverURL: cloudServerURL,
                challengeToken: challengeToken,
                code: trimmedCode
            )
            guard syncGen == cloudSyncGeneration else { return nil }

            let dek = try CloudSyncCrypto.unwrapDEK(
                session.wrappedDEK,
                with: derived.kek,
                emailNormalized: session.email
            )
            try await finalizeCloudSignIn(session: session, dek: dek, expectedSyncGen: syncGen)
            guard syncGen == cloudSyncGeneration else { return nil }

            let syncErr = await syncWithCloudNow(trigger: .manual)
            guard syncGen == cloudSyncGeneration else { return nil }
            startPollingAfterSignIn()
            if syncErr == nil {
                cloudStatusMessage = L(
                    "Đã xác thực 2FA và đồng bộ \(data.briefSummary).",
                    "Verified 2FA and synced \(data.briefSummary)."
                )
            }
            return syncErr
        } catch {
            guard syncGen == cloudSyncGeneration else { return nil }
            let msg = error.localizedDescription
            cloudStatusMessage = msg
            return msg
        }
    }

    func beginCloud2FASetup() async -> Result<CloudTwoFactorSetup, Error> {
        do {
            guard let secrets = try await cloudSecretStorage.loadSecrets() else {
                throw CloudSyncError.notSignedIn
            }
            let setup = try await cloudClient.setup2FA(
                serverURL: cloudServerURL,
                sessionToken: secrets.sessionToken
            )
            return .success(setup)
        } catch {
            cloudStatusMessage = error.localizedDescription
            return .failure(error)
        }
    }

    func confirmCloud2FASetup(code: String) async -> Result<[String], Error> {
        let trimmed = code.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return .failure(CloudSyncError.missingTwoFactorCode)
        }
        do {
            guard let secrets = try await cloudSecretStorage.loadSecrets() else {
                throw CloudSyncError.notSignedIn
            }
            let recoveryCodes = try await cloudClient.confirm2FA(
                serverURL: cloudServerURL,
                sessionToken: secrets.sessionToken,
                code: trimmed
            )
            isCloud2FAEnabled = true
            cloudMetadata.is2FAEnabled = true
            cloudStatusMessage = L(
                "Đã bật xác thực 2 lớp (2FA). Hãy lưu lại các mã khôi phục.",
                "Two-factor authentication (2FA) enabled. Save your recovery codes."
            )
            return .success(recoveryCodes)
        } catch {
            cloudStatusMessage = error.localizedDescription
            return .failure(error)
        }
    }

    @discardableResult
    func disableCloud2FA(code: String) async -> String? {
        let trimmed = code.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return CloudSyncError.missingTwoFactorCode.localizedDescription
        }
        do {
            guard let secrets = try await cloudSecretStorage.loadSecrets() else {
                throw CloudSyncError.notSignedIn
            }
            try await cloudClient.disable2FA(
                serverURL: cloudServerURL,
                sessionToken: secrets.sessionToken,
                code: trimmed
            )
            isCloud2FAEnabled = false
            cloudMetadata.is2FAEnabled = false
            cloudStatusMessage = L(
                "Đã tắt xác thực 2 lớp (2FA).",
                "Two-factor authentication (2FA) disabled."
            )
            return nil
        } catch {
            let msg = error.localizedDescription
            cloudStatusMessage = msg
            return msg
        }
    }

    func createQuickLinkQRPayload() async -> Result<String, Error> {
        do {
            guard let secrets = try await cloudSecretStorage.loadSecrets() else {
                throw CloudSyncError.notSignedIn
            }
            let transportKey = try CloudSyncCrypto.randomBytes(count: 32)
            let encryptedDEK = try CloudSyncCrypto.encryptQuickLinkDEK(secrets.dek, transportKey: transportKey)
            let tokenResult = try await cloudClient.createLinkToken(
                serverURL: cloudServerURL,
                sessionToken: secrets.sessionToken,
                encryptedPayload: encryptedDEK
            )
            let uri = CloudSyncCrypto.makeQuickLinkURI(
                serverURL: cloudServerURL,
                linkToken: tokenResult.linkToken,
                transportKey: transportKey
            )
            return .success(uri)
        } catch {
            cloudStatusMessage = error.localizedDescription
            return .failure(error)
        }
    }

    @discardableResult
    func connectViaQuickLinkQRPayload(_ rawURI: String) async -> String? {
        cloudSyncGeneration &+= 1
        let syncGen = cloudSyncGeneration
        prepareCloudSignIn()
        isCloudSyncing = true
        defer { if syncGen == cloudSyncGeneration { isCloudSyncing = false } }

        do {
            let parsed = try CloudSyncCrypto.parseQuickLinkURI(rawURI)
            guard let validatedServer = CloudSyncConfig.validatedServerURL(from: parsed.serverURL.absoluteString) else {
                throw CloudSyncError.invalidServerURL
            }
            guard validatedServer.scheme == cloudServerURL.scheme,
                  validatedServer.host == cloudServerURL.host,
                  validatedServer.port == cloudServerURL.port else {
                throw CloudSyncError.invalidServerURL
            }
            let exchange = try await cloudClient.exchangeLinkToken(
                serverURL: validatedServer,
                linkToken: parsed.linkToken
            )
            guard syncGen == cloudSyncGeneration else { return nil }

            let dek = try CloudSyncCrypto.decryptQuickLinkDEK(
                exchange.encryptedPayload,
                transportKey: parsed.transportKey
            )

            let session = CloudAuthSession(
                sessionToken: exchange.sessionToken,
                userID: exchange.userID,
                email: exchange.email,
                totpEnabled: exchange.totpEnabled,
                wrappedDEK: ""
            )
            try await finalizeCloudSignIn(session: session, dek: dek, expectedSyncGen: syncGen)
            guard syncGen == cloudSyncGeneration else { return nil }

            let syncErr = await syncWithCloudNow(trigger: .manual)
            guard syncGen == cloudSyncGeneration else { return nil }
            startPollingAfterSignIn()
            if syncErr == nil {
                cloudStatusMessage = L(
                    "Đã liên kết nhanh và đồng bộ \(data.briefSummary).",
                    "Quick-linked and synced \(data.briefSummary)."
                )
            }
            return syncErr
        } catch {
            guard syncGen == cloudSyncGeneration else { return nil }
            let msg = error.localizedDescription
            cloudStatusMessage = msg
            return msg
        }
    }

    @discardableResult
    func logoutCloudAccount(deleteRemoteVault: Bool = false) async -> String? {
        cloudSyncGeneration &+= 1
        let syncGen = cloudSyncGeneration
        cloudPushDebounceTask?.cancel()
        cloudPushDebounceTask = nil
        cloudPollTask?.cancel()
        cloudPollTask = nil
        cloudReconnectTask?.cancel()
        cloudReconnectTask = nil
        isCloudSyncInFlight = false
        cloudSyncPendingFollowUp = false

        var remoteError: String?
        do {
            if let secrets = try await cloudSecretStorage.loadSecrets() {
                do {
                    try await cloudClient.logout(
                        serverURL: cloudServerURL,
                        sessionToken: secrets.sessionToken,
                        deleteVault: deleteRemoteVault
                    )
                } catch {
                    remoteError = error.localizedDescription
                }
            } else if deleteRemoteVault {
                remoteError = L("Không có thông tin phiên để xóa dữ liệu trên đám mây.", "No session credentials available to delete cloud data.")
            }
        } catch {
            if deleteRemoteVault { remoteError = error.localizedDescription }
        }
        guard syncGen == cloudSyncGeneration else { return nil }

        if deleteRemoteVault, let remoteError {
            cloudStatusMessage = remoteError
            if isForegroundSyncActive && isCloudSyncConfigured {
                startCloudPollingLoop()
            }
            return remoteError
        }

        do {
            try await cloudSecretStorage.deleteSecrets()
        } catch {
            guard syncGen == cloudSyncGeneration else { return nil }
            cloudStatusMessage = error.localizedDescription
            return error.localizedDescription
        }
        guard syncGen == cloudSyncGeneration else { return nil }

        cloudMetadata.clearSessionMetadata(keepServerURL: true)
        setCloudNeedsReauth(false)
        setCloudPendingChanges(false)
        cloudAttentionReason = nil
        cloudPayloadServerRejected = false
        resetCloudRetryState()
        isCloudSyncConfigured = false
        cloudUserEmail = ""
        isCloud2FAEnabled = false
        cloudLastSyncedAt = nil
        isCloudSyncing = false
        cloudStatusMessage = remoteError ?? L(
            "Đã đăng xuất đồng bộ đám mây. Dữ liệu hiện có trên máy vẫn được giữ nguyên.",
            "Signed out of Cloud Sync. Existing local data has been preserved."
        )
        return remoteError
    }

    @discardableResult
    func syncWithCloudNow(silentIfUnchanged: Bool = false) async -> String? {
        await syncWithCloudNow(trigger: silentIfUnchanged ? .automatic : .manual)
    }

    @discardableResult
    func syncWithCloudNow(trigger: CloudSyncTrigger) async -> String? {
        guard isCloudSyncConfigured, !isPersistenceLocked else { return nil }
        let silent = trigger == .automatic || trigger == .foreground || trigger == .reconnect
        if trigger == .pullToRefresh && !isNetworkReachable {
            cloudStatusMessage = L("Đang ngoại tuyến, dữ liệu vẫn đang lưu trên máy.", "Offline. Your data is safely stored on this device.")
            return nil
        }
        if trigger == .pullToRefresh, let limitUntil = rateLimitUntil, nowProvider() < limitUntil {
            cloudStatusMessage = L("Máy chủ đồng bộ đang giới hạn tần suất. Vui lòng thử lại sau ít phút.", "Sync server is rate-limiting requests. Please try again shortly.")
            return nil
        }
        if silent && !canAttemptAutomaticCloudSync { return nil }
        let syncGen = cloudSyncGeneration

        if isCloudSyncInFlight {
            cloudSyncPendingFollowUp = true
            return nil
        }

        if !silent {
            consecutiveTransientFailures = 0
            networkBackoffUntil = nil
            if let limitUntil = rateLimitUntil, limitUntil <= nowProvider() {
                rateLimitUntil = nil
            }
            if rateLimitUntil == nil {
                cloudIsRetryingTransientError = false
            }
        }

        isCloudSyncInFlight = true
        if !silent {
            isCloudSyncing = true
        }
        defer {
            if syncGen == cloudSyncGeneration {
                isCloudSyncInFlight = false
                isCloudSyncing = false
            }
        }

        var lastError = await performCloudSync(silentIfUnchanged: silent, syncGen: syncGen)
        while lastError == nil && cloudSyncPendingFollowUp && syncGen == cloudSyncGeneration
            && isCloudSyncConfigured && !isPersistenceLocked && canAttemptAutomaticCloudSync {
            cloudSyncPendingFollowUp = false
            lastError = await performCloudSync(silentIfUnchanged: true, syncGen: syncGen)
        }
        return lastError
    }

    func setForegroundSyncActive(_ active: Bool) {
        isForegroundSyncActive = active
        if active {
            startNetworkMonitoring()
            if isCloudSyncConfigured {
                startCloudPollingLoop()
            }
        } else {
            stopNetworkMonitoring()
            cloudPushDebounceTask?.cancel()
            cloudPushDebounceTask = nil
            cloudReconnectTask?.cancel()
            cloudReconnectTask = nil
            cloudPollTask?.cancel()
            cloudPollTask = nil
        }
    }

    func scheduleCloudAutoPush() {
        guard isCloudSyncConfigured, !cloudNeedsReauth, isNetworkReachable, !isCloudPayloadTooLarge else { return }
        cloudPushDebounceTask?.cancel()
        let delay = cloudSyncTiming.pushDebounce
        cloudPushDebounceTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else { return }
            Task { @MainActor [weak self] in
                _ = await self?.syncWithCloudNow(trigger: .automatic)
            }
        }
    }

    // MARK: - Internal Coordinator

    func setCloudPendingChanges(_ value: Bool) {
        cloudHasPendingChanges = value
        cloudMetadata.hasPendingChanges = value
    }

    func setCloudNeedsReauth(_ value: Bool) {
        cloudNeedsReauth = value
        cloudMetadata.needsReauth = value
    }

    private var nextAutomaticRetryAt: ContinuousClock.Instant? {
        [networkBackoffUntil, rateLimitUntil].compactMap { $0 }.max()
    }

    private var canAttemptAutomaticCloudSync: Bool {
        guard isNetworkReachable, !(isCloudPayloadTooLarge && cloudHasPendingChanges) else { return false }
        if let cloudAttentionReason {
            switch cloudAttentionReason {
            case .serverError, .repeatedConflict, .rollbackDetected: return false
            default: break
            }
        }
        if let retryAt = nextAutomaticRetryAt, nowProvider() < retryAt { return false }
        return true
    }

    private func resetCloudRetryState() {
        consecutiveTransientFailures = 0
        networkBackoffUntil = nil
        rateLimitUntil = nil
        cloudIsRetryingTransientError = false
    }

    private func cloudSyncSucceeded() {
        resetCloudRetryState()
        cloudAttentionReason = nil
        cloudPayloadServerRejected = false
    }

    func startNetworkMonitoring() {
        guard !isNetworkMonitorActive, let networkMonitor else { return }
        isNetworkMonitorActive = true
        networkMonitorGeneration &+= 1
        let monitorGen = networkMonitorGeneration
        hasObservedInitialNetworkStatus = false
        networkMonitor.start { [weak self] reachable in
            Task { @MainActor [weak self] in
                guard let self,
                      self.isNetworkMonitorActive,
                      self.networkMonitorGeneration == monitorGen else { return }
                self.handleNetworkReachabilityChanged(reachable)
            }
        }
    }

    func stopNetworkMonitoring() {
        isNetworkMonitorActive = false
        networkMonitorGeneration &+= 1
        networkMonitor?.stop()
    }

    func handleNetworkReachabilityChanged(_ reachable: Bool) {
        if !hasObservedInitialNetworkStatus {
            let wasReachable = isNetworkReachable
            hasObservedInitialNetworkStatus = true
            isNetworkReachable = reachable
            if !reachable {
                pauseCloudTasksForOffline()
            } else if isForegroundSyncActive && isCloudSyncConfigured {
                startCloudPollingLoop()
                if !wasReachable {
                    scheduleReconnectSync()
                }
            }
            return
        }
        guard reachable != isNetworkReachable else { return }
        isNetworkReachable = reachable
        if !reachable {
            pauseCloudTasksForOffline()
            return
        }
        consecutiveTransientFailures = 0
        networkBackoffUntil = nil
        if let until = rateLimitUntil, until <= nowProvider() { rateLimitUntil = nil }
        if rateLimitUntil == nil { cloudIsRetryingTransientError = false }
        guard isForegroundSyncActive, isCloudSyncConfigured else { return }
        startCloudPollingLoop()
        scheduleReconnectSync()
    }

    private func scheduleReconnectSync() {
        cloudReconnectTask?.cancel()
        let delay = cloudSyncTiming.reconnectDebounce
        cloudReconnectTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else { return }
            Task { @MainActor [weak self] in
                _ = await self?.syncWithCloudNow(trigger: .reconnect)
            }
        }
    }

    private func pauseCloudTasksForOffline() {
        cloudPushDebounceTask?.cancel()
        cloudPushDebounceTask = nil
        cloudReconnectTask?.cancel()
        cloudReconnectTask = nil
        cloudPollTask?.cancel()
        cloudPollTask = nil
        if !cloudNeedsReauth && !isCloudPayloadTooLarge {
            cloudStatusMessage = L("Đang ngoại tuyến, dữ liệu vẫn đang lưu trên máy.", "Offline. Your data is safely stored on this device.")
        }
    }

    private func startPollingAfterSignIn() {
        if isForegroundSyncActive && isCloudSyncConfigured {
            startNetworkMonitoring()
            if isNetworkReachable { startCloudPollingLoop() }
        }
    }

    private func prepareCloudSignIn() {
        cloudPollTask?.cancel()
        cloudPollTask = nil
        cloudPushDebounceTask?.cancel()
        cloudPushDebounceTask = nil
        cloudReconnectTask?.cancel()
        cloudReconnectTask = nil
        isCloudSyncInFlight = false
        cloudSyncPendingFollowUp = false
    }

    private func startCloudPollingLoop() {
        cloudPollTask?.cancel()
        guard isNetworkReachable else { cloudPollTask = nil; return }
        let interval = cloudSyncTiming.pollInterval
        cloudPollTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: interval)
                guard !Task.isCancelled, let self else { break }
                guard self.isForegroundSyncActive, self.isCloudSyncConfigured, !self.isPersistenceLocked else {
                    break
                }
                Task { @MainActor [weak self] in
                    _ = await self?.syncWithCloudNow(trigger: .automatic)
                }
            }
        }
    }

    private func finalizeCloudSignIn(
        session: CloudAuthSession,
        dek: Data,
        expectedSyncGen: UInt64
    ) async throws {
        guard expectedSyncGen == cloudSyncGeneration else { return }
        try await cloudSecretStorage.saveSecrets(
            CloudSyncSecrets(sessionToken: session.sessionToken, dek: dek)
        )
        guard expectedSyncGen == cloudSyncGeneration else { return }

        let previousUserID = cloudMetadata.userID
        if previousUserID != session.userID {
            cloudMetadata.lastETag = nil
            cloudMetadata.lastRevision = 0
            cloudMetadata.baselineSnapshotData = nil
            setCloudPendingChanges(!data.isEffectivelyEmpty)
            cloudMetadata.lastSyncedAt = nil
            cloudLastSyncedAt = nil
        }

        cloudMetadata.userID = session.userID
        cloudMetadata.userEmail = session.email
        cloudMetadata.is2FAEnabled = session.totpEnabled
        cloudUserEmail = session.email
        isCloud2FAEnabled = session.totpEnabled
        isCloudSyncConfigured = true
        setCloudNeedsReauth(false)
        cloudAttentionReason = nil
        cloudPayloadServerRejected = false
    }

    private func performCloudSync(silentIfUnchanged: Bool, syncGen: UInt64) async -> String? {
        guard syncGen == cloudSyncGeneration, !isPersistenceLocked else { return nil }
        let userID = cloudMetadata.userID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !userID.isEmpty else {
            return CloudSyncError.notSignedIn.localizedDescription
        }

        do {
            guard let secrets = try await cloudSecretStorage.loadSecrets() else {
                throw CloudSyncError.notSignedIn
            }
            guard syncGen == cloudSyncGeneration else { return nil }

            let localMutationBefore = mutationGeneration
            let localBytes = try encoder.encode(data)
            let baselineData = cloudMetadata.baselineSnapshotData
            let localChanged = cloudMetadata.hasPendingChanges
                || baselineData == nil
                || baselineData != localBytes

            let fetchResult = try await cloudClient.fetchVault(
                serverURL: cloudServerURL,
                sessionToken: secrets.sessionToken,
                ifNoneMatch: cloudMetadata.lastETag
            )
            guard syncGen == cloudSyncGeneration else { return nil }

            switch fetchResult {
            case .notModified:
                if localChanged {
                    return try await pushVaultToCloud(
                        localData: data,
                        localBytes: localBytes,
                        expectedMutationGen: localMutationBefore,
                        secrets: secrets,
                        userID: userID,
                        expectedETag: cloudMetadata.lastETag,
                        expectedRevision: cloudMetadata.lastRevision,
                        createIfMissing: cloudMetadata.lastETag == nil,
                        syncGen: syncGen
                    )
                } else {
                    let now = Date()
                    cloudLastSyncedAt = now
                    cloudMetadata.lastSyncedAt = now
                    if localMutationBefore == mutationGeneration {
                        setCloudPendingChanges(false)
                    } else {
                        setCloudPendingChanges(true)
                        cloudSyncPendingFollowUp = true
                    }
                    cloudSyncSucceeded()
                    if !silentIfUnchanged {
                        cloudStatusMessage = L(
                            "Dữ liệu đã là bản mới nhất trên đám mây.",
                            "Data is already up to date in the cloud."
                        )
                    }
                    return nil
                }

            case .notFound:
                if data.isEffectivelyEmpty && !localChanged {
                    let now = Date()
                    cloudLastSyncedAt = now
                    cloudMetadata.lastSyncedAt = now
                    if localMutationBefore == mutationGeneration {
                        setCloudPendingChanges(false)
                    } else {
                        setCloudPendingChanges(true)
                        cloudSyncPendingFollowUp = true
                    }
                    cloudSyncSucceeded()
                    if !silentIfUnchanged {
                        cloudStatusMessage = L(
                            "Đã kết nối đồng bộ đám mây (chưa có dữ liệu).",
                            "Connected to Cloud Sync (no data yet)."
                        )
                    }
                    return nil
                }
                return try await pushVaultToCloud(
                    localData: data,
                    localBytes: localBytes,
                    expectedMutationGen: localMutationBefore,
                    secrets: secrets,
                    userID: userID,
                    expectedETag: nil,
                    expectedRevision: 0,
                    createIfMissing: true,
                    syncGen: syncGen
                )

            case .updated(let snapshot):
                guard snapshot.revision >= cloudMetadata.lastRevision else {
                    throw CloudSyncError.rollbackDetected
                }
                let remoteAppData = try decodeRemoteSnapshot(snapshot, dek: secrets.dek, userID: userID)
                guard syncGen == cloudSyncGeneration else { return nil }

                if remoteAppData == data && localMutationBefore == mutationGeneration {
                    let canonicalBytes = try encoder.encode(data)
                    markCloudSynced(etag: snapshot.etag, revision: snapshot.revision, baselineBytes: canonicalBytes)
                    if !silentIfUnchanged {
                        cloudStatusMessage = L(
                            "Dữ liệu đã khớp với đám mây.",
                            "Data matches the cloud copy."
                        )
                    }
                    return nil
                }

                // Nếu người dùng vừa chỉnh sửa trong lúc tải về hoặc có thay đổi cục bộ chưa đẩy -> merge 3 chiều và đẩy lại.
                let editedDuringFetch = (localMutationBefore != mutationGeneration)
                let shouldMergeAndPush = localChanged || editedDuringFetch

                if !shouldMergeAndPush || (baselineData == nil && data.isEffectivelyEmpty) {
                    let saveErr = applyRemoteCloudData(remoteAppData)
                    if let saveErr {
                        return saveErr
                    }
                    let canonicalBytes = try encoder.encode(data)
                    markCloudSynced(etag: snapshot.etag, revision: snapshot.revision, baselineBytes: canonicalBytes)
                    cloudStatusMessage = L(
                        "Đã cập nhật \(data.briefSummary) từ đám mây.",
                        "Updated \(data.briefSummary) from the cloud."
                    )
                    return nil
                }

                let latestLocal = data
                let latestBytes = try encoder.encode(latestLocal)
                let backupFolder = storageURL.deletingLastPathComponent()
                guard CoordinatedFileIO.writeBackup(data: latestBytes, prefix: "cloud-conflict", in: backupFolder) != nil else {
                    return L("Không thể sao lưu trước khi gộp.", "Could not back up before merging.")
                }
                let merged = mergeWithBaseline(local: latestLocal, remote: remoteAppData, baselineBytes: baselineData)

                let saveErr = applyRemoteCloudData(merged)
                if let saveErr {
                    return saveErr
                }
                let mergedBytes = try encoder.encode(data)
                let mergedMutationGen = mutationGeneration
                let remoteBaselineBytes = try? encoder.encode(remoteAppData)
                // Lưu bền mốc remote vừa gộp ngay sau khi ghi đĩa bản gộp để không làm sống lại mục đã xóa nếu PUT lỗi hoặc vượt 2 MB.
                cloudMetadata.lastETag = snapshot.etag
                cloudMetadata.lastRevision = snapshot.revision
                cloudMetadata.baselineSnapshotData = remoteBaselineBytes
                setCloudPendingChanges(true)
                return try await pushVaultToCloud(
                    localData: data,
                    localBytes: mergedBytes,
                    expectedMutationGen: mergedMutationGen,
                    secrets: secrets,
                    userID: userID,
                    expectedETag: snapshot.etag,
                    expectedRevision: snapshot.revision,
                    createIfMissing: false,
                    initialBaselineBytes: remoteBaselineBytes,
                    syncGen: syncGen
                )
            }
        } catch CloudSyncError.unauthorized {
            guard syncGen == cloudSyncGeneration else { return nil }
            setCloudNeedsReauth(true)
            cloudPollTask?.cancel()
            cloudPollTask = nil
            cloudPushDebounceTask?.cancel()
            cloudPushDebounceTask = nil
            cloudReconnectTask?.cancel()
            cloudReconnectTask = nil
            isCloudSyncConfigured = false
            cloudStatusMessage = CloudSyncError.unauthorized.localizedDescription
            return CloudSyncError.unauthorized.localizedDescription
        } catch {
            guard syncGen == cloudSyncGeneration else { return nil }
            if error is CancellationError || (error as? URLError)?.code == .cancelled {
                cloudSyncPendingFollowUp = false
                return nil
            }
            if let cloudError = error as? CloudSyncError {
                switch cloudError {
                case .payloadTooLarge:
                    cloudPayloadServerRejected = true
                    setCloudPendingChanges(true)
                case .rateLimited(let retryAfter):
                    rateLimitUntil = nowProvider().advanced(by: .seconds(max(1, retryAfter ?? 30)))
                    cloudIsRetryingTransientError = true
                case .rollbackDetected:
                    cloudAttentionReason = .rollbackDetected
                case .serverError(let status, _) where (500...599).contains(status):
                    return recordTransientCloudFailure()
                case .serverError:
                    cloudAttentionReason = .serverError(cloudError.localizedDescription)
                default:
                    break
                }
            }
            if let urlError = error as? URLError {
                switch urlError.code {
                case .notConnectedToInternet, .networkConnectionLost, .timedOut,
                     .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed,
                     .internationalRoamingOff, .dataNotAllowed, .callIsActive:
                    return recordTransientCloudFailure()
                default:
                    break
                }
            }
            let msg = error.localizedDescription
            cloudStatusMessage = msg
            return msg
        }
    }

    private func recordTransientCloudFailure() -> String {
        consecutiveTransientFailures += 1
        let steps = cloudSyncTiming.backoffSteps
        let delay = steps.isEmpty ? Duration.seconds(60) : steps[min(consecutiveTransientFailures - 1, steps.count - 1)]
        networkBackoffUntil = nowProvider().advanced(by: delay)
        cloudIsRetryingTransientError = true
        let message = L("Không thể kết nối đồng bộ. Dữ liệu vẫn được lưu trên máy và sẽ thử lại sau.",
                        "Could not connect to sync. Your data is saved on this device and will retry later.")
        cloudStatusMessage = message
        return message
    }

    private func pushVaultToCloud(
        localData: AppData,
        localBytes: Data,
        expectedMutationGen: UInt64,
        secrets: CloudSyncSecrets,
        userID: String,
        expectedETag: String?,
        expectedRevision: Int,
        createIfMissing: Bool,
        initialBaselineBytes: Data? = nil,
        syncGen: UInt64
    ) async throws -> String? {
        var currentData = localData
        var currentBytes = localBytes
        var activeBaselineBytes = initialBaselineBytes ?? cloudMetadata.baselineSnapshotData
        var targetETag = expectedETag
        var targetRevision = createIfMissing ? 1 : max(1, expectedRevision + 1)
        var isCreating = createIfMissing
        var checkedMutationGen = expectedMutationGen

        for _ in 0..<3 {
            guard syncGen == cloudSyncGeneration else { return nil }
            if checkedMutationGen != mutationGeneration {
                currentData = data
                currentBytes = try encoder.encode(currentData)
                checkedMutationGen = mutationGeneration
            }

            cloudPayloadByteCount = currentBytes.count + CloudSyncCrypto.vaultEncryptionOverheadBytes
            guard currentBytes.count <= CloudSyncConfig.maxPlaintextVaultBytes else {
                setCloudPendingChanges(true)
                let message = CloudSyncError.payloadTooLarge.localizedDescription
                cloudStatusMessage = message
                return message
            }
            let ciphertext = try CloudSyncCrypto.encryptVault(
                currentBytes,
                dek: secrets.dek,
                userID: userID,
                revision: targetRevision
            )

            let putResult = try await cloudClient.putVault(
                serverURL: cloudServerURL,
                sessionToken: secrets.sessionToken,
                ciphertext: ciphertext,
                ifMatch: isCreating ? nil : targetETag,
                ifNoneMatchStar: isCreating
            )
            guard syncGen == cloudSyncGeneration else { return nil }

            switch putResult {
            case .updated(let newETag, let newRevision):
                if checkedMutationGen != mutationGeneration {
                    // Người dùng vừa sửa thêm trong khi request PUT đang chạy: cập nhật baseline theo bản đã lên server, nhưng giữ dirty để đẩy tiếp.
                    cloudMetadata.lastETag = newETag
                    cloudMetadata.lastRevision = newRevision
                    cloudMetadata.baselineSnapshotData = currentBytes
                    setCloudPendingChanges(true)
                    cloudSyncPendingFollowUp = true
                    cloudSyncSucceeded()
                    return nil
                }
                markCloudSynced(etag: newETag, revision: newRevision, baselineBytes: currentBytes)
                cloudStatusMessage = L(
                    "Đã đồng bộ \(currentData.briefSummary) lên đám mây.",
                    "Synced \(currentData.briefSummary) to the cloud."
                )
                return nil

            case .conflict(let remoteSnapshot):
                guard let remoteSnapshot else {
                    isCreating = true
                    targetETag = nil
                    targetRevision = 1
                    continue
                }
                guard remoteSnapshot.revision >= cloudMetadata.lastRevision else {
                    throw CloudSyncError.rollbackDetected
                }
                let remoteData = try decodeRemoteSnapshot(remoteSnapshot, dek: secrets.dek, userID: userID)
                let latestLocal = data
                let latestBytes = try encoder.encode(latestLocal)
                let backupFolder = storageURL.deletingLastPathComponent()
                guard CoordinatedFileIO.writeBackup(data: latestBytes, prefix: "cloud-conflict", in: backupFolder) != nil else {
                    return L("Không thể sao lưu trước khi gộp.", "Could not back up before merging.")
                }

                let merged = mergeWithBaseline(local: latestLocal, remote: remoteData, baselineBytes: activeBaselineBytes)
                if let saveErr = applyRemoteCloudData(merged) {
                    return saveErr
                }
                currentData = data
                currentBytes = try encoder.encode(currentData)
                activeBaselineBytes = try? encoder.encode(remoteData)
                cloudMetadata.lastETag = remoteSnapshot.etag
                cloudMetadata.lastRevision = remoteSnapshot.revision
                cloudMetadata.baselineSnapshotData = activeBaselineBytes
                setCloudPendingChanges(true)
                checkedMutationGen = mutationGeneration
                isCreating = false
                targetETag = remoteSnapshot.etag
                targetRevision = remoteSnapshot.revision + 1
            }
        }

        setCloudPendingChanges(true)
        cloudAttentionReason = .repeatedConflict
        let msg = L(
            "Xung đột đồng bộ liên tiếp từ nhiều thiết bị. Vui lòng bấm Thử đồng bộ ngay.",
            "Repeated sync conflicts from multiple devices. Please tap Sync Now to retry."
        )
        cloudStatusMessage = msg
        return msg
    }

    private func decodeRemoteSnapshot(_ snapshot: CloudVaultSnapshot, dek: Data, userID: String) throws -> AppData {
        let plaintext = try CloudSyncCrypto.decryptVault(
            snapshot.ciphertext,
            dek: dek,
            userID: userID,
            expectedRevision: snapshot.revision
        )
        let decoded = try decoder.decode(AppData.self, from: plaintext)
        return Self.sanitizeLoadedData(decoded).data
    }

    private func mergeWithBaseline(local: AppData, remote: AppData, baselineBytes: Data?) -> AppData {
        let baseData: AppData? = baselineBytes.flatMap { bytes in
            (try? decoder.decode(AppData.self, from: bytes)).map { Self.sanitizeLoadedData($0).data }
        }
        return AppDataMerger.mergeThreeWay(base: baseData, local: local, remote: remote)
    }

    private func applyRemoteCloudData(_ newData: AppData) -> String? {
        let previousData = data
        let previousUndo = undoStack
        self.data = newData
        self.undoStack.removeAll()
        reconcileSelectionAfterReload()
        if let error = save(triggerCloudPush: false) {
            data = previousData
            undoStack = previousUndo
            reconcileSelectionAfterReload()
            return error
        }
        return nil
    }

    private func markCloudSynced(etag: String, revision: Int, baselineBytes: Data) {
        let now = Date()
        cloudLastSyncedAt = now
        cloudMetadata.lastETag = etag
        cloudMetadata.lastRevision = revision
        cloudMetadata.lastSyncedAt = now
        cloudMetadata.baselineSnapshotData = baselineBytes
        setCloudPendingChanges(false)
        cloudSyncSucceeded()
    }

    private static func isValidEmailFormat(_ email: String) -> Bool {
        let parts = email.split(separator: "@", omittingEmptySubsequences: false)
        guard parts.count == 2, !parts[0].isEmpty, parts[1].contains(".") else {
            return false
        }
        let domainParts = parts[1].split(separator: ".", omittingEmptySubsequences: false)
        return domainParts.allSatisfy { !$0.isEmpty }
    }
}
