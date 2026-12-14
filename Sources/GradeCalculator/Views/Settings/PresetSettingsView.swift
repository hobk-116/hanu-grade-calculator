import SwiftUI
import AppKit
import GradeCalculatorCore

struct PresetSettingsSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Bindable var store: GradeStore
    @Bindable var updateChecker: AppUpdateChecker
    @Bindable var updateCoordinator: MacUpdateCoordinator

    var body: some View {
        PresetSettingsView(store: store, updateChecker: updateChecker, updateCoordinator: updateCoordinator, allowsClose: true)
    }
}

struct PresetSettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @Bindable var store: GradeStore
    @Bindable var updateChecker: AppUpdateChecker
    @Bindable var updateCoordinator: MacUpdateCoordinator
    var allowsClose = false
    @State private var standardDraft: StandardPreset
    @State private var gamifyDraft: GamifyPreset
    @State private var selectedTab = 0
    @State private var confirmDiscard = false

    init(store: GradeStore, updateChecker: AppUpdateChecker, updateCoordinator: MacUpdateCoordinator, allowsClose: Bool = false) {
        self.store = store
        self.updateChecker = updateChecker
        self.updateCoordinator = updateCoordinator
        self.allowsClose = allowsClose
        _standardDraft = State(initialValue: store.data.standardPreset)
        _gamifyDraft = State(initialValue: store.data.gamifyPreset)
    }

    var body: some View {
        VStack(spacing: 16) {
            HStack {
                Text("Cài đặt").font(.headline)
                Spacer()
                if allowsClose {
                    Button("Đóng") {
                        if standardDraft != store.data.standardPreset || gamifyDraft != store.data.gamifyPreset {
                            confirmDiscard = true
                        } else {
                            dismiss()
                        }
                    }.keyboardShortcut(.cancelAction)
                }
            }
            Picker("Cài đặt", selection: $selectedTab) {
                Text("Mặc định (và Custom)").tag(0)
                Text("Gamify (XP & Hạng)").tag(1)
                Text("Đồng bộ").tag(2)
                Text("Cập nhật").tag(3)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            switch selectedTab {
            case 0:
                StandardPresetTab(store: store, draftPreset: $standardDraft)
            case 1:
                GamifyPresetTab(store: store, draftPreset: $gamifyDraft)
            case 2:
                SyncSettingsTab(store: store)
            default:
                UpdateSettingsTab(store: store, updateChecker: updateChecker, updateCoordinator: updateCoordinator)
            }
        }
        .padding(20)
        .frame(width: 780, height: 580)
        .interactiveDismissDisabled(standardDraft != store.data.standardPreset || gamifyDraft != store.data.gamifyPreset)
        .confirmationDialog("Bỏ các thay đổi chưa lưu?", isPresented: $confirmDiscard) {
            Button("Bỏ thay đổi", role: .destructive) { dismiss() }
            Button("Tiếp tục chỉnh sửa", role: .cancel) {}
        }
    }
}

private struct StandardPresetTab: View {
    @Bindable var store: GradeStore
    @Binding var draftPreset: StandardPreset
    @State private var errorMessage: String?
    @State private var savedFeedback = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Chọn đầu điểm cho chế độ Mặc định và lớp Custom mới.")
                .font(.callout)
                .foregroundStyle(.secondary)

            HStack(spacing: 12) {
                Text("Điểm qua môn")
                    .font(.body.weight(.medium))
                NumericDraftField(
                    placeholder: "5",
                    value: draftPreset.passingScore,
                    minValue: 0.1,
                    maxValue: 10,
                    accessibilityLabel: "Điểm qua môn"
                ) { newValue in
                    if let newValue {
                        draftPreset.passingScore = newValue
                        savedFeedback = false
                    }
                }
                .frame(width: 72)

                Text("Điểm đạt A")
                    .font(.body.weight(.medium))
                    .padding(.leading, 8)
                NumericDraftField(
                    placeholder: "8.5",
                    value: draftPreset.gradeATargetScore,
                    minValue: 0.1,
                    maxValue: 10,
                    accessibilityLabel: "Điểm đạt A"
                ) { newValue in
                    if let newValue {
                        draftPreset.gradeATargetScore = newValue
                        savedFeedback = false
                    }
                }
                .frame(width: 72)

                Spacer()
                Text("Tổng: \(GradeFormatter.formatScore(draftPreset.totalWeight))%")
                    .font(.callout.weight(.medium))
                    .monospacedDigit()
                    .foregroundStyle(abs(draftPreset.totalWeight - 100.0) < 0.001 ? Color.green : Color.orange)
            }

