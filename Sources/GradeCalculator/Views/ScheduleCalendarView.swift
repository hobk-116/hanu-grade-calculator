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

struct ScheduleCalendarView: View {
    @Bindable var store: GradeStore
    let onAddEvent: (Date) -> Void

    @State private var displayMode: ScheduleDisplayMode = .week
    @State private var eventFilter: ScheduleEventFilter = .all
    @State private var selectedSemesterID: UUID? = nil
    @State private var anchorDate: Date = Date()
    @State private var selectedWeekDay: Date = Calendar.current.startOfDay(for: Date())
    @State private var selectedMonthDay: Date = Calendar.current.startOfDay(for: Date())
    @State private var showShiftReference = false
    @State private var editingTarget: AcademicEventWithCourse?

    private var calendar: Calendar {
        StudentDashboardEngine.hanuCalendar
    }

    private var filteredEvents: [AcademicEventWithCourse] {
        store.scheduleEvents(semesterID: selectedSemesterID, filter: eventFilter)
    }

    var body: some View {
        VStack(spacing: 0) {
            headerBar
                .padding(.horizontal, DesignTokens.spaceL)
                .padding(.top, 18)
                .padding(.bottom, 12)
                .frame(maxWidth: 1180, alignment: .leading)
                .frame(maxWidth: .infinity)

            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: DesignTokens.spaceM) {
                    switch displayMode {
                    case .week:
                        weekScheduleContent
                    case .month:
                        monthScheduleContent
                    case .list:
                        listScheduleContent
                    }
                }
                .padding(DesignTokens.spaceL)
                .frame(maxWidth: 1180, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
            .macOSDetailScrollEdgeStyle()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .sheet(item: $editingTarget) { item in
            EventFormSheet(
                store: store,
                fixedCourseID: item.courseID,
                editingEvent: item.event
            )
        }
        .popover(isPresented: $showShiftReference) {
            shiftReferencePopover
        }
    }

    private var headerBar: some View {
        VStack(alignment: .leading, spacing: DesignTokens.spaceSM) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .center, spacing: DesignTokens.spaceM) {
                    Text(store.L("Lịch biểu", "Schedule"))
                        .font(.title.bold())
                        .lineLimit(1)
                        .layoutPriority(1)

                    Spacer()

                    scheduleHeaderControls
                }

                VStack(alignment: .leading, spacing: DesignTokens.spaceS) {
                    Text(store.L("Lịch biểu", "Schedule"))
                        .font(.title.bold())
                        .lineLimit(1)

                    scheduleHeaderControls
                }
            }

