import SwiftUI
import GradeCalculatorCore

struct CourseFormPayload {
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

struct CourseFormSheet: View {
    @Environment(\.dismiss) private var dismiss

    let semesters: [Semester]
    let initialSemesterID: UUID
    let editingCourse: Course?
    let standardPreset: StandardPreset
    let onSave: (CourseFormPayload) -> Void

    @State private var selectedSemesterID: UUID
    @State private var name: String = ""
    @State private var code: String = ""
    @State private var group: String = ""
    @State private var subGroup: String = ""
    @State private var hasLecture: Bool = true
    @State private var hasPractice: Bool = false
    @State private var lectureLecturer: String = ""
    @State private var lectureRoom: String = ""
    @State private var practiceLecturer: String = ""
    @State private var practiceRoom: String = ""
    @State private var credits: Int? = nil
    @State private var mode: GradingMode = .standard
    @State private var customComponents: [GradeComponent] = []
    @State private var fieldErrors: [UUID: String] = [:]
    @FocusState private var nameFocused: Bool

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
        VStack(alignment: .leading, spacing: 16) {
            Text(editingCourse == nil ? "Lớp học mới" : "Sửa thông tin lớp")
                .font(.title3.weight(.semibold))

            Grid(alignment: .trailing, horizontalSpacing: 10, verticalSpacing: 10) {
                if editingCourse == nil && semesters.count > 1 {
                    GridRow {
                        Text("Kỳ học")
                            .frame(width: 82, alignment: .trailing)
                        Picker("Kỳ học", selection: $selectedSemesterID) {
                            ForEach(semesters) { semester in
                                Text(semester.name).tag(semester.id)
                            }
                        }
                        .labelsHidden()
                    }
                }

                GridRow {
                    Text("Môn học")
                        .frame(width: 82, alignment: .trailing)
                    HStack(spacing: 8) {
                        TextField("Tên môn học", text: $name, prompt: Text("Tên môn (bắt buộc)"))
                            .focused($nameFocused)
                        TextField("Mã môn", text: $code, prompt: Text("Mã môn"))
                            .frame(width: 104)
                        OptionalIntDraftField(
                            placeholder: "TC",
                            value: credits,
                            minValue: 1,
                            maxValue: 20,
                            alignment: .trailing,
                            accessibilityLabel: "Số tín chỉ"
                        ) { newCredits in
                            credits = newCredits
                        }
                        .frame(width: 52)
                    }
                }

                GridRow {
                    Text("Lớp")
                        .frame(width: 82, alignment: .trailing)
                    HStack(spacing: 8) {
                        TextField("Nhóm", text: $group, prompt: Text("Nhóm"))
                            .frame(width: 86)
                        TextField("Tổ", text: $subGroup, prompt: Text("Tổ"))
                            .frame(width: 60)
                        Toggle("Lí thuyết", isOn: $hasLecture.animation(.easeOut(duration: 0.16)))
                            .toggleStyle(.checkbox)
                        Toggle("Thực hành", isOn: $hasPractice.animation(.easeOut(duration: 0.16)))
                            .toggleStyle(.checkbox)
                        Spacer(minLength: 0)
                    }
                }

                if hasLecture {
                    GridRow {
                        Text("Lí thuyết")
                            .frame(width: 82, alignment: .trailing)
                        HStack(spacing: 8) {
                            TextField("GV lí thuyết", text: $lectureLecturer, prompt: Text("Giảng viên lí thuyết"))
                            TextField("Phòng LT", text: $lectureRoom, prompt: Text("Phòng (C802)"))
                                .frame(width: 110)
                        }
                    }
                }

                if hasPractice {
                    GridRow {
                        Text("Thực hành")
                            .frame(width: 82, alignment: .trailing)
                        HStack(spacing: 8) {
                            TextField("GV thực hành", text: $practiceLecturer, prompt: Text("Giảng viên thực hành"))
                            TextField("Phòng TH", text: $practiceRoom, prompt: Text("Phòng (C402)"))
                                .frame(width: 110)
                        }
                    }
                }

                GridRow {
                    Text("Chế độ")
                        .frame(width: 82, alignment: .trailing)
                    Picker("Chế độ tính điểm", selection: $mode) {
                        ForEach(GradingMode.allCases) { item in
                            Text(item.displayName).tag(item)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                }
            }
            .textFieldStyle(.roundedBorder)

            if mode == .custom {
                customPresetEditor
            }

            Divider()

            HStack {
                Spacer()
                Button("Hủy") {
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)

                Button(editingCourse == nil ? "Thêm lớp" : "Lưu") {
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
                            customComponents: customPayload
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
        .frame(width: mode == .custom ? 540 : 500)
        .onAppear {
            if let editingCourse {
                name = editingCourse.name
                code = editingCourse.code
                group = editingCourse.group
                subGroup = editingCourse.subGroup
                hasLecture = editingCourse.hasLecture
                hasPractice = editingCourse.hasPractice
                lectureLecturer = editingCourse.lectureLecturer
                lectureRoom = editingCourse.lectureRoom
                practiceLecturer = editingCourse.practiceLecturer
                practiceRoom = editingCourse.practiceRoom
                credits = editingCourse.credits
                mode = editingCourse.mode
                customComponents = editingCourse.components.isEmpty
                    ? standardPreset.makeCustomComponents()
                    : editingCourse.components
            } else {
                customComponents = standardPreset.makeCustomComponents()
            }
            nameFocused = true
        }
    }

    private var customPresetEditor: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Đầu điểm Custom")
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
                                .foregroundStyle(idx < customComponents.count - 1 ? .secondary : .quaternary)
                                .disabled(idx >= customComponents.count - 1)
                            }
                            .frame(width: 16)

                            TextField("Tên đầu điểm", text: $item.name)
                                .textFieldStyle(.roundedBorder)

                            NumericDraftField(
                                placeholder: item.weightPlaceholder ?? "0",
                                value: item.weightPercent,
                                minValue: 0,
                                maxValue: 100,
                                accessibilityLabel: "Trọng số phần trăm của \(item.name)",
                                rangeErrorMessage: { _ in
                                    "Trọng số của \"\(item.name)\" phải từ 0% đến 100%."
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
                        name: "Đầu điểm mới",
                        weightPercent: nil,
                        weightPlaceholder: "0",
                        score: nil
                    )
                )
            } label: {
                Label("Thêm đầu điểm", systemImage: "plus")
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
            Text("Tổng 100%")
                .font(.caption.weight(.medium))
                .monospacedDigit()
                .foregroundStyle(.green)
        } else if diff > 0 {
            Text("Tổng \(GradeFormatter.formatScore(customTotalWeight))% (thiếu \(GradeFormatter.formatScore(diff))%)")
                .font(.caption.weight(.medium))
                .monospacedDigit()
                .foregroundStyle(.orange)
        } else {
            Text("Tổng \(GradeFormatter.formatScore(customTotalWeight))% (vượt \(GradeFormatter.formatScore(abs(diff)))%)")
                .font(.caption.weight(.medium))
                .monospacedDigit()
                .foregroundStyle(.orange)
        }
    }
}
