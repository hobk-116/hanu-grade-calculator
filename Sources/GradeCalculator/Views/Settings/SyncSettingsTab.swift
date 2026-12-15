import SwiftUI
import AppKit
import GradeCalculatorCore

private enum SyncFolderCreator {
    static func createDirectoryIfNeeded(at url: URL) async {
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }
}

struct SyncSettingsTab: View {
    @Bindable var store: GradeStore
    @State private var gistTokenInput = ""
    @State private var gistIDInput = ""
    @State private var gistFeedback: String?
    @State private var gistIsError = false
    @State private var confirmDisconnectGist = false
    @State private var feedbackMessage: String?
    @State private var isError = false
    @State private var confirmDisconnect = false

    private var defaultICloudFolderURL: URL? {
        GradeStore.defaultMacICloudDriveFolderURL()
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: DesignTokens.spaceM) {
                gistSyncSection

                Divider()

                Text(store.L(
                    "Thư mục lưu trữ iCloud Drive (mặc định iCloud Drive/Grade Calculator)",
                    "iCloud Drive storage folder (default: iCloud Drive/Grade Calculator)"
                ))
                    .font(.callout.weight(.semibold))

                statusBox

                if let conflict = store.pendingSyncConflict {
                    conflictBox(conflict)
                }

                HStack(spacing: 10) {
                    Button {
                        chooseFolder()
                    } label: {
                        Label(
                            store.storageMode.isSynced
                                ? store.L("Đổi thư mục đồng bộ…", "Change Sync Folder…")
                                : store.L("Chọn thư mục đồng bộ…", "Choose Sync Folder…"),
                            systemImage: "folder.badge.gearshape"
                        )
                    }
                    .buttonStyle(.borderedProminent)

                    if let defaultFolder = defaultICloudFolderURL,
                       store.storageMode.folderURL?.standardizedFileURL != defaultFolder.standardizedFileURL {
                        Button(store.L("Dùng mặc định (Grade Calculator)", "Use Default (Grade Calculator)")) {
                            Task {
                                await SyncFolderCreator.createDirectoryIfNeeded(at: defaultFolder)
                                let err = await store.connectSyncedFolderAsync(defaultFolder)
                                isError = err != nil
                                feedbackMessage = err ?? (store.pendingSyncConflict == nil ? store.syncStatusMessage : nil)
                            }
                        }
                        .buttonStyle(.bordered)
                    }

                    Button {
                        Task {
                            let reloaded = await store.reloadFromDiskIfChangedAsync()
                            isError = false
                            feedbackMessage = reloaded
                                ? store.L("Đã nạp bản mới nhất từ thư mục lưu trữ.", "Loaded the latest version from sync folder.")
                                : store.L("Dữ liệu hiện tại đã là bản mới nhất.", "Local data is already up to date.")
                        }
                    } label: {
                        Label(store.L("Nạp lại ngay", "Reload Now"), systemImage: "arrow.clockwise")
                    }
                    .buttonStyle(.bordered)

                    if store.storageMode.isSynced {
                        Button(store.L("Mở trong Finder", "Show in Finder")) {
                            NSWorkspace.shared.activateFileViewerSelecting([store.activeStorageURL])
                        }
                        .buttonStyle(.bordered)

                        Spacer()

                        Button(store.L("Dùng tệp cục bộ trên Mac", "Use Local File on Mac"), role: .destructive) {
                            confirmDisconnect = true
                        }
                        .buttonStyle(.bordered)
                    }
                }

                if let message = feedbackMessage ?? store.syncStatusMessage {
                    HStack(spacing: DesignTokens.spaceS) {
                        Image(systemName: isError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                            .foregroundStyle(isError ? Color.orange : Color.green)
                        Text(message)
                            .font(.callout)
                            .foregroundStyle(isError ? Color.orange : Color.secondary)
                    }
                }

                Divider()

                VStack(alignment: .leading, spacing: 6) {
                    Text(store.L("Lưu ý về dữ liệu cục bộ trên Mac", "Note on Local Data on Mac"))
                        .font(.callout.weight(.semibold))
                    Text(store.L(
                        "Tệp gốc tại ~/Library/Application Support/GradeCalculator/store.json luôn được giữ lại khi bạn chuyển sang thư mục đồng bộ. Bạn có thể quay về bản cục bộ bất cứ lúc nào mà không mất 2 kỳ học ban đầu.",
                        "Your original file at ~/Library/Application Support/GradeCalculator/store.json is always preserved when switching to a sync folder. You can revert to local storage anytime."
                    ))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(DesignTokens.spaceS)
        }
        .onAppear {
            if gistIDInput.isEmpty && !store.gistID.isEmpty {
                gistIDInput = store.gistID
            }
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
        .confirmationDialog(
            store.L("Quay về lưu cục bộ trên Mac?", "Switch Back to Local Storage on Mac?"),
            isPresented: $confirmDisconnect,
            titleVisibility: .visible
        ) {
            Button(store.L("Mang bản mới nhất về lưu cục bộ trên Mac", "Keep Latest Data Locally on Mac")) {
                Task {
                    let err = await store.disconnectSyncedFolderAsync(copySyncedDataToLocal: true)
                    isError = err != nil
                    feedbackMessage = err ?? store.syncStatusMessage
                }
            }
            Button(store.L("Đọc lại tệp cục bộ sẵn có trên Mac", "Revert to Existing Local File on Mac")) {
                Task {
                    let err = await store.disconnectSyncedFolderAsync(copySyncedDataToLocal: false)
                    isError = err != nil
                    feedbackMessage = err ?? store.syncStatusMessage
                }
            }
            Button(store.L("Hủy", "Cancel"), role: .cancel) {}
        } message: {
            Text(store.L(
                "Thư mục trên iCloud Drive vẫn được giữ nguyên; máy Mac sẽ ngừng theo dõi thư mục đó.",
                "The folder on iCloud Drive will remain intact; your Mac will stop syncing with it."
            ))
        }
    }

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
                "Tạo 1 GitHub Token chỉ bật quyền gist rồi nhập cùng token đó trên Mac và iPhone. Dữ liệu lưu trong Secret Gist riêng (không liên quan đến repo mã nguồn), token lưu trong Keychain.",
                "Create a GitHub Token with only the 'gist' scope and enter it on both Mac and iPhone. Data is stored in a private Secret Gist, and the token is saved in Keychain."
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

    private var statusBox: some View {
        VStack(alignment: .leading, spacing: DesignTokens.spaceS) {
            HStack(spacing: DesignTokens.spaceS) {
                Image(systemName: store.storageMode.isSynced ? "icloud.fill" : "internaldrive")
                    .foregroundStyle(store.storageMode.isSynced ? Color.accentColor : Color.secondary)
                Text(store.storageMode.isSynced
                     ? store.L("Đang đồng bộ qua thư mục dùng chung", "Syncing via shared folder")
                     : store.L("Đang lưu cục bộ trên Mac", "Stored locally on Mac"))
                    .font(.headline)
                Spacer()
                Text(store.data.briefSummary)
                    .font(.caption.weight(.medium))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }

            Text(store.activeStorageURL.path)
                .font(.caption)
                .foregroundStyle(.secondary)
                .textSelection(.enabled)

            if let lastSyncedAt = store.lastSyncedAt {
                Text(store.L(
                    "Đồng bộ gần nhất: \(lastSyncedAt.formatted(Date.FormatStyle(date: .abbreviated, time: .shortened).locale(store.language.locale)))",
                    "Last synced: \(lastSyncedAt.formatted(Date.FormatStyle(date: .abbreviated, time: .shortened).locale(store.language.locale)))"
                ))
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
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

    private func conflictBox(_ conflict: PendingSyncConflict) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: DesignTokens.spaceS) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                Text(store.L("Phát hiện hai bản dữ liệu khác nhau", "Data conflict detected"))
                    .font(.callout.weight(.semibold))
            }

            Text(store.L(
                "Bản trên Mac hiện có \(conflict.localSummary). Thư mục \"\(conflict.folderName)\" đã có \(conflict.remoteSummary). Chọn phương án xử lý (ứng dụng luôn tạo tệp sao lưu trước khi ghi):",
                "Your Mac has \(conflict.localSummary). Folder \"\(conflict.folderName)\" has \(conflict.remoteSummary). Choose how to resolve (backups are created automatically):"
            ))
                .font(.caption)
                .foregroundStyle(.secondary)

            HStack(spacing: DesignTokens.spaceS) {
                Button(store.L("Gộp hai bên (khuyên dùng)", "Merge Both (Recommended)")) {
                    applyResolution(.mergeBoth)
                }
                .buttonStyle(.borderedProminent)

                Button(store.L("Dùng bản trong thư mục", "Use Folder Copy")) {
                    applyResolution(.useRemote)
                }
                .buttonStyle(.bordered)

                Button(store.L("Ghi bản Mac lên thư mục", "Upload Mac Copy")) {
                    applyResolution(.overwriteRemoteWithLocal)
                }
                .buttonStyle(.bordered)

                Button(store.L("Hủy", "Cancel")) {
                    store.cancelPendingSyncConflict()
                    feedbackMessage = nil
                }
                .buttonStyle(.plain)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.orange.opacity(0.08))
        .clipShape(RoundedRectangle(cornerRadius: DesignTokens.radiusM))
        .overlay {
            RoundedRectangle(cornerRadius: DesignTokens.radiusM)
                .strokeBorder(Color.orange.opacity(0.35), lineWidth: 1)
        }
    }

    private func applyResolution(_ resolution: SyncConflictResolution) {
        Task {
            let err = await store.resolvePendingSyncConflictAsync(resolution)
            isError = err != nil
            feedbackMessage = err ?? store.syncStatusMessage
        }
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.title = store.L("Chọn thư mục đồng bộ (mặc định: iCloud Drive/Grade Calculator)", "Choose Sync Folder (default: iCloud Drive/Grade Calculator)")
        panel.prompt = store.L("Chọn thư mục này", "Select Folder")
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        if let defaultICloudFolderURL {
            if FileManager.default.fileExists(atPath: defaultICloudFolderURL.path) {
                panel.directoryURL = defaultICloudFolderURL
            } else {
                panel.directoryURL = defaultICloudFolderURL.deletingLastPathComponent()
            }
        }

        if panel.runModal() == .OK, let folderURL = panel.url {
            Task {
                let err = await store.connectSyncedFolderAsync(folderURL)
                isError = err != nil
                if err != nil {
                    feedbackMessage = err
                } else if store.pendingSyncConflict == nil {
                    feedbackMessage = store.syncStatusMessage
                } else {
                    feedbackMessage = nil
                }
            }
        }
    }
}
