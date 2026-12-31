import SwiftUI
import GradeCalculatorCore
import GradeCalculatorSymbols

struct CourseAttendanceAndEventsView: View {
    @Bindable var store: GradeStore
    let course: Course
    let semester: Semester

    @State private var eventFilter: ScheduleEventFilter = .all
    @State private var showSimulator = false
    @State private var simUnexcused = 0
    @State private var simLate = 0
    @State private var simExcused = 0
    @State private var showAddEventSheet = false
    @State private var addEventKind: AcademicEventKind = .deadline
    @State private var editingEvent: AcademicEvent?
    @State private var expandedChecklistEventIDs: Set<UUID> = []
    @State private var checklistDrafts: [UUID: String] = [:]
    @State private var generationFeedback: String?
    @State private var shiftWeekEvent: AcademicEvent?
    @State private var shiftFeedbackMessage: String?

    private var summary: AttendanceSummary {
        store.attendanceSummary(for: course, semester: semester)
    }

    private var simulation: AttendanceSimulationResult {
        store.simulateAttendance(
            for: course,
            semester: semester,
            extraUnexcused: simUnexcused,
            extraLate: simLate,
            extraExcused: simExcused
        )
    }

    private var filteredEvents: [AcademicEvent] {
        course.events.filter { eventFilter.matches($0.kind) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: DesignTokens.spaceM) {
            attendanceOverviewCard
            attendanceSimulatorCard
            eventsListCard
        }
        .sheet(isPresented: $showAddEventSheet) {
            EventFormSheet(
                store: store,
                fixedCourseID: course.id,
                initialKind: addEventKind
            )
        }
        .sheet(item: $editingEvent) { event in
            EventFormSheet(
                store: store,
                fixedCourseID: course.id,
                editingEvent: event
            )
        }
        .confirmationDialog(
            store.L("Dời buổi học sang tuần sau (+1 tuần)", "Move Session to Next Week (+1 Week)"),
            isPresented: Binding(
                get: { shiftWeekEvent != nil },
                set: { if !$0 { shiftWeekEvent = nil } }
            ),
            titleVisibility: .visible
        ) {
            if let event = shiftWeekEvent {
                let followingCount = store.followingSameKindSessionCount(courseID: course.id, event: event)
                Button(store.L("Chỉ buổi này", "This Session Only")) {
                    let res = store.shiftSessionsByOneWeek(courseID: course.id, eventID: event.id, scope: .thisOnly)
                    showShiftMessage(res)
                    shiftWeekEvent = nil
                }
                if followingCount > 0 {
                    Button(store.L("Từ buổi này về sau (\(followingCount + 1) buổi)", "This & Following (\(followingCount + 1) Sessions)")) {
                        let res = store.shiftSessionsByOneWeek(courseID: course.id, eventID: event.id, scope: .thisAndFollowing)
                        showShiftMessage(res)
                        shiftWeekEvent = nil
                    }
                }
            }
            Button(store.L("Hủy", "Cancel"), role: .cancel) {
                shiftWeekEvent = nil
            }
        }
        .alert(
            store.L("Đã cập nhật lịch học", "Schedule Updated"),
            isPresented: Binding(
                get: { shiftFeedbackMessage != nil },
                set: { if !$0 { shiftFeedbackMessage = nil } }
            )
        ) {
            Button("OK", role: .cancel) { shiftFeedbackMessage = nil }
        } message: {
            Text(shiftFeedbackMessage ?? "")
        }
    }

    private func showShiftMessage(_ result: SessionShiftResult) {
        guard result.shiftedCount > 0 else { return }
        if result.skippedHolidayWeeks > 0 {
            shiftFeedbackMessage = store.L(
                "Đã dời \(result.shiftedCount) buổi học và tự động tránh \(result.skippedHolidayWeeks) tuần trùng ngày nghỉ lễ/Tết.",
                "Shifted \(result.shiftedCount) sessions and automatically skipped \(result.skippedHolidayWeeks) holiday week(s)."
            )
        } else {
            shiftFeedbackMessage = store.L(
                "Đã dời \(result.shiftedCount) buổi học sang tuần tiếp theo.",
                "Shifted \(result.shiftedCount) sessions to the next week."
            )
        }
    }

