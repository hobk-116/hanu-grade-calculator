import SwiftUI
import UniformTypeIdentifiers
import UIKit
import OSLog
import GradeCalculatorCore

// MARK: - Biểu mẫu Kỳ học

struct IOSSemesterFormSheet: View {
    @Environment(\.dismiss) private var dismiss

    let semester: Semester?
    let onSave: (String, String, Date?, Date?) -> Void

    @State private var name = ""
    @State private var academicYear = ""
    @State private var hasStartDate = false
    @State private var hasEndDate = false
    @State private var startDate = Date()
    @State private var endDate = Date()

    var body: some View {
        NavigationStack {
            Form {
                Section("Thông tin kỳ học") {
                    TextField("Tên kỳ học (vd: Spring 2027)", text: $name)
                    TextField("Năm học (vd: 2026-2027)", text: $academicYear)
                    Toggle("Có ngày bắt đầu", isOn: $hasStartDate)
                    if hasStartDate {
                        DatePicker("Ngày bắt đầu", selection: $startDate, displayedComponents: .date)
                            .onChange(of: startDate) { _, value in
                                if endDate < value { endDate = value }
                            }
                    }
                    Toggle("Có ngày kết thúc", isOn: $hasEndDate)
                    if hasEndDate {
                        DatePicker("Ngày kết thúc", selection: $endDate, in: (hasStartDate ? startDate : .distantPast)..., displayedComponents: .date)
                    }
                }
            }
            .navigationTitle(semester == nil ? "Kỳ học mới" : "Sửa kỳ học")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Hủy") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(semester == nil ? "Tạo" : "Lưu") {
                        onSave(name, academicYear, hasStartDate ? startDate : nil, hasEndDate ? endDate : nil)
                        dismiss()
                    }
                    .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .onAppear {
                if let semester {
                    name = semester.name
                    academicYear = semester.academicYear
                    hasStartDate = semester.startDate != nil
                    hasEndDate = semester.endDate != nil
                    startDate = semester.startDate ?? semester.endDate ?? Date()
                    endDate = max(startDate, semester.endDate ?? startDate)
                }
            }
        }
    }
}

// MARK: - Biểu mẫu Lớp học

struct IOSCourseFormPayload {
    let semesterID: UUID
    let name: String
    let code: String
    let group: String
    let subGroup: String
    let credits: Int?
    let hasLecture: Bool
    let hasPractice: Bool
    let lectureLecturer: String
    let lectureRoom: String
    let practiceLecturer: String
    let practiceRoom: String
    let mode: GradingMode
    let customComponents: [GradeComponent]?
}

struct IOSCourseFormSheet: View {
    @Environment(\.dismiss) private var dismiss

    let semesters: [Semester]
    let initialSemesterID: UUID
    let editingCourse: Course?
    let standardPreset: StandardPreset
    let onSave: (IOSCourseFormPayload) -> Void

    @State private var selectedSemesterID: UUID
    @State private var name = ""
    @State private var code = ""
    @State private var group = ""
    @State private var subGroup = ""
    @State private var credits: Int? = nil
    @State private var hasLecture = true
    @State private var hasPractice = false
    @State private var lectureLecturer = ""
    @State private var lectureRoom = ""
    @State private var practiceLecturer = ""
    @State private var practiceRoom = ""
    @State private var mode: GradingMode = .standard
    @State private var customComponents: [GradeComponent] = []
    @State private var fieldErrors: [UUID: String] = [:]

    init(
        semesters: [Semester],
        initialSemesterID: UUID,
        editingCourse: Course?,
        standardPreset: StandardPreset,
        onSave: @escaping (IOSCourseFormPayload) -> Void
    ) {
        self.semesters = semesters
        self.initialSemesterID = initialSemesterID
        self.editingCourse = editingCourse
        self.standardPreset = standardPreset
        self.onSave = onSave
        _selectedSemesterID = State(initialValue: initialSemesterID)
    }

