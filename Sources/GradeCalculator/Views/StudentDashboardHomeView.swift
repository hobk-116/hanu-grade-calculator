import SwiftUI
import GradeCalculatorCore

struct StudentDashboardHomeView: View {
    @Bindable var store: GradeStore
    let onAddEvent: () -> Void
    let onAddCourse: () -> Void
    let onOpenSchedule: () -> Void
    let onEditProfile: () -> Void

    @State private var editingTarget: AcademicEventWithCourse?
    @State private var referenceDate = Date()
    @State private var showAllNeedsAttention = false
    @State private var deadlineCardMode: DeadlineCardMode = .deadlines
    @State private var expandedChecklistEventIDs: Set<UUID> = []

    private enum DeadlineCardMode: String, CaseIterable, Identifiable {
        case deadlines
        case tasks
        var id: String { rawValue }
    }

    private var activeSemester: Semester? {
        store.currentSemester(referenceDate: referenceDate)
    }

    private var agenda: DashboardAgendaSummary {
        store.dashboardAgenda(referenceDate: referenceDate)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: DesignTokens.spaceL) {
                headerSection
                kpiMetricsGrid

                if !agenda.needsAttention.isEmpty || !agenda.overdueChecklistTasks.isEmpty {
                    needsAttentionSection
                }

                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .top, spacing: 20) {
                        upcomingScheduleColumn
                            .frame(maxWidth: .infinity)
                        alertsAndDeadlinesColumn
                            .frame(width: 320)
                    }

