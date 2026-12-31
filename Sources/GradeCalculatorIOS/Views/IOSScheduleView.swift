import SwiftUI
import UIKit
import GradeCalculatorCore
import GradeCalculatorSymbols

private enum IOSScheduleMode: String, CaseIterable, Identifiable {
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

private struct IOSNewEventDraftTarget: Identifiable {
    let id = UUID()
    let initialDate: Date
}

private struct IOSAllDayEventSheetTarget: Identifiable {
    let id = UUID()
    let editingEvent: CalendarAllDayEvent?
    let initialStartDate: Date
    let initialIsHoliday: Bool
}

private struct IOSScheduleEventsKey: Equatable {
    let dataRevision: UInt64
    let semesterID: UUID?
    let filter: ScheduleEventFilter
}

private struct IOSScheduleCacheKey: Equatable {
    let dataRevision: UInt64
    let semesterID: UUID?
    let filter: ScheduleEventFilter
    let language: AppLanguage
    let timeZoneID: String
}

private struct IOSScheduleDaySection: Identifiable {
    var id: Date { day }
    let day: Date
    let formattedTitle: String
    let events: [AcademicEventWithCourse]
}

private struct IOSScheduleDerivedSnapshot {
    let key: IOSScheduleCacheKey
    let events: [AcademicEventWithCourse]
    let eventsByDay: [Date: [AcademicEventWithCourse]]
    let groupedDays: [IOSScheduleDaySection]
}

@MainActor
private final class IOSScheduleEventsCacheBox {
    var key: IOSScheduleEventsKey?
    var events: [AcademicEventWithCourse] = []
}

@MainActor
private final class IOSScheduleSnapshotCacheBox {
    var snapshot: IOSScheduleDerivedSnapshot?
}

struct IOSScheduleView: View {
    @Bindable var store: GradeStore
    var onOpenSettingsTab: () -> Void = {}
    var reselectTrigger: Int = 0
    var newEventTrigger: Int = 0
    var jumpToTodayTrigger: Int = 0

    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @AppStorage("schedule.weekLayoutStyle") private var weekLayoutStyleRaw: String = ScheduleWeekLayoutStyle.timeline.rawValue
    @AppStorage("schedule.iosTimelineSpan") private var iosTimelineSpan: Int = 3
    @AppStorage("schedule.ipadTimelineSpan") private var ipadTimelineSpan: Int = 7
    @State private var containerWidth: CGFloat = 0

    @State private var navigationPath: [IOSRoute] = []
    @State private var mode: IOSScheduleMode = .week
    @State private var eventFilter: ScheduleEventFilter = .all
    @State private var selectedSemesterID: UUID? = nil
    @State private var anchorDate = Date()
    @State private var selectedDay = StudentDashboardEngine.hanuCalendar.startOfDay(for: Date())
    @State private var regularWeekStart = StudentDashboardEngine.hanuCalendar.dateInterval(of: .weekOfYear, for: Date())?.start
        ?? StudentDashboardEngine.hanuCalendar.startOfDay(for: Date())
    @State private var newEventDraft: IOSNewEventDraftTarget?
    @State private var editingTarget: AcademicEventWithCourse?
    @State private var allDaySheetTarget: IOSAllDayEventSheetTarget?
    @State private var shiftTarget: AcademicEventWithCourse?
    @State private var pendingShiftFollowingCount = 0
    @State private var showShiftScopeDialog = false
    @State private var holidayConflictTarget: CalendarAllDayEvent?
    @State private var holidayConflictSummary: HolidayConflictSummary?
    @State private var showHolidayConflictAlert = false
    @State private var scheduleFeedbackMessage: String?
    @State private var showShiftSheet = false
    @State private var hapticCount = 0
    @State private var scrollToNowTrigger = 0
    @State private var listScrollToTodayTrigger = 0
    @State private var eventsCacheBox = IOSScheduleEventsCacheBox()
    @State private var snapshotCacheBox = IOSScheduleSnapshotCacheBox()

    private var weekLayoutStyle: ScheduleWeekLayoutStyle {
        get { ScheduleWeekLayoutStyle(rawValue: weekLayoutStyleRaw) ?? .timeline }
        nonmutating set { weekLayoutStyleRaw = newValue.rawValue }
    }

    private var calendar: Calendar { StudentDashboardEngine.hanuCalendar }
    private var effectiveTimelineSpan: Int {
        guard horizontalSizeClass == .regular else { return iosTimelineSpan <= 1 ? 1 : 3 }
        return containerWidth < 680 ? 3 : ([3, 5, 7].contains(ipadTimelineSpan) ? ipadTimelineSpan : 7)
    }

    private func jumpToToday() {
        if mode == .list {
            listScrollToTodayTrigger += 1
        } else {
            let today = Date()
            anchorDate = today
            selectedDay = calendar.startOfDay(for: today)
            regularWeekStart = calendar.dateInterval(of: .weekOfYear, for: today)?.start ?? selectedDay
            scrollToNowTrigger += 1
        }
    }

    private struct ListAutoScrollKey: Equatable {
        let filter: ScheduleEventFilter
        let semesterID: UUID?
        let hasDays: Bool
    }

    private func listAutoScrollDay(_ snapshot: IOSScheduleDerivedSnapshot) -> Date? {
        ScheduleTimelineEngine.listAutoScrollDay(
            sections: snapshot.groupedDays.map { (day: $0.day, events: $0.events) },
            now: Date(), calendar: calendar
        )
    }

    private var currentEventsKey: IOSScheduleEventsKey {
        IOSScheduleEventsKey(
            dataRevision: store.mutationGeneration,
            semesterID: selectedSemesterID,
            filter: eventFilter
        )
    }

