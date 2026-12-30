import Foundation

public enum ScheduleWeekLayoutStyle: String, CaseIterable, Identifiable, Sendable {
    case timeline
    case cards

    public var id: String { rawValue }

    public var sfSymbol: String {
        switch self {
        case .timeline: return "calendar.day.timeline.left"
        case .cards: return "square.grid.2x2"
        }
    }

    public func localizedTitle(for language: AppLanguage = AppLocalization.currentLanguage) -> String {
        switch self {
        case .timeline: return language.pick("Lưới giờ", "Timeline")
        case .cards: return language.pick("Dạng thẻ", "Cards")
        }
    }
}

public struct ScheduleTimelineBlockID: Hashable, Sendable {
    public let eventID: UUID
    public let day: Date

    public init(eventID: UUID, day: Date) {
        self.eventID = eventID
        self.day = day
    }
}

public struct ScheduleTimelineBlock: Identifiable, Equatable, Sendable {
    public var id: ScheduleTimelineBlockID { ScheduleTimelineBlockID(eventID: event.id, day: day) }
    public let day: Date
    public let event: AcademicEventWithCourse
    public let startMinute: Int
    public let endMinute: Int
    public let visualEndMinute: Int
    public let columnIndex: Int
    public let columnCount: Int
    public let isPointInTime: Bool
    public let timeRangeText: String

    public init(
        day: Date = Date(timeIntervalSinceReferenceDate: 0),
        event: AcademicEventWithCourse,
        startMinute: Int,
        endMinute: Int,
        visualEndMinute: Int,
        columnIndex: Int,
        columnCount: Int,
        isPointInTime: Bool = false,
        timeRangeText: String = ""
    ) {
        self.day = day
        self.event = event
        self.startMinute = startMinute
        self.endMinute = endMinute
        self.visualEndMinute = visualEndMinute
        self.columnIndex = columnIndex
        self.columnCount = max(1, columnCount)
        self.isPointInTime = isPointInTime
        self.timeRangeText = timeRangeText
    }
}

public struct ScheduleTimelineDayColumn: Identifiable, Equatable, Sendable {
    public var id: Date { day }
    public let day: Date
    public let allDayEvents: [AcademicEventWithCourse]
    public let blocks: [ScheduleTimelineBlock]

    public init(
        day: Date,
        allDayEvents: [AcademicEventWithCourse],
        blocks: [ScheduleTimelineBlock]
    ) {
        self.day = day
        self.allDayEvents = allDayEvents
        self.blocks = blocks
    }
}

public struct ScheduleTimelineWeekLayout: Equatable, Sendable {
    public let startHour: Int
    public let endHour: Int
    public let columns: [ScheduleTimelineDayColumn]

    public init(
        startHour: Int,
        endHour: Int,
        columns: [ScheduleTimelineDayColumn]
    ) {
        self.startHour = startHour
        self.endHour = endHour
        self.columns = columns
    }

    public var hasAnyAllDayEvents: Bool {
        columns.contains { !$0.allDayEvents.isEmpty }
    }

    public var hourMarks: [Int] {
        Array(startHour...endHour)
    }

    public var totalHours: Int {
        max(1, endHour - startHour)
    }
}

public enum ScheduleTimelineCardStyle: Equatable, Sendable {
    case ios
    case macos
}

public enum ScheduleTimelineTitleMode: Equatable, Sendable {
    case aliasOnly
    case aliasWithCompact
    case fullTitle
}

public struct ScheduleTimelineCardMetrics: Equatable, Sendable {
    public let titleFontSize: Double
    public let metaFontSize: Double
    public let titleLineHeight: Double
    public let metaLineHeight: Double
    public let verticalPadding: Double
    public let horizontalPadding: Double
    public let spacing: Double
    public let showTime: Bool
    public let showRoom: Bool
    public let inlineRoomWithTime: Bool
    public let showCourseTag: Bool
    public let titleMode: ScheduleTimelineTitleMode
    public let titleLineLimit: Int
}

fileprivate struct RawTimelineBlock: Sendable {
    let day: Date
    let event: AcademicEventWithCourse
    let startMinute: Int
    let endMinute: Int
    let visualEndMinute: Int
    let isPointInTime: Bool
    let timeRangeText: String
}

fileprivate enum TimelineDayEvent {
    case allDay(AcademicEventWithCourse)
    case timed(RawTimelineBlock)
}

fileprivate func startOfNextDay(after day: Date, calendar: Calendar) -> Date {
    if let end = calendar.dateInterval(of: .day, for: day)?.end, end > day {
        return end
    }
    if let next = calendar.date(byAdding: .day, value: 1, to: day) {
        let normalized = calendar.startOfDay(for: next)
        if normalized > day { return normalized }
    }
    return day.addingTimeInterval(86_400)
}

fileprivate func classifyTimelineEvent(
    _ item: AcademicEventWithCourse,
    day: Date,
    calendar: Calendar,
    minVisualMinutes: Int,
    minPointVisualMinutes: Int
) -> TimelineDayEvent? {
    let startDay = calendar.startOfDay(for: item.event.startDate)
    let allDay = ScheduleTimelineEngine.isAllDayEvent(item.event, calendar: calendar)
    guard let endDate = item.event.endDate, endDate > item.event.startDate else {
        guard startDay == day else { return nil }
        if allDay { return .allDay(item) }
        let comps = calendar.dateComponents([.hour, .minute], from: item.event.startDate)
        let start = max(0, min(1439, (comps.hour ?? 0) * 60 + (comps.minute ?? 0)))
        return .timed(RawTimelineBlock(
            day: day, event: item, startMinute: start, endMinute: start,
            visualEndMinute: min(1440, start + min(1440, max(15, minPointVisualMinutes))),
            isPointInTime: true,
            timeRangeText: ScheduleTimelineEngine.formattedClockTimeRange(for: item.event, calendar: calendar)
        ))
    }

    let nextDay = startOfNextDay(after: day, calendar: calendar)
    guard nextDay > day, item.event.startDate < nextDay, endDate > day else { return nil }
    if allDay { return .allDay(item) }
    let segStart = max(item.event.startDate, day)
    let segEnd = min(endDate, nextDay)
    let startComps = calendar.dateComponents([.hour, .minute], from: segStart)
    let start = segStart <= day ? 0 : max(0, min(1439, (startComps.hour ?? 0) * 60 + (startComps.minute ?? 0)))
    let endComps = calendar.dateComponents([.hour, .minute], from: segEnd)
    let end = segEnd >= nextDay ? 1440 : max(start, min(1440, (endComps.hour ?? 0) * 60 + (endComps.minute ?? 0)))
    return .timed(RawTimelineBlock(
        day: day, event: item, startMinute: start, endMinute: end,
        visualEndMinute: min(1440, max(end, start + min(1440, max(15, minVisualMinutes)))),
        isPointInTime: false,
        timeRangeText: ScheduleTimelineEngine.formattedClockTimeRange(for: item.event, calendar: calendar)
    ))
}

