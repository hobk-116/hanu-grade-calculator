import SwiftUI
import GradeCalculatorCore

struct CourseDetailView: View {
    @Bindable var store: GradeStore
    let course: Course
    let semester: Semester

    @State private var isEditing = false
    @State private var nameDraft = ""
    @State private var codeDraft = ""
    @State private var groupDraft = ""
    @State private var subGroupDraft = ""
    @State private var hasLectureDraft = true
    @State private var hasPracticeDraft = false
    @State private var lectureLecturerDraft = ""
    @State private var lectureRoomDraft = ""
    @State private var practiceLecturerDraft = ""
    @State private var practiceRoomDraft = ""
    @State private var creditsDraft: Int? = nil
    @State private var showWhatIf = false
    @State private var simulatedScores: [UUID: Double] = [:]
    @State private var simulatedExtraXP: Double = 0

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: DesignTokens.spaceM) {
                headerSection

                if isEditing {
                    courseEditPanel
                }

                scoreSummaryCard

                if course.mode == .gamify {
                    GamifyView(store: store, course: course)
                } else {
                    WeightedComponentsView(
                        store: store,
                        course: course,
                        isEditing: $isEditing
                    )
                }

                whatIfSimulationSection
            }
            .padding(DesignTokens.spaceL)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .onAppear {
            syncDraftsFromCourse()
        }
        .onReceive(NotificationCenter.default.publisher(for: .requestToggleEditCourse)) { _ in
            if isEditing {
                commitMetadataEdits()
                withAnimation(.easeOut(duration: 0.16)) {
                    isEditing = false
                }
            } else {
                syncDraftsFromCourse()
                withAnimation(.easeOut(duration: 0.16)) {
                    isEditing = true
                }
            }
        }
    }

    private var headerSection: some View {
        HStack(alignment: .firstTextBaseline, spacing: DesignTokens.spaceM) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(course.name)
                        .font(.system(size: 24, weight: .bold))

                    if !course.code.isEmpty {
                        Text(course.code)
                            .font(.callout.weight(.medium))
                            .foregroundStyle(.secondary)
                    }
                }

                if !isEditing {
                    let items = metadataItems()
                    if items.isEmpty {
                        Text("\(semester.name)\(semester.academicYear.isEmpty ? "" : " (\(semester.academicYear))")")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    } else {
                        MetadataStrip(items: items)
                    }
                }
            }

            Spacer(minLength: DesignTokens.spaceS)

            if isEditing {
                Button("Xong") {
                    commitMetadataEdits()
                    withAnimation(.easeOut(duration: 0.16)) {
                        isEditing = false
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(nameDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .fixedSize()
            } else {
                Button("Chỉnh sửa") {
                    syncDraftsFromCourse()
                    withAnimation(.easeOut(duration: 0.16)) {
                        isEditing = true
                    }
                }
                .buttonStyle(.bordered)
                .fixedSize()
            }
        }
    }

    private var courseEditPanel: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                editField("Tên môn học", text: $nameDraft, placeholder: "Bắt buộc")
                editField("Mã môn học", text: $codeDraft, placeholder: "INT3306")
                    .frame(width: 140)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Tín chỉ")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    OptionalIntDraftField(
                        placeholder: "3",
                        value: creditsDraft,
                        minValue: 1,
                        maxValue: 20,
                        alignment: .trailing,
                        accessibilityLabel: "Số tín chỉ"
                    ) { newCredits in
                        creditsDraft = newCredits
                        commitMetadataEdits()
                    }
                }
                .frame(width: 78)
            }

            HStack(spacing: 10) {
                editField("Nhóm", text: $groupDraft, placeholder: "01.2025")
                    .frame(width: 100)
                editField("Tổ", text: $subGroupDraft, placeholder: "02")
                    .frame(width: 72)

                VStack(alignment: .leading, spacing: 6) {
                    Text("Hình thức lớp")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    HStack(spacing: 14) {
                        Toggle(
                            "Lí thuyết",
                            isOn: Binding(
                                get: { hasLectureDraft },
                                set: { newValue in
                                    withAnimation(.easeOut(duration: 0.16)) {
                                        hasLectureDraft = newValue
                                    }
                                    commitMetadataEdits()
                                }
                            )
                        )
                        .toggleStyle(.checkbox)

                        Toggle(
                            "Thực hành",
                            isOn: Binding(
                                get: { hasPracticeDraft },
                                set: { newValue in
                                    withAnimation(.easeOut(duration: 0.16)) {
                                        hasPracticeDraft = newValue
                                    }
                                    commitMetadataEdits()
                                }
                            )
                        )
                        .toggleStyle(.checkbox)
                    }
                    .frame(height: 22)
                }

                Spacer(minLength: 0)
            }

            if hasLectureDraft && hasPracticeDraft {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 14) {
                        lectureFieldsRow(roomWidth: 96)
                        practiceFieldsRow(roomWidth: 96)
                    }
                    VStack(spacing: 8) {
                        lectureFieldsRow(roomWidth: 120)
                        practiceFieldsRow(roomWidth: 120)
                    }
                }
            } else if hasLectureDraft {
                lectureFieldsRow(roomWidth: 130)
            } else if hasPracticeDraft {
                practiceFieldsRow(roomWidth: 130)
            }

            Divider()

            HStack(spacing: DesignTokens.spaceM) {
                Text("Chế độ tính điểm")
                    .font(.callout.weight(.medium))
                    .foregroundStyle(.secondary)

                Spacer()

                Picker(
                    "Chế độ tính điểm",
                    selection: Binding(
                        get: { course.mode },
                        set: { store.setCourseMode(courseID: course.id, mode: $0) }
                    )
                ) {
                    ForEach(GradingMode.allCases) { mode in
                        Text(mode.displayName).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 250)
            }
        }
        .padding(14)
        .background(Color.primary.opacity(0.04))
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    private func editField(_ label: String, text: Binding<String>, placeholder: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
            TextField(label, text: text, prompt: Text(placeholder))
                .textFieldStyle(.roundedBorder)
                .onChange(of: text.wrappedValue) { _, _ in
                    commitMetadataEdits()
                }
        }
    }

    private func lectureFieldsRow(roomWidth: CGFloat) -> some View {
        HStack(spacing: 8) {
            editField("GV lí thuyết", text: $lectureLecturerDraft, placeholder: "Tùy chọn")
            editField("Phòng LT", text: $lectureRoomDraft, placeholder: "C802")
                .frame(width: roomWidth)
        }
    }

    private func practiceFieldsRow(roomWidth: CGFloat) -> some View {
        HStack(spacing: 8) {
            editField("GV thực hành", text: $practiceLecturerDraft, placeholder: "Tùy chọn")
            editField("Phòng TH", text: $practiceRoomDraft, placeholder: "C402")
                .frame(width: roomWidth)
        }
    }

    private func syncDraftsFromCourse() {
        nameDraft = course.name
        codeDraft = course.code
        groupDraft = course.group
        subGroupDraft = course.subGroup
        hasLectureDraft = course.hasLecture
        hasPracticeDraft = course.hasPractice
        lectureLecturerDraft = course.lectureLecturer
        lectureRoomDraft = course.lectureRoom
        practiceLecturerDraft = course.practiceLecturer
        practiceRoomDraft = course.practiceRoom
        creditsDraft = course.credits
    }

    private func commitMetadataEdits() {
        let trimmedName = nameDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty else { return }
        store.updateCourseMetadata(
            courseID: course.id,
            name: trimmedName,
            code: codeDraft,
            group: groupDraft,
            subGroup: subGroupDraft,
            hasLecture: hasLectureDraft,
            hasPractice: hasPracticeDraft,
            lectureLecturer: lectureLecturerDraft,
            lectureRoom: lectureRoomDraft,
            practiceLecturer: practiceLecturerDraft,
            practiceRoom: practiceRoomDraft,
            credits: creditsDraft
        )
    }

    private var scoreSummaryCard: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .center, spacing: DesignTokens.spaceL) {
                scorePrimaryNumber
                Spacer(minLength: DesignTokens.spaceM)
                scoreSupportingInfo(alignment: .trailing)
            }
            VStack(alignment: .leading, spacing: DesignTokens.spaceS) {
                scorePrimaryNumber
                scoreSupportingInfo(alignment: .leading)
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.primary.opacity(0.04))
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    @ViewBuilder
    private var scorePrimaryNumber: some View {
        if course.mode == .gamify {
            let summary = store.gamifySummary(for: course)
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(GradeFormatter.formatScore(summary.grade, minFractionDigits: 1, maxFractionDigits: 1))
                    .font(.system(size: 40, weight: .bold))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                Text("/ 10")
                    .font(.body)
                    .foregroundStyle(.secondary)
            }
        } else {
            let summary = store.weightedSummary(for: course)
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(GradeFormatter.formatScore(summary.accumulatedScore, minFractionDigits: 1, maxFractionDigits: 1))
                    .font(.system(size: 40, weight: .bold))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                Text("/ 10")
                    .font(.body)
                    .foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder
    private func scoreSupportingInfo(alignment: HorizontalAlignment) -> some View {
        if course.mode == .gamify {
            let summary = store.gamifySummary(for: course)
            VStack(alignment: alignment, spacing: 4) {
                HStack(spacing: 8) {
                    if let tier = summary.tier {
                        Circle()
                            .fill(Color(hex: tier.colorHex))
                            .frame(width: 8, height: 8)
                        Text(tier.title)
                            .font(.callout.weight(.medium))
                            .foregroundStyle(.primary)
                    } else {
                        Text("Chưa có hạng")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }

                    if summary.hasPassed {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                    }
                }

                if let letterGrade = summary.letterGrade {
                    Text(letterGrade.displayText)
                        .font(.callout.weight(.medium))
                        .foregroundStyle(letterGrade.isPassing ? Color.primary : Color.orange)
                } else if let hint = summary.combinedTargetHint {
                    Text(hint)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }

                if let gradeAHint = summary.gradeAHint {
                    Text(gradeAHint)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }
        } else {
            let summary = store.weightedSummary(for: course)
            VStack(alignment: alignment, spacing: 4) {
                Text("Điểm tích lũy hiện tại")
                    .font(.callout)
                    .foregroundStyle(.secondary)

                if let letterGrade = summary.letterGrade {
                    Text(letterGrade.displayText)
                        .font(.callout.weight(.medium))
                        .foregroundStyle(letterGrade.isPassing ? Color.primary : Color.orange)
                } else if let hint = summary.combinedTargetHint {
                    Text(hint)
                        .font(.callout.weight(.medium))
                        .foregroundStyle(summary.isPassingImpossible ? Color.orange : Color.primary)
                }
            }
        }
    }

    private func metadataItems() -> [(label: String, value: String)] {
        var items: [(String, String)] = []
        if let credits = course.credits, credits > 0 { items.append(("Tín chỉ", "\(credits)")) }
        if !course.group.isEmpty { items.append(("Nhóm", course.group)) }
        if !course.subGroup.isEmpty { items.append(("Tổ", course.subGroup)) }
        if course.hasLecture {
            items.append(("Lí thuyết", formatClassSummary(lecturer: course.lectureLecturer, room: course.lectureRoom)))
        }
        if course.hasPractice {
            items.append(("Thực hành", formatClassSummary(lecturer: course.practiceLecturer, room: course.practiceRoom)))
        }
        return items
    }

    private func formatClassSummary(lecturer: String, room: String) -> String {
        let cleanLecturer = lecturer.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanRoom = room.trimmingCharacters(in: .whitespacesAndNewlines)
        switch (cleanLecturer.isEmpty, cleanRoom.isEmpty) {
        case (false, false):
            return "\(cleanLecturer) (\(cleanRoom))"
        case (false, true):
            return cleanLecturer
        case (true, false):
            return cleanRoom
        case (true, true):
            return "Chưa xếp"
        }
    }

    private var whatIfSimulationSection: some View {
        DisclosureGroup("Thử kịch bản điểm", isExpanded: $showWhatIf) {
            VStack(alignment: .leading, spacing: 12) {
                Text("Chỉ dùng để xem thử, không làm thay đổi điểm thật.")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                if course.mode == .gamify {
                    gamifyWhatIfBody
                } else {
                    weightedWhatIfBody
                }
            }
            .padding(.top, 8)
        }
        .padding(14)
        .background(Color.primary.opacity(0.03))
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(Color(nsColor: .separatorColor).opacity(0.6), lineWidth: 1)
        )
    }

    @ViewBuilder
    private var weightedWhatIfBody: some View {
        let simulatedComponents: [GradeComponent] = course.components.map { component in
            var copy = component
            if let simScore = simulatedScores[component.id] {
                copy.score = simScore
            }
            return copy
        }
        let simSummary = GradeCalculatorEngine.calculateWeighted(
            components: simulatedComponents,
            passingScore: store.data.standardPreset.passingScore,
            gradeATargetScore: store.data.standardPreset.gradeATargetScore
        )
        let simLetter = LetterGradeResult.from(score: simSummary.accumulatedScore)

        VStack(alignment: .leading, spacing: 10) {
            ForEach(course.components) { component in
                let activeValue = simulatedScores[component.id] ?? component.score ?? 0
                let isOverridden = simulatedScores[component.id] != nil
                HStack(spacing: 12) {
                    Text(component.name.isEmpty ? "Đầu điểm" : component.name)
                        .font(.callout)
                        .frame(width: 120, alignment: .leading)
                        .lineLimit(1)

                    Slider(
                        value: Binding(
                            get: { activeValue },
                            set: { newValue in
                                simulatedScores[component.id] = (newValue * 10).rounded() / 10.0
                            }
                        ),
                        in: 0...10,
                        step: 0.1
                    )

                    Text(GradeFormatter.formatScore(activeValue, minFractionDigits: 1, maxFractionDigits: 1))
                        .font(.callout.weight(isOverridden ? .semibold : .regular))
                        .monospacedDigit()
                        .foregroundStyle(isOverridden ? Color.accentColor : Color.secondary)
                        .frame(width: 40, alignment: .trailing)
                }
            }

            Divider()

            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Tổng kết dự kiến: \(GradeFormatter.formatScore(simSummary.accumulatedScore, minFractionDigits: 1, maxFractionDigits: 1)) / 10")
                        .font(.callout.weight(.semibold))
                        .monospacedDigit()
                    Text(simLetter.displayText)
                        .font(.caption)
                        .foregroundStyle(simLetter.isPassing ? Color.green : Color.orange)
                }

                Spacer()

                if !simulatedScores.isEmpty {
                    Button("Đặt lại") {
                        simulatedScores.removeAll()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }
        }
    }

    @ViewBuilder
    private var gamifyWhatIfBody: some View {
        let previewXP = min(Course.maxXPValue, max(0, course.totalXP + simulatedExtraXP))
        let simSummary = GradeCalculatorEngine.calculateGamify(
            xp: previewXP,
            preset: store.data.gamifyPreset,
            gradeATargetScore: store.data.standardPreset.gradeATargetScore
        )
        let simLetter = LetterGradeResult.from(score: simSummary.grade)

        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                Text("Cộng thêm XP")
                    .font(.callout)
                    .frame(width: 110, alignment: .leading)

                Slider(value: $simulatedExtraXP, in: 0...60, step: 0.5)

                Text("+\(GradeFormatter.formatScore(simulatedExtraXP, minFractionDigits: 0, maxFractionDigits: 1)) XP")
                    .font(.callout.weight(.semibold))
                    .monospacedDigit()
                    .frame(width: 72, alignment: .trailing)
            }

            HStack(spacing: 8) {
                ForEach([5.0, 10.0, 20.0], id: \.self) { step in
                    Button("+\(Int(step))") {
                        simulatedExtraXP = min(130, simulatedExtraXP + step)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }

                Spacer()

                if simulatedExtraXP > 0 {
                    Button("Đặt lại") {
                        simulatedExtraXP = 0
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }

            Divider()

            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Dự kiến: \(GradeFormatter.formatScore(previewXP, minFractionDigits: 0, maxFractionDigits: 1)) XP, điểm \(GradeFormatter.formatScore(simSummary.grade, minFractionDigits: 1, maxFractionDigits: 1)) / 10")
                        .font(.callout.weight(.semibold))
                        .monospacedDigit()
                    Text(simLetter.displayText)
                        .font(.caption)
                        .foregroundStyle(simLetter.isPassing ? Color.green : Color.orange)
                }

                Spacer()

                if let tier = simSummary.tier {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(Color(hex: tier.colorHex))
                            .frame(width: 8, height: 8)
                        Text(tier.title)
                            .font(.caption.weight(.medium))
                    }
                }
            }
        }
    }
}

