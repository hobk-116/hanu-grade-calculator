import SwiftUI
import GradeCalculatorCore
import GradeCalculatorSymbols

enum MacSettingsSection: String, CaseIterable, Identifiable, Hashable {
    case generalAndProfile
    case shiftSchedule
    case notionImport
    case standardPreset
    case gamifyPreset
    case sync
    case updates

    var id: String { rawValue }

    var systemImage: String {
        switch self {
        case .generalAndProfile: return "doc.person"
        case .shiftSchedule: return "clock.badge.checkmark"
        case .notionImport: return "logo.notion"
        case .standardPreset: return "slider.horizontal.3"
        case .gamifyPreset: return "trophy"
        case .sync: return "icloud"
        case .updates: return "arrow.down.circle"
        }
    }

    func title(for language: AppLanguage) -> String {
        switch self {
        case .generalAndProfile: return language.pick("Chung & Hồ sơ", "General & Profile")
        case .shiftSchedule: return language.pick("Ca học HANU", "Shift Timetable")
        case .notionImport: return language.pick("Nhập từ Notion", "Import from Notion")
        case .standardPreset: return language.pick("Preset Mặc định", "Default Preset")
        case .gamifyPreset: return language.pick("Preset Gamify", "Gamify Preset")
        case .sync: return language.pick("Đồng bộ", "Sync")
        case .updates: return language.pick("Cập nhật", "Updates")
        }
    }
}

struct PresetSettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @Bindable var store: GradeStore
    @Bindable var updateChecker: AppUpdateChecker
    @Bindable var updateCoordinator: MacUpdateCoordinator
    var allowsClose: Bool = false

    @State private var standardDraft: StandardPreset
    @State private var gamifyDraft: GamifyPreset
    @State private var standardErrors: Set<String> = []
    @State private var gamifyErrors: Set<String> = []
    @State private var selectedSection: MacSettingsSection = .generalAndProfile
    @State private var pendingSection: MacSettingsSection?
    @State private var pendingClose = false
    @State private var confirmDiscard = false

    init(
        store: GradeStore,
        updateChecker: AppUpdateChecker,
        updateCoordinator: MacUpdateCoordinator,
        allowsClose: Bool = false,
        initialSection: MacSettingsSection = .generalAndProfile
    ) {
        self.store = store
        self.updateChecker = updateChecker
        self.updateCoordinator = updateCoordinator
        self.allowsClose = allowsClose
        _selectedSection = State(initialValue: initialSection)
        _standardDraft = State(initialValue: store.data.standardPreset)
        _gamifyDraft = State(initialValue: store.data.gamifyPreset)
    }

    private var hasUnsavedPresetChanges: Bool {
        standardDraft != store.data.standardPreset || gamifyDraft != store.data.gamifyPreset || !standardErrors.isEmpty || !gamifyErrors.isEmpty
    }

    var body: some View {
        HStack(spacing: 0) {
            settingsSidebar
                .frame(width: 204)

            Divider()

            VStack(spacing: 0) {
                detailHeader
                Divider()
                ZStack {
                    MacStudentProfileSettingsView(store: store, includeLanguageSection: true)
                        .opacity(selectedSection == .generalAndProfile ? 1 : 0)
                        .allowsHitTesting(selectedSection == .generalAndProfile)
                        .accessibilityHidden(selectedSection != .generalAndProfile)
                    MacShiftScheduleSettingsView(store: store)
                        .opacity(selectedSection == .shiftSchedule ? 1 : 0)
                        .allowsHitTesting(selectedSection == .shiftSchedule)
                        .accessibilityHidden(selectedSection != .shiftSchedule)
                    detailBody
                }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(width: 820, height: 580)
        .interactiveDismissDisabled(hasUnsavedPresetChanges)
        .confirmationDialog(store.L("Bỏ các thay đổi chưa lưu?", "Discard unsaved changes?"), isPresented: $confirmDiscard) {
            Button(store.L("Bỏ thay đổi", "Discard Changes"), role: .destructive) {
                standardDraft = store.data.standardPreset
                gamifyDraft = store.data.gamifyPreset
                standardErrors.removeAll()
                gamifyErrors.removeAll()
                if pendingClose {
                    pendingClose = false
                    dismiss()
                } else if let pendingSection {
                    selectedSection = pendingSection
                    self.pendingSection = nil
                }
            }
            Button(store.L("Tiếp tục chỉnh sửa", "Keep Editing"), role: .cancel) {
                pendingSection = nil
                pendingClose = false
            }
        }
    }

    private var settingsSidebar: some View {
        List(selection: Binding<MacSettingsSection?>(
            get: { selectedSection },
            set: { newValue in
                guard let target = newValue, target != selectedSection else { return }
                if hasUnsavedPresetChanges && (selectedSection == .standardPreset || selectedSection == .gamifyPreset) {
                    pendingSection = target
                    pendingClose = false
                    confirmDiscard = true
                } else {
                    if target == .standardPreset { standardDraft = store.data.standardPreset }
                    if target == .gamifyPreset { gamifyDraft = store.data.gamifyPreset }
                    selectedSection = target
                }
            }
        )) {
            Section(store.L("Sinh viên & Lịch học", "Student & Schedule")) {
                sidebarItem(.generalAndProfile)
                sidebarItem(.shiftSchedule)
                sidebarItem(.notionImport)
            }

            Section(store.L("Thang điểm", "Grading")) {
                sidebarItem(.standardPreset)
                sidebarItem(.gamifyPreset)
            }

            Section(store.L("Hệ thống", "System")) {
                sidebarItem(.sync)
                sidebarItem(.updates)
            }
        }
        .listStyle(.sidebar)
    }

    private func sidebarItem(_ section: MacSettingsSection) -> some View {
        AppSymbolLabel(section.title(for: store.language), symbol: section.systemImage)
            .tag(section)
    }

    private var detailHeader: some View {
        HStack {
            AppSymbolLabel(selectedSection.title(for: store.language), symbol: selectedSection.systemImage)
                .font(.headline)

            Spacer()

            if allowsClose {
                Button(store.L("Đóng", "Close")) {
                    if hasUnsavedPresetChanges {
                        pendingClose = true
                        pendingSection = nil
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
    }

    @ViewBuilder
    private var detailBody: some View {
        switch selectedSection {
        case .generalAndProfile:
            EmptyView()
        case .shiftSchedule:
            EmptyView()
        case .notionImport:
            MacNotionImportSettingsView(store: store)
        case .standardPreset:
            StandardPresetTab(store: store, draftPreset: $standardDraft, invalidFields: $standardErrors)
                .padding(20)
        case .gamifyPreset:
            GamifyPresetTab(store: store, draftPreset: $gamifyDraft, invalidFields: $gamifyErrors)
                .padding(20)
        case .sync:
            SyncSettingsTab(store: store, isEmbedded: false)
        case .updates:
            UpdateSettingsTab(
                store: store,
                updateChecker: updateChecker,
                updateCoordinator: updateCoordinator,
                isEmbedded: false
            )
        }
    }
}