public struct ScheduleTimelineEventIndex: Sendable {
    public static let empty = ScheduleTimelineEventIndex(events: [])

    fileprivate var allDayByDay: [Date: [AcademicEventWithCourse]] = [:]
    fileprivate var timedByDay: [Date: [RawTimelineBlock]] = [:]
    private var longEvents: [AcademicEventWithCourse] = []
    private let minVisualMinutes: Int
    private let minPointVisualMinutes: Int

    public init(
        events: [AcademicEventWithCourse],
        calendar: Calendar = StudentDashboardEngine.hanuCalendar,
        minVisualMinutes: Int = 45,
        minPointVisualMinutes: Int = 30
    ) {
        self.minVisualMinutes = minVisualMinutes
        self.minPointVisualMinutes = minPointVisualMinutes
        for item in events {
            let start = calendar.startOfDay(for: item.event.startDate)
            if let end = item.event.endDate, end > item.event.startDate,
               end.timeIntervalSince(start) > 3_650 * 86_400 {
                longEvents.append(item)
                continue
            }
            var day = start
            repeat {
                add(item, day: day, calendar: calendar)
                guard let end = item.event.endDate, end > item.event.startDate else { break }
                let next = startOfNextDay(after: day, calendar: calendar)
                guard next > day else { break }
                day = next
                if day >= end { break }
            } while true
        }
    }

    fileprivate init(
        events: [AcademicEventWithCourse],
        days: Set<Date>,
        calendar: Calendar,
        minVisualMinutes: Int,
        minPointVisualMinutes: Int
    ) {
        self.minVisualMinutes = minVisualMinutes
        self.minPointVisualMinutes = minPointVisualMinutes
        for day in days {
            for item in events {
                add(item, day: day, calendar: calendar)
            }
        }
    }

    private mutating func add(_ item: AcademicEventWithCourse, day: Date, calendar: Calendar) {
        switch classifyTimelineEvent(
            item, day: day, calendar: calendar,
            minVisualMinutes: minVisualMinutes, minPointVisualMinutes: minPointVisualMinutes
        ) {
        case .allDay(let event): allDayByDay[day, default: []].append(event)
        case .timed(let block): timedByDay[day, default: []].append(block)
        case nil: break
        }
    }

    public func column(
        for day: Date,
        calendar: Calendar = StudentDashboardEngine.hanuCalendar
    ) -> ScheduleTimelineDayColumn {
        let day = calendar.startOfDay(for: day)
        var allDay = allDayByDay[day] ?? []
        var timed = timedByDay[day] ?? []
        for item in longEvents {
            switch classifyTimelineEvent(
                item, day: day, calendar: calendar,
                minVisualMinutes: minVisualMinutes, minPointVisualMinutes: minPointVisualMinutes
            ) {
            case .allDay(let event): allDay.append(event)
            case .timed(let block): timed.append(block)
            case nil: break
            }
        }
        allDay.sort {
            if $0.event.startDate != $1.event.startDate {
                return $0.event.startDate < $1.event.startDate
            }
            return $0.event.id.uuidString < $1.event.id.uuidString
        }
        return ScheduleTimelineDayColumn(
            day: day, allDayEvents: allDay,
            blocks: ScheduleTimelineEngine.packOverlappingBlocks(timed)
        )
    }

    public func columns(
        for days: [Date],
        calendar: Calendar = StudentDashboardEngine.hanuCalendar
    ) -> [Date: ScheduleTimelineDayColumn] {
        var result: [Date: ScheduleTimelineDayColumn] = [:]
        for day in days {
            let normalized = calendar.startOfDay(for: day)
            result[normalized] = column(for: normalized, calendar: calendar)
        }
        return result
    }
}

public enum TimelineAllDayPayload: Equatable, Sendable {
    case courseEvent(AcademicEventWithCourse)
    case calendarEvent(CalendarAllDayEvent)
}

public struct TimelineAllDaySpanItem: Identifiable, Equatable, Sendable {
    public let id: String
    public let payload: TimelineAllDayPayload
    public let startOffset: Int
    public let endOffset: Int
    public let continuesBefore: Bool
    public let continuesAfter: Bool
    public let lane: Int

    public init(
        id: String,
        payload: TimelineAllDayPayload,
        startOffset: Int,
        endOffset: Int,
        continuesBefore: Bool,
        continuesAfter: Bool,
        lane: Int
    ) {
        self.id = id
        self.payload = payload
        self.startOffset = startOffset
        self.endOffset = endOffset
        self.continuesBefore = continuesBefore
        self.continuesAfter = continuesAfter
        self.lane = lane
    }

    public var columnSpan: Int {
        max(1, endOffset - startOffset + 1)
    }
}

public struct ScheduleTimelineAllDayIndex: Sendable {
    public struct Entry: Sendable, Equatable {
        public let event: CalendarAllDayEvent
        public let startDay: Date
        public let endDay: Date
    }