                    VStack(alignment: .leading, spacing: DesignTokens.spaceL) {
                        upcomingScheduleColumn
                        alertsAndDeadlinesColumn
                    }
                }
            }
            .padding(DesignTokens.spaceL)
            .frame(maxWidth: 1140, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .macOSDetailScrollEdgeStyle()
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .sheet(item: $editingTarget) { item in
            EventFormSheet(
                store: store,
                fixedCourseID: item.courseID,
                editingEvent: item.event
            )
        }
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(60))
                if !Task.isCancelled {
                    referenceDate = Date()
                }
            }
        }
    }

    private var headerSection: some View {
        HStack(alignment: .firstTextBaseline, spacing: DesignTokens.spaceM) {
            VStack(alignment: .leading, spacing: DesignTokens.spaceXS) {
                let displayName = store.data.studentProfile.fullName.trimmingCharacters(in: .whitespacesAndNewlines)
                Text(displayName.isEmpty
                     ? store.L("Bảng điều khiển", "Student Dashboard")
                     : store.L("Xin chào, \(displayName)", "Hello, \(displayName)"))
                    .font(.title.bold())

                HStack(spacing: DesignTokens.spaceS) {
                    if let activeSemester {
                        SeparatedMetaLine(
                            parts: [activeSemester.name, activeSemester.academicYear],
                            color: .accentColor
                        )
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    } else {
                        Text(store.L("Chưa có học kỳ nào", "No semesters yet"))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }

                    if let profileSub = store.data.studentProfile.subtitleLine {
                        MetaSeparatorBar(color: .secondary)
                        Text(profileSub)
                            .font(.subheadline)
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                }
            }

            Spacer(minLength: DesignTokens.spaceS)

            if let activeSemester {
                Button {
                    store.selectSemester(id: activeSemester.id)
                } label: {
                    Label(store.L("Tổng quan kỳ", "Semester Overview"), systemImage: "square.grid.2x2")
                }
                .buttonStyle(.bordered)
            }

            Button(action: onAddEvent) {
                Label(store.L("Sự kiện mới", "New Event"), systemImage: "calendar.badge.plus")
            }
            .buttonStyle(.borderedProminent)
            .disabled(store.data.totalCourseCount == 0)
        }
    }

    private var kpiMetricsGrid: some View {
        let semGPA = activeSemester.map { store.semesterGPASummary(for: $0) }
        let overdueCount = agenda.upcomingDeadlinesAndExams.filter { $0.event.isOverdue() }.count

        return MacBalancedMetricGrid {
            kpiTile(
                title: store.L("GPA học kỳ", "Semester GPA"),
                systemImage: "graduationcap",
                value: semGPA?.gpa4.map { "\(GradeFormatter.formatScore($0, minFractionDigits: 2, maxFractionDigits: 2)) / 4" } ?? "-",
                subtitle: semGPA.map {
                    store.L("\($0.completedCourseCount)/\($0.totalCourseCount) môn hoàn tất", "\($0.completedCourseCount)/\($0.totalCourseCount) completed")
                },
                tint: .accentColor
            )

            kpiTile(
                title: store.L("Điểm hệ 10", "10-point avg"),
                systemImage: "chart.bar",
                value: semGPA?.average10.map { GradeFormatter.formatScore($0, minFractionDigits: 2, maxFractionDigits: 2) } ?? "-",
                tint: .secondary
            )

            kpiTile(
                title: store.L("Chuyên cần", "Attendance"),
                systemImage: "checkmark.shield",
                value: agenda.trackedCourseCount > 0
                    ? "\(agenda.safeAttendanceCourseCount) / \(agenda.trackedCourseCount)"
                    : "-",
                subtitle: agenda.atRiskCourses.isEmpty ? nil : store.L("\(agenda.atRiskCourses.count) môn cần chú ý", "\(agenda.atRiskCourses.count) at risk"),
                tint: agenda.trackedCourseCount == 0 ? .secondary : (agenda.atRiskCourses.isEmpty ? .green : .orange)
            )

            kpiTile(
                title: store.L("Deadline & Thi", "Deadlines & exams"),
                systemImage: "flag",
                value: "\(agenda.upcomingDeadlinesAndExams.count)",
                subtitle: overdueCount > 0 ? store.L("\(overdueCount) quá hạn", "\(overdueCount) overdue") : nil,
                tint: overdueCount > 0 ? .red : .blue
            )
        }
    }

    private func kpiTile(title: String, systemImage: String, value: String, subtitle: String? = nil, tint: Color) -> some View {
        let iconTint = tint == .secondary ? Color.secondary : tint
        return VStack(alignment: .leading, spacing: DesignTokens.spaceXS) {
            Label(title, systemImage: systemImage)
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
                .labelStyle(.titleAndIcon)
                .lineLimit(1)
            Text(value)
                .font(.title2.bold())
                .monospacedDigit()
                .foregroundStyle(tint == .secondary ? Color.primary : iconTint)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
            if let subtitle {
                Text(subtitle)
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .frame(minWidth: 145, maxWidth: .infinity, alignment: .topLeading)
        .frame(maxHeight: .infinity, alignment: .topLeading)
        .macSurfaceCard(cornerRadius: DesignTokens.radiusL, padding: 14)
    }

    private var needsAttentionSection: some View {
        let attentionIDs = Set(agenda.needsAttention.map(\.id))
        let standaloneOverdueTasks = agenda.overdueChecklistTasks.filter { !attentionIDs.contains($0.eventWithCourse.id) }
        let totalCount = agenda.needsAttention.count + agenda.overdueChecklistTasks.count
        var remaining = showAllNeedsAttention ? Int.max : 5
        var visibleEventSlices: [(item: AcademicEventWithCourse, tasks: [DashboardChecklistTask])] = []
        for item in agenda.needsAttention {
            guard remaining > 0 else { break }
            remaining -= 1
            let allTasks = agenda.overdueChecklistTasks.filter { $0.eventWithCourse.id == item.id }
            let keptTasks = showAllNeedsAttention ? allTasks : Array(allTasks.prefix(remaining))
            remaining -= keptTasks.count
            visibleEventSlices.append((item, keptTasks))
        }
        let visibleStandaloneTasks = showAllNeedsAttention
            ? standaloneOverdueTasks
            : Array(standaloneOverdueTasks.prefix(max(0, remaining)))

        return VStack(alignment: .leading, spacing: DesignTokens.spaceSM) {
            HStack {
                Label(
                    store.L("Cần cập nhật trạng thái (\(totalCount))", "Needs Status Update (\(totalCount))"),
                    systemImage: "exclamationmark.circle.fill"
                )
                .font(.headline)
                .foregroundStyle(.orange)
                Spacer()
                if totalCount > 5 {
                    Button {
                        showAllNeedsAttention.toggle()
                    } label: {
                        Text(showAllNeedsAttention
                             ? store.L("Thu gọn", "Show Less")
                             : store.L("Xem tất cả (\(totalCount))", "Show All (\(totalCount))"))
                            .font(.caption.weight(.semibold))
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(Color.accentColor)
                }
            }

            VStack(spacing: DesignTokens.spaceS) {
                ForEach(visibleEventSlices, id: \.item.id) { slice in
                    VStack(alignment: .leading, spacing: 6) {
                        triageRow(slice.item)
                        if !slice.tasks.isEmpty {
                            VStack(alignment: .leading, spacing: 4) {
                                ForEach(slice.tasks) { task in
                                    dashboardChecklistRow(task, compact: true)
                                }
                            }
                            .padding(.leading, 28)
                            .padding(.trailing, 8)
                            .padding(.bottom, 6)
                        }
                    }
                }
                ForEach(visibleStandaloneTasks) { task in
                    dashboardChecklistRow(task, compact: false)
                        .padding(DesignTokens.spaceS)
                        .macInnerRowSurface()
                }
            }
        }
        .padding(DesignTokens.spaceM)
        .background(Color.orange.opacity(0.06), in: .rect(cornerRadius: DesignTokens.radiusL))
        .overlay {
            RoundedRectangle(cornerRadius: DesignTokens.radiusL)
                .strokeBorder(Color.orange.opacity(0.28), lineWidth: 1)
        }
    }

    private func dashboardChecklistRow(_ task: DashboardChecklistTask, compact: Bool) -> some View {
        let item = task.eventWithCourse
        let tint = task.isOverdue ? Color.red : DashboardUI.statusColor(for: item.event)
        return HStack(spacing: 8) {
            Button {
                store.toggleChecklistItem(courseID: item.courseID, eventID: item.event.id, itemID: task.item.id)
            } label: {
                Image(systemName: task.item.isCompleted ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(task.item.isCompleted ? Color.green : tint)
                    .font(.system(size: compact ? 13 : 14))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(store.L("Hoàn thành \(task.item.title)", "Complete \(task.item.title)"))

            Button {
                editingTarget = item
            } label: {
                VStack(alignment: .leading, spacing: 1) {
                    Text(task.item.title)
                        .font(compact ? .caption.weight(.medium) : .callout.weight(.medium))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    if !compact {
                        HStack(spacing: 6) {
                            Text(item.displayCourseTag)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            MetaSeparatorBar(color: .secondary)
                            Text(item.event.title)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                            Spacer(minLength: 4)
                            Text(DashboardUI.relativeCountdown(to: item.event.effectiveEndDate, language: store.language))
                                .font(.caption.weight(.semibold))
                                .monospacedDigit()
                                .foregroundStyle(tint)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(.plain)
        }
    }

    private func triageRow(_ item: AcademicEventWithCourse) -> some View {
        HStack(spacing: DesignTokens.spaceSM) {
            Image(systemName: item.event.kind.sfSymbol)
                .foregroundStyle(DashboardUI.color(for: item.event.kind))
                .frame(width: 20)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(item.displayCourseTag)
                        .font(.caption.bold())
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.primary.opacity(0.08), in: Capsule())
                    Text(item.event.title)
                        .font(.callout.weight(.medium))
                        .lineLimit(1)
                }
                SeparatedMetaLine(
                    parts: [
                        DashboardUI.formattedShortDate(item.event.startDate, language: store.language),
                        DashboardUI.formattedTimeRange(for: item.event, language: store.language)
                    ],
                    color: DashboardUI.color(for: item.event.kind)
                )
                .font(.caption)
                .monospacedDigit()
                .foregroundStyle(.secondary)
            }

            Spacer(minLength: DesignTokens.spaceS)

            quickTriageActions(for: item)
        }
        .padding(.horizontal, DesignTokens.spaceSM)
        .padding(.vertical, DesignTokens.spaceS)
        .background(Color(nsColor: .controlBackgroundColor), in: .rect(cornerRadius: DesignTokens.radiusM))
    }

    @ViewBuilder
    private func quickTriageActions(for item: AcademicEventWithCourse) -> some View {
        switch item.event.kind {
        case .lecture, .tutorial:
            HStack(spacing: 6) {
                Button(store.L("Có mặt", "Present")) {
                    store.setAttendanceStatus(courseID: item.courseID, eventID: item.event.id, status: .present)
                }
                .buttonStyle(.borderedProminent)
                .tint(.green)
                .controlSize(.small)

                Button(store.L("Muộn", "Late")) {
                    store.setAttendanceStatus(courseID: item.courseID, eventID: item.event.id, status: .late)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Menu(store.L("Vắng", "Absent")) {
                    Button(store.L("Vắng không phép", "Unexcused Absence")) {
                        store.setAttendanceStatus(courseID: item.courseID, eventID: item.event.id, status: .unexcusedAbsent)
                    }
                    Button(store.L("Vắng có phép", "Excused Absence")) {
                        store.setAttendanceStatus(courseID: item.courseID, eventID: item.event.id, status: .excusedAbsent)
                    }
                }
                .controlSize(.small)
                .fixedSize()
            }
        case .deadline:
            HStack(spacing: 6) {
                Button(store.L("Đã nộp", "Submitted")) {
                    store.setSubmissionStatus(courseID: item.courseID, eventID: item.event.id, status: .submitted)
                }
                .buttonStyle(.borderedProminent)
                .tint(.green)
                .controlSize(.small)

                Button(store.L("Nộp muộn", "Submitted Late")) {
                    store.setSubmissionStatus(courseID: item.courseID, eventID: item.event.id, status: .submittedLate)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
        case .exam:
            HStack(spacing: 6) {
                Button(store.L("Đã thi", "Completed")) {
                    store.setExamStatus(courseID: item.courseID, eventID: item.event.id, status: .completed)
                }
                .buttonStyle(.borderedProminent)
                .tint(.green)
                .controlSize(.small)

                Button(store.L("Vắng thi", "Absent")) {
                    store.setExamStatus(courseID: item.courseID, eventID: item.event.id, status: .absent)
                }
                .buttonStyle(.bordered)
                .tint(.red)
                .controlSize(.small)
            }
        }
    }

    private var upcomingScheduleColumn: some View {
        let attentionIDs = Set(agenda.needsAttention.map(\.id))
        return VStack(alignment: .leading, spacing: DesignTokens.spaceM) {
            agendaCard(
                title: store.L("Hai ngày tới", "Next Two Days"),
                icon: "sun.max",
                events: agenda.nextTwoDays.filter { !attentionIDs.contains($0.id) },
                emptyMessage: store.L("Không có lịch học hay hạn nộp nào trong hôm nay và ngày mai.", "Nothing scheduled for today or tomorrow.")
            )

            if !agenda.thisWeek.isEmpty {
                agendaCard(
                    title: store.L("Tuần này", "This Week"),
                    subtitle: StudentDashboardEngine.thisWeekRangeBadge(referenceDate: referenceDate, language: store.language),
                    icon: "calendar",
                    events: agenda.thisWeek,
                    emptyMessage: store.L("Không có sự kiện thêm nào đến hết tuần này.", "No additional events for the rest of this week.")
                )
            }
        }
    }

    private func agendaCard(
        title: String,
        subtitle: String? = nil,
        icon: String,
        events: [AcademicEventWithCourse],
        emptyMessage: String
    ) -> some View {
        VStack(alignment: .leading, spacing: DesignTokens.spaceSM) {
            HStack {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Label(title, systemImage: icon)
                        .font(.headline)
                    if let subtitle {
                        Text(subtitle)
                            .font(.subheadline)
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                Spacer()
                Button(store.L("Xem lịch đầy đủ", "Full Schedule"), action: onOpenSchedule)
                    .buttonStyle(.link)
                    .font(.callout)
            }

            if events.isEmpty {
                Text(emptyMessage)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, DesignTokens.spaceS)
            } else {
                VStack(spacing: DesignTokens.spaceS) {
                    ForEach(events) { item in
                        agendaEventRow(item)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .macSurfaceCard()
    }

    private func agendaEventRow(_ item: AcademicEventWithCourse) -> some View {
        let statusColor = DashboardUI.statusColor(for: item.event)
        let progress = item.event.checklistProgress
        return VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .center, spacing: DesignTokens.spaceSM) {
                VStack(alignment: .trailing, spacing: 2) {
                    Text(DashboardUI.formattedShortDate(item.event.startDate, language: store.language))
                        .font(.caption.weight(.medium))
                        .monospacedDigit()
                    Text(DashboardUI.formattedTimeRange(for: item.event, language: store.language))
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
                .frame(width: 102, alignment: .trailing)

                MacKindIconBadge(kind: item.event.kind)

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(item.displayCourseTag)
                            .font(.caption.bold())
                            .foregroundStyle(DashboardUI.color(for: item.event.kind))
                        Text(item.event.title)
                            .font(.callout.weight(.medium))
                            .lineLimit(1)
                    }

                    HStack(spacing: 8) {
                        if let badge = StudentDashboardEngine.formatScheduleBadge(
                            shiftCode: item.effectiveShiftCode,
                            room: item.effectiveRoom,
                            language: store.language
                        ) {
                            Text(badge)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        if let platform = item.event.submissionPlatform {
                            Text(platform.localizedTitle(for: store.language))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        if progress.total > 0 {
                            Label("\(progress.completed)/\(progress.total)", systemImage: "checklist")
                                .font(.caption)
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                    }
                }

                Spacer(minLength: DesignTokens.spaceS)

                statusMenuPill(for: item, statusColor: statusColor)

                Button {
                    editingTarget = item
                } label: {
                    Label(store.L("Sửa", "Edit"), systemImage: "pencil")
                        .labelStyle(.iconOnly)
                }
                .buttonStyle(.borderless)
            }

            if item.event.kind.isAttendanceTracked && (item.event.attendanceStatus == .excusedAbsent || item.event.attendanceStatus == .unexcusedAbsent) {
                HStack {
                    Spacer()
                    Toggle(
                        store.L("Không trừ CC", "No Penalty"),
                        isOn: Binding(
                            get: { item.event.exemptFromAttendancePenalty },
                            set: { newValue in
                                store.setAttendanceStatus(
                                    courseID: item.courseID,
                                    eventID: item.event.id,
                                    status: item.event.attendanceStatus,
                                    exemptFromPenalty: newValue
                                )
                            }
                        )
                    )
                    .toggleStyle(.switch)
                    .controlSize(.mini)
                    .font(.caption)
                    .foregroundStyle(item.event.exemptFromAttendancePenalty ? Color.accentColor : .secondary)
                }
            }
        }
        .padding(.horizontal, DesignTokens.spaceSM)
        .padding(.vertical, DesignTokens.spaceS)
        .macInnerRowSurface()
    }

    @ViewBuilder
    private func statusMenuPill(for item: AcademicEventWithCourse, statusColor: Color) -> some View {
        let pillLabel = Text(item.event.localizedStatusLabel(language: store.language))
            .font(.caption.weight(.semibold))
            .lineLimit(1)
            .foregroundStyle(statusColor)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(statusColor.opacity(0.14), in: Capsule())

        switch item.event.kind {
        case .lecture, .tutorial:
            Menu {
                ForEach(AttendanceStatus.allCases) { status in
                    Button {
                        store.setAttendanceStatus(courseID: item.courseID, eventID: item.event.id, status: status)
                    } label: {
                        Label(status.localizedTitle(for: store.language), systemImage: status.sfSymbol)
                    }
                }
            } label: {
                pillLabel
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
        case .deadline:
            Menu {
                ForEach(SubmissionStatus.allCases) { status in
                    Button {
                        store.setSubmissionStatus(courseID: item.courseID, eventID: item.event.id, status: status)
                    } label: {
                        Label(status.localizedTitle(for: store.language), systemImage: status.sfSymbol)
                    }
                }
            } label: {
                pillLabel
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
        case .exam:
            Menu {
                ForEach(ExamStatus.allCases) { status in
                    Button {
                        store.setExamStatus(courseID: item.courseID, eventID: item.event.id, status: status)
                    } label: {
                        Label(status.localizedTitle(for: store.language), systemImage: status.sfSymbol)
                    }
                }
            } label: {
                pillLabel
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
        }
    }

    private var alertsAndDeadlinesColumn: some View {
        VStack(alignment: .leading, spacing: DesignTokens.spaceM) {
            atRiskCoursesCard
            deadlinesAndExamsCard
        }
    }

    private var atRiskCoursesCard: some View {
        VStack(alignment: .leading, spacing: DesignTokens.spaceSM) {
            Label(store.L("Cảnh báo chuyên cần", "Attendance Watchlist"), systemImage: "exclamationmark.triangle")
                .font(.headline)

            if agenda.atRiskCourses.isEmpty {
                Text(store.L("Chưa có môn nào chạm ngưỡng cảnh báo nghỉ học.", "No courses are currently near their absence limit."))
                    .font(.callout)
                    .foregroundStyle(.secondary)
            } else {
                VStack(spacing: DesignTokens.spaceS) {
                    ForEach(agenda.atRiskCourses) { alert in
                        let tint = DashboardUI.color(for: alert.summary.health)
                        Button {
                            store.selectCourse(id: alert.course.id)
                        } label: {
                            HStack(spacing: DesignTokens.spaceS) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(alert.course.name)
                                        .font(.callout.weight(.medium))
                                        .foregroundStyle(.primary)
                                        .lineLimit(1)
                                    SeparatedMetaLine(
                                        parts: [
                                            store.L("Còn nghỉ \(alert.summary.canSkipCount)", "Skip \(alert.summary.canSkipCount) left"),
                                            store.L("Còn muộn \(alert.summary.canLateCount)", "Late \(alert.summary.canLateCount) left")
                                        ],
                                        color: DashboardUI.color(for: alert.summary.health)
                                    )
                                    .font(.caption)
                                    .monospacedDigit()
                                    .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Text(alert.summary.health.compactBadgeTitle(for: store.language))
                                    .font(.caption.bold())
                                    .foregroundStyle(tint)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(tint.opacity(0.14), in: Capsule())
                            }
                            .padding(DesignTokens.spaceS)
                            .macInnerRowSurface()
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .macSurfaceCard()
    }

    private var deadlinesAndExamsCard: some View {
        let attentionIDs = Set(agenda.needsAttention.map(\.id))
        let events = agenda.upcomingDeadlinesAndExams.filter { !attentionIDs.contains($0.id) }
        let hasUpcomingTasks = !agenda.upcomingChecklistTasks.isEmpty
        let effectiveMode: DeadlineCardMode = hasUpcomingTasks ? deadlineCardMode : .deadlines

        return VStack(alignment: .leading, spacing: DesignTokens.spaceSM) {
            HStack(spacing: 8) {
                Label(store.L("Deadline & Lịch thi", "Deadlines & Exams"), systemImage: "flag")
                    .font(.headline)
                Spacer(minLength: 4)
                if hasUpcomingTasks {
                    Picker(store.L("Chế độ xem", "View Mode"), selection: $deadlineCardMode) {
                        Text(store.L("Mốc hạn", "Dates")).tag(DeadlineCardMode.deadlines)
                        Text(store.L("Việc (\(agenda.upcomingChecklistTasks.count))", "Tasks (\(agenda.upcomingChecklistTasks.count))")).tag(DeadlineCardMode.tasks)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .controlSize(.mini)
                    .fixedSize()
                }
            }

            if effectiveMode == .tasks {
                VStack(spacing: DesignTokens.spaceS) {
                    ForEach(agenda.upcomingChecklistTasks.prefix(12)) { task in
                        dashboardChecklistRow(task, compact: false)
                            .padding(DesignTokens.spaceS)
                            .macInnerRowSurface()
                    }
                }
            } else if events.isEmpty {
                Text(store.L("Không có deadline hay kỳ thi nào đang chờ.", "No pending deadlines or upcoming exams."))
                    .font(.callout)
                    .foregroundStyle(.secondary)
            } else {
                VStack(spacing: DesignTokens.spaceS) {
                    ForEach(events.prefix(8)) { item in
                        let tint = DashboardUI.statusColor(for: item.event)
                        let progress = item.event.checklistProgress
                        let uncompletedTasks = item.event.checklist.filter { !$0.isCompleted }
                        let isExpanded = expandedChecklistEventIDs.contains(item.id)
                        let visibleTasks = isExpanded ? uncompletedTasks : Array(uncompletedTasks.prefix(3))

                        VStack(alignment: .leading, spacing: 6) {
                            Button {
                                editingTarget = item
                            } label: {
                                VStack(alignment: .leading, spacing: 4) {
                                    HStack {
                                        Label(item.event.title, systemImage: item.event.kind.sfSymbol)
                                            .font(.callout.weight(.medium))
                                            .foregroundStyle(.primary)
                                            .lineLimit(1)
                                        Spacer()
                                        Text(DashboardUI.relativeCountdown(to: item.event.effectiveEndDate, language: store.language))
                                            .font(.caption.weight(.semibold))
                                            .monospacedDigit()
                                            .foregroundStyle(tint)
                                    }
                                    HStack(spacing: 8) {
                                        Text(item.displayCourseTag)
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                        Text(DashboardUI.formattedShortDate(item.event.startDate, language: store.language))
                                            .font(.caption)
                                            .monospacedDigit()
                                            .foregroundStyle(.secondary)
                                        if progress.total > 0 {
                                            Spacer()
                                            Text("\(progress.completed)/\(progress.total)")
                                                .font(.caption)
                                                .monospacedDigit()
                                                .foregroundStyle(.secondary)
                                        }
                                    }
                                }
                            }
                            .buttonStyle(.plain)

                            if !visibleTasks.isEmpty {
                                VStack(alignment: .leading, spacing: 3) {
                                    ForEach(visibleTasks) { taskItem in
                                        dashboardChecklistRow(
                                            DashboardChecklistTask(eventWithCourse: item, item: taskItem, isOverdue: false),
                                            compact: true
                                        )
                                    }
                                    if uncompletedTasks.count > 3 {
                                        Button {
                                            if isExpanded {
                                                expandedChecklistEventIDs.remove(item.id)
                                            } else {
                                                expandedChecklistEventIDs.insert(item.id)
                                            }
                                        } label: {
                                            Text(isExpanded
                                                 ? store.L("Thu gọn", "Show Less")
                                                 : store.L("+\(uncompletedTasks.count - 3) việc nữa", "+\(uncompletedTasks.count - 3) more"))
                                                .font(.caption2.weight(.semibold))
                                                .foregroundStyle(Color.accentColor)
                                        }
                                        .buttonStyle(.plain)
                                        .padding(.leading, 21)
                                    }
                                }
                            }
                        }
                        .padding(DesignTokens.spaceS)
                        .macInnerRowSurface()
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .macSurfaceCard()
    }
}