    private var customTotalWeight: Double {
        customComponents.reduce(0) { $0 + max(0, $1.weightPercent ?? 0) }
    }

    var body: some View {
        NavigationStack {
            Form {
                if editingCourse == nil && semesters.count > 1 {
                    Section("Kỳ học") {
                        Picker("Kỳ học", selection: $selectedSemesterID) {
                            ForEach(semesters) { semester in
                                Text(semester.name).tag(semester.id)
                            }
                        }
                    }
                }

                Section("Thông tin môn học") {
                    TextField("Tên môn học (bắt buộc)", text: $name)
                    TextField("Mã môn học (vd: INT3306)", text: $code)
                    HStack {
                        Text("Số tín chỉ")
                        Spacer()
                        OptionalIntDraftField(
                            placeholder: "3",
                            value: credits,
                            minValue: 1,
                            maxValue: 20,
                            accessibilityLabel: "Số tín chỉ"
                        ) { newCredits in
                            credits = newCredits
                        }
                        .frame(width: 80)
                    }
                    HStack(spacing: 12) {
                        TextField("Nhóm", text: $group)
                        Divider()
                        TextField("Tổ", text: $subGroup)
                    }
                }

                Section("Hình thức lớp") {
                    Toggle("Lớp lí thuyết", isOn: $hasLecture)
                    if hasLecture {
                        TextField("Giảng viên lí thuyết", text: $lectureLecturer)
                        TextField("Phòng học lí thuyết", text: $lectureRoom)
                    }

                    Toggle("Lớp thực hành", isOn: $hasPractice)
                    if hasPractice {
                        TextField("Giảng viên thực hành", text: $practiceLecturer)
                        TextField("Phòng học thực hành", text: $practiceRoom)
                    }
                }

                Section("Chế độ tính điểm") {
                    Picker("Chế độ", selection: $mode) {
                        ForEach(GradingMode.allCases) { item in
                            Text(item.displayName).tag(item)
                        }
                    }
                    .pickerStyle(.segmented)
                }

                if mode == .custom {
                    Section {
                        ForEach($customComponents) { $item in
                            let idx = customComponents.firstIndex(where: { $0.id == item.id })
                            let count = customComponents.count
                            HStack(spacing: 8) {
                                VStack(spacing: 2) {
                                    Button {
                                        if let idx, idx > 0 {
                                            customComponents.swapAt(idx, idx - 1)
                                        }
                                    } label: {
                                        Image(systemName: "chevron.up")
                                            .font(.caption2.weight(.semibold))
                                            .frame(width: 24, height: 18)
                                    }
                                    .buttonStyle(.borderless)
                                    .foregroundStyle((idx ?? 0) > 0 ? Color.secondary : Color.gray.opacity(0.35))
                                    .disabled((idx ?? 0) <= 0)
                                    .accessibilityLabel("Đưa \(item.name) lên trên")

                                    Button {
                                        if let idx, idx < count - 1 {
                                            customComponents.swapAt(idx, idx + 1)
                                        }
                                    } label: {
                                        Image(systemName: "chevron.down")
                                            .font(.caption2.weight(.semibold))
                                            .frame(width: 24, height: 18)
                                    }
                                    .buttonStyle(.borderless)
                                    .foregroundStyle((idx ?? count) < count - 1 ? Color.secondary : Color.gray.opacity(0.35))
                                    .disabled((idx ?? count) >= count - 1)
                                    .accessibilityLabel("Đưa \(item.name) xuống dưới")
                                }

                                TextField("Tên đầu điểm", text: $item.name)
                                NumericDraftField(
                                    placeholder: item.weightPlaceholder ?? "0",
                                    value: item.weightPercent,
                                    minValue: 0,
                                    maxValue: 100,
                                    accessibilityLabel: "Trọng số \(item.name)",
                                    onValidationChange: { err in
                                        if let err { fieldErrors[item.id] = err }
                                        else { fieldErrors.removeValue(forKey: item.id) }
                                    }
                                ) { newWeight in
                                    item.weightPercent = newWeight
                                }
                                .frame(width: 68)
                                Text("%").foregroundStyle(.secondary)

                                Button(role: .destructive) {
                                    guard customComponents.count > 1 else { return }
                                    fieldErrors.removeValue(forKey: item.id)
                                    customComponents.removeAll { $0.id == item.id }
                                } label: {
                                    Image(systemName: "trash")
                                        .foregroundStyle(customComponents.count > 1 ? Color.red : Color.gray.opacity(0.35))
                                }
                                .buttonStyle(.borderless)
                                .disabled(customComponents.count <= 1)
                                .accessibilityLabel("Xóa \(item.name)")
                            }
                        }
                        .onDelete { offsets in
                            guard customComponents.count > offsets.count else { return }
                            for index in offsets {
                                fieldErrors.removeValue(forKey: customComponents[index].id)
                            }
                            customComponents.remove(atOffsets: offsets)
                        }
                        .onMove { source, destination in
                            customComponents.move(fromOffsets: source, toOffset: destination)
                        }

                        Button {
                            customComponents.append(
                                GradeComponent(name: "Đầu điểm mới", weightPercent: nil, weightPlaceholder: "0")
                            )
                        } label: {
                            Label("Thêm đầu điểm", systemImage: "plus")
                        }
                    } header: {
                        HStack {
                            Text("Đầu điểm Custom")
                            Spacer()
                            let diff = 100.0 - customTotalWeight
                            Text(abs(diff) < 0.001 ? "Tổng 100%" : "Tổng \(GradeFormatter.formatScore(customTotalWeight))%")
                                .monospacedDigit()
                                .foregroundStyle(abs(diff) < 0.001 ? Color.green : Color.orange)
                        }
                    } footer: {
                        if let error = fieldErrors.values.first {
                            Text(error).foregroundStyle(.red)
                        }
                    }
                }
            }
            .navigationTitle(editingCourse == nil ? "Lớp học mới" : "Sửa thông tin lớp")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Hủy") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(editingCourse == nil ? "Thêm" : "Lưu") {
                        onSave(
                            IOSCourseFormPayload(
                                semesterID: selectedSemesterID,
                                name: name,
                                code: code,
                                group: group,
                                subGroup: subGroup,
                                credits: credits,
                                hasLecture: hasLecture,
                                hasPractice: hasPractice,
                                lectureLecturer: lectureLecturer,
                                lectureRoom: lectureRoom,
                                practiceLecturer: practiceLecturer,
                                practiceRoom: practiceRoom,
                                mode: mode,
                                customComponents: mode == .custom ? customComponents : nil
                            )
                        )
                        dismiss()
                    }
                    .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || (mode == .custom && !fieldErrors.isEmpty))
                }
            }
            .onAppear {
                if let editingCourse {
                    name = editingCourse.name
                    code = editingCourse.code
                    group = editingCourse.group
                    subGroup = editingCourse.subGroup
                    credits = editingCourse.credits
                    hasLecture = editingCourse.hasLecture
                    hasPractice = editingCourse.hasPractice
                    lectureLecturer = editingCourse.lectureLecturer
                    lectureRoom = editingCourse.lectureRoom
                    practiceLecturer = editingCourse.practiceLecturer
                    practiceRoom = editingCourse.practiceRoom
                    mode = editingCourse.mode
                    customComponents = editingCourse.components.isEmpty
                        ? standardPreset.makeCustomComponents()
                        : editingCourse.components
                } else {
                    customComponents = standardPreset.makeCustomComponents()
                }
            }
        }
    }
}

