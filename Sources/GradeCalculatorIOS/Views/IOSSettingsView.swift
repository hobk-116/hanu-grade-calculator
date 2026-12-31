import SwiftUI
import UniformTypeIdentifiers
import UIKit
import GradeCalculatorCore
import GradeCalculatorSymbols

func iosCloudSymbol(_ state: CloudSyncVisualState) -> String {
    switch state {
    case .offlineClean: "icloud.slash"
    case .offlinePending: "icloud.slash.fill"
    case .attention: "link.broken"
    case .synced: "icloud.fill"
    case .disabled: "icloud"
    default: "icloud.and.arrow.up"
    }
}

func iosCloudColor(_ state: CloudSyncVisualState) -> Color {
    switch state {
    case .offlinePending, .pendingUpload(isRetrying: true): .orange
    case .attention(let reason):
        switch reason {
        case .sessionExpired, .storageLocked, .rollbackDetected: .red
        default: .orange
        }
    case .disabled, .offlineClean: .secondary
    default: .accentColor
    }
}

@MainActor func iosCloudTitle(_ store: GradeStore) -> String {
    switch store.cloudSyncState {
    case .disabled: store.L("Chưa bật đồng bộ", "Sync is off")
    case .synced: store.L("Đã đồng bộ", "Synced")
    case .syncing: store.L("Đang đồng bộ", "Syncing")
    case .pendingUpload(isRetrying: true): store.L("Đang chờ thử lại", "Waiting to retry")
    case .pendingUpload: store.L("Chờ tải lên", "Upload pending")
    case .offlineClean: store.L("Ngoại tuyến", "Offline")
    case .offlinePending: store.L("Ngoại tuyến, có thay đổi", "Offline, changes pending")
    case .attention(.sessionExpired): store.L("Cần đăng nhập lại", "Sign in again")
    case .attention(.payloadTooLarge): store.L("Dữ liệu vượt 2 MB", "Data exceeds 2 MB")
    case .attention: store.L("Cần kiểm tra đồng bộ", "Sync needs attention")
    }
}

@MainActor func iosCloudDescription(_ store: GradeStore) -> String {
    switch store.cloudSyncState {
    case .attention(.sessionExpired):
        store.L("Thay đổi vẫn được lưu trên máy và sẽ được gộp khi đăng nhập lại.", "Changes are saved on this device and will merge when you sign in again.")
    case .offlineClean, .offlinePending:
        store.L("Dữ liệu vẫn được lưu trên máy khi ngoại tuyến.", "Your data remains saved on this device while offline.")
    case .attention:
        store.cloudStatusMessage ?? store.L("Kiểm tra cài đặt đồng bộ để tiếp tục.", "Check sync settings to continue.")
    default:
        store.L("Thay đổi sẽ được đồng bộ khi có kết nối.", "Changes will sync when a connection is available.")
    }
}

@MainActor func iosCloudPayloadWarning(_ store: GradeStore) -> String {
    let size = Double(store.cloudPayloadByteCount) / 1_048_576
    let formatted = String(format: "%.2f MB", locale: store.language.locale, size)
    let limit = String(format: "%.2f MB", locale: store.language.locale, 2.0)
    return store.L("Dữ liệu \(formatted) vượt giới hạn \(limit). Hãy giảm ghi chú, sự kiện cũ hoặc xuất bản sao lưu.", "Data \(formatted) exceeds the \(limit) limit. Trim notes or old events, or export a backup.")
}

struct IOSCloudSyncStatusButton: View {
    let store: GradeStore
    let onOpenSettingsTab: () -> Void
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @State private var isPresented = false

    var body: some View {
        if store.cloudSyncState.showsToolbarIndicator {
            Button { isPresented = true } label: {
                AppSymbolImage(iosCloudSymbol(store.cloudSyncState))
                    .foregroundStyle(iosCloudColor(store.cloudSyncState))
            }
            .accessibilityLabel(iosCloudTitle(store))
            .popover(isPresented: Binding(
                get: { isPresented && horizontalSizeClass == .regular },
                set: { if !$0 { isPresented = false } }
            )) {
                statusCardContent
                    .frame(width: 320)
            }
            .sheet(isPresented: Binding(
                get: { isPresented && horizontalSizeClass != .regular },
                set: { if !$0 { isPresented = false } }
            )) {
                statusCardContent
                    .presentationDetents([.height(290), .medium])
                    .presentationDragIndicator(.visible)
            }
        }
    }

