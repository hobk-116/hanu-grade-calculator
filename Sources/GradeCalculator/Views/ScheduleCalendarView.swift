import SwiftUI
import AppKit
import GradeCalculatorCore
import GradeCalculatorSymbols

private enum ScheduleDisplayMode: String, CaseIterable, Identifiable {
    case week
    case month
    case list

    var id: String { rawValue }

    func localizedTitle(for language: AppLanguage) -> String {
        switch self {
        case .week: return language.pick("Tuần", "Week")
        case .month: return language.pick("Tháng", "Month")
        case .list: return language.pick("Danh sách", "List")
        }
    }
}

private struct MacScheduleEventsKey: Equatable {
    let dataRevision: UInt64
    let semesterID: UUID?
    let filter: ScheduleEventFilter
}

private struct MacScheduleCacheKey: Equatable {
    let dataRevision: UInt64
    let semesterID: UUID?
    let filter: ScheduleEventFilter
    let language: AppLanguage
    let timeZoneID: String
}

private struct MacScheduleDaySection: Identifiable {
    var id: Date { day }
    let day: Date
    let formattedTitle: String
    let events: [AcademicEventWithCourse]
}

private struct MacScheduleDerivedSnapshot {
    let key: MacScheduleCacheKey
    let events: [AcademicEventWithCourse]
    let eventsByDay: [Date: [AcademicEventWithCourse]]
    let groupedDays: [MacScheduleDaySection]
}

@MainActor
private final class MacScheduleEventsCacheBox {
    var key: MacScheduleEventsKey?
    var events: [AcademicEventWithCourse] = []
}

@MainActor
private final class MacScheduleSnapshotCacheBox {
    var snapshot: MacScheduleDerivedSnapshot?
}

private final class MacClosureMenuItem: NSMenuItem {
    private let handler: () -> Void