// MARK: - Màn hình Cài đặt (Đồng bộ iCloud Drive + Preset Mặc định & Gamify)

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
    @State private var gistIDInput = ""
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
                Picker("Mục cài đặt", selection: $selectedSection) {
                    Text("Đồng bộ").tag(0)
                    Text("Mặc định").tag(1)
                    Text("Gamify").tag(2)
                    Text("Cập nhật").tag(3)
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, DesignTokens.spaceM)
                .padding(.vertical, DesignTokens.spaceS)

                switch selectedSection {
                case 0: syncSettingsForm
                case 1: standardPresetForm
                case 2: gamifyPresetForm
                default: IOSUpdateSettingsForm(updateChecker: updateChecker)
                }
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle("Cài đặt")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    if !isEmbeddedInTab {
                        Button("Xong") { dismiss() }
                    }
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Xong") {
                        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                    }
                    .fontWeight(.semibold)
                }
            }
            .confirmationDialog(
                "Ngắt thư mục đồng bộ?",
                isPresented: $confirmDisconnect,
                titleVisibility: .visible
            ) {
                Button("Giữ bản mới nhất trên iPhone") {
                    let err = store.disconnectSyncedFolder(copySyncedDataToLocal: true)
                    syncIsError = err != nil
                    syncFeedback = err ?? store.syncStatusMessage
                }
                Button("Quay về dữ liệu cục bộ trước đó") {
                    let err = store.disconnectSyncedFolder(copySyncedDataToLocal: false)
                    syncIsError = err != nil
                    syncFeedback = err ?? store.syncStatusMessage
                    standardDraft = store.data.standardPreset
                    gamifyDraft = store.data.gamifyPreset
                }
                Button("Hủy", role: .cancel) {}
            } message: {
                Text("Tệp trên iCloud Drive không bị xóa; ứng dụng chỉ chuyển sang lưu cục bộ trên iPhone.")
            }
            .confirmationDialog(
                "Ngắt đồng bộ GitHub Gist?",
                isPresented: $confirmDisconnectGist,
                titleVisibility: .visible
            ) {
                Button("Ngắt kết nối và xóa token khỏi máy", role: .destructive) {
                    store.disconnectGistSync()
                    gistTokenInput = ""
                    gistIDInput = ""
                    gistIsError = false
                    gistFeedback = store.gistStatusMessage
                }
                Button("Hủy", role: .cancel) {}
            } message: {
                Text("Dữ liệu trên iPhone và Secret Gist trên GitHub đều được giữ nguyên.")
            }
    }

    private var syncSettingsForm: some View {
        Form {
            Section {
                HStack(spacing: 12) {
                    Image(systemName: store.isGistSyncConfigured ? "icloud.fill" : "bolt.horizontal.icloud")
                        .font(.title3)
                        .foregroundStyle(store.isGistSyncConfigured ? Color.accentColor : Color.secondary)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(store.isGistSyncConfigured ? "Đã bật đồng bộ GitHub Gist" : "Đồng bộ tự động qua GitHub Gist")
                            .font(.subheadline.weight(.semibold))
                        Text(store.data.briefSummary)
                            .font(.caption)
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                        if let syncedAt = store.gistLastSyncedAt {
                            Text("Đồng bộ lúc \(syncedAt.formatted(date: .abbreviated, time: .shortened))")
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
                        Button("Sao chép") {
                            UIPasteboard.general.string = store.gistID
                            gistIsError = false
                            gistFeedback = "Đã sao chép Gist ID."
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
                        Label("Đồng bộ GitHub Gist ngay", systemImage: "arrow.triangle.2.circlepath")
                    }
                    .disabled(store.isGistSyncing)

                    Button(role: .destructive) {
                        confirmDisconnectGist = true
                    } label: {
                        Label("Ngắt kết nối GitHub Gist", systemImage: "icloud.slash")
                    }
                    .disabled(store.isGistSyncing)
                } else {
                    SecureField("GitHub Token (chỉ cần quyền gist)", text: $gistTokenInput)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()

                    TextField("Gist ID (để trống để tự tìm hoặc tạo mới)", text: $gistIDInput)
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
                        Label("Kết nối & Đồng bộ ngay", systemImage: "arrow.triangle.2.circlepath.circle.fill")
                    }
                    .disabled(store.isGistSyncing || gistTokenInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                    if let tokenURL = URL(string: "https://github.com/settings/tokens/new?scopes=gist&description=Grade%20Calculator%20Sync") {
                        Link(destination: tokenURL) {
                            Label("Mở trang tạo GitHub Token (quyền gist)", systemImage: "safari")
                        }
                    }
                }

                if let msg = gistFeedback ?? store.gistStatusMessage {
                    Label(msg, systemImage: gistIsError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                        .font(.caption)
                        .foregroundStyle(gistIsError ? Color.orange : Color.green)
                }
            } header: {
                Text("Đồng bộ tự động (GitHub Secret Gist)")
            } footer: {
                Text("Hoạt động với mọi chứng chỉ ký IPA. Chỉ cần tạo 1 token có duy nhất quyền gist rồi nhập cùng token đó trên Mac và iPhone; dữ liệu lưu trong Secret Gist tách biệt hoàn toàn khỏi mọi repo, token lưu an toàn trong Keychain.")
            }

            Section {
                Button {
                    presentJSONImportPicker()
                } label: {
                    Label("Nhập từ tệp store.json", systemImage: "doc.badge.plus")
                }
                .disabled(isSyncBusy)

                Button {
                    presentJSONExportPicker()
                } label: {
                    Label("Xuất store.json ra Files / iCloud Drive", systemImage: "square.and.arrow.up")
                }
                .disabled(isSyncBusy)
            } header: {
                Text("Nhập / Xuất tệp thủ công")
            }

            Section {
                HStack(spacing: 12) {
                    Image(systemName: store.storageMode.isSynced ? "folder.fill" : "internaldrive")
                        .font(.title3)
                        .foregroundStyle(store.storageMode.isSynced ? Color.accentColor : Color.secondary)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(store.storageMode.isSynced ? "Thư mục đồng bộ: \(store.storageMode.displayName)" : "Lưu cục bộ trên iPhone")
                            .font(.subheadline.weight(.semibold))
                        if let syncedAt = store.lastSyncedAt {
                            Text("Cập nhật lúc \(syncedAt.formatted(date: .abbreviated, time: .shortened))")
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
                        store.storageMode.isSynced ? "Đổi thư mục iCloud Drive" : "Chọn thư mục trên iCloud Drive",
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
                            syncFeedback = reloaded ? "Đã nạp bản dữ liệu mới nhất." : "Dữ liệu trên iPhone đã là bản mới nhất."
                            standardDraft = store.data.standardPreset
                            gamifyDraft = store.data.gamifyPreset
                        }
                    } label: {
                        Label("Nạp lại từ thư mục ngay", systemImage: "arrow.clockwise")
                    }
                    .disabled(isSyncBusy)

                    Button(role: .destructive) {
                        confirmDisconnect = true
                    } label: {
                        Label("Ngắt thư mục đồng bộ", systemImage: "folder.badge.minus")
                    }
                    .disabled(isSyncBusy)
                }
            } header: {
                Text("Thư mục iCloud Drive (cần bản ký Xcode)")
            }

            if let conflict = store.pendingSyncConflict {
                Section("Phát hiện hai bản dữ liệu khác nhau") {
                    Text("Trên iPhone: \(conflict.localSummary).\nTrong \"\(conflict.folderName)\": \(conflict.remoteSummary).")
                        .font(.subheadline)
                    Button("Gộp dữ liệu hai bên (khuyên dùng)") {
                        applyConflict(.mergeBoth)
                    }
                    Button("Dùng dữ liệu từ \(conflict.folderName)") {
                        applyConflict(.useRemote)
                    }
                    Button("Ghi dữ liệu iPhone lên \(conflict.folderName)") {
                        applyConflict(.overwriteRemoteWithLocal)
                    }
                    Button("Hủy", role: .cancel) {
                        store.cancelPendingSyncConflict()
                    }
                }
            }

            if isSyncBusy {
                Section {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text("Đang xử lý tệp dữ liệu…")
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
                Section("Chẩn đoán trình chọn tệp") {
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
                        ? "Đã nhận thư mục và hoàn tất kết nối đồng bộ."
                        : "Đã nhận thư mục nhưng lỗi khi kết nối: \(err ?? "")"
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
                        ? "Đã nhận bản sao tệp JSON và nhập dữ liệu thành công."
                        : "Đã nhận tệp JSON nhưng lỗi khi nhập: \(err ?? "")"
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
                    syncFeedback = "Đã xuất tệp store.json thành công."
                    diagnosticNote = "Đã xuất store.json (bản sao) thành công."
                }
            )
        } catch {
            syncIsError = true
            syncFeedback = "Không thể tạo tệp xuất: \(error.localizedDescription)"
        }
    }

    private func applyConflict(_ resolution: SyncConflictResolution) {
        let err = store.resolvePendingSyncConflict(resolution)
        syncIsError = err != nil
        syncFeedback = err ?? store.syncStatusMessage
        standardDraft = store.data.standardPreset
        gamifyDraft = store.data.gamifyPreset
    }

    private var standardPresetForm: some View {
        Form {
            Section("Ngưỡng điểm") {
                HStack {
                    Text("Điểm qua môn")
                    Spacer()
                    NumericDraftField(
                        placeholder: "5",
                        value: standardDraft.passingScore,
                        minValue: 0.1,
                        maxValue: 10,
                        accessibilityLabel: "Điểm qua môn"
                    ) { value in
                        if let value {
                            standardDraft.passingScore = value
                            presetSavedText = nil
                        }
                    }
                    .frame(width: 84)
                }

                HStack {
                    Text("Điểm đạt A")
                    Spacer()
                    NumericDraftField(
                        placeholder: "8.5",
                        value: standardDraft.gradeATargetScore,
                        minValue: 0.1,
                        maxValue: 10,
                        accessibilityLabel: "Điểm đạt A"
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
                    let idx = standardDraft.components.firstIndex(where: { $0.id == item.id })
                    let count = standardDraft.components.count
                    HStack(spacing: 8) {
                        VStack(spacing: 2) {
                            Button {
                                if let idx, idx > 0 {
                                    standardDraft.components.swapAt(idx, idx - 1)
                                    presetSavedText = nil
                                }
                            } label: {
                                Image(systemName: "chevron.up")
                                    .font(.caption2.weight(.semibold))
                                    .frame(width: 24, height: 18)
                            }
                            .buttonStyle(.borderless)
                            .foregroundStyle((idx ?? 0) > 0 ? Color.secondary : Color.gray.opacity(0.35))
                            .disabled((idx ?? 0) <= 0)
                            .accessibilityLabel("Đưa \(item.name) lên trên")

                            Button {
                                if let idx, idx < count - 1 {
                                    standardDraft.components.swapAt(idx, idx + 1)
                                    presetSavedText = nil
                                }
                            } label: {
                                Image(systemName: "chevron.down")
                                    .font(.caption2.weight(.semibold))
                                    .frame(width: 24, height: 18)
                            }
                            .buttonStyle(.borderless)
                            .foregroundStyle((idx ?? count) < count - 1 ? Color.secondary : Color.gray.opacity(0.35))
                            .disabled((idx ?? count) >= count - 1)
                            .accessibilityLabel("Đưa \(item.name) xuống dưới")
                        }

                        TextField("Tên đầu điểm", text: $item.name)
                            .onChange(of: item.name) { _, _ in presetSavedText = nil }
                        NumericDraftField(
                            placeholder: "0",
                            value: item.weightPercent,
                            minValue: 0,
                            maxValue: 100,
                            accessibilityLabel: "Tỷ lệ \(item.name)"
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
                        .accessibilityLabel("Xóa \(item.name)")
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
                    standardDraft.components.append(PresetComponentTemplate(name: "Đầu điểm mới", weightPercent: 0))
                    presetSavedText = nil
                } label: {
                    Label("Thêm đầu điểm", systemImage: "plus")
                }
            } header: {
                HStack {
                    Text("Đầu điểm mặc định")
                    Spacer()
                    Text("Tổng: \(GradeFormatter.formatScore(standardDraft.totalWeight))%")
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
                HStack(spacing: 12) {
                    Button("Hủy") {
                        standardDraft = store.data.standardPreset
                        presetError = nil
                        presetSavedText = nil
                    }
                    .buttonStyle(.bordered)
                    .disabled(standardDraft == store.data.standardPreset)

                    Spacer()

                    Button("Lưu Preset") {
                        if let error = store.updateStandardPreset(standardDraft) {
                            presetError = error
                            presetSavedText = nil
                        } else {
                            presetError = nil
                            presetSavedText = "Đã lưu Preset Mặc định."
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(standardDraft == store.data.standardPreset)
                }

                Button("Khôi phục gốc (10 / 30 / 60)") {
                    standardDraft = .defaultPreset
                    presetError = nil
                    presetSavedText = nil
                }
            }
        }
    }

    private var gamifyPresetForm: some View {
        Form {
            Section("Ngưỡng qua môn") {
                HStack {
                    Text("Ngưỡng XP qua môn")
                    Spacer()
                    NumericDraftField(
                        placeholder: "50",
                        value: gamifyDraft.passingXP,
                        minValue: 0.1,
                        maxValue: Course.maxXPValue,
                        accessibilityLabel: "Ngưỡng XP qua môn"
                    ) { newXP in
                        if let newXP {
                            gamifyDraft.passingXP = newXP
                            presetSavedText = nil
                        }
                    }
                    .frame(width: 90)
                }
            }

            Section("Các bậc hạng Gamify") {
                ForEach($gamifyDraft.tiers) { $tier in
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 10) {
                            TextField("Tên hạng", text: $tier.title)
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

                        HStack(spacing: 8) {
                            compactTierInput("XP từ", value: tier.minXP, max: Course.maxXPValue) {
                                tier.minXP = $0 ?? 0
                                presetSavedText = nil
                            }
                            compactTierInput("XP đến", placeholder: "∞", value: tier.maxXP, max: Course.maxXPValue) {
                                tier.maxXP = $0
                                presetSavedText = nil
                            }
                            compactTierInput("Điểm từ", value: tier.minGrade, max: 10) {
                                tier.minGrade = $0 ?? 0
                                presetSavedText = nil
                            }
                            compactTierInput("Điểm đến", value: tier.maxGrade, max: 10) {
                                tier.maxGrade = $0 ?? 10
                                presetSavedText = nil
                            }
                        }
                    }
                    .padding(.vertical, 4)
                }
                .onDelete { offsets in
                    guard gamifyDraft.tiers.count > offsets.count else { return }
                    gamifyDraft.tiers.remove(atOffsets: offsets)
                    presetSavedText = nil
                }

                Button {
                    addNewGamifyTier()
                } label: {
                    Label("Thêm hạng", systemImage: "plus")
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
                HStack(spacing: 12) {
                    Button("Hủy") {
                        gamifyDraft = store.data.gamifyPreset
                        presetError = nil
                        presetSavedText = nil
                    }
                    .buttonStyle(.bordered)
                    .disabled(gamifyDraft == store.data.gamifyPreset)

                    Spacer()

                    Button("Lưu Preset") {
                        if let error = store.updateGamifyPreset(gamifyDraft) {
                            presetError = error
                            presetSavedText = nil
                        } else {
                            presetError = nil
                            presetSavedText = "Đã lưu Preset Gamify."
                            gamifyDraft = store.data.gamifyPreset
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(gamifyDraft == store.data.gamifyPreset)
                }

                Button("Khôi phục bảng gốc") {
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

    private func addNewGamifyTier() {
        var sorted = gamifyDraft.tiers.sorted { $0.minXP < $1.minXP }
        if var last = sorted.popLast() {
            let cappedMaxXP = last.maxXP ?? min(Course.maxXPValue - 1, last.minXP + 19)
            last.maxXP = cappedMaxXP
            sorted.append(last)

            sorted.append(
                GamifyTierConfig(
                    title: "Bậc mới",
                    minXP: min(Course.maxXPValue, cappedMaxXP + 1),
                    maxXP: nil,
                    minGrade: min(10.0, last.maxGrade),
                    maxGrade: 10.0,
                    colorHex: "#6366F1"
                )
            )
            gamifyDraft.tiers = sorted
        } else {
            gamifyDraft.tiers = [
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
        presetError = nil
        presetSavedText = nil
    }
}

@MainActor
private final class IOSDocumentPickerPresenter: NSObject, UIDocumentPickerDelegate {
    private static let logger = Logger(
        subsystem: Bundle.main.bundleIdentifier ?? "com.local.gradecalculator.ios",
        category: "DocumentPicker"
    )

    private var onPick: ((URL) -> Void)?
    private var onTrace: ((String) -> Void)?
    private var activePicker: UIDocumentPickerViewController?

    func present(
        contentTypes: [UTType],
        asCopy: Bool,
        onTrace: @escaping (String) -> Void,
        onPick: @escaping (URL) -> Void
    ) {
        guard let presenter = Self.topViewController() else {
            let msg = "Không tìm thấy màn hình gốc để mở trình chọn tệp."
            Self.logger.error("PICKER_NO_PRESENTER")
            onTrace(msg)
            return
        }

        self.onPick = onPick
        self.onTrace = onTrace

        let picker = UIDocumentPickerViewController(forOpeningContentTypes: contentTypes, asCopy: asCopy)
        picker.allowsMultipleSelection = false
        picker.shouldShowFileExtensions = true
        picker.modalPresentationStyle = .fullScreen
        picker.delegate = self
        self.activePicker = picker

        let modeLabel = asCopy ? "tệp JSON (bản sao)" : "thư mục (tại chỗ)"
        Self.logger.notice("PICKER_PRESENT mode=\(modeLabel, privacy: .public)")
        onTrace("Đã mở trình chọn \(modeLabel). Đang chờ hệ điều hành trả kết quả…")

        presenter.present(picker, animated: true)
    }

    func presentExport(
        fileURL: URL,
        onTrace: @escaping (String) -> Void,
        onComplete: @escaping () -> Void
    ) {
        guard let presenter = Self.topViewController() else {
            onTrace("Không tìm thấy màn hình gốc để mở trình xuất tệp.")
            return
        }

        self.onPick = { _ in onComplete() }
        self.onTrace = onTrace

        let picker = UIDocumentPickerViewController(forExporting: [fileURL], asCopy: true)
        picker.modalPresentationStyle = .fullScreen
        picker.delegate = self
        self.activePicker = picker

        Self.logger.notice("PICKER_PRESENT_EXPORT")
        onTrace("Đã mở trình xuất tệp store.json. Hãy chọn nơi lưu (vd: iCloud Drive/Grade Calculator).")
        presenter.present(picker, animated: true)
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        Self.logger.notice("PICKER_DID_PICK count=\(urls.count)")
        let callback = onPick
        let trace = onTrace
        onPick = nil
        onTrace = nil
        activePicker = nil

        guard let pickedURL = urls.first else {
            trace?("Hệ điều hành trả về danh sách chọn rỗng.")
            return
        }
        trace?("Hệ điều hành đã trả kết quả chọn (1 mục). Đang xử lý dữ liệu…")
        callback?(pickedURL)
    }

    func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
        Self.logger.notice("PICKER_CANCELLED")
        onTrace?("Đã hủy trình chọn tệp (callback hủy hoạt động bình thường).")
        onPick = nil
        onTrace = nil
        activePicker = nil
    }

    private static func topViewController() -> UIViewController? {
        let activeScene = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first(where: { $0.activationState == .foregroundActive })
            ?? UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first

        let keyWindow = activeScene?.windows.first(where: \.isKeyWindow)
            ?? activeScene?.windows.first

        guard var top = keyWindow?.rootViewController else { return nil }
        while let presented = top.presentedViewController, !presented.isBeingDismissed {
            top = presented
        }
        return top
    }
}
