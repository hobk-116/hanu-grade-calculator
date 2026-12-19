import Foundation
import Testing
@testable import GradeCalculatorCore

private actor InMemoryCloudSecretStorage: CloudSyncSecretStorage {
    private var stored: CloudSyncSecrets?

    func saveSecrets(_ secrets: CloudSyncSecrets) async throws {
        stored = secrets
    }

    func loadSecrets() async throws -> CloudSyncSecrets? {
        stored
    }

    func deleteSecrets() async throws {
        stored = nil
    }
}

private actor MockCloudVaultServer {
    struct UserRecord {
        let userID: String
        let email: String
        let kdfSalt: Data
        let kdfIterations: Int
        let authVerifier: Data
        let wrappedDEK: String
        var totpEnabled: Bool
        var expectedTOTP: String?
    }

    struct VaultRecord {
        var ciphertext: Data
        var etag: String
        var revision: Int
    }

    private var usersByEmail: [String: UserRecord] = [:]
    private var sessions: [String: String] = [:] // token -> userID
    private var challenges: [String: String] = [:] // challenge -> userID
    private var linkTokens: [String: (userID: String, payload: String)] = [:]
    private var vaultsByUser: [String: VaultRecord] = [:]
    private var tokenCounter = 0

    func kdfParams(email: String) -> CloudKDFParams {
        if let user = usersByEmail[email] {
            return CloudKDFParams(kdfSalt: user.kdfSalt, kdfIterations: user.kdfIterations)
        }
        return CloudKDFParams(kdfSalt: Data(repeating: 0xAB, count: 16), kdfIterations: 100_000)
    }

    func register(email: String, kdfSalt: Data, kdfIterations: Int, authVerifier: Data, wrappedDEK: String) throws -> CloudAuthSession {
        if usersByEmail[email] != nil {
            throw CloudSyncError.emailAlreadyRegistered
        }
        let userID = "usr_\(UUID().uuidString.prefix(8))"
        let record = UserRecord(
            userID: userID,
            email: email,
            kdfSalt: kdfSalt,
            kdfIterations: kdfIterations,
            authVerifier: authVerifier,
            wrappedDEK: wrappedDEK,
            totpEnabled: false,
            expectedTOTP: nil
        )
        usersByEmail[email] = record
        let token = nextToken("sess")
        sessions[token] = userID
        return CloudAuthSession(sessionToken: token, userID: userID, email: email, totpEnabled: false, wrappedDEK: wrappedDEK)
    }

    func enable2FAForTest(email: String, code: String) {
        if var user = usersByEmail[email] {
            user.totpEnabled = true
            user.expectedTOTP = code
            usersByEmail[email] = user
        }
    }

    func login(email: String, authVerifier: Data) throws -> CloudLoginResult {
        guard let user = usersByEmail[email], user.authVerifier == authVerifier else {
            throw CloudSyncError.invalidCredentials
        }
        if user.totpEnabled {
            let challenge = nextToken("chl")
            challenges[challenge] = user.userID
            return .requires2FA(challengeToken: challenge)
        }
        let token = nextToken("sess")
        sessions[token] = user.userID
        return .authenticated(CloudAuthSession(
            sessionToken: token,
            userID: user.userID,
            email: user.email,
            totpEnabled: false,
            wrappedDEK: user.wrappedDEK
        ))
    }

    func verifyLogin2FA(challengeToken: String, code: String) throws -> CloudAuthSession {
        guard let userID = challenges[challengeToken],
              let user = usersByEmail.values.first(where: { $0.userID == userID }) else {
            throw CloudSyncError.invalidTwoFactorCode
        }
        guard user.expectedTOTP == code else {
            throw CloudSyncError.invalidTwoFactorCode
        }
        challenges.removeValue(forKey: challengeToken)
        let token = nextToken("sess")
        sessions[token] = user.userID
        return CloudAuthSession(
            sessionToken: token,
            userID: user.userID,
            email: user.email,
            totpEnabled: true,
            wrappedDEK: user.wrappedDEK
        )
    }

    func logout(sessionToken: String, deleteVault: Bool) {
        if let userID = sessions.removeValue(forKey: sessionToken), deleteVault {
            vaultsByUser.removeValue(forKey: userID)
        }
    }

    func createLinkToken(sessionToken: String, encryptedPayload: String) throws -> CloudLinkTokenResult {
        guard let userID = sessions[sessionToken] else { throw CloudSyncError.unauthorized }
        let token = nextToken("lnk")
        linkTokens[token] = (userID, encryptedPayload)
        return CloudLinkTokenResult(linkToken: token, expiresAt: Int64(Date().timeIntervalSince1970) + 120)
    }

    func exchangeLinkToken(linkToken: String) throws -> CloudLinkExchangeResult {
        guard let entry = linkTokens.removeValue(forKey: linkToken),
              let user = usersByEmail.values.first(where: { $0.userID == entry.userID }) else {
            throw CloudSyncError.invalidLinkToken
        }
        let token = nextToken("sess")
        sessions[token] = user.userID
        return CloudLinkExchangeResult(
            sessionToken: token,
            userID: user.userID,
            email: user.email,
            totpEnabled: user.totpEnabled,
            encryptedPayload: entry.payload
        )
    }

    func fetchVault(sessionToken: String, ifNoneMatch: String?) throws -> CloudVaultFetchResult {
        guard let userID = sessions[sessionToken] else { throw CloudSyncError.unauthorized }
        guard let record = vaultsByUser[userID] else { return .notFound }
        if let ifNoneMatch, ifNoneMatch == record.etag {
            return .notModified
        }
        return .updated(CloudVaultSnapshot(ciphertext: record.ciphertext, etag: record.etag, revision: record.revision))
    }

    func putVault(sessionToken: String, ciphertext: Data, ifMatch: String?, ifNoneMatchStar: Bool) throws -> CloudVaultPutResult {
        guard let userID = sessions[sessionToken] else { throw CloudSyncError.unauthorized }
        if ifNoneMatchStar {
            if let existing = vaultsByUser[userID] {
                return .conflict(current: CloudVaultSnapshot(ciphertext: existing.ciphertext, etag: existing.etag, revision: existing.revision))
            }
            let record = VaultRecord(ciphertext: ciphertext, etag: "\"v1\"", revision: 1)
            vaultsByUser[userID] = record
            return .updated(etag: record.etag, revision: record.revision)
        }
        guard let existing = vaultsByUser[userID] else {
            return .conflict(current: nil)
        }
        guard let ifMatch, ifMatch == existing.etag else {
            return .conflict(current: CloudVaultSnapshot(ciphertext: existing.ciphertext, etag: existing.etag, revision: existing.revision))
        }
        let nextRev = existing.revision + 1
        let nextTag = "\"v\(nextRev)\""
        vaultsByUser[userID] = VaultRecord(ciphertext: ciphertext, etag: nextTag, revision: nextRev)
        return .updated(etag: nextTag, revision: nextRev)
    }

    func forceDowngradeRevisionForTest(email: String, revision: Int, etag: String) {
        guard let user = usersByEmail[email], var vault = vaultsByUser[user.userID] else { return }
        vault.revision = revision
        vault.etag = etag
        vaultsByUser[user.userID] = vault
    }

    private func nextToken(_ prefix: String) -> String {
        tokenCounter += 1
        return "\(prefix)_\(tokenCounter)_\(UUID().uuidString.prefix(6))"
    }
}

