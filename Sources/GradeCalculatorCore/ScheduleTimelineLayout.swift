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

    public init(
        day: Date = Date(timeIntervalSinceReferenceDate: 0),
        event: AcademicEventWithCourse,
        startMinute: Int,
        endMinute: Int,
        visualEndMinute: Int,
        columnIndex: Int,
        columnCount: Int,
        isPointInTime: Bool = false
    ) {
        self.day = day
        self.event = event
        self.startMinute = startMinute
        self.endMinute = endMinute
        self.visualEndMinute = visualEndMinute
        self.columnIndex = columnIndex
        self.columnCount = max(1, columnCount)
        self.isPointInTime = isPointInTime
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

public enum ScheduleTimelineEngine {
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
        let safeMinVisual = max(15, minVisualMinutes)
        let safePointVisual = max(15, minPointVisualMinutes)

        var allDayByDay: [Date: [AcademicEventWithCourse]] = [:]
        var timedByDay: [Date: [RawTimelineBlock]] = [:]
        let normalizedDays = days.map { calendar.startOfDay(for: $0) }
        let requestedDaySet = Set(normalizedDays)

        var minStartMinute = clampedDefaultStart * 60
        var maxVisualEndMinute = clampedDefaultEnd * 60

        if let earliestDay = normalizedDays.min(),
           let latestDay = normalizedDays.max(),
           let rangeExclusiveEnd = calendar.date(byAdding: .day, value: 1, to: latestDay) {
            for item in events {
                let startDay = calendar.startOfDay(for: item.event.startDate)
                let allDay = isAllDayEvent(item.event, calendar: calendar)

                guard let endDate = item.event.endDate, endDate > item.event.startDate else {
                    guard requestedDaySet.contains(startDay) else { continue }
                    if allDay {
                        allDayByDay[startDay, default: []].append(item)
                    } else {
                        let startComps = calendar.dateComponents([.hour, .minute], from: item.event.startDate)
                        let startMin = max(0, min(1439, (startComps.hour ?? 0) * 60 + (startComps.minute ?? 0)))
                        let visualEnd = min(1440, startMin + safePointVisual)
                        minStartMinute = min(minStartMinute, startMin)
                        maxVisualEndMinute = max(maxVisualEndMinute, visualEnd)
                        timedByDay[startDay, default: []].append(
                            RawTimelineBlock(
                                day: startDay,
                                event: item,
                                startMinute: startMin,
                                endMinute: startMin,
                                visualEndMinute: visualEnd,
                                isPointInTime: true
                            )
                        )
                    }
                    continue
                }

                guard endDate > earliestDay, item.event.startDate < rangeExclusiveEnd else { continue }

                var cursorDay = max(startDay, earliestDay)
                while cursorDay < endDate && cursorDay < rangeExclusiveEnd {
                    let nextDay = calendar.date(byAdding: .day, value: 1, to: cursorDay)
                        ?? cursorDay.addingTimeInterval(86_400)
                    if requestedDaySet.contains(cursorDay) {
                        if allDay {
                            allDayByDay[cursorDay, default: []].append(item)
                        } else {
                            let segStart = max(item.event.startDate, cursorDay)
                            let segEnd = min(endDate, nextDay)
                            let startMin: Int
                            if segStart <= cursorDay {
                                startMin = 0
                            } else {
                                let comps = calendar.dateComponents([.hour, .minute], from: segStart)
                                startMin = max(0, min(1439, (comps.hour ?? 0) * 60 + (comps.minute ?? 0)))
                            }

                            let rawEndMin: Int
                            if segEnd >= nextDay {
                                rawEndMin = 1440
                            } else {
                                let comps = calendar.dateComponents([.hour, .minute], from: segEnd)
                                rawEndMin = max(startMin, min(1440, (comps.hour ?? 0) * 60 + (comps.minute ?? 0)))
                            }

                            let visualEnd = min(1440, max(rawEndMin, startMin + safeMinVisual))
                            minStartMinute = min(minStartMinute, startMin)
                            maxVisualEndMinute = max(maxVisualEndMinute, visualEnd)
                            timedByDay[cursorDay, default: []].append(
                                RawTimelineBlock(
                                    day: cursorDay,
                                    event: item,
                                    startMinute: startMin,
                                    endMinute: rawEndMin,
                                    visualEndMinute: visualEnd,
                                    isPointInTime: false
                                )
                            )
                        }
                    }
                    cursorDay = nextDay
                }
            }
        }

        var columns: [ScheduleTimelineDayColumn] = []
        columns.reserveCapacity(normalizedDays.count)

        for dayStart in normalizedDays {
            let sortedAllDay = (allDayByDay[dayStart] ?? []).sorted { lhs, rhs in
                if lhs.event.startDate != rhs.event.startDate {
                    return lhs.event.startDate < rhs.event.startDate
                }
                return lhs.event.id.uuidString < rhs.event.id.uuidString
            }
            let packedBlocks = packOverlappingBlocks(timedByDay[dayStart] ?? [])
            columns.append(ScheduleTimelineDayColumn(day: dayStart, allDayEvents: sortedAllDay, blocks: packedBlocks))
        }

        let resolvedStartHour = max(0, min(clampedDefaultStart, minStartMinute / 60))
        let roundedEndHour = (maxVisualEndMinute + 59) / 60
        let resolvedEndHour = min(24, max(clampedDefaultEnd, roundedEndHour))

        return ScheduleTimelineWeekLayout(
            startHour: resolvedStartHour,
            endHour: max(resolvedStartHour + 1, resolvedEndHour),
            columns: columns
        )
    }

    private struct RawTimelineBlock {
        let day: Date
        let event: AcademicEventWithCourse
        let startMinute: Int
        let endMinute: Int
        let visualEndMinute: Int
        let isPointInTime: Bool
    }

    private static func packOverlappingBlocks(_ rawBlocks: [RawTimelineBlock]) -> [ScheduleTimelineBlock] {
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
                        isPointInTime: entry.item.isPointInTime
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
                    isPointInTime: $0.endMinute <= $0.startMinute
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
