import SwiftUI
import GradeCalculatorCore
import GradeCalculatorSymbols

struct CourseFormSheet: View {
    @Environment(\.dismiss) private var dismiss

    let semesters: [Semester]
    let editingCourse: Course?
    let standardPreset: StandardPreset
    let shiftSchedules: [DepartmentShiftTrack]
    let onSave: (CourseFormPayload) -> Void

    @State private var selectedSemesterID: UUID
    @State private var name: String = ""
    @State private var code: String = ""
    @State private var alias: String = ""
    @State private var lastAutoAlias: String = ""
    @State private var symbolName: String? = nil
    @State private var showSymbolPicker = false
    @State private var group: String = ""
    @State private var subGroup: String = ""
    @State private var departmentTrackID: String? = nil
    @State private var hasLecture: Bool = true
    @State private var hasPractice: Bool = false
    @State private var lectureLecturer: String = ""
    @State private var lectureRoom: String = ""
    @State private var lectureWeekday: Int? = nil
    @State private var lectureShiftCode: String = ""
    @State private var plannedLectureCount: Int? = nil
    @State private var practiceLecturer: String = ""
    @State private var practiceRoom: String = ""
    @State private var practiceWeekday: Int? = nil
    @State private var practiceShiftCode: String = ""
    @State private var plannedPracticeCount: Int? = nil
    @State private var absenceLimitPercent: Double = 20
    @State private var credits: Int? = nil
    @State private var mode: GradingMode = .standard
    @State private var excludeFromCumulativeGPA: Bool = false
    @State private var customComponents: [GradeComponent] = []
    @State private var fieldErrors: [UUID: String] = [:]
    @FocusState private var nameFocused: Bool

