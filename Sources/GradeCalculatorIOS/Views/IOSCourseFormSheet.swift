import SwiftUI
import GradeCalculatorCore

struct IOSCourseFormSheet: View {
    @Environment(\.dismiss) private var dismiss

    let semesters: [Semester]
    let initialSemesterID: UUID
    let editingCourse: Course?
    let standardPreset: StandardPreset
    let onSave: (CourseFormPayload) -> Void

    @State private var selectedSemesterID: UUID
    @State private var name = ""
    @State private var code = ""
    @State private var group = ""
    @State private var subGroup = ""
    @State private var credits: Int?
    @State private var hasLecture = true
    @State private var hasPractice = false
    @State private var lectureLecturer = ""
    @State private var lectureRoom = ""
    @State private var practiceLecturer = ""
    @State private var practiceRoom = ""
    @State private var mode: GradingMode = .standard
    @State private var excludeFromCumulativeGPA = false
    @State private var customComponents: [GradeComponent] = []
    @State private var fieldErrors: [UUID: String] = [:]

    init(
        semesters: [Semester],
        initialSemesterID: UUID,
        editingCourse: Course?,
        standardPreset: StandardPreset,
        onSave: @escaping (CourseFormPayload) -> Void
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
                    Section(AppLocalization.pick("Kỳ học", "Semester")) {
                        Picker(AppLocalization.pick("Kỳ học", "Semester"), selection: $selectedSemesterID) {
                            ForEach(semesters) { semester in
                                Text(semester.name).tag(semester.id)
                            }
                        }
                    }
                }

                Section(AppLocalization.pick("Thông tin môn học", "Course Info")) {
                    TextField(AppLocalization.pick("Tên môn học (bắt buộc)", "Course name (required)"), text: $name)
                    TextField(AppLocalization.pick("Mã môn học (vd: INT3306)", "Course code (e.g. INT3306)"), text: $code)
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
                    HStack(spacing: DesignTokens.spaceSM) {
                        TextField(AppLocalization.pick("Nhóm", "Group"), text: $group)
                        Divider()
                        TextField(AppLocalization.pick("Tổ", "Subgroup"), text: $subGroup)
                    }
                }

                Section(AppLocalization.pick("Hình thức lớp", "Class Format")) {
                    Toggle(AppLocalization.pick("Lớp lí thuyết", "Lecture"), isOn: $hasLecture)
                    if hasLecture {
                        TextField(AppLocalization.pick("Giảng viên lí thuyết", "Lecture instructor"), text: $lectureLecturer)
                        TextField(AppLocalization.pick("Phòng học lí thuyết", "Lecture room"), text: $lectureRoom)
                    }

                    Toggle(AppLocalization.pick("Lớp thực hành", "Practice"), isOn: $hasPractice)
                    if hasPractice {
                        TextField(AppLocalization.pick("Giảng viên thực hành", "Practice instructor"), text: $practiceLecturer)
                        TextField(AppLocalization.pick("Phòng học thực hành", "Practice room"), text: $practiceRoom)
                    }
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
                                excludeFromCumulativeGPA: excludeFromCumulativeGPA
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
                    excludeFromCumulativeGPA = editingCourse.excludeFromCumulativeGPA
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
