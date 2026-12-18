import SwiftUI
import GradeCalculatorCore

struct IOSCourseFormSheet: View {
    @Environment(\.dismiss) private var dismiss

    let semesters: [Semester]
    let initialSemesterID: UUID
    let editingCourse: Course?
    let standardPreset: StandardPreset
    let shiftSchedules: [DepartmentShiftTrack]
    let onSave: (CourseFormPayload) -> Void

    @State private var selectedSemesterID: UUID
    @State private var name = ""
    @State private var code = ""
    @State private var alias = ""
    @State private var lastAutoAlias = ""
    @State private var symbolName: String? = nil
    @State private var showSymbolPicker = false
    @State private var group = ""
    @State private var subGroup = ""
    @State private var departmentTrackID: String? = nil
    @State private var credits: Int?
    @State private var hasLecture = true
    @State private var hasPractice = false
    @State private var lectureLecturer = ""
    @State private var lectureRoom = ""
    @State private var lectureWeekday: Int? = nil
    @State private var lectureShiftCode = ""
    @State private var plannedLectureCount: Int? = nil
    @State private var practiceLecturer = ""
    @State private var practiceRoom = ""
    @State private var practiceWeekday: Int? = nil
    @State private var practiceShiftCode = ""
    @State private var plannedPracticeCount: Int? = nil
    @State private var absenceLimitPercent: Double = 20
    @State private var excusedCountsPenalty = false
    @State private var mode: GradingMode = .standard
    @State private var excludeFromCumulativeGPA = false
    @State private var customComponents: [GradeComponent] = []
    @State private var fieldErrors: [UUID: String] = [:]

    init(
        semesters: [Semester],
        initialSemesterID: UUID,
        editingCourse: Course?,
        standardPreset: StandardPreset,
        shiftSchedules: [DepartmentShiftTrack] = DepartmentShiftTrack.defaultTracks,
        onSave: @escaping (CourseFormPayload) -> Void
    ) {
        self.semesters = semesters
        self.initialSemesterID = initialSemesterID
        self.editingCourse = editingCourse
        self.standardPreset = standardPreset
        self.shiftSchedules = shiftSchedules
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
                    Section(AppLocalization.pick("Kỳ học", "Semester")) {
                        Picker(AppLocalization.pick("Kỳ học", "Semester"), selection: $selectedSemesterID) {
                            ForEach(semesters) { semester in
                                Text(semester.name).tag(semester.id)
                            }
                        }
                    }
                }

                Section(AppLocalization.pick("Thông tin môn học", "Course Info")) {
                    LabeledContent(AppLocalization.pick("Tên môn học", "Course name")) {
                        TextField(AppLocalization.pick("Bắt buộc", "Required"), text: $name)
                            .multilineTextAlignment(.trailing)
                            .accessibilityLabel(AppLocalization.pick("Tên môn học", "Course name"))
                    }
                    LabeledContent(AppLocalization.pick("Mã môn", "Course code")) {
                        TextField("61FIT2CAL", text: $code)
                            .multilineTextAlignment(.trailing)
                            .accessibilityLabel(AppLocalization.pick("Mã môn", "Course code"))
                    }
                    LabeledContent("Alias") {
                        TextField(lastAutoAlias.isEmpty ? "CAL" : lastAutoAlias, text: $alias)
                            .multilineTextAlignment(.trailing)
                            .accessibilityLabel("Alias")
                    }
                    Button {
                        showSymbolPicker = true
                    } label: {
                        HStack {
                            Text(AppLocalization.pick("Biểu tượng", "Symbol"))
                                .foregroundStyle(.primary)
                            Spacer()
                            let activeSymbol = symbolName ?? CourseSymbolCatalog.suggestedSymbol(for: name)
                            HStack(spacing: 6) {
                                Image(systemName: activeSymbol)
                                    .foregroundStyle(Color.accentColor)
                                Text(symbolName == nil
                                     ? AppLocalization.pick("Tự động", "Auto")
                                     : AppLocalization.pick("Đã chọn", "Custom"))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Image(systemName: "chevron.right")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.tertiary)
                        }
                    }
                    HStack {
                        Text(AppLocalization.pick("Số tín chỉ", "Credits"))
                        Spacer()
                        OptionalIntDraftField(
                            placeholder: "3",
                            value: credits,
                            minValue: 1,
                            maxValue: 20,
                            accessibilityLabel: AppLocalization.pick("Số tín chỉ", "Credits")
                        ) { newCredits in
                            credits = newCredits
                        }
                        .frame(width: 80)
                    }
                    LabeledContent(AppLocalization.pick("Nhóm", "Group")) {
                        TextField("01.2025", text: $group)
                            .multilineTextAlignment(.trailing)
                            .accessibilityLabel(AppLocalization.pick("Nhóm", "Group"))
                    }
                    LabeledContent(AppLocalization.pick("Tổ", "Subgroup")) {
                        TextField("02", text: $subGroup)
                            .multilineTextAlignment(.trailing)
                            .accessibilityLabel(AppLocalization.pick("Tổ", "Subgroup"))
                    }
                }

