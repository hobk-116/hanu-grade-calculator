import SwiftUI
import UniformTypeIdentifiers
import UIKit
import GradeCalculatorCore

struct IOSSettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @Bindable var store: GradeStore
    let updateChecker: AppUpdateChecker
    let isEmbeddedInTab: Bool

    @State private var selectedSection = 0
    @State private var standardDraft: StandardPreset
    @State private var gamifyDraft: GamifyPreset
    @State private var pickerPresenter = IOSDocumentPickerPresenter()
    @State private var gistTokenInput = ""
    @State private var gistIDInput: String
    @State private var gistFeedback: String?
    @State private var gistIsError = false
    @State private var confirmDisconnectGist = false
    @State private var isSyncBusy = false
    @State private var confirmDisconnect = false
    @State private var syncFeedback: String?
    @State private var syncIsError = false
    @State private var diagnosticNote: String?
    @State private var presetError: String?
    @State private var presetSavedText: String?

    init(store: GradeStore, updateChecker: AppUpdateChecker, isEmbeddedInTab: Bool = false) {
        self.store = store
        self.updateChecker = updateChecker
        self.isEmbeddedInTab = isEmbeddedInTab
        _standardDraft = State(initialValue: store.data.standardPreset)
        _gamifyDraft = State(initialValue: store.data.gamifyPreset)
        _gistIDInput = State(initialValue: store.gistID)
    }

    var body: some View {
        Group {
            if isEmbeddedInTab {
                settingsContent
            } else {
                NavigationStack { settingsContent }
            }
        }
    }

    private var settingsContent: some View {
        VStack(spacing: 0) {
            HStack(spacing: DesignTokens.spaceS) {
                Text(store.L("Ngôn ngữ", "Language"))
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.secondary)
                Spacer()
                Picker(store.L("Ngôn ngữ", "Language"), selection: $store.language) {
                    ForEach(AppLanguage.allCases) { lang in
                        Text(lang.flaggedTitle).tag(lang)
                    }
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 230)
                .accessibilityLabel(store.L("Ngôn ngữ ứng dụng", "App Language"))
            }
            .padding(.horizontal, DesignTokens.spaceM)
            .padding(.top, DesignTokens.spaceS)

            Picker(store.L("Mục cài đặt", "Settings Section"), selection: $selectedSection) {
                Text(store.L("Đồng bộ", "Sync")).tag(0)
                Text(store.L("Mặc định", "Default")).tag(1)
                Text("Gamify").tag(2)
                Text(store.L("Cập nhật", "Updates")).tag(3)
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, DesignTokens.spaceM)
            .padding(.vertical, DesignTokens.spaceS)

            switch selectedSection {
            case 0: syncSettingsForm
            case 1: standardPresetForm
            case 2: gamifyPresetForm
            default: IOSUpdateSettingsForm(updateChecker: updateChecker, language: store.language)
            }
        }
        .background(Color(uiColor: .systemGroupedBackground))
        .navigationTitle(store.L("Cài đặt", "Settings"))
        .navigationBarTitleDisplayMode(.inline)
        .scrollDismissesKeyboard(.interactively)
        .task {
            await store.refreshGistTokenStatus()
        }
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                if !isEmbeddedInTab {
                    Button(store.L("Xong", "Done")) { dismiss() }
                }
            }
        }
        .confirmationDialog(
            store.L("Ngắt thư mục đồng bộ?", "Disconnect Sync Folder?"),
            isPresented: $confirmDisconnect,
            titleVisibility: .visible
        ) {
            Button(store.L("Giữ bản mới nhất trên iPhone", "Keep Latest Data on iPhone")) {
                isSyncBusy = true
                Task {
                    let err = await store.disconnectSyncedFolderAsync(copySyncedDataToLocal: true)
                    isSyncBusy = false
                    syncIsError = err != nil
                    syncFeedback = err ?? store.syncStatusMessage
                }
            }
            Button(store.L("Quay về dữ liệu cục bộ trước đó", "Revert to Previous Local Data")) {
                isSyncBusy = true
                Task {
                    let err = await store.disconnectSyncedFolderAsync(copySyncedDataToLocal: false)
                    isSyncBusy = false
                    syncIsError = err != nil
                    syncFeedback = err ?? store.syncStatusMessage
                    standardDraft = store.data.standardPreset
                    gamifyDraft = store.data.gamifyPreset
                }
            }
            Button(store.L("Hủy", "Cancel"), role: .cancel) {}
        } message: {
            Text(store.L(
                "Tệp trên iCloud Drive không bị xóa; ứng dụng chỉ chuyển sang lưu cục bộ trên iPhone.",
                "The file on iCloud Drive will not be deleted; the app will switch to local storage on iPhone."
            ))
        }
        .confirmationDialog(
            store.L("Ngắt đồng bộ GitHub Gist?", "Disconnect GitHub Gist Sync?"),
            isPresented: $confirmDisconnectGist,
            titleVisibility: .visible
        ) {
            Button(store.L("Ngắt kết nối và xóa token khỏi máy", "Disconnect and Remove Token"), role: .destructive) {
                Task {
                    let err = await store.disconnectGistSyncAsync()
                    gistIsError = err != nil
                    gistFeedback = err ?? store.gistStatusMessage
                    if err == nil {
                        gistTokenInput = ""
                        gistIDInput = ""
                    }
                }
            }
            Button(store.L("Hủy", "Cancel"), role: .cancel) {}
        } message: {
            Text(store.L(
                "Dữ liệu trên iPhone và Secret Gist trên GitHub đều được giữ nguyên.",
                "Data on your iPhone and the Secret Gist on GitHub will remain intact."
            ))
        }
    }

    private var syncSettingsForm: some View {
        Form {
            Section {
                HStack(spacing: DesignTokens.spaceSM) {
                    Image(systemName: store.isGistSyncConfigured ? "icloud.fill" : "bolt.horizontal.icloud")
                        .font(.title3)
                        .foregroundStyle(store.isGistSyncConfigured ? Color.accentColor : Color.secondary)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(store.isGistSyncConfigured
                             ? store.L("Đã bật đồng bộ GitHub Gist", "GitHub Gist Sync Enabled")
                             : store.L("Đồng bộ tự động qua GitHub Gist", "Auto-Sync via GitHub Gist"))
                            .font(.subheadline.weight(.semibold))
                        Text(store.data.briefSummary)
                            .font(.caption)
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                        if let syncedAt = store.gistLastSyncedAt {
                            Text(store.L(
                                "Đồng bộ lúc \(syncedAt.formatted(Date.FormatStyle(date: .abbreviated, time: .shortened).locale(store.language.locale)))",
                                "Synced at \(syncedAt.formatted(Date.FormatStyle(date: .abbreviated, time: .shortened).locale(store.language.locale)))"
                            ))
                                .font(.caption2)
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    if store.isGistSyncing {
                        ProgressView()
                    }
                }
                .padding(.vertical, 2)

                if store.isGistSyncConfigured {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Gist ID")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Text(store.gistID)
                                .font(.caption.monospaced())
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                        Spacer()
                        Button(store.L("Sao chép", "Copy")) {
                            UIPasteboard.general.string = store.gistID
                            gistIsError = false
                            gistFeedback = store.L("Đã sao chép Gist ID.", "Copied Gist ID.")
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }

                    Button {
                        Task {
                            let err = await store.syncWithGistNow()
                            gistIsError = err != nil
                            gistFeedback = err ?? store.gistStatusMessage
                            standardDraft = store.data.standardPreset
                            gamifyDraft = store.data.gamifyPreset
                        }
                    } label: {
                        Label(store.L("Đồng bộ GitHub Gist ngay", "Sync GitHub Gist Now"), systemImage: "arrow.triangle.2.circlepath")
                    }
                    .disabled(store.isGistSyncing)

                    Button(role: .destructive) {
                        confirmDisconnectGist = true
                    } label: {
                        Label(store.L("Ngắt kết nối GitHub Gist", "Disconnect GitHub Gist"), systemImage: "icloud.slash")
                    }
                    .disabled(store.isGistSyncing)
                } else {
                    SecureField(store.L("GitHub Token (chỉ cần quyền gist)", "GitHub Token (gist scope only)"), text: $gistTokenInput)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()

                    TextField(store.L("Gist ID (để trống để tự tìm hoặc tạo mới)", "Gist ID (leave blank to auto-find or create)"), text: $gistIDInput)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()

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
                                standardDraft = store.data.standardPreset
                                gamifyDraft = store.data.gamifyPreset
                            }
                        }
                    } label: {
                        Label(store.L("Kết nối & Đồng bộ ngay", "Connect & Sync Now"), systemImage: "arrow.triangle.2.circlepath.circle.fill")
                    }
                    .disabled(store.isGistSyncing || gistTokenInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                    if let tokenURL = URL(string: "https://github.com/settings/tokens/new?scopes=gist&description=Grade%20Calculator%20Sync") {
                        Link(destination: tokenURL) {
                            Label(store.L("Mở trang tạo GitHub Token (quyền gist)", "Open GitHub Token Page (gist scope)"), systemImage: "safari")
                        }
                    }
                }

                if let msg = gistFeedback ?? store.gistStatusMessage {
                    Label(msg, systemImage: gistIsError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                        .font(.caption)
                        .foregroundStyle(gistIsError ? Color.orange : Color.green)
                }
            } header: {
                Text(store.L("Đồng bộ tự động (GitHub Secret Gist)", "Auto-Sync (GitHub Secret Gist)"))
            } footer: {
                Text(store.L(
                    "Hoạt động với mọi chứng chỉ ký IPA. Chỉ cần tạo 1 token có duy nhất quyền gist rồi nhập cùng token đó trên Mac và iPhone; dữ liệu lưu trong Secret Gist tách biệt hoàn toàn khỏi mọi repo, token lưu an toàn trong Keychain.",
                    "Works with any IPA signing certificate. Create one token with only the 'gist' scope and enter it on Mac and iPhone; data is stored in a private Secret Gist and the token is saved securely in Keychain."
                ))
            }

            Section {
                Button {
                    presentJSONImportPicker()
                } label: {
                    Label(store.L("Nhập từ tệp store.json", "Import from store.json"), systemImage: "doc.badge.plus")
                }
                .disabled(isSyncBusy)

                Button {
                    presentJSONExportPicker()
                } label: {
                    Label(store.L("Xuất store.json ra Files / iCloud Drive", "Export store.json to Files / iCloud Drive"), systemImage: "square.and.arrow.up")
                }
                .disabled(isSyncBusy)
            } header: {
                Text(store.L("Nhập / Xuất tệp thủ công", "Manual Import / Export"))
            }

            Section {
                HStack(spacing: DesignTokens.spaceSM) {
                    Image(systemName: store.storageMode.isSynced ? "folder.fill" : "internaldrive")
                        .font(.title3)
                        .foregroundStyle(store.storageMode.isSynced ? Color.accentColor : Color.secondary)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(store.storageMode.isSynced
                             ? store.L("Thư mục đồng bộ: \(store.storageMode.displayName)", "Sync Folder: \(store.storageMode.displayName)")
                             : store.L("Lưu cục bộ trên iPhone", "Saved Locally on iPhone"))
                            .font(.subheadline.weight(.semibold))
                        if let syncedAt = store.lastSyncedAt {
                            Text(store.L(
                                "Cập nhật lúc \(syncedAt.formatted(Date.FormatStyle(date: .abbreviated, time: .shortened).locale(store.language.locale)))",
                                "Updated at \(syncedAt.formatted(Date.FormatStyle(date: .abbreviated, time: .shortened).locale(store.language.locale)))"
                            ))
                                .font(.caption2)
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .padding(.vertical, 2)

                Button {
                    presentFolderPicker()
                } label: {
                    Label(
                        store.storageMode.isSynced
                            ? store.L("Đổi thư mục iCloud Drive", "Change iCloud Drive Folder")
                            : store.L("Chọn thư mục trên iCloud Drive", "Choose iCloud Drive Folder"),
                        systemImage: "folder.badge.gearshape"
                    )
                }
                .disabled(isSyncBusy)

                if store.storageMode.isSynced {
                    Button {
                        isSyncBusy = true
                        Task {
                            let reloaded = await store.reloadFromDiskIfChangedAsync()
                            isSyncBusy = false
                            syncIsError = false
                            syncFeedback = reloaded
                                ? store.L("Đã nạp bản dữ liệu mới nhất.", "Loaded the latest data.")
                                : store.L("Dữ liệu trên iPhone đã là bản mới nhất.", "Data on iPhone is already up to date.")
                            standardDraft = store.data.standardPreset
                            gamifyDraft = store.data.gamifyPreset
                        }
                    } label: {
                        Label(store.L("Nạp lại từ thư mục ngay", "Reload from Folder Now"), systemImage: "arrow.clockwise")
                    }
                    .disabled(isSyncBusy)

                    Button(role: .destructive) {
                        confirmDisconnect = true
                    } label: {
                        Label(store.L("Ngắt thư mục đồng bộ", "Disconnect Sync Folder"), systemImage: "folder.badge.minus")
                    }
                    .disabled(isSyncBusy)
                }
            } header: {
                Text(store.L("Thư mục iCloud Drive (cần bản ký Xcode)", "iCloud Drive Folder (requires Xcode signing)"))
            }

            if let conflict = store.pendingSyncConflict {
                Section(store.L("Phát hiện hai bản dữ liệu khác nhau", "Data Conflict Detected")) {
                    Text(store.L(
                        "Trên iPhone: \(conflict.localSummary).\nTrong \"\(conflict.folderName)\": \(conflict.remoteSummary).",
                        "On iPhone: \(conflict.localSummary).\nIn \"\(conflict.folderName)\": \(conflict.remoteSummary)."
                    ))
                        .font(.subheadline)
                    Button(store.L("Gộp dữ liệu hai bên (khuyên dùng)", "Merge Both Copies (Recommended)")) {
                        applyConflict(.mergeBoth)
                    }
                    Button(store.L("Dùng dữ liệu từ \(conflict.folderName)", "Use Data from \(conflict.folderName)")) {
                        applyConflict(.useRemote)
                    }
                    Button(store.L("Ghi dữ liệu iPhone lên \(conflict.folderName)", "Upload iPhone Data to \(conflict.folderName)")) {
                        applyConflict(.overwriteRemoteWithLocal)
                    }
                    Button(store.L("Hủy", "Cancel"), role: .cancel) {
                        store.cancelPendingSyncConflict()
                    }
                }
            }

            if isSyncBusy {
                Section {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text(store.L("Đang xử lý tệp dữ liệu…", "Processing data file…"))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
            } else if let message = syncFeedback ?? store.syncStatusMessage {
                Section {
                    Label(message, systemImage: syncIsError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                        .font(.subheadline)
                        .foregroundStyle(syncIsError ? Color.orange : Color.green)
                }
            }

            if let diagnosticNote {
                Section(store.L("Chẩn đoán trình chọn tệp", "File Picker Diagnostics")) {
                    Text(diagnosticNote)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                }
            }
        }
    }

    private func presentFolderPicker() {
        pickerPresenter.present(
            contentTypes: [.folder],
            asCopy: false,
            onTrace: { note in
                diagnosticNote = note
            },
            onPick: { folderURL in
                isSyncBusy = true
                Task {
                    let err = await store.connectSyncedFolderAsync(folderURL)
                    isSyncBusy = false
                    syncIsError = err != nil
                    syncFeedback = err ?? store.syncStatusMessage
                    standardDraft = store.data.standardPreset
                    gamifyDraft = store.data.gamifyPreset
                    diagnosticNote = err == nil
                        ? store.L("Đã nhận thư mục và hoàn tất kết nối đồng bộ.", "Folder selected and sync connected.")
                        : store.L("Đã nhận thư mục nhưng lỗi khi kết nối: \(err ?? "")", "Folder selected, but connection failed: \(err ?? "")")
                }
            }
        )
    }

    private func presentJSONImportPicker() {
        pickerPresenter.present(
            contentTypes: [.json],
            asCopy: true,
            onTrace: { note in
                diagnosticNote = note
            },
            onPick: { fileURL in
                isSyncBusy = true
                Task {
                    let err = await store.importStoreFileAsync(from: fileURL)
                    isSyncBusy = false
                    syncIsError = err != nil
                    syncFeedback = err ?? store.syncStatusMessage
                    standardDraft = store.data.standardPreset
                    gamifyDraft = store.data.gamifyPreset
                    diagnosticNote = err == nil
                        ? store.L("Đã nhận bản sao tệp JSON và nhập dữ liệu thành công.", "Received JSON copy and imported data successfully.")
                        : store.L("Đã nhận tệp JSON nhưng lỗi khi nhập: \(err ?? "")", "Received JSON file, but import failed: \(err ?? "")")
                }
            }
        )
    }

    private func presentJSONExportPicker() {
        do {
            let exportURL = try store.exportStoreSnapshotURL()
            pickerPresenter.presentExport(
                fileURL: exportURL,
                onTrace: { note in
                    diagnosticNote = note
                },
                onComplete: {
                    syncIsError = false
                    syncFeedback = store.L("Đã xuất tệp store.json thành công.", "Exported store.json successfully.")
                    diagnosticNote = store.L("Đã xuất store.json (bản sao) thành công.", "Exported store.json copy successfully.")
                }
            )
        } catch {
            syncIsError = true
            syncFeedback = store.L("Không thể tạo tệp xuất: \(error.localizedDescription)", "Could not create export file: \(error.localizedDescription)")
        }
    }

    private func applyConflict(_ resolution: SyncConflictResolution) {
        isSyncBusy = true
        Task {
            let err = await store.resolvePendingSyncConflictAsync(resolution)
            isSyncBusy = false
            syncIsError = err != nil
            syncFeedback = err ?? store.syncStatusMessage
            standardDraft = store.data.standardPreset
            gamifyDraft = store.data.gamifyPreset
        }
    }

    private var standardPresetForm: some View {
        Form {
            Section(store.L("Ngưỡng điểm", "Thresholds")) {
                HStack {
                    Text(store.L("Điểm qua môn", "Passing score"))
                    Spacer()
                    NumericDraftField(
                        placeholder: "5",
                        value: standardDraft.passingScore,
                        minValue: 0.1,
                        maxValue: 10,
                        accessibilityLabel: store.L("Điểm qua môn", "Passing score")
                    ) { value in
                        if let value {
                            standardDraft.passingScore = value
                            presetSavedText = nil
                        }
                    }
                    .frame(width: 84)
                }

                HStack {
                    Text(store.L("Điểm đạt A", "Grade A target"))
                    Spacer()
                    NumericDraftField(
                        placeholder: "8.5",
                        value: standardDraft.gradeATargetScore,
                        minValue: 0.1,
                        maxValue: 10,
                        accessibilityLabel: store.L("Điểm đạt A", "Grade A target")
                    ) { value in
                        if let value {
                            standardDraft.gradeATargetScore = value
                            presetSavedText = nil
                        }
                    }
                    .frame(width: 84)
                }
            }

            Section {
                ForEach($standardDraft.components) { $item in
                    HStack(spacing: DesignTokens.spaceS) {
                        Image(systemName: "line.3.horizontal")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.tertiary)

                        TextField(store.L("Tên đầu điểm", "Component name"), text: $item.name)
                            .onChange(of: item.name) { _, _ in presetSavedText = nil }
                        NumericDraftField(
                            placeholder: "0",
                            value: item.weightPercent,
                            minValue: 0,
                            maxValue: 100,
                            accessibilityLabel: store.L("Tỷ lệ \(item.name)", "Weight for \(item.name)")
                        ) { newWeight in
                            item.weightPercent = newWeight ?? 0
                            presetSavedText = nil
                        }
                        .frame(width: 68)
                        Text("%").foregroundStyle(.secondary)

                        Button(role: .destructive) {
                            guard standardDraft.components.count > 1 else { return }
                            standardDraft.components.removeAll { $0.id == item.id }
                            presetSavedText = nil
                        } label: {
                            Image(systemName: "trash")
                                .foregroundStyle(standardDraft.components.count > 1 ? Color.red : Color.gray.opacity(0.35))
                        }
                        .buttonStyle(.borderless)
                        .disabled(standardDraft.components.count <= 1)
                        .accessibilityLabel(store.L("Xóa \(item.name)", "Delete \(item.name)"))
                    }
                }
                .onDelete { offsets in
                    guard standardDraft.components.count > offsets.count else { return }
                    standardDraft.components.remove(atOffsets: offsets)
                    presetSavedText = nil
                }
                .onMove { source, destination in
                    standardDraft.components.move(fromOffsets: source, toOffset: destination)
                    presetSavedText = nil
                }

                Button {
                    standardDraft.components.append(PresetComponentTemplate(name: store.L("Đầu điểm mới", "New Component"), weightPercent: 0))
                    presetSavedText = nil
                } label: {
                    Label(store.L("Thêm đầu điểm", "Add Component"), systemImage: "plus")
                }
            } header: {
                HStack {
                    Text(store.L("Đầu điểm mặc định", "Default Components"))
                    Spacer()
                    Text(store.L("Tổng: \(GradeFormatter.formatScore(standardDraft.totalWeight))%", "Total: \(GradeFormatter.formatScore(standardDraft.totalWeight))%"))
                        .monospacedDigit()
                        .foregroundStyle(abs(standardDraft.totalWeight - 100.0) < 0.001 ? Color.green : Color.orange)
                }
            }

            if let presetError {
                Section {
                    Text(presetError).foregroundStyle(.red).font(.subheadline)
                }
            } else if let presetSavedText {
                Section {
                    Text(presetSavedText).foregroundStyle(.green).font(.subheadline)
                }
            }

            Section {
                HStack(spacing: DesignTokens.spaceSM) {
                    Button(store.L("Hủy", "Cancel")) {
                        standardDraft = store.data.standardPreset
                        presetError = nil
                        presetSavedText = nil
                    }
                    .buttonStyle(.bordered)
                    .disabled(standardDraft == store.data.standardPreset)

                    Spacer()

                    Button(store.L("Lưu Preset", "Save Preset")) {
                        if let error = store.updateStandardPreset(standardDraft) {
                            presetError = error
                            presetSavedText = nil
                        } else {
                            presetError = nil
                            presetSavedText = store.L("Đã lưu Preset Mặc định.", "Default Preset saved.")
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(standardDraft == store.data.standardPreset)
                }

                Button(store.L("Khôi phục gốc (10 / 30 / 60)", "Restore Defaults (10 / 30 / 60)")) {
                    standardDraft = .defaultPreset
                    presetError = nil
                    presetSavedText = nil
                }
            }
        }
    }

    private var gamifyPresetForm: some View {
        Form {
            Section(store.L("Ngưỡng qua môn", "Passing Threshold")) {
                HStack {
                    Text(store.L("Ngưỡng XP qua môn", "Passing XP threshold"))
                    Spacer()
                    NumericDraftField(
                        placeholder: "50",
                        value: gamifyDraft.passingXP,
                        minValue: 0.1,
                        maxValue: Course.maxXPValue,
                        accessibilityLabel: store.L("Ngưỡng XP qua môn", "Passing XP threshold")
                    ) { newXP in
                        if let newXP {
                            gamifyDraft.passingXP = newXP
                            presetSavedText = nil
                        }
                    }
                    .frame(width: 90)
                }
            }

            Section(store.L("Các bậc hạng Gamify", "Gamify Rank Tiers")) {
                ForEach($gamifyDraft.tiers) { $tier in
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 10) {
                            TextField(store.L("Tên hạng", "Rank name"), text: $tier.title)
                                .font(.subheadline.weight(.medium))
                                .onChange(of: tier.title) { _, _ in presetSavedText = nil }

                            ColorPicker(
                                "",
                                selection: Binding(
                                    get: { Color(hex: tier.colorHex) },
                                    set: {
                                        tier.colorHex = $0.toHexString()
                                        presetSavedText = nil
                                    }
                                ),
                                supportsOpacity: false
                            )
                            .labelsHidden()
                        }

                        HStack(spacing: DesignTokens.spaceS) {
                            compactTierInput(store.L("XP từ", "XP from"), value: tier.minXP, max: Course.maxXPValue) {
                                tier.minXP = $0 ?? 0
                                presetSavedText = nil
                            }
                            compactTierInput(store.L("XP đến", "XP to"), placeholder: "∞", value: tier.maxXP, max: Course.maxXPValue) {
                                tier.maxXP = $0
                                presetSavedText = nil
                            }
                            compactTierInput(store.L("Điểm từ", "Grade from"), value: tier.minGrade, max: 10) {
                                tier.minGrade = $0 ?? 0
                                presetSavedText = nil
                            }
                            compactTierInput(store.L("Điểm đến", "Grade to"), value: tier.maxGrade, max: 10) {
                                tier.maxGrade = $0 ?? 10
                                presetSavedText = nil
                            }
                        }
                    }
                    .padding(.vertical, DesignTokens.spaceXS)
                }
                .onDelete { offsets in
                    guard gamifyDraft.tiers.count > offsets.count else { return }
                    gamifyDraft.tiers.remove(atOffsets: offsets)
                    presetSavedText = nil
                }

                Button {
                    gamifyDraft.appendNewTier()
                    presetError = nil
                    presetSavedText = nil
                } label: {
                    Label(store.L("Thêm hạng", "Add Tier"), systemImage: "plus")
                }
            }

            if let presetError {
                Section {
                    Text(presetError).foregroundStyle(.red).font(.subheadline)
                }
            } else if let presetSavedText {
                Section {
                    Text(presetSavedText).foregroundStyle(.green).font(.subheadline)
                }
            }

            Section {
                HStack(spacing: DesignTokens.spaceSM) {
                    Button(store.L("Hủy", "Cancel")) {
                        gamifyDraft = store.data.gamifyPreset
                        presetError = nil
                        presetSavedText = nil
                    }
                    .buttonStyle(.bordered)
                    .disabled(gamifyDraft == store.data.gamifyPreset)

                    Spacer()

                    Button(store.L("Lưu Preset", "Save Preset")) {
                        if let error = store.updateGamifyPreset(gamifyDraft) {
                            presetError = error
                            presetSavedText = nil
                        } else {
                            presetError = nil
                            presetSavedText = store.L("Đã lưu Preset Gamify.", "Gamify Preset saved.")
                            gamifyDraft = store.data.gamifyPreset
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(gamifyDraft == store.data.gamifyPreset)
                }

                Button(store.L("Khôi phục bảng gốc", "Restore Defaults")) {
                    gamifyDraft = .defaultPreset
                    presetError = nil
                    presetSavedText = nil
                }
            }
        }
    }

    private func compactTierInput(
        _ label: String,
        placeholder: String = "0",
        value: Double?,
        max: Double,
        onCommit: @escaping (Double?) -> Void
    ) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label)
                .font(.caption2)
                .foregroundStyle(.secondary)
            NumericDraftField(
                placeholder: placeholder,
                value: value,
                minValue: 0,
                maxValue: max,
                accessibilityLabel: label,
                onCommit: onCommit
            )
        }
    }
}
