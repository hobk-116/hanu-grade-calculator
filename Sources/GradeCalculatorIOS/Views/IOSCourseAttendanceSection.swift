import SwiftUI
import GradeCalculatorCore
import GradeCalculatorSymbols

struct IOSCourseAttendanceSection: View {
    @Bindable var store: GradeStore
    let course: Course
    let semester: Semester?

    @State private var eventFilter: ScheduleEventFilter = .all
    @State private var showSimulator = false
    @State private var simUnexcused = 0
    @State private var simLate = 0
    @State private var simExcused = 0
    @State private var showAddEventSheet = false
    @State private var addEventKind: AcademicEventKind = .deadline
    @State private var editingEvent: AcademicEvent?
    @State private var expandedChecklists: Set<UUID> = []
    @State private var checklistDrafts: [UUID: String] = [:]
    @State private var generationFeedback: String?
    @State private var shiftTargetEvent: AcademicEvent?
    @State private var pendingShiftFollowingCount = 0
    @State private var showShiftScopeDialog = false
    @State private var shiftFeedbackMessage: String?
    @State private var hapticCount = 0

    private var calendar: Calendar { StudentDashboardEngine.hanuCalendar }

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
            overviewCard
            simulatorCard
            eventsCard
        }
        .sheet(isPresented: $showAddEventSheet) {
            IOSEventFormSheet(store: store, fixedCourseID: course.id, initialKind: addEventKind)
        }
        .sheet(item: $editingEvent) { event in
            IOSEventFormSheet(store: store, fixedCourseID: course.id, editingEvent: event)
        }
        .confirmationDialog(
            store.L("Dời sang tuần sau (+1 tuần)", "Shift to Next Week (+1 Week)"),
            isPresented: $showShiftScopeDialog,
            titleVisibility: .visible
        ) {
            Button(store.L("Chỉ buổi này", "This Session Only")) {
                performShift(scope: .thisOnly)
            }
            if pendingShiftFollowingCount > 0 {
                Button(store.L("Từ buổi này về sau (\(pendingShiftFollowingCount + 1) buổi)", "This & Following (\(pendingShiftFollowingCount + 1) sessions)")) {
                    performShift(scope: .thisAndFollowing)
                }
            }
            Button(store.L("Hủy", "Cancel"), role: .cancel) {
                shiftTargetEvent = nil
            }
        } message: {
            Text(store.L(
                "Nếu gặp Ngày nghỉ lễ / Tết, lịch sẽ tự động nhảy thêm 1 tuần nữa.",
                "If a session hits a holiday or break, it will skip an extra week automatically."
            ))
        }
        .alert(
            store.L("Đã cập nhật lịch học", "Schedule Updated"),
            isPresented: Binding(
                get: { shiftFeedbackMessage != nil },
                set: { if !$0 { shiftFeedbackMessage = nil } }
            )
        ) {
            Button(store.L("Đóng", "OK"), role: .cancel) {
                shiftFeedbackMessage = nil
            }
        } message: {
            Text(shiftFeedbackMessage ?? "")
        }
        .sensoryFeedback(.impact(weight: .light), trigger: hapticCount)
    }

    private var overviewCard: some View {
        let tint = DashboardUI.color(for: summary.health)
        return VStack(alignment: .leading, spacing: DesignTokens.spaceSM) {
            HStack {
                AppSymbolLabel(store.L("Chuyên cần & Lịch học", "Attendance & Schedule"), symbol: "chart.gantt")
                    .font(.headline)
                Spacer()
                Text(summary.health.compactBadgeTitle(for: store.language))
                    .font(.caption.bold())
                    .foregroundStyle(tint)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(tint.opacity(0.14), in: Capsule())
            }

            Text(store.L("Độc lập hoàn toàn với điểm số, chỉ theo dõi điều kiện dự thi.", "Independent from grades, tracks exam eligibility only."))
                .font(.caption)
                .foregroundStyle(.secondary)

            let columns = [GridItem(.flexible(), spacing: DesignTokens.spaceS), GridItem(.flexible(), spacing: DesignTokens.spaceS)]
            LazyVGrid(columns: columns, spacing: DesignTokens.spaceS) {
                statTile(
                    label: store.L("Tiến độ buổi học", "Progress"),
                    value: summary.attendanceProgressText
                )
                statTile(
                    label: store.L("Chuyên cần đã qua", "Attendance Rate"),
                    value: DashboardUI.formatPercent(summary.attendanceRateOnMarked)
                )
                statTile(
                    label: store.L("Ngân sách còn lại", "Remaining"),
                    value: summary.isTracked
                        ? store.L("Nghỉ \(summary.canSkipCount), Muộn \(summary.canLateCount)", "Skip \(summary.canSkipCount), Late \(summary.canLateCount)")
                        : "-"
                )
                statTile(
                    label: store.L("Phạt / Ngưỡng", "Penalty / Limit"),
                    value: "\(GradeFormatter.formatScore(summary.penaltyUsed, minFractionDigits: 0, maxFractionDigits: 1))/\(GradeFormatter.formatScore(summary.maxAllowedPenalty, minFractionDigits: 0, maxFractionDigits: 1)) (\(Int(course.absenceLimitPercent))%)"
                )
            }

            ViewThatFits(in: .horizontal) {
                HStack(spacing: DesignTokens.spaceS) {
                    generateButton.fixedSize(horizontal: true, vertical: false)
                    addEventMenu.fixedSize(horizontal: true, vertical: false)
                }
                VStack(spacing: DesignTokens.spaceS) {
                    generateButton
                    addEventMenu
                }
            }

            if let generationFeedback {
                Text(generationFeedback)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(DesignTokens.spaceM)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: .rect(cornerRadius: 14))
    }

    private var generateButton: some View {
                Button {
                    let added = store.generateRecurringSessions(forCourseID: course.id)
                    hapticCount += 1
                    generationFeedback = added > 0
                        ? store.L("Đã tạo thêm \(added) buổi học.", "Generated \(added) sessions.")
                        : store.L("Lịch buổi học đã cập nhật hoặc chưa cài Thứ/Ca trong mục Sửa.", "Up to date, or configure Weekday & Shift in Edit.")
                } label: {
                    Label(store.L("Sinh buổi học", "Generate Sessions"), systemImage: "wand.and.stars")
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.bordered)
                .disabled(course.lectureWeekday == nil && course.practiceWeekday == nil)
    }

    private var addEventMenu: some View {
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
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.borderedProminent)
    }

    private func statTile(label: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.subheadline.bold())
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.85)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(uiColor: .tertiarySystemGroupedBackground), in: .rect(cornerRadius: DesignTokens.radiusM))
    }

    private var simulatorCard: some View {
        let projTint = DashboardUI.color(for: simulation.projectedHealth)
        return DisclosureGroup(isExpanded: $showSimulator) {
            VStack(alignment: .leading, spacing: DesignTokens.spaceSM) {
                Text(store.L("Thử nghỉ thêm/muộn thêm buổi sắp tới mà không thay đổi dữ liệu thật.", "Test extra absences/lates on upcoming sessions without saving."))
                    .font(.caption)
                    .foregroundStyle(.secondary)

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

                Divider()

                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(store.L(
                            "Phạt dự kiến: \(GradeFormatter.formatScore(simulation.projectedPenaltyUsed, minFractionDigits: 0, maxFractionDigits: 1))/\(GradeFormatter.formatScore(summary.maxAllowedPenalty, minFractionDigits: 0, maxFractionDigits: 1))",
                            "Projected: \(GradeFormatter.formatScore(simulation.projectedPenaltyUsed, minFractionDigits: 0, maxFractionDigits: 1))/\(GradeFormatter.formatScore(summary.maxAllowedPenalty, minFractionDigits: 0, maxFractionDigits: 1))"
                        ))
                        .font(.subheadline.bold())
                        .monospacedDigit()
                        SeparatedMetaLine(
                            parts: [
                                store.L("Còn nghỉ \(simulation.projectedCanSkipCount)", "Skip \(simulation.projectedCanSkipCount) left"),
                                store.L("Còn muộn \(simulation.projectedCanLateCount)", "Late \(simulation.projectedCanLateCount) left")
                            ],
                            color: projTint
                        )
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text(simulation.projectedHealth.compactBadgeTitle(for: store.language))
                        .font(.caption.bold())
                        .foregroundStyle(projTint)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(projTint.opacity(0.14), in: Capsule())
                }

                if simUnexcused > 0 || simLate > 0 || simExcused > 0 {
                    Button(store.L("Đặt lại giả lập", "Reset Simulation")) {
                        simUnexcused = 0
                        simLate = 0
                        simExcused = 0
                    }
                    .buttonStyle(.bordered)
                }
            }
            .padding(.top, DesignTokens.spaceS)
        } label: {
            Label(store.L("Giả lập lịch chuyên cần", "Attendance Simulator"), systemImage: "slider.horizontal.below.square.and.square.filled")
                .font(.subheadline.weight(.semibold))
                .frame(minHeight: 44)
        }
        .padding(DesignTokens.spaceM)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: .rect(cornerRadius: 14))
    }

    private var eventsCard: some View {
        VStack(alignment: .leading, spacing: DesignTokens.spaceSM) {
            Text(store.L("Buổi học, Deadline & Thi (\(filteredEvents.count))", "Sessions, Deadlines & Exams (\(filteredEvents.count))"))
                .font(.headline)
                .monospacedDigit()

            ScrollView(.horizontal) {
                HStack(spacing: 6) {
                    ForEach([ScheduleEventFilter.all, .lecture, .tutorial, .deadline, .exam]) { filter in
                        let isSelected = eventFilter == filter
                        Button {
                            eventFilter = filter
                        } label: {
                            Text(filter.localizedTitle(for: store.language))
                                .font(.caption.weight(isSelected ? .semibold : .regular))
                                .foregroundStyle(isSelected ? .white : .primary)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(
                                    isSelected ? Color.accentColor : Color(uiColor: .tertiarySystemGroupedBackground),
                                    in: Capsule()
                                )
                        }
                        .buttonStyle(.plain)
                        .frame(minHeight: 44)
                        .accessibilityAddTraits(isSelected ? .isSelected : [])
                    }
                }
                .padding(.horizontal, DesignTokens.spaceS)
            }
            .scrollIndicators(.hidden)

            if filteredEvents.isEmpty {
                Text(store.L("Chưa có sự kiện nào trong mục này.", "No events in this category."))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 4)
            } else {
                ForEach(filteredEvents) { event in
                    eventRow(event)
                }
            }
        }
        .padding(DesignTokens.spaceM)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: .rect(cornerRadius: 14))
    }

    private func eventRow(_ event: AcademicEvent) -> some View {
        let statusTint = DashboardUI.statusColor(for: event)
        let progress = event.checklistProgress
        let isExpanded = expandedChecklists.contains(event.id)

        return VStack(alignment: .leading, spacing: DesignTokens.spaceS) {
            HStack(spacing: DesignTokens.spaceS) {
                AppSymbolImage(event.kind == .lecture ? "person.and.board" : event.kind.sfSymbol)
                    .foregroundStyle(DashboardUI.color(for: event.kind))
                    .frame(width: 20)

                VStack(alignment: .leading, spacing: 2) {
                    Text(event.title)
                        .font(.subheadline.weight(.medium))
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
                    if progress.total > 0 {
                        Button {
                            toggleChecklist(event.id)
                        } label: {
                            Label("\(progress.completed)/\(progress.total)", systemImage: "checklist")
                                .font(.caption.weight(.medium))
                                .monospacedDigit()
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(Color.accentColor)
                    }
                }

                Spacer(minLength: 4)

                Menu {
                    switch event.kind {
                    case .lecture, .tutorial:
                        ForEach(AttendanceStatus.allCases) { st in
                            Button(st.localizedTitle(for: store.language)) {
                                store.setAttendanceStatus(courseID: course.id, eventID: event.id, status: st)
                                hapticCount += 1
                            }
                        }
                    case .deadline:
                        ForEach(SubmissionStatus.allCases) { st in
                            Button(st.localizedTitle(for: store.language)) {
                                store.setSubmissionStatus(courseID: course.id, eventID: event.id, status: st)
                                hapticCount += 1
                            }
                        }
                    case .exam:
                        ForEach(ExamStatus.allCases) { st in
                            Button(st.localizedTitle(for: store.language)) {
                                store.setExamStatus(courseID: course.id, eventID: event.id, status: st)
                                hapticCount += 1
                            }
                        }
                    }
                    Divider()
                    if event.kind.isAttendanceTracked {
                        Button {
                            shiftTargetEvent = event
                            pendingShiftFollowingCount = store.followingSameKindSessionCount(courseID: course.id, event: event)
                            showShiftScopeDialog = true
                        } label: {
                            Label(store.L("Dời sang tuần sau (+1 tuần)…", "Shift to Next Week (+1 Week)…"), systemImage: "calendar.badge.plus")
                        }
                    }
                    if event.kind == .deadline || event.kind == .exam {
                        Button(isExpanded ? store.L("Ẩn checklist", "Hide Checklist") : store.L("Mở checklist", "Show Checklist")) {
                            toggleChecklist(event.id)
                        }
                    }
                    Button(store.L("Chỉnh sửa", "Edit")) {
                        editingEvent = event
                    }
                    Button(store.L("Xóa", "Delete"), role: .destructive) {
                        store.deleteEvent(courseID: course.id, eventID: event.id)
                    }
                } label: {
                    Text(event.localizedStatusLabel(language: store.language))
                        .font(.caption.weight(.semibold))
                        .lineLimit(1)
                        .foregroundStyle(statusTint)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(statusTint.opacity(0.14), in: Capsule())
                        .frame(minHeight: 44)
                }
                .fixedSize()
            }

            if event.kind.isAttendanceTracked && (event.attendanceStatus == .excusedAbsent || event.attendanceStatus == .unexcusedAbsent) {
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
                            hapticCount += 1
                        }
                    )
                )
                .toggleStyle(.switch)
                .controlSize(.mini)
                .font(.caption.weight(.medium))
                .foregroundStyle(event.exemptFromAttendancePenalty ? Color.accentColor : .secondary)
                .padding(.leading, 28)
            }

            if isExpanded {
                VStack(alignment: .leading, spacing: 6) {
                    Divider()
                    ForEach(event.checklist) { item in
                        HStack {
                            Button {
                                store.toggleChecklistItem(courseID: course.id, eventID: event.id, itemID: item.id)
                                hapticCount += 1
                            } label: {
                                Label(
                                    item.title,
                                    systemImage: item.isCompleted ? "checkmark.square.fill" : "square"
                                )
                                .font(.subheadline)
                                .foregroundStyle(item.isCompleted ? .secondary : .primary)
                                .strikethrough(item.isCompleted)
                                .frame(minWidth: 44, minHeight: 44, alignment: .leading)
                            }
                            .buttonStyle(.plain)
                            Spacer()
                            Button(role: .destructive) {
                                store.deleteChecklistItem(courseID: course.id, eventID: event.id, itemID: item.id)
                            } label: {
                                Image(systemName: "xmark.circle")
                                    .foregroundStyle(.secondary)
                                    .frame(minWidth: 44, minHeight: 44)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(store.L("Xóa \(item.title)", "Delete \(item.title)"))
                        }
                    }

                    HStack {
                        TextField(
                            store.L("Thêm việc cần làm…", "Add subtask…"),
                            text: Binding(
                                get: { checklistDrafts[event.id] ?? "" },
                                set: { checklistDrafts[event.id] = $0 }
                            )
                        )
                        .textFieldStyle(.roundedBorder)
                        .onSubmit { addChecklistDraft(event.id) }

                        Button(store.L("Thêm", "Add")) {
                            addChecklistDraft(event.id)
                        }
                        .buttonStyle(.bordered)
                        .disabled((checklistDrafts[event.id] ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
            }
        }
        .padding(DesignTokens.spaceSM)
        .background(Color(uiColor: .tertiarySystemGroupedBackground), in: .rect(cornerRadius: DesignTokens.radiusM))
    }

    private func toggleChecklist(_ id: UUID) {
        if expandedChecklists.contains(id) {
            expandedChecklists.remove(id)
        } else {
            expandedChecklists.insert(id)
        }
    }

    private func addChecklistDraft(_ eventID: UUID) {
        let text = (checklistDrafts[eventID] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        store.addChecklistItem(courseID: course.id, eventID: eventID, title: text)
        checklistDrafts[eventID] = ""
        hapticCount += 1
    }

    private func performShift(scope: SessionEditScope) {
        guard let target = shiftTargetEvent else { return }
        let result = store.shiftSessionsByOneWeek(
            courseID: course.id,
            eventID: target.id,
            scope: scope,
            calendar: calendar
        )
        shiftTargetEvent = nil
        hapticCount += 1
        if result.shiftedCount > 0 {
            if result.skippedHolidayWeeks > 0 {
                shiftFeedbackMessage = store.L(
                    "Đã dời \(result.shiftedCount) buổi học (tự động né \(result.skippedHolidayWeeks) tuần nghỉ lễ/Tết).",
                    "Shifted \(result.shiftedCount) session(s) (skipped \(result.skippedHolidayWeeks) holiday week(s))."
                )
            } else {
                shiftFeedbackMessage = store.L(
                    "Đã dời \(result.shiftedCount) buổi học sang tuần sau.",
                    "Shifted \(result.shiftedCount) session(s) forward by 1 week."
                )
            }
        }
    }
}
