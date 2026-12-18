import SwiftUI
import GradeCalculatorCore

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
    let isToday: Bool
    let events: [AcademicEventWithCourse]
}

private struct IOSScheduleDerivedSnapshot {
    let key: IOSScheduleCacheKey
    let events: [AcademicEventWithCourse]
    let eventsByDay: [Date: [AcademicEventWithCourse]]
    let groupedDays: [IOSScheduleDaySection]
}

struct IOSScheduleView: View {
    @Bindable var store: GradeStore

    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @AppStorage("schedule.weekLayoutStyle") private var weekLayoutStyleRaw: String = ScheduleWeekLayoutStyle.timeline.rawValue
    @AppStorage("schedule.iosTimelineSpan") private var iosTimelineSpan: Int = 3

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
    @State private var showShiftSheet = false
    @State private var hapticCount = 0
    @State private var scrollToNowTrigger = 0
    @State private var listScrollToTodayTrigger = 0
    @State private var cachedSnapshot: IOSScheduleDerivedSnapshot?

    private var weekLayoutStyle: ScheduleWeekLayoutStyle {
        get { ScheduleWeekLayoutStyle(rawValue: weekLayoutStyleRaw) ?? .timeline }
        nonmutating set { weekLayoutStyleRaw = newValue.rawValue }
    }

    private var calendar: Calendar { StudentDashboardEngine.hanuCalendar }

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

    private var currentCacheKey: IOSScheduleCacheKey {
        IOSScheduleCacheKey(
            dataRevision: store.mutationGeneration,
            semesterID: selectedSemesterID,
            filter: eventFilter,
            language: store.language,
            timeZoneID: calendar.timeZone.identifier
        )
    }

    private var snapshot: IOSScheduleDerivedSnapshot {
        if let cachedSnapshot, cachedSnapshot.key == currentCacheKey {
            return cachedSnapshot
        }
        return buildSnapshot(for: currentCacheKey)
    }