    private var attendanceOverviewCard: some View {
        let healthTint = DashboardUI.color(for: summary.health)
        return VStack(alignment: .leading, spacing: DesignTokens.spaceSM) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    AppSymbolLabel(store.L("Chuyên cần & Lịch học", "Attendance & Schedule"), symbol: "chart.gantt")
                        .font(.headline)
                    Text(store.L(
                        "Độc lập hoàn toàn với điểm số, chỉ dùng để theo dõi điều kiện dự thi.",
                        "Independent from grading, tracks exam eligibility only."
                    ))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }

                Spacer()

                Label(summary.health.localizedTitle(for: store.language), systemImage: summary.health.sfSymbol)
                    .font(.caption.bold())
                    .foregroundStyle(healthTint)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(healthTint.opacity(0.14), in: Capsule())
            }

            MacBalancedMetricGrid {
                statBox(
                    label: store.L("Tiến độ buổi học", "Session Progress"),
                    value: summary.attendanceProgressText,
                    symbol: "person.and.board"
                )
                statBox(
                    label: store.L("Chuyên cần đã qua", "Attendance Rate"),
                    value: DashboardUI.formatPercent(summary.attendanceRateOnMarked)
                )
                statBox(
                    label: store.L("Ngân sách còn lại", "Remaining Budget"),
                    value: summary.isTracked
                        ? store.L("Nghỉ \(summary.canSkipCount), Muộn \(summary.canLateCount)", "Skip \(summary.canSkipCount), Late \(summary.canLateCount)")
                        : "-"
                )
                statBox(
                    label: store.L("Điểm phạt / Ngưỡng", "Penalty / Limit"),
                    value: "\(GradeFormatter.formatScore(summary.penaltyUsed, minFractionDigits: 0, maxFractionDigits: 1)) / \(GradeFormatter.formatScore(summary.maxAllowedPenalty, minFractionDigits: 0, maxFractionDigits: 1)) (\(Int(course.absenceLimitPercent))%)"
                )
            }

            HStack(spacing: DesignTokens.spaceS) {
                Button {
                    let added = store.generateRecurringSessions(forCourseID: course.id)
                    generationFeedback = added > 0
                        ? store.L("Đã tạo thêm \(added) buổi học theo lịch môn.", "Generated \(added) recurring sessions.")
                        : store.L("Lịch buổi học đã cập nhật hoặc chưa cấu hình Thứ/Ca học trong mục Chỉnh sửa.", "Sessions are up to date, or configure Weekday & Shift in Edit.")
                } label: {
                    Label(store.L("Tự sinh buổi học cả kỳ", "Generate Term Sessions"), systemImage: "wand.and.stars")
                }
                .buttonStyle(.bordered)
                .disabled(course.lectureWeekday == nil && course.practiceWeekday == nil)

                Menu {
                    ForEach(AcademicEventKind.allCases) { kind in
                        Button {
                            addEventKind = kind
                            showAddEventSheet = true
                        } label: {
                            Label(kind.localizedTitle(for: store.language), systemImage: kind.sfSymbol)
                        }
                    }
                } label: {
                    Label(store.L("Thêm sự kiện", "Add Event"), systemImage: "plus")
                }
                .menuStyle(.borderedButton)
                .fixedSize()

                Spacer()

                if summary.unmarkedPastCount > 0 {
                    Text(store.L("\(summary.unmarkedPastCount) buổi qua giờ chưa điểm danh", "\(summary.unmarkedPastCount) past unmarked"))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.orange)
                }
            }

            if let generationFeedback {
                Text(generationFeedback)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .macSurfaceCard()
    }

    private func statBox(label: String, value: String, symbol: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 4) {
                if let symbol { AppSymbolImage(symbol).accessibilityHidden(true) }
                Text(label)
            }
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.callout.bold())
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.85)
        }
        .padding(10)
        .frame(minWidth: 130, maxWidth: .infinity, alignment: .leading)
        .macInnerRowSurface(cornerRadius: DesignTokens.radiusM)
    }

    private var attendanceSimulatorCard: some View {
        let projTint = DashboardUI.color(for: simulation.projectedHealth)
        return DisclosureGroup(isExpanded: $showSimulator) {
            VStack(alignment: .leading, spacing: DesignTokens.spaceSM) {
                Text(store.L(
                    "Thử nghỉ thêm hoặc đi muộn ở các buổi sắp tới mà không làm thay đổi dữ liệu thật.",
                    "Simulate additional absences or lates on upcoming sessions without changing saved records."
                ))
                .font(.caption)
                .foregroundStyle(.secondary)

                ViewThatFits(in: .horizontal) {
                    HStack(spacing: DesignTokens.spaceM) {
                        simulatorSteppers
                    }
                    VStack(alignment: .leading, spacing: DesignTokens.spaceS) {
                        simulatorSteppers
                    }
                }

                Divider()

                HStack(spacing: DesignTokens.spaceM) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(store.L("Phạt dự kiến", "Projected Penalty"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text("\(GradeFormatter.formatScore(simulation.projectedPenaltyUsed, minFractionDigits: 0, maxFractionDigits: 1)) / \(GradeFormatter.formatScore(summary.maxAllowedPenalty, minFractionDigits: 0, maxFractionDigits: 1))")
                            .font(.callout.bold())
                            .monospacedDigit()
                    }

                    VStack(alignment: .leading, spacing: 2) {
                        Text(store.L("Còn lại sau giả lập", "Remaining After Simulation"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        SeparatedMetaLine(
                            parts: [
                                store.L("Nghỉ \(simulation.projectedCanSkipCount)", "Skip \(simulation.projectedCanSkipCount)"),
                                store.L("Muộn \(simulation.projectedCanLateCount)", "Late \(simulation.projectedCanLateCount)")
                            ],
                            color: DashboardUI.color(for: simulation.projectedHealth)
                        )
                        .font(.callout.bold())
                        .monospacedDigit()
                    }

                    Spacer()

                    Label(simulation.projectedHealth.localizedTitle(for: store.language), systemImage: simulation.projectedHealth.sfSymbol)
                        .font(.callout.bold())
                        .foregroundStyle(projTint)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(projTint.opacity(0.14), in: Capsule())

                    if simUnexcused > 0 || simLate > 0 || simExcused > 0 {
                        Button(store.L("Đặt lại", "Reset")) {
                            simUnexcused = 0
                            simLate = 0
                            simExcused = 0
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                }
            }
            .padding(.top, DesignTokens.spaceS)
        } label: {
            Label(store.L("Giả lập lịch chuyên cần", "Attendance Simulator"), systemImage: "slider.horizontal.below.square.and.square.filled")
                .font(.callout.weight(.semibold))
        }
        .macSurfaceCard()
    }

    @ViewBuilder
    private var simulatorSteppers: some View {
        Stepper(value: $simUnexcused, in: 0...20) {
            Text(store.L("Nghỉ không phép thêm: +\(simUnexcused)", "Extra unexcused: +\(simUnexcused)"))
                .monospacedDigit()
        }
        Stepper(value: $simLate, in: 0...20) {
            Text(store.L("Đi muộn thêm: +\(simLate)", "Extra late: +\(simLate)"))
                .monospacedDigit()
        }
        if course.excusedAbsencePenaltyWeight > 0 {
            Stepper(value: $simExcused, in: 0...20) {
                Text(store.L("Nghỉ có phép thêm: +\(simExcused)", "Extra excused: +\(simExcused)"))
                    .monospacedDigit()
            }
        }
    }

    private var eventsListCard: some View {
        VStack(alignment: .leading, spacing: DesignTokens.spaceSM) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .center, spacing: DesignTokens.spaceSM) {
                    eventsListHeaderTitle
                    Spacer(minLength: DesignTokens.spaceS)
                    eventsListFilterPicker
                }

                VStack(alignment: .leading, spacing: DesignTokens.spaceS) {
                    eventsListHeaderTitle
                    eventsListFilterPicker
                }
            }

            if filteredEvents.isEmpty {
                Text(store.L(
                    "Chưa có buổi học, deadline hay lịch thi nào cho bộ lọc này.",
                    "No sessions, deadlines, or exams match this filter."
                ))
                .font(.callout)
                .foregroundStyle(.secondary)
                .padding(.vertical, DesignTokens.spaceS)
            } else {
                VStack(spacing: DesignTokens.spaceS) {
                    ForEach(filteredEvents) { event in
                        courseEventRow(event)
                    }
                }
            }
        }
        .macSurfaceCard()
    }

    private var eventsListHeaderTitle: some View {
        Text(store.L("Nhật ký buổi học, Deadline & Thi (\(filteredEvents.count))", "Sessions, Deadlines & Exams (\(filteredEvents.count))"))
            .font(.headline)
            .monospacedDigit()
            .lineLimit(1)
            .layoutPriority(1)
    }

    private var eventsListFilterPicker: some View {
        Picker(store.L("Lọc sự kiện", "Filter Events"), selection: $eventFilter) {
            ForEach([ScheduleEventFilter.all, .lecture, .tutorial, .deadline, .exam]) { filter in
                Text(filter.localizedTitle(for: store.language)).tag(filter)
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .fixedSize()
    }

    private func courseEventRow(_ event: AcademicEvent) -> some View {
        let statusTint = DashboardUI.statusColor(for: event)
        let progress = event.checklistProgress
        let isChecklistExpanded = expandedChecklistEventIDs.contains(event.id)

        return VStack(alignment: .leading, spacing: DesignTokens.spaceS) {
            HStack(spacing: DesignTokens.spaceSM) {
                MacKindIconBadge(kind: event.kind)

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(event.title)
                            .font(.callout.weight(.medium))
                        if progress.total > 0 {
                            Button {
                                toggleChecklistExpand(event.id)
                            } label: {
                                Label("\(progress.completed)/\(progress.total)", systemImage: "checklist")
                                    .font(.caption.weight(.medium))
                                    .monospacedDigit()
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(Color.primary.opacity(0.07), in: Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    HStack(spacing: 8) {
                        SeparatedMetaLine(
                            parts: [
                                DashboardUI.formattedShortDate(event.startDate, language: store.language),
                                DashboardUI.formattedTimeRange(for: event, language: store.language)
                            ],
                            color: DashboardUI.color(for: event.kind)
                        )
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)

                        let defaultRoom = event.kind == .lecture ? course.lectureRoom : (event.kind == .tutorial ? course.practiceRoom : "")
                        let effectiveRoom = event.roomOverride.isEmpty ? defaultRoom : event.roomOverride
                        if !effectiveRoom.isEmpty {
                            Text(effectiveRoom)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        if let platform = event.submissionPlatform {
                            Text(platform.localizedTitle(for: store.language))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        if event.kind == .deadline && event.submissionStatus == .pending {
                            Text(DashboardUI.relativeCountdown(to: event.effectiveEndDate, language: store.language))
                                .font(.caption.weight(.semibold))
                                .monospacedDigit()
                                .foregroundStyle(event.isOverdue() ? .red : .orange)
                        }
                    }
                }

                Spacer(minLength: DesignTokens.spaceS)

                if event.kind == .deadline || event.kind == .exam {
                    Button {
                        toggleChecklistExpand(event.id)
                    } label: {
                        Label(store.L("Checklist", "Checklist"), systemImage: isChecklistExpanded ? "checklist.checked" : "checklist")
                            .labelStyle(.iconOnly)
                    }
                    .buttonStyle(.borderless)
                    .help(store.L("Mở checklist công việc con", "Toggle subtask checklist"))
                }

                if let url = URL(string: event.externalLink), !event.externalLink.isEmpty {
                    Link(destination: url) {
                        Label(store.L("Mở liên kết", "Open Link"), systemImage: "arrow.up.right.square")
                            .labelStyle(.iconOnly)
                    }
                }

                quickStatusControl(for: event, statusTint: statusTint)

                if event.kind.isAttendanceTracked {
                    Button {
                        shiftWeekEvent = event
                    } label: {
                        Label(store.L("Dời sang tuần sau (+1 tuần)…", "Move to Next Week (+1 Week)…"), systemImage: "arrow.right.to.line")
                            .labelStyle(.iconOnly)
                    }
                    .buttonStyle(.borderless)
                    .help(store.L("Dời sang tuần sau (+1 tuần)…", "Move to Next Week (+1 Week)…"))
                }

                Button {
                    editingEvent = event
                } label: {
                    Label(store.L("Sửa", "Edit"), systemImage: "pencil")
                        .labelStyle(.iconOnly)
                }
                .buttonStyle(.borderless)
            }

            if event.kind.isAttendanceTracked && (event.attendanceStatus == .excusedAbsent || event.attendanceStatus == .unexcusedAbsent) {
                HStack {
                    Spacer()
                    Toggle(
                        store.L("Không trừ CC", "No Penalty"),
                        isOn: Binding(
                            get: { event.exemptFromAttendancePenalty },
                            set: { newValue in
                                store.setAttendanceStatus(
                                    courseID: course.id,
                                    eventID: event.id,
                                    status: event.attendanceStatus,
                                    exemptFromPenalty: newValue
                                )
                            }
                        )
                    )
                    .toggleStyle(.switch)
                    .controlSize(.mini)
                    .font(.caption)
                    .foregroundStyle(event.exemptFromAttendancePenalty ? Color.accentColor : .secondary)
                }
            }

            if isChecklistExpanded {
                VStack(alignment: .leading, spacing: 6) {
                    Divider()
                    ForEach(event.checklist) { item in
                        HStack(spacing: 8) {
                            Button {
                                store.toggleChecklistItem(courseID: course.id, eventID: event.id, itemID: item.id)
                            } label: {
                                Label(
                                    item.title,
                                    systemImage: item.isCompleted ? "checkmark.square.fill" : "square"
                                )
                                .font(.callout)
                                .foregroundStyle(item.isCompleted ? .secondary : .primary)
                                .strikethrough(item.isCompleted)
                            }
                            .buttonStyle(.plain)

                            Spacer()

                            Button(role: .destructive) {
                                store.deleteChecklistItem(courseID: course.id, eventID: event.id, itemID: item.id)
                            } label: {
                                Label(store.L("Xóa mục", "Delete Item"), systemImage: "xmark.circle")
                                    .labelStyle(.iconOnly)
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.borderless)
                        }
                    }

                    HStack(spacing: 8) {
                        TextField(
                            store.L("Thêm việc cần làm…", "Add subtask…"),
                            text: Binding(
                                get: { checklistDrafts[event.id] ?? "" },
                                set: { checklistDrafts[event.id] = $0 }
                            )
                        )
                        .textFieldStyle(.roundedBorder)
                        .onSubmit { addChecklistDraft(for: event.id) }

                        Button(store.L("Thêm", "Add")) {
                            addChecklistDraft(for: event.id)
                        }
                        .controlSize(.small)
                        .disabled((checklistDrafts[event.id] ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
                .padding(.leading, 28)
            }
        }
        .padding(.horizontal, DesignTokens.spaceSM)
        .padding(.vertical, DesignTokens.spaceS)
        .macInnerRowSurface()
    }

    @ViewBuilder
    private func quickStatusControl(for event: AcademicEvent, statusTint: Color) -> some View {
        switch event.kind {
        case .lecture, .tutorial:
            Menu {
                ForEach(AttendanceStatus.allCases) { status in
                    Button {
                        store.setAttendanceStatus(courseID: course.id, eventID: event.id, status: status)
                    } label: {
                        Label(status.localizedTitle(for: store.language), systemImage: status.sfSymbol)
                    }
                }
            } label: {
                Text(event.localizedStatusLabel(language: store.language))
                    .font(.caption.weight(.semibold))
                    .lineLimit(1)
                    .foregroundStyle(statusTint)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(statusTint.opacity(0.14), in: Capsule())
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
        case .deadline:
            Menu {
                ForEach(SubmissionStatus.allCases) { status in
                    Button {
                        store.setSubmissionStatus(courseID: course.id, eventID: event.id, status: status)
                    } label: {
                        Label(status.localizedTitle(for: store.language), systemImage: status.sfSymbol)
                    }
                }
            } label: {
                Text(event.localizedStatusLabel(language: store.language))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(statusTint)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(statusTint.opacity(0.14), in: Capsule())
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
        case .exam:
            Menu {
                ForEach(ExamStatus.allCases) { status in
                    Button {
                        store.setExamStatus(courseID: course.id, eventID: event.id, status: status)
                    } label: {
                        Label(status.localizedTitle(for: store.language), systemImage: status.sfSymbol)
                    }
                }
            } label: {
                Text(event.examStatus.localizedTitle(for: store.language))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(statusTint)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(statusTint.opacity(0.14), in: Capsule())
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
        }
    }

    private func toggleChecklistExpand(_ id: UUID) {
        if expandedChecklistEventIDs.contains(id) {
            expandedChecklistEventIDs.remove(id)
        } else {
            expandedChecklistEventIDs.insert(id)
        }
    }

    private func addChecklistDraft(for eventID: UUID) {
        let text = (checklistDrafts[eventID] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        store.addChecklistItem(courseID: course.id, eventID: eventID, title: text)
        checklistDrafts[eventID] = ""
    }
}
