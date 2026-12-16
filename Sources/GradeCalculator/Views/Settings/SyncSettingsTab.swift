import SwiftUI
import AppKit
import GradeCalculatorCore

private enum CloudAuthTab: Int, CaseIterable, Identifiable {
    case signIn = 0
    case register = 1

    var id: Int { rawValue }
}

struct SyncSettingsTab: View {
    @Bindable var store: GradeStore
    var isEmbedded: Bool = false

    // Cloud Sync state
    @State private var authTab: CloudAuthTab = .signIn
    @State private var cloudEmail = ""
    @State private var cloudPassword = ""
    @State private var cloud2FAChallenge: String?
    @State private var cloud2FACode = ""
    @State private var cloudFeedback: String?
    @State private var cloudIsError = false
    @State private var showServerConfig = false
    @State private var serverURLDraft = ""
    @State private var showQuickLinkPaste = false
    @State private var quickLinkPasteText = ""
    @State private var generatedQuickLinkURI: String?
    @State private var showQuickLinkSheet = false
    @State private var pending2FASetup: CloudTwoFactorSetup?
    @State private var setup2FAConfirmCode = ""
    @State private var setup2FARecoveryCodes: [String]?
    @State private var copied2FASecret = false
    @State private var show2FASetupSheet = false
    @State private var showDisable2FASheet = false
    @State private var disable2FACode = ""
    @State private var confirmCloudLogout = false
    @State private var isCloudActionBusy = false

    // Legacy Gist state
    @State private var isGistExpanded = false
    @State private var gistTokenInput = ""
    @State private var gistIDInput = ""
    @State private var gistFeedback: String?
    @State private var gistIsError = false
    @State private var confirmDisconnectGist = false

    var body: some View {
        Group {
            if isEmbedded {
                syncContent
            } else {
                ScrollView {
                    syncContent
                        .padding(DesignTokens.spaceS)
                }
            }
        }
        .onAppear {
            if gistIDInput.isEmpty && !store.gistID.isEmpty {
                gistIDInput = store.gistID
            }
            isGistExpanded = store.isGistSyncConfigured
            serverURLDraft = store.cloudServerURL.absoluteString
        }
        .task {
            await store.refreshCloudSyncStatus()
        }
        .sheet(isPresented: $showQuickLinkSheet) {
            quickLinkSheet
        }
        .sheet(isPresented: $show2FASetupSheet) {
            setup2FASheet
        }
        .sheet(isPresented: $showDisable2FASheet) {
            disable2FASheet
        }
        .confirmationDialog(
            store.L("Đăng xuất đồng bộ đám mây?", "Sign Out of Cloud Sync?"),
            isPresented: $confirmCloudLogout,
            titleVisibility: .visible
        ) {
            Button(store.L("Đăng xuất (giữ bản mã hóa trên đám mây)", "Sign Out (Keep Cloud Copy)"), role: .destructive) {
                Task {
                    let err = await store.logoutCloudAccount(deleteRemoteVault: false)
                    cloudIsError = err != nil
                    cloudFeedback = err ?? store.cloudStatusMessage
                    cloudPassword = ""
                    cloud2FAChallenge = nil
                    cloud2FACode = ""
                }
            }
            Button(store.L("Đăng xuất & Xóa dữ liệu trên đám mây", "Sign Out & Delete Cloud Vault"), role: .destructive) {
                Task {
                    let err = await store.logoutCloudAccount(deleteRemoteVault: true)
                    cloudIsError = err != nil
                    cloudFeedback = err ?? store.cloudStatusMessage
                    cloudPassword = ""
                    cloud2FAChallenge = nil
                    cloud2FACode = ""
                }
            }
            Button(store.L("Hủy", "Cancel"), role: .cancel) {}
        } message: {
            Text(store.L(
                "Dữ liệu điểm hiện có trên Mac vẫn được giữ nguyên.",
                "Existing grade data on your Mac will be preserved."
            ))
        }
        .confirmationDialog(
            store.L("Ngắt đồng bộ GitHub Gist?", "Disconnect GitHub Gist Sync?"),
            isPresented: $confirmDisconnectGist,
            titleVisibility: .visible
        ) {
            Button(store.L("Ngắt kết nối và xóa token khỏi Keychain", "Disconnect and Remove Token from Keychain"), role: .destructive) {
                Task {
                    let error = await store.disconnectGistSyncAsync()
                    if error == nil {
                        gistTokenInput = ""
                        gistIDInput = ""
                    }
                    gistIsError = error != nil
                    gistFeedback = error ?? store.gistStatusMessage
                }
            }
            Button(store.L("Hủy", "Cancel"), role: .cancel) {}
        } message: {
            Text(store.L(
                "Dữ liệu hiện có trên Mac và Secret Gist trên GitHub đều được giữ nguyên.",
                "Existing data on your Mac and the Secret Gist on GitHub will be preserved."
            ))
        }
    }