private struct MetadataStrip: View {
    let items: [(label: String, value: String)]

    var body: some View {
        MetadataFlowLayout(horizontalSpacing: 16, verticalSpacing: 4) {
            ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                HStack(spacing: 4) {
                    Text(item.label)
                        .foregroundStyle(.secondary)
                    Text(item.value)
                        .foregroundStyle(.primary)
                }
                .font(.callout)
            }
        }
    }
}

private struct MetadataFlowLayout: Layout {
    var horizontalSpacing: CGFloat = 16
    var verticalSpacing: CGFloat = 4

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var currentX: CGFloat = 0
        var currentY: CGFloat = 0
        var rowHeight: CGFloat = 0
        var totalWidth: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if currentX > 0 && currentX + size.width > maxWidth {
                currentX = 0
                currentY += rowHeight + verticalSpacing
                rowHeight = 0
            }
            totalWidth = max(totalWidth, currentX + size.width)
            currentX += size.width + horizontalSpacing
            rowHeight = max(rowHeight, size.height)
        }
        return CGSize(width: totalWidth, height: currentY + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var currentX = bounds.minX
        var currentY = bounds.minY
        var rowHeight: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if currentX > bounds.minX && currentX + size.width > bounds.maxX {
                currentX = bounds.minX
                currentY += rowHeight + verticalSpacing
                rowHeight = 0
            }
            subview.place(at: CGPoint(x: currentX, y: currentY), proposal: ProposedViewSize(size))
            currentX += size.width + horizontalSpacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}