    private var currentCacheKey: IOSScheduleCacheKey {
        IOSScheduleCacheKey(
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

    private var snapshot: IOSScheduleDerivedSnapshot {
        let key = currentCacheKey
        if let cached = snapshotCacheBox.snapshot, cached.key == key {
            return cached
        }
        let built = buildSnapshot(for: key, events: filteredEvents)
        snapshotCacheBox.snapshot = built
        return built
    }

    private func buildSnapshot(for key: IOSScheduleCacheKey, events: [AcademicEventWithCourse]) -> IOSScheduleDerivedSnapshot {
        var byDay: [Date: [AcademicEventWithCourse]] = [:]
        byDay.reserveCapacity(max(16, events.count / 2))
        for item in events {
            let day = calendar.startOfDay(for: item.event.startDate)
            byDay[day, default: []].append(item)
        }
        let sortedDays = byDay.keys.sorted()
        let sections: [IOSScheduleDaySection] = sortedDays.map { day in
            let dayEvents = (byDay[day] ?? []).sorted { lhs, rhs in
                if lhs.event.startDate != rhs.event.startDate {
                    return lhs.event.startDate < rhs.event.startDate
                }
                return lhs.event.title.localizedCaseInsensitiveCompare(rhs.event.title) == .orderedAscending
            }
            byDay[day] = dayEvents
            return IOSScheduleDaySection(
                day: day,
                formattedTitle: DashboardUI.formattedShortDate(day, language: key.language),
                events: dayEvents
            )
        }
        return IOSScheduleDerivedSnapshot(
            key: key,
            events: events,
            eventsByDay: byDay,
            groupedDays: sections
        )
    }

    var body: some View {
        let events = filteredEvents
        let isTimelineMode = mode == .week && weekLayoutStyle == .timeline
        let activeSnapshot: IOSScheduleDerivedSnapshot? = isTimelineMode ? nil : snapshot
        NavigationStack(path: $navigationPath) {
            VStack(alignment: .leading, spacing: 0) {
                if horizontalSizeClass == .regular && containerWidth >= 700 {
                    ipadControlsHeader(eventCount: events.count, snapshot: activeSnapshot)
                        .padding(.horizontal, DesignTokens.spaceM)
                        .padding(.bottom, DesignTokens.spaceS)
                } else {
                VStack(alignment: .leading, spacing: DesignTokens.spaceS) {
                    scheduleControlsHeader
                        .padding(.horizontal, DesignTokens.spaceM)
                        .padding(.top, DesignTokens.spaceXS)

                    unifiedModeNavigationBar(eventCount: events.count, snapshot: activeSnapshot)
                        .padding(.horizontal, DesignTokens.spaceM)
                }
                .padding(.bottom, DesignTokens.spaceS)
                }

                if mode != .week || isTimelineMode {
                    Divider()
                }

                if isTimelineMode {
                    IOSWeekTimelineView(
                        store: store,
                        selectedDay: selectedDay,
                        regularWeekStart: regularWeekStart,
                        spanDays: iosTimelineSpan,
                        ipadSpanDays: ipadTimelineSpan,
                        events: events,
                        calendarEvents: store.data.calendarEvents,
                        dataRevision: store.mutationGeneration,
                        filterKey: eventFilter,
                        semesterKey: selectedSemesterID,
                        calendar: calendar,
                        scrollToNowTrigger: scrollToNowTrigger,
                        onSelectDay: { day in
                            let normalized = calendar.startOfDay(for: day)
                            selectedDay = normalized
                            anchorDate = normalized
                        },
                        onSelectEvent: { editingTarget = $0 },
                        onTapEmptySlot: { tappedDate in
                            newEventDraft = IOSNewEventDraftTarget(initialDate: tappedDate)
                        },
                        onTapAllDaySlot: { tappedDay in
                            allDaySheetTarget = IOSAllDayEventSheetTarget(
                                editingEvent: nil,
                                initialStartDate: tappedDay,
                                initialIsHoliday: false
                            )
                        },
                        onSelectCalendarAllDayEvent: { calEvent in
                            allDaySheetTarget = IOSAllDayEventSheetTarget(
                                editingEvent: calEvent,
                                initialStartDate: calEvent.startDate,
                                initialIsHoliday: calEvent.isHoliday
                            )
                        },
                        onVisibleStartDayChanged: { newStart in
                            applyVisibleStartDay(newStart)
                        },
                        nativeContextMenuProvider: { makeNativeEventContextMenu(for: $0) },
                        contextMenuBuilder: { eventContextMenu($0) }
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if mode == .list, let activeSnapshot {
                    listContent(snapshot: activeSnapshot)
                } else if let activeSnapshot {
                    ScrollView {
                        VStack(alignment: .leading, spacing: DesignTokens.spaceM) {
                            switch mode {
                            case .week:
                                weekContent(eventsByDay: activeSnapshot.eventsByDay)
                            case .month:
                                monthContent(eventsByDay: activeSnapshot.eventsByDay)
                            case .list:
                                EmptyView()
                            }
                        }
                        .padding(DesignTokens.spaceM)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .background(Color(uiColor: .systemGroupedBackground))
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { containerWidth = $0 }
            .onChange(of: newEventTrigger) { _, _ in
                if store.data.totalCourseCount > 0 { newEventDraft = IOSNewEventDraftTarget(initialDate: selectedDay) }
            }
            .onChange(of: jumpToTodayTrigger) { _, _ in jumpToToday() }
            .onChange(of: reselectTrigger) { _, _ in
                if !navigationPath.isEmpty {
                    navigationPath.removeAll()
                } else {
                    jumpToToday()
                }
            }
            .navigationTitle(store.L("Lịch biểu", "Schedule"))
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(for: IOSRoute.self) { route in
                switch route {
                case .courseDetail(let id):
                    IOSCourseDetailView(store: store, courseID: id)
                case .semesterOverview(let id):
                    IOSSemesterOverviewView(
                        store: store,
                        semesterID: id,
                        onOpenCourse: { navigationPath.append(.courseDetail($0)) },
                        onEditSemester: nil,
                        onAddCourse: nil
                    )
                }
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Menu {
                        Button(store.L("Tất cả học kỳ", "All Semesters")) {
                            selectedSemesterID = nil
                        }
                        ForEach(store.data.semesters) { sem in
                            Button(sem.name) {
                                selectedSemesterID = sem.id
                            }
                        }
                    } label: {
                        Label(store.L("Học kỳ", "Semester"), systemImage: "line.3.horizontal.decrease.circle")
                    }
                }

                ToolbarItemGroup(placement: .topBarTrailing) {
                    IOSCloudSyncStatusButton(store: store, onOpenSettingsTab: onOpenSettingsTab)
                    Button {
                        showShiftSheet = true
                    } label: {
                        Label(store.L("Bảng Ca học", "Shift Table"), systemImage: "clock")
                            .labelStyle(.iconOnly)
                    }
                    .popover(isPresented: Binding(get: { horizontalSizeClass == .regular && showShiftSheet }, set: { showShiftSheet = $0 })) {
                        NavigationStack {
                            IOSShiftReferenceSheet(tracks: store.data.shiftSchedules, language: store.language)
                        }
                        .frame(width: 420, height: 520)
                    }

                    Menu {
                        Button {
                            newEventDraft = IOSNewEventDraftTarget(initialDate: selectedDay)
                        } label: {
                            Label(store.L("Sự kiện theo môn", "Course Event"), systemImage: "graduationcap")
                        }
                        .disabled(store.data.totalCourseCount == 0)

                        Button {
                            allDaySheetTarget = IOSAllDayEventSheetTarget(
                                editingEvent: nil,
                                initialStartDate: selectedDay,
                                initialIsHoliday: false
                            )
                        } label: {
                            AppSymbolLabel(store.L("Sự kiện cả ngày / Nghỉ lễ", "All-day Event / Holiday"), symbol: "calendar.range")
                        }
                    } label: {
                        Label(store.L("Thêm sự kiện", "Add Event"), systemImage: "plus")
                            .labelStyle(.iconOnly)
                    }
                }
            }
            .sheet(item: $newEventDraft) { draft in
                IOSEventFormSheet(store: store, initialDate: draft.initialDate)
            }
            .sheet(item: $editingTarget) { item in
                IOSEventFormSheet(store: store, fixedCourseID: item.courseID, editingEvent: item.event)
            }
            .sheet(item: $allDaySheetTarget) { target in
                IOSCalendarAllDayEventSheet(
                    store: store,
                    editingEvent: target.editingEvent,
                    initialStartDate: target.initialStartDate,
                    initialIsHoliday: target.initialIsHoliday,
                    onSavedHoliday: { saved in
                        let summary = store.holidayConflicts(for: saved, calendar: calendar)
                        if !summary.isEmpty {
                            holidayConflictTarget = saved
                            holidayConflictSummary = summary
                            showHolidayConflictAlert = true
                        }
                    }
                )
            }
            .sheet(isPresented: Binding(get: { horizontalSizeClass != .regular && showShiftSheet }, set: { showShiftSheet = $0 })) {
                NavigationStack {
                    IOSShiftReferenceSheet(tracks: store.data.shiftSchedules, language: store.language)
                }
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
                    shiftTarget = nil
                }
            } message: {
                Text(store.L(
                    "Nếu gặp Ngày nghỉ lễ / Tết, lịch sẽ tự động nhảy thêm 1 tuần nữa.",
                    "If a session hits a holiday or break, it will skip an extra week automatically."
                ))
            }
            .alert(
                store.L("Phát hiện buổi học trùng ngày nghỉ", "Classes Overlap Holiday"),
                isPresented: $showHolidayConflictAlert
            ) {
                Button(store.L("Dời các buổi trùng sang tuần sau", "Shift Overlapping Classes")) {
                    if let holiday = holidayConflictTarget {
                        let result = store.shiftSessionsConflictingWithHoliday(holiday, calendar: calendar)
                        hapticCount += 1
                        scheduleFeedbackMessage = shiftFeedbackText(for: result)
                    }
                    holidayConflictTarget = nil
                    holidayConflictSummary = nil
                }
                Button(store.L("Giữ nguyên", "Keep As Is"), role: .cancel) {
                    holidayConflictTarget = nil
                    holidayConflictSummary = nil
                }
            } message: {
                if let summary = holidayConflictSummary, let holiday = holidayConflictTarget {
                    Text(store.L(
                        "Kỳ nghỉ \"\(holiday.title)\" trùng với \(summary.items.count) buổi học. Bạn có muốn đẩy các chuỗi buổi bị trùng sang tuần sau không?",
                        "\"\(holiday.title)\" overlaps \(summary.items.count) class session(s). Shift the affected session series past the break?"
                    ))
                }
            }
            .alert(
                store.L("Đã cập nhật lịch học", "Schedule Updated"),
                isPresented: Binding(
                    get: { scheduleFeedbackMessage != nil },
                    set: { if !$0 { scheduleFeedbackMessage = nil } }
                )
            ) {
                Button(store.L("Đóng", "OK"), role: .cancel) {
                    scheduleFeedbackMessage = nil
                }
            } message: {
                Text(scheduleFeedbackMessage ?? "")
            }
            .sensoryFeedback(.impact(weight: .light), trigger: hapticCount)
        }
    }

    private var filterChipsRow: some View {
        ScrollView(.horizontal) {
            HStack(spacing: DesignTokens.spaceS) {
                ForEach(ScheduleEventFilter.allCases) { item in
                    let isSelected = eventFilter == item
                    Button {
                        eventFilter = item
                    } label: {
                        Text(item.localizedTitle(for: store.language))
                            .font(.subheadline.weight(isSelected ? .semibold : .regular))
                            .foregroundStyle(isSelected ? Color.white : Color.primary)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(
                                isSelected
                                    ? Color.accentColor
                                    : Color(uiColor: .secondarySystemGroupedBackground),
                                in: Capsule()
                            )
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .iosHoverHighlight(cornerRadius: 18)
                    .frame(minHeight: 36)
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }
        }
        .scrollIndicators(.hidden)
        .padding(.horizontal, -DesignTokens.spaceM)
        .contentMargins(.horizontal, DesignTokens.spaceM, for: .scrollContent)
    }

    private var scheduleControlsHeader: some View {
        VStack(alignment: .leading, spacing: 6) {
            Picker(store.L("Chế độ xem", "View Mode"), selection: $mode) {
                ForEach(IOSScheduleMode.allCases) { item in
                    Text(item.localizedTitle(for: store.language)).tag(item)
                }
            }
            .pickerStyle(.segmented)

            filterChipsRow
        }
    }

    private func ipadControlsHeader(eventCount: Int, snapshot: IOSScheduleDerivedSnapshot?) -> some View {
        VStack(alignment: .leading, spacing: DesignTokens.spaceXS) {
            if containerWidth >= 920 {
                HStack(spacing: DesignTokens.spaceS) {
                    Picker(store.L("Chế độ xem", "View Mode"), selection: $mode) {
                        ForEach(IOSScheduleMode.allCases) { item in
                            Text(item.localizedTitle(for: store.language)).tag(item)
                        }
                    }
                    .pickerStyle(.segmented)
                    .fixedSize()

                    unifiedModeNavigationBar(eventCount: eventCount, snapshot: snapshot)

                    if containerWidth >= 1180 {
                        filterChipsRow
                    }
                }
                if containerWidth < 1180 {
                    filterChipsRow
                }
            } else {
                HStack(spacing: DesignTokens.spaceS) {
                    Picker(store.L("Chế độ xem", "View Mode"), selection: $mode) {
                        ForEach(IOSScheduleMode.allCases) { item in
                            Text(item.localizedTitle(for: store.language)).tag(item)
                        }
                    }
                    .pickerStyle(.segmented)
                    .fixedSize()

                    Spacer(minLength: 4)

                    unifiedModeNavigationBar(eventCount: eventCount, snapshot: snapshot)
                }
                filterChipsRow
            }
        }
    }

    private var weekDays: [Date] {
        guard let interval = calendar.dateInterval(of: .weekOfYear, for: anchorDate) else { return [] }
        return (0..<7).compactMap { calendar.date(byAdding: .day, value: $0, to: interval.start) }
    }

    private var monthYearBarTitle: String {
        let reference: Date
        switch mode {
        case .week:
            reference = weekLayoutStyle == .timeline ? selectedDay : anchorDate
        case .month:
            reference = anchorDate
        case .list:
            reference = Date()
        }
        let raw = reference.formatted(
            Date.FormatStyle().month(.abbreviated).year().locale(store.language.locale)
        )
        return raw.prefix(1).uppercased() + raw.dropFirst()
    }

    private func unifiedModeNavigationBar(eventCount: Int, snapshot: IOSScheduleDerivedSnapshot?) -> some View {
        let styleBinding = Binding<ScheduleWeekLayoutStyle>(
            get: { weekLayoutStyle },
            set: { weekLayoutStyle = $0 }
        )

        return HStack(spacing: DesignTokens.spaceS) {
            if mode == .list {
                Text(store.L("\(eventCount) sự kiện", "\(eventCount) events"))
                    .font(.subheadline.weight(.semibold))
                    .monospacedDigit()
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
            } else {
                Text(monthYearBarTitle)
                    .font(.subheadline.weight(.semibold))
                    .monospacedDigit()
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
            }

            Spacer(minLength: 4)

            if (mode == .week && (weekLayoutStyle != .timeline || (horizontalSizeClass == .regular && containerWidth >= 700))) || mode == .month {
                HStack(spacing: 2) {
                    Button {
                        if mode == .week {
                            if weekLayoutStyle == .timeline {
                                if let prev = calendar.date(byAdding: .day, value: -effectiveTimelineSpan, to: effectiveTimelineSpan == 7 ? regularWeekStart : selectedDay) {
                                    applyVisibleStartDay(prev)
                                }
                            } else if let prev = calendar.date(byAdding: .weekOfYear, value: -1, to: anchorDate) {
                                anchorDate = prev
                                selectedDay = selectedDate(in: prev, component: .weekOfYear)
                            }
                        } else if let prev = calendar.date(byAdding: .month, value: -1, to: anchorDate) {
                            anchorDate = prev
                            selectedDay = selectedDate(in: prev, component: .month)
                        }
                    } label: {
                        Label(
                            mode == .week ? store.L("Tuần trước", "Previous") : store.L("Tháng trước", "Previous Month"),
                            systemImage: "chevron.left"
                        )
                        .labelStyle(.iconOnly)
                        .frame(minWidth: 32, minHeight: 32)
                    }

                    Button {
                        if mode == .week {
                            if weekLayoutStyle == .timeline {
                                if let next = calendar.date(byAdding: .day, value: effectiveTimelineSpan, to: effectiveTimelineSpan == 7 ? regularWeekStart : selectedDay) {
                                    applyVisibleStartDay(next)
                                }
                            } else if let next = calendar.date(byAdding: .weekOfYear, value: 1, to: anchorDate) {
                                anchorDate = next
                                selectedDay = selectedDate(in: next, component: .weekOfYear)
                            }
                        } else if let next = calendar.date(byAdding: .month, value: 1, to: anchorDate) {
                            anchorDate = next
                            selectedDay = selectedDate(in: next, component: .month)
                        }
                    } label: {
                        Label(
                            mode == .week ? store.L("Tuần sau", "Next") : store.L("Tháng sau", "Next Month"),
                            systemImage: "chevron.right"
                        )
                        .labelStyle(.iconOnly)
                        .frame(minWidth: 32, minHeight: 32)
                    }
                }
            }

            Button {
                jumpToToday()
            } label: {
                Text(store.L("Hôm nay", "Today"))
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(
                        (mode == .list && (snapshot.map { listAutoScrollDay($0) } ?? nil) == nil)
                            ? Color.secondary
                            : Color.accentColor
                    )
                    .padding(.horizontal, 8)
                    .frame(minHeight: 30)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .lineLimit(1)
            .fixedSize()
            .disabled(mode == .list && (snapshot.map { listAutoScrollDay($0) } ?? nil) == nil)

            if mode == .week && weekLayoutStyle == .timeline && horizontalSizeClass != .regular {
                Button {
                    iosTimelineSpan = iosTimelineSpan <= 1 ? 3 : 1
                } label: {
                    Text(iosTimelineSpan <= 1 ? store.L("1N", "1D") : store.L("3N", "3D"))
                        .font(.caption.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(Color.primary)
                        .padding(.horizontal, 9)
                        .frame(minHeight: 28)
                        .background(Color(uiColor: .tertiarySystemFill), in: Capsule())
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .lineLimit(1)
                .fixedSize()
                .accessibilityLabel(store.L("Đổi số ngày hiển thị", "Toggle day span"))
            }
            if mode == .week && weekLayoutStyle == .timeline && horizontalSizeClass == .regular && containerWidth >= 680 {
                Menu {
                    ForEach([3, 5, 7], id: \.self) { count in
                        Button {
                            ipadTimelineSpan = count
                        } label: {
                            if ipadTimelineSpan == count {
                                Label("\(count) " + store.L("ngày", "days"), systemImage: "checkmark")
                            } else {
                                Text("\(count) " + store.L("ngày", "days"))
                            }
                        }
                    }
                } label: {
                    Text("\(effectiveTimelineSpan)" + store.L("N", "D"))
                        .font(.caption.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(Color.primary)
                        .padding(.horizontal, 10)
                        .frame(minHeight: 28)
                        .background(Color(uiColor: .tertiarySystemFill), in: Capsule())
                        .contentShape(Capsule())
                }
                .accessibilityLabel(store.L("Đổi số ngày hiển thị", "Toggle day span"))
            }

            if mode == .week {
                Picker(store.L("Kiểu xem tuần", "Week Layout"), selection: styleBinding) {
                    ForEach(ScheduleWeekLayoutStyle.allCases) { style in
                        AppSymbols.inlineImage(named: style == .timeline ? "calendar.weekly" : style.sfSymbol)
                            .accessibilityLabel(style.localizedTitle(for: store.language))
                            .tag(style)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
            }
        }
        .frame(minHeight: 32)
    }

    private func allDayEvents(on day: Date) -> [CalendarAllDayEvent] {
        store.data.calendarEvents.filter { $0.contains(day: day, calendar: calendar) }
    }

    private func weekDayStrip(days: [Date], eventsByDay: [Date: [AcademicEventWithCourse]]) -> some View {
        HStack(spacing: 4) {
            ForEach(days, id: \.self) { day in
                let dayCount = eventsByDay[calendar.startOfDay(for: day)]?.count ?? 0
                let calItems = allDayEvents(on: day)
                let holidayItem = calItems.first(where: \.isHoliday)
                let hasEvents = dayCount > 0 || !calItems.isEmpty
                let isSelected = calendar.isDate(day, inSameDayAs: selectedDay)
                let isToday = calendar.isDateInToday(day)
                let weekday = ScheduleWeekday(rawValue: calendar.component(.weekday, from: day))

                Button {
                    selectedDay = day
                } label: {
                    VStack(spacing: 3) {
                        Text(weekday?.shortTitle(for: store.language) ?? "")
                            .font(.caption2)
                            .foregroundStyle(isSelected ? .white.opacity(0.9) : .secondary)
                        Text("\(calendar.component(.day, from: day))")
                            .font(.subheadline.bold())
                            .monospacedDigit()
                            .foregroundStyle(isSelected ? .white : (isToday ? Color.accentColor : .primary))
                        Circle()
                            .fill(
                                hasEvents
                                    ? (isSelected ? Color.white : (holidayItem.map { Color(hex: $0.colorHex) } ?? Color.accentColor))
                                    : Color.clear
                            )
                            .frame(width: 4, height: 4)
                    }
                    .padding(.vertical, 6)
                    .frame(maxWidth: .infinity, minHeight: 54)
                    .background(
                        isSelected
                            ? Color.accentColor
                            : (holidayItem.map { Color(hex: $0.colorHex).opacity(0.10) } ?? Color(uiColor: .secondarySystemGroupedBackground)),
                        in: .rect(cornerRadius: DesignTokens.radiusM)
                    )
                }
                .buttonStyle(.plain)
                .accessibilityLabel(day.formatted(Date.FormatStyle(date: .complete, time: .omitted).locale(store.language.locale)))
                .accessibilityValue(store.L("\(dayCount) sự kiện", "\(dayCount) events"))
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
    }

    private func applyVisibleStartDay(_ newStart: Date) {
        let normalized = calendar.startOfDay(for: newStart)
        let currentStart = effectiveTimelineSpan == 7
            ? calendar.startOfDay(for: regularWeekStart)
            : calendar.startOfDay(for: selectedDay)
        let delta = calendar.dateComponents([.day], from: currentStart, to: normalized).day ?? 0
        guard delta != 0 else { return }
        if effectiveTimelineSpan == 7 {
            regularWeekStart = normalized
            anchorDate = normalized
            if let nextSelected = calendar.date(byAdding: .day, value: delta, to: selectedDay) {
                selectedDay = calendar.startOfDay(for: nextSelected)
            } else {
                selectedDay = normalized
            }
        } else {
            selectedDay = normalized
            anchorDate = normalized
            if let nextWeekStart = calendar.date(byAdding: .day, value: delta, to: regularWeekStart) {
                regularWeekStart = calendar.startOfDay(for: nextWeekStart)
            }
        }
        hapticCount += 1
    }

    private func weekContent(eventsByDay: [Date: [AcademicEventWithCourse]]) -> some View {
        let days = weekDays
        let dayEvents = eventsByDay[calendar.startOfDay(for: selectedDay)] ?? []
        return Group {
        if horizontalSizeClass == .regular && containerWidth >= 760 {
            let count = containerWidth < 1060 ? 2 : (containerWidth < 1280 ? 3 : 4)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: count), alignment: .leading, spacing: DesignTokens.spaceM) {
                ForEach(days, id: \.self) { day in
                    VStack(alignment: .leading, spacing: DesignTokens.spaceS) {
                        HStack {
                            Text(day.formatted(Date.FormatStyle().weekday(.abbreviated).day().month().locale(store.language.locale)))
                                .font(.headline).monospacedDigit()
                                .foregroundStyle(calendar.isDateInToday(day) ? Color.accentColor : Color.primary)
                            Spacer()
                            Button { newEventDraft = IOSNewEventDraftTarget(initialDate: day) } label: {
                                Label(store.L("Thêm sự kiện", "Add Event"), systemImage: "plus").labelStyle(.iconOnly)
                            }
                            .disabled(store.data.totalCourseCount == 0)
                        }
                        let dayAllDay = allDayEvents(on: day)
                        let dayEvents = eventsByDay[calendar.startOfDay(for: day)] ?? []
                        ForEach(dayAllDay) { event in
                            Text(event.title).font(.caption).lineLimit(1)
                                .foregroundStyle(Color(hex: event.colorHex))
                        }
                        if dayAllDay.isEmpty && dayEvents.isEmpty {
                            Text(store.L("Không có sự kiện", "No events"))
                                .font(.caption)
                                .foregroundStyle(.tertiary)
                                .padding(.vertical, 2)
                        } else {
                            ForEach(dayEvents) { item in scheduleCardRow(item) }
                        }
                    }
                    .padding(DesignTokens.spaceSM)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .background(Color(uiColor: .secondarySystemGroupedBackground), in: .rect(cornerRadius: DesignTokens.radiusL))
                }
            }
        } else {
        VStack(alignment: .leading, spacing: DesignTokens.spaceM) {
            weekDayStrip(days: days, eventsByDay: eventsByDay)
            dayEventsSection(day: selectedDay, events: dayEvents)
        }
        }
        }
    }

    private var monthGridDays: [Date?] {
        guard let monthInterval = calendar.dateInterval(of: .month, for: anchorDate),
              let dayRange = calendar.range(of: .day, in: .month, for: anchorDate) else { return [] }
        let firstWeekday = calendar.component(.weekday, from: monthInterval.start)
        let leadingBlanks = (firstWeekday - calendar.firstWeekday + 7) % 7
        var cells: [Date?] = Array(repeating: nil, count: leadingBlanks)
        for day in dayRange {
            if let date = calendar.date(byAdding: .day, value: day - 1, to: monthInterval.start) {
                cells.append(date)
            }
        }
        while cells.count % 7 != 0 { cells.append(nil) }
        return cells
    }

    private func monthContent(eventsByDay: [Date: [AcademicEventWithCourse]]) -> some View {
        let dayEvents = eventsByDay[calendar.startOfDay(for: selectedDay)] ?? []
        return Group {
            if horizontalSizeClass == .regular && containerWidth >= 760 {
                HStack(alignment: .top, spacing: DesignTokens.spaceM) {
                    monthGrid(eventsByDay: eventsByDay)
                        .frame(maxWidth: .infinity)
                    dayEventsSection(day: selectedDay, events: dayEvents, showAddButton: true)
                        .frame(width: 340)
                }
            } else {
                VStack(alignment: .leading, spacing: DesignTokens.spaceM) {
                    monthGrid(eventsByDay: eventsByDay)
                    dayEventsSection(day: selectedDay, events: dayEvents)
                }
            }
        }
    }

    private func monthGrid(eventsByDay: [Date: [AcademicEventWithCourse]]) -> some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: 4), count: 7)

        return Group {
            LazyVGrid(columns: columns, spacing: 6) {
                ForEach(ScheduleWeekday.allCases) { day in
                    Text(day.shortTitle(for: store.language))
                        .font(.caption.bold())
                        .foregroundStyle(.secondary)
                }
                ForEach(Array(monthGridDays.enumerated()), id: \.offset) { _, maybeDay in
                    if let day = maybeDay {
                        let items = eventsByDay[calendar.startOfDay(for: day)] ?? []
                        let calItems = allDayEvents(on: day)
                        let holidayItem = calItems.first(where: \.isHoliday)
                        let isSelected = calendar.isDate(day, inSameDayAs: selectedDay)
                        let isToday = calendar.isDateInToday(day)
                        let isWideMonth = horizontalSizeClass == .regular && containerWidth >= 760
                        Button {
                            selectedDay = day
                        } label: {
                            VStack(alignment: isWideMonth ? .leading : .center, spacing: 3) {
                                Text("\(calendar.component(.day, from: day))")
                                    .font(.callout.weight(isSelected || isToday ? .bold : .regular))
                                    .monospacedDigit()
                                    .foregroundStyle(isSelected ? .white : (isToday ? Color.accentColor : .primary))
                                if isWideMonth {
                                    if let firstCal = calItems.first {
                                        Text(firstCal.title)
                                            .font(.caption2.weight(.semibold))
                                            .lineLimit(1)
                                            .padding(.horizontal, 4)
                                            .padding(.vertical, 1)
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                            .background(
                                                isSelected ? Color.white.opacity(0.22) : Color(hex: firstCal.colorHex).opacity(0.18),
                                                in: RoundedRectangle(cornerRadius: 4, style: .continuous)
                                            )
                                            .foregroundStyle(isSelected ? Color.white : Color(hex: firstCal.colorHex))
                                    }
                                    let visibleEventLimit = calItems.isEmpty ? 2 : 1
                                    ForEach(items.prefix(visibleEventLimit)) { item in
                                        HStack(spacing: 3) {
                                            RoundedRectangle(cornerRadius: 1)
                                                .fill(isSelected ? Color.white : DashboardUI.color(for: item.event.kind))
                                                .frame(width: 3, height: 10)
                                            Text(item.displayCourseTag + " " + item.displayCompactTitle)
                                                .lineLimit(1)
                                        }
                                        .font(.caption2)
                                        .foregroundStyle(isSelected ? Color.white : Color.primary)
                                    }
                                    let overflow = max(0, calItems.count - 1) + max(0, items.count - visibleEventLimit)
                                    if overflow > 0 {
                                        Text("+\(overflow)")
                                            .font(.caption2.weight(.medium))
                                            .monospacedDigit()
                                            .foregroundStyle(isSelected ? Color.white.opacity(0.9) : Color.secondary)
                                    }
                                } else {
                                if let firstCal = calItems.first {
                                    Capsule()
                                        .fill(isSelected ? Color.white.opacity(0.9) : Color(hex: firstCal.colorHex))
                                        .frame(height: 3)
                                        .padding(.horizontal, 6)
                                }
                                HStack(spacing: 2) {
                                    ForEach(items.prefix(3)) { item in
                                        Circle()
                                            .fill(isSelected ? Color.white : DashboardUI.color(for: item.event.kind))
                                            .frame(width: 5, height: 5)
                                    }
                                }
                                }
                            }
                            .padding(isWideMonth ? 6 : 0)
                            .frame(maxWidth: .infinity, minHeight: isWideMonth ? 82 : 44, alignment: isWideMonth ? .topLeading : .center)
                            .background(
                                isSelected
                                    ? Color.accentColor
                                    : (holidayItem.map { Color(hex: $0.colorHex).opacity(0.10) } ?? Color(uiColor: .secondarySystemGroupedBackground)),
                                in: .rect(cornerRadius: DesignTokens.radiusS)
                            )
                        }
                        .buttonStyle(.plain)
                        .iosHoverHighlight(cornerRadius: DesignTokens.radiusS)
                        .accessibilityLabel(day.formatted(Date.FormatStyle(date: .complete, time: .omitted).locale(store.language.locale)))
                        .accessibilityValue(store.L("\(items.count + calItems.count) sự kiện", "\(items.count + calItems.count) events"))
                        .accessibilityAddTraits(isSelected ? .isSelected : [])
                    } else {
                        Color.clear.frame(minHeight: 44)
                    }
                }
            }
        }
    }

    private func selectedDate(in date: Date, component: Calendar.Component) -> Date {
        guard let interval = calendar.dateInterval(of: component, for: date) else { return calendar.startOfDay(for: date) }
        let today = Date()
        return calendar.startOfDay(for: interval.contains(today) ? today : interval.start)
    }

    @ViewBuilder
    private func listContent(snapshot: IOSScheduleDerivedSnapshot) -> some View {
        if snapshot.groupedDays.isEmpty {
            ContentUnavailableView(
                store.L("Chưa có sự kiện nào", "No Events Yet"),
                systemImage: "calendar.badge.exclamationmark",
                description: Text(store.L("Thêm sự kiện hoặc sinh buổi học định kỳ trong từng lớp.", "Add an event or generate sessions inside a course."))
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(DesignTokens.spaceM)
        } else {
            let highlightedDay = listAutoScrollDay(snapshot)
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: DesignTokens.spaceS) {
                        ForEach(snapshot.groupedDays) { section in
                            let isHighlightedDay = highlightedDay == section.day
                            Section {
                                ForEach(section.events) { item in
                                    scheduleCardRow(item)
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
                    .iosReadableFrame(maxWidth: horizontalSizeClass == .regular ? 860 : .infinity)
                }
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

    private func dayEventsSection(day: Date, events: [AcademicEventWithCourse], showAddButton: Bool = false) -> some View {
        let dayAllDayItems = allDayEvents(on: day)
        return VStack(alignment: .leading, spacing: DesignTokens.spaceS) {
            HStack(alignment: .center, spacing: DesignTokens.spaceS) {
                Text(DashboardUI.formattedShortDate(day, language: store.language))
                    .font(.headline)
                    .monospacedDigit()
                Spacer()
                if showAddButton {
                    Button {
                        newEventDraft = IOSNewEventDraftTarget(initialDate: day)
                    } label: {
                        Label(store.L("Thêm sự kiện", "Add Event"), systemImage: "plus")
                            .font(.subheadline.weight(.medium))
                    }
                    .disabled(store.data.totalCourseCount == 0)
                }
            }

            if !dayAllDayItems.isEmpty {
                ForEach(dayAllDayItems) { calEvent in
                    let tint = Color(hex: calEvent.colorHex)
                    Button {
                        allDaySheetTarget = IOSAllDayEventSheetTarget(
                            editingEvent: calEvent,
                            initialStartDate: calEvent.startDate,
                            initialIsHoliday: calEvent.isHoliday
                        )
                    } label: {
                        HStack(spacing: 8) {
                            AppSymbolImage(calEvent.isHoliday ? "calendar.range" : "calendar")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(tint)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(calEvent.title)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.primary)
                                Text(
                                    calEvent.isHoliday
                                        ? store.L("Ngày nghỉ lễ / Tết (Cả ngày)", "Holiday / Break (All-day)")
                                        : store.L("Sự kiện cả ngày", "All-day Event")
                                )
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.tertiary)
                        }
                        .padding(DesignTokens.spaceSM)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(tint.opacity(0.12), in: .rect(cornerRadius: DesignTokens.radiusL))
                        .overlay {
                            RoundedRectangle(cornerRadius: DesignTokens.radiusL, style: .continuous)
                                .strokeBorder(tint.opacity(0.32), lineWidth: 0.75)
                        }
                    }
                    .buttonStyle(.plain)
                }
            }

            if events.isEmpty && dayAllDayItems.isEmpty {
                Text(store.L("Không có sự kiện nào trong ngày này.", "No events on this day."))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .padding(DesignTokens.spaceM)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color(uiColor: .secondarySystemGroupedBackground), in: .rect(cornerRadius: DesignTokens.radiusL))
            } else {
                ForEach(events) { item in
                    scheduleCardRow(item)
                }
            }
        }
    }

    private func scheduleCardRow(_ item: AcademicEventWithCourse) -> some View {
        let kindTint = DashboardUI.color(for: item.event.kind)
        let statusTint = DashboardUI.statusColor(for: item.event)
        let progress = item.event.checklistProgress

        return HStack(spacing: DesignTokens.spaceSM) {
            Rectangle()
                .fill(kindTint)
                .frame(width: 4)
                .clipShape(Capsule())

            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: DesignTokens.spaceSM) {
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Text(item.displayCourseTag)
                                .font(.caption.bold())
                                .foregroundStyle(kindTint)
                            Text(item.displayCompactTitle)
                                .font(.subheadline.weight(.medium))
                                .lineLimit(2)
                        }

                        HStack(spacing: 8) {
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
                            if progress.total > 0 {
                                Label("\(progress.completed)/\(progress.total)", systemImage: "checklist")
                                    .font(.caption)
                                    .monospacedDigit()
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }

                    Spacer(minLength: 4)

                    Menu {
                        eventContextMenu(item)
                    } label: {
                        Text(item.event.localizedStatusLabel(language: store.language))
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
                }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(DesignTokens.spaceSM)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: .rect(cornerRadius: DesignTokens.radiusL))
    }

    @ViewBuilder
    private func eventContextMenu(_ item: AcademicEventWithCourse) -> some View {
        switch item.event.kind {
        case .lecture, .tutorial:
            ForEach(AttendanceStatus.allCases) { status in
                Button(status.localizedTitle(for: store.language)) {
                    store.setAttendanceStatus(courseID: item.courseID, eventID: item.event.id, status: status)
                    hapticCount += 1
                }
            }
        case .deadline:
            ForEach(SubmissionStatus.allCases) { status in
                Button(status.localizedTitle(for: store.language)) {
                    store.setSubmissionStatus(courseID: item.courseID, eventID: item.event.id, status: status)
                    hapticCount += 1
                }
            }
        case .exam:
            ForEach(ExamStatus.allCases) { status in
                Button(status.localizedTitle(for: store.language)) {
                    store.setExamStatus(courseID: item.courseID, eventID: item.event.id, status: status)
                    hapticCount += 1
                }
            }
        }
        Divider()
        if item.event.kind.isAttendanceTracked {
            Button {
                shiftTarget = item
                pendingShiftFollowingCount = store.followingSameKindSessionCount(courseID: item.courseID, event: item.event)
                showShiftScopeDialog = true
            } label: {
                Label(store.L("Dời sang tuần sau (+1 tuần)…", "Shift to Next Week (+1 Week)…"), systemImage: "calendar.badge.plus")
            }
        }
        Button(store.L("Mở lớp học", "Open Course")) {
            navigationPath.append(.courseDetail(item.courseID))
        }
        Button(store.L("Sửa sự kiện", "Edit Event")) {
            editingTarget = item
        }
        Button(store.L("Xóa sự kiện", "Delete Event"), role: .destructive) {
            store.deleteEvent(courseID: item.courseID, eventID: item.event.id)
        }
    }

    private func makeNativeEventContextMenu(for item: AcademicEventWithCourse) -> UIMenu {
        let courseID = item.courseID
        let eventID = item.event.id
        let language = store.language
        var statusActions: [UIMenuElement] = []

        switch item.event.kind {
        case .lecture, .tutorial:
            for status in AttendanceStatus.allCases {
                statusActions.append(UIAction(
                    title: status.localizedTitle(for: language),
                    image: UIImage(systemName: status.sfSymbol),
                    state: item.event.attendanceStatus == status ? .on : .off
                ) { _ in
                    store.setAttendanceStatus(courseID: courseID, eventID: eventID, status: status)
                    hapticCount += 1
                })
            }
        case .deadline:
            for status in SubmissionStatus.allCases {
                statusActions.append(UIAction(
                    title: status.localizedTitle(for: language),
                    image: UIImage(systemName: status.sfSymbol),
                    state: item.event.submissionStatus == status ? .on : .off
                ) { _ in
                    store.setSubmissionStatus(courseID: courseID, eventID: eventID, status: status)
                    hapticCount += 1
                })
            }
        case .exam:
            for status in ExamStatus.allCases {
                statusActions.append(UIAction(
                    title: status.localizedTitle(for: language),
                    image: UIImage(systemName: status.sfSymbol),
                    state: item.event.examStatus == status ? .on : .off
                ) { _ in
                    store.setExamStatus(courseID: courseID, eventID: eventID, status: status)
                    hapticCount += 1
                })
            }
        }

        var managementActions: [UIMenuElement] = []
        if item.event.kind.isAttendanceTracked {
            managementActions.append(UIAction(
                title: store.L("Dời sang tuần sau (+1 tuần)…", "Shift to Next Week (+1 Week)…"),
                image: UIImage(systemName: "calendar.badge.plus")
            ) { _ in
                shiftTarget = item
                pendingShiftFollowingCount = store.followingSameKindSessionCount(courseID: courseID, event: item.event)
                showShiftScopeDialog = true
            })
        }
        managementActions.append(UIAction(
            title: store.L("Mở lớp học", "Open Course"),
            image: UIImage(systemName: "book.closed")
        ) { _ in
            navigationPath.append(.courseDetail(courseID))
        })
        managementActions.append(UIAction(
            title: store.L("Sửa sự kiện", "Edit Event"),
            image: UIImage(systemName: "pencil")
        ) { _ in
            editingTarget = item
        })
        managementActions.append(UIAction(
            title: store.L("Xóa sự kiện", "Delete Event"),
            image: UIImage(systemName: "trash"),
            attributes: .destructive
        ) { _ in
            store.deleteEvent(courseID: courseID, eventID: eventID)
        })

        let statusSection = UIMenu(options: .displayInline, children: statusActions)
        let manageSection = UIMenu(options: .displayInline, children: managementActions)
        return UIMenu(children: [statusSection, manageSection])
    }

    private func performShift(scope: SessionEditScope) {
        guard let target = shiftTarget else { return }
        let result = store.shiftSessionsByOneWeek(
            courseID: target.courseID,
            eventID: target.event.id,
            scope: scope,
            calendar: calendar
        )
        shiftTarget = nil
        hapticCount += 1
        if result.shiftedCount > 0 {
            scheduleFeedbackMessage = shiftFeedbackText(for: result)
        }
    }

    private func shiftFeedbackText(for result: SessionShiftResult) -> String {
        if result.skippedHolidayWeeks > 0 {
            return store.L(
                "Đã dời \(result.shiftedCount) buổi học (tự động né \(result.skippedHolidayWeeks) tuần nghỉ lễ/Tết).",
                "Shifted \(result.shiftedCount) session(s) (skipped \(result.skippedHolidayWeeks) holiday week(s))."
            )
        }
        return store.L(
            "Đã dời \(result.shiftedCount) buổi học sang tuần sau.",
            "Shifted \(result.shiftedCount) session(s) forward by 1 week."
        )
    }
}

private struct IOSShiftReferenceSheet: View {
    @Environment(\.dismiss) private var dismiss
    let tracks: [DepartmentShiftTrack]
    let language: AppLanguage
    @State private var selectedTrackID: String

    init(tracks: [DepartmentShiftTrack], language: AppLanguage) {
        self.tracks = tracks
        self.language = language
        _selectedTrackID = State(initialValue: tracks.first?.id ?? DepartmentShiftTrack.fit25ID)
    }

    var body: some View {
        Form {
            Section {
                Picker(language.pick("Hệ ca học", "Track"), selection: $selectedTrackID) {
                    ForEach(tracks) { track in
                        Text(track.name).tag(track.id)
                    }
                }
                .pickerStyle(.menu)
            }

            if let track = tracks.first(where: { $0.id == selectedTrackID }) {
                Section(track.name) {
                    ForEach(1...7, id: \.self) { num in
                        LabeledContent("Ca \(num)") {
                            Text(track.slot(for: num)?.formattedRange ?? language.pick("Không có", "N/A"))
                                .monospacedDigit()
                                .foregroundStyle(track.slot(for: num) == nil ? .tertiary : .primary)
                        }
                    }
                }
            }
        }
        .navigationTitle(language.pick("Bảng Ca học HANU", "HANU Shift Table"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button(language.pick("Xong", "Done")) { dismiss() }
            }
        }
    }
}
