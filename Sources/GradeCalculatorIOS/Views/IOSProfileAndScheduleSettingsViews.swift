import SwiftUI
import UniformTypeIdentifiers
import GradeCalculatorCore
import GradeCalculatorSymbols

struct IOSStudentProfileSettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @Bindable var store: GradeStore
    var isPresentedInSheet: Bool = false
    var isEmbeddedInSettingsPane: Bool = false

    @State private var fullName: String
    @State private var studentID: String
    @State private var className: String
    @State private var defaultTrackID: String?
    @State private var savedBanner = false

    init(store: GradeStore, isPresentedInSheet: Bool = false, isEmbeddedInSettingsPane: Bool = false) {
        self.store = store
        self.isPresentedInSheet = isPresentedInSheet
        self.isEmbeddedInSettingsPane = isEmbeddedInSettingsPane
        let profile = store.data.studentProfile
        _fullName = State(initialValue: profile.fullName)
        _studentID = State(initialValue: profile.studentID)
        _className = State(initialValue: profile.className)
        _defaultTrackID = State(initialValue: profile.defaultDepartmentTrackID)
    }

    var body: some View {
        profileForm
            .modifier(IOSEmbeddedSettingsTitleModifier(
                title: store.L("Hồ sơ sinh viên", "Student Profile"),
                isEmbedded: isEmbeddedInSettingsPane
            ))
            .toolbar {
                if isPresentedInSheet {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(store.L("Đóng", "Close")) { dismiss() }
                    }
                }
            }
    }

    private var profileForm: some View {
        Form {
            Section(store.L("Thông tin sinh viên", "Student Information")) {
                TextField(store.L("Họ và tên", "Full Name"), text: $fullName)
                TextField(store.L("Mã sinh viên", "Student ID"), text: $studentID)
                TextField(store.L("Lớp hành chính", "Class"), text: $className)
            }

            Section(store.L("Hệ thời gian biểu mặc định", "Default Shift Track")) {
                Picker(store.L("Khoa / Hệ ca học", "Department Track"), selection: $defaultTrackID) {
                    Text(store.L("Chưa chọn", "Not Set")).tag(Optional<String>.none)
                    ForEach(store.data.shiftSchedules) { track in
                        Text(track.name).tag(Optional(track.id))
                    }
                }
            }

            Section {
                Button(store.L("Lưu hồ sơ", "Save Profile")) {
                    store.updateStudentProfile(StudentProfile(
                        fullName: fullName,
                        studentID: studentID,
                        className: className,
                        defaultDepartmentTrackID: defaultTrackID,
                        updatedAt: Date()
                    ))
                    savedBanner = true
                    if isPresentedInSheet { dismiss() }
                }
                .frame(maxWidth: .infinity)
            }

            if savedBanner {
                Section {
                    Label(store.L("Đã lưu hồ sơ sinh viên.", "Student profile saved."), systemImage: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                }
            }
        }
    }
}

private struct IOSEmbeddedSettingsTitleModifier: ViewModifier {
    let title: String
    let isEmbedded: Bool

    @ViewBuilder
    func body(content: Content) -> some View {
        if isEmbedded {
            content
        } else {
            content
                .navigationTitle(title)
                .navigationBarTitleDisplayMode(.inline)
        }
    }
}

struct IOSShiftScheduleSettingsView: View {
    @Bindable var store: GradeStore
    var isEmbeddedInSettingsPane: Bool = false
    @State private var draftTracks: [DepartmentShiftTrack]
    @State private var selectedTrackID: String
    @State private var savedBanner = false

    init(store: GradeStore, isEmbeddedInSettingsPane: Bool = false) {
        self.store = store
        self.isEmbeddedInSettingsPane = isEmbeddedInSettingsPane
        let tracks = store.data.shiftSchedules
        _draftTracks = State(initialValue: tracks)
        _selectedTrackID = State(initialValue: tracks.first?.id ?? DepartmentShiftTrack.fit25ID)
    }

    private var selectedTrackIndex: Int? {
        draftTracks.firstIndex(where: { $0.id == selectedTrackID })
    }