    private func buildSnapshot(for key: IOSScheduleCacheKey) -> IOSScheduleDerivedSnapshot {
        let events = store.scheduleEvents(semesterID: key.semesterID, filter: key.filter)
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
                isToday: calendar.isDateInToday(day),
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

    private func refreshSnapshot() {
        cachedSnapshot = buildSnapshot(for: currentCacheKey)
    }

    var body: some View {
        let activeSnapshot = snapshot
        NavigationStack(path: $navigationPath) {
            VStack(alignment: .leading, spacing: DesignTokens.spaceS) {
                scheduleControlsHeader
                    .padding(.horizontal, DesignTokens.spaceM)
                    .padding(.top, DesignTokens.spaceXS)

                unifiedModeNavigationBar(snapshot: activeSnapshot)
                    .padding(.horizontal, DesignTokens.spaceM)

                if mode != .week {
                    Divider()
                }

                if mode == .week && weekLayoutStyle == .timeline {
                    IOSWeekTimelineView(
                        store: store,
                        selectedDay: selectedDay,
                        regularWeekStart: regularWeekStart,
                        spanDays: iosTimelineSpan,
                        events: activeSnapshot.events,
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
                        onShiftDays: { delta in
                            shiftSelectedDay(by: delta)
                        },
                        contextMenuBuilder: { eventContextMenu($0) }
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if mode == .list {
                    listContent(snapshot: activeSnapshot)
                } else {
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
            .navigationTitle(store.L("Lịch biểu", "Schedule"))
            .navigationBarTitleDisplayMode(.inline)
            .onAppear {
                refreshSnapshot()
            }
            .onChange(of: currentCacheKey) { _, _ in
                refreshSnapshot()
            }
            .navigationDestination(for: IOSRoute.self) { route in
                switch route {
                case .courseDetail(let id):
                    IOSCourseDetailView(store: store, courseID: id)
                case .semesterOverview(let id):
                    IOSSemesterOverviewView(
                        store: store,
                        semesterID: id,
                        onOpenCourse: { navigationPath.append(.courseDetail($0)) },
                        onEditSemester: { _ in },
                        onAddCourse: { _ in }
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
                    Button {
                        showShiftSheet = true
                    } label: {
                        Label(store.L("Bảng Ca học", "Shift Table"), systemImage: "clock")
                            .labelStyle(.iconOnly)
                    }

                    Button {
                        newEventDraft = IOSNewEventDraftTarget(initialDate: selectedDay)
                    } label: {
                        Label(store.L("Thêm sự kiện", "Add Event"), systemImage: "plus")
                            .labelStyle(.iconOnly)
                    }
                    .disabled(store.data.totalCourseCount == 0)
                }
            }
            .sheet(item: $newEventDraft) { draft in
                IOSEventFormSheet(store: store, initialDate: draft.initialDate)
            }
            .sheet(item: $editingTarget) { item in
                IOSEventFormSheet(store: store, fixedCourseID: item.courseID, editingEvent: item.event)
            }
            .sheet(isPresented: $showShiftSheet) {
                NavigationStack {
                    IOSShiftReferenceSheet(tracks: store.data.shiftSchedules, language: store.language)
                }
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
                            .padding(.vertical, 8)
                            .background(
                                isSelected ? Color.accentColor : Color(uiColor: .secondarySystemGroupedBackground),
                                in: Capsule()
                            )
                    }
                    .buttonStyle(.plain)
                    .frame(minHeight: 44)
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }
        }
        .scrollIndicators(.hidden)
        .padding(.horizontal, -DesignTokens.spaceM)
        .contentMargins(.horizontal, DesignTokens.spaceM, for: .scrollContent)
    }

    private var scheduleControlsHeader: some View {
        VStack(alignment: .leading, spacing: DesignTokens.spaceS) {
            Picker(store.L("Chế độ xem", "View Mode"), selection: $mode) {
                ForEach(IOSScheduleMode.allCases) { item in
                    Text(item.localizedTitle(for: store.language)).tag(item)
                }
            }
            .pickerStyle(.segmented)

            filterChipsRow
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

    private func unifiedModeNavigationBar(snapshot: IOSScheduleDerivedSnapshot) -> some View {
        let styleBinding = Binding<ScheduleWeekLayoutStyle>(
            get: { weekLayoutStyle },
            set: { weekLayoutStyle = $0 }
        )

        return HStack(spacing: DesignTokens.spaceS) {
            if mode == .list {
                Text(store.L("\(snapshot.events.count) sự kiện", "\(snapshot.events.count) events"))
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

            if (mode == .week && weekLayoutStyle != .timeline) || mode == .month {
                HStack(spacing: 2) {
                    Button {
                        if mode == .week {
                            if let prev = calendar.date(byAdding: .weekOfYear, value: -1, to: anchorDate) {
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
                            if let next = calendar.date(byAdding: .weekOfYear, value: 1, to: anchorDate) {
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

            Button(store.L("Hôm nay", "Today")) {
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
            .buttonStyle(.bordered)
            .controlSize(.small)
            .lineLimit(1)
            .fixedSize()
            .disabled(mode == .list && listAutoScrollDay(snapshot) == nil)

            if mode == .week && weekLayoutStyle == .timeline && horizontalSizeClass != .regular {
                Button {
                    iosTimelineSpan = iosTimelineSpan <= 1 ? 3 : 1
                } label: {
                    Text(iosTimelineSpan <= 1 ? store.L("1N", "1D") : store.L("3N", "3D"))
                        .font(.caption.bold())
                        .monospacedDigit()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .lineLimit(1)
                .fixedSize()
                .accessibilityLabel(store.L("Đổi số ngày hiển thị", "Toggle day span"))
            }

            if mode == .week {
                Picker(store.L("Kiểu xem tuần", "Week Layout"), selection: styleBinding) {
                    ForEach(ScheduleWeekLayoutStyle.allCases) { style in
                        Image(systemName: style.sfSymbol)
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

    private func weekDayStrip(days: [Date], eventsByDay: [Date: [AcademicEventWithCourse]]) -> some View {
        HStack(spacing: 4) {
            ForEach(days, id: \.self) { day in
                let dayCount = eventsByDay[calendar.startOfDay(for: day)]?.count ?? 0
                let hasEvents = dayCount > 0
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
                            .fill(hasEvents ? (isSelected ? Color.white : Color.accentColor) : Color.clear)
                            .frame(width: 4, height: 4)
                    }
                    .padding(.vertical, 6)
                    .frame(maxWidth: .infinity, minHeight: 54)
                    .background(
                        isSelected ? Color.accentColor : Color(uiColor: .secondarySystemGroupedBackground),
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

    private func shiftSelectedDay(by days: Int) {
        guard days != 0, let next = calendar.date(byAdding: .day, value: days, to: selectedDay) else { return }
        let normalized = calendar.startOfDay(for: next)
        selectedDay = normalized
        anchorDate = normalized
        if let nextWeekStart = calendar.date(byAdding: .day, value: days, to: regularWeekStart) {
            regularWeekStart = calendar.startOfDay(for: nextWeekStart)
        }
        hapticCount += 1
    }

    private func weekContent(eventsByDay: [Date: [AcademicEventWithCourse]]) -> some View {
        let days = weekDays
        let dayEvents = eventsByDay[calendar.startOfDay(for: selectedDay)] ?? []
        return VStack(alignment: .leading, spacing: DesignTokens.spaceM) {
            weekDayStrip(days: days, eventsByDay: eventsByDay)
            dayEventsSection(day: selectedDay, events: dayEvents)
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
        let columns = Array(repeating: GridItem(.flexible(), spacing: 4), count: 7)

        return VStack(alignment: .leading, spacing: DesignTokens.spaceM) {
            LazyVGrid(columns: columns, spacing: 6) {
                ForEach(ScheduleWeekday.allCases) { day in
                    Text(day.shortTitle(for: store.language))
                        .font(.caption.bold())
                        .foregroundStyle(.secondary)
                }
                ForEach(Array(monthGridDays.enumerated()), id: \.offset) { _, maybeDay in
                    if let day = maybeDay {
                        let items = eventsByDay[calendar.startOfDay(for: day)] ?? []
                        let isSelected = calendar.isDate(day, inSameDayAs: selectedDay)
                        let isToday = calendar.isDateInToday(day)
                        Button {
                            selectedDay = day
                        } label: {
                            VStack(spacing: 4) {
                                Text("\(calendar.component(.day, from: day))")
                                    .font(.callout.weight(isSelected || isToday ? .bold : .regular))
                                    .monospacedDigit()
                                    .foregroundStyle(isSelected ? .white : (isToday ? Color.accentColor : .primary))
                                HStack(spacing: 2) {
                                    ForEach(items.prefix(3)) { item in
                                        Circle()
                                            .fill(isSelected ? Color.white : DashboardUI.color(for: item.event.kind))
                                            .frame(width: 5, height: 5)
                                    }
                                }
                            }
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .background(
                                isSelected ? Color.accentColor : Color(uiColor: .secondarySystemGroupedBackground),
                                in: .rect(cornerRadius: DesignTokens.radiusS)
                            )
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(day.formatted(Date.FormatStyle(date: .complete, time: .omitted).locale(store.language.locale)))
                        .accessibilityValue(store.L("\(items.count) sự kiện", "\(items.count) events"))
                        .accessibilityAddTraits(isSelected ? .isSelected : [])
                    } else {
                        Color.clear.frame(minHeight: 44)
                    }
                }
            }

            dayEventsSection(day: selectedDay, events: dayEvents)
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
                    .frame(maxWidth: .infinity, alignment: .leading)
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

    private func dayEventsSection(day: Date, events: [AcademicEventWithCourse]) -> some View {
        VStack(alignment: .leading, spacing: DesignTokens.spaceS) {
            Text(DashboardUI.formattedShortDate(day, language: store.language))
                .font(.headline)
                .monospacedDigit()

            if events.isEmpty {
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