    private var syncContent: some View {
        VStack(alignment: .leading, spacing: DesignTokens.spaceM) {
            cloudSyncSection

            Divider()

            DisclosureGroup(isExpanded: $isGistExpanded) {
                gistSyncSection
                    .padding(.top, DesignTokens.spaceS)
            } label: {
                HStack(spacing: DesignTokens.spaceS) {
                    Image(systemName: "arrow.triangle.branch")
                        .foregroundStyle(.secondary)
                    Text(store.L(
                        "Di chuyển dữ liệu cũ từ GitHub Secret Gist",
                        "Legacy Migration: GitHub Secret Gist"
                    ))
                        .font(.callout.weight(.semibold))
                    if store.isGistSyncConfigured {
                        Text(store.L("Đang bật", "Active"))
                            .font(.caption2.weight(.medium))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.accentColor.opacity(0.15))
                            .clipShape(Capsule())
                    }
                }
            }
        }
    }

    // MARK: - Cloud E2EE Sync Section

    private var cloudSyncSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: DesignTokens.spaceS) {
                Image(systemName: store.isCloudSyncConfigured ? "lock.icloud.fill" : "icloud.and.arrow.up")
                    .foregroundStyle(store.isCloudSyncConfigured ? Color.accentColor : Color.secondary)
                Text(store.L("Đồng bộ Đám mây Mã hóa Đầu cuối (Khuyên dùng)", "End-to-End Encrypted Cloud Sync (Recommended)"))
                    .font(.headline)
                Spacer()
                if store.isCloudSyncing || isCloudActionBusy {
                    ProgressView()
                        .controlSize(.small)
                }
            }

            Text(store.L(
                "Tự động đồng bộ giữa Mac và iPhone sau 1–5 giây khi đang mở app. Dữ liệu được mã hóa AES-256-GCM trên thiết bị; máy chủ chỉ lưu bản mã hóa.",
                "Automatically syncs between Mac and iPhone within 1–5 seconds while active. Data is encrypted on-device with AES-256-GCM; the server only stores ciphertext."
            ))
                .font(.caption)
                .foregroundStyle(.secondary)

            if store.isCloudSyncConfigured {
                cloudSignedInView
            } else {
                cloudSignedOutView
            }

            DisclosureGroup(isExpanded: $showServerConfig) {
                VStack(alignment: .leading, spacing: DesignTokens.spaceS) {
                    HStack(spacing: DesignTokens.spaceS) {
                        TextField(CloudSyncConfig.defaultServerURLString, text: $serverURLDraft)
                            .textFieldStyle(.roundedBorder)
                        Button(store.L("Lưu URL", "Save URL")) {
                            let err = store.updateCloudServerURL(serverURLDraft)
                            cloudIsError = err != nil
                            cloudFeedback = err ?? store.cloudStatusMessage
                            serverURLDraft = store.cloudServerURL.absoluteString
                        }
                        .buttonStyle(.bordered)
                        Button(store.L("Mặc định", "Default")) {
                            let err = store.updateCloudServerURL("")
                            cloudIsError = err != nil
                            cloudFeedback = err ?? store.cloudStatusMessage
                            serverURLDraft = store.cloudServerURL.absoluteString
                        }
                        .buttonStyle(.bordered)
                    }
                    Text(store.L(
                        "Mặc định sử dụng Cloudflare Worker chính thức. Có thể đổi sang Worker tự triển khai.",
                        "Uses the official Cloudflare Worker by default. You can switch to a self-hosted Worker."
                    ))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                .padding(.top, 6)
            } label: {
                Text(store.L("Tùy chọn máy chủ đồng bộ", "Sync Server Options"))
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
            }

            if let msg = cloudFeedback ?? store.cloudStatusMessage {
                HStack(spacing: 6) {
                    Image(systemName: cloudIsError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                        .foregroundStyle(cloudIsError ? Color.orange : Color.green)
                    Text(msg)
                        .font(.caption)
                        .foregroundStyle(cloudIsError ? Color.orange : Color.secondary)
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.primary.opacity(0.04))
        .clipShape(RoundedRectangle(cornerRadius: DesignTokens.radiusM))
        .overlay {
            RoundedRectangle(cornerRadius: DesignTokens.radiusM)
                .strokeBorder(Color(nsColor: .separatorColor).opacity(0.6), lineWidth: 1)
        }
    }

    private var cloudSignedInView: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Label(store.cloudUserEmail, systemImage: "person.crop.circle.fill")
                    .font(.callout.weight(.medium))
                    .textSelection(.enabled)

                Text(store.isCloud2FAEnabled
                     ? store.L("2FA Đang bật", "2FA On")
                     : store.L("2FA Chưa bật", "2FA Off"))
                    .font(.caption2.weight(.semibold))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background((store.isCloud2FAEnabled ? Color.green : Color.secondary).opacity(0.15))
                    .foregroundStyle(store.isCloud2FAEnabled ? Color.green : Color.secondary)
                    .clipShape(Capsule())

                Spacer()

                if let syncedAt = store.cloudLastSyncedAt {
                    Text(store.L(
                        "Đồng bộ lúc \(syncedAt.formatted(date: .abbreviated, time: .shortened))",
                        "Synced at \(syncedAt.formatted(date: .abbreviated, time: .shortened))"
                    ))
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
            }

            HStack(spacing: 10) {
                Button {
                    Task {
                        let err = await store.syncWithCloudNow(silentIfUnchanged: false)
                        cloudIsError = err != nil
                        cloudFeedback = err ?? store.cloudStatusMessage
                    }
                } label: {
                    Label(store.L("Đồng bộ ngay", "Sync Now"), systemImage: "arrow.triangle.2.circlepath")
                }
                .buttonStyle(.borderedProminent)
                .disabled(store.isCloudSyncing)

                Button {
                    Task {
                        isCloudActionBusy = true
                        let result = await store.createQuickLinkQRPayload()
                        isCloudActionBusy = false
                        switch result {
                        case .success(let uri):
                            generatedQuickLinkURI = uri
                            showQuickLinkSheet = true
                        case .failure(let error):
                            cloudIsError = true
                            cloudFeedback = error.localizedDescription
                        }
                    }
                } label: {
                    Label(store.L("Liên kết máy khác (QR)", "Link Device (QR)"), systemImage: "qrcode")
                }
                .buttonStyle(.bordered)
                .disabled(isCloudActionBusy)

                if store.isCloud2FAEnabled {
                    Button {
                        disable2FACode = ""
                        showDisable2FASheet = true
                    } label: {
                        Label(store.L("Tắt 2FA", "Disable 2FA"), systemImage: "shield.slash")
                    }
                    .buttonStyle(.bordered)
                } else {
                    Button {
                        Task {
                            isCloudActionBusy = true
                            let result = await store.beginCloud2FASetup()
                            isCloudActionBusy = false
                            switch result {
                            case .success(let setup):
                                pending2FASetup = setup
                                setup2FAConfirmCode = ""
                                setup2FARecoveryCodes = nil
                                copied2FASecret = false
                                show2FASetupSheet = true
                            case .failure(let error):
                                cloudIsError = true
                                cloudFeedback = error.localizedDescription
                            }
                        }
                    } label: {
                        Label(store.L("Bật 2FA", "Enable 2FA"), systemImage: "lock.shield")
                    }
                    .buttonStyle(.bordered)
                    .disabled(isCloudActionBusy)
                }

                Spacer()

                Button(store.L("Đăng xuất", "Sign Out"), role: .destructive) {
                    confirmCloudLogout = true
                }
                .buttonStyle(.bordered)
            }
        }
    }

    private var cloudSignedOutView: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let challenge = cloud2FAChallenge {
                VStack(alignment: .leading, spacing: 8) {
                    Text(store.L(
                        "Nhập mã 6 số từ ứng dụng xác thực (hoặc mã khôi phục 8 ký tự):",
                        "Enter the 6-digit code from your authenticator app (or an 8-character recovery code):"
                    ))
                        .font(.caption.weight(.medium))

                    HStack(spacing: 10) {
                        TextField(store.L("Mã 2FA / Mã khôi phục", "2FA / Recovery Code"), text: $cloud2FACode)
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 220)

                        Button(store.L("Xác nhận 2FA", "Verify 2FA")) {
                            Task {
                                let err = await store.verifyCloudLogin2FA(
                                    email: cloudEmail,
                                    password: cloudPassword,
                                    challengeToken: challenge,
                                    code: cloud2FACode
                                )
                                cloudIsError = err != nil
                                cloudFeedback = err ?? store.cloudStatusMessage
                                if err == nil {
                                    cloudPassword = ""
                                    cloud2FAChallenge = nil
                                    cloud2FACode = ""
                                }
                            }
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(store.isCloudSyncing || cloud2FACode.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                        Button(store.L("Quay lại", "Back")) {
                            cloud2FAChallenge = nil
                            cloud2FACode = ""
                        }
                        .buttonStyle(.bordered)
                    }
                }
            } else {
                Picker("", selection: $authTab) {
                    Text(store.L("Đăng nhập", "Sign In")).tag(CloudAuthTab.signIn)
                    Text(store.L("Đăng ký mới", "Create Account")).tag(CloudAuthTab.register)
                }
                .pickerStyle(.segmented)
                .frame(width: 240)

                HStack(spacing: 10) {
                    TextField("Email", text: $cloudEmail)
                        .textFieldStyle(.roundedBorder)

                    SecureField(
                        authTab == .register
                            ? store.L("Mật khẩu (tối thiểu 8 ký tự)", "Password (min 8 chars)")
                            : store.L("Mật khẩu", "Password"),
                        text: $cloudPassword
                    )
                        .textFieldStyle(.roundedBorder)
                }

                HStack(spacing: 10) {
                    Button {
                        Task {
                            if authTab == .register {
                                let err = await store.registerCloudAccount(email: cloudEmail, password: cloudPassword)
                                cloudIsError = err != nil
                                cloudFeedback = err ?? store.cloudStatusMessage
                                if err == nil {
                                    cloudPassword = ""
                                }
                            } else {
                                let outcome = await store.loginCloudAccount(email: cloudEmail, password: cloudPassword)
                                switch outcome {
                                case .signedIn:
                                    cloudIsError = false
                                    cloudFeedback = store.cloudStatusMessage
                                    cloudPassword = ""
                                case .requires2FA(let challenge):
                                    cloudIsError = false
                                    cloud2FAChallenge = challenge
                                    cloud2FACode = ""
                                    cloudFeedback = nil
                                case .failed(let message):
                                    cloudIsError = true
                                    cloudFeedback = message
                                }
                            }
                        }
                    } label: {
                        Label(
                            authTab == .register
                                ? store.L("Đăng ký & Đồng bộ", "Register & Sync")
                                : store.L("Đăng nhập & Đồng bộ", "Sign In & Sync"),
                            systemImage: "person.badge.key.fill"
                        )
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(store.isCloudSyncing || cloudEmail.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || cloudPassword.isEmpty)

                    Button {
                        showQuickLinkPaste.toggle()
                    } label: {
                        Label(store.L("Liên kết nhanh bằng mã QR", "Quick-Link via Code"), systemImage: "qrcode")
                    }
                    .buttonStyle(.bordered)
                }

                if showQuickLinkPaste {
                    HStack(spacing: 8) {
                        TextField("hanugrade://link?...", text: $quickLinkPasteText)
                            .textFieldStyle(.roundedBorder)

                        Button(store.L("Kết nối", "Connect")) {
                            Task {
                                let err = await store.connectViaQuickLinkQRPayload(quickLinkPasteText)
                                cloudIsError = err != nil
                                cloudFeedback = err ?? store.cloudStatusMessage
                                if err == nil {
                                    quickLinkPasteText = ""
                                    showQuickLinkPaste = false
                                }
                            }
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(store.isCloudSyncing || quickLinkPasteText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
            }
        }
    }

    // MARK: - Sheets

    private var quickLinkSheet: some View {
        VStack(spacing: DesignTokens.spaceM) {
            Text(store.L("Liên kết thiết bị khác", "Link Another Device"))
                .font(.headline)

            Text(store.L(
                "Quét mã QR này trên iPhone (hoặc sao chép mã liên kết). Mã chỉ dùng một lần và hết hạn sau 2 phút.",
                "Scan this QR code on iPhone (or copy the link code). Single-use and expires in 2 minutes."
            ))
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)

            if let uri = generatedQuickLinkURI {
                QRCodeCardView(payload: uri, size: 200)

                HStack(spacing: DesignTokens.spaceS) {
                    Button(store.L("Sao chép mã liên kết", "Copy Link Code")) {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(uri, forType: .string)
                    }
                    .buttonStyle(.bordered)

                    Button(store.L("Đóng", "Close")) {
                        showQuickLinkSheet = false
                    }
                    .buttonStyle(.borderedProminent)
                }
            }
        }
        .padding(DesignTokens.spaceL)
        .frame(width: 380)
    }

    private var setup2FASheet: some View {
        VStack(alignment: .leading, spacing: DesignTokens.spaceM) {
            Text(store.L("Thiết lập Xác thực 2 lớp (2FA)", "Set Up Two-Factor Authentication"))
                .font(.headline)

            if let codes = setup2FARecoveryCodes {
                Text(store.L(
                    "Đã bật 2FA thành công. Lưu lại 8 mã khôi phục dùng 1 lần này ở nơi an toàn:",
                    "2FA is enabled. Save these 8 single-use recovery codes in a safe place:"
                ))
                    .font(.callout)

                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                    ForEach(codes, id: \.self) { code in
                        Text(code)
                            .font(.callout.monospaced().weight(.medium))
                            .padding(6)
                            .frame(maxWidth: .infinity)
                            .background(Color.primary.opacity(0.06))
                            .clipShape(RoundedRectangle(cornerRadius: DesignTokens.radiusS))
                    }
                }

                HStack {
                    Button(store.L("Sao chép tất cả", "Copy All")) {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(codes.joined(separator: "\n"), forType: .string)
                    }
                    .buttonStyle(.bordered)

                    Spacer()

                    Button(store.L("Hoàn tất", "Done")) {
                        show2FASetupSheet = false
                    }
                    .buttonStyle(.borderedProminent)
                }
            } else if let setup = pending2FASetup {
                Text(store.L(
                    "Quét mã QR bằng Apple Passwords, Google Authenticator hoặc 1Password, sau đó nhập mã 6 số để kích hoạt:",
                    "Scan this QR code with Apple Passwords, Google Authenticator, or 1Password, then enter the 6-digit code:"
                ))
                    .font(.callout)
                    .foregroundStyle(.secondary)

                HStack {
                    Spacer()
                    QRCodeCardView(payload: setup.otpauthURI, size: 170)
                    Spacer()
                }

                HStack(spacing: 8) {
                    Text(store.L("Khóa thủ công:", "Manual secret:"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(setup.manualSecret)
                        .font(.caption.monospaced())
                        .textSelection(.enabled)
                    Spacer()
                    Button {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(setup.manualSecret, forType: .string)
                        copied2FASecret = true
                    } label: {
                        Label(
                            copied2FASecret ? store.L("Đã chép", "Copied") : store.L("Sao chép", "Copy"),
                            systemImage: copied2FASecret ? "checkmark" : "doc.on.doc"
                        )
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }

                HStack(spacing: 10) {
                    TextField(store.L("Mã 6 số xác nhận", "6-digit confirmation code"), text: $setup2FAConfirmCode)
                        .textFieldStyle(.roundedBorder)

                    Button(store.L("Kích hoạt 2FA", "Enable 2FA")) {
                        Task {
                            let res = await store.confirmCloud2FASetup(code: setup2FAConfirmCode)
                            switch res {
                            case .success(let codes):
                                setup2FARecoveryCodes = codes
                                cloudIsError = false
                            case .failure(let error):
                                cloudIsError = true
                                cloudFeedback = error.localizedDescription
                            }
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(setup2FAConfirmCode.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                    Button(store.L("Hủy", "Cancel")) {
                        show2FASetupSheet = false
                    }
                    .buttonStyle(.bordered)
                }
            }
        }
        .padding(DesignTokens.spaceL)
        .frame(width: 440)
    }

    private var disable2FASheet: some View {
        VStack(alignment: .leading, spacing: DesignTokens.spaceM) {
            Text(store.L("Tắt Xác thực 2 lớp (2FA)", "Disable Two-Factor Authentication"))
                .font(.headline)

            Text(store.L(
                "Nhập mã 6 số hiện tại hoặc một mã khôi phục để xác nhận tắt 2FA:",
                "Enter a current 6-digit TOTP code or a recovery code to disable 2FA:"
            ))
                .font(.callout)
                .foregroundStyle(.secondary)

            TextField(store.L("Mã 2FA / Mã khôi phục", "2FA / Recovery Code"), text: $disable2FACode)
                .textFieldStyle(.roundedBorder)

            HStack {
                Spacer()
                Button(store.L("Hủy", "Cancel")) {
                    showDisable2FASheet = false
                }
                .buttonStyle(.bordered)

                Button(store.L("Tắt 2FA", "Disable 2FA"), role: .destructive) {
                    Task {
                        let err = await store.disableCloud2FA(code: disable2FACode)
                        cloudIsError = err != nil
                        cloudFeedback = err ?? store.cloudStatusMessage
                        if err == nil {
                            showDisable2FASheet = false
                        }
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(disable2FACode.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(DesignTokens.spaceL)
        .frame(width: 380)
    }

    // MARK: - Legacy Gist Section

    private var gistSyncSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: DesignTokens.spaceS) {
                Image(systemName: store.isGistSyncConfigured ? "icloud.fill" : "bolt.horizontal.icloud")
                    .foregroundStyle(store.isGistSyncConfigured ? Color.accentColor : Color.secondary)
                Text(store.L("Đồng bộ tự động qua GitHub Secret Gist (Mac ↔ iPhone)", "Auto-Sync via GitHub Secret Gist (Mac ↔ iPhone)"))
                    .font(.headline)
                Spacer()
                if store.isGistSyncing {
                    ProgressView()
                        .controlSize(.small)
                }
            }

            Text(store.L(
                "Giữ lại để kéo dữ liệu cũ từ GitHub Secret Gist sang Đồng bộ Đám mây. Sau khi chuyển xong bạn có thể ngắt kết nối Gist.",
                "Kept for migrating existing data from GitHub Secret Gist to Cloud Sync. You can disconnect Gist once migrated."
            ))
                .font(.caption)
                .foregroundStyle(.secondary)

            if store.isGistSyncConfigured {
                HStack(spacing: 10) {
                    Text("Gist ID: \(store.gistID)")
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)

                    Button(store.L("Sao chép ID", "Copy ID")) {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(store.gistID, forType: .string)
                        gistIsError = false
                        gistFeedback = store.L("Đã sao chép Gist ID.", "Copied Gist ID.")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                    Spacer()

                    if let syncedAt = store.gistLastSyncedAt {
                        Text(store.L(
                            "Đồng bộ lúc \(syncedAt.formatted(Date.FormatStyle(date: .abbreviated, time: .shortened).locale(store.language.locale)))",
                            "Synced at \(syncedAt.formatted(Date.FormatStyle(date: .abbreviated, time: .shortened).locale(store.language.locale)))"
                        ))
                            .font(.caption)
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                }

                HStack(spacing: 10) {
                    Button {
                        Task {
                            let err = await store.syncWithGistNow()
                            gistIsError = err != nil
                            gistFeedback = err ?? store.gistStatusMessage
                        }
                    } label: {
                        Label(store.L("Đồng bộ Gist ngay", "Sync Gist Now"), systemImage: "arrow.triangle.2.circlepath")
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(store.isGistSyncing)

                    Spacer()

                    Button(store.L("Ngắt kết nối Gist", "Disconnect Gist"), role: .destructive) {
                        confirmDisconnectGist = true
                    }
                    .buttonStyle(.bordered)
                    .disabled(store.isGistSyncing)
                }
            } else {
                HStack(spacing: 10) {
                    SecureField(store.L("GitHub Token (chỉ cần quyền gist)", "GitHub Token (gist scope only)"), text: $gistTokenInput)
                        .textFieldStyle(.roundedBorder)

                    TextField(store.L("Gist ID (để trống để tự tìm/tạo)", "Gist ID (leave blank to auto-find/create)"), text: $gistIDInput)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 220)
                }

                HStack(spacing: 10) {
                    Button {
                        Task {
                            let err = await store.configureAndSyncGist(
                                token: gistTokenInput,
                                gistID: gistIDInput
                            )
                            gistIsError = err != nil
                            gistFeedback = err ?? store.gistStatusMessage
                            if err == nil {
                                gistTokenInput = ""
                                gistIDInput = store.gistID
                            }
                        }
                    } label: {
                        Label(store.L("Kết nối & Đồng bộ Gist", "Connect & Sync Gist"), systemImage: "arrow.triangle.2.circlepath.circle.fill")
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(store.isGistSyncing || gistTokenInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                    if let tokenURL = URL(string: "https://github.com/settings/tokens/new?scopes=gist&description=Grade%20Calculator%20Sync") {
                        Link(store.L("Mở trang tạo Token (quyền gist)", "Create Token (gist scope)"), destination: tokenURL)
                            .font(.callout)
                    }
                }
            }

            if let msg = gistFeedback ?? store.gistStatusMessage {
                HStack(spacing: 6) {
                    Image(systemName: gistIsError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                        .foregroundStyle(gistIsError ? Color.orange : Color.green)
                    Text(msg)
                        .font(.caption)
                        .foregroundStyle(gistIsError ? Color.orange : Color.secondary)
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.primary.opacity(0.04))
        .clipShape(RoundedRectangle(cornerRadius: DesignTokens.radiusM))
        .overlay {
            RoundedRectangle(cornerRadius: DesignTokens.radiusM)
                .strokeBorder(Color(nsColor: .separatorColor).opacity(0.6), lineWidth: 1)
        }
    }
}
