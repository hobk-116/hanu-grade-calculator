import SwiftUI
import GradeCalculatorCore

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
    let isToday: Bool
    let events: [AcademicEventWithCourse]
}

private struct MacScheduleDerivedSnapshot {
    let key: MacScheduleCacheKey
    let events: [AcademicEventWithCourse]
    let eventsByDay: [Date: [AcademicEventWithCourse]]
    let groupedDays: [MacScheduleDaySection]
}

private struct FullEditorTarget: Identifiable {
    let id = UUID()
    let fixedCourseID: UUID?
    let editingEvent: AcademicEvent?
    let initialKind: AcademicEventKind
    let initialDate: Date
    let initialEndDate: Date?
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
    @State private var cachedSnapshot: MacScheduleDerivedSnapshot?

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

    private var currentCacheKey: MacScheduleCacheKey {
        MacScheduleCacheKey(
            dataRevision: store.mutationGeneration,
            semesterID: selectedSemesterID,
            filter: eventFilter,
            language: store.language,
            timeZoneID: calendar.timeZone.identifier
        )
    }

    private var snapshot: MacScheduleDerivedSnapshot {
        if let cachedSnapshot, cachedSnapshot.key == currentCacheKey {
            return cachedSnapshot
        }
        return buildSnapshot(for: currentCacheKey)
    }

    private var filteredEvents: [AcademicEventWithCourse] {
        snapshot.events
    }