            Divider()

            ScrollView {
                VStack(spacing: 8) {
                    ForEach($draftPreset.components) { $item in
                        let idx = draftPreset.components.firstIndex(where: { $0.id == item.id })
                        let count = draftPreset.components.count
                        HStack(spacing: 8) {
                            HStack(spacing: 2) {
                                Button {
                                    if let idx, idx > 0 {
                                        draftPreset.components.swapAt(idx, idx - 1)
                                        savedFeedback = false
                                    }
                                } label: {
                                    Image(systemName: "chevron.up")
                                        .font(.caption.weight(.semibold))
                                        .frame(width: 20, height: 22)
                                }
                                .buttonStyle(.plain)
                                .foregroundStyle((idx ?? 0) > 0 ? Color.secondary : Color.gray.opacity(0.35))
                                .disabled((idx ?? 0) <= 0)
                                .help("Đưa lên trên")

                                Button {
                                    if let idx, idx < count - 1 {
                                        draftPreset.components.swapAt(idx, idx + 1)
                                        savedFeedback = false
                                    }
                                } label: {
                                    Image(systemName: "chevron.down")
                                        .font(.caption.weight(.semibold))
                                        .frame(width: 20, height: 22)
                                }
                                .buttonStyle(.plain)
                                .foregroundStyle((idx ?? count) < count - 1 ? Color.secondary : Color.gray.opacity(0.35))
                                .disabled((idx ?? count) >= count - 1)
                                .help("Đưa xuống dưới")
                            }

                            TextField("Tên đầu điểm", text: $item.name)
                                .textFieldStyle(.roundedBorder)
                                .onChange(of: item.name) { _, _ in savedFeedback = false }

                            NumericDraftField(
                                placeholder: "0",
                                value: item.weightPercent,
                                minValue: 0,
                                maxValue: 100
                            ) { newWeight in
                                item.weightPercent = newWeight ?? 0
                                savedFeedback = false
                            }
                            .frame(width: 100)

                            Text("%")
                                .foregroundStyle(.secondary)

                            Button(role: .destructive) {
                                draftPreset.components.removeAll { $0.id == item.id }
                                savedFeedback = false
                            } label: {
                                Image(systemName: "trash")
                                    .foregroundStyle(draftPreset.components.count > 1 ? Color.secondary : Color.gray.opacity(0.35))
                            }
                            .buttonStyle(.plain)
                            .disabled(draftPreset.components.count <= 1)
                        }
                    }
                }
            }

            if let errorMessage {
                Text(errorMessage)
                    .font(.callout)
                    .foregroundStyle(.red)
            } else if savedFeedback {
                Text("Đã lưu Preset Mặc định.")
                    .font(.callout)
                    .foregroundStyle(.green)
            }

            HStack {
                Button {
                    draftPreset.components.append(PresetComponentTemplate(name: "Đầu điểm mới", weightPercent: 0))
                    savedFeedback = false
                } label: {
                    Label("Thêm đầu điểm", systemImage: "plus")
                }

                Button("Khôi phục gốc (10 / 30 / 60)") {
                    draftPreset = .defaultPreset
                    errorMessage = nil
                    savedFeedback = false
                }

                Spacer()

                Button("Hủy") {
                    draftPreset = store.data.standardPreset
                    errorMessage = nil
                    savedFeedback = false
                }
                .disabled(draftPreset == store.data.standardPreset)

                Button("Lưu Preset") {
                    if let error = store.updateStandardPreset(draftPreset) {
                        errorMessage = error
                        savedFeedback = false
                    } else {
                        errorMessage = nil
                        savedFeedback = true
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(draftPreset == store.data.standardPreset)
            }
        }
        .padding(8)
    }
}