private actor OneShotFetchHook {
    private var action: (@MainActor @Sendable () -> Void)?

    func set(_ action: @escaping @MainActor @Sendable () -> Void) { self.action = action }
    func run() async {
        let pending = action
        action = nil
        await pending?()
    }
}

private struct MockCloudVaultClient: CloudVaultRemoteClient {
    let server: MockCloudVaultServer
    var fetchHook: OneShotFetchHook? = nil

    func fetchKDFParams(serverURL: URL, email: String) async throws -> CloudKDFParams {
        await server.kdfParams(email: email)
    }

    func register(serverURL: URL, email: String, kdfSalt: Data, kdfIterations: Int, authVerifier: Data, wrappedDEK: String) async throws -> CloudAuthSession {
        try await server.register(email: email, kdfSalt: kdfSalt, kdfIterations: kdfIterations, authVerifier: authVerifier, wrappedDEK: wrappedDEK)
    }

    func login(serverURL: URL, email: String, authVerifier: Data) async throws -> CloudLoginResult {
        try await server.login(email: email, authVerifier: authVerifier)
    }

    func verifyLogin2FA(serverURL: URL, challengeToken: String, code: String) async throws -> CloudAuthSession {
        try await server.verifyLogin2FA(challengeToken: challengeToken, code: code)
    }