    public static let empty = ScheduleTimelineAllDayIndex(calendarEvents: [])

    private let entries: [Entry]
    private let prefixMaxEndDay: [Date]

    public init(
        calendarEvents: [CalendarAllDayEvent],
        calendar: Calendar = StudentDashboardEngine.hanuCalendar
    ) {
        let normalized = calendarEvents.map { event in
            let startDay = calendar.startOfDay(for: event.startDate)
            let endDay = max(startDay, calendar.startOfDay(for: event.endDate))
            return Entry(event: event, startDay: startDay, endDay: endDay)
        }
        .sorted { lhs, rhs in
            if lhs.startDay != rhs.startDay {
                return lhs.startDay < rhs.startDay
            }
            if lhs.endDay != rhs.endDay {
                return lhs.endDay < rhs.endDay
            }
            return lhs.event.id.uuidString < rhs.event.id.uuidString
        }

        var maxEnds: [Date] = []
        maxEnds.reserveCapacity(normalized.count)
        var runningMax: Date?
        for entry in normalized {
            if let current = runningMax {
                let nextMax = max(current, entry.endDay)
                runningMax = nextMax
                maxEnds.append(nextMax)
            } else {
                runningMax = entry.endDay
                maxEnds.append(entry.endDay)
            }
        }
        self.entries = normalized
        self.prefixMaxEndDay = maxEnds
    }

    public func overlappingEvents(startDay rangeStart: Date, endDayInclusive rangeEnd: Date) -> [Entry] {
        guard !entries.isEmpty else { return [] }
        let normalizedEnd = max(rangeStart, rangeEnd)

        var low = 0
        var high = entries.count
        while low < high {
            let mid = (low + high) >> 1
            if entries[mid].startDay <= normalizedEnd {
                low = mid + 1
            } else {
                high = mid
            }
        }
        let upperCount = low
        guard upperCount > 0 else { return [] }

        var result: [Entry] = []
        var idx = upperCount - 1
        while idx >= 0 {
            if prefixMaxEndDay[idx] < rangeStart {
                break
            }
            let entry = entries[idx]
            if entry.endDay >= rangeStart {
                result.append(entry)
            }
            idx -= 1
        }
        return result
    }
}

public struct ScheduleTimelineRollingHydrator: Sendable {
    public private(set) var completedOffsets: Set<Int> = []
    public private(set) var partialCursors: [Int: Int] = [:]
    private var pendingQueue: [Int] = []
    private var pendingSet: Set<Int> = []
    private var lastVisibleRange: Range<Int>?

    public init() {}

    public var hasPendingWork: Bool {
        !pendingQueue.isEmpty
    }

    public func isComplete(_ offset: Int) -> Bool {
        completedOffsets.contains(offset)
    }

    public func isRangeComplete(_ range: Range<Int>) -> Bool {
        for offset in range where !completedOffsets.contains(offset) {
            return false
        }
        return true
    }

    public mutating func reset() {
        completedOffsets.removeAll(keepingCapacity: true)
        partialCursors.removeAll(keepingCapacity: true)
        pendingQueue.removeAll(keepingCapacity: true)
        pendingSet.removeAll(keepingCapacity: true)
        lastVisibleRange = nil
    }

    public mutating func shiftOffsets(by delta: Int) {
        guard delta != 0 else { return }
        completedOffsets = Set(completedOffsets.map { $0 + delta })
        var shiftedPartials: [Int: Int] = [:]
        shiftedPartials.reserveCapacity(partialCursors.count)
        for (offset, cursor) in partialCursors {
            shiftedPartials[offset + delta] = cursor
        }
        partialCursors = shiftedPartials
        pendingQueue = pendingQueue.map { $0 + delta }
        pendingSet = Set(pendingQueue)
        if let prev = lastVisibleRange {
            lastVisibleRange = (prev.lowerBound + delta)..<(prev.upperBound + delta)
        }
    }

    public mutating func enqueueViewport(_ visible: Range<Int>, direction: Int, lookahead: Int = 1) {
        guard !visible.isEmpty else { return }
        let safeLookahead = max(0, lookahead)

        var crossedOffsets: [Int] = []
        if let prev = lastVisibleRange {
            if direction >= 0 {
                let start = prev.lowerBound
                let end = visible.upperBound
                if start < end {
                    for offset in start..<end where !visible.contains(offset) {
                        crossedOffsets.append(offset)
                    }
                }
            } else {
                let start = visible.lowerBound
                let end = prev.upperBound
                if start < end {
                    for offset in (start..<end).reversed() where !visible.contains(offset) {
                        crossedOffsets.append(offset)
                    }
                }
            }
        }
        lastVisibleRange = visible

        var lookaheadOffsets: [Int] = []
        if safeLookahead > 0 {
            if direction >= 0 {
                for step in 0..<safeLookahead {
                    lookaheadOffsets.append(visible.upperBound + step)
                }
            } else {
                for step in 1...safeLookahead {
                    lookaheadOffsets.append(visible.lowerBound - step)
                }
            }
        }

        let visibleOrdered: [Int] = direction >= 0 ? Array(visible) : Array(visible.reversed())

        for offset in visibleOrdered.reversed() where !completedOffsets.contains(offset) {
            if pendingSet.contains(offset) {
                pendingQueue.removeAll { $0 == offset }
            } else {
                pendingSet.insert(offset)
            }
            pendingQueue.insert(offset, at: 0)
        }

        for offset in crossedOffsets where !completedOffsets.contains(offset) && !pendingSet.contains(offset) {
            pendingSet.insert(offset)
            pendingQueue.append(offset)
        }

        for offset in lookaheadOffsets where !completedOffsets.contains(offset) && !pendingSet.contains(offset) {
            pendingSet.insert(offset)
            pendingQueue.append(offset)
        }
    }

    public mutating func enqueueRange(_ range: Range<Int>) {
        for offset in range where !completedOffsets.contains(offset) && !pendingSet.contains(offset) {
            pendingSet.insert(offset)
            pendingQueue.append(offset)
        }
    }

