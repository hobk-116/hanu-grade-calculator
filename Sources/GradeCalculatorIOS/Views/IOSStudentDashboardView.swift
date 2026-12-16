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

    @State private var navigationPath: [IOSRoute] = []
    @State private var showNewEventSheet = false
    @State private var editingEventTarget: AcademicEventWithCourse?
    @State private var showProfileSheet = false
    @State private var showUpdateSheet = false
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
                    } else {
                    kpiMetricsGrid

                    if !agenda.needsAttention.isEmpty {
                        needsAttentionCard
                    }

                    agendaSectionCard(
                        title: store.L("Hai ngày tới", "Next Two Days"),
                        systemImage: "sun.max",
                        events: agenda.nextTwoDays.filter { !attentionIDs.contains($0.event.id) },
                        emptyText: store.L("Không có lịch học hay hạn nộp nào trong hôm nay và ngày mai.", "Nothing scheduled for today or tomorrow.")
                    )

                    agendaSectionCard(
                        title: store.L("Phần còn lại của tuần", "Rest of This Week"),
                        systemImage: "calendar",
                        events: agenda.thisWeek,
                        emptyText: store.L("Không có sự kiện thêm nào trong 5 ngày tới.", "No additional events in the next 5 days.")
                    )

                    if !agenda.atRiskCourses.isEmpty {
                        atRiskCard
                    }

                    if !upcomingEvents.isEmpty {
                        upcomingDeadlinesCard
                    }
                    }
                }
                .padding(DesignTokens.spaceM)
                .padding(.bottom, DesignTokens.spaceL)
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle(store.L("Bảng điều khiển", "Dashboard"))
            .navigationBarTitleDisplayMode(.large)
            .navigationDestination(for: IOSRoute.self) { route in
                switch route {
                case .semesterOverview(let id):
                    IOSSemesterOverviewView(
                        store: store,
                        semesterID: id,
                        onOpenCourse: { navigationPath.append(.courseDetail($0)) },
                        onEditSemester: { _ in },
                        onAddCourse: { _ in }
                    )
                case .courseDetail(let id):
                    IOSCourseDetailView(store: store, courseID: id)
                }
            }
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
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
                if store.isCloudSyncConfigured {
                    _ = await store.syncWithCloudNow(silentIfUnchanged: true)
                }
                if store.isGistSyncConfigured {
                    _ = await store.syncWithGistNow()
                }
            }
            .sheet(isPresented: $showNewEventSheet) {
                IOSEventFormSheet(store: store)
            }
            .sheet(item: $editingEventTarget) { item in
                IOSEventFormSheet(store: store, fixedCourseID: item.courseID, editingEvent: item.event)
            }
            .sheet(isPresented: $showProfileSheet) {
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

                Image(systemName: "chevron.right")
                    .font(.caption.bold())
                    .foregroundStyle(.tertiary)
            }
            .padding(DesignTokens.spaceM)
            .background(Color(uiColor: .secondarySystemGroupedBackground), in: .rect(cornerRadius: DesignTokens.radiusL))
        }
        .buttonStyle(.plain)
    }

    private var kpiMetricsGrid: some View {
        let semGPA = activeSemester.map { store.semesterGPASummary(for: $0) }
        let overdueCount = agenda.upcomingDeadlinesAndExams.filter { $0.event.isOverdue(at: referenceDate) }.count
        let columns = [GridItem(.flexible(), spacing: DesignTokens.spaceS), GridItem(.flexible(), spacing: DesignTokens.spaceS)]

        return LazyVGrid(columns: columns, spacing: DesignTokens.spaceS) {
            kpiCard(
                title: store.L("GPA kỳ này", "Current GPA"),
                value: semGPA?.gpa4.map { GradeFormatter.formatScore($0, minFractionDigits: 2, maxFractionDigits: 2) } ?? "-",
                subtitle: activeSemester?.name ?? store.L("Chưa có kỳ", "No semester"),
                tint: .accentColor
            )
            kpiCard(
                title: store.L("Trung bình (10)", "Avg (10.0)"),
                value: semGPA?.average10.map { GradeFormatter.formatScore($0, minFractionDigits: 2, maxFractionDigits: 2) } ?? "-",
                subtitle: store.L("Độc lập điểm danh", "Independent"),
                tint: .primary
            )
            kpiCard(
                title: store.L("Chuyên cần", "Attendance"),
                value: agenda.trackedCourseCount > 0 ? "\(agenda.safeAttendanceCourseCount)/\(agenda.trackedCourseCount)" : "-",
                subtitle: agenda.trackedCourseCount == 0 ? store.L("Chưa có buổi học", "No sessions yet") : agenda.atRiskCourses.isEmpty
                    ? store.L("Môn an toàn", "Safe courses")
                    : store.L("\(agenda.atRiskCourses.count) môn nguy cơ", "\(agenda.atRiskCourses.count) at risk"),
                tint: agenda.trackedCourseCount == 0 ? .secondary : (agenda.atRiskCourses.isEmpty ? .green : .orange)
            )
            kpiCard(
                title: store.L("Deadline & Thi", "Deadlines/Exams"),
                value: "\(agenda.upcomingDeadlinesAndExams.count)",
                subtitle: overdueCount > 0
                    ? store.L("\(overdueCount) quá hạn", "\(overdueCount) overdue")
                    : store.L("Đang chờ", "Upcoming"),
                tint: overdueCount > 0 ? .red : .blue
            )
        }
    }

    private func kpiCard(title: String, value: String, subtitle: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.title2.bold())
                .monospacedDigit()
                .foregroundStyle(tint)
                .lineLimit(1)
            Text(subtitle)
                .font(.caption)
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .padding(DesignTokens.spaceSM)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: .rect(cornerRadius: DesignTokens.radiusL))
    }

    private var needsAttentionCard: some View {
        VStack(alignment: .leading, spacing: DesignTokens.spaceSM) {
            Label(
                store.L("Cần cập nhật trạng thái (\(agenda.needsAttention.count))", "Needs Status Update (\(agenda.needsAttention.count))"),
                systemImage: "exclamationmark.circle.fill"
            )
            .font(.headline)
            .foregroundStyle(.primary)

            ForEach(agenda.needsAttention) { item in
                VStack(alignment: .leading, spacing: DesignTokens.spaceS) {
                    HStack {
                        Label(item.displayCourseTag, systemImage: item.event.kind.sfSymbol)
                            .font(.caption.bold())
                            .foregroundStyle(DashboardUI.color(for: item.event.kind))
                        Spacer()
                        Text(DashboardUI.formattedShortDate(item.event.startDate, language: store.language))
                            .font(.caption)
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }

                    Text(item.event.title)
                        .font(.subheadline.weight(.medium))

                    quickTriageButtons(for: item)
                }
                .padding(DesignTokens.spaceSM)
                .background(Color(uiColor: .tertiarySystemGroupedBackground), in: .rect(cornerRadius: DesignTokens.radiusM))
            }
        }
        .padding(DesignTokens.spaceM)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: .rect(cornerRadius: DesignTokens.radiusL))
    }

    @ViewBuilder
    private func quickTriageButtons(for item: AcademicEventWithCourse) -> some View {
        switch item.event.kind {
        case .lecture, .tutorial:
            HStack(spacing: DesignTokens.spaceS) {
                Button {
                    store.setAttendanceStatus(courseID: item.courseID, eventID: item.event.id, status: .present)
                    hapticCount += 1
                } label: {
                    Text(store.L("Có mặt", "Present"))
                        .padding(.vertical, 4)
                        .frame(minHeight: 36)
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
            Button {
                store.setSubmissionStatus(courseID: item.courseID, eventID: item.event.id, status: .submitted)
                hapticCount += 1
            } label: {
                Text(store.L("Đánh dấu Đã nộp", "Mark Submitted"))
                    .padding(.vertical, 4)
                    .frame(minHeight: 36)
            }
            .buttonStyle(.borderedProminent)
            .tint(Color(red: 0, green: 0.28, blue: 0.65))
            .frame(minHeight: 44)
        case .exam:
            HStack(spacing: DesignTokens.spaceS) {
                Button {
                    store.setExamStatus(courseID: item.courseID, eventID: item.event.id, status: .completed)
                    hapticCount += 1
                } label: {
                    Text(store.L("Đã thi", "Completed"))
                        .padding(.vertical, 4)
                        .frame(minHeight: 36)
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
        systemImage: String,
        events: [AcademicEventWithCourse],
        emptyText: String
    ) -> some View {
        VStack(alignment: .leading, spacing: DesignTokens.spaceSM) {
            HStack {
                Label(title, systemImage: systemImage)
                    .font(.headline)
                Spacer()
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
                    Button {
                        editingEventTarget = item
                    } label: {
                        iosEventRow(item)
                    }
                    .buttonStyle(.plain)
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
        return HStack(spacing: DesignTokens.spaceSM) {
            Rectangle()
                .fill(tint)
                .frame(width: 3.5)
                .clipShape(Capsule())

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(item.displayCourseTag)
                        .font(.caption.bold())
                        .foregroundStyle(tint)
                    Text(item.event.title)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                }

                HStack(spacing: 6) {
                    Text("\(DashboardUI.formattedShortDate(item.event.startDate, language: store.language)) · \(DashboardUI.formattedTimeRange(for: item.event, language: store.language))")
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .layoutPriority(1)
                    if !item.effectiveRoom.isEmpty {
                        Text("· \(item.effectiveRoom)")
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

            Text(item.event.localizedStatusLabel(at: referenceDate, language: store.language))
                .font(.caption.weight(.semibold))
                .foregroundStyle(statusTint)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(statusTint.opacity(0.14), in: Capsule())
        }
        .padding(DesignTokens.spaceS)
        .background(Color(uiColor: .tertiarySystemGroupedBackground), in: .rect(cornerRadius: DesignTokens.radiusM))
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
                            Text(store.L(
                                "Còn nghỉ \(alert.summary.canSkipCount) · Còn muộn \(alert.summary.canLateCount)",
                                "Skip \(alert.summary.canSkipCount) left · Late \(alert.summary.canLateCount) left"
                            ))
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
        VStack(alignment: .leading, spacing: DesignTokens.spaceSM) {
            Label(store.L("Deadline & Lịch thi sắp tới", "Upcoming Deadlines & Exams"), systemImage: "flag.fill")
                .font(.headline)

            ForEach(upcomingEvents.prefix(6)) { item in
                Button {
                    navigationPath.append(.courseDetail(item.courseID))
                } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.event.title)
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(.primary)
                            Text("\(item.displayCourseTag) · \(DashboardUI.formattedShortDate(item.event.startDate, language: store.language))")
                                .font(.caption)
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text(DashboardUI.relativeCountdown(to: item.event.effectiveEndDate, from: referenceDate, language: store.language))
                            .font(.caption.weight(.semibold))
                            .monospacedDigit()
                            .foregroundStyle(DashboardUI.statusColor(for: item.event, at: referenceDate))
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
}