    init(
        semesters: [Semester],
        initialSemesterID: UUID,
        editingCourse: Course?,
        standardPreset: StandardPreset,
        shiftSchedules: [DepartmentShiftTrack] = DepartmentShiftTrack.defaultTracks,
        onSave: @escaping (CourseFormPayload) -> Void
    ) {
        self.semesters = semesters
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
        VStack(alignment: .leading, spacing: 16) {
            Text(editingCourse == nil
                 ? AppLocalization.pick("Lớp học mới", "New Course")
                 : AppLocalization.pick("Sửa thông tin lớp", "Edit Course"))
                .font(.title3.weight(.semibold))

            Grid(alignment: .trailing, horizontalSpacing: 10, verticalSpacing: 10) {
                if editingCourse == nil && semesters.count > 1 {
                    GridRow {
                        Text(AppLocalization.pick("Kỳ học", "Semester"))
                            .frame(width: 82, alignment: .trailing)
                        Picker(AppLocalization.pick("Kỳ học", "Semester"), selection: $selectedSemesterID) {
                            ForEach(semesters) { semester in
                                Text(semester.name).tag(semester.id)
                            }
                        }
                        .labelsHidden()
                    }
                }

                GridRow {
                    Text(AppLocalization.pick("Môn học", "Course"))
                        .frame(width: 82, alignment: .trailing)
                    HStack(spacing: 8) {
                        Button {
                            showSymbolPicker = true
                        } label: {
                            let activeSymbol = symbolName ?? CourseSymbolCatalog.suggestedSymbol(for: name, courseCode: code)
                            AppSymbolImage(activeSymbol)
                                .font(.callout.weight(.semibold))
                                .foregroundStyle(Color.accentColor)
                                .frame(width: 26, height: 26)
                                .background(
                                    Color.primary.opacity(0.06),
                                    in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                                )
                        }
                        .buttonStyle(.plain)
                        .help(AppLocalization.pick("Chọn biểu tượng môn học", "Choose course symbol"))
                        .accessibilityLabel(AppLocalization.pick("Chọn biểu tượng môn học", "Choose course symbol"))
                        .popover(isPresented: $showSymbolPicker, arrowEdge: .bottom) {
                            MacCourseSymbolPickerPopover(
                                courseName: name,
                                courseCode: code,
                                language: AppLocalization.currentLanguage,
                                selectedSymbolName: $symbolName
                            )
                        }

                        TextField(AppLocalization.pick("Tên môn học", "Course name"), text: $name, prompt: Text(AppLocalization.pick("Tên môn (bắt buộc)", "Course name (required)")))
                            .focused($nameFocused)
                        TextField(AppLocalization.pick("Mã môn", "Code"), text: $code, prompt: Text(AppLocalization.pick("Mã môn", "Code")))
                            .frame(width: 96)
                        TextField("Alias", text: $alias, prompt: Text("Alias"))
                            .frame(width: 66)
                        OptionalIntDraftField(
                            placeholder: AppLocalization.pick("TC", "Cr"),
                            value: credits,
                            minValue: 1,
                            maxValue: 20,
                            alignment: .trailing,
                            accessibilityLabel: AppLocalization.pick("Số tín chỉ", "Credits")
                        ) { newCredits in
                            credits = newCredits
                        }
                        .frame(width: 52)
                    }
                }

                GridRow {
                    Text(AppLocalization.pick("Lớp", "Class"))
                        .frame(width: 82, alignment: .trailing)
                    HStack(spacing: 8) {
                        TextField(AppLocalization.pick("Nhóm", "Group"), text: $group, prompt: Text(AppLocalization.pick("Nhóm", "Group")))
                            .frame(width: 86)
                        TextField(AppLocalization.pick("Tổ", "Subgroup"), text: $subGroup, prompt: Text(AppLocalization.pick("Tổ", "Subgroup")))
                            .frame(width: 60)
                        Toggle(AppLocalization.pick("Lí thuyết", "Lecture"), isOn: $hasLecture.animation(.easeOut(duration: 0.16)))
                            .toggleStyle(.checkbox)
                        Toggle(AppLocalization.pick("Thực hành", "Practice"), isOn: $hasPractice.animation(.easeOut(duration: 0.16)))
                            .toggleStyle(.checkbox)
                        Spacer(minLength: 0)
                    }
                }

                if hasLecture {
                    GridRow {
                        Text(AppLocalization.pick("Lí thuyết", "Lecture"))
                            .frame(width: 82, alignment: .trailing)
                        VStack(spacing: 6) {
                            HStack(spacing: 8) {
                                TextField(AppLocalization.pick("GV lí thuyết", "Lecture instructor"), text: $lectureLecturer, prompt: Text(AppLocalization.pick("Giảng viên lí thuyết", "Lecture instructor")))
                                TextField(AppLocalization.pick("Phòng LT", "Lecture room"), text: $lectureRoom, prompt: Text(AppLocalization.pick("Phòng (C802)", "Room (C802)")))
                                    .frame(width: 110)
                            }
                            HStack(spacing: 8) {
                                Picker(AppLocalization.pick("Thứ LT", "Lec Day"), selection: $lectureWeekday) {
                                    Text(AppLocalization.pick("Thứ…", "Day…")).tag(Optional<Int>.none)
                                    ForEach(ScheduleWeekday.allCases) { day in
                                        Text(day.localizedTitle()).tag(Optional(day.rawValue))
                                    }
                                }
                                .labelsHidden()
                                .frame(width: 100)
                                TextField(AppLocalization.pick("Ca LT", "Lec Shift"), text: $lectureShiftCode, prompt: Text("Ca 2 / Ca 4-5"))
                                OptionalIntDraftField(
                                    placeholder: AppLocalization.pick("Số buổi", "Count"),
                                    value: plannedLectureCount,
                                    minValue: 0,
                                    maxValue: 60,
                                    alignment: .trailing,
                                    accessibilityLabel: AppLocalization.pick("Tổng số buổi lí thuyết", "Lecture session count")
                                ) { plannedLectureCount = $0 }
                                .frame(width: 74)
                            }
                        }
                    }
                }

                if hasPractice {
                    GridRow {
                        Text(AppLocalization.pick("Thực hành", "Practice"))
                            .frame(width: 82, alignment: .trailing)
                        VStack(spacing: 6) {
                            HStack(spacing: 8) {
                                TextField(AppLocalization.pick("GV thực hành", "Practice instructor"), text: $practiceLecturer, prompt: Text(AppLocalization.pick("Giảng viên thực hành", "Practice instructor")))
                                TextField(AppLocalization.pick("Phòng TH", "Practice room"), text: $practiceRoom, prompt: Text(AppLocalization.pick("Phòng (C402)", "Room (C402)")))
                                    .frame(width: 110)
                            }
                            HStack(spacing: 8) {
                                Picker(AppLocalization.pick("Thứ TH", "Tut Day"), selection: $practiceWeekday) {
                                    Text(AppLocalization.pick("Thứ…", "Day…")).tag(Optional<Int>.none)
                                    ForEach(ScheduleWeekday.allCases) { day in
                                        Text(day.localizedTitle()).tag(Optional(day.rawValue))
                                    }
                                }
                                .labelsHidden()
                                .frame(width: 100)
                                TextField(AppLocalization.pick("Ca TH", "Tut Shift"), text: $practiceShiftCode, prompt: Text("Ca 3"))
                                OptionalIntDraftField(
                                    placeholder: AppLocalization.pick("Số buổi", "Count"),
                                    value: plannedPracticeCount,
                                    minValue: 0,
                                    maxValue: 60,
                                    alignment: .trailing,
                                    accessibilityLabel: AppLocalization.pick("Tổng số buổi thực hành", "Tutorial session count")
                                ) { plannedPracticeCount = $0 }
                                .frame(width: 74)
                            }
                        }
                    }
                }

                GridRow {
                    Text(AppLocalization.pick("Hệ ca", "Track"))
                        .frame(width: 82, alignment: .trailing)
                    HStack(spacing: 8) {
                        Picker(AppLocalization.pick("Hệ ca học", "Shift Track"), selection: $departmentTrackID) {
                            Text(AppLocalization.pick("Theo hồ sơ mặc định", "Default Profile Track")).tag(Optional<String>.none)
                            ForEach(shiftSchedules) { track in
                                Text(track.name).tag(Optional(track.id))
                            }
                        }
                        .labelsHidden()
                        Stepper(value: Binding(
                            get: { Int(absenceLimitPercent.rounded()) },
                            set: { absenceLimitPercent = Double($0) }
                        ), in: 0...100, step: 5) {
                            Text(AppLocalization.pick("Vắng tối đa \(Int(absenceLimitPercent))%", "Max \(Int(absenceLimitPercent))%"))
                                .font(.callout)
                                .monospacedDigit()
                        }
                        .fixedSize()
                    }
                }

                GridRow {
                    Text(AppLocalization.pick("Chế độ", "Mode"))
                        .frame(width: 82, alignment: .trailing)
                    Picker(AppLocalization.pick("Chế độ tính điểm", "Grading Mode"), selection: $mode) {
                        ForEach(GradingMode.allCases) { item in
                            Text(item.displayName).tag(item)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                }

                GridRow {
                    Color.clear
                        .frame(width: 82, height: 1)
                    HStack {
                        Toggle(AppLocalization.pick("Không tính vào GPA", "Exclude from GPA"), isOn: $excludeFromCumulativeGPA)
                            .toggleStyle(.checkbox)
                        Spacer(minLength: 0)
                    }
                }
            }
            .textFieldStyle(.roundedBorder)

            if mode == .custom {
                customPresetEditor
            }

            Divider()

            HStack {
                Spacer()
                Button(AppLocalization.pick("Hủy", "Cancel")) {
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)

                Button(editingCourse == nil
                       ? AppLocalization.pick("Thêm lớp", "Add Course")
                       : AppLocalization.pick("Lưu", "Save")) {
                    let customPayload = mode == .custom ? customComponents : nil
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
                            customComponents: customPayload,
                            excludeFromCumulativeGPA: excludeFromCumulativeGPA,
                            alias: alias,
                            symbolName: .some(symbolName),
                            departmentTrackID: .some(departmentTrackID),
                            lectureWeekday: .some(lectureWeekday),
                            lectureShiftCode: lectureShiftCode,
                            plannedLectureCount: plannedLectureCount ?? 0,
                            practiceWeekday: .some(practiceWeekday),
                            practiceShiftCode: practiceShiftCode,
                            plannedPracticeCount: plannedPracticeCount ?? 0,
                            absenceLimitPercent: absenceLimitPercent
                        )
                    )
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || (mode == .custom && !fieldErrors.isEmpty))
            }
        }
        .padding(20)
        .frame(width: mode == .custom ? 560 : 530)
        .onAppear {
            if let editingCourse {
                name = editingCourse.name
                code = editingCourse.code
                alias = editingCourse.alias
                symbolName = editingCourse.symbolName
                group = editingCourse.group
                subGroup = editingCourse.subGroup
                departmentTrackID = editingCourse.departmentTrackID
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
                credits = editingCourse.credits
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
            nameFocused = true
        }
        .onChange(of: code) { _, newCode in
            let newAuto = Course.suggestedAlias(fromCode: newCode)
            let trimmedAlias = alias.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmedAlias.isEmpty || trimmedAlias.caseInsensitiveCompare(lastAutoAlias) == .orderedSame {
                alias = newAuto
            }
            lastAutoAlias = newAuto
        }
    }

    private var customPresetEditor: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(AppLocalization.pick("Đầu điểm Custom", "Custom Components"))
                    .font(.callout.weight(.semibold))
                Spacer()
                customWeightBadge
            }