    private func buildSnapshot(for key: MacScheduleCacheKey) -> MacScheduleDerivedSnapshot {
        let events = store.scheduleEvents(semesterID: key.semesterID, filter: key.filter)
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
                isToday: calendar.isDateInToday(day),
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

    private func refreshSnapshot() {
        cachedSnapshot = buildSnapshot(for: currentCacheKey)
    }

    var body: some View {
        let activeSnapshot = snapshot
        VStack(spacing: 0) {
            unifiedTopBar(snapshot: activeSnapshot)
                .padding(.horizontal, DesignTokens.spaceM)
                .padding(.vertical, 8)

            if displayMode == .list {
                Divider()
            }

            if displayMode == .week && weekLayoutStyle == .timeline {
                MacWeekTimelineView(
                    store: store,
                    days: weekDays,
                    events: activeSnapshot.events,
                    dataRevision: store.mutationGeneration,
                    filterKey: eventFilter,
                    semesterKey: selectedSemesterID,
                    calendar: calendar,
                    scrollToNowTrigger: scrollToNowTrigger,
                    onShiftDays: { shiftWeekWindow(by: $0) },
                    contextMenuBuilder: { eventQuickContextMenu($0) },
                    popoverContentBuilder: { request, closePopover in
                        quickPopoverContent(for: request, onClose: closePopover)
                    }
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if displayMode == .list {
                listScheduleContent(snapshot: activeSnapshot)
            } else if displayMode == .month {
                monthScheduleContent(eventsByDay: activeSnapshot.eventsByDay)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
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
        .onAppear {
            refreshSnapshot()
        }
        .onChange(of: currentCacheKey) { _, _ in
            refreshSnapshot()
        }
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
                initialKind: target.initialKind,
                initialDate: target.initialDate,
                initialEndDate: target.initialEndDate
            )
        }
        .popover(isPresented: $showShiftReference) {
            shiftReferencePopover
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
                onExpandFullEditor: { courseID, kind, start, end in
                    onClose()
                    fullEditorTarget = FullEditorTarget(
                        fixedCourseID: nil,
                        editingEvent: nil,
                        initialKind: kind,
                        initialDate: start,
                        initialEndDate: end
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
                onExpandFullEditor: { courseID, kind, start, end in
                    onClose()
                    fullEditorTarget = FullEditorTarget(
                        fixedCourseID: courseID ?? item.courseID,
                        editingEvent: item.event,
                        initialKind: kind,
                        initialDate: start,
                        initialEndDate: end
                    )
                }
            )
        }
    }

    private var filterPills: some View {
        HStack(spacing: 2) {
            ForEach(ScheduleEventFilter.allCases) { item in
                let isSelected = eventFilter == item
                Button {
                    eventFilter = item
                } label: {
                    Text(item.localizedTitle(for: store.language))
                        .font(.callout.weight(isSelected ? .semibold : .regular))
                        .foregroundStyle(isSelected ? Color.white : Color.primary)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(isSelected ? Color.accentColor : Color.clear, in: Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(Color.primary.opacity(0.06), in: Capsule())
    }

    private var semesterPicker: some View {
        Picker(store.L("Học kỳ", "Semester"), selection: $selectedSemesterID) {
            Text(store.L("Tất cả học kỳ", "All Semesters")).tag(Optional<UUID>.none)
            ForEach(store.data.semesters) { sem in
                Text(sem.academicYear.isEmpty ? sem.name : "\(sem.name) (\(sem.academicYear))")
                    .tag(Optional(sem.id))
            }
        }
        .frame(width: 220)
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

    private func unifiedTopBar(snapshot: MacScheduleDerivedSnapshot) -> some View {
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
            subtitleText = store.L("\(snapshot.events.count) sự kiện", "\(snapshot.events.count) events")
        }

        let styleBinding = Binding<ScheduleWeekLayoutStyle>(
            get: { weekLayoutStyle },
            set: { weekLayoutStyle = $0 }
        )

        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: DesignTokens.spaceS) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(titleText)
                        .font(.title3.bold())
                        .lineLimit(1)
                    if let subtitleText {
                        Text(subtitleText)
                            .font(.callout)
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }

                Spacer(minLength: 8)

                if displayMode == .week {
                    Picker(store.L("Kiểu xem tuần", "Week Layout"), selection: styleBinding) {
                        ForEach(ScheduleWeekLayoutStyle.allCases) { style in
                            Text(style.localizedTitle(for: store.language)).tag(style)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .fixedSize()
                    .help(store.L("Chuyển giữa Lưới giờ và Dạng thẻ", "Switch between Timeline and Cards"))

                    HStack(spacing: 4) {
                        Button {
                            shiftWeekWindow(by: -7)
                        } label: {
                            Label(store.L("Tuần trước", "Previous Week"), systemImage: "chevron.left")
                                .labelStyle(.iconOnly)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)

                        Button(store.L("Hôm nay", "Today")) {
                            let today = Date()
                            let todayWeekStart = calendar.dateInterval(of: .weekOfYear, for: today)?.start ?? calendar.startOfDay(for: today)
                            weekStartDate = todayWeekStart
                            anchorDate = today
                            selectedWeekDay = calendar.startOfDay(for: today)
                            scrollToNowTrigger += 1
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)

                        Button {
                            shiftWeekWindow(by: 7)
                        } label: {
                            Label(store.L("Tuần sau", "Next Week"), systemImage: "chevron.right")
                                .labelStyle(.iconOnly)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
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

                        Button(store.L("Hôm nay", "Today")) {
                            anchorDate = Date()
                            selectedMonthDay = calendar.startOfDay(for: Date())
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)

                        Button {
                            shiftMonth(by: 1)
                        } label: {
                            Label(store.L("Tháng sau", "Next Month"), systemImage: "chevron.right")
                                .labelStyle(.iconOnly)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                } else {
                    Button(store.L("Hôm nay", "Today")) {
                        listScrollToTodayTrigger += 1
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(listAutoScrollDay(snapshot) == nil)
                }

                Picker(store.L("Chế độ lịch", "View Mode"), selection: $displayMode) {
                    ForEach(ScheduleDisplayMode.allCases) { mode in
                        Text(mode.localizedTitle(for: store.language)).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()

                Button {
                    showShiftReference = true
                } label: {
                    Label(store.L("Bảng Ca học", "Shift Table"), systemImage: "clock")
                        .labelStyle(.iconOnly)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help(store.L("Bảng Ca học", "Shift Table"))

                Button {
                    let targetDate: Date
                    switch displayMode {
                    case .week: targetDate = anchorDate
                    case .month: targetDate = selectedMonthDay
                    case .list: targetDate = Date()
                    }
                    onAddEvent(targetDate)
                } label: {
                    Label(store.L("Thêm sự kiện", "Add Event"), systemImage: "plus")
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .disabled(store.data.totalCourseCount == 0)
            }

            HStack(spacing: DesignTokens.spaceSM) {
                filterPills
                Spacer()
                semesterPicker
            }
        }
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
                HStack(spacing: 0) {
                    ForEach(0..<7, id: \.self) { colIndex in
                        let idx = rowIndex * 7 + colIndex
                        if idx < cells.count {
                            monthDayCell(
                                cell: cells[idx],
                                events: eventsByDay[cells[idx].date] ?? [],
                                rowHeight: rowHeight,
                                showRightBorder: colIndex < 6,
                                showBottomBorder: rowIndex < rowCount - 1,
                                gridLineColor: gridLineColor
                            )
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
        showRightBorder: Bool,
        showBottomBorder: Bool,
        gridLineColor: Color
    ) -> some View {
        let isToday = calendar.isDateInToday(cell.date)
        let isSelected = calendar.isDate(cell.date, inSameDayAs: selectedMonthDay)
        let dayNumber = calendar.component(.day, from: cell.date)
        let isFirstOfMonth = dayNumber == 1
        let maxEventsCapacity = max(1, Int((rowHeight - 30) / 21))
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
                                Text("\(prefix) · \(item.event.title)")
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
        .help("\(item.displayCourseTag) · \(item.event.title)")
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
        Button(store.L("Chỉnh sửa sự kiện", "Edit Event")) {
            editingTarget = item
        }
        Button(store.L("Xóa sự kiện", "Delete Event"), role: .destructive) {
            store.deleteEvent(courseID: item.courseID, eventID: item.event.id)
        }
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