    func logout(serverURL: URL, sessionToken: String, deleteVault: Bool) async throws {
        await server.logout(sessionToken: sessionToken, deleteVault: deleteVault)
    }

    func setup2FA(serverURL: URL, sessionToken: String) async throws -> CloudTwoFactorSetup {
        CloudTwoFactorSetup(otpauthURI: "otpauth://totp/Test?secret=JBSWY3DPEHPK3PXP", manualSecret: "JBSWY3DPEHPK3PXP")
    }

    func confirm2FA(serverURL: URL, sessionToken: String, code: String) async throws -> [String] {
        ["ABCD-1234", "EFGH-5678"]
    }

    func disable2FA(serverURL: URL, sessionToken: String, code: String) async throws {}

    func createLinkToken(serverURL: URL, sessionToken: String, encryptedPayload: String) async throws -> CloudLinkTokenResult {
        try await server.createLinkToken(sessionToken: sessionToken, encryptedPayload: encryptedPayload)
    }

    func exchangeLinkToken(serverURL: URL, linkToken: String) async throws -> CloudLinkExchangeResult {
        try await server.exchangeLinkToken(linkToken: linkToken)
    }

    func fetchVault(serverURL: URL, sessionToken: String, ifNoneMatch: String?) async throws -> CloudVaultFetchResult {
        let result = try await server.fetchVault(sessionToken: sessionToken, ifNoneMatch: ifNoneMatch)
        await fetchHook?.run()
        return result
    }

    func putVault(serverURL: URL, sessionToken: String, ciphertext: Data, ifMatch: String?, ifNoneMatchStar: Bool) async throws -> CloudVaultPutResult {
        try await server.putVault(sessionToken: sessionToken, ciphertext: ciphertext, ifMatch: ifMatch, ifNoneMatchStar: ifNoneMatchStar)
    }

    func deleteVault(serverURL: URL, sessionToken: String) async throws {}
}

@Suite("Cloud E2EE Sync Tests")
struct CloudSyncTests {

    private func makeIsolatedDir(_ label: String) throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("grade_cloud_\(label)_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private func makeIsolatedDefaults() throws -> (defaults: UserDefaults, suiteName: String) {
        let suite = "com.local.gradecalculator.cloudtests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        return (defaults, suite)
    }

    @Test("Xóa metadata phiên xóa cả bản chụp mốc gộp")
    func logoutMetadataRemovesBaseline() throws {
        let (defaults, suiteName) = try makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let metadata = CloudSyncMetadataStorage(userDefaults: defaults)
        metadata.baselineSnapshotData = Data("fake student data".utf8)
        metadata.clearSessionMetadata()
        #expect(metadata.baselineSnapshotData == nil)
    }

    @Test("Xóa vault từ xa yêu cầu thông tin phiên và giữ trạng thái để thử lại")
    @MainActor
    func deleteRemoteVaultRequiresSecrets() async throws {
        let root = try makeIsolatedDir("missing_secrets")
        defer { try? FileManager.default.removeItem(at: root) }
        let (defaults, suiteName) = try makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let secrets = InMemoryCloudSecretStorage()
        let server = MockCloudVaultServer()
        let store = GradeStore(
            storageURL: root.appendingPathComponent("store.json"),
            bookmarkDefaults: defaults,
            cloudSecretStorage: secrets,
            cloudClient: MockCloudVaultClient(server: server),
            defaultCloudServerURL: URL(string: "https://example.invalid")!
        )
        #expect(await store.registerCloudAccount(email: "student@example.invalid", password: "Password@2026") == nil)
        let userID = store.cloudMetadata.userID
        #expect(!userID.isEmpty)
        try await secrets.deleteSecrets()
        let error = await store.logoutCloudAccount(deleteRemoteVault: true)
        #expect(error != nil)
        #expect(store.isCloudSyncConfigured)
        #expect(store.cloudMetadata.userID == userID)
    }