    @discardableResult
    public mutating func prune(keeping keepRange: Range<Int>, protectedOffsets: Set<Int> = []) -> Set<Int> {
        var evicted: Set<Int> = []
        for offset in completedOffsets where !keepRange.contains(offset) && !protectedOffsets.contains(offset) {
            evicted.insert(offset)
        }
        for offset in partialCursors.keys where !keepRange.contains(offset) && !protectedOffsets.contains(offset) {
            evicted.insert(offset)
        }
        for offset in pendingSet where !keepRange.contains(offset) && !protectedOffsets.contains(offset) {
            evicted.insert(offset)
        }

        guard !evicted.isEmpty else { return [] }
        completedOffsets.subtract(evicted)
        for offset in evicted {
            partialCursors.removeValue(forKey: offset)
        }
        pendingSet.subtract(evicted)
        pendingQueue.removeAll { evicted.contains($0) }
        return evicted
    }

    public mutating func nextWorkItem() -> (offset: Int, startBlockIndex: Int)? {
        while !pendingQueue.isEmpty {
            let offset = pendingQueue.removeFirst()
            pendingSet.remove(offset)
            if completedOffsets.contains(offset) {
                partialCursors.removeValue(forKey: offset)
                continue
            }
            return (offset, partialCursors[offset] ?? 0)
        }
        return nil
    }

    public mutating func recordProgress(offset: Int, nextBlockIndex: Int, totalBlocks: Int) {
        if nextBlockIndex >= totalBlocks {
            partialCursors.removeValue(forKey: offset)
            completedOffsets.insert(offset)
            if pendingSet.remove(offset) != nil {
                pendingQueue.removeAll { $0 == offset }
            }
        } else {
            partialCursors[offset] = max(0, nextBlockIndex)
            if pendingSet.contains(offset) {
                pendingQueue.removeAll { $0 == offset }
            } else {
                pendingSet.insert(offset)
            }
            pendingQueue.insert(offset, at: 0)
        }
    }
}

public enum ScheduleTimelineEngine {
    private struct AllDaySpanCandidate {
        let id: String
        let payload: TimelineAllDayPayload
        let startOffset: Int
        let endOffset: Int
        let continuesBefore: Bool
        let continuesAfter: Bool
        let priority: Int
        let sortTitle: String
    }

    public static func packAllDaySpans(
        visibleStartDay: Date,
        visibleCount: Int,
        courseAllDayByOffset: [Int: [AcademicEventWithCourse]],
        calendarEvents: [CalendarAllDayEvent],
        calendar: Calendar = StudentDashboardEngine.hanuCalendar
    ) -> [TimelineAllDaySpanItem] {
        let count = max(1, visibleCount)
        let rangeStart = calendar.startOfDay(for: visibleStartDay)
        let rangeEnd = calendar.date(byAdding: .day, value: count - 1, to: rangeStart)
            .map { calendar.startOfDay(for: $0) } ?? rangeStart

        var candidates: [AllDaySpanCandidate] = []
        for event in calendarEvents {
            guard event.overlaps(startDay: rangeStart, endDayInclusive: rangeEnd, calendar: calendar) else { continue }
            let evStart = calendar.startOfDay(for: event.startDate)
            let evEnd = max(evStart, calendar.startOfDay(for: event.endDate))
            if let candidate = makeCalendarAllDayCandidate(
                event: event,
                evStart: evStart,
                evEnd: evEnd,
                rangeStart: rangeStart,
                count: count,
                calendar: calendar
            ) {
                candidates.append(candidate)
            }
        }

        appendCourseAllDayCandidates(
            into: &candidates,
            rangeStart: rangeStart,
            count: count,
            courseAllDayByOffset: courseAllDayByOffset,
            calendar: calendar
        )
        return finalizePackedAllDaySpans(&candidates)
    }

    public static func packAllDaySpans(
        visibleStartDay: Date,
        visibleCount: Int,
        courseAllDayByOffset: [Int: [AcademicEventWithCourse]],
        allDayIndex: ScheduleTimelineAllDayIndex,
        calendar: Calendar = StudentDashboardEngine.hanuCalendar
    ) -> [TimelineAllDaySpanItem] {
        let count = max(1, visibleCount)
        let rangeStart = calendar.startOfDay(for: visibleStartDay)
        let rangeEnd = calendar.date(byAdding: .day, value: count - 1, to: rangeStart)
            .map { calendar.startOfDay(for: $0) } ?? rangeStart

        let entries = allDayIndex.overlappingEvents(startDay: rangeStart, endDayInclusive: rangeEnd)
        var candidates: [AllDaySpanCandidate] = []
        candidates.reserveCapacity(entries.count + courseAllDayByOffset.count)

        for entry in entries {
            if let candidate = makeCalendarAllDayCandidate(
                event: entry.event,
                evStart: entry.startDay,
                evEnd: entry.endDay,
                rangeStart: rangeStart,
                count: count,
                calendar: calendar
            ) {
                candidates.append(candidate)
            }
        }

        appendCourseAllDayCandidates(
            into: &candidates,
            rangeStart: rangeStart,
            count: count,
            courseAllDayByOffset: courseAllDayByOffset,
            calendar: calendar
        )
        return finalizePackedAllDaySpans(&candidates)
    }

    private static func makeCalendarAllDayCandidate(
        event: CalendarAllDayEvent,
        evStart: Date,
        evEnd: Date,
        rangeStart: Date,
        count: Int,
        calendar: Calendar
    ) -> AllDaySpanCandidate? {
        let rawStart = calendar.dateComponents([.day], from: rangeStart, to: evStart).day ?? 0
        let rawEnd = calendar.dateComponents([.day], from: rangeStart, to: evEnd).day ?? rawStart
        let clampedStart = max(0, rawStart)
        let clampedEnd = min(count - 1, rawEnd)
        guard clampedStart <= clampedEnd else { return nil }
        return AllDaySpanCandidate(
            id: "cal-\(event.id.uuidString)",
            payload: .calendarEvent(event),
            startOffset: clampedStart,
            endOffset: clampedEnd,
            continuesBefore: rawStart < 0,
            continuesAfter: rawEnd >= count,
            priority: event.isHoliday ? 0 : 1,
            sortTitle: event.title
        )
    }