                Section(AppLocalization.pick("Lịch học & Chuyên cần", "Schedule & Attendance")) {
                    Picker(AppLocalization.pick("Khoa / Hệ ca học", "Shift Track"), selection: $departmentTrackID) {
                        Text(AppLocalization.pick("Theo hồ sơ mặc định", "Default Profile Track")).tag(Optional<String>.none)
                        ForEach(shiftSchedules) { track in
                            Text(track.name).tag(Optional(track.id))
                        }
                    }
                    .pickerStyle(.menu)

                    Toggle(AppLocalization.pick("Lớp lí thuyết", "Lecture"), isOn: $hasLecture)
                    if hasLecture {
                        LabeledContent(AppLocalization.pick("Giảng viên", "Instructor")) {
                            TextField(AppLocalization.pick("Giảng viên lí thuyết", "Lecture instructor"), text: $lectureLecturer)
                                .multilineTextAlignment(.trailing)
                                .accessibilityLabel(AppLocalization.pick("Giảng viên lí thuyết", "Lecture instructor"))
                        }
                        LabeledContent(AppLocalization.pick("Phòng học", "Room")) {
                            TextField(AppLocalization.pick("VD: C802", "e.g. C802"), text: $lectureRoom)
                                .multilineTextAlignment(.trailing)
                                .accessibilityLabel(AppLocalization.pick("Phòng học lí thuyết", "Lecture room"))
                        }
                        Picker(AppLocalization.pick("Thứ lí thuyết", "Lecture Day"), selection: $lectureWeekday) {
                            Text(AppLocalization.pick("Chưa chọn", "None")).tag(Optional<Int>.none)
                            ForEach(ScheduleWeekday.allCases) { day in
                                Text(day.localizedTitle()).tag(Optional(day.rawValue))
                            }
                        }
                        LabeledContent(AppLocalization.pick("Ca học", "Shift")) {
                            TextField(AppLocalization.pick("VD: Ca 2, Ca 4-5", "e.g. Ca 2, Ca 4-5"), text: $lectureShiftCode)
                                .multilineTextAlignment(.trailing)
                                .accessibilityLabel(AppLocalization.pick("Ca lí thuyết", "Lecture shift"))
                        }
                        HStack {
                            Text(AppLocalization.pick("Tổng buổi lí thuyết", "Planned Lectures"))
                            Spacer()
                            OptionalIntDraftField(
                                placeholder: "15",
                                value: plannedLectureCount,
                                minValue: 0,
                                maxValue: 60,
                                accessibilityLabel: AppLocalization.pick("Tổng buổi lí thuyết", "Planned Lectures")
                            ) { plannedLectureCount = $0 }
                            .frame(width: 80)
                        }
                    }

                    Toggle(AppLocalization.pick("Lớp thực hành", "Practice"), isOn: $hasPractice)
                    if hasPractice {
                        LabeledContent(AppLocalization.pick("Giảng viên", "Instructor")) {
                            TextField(AppLocalization.pick("Giảng viên thực hành", "Practice instructor"), text: $practiceLecturer)
                                .multilineTextAlignment(.trailing)
                                .accessibilityLabel(AppLocalization.pick("Giảng viên thực hành", "Practice instructor"))
                        }
                        LabeledContent(AppLocalization.pick("Phòng học", "Room")) {
                            TextField(AppLocalization.pick("VD: D1-205", "e.g. D1-205"), text: $practiceRoom)
                                .multilineTextAlignment(.trailing)
                                .accessibilityLabel(AppLocalization.pick("Phòng học thực hành", "Practice room"))
                        }
                        Picker(AppLocalization.pick("Thứ thực hành", "Tutorial Day"), selection: $practiceWeekday) {
                            Text(AppLocalization.pick("Chưa chọn", "None")).tag(Optional<Int>.none)
                            ForEach(ScheduleWeekday.allCases) { day in
                                Text(day.localizedTitle()).tag(Optional(day.rawValue))
                            }
                        }
                        LabeledContent(AppLocalization.pick("Ca học", "Shift")) {
                            TextField(AppLocalization.pick("VD: Ca 3", "e.g. Ca 3"), text: $practiceShiftCode)
                                .multilineTextAlignment(.trailing)
                                .accessibilityLabel(AppLocalization.pick("Ca thực hành", "Tutorial shift"))
                        }
                        HStack {
                            Text(AppLocalization.pick("Tổng buổi thực hành", "Planned Tutorials"))
                            Spacer()
                            OptionalIntDraftField(
                                placeholder: "15",
                                value: plannedPracticeCount,
                                minValue: 0,
                                maxValue: 60,
                                accessibilityLabel: AppLocalization.pick("Tổng buổi thực hành", "Planned Tutorials")
                            ) { plannedPracticeCount = $0 }
                            .frame(width: 80)
                        }
                    }

                    Stepper(value: Binding(
                        get: { Int(absenceLimitPercent.rounded()) },
                        set: { absenceLimitPercent = Double($0) }
                    ), in: 0...100, step: 5) {
                        Text(AppLocalization.pick("Ngưỡng vắng tối đa: \(Int(absenceLimitPercent))%", "Max Absence Limit: \(Int(absenceLimitPercent))%"))
                            .monospacedDigit()
                    }
                    Toggle(AppLocalization.pick("Tính vắng có phép vào phạt (0,5)", "Count Excused Absences (0.5)"), isOn: $excusedCountsPenalty)
                }