    @Test("Mã hóa AES-256-GCM bảo toàn dữ liệu và từ chối khi sai khóa, sai revision hoặc bị sửa byte")
    func cryptoRoundtripAndTamperRejection() throws {
        let salt = try CloudSyncCrypto.randomBytes(count: 16)
        let derived = try CloudSyncCrypto.deriveMasterSecretsSync(
            password: "StrongPassword!123",
            salt: salt,
            iterations: 100_000
        )
        let dek = try CloudSyncCrypto.randomBytes(count: 32)
        let wrapped = try CloudSyncCrypto.wrapDEK(dek, with: derived.kek, emailNormalized: "student@hanu.edu.vn")
        let unwrapped = try CloudSyncCrypto.unwrapDEK(wrapped, with: derived.kek, emailNormalized: "student@hanu.edu.vn")
        #expect(unwrapped == dek)

        let wrongDerived = try CloudSyncCrypto.deriveMasterSecretsSync(
            password: "WrongPassword!123",
            salt: salt,
            iterations: 100_000
        )
        #expect(throws: Error.self) {
            _ = try CloudSyncCrypto.unwrapDEK(wrapped, with: wrongDerived.kek, emailNormalized: "student@hanu.edu.vn")
        }

        let plaintext = Data("{\"semesters\":[]}".utf8)
        var encrypted = try CloudSyncCrypto.encryptVault(plaintext, dek: dek, userID: "usr_1", revision: 3)
        let decrypted = try CloudSyncCrypto.decryptVault(encrypted, dek: dek, userID: "usr_1", expectedRevision: 3)
        #expect(decrypted == plaintext)