private struct GamifyPresetTab: View {
    @Bindable var store: GradeStore
    @Binding var draftPreset: GamifyPreset
    @State private var errorMessage: String?
    @State private var savedFeedback = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                Text("Ngưỡng XP qua môn (tự ẩn gợi ý khi đạt)")
                    .font(.body.weight(.medium))
                NumericDraftField(
                    placeholder: "50",
                    value: draftPreset.passingXP,
                    minValue: 0.1,
                    maxValue: Course.maxXPValue,
                    alignment: .trailing,
                    accessibilityLabel: "Ngưỡng XP qua môn"
                ) { newXP in
                    if let newXP {
                        draftPreset.passingXP = newXP
                        savedFeedback = false
                    }
                }
                .frame(width: 90)
                Spacer()
            }

            Divider()

            ScrollView {
                VStack(spacing: 8) {
            HStack(spacing: 8) {
                Text("Hạng")
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text("XP tối thiểu")
                    .frame(width: 86, alignment: .trailing)
                Text("XP tối đa")
                    .frame(width: 86, alignment: .trailing)
                Text("Điểm tối thiểu")
                    .frame(width: 86, alignment: .trailing)
                Text("Điểm tối đa")
                    .frame(width: 86, alignment: .trailing)
                Text("Màu")
                    .frame(width: 40, alignment: .center)
                Color.clear.frame(width: 24, height: 1)
            }
            .font(.caption.weight(.medium))
            .foregroundStyle(.secondary)

                    ForEach($draftPreset.tiers) { $tier in
                        HStack(spacing: 8) {
                            TextField("Tên hạng", text: $tier.title)
                                .textFieldStyle(.roundedBorder)
                                .frame(maxWidth: .infinity)
                                .onChange(of: tier.title) { _, _ in savedFeedback = false }

                            NumericDraftField(
                                placeholder: "0",
                                value: tier.minXP,
                                minValue: 0,
                                maxValue: Course.maxXPValue,
                                accessibilityLabel: "XP tối thiểu của \(tier.title)"
                            ) { val in
                                tier.minXP = val ?? 0
                                savedFeedback = false
                            }
                            .frame(width: 86)

                            NumericDraftField(
                                placeholder: "∞",
                                value: tier.maxXP,
                                minValue: 0,
                                maxValue: Course.maxXPValue,
                                accessibilityLabel: "XP tối đa của \(tier.title)"
                            ) { val in
                                tier.maxXP = val
                                savedFeedback = false
                            }
                            .frame(width: 86)

                            NumericDraftField(placeholder: "0", value: tier.minGrade, minValue: 0, maxValue: 10, accessibilityLabel: "Điểm tối thiểu của \(tier.title)") { val in
                                tier.minGrade = val ?? 0
                                savedFeedback = false
                            }
                            .frame(width: 86)

                            NumericDraftField(placeholder: "10", value: tier.maxGrade, minValue: 0, maxValue: 10, accessibilityLabel: "Điểm tối đa của \(tier.title)") { val in
                                tier.maxGrade = val ?? 10
                                savedFeedback = false
                            }
                            .frame(width: 86)

                            ColorPicker(
                                "",
                                selection: Binding(
                                    get: { Color(hex: tier.colorHex) },
                                    set: { newColor in
                                        tier.colorHex = newColor.toHexString()
                                        savedFeedback = false
                                    }
                                ),
                                supportsOpacity: false
                            )
                            .labelsHidden()
                            .accessibilityLabel("Màu của \(tier.title)")
                            .frame(width: 40)

                            Button(role: .destructive) {
                                draftPreset.tiers.removeAll { $0.id == tier.id }
                                savedFeedback = false
                            } label: {
                                Image(systemName: "trash")
                                    .foregroundStyle(draftPreset.tiers.count > 1 ? Color.secondary : Color.gray.opacity(0.35))
                            }
                            .buttonStyle(.plain)
                            .disabled(draftPreset.tiers.count <= 1)
                            .frame(width: 24)
                        }
                    }
                }
            }

            if let errorMessage {
                Text(errorMessage)
                    .font(.callout)
                    .foregroundStyle(.red)
            } else if savedFeedback {
                Text("Đã lưu Preset Gamify.")
                    .font(.callout)
                    .foregroundStyle(.green)
            }

            HStack {
                Button {
                    addNewTierSafely()
                } label: {
                    Label("Thêm hạng", systemImage: "plus")
                }

                Button("Khôi phục bảng gốc") {
                    draftPreset = .defaultPreset
                    errorMessage = nil
                    savedFeedback = false
                }

                Spacer()

                Button("Hủy") {
                    draftPreset = store.data.gamifyPreset
                    errorMessage = nil
                    savedFeedback = false
                }
                .disabled(draftPreset == store.data.gamifyPreset)

                Button("Lưu Preset") {
                    if let error = store.updateGamifyPreset(draftPreset) {
                        errorMessage = error
                        savedFeedback = false
                    } else {
                        errorMessage = nil
                        savedFeedback = true
                        draftPreset = store.data.gamifyPreset
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(draftPreset == store.data.gamifyPreset)
            }
        }
        .padding(8)
    }

    private func addNewTierSafely() {
        var sorted = draftPreset.tiers.sorted { $0.minXP < $1.minXP }
        if var last = sorted.popLast() {
            let cappedMaxXP = last.maxXP ?? min(Course.maxXPValue - 1, last.minXP + 19)
            last.maxXP = cappedMaxXP
            sorted.append(last)

            let nextMin = min(Course.maxXPValue, cappedMaxXP + 1)
            let startGrade = min(10.0, last.maxGrade)
            sorted.append(
                GamifyTierConfig(
                    title: "Bậc mới",
                    minXP: nextMin,
                    maxXP: nil,
                    minGrade: startGrade,
                    maxGrade: 10.0,
                    colorHex: "#6366F1"
                )
            )
            draftPreset.tiers = sorted
        } else {
            draftPreset.tiers = [
                GamifyTierConfig(
                    title: "Bậc mới",
                    minXP: 1,
                    maxXP: nil,
                    minGrade: 0.1,
                    maxGrade: 10.0,
                    colorHex: "#6366F1"
                )
            ]
        }
        errorMessage = nil
        savedFeedback = false
    }
}