            ScrollView {
                VStack(spacing: 6) {
                    ForEach($customComponents) { $item in
                        let idx = customComponents.firstIndex(where: { $0.id == item.id }) ?? 0
                        HStack(spacing: 8) {
                            VStack(spacing: 2) {
                                Button {
                                    guard idx > 0 else { return }
                                    customComponents.swapAt(idx, idx - 1)
                                } label: {
                                    Image(systemName: "chevron.up")
                                        .font(.caption2)
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel(AppLocalization.pick("Đưa \(item.name) lên trên", "Move \(item.name) up"))
                                .foregroundStyle(idx > 0 ? .secondary : .quaternary)
                                .disabled(idx == 0)

                                Button {
                                    guard idx < customComponents.count - 1 else { return }
                                    customComponents.swapAt(idx, idx + 1)
                                } label: {
                                    Image(systemName: "chevron.down")
                                        .font(.caption2)
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel(AppLocalization.pick("Đưa \(item.name) xuống dưới", "Move \(item.name) down"))
                                .foregroundStyle(idx < customComponents.count - 1 ? .secondary : .quaternary)
                                .disabled(idx >= customComponents.count - 1)
                            }
                            .frame(width: 16)

                            TextField(AppLocalization.pick("Tên đầu điểm", "Component name"), text: $item.name)
                                .textFieldStyle(.roundedBorder)

                            NumericDraftField(
                                placeholder: item.weightPlaceholder ?? "0",
                                value: item.weightPercent,
                                minValue: 0,
                                maxValue: 100,
                                accessibilityLabel: AppLocalization.pick("Trọng số phần trăm của \(item.name)", "Weight percentage for \(item.name)"),
                                rangeErrorMessage: { _ in
                                    AppLocalization.pick(
                                        "Trọng số của \"\(item.name)\" phải từ 0% đến 100%.",
                                        "Weight for \"\(item.name)\" must be from 0% to 100%."
                                    )
                                },
                                onValidationChange: { error in
                                    if let error {
                                        fieldErrors[item.id] = error
                                    } else {
                                        fieldErrors.removeValue(forKey: item.id)
                                    }
                                }
                            ) { newWeight in
                                item.weightPercent = newWeight
                            }
                            .frame(width: 82)

                            Text("%")
                                .foregroundStyle(.secondary)

                            Button(role: .destructive) {
                                guard customComponents.count > 1 else { return }
                                fieldErrors.removeValue(forKey: item.id)
                                customComponents.removeAll { $0.id == item.id }
                            } label: {
                                Image(systemName: "trash")
                                    .foregroundStyle(customComponents.count > 1 ? Color.secondary : Color.gray.opacity(0.35))
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(AppLocalization.pick("Xóa \(item.name)", "Delete \(item.name)"))
                            .disabled(customComponents.count <= 1)
                            .frame(width: 24)
                        }
                    }
                }
                .padding(.vertical, 2)
            }
            .frame(height: min(175, max(38, CGFloat(customComponents.count) * 34)))

            Button {
                customComponents.append(
                    GradeComponent(
                        name: AppLocalization.pick("Đầu điểm mới", "New Component"),
                        weightPercent: nil,
                        weightPlaceholder: "0",
                        score: nil
                    )
                )
            } label: {
                Label(AppLocalization.pick("Thêm đầu điểm", "Add Component"), systemImage: "plus")
                    .font(.callout)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)

            if let error = fieldErrors.values.first {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.red)
            }
        }
        .padding(12)
        .background(Color.primary.opacity(0.04))
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }

    @ViewBuilder
    private var customWeightBadge: some View {
        let diff = 100.0 - customTotalWeight
        if abs(diff) < 0.001 {
            Text(AppLocalization.pick("Tổng 100%", "Total 100%"))
                .font(.caption.weight(.medium))
                .monospacedDigit()
                .foregroundStyle(.green)
        } else if diff > 0 {
            Text(AppLocalization.pick(
                "Tổng \(GradeFormatter.formatScore(customTotalWeight))% (thiếu \(GradeFormatter.formatScore(diff))%)",
                "Total \(GradeFormatter.formatScore(customTotalWeight))% (short \(GradeFormatter.formatScore(diff))%)"
            ))
                .font(.caption.weight(.medium))
                .monospacedDigit()
                .foregroundStyle(.orange)
        } else {
            Text(AppLocalization.pick(
                "Tổng \(GradeFormatter.formatScore(customTotalWeight))% (vượt \(GradeFormatter.formatScore(abs(diff)))%)",
                "Total \(GradeFormatter.formatScore(customTotalWeight))% (over \(GradeFormatter.formatScore(abs(diff)))%)"
            ))
                .font(.caption.weight(.medium))
                .monospacedDigit()
                .foregroundStyle(.orange)
        }
    }
}