        // Sai revision -> từ chối
        #expect(throws: CloudSyncCryptoError.self) {
            _ = try CloudSyncCrypto.decryptVault(encrypted, dek: dek, userID: "usr_1", expectedRevision: 2)
        }
        // Sai userID (AAD) -> từ chối
        #expect(throws: Error.self) {
            _ = try CloudSyncCrypto.decryptVault(encrypted, dek: dek, userID: "usr_other", expectedRevision: 3)
        }
        // Sửa 1 byte ciphertext -> từ chối
        encrypted[encrypted.count - 5] ^= 0xFF
        #expect(throws: Error.self) {
            _ = try CloudSyncCrypto.decryptVault(encrypted, dek: dek, userID: "usr_1", expectedRevision: 3)
        }
    }

    @Test("Gộp ba chiều tôn trọng thao tác xóa môn học khi bên kia không sửa môn đó")
    func threeWayMergeRespectsDeletion() {
        let semID = UUID()
        let courseKeep = Course(name: "Giải tích", code: "MAT101", mode: .standard, credits: 3)
        let courseDelete = Course(name: "Vật lý", code: "PHY101", mode: .standard, credits: 2)
        let courseNew = Course(name: "Lập trình Swift", code: "INT201", mode: .standard, credits: 3)

        let base = AppData(semesters: [Semester(id: semID, name: "HK1", academicYear: "2026-2027", courses: [courseKeep, courseDelete])])
        let local = AppData(semesters: [Semester(id: semID, name: "HK1", academicYear: "2026-2027", courses: [courseKeep])]) // đã xóa PHY101
        let remote = AppData(semesters: [Semester(id: semID, name: "HK1", academicYear: "2026-2027", courses: [courseKeep, courseDelete, courseNew])]) // thêm INT201

        let merged = AppDataMerger.mergeThreeWay(base: base, local: local, remote: remote)
        let mergedIDs = merged.semesters.first?.courses.map(\.id) ?? []
        #expect(mergedIDs.contains(courseKeep.id))
        #expect(mergedIDs.contains(courseNew.id))
        #expect(!mergedIDs.contains(courseDelete.id))
    }

    @Test("Backup gộp chứa thay đổi phát sinh trong lúc tải")
    @MainActor
    func conflictBackupIncludesEditDuringFetch() async throws {
        try await verifyBackupDuringFetch(failBackup: false)
    }

    @Test("Dừng gộp nếu backup thay đổi trong lúc tải thất bại")
    @MainActor
    func conflictBackupFailureStopsMerge() async throws {
        try await verifyBackupDuringFetch(failBackup: true)
    }

    @MainActor
    private func verifyBackupDuringFetch(failBackup: Bool) async throws {
        let root = try makeIsolatedDir("fetch_backup")
        defer { try? FileManager.default.removeItem(at: root) }
        let (remoteDefaults, remoteSuite) = try makeIsolatedDefaults()
        let (localDefaults, localSuite) = try makeIsolatedDefaults()
        defer {
            remoteDefaults.removePersistentDomain(forName: remoteSuite)
            localDefaults.removePersistentDomain(forName: localSuite)
        }
        let server = MockCloudVaultServer()
        let hook = OneShotFetchHook()
        let url = URL(string: "https://example.invalid")!
        let remote = GradeStore(storageURL: root.appendingPathComponent("remote/store.json"),
                                bookmarkDefaults: remoteDefaults,
                                cloudSecretStorage: InMemoryCloudSecretStorage(),
                                cloudClient: MockCloudVaultClient(server: server), defaultCloudServerURL: url)
        let localDir = root.appendingPathComponent("local")
        let local = GradeStore(storageURL: localDir.appendingPathComponent("store.json"),
                               bookmarkDefaults: localDefaults,
                               cloudSecretStorage: InMemoryCloudSecretStorage(),
                               cloudClient: MockCloudVaultClient(server: server, fetchHook: hook), defaultCloudServerURL: url)
        let semester = remote.addSemester(name: "Base", academicYear: "2026")
        #expect(await remote.registerCloudAccount(email: "fetch@example.invalid", password: "Password@2026") == nil)
        guard case .signedIn = await local.loginCloudAccount(email: "fetch@example.invalid", password: "Password@2026") else {
            Issue.record("Không đăng nhập được client giả")
            return
        }
        _ = remote.addCourse(toSemesterID: semester.id, name: "Remote", code: "REMOTE", group: "", subGroup: "", mode: .standard)
        #expect(await remote.syncWithCloudNow() == nil)
        await hook.set {
            _ = local.addCourse(toSemesterID: semester.id, name: "During fetch", code: "LOCAL", group: "", subGroup: "", mode: .standard)
            if failBackup {
                try? FileManager.default.removeItem(at: localDir)
                try? Data("block directory".utf8).write(to: localDir)
            }
        }
        let error = await local.syncWithCloudNow()
        let codes = local.data.semesters.flatMap(\.courses).map(\.code)
        #expect(codes.contains("LOCAL"))
        if failBackup {
            #expect(error != nil)
            #expect(!codes.contains("REMOTE"))
        } else {
            #expect(error == nil)
            #expect(codes.contains("REMOTE"))
            let names = try FileManager.default.contentsOfDirectory(atPath: localDir.path)
                .filter { $0.hasPrefix("store.cloud-conflict-") }
            let name = try #require(names.first)
            #expect(names.count == 1)
            let bytes = try Data(contentsOf: localDir.appendingPathComponent(name))
            let saved = try JSONDecoder().decode(AppData.self, from: bytes)
            let savedCodes = saved.semesters.flatMap(\.courses).map(\.code)
            #expect(savedCodes.contains("LOCAL"))
            #expect(!savedCodes.contains("REMOTE"))
        }
    }

    @Test("Đăng ký, đăng nhập 2FA, liên kết QR và giải quyết xung đột 409 giữa hai thiết bị")
    @MainActor
    func endToEndMultiDeviceCloudSyncAndConflictResolution() async throws {
        let root = try makeIsolatedDir("e2ee")
        defer { try? FileManager.default.removeItem(at: root) }

        let (macDefaults, macSuite) = try makeIsolatedDefaults()
        let (iosDefaults, iosSuite) = try makeIsolatedDefaults()
        let (qrDefaults, qrSuite) = try makeIsolatedDefaults()
        defer {
            macDefaults.removePersistentDomain(forName: macSuite)
            iosDefaults.removePersistentDomain(forName: iosSuite)
            qrDefaults.removePersistentDomain(forName: qrSuite)
        }

        let server = MockCloudVaultServer()
        let client = MockCloudVaultClient(server: server)
        let testServerURL = URL(string: "https://sync.example.workers.dev")!

        let macStore = GradeStore(
            storageURL: root.appendingPathComponent("mac/store.json"),
            bookmarkDefaults: macDefaults,
            cloudSecretStorage: InMemoryCloudSecretStorage(),
            cloudClient: client,
            defaultCloudServerURL: testServerURL
        )
        let iosStore = GradeStore(
            storageURL: root.appendingPathComponent("ios/store.json"),
            bookmarkDefaults: iosDefaults,
            cloudSecretStorage: InMemoryCloudSecretStorage(),
            cloudClient: client,
            defaultCloudServerURL: testServerURL
        )

        let sem = macStore.addSemester(name: "Fall 2026", academicYear: "2026-2027")
        let courseA = try #require(macStore.addCourse(toSemesterID: sem.id, name: "Tiếng Anh 1", code: "ENG101", group: "01", subGroup: "", mode: .standard, credits: 4))
        macStore.updateComponentScore(courseID: courseA.id, componentID: courseA.components[0].id, score: 8.5)

        // 1. Mac đăng ký tài khoản & đẩy bản đầu tiên
        let regErr = await macStore.registerCloudAccount(email: "student@hanu.edu.vn", password: "Password@2026")
        #expect(regErr == nil)
        #expect(macStore.isCloudSyncConfigured == true)

        // 2. Bật 2FA giả lập trên server, iPhone đăng nhập với bước 2FA
        await server.enable2FAForTest(email: "student@hanu.edu.vn", code: "654321")
        let loginOutcome = await iosStore.loginCloudAccount(email: "student@hanu.edu.vn", password: "Password@2026")
        guard case .requires2FA(let challenge) = loginOutcome else {
            Issue.record("Kỳ vọng yêu cầu 2FA khi đăng nhập")
            return
        }

        let wrong2FA = await iosStore.verifyCloudLogin2FA(
            email: "student@hanu.edu.vn",
            password: "Password@2026",
            challengeToken: challenge,
            code: "000000"
        )
        #expect(wrong2FA != nil)

        let ok2FA = await iosStore.verifyCloudLogin2FA(
            email: "student@hanu.edu.vn",
            password: "Password@2026",
            challengeToken: challenge,
            code: "654321"
        )
        #expect(ok2FA == nil)
        #expect(iosStore.data.semesters.count == 1)
        #expect(iosStore.data.semesters[0].courses.count == 1)

        // 3. Cả 2 máy cùng thêm 1 môn khác nhau khi đang khớp ETag -> kích hoạt 409 Conflict và tự gộp
        _ = macStore.addCourse(toSemesterID: sem.id, name: "Kỹ năng mềm", code: "SSK101", group: "01", subGroup: "", mode: .gamify, credits: 2)
        #expect(await macStore.syncWithCloudNow() == nil)

        // iPhone vẫn giữ ETag cũ và thêm môn khác -> khi đồng bộ sẽ gặp 409, sao lưu cục bộ, gộp và đẩy bản mới
        _ = iosStore.addCourse(toSemesterID: sem.id, name: "Tin học đại cương", code: "INF101", group: "02", subGroup: "", mode: .standard, credits: 3)
        #expect(await iosStore.syncWithCloudNow() == nil)
        #expect(iosStore.data.semesters[0].courses.count == 3)

        // Mac kéo về bản mới (ETag đã đổi)
        #expect(await macStore.syncWithCloudNow() == nil)
        #expect(macStore.data.semesters[0].courses.count == 3)

        // Lần sync tiếp theo không có thay đổi -> giữ nguyên số lượng
        #expect(await macStore.syncWithCloudNow(silentIfUnchanged: true) == nil)

        // 4. Liên kết thiết bị thứ 3 qua QR Quick-Link
        let qrResult = await macStore.createQuickLinkQRPayload()
        let qrURI = try qrResult.get()
        let qrStore = GradeStore(
            storageURL: root.appendingPathComponent("qr/store.json"),
            bookmarkDefaults: qrDefaults,
            cloudSecretStorage: InMemoryCloudSecretStorage(),
            cloudClient: client,
            defaultCloudServerURL: testServerURL
        )
        #expect(await qrStore.connectViaQuickLinkQRPayload(qrURI) == nil)
        #expect(qrStore.data.semesters[0].courses.count == 3)
        // Dùng lại mã QR lần 2 phải bị từ chối
        #expect(await qrStore.connectViaQuickLinkQRPayload(qrURI) != nil)

        // 5. Phát hiện rollback nếu server trả về revision thấp hơn đã biết
        await server.forceDowngradeRevisionForTest(email: "student@hanu.edu.vn", revision: 1, etag: "\"v1-old\"")
        let rollbackErr = await macStore.syncWithCloudNow()
        #expect(rollbackErr != nil)

        // 6. Từ chối đổi server URL khi đang đăng nhập và từ chối QR sai tham số trùng / sai máy chủ
        #expect(macStore.updateCloudServerURL("https://other.workers.dev") != nil)
        #expect(throws: CloudSyncCryptoError.self) {
            _ = try CloudSyncCrypto.parseQuickLinkURI("hanugrade://link?s=a&s=b&t=tok&k=abc")
        }
    }

    @Test("Xóa toàn bộ kỳ học ở máy 1 không bị khôi phục lại từ máy 2 khi máy 2 không sửa gì")
    @MainActor
    func deletingAllSemestersSyncsDeletion() async throws {
        let root = try makeIsolatedDir("del_all")
        defer { try? FileManager.default.removeItem(at: root) }
        let (d1, s1) = try makeIsolatedDefaults()
        let (d2, s2) = try makeIsolatedDefaults()
        defer {
            d1.removePersistentDomain(forName: s1)
            d2.removePersistentDomain(forName: s2)
        }

        let server = MockCloudVaultServer()
        let client = MockCloudVaultClient(server: server)
        let testServerURL = URL(string: "https://sync.example.workers.dev")!

        let store1 = GradeStore(
            storageURL: root.appendingPathComponent("s1/store.json"),
            bookmarkDefaults: d1,
            cloudSecretStorage: InMemoryCloudSecretStorage(),
            cloudClient: client,
            defaultCloudServerURL: testServerURL
        )
        let store2 = GradeStore(
            storageURL: root.appendingPathComponent("s2/store.json"),
            bookmarkDefaults: d2,
            cloudSecretStorage: InMemoryCloudSecretStorage(),
            cloudClient: client,
            defaultCloudServerURL: testServerURL
        )

        let sem = store1.addSemester(name: "HK1", academicYear: "2026-2027")
        #expect(await store1.registerCloudAccount(email: "del@hanu.edu.vn", password: "Password@2026") == nil)
        guard case .signedIn = await store2.loginCloudAccount(email: "del@hanu.edu.vn", password: "Password@2026") else {
            Issue.record("Kỳ vọng đăng nhập thành công")
            return
        }
        #expect(store2.data.semesters.count == 1)

        // Store 1 xóa toàn bộ kỳ học rồi đồng bộ
        store1.deleteSemester(id: sem.id)
        #expect(store1.data.semesters.isEmpty)
        #expect(await store1.syncWithCloudNow() == nil)

        // Store 2 đồng bộ phải nhận trạng thái rỗng, không phục hồi kỳ đã xóa
        #expect(await store2.syncWithCloudNow() == nil)
        #expect(store2.data.semesters.isEmpty)
    }
}
