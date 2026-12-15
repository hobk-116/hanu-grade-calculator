import SwiftUI
import GradeCalculatorCore

struct PresetSettingsSheet: View {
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
        VStack(spacing: DesignTokens.spaceM) {
            HStack(spacing: DesignTokens.spaceM) {
                Text(store.L("Cài đặt", "Settings")).font(.headline)
                Spacer()
                Picker(store.L("Ngôn ngữ", "Language"), selection: $store.language) {
                    ForEach(AppLanguage.allCases) { lang in
                        Text(lang.flaggedTitle).tag(lang)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 220)
                .accessibilityLabel(store.L("Ngôn ngữ ứng dụng", "App Language"))

                if allowsClose {
                    Button(store.L("Đóng", "Close")) {
                        if standardDraft != store.data.standardPreset || gamifyDraft != store.data.gamifyPreset {
                            confirmDiscard = true
                        } else {
                            dismiss()
                        }
                    }.keyboardShortcut(.cancelAction)
                }
            }
            Picker(store.L("Cài đặt", "Settings"), selection: $selectedTab) {
                Text(store.L("Mặc định (và Custom)", "Default (and Custom)")).tag(0)
                Text(store.L("Gamify (XP & Hạng)", "Gamify (XP & Rank)")).tag(1)
                Text(store.L("Đồng bộ", "Sync")).tag(2)
                Text(store.L("Cập nhật", "Updates")).tag(3)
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
        .confirmationDialog(store.L("Bỏ các thay đổi chưa lưu?", "Discard unsaved changes?"), isPresented: $confirmDiscard) {
            Button(store.L("Bỏ thay đổi", "Discard Changes"), role: .destructive) { dismiss() }
            Button(store.L("Tiếp tục chỉnh sửa", "Keep Editing"), role: .cancel) {}
        }
    }
}