            ViewThatFits(in: .horizontal) {
                HStack(spacing: DesignTokens.spaceSM) {
                    filterPills
                    Spacer()
                    semesterPicker
                }
                VStack(alignment: .leading, spacing: DesignTokens.spaceS) {
                    filterPills
                    semesterPicker
                }
            }
        }
    }

    private var scheduleHeaderControls: some View {
        HStack(spacing: DesignTokens.spaceS) {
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
            }
            .buttonStyle(.bordered)

            Button {
                onAddEvent(displayMode == .month ? selectedMonthDay : anchorDate)
            } label: {
                Label(store.L("Thêm sự kiện", "Add Event"), systemImage: "plus")
            }
            .buttonStyle(.borderedProminent)
            .disabled(store.data.totalCourseCount == 0)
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
        guard let interval = calendar.dateInterval(of: .weekOfYear, for: anchorDate) else { return [] }
        return (0..<7).compactMap { calendar.date(byAdding: .day, value: $0, to: interval.start) }
    }

    private var weekScheduleContent: some View {
        let days = weekDays
        let titleRange: String = {
            guard let first = days.first, let last = days.last else { return "" }
            let style = Date.FormatStyle(date: .numeric, time: .omitted).locale(store.language.locale)
            return "\(first.formatted(style)) – \(last.formatted(style))"
        }()

        return VStack(alignment: .leading, spacing: DesignTokens.spaceM) {
            HStack {
                Text(titleRange)
                    .font(.headline)
                    .monospacedDigit()
                Spacer()
                HStack(spacing: 6) {
                    Button {
                        if let prev = calendar.date(byAdding: .weekOfYear, value: -1, to: anchorDate) {
                            anchorDate = prev
                            selectedWeekDay = calendar.startOfDay(for: prev)
                        }
                    } label: {
                        Label(store.L("Tuần trước", "Previous Week"), systemImage: "chevron.left")
                            .labelStyle(.iconOnly)
                    }
                    .buttonStyle(.bordered)

                    Button(store.L("Hôm nay", "Today")) {
                        let today = Date()
                        anchorDate = today
                        selectedWeekDay = calendar.startOfDay(for: today)
                    }
                    .buttonStyle(.bordered)

                    Button {
                        if let next = calendar.date(byAdding: .weekOfYear, value: 1, to: anchorDate) {
                            anchorDate = next
                            selectedWeekDay = calendar.startOfDay(for: next)
                        }
                    } label: {
                        Label(store.L("Tuần sau", "Next Week"), systemImage: "chevron.right")
                            .labelStyle(.iconOnly)
                    }
                    .buttonStyle(.bordered)
                }
            }

            ViewThatFits(in: .horizontal) {
                weekSevenColumnGrid(days: days)
                    .frame(minWidth: 740)

                weekCompactStripAndDay(days: days)
            }
        }
    }

    private func weekSevenColumnGrid(days: [Date]) -> some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: 8), count: 7)
        return LazyVGrid(columns: columns, alignment: .leading, spacing: 8) {
            ForEach(days, id: \.self) { day in
                let dayEvents = filteredEvents.filter { calendar.isDate($0.event.startDate, inSameDayAs: day) }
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

    private func weekCompactStripAndDay(days: [Date]) -> some View {
        let activeDay = days.first(where: { calendar.isDate($0, inSameDayAs: selectedWeekDay) }) ?? days.first ?? anchorDate
        let activeEvents = filteredEvents.filter { calendar.isDate($0.event.startDate, inSameDayAs: activeDay) }

        return VStack(alignment: .leading, spacing: DesignTokens.spaceM) {
            HStack(spacing: 6) {
                ForEach(days, id: \.self) { day in
                    let dayEvents = filteredEvents.filter { calendar.isDate($0.event.startDate, inSameDayAs: day) }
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
        return Button {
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
            .padding(8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .macInnerRowSurface(cornerRadius: DesignTokens.radiusS)
        }
        .buttonStyle(.plain)
        .contextMenu {
            eventQuickContextMenu(item)
        }
    }

    // MARK: - Month View

    private var monthGridDays: [Date?] {
        guard let monthInterval = calendar.dateInterval(of: .month, for: anchorDate),
              let dayRange = calendar.range(of: .day, in: .month, for: anchorDate) else {
            return []
        }
        let firstWeekday = calendar.component(.weekday, from: monthInterval.start)
        let leadingBlanks = (firstWeekday - calendar.firstWeekday + 7) % 7
        var cells: [Date?] = Array(repeating: nil, count: leadingBlanks)
        for day in dayRange {
            if let date = calendar.date(byAdding: .day, value: day - 1, to: monthInterval.start) {
                cells.append(date)
            }
        }
        while cells.count % 7 != 0 {
            cells.append(nil)
        }
        return cells
    }

    private var monthScheduleContent: some View {
        let monthTitle = anchorDate.formatted(
            Date.FormatStyle().month(.wide).year().locale(store.language.locale)
        )
        let selectedDayEvents = filteredEvents.filter { calendar.isDate($0.event.startDate, inSameDayAs: selectedMonthDay) }

        return VStack(alignment: .leading, spacing: DesignTokens.spaceM) {
            HStack {
                Text(monthTitle.capitalized)
                    .font(.headline)
                Spacer()
                HStack(spacing: 6) {
                    Button {
                        if let prev = calendar.date(byAdding: .month, value: -1, to: anchorDate) {
                            anchorDate = prev
                            selectedMonthDay = calendar.isDate(prev, equalTo: Date(), toGranularity: .month)
                                ? calendar.startOfDay(for: Date()) : (calendar.dateInterval(of: .month, for: prev)?.start ?? prev)
                        }
                    } label: {
                        Label(store.L("Tháng trước", "Previous Month"), systemImage: "chevron.left")
                            .labelStyle(.iconOnly)
                    }
                    .buttonStyle(.bordered)

                    Button(store.L("Hôm nay", "Today")) {
                        anchorDate = Date()
                        selectedMonthDay = calendar.startOfDay(for: Date())
                    }
                    .buttonStyle(.bordered)

                    Button {
                        if let next = calendar.date(byAdding: .month, value: 1, to: anchorDate) {
                            anchorDate = next
                            selectedMonthDay = calendar.isDate(next, equalTo: Date(), toGranularity: .month)
                                ? calendar.startOfDay(for: Date()) : (calendar.dateInterval(of: .month, for: next)?.start ?? next)
                        }
                    } label: {
                        Label(store.L("Tháng sau", "Next Month"), systemImage: "chevron.right")
                            .labelStyle(.iconOnly)
                    }
                    .buttonStyle(.bordered)
                }
            }

            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: DesignTokens.spaceM) {
                    monthGridSection
                        .frame(minWidth: 420, maxWidth: .infinity)
                    selectedMonthDayPanel(events: selectedDayEvents)
                        .frame(width: 310)
                        .macSurfaceCard()
                }
                .frame(minWidth: 750)

                VStack(alignment: .leading, spacing: DesignTokens.spaceM) {
                    monthGridSection
                    selectedMonthDayPanel(events: selectedDayEvents)
                        .macSurfaceCard()
                }
            }
        }
    }

    private var monthGridSection: some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: 6), count: 7)
        return LazyVGrid(columns: columns, spacing: 6) {
            ForEach(ScheduleWeekday.allCases) { weekday in
                Text(weekday.shortTitle(for: store.language))
                    .font(.caption.bold())
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
            }

            ForEach(Array(monthGridDays.enumerated()), id: \.offset) { _, maybeDay in
                if let day = maybeDay {
                    let dayEvents = filteredEvents.filter { calendar.isDate($0.event.startDate, inSameDayAs: day) }
                    let isSelected = calendar.isDate(day, inSameDayAs: selectedMonthDay)
                    let isToday = calendar.isDateInToday(day)

                    Button {
                        selectedMonthDay = day
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text("\(calendar.component(.day, from: day))")
                                    .font(.callout.weight(isToday || isSelected ? .bold : .regular))
                                    .monospacedDigit()
                                    .foregroundStyle(isToday ? Color.accentColor : Color.primary)
                                Spacer()
                            }
                            HStack(spacing: 3) {
                                ForEach(dayEvents.prefix(4)) { item in
                                    Circle()
                                        .fill(DashboardUI.color(for: item.event.kind))
                                        .frame(width: 6, height: 6)
                                }
                                if dayEvents.count > 4 {
                                    Text("+\(dayEvents.count - 4)")
                                        .font(.caption2)
                                        .monospacedDigit()
                                        .foregroundStyle(.secondary)
                                }
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(8)
                        .frame(maxWidth: .infinity, minHeight: 58, alignment: .topLeading)
                        .background(
                            isSelected ? Color.accentColor.opacity(0.14) : Color(nsColor: .controlBackgroundColor),
                            in: RoundedRectangle(cornerRadius: DesignTokens.radiusS, style: .continuous)
                        )
                        .overlay {
                            RoundedRectangle(cornerRadius: DesignTokens.radiusS, style: .continuous)
                                .strokeBorder(
                                    isSelected ? Color.accentColor : Color(nsColor: .separatorColor).opacity(0.42),
                                    lineWidth: isSelected ? 1.5 : 0.5
                                )
                        }
                    }
                    .buttonStyle(.plain)
                } else {
                    Color.clear
                        .frame(minHeight: 58)
                }
            }
        }
    }

    private func selectedMonthDayPanel(events: [AcademicEventWithCourse]) -> some View {
        VStack(alignment: .leading, spacing: DesignTokens.spaceS) {
            HStack {
                Text(DashboardUI.formattedShortDate(selectedMonthDay, language: store.language))
                    .font(.headline)
                    .monospacedDigit()
                Spacer()
                Button {
                    onAddEvent(selectedMonthDay)
                } label: {
                    Label(store.L("Thêm vào ngày này", "Add on This Day"), systemImage: "plus")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(store.data.totalCourseCount == 0)
            }

            if events.isEmpty {
                Text(store.L("Không có sự kiện nào trong ngày này.", "No events on this day."))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 8)
            } else {
                ForEach(events) { item in
                    fullScheduleRow(item)
                }
            }
        }
    }

    // MARK: - List View

    @ViewBuilder
    private var listScheduleContent: some View {
        let grouped = StudentDashboardEngine.eventsGroupedByDay(filteredEvents, calendar: calendar)
        if grouped.isEmpty {
            ContentUnavailableView(
                store.L("Chưa có sự kiện nào", "No Events Yet"),
                systemImage: "calendar.badge.exclamationmark",
                description: Text(store.L(
                    "Thêm sự kiện mới hoặc dùng nút Tự sinh buổi học trong từng môn để tạo lịch cả kỳ.",
                    "Add an event or generate recurring sessions inside any course."
                ))
            )
            .frame(maxWidth: .infinity, alignment: .center)
            .containerRelativeFrame(.vertical) { length, _ in
                max(260, length - DesignTokens.spaceL * 2)
            }
        } else {
            VStack(alignment: .leading, spacing: DesignTokens.spaceM) {
                ForEach(grouped, id: \.day) { section in
                    VStack(alignment: .leading, spacing: DesignTokens.spaceS) {
                        Text(DashboardUI.formattedShortDate(section.day, language: store.language))
                            .font(.headline)
                            .monospacedDigit()
                            .foregroundStyle(calendar.isDateInToday(section.day) ? Color.accentColor : Color.primary)

                        ForEach(section.events) { item in
                            fullScheduleRow(item)
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func fullScheduleRow(_ item: AcademicEventWithCourse) -> some View {
        let kindColor = DashboardUI.color(for: item.event.kind)
        let statusColor = DashboardUI.statusColor(for: item.event)
        let progress = item.event.checklistProgress

        return HStack(spacing: DesignTokens.spaceSM) {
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