    private static func appendCourseAllDayCandidates(
        into candidates: inout [AllDaySpanCandidate],
        rangeStart: Date,
        count: Int,
        courseAllDayByOffset: [Int: [AcademicEventWithCourse]],
        calendar: Calendar
    ) {
        for (offset, events) in courseAllDayByOffset where offset >= 0 && offset < count {
            let day = calendar.date(byAdding: .day, value: offset, to: rangeStart)
                .map { calendar.startOfDay(for: $0) }
                ?? calendar.startOfDay(for: rangeStart.addingTimeInterval(Double(offset) * 86_400))
            let dayStamp = Int(day.timeIntervalSinceReferenceDate)
            for item in events {
                candidates.append(AllDaySpanCandidate(
                    id: "course-\(item.event.id.uuidString)-\(dayStamp)",
                    payload: .courseEvent(item),
                    startOffset: offset,
                    endOffset: offset,
                    continuesBefore: false,
                    continuesAfter: false,
                    priority: 2,
                    sortTitle: item.event.title
                ))
            }
        }
    }

    private static func finalizePackedAllDaySpans(_ candidates: inout [AllDaySpanCandidate]) -> [TimelineAllDaySpanItem] {
        candidates.sort { lhs, rhs in
            if lhs.priority != rhs.priority { return lhs.priority < rhs.priority }
            if lhs.startOffset != rhs.startOffset { return lhs.startOffset < rhs.startOffset }
            let lhsLen = lhs.endOffset - lhs.startOffset
            let rhsLen = rhs.endOffset - rhs.startOffset
            if lhsLen != rhsLen { return lhsLen > rhsLen }
            return lhs.sortTitle.localizedCaseInsensitiveCompare(rhs.sortTitle) == .orderedAscending
        }

        var laneLastEnd: [Int] = []
        var packed: [TimelineAllDaySpanItem] = []
        packed.reserveCapacity(candidates.count)

        for candidate in candidates {
            let assignedLane: Int
            if let existingLane = laneLastEnd.firstIndex(where: { $0 < candidate.startOffset }) {
                laneLastEnd[existingLane] = candidate.endOffset
                assignedLane = existingLane
            } else {
                assignedLane = laneLastEnd.count
                laneLastEnd.append(candidate.endOffset)
            }
            packed.append(TimelineAllDaySpanItem(
                id: candidate.id,
                payload: candidate.payload,
                startOffset: candidate.startOffset,
                endOffset: candidate.endOffset,
                continuesBefore: candidate.continuesBefore,
                continuesAfter: candidate.continuesAfter,
                lane: assignedLane
            ))
        }

        return packed
    }
    public static func listAutoScrollDay(
        sections: [(day: Date, events: [AcademicEventWithCourse])],
        now: Date = .now,
        calendar: Calendar = StudentDashboardEngine.hanuCalendar
    ) -> Date? {
        let today = calendar.startOfDay(for: now)
        let todaySection = sections.first { $0.day == today }
        if let todaySection, todaySection.events.contains(where: {
            isAllDayEvent($0.event, calendar: calendar) || $0.event.effectiveEndDate > now
        }) {
            return todaySection.day
        }
        return sections.first { $0.day > today }?.day ?? todaySection?.day ?? sections.last?.day
    }

    public static func isAllDayEvent(
        _ event: AcademicEvent,
        calendar: Calendar = StudentDashboardEngine.hanuCalendar
    ) -> Bool {
        let startComps = calendar.dateComponents([.hour, .minute], from: event.startDate)
        let startHour = startComps.hour ?? 0
        let startMinute = startComps.minute ?? 0

        guard let endDate = event.endDate else {
            return startHour == 0 && startMinute == 0
        }
        return endDate.timeIntervalSince(event.startDate) >= 20 * 3600
    }

    public static func buildWeekLayout(
        days: [Date],
        events: [AcademicEventWithCourse],
        calendar: Calendar = StudentDashboardEngine.hanuCalendar,
        defaultStartHour: Int = 0,
        defaultEndHour: Int = 24,
        minVisualMinutes: Int = 45,
        minPointVisualMinutes: Int = 30
    ) -> ScheduleTimelineWeekLayout {
        let clampedDefaultStart = max(0, min(23, defaultStartHour))
        let clampedDefaultEnd = max(clampedDefaultStart + 1, min(24, defaultEndHour))
        let normalizedDays = days.map { calendar.startOfDay(for: $0) }
        let index = ScheduleTimelineEventIndex(
            events: events, days: Set(normalizedDays), calendar: calendar,
            minVisualMinutes: minVisualMinutes, minPointVisualMinutes: minPointVisualMinutes
        )
        let columns = normalizedDays.map { index.column(for: $0, calendar: calendar) }
        let blocks = columns.flatMap(\.blocks)
        let minStartMinute = min(clampedDefaultStart * 60, blocks.map(\.startMinute).min() ?? clampedDefaultStart * 60)
        let maxVisualEndMinute = max(clampedDefaultEnd * 60, blocks.map(\.visualEndMinute).max() ?? clampedDefaultEnd * 60)

        let resolvedStartHour = max(0, min(clampedDefaultStart, minStartMinute / 60))
        let roundedEndHour = (maxVisualEndMinute + 59) / 60
        let resolvedEndHour = min(24, max(clampedDefaultEnd, roundedEndHour))

        return ScheduleTimelineWeekLayout(
            startHour: resolvedStartHour,
            endHour: max(resolvedStartHour + 1, resolvedEndHour),
            columns: columns
        )
    }