    var body: some View {
        Form {
            Section(store.L("Chọn hệ đào tạo", "Department Track")) {
                Picker(store.L("Hệ ca học", "Track"), selection: $selectedTrackID) {
                    ForEach(draftTracks) { track in
                        Text(track.name).tag(track.id)
                    }
                }
            }

            if let trackIdx = selectedTrackIndex {
                Section(store.L("Khung giờ Ca 1 đến Ca 7", "Shifts 1 to 7")) {
                    ForEach(1...7, id: \.self) { num in
                        let hasSlot = draftTracks[trackIdx].slots.contains { $0.shiftNumber == num }
                        VStack(alignment: .leading, spacing: 6) {
                            Toggle("Ca \(num)", isOn: Binding(
                                get: { hasSlot },
                                set: { enabled in
                                    if enabled {
                                        draftTracks[trackIdx].slots.append(
                                            ShiftSlotTime(shiftNumber: num, startHour: 7, startMinute: 0, endHour: 9, endMinute: 0)
                                        )
                                        draftTracks[trackIdx].slots.sort { $0.shiftNumber < $1.shiftNumber }
                                    } else {
                                        draftTracks[trackIdx].slots.removeAll { $0.shiftNumber == num }
                                    }
                                    savedBanner = false
                                }
                            ))

                            if let slotIdx = draftTracks[trackIdx].slots.firstIndex(where: { $0.shiftNumber == num }) {
                                HStack {
                                    DatePicker(
                                        store.L("Từ", "From"),
                                        selection: timeBinding(trackIndex: trackIdx, slotIndex: slotIdx, isStart: true),
                                        displayedComponents: .hourAndMinute
                                    )
                                    .labelsHidden()
                                    Text("–")
                                    DatePicker(
                                        store.L("Đến", "To"),
                                        selection: timeBinding(trackIndex: trackIdx, slotIndex: slotIdx, isStart: false),
                                        displayedComponents: .hourAndMinute
                                    )
                                    .labelsHidden()
                                    Spacer()
                                    Text(draftTracks[trackIdx].slots[slotIdx].formattedRange)
                                        .font(.caption)
                                        .monospacedDigit()
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
            }

            Section {
                Button(store.L("Lưu bảng ca học", "Save Shift Timetable")) {
                    store.updateShiftSchedules(draftTracks)
                    savedBanner = true
                }
                .frame(maxWidth: .infinity)

                Button(store.L("Khôi phục bảng HANU gốc", "Reset HANU Defaults"), role: .destructive) {
                    draftTracks = DepartmentShiftTrack.defaultTracks
                    store.resetShiftSchedules()
                    savedBanner = true
                }
                .frame(maxWidth: .infinity)
            }

            if savedBanner {
                Section {
                    Label(store.L("Đã cập nhật thời gian biểu.", "Shift timetable saved."), systemImage: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                }
            }
        }
        .modifier(IOSEmbeddedSettingsTitleModifier(
            title: store.L("Bảng Ca học HANU", "HANU Shift Timetable"),
            isEmbedded: isEmbeddedInSettingsPane
        ))
    }

    private func timeBinding(trackIndex: Int, slotIndex: Int, isStart: Bool) -> Binding<Date> {
        Binding(
            get: {
                let slot = draftTracks[trackIndex].slots[slotIndex]
                var comps = Calendar.current.dateComponents([.year, .month, .day], from: Date())
                comps.hour = isStart ? slot.startHour : slot.endHour
                comps.minute = isStart ? slot.startMinute : slot.endMinute
                return Calendar.current.date(from: comps) ?? Date()
            },
            set: { newDate in
                let comps = Calendar.current.dateComponents([.hour, .minute], from: newDate)
                if isStart {
                    draftTracks[trackIndex].slots[slotIndex].startHour = comps.hour ?? 7
                    draftTracks[trackIndex].slots[slotIndex].startMinute = comps.minute ?? 0
                } else {
                    draftTracks[trackIndex].slots[slotIndex].endHour = comps.hour ?? 9
                    draftTracks[trackIndex].slots[slotIndex].endMinute = comps.minute ?? 0
                }
                savedBanner = false
            }
        )
    }
}

struct IOSNotionImportSettingsView: View {
    @Bindable var store: GradeStore
    var isEmbeddedInSettingsPane: Bool = false
    @State private var pickerPresenter = IOSDocumentPickerPresenter()
    @State private var preview: NotionImportPreview?
    @State private var errorMessage: String?
    @State private var resultMessage: String?

    var body: some View {
        Form {
            Section(store.L("Nhập từ Notion (CSV / JSON)", "Import from Notion (CSV / JSON)")) {
                Text(store.L(
                    "Chọn các tệp CSV hoặc JSON xuất từ Notion (Main Database và Nhật ký điểm danh & deadlines). Ứng dụng sẽ cho xem trước trước khi lưu.",
                    "Select CSV or JSON files exported from Notion (Main Database and Attendance & Deadlines). You can review a preview before importing."
                ))
                .font(.subheadline)
                .foregroundStyle(.secondary)

                Button {
                    pickerPresenter.presentMultiple(
                        contentTypes: [.commaSeparatedText, .json],
                        asCopy: true,
                        onTrace: { _ in },
                        onPick: { urls in
                            errorMessage = nil
                            resultMessage = nil
                            do {
                                preview = try store.previewNotionImport(from: urls)
                            } catch {
                                preview = nil
                                errorMessage = error.localizedDescription
                            }
                        }
                    )
                } label: {
                    AppSymbolLabel(store.L("Chọn tệp CSV / JSON từ Notion…", "Select Notion CSV / JSON Files…"), symbol: "logo.notion")
                }
            }

            if let errorMessage {
                Section {
                    Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                }
            }

            if let resultMessage {
                Section {
                    Label(resultMessage, systemImage: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                    if store.isCloudPayloadTooLarge && (store.isCloudSyncConfigured || store.cloudNeedsReauth) {
                        Label(store.L("Dữ liệu đã nhập trên máy vượt giới hạn đồng bộ 2 MB.", "The imported local data exceeds the 2 MB sync limit."), systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                    }
                }
            }

            if let preview {
                Section(store.L("Xem trước trước khi nhập", "Import Preview")) {
                    LabeledContent(store.L("Học kỳ mới", "New Semesters"), value: "\(preview.newSemesterCount)")
                        .monospacedDigit()
                    LabeledContent(store.L("Môn học mới", "New Courses"), value: "\(preview.newCourseCount)")
                        .monospacedDigit()
                    LabeledContent(store.L("Môn cập nhật thêm thông tin", "Courses Enriched"), value: "\(preview.updatedCourseCount)")
                        .monospacedDigit()
                    LabeledContent(store.L("Sự kiện / Buổi điểm danh mới", "New Events / Sessions"), value: "\(preview.newEventCount)")
                        .monospacedDigit()
                    if preview.skippedDuplicateEventCount > 0 {
                        LabeledContent(store.L("Bỏ qua sự kiện trùng", "Duplicates Skipped"), value: "\(preview.skippedDuplicateEventCount)")
                            .monospacedDigit()
                    }
                    ForEach(preview.warnings, id: \.self) { warning in
                        Text(warning)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    Button(store.L("Xác nhận nhập dữ liệu", "Confirm & Import")) {
                        let res = store.applyNotionImport(preview)
                        resultMessage = store.L(
                            "Đã nhập: \(res.createdSemesters) kỳ, \(res.createdCourses) môn mới, \(res.updatedCourses) môn cập nhật, \(res.createdEvents) sự kiện.",
                            "Imported: \(res.createdSemesters) semesters, \(res.createdCourses) new courses, \(res.updatedCourses) updated courses, \(res.createdEvents) events."
                        )
                        self.preview = nil
                    }
                    .frame(maxWidth: .infinity)
                }
            }
        }
        .modifier(IOSEmbeddedSettingsTitleModifier(
            title: store.L("Nhập dữ liệu Notion", "Notion Import"),
            isEmbedded: isEmbeddedInSettingsPane
        ))
    }
}
