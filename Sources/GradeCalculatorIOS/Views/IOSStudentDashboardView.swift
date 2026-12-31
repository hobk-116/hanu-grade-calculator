import SwiftUI
import GradeCalculatorCore

struct IOSStudentDashboardView: View {
    @Bindable var store: GradeStore
    let updateChecker: AppUpdateChecker
    let pinnedSemesterID: UUID?
    let referenceDate: Date
    let onOpenScheduleTab: () -> Void
    let onOpenSemestersTab: () -> Void
    let onOpenSettingsTab: () -> Void
    var reselectTrigger: Int = 0
    var newEventTrigger: Int = 0
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @State private var containerWidth: CGFloat = 0
    private var isWideLayout: Bool { horizontalSizeClass == .regular && containerWidth >= 760 }

    @State private var navigationPath: [IOSRoute] = []
    @State private var scrollToTopTrigger = 0
    @State private var showNewEventSheet = false
    @State private var editingEventTarget: AcademicEventWithCourse?
    @State private var showProfileSheet = false
    @State private var showUpdateSheet = false
    private enum DeadlineCardMode: String, CaseIterable {
        case deadlines
        case tasks
    }

    @State private var showAllNeedsAttention = false
    @State private var deadlineCardMode: DeadlineCardMode = .deadlines
    @State private var expandedChecklistEventIDs: Set<UUID> = []
    @State private var hapticCount = 0

    private var activeSemester: Semester? {
        store.currentSemester(referenceDate: referenceDate, preferredID: pinnedSemesterID)
    }

    private var agenda: DashboardAgendaSummary {
        store.dashboardAgenda(referenceDate: referenceDate)
    }
    private var attentionIDs: Set<UUID> { Set(agenda.needsAttention.map { $0.event.id }) }
    private var upcomingEvents: [AcademicEventWithCourse] {
        agenda.upcomingDeadlinesAndExams.filter { !attentionIDs.contains($0.event.id) }
    }

