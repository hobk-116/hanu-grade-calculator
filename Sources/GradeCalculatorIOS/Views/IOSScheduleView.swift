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

struct IOSScheduleView: View {
    @Bindable var store: GradeStore

    @State private var navigationPath: [IOSRoute] = []
    @State private var mode: IOSScheduleMode = .week
    @State private var eventFilter: ScheduleEventFilter = .all
    @State private var selectedSemesterID: UUID? = nil
    @State private var anchorDate = Date()
    @State private var selectedDay = StudentDashboardEngine.hanuCalendar.startOfDay(for: Date())
    @State private var showNewEventSheet = false
    @State private var editingTarget: AcademicEventWithCourse?
    @State private var showShiftSheet = false
    @State private var hapticCount = 0

    private var calendar: Calendar { StudentDashboardEngine.hanuCalendar }

    private var filteredEvents: [AcademicEventWithCourse] {
        store.scheduleEvents(semesterID: selectedSemesterID, filter: eventFilter)
    }

    var body: some View {
        NavigationStack(path: $navigationPath) {
            ScrollView {
                VStack(alignment: .leading, spacing: DesignTokens.spaceM) {
                    Picker(store.L("Chế độ xem", "View Mode"), selection: $mode) {
                        ForEach(IOSScheduleMode.allCases) { item in
                            Text(item.localizedTitle(for: store.language)).tag(item)
                        }
                    }
                    .pickerStyle(.segmented)

                    filterChipsRow

                    switch mode {
                    case .week:
                        weekContent
                    case .month:
                        monthContent
                    case .list:
                        listContent
                    }
                }
                .padding(DesignTokens.spaceM)
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle(store.L("Lịch biểu", "Schedule"))
            .navigationBarTitleDisplayMode(.large)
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
                        showNewEventSheet = true
                    } label: {
                        Label(store.L("Thêm sự kiện", "Add Event"), systemImage: "plus")
                            .labelStyle(.iconOnly)
                    }
                    .disabled(store.data.totalCourseCount == 0)
                }
            }
            .sheet(isPresented: $showNewEventSheet) {
                IOSEventFormSheet(store: store, initialDate: selectedDay)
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

    private var weekDays: [Date] {
        guard let interval = calendar.dateInterval(of: .weekOfYear, for: anchorDate) else { return [] }
        return (0..<7).compactMap { calendar.date(byAdding: .day, value: $0, to: interval.start) }
    }

    private var weekContent: some View {
        let days = weekDays
        let dayEvents = filteredEvents.filter { calendar.isDate($0.event.startDate, inSameDayAs: selectedDay) }
        return VStack(alignment: .leading, spacing: DesignTokens.spaceM) {
            HStack {
                Button {
                    if let prev = calendar.date(byAdding: .weekOfYear, value: -1, to: anchorDate) {
                        anchorDate = prev
                        selectedDay = selectedDate(in: prev, component: .weekOfYear)
                    }
                } label: {
                    Label(store.L("Tuần trước", "Previous"), systemImage: "chevron.left")
                        .labelStyle(.iconOnly)
                        .frame(minWidth: 44, minHeight: 44)
                }
                Spacer()
                Button(store.L("Hôm nay", "Today")) {
                    anchorDate = Date()
                    selectedDay = calendar.startOfDay(for: Date())
                }
                .buttonStyle(.bordered)
                .frame(minHeight: 44)
                Spacer()
                Button {
                    if let next = calendar.date(byAdding: .weekOfYear, value: 1, to: anchorDate) {
                        anchorDate = next
                        selectedDay = selectedDate(in: next, component: .weekOfYear)
                    }
                } label: {
                    Label(store.L("Tuần sau", "Next"), systemImage: "chevron.right")
                        .labelStyle(.iconOnly)
                        .frame(minWidth: 44, minHeight: 44)
                }
            }

            HStack(spacing: 4) {
                ForEach(days, id: \.self) { day in
                    let hasEvents = filteredEvents.contains { calendar.isDate($0.event.startDate, inSameDayAs: day) }
                    let isSelected = calendar.isDate(day, inSameDayAs: selectedDay)
                    let isToday = calendar.isDateInToday(day)
                    let weekday = ScheduleWeekday(rawValue: calendar.component(.weekday, from: day))

                    Button {
                        selectedDay = day
                    } label: {
                        VStack(spacing: 4) {
                            Text(weekday?.shortTitle(for: store.language) ?? "")
                                .font(.caption)
                                .foregroundStyle(isSelected ? .white.opacity(0.9) : .secondary)
                            Text("\(calendar.component(.day, from: day))")
                                .font(.callout.bold())
                                .monospacedDigit()
                                .foregroundStyle(isSelected ? .white : (isToday ? Color.accentColor : .primary))
                            Circle()
                                .fill(hasEvents ? (isSelected ? Color.white : Color.accentColor) : Color.clear)
                                .frame(width: 5, height: 5)
                        }
                        .frame(maxWidth: .infinity, minHeight: 58)
                        .background(
                            isSelected ? Color.accentColor : Color(uiColor: .secondarySystemGroupedBackground),
                            in: .rect(cornerRadius: DesignTokens.radiusM)
                        )
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(day.formatted(Date.FormatStyle(date: .complete, time: .omitted).locale(store.language.locale)))
                    .accessibilityValue(store.L("\(filteredEvents.filter { calendar.isDate($0.event.startDate, inSameDayAs: day) }.count) sự kiện", "\(filteredEvents.filter { calendar.isDate($0.event.startDate, inSameDayAs: day) }.count) events"))
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }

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

    private var monthContent: some View {
        let monthTitle = anchorDate.formatted(Date.FormatStyle().month(.wide).year().locale(store.language.locale))
        let dayEvents = filteredEvents.filter { calendar.isDate($0.event.startDate, inSameDayAs: selectedDay) }
        let columns = Array(repeating: GridItem(.flexible(), spacing: 4), count: 7)

        return VStack(alignment: .leading, spacing: DesignTokens.spaceM) {
            HStack {
                Button {
                    if let prev = calendar.date(byAdding: .month, value: -1, to: anchorDate) {
                        anchorDate = prev
                        selectedDay = selectedDate(in: prev, component: .month)
                    }
                } label: {
                    Label(store.L("Tháng trước", "Previous Month"), systemImage: "chevron.left")
                        .labelStyle(.iconOnly)
                        .frame(minWidth: 44, minHeight: 44)
                }
                Spacer()
                Text(monthTitle.capitalized)
                    .font(.headline)
                Spacer()
                Button {
                    if let next = calendar.date(byAdding: .month, value: 1, to: anchorDate) {
                        anchorDate = next
                        selectedDay = selectedDate(in: next, component: .month)
                    }
                } label: {
                    Label(store.L("Tháng sau", "Next Month"), systemImage: "chevron.right")
                        .labelStyle(.iconOnly)
                        .frame(minWidth: 44, minHeight: 44)
                }
            }

            LazyVGrid(columns: columns, spacing: 6) {
                ForEach(ScheduleWeekday.allCases) { day in
                    Text(day.shortTitle(for: store.language))
                        .font(.caption.bold())
                        .foregroundStyle(.secondary)
                }
                ForEach(Array(monthGridDays.enumerated()), id: \.offset) { _, maybeDay in
                    if let day = maybeDay {
                        let items = filteredEvents.filter { calendar.isDate($0.event.startDate, inSameDayAs: day) }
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
    private var listContent: some View {
        let grouped = StudentDashboardEngine.eventsGroupedByDay(filteredEvents, calendar: calendar)
        if grouped.isEmpty {
            ContentUnavailableView(
                store.L("Chưa có sự kiện nào", "No Events Yet"),
                systemImage: "calendar.badge.exclamationmark",
                description: Text(store.L("Thêm sự kiện hoặc sinh buổi học định kỳ trong từng lớp.", "Add an event or generate sessions inside a course."))
            )
            .padding(.top, 32)
        } else {
            ForEach(grouped, id: \.day) { section in
                dayEventsSection(day: section.day, events: section.events)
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

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(item.displayCourseTag)
                        .font(.caption.bold())
                        .foregroundStyle(kindTint)
                    Text(item.event.title)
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
            } label: {
                Text(item.event.localizedStatusLabel(language: store.language))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(statusTint)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(statusTint.opacity(0.14), in: Capsule())
                    .frame(minHeight: 44)
            }
        }
        .padding(DesignTokens.spaceSM)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: .rect(cornerRadius: DesignTokens.radiusL))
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
