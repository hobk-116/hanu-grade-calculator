import SwiftUI
import GradeCalculatorCore
import GradeCalculatorSymbols

private enum CourseDetailTab: String, CaseIterable, Identifiable {
    case gradesAndSchedule
    case notebook

    var id: String { rawValue }

    func localizedTitle(for language: AppLanguage) -> String {
        switch self {
        case .gradesAndSchedule: return language.pick("Điểm & Lịch", "Grades & Schedule")
        case .notebook: return language.pick("Sổ tay", "Notebook")
        }
    }
}

struct CourseDetailView: View {
    @Bindable var store: GradeStore
    let course: Course
    let semester: Semester
    @ScaledMetric(relativeTo: .largeTitle) private var heroScoreSize: CGFloat = 40

    @State private var selectedTab: CourseDetailTab = .gradesAndSchedule
    @State private var isEditing = false
    @State private var showSymbolPicker = false
    @State private var nameDraft = ""
    @State private var codeDraft = ""
    @State private var aliasDraft = ""
    @State private var symbolNameDraft: String? = nil
    @State private var groupDraft = ""
    @State private var subGroupDraft = ""
    @State private var departmentTrackIDDraft: String? = nil
    @State private var hasLectureDraft = true
    @State private var hasPracticeDraft = false
    @State private var lectureLecturerDraft = ""
    @State private var lectureRoomDraft = ""
    @State private var lectureWeekdayDraft: Int? = nil
    @State private var lectureShiftDraft = ""
    @State private var plannedLectureDraft: Int? = nil
    @State private var practiceLecturerDraft = ""
    @State private var practiceRoomDraft = ""
    @State private var practiceWeekdayDraft: Int? = nil
    @State private var practiceShiftDraft = ""
    @State private var plannedPracticeDraft: Int? = nil
    @State private var absenceLimitDraft: Double = 20
    @State private var excusedWeightDraft: Double = 0
    @State private var creditsDraft: Int? = nil
    @State private var excludeFromCumulativeGPADraft = false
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