    fileprivate static func packOverlappingBlocks(_ rawBlocks: [RawTimelineBlock]) -> [ScheduleTimelineBlock] {
        guard !rawBlocks.isEmpty else { return [] }

        let sorted = rawBlocks.sorted { lhs, rhs in
            if lhs.startMinute != rhs.startMinute {
                return lhs.startMinute < rhs.startMinute
            }
            let lhsDuration = lhs.visualEndMinute - lhs.startMinute
            let rhsDuration = rhs.visualEndMinute - rhs.startMinute
            if lhsDuration != rhsDuration {
                return lhsDuration > rhsDuration
            }
            return lhs.event.id.uuidString < rhs.event.id.uuidString
        }

        var clusters: [[RawTimelineBlock]] = []
        var currentCluster: [RawTimelineBlock] = []
        var clusterMaxEnd = 0

        for item in sorted {
            if currentCluster.isEmpty {
                currentCluster = [item]
                clusterMaxEnd = item.visualEndMinute
            } else if item.startMinute < clusterMaxEnd {
                currentCluster.append(item)
                clusterMaxEnd = max(clusterMaxEnd, item.visualEndMinute)
            } else {
                clusters.append(currentCluster)
                currentCluster = [item]
                clusterMaxEnd = item.visualEndMinute
            }
        }
        if !currentCluster.isEmpty {
            clusters.append(currentCluster)
        }

        var result: [ScheduleTimelineBlock] = []
        result.reserveCapacity(sorted.count)

        for cluster in clusters {
            var columnEndMinutes: [Int] = []
            var assigned: [(item: RawTimelineBlock, columnIndex: Int)] = []
            assigned.reserveCapacity(cluster.count)

            for item in cluster {
                if let availableCol = columnEndMinutes.firstIndex(where: { $0 <= item.startMinute }) {
                    columnEndMinutes[availableCol] = item.visualEndMinute
                    assigned.append((item, availableCol))
                } else {
                    let newCol = columnEndMinutes.count
                    columnEndMinutes.append(item.visualEndMinute)
                    assigned.append((item, newCol))
                }
            }

            let totalColumns = max(1, columnEndMinutes.count)
            for entry in assigned {
                result.append(
                    ScheduleTimelineBlock(
                        day: entry.item.day,
                        event: entry.item.event,
                        startMinute: entry.item.startMinute,
                        endMinute: entry.item.endMinute,
                        visualEndMinute: entry.item.visualEndMinute,
                        columnIndex: entry.columnIndex,
                        columnCount: totalColumns,
                        isPointInTime: entry.item.isPointInTime,
                        timeRangeText: entry.item.timeRangeText
                    )
                )
            }
        }

        return result
    }

    public static func packOverlappingBlocks(
        _ rawBlocks: [(event: AcademicEventWithCourse, startMinute: Int, endMinute: Int, visualEndMinute: Int)]
    ) -> [ScheduleTimelineBlock] {
        packOverlappingBlocks(
            rawBlocks.map {
                RawTimelineBlock(
                    day: $0.event.event.startDate,
                    event: $0.event,
                    startMinute: $0.startMinute,
                    endMinute: $0.endMinute,
                    visualEndMinute: $0.visualEndMinute,
                    isPointInTime: $0.endMinute <= $0.startMinute,
                    timeRangeText: ScheduleTimelineEngine.formattedClockTimeRange(for: $0.event.event)
                )
            }
        )
    }

    public static func snappedMinute(
        yOffset: Double,
        hourHeight: Double,
        startHour: Int,
        endHour: Int,
        snapMinutes: Int = 15,
        rounding: FloatingPointRoundingRule = .toNearestOrAwayFromZero
    ) -> Int {
        let safeHourHeight = max(1, hourHeight)
        let safeSnap = max(1, snapMinutes)
        let clampedStartHour = max(0, min(23, startHour))
        let clampedEndHour = max(clampedStartHour + 1, min(24, endHour))
        let minMinute = clampedStartHour * 60
        let maxMinute = min(1440, clampedEndHour * 60)

        let deltaMinutes = (yOffset / safeHourHeight) * 60.0
        let rawMinutes = Double(minMinute) + deltaMinutes
        let snapped = Int((rawMinutes / Double(safeSnap)).rounded(rounding)) * safeSnap
        return max(minMinute, min(maxMinute, snapped))
    }

    public static func dragRangeMinutes(
        anchorMinute: Int,
        currentMinute: Int,
        minDurationMinutes: Int = 15,
        startHour: Int,
        endHour: Int
    ) -> (start: Int, end: Int) {
        let safeMinDuration = max(1, minDurationMinutes)
        let minBound = max(0, min(23, startHour)) * 60
        let maxBound = min(1440, max(minBound + safeMinDuration, endHour * 60))
        let clampedAnchor = max(minBound, min(maxBound, anchorMinute))
        let clampedCurrent = max(minBound, min(maxBound, currentMinute))

        var lower = min(clampedAnchor, clampedCurrent)
        var upper = max(clampedAnchor, clampedCurrent)
        if upper - lower < safeMinDuration {
            if clampedCurrent < clampedAnchor {
                lower = max(minBound, upper - safeMinDuration)
                if upper - lower < safeMinDuration {
                    upper = min(maxBound, lower + safeMinDuration)
                }
            } else {
                upper = min(maxBound, lower + safeMinDuration)
                if upper - lower < safeMinDuration {
                    lower = max(minBound, upper - safeMinDuration)
                }
            }
        }
        return (lower, upper)
    }