private struct OptionalIntField: View {
    let placeholder: String
    let value: Int?
    let onCommit: (Int?) -> Void

    @State private var draft: String = ""
    @FocusState private var isFocused: Bool

    var body: some View {
        TextField(placeholder, text: $draft)
            .textFieldStyle(.roundedBorder)
            .multilineTextAlignment(.trailing)
            .monospacedDigit()
            .focused($isFocused)
            .onAppear {
                draft = value.map(String.init) ?? ""
            }
            .onChange(of: value) { _, newValue in
                if !isFocused {
                    draft = newValue.map(String.init) ?? ""
                }
            }
            .onChange(of: draft) { _, newText in
                let trimmed = newText.trimmingCharacters(in: .whitespacesAndNewlines)
                if trimmed.isEmpty {
                    onCommit(nil)
                } else if let parsed = Int(trimmed) {
                    onCommit(max(0, parsed))
                }
            }
            .onChange(of: isFocused) { _, focused in
                if !focused {
                    let trimmed = draft.trimmingCharacters(in: .whitespacesAndNewlines)
                    if trimmed.isEmpty {
                        onCommit(nil)
                        draft = ""
                    } else if let parsed = Int(trimmed) {
                        let safe = max(0, parsed)
                        onCommit(safe)
                        draft = "\(safe)"
                    } else {
                        draft = value.map(String.init) ?? ""
                    }
                }
            }
    }
}

private struct SyncSettingsTab: View {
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