                Section(AppLocalization.pick("Chế độ tính điểm", "Grading Mode")) {
                    Picker(AppLocalization.pick("Chế độ", "Mode"), selection: $mode) {
                        ForEach(GradingMode.allCases) { item in
                            Text(item.displayName).tag(item)
                        }
                    }
                    .pickerStyle(.segmented)
                    Toggle(AppLocalization.pick("Không tính vào GPA", "Exclude from GPA"), isOn: $excludeFromCumulativeGPA)
                }

                if mode == .custom {
                    Section {
                        ForEach($customComponents) { $item in
                            HStack(spacing: DesignTokens.spaceS) {
                                Image(systemName: "line.3.horizontal")
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(.tertiary)

                                TextField(AppLocalization.pick("Tên đầu điểm", "Component name"), text: $item.name)
                                    .accessibilityLabel(AppLocalization.pick("Tên đầu điểm", "Component name"))
                                NumericDraftField(
                                    placeholder: item.weightPlaceholder ?? "0",
                                    value: item.weightPercent,
                                    minValue: 0,
                                    maxValue: 100,
                                    accessibilityLabel: AppLocalization.pick("Trọng số \(item.name)", "Weight for \(item.name)"),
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
                                .accessibilityLabel(AppLocalization.pick("Xóa \(item.name)", "Delete \(item.name)"))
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
                                GradeComponent(name: AppLocalization.pick("Đầu điểm mới", "New Component"), weightPercent: nil, weightPlaceholder: "0")
                            )
                        } label: {
                            Label(AppLocalization.pick("Thêm đầu điểm", "Add Component"), systemImage: "plus")
                        }
                    } header: {
                        HStack {
                            Text(AppLocalization.pick("Đầu điểm Custom", "Custom Components"))
                            Spacer()
                            let diff = 100.0 - customTotalWeight
                            Text(abs(diff) < 0.001
                                 ? AppLocalization.pick("Tổng 100%", "Total 100%")
                                 : AppLocalization.pick("Tổng \(GradeFormatter.formatScore(customTotalWeight))%", "Total \(GradeFormatter.formatScore(customTotalWeight))%"))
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
            .navigationTitle(editingCourse == nil
                             ? AppLocalization.pick("Lớp học mới", "New Course")
                             : AppLocalization.pick("Sửa thông tin lớp", "Edit Course"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(AppLocalization.pick("Hủy", "Cancel")) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(editingCourse == nil ? AppLocalization.pick("Thêm", "Add") : AppLocalization.pick("Lưu", "Save")) {
                        onSave(
                            CourseFormPayload(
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
                                customComponents: mode == .custom ? customComponents : nil,
                                excludeFromCumulativeGPA: excludeFromCumulativeGPA,
                                alias: alias.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                                    ? Course.suggestedAlias(fromCode: code)
                                    : alias,
                                symbolName: .some(symbolName),
                                departmentTrackID: .some(departmentTrackID),
                                lectureWeekday: .some(lectureWeekday),
                                lectureShiftCode: lectureShiftCode,
                                plannedLectureCount: plannedLectureCount ?? 0,
                                practiceWeekday: .some(practiceWeekday),
                                practiceShiftCode: practiceShiftCode,
                                plannedPracticeCount: plannedPracticeCount ?? 0,
                                absenceLimitPercent: absenceLimitPercent,
                                excusedAbsencePenaltyWeight: excusedCountsPenalty ? 0.5 : 0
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
                    alias = editingCourse.alias
                    symbolName = editingCourse.symbolName
                    group = editingCourse.group
                    subGroup = editingCourse.subGroup
                    departmentTrackID = editingCourse.departmentTrackID
                    credits = editingCourse.credits
                    hasLecture = editingCourse.hasLecture
                    hasPractice = editingCourse.hasPractice
                    lectureLecturer = editingCourse.lectureLecturer
                    lectureRoom = editingCourse.lectureRoom
                    lectureWeekday = editingCourse.lectureWeekday
                    lectureShiftCode = editingCourse.lectureShiftCode
                    plannedLectureCount = editingCourse.plannedLectureCount > 0 ? editingCourse.plannedLectureCount : nil
                    practiceLecturer = editingCourse.practiceLecturer
                    practiceRoom = editingCourse.practiceRoom
                    practiceWeekday = editingCourse.practiceWeekday
                    practiceShiftCode = editingCourse.practiceShiftCode
                    plannedPracticeCount = editingCourse.plannedPracticeCount > 0 ? editingCourse.plannedPracticeCount : nil
                    absenceLimitPercent = editingCourse.absenceLimitPercent
                    excusedCountsPenalty = editingCourse.excusedAbsencePenaltyWeight > 0
                    mode = editingCourse.mode
                    excludeFromCumulativeGPA = editingCourse.excludeFromCumulativeGPA
                    customComponents = editingCourse.components.isEmpty
                        ? standardPreset.makeCustomComponents()
                        : editingCourse.components
                } else {
                    customComponents = standardPreset.makeCustomComponents()
                }
                let autoAlias = Course.suggestedAlias(fromCode: code)
                if alias.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !autoAlias.isEmpty {
                    alias = autoAlias
                }
                lastAutoAlias = autoAlias
            }
            .onChange(of: code) { _, newCode in
                let newAuto = Course.suggestedAlias(fromCode: newCode)
                let trimmedAlias = alias.trimmingCharacters(in: .whitespacesAndNewlines)
                if trimmedAlias.isEmpty || trimmedAlias.caseInsensitiveCompare(lastAutoAlias) == .orderedSame {
                    alias = newAuto
                }
                lastAutoAlias = newAuto
            }
            .sheet(isPresented: $showSymbolPicker) {
                IOSCourseSymbolPickerSheet(
                    courseName: name,
                    language: AppLocalization.currentLanguage,
                    selectedSymbolName: $symbolName
                )
            }
        }
    }
}