    public static func dateForTap(
        yOffset: Double,
        hourHeight: Double,
        startHour: Int,
        endHour: Int,
        day: Date,
        snapMinutes: Int = 30,
        calendar: Calendar = StudentDashboardEngine.hanuCalendar
    ) -> Date {
        let safeHourHeight = max(1, hourHeight)
        let safeSnap = max(1, snapMinutes)
        let clampedStartHour = max(0, min(23, startHour))
        let clampedEndHour = max(clampedStartHour + 1, min(24, endHour))

        let minMinute = clampedStartHour * 60
        let maxMinute = min(1439, max(minMinute, clampedEndHour * 60 - safeSnap))

        let deltaMinutes = (max(0, yOffset) / safeHourHeight) * 60.0
        let rawMinutes = Double(minMinute) + deltaMinutes
        let snapped = Int(floor(rawMinutes / Double(safeSnap))) * safeSnap
        let finalMinutes = max(minMinute, min(maxMinute, snapped))

        let hour = finalMinutes / 60
        let minute = finalMinutes % 60
        let dayStart = calendar.startOfDay(for: day)
        return calendar.date(bySettingHour: hour, minute: minute, second: 0, of: dayStart) ?? dayStart
    }

    public static func currentTimeMinutes(
        now: Date = .now,
        startHour: Int,
        endHour: Int,
        calendar: Calendar = StudentDashboardEngine.hanuCalendar
    ) -> Double? {
        let comps = calendar.dateComponents([.hour, .minute, .second], from: now)
        let total = Double((comps.hour ?? 0) * 60 + (comps.minute ?? 0)) + Double(comps.second ?? 0) / 60.0
        let minBound = Double(max(0, startHour) * 60)
        let maxBound = Double(min(24, endHour) * 60)
        guard total >= minBound && total <= maxBound else { return nil }
        return total
    }

    public static func rollingDays(
        startingAt startDate: Date,
        count: Int,
        calendar: Calendar = StudentDashboardEngine.hanuCalendar
    ) -> [Date] {
        let safeCount = max(1, count)
        let anchor = calendar.startOfDay(for: startDate)
        return (0..<safeCount).compactMap { calendar.date(byAdding: .day, value: $0, to: anchor) }
    }

    public static func bufferedDays(
        visibleStart: Date,
        visibleCount: Int,
        bufferDaysEachSide: Int = 7,
        calendar: Calendar = StudentDashboardEngine.hanuCalendar
    ) -> [Date] {
        let safeVisible = max(1, visibleCount)
        let safeBuffer = max(0, bufferDaysEachSide)
        let normalizedStart = calendar.startOfDay(for: visibleStart)
        guard let bufferStart = calendar.date(byAdding: .day, value: -safeBuffer, to: normalizedStart) else {
            return rollingDays(startingAt: normalizedStart, count: safeVisible, calendar: calendar)
        }
        return rollingDays(startingAt: bufferStart, count: safeVisible + safeBuffer * 2, calendar: calendar)
    }

    public static func clampedDayShift(
        projectedDays: Double,
        maxDays: Int = 7,
        snapThreshold: Double = 0.22,
        velocityHint: Double = 0
    ) -> Int {
        let safeMax = max(1, maxDays)
        let effectiveHint = abs(projectedDays) > 1e-6 ? projectedDays : velocityHint
        if abs(projectedDays) < snapThreshold && abs(velocityHint) < 1.0 {
            return 0
        }
        if abs(projectedDays) < 1.0 {
            let sign = effectiveHint >= 0 ? 1 : -1
            return sign
        }
        let rounded = Int(projectedDays.rounded())
        return max(-safeMax, min(safeMax, rounded))
    }

    public static func projectedUnboundedDayOffset(
        startOffset: Double,
        currentOffset: Double,
        projectedOffset: Double,
        snapThreshold: Double = 0.22,
        velocityHint: Double = 0
    ) -> Int {
        let delta = projectedOffset - startOffset
        if abs(delta) < snapThreshold && abs(velocityHint) < 1.0 {
            return Int(startOffset.rounded())
        }
        if abs(delta) < 1.0 {
            let direction = abs(delta) > 1e-6 ? delta : velocityHint
            return Int(startOffset.rounded()) + (direction >= 0 ? 1 : -1)
        }
        return Int(projectedOffset.rounded())
    }

    public static func cardMetrics(
        blockHeight: Double,
        blockWidth: Double = 120,
        hasRoom: Bool,
        hasAlias: Bool = false,
        style: ScheduleTimelineCardStyle
    ) -> ScheduleTimelineCardMetrics {
        let safeHeight = max(0, blockHeight)
        let safeWidth = max(0, blockWidth)
        let titleFontSize: Double
        let metaFontSize: Double
        let titleLineHeight: Double
        let metaLineHeight: Double
        let verticalPadding: Double
        let horizontalPadding: Double
        let spacing: Double
        let showTime: Bool
        let showRoom: Bool
        let inlineRoomWithTime: Bool
        let showCourseTag: Bool
        let titleMode: ScheduleTimelineTitleMode

        switch style {
        case .ios:
            if safeHeight < 48 {
                titleFontSize = 10
                titleLineHeight = 12
                metaFontSize = 9
                metaLineHeight = 11
                verticalPadding = 2
                horizontalPadding = 4
                spacing = 1
            } else if safeHeight < 86 {
                titleFontSize = 11
                titleLineHeight = 13.2
                metaFontSize = 9.5
                metaLineHeight = 11.5
                verticalPadding = 3
                horizontalPadding = 4.5
                spacing = 1
            } else {
                titleFontSize = 11.5
                titleLineHeight = 14
                metaFontSize = 10
                metaLineHeight = 12
                verticalPadding = 4
                horizontalPadding = 5
                spacing = 1.5
            }
            showTime = safeHeight >= 28
            showRoom = hasRoom && (safeHeight >= 52 || (safeWidth >= 160 && safeHeight >= 28))
            inlineRoomWithTime = showRoom && safeWidth >= 160
            showCourseTag = false
            if !hasAlias {
                titleMode = .fullTitle
            } else if safeWidth < 68 || safeHeight < 28 {
                titleMode = .aliasOnly
            } else if safeWidth >= 160 || safeHeight >= 76 {
                titleMode = .fullTitle
            } else {
                titleMode = .aliasWithCompact
            }
        case .macos:
            if safeHeight < 48 {
                titleFontSize = 9.5
                titleLineHeight = 11
                metaFontSize = 8.5
                metaLineHeight = 9.5
                verticalPadding = 1.5
                horizontalPadding = 5
                spacing = 0.5
            } else if safeHeight < 86 {
                titleFontSize = 10
                titleLineHeight = 12
                metaFontSize = 9
                metaLineHeight = 10.5
                verticalPadding = 2.5
                horizontalPadding = 6
                spacing = 1
            } else {
                titleFontSize = 10.5
                titleLineHeight = 13
                metaFontSize = 9.5
                metaLineHeight = 11.5
                verticalPadding = 3.5
                horizontalPadding = 6
                spacing = 1.5
            }
            showTime = safeHeight >= 24
            showRoom = hasRoom && safeHeight >= 46
            inlineRoomWithTime = false
            showCourseTag = false
            titleMode = hasAlias ? .aliasWithCompact : .fullTitle
        }

        let extraLines = (showTime ? 1 : 0) + (((showRoom && !inlineRoomWithTime) || showCourseTag) ? 1 : 0)
        let reservedMetaHeight = Double(extraLines) * (metaLineHeight + spacing)
        let remainingHeight = safeHeight - verticalPadding * 2 - reservedMetaHeight
        let titleLineLimit = min(6, max(1, Int(floor(remainingHeight / titleLineHeight))))

        return ScheduleTimelineCardMetrics(
            titleFontSize: titleFontSize,
            metaFontSize: metaFontSize,
            titleLineHeight: titleLineHeight,
            metaLineHeight: metaLineHeight,
            verticalPadding: verticalPadding,
            horizontalPadding: horizontalPadding,
            spacing: spacing,
            showTime: showTime,
            showRoom: showRoom,
            inlineRoomWithTime: inlineRoomWithTime,
            showCourseTag: showCourseTag,
            titleMode: titleMode,
            titleLineLimit: titleLineLimit
        )
    }