    private var statusCardContent: some View {
        VStack(alignment: .leading, spacing: 12) {
            AppSymbolLabel(iosCloudTitle(store), symbol: iosCloudSymbol(store.cloudSyncState))
                .font(.headline)
                .foregroundStyle(iosCloudColor(store.cloudSyncState))
            Text(iosCloudDescription(store)).font(.subheadline)
            if store.isCloudPayloadTooLarge {
                Text(iosCloudPayloadWarning(store)).font(.caption).foregroundStyle(.orange).monospacedDigit()
            }
            if let date = store.cloudLastSyncedAt {
                Text(store.L("Đồng bộ gần nhất: \(date.formatted())", "Last synced: \(date.formatted())"))
                    .font(.caption).foregroundStyle(.secondary).monospacedDigit()
            }
            if store.cloudNeedsReauth {
                Button(store.L("Đăng nhập lại", "Sign In Again")) {
                    isPresented = false
                    onOpenSettingsTab()
                }
            } else {
                Button(store.L("Thử đồng bộ ngay", "Try Sync Now")) {
                    Task { _ = await store.syncWithCloudNow(trigger: .manual) }
                }
                .disabled(store.isCloudSyncing)
                Button(store.L("Mở Cài đặt", "Open Settings")) {
                    isPresented = false
                    onOpenSettingsTab()
                }
            }
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct IOSSettingsView: View {
    private enum IOSSettingsRoute: Hashable {
        case profile
        case shifts
        case notionImport
        case standardPreset
        case gamifyPreset
    }

    private enum IOSSettingsCategory: String, CaseIterable, Identifiable {
        case generalAndProfile
        case scheduleAndShifts
        case gradingPresets
        case cloudSync
        case importExport
        case updatesAndAbout

        var id: String { rawValue }

        func title(for language: AppLanguage) -> String {
            switch self {
            case .generalAndProfile: return language.pick("Chung & Hồ sơ", "General & Profile")
            case .scheduleAndShifts: return language.pick("Lịch & Ca học", "Schedule & Shifts")
            case .gradingPresets: return language.pick("Thang điểm & Preset", "Grading & Presets")
            case .cloudSync: return language.pick("Đồng bộ Đám mây", "Cloud Sync")
            case .importExport: return language.pick("Nhập / Xuất dữ liệu", "Import / Export")
            case .updatesAndAbout: return language.pick("Cập nhật & Phiên bản", "Updates & Version")
            }
        }

        var systemImage: String {
            switch self {
            case .generalAndProfile: return "doc.person"
            case .scheduleAndShifts: return "clock.badge.checkmark"
            case .gradingPresets: return "slider.horizontal.3"
            case .cloudSync: return "icloud"
            case .importExport: return "doc.badge.plus"
            case .updatesAndAbout: return "arrow.down.circle"
            }
        }
    }

    @Bindable var store: GradeStore
    let updateChecker: AppUpdateChecker
    let reselectTrigger: Int
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @State private var containerWidth: CGFloat = 0
    @State private var selectedCategory: IOSSettingsCategory? = .generalAndProfile
    @State private var schedulePaneTab: Int = 0
    @State private var presetPaneTab: Int = 0
    @State private var navigationPath: [IOSSettingsRoute] = []

    @State private var standardDraft: StandardPreset
    @State private var gamifyDraft: GamifyPreset
    @State private var pickerPresenter = IOSDocumentPickerPresenter()
    @State private var cloudAuthTab = 0
    @State private var cloudEmail = ""
    @State private var cloudPassword = ""
    @State private var cloud2FAChallenge: String?
    @State private var cloud2FACode = ""
    @State private var cloudFeedback: String?
    @State private var cloudIsError = false
    @State private var showServerConfig = false
    @State private var serverURLDraft = ""
    @State private var showQRScanner = false
    @State private var showQuickLinkSheet = false
    @State private var generatedQuickLinkURI: String?
    @State private var show2FASetupSheet = false
    @State private var pending2FASetup: CloudTwoFactorSetup?
    @State private var setup2FAConfirmCode = ""
    @State private var setup2FARecoveryCodes: [String]?
    @State private var copied2FASecret = false
    @State private var showDisable2FASheet = false
    @State private var disable2FACode = ""
    @State private var twoFASheetError: String?
    @State private var confirmCloudLogout = false
    @State private var isCloudActionBusy = false
    @State private var isSyncBusy = false
    @State private var syncFeedback: String?
    @State private var syncIsError = false
    @State private var diagnosticNote: String?
    @State private var presetError: String?
    @State private var presetSavedText: String?

    init(store: GradeStore, updateChecker: AppUpdateChecker, reselectTrigger: Int = 0) {
        self.store = store
        self.updateChecker = updateChecker
        self.reselectTrigger = reselectTrigger
        _standardDraft = State(initialValue: store.data.standardPreset)
        _gamifyDraft = State(initialValue: store.data.gamifyPreset)
    }

    private var isSplitSettingsLayout: Bool {
        horizontalSizeClass == .regular && containerWidth >= 780
    }

    var body: some View {
        NavigationStack(path: $navigationPath) {
            Group {
                if isSplitSettingsLayout {
                    splitSettingsContent
                } else {
                    systemSettingsForm
                }
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { containerWidth = $0 }
            .navigationTitle(store.L("Cài đặt", "Settings"))
            .navigationBarTitleDisplayMode(.inline)
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationDestination(for: IOSSettingsRoute.self) { route in
                Group {
                    switch route {
                    case .profile:
                        IOSStudentProfileSettingsView(store: store)
                    case .shifts:
                        IOSShiftScheduleSettingsView(store: store)
                    case .notionImport:
                        IOSNotionImportSettingsView(store: store)
                    case .standardPreset:
                        standardPresetForm
                            .onAppear { standardDraft = store.data.standardPreset }
                            .navigationTitle(store.L("Preset Mặc định", "Default Preset"))
                            .navigationBarTitleDisplayMode(.inline)
                    case .gamifyPreset:
                        gamifyPresetForm
                            .onAppear { gamifyDraft = store.data.gamifyPreset }
                            .navigationTitle(store.L("Preset Gamify", "Gamify Preset"))
                            .navigationBarTitleDisplayMode(.inline)
                    }
                }
            }
        }
        .background(Color(uiColor: .systemGroupedBackground))
        .scrollDismissesKeyboard(.interactively)
        .task {
            serverURLDraft = store.cloudServerURL.absoluteString
            await store.refreshCloudSyncStatus()
            if cloudEmail.isEmpty { cloudEmail = store.cloudUserEmail }
        }
        .sheet(isPresented: $showQRScanner) {
            IOSQRScannerSheet(store: store) { scannedCode in
                Task {
                    let err = await store.connectViaQuickLinkQRPayload(scannedCode)
                    cloudIsError = err != nil
                    cloudFeedback = err ?? store.cloudStatusMessage
                    standardDraft = store.data.standardPreset
                    gamifyDraft = store.data.gamifyPreset
                }
            }
        }
        .sheet(isPresented: $showQuickLinkSheet) {
            iosQuickLinkSheet
        }
        .sheet(isPresented: $show2FASetupSheet) {
            iosSetup2FASheet
        }
        .sheet(isPresented: $showDisable2FASheet) {
            iosDisable2FASheet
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
                "Dữ liệu điểm hiện có trên \(IOSDeviceCopy.thisDevice(for: store.language)) vẫn được giữ nguyên.",
                "Existing grade data on \(IOSDeviceCopy.thisDevice(for: store.language)) will be preserved."
            ))
        }
    }

    private func categorySubtitle(_ category: IOSSettingsCategory) -> String {
        switch category {
        case .generalAndProfile:
            return profileSummary
        case .scheduleAndShifts:
            return store.L("\(store.data.shiftSchedules.count) hệ ca học & Notion", "\(store.data.shiftSchedules.count) tracks & Notion")
        case .gradingPresets:
            return standardSummary
        case .cloudSync:
            return store.isCloudSyncConfigured ? store.cloudUserEmail : iosCloudTitle(store)
        case .importExport:
            return store.L("Tệp store.json", "store.json file")
        case .updatesAndAbout:
            return "v\(updateChecker.currentVersion.displayString)"
        }
    }

    private var splitSettingsContent: some View {
        let activeCategory = selectedCategory ?? .generalAndProfile
        let rightPaneWidth = max(360, containerWidth - 300)
        let horizontalMargin = max(20, floor((rightPaneWidth - 700) / 2))

        return HStack(spacing: 0) {
            List(IOSSettingsCategory.allCases, selection: $selectedCategory) { category in
                Label {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(category.title(for: store.language))
                            .font(.body.weight(.medium))
                        Text(categorySubtitle(category))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .monospacedDigit()
                    }
                } icon: {
                    AppSymbolImage(category.systemImage)
                }
                .padding(.vertical, 3)
                .tag(category)
            }
            .listStyle(.insetGrouped)
            .frame(width: 300)

            Divider()

            Group {
                switch activeCategory {
                case .generalAndProfile:
                    VStack(spacing: 0) {
                        HStack(spacing: DesignTokens.spaceM) {
                            Label(store.L("Ngôn ngữ", "Language"), systemImage: "globe")
                                .font(.body.weight(.medium))
                            Spacer()
                            Picker(store.L("Ngôn ngữ", "Language"), selection: $store.language) {
                                ForEach(AppLanguage.allCases) { lang in
                                    Text(lang.nativeName).tag(lang)
                                }
                            }
                            .pickerStyle(.menu)
                            .labelsHidden()
                        }
                        .padding(.horizontal, DesignTokens.spaceM)
                        .padding(.vertical, 10)
                        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .padding(.horizontal, horizontalMargin)
                        .padding(.top, DesignTokens.spaceM)

                        IOSStudentProfileSettingsView(store: store, isEmbeddedInSettingsPane: true)
                            .contentMargins(.horizontal, horizontalMargin, for: .scrollContent)
                    }
                    .background(Color(uiColor: .systemGroupedBackground))

                case .scheduleAndShifts:
                    VStack(spacing: 0) {
                        Picker("", selection: $schedulePaneTab) {
                            Text(store.L("Bảng Ca học HANU", "HANU Shift Timetable")).tag(0)
                            Text(store.L("Nhập từ Notion", "Import from Notion")).tag(1)
                        }
                        .pickerStyle(.segmented)
                        .frame(maxWidth: 360)
                        .padding(.top, DesignTokens.spaceM)
                        .padding(.bottom, DesignTokens.spaceXS)

                        if schedulePaneTab == 0 {
                            IOSShiftScheduleSettingsView(store: store, isEmbeddedInSettingsPane: true)
                                .contentMargins(.horizontal, horizontalMargin, for: .scrollContent)
                        } else {
                            IOSNotionImportSettingsView(store: store, isEmbeddedInSettingsPane: true)
                                .contentMargins(.horizontal, horizontalMargin, for: .scrollContent)
                        }
                    }
                    .background(Color(uiColor: .systemGroupedBackground))

                case .gradingPresets:
                    VStack(spacing: 0) {
                        Picker("", selection: $presetPaneTab) {
                            Text(store.L("Mặc định & Custom", "Default & Custom")).tag(0)
                            Text(store.L("Preset Gamify", "Gamify Preset")).tag(1)
                        }
                        .pickerStyle(.segmented)
                        .frame(maxWidth: 360)
                        .padding(.top, DesignTokens.spaceM)
                        .padding(.bottom, DesignTokens.spaceXS)

                        if presetPaneTab == 0 {
                            standardPresetForm
                                .onAppear { standardDraft = store.data.standardPreset }
                                .contentMargins(.horizontal, horizontalMargin, for: .scrollContent)
                        } else {
                            gamifyPresetForm
                                .onAppear { gamifyDraft = store.data.gamifyPreset }
                                .contentMargins(.horizontal, horizontalMargin, for: .scrollContent)
                        }
                    }
                    .background(Color(uiColor: .systemGroupedBackground))

                case .cloudSync:
                    Form {
                        cloudSyncSection
                    }
                    .contentMargins(.horizontal, horizontalMargin, for: .scrollContent)

                case .importExport:
                    Form {
                        manualImportExportSections
                    }
                    .contentMargins(.horizontal, horizontalMargin, for: .scrollContent)

                case .updatesAndAbout:
                    Form {
                        IOSUpdateSettingsForm(updateChecker: updateChecker, language: store.language, isEmbedded: true)
                    }
                    .contentMargins(.horizontal, horizontalMargin, for: .scrollContent)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(Color(uiColor: .systemGroupedBackground))
    }

    private var standardSummary: String {
        let pass = GradeFormatter.formatScore(store.data.standardPreset.passingScore)
        let targetA = GradeFormatter.formatScore(store.data.standardPreset.gradeATargetScore)
        return store.L("Qua môn \(pass), Đạt A \(targetA)", "Pass \(pass), Grade A \(targetA)")
    }

    private var gamifySummary: String {
        let tiers = store.data.gamifyPreset.tiers.count
        let passXP = GradeFormatter.formatScore(store.data.gamifyPreset.passingXP)
        return store.L("\(tiers) hạng, Qua môn \(passXP) EXP", "\(tiers) ranks, Pass \(passXP) EXP")
    }

    private var profileSummary: String {
        let name = store.data.studentProfile.fullName.trimmingCharacters(in: .whitespacesAndNewlines)
        if name.isEmpty {
            return store.L("Chưa thiết lập họ tên, MSSV, lớp", "Set full name, student ID, and class")
        }
        if let sub = store.data.studentProfile.subtitleLine {
            return "\(name), \(sub)"
        }
        return name
    }

    // MARK: - Settings Form & Navigation

    private var systemSettingsForm: some View {
        ScrollViewReader { proxy in
            Form {
                Section(store.L("Chung", "General")) {
                Picker(selection: $store.language) {
                    ForEach(AppLanguage.allCases) { lang in
                        Text(lang.nativeName).tag(lang)
                    }
                } label: {
                    Label(store.L("Ngôn ngữ", "Language"), systemImage: "globe")
                }
                .pickerStyle(.menu)
                .accessibilityLabel(store.L("Ngôn ngữ ứng dụng", "App Language"))
                .id("settingsTop")
                }

                Section(store.L("Sinh viên & Lịch học", "Student & Schedule")) {
                NavigationLink(value: IOSSettingsRoute.profile) {
                    Label {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(store.L("Hồ sơ sinh viên", "Student Profile"))
                            Text(profileSummary)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                        }
                    } icon: {
                        AppSymbolImage("doc.person")
                    }
                }

                NavigationLink(value: IOSSettingsRoute.shifts) {
                    Label {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(store.L("Thời gian biểu Ca học HANU", "HANU Shift Timetable"))
                            Text(store.L("\(store.data.shiftSchedules.count) hệ ca học (Ca 1 đến Ca 7)", "\(store.data.shiftSchedules.count) tracks (Shifts 1 to 7)"))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                        }
                    } icon: {
                        Image(systemName: "clock.badge.checkmark")
                    }
                }

                NavigationLink(value: IOSSettingsRoute.notionImport) {
                    Label {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(store.L("Nhập dữ liệu từ Notion (CSV / JSON)", "Import from Notion (CSV / JSON)"))
                            Text(store.L("Main Database và Nhật ký điểm danh", "Main Database and Attendance Log"))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    } icon: {
                        AppSymbolImage("logo.notion")
                    }
                }
            }

            Section(store.L("Thang điểm", "Grading")) {
                NavigationLink(value: IOSSettingsRoute.standardPreset) {
                    Label {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(store.L("Preset Mặc định (và Custom)", "Default (and Custom) Preset"))
                            Text(standardSummary)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                        }
                    } icon: {
                        Image(systemName: "slider.horizontal.3")
                    }
                }

                NavigationLink(value: IOSSettingsRoute.gamifyPreset) {
                    Label {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(store.L("Preset Gamify (EXP & Hạng)", "Gamify Preset (EXP & Rank)"))
                            Text(gamifySummary)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                        }
                    } icon: {
                        Image(systemName: "trophy")
                    }
                }
            }

            cloudSyncSection

            manualImportExportSections

                IOSUpdateSettingsForm(updateChecker: updateChecker, language: store.language, isEmbedded: true)
            }
            .onChange(of: reselectTrigger) { _, _ in
                if !navigationPath.isEmpty {
                    navigationPath.removeAll()
                } else {
                    withAnimation {
                        proxy.scrollTo("settingsTop", anchor: .top)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var manualImportExportSections: some View {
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
                Label(store.L("Xuất tệp store.json", "Export store.json"), systemImage: "square.and.arrow.up")
            }
            .disabled(isSyncBusy)
        } header: {
            Text(store.L("Nhập / Xuất tệp thủ công", "Manual Import / Export"))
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
        } else if let message = syncFeedback {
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

    // MARK: - JSON Import & Export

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
                    syncFeedback = err ?? store.L("Đã nhập \(store.data.briefSummary) từ tệp \(fileURL.lastPathComponent).", "Imported \(store.data.briefSummary) from \(fileURL.lastPathComponent).")
                    if err == nil && store.isCloudPayloadTooLarge && (store.isCloudSyncConfigured || store.cloudNeedsReauth) {
                        syncFeedback = (syncFeedback ?? "") + " " + iosCloudPayloadWarning(store)
                        syncIsError = true
                    }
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

    // MARK: - Cloud E2EE Sync Section & Sheets

    private var cloudSyncSection: some View {
        Section {
            HStack(spacing: DesignTokens.spaceSM) {
                AppSymbolImage(iosCloudSymbol(store.cloudSyncState))
                    .font(.title3)
                    .foregroundStyle(iosCloudColor(store.cloudSyncState))
                VStack(alignment: .leading, spacing: 2) {
                    Text(store.isCloudSyncConfigured
                         ? store.cloudUserEmail
                         : store.L("Đồng bộ Đám mây (E2EE)", "Cloud Sync (E2EE)"))
                        .font(.subheadline.weight(.semibold))
                    Text(store.data.briefSummary)
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                    if let syncedAt = store.cloudLastSyncedAt {
                        Text(store.L(
                            "Đồng bộ lúc \(syncedAt.formatted(Date.FormatStyle(date: .abbreviated, time: .shortened).locale(store.language.locale)))",
                            "Synced at \(syncedAt.formatted(Date.FormatStyle(date: .abbreviated, time: .shortened).locale(store.language.locale)))"
                        ))
                            .font(.caption)
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
                Text(iosCloudTitle(store)).font(.caption).foregroundStyle(iosCloudColor(store.cloudSyncState))
                if store.isCloudSyncConfigured {
                    Text(store.isCloud2FAEnabled ? "2FA" : store.L("Tắt 2FA", "No 2FA"))
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background((store.isCloud2FAEnabled ? Color.green : Color.secondary).opacity(0.15))
                        .foregroundStyle(store.isCloud2FAEnabled ? Color.green : Color.secondary)
                        .clipShape(Capsule())
                }
                if store.isCloudSyncing || isCloudActionBusy {
                    ProgressView()
                }
            }
            .padding(.vertical, 2)

            if store.cloudNeedsReauth {
                VStack(alignment: .leading, spacing: 6) {
                    Label(store.L("Các thay đổi ngoại tuyến được lưu an toàn trên máy và sẽ tự gộp khi đăng nhập lại.", "Offline changes are safely saved on this device and will merge when you sign in again."), systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                    Button(role: .destructive) {
                        Task {
                            let err = await store.logoutCloudAccount(deleteRemoteVault: false)
                            cloudIsError = err != nil
                            cloudFeedback = err ?? store.cloudStatusMessage
                            cloudPassword = ""
                            cloud2FAChallenge = nil
                            cloud2FACode = ""
                        }
                    } label: {
                        Text(store.L("Ngắt liên kết đồng bộ trên máy này", "Disconnect Sync on This Device"))
                    }
                    .font(.caption.weight(.medium))
                }
            }
            if store.isCloudPayloadTooLarge {
                Label(iosCloudPayloadWarning(store), systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange).monospacedDigit()
            }
            if store.isCloudSyncConfigured {
                Button {
                    Task {
                        let err = await store.syncWithCloudNow(trigger: .manual)
                        cloudIsError = err != nil
                        cloudFeedback = err ?? store.cloudStatusMessage
                        standardDraft = store.data.standardPreset
                        gamifyDraft = store.data.gamifyPreset
                    }
                } label: {
                    Label(store.L("Đồng bộ ngay", "Sync Now"), systemImage: "arrow.triangle.2.circlepath")
                }
                .disabled(store.isCloudSyncing)

                Button {
                    Task {
                        isCloudActionBusy = true
                        let res = await store.createQuickLinkQRPayload()
                        isCloudActionBusy = false
                        switch res {
                        case .success(let uri):
                            generatedQuickLinkURI = uri
                            showQuickLinkSheet = true
                        case .failure(let error):
                            cloudIsError = true
                            cloudFeedback = error.localizedDescription
                        }
                    }
                } label: {
                    Label(store.L("Hiện mã QR liên kết thiết bị", "Show Quick-Link QR"), systemImage: "qrcode")
                }
                .disabled(isCloudActionBusy)

                if store.isCloud2FAEnabled {
                    Button {
                        disable2FACode = ""
                        twoFASheetError = nil
                        showDisable2FASheet = true
                    } label: {
                        Label(store.L("Tắt xác thực 2 lớp (2FA)", "Disable 2FA"), systemImage: "shield.slash")
                    }
                } else {
                    Button {
                        Task {
                            isCloudActionBusy = true
                            let res = await store.beginCloud2FASetup()
                            isCloudActionBusy = false
                            switch res {
                            case .success(let setup):
                                pending2FASetup = setup
                                twoFASheetError = nil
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
                        Label(store.L("Bật xác thực 2 lớp (2FA)", "Enable 2FA"), systemImage: "lock.shield")
                    }
                    .disabled(isCloudActionBusy)
                }

                Button(role: .destructive) {
                    confirmCloudLogout = true
                } label: {
                    Label(store.L("Đăng xuất đồng bộ đám mây", "Sign Out of Cloud Sync"), systemImage: "rectangle.portrait.and.arrow.right")
                }
            } else if let challenge = cloud2FAChallenge {
                TextField(store.L("Mã 2FA 6 số / Mã khôi phục", "6-digit 2FA / Recovery code"), text: $cloud2FACode)
                    .textInputAutocapitalization(.characters)
                    .autocorrectionDisabled()

                Button {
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
                            standardDraft = store.data.standardPreset
                            gamifyDraft = store.data.gamifyPreset
                        }
                    }
                } label: {
                    Label(store.L("Xác nhận mã 2FA", "Verify 2FA Code"), systemImage: "checkmark.shield.fill")
                }
                .disabled(store.isCloudSyncing || cloud2FACode.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                Button(store.L("Quay lại", "Back")) {
                    cloud2FAChallenge = nil
                    cloud2FACode = ""
                }
            } else {
                Picker("", selection: $cloudAuthTab) {
                    Text(store.L("Đăng nhập", "Sign In")).tag(0)
                    Text(store.L("Đăng ký mới", "Register")).tag(1)
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: horizontalSizeClass == .regular ? 340 : .infinity)

                TextField("Email", text: $cloudEmail)
                    .keyboardType(.emailAddress)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()

                SecureField(
                    cloudAuthTab == 1
                        ? store.L("Mật khẩu (tối thiểu 8 ký tự)", "Password (min 8 chars)")
                        : store.L("Mật khẩu", "Password"),
                    text: $cloudPassword
                )

                Button {
                    Task {
                        if cloudAuthTab == 1 {
                            let err = await store.registerCloudAccount(email: cloudEmail, password: cloudPassword)
                            cloudIsError = err != nil
                            cloudFeedback = err ?? store.cloudStatusMessage
                            if err == nil {
                                cloudPassword = ""
                                standardDraft = store.data.standardPreset
                                gamifyDraft = store.data.gamifyPreset
                            }
                        } else {
                            let outcome = await store.loginCloudAccount(email: cloudEmail, password: cloudPassword)
                            switch outcome {
                            case .signedIn:
                                cloudIsError = false
                                cloudFeedback = store.cloudStatusMessage
                                cloudPassword = ""
                                standardDraft = store.data.standardPreset
                                gamifyDraft = store.data.gamifyPreset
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
                        cloudAuthTab == 1
                            ? store.L("Đăng ký & Đồng bộ ngay", "Register & Sync Now")
                            : store.L("Đăng nhập & Đồng bộ ngay", "Sign In & Sync Now"),
                        systemImage: "person.badge.key.fill"
                    )
                }
                .disabled(store.isCloudSyncing || cloudEmail.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || cloudPassword.isEmpty)

                Button {
                    showQRScanner = true
                } label: {
                    Label(store.L("Quét mã QR liên kết nhanh", "Scan Quick-Link QR"), systemImage: "qrcode.viewfinder")
                }
            }

            DisclosureGroup(store.L("Tùy chọn máy chủ đồng bộ", "Sync Server Options"), isExpanded: $showServerConfig) {
                TextField(CloudSyncConfig.defaultServerURLString, text: $serverURLDraft)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()

                Button(store.L("Lưu địa chỉ máy chủ", "Save Server URL")) {
                    let err = store.updateCloudServerURL(serverURLDraft)
                    cloudIsError = err != nil
                    cloudFeedback = err ?? store.cloudStatusMessage
                    serverURLDraft = store.cloudServerURL.absoluteString
                }

                Button(store.L("Khôi phục mặc định", "Reset to Default")) {
                    let err = store.updateCloudServerURL("")
                    cloudIsError = err != nil
                    cloudFeedback = err ?? store.cloudStatusMessage
                    serverURLDraft = store.cloudServerURL.absoluteString
                }
            }

            if let msg = cloudFeedback ?? store.cloudStatusMessage {
                Label(msg, systemImage: cloudIsError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                    .font(.caption)
                    .foregroundStyle(cloudIsError ? Color.orange : Color.green)
            }
        } header: {
            Text(store.L("Đồng bộ Đám mây (Khuyên dùng)", "Cloud Sync (Recommended)"))
        } footer: {
            Text(store.L(
                "Tự động đồng bộ sau 1–5 giây khi đang mở app. Dữ liệu được mã hóa AES-256-GCM ngay trên \(IOSDeviceCopy.thisDevice(for: store.language)); máy chủ chỉ giữ bản mã hóa.",
                "Auto-syncs within 1–5 seconds while the app is open. Data is encrypted with AES-256-GCM on \(IOSDeviceCopy.thisDevice(for: store.language)); the server only holds ciphertext."
            ))
        }
    }

    private var iosQuickLinkSheet: some View {
        NavigationStack {
            VStack(spacing: DesignTokens.spaceM) {
                Text(store.L(
                    "Quét mã QR này từ thiết bị khác để đăng nhập nhanh. Mã chỉ dùng 1 lần và hết hạn sau 2 phút.",
                    "Scan this QR code from another device to sign in quickly. Single-use and expires in 2 minutes."
                ))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)

                if let uri = generatedQuickLinkURI {
                    QRCodeCardView(payload: uri, size: 220)

                    Button {
                        UIPasteboard.general.string = uri
                    } label: {
                        Label(store.L("Sao chép mã liên kết", "Copy Link Code"), systemImage: "doc.on.doc")
                    }
                    .buttonStyle(.bordered)
                }

                Spacer()
            }
            .padding(DesignTokens.spaceM)
            .navigationTitle(store.L("Mã QR liên kết thiết bị", "Quick-Link QR Code"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(store.L("Xong", "Done")) { showQuickLinkSheet = false }
                }
            }
        }
    }

    private var iosSetup2FASheet: some View {
        NavigationStack {
            Form {
                if let codes = setup2FARecoveryCodes {
                    Section {
                        Text(store.L(
                            "Đã bật 2FA. Hãy lưu lại 8 mã khôi phục dùng 1 lần này ở nơi an toàn:",
                            "2FA is enabled. Save these 8 single-use recovery codes in a safe place:"
                        ))
                            .font(.subheadline)

                        ForEach(codes, id: \.self) { code in
                            Text(code)
                                .font(.body.monospaced().weight(.medium))
                                .textSelection(.enabled)
                        }

                        Button {
                            UIPasteboard.general.string = codes.joined(separator: "\n")
                        } label: {
                            Label(store.L("Sao chép tất cả mã", "Copy All Codes"), systemImage: "doc.on.doc")
                        }
                    }
                } else if let setup = pending2FASetup {
                    Section {
                        HStack {
                            Spacer()
                            QRCodeCardView(payload: setup.otpauthURI, size: 190)
                            Spacer()
                        }

                        if let otpURL = URL(string: setup.otpauthURI) {
                            Link(destination: otpURL) {
                                Label(
                                    store.L("Mở trong ứng dụng Xác thực / Mật khẩu", "Open in Authenticator / Passwords"),
                                    systemImage: "key.fill"
                                )
                            }
                        }

                        HStack(alignment: .center, spacing: DesignTokens.spaceS) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(store.L("Khóa thiết lập thủ công", "Manual setup secret"))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                Text(setup.manualSecret)
                                    .font(.caption.monospaced())
                                    .textSelection(.enabled)
                            }
                            Spacer()
                            Button {
                                UIPasteboard.general.string = setup.manualSecret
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
                    }

                    Section(store.L("Xác nhận mã 6 số", "Confirm 6-digit code")) {
                        TextField("123456", text: $setup2FAConfirmCode)
                            .keyboardType(.numberPad)

                        if let twoFASheetError {
                            Text(twoFASheetError).foregroundStyle(.orange)
                        }

                        Button(store.L("Kích hoạt 2FA", "Enable 2FA")) {
                            Task {
                                let res = await store.confirmCloud2FASetup(code: setup2FAConfirmCode)
                                switch res {
                                case .success(let codes):
                                    setup2FARecoveryCodes = codes
                                    twoFASheetError = nil
                                case .failure(let error):
                                    twoFASheetError = error.localizedDescription
                                }
                            }
                        }
                        .disabled(setup2FAConfirmCode.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
            }
            .navigationTitle(store.L("Thiết lập 2FA", "Set Up 2FA"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(setup2FARecoveryCodes != nil ? store.L("Hoàn tất", "Done") : store.L("Đóng", "Close")) {
                        show2FASetupSheet = false
                    }
                }
            }
        }
    }

    private var iosDisable2FASheet: some View {
        NavigationStack {
            Form {
                Section {
                    Text(store.L(
                        "Nhập mã 6 số hiện tại hoặc một mã khôi phục để tắt 2FA.",
                        "Enter your current 6-digit TOTP code or a recovery code to disable 2FA."
                    ))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)

                    TextField(store.L("Mã 2FA / Mã khôi phục", "2FA / Recovery Code"), text: $disable2FACode)
                        .textInputAutocapitalization(.characters)
                        .autocorrectionDisabled()

                    if let twoFASheetError {
                        Text(twoFASheetError).foregroundStyle(.orange)
                    }

                    Button(store.L("Xác nhận tắt 2FA", "Disable 2FA"), role: .destructive) {
                        Task {
                            let err = await store.disableCloud2FA(code: disable2FACode)
                            twoFASheetError = err
                            if err == nil {
                                cloudIsError = false
                                cloudFeedback = store.cloudStatusMessage
                                showDisable2FASheet = false
                            }
                        }
                    }
                    .disabled(disable2FACode.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .navigationTitle(store.L("Tắt 2FA", "Disable 2FA"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(store.L("Hủy", "Cancel")) { showDisable2FASheet = false }
                }
            }
        }
    }

    // MARK: - Standard Preset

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

    // MARK: - Gamify Preset

    private var gamifyPresetForm: some View {
        Form {
            Section(store.L("Ngưỡng qua môn", "Passing Threshold")) {
                HStack {
                    Text(store.L("Ngưỡng EXP qua môn", "Passing EXP threshold"))
                    Spacer()
                    NumericDraftField(
                        placeholder: "50",
                        value: gamifyDraft.passingXP,
                        minValue: 0.1,
                        maxValue: Course.maxXPValue,
                        accessibilityLabel: store.L("Ngưỡng EXP qua môn", "Passing EXP threshold")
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
                            compactTierInput(store.L("EXP từ", "EXP from"), value: tier.minXP, max: Course.maxXPValue) {
                                tier.minXP = $0 ?? 0
                                presetSavedText = nil
                            }
                            compactTierInput(store.L("EXP đến", "EXP to"), placeholder: "∞", value: tier.maxXP, max: Course.maxXPValue) {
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
                .font(.caption)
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
