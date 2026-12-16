import SwiftUI
import GradeCalculatorCore

private enum MacSettingsDestination: Equatable {
    case overview
    case standardPreset
    case gamifyPreset
}

struct PresetSettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @Bindable var store: GradeStore
    @Bindable var updateChecker: AppUpdateChecker
    @Bindable var updateCoordinator: MacUpdateCoordinator
    var allowsClose: Bool = false
    @State private var standardDraft: StandardPreset
    @State private var gamifyDraft: GamifyPreset
    @State private var destination: MacSettingsDestination = .overview
    @State private var confirmDiscard = false
    @State private var discardReturnsToOverview = false

    init(
        store: GradeStore,
        updateChecker: AppUpdateChecker,
        updateCoordinator: MacUpdateCoordinator,
        allowsClose: Bool = false
    ) {
        self.store = store
        self.updateChecker = updateChecker
        self.updateCoordinator = updateCoordinator
        self.allowsClose = allowsClose
        _standardDraft = State(initialValue: store.data.standardPreset)
        _gamifyDraft = State(initialValue: store.data.gamifyPreset)
    }

    private var hasUnsavedPresetChanges: Bool {
        standardDraft != store.data.standardPreset || gamifyDraft != store.data.gamifyPreset
    }

    private var windowTitle: String {
        switch destination {
        case .overview:
            return store.L("Cài đặt Tính điểm", "Grade Calculator Settings")
        case .standardPreset:
            return store.L("Preset Mặc định (và Custom)", "Default (and Custom) Preset")
        case .gamifyPreset:
            return store.L("Preset Gamify (XP & Hạng)", "Gamify Preset (XP & Rank)")
        }
    }

    private var standardSummary: String {
        let pass = GradeFormatter.formatScore(store.data.standardPreset.passingScore)
        let targetA = GradeFormatter.formatScore(store.data.standardPreset.gradeATargetScore)
        return store.L("Qua môn \(pass) · Đạt A \(targetA)", "Pass \(pass) · Grade A \(targetA)")
    }

    private var gamifySummary: String {
        let tiers = store.data.gamifyPreset.tiers.count
        let passXP = GradeFormatter.formatScore(store.data.gamifyPreset.passingXP)
        return store.L("\(tiers) hạng · Qua môn \(passXP) XP", "\(tiers) ranks · Pass \(passXP) XP")
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: DesignTokens.spaceS) {
                if destination != .overview {
                    Button {
                        if hasUnsavedPresetChanges {
                            discardReturnsToOverview = true
                            confirmDiscard = true
                        } else {
                            destination = .overview
                        }
                    } label: {
                        Label(store.L("Cài đặt", "Settings"), systemImage: "chevron.left")
                    }
                    .buttonStyle(.bordered)
                }

                Text(windowTitle)
                    .font(.headline)

                Spacer()

                if allowsClose {
                    Button(store.L("Đóng", "Close")) {
                        if hasUnsavedPresetChanges {
                            discardReturnsToOverview = false
                            confirmDiscard = true
                        } else {
                            dismiss()
                        }
                    }
                    .keyboardShortcut(.cancelAction)
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)

            Divider()

            switch destination {
            case .overview:
                Form {
                    Section(store.L("Chung", "General")) {
                        Picker(selection: $store.language) {
                            ForEach(AppLanguage.allCases) { lang in
                                Text(lang.flaggedTitle).tag(lang)
                            }
                        } label: {
                            Label(store.L("Ngôn ngữ", "Language"), systemImage: "globe")
                        }
                        .pickerStyle(.menu)
                    }

                    Section(store.L("Thang điểm", "Grading")) {
                        settingsNavigationRow(
                            title: store.L("Preset Mặc định (và Custom)", "Default (and Custom) Preset"),
                            subtitle: standardSummary,
                            systemImage: "slider.horizontal.3"
                        ) {
                            standardDraft = store.data.standardPreset
                            destination = .standardPreset
                        }

                        settingsNavigationRow(
                            title: store.L("Preset Gamify (XP & Hạng)", "Gamify Preset (XP & Rank)"),
                            subtitle: gamifySummary,
                            systemImage: "trophy"
                        ) {
                            gamifyDraft = store.data.gamifyPreset
                            destination = .gamifyPreset
                        }
                    }

                    Section(store.L("Đồng bộ", "Sync")) {
                        SyncSettingsTab(store: store, isEmbedded: true)
                    }

                    Section(store.L("Cập nhật phần mềm", "Software Update")) {
                        UpdateSettingsTab(
                            store: store,
                            updateChecker: updateChecker,
                            updateCoordinator: updateCoordinator,
                            isEmbedded: true
                        )
                    }
                }
                .formStyle(.grouped)
            case .standardPreset, .gamifyPreset:
                Group {
                    if destination == .standardPreset {
                        StandardPresetTab(store: store, draftPreset: $standardDraft)
                    } else {
                        GamifyPresetTab(store: store, draftPreset: $gamifyDraft)
                    }
                }
                .padding(20)
            }
        }
        .frame(width: 680, height: 560)
        .interactiveDismissDisabled(hasUnsavedPresetChanges)
        .confirmationDialog(store.L("Bỏ các thay đổi chưa lưu?", "Discard unsaved changes?"), isPresented: $confirmDiscard) {
            Button(store.L("Bỏ thay đổi", "Discard Changes"), role: .destructive) {
                standardDraft = store.data.standardPreset
                gamifyDraft = store.data.gamifyPreset
                if discardReturnsToOverview {
                    destination = .overview
                } else {
                    dismiss()
                }
            }
            Button(store.L("Tiếp tục chỉnh sửa", "Keep Editing"), role: .cancel) {}
        }
    }

    private func settingsNavigationRow(
        title: String,
        subtitle: String,
        systemImage: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: DesignTokens.spaceSM) {
                Label {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title)
                            .foregroundStyle(.primary)
                        Text(subtitle)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                } icon: {
                    Image(systemName: systemImage)
                        .foregroundStyle(Color.accentColor)
                }

                Spacer(minLength: 0)

                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