    var body: some View {
        NavigationStack(path: $navigationPath) {
            ScrollView {
                VStack(spacing: 0) {
                    IOSScrollToTopAnchor(trigger: scrollToTopTrigger, expandLargeTitle: true)
                        .frame(width: 0, height: 0)
                    VStack(alignment: .leading, spacing: DesignTokens.spaceM) {
                        profileBannerCard

                    if updateChecker.hasUnignoredUpdate, let release = updateChecker.availableRelease {
                        Button { showUpdateSheet = true } label: {
                            HStack {
                                Label(store.L(
                                    "Có phiên bản mới \(release.version.releaseString)",
                                    "Update available: \(release.version.releaseString)"
                                ), systemImage: "arrow.down.circle.fill")
                                .font(.subheadline.weight(.semibold))
                                .monospacedDigit()
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.caption.bold())
                            }
                            .padding(DesignTokens.spaceSM)
                            .background(Color.accentColor.opacity(0.12), in: .rect(cornerRadius: DesignTokens.radiusL))
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(Color.accentColor)
                    }

                    if store.data.semesters.isEmpty {
                        VStack(alignment: .leading, spacing: DesignTokens.spaceSM) {
                            Text(store.L("Bắt đầu với kỳ học đầu tiên", "Start with your first semester"))
                                .font(.headline)
                            Text(store.L("Tạo kỳ học hoặc mở Cài đặt để nhập Notion và đồng bộ dữ liệu.", "Create a semester or open Settings to import from Notion and sync data."))
                                .foregroundStyle(.secondary)
                            Button(store.L("Tạo kỳ học đầu tiên", "Create First Semester"), action: onOpenSemestersTab)
                                .buttonStyle(.borderedProminent)
                                .frame(minHeight: 44)
                            Button(store.L("Mở Cài đặt", "Open Settings"), action: onOpenSettingsTab)
                                .frame(minHeight: 44)
                        }
                        .padding(DesignTokens.spaceM)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color(uiColor: .secondarySystemGroupedBackground), in: .rect(cornerRadius: DesignTokens.radiusL))
                        .frame(maxWidth: isWideLayout ? 520 : .infinity)
                        .frame(maxWidth: .infinity)
                    } else {
                    kpiMetricsGrid

                    if !agenda.needsAttention.isEmpty || !agenda.overdueChecklistTasks.isEmpty {
                        needsAttentionCard
                    }

                    if isWideLayout {
                        HStack(alignment: .top, spacing: DesignTokens.spaceM) {
                            VStack(alignment: .leading, spacing: DesignTokens.spaceM) {
                                agendaCards
                            }
                            .frame(maxWidth: .infinity)
                            if !agenda.atRiskCourses.isEmpty || !upcomingEvents.isEmpty || !agenda.upcomingChecklistTasks.isEmpty {
                                VStack(alignment: .leading, spacing: DesignTokens.spaceM) {
                                    if !agenda.atRiskCourses.isEmpty { atRiskCard }
                                    if !upcomingEvents.isEmpty || !agenda.upcomingChecklistTasks.isEmpty { upcomingDeadlinesCard }
                                }
                                .frame(width: min(370, max(320, containerWidth * 0.35)))
                            }
                        }
                    } else {
                    agendaSectionCard(
                        title: store.L("Hai ngày tới", "Next Two Days"),
                        systemImage: "sun.max",
                        events: agenda.nextTwoDays.filter { !attentionIDs.contains($0.event.id) },
                        emptyText: store.L("Không có lịch học hay hạn nộp nào trong hôm nay và ngày mai.", "Nothing scheduled for today or tomorrow.")
                    )

                    if !agenda.thisWeek.isEmpty {
                        agendaSectionCard(
                            title: store.L("Tuần này", "This Week"),
                            subtitle: StudentDashboardEngine.thisWeekRangeBadge(referenceDate: referenceDate, language: store.language),
                            systemImage: "calendar",
                            events: agenda.thisWeek,
                            emptyText: store.L("Không có sự kiện thêm nào đến hết tuần này.", "No additional events for the rest of this week.")
                        )
                    }

                    if !agenda.atRiskCourses.isEmpty {
                        atRiskCard
                    }

                        if !upcomingEvents.isEmpty || !agenda.upcomingChecklistTasks.isEmpty {
                            upcomingDeadlinesCard
                        }
                        }
                        }
                    }
                    .padding(isWideLayout ? DesignTokens.spaceL : DesignTokens.spaceM)
                    .padding(.bottom, DesignTokens.spaceL)
                    .iosReadableFrame(maxWidth: isWideLayout ? 1120 : .infinity)
                }
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { containerWidth = $0 }
            .onChange(of: newEventTrigger) { _, _ in
                if store.data.totalCourseCount > 0 { showNewEventSheet = true }
            }
            .onChange(of: reselectTrigger) { _, _ in
                if !navigationPath.isEmpty {
                    navigationPath.removeAll()
                } else {
                    scrollToTopTrigger += 1
                }
            }
            .navigationTitle(store.L("Tổng quan", "Dashboard"))
            .navigationBarTitleDisplayMode(.large)
            .navigationDestination(for: IOSRoute.self) { route in
                switch route {
                case .semesterOverview(let id):
                    IOSSemesterOverviewView(
                        store: store,
                        semesterID: id,
                        onOpenCourse: { navigationPath.append(.courseDetail($0)) },
                        onEditSemester: nil,
                        onAddCourse: nil
                    )
                case .courseDetail(let id):
                    IOSCourseDetailView(store: store, courseID: id)
                }
            }
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    IOSCloudSyncStatusButton(store: store, onOpenSettingsTab: onOpenSettingsTab)
                    if store.canUndo {
                        Button {
                            store.undo()
                        } label: {
                            Label(store.L("Hoàn tác", "Undo"), systemImage: "arrow.uturn.backward")
                                .labelStyle(.iconOnly)
                        }
                    }

                    Button {
                        showNewEventSheet = true
                    } label: {
                        Label(store.L("Sự kiện mới", "New Event"), systemImage: "calendar.badge.plus")
                            .labelStyle(.iconOnly)
                    }
                    .disabled(store.data.totalCourseCount == 0)
                }
            }
            .refreshable {
                if store.isCloudSyncConfigured || store.cloudNeedsReauth {
                    _ = await store.syncWithCloudNow(trigger: .pullToRefresh)
                }
            }
            .sheet(isPresented: $showNewEventSheet) {
                IOSEventFormSheet(store: store)
            }
            .sheet(item: $editingEventTarget) { item in
                IOSEventFormSheet(store: store, fixedCourseID: item.courseID, editingEvent: item.event)
            }
            .sheet(isPresented: Binding(get: { horizontalSizeClass != .regular && showProfileSheet }, set: { showProfileSheet = $0 })) {
                NavigationStack {
                    IOSStudentProfileSettingsView(store: store, isPresentedInSheet: true)
                }
            }
            .sheet(isPresented: $showUpdateSheet) {
                IOSUpdateSheet(updateChecker: updateChecker, language: store.language)
            }
            .sensoryFeedback(.impact(weight: .light), trigger: hapticCount)
        }
    }

    private var agendaCards: some View {
        VStack(alignment: .leading, spacing: DesignTokens.spaceM) {
            agendaSectionCard(title: store.L("Hai ngày tới", "Next Two Days"), systemImage: "sun.max",
                events: agenda.nextTwoDays.filter { !attentionIDs.contains($0.event.id) },
                emptyText: store.L("Không có lịch học hay hạn nộp nào trong hôm nay và ngày mai.", "Nothing scheduled for today or tomorrow."))
            if !agenda.thisWeek.isEmpty {
                agendaSectionCard(title: store.L("Tuần này", "This Week"),
                    subtitle: StudentDashboardEngine.thisWeekRangeBadge(referenceDate: referenceDate, language: store.language),
                    systemImage: "calendar", events: agenda.thisWeek,
                    emptyText: store.L("Không có sự kiện thêm nào đến hết tuần này.", "No additional events for the rest of this week."))
            }
        }
    }

    private var profileBannerCard: some View {
        Button {
            showProfileSheet = true
        } label: {
            HStack(spacing: DesignTokens.spaceSM) {
                Image(systemName: "person.crop.circle.fill")
                    .font(.largeTitle)
                    .foregroundStyle(Color.accentColor)

                VStack(alignment: .leading, spacing: 2) {
                    let name = store.data.studentProfile.fullName.trimmingCharacters(in: .whitespacesAndNewlines)
                    Text(name.isEmpty ? store.L("Thiết lập hồ sơ sinh viên", "Set Up Student Profile") : name)
                        .font(.headline)
                        .foregroundStyle(.primary)
                    Text(store.data.studentProfile.subtitleLine ?? (activeSemester?.name ?? store.L("Chạm để nhập MSSV và lớp", "Tap to enter Student ID & class")))
                        .font(.subheadline)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }

                Spacer()

                if isWideLayout, let semester = activeSemester {
                    Text(semester.name).font(.caption).padding(6)
                        .background(Color.accentColor.opacity(0.12), in: Capsule())
                    Text(store.L("Hồ sơ", "Profile")).font(.caption)
                }
                Image(systemName: "chevron.right")
                    .font(.caption.bold())
                    .foregroundStyle(.tertiary)
            }
            .padding(DesignTokens.spaceM)
            .background(Color(uiColor: .secondarySystemGroupedBackground), in: .rect(cornerRadius: DesignTokens.radiusL))
        }
        .buttonStyle(.plain)
        .iosHoverHighlight()
        .popover(isPresented: Binding(get: { horizontalSizeClass == .regular && showProfileSheet }, set: { showProfileSheet = $0 })) {
            NavigationStack {
                IOSStudentProfileSettingsView(store: store, isPresentedInSheet: true)
            }
            .frame(width: 400, height: 420)
        }
    }

    private var kpiMetricsGrid: some View {
        let semGPA = activeSemester.map { store.semesterGPASummary(for: $0) }
        let overdueCount = agenda.upcomingDeadlinesAndExams.filter { $0.event.isOverdue(at: referenceDate) }.count
        let columns = Array(repeating: GridItem(.flexible(), spacing: DesignTokens.spaceS), count: isWideLayout ? 4 : 2)

        return LazyVGrid(columns: columns, spacing: DesignTokens.spaceS) {
            kpiCard(
                title: store.L("GPA học kỳ", "Semester GPA"),
                systemImage: "graduationcap",
                value: semGPA?.gpa4.map { "\(GradeFormatter.formatScore($0, minFractionDigits: 2, maxFractionDigits: 2)) / 4" } ?? "-",
                subtitle: semGPA.map { "\($0.completedCourseCount)/\($0.totalCourseCount) " + store.L("môn hoàn tất", "completed") },
                tint: .accentColor
            )
            kpiCard(
                title: store.L("Điểm hệ 10", "10-point avg"),
                systemImage: "chart.bar",
                value: semGPA?.average10.map { GradeFormatter.formatScore($0, minFractionDigits: 2, maxFractionDigits: 2) } ?? "-",
                subtitle: nil,
                tint: .primary
            )
            kpiCard(
                title: store.L("Chuyên cần", "Attendance"),
                systemImage: "checkmark.shield",
                value: agenda.trackedCourseCount > 0 ? "\(agenda.safeAttendanceCourseCount)/\(agenda.trackedCourseCount)" : "-",
                subtitle: agenda.atRiskCourses.isEmpty ? nil : store.L("\(agenda.atRiskCourses.count) môn cần chú ý", "\(agenda.atRiskCourses.count) at risk"),
                tint: agenda.trackedCourseCount == 0 ? .secondary : (agenda.atRiskCourses.isEmpty ? .green : .orange)
            )
            kpiCard(
                title: store.L("Deadline & Thi", "Deadlines & exams"),
                systemImage: "flag",
                value: "\(agenda.upcomingDeadlinesAndExams.count)",
                subtitle: overdueCount > 0 ? store.L("\(overdueCount) quá hạn", "\(overdueCount) overdue") : nil,
                tint: overdueCount > 0 ? .red : .blue
            )
        }
    }

    private func kpiCard(title: String, systemImage: String, value: String, subtitle: String? = nil, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(title, systemImage: systemImage)
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
                .labelStyle(.titleAndIcon)
                .lineLimit(1)
            Text(value)
                .font(.title2.bold())
                .monospacedDigit()
                .foregroundStyle(tint)
                .lineLimit(1)
            if let subtitle {
                Text(subtitle)
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .padding(DesignTokens.spaceSM)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: .rect(cornerRadius: DesignTokens.radiusL))
    }

    private var needsAttentionCard: some View {
        let standaloneOverdueTasks = agenda.overdueChecklistTasks.filter { !attentionIDs.contains($0.eventWithCourse.event.id) }
        let totalCount = agenda.needsAttention.count + agenda.overdueChecklistTasks.count
        var remaining = showAllNeedsAttention ? Int.max : 5
        var visibleEventSlices: [(item: AcademicEventWithCourse, tasks: [DashboardChecklistTask])] = []
        for item in agenda.needsAttention {
            guard remaining > 0 else { break }
            remaining -= 1
            let allTasks = agenda.overdueChecklistTasks.filter { $0.eventWithCourse.event.id == item.event.id }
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
                .foregroundStyle(.primary)
                Spacer(minLength: 4)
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

            ForEach(visibleEventSlices, id: \.item.event.id) { slice in
                VStack(alignment: .leading, spacing: DesignTokens.spaceS) {
                    HStack {
                        Label(slice.item.displayCourseTag, systemImage: slice.item.event.kind.sfSymbol)
                            .font(.caption.bold())
                            .foregroundStyle(DashboardUI.color(for: slice.item.event.kind))
                        Spacer()
                        Text(DashboardUI.formattedShortDate(slice.item.event.startDate, language: store.language))
                            .font(.caption)
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }

                    Text(slice.item.displayCompactTitle)
                        .font(.subheadline.weight(.medium))

                    quickTriageButtons(for: slice.item)

                    if !slice.tasks.isEmpty {
                        VStack(alignment: .leading, spacing: 4) {
                            Divider()
                            ForEach(slice.tasks) { task in
                                iosDashboardChecklistRow(task, compact: true)
                            }
                        }
                    }
                }
                .padding(DesignTokens.spaceSM)
                .background(Color(uiColor: .tertiarySystemGroupedBackground), in: .rect(cornerRadius: DesignTokens.radiusM))
            }

            ForEach(visibleStandaloneTasks) { task in
                iosDashboardChecklistRow(task, compact: false)
                    .padding(DesignTokens.spaceS)
                    .background(Color(uiColor: .tertiarySystemGroupedBackground), in: .rect(cornerRadius: DesignTokens.radiusM))
            }
        }
        .padding(DesignTokens.spaceM)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: .rect(cornerRadius: DesignTokens.radiusL))
    }

    private func iosDashboardChecklistRow(_ task: DashboardChecklistTask, compact: Bool) -> some View {
        let item = task.eventWithCourse
        let tint = task.isOverdue ? Color.red : DashboardUI.statusColor(for: item.event, at: referenceDate)
        return HStack(spacing: 8) {
            Button {
                store.toggleChecklistItem(courseID: item.courseID, eventID: item.event.id, itemID: task.item.id)
                hapticCount += 1
            } label: {
                Image(systemName: task.item.isCompleted ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(task.item.isCompleted ? Color.green : tint)
                    .font(.system(size: compact ? 15 : 17))
                    .frame(minWidth: 32, minHeight: 32)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(store.L("Hoàn thành \(task.item.title)", "Complete \(task.item.title)"))

            Button {
                editingEventTarget = item
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(task.item.title)
                        .font(compact ? .caption.weight(.medium) : .subheadline.weight(.medium))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    if !compact {
                        HStack(spacing: 6) {
                            Text(item.displayCourseTag)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            MetaSeparatorBar(color: .secondary)
                            Text(item.displayCompactTitle)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                            Spacer(minLength: 4)
                            Text(DashboardUI.relativeCountdown(to: item.event.effectiveEndDate, from: referenceDate, language: store.language))
                                .font(.caption.weight(.semibold))
                                .monospacedDigit()
                                .foregroundStyle(tint)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }

    @ViewBuilder
    private func quickTriageButtons(for item: AcademicEventWithCourse) -> some View {
        switch item.event.kind {
        case .lecture, .tutorial:
            HStack(spacing: DesignTokens.spaceS) {
                Button(store.L("Có mặt", "Present")) {
                    store.setAttendanceStatus(courseID: item.courseID, eventID: item.event.id, status: .present)
                    hapticCount += 1
                }
                .buttonStyle(.borderedProminent)
                .tint(Color(red: 0, green: 0.28, blue: 0.65))
                .frame(minHeight: 44)

                Button(store.L("Muộn", "Late")) {
                    store.setAttendanceStatus(courseID: item.courseID, eventID: item.event.id, status: .late)
                    hapticCount += 1
                }
                .buttonStyle(.bordered)
                .frame(minHeight: 44)

                Menu(store.L("Vắng", "Absent")) {
                    Button(store.L("Vắng không phép", "Unexcused Absence")) {
                        store.setAttendanceStatus(courseID: item.courseID, eventID: item.event.id, status: .unexcusedAbsent)
                        hapticCount += 1
                    }
                    Button(store.L("Vắng có phép", "Excused Absence")) {
                        store.setAttendanceStatus(courseID: item.courseID, eventID: item.event.id, status: .excusedAbsent)
                        hapticCount += 1
                    }
                }
                .buttonStyle(.bordered)
                .frame(minHeight: 44)
            }
        case .deadline:
            HStack(spacing: DesignTokens.spaceS) {
                Button(store.L("Đã nộp", "Submitted")) {
                    store.setSubmissionStatus(courseID: item.courseID, eventID: item.event.id, status: .submitted)
                    hapticCount += 1
                }
                .buttonStyle(.borderedProminent)
                .tint(Color(red: 0, green: 0.28, blue: 0.65))
                .frame(minHeight: 44)

                Button(store.L("Nộp muộn", "Submitted Late")) {
                    store.setSubmissionStatus(courseID: item.courseID, eventID: item.event.id, status: .submittedLate)
                    hapticCount += 1
                }
                .buttonStyle(.bordered)
                .frame(minHeight: 44)
            }
        case .exam:
            HStack(spacing: DesignTokens.spaceS) {
                Button(store.L("Đã thi", "Completed")) {
                    store.setExamStatus(courseID: item.courseID, eventID: item.event.id, status: .completed)
                    hapticCount += 1
                }
                .buttonStyle(.borderedProminent)
                .tint(Color(red: 0, green: 0.28, blue: 0.65))
                .frame(minHeight: 44)

                Button(store.L("Vắng thi", "Absent")) {
                    store.setExamStatus(courseID: item.courseID, eventID: item.event.id, status: .absent)
                    hapticCount += 1
                }
                .buttonStyle(.bordered)
                .tint(.red)
                .frame(minHeight: 44)
            }
        }
    }

    private func agendaSectionCard(
        title: String,
        subtitle: String? = nil,
        systemImage: String,
        events: [AcademicEventWithCourse],
        emptyText: String
    ) -> some View {
        VStack(alignment: .leading, spacing: DesignTokens.spaceSM) {
            HStack {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Label(title, systemImage: systemImage)
                        .font(.headline)
                    if let subtitle {
                        Text(subtitle)
                            .font(.subheadline)
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 4)
                Button(store.L("Xem lịch", "Schedule"), action: onOpenScheduleTab)
                    .font(.subheadline)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }

            if events.isEmpty {
                Text(emptyText)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(events) { item in
                    iosEventRow(item)
                }
            }
        }
        .padding(DesignTokens.spaceM)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: .rect(cornerRadius: DesignTokens.radiusL))
    }

    private func iosEventRow(_ item: AcademicEventWithCourse) -> some View {
        let tint = DashboardUI.color(for: item.event.kind)
        let statusTint = DashboardUI.statusColor(for: item.event, at: referenceDate)
        let progress = item.event.checklistProgress
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: DesignTokens.spaceSM) {
                Button {
                    editingEventTarget = item
                } label: {
                    HStack(spacing: DesignTokens.spaceSM) {
                        Rectangle()
                            .fill(tint)
                            .frame(width: 3.5)
                            .clipShape(Capsule())

                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 6) {
                                Text(item.displayCourseTag)
                                    .font(.caption.bold())
                                    .foregroundStyle(tint)
                                Text(item.displayCompactTitle)
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)
                            }

                            HStack(spacing: 6) {
                                SeparatedMetaLine(
                                    parts: [
                                        DashboardUI.formattedShortDate(item.event.startDate, language: store.language),
                                        DashboardUI.formattedTimeRange(for: item.event, language: store.language)
                                    ],
                                    color: tint
                                )
                                .font(.caption)
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                                .layoutPriority(1)
                                if !item.effectiveRoom.isEmpty {
                                    MetaSeparatorBar(color: tint)
                                    Text(item.effectiveRoom)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                                if progress.total > 0 {
                                    Label("\(progress.completed)/\(progress.total)", systemImage: "checklist")
                                        .font(.caption)
                                        .monospacedDigit()
                                        .foregroundStyle(.secondary)
                                        .fixedSize()
                                }
                            }
                        }

                        Spacer(minLength: 4)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                iosStatusMenuPill(for: item, statusTint: statusTint)
            }
            .fixedSize(horizontal: false, vertical: true)

            if item.event.kind.isAttendanceTracked && (item.event.attendanceStatus == .excusedAbsent || item.event.attendanceStatus == .unexcusedAbsent) {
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
                            hapticCount += 1
                        }
                    )
                )
                .toggleStyle(.switch)
                .controlSize(.mini)
                .font(.caption.weight(.medium))
                .foregroundStyle(item.event.exemptFromAttendancePenalty ? Color.accentColor : .secondary)
                .padding(.leading, 14)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(DesignTokens.spaceS)
        .background(Color(uiColor: .tertiarySystemGroupedBackground), in: .rect(cornerRadius: DesignTokens.radiusM))
    }

    @ViewBuilder
    private func iosStatusMenuPill(for item: AcademicEventWithCourse, statusTint: Color) -> some View {
        let pillLabel = Text(item.event.localizedStatusLabel(at: referenceDate, language: store.language))
            .font(.caption.weight(.semibold))
            .lineLimit(1)
            .foregroundStyle(statusTint)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(statusTint.opacity(0.14), in: Capsule())

        switch item.event.kind {
        case .lecture, .tutorial:
            Menu {
                ForEach(AttendanceStatus.allCases) { status in
                    Button {
                        store.setAttendanceStatus(courseID: item.courseID, eventID: item.event.id, status: status)
                        hapticCount += 1
                    } label: {
                        Label(status.localizedTitle(for: store.language), systemImage: status.sfSymbol)
                    }
                }
            } label: {
                pillLabel
            }
            .fixedSize()
        case .deadline:
            Menu {
                ForEach(SubmissionStatus.allCases) { status in
                    Button {
                        store.setSubmissionStatus(courseID: item.courseID, eventID: item.event.id, status: status)
                        hapticCount += 1
                    } label: {
                        Label(status.localizedTitle(for: store.language), systemImage: status.sfSymbol)
                    }
                }
            } label: {
                pillLabel
            }
            .fixedSize()
        case .exam:
            Menu {
                ForEach(ExamStatus.allCases) { status in
                    Button {
                        store.setExamStatus(courseID: item.courseID, eventID: item.event.id, status: status)
                        hapticCount += 1
                    } label: {
                        Label(status.localizedTitle(for: store.language), systemImage: status.sfSymbol)
                    }
                }
            } label: {
                pillLabel
            }
            .fixedSize()
        }
    }

    private var atRiskCard: some View {
        VStack(alignment: .leading, spacing: DesignTokens.spaceSM) {
            Label(store.L("Cảnh báo chuyên cần", "Attendance Watchlist"), systemImage: "exclamationmark.triangle.fill")
                .font(.headline)
                .foregroundStyle(.orange)

            ForEach(agenda.atRiskCourses) { alert in
                let tint = DashboardUI.color(for: alert.summary.health)
                Button {
                    navigationPath.append(.courseDetail(alert.course.id))
                } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(alert.course.name)
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(.primary)
                            SeparatedMetaLine(
                                parts: [
                                    store.L("Còn nghỉ \(alert.summary.canSkipCount)", "Skip \(alert.summary.canSkipCount) left"),
                                    store.L("Còn muộn \(alert.summary.canLateCount)", "Late \(alert.summary.canLateCount) left")
                                ],
                                color: tint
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
                    .background(Color(uiColor: .tertiarySystemGroupedBackground), in: .rect(cornerRadius: DesignTokens.radiusM))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(DesignTokens.spaceM)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: .rect(cornerRadius: DesignTokens.radiusL))
    }

    private var upcomingDeadlinesCard: some View {
        let hasUpcomingTasks = !agenda.upcomingChecklistTasks.isEmpty
        let effectiveMode: DeadlineCardMode = hasUpcomingTasks ? deadlineCardMode : .deadlines

        return VStack(alignment: .leading, spacing: DesignTokens.spaceSM) {
            HStack(spacing: 8) {
                Label(store.L("Deadline & Lịch thi", "Deadlines & Exams"), systemImage: "flag.fill")
                    .font(.headline)
                Spacer(minLength: 4)
                if hasUpcomingTasks {
                    Picker(store.L("Chế độ xem", "View Mode"), selection: $deadlineCardMode) {
                        Text(store.L("Mốc hạn", "Dates")).tag(DeadlineCardMode.deadlines)
                        Text(store.L("Việc (\(agenda.upcomingChecklistTasks.count))", "Tasks (\(agenda.upcomingChecklistTasks.count))")).tag(DeadlineCardMode.tasks)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .fixedSize()
                }
            }

            if effectiveMode == .tasks {
                ForEach(agenda.upcomingChecklistTasks.prefix(12)) { task in
                    iosDashboardChecklistRow(task, compact: false)
                        .padding(DesignTokens.spaceS)
                        .background(Color(uiColor: .tertiarySystemGroupedBackground), in: .rect(cornerRadius: DesignTokens.radiusM))
                }
            } else {
                ForEach(upcomingEvents.prefix(6)) { item in
                    let uncompletedTasks = item.event.checklist.filter { !$0.isCompleted }
                    let isExpanded = expandedChecklistEventIDs.contains(item.event.id)
                    let visibleTasks = isExpanded ? uncompletedTasks : Array(uncompletedTasks.prefix(3))
                    let progress = item.event.checklistProgress

                    VStack(alignment: .leading, spacing: 6) {
                        Button {
                            navigationPath.append(.courseDetail(item.courseID))
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.displayCompactTitle)
                                        .font(.subheadline.weight(.medium))
                                        .foregroundStyle(.primary)
                                    let kindTint = DashboardUI.color(for: item.event.kind)
                                    HStack(spacing: 6) {
                                        Text(item.displayCourseTag)
                                            .font(.caption.bold())
                                            .foregroundStyle(kindTint)
                                            .lineLimit(1)
                                        MetaSeparatorBar(color: kindTint)
                                        Text(DashboardUI.formattedShortDate(item.event.startDate, language: store.language))
                                            .font(.caption)
                                            .monospacedDigit()
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                        if progress.total > 0 {
                                            Text("\(progress.completed)/\(progress.total)")
                                                .font(.caption)
                                                .monospacedDigit()
                                                .foregroundStyle(.secondary)
                                        }
                                    }
                                }
                                Spacer()
                                Text(DashboardUI.relativeCountdown(to: item.event.effectiveEndDate, from: referenceDate, language: store.language))
                                    .font(.caption.weight(.semibold))
                                    .monospacedDigit()
                                    .foregroundStyle(DashboardUI.statusColor(for: item.event, at: referenceDate))
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)

                        if !visibleTasks.isEmpty {
                            VStack(alignment: .leading, spacing: 2) {
                                ForEach(visibleTasks) { taskItem in
                                    iosDashboardChecklistRow(
                                        DashboardChecklistTask(eventWithCourse: item, item: taskItem, isOverdue: false),
                                        compact: true
                                    )
                                }
                                if uncompletedTasks.count > 3 {
                                    Button {
                                        if isExpanded {
                                            expandedChecklistEventIDs.remove(item.event.id)
                                        } else {
                                            expandedChecklistEventIDs.insert(item.event.id)
                                        }
                                    } label: {
                                        Text(isExpanded
                                             ? store.L("Thu gọn", "Show Less")
                                             : store.L("+\(uncompletedTasks.count - 3) việc nữa", "+\(uncompletedTasks.count - 3) more"))
                                            .font(.caption2.weight(.semibold))
                                            .foregroundStyle(Color.accentColor)
                                            .padding(.vertical, 2)
                                    }
                                    .buttonStyle(.plain)
                                    .padding(.leading, 40)
                                }
                            }
                        }
                    }
                    .padding(DesignTokens.spaceS)
                    .background(Color(uiColor: .tertiarySystemGroupedBackground), in: .rect(cornerRadius: DesignTokens.radiusM))
                }
            }
        }
        .padding(DesignTokens.spaceM)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: .rect(cornerRadius: DesignTokens.radiusL))
    }
}