    public static func minimumHourHeight(
        viewportHeight: Double,
        totalHours: Int,
        gridTopInset: Double,
        gridBottomInset: Double,
        floorHourHeight: Double = 16,
        maxHourHeight: Double = 58,
        fallbackHourHeight: Double = 32
    ) -> Double {
        guard viewportHeight > 0, totalHours > 0 else { return fallbackHourHeight }
        let availableHeight = viewportHeight - gridTopInset - gridBottomInset
        guard availableHeight > 0 else { return floorHourHeight }
        let fitHeight = availableHeight / Double(totalHours)
        return min(maxHourHeight, max(floorHourHeight, fitHeight))
    }

    public static func anchoredZoomOffset(
        currentOffsetY: Double,
        anchorViewportY: Double,
        gridTopInset: Double,
        oldHourHeight: Double,
        newHourHeight: Double,
        contentHeight: Double,
        viewportHeight: Double,
        topContentInset: Double = 0,
        bottomContentInset: Double = 0
    ) -> Double {
        let safeOld = max(1, oldHourHeight)
        let safeNew = max(1, newHourHeight)
        let anchorHour = (currentOffsetY + anchorViewportY - gridTopInset) / safeOld
        let rawOffsetY = gridTopInset + anchorHour * safeNew - anchorViewportY
        let minOffsetY = -topContentInset
        let maxOffsetY = max(minOffsetY, contentHeight - viewportHeight + bottomContentInset)
        return max(minOffsetY, min(maxOffsetY, rawOffsetY))
    }

    public static func initialScrollOffsetY(
        layout: ScheduleTimelineWeekLayout,
        hourHeight: Double,
        gridTopInset: Double,
        containsToday: Bool,
        now: Date = .now,
        calendar: Calendar = StudentDashboardEngine.hanuCalendar
    ) -> Double {
        let safeHourHeight = max(1, hourHeight)
        let startMinute = layout.startHour * 60
        let maxTargetMinute = max(startMinute, (layout.endHour - 4) * 60)

        let targetMinute: Int
        if containsToday {
            let comps = calendar.dateComponents([.hour, .minute], from: now)
            let nowMinute = (comps.hour ?? 7) * 60 + (comps.minute ?? 0)
            targetMinute = max(startMinute, min(maxTargetMinute, nowMinute - 60))
        } else {
            targetMinute = max(startMinute, min(maxTargetMinute, 7 * 60))
        }

        return max(0, gridTopInset + Double(targetMinute - startMinute) / 60.0 * safeHourHeight - 12.0)
    }

    public static func shouldHideHourLabel(
        hour: Int,
        currentMinutes: Double?,
        hourHeight: Double,
        minClearancePt: Double = 14
    ) -> Bool {
        guard let currentMinutes else { return false }
        let safeHourHeight = max(1, hourHeight)
        let deltaPt = abs((Double(hour * 60) - currentMinutes) / 60.0 * safeHourHeight)
        return deltaPt < minClearancePt
    }

    public static func formattedClockTime(
        _ date: Date,
        calendar: Calendar = StudentDashboardEngine.hanuCalendar
    ) -> String {
        let comps = calendar.dateComponents([.hour, .minute], from: date)
        return String(format: "%02d:%02d", comps.hour ?? 0, comps.minute ?? 0)
    }

    public static func formattedClockTimeRange(
        for event: AcademicEvent,
        calendar: Calendar = StudentDashboardEngine.hanuCalendar
    ) -> String {
        let start = formattedClockTime(event.startDate, calendar: calendar)
        if let end = event.endDate, end > event.startDate {
            return "\(start)–\(formattedClockTime(end, calendar: calendar))"
        }
        return start
    }

    public static func dayShiftStep(
        magnitude: Double,
        direction: Int,
        fastThreshold: Double,
        maxDays: Int = 7
    ) -> Int {
        guard direction != 0, magnitude > 0 else { return 0 }
        let sign = direction > 0 ? 1 : -1
        let clampedMax = max(1, maxDays)
        let safeThreshold = max(1, fastThreshold)
        if magnitude >= safeThreshold {
            return sign * clampedMax
        }
        return sign * 1
    }
}