    init(title: String, symbolName: String? = nil, isSelected: Bool = false, handler: @escaping () -> Void) {
        self.handler = handler
        super.init(title: title, action: #selector(invoke), keyEquivalent: "")
        self.target = self
        if let symbolName {
            self.image = NSImage(systemSymbolName: symbolName, accessibilityDescription: title)
        }
        if isSelected {
            self.state = .on
        }
    }

    @available(*, unavailable)
    required init(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    @objc private func invoke() {
        handler()
    }
}

private struct FullEditorTarget: Identifiable {
    let id = UUID()
    let fixedCourseID: UUID?
    let editingEvent: AcademicEvent?
    let initialCourseID: UUID?
    let draft: AcademicEvent
}

struct ScheduleCalendarView: View {
    @Bindable var store: GradeStore
    let onAddEvent: (Date) -> Void

    @AppStorage("schedule.weekLayoutStyle") private var weekLayoutStyleRaw: String = ScheduleWeekLayoutStyle.timeline.rawValue
    @State private var displayMode: ScheduleDisplayMode = .week
    @State private var eventFilter: ScheduleEventFilter = .all
    @State private var selectedSemesterID: UUID? = nil
    @State private var anchorDate: Date = Date()
    @State private var weekStartDate: Date = StudentDashboardEngine.hanuCalendar.dateInterval(of: .weekOfYear, for: Date())?.start
        ?? StudentDashboardEngine.hanuCalendar.startOfDay(for: Date())
    @State private var selectedWeekDay: Date = Calendar.current.startOfDay(for: Date())
    @State private var selectedMonthDay: Date = Calendar.current.startOfDay(for: Date())
    @State private var showShiftReference = false
    @State private var editingTarget: AcademicEventWithCourse?
    @State private var fullEditorTarget: FullEditorTarget?
    @State private var scrollToNowTrigger = 0
    @State private var listScrollToTodayTrigger = 0
    @State private var eventsCacheBox = MacScheduleEventsCacheBox()
    @State private var snapshotCacheBox = MacScheduleSnapshotCacheBox()
    @State private var zoomCommand: MacTimelineZoomCommand?
    @State private var zoomCommandCounter = 0
    @State private var allDaySheetTarget: AllDaySheetTarget?
    @State private var shiftWeekTarget: AcademicEventWithCourse?
    @State private var pendingHolidayConflict: (holiday: CalendarAllDayEvent, summary: HolidayConflictSummary)?
    @State private var shiftFeedbackMessage: String?

    private struct AllDaySheetTarget: Identifiable {
        let id = UUID()
        let editingEvent: CalendarAllDayEvent?
        let initialStartDate: Date
        let initialEndDate: Date
    }

    private var weekLayoutStyle: ScheduleWeekLayoutStyle {
        get { ScheduleWeekLayoutStyle(rawValue: weekLayoutStyleRaw) ?? .timeline }
        nonmutating set { weekLayoutStyleRaw = newValue.rawValue }
    }

    private var calendar: Calendar {
        StudentDashboardEngine.hanuCalendar
    }

    private struct ListAutoScrollKey: Equatable {
        let filter: ScheduleEventFilter
        let semesterID: UUID?
        let hasDays: Bool
    }

    private func listAutoScrollDay(_ snapshot: MacScheduleDerivedSnapshot) -> Date? {
        ScheduleTimelineEngine.listAutoScrollDay(
            sections: snapshot.groupedDays.map { (day: $0.day, events: $0.events) },
            now: Date(), calendar: calendar
        )
    }

    private var currentEventsKey: MacScheduleEventsKey {
        MacScheduleEventsKey(
            dataRevision: store.mutationGeneration,
            semesterID: selectedSemesterID,
            filter: eventFilter
        )
    }

    private var currentCacheKey: MacScheduleCacheKey {
        MacScheduleCacheKey(
            dataRevision: store.mutationGeneration,
            semesterID: selectedSemesterID,
            filter: eventFilter,
            language: store.language,
            timeZoneID: calendar.timeZone.identifier
        )
    }

    private var filteredEvents: [AcademicEventWithCourse] {
        let key = currentEventsKey
        if eventsCacheBox.key == key {
            return eventsCacheBox.events
        }
        let events = store.scheduleEvents(semesterID: key.semesterID, filter: key.filter)
        eventsCacheBox.key = key
        eventsCacheBox.events = events
        return events
    }

    private var snapshot: MacScheduleDerivedSnapshot {
        let key = currentCacheKey
        if let cached = snapshotCacheBox.snapshot, cached.key == key {
            return cached
        }
        let built = buildSnapshot(for: key, events: filteredEvents)
        snapshotCacheBox.snapshot = built
        return built
    }

    private func buildSnapshot(for key: MacScheduleCacheKey, events: [AcademicEventWithCourse]) -> MacScheduleDerivedSnapshot {
        var byDay: [Date: [AcademicEventWithCourse]] = [:]
        byDay.reserveCapacity(max(16, events.count / 2))
        for item in events {
            let day = calendar.startOfDay(for: item.event.startDate)
            byDay[day, default: []].append(item)
        }
        let sortedDays = byDay.keys.sorted()
        let sections: [MacScheduleDaySection] = sortedDays.map { day in
            let dayEvents = (byDay[day] ?? []).sorted { lhs, rhs in
                if lhs.event.startDate != rhs.event.startDate {
                    return lhs.event.startDate < rhs.event.startDate
                }
                return lhs.event.title.localizedCaseInsensitiveCompare(rhs.event.title) == .orderedAscending
            }
            byDay[day] = dayEvents
            return MacScheduleDaySection(
                day: day,
                formattedTitle: DashboardUI.formattedShortDate(day, language: key.language),
                events: dayEvents
            )
        }
        return MacScheduleDerivedSnapshot(
            key: key,
            events: events,
            eventsByDay: byDay,
            groupedDays: sections
        )
    }

    var body: some View {
        let events = filteredEvents
        let isTimelineMode = displayMode == .week && weekLayoutStyle == .timeline
        let activeSnapshot: MacScheduleDerivedSnapshot? = isTimelineMode ? nil : snapshot
        VStack(spacing: 0) {
            unifiedTopBar(eventCount: events.count)
                .padding(.horizontal, DesignTokens.spaceM)
                .padding(.vertical, 8)

            if displayMode == .list {
                Divider()
            }

            if isTimelineMode {
                MacWeekTimelineView(
                    store: store,
                    days: weekDays,
                    events: events,
                    calendarEvents: store.data.calendarEvents,
                    dataRevision: store.mutationGeneration,
                    filterKey: eventFilter,
                    semesterKey: selectedSemesterID,
                    calendar: calendar,
                    scrollToNowTrigger: scrollToNowTrigger,
                    zoomCommand: zoomCommand,
                    onVisibleStartDayChanged: { newStart in
                        let normalized = calendar.startOfDay(for: newStart)
                        weekStartDate = normalized
                        anchorDate = normalized
                        selectedWeekDay = normalized
                    },
                    onMoveOrResizeEvent: { courseID, originalEvent, newStart, newEnd in
                        var updated = originalEvent
                        updated.startDate = newStart
                        updated.endDate = newEnd
                        store.updateEvent(courseID: courseID, event: updated, markManuallyEdited: true)
                    },
                    nativeContextMenuProvider: { makeNativeEventContextMenu(for: $0) },
                    contextMenuBuilder: { eventQuickContextMenu($0) },
                    popoverContentBuilder: { request, closePopover in
                        quickPopoverContent(for: request, onClose: closePopover)
                    }
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if displayMode == .list, let activeSnapshot {
                listScheduleContent(snapshot: activeSnapshot)
            } else if displayMode == .month, let activeSnapshot {
                monthScheduleContent(eventsByDay: activeSnapshot.eventsByDay)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let activeSnapshot {
                ScrollView {
                    VStack(alignment: .leading, spacing: DesignTokens.spaceM) {
                        weekScheduleContent(eventsByDay: activeSnapshot.eventsByDay)
                    }
                    .padding(DesignTokens.spaceM)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .macOSDetailScrollEdgeStyle()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .sheet(item: $editingTarget) { item in
            EventFormSheet(
                store: store,
                fixedCourseID: item.courseID,
                editingEvent: item.event
            )
        }
        .sheet(item: $fullEditorTarget) { target in
            EventFormSheet(
                store: store,
                fixedCourseID: target.fixedCourseID,
                editingEvent: target.editingEvent,
                initialCourseID: target.initialCourseID,
                initialDraft: target.draft
            )
        }
        .popover(isPresented: $showShiftReference) {
            shiftReferencePopover
        }
        .sheet(item: $allDaySheetTarget) { target in
            MacCalendarAllDayEventPopover(
                store: store,
                editingEvent: target.editingEvent,
                initialStartDate: target.initialStartDate,
                initialEndDate: target.initialEndDate,
                calendar: calendar,
                onClose: { allDaySheetTarget = nil },
                onSavedHoliday: { holiday in
                    checkHolidayConflicts(for: holiday)
                }
            )
            .padding(6)
        }
        .confirmationDialog(
            store.L("Dời buổi học sang tuần sau (+1 tuần)", "Move Session to Next Week (+1 Week)"),
            isPresented: Binding(
                get: { shiftWeekTarget != nil },
                set: { if !$0 { shiftWeekTarget = nil } }
            ),
            titleVisibility: .visible
        ) {
            if let target = shiftWeekTarget {
                let followingCount = store.followingSameKindSessionCount(courseID: target.courseID, event: target.event)
                Button(store.L("Chỉ buổi này", "This Session Only")) {
                    let result = store.shiftSessionsByOneWeek(courseID: target.courseID, eventID: target.event.id, scope: .thisOnly, calendar: calendar)
                    showShiftFeedback(result)
                    shiftWeekTarget = nil
                }
                if followingCount > 0 {
                    Button(store.L("Từ buổi này về sau (\(followingCount + 1) buổi)", "This & Following (\(followingCount + 1) Sessions)")) {
                        let result = store.shiftSessionsByOneWeek(courseID: target.courseID, eventID: target.event.id, scope: .thisAndFollowing, calendar: calendar)
                        showShiftFeedback(result)
                        shiftWeekTarget = nil
                    }
                }
            }
            Button(store.L("Hủy", "Cancel"), role: .cancel) {
                shiftWeekTarget = nil
            }
        }
        .alert(
            store.L("Phát hiện buổi học trùng ngày nghỉ", "Classes Overlap With Holiday"),
            isPresented: Binding(
                get: { pendingHolidayConflict != nil },
                set: { if !$0 { pendingHolidayConflict = nil } }
            )
        ) {
            if let conflict = pendingHolidayConflict {
                Button(store.L("Dời các buổi trùng sang tuần sau", "Shift Overlapping Classes Forward")) {
                    let result = store.shiftSessionsConflictingWithHoliday(conflict.holiday, calendar: calendar)
                    showShiftFeedback(result)
                    pendingHolidayConflict = nil
                }
            }
            Button(store.L("Giữ nguyên", "Keep As Is"), role: .cancel) {
                pendingHolidayConflict = nil
            }
        } message: {
            if let conflict = pendingHolidayConflict {
                Text(store.L(
                    "Có \(conflict.summary.affectedSessionCount) buổi học thuộc \(conflict.summary.affectedCourseCount) môn trùng vào kỳ nghỉ \"\(conflict.holiday.title)\". Bạn muốn đẩy toàn bộ chuỗi buổi bị trùng sang sau kỳ nghỉ không?",
                    "\(conflict.summary.affectedSessionCount) sessions across \(conflict.summary.affectedCourseCount) courses overlap with \"\(conflict.holiday.title)\". Shift these series past the holiday?"
                ))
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
        .background {
            MacScheduleKeyMonitor(
                isEnabled: editingTarget == nil && fullEditorTarget == nil && allDaySheetTarget == nil && !showShiftReference && shiftWeekTarget == nil && pendingHolidayConflict == nil,
                onToday: { jumpToToday() },
                onStepBackward: { stepCalendar(by: -1) },
                onStepForward: { stepCalendar(by: 1) },
                onSelectMode: { displayMode = $0 },
                onZoom: { action in
                    guard displayMode == .week && weekLayoutStyle == .timeline else { return }
                    zoomCommandCounter += 1
                    zoomCommand = MacTimelineZoomCommand(action: action, trigger: zoomCommandCounter)
                }
            )
            .frame(width: 0, height: 0)
        }
    }

    private func jumpToToday() {
        let today = Date()
        switch displayMode {
        case .week:
            let todayWeekStart = calendar.dateInterval(of: .weekOfYear, for: today)?.start ?? calendar.startOfDay(for: today)
            weekStartDate = todayWeekStart
            anchorDate = today
            selectedWeekDay = calendar.startOfDay(for: today)
            scrollToNowTrigger += 1
        case .month:
            anchorDate = today
            selectedMonthDay = calendar.startOfDay(for: today)
        case .list:
            listScrollToTodayTrigger += 1
        }
    }

    private func stepCalendar(by direction: Int) {
        switch displayMode {
        case .week:
            shiftWeekWindow(by: direction * 7)
        case .month:
            shiftMonth(by: direction)
        case .list:
            break
        }
    }

    private func checkHolidayConflicts(for holiday: CalendarAllDayEvent) {
        guard holiday.isHoliday else { return }
        let summary = store.holidayConflicts(for: holiday, calendar: calendar)
        if !summary.isEmpty {
            pendingHolidayConflict = (holiday, summary)
        }
    }

    private func showShiftFeedback(_ result: SessionShiftResult) {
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

    @ViewBuilder
    private func quickPopoverContent(for request: MacTimelinePopoverRequest, onClose: @escaping () -> Void) -> some View {
        switch request {
        case .create(let startDate, let endDate):
            MacEventQuickPopover(
                store: store,
                initialKind: .lecture,
                initialStartDate: startDate,
                initialEndDate: endDate,
                calendar: calendar,
                onClose: onClose,
                onExpandFullEditor: { courseID, draft in
                    onClose()
                    fullEditorTarget = FullEditorTarget(
                        fixedCourseID: nil,
                        editingEvent: nil,
                        initialCourseID: courseID,
                        draft: draft
                    )
                }
            )
        case .edit(let item):
            MacEventQuickPopover(
                store: store,
                fixedCourseID: item.courseID,
                editingEvent: item.event,
                initialKind: item.event.kind,
                initialStartDate: item.event.startDate,
                initialEndDate: item.event.endDate,
                calendar: calendar,
                onClose: onClose,
                onExpandFullEditor: { courseID, draft in
                    onClose()
                    fullEditorTarget = FullEditorTarget(
                        fixedCourseID: courseID ?? item.courseID,
                        editingEvent: item.event,
                        initialCourseID: courseID,
                        draft: draft
                    )
                }
            )
        case .createAllDay(let startDate, let endDate):
            MacCalendarAllDayEventPopover(
                store: store,
                initialStartDate: startDate,
                initialEndDate: endDate,
                calendar: calendar,
                onClose: onClose,
                onSavedHoliday: { holiday in
                    checkHolidayConflicts(for: holiday)
                }
            )
        case .editAllDay(let event):
            MacCalendarAllDayEventPopover(
                store: store,
                editingEvent: event,
                initialStartDate: event.startDate,
                initialEndDate: event.endDate,
                calendar: calendar,
                onClose: onClose,
                onSavedHoliday: { holiday in
                    checkHolidayConflicts(for: holiday)
                }
            )
        }
    }

    private var filterPills: some View {
        ViewThatFits(in: .horizontal) {
            filterPillsRow(compactSymbols: false)
                .fixedSize(horizontal: true, vertical: false)
            filterPillsRow(compactSymbols: true)
                .fixedSize(horizontal: true, vertical: false)
        }
    }

    private func filterPillsRow(compactSymbols: Bool) -> some View {
        HStack(spacing: 2) {
            ForEach(ScheduleEventFilter.allCases) { item in
                filterPillButton(for: item, compactSymbols: compactSymbols)
            }
        }
        .padding(2.5)
        .background(Color.primary.opacity(0.06), in: Capsule())
    }

    @ViewBuilder
    private func filterPillButton(for item: ScheduleEventFilter, compactSymbols: Bool) -> some View {
        let isSelected = eventFilter == item
        let useSymbol = compactSymbols && item != .all
        let title = item.localizedTitle(for: store.language)
        let button = Button {
            eventFilter = item
        } label: {
            Group {
                if useSymbol {
                    Image(systemName: filterSymbol(for: item))
                        .font(.system(size: 12, weight: isSelected ? .semibold : .regular))
                        .frame(minWidth: 18, minHeight: 15)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                } else {
                    Text(title)
                        .font(.callout.weight(isSelected ? .semibold : .regular))
                        .lineLimit(1)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                }
            }
            .foregroundStyle(isSelected ? Color.white : Color.primary)
            .background(isSelected ? Color.accentColor : Color.clear, in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityAddTraits(isSelected ? .isSelected : [])

        if useSymbol {
            button.help(title)
        } else {
            button
        }
    }

    private func filterSymbol(for filter: ScheduleEventFilter) -> String {
        switch filter {
        case .all: return "line.3.horizontal.decrease"
        case .lecture: return AcademicEventKind.lecture.sfSymbol
        case .tutorial: return AcademicEventKind.tutorial.sfSymbol
        case .deadline: return AcademicEventKind.deadline.sfSymbol
        case .exam: return AcademicEventKind.exam.sfSymbol
        case .deadlineAndExam: return "calendar.badge.exclamationmark"
        }
    }

    private var semesterPicker: some View {
        Picker(store.L("Học kỳ", "Semester"), selection: $selectedSemesterID) {
            Text(store.L("Tất cả học kỳ", "All Semesters")).tag(Optional<UUID>.none)
            ForEach(store.data.semesters) { sem in
                Text(sem.academicYear.isEmpty ? sem.name : "\(sem.name) (\(sem.academicYear))")
                    .tag(Optional(sem.id))
            }
        }
        .controlSize(.small)
        .frame(minWidth: 130, idealWidth: 185, maxWidth: 195)
    }

    // MARK: - Week View

    private var weekDays: [Date] {
        ScheduleTimelineEngine.rollingDays(startingAt: weekStartDate, count: 7, calendar: calendar)
    }

    private func shiftWeekWindow(by days: Int) {
        guard days != 0, let nextStart = calendar.date(byAdding: .day, value: days, to: weekStartDate) else { return }
        weekStartDate = calendar.startOfDay(for: nextStart)
        anchorDate = weekStartDate
        selectedWeekDay = weekStartDate
    }

    private func formattedMonthYearTitle(for date: Date) -> String {
        let raw = date.formatted(Date.FormatStyle().month(.wide).year().locale(store.language.locale))
        return raw.prefix(1).uppercased() + raw.dropFirst()
    }

    private func unifiedTopBar(eventCount: Int) -> some View {
        let days = weekDays
        let titleText: String
        let subtitleText: String?
        switch displayMode {
        case .week:
            titleText = days.first.map { formattedMonthYearTitle(for: $0) } ?? ""
            if let first = days.first, let last = days.last {
                let style = Date.FormatStyle().day(.twoDigits).month(.twoDigits).locale(store.language.locale)
                subtitleText = "\(first.formatted(style)) – \(last.formatted(style))"
            } else {
                subtitleText = nil
            }
        case .month:
            titleText = formattedMonthYearTitle(for: anchorDate)
            subtitleText = nil
        case .list:
            titleText = store.L("Danh sách sự kiện", "Events List")
            subtitleText = store.L("\(eventCount) sự kiện", "\(eventCount) events")
        }

        let styleBinding = Binding<ScheduleWeekLayoutStyle>(
            get: { weekLayoutStyle },
            set: { weekLayoutStyle = $0 }
        )

        return VStack(alignment: .leading, spacing: 6) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: DesignTokens.spaceS) {
                    topBarTitle(titleText: titleText, subtitleText: subtitleText, showSubtitle: true)
                        .fixedSize(horizontal: true, vertical: false)
                    Spacer(minLength: 10)
                    topBarDateNavigation
                    topBarModeControls(styleBinding: styleBinding)
                    topBarActionControls(compactAddButton: false)
                }

                HStack(spacing: DesignTokens.spaceS) {
                    topBarTitle(titleText: titleText, subtitleText: subtitleText, showSubtitle: false)
                        .fixedSize(horizontal: true, vertical: false)
                    Spacer(minLength: 8)
                    topBarDateNavigation
                    topBarModeControls(styleBinding: styleBinding)
                    topBarActionControls(compactAddButton: true)
                }

                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: DesignTokens.spaceS) {
                        topBarTitle(titleText: titleText, subtitleText: subtitleText, showSubtitle: true)
                        Spacer(minLength: 8)
                        topBarDateNavigation
                    }
                    HStack(spacing: DesignTokens.spaceS) {
                        topBarModeControls(styleBinding: styleBinding)
                        Spacer(minLength: 8)
                        topBarActionControls(compactAddButton: true)
                    }
                }
            }
            .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)

            HStack(spacing: DesignTokens.spaceSM) {
                filterPills
                Spacer(minLength: 8)
                semesterPicker
                    .layoutPriority(1)
            }
            .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder
    private func topBarTitle(titleText: String, subtitleText: String?, showSubtitle: Bool) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(titleText)
                .font(.title3.bold())
                .lineLimit(1)
            if showSubtitle, let subtitleText {
                Text(subtitleText)
                    .font(.callout)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
    }

    @ViewBuilder
    private var topBarDateNavigation: some View {
        if displayMode == .week {
            HStack(spacing: 4) {
                Button {
                    shiftWeekWindow(by: -7)
                } label: {
                    Label(store.L("Tuần trước", "Previous Week"), systemImage: "chevron.left")
                        .labelStyle(.iconOnly)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help(store.L("Tuần trước (←)", "Previous Week (←)"))

                Button(store.L("Hôm nay", "Today")) {
                    jumpToToday()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .fixedSize()
                .help(store.L("Về Hôm nay (T)", "Jump to Today (T)"))

                Button {
                    shiftWeekWindow(by: 7)
                } label: {
                    Label(store.L("Tuần sau", "Next Week"), systemImage: "chevron.right")
                        .labelStyle(.iconOnly)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help(store.L("Tuần sau (→)", "Next Week (→)"))
            }
            .fixedSize()
        } else if displayMode == .month {
            HStack(spacing: 4) {
                Button {
                    shiftMonth(by: -1)
                } label: {
                    Label(store.L("Tháng trước", "Previous Month"), systemImage: "chevron.left")
                        .labelStyle(.iconOnly)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help(store.L("Tháng trước (←)", "Previous Month (←)"))

                Button(store.L("Hôm nay", "Today")) {
                    jumpToToday()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .fixedSize()
                .help(store.L("Về Hôm nay (T)", "Jump to Today (T)"))

                Button {
                    shiftMonth(by: 1)
                } label: {
                    Label(store.L("Tháng sau", "Next Month"), systemImage: "chevron.right")
                        .labelStyle(.iconOnly)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help(store.L("Tháng sau (→)", "Next Month (→)"))
            }
            .fixedSize()
        } else {
            Button(store.L("Hôm nay", "Today")) {
                listScrollToTodayTrigger += 1
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .fixedSize()
            .disabled(listAutoScrollDay(snapshot) == nil)
            .help(store.L("Về Hôm nay (T)", "Jump to Today (T)"))
        }
    }

    @ViewBuilder
    private func topBarModeControls(styleBinding: Binding<ScheduleWeekLayoutStyle>) -> some View {
        HStack(spacing: DesignTokens.spaceS) {
            MacScheduleSegmentedControl(
                options: ScheduleDisplayMode.allCases,
                selection: $displayMode,
                itemAccessibilityLabel: { $0.localizedTitle(for: store.language) }
            ) { mode, isSelected in
                HStack(spacing: 4) {
                    if mode == .week { AppSymbolImage("calendar.weekly").accessibilityHidden(true) }
                    Text(mode.localizedTitle(for: store.language))
                }
                    .font(.callout.weight(isSelected ? .medium : .regular))
                    .padding(.horizontal, 9)
                    .padding(.vertical, 3)
            }
            .help(store.L("Phím tắt: 1 Tuần, 2 Tháng, 3 Danh sách", "Shortcuts: 1 Week, 2 Month, 3 List"))

            if displayMode == .week {
                MacScheduleSegmentedControl(
                    options: ScheduleWeekLayoutStyle.allCases,
                    selection: styleBinding,
                    itemHelp: { $0.localizedTitle(for: store.language) },
                    itemAccessibilityLabel: { $0.localizedTitle(for: store.language) }
                ) { style, isSelected in
                    Image(systemName: style.sfSymbol)
                        .font(.system(size: 12, weight: isSelected ? .semibold : .regular))
                        .frame(width: 24, height: 20)
                }
            }
        }
        .fixedSize()
    }

    @ViewBuilder
    private func topBarActionControls(compactAddButton: Bool) -> some View {
        HStack(spacing: DesignTokens.spaceS) {
            Button {
                showShiftReference = true
            } label: {
                Label(store.L("Bảng Ca học", "Shift Table"), systemImage: "clock")
                    .labelStyle(.iconOnly)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .help(store.L("Bảng Ca học", "Shift Table"))

            let addMenu = Menu {
                Button {
                    let targetDate: Date
                    switch displayMode {
                    case .week: targetDate = anchorDate
                    case .month: targetDate = selectedMonthDay
                    case .list: targetDate = Date()
                    }
                    onAddEvent(targetDate)
                } label: {
                    Label(store.L("Sự kiện theo môn", "Course Event"), systemImage: "book.closed")
                }
                .disabled(store.data.totalCourseCount == 0)

                Button {
                    let targetDay: Date
                    switch displayMode {
                    case .week: targetDay = calendar.startOfDay(for: anchorDate)
                    case .month: targetDay = calendar.startOfDay(for: selectedMonthDay)
                    case .list: targetDay = calendar.startOfDay(for: Date())
                    }
                    allDaySheetTarget = AllDaySheetTarget(
                        editingEvent: nil,
                        initialStartDate: targetDay,
                        initialEndDate: targetDay
                    )
                } label: {
                    AppSymbolLabel(store.L("Sự kiện cả ngày / Nghỉ lễ", "All-Day Event / Holiday"), symbol: "calendar.range")
                }
            } label: {
                if compactAddButton {
                    Label(store.L("Thêm sự kiện", "Add Event"), systemImage: "plus")
                        .labelStyle(.iconOnly)
                } else {
                    Label(store.L("Thêm sự kiện", "Add Event"), systemImage: "plus")
                }
            }
            .menuStyle(.borderedButton)
            .controlSize(.small)
            .fixedSize()

            if compactAddButton {
                addMenu.help(store.L("Thêm sự kiện", "Add Event"))
            } else {
                addMenu
            }
        }
        .fixedSize()
    }

    private func shiftMonth(by delta: Int) {
        guard let next = calendar.date(byAdding: .month, value: delta, to: anchorDate) else { return }
        anchorDate = next
        selectedMonthDay = calendar.isDate(next, equalTo: Date(), toGranularity: .month)
            ? calendar.startOfDay(for: Date())
            : (calendar.dateInterval(of: .month, for: next)?.start ?? next)
    }

    private func weekScheduleContent(eventsByDay: [Date: [AcademicEventWithCourse]]) -> some View {
        let days = weekDays

        return ViewThatFits(in: .horizontal) {
            weekSevenColumnGrid(days: days, eventsByDay: eventsByDay)
                .frame(minWidth: 740)

            weekCompactStripAndDay(days: days, eventsByDay: eventsByDay)
        }
    }

    private func weekSevenColumnGrid(days: [Date], eventsByDay: [Date: [AcademicEventWithCourse]]) -> some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: 8), count: 7)
        return LazyVGrid(columns: columns, alignment: .leading, spacing: 8) {
            ForEach(days, id: \.self) { day in
                let dayKey = calendar.startOfDay(for: day)
                let dayEvents = eventsByDay[dayKey] ?? []
                let isToday = calendar.isDateInToday(day)
                VStack(alignment: .leading, spacing: DesignTokens.spaceS) {
                    HStack {
                        Text(DashboardUI.formattedShortDate(day, language: store.language))
                            .font(.callout.bold())
                            .monospacedDigit()
                            .foregroundStyle(isToday ? Color.accentColor : Color.primary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                        Spacer(minLength: 2)
                        if !dayEvents.isEmpty {
                            Text("\(dayEvents.count)")
                                .font(.caption2.bold())
                                .monospacedDigit()
                                .foregroundStyle(isToday ? Color.accentColor : .secondary)
                        }
                    }

                    Divider()

                    if dayEvents.isEmpty {
                        Text(store.L("Trống", "Free"))
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                            .padding(.vertical, 6)
                    } else {
                        ForEach(dayEvents) { item in
                            compactEventChip(item)
                        }
                    }

                    Spacer(minLength: 0)
                }
                .padding(10)
                .frame(maxWidth: .infinity, minHeight: 220, alignment: .topLeading)
                .background(
                    isToday ? Color.accentColor.opacity(0.06) : Color(nsColor: .controlBackgroundColor),
                    in: RoundedRectangle(cornerRadius: DesignTokens.radiusM, style: .continuous)
                )
                .overlay {
                    RoundedRectangle(cornerRadius: DesignTokens.radiusM, style: .continuous)
                        .strokeBorder(
                            isToday ? Color.accentColor.opacity(0.45) : Color(nsColor: .separatorColor).opacity(0.42),
                            lineWidth: isToday ? 1 : 0.5
                        )
                }
            }
        }
    }

    private func weekCompactStripAndDay(days: [Date], eventsByDay: [Date: [AcademicEventWithCourse]]) -> some View {
        let activeDay = days.first(where: { calendar.isDate($0, inSameDayAs: selectedWeekDay) }) ?? days.first ?? anchorDate
        let activeEvents = eventsByDay[calendar.startOfDay(for: activeDay)] ?? []

        return VStack(alignment: .leading, spacing: DesignTokens.spaceM) {
            HStack(spacing: 6) {
                ForEach(days, id: \.self) { day in
                    let dayEvents = eventsByDay[calendar.startOfDay(for: day)] ?? []
                    let isSelected = calendar.isDate(day, inSameDayAs: activeDay)
                    let isToday = calendar.isDateInToday(day)

                    Button {
                        selectedWeekDay = day
                    } label: {
                        VStack(spacing: 4) {
                            Text(day.formatted(Date.FormatStyle().weekday(.abbreviated).locale(store.language.locale)))
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(isSelected ? .white : .secondary)
                            Text("\(calendar.component(.day, from: day))")
                                .font(.callout.bold())
                                .monospacedDigit()
                                .foregroundStyle(isSelected ? .white : (isToday ? Color.accentColor : .primary))
                            HStack(spacing: 2) {
                                ForEach(dayEvents.prefix(3)) { ev in
                                    Circle()
                                        .fill(isSelected ? Color.white.opacity(0.9) : DashboardUI.color(for: ev.event.kind))
                                        .frame(width: 5, height: 5)
                                }
                            }
                            .frame(height: 6)
                        }
                        .padding(.vertical, 8)
                        .frame(maxWidth: .infinity)
                        .background(
                            isSelected ? Color.accentColor : Color(nsColor: .controlBackgroundColor),
                            in: RoundedRectangle(cornerRadius: DesignTokens.radiusM, style: .continuous)
                        )
                        .overlay {
                            RoundedRectangle(cornerRadius: DesignTokens.radiusM, style: .continuous)
                                .strokeBorder(Color(nsColor: .separatorColor).opacity(isSelected ? 0 : 0.42), lineWidth: 0.5)
                        }
                    }
                    .buttonStyle(.plain)
                }
            }

            VStack(alignment: .leading, spacing: DesignTokens.spaceS) {
                HStack {
                    Text(DashboardUI.formattedShortDate(activeDay, language: store.language))
                        .font(.headline)
                        .monospacedDigit()
                    Spacer()
                    Button {
                        onAddEvent(activeDay)
                    } label: {
                        Label(store.L("Thêm vào ngày này", "Add on This Day"), systemImage: "plus")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(store.data.totalCourseCount == 0)
                }

                if activeEvents.isEmpty {
                    Text(store.L("Không có sự kiện nào trong ngày này.", "No events on this day."))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .padding(.vertical, 6)
                } else {
                    ForEach(activeEvents) { item in
                        fullScheduleRow(item)
                    }
                }
            }
            .macSurfaceCard()
        }
    }

    private func compactEventChip(_ item: AcademicEventWithCourse) -> some View {
        let tint = DashboardUI.color(for: item.event.kind)
        let statusTint = DashboardUI.statusColor(for: item.event)
        return VStack(alignment: .leading, spacing: 4) {
            Button {
                editingTarget = item
            } label: {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 4) {
                        Image(systemName: item.event.kind.sfSymbol)
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(tint)
                        Text(item.displayCourseTag)
                            .font(.caption.bold())
                            .foregroundStyle(tint)
                            .lineLimit(1)
                        Spacer(minLength: 2)
                        Circle()
                            .fill(statusTint)
                            .frame(width: 7, height: 7)
                    }
                    Text(item.event.title)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.primary)
                        .multilineTextAlignment(.leading)
                        .lineLimit(2)
                    Text(DashboardUI.formattedTimeRange(for: item.event, language: store.language))
                        .font(.caption2)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    if !item.effectiveRoom.isEmpty {
                        Text(item.effectiveRoom)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if item.event.kind.isAttendanceTracked && (item.event.attendanceStatus == .excusedAbsent || item.event.attendanceStatus == .unexcusedAbsent) {
                HStack {
                    Spacer(minLength: 0)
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
                    .font(.caption2)
                    .foregroundStyle(item.event.exemptFromAttendancePenalty ? Color.accentColor : .secondary)
                }
            }
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .macInnerRowSurface(cornerRadius: DesignTokens.radiusS)
        .contextMenu {
            eventQuickContextMenu(item)
        }
    }

    // MARK: - Month View

    private struct MonthCalendarCell: Identifiable {
        var id: Date { date }
        let date: Date
        let isCurrentMonth: Bool
    }

    private var monthGridCells: [MonthCalendarCell] {
        guard let monthInterval = calendar.dateInterval(of: .month, for: anchorDate),
              let dayRange = calendar.range(of: .day, in: .month, for: anchorDate) else {
            return []
        }
        let monthStart = calendar.startOfDay(for: monthInterval.start)
        let firstWeekday = calendar.component(.weekday, from: monthStart)
        let leadingBlanks = (firstWeekday - calendar.firstWeekday + 7) % 7
        let totalCells = ((leadingBlanks + dayRange.count + 6) / 7) * 7
        guard let gridStart = calendar.date(byAdding: .day, value: -leadingBlanks, to: monthStart) else {
            return []
        }

        return (0..<totalCells).compactMap { offset in
            guard let date = calendar.date(byAdding: .day, value: offset, to: gridStart) else { return nil }
            let dayStart = calendar.startOfDay(for: date)
            return MonthCalendarCell(
                date: dayStart,
                isCurrentMonth: calendar.isDate(dayStart, equalTo: monthStart, toGranularity: .month)
            )
        }
    }

    private func monthScheduleContent(eventsByDay: [Date: [AcademicEventWithCourse]]) -> some View {
        let cells = monthGridCells
        let rowCount = max(1, cells.count / 7)
        let weekdays = ScheduleWeekday.allCases
        let gridLineColor = Color(nsColor: .labelColor).opacity(0.07)

        return GeometryReader { geo in
            let headerHeight: CGFloat = 38
            let minRowHeight: CGFloat = 92
            let fittedRowHeight = floor((geo.size.height - headerHeight) / CGFloat(rowCount))
            let rowHeight = max(minRowHeight, fittedRowHeight)
            let needsVerticalScroll = rowHeight * CGFloat(rowCount) + headerHeight > geo.size.height + 1

            VStack(spacing: 0) {
                HStack(spacing: 0) {
                    ForEach(weekdays) { weekday in
                        let isWeekend = weekday == .saturday || weekday == .sunday
                        let title = weekday == .sunday
                            ? store.language.pick("CN", "Sun")
                            : (store.language == .vietnamese
                                ? weekday.localizedTitle(for: .vietnamese)
                                : weekday.shortTitle(for: .english))
                        Text(title)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(isWeekend ? .secondary : .primary)
                            .frame(maxWidth: .infinity, alignment: .center)
                            .frame(height: headerHeight)
                    }
                }
                .overlay(alignment: .bottom) {
                    Rectangle().fill(gridLineColor).frame(height: 0.5)
                }

                Group {
                    if needsVerticalScroll {
                        ScrollView {
                            monthWeeksGrid(cells: cells, rowCount: rowCount, rowHeight: rowHeight, eventsByDay: eventsByDay, gridLineColor: gridLineColor)
                        }
                        .macOSDetailScrollEdgeStyle()
                    } else {
                        monthWeeksGrid(cells: cells, rowCount: rowCount, rowHeight: rowHeight, eventsByDay: eventsByDay, gridLineColor: gridLineColor)
                    }
                }
                .background(Color(nsColor: MacTimelinePalette.background))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
    }

    private func monthWeeksGrid(
        cells: [MonthCalendarCell],
        rowCount: Int,
        rowHeight: CGFloat,
        eventsByDay: [Date: [AcademicEventWithCourse]],
        gridLineColor: Color
    ) -> some View {
        VStack(spacing: 0) {
            ForEach(0..<rowCount, id: \.self) { rowIndex in
                let weekStartIndex = rowIndex * 7
                let weekStartDay = weekStartIndex < cells.count ? cells[weekStartIndex].date : Date()
                let weekSpans = ScheduleTimelineEngine.packAllDaySpans(
                    visibleStartDay: weekStartDay,
                    visibleCount: 7,
                    courseAllDayByOffset: [:],
                    calendarEvents: store.data.calendarEvents,
                    calendar: calendar
                )
                let visibleSpanLanes = min(2, (weekSpans.map(\.lane).max() ?? -1) + 1)
                let spanOverlayHeight = CGFloat(visibleSpanLanes) * 18

                ZStack(alignment: .topLeading) {
                    HStack(spacing: 0) {
                        ForEach(0..<7, id: \.self) { colIndex in
                            let idx = rowIndex * 7 + colIndex
                            if idx < cells.count {
                                monthDayCell(
                                    cell: cells[idx],
                                    events: eventsByDay[cells[idx].date] ?? [],
                                    rowHeight: rowHeight,
                                    topReservedForSpans: spanOverlayHeight,
                                    showRightBorder: colIndex < 6,
                                    showBottomBorder: rowIndex < rowCount - 1,
                                    gridLineColor: gridLineColor
                                )
                            }
                        }
                    }

                    if visibleSpanLanes > 0 {
                        GeometryReader { rowGeo in
                            let colW = rowGeo.size.width / 7.0
                            ForEach(weekSpans.filter { $0.lane < visibleSpanLanes }) { span in
                                if case .calendarEvent(let calEvent) = span.payload {
                                    let tint = Color(hex: calEvent.colorHex)
                                    Button {
                                        allDaySheetTarget = AllDaySheetTarget(
                                            editingEvent: calEvent,
                                            initialStartDate: calEvent.startDate,
                                            initialEndDate: calEvent.endDate
                                        )
                                    } label: {
                                        HStack(spacing: 3) {
                                            if calEvent.isHoliday {
                                                AppSymbolImage("calendar.range")
                                                    .font(.system(size: 8.5, weight: .semibold))
                                                    .foregroundStyle(tint)
                                            }
                                            Text(calEvent.title)
                                                .font(.caption2.weight(.semibold))
                                                .foregroundStyle(.primary)
                                                .lineLimit(1)
                                            Spacer(minLength: 0)
                                        }
                                        .padding(.horizontal, 5)
                                        .frame(width: max(12, CGFloat(span.columnSpan) * colW - 6), height: 16)
                                        .background(tint.opacity(0.20), in: UnevenRoundedRectangle(
                                            topLeadingRadius: span.continuesBefore ? 1 : 4,
                                            bottomLeadingRadius: span.continuesBefore ? 1 : 4,
                                            bottomTrailingRadius: span.continuesAfter ? 1 : 4,
                                            topTrailingRadius: span.continuesAfter ? 1 : 4,
                                            style: .continuous
                                        ))
                                    }
                                    .buttonStyle(.plain)
                                    .offset(
                                        x: CGFloat(span.startOffset) * colW + 3,
                                        y: 26 + CGFloat(span.lane) * 18
                                    )
                                }
                            }
                        }
                    }
                }
                .frame(height: rowHeight)
            }
        }
    }

    private func monthDayCell(
        cell: MonthCalendarCell,
        events: [AcademicEventWithCourse],
        rowHeight: CGFloat,
        topReservedForSpans: CGFloat = 0,
        showRightBorder: Bool,
        showBottomBorder: Bool,
        gridLineColor: Color
    ) -> some View {
        let isToday = calendar.isDateInToday(cell.date)
        let isSelected = calendar.isDate(cell.date, inSameDayAs: selectedMonthDay)
        let dayNumber = calendar.component(.day, from: cell.date)
        let isFirstOfMonth = dayNumber == 1
        let maxEventsCapacity = max(1, Int((rowHeight - 30 - topReservedForSpans) / 21))
        let hasOverflow = events.count > maxEventsCapacity
        let visibleEvents = hasOverflow
            ? Array(events.prefix(max(0, maxEventsCapacity - 1)))
            : Array(events.prefix(maxEventsCapacity))

        return VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 4) {
                Spacer(minLength: 0)
                if isFirstOfMonth && !isToday {
                    Text(monthFirstDayLabel(for: cell.date))
                        .font(.caption.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(cell.isCurrentMonth ? .primary : .tertiary)
                } else {
                    Text("\(dayNumber)")
                        .font(.caption.weight(isToday ? .bold : (isSelected ? .semibold : .medium)))
                        .monospacedDigit()
                        .foregroundStyle(isToday ? Color.white : (cell.isCurrentMonth ? Color.primary : Color.secondary.opacity(0.55)))
                        .frame(minWidth: 20, minHeight: 20)
                        .padding(.horizontal, isToday ? 3 : 0)
                        .background(isToday ? Color.red : Color.clear, in: Circle())
                }
            }
            .padding(.top, 4)
            .padding(.horizontal, 6)

            VStack(alignment: .leading, spacing: 2) {
                if topReservedForSpans > 0 {
                    Color.clear.frame(height: topReservedForSpans)
                }
                ForEach(visibleEvents) { item in
                    monthEventPill(item)
                }

                if hasOverflow {
                    let remaining = Array(events.dropFirst(visibleEvents.count))
                    Menu {
                        ForEach(remaining) { item in
                            Button {
                                editingTarget = item
                            } label: {
                                let prefix = ScheduleTimelineEngine.isAllDayEvent(item.event, calendar: calendar)
                                    ? store.L("Cả ngày", "All-day")
                                    : ScheduleTimelineEngine.formattedClockTime(item.event.startDate, calendar: calendar)
                                Text("\(prefix) - \(item.event.title)")
                            }
                        }
                    } label: {
                        Text(store.language.pick("+\(remaining.count) thêm", "+\(remaining.count) more"))
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 5)
                            .frame(height: 17)
                    }
                    .menuStyle(.borderlessButton)
                }
            }
            .padding(.horizontal, 4)

            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(
            isSelected
                ? Color.accentColor.opacity(0.08)
                : (cell.isCurrentMonth ? Color.clear : Color.primary.opacity(0.02))
        )
        .overlay(alignment: .trailing) {
            if showRightBorder {
                Rectangle().fill(gridLineColor).frame(width: 0.5)
            }
        }
        .overlay(alignment: .bottom) {
            if showBottomBorder {
                Rectangle().fill(gridLineColor).frame(height: 0.5)
            }
        }
        .overlay {
            if isSelected {
                Rectangle()
                    .strokeBorder(Color.accentColor.opacity(0.55), lineWidth: 1)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture(count: 2) {
            selectedMonthDay = cell.date
            onAddEvent(cell.date)
        }
        .onTapGesture {
            selectedMonthDay = cell.date
        }
        .contextMenu {
            Button(store.L("Thêm sự kiện vào ngày này", "Add Event on This Day")) {
                selectedMonthDay = cell.date
                onAddEvent(cell.date)
            }
            .disabled(store.data.totalCourseCount == 0)
        }
    }

    private func monthFirstDayLabel(for date: Date) -> String {
        let month = calendar.component(.month, from: date)
        return store.language.pick("1 thg \(month)", "\(month)/1")
    }

    private func monthEventPill(_ item: AcademicEventWithCourse) -> some View {
        let tint = DashboardUI.color(for: item.event.kind)
        let isAllDay = ScheduleTimelineEngine.isAllDayEvent(item.event, calendar: calendar)
        let isPastDimmed = item.event.effectiveEndDate < Date() && !item.event.needsAttention()
        let timeText = isAllDay ? nil : ScheduleTimelineEngine.formattedClockTime(item.event.startDate, calendar: calendar)

        return Button {
            editingTarget = item
        } label: {
            HStack(spacing: 4) {
                Rectangle()
                    .fill(tint.opacity(isPastDimmed ? 0.68 : 1.0))
                    .frame(width: 3)

                HStack(spacing: 4) {
                    if let timeText {
                        Text(timeText)
                            .font(.caption2)
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                    Text(item.event.title)
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                }
                .opacity(isPastDimmed ? 0.76 : 1.0)
                .padding(.trailing, 4)

                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, minHeight: 19, maxHeight: 19, alignment: .leading)
            .background {
                ZStack {
                    Color(nsColor: MacTimelinePalette.background)
                    tint.opacity(isPastDimmed ? 0.12 : 0.20)
                }
            }
            .clipShape(.rect(cornerRadius: 4))
        }
        .buttonStyle(.plain)
        .help("\(item.displayCourseTag) - \(item.event.title)")
        .contextMenu {
            eventQuickContextMenu(item)
        }
    }

    // MARK: - List View

    @ViewBuilder
    private func listScheduleContent(snapshot: MacScheduleDerivedSnapshot) -> some View {
        if snapshot.groupedDays.isEmpty {
            ContentUnavailableView(
                store.L("Chưa có sự kiện nào", "No Events Yet"),
                systemImage: "calendar.badge.exclamationmark",
                description: Text(store.L(
                    "Thêm sự kiện mới hoặc dùng nút Tự sinh buổi học trong từng môn để tạo lịch cả kỳ.",
                    "Add an event or generate recurring sessions inside any course."
                ))
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
            .padding(DesignTokens.spaceL)
        } else {
            let highlightedDay = listAutoScrollDay(snapshot)
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: DesignTokens.spaceS) {
                        ForEach(snapshot.groupedDays) { section in
                            let isHighlightedDay = highlightedDay == section.day
                            Section {
                                ForEach(section.events) { item in
                                    fullScheduleRow(item)
                                }
                            } header: {
                                Text(section.formattedTitle)
                                    .font(.headline)
                                    .monospacedDigit()
                                    .foregroundStyle(isHighlightedDay ? Color.red : Color.primary)
                                    .padding(.top, DesignTokens.spaceS)
                                    .padding(.bottom, 2)
                                    .id(section.day)
                            }
                        }
                    }
                    .padding(DesignTokens.spaceM)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .macOSDetailScrollEdgeStyle()
                .task(id: ListAutoScrollKey(filter: eventFilter, semesterID: selectedSemesterID, hasDays: !snapshot.groupedDays.isEmpty)) {
                    await Task.yield()
                    guard !Task.isCancelled, let target = listAutoScrollDay(snapshot) else { return }
                    proxy.scrollTo(target, anchor: .top)
                }
                .onChange(of: listScrollToTodayTrigger) { _, _ in
                    guard let target = listAutoScrollDay(snapshot) else { return }
                    withAnimation(.easeOut(duration: 0.22)) {
                        proxy.scrollTo(target, anchor: .top)
                    }
                }
            }
        }
    }

    private func fullScheduleRow(_ item: AcademicEventWithCourse) -> some View {
        let kindColor = DashboardUI.color(for: item.event.kind)
        let statusColor = DashboardUI.statusColor(for: item.event)
        let progress = item.event.checklistProgress

        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: DesignTokens.spaceSM) {
                MacKindIconBadge(kind: item.event.kind)

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(item.displayCourseTag)
                            .font(.caption.bold())
                            .foregroundStyle(kindColor)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(kindColor.opacity(0.12), in: Capsule())

                        Text(item.event.title)
                            .font(.callout.weight(.medium))

                        if progress.total > 0 {
                            Label("\(progress.completed)/\(progress.total)", systemImage: "checklist")
                                .font(.caption)
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                    }

                    HStack(spacing: 10) {
                        Text(DashboardUI.formattedTimeRange(for: item.event, language: store.language))
                            .font(.caption)
                            .monospacedDigit()
                            .foregroundStyle(.secondary)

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
                    }
                }

                Spacer()

                Menu {
                    eventQuickContextMenu(item)
                } label: {
                    Text(item.event.localizedStatusLabel(language: store.language))
                        .font(.caption.weight(.semibold))
                        .lineLimit(1)
                        .foregroundStyle(statusColor)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(statusColor.opacity(0.14), in: Capsule())
                }
                .menuStyle(.borderlessButton)
                .fixedSize()

                Button {
                    editingTarget = item
                } label: {
                    Label(store.L("Sửa sự kiện", "Edit Event"), systemImage: "pencil")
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
    private func eventQuickContextMenu(_ item: AcademicEventWithCourse) -> some View {
        switch item.event.kind {
        case .lecture, .tutorial:
            ForEach(AttendanceStatus.allCases) { status in
                Button(status.localizedTitle(for: store.language)) {
                    store.setAttendanceStatus(courseID: item.courseID, eventID: item.event.id, status: status)
                }
            }
        case .deadline:
            ForEach(SubmissionStatus.allCases) { status in
                Button(status.localizedTitle(for: store.language)) {
                    store.setSubmissionStatus(courseID: item.courseID, eventID: item.event.id, status: status)
                }
            }
        case .exam:
            ForEach(ExamStatus.allCases) { status in
                Button(status.localizedTitle(for: store.language)) {
                    store.setExamStatus(courseID: item.courseID, eventID: item.event.id, status: status)
                }
            }
        }
        Divider()
        Button(store.L("Mở lớp học", "Open Course")) {
            store.selectCourse(id: item.courseID)
        }
        if item.event.kind.isAttendanceTracked {
            Button(store.L("Dời sang tuần sau (+1 tuần)…", "Move to Next Week (+1 Week)…")) {
                shiftWeekTarget = item
            }
        }
        Button(store.L("Chỉnh sửa sự kiện", "Edit Event")) {
            editingTarget = item
        }
        Button(store.L("Xóa sự kiện", "Delete Event"), role: .destructive) {
            store.deleteEvent(courseID: item.courseID, eventID: item.event.id)
        }
    }

    private func makeNativeEventContextMenu(for item: AcademicEventWithCourse) -> NSMenu {
        let menu = NSMenu()
        let courseID = item.courseID
        let eventID = item.event.id
        let language = store.language

        switch item.event.kind {
        case .lecture, .tutorial:
            for status in AttendanceStatus.allCases {
                menu.addItem(MacClosureMenuItem(
                    title: status.localizedTitle(for: language),
                    symbolName: status.sfSymbol,
                    isSelected: item.event.attendanceStatus == status
                ) {
                    store.setAttendanceStatus(courseID: courseID, eventID: eventID, status: status)
                })
            }
        case .deadline:
            for status in SubmissionStatus.allCases {
                menu.addItem(MacClosureMenuItem(
                    title: status.localizedTitle(for: language),
                    symbolName: status.sfSymbol,
                    isSelected: item.event.submissionStatus == status
                ) {
                    store.setSubmissionStatus(courseID: courseID, eventID: eventID, status: status)
                })
            }
        case .exam:
            for status in ExamStatus.allCases {
                menu.addItem(MacClosureMenuItem(
                    title: status.localizedTitle(for: language),
                    symbolName: status.sfSymbol,
                    isSelected: item.event.examStatus == status
                ) {
                    store.setExamStatus(courseID: courseID, eventID: eventID, status: status)
                })
            }
        }

        menu.addItem(.separator())
        menu.addItem(MacClosureMenuItem(
            title: store.L("Mở lớp học", "Open Course"),
            symbolName: "book.closed"
        ) {
            store.selectCourse(id: courseID)
        })
        if item.event.kind.isAttendanceTracked {
            menu.addItem(MacClosureMenuItem(
                title: store.L("Dời sang tuần sau (+1 tuần)…", "Move to Next Week (+1 Week)…"),
                symbolName: "calendar.badge.plus"
            ) {
                shiftWeekTarget = item
            })
        }
        menu.addItem(MacClosureMenuItem(
            title: store.L("Chỉnh sửa sự kiện", "Edit Event"),
            symbolName: "pencil"
        ) {
            editingTarget = item
        })
        menu.addItem(MacClosureMenuItem(
            title: store.L("Xóa sự kiện", "Delete Event"),
            symbolName: "trash"
        ) {
            store.deleteEvent(courseID: courseID, eventID: eventID)
        })
        return menu
    }

    private var shiftReferencePopover: some View {
        VStack(alignment: .leading, spacing: DesignTokens.spaceSM) {
            Text(store.L("Thời Gian Biểu Ca Học HANU", "HANU Shift Timetable"))
                .font(.headline)

            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 6) {
                GridRow {
                    Text(store.L("Ca", "Shift"))
                        .font(.caption.bold())
                        .foregroundStyle(.secondary)
                    ForEach(store.data.shiftSchedules) { track in
                        Text(track.name)
                            .font(.caption.bold())
                            .foregroundStyle(.secondary)
                    }
                }
                Divider()
                ForEach(1...7, id: \.self) { num in
                    GridRow {
                        Text("Ca \(num)")
                            .font(.caption.bold())
                            .monospacedDigit()
                        ForEach(store.data.shiftSchedules) { track in
                            Text(track.slot(for: num)?.formattedRange ?? "–")
                                .font(.caption)
                                .monospacedDigit()
                                .foregroundStyle(track.slot(for: num) == nil ? .tertiary : .primary)
                        }
                    }
                }
            }
        }
        .padding(DesignTokens.spaceM)
        .frame(minWidth: 520)
    }
}

private struct MacScheduleSegmentedControl<Option: Hashable & Identifiable, Content: View>: View {
    let options: [Option]
    @Binding var selection: Option
    var itemHelp: ((Option) -> String)? = nil
    let itemAccessibilityLabel: (Option) -> String
    @ViewBuilder let label: (Option, Bool) -> Content
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        HStack(spacing: 2) {
            ForEach(options) { option in
                segmentButton(for: option)
            }
        }
        .padding(2)
        .background(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(colorScheme == .dark ? Color.white.opacity(0.08) : Color.black.opacity(0.055))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .stroke(Color.primary.opacity(colorScheme == .dark ? 0.11 : 0.08), lineWidth: 0.5)
        )
        .fixedSize()
    }

    @ViewBuilder
    private func segmentButton(for option: Option) -> some View {
        let isSelected = selection == option
        let button = Button {
            withAnimation(.easeOut(duration: 0.14)) {
                selection = option
            }
        } label: {
            label(option, isSelected)
                .foregroundStyle(isSelected ? Color.primary : Color.secondary)
                .background(
                    Group {
                        if isSelected {
                            RoundedRectangle(cornerRadius: 5.5, style: .continuous)
                                .fill(colorScheme == .dark ? Color.white.opacity(0.18) : Color(nsColor: .controlBackgroundColor))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 5.5, style: .continuous)
                                        .stroke(Color.primary.opacity(colorScheme == .dark ? 0.14 : 0.08), lineWidth: 0.5)
                                )
                                .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.25 : 0.08), radius: 1, y: 0.5)
                        } else {
                            Color.clear
                        }
                    }
                )
                .contentShape(RoundedRectangle(cornerRadius: 5.5, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(itemAccessibilityLabel(option))
        .accessibilityAddTraits(isSelected ? .isSelected : [])

        if let helpText = itemHelp?(option) {
            button.help(helpText)
        } else {
            button
        }
    }
}

private struct MacScheduleKeyMonitor: NSViewRepresentable {
    let isEnabled: Bool
    let onToday: () -> Void
    let onStepBackward: () -> Void
    let onStepForward: () -> Void
    let onSelectMode: (ScheduleDisplayMode) -> Void
    let onZoom: (MacTimelineZoomAction) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeNSView(context: Context) -> NSView {
        let view = NSView(frame: .zero)
        context.coordinator.installMonitor(in: view)
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        context.coordinator.parent = self
        context.coordinator.hostView = nsView
    }

    static func dismantleNSView(_ nsView: NSView, coordinator: Coordinator) {
        coordinator.removeMonitor()
    }

    @MainActor
    final class Coordinator {
        var parent: MacScheduleKeyMonitor
        weak var hostView: NSView?
        private var monitor: Any?

        init(_ parent: MacScheduleKeyMonitor) {
            self.parent = parent
        }

        func installMonitor(in view: NSView) {
            hostView = view
            removeMonitor()
            monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                guard let self else { return event }
                return self.handleKeyDown(event)
            }
        }

        func removeMonitor() {
            if let monitor {
                NSEvent.removeMonitor(monitor)
                self.monitor = nil
            }
        }

        private func handleKeyDown(_ event: NSEvent) -> NSEvent? {
            guard parent.isEnabled,
                  let hostWindow = hostView?.window,
                  hostWindow.isKeyWindow,
                  hostWindow.attachedSheet == nil else {
                return event
            }
            if let responder = hostWindow.firstResponder, responder is NSTextView || responder is NSTextField {
                return event
            }

            let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            let chars = event.charactersIgnoringModifiers?.lowercased() ?? ""

            if flags == .command || flags == [.command, .shift] {
                if chars == "=" || chars == "+" {
                    parent.onZoom(.zoomIn)
                    return nil
                } else if chars == "-" {
                    parent.onZoom(.zoomOut)
                    return nil
                } else if chars == "0" && flags == .command {
                    parent.onZoom(.reset)
                    return nil
                }
                return event
            }

            let disallowedModifiers: NSEvent.ModifierFlags = [.command, .option, .control, .shift]
            guard flags.intersection(disallowedModifiers).isEmpty else {
                return event
            }

            switch event.keyCode {
            case 123: // Left arrow
                parent.onStepBackward()
                return nil
            case 124: // Right arrow
                parent.onStepForward()
                return nil
            default:
                break
            }

            switch chars {
            case "t":
                parent.onToday()
                return nil
            case "1":
                parent.onSelectMode(.week)
                return nil
            case "2":
                parent.onSelectMode(.month)
                return nil
            case "3":
                parent.onSelectMode(.list)
                return nil
            default:
                return event
            }
        }
    }
}