                switch selectedTab {
                case .gradesAndSchedule:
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

                    Divider()
                        .padding(.vertical, DesignTokens.spaceXS)

                    CourseAttendanceAndEventsView(
                        store: store,
                        course: course,
                        semester: semester
                    )

                case .notebook:
                    CourseNotebookView(store: store, course: course)
                }
            }
            .padding(DesignTokens.spaceL)
            .frame(maxWidth: 1080, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .macOSDetailScrollEdgeStyle()
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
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

    // MARK: - Header & Section Picker

    private var headerSection: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: DesignTokens.spaceM) {
                headerTitleColumn
                Spacer(minLength: DesignTokens.spaceS)
                sectionSegmentedPicker
                editToggleButton
            }

            VStack(alignment: .leading, spacing: DesignTokens.spaceS) {
                HStack(alignment: .firstTextBaseline, spacing: DesignTokens.spaceM) {
                    headerTitleColumn
                    Spacer(minLength: DesignTokens.spaceS)
                    editToggleButton
                }
                sectionSegmentedPicker
            }
        }
    }

    private var headerTitleColumn: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .center, spacing: 10) {
                Button {
                    showSymbolPicker = true
                } label: {
                    AppSymbolImage(course.resolvedSymbolName)
                        .font(.callout.weight(.semibold))
                        .foregroundStyle(Color.accentColor)
                        .frame(width: 28, height: 28)
                        .background(
                            Color.primary.opacity(0.06),
                            in: RoundedRectangle(cornerRadius: 7, style: .continuous)
                        )
                }
                .buttonStyle(.plain)
                .help(store.L("Đổi biểu tượng môn học", "Change course symbol"))
                .accessibilityLabel(store.L("Đổi biểu tượng môn học", "Change course symbol"))
                .popover(isPresented: $showSymbolPicker, arrowEdge: .bottom) {
                    MacCourseSymbolPickerPopover(
                        courseName: course.name,
                        courseCode: course.code,
                        language: store.language,
                        selectedSymbolName: Binding(
                            get: { course.symbolName },
                            set: { newSymbol in
                                symbolNameDraft = newSymbol
                                store.updateCourseSymbol(courseID: course.id, symbolName: newSymbol)
                            }
                        )
                    )
                }

                Text(course.name)
                    .font(.title2.bold())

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
    }

    private var sectionSegmentedPicker: some View {
        Picker(store.L("Phân khu", "Section"), selection: $selectedTab) {
            ForEach(CourseDetailTab.allCases) { tab in
                if tab == .notebook {
                    AppSymbolLabel(tab.localizedTitle(for: store.language), symbol: "spiralbound.book.tabs").tag(tab)
                } else {
                    Text(tab.localizedTitle(for: store.language)).tag(tab)
                }
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .fixedSize()
    }

    @ViewBuilder
    private var editToggleButton: some View {
        if isEditing {
            Button(store.L("Xong", "Done")) {
                commitMetadataEdits()
                withAnimation(.easeOut(duration: 0.16)) {
                    isEditing = false
                }
            }
            .buttonStyle(.borderedProminent)
            .disabled(nameDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            .fixedSize()
        } else {
            Button(store.L("Chỉnh sửa", "Edit")) {
                syncDraftsFromCourse()
                withAnimation(.easeOut(duration: 0.16)) {
                    isEditing = true
                }
            }
            .buttonStyle(.bordered)
            .fixedSize()
        }
    }

    // MARK: - Course Edit Panel

    private var courseEditPanel: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                editField(store.L("Tên môn học", "Course Name"), text: $nameDraft, placeholder: store.L("Bắt buộc", "Required"))
                editField(store.L("Mã môn học", "Course Code"), text: $codeDraft, placeholder: "INT3306")
                    .frame(width: 120)
                editField(store.L("Alias", "Alias"), text: $aliasDraft, placeholder: "CAL")
                    .frame(width: 78)
                VStack(alignment: .leading, spacing: 4) {
                    Text(store.L("Tín chỉ", "Credits"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    OptionalIntDraftField(
                        placeholder: "3",
                        value: creditsDraft,
                        minValue: 1,
                        maxValue: 20,
                        alignment: .trailing,
                        accessibilityLabel: store.L("Số tín chỉ", "Credits")
                    ) { newCredits in
                        creditsDraft = newCredits
                        commitMetadataEdits()
                    }
                }
                .frame(width: 78)
            }

            HStack(spacing: 10) {
                editField(store.L("Nhóm", "Group"), text: $groupDraft, placeholder: "01.2025")
                    .frame(width: 100)
                editField(store.L("Tổ", "Subgroup"), text: $subGroupDraft, placeholder: "02")
                    .frame(width: 72)

                VStack(alignment: .leading, spacing: 6) {
                    Text(store.L("Hình thức lớp", "Class Format"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    HStack(spacing: 14) {
                        Toggle(
                            store.L("Lí thuyết", "Lecture"),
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
                            store.L("Thực hành", "Practice"),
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
                Picker(store.L("Khoa / Hệ ca học", "Shift Track"), selection: Binding(
                    get: { departmentTrackIDDraft },
                    set: { newValue in
                        departmentTrackIDDraft = newValue
                        commitMetadataEdits()
                    }
                )) {
                    Text(store.L("Theo hồ sơ mặc định", "Use Default Profile Track")).tag(Optional<String>.none)
                    ForEach(store.data.shiftSchedules) { track in
                        Text(track.name).tag(Optional(track.id))
                    }
                }
                .frame(maxWidth: 260)

                Stepper(value: Binding(
                    get: { Int(absenceLimitDraft.rounded()) },
                    set: { newValue in
                        absenceLimitDraft = Double(newValue)
                        commitMetadataEdits()
                    }
                ), in: 0...100, step: 5) {
                    Text(store.L("Ngưỡng vắng: \(Int(absenceLimitDraft))%", "Absence Limit: \(Int(absenceLimitDraft))%"))
                        .font(.callout)
                        .monospacedDigit()
                }

                Toggle(store.L("Tính vắng có phép (0,5)", "Count Excused (0.5)"), isOn: Binding(
                    get: { excusedWeightDraft > 0 },
                    set: { enabled in
                        excusedWeightDraft = enabled ? 0.5 : 0
                        commitMetadataEdits()
                    }
                ))
                .toggleStyle(.checkbox)

                Spacer(minLength: 0)
            }

            Divider()

            HStack(spacing: DesignTokens.spaceM) {
                Text(store.L("Chế độ tính điểm", "Grading Mode"))
                    .font(.callout.weight(.medium))
                    .foregroundStyle(.secondary)

                Spacer()

                Picker(
                    store.L("Chế độ tính điểm", "Grading Mode"),
                    selection: Binding(
                        get: { course.mode },
                        set: { store.setCourseMode(courseID: course.id, mode: $0) }
                    )
                ) {
                    ForEach(GradingMode.allCases) { mode in
                        Text(mode.displayName(for: store.language)).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
            }

            Toggle(
                store.L("Không tính vào GPA", "Exclude from GPA"),
                isOn: Binding(
                    get: { excludeFromCumulativeGPADraft },
                    set: { newValue in
                        excludeFromCumulativeGPADraft = newValue
                        commitMetadataEdits()
                    }
                )
            )
            .toggleStyle(.checkbox)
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
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                editField(store.L("GV lí thuyết", "Lecture Instructor"), text: $lectureLecturerDraft, placeholder: store.L("Tùy chọn", "Optional"))
                editField(store.L("Phòng LT", "Lecture Room"), text: $lectureRoomDraft, placeholder: "C802")
                    .frame(width: roomWidth)
            }
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(store.L("Thứ LT", "Lec Day"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Picker(store.L("Thứ LT", "Lec Day"), selection: Binding(
                        get: { lectureWeekdayDraft },
                        set: { lectureWeekdayDraft = $0; commitMetadataEdits() }
                    )) {
                        Text("–").tag(Optional<Int>.none)
                        ForEach(ScheduleWeekday.allCases) { day in
                            Text(day.localizedTitle(for: store.language)).tag(Optional(day.rawValue))
                        }
                    }
                    .labelsHidden()
                    .frame(width: 105)
                }
                editField(store.L("Ca LT", "Lec Shift"), text: $lectureShiftDraft, placeholder: "Ca 2 / Ca 4-5")
                    .frame(width: 115)
                VStack(alignment: .leading, spacing: 4) {
                    Text(store.L("Số buổi LT", "Lec Sessions"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    OptionalIntDraftField(
                        placeholder: "15",
                        value: plannedLectureDraft,
                        minValue: 0,
                        maxValue: 60,
                        alignment: .trailing,
                        accessibilityLabel: store.L("Tổng số buổi lí thuyết", "Planned Lecture Sessions")
                    ) { newVal in
                        plannedLectureDraft = newVal
                        commitMetadataEdits()
                    }
                }
                .frame(width: 72)
                Spacer(minLength: 0)
            }
        }
    }

    private func practiceFieldsRow(roomWidth: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                editField(store.L("GV thực hành", "Practice Instructor"), text: $practiceLecturerDraft, placeholder: store.L("Tùy chọn", "Optional"))
                editField(store.L("Phòng TH", "Practice Room"), text: $practiceRoomDraft, placeholder: "C402")
                    .frame(width: roomWidth)
            }
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(store.L("Thứ TH", "Tut Day"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Picker(store.L("Thứ TH", "Tut Day"), selection: Binding(
                        get: { practiceWeekdayDraft },
                        set: { practiceWeekdayDraft = $0; commitMetadataEdits() }
                    )) {
                        Text("–").tag(Optional<Int>.none)
                        ForEach(ScheduleWeekday.allCases) { day in
                            Text(day.localizedTitle(for: store.language)).tag(Optional(day.rawValue))
                        }
                    }
                    .labelsHidden()
                    .frame(width: 105)
                }
                editField(store.L("Ca TH", "Tut Shift"), text: $practiceShiftDraft, placeholder: "Ca 3")
                    .frame(width: 115)
                VStack(alignment: .leading, spacing: 4) {
                    Text(store.L("Số buổi TH", "Tut Sessions"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    OptionalIntDraftField(
                        placeholder: "15",
                        value: plannedPracticeDraft,
                        minValue: 0,
                        maxValue: 60,
                        alignment: .trailing,
                        accessibilityLabel: store.L("Tổng số buổi thực hành", "Planned Tutorial Sessions")
                    ) { newVal in
                        plannedPracticeDraft = newVal
                        commitMetadataEdits()
                    }
                }
                .frame(width: 72)
                Spacer(minLength: 0)
            }
        }
    }

    private func syncDraftsFromCourse() {
        nameDraft = course.name
        codeDraft = course.code
        aliasDraft = course.alias
        symbolNameDraft = course.symbolName
        groupDraft = course.group
        subGroupDraft = course.subGroup
        departmentTrackIDDraft = course.departmentTrackID
        hasLectureDraft = course.hasLecture
        hasPracticeDraft = course.hasPractice
        lectureLecturerDraft = course.lectureLecturer
        lectureRoomDraft = course.lectureRoom
        lectureWeekdayDraft = course.lectureWeekday
        lectureShiftDraft = course.lectureShiftCode
        plannedLectureDraft = course.plannedLectureCount > 0 ? course.plannedLectureCount : nil
        practiceLecturerDraft = course.practiceLecturer
        practiceRoomDraft = course.practiceRoom
        practiceWeekdayDraft = course.practiceWeekday
        practiceShiftDraft = course.practiceShiftCode
        plannedPracticeDraft = course.plannedPracticeCount > 0 ? course.plannedPracticeCount : nil
        absenceLimitDraft = course.absenceLimitPercent
        excusedWeightDraft = course.excusedAbsencePenaltyWeight
        creditsDraft = course.credits
        excludeFromCumulativeGPADraft = course.excludeFromCumulativeGPA
    }

    private func commitMetadataEdits() {
        let trimmedName = nameDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty else { return }
        store.updateCourseFromForm(
            courseID: course.id,
            payload: CourseFormPayload(
                semesterID: semester.id,
                name: trimmedName,
                code: codeDraft,
                group: groupDraft,
                subGroup: subGroupDraft,
                credits: creditsDraft,
                hasLecture: hasLectureDraft,
                hasPractice: hasPracticeDraft,
                lectureLecturer: lectureLecturerDraft,
                lectureRoom: lectureRoomDraft,
                practiceLecturer: practiceLecturerDraft,
                practiceRoom: practiceRoomDraft,
                mode: course.mode,
                customComponents: nil,
                excludeFromCumulativeGPA: excludeFromCumulativeGPADraft,
                alias: aliasDraft,
                symbolName: .some(symbolNameDraft),
                departmentTrackID: .some(departmentTrackIDDraft),
                lectureWeekday: .some(lectureWeekdayDraft),
                lectureShiftCode: lectureShiftDraft,
                plannedLectureCount: plannedLectureDraft ?? 0,
                practiceWeekday: .some(practiceWeekdayDraft),
                practiceShiftCode: practiceShiftDraft,
                plannedPracticeCount: plannedPracticeDraft ?? 0,
                absenceLimitPercent: absenceLimitDraft,
                excusedAbsencePenaltyWeight: excusedWeightDraft
            )
        )
    }

    // MARK: - Score Summary Card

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
                    .font(.system(size: heroScoreSize, weight: .bold))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                Text("/ 10")
                    .font(.body)
                    .foregroundStyle(.secondary)
            }
        } else {
            let summary = store.weightedSummary(for: course)
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(summary.enteredCount == 0 ? "-" : GradeFormatter.formatScore(summary.accumulatedScore, minFractionDigits: 1, maxFractionDigits: 1))
                    .font(.system(size: heroScoreSize, weight: .bold))
                    .monospacedDigit()
                    .foregroundStyle(summary.enteredCount == 0 ? Color.secondary : Color.primary)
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
                        Text(tier.localizedTitle(for: store.language))
                            .font(.callout.weight(.medium))
                            .foregroundStyle(.primary)
                    } else {
                        Text(store.L("Chưa có hạng", "No Rank"))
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
                Text(store.L("Điểm tích lũy hiện tại", "Current Accumulated Score"))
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
        if let credits = course.credits, credits > 0 { items.append((store.L("Tín chỉ", "Credits"), "\(credits)")) }
        if !course.group.isEmpty { items.append((store.L("Nhóm", "Group"), course.group)) }
        if !course.subGroup.isEmpty { items.append((store.L("Tổ", "Subgroup"), course.subGroup)) }
        if course.hasLecture {
            items.append((store.L("Lí thuyết", "Lecture"), GradeFormatter.formatClassSummary(lecturer: course.lectureLecturer, room: course.lectureRoom) ?? store.L("Chưa xếp", "Unassigned")))
        }
        if course.hasPractice {
            items.append((store.L("Thực hành", "Practice"), GradeFormatter.formatClassSummary(lecturer: course.practiceLecturer, room: course.practiceRoom) ?? store.L("Chưa xếp", "Unassigned")))
        }
        return items
    }

    // MARK: - What-If Simulation

    private var whatIfSimulationSection: some View {
        DisclosureGroup(store.L("Thử kịch bản điểm", "What-If Scenario"), isExpanded: $showWhatIf) {
            VStack(alignment: .leading, spacing: 12) {
                Text(store.L("Chỉ dùng để xem thử, không làm thay đổi điểm thật.", "For preview only; does not change your actual grades."))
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
        .overlay {
            RoundedRectangle(cornerRadius: DesignTokens.radiusL)
                .strokeBorder(Color(nsColor: .separatorColor).opacity(0.6), lineWidth: 1)
        }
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
                    Text(component.name.isEmpty ? store.L("Đầu điểm", "Component") : component.name)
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
                    Text(store.L(
                        "Tổng kết dự kiến: \(GradeFormatter.formatScore(simSummary.accumulatedScore, minFractionDigits: 1, maxFractionDigits: 1)) / 10",
                        "Projected Final: \(GradeFormatter.formatScore(simSummary.accumulatedScore, minFractionDigits: 1, maxFractionDigits: 1)) / 10"
                    ))
                        .font(.callout.weight(.semibold))
                        .monospacedDigit()
                    Text(simLetter.displayText)
                        .font(.caption)
                        .foregroundStyle(simLetter.isPassing ? Color.green : Color.orange)
                }

                Spacer()

                if !simulatedScores.isEmpty {
                    Button(store.L("Đặt lại", "Reset")) {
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
                Text(store.L("Cộng thêm EXP", "Add Extra EXP"))
                    .font(.callout)
                    .frame(width: 110, alignment: .leading)

                Slider(value: $simulatedExtraXP, in: 0...130, step: 0.5)

                Text("+\(GradeFormatter.formatScore(simulatedExtraXP, minFractionDigits: 0, maxFractionDigits: 1)) EXP")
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
                    Button(store.L("Đặt lại", "Reset")) {
                        simulatedExtraXP = 0
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }

            Divider()

            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(store.L(
                        "Dự kiến: \(GradeFormatter.formatScore(previewXP, minFractionDigits: 0, maxFractionDigits: 1)) EXP, điểm \(GradeFormatter.formatScore(simSummary.grade, minFractionDigits: 1, maxFractionDigits: 1)) / 10",
                        "Projected: \(GradeFormatter.formatScore(previewXP, minFractionDigits: 0, maxFractionDigits: 1)) EXP, grade \(GradeFormatter.formatScore(simSummary.grade, minFractionDigits: 1, maxFractionDigits: 1)) / 10"
                    ))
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
                        Text(tier.localizedTitle(for: store.language))
                            .font(.caption.weight(.medium))
                    }
                }
            }
        }
    }
}