                Text("Thư mục lưu trữ iCloud Drive (mặc định iCloud Drive/Grade Calculator)")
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
                            store.storageMode.isSynced ? "Đổi thư mục đồng bộ…" : "Chọn thư mục đồng bộ…",
                            systemImage: "folder.badge.gearshape"
                        )
                    }
                    .buttonStyle(.borderedProminent)

                    if let defaultFolder = defaultICloudFolderURL,
                       store.storageMode.folderURL?.standardizedFileURL != defaultFolder.standardizedFileURL {
                        Button("Dùng mặc định (Grade Calculator)") {
                            try? FileManager.default.createDirectory(at: defaultFolder, withIntermediateDirectories: true)
                            let err = store.connectSyncedFolder(defaultFolder)
                            isError = err != nil
                            feedbackMessage = err ?? (store.pendingSyncConflict == nil ? store.syncStatusMessage : nil)
                        }
                        .buttonStyle(.bordered)
                    }

                    Button {
                        let reloaded = store.reloadFromDiskIfChanged()
                        isError = false
                        feedbackMessage = reloaded
                            ? "Đã nạp bản mới nhất từ thư mục lưu trữ."
                            : "Dữ liệu hiện tại đã là bản mới nhất."
                    } label: {
                        Label("Nạp lại ngay", systemImage: "arrow.clockwise")
                    }
                    .buttonStyle(.bordered)

                    if store.storageMode.isSynced {
                        Button("Mở trong Finder") {
                            NSWorkspace.shared.activateFileViewerSelecting([store.activeStorageURL])
                        }
                        .buttonStyle(.bordered)

                        Spacer()

                        Button("Dùng tệp cục bộ trên Mac", role: .destructive) {
                            confirmDisconnect = true
                        }
                        .buttonStyle(.bordered)
                    }
                }

                if let message = feedbackMessage ?? store.syncStatusMessage {
                    HStack(spacing: 8) {
                        Image(systemName: isError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                            .foregroundStyle(isError ? Color.orange : Color.green)
                        Text(message)
                            .font(.callout)
                            .foregroundStyle(isError ? Color.orange : Color.secondary)
                    }
                }

                Divider()

                VStack(alignment: .leading, spacing: 6) {
                    Text("Lưu ý về dữ liệu cục bộ trên Mac")
                        .font(.callout.weight(.semibold))
                    Text("Tệp gốc tại ~/Library/Application Support/GradeCalculator/store.json luôn được giữ lại khi bạn chuyển sang thư mục đồng bộ. Bạn có thể quay về bản cục bộ bất cứ lúc nào mà không mất 2 kỳ học ban đầu.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(8)
        }
        .onAppear {
            if gistIDInput.isEmpty && !store.gistID.isEmpty {
                gistIDInput = store.gistID
            }
        }
        .confirmationDialog(
            "Ngắt đồng bộ GitHub Gist?",
            isPresented: $confirmDisconnectGist,
            titleVisibility: .visible
        ) {
            Button("Ngắt kết nối và xóa token khỏi Keychain", role: .destructive) {
                store.disconnectGistSync()
                gistTokenInput = ""
                gistIDInput = ""
                gistIsError = false
                gistFeedback = store.gistStatusMessage
            }
            Button("Hủy", role: .cancel) {}
        } message: {
            Text("Dữ liệu hiện có trên Mac và Secret Gist trên GitHub đều được giữ nguyên.")
        }
        .confirmationDialog(
            "Quay về lưu cục bộ trên Mac?",
            isPresented: $confirmDisconnect,
            titleVisibility: .visible
        ) {
            Button("Mang bản mới nhất về lưu cục bộ trên Mac") {
                let err = store.disconnectSyncedFolder(copySyncedDataToLocal: true)
                isError = err != nil
                feedbackMessage = err ?? store.syncStatusMessage
            }
            Button("Đọc lại tệp cục bộ sẵn có trên Mac") {
                let err = store.disconnectSyncedFolder(copySyncedDataToLocal: false)
                isError = err != nil
                feedbackMessage = err ?? store.syncStatusMessage
            }
            Button("Hủy", role: .cancel) {}
        } message: {
            Text("Thư mục trên iCloud Drive vẫn được giữ nguyên; máy Mac sẽ ngừng theo dõi thư mục đó.")
        }
    }

    private var gistSyncSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: store.isGistSyncConfigured ? "icloud.fill" : "bolt.horizontal.icloud")
                    .foregroundStyle(store.isGistSyncConfigured ? Color.accentColor : Color.secondary)
                Text("Đồng bộ tự động qua GitHub Secret Gist (Mac ↔ iPhone)")
                    .font(.headline)
                Spacer()
                if store.isGistSyncing {
                    ProgressView()
                        .controlSize(.small)
                }
            }

            Text("Tạo 1 GitHub Token chỉ bật quyền gist rồi nhập cùng token đó trên Mac và iPhone. Dữ liệu lưu trong Secret Gist riêng (không liên quan đến repo mã nguồn), token lưu trong Keychain.")
                .font(.caption)
                .foregroundStyle(.secondary)

            if store.isGistSyncConfigured {
                HStack(spacing: 10) {
                    Text("Gist ID: \(store.gistID)")
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)

                    Button("Sao chép ID") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(store.gistID, forType: .string)
                        gistIsError = false
                        gistFeedback = "Đã sao chép Gist ID."
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                    Spacer()

                    if let syncedAt = store.gistLastSyncedAt {
                        Text("Đồng bộ lúc \(syncedAt.formatted(date: .abbreviated, time: .shortened))")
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
                        Label("Đồng bộ Gist ngay", systemImage: "arrow.triangle.2.circlepath")
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(store.isGistSyncing)

                    Spacer()

                    Button("Ngắt kết nối Gist", role: .destructive) {
                        confirmDisconnectGist = true
                    }
                    .buttonStyle(.bordered)
                    .disabled(store.isGistSyncing)
                }
            } else {
                HStack(spacing: 10) {
                    SecureField("GitHub Token (chỉ cần quyền gist)", text: $gistTokenInput)
                        .textFieldStyle(.roundedBorder)

                    TextField("Gist ID (để trống để tự tìm/tạo)", text: $gistIDInput)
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
                        Label("Kết nối & Đồng bộ Gist", systemImage: "arrow.triangle.2.circlepath.circle.fill")
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(store.isGistSyncing || gistTokenInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                    if let tokenURL = URL(string: "https://github.com/settings/tokens/new?scopes=gist&description=Grade%20Calculator%20Sync") {
                        Link("Mở trang tạo Token (quyền gist)", destination: tokenURL)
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
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(Color(nsColor: .separatorColor).opacity(0.6), lineWidth: 1)
        )
    }

    private var statusBox: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: store.storageMode.isSynced ? "icloud.fill" : "internaldrive")
                    .foregroundStyle(store.storageMode.isSynced ? Color.accentColor : Color.secondary)
                Text(store.storageMode.isSynced ? "Đang đồng bộ qua thư mục dùng chung" : "Đang lưu cục bộ trên Mac")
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
                Text("Đồng bộ gần nhất: \(lastSyncedAt.formatted(date: .abbreviated, time: .shortened))")
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.primary.opacity(0.04))
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(Color(nsColor: .separatorColor).opacity(0.6), lineWidth: 1)
        )
    }

    private func conflictBox(_ conflict: PendingSyncConflict) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                Text("Phát hiện hai bản dữ liệu khác nhau")
                    .font(.callout.weight(.semibold))
            }

            Text("Bản trên Mac hiện có \(conflict.localSummary). Thư mục \"\(conflict.folderName)\" đã có \(conflict.remoteSummary). Chọn phương án xử lý (ứng dụng luôn tạo tệp sao lưu trước khi ghi):")
                .font(.caption)
                .foregroundStyle(.secondary)

            HStack(spacing: 8) {
                Button("Gộp hai bên (khuyên dùng)") {
                    applyResolution(.mergeBoth)
                }
                .buttonStyle(.borderedProminent)

                Button("Dùng bản trong thư mục") {
                    applyResolution(.useRemote)
                }
                .buttonStyle(.bordered)

                Button("Ghi bản Mac lên thư mục") {
                    applyResolution(.overwriteRemoteWithLocal)
                }
                .buttonStyle(.bordered)

                Button("Hủy") {
                    store.cancelPendingSyncConflict()
                    feedbackMessage = nil
                }
                .buttonStyle(.plain)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.orange.opacity(0.08))
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(Color.orange.opacity(0.35), lineWidth: 1)
        )
    }

    private func applyResolution(_ resolution: SyncConflictResolution) {
        let err = store.resolvePendingSyncConflict(resolution)
        isError = err != nil
        feedbackMessage = err ?? store.syncStatusMessage
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.title = "Chọn thư mục đồng bộ (mặc định: iCloud Drive/Grade Calculator)"
        panel.prompt = "Chọn thư mục này"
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
            let err = store.connectSyncedFolder(folderURL)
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
