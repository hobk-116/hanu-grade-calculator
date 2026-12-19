import Foundation
import Testing
@testable import GradeCalculatorCore

struct ScheduleTimelineLayoutTests {
    private let calendar = StudentDashboardEngine.hanuCalendar
    private let semID = UUID()
    private let courseID = UUID()

    private func makeDate(year: Int = 2026, month: Int = 12, day: Int = 14, hour: Int = 0, minute: Int = 0) -> Date {
        var comps = DateComponents()
        comps.timeZone = calendar.timeZone
        comps.year = year
        comps.month = month
        comps.day = day
        comps.hour = hour
        comps.minute = minute
        comps.second = 0
        return calendar.date(from: comps)!
    }

    private func makeEvent(
        title: String,
        kind: AcademicEventKind = .lecture,
        start: Date,
        end: Date? = nil
    ) -> AcademicEventWithCourse {
        AcademicEventWithCourse(
            semesterID: semID,
            semesterName: "HK1",
            courseID: courseID,
            courseName: "Computer Network",
            courseAlias: "CN",
            courseCode: "IT101",
            defaultRoom: "301C",
            defaultShiftCode: "Ca 2",
            event: AcademicEvent(
                title: title,
                kind: kind,
                startDate: start,
                endDate: end
            )
        )
    }

    @Test func listAutoScrollPrecedence() {
        let today = makeDate(day: 14)
        let now = makeDate(day: 14, hour: 12)
        let tomorrow = makeDate(day: 15)
        let yesterday = makeDate(day: 13)
        let upcoming = makeEvent(title: "Upcoming", start: makeDate(day: 14, hour: 13))
        let ongoing = makeEvent(title: "Ongoing", start: makeDate(day: 14, hour: 11), end: makeDate(day: 14, hour: 13))
        let allDay = makeEvent(title: "All day", start: today)
        let ended = makeEvent(title: "Ended", start: makeDate(day: 14, hour: 10), end: now)
        func target(_ sections: [(day: Date, events: [AcademicEventWithCourse])]) -> Date? {
            ScheduleTimelineEngine.listAutoScrollDay(sections: sections, now: now, calendar: calendar)
        }
        #expect(target([]) == nil)
        #expect(target([(today, [upcoming]), (tomorrow, [])]) == today)
        #expect(target([(today, [ongoing]), (tomorrow, [])]) == today)
        #expect(target([(today, [allDay]), (tomorrow, [])]) == today)
        #expect(target([(today, [ended]), (tomorrow, [])]) == tomorrow)
        #expect(target([(today, [ended])]) == today)
        #expect(target([(yesterday, []), (tomorrow, [])]) == tomorrow)
        #expect(target([(yesterday, [])]) == yesterday)
    }

    @Test func allDayAndPointInTimeClassification() throws {
        let day = makeDate(day: 14)
        let deadlineMidnight = makeEvent(title: "Midnight Deadline", kind: .deadline, start: makeDate(day: 14, hour: 0, minute: 0), end: nil)
        let multiHour = makeEvent(title: "Workshop", kind: .lecture, start: makeDate(day: 14, hour: 1, minute: 0), end: makeDate(day: 14, hour: 22, minute: 0))
        let deadlineTimed = makeEvent(title: "5PM Deadline", kind: .deadline, start: makeDate(day: 14, hour: 17, minute: 28), end: nil)
        let overnight = makeEvent(title: "Late Lab", kind: .tutorial, start: makeDate(day: 14, hour: 22, minute: 0), end: makeDate(day: 15, hour: 1, minute: 0))

        let layout = ScheduleTimelineEngine.buildWeekLayout(
            days: [day],
            events: [deadlineMidnight, multiHour, deadlineTimed, overnight],
            calendar: calendar
        )

        #expect(layout.columns.count == 1)
        let col = try #require(layout.columns.first)
        #expect(col.allDayEvents.map(\.event.title) == ["Midnight Deadline", "Workshop"])
        #expect(col.blocks.count == 2)
        #expect(layout.hasAnyAllDayEvents)

        let timedBlock = try #require(col.blocks.first { $0.event.event.title == "5PM Deadline" })
        #expect(timedBlock.isPointInTime)
        #expect(timedBlock.startMinute == 17 * 60 + 28)
        #expect(timedBlock.endMinute == 17 * 60 + 28)
        #expect(timedBlock.visualEndMinute == 17 * 60 + 58)

        let overnightBlock = try #require(col.blocks.first { $0.event.event.title == "Late Lab" })
        #expect(overnightBlock.isPointInTime == false)
        #expect(overnightBlock.startMinute == 22 * 60)
        #expect(overnightBlock.endMinute == 1440)
        #expect(overnightBlock.visualEndMinute == 1440)
        #expect(layout.endHour == 24)
    }

    @Test func hourBoundsCoverFullDayByDefault() {
        let day = makeDate(day: 14)
        let normal = makeEvent(title: "Morning", start: makeDate(day: 14, hour: 7, minute: 10), end: makeDate(day: 14, hour: 9, minute: 15))
        let normalLayout = ScheduleTimelineEngine.buildWeekLayout(days: [day], events: [normal], calendar: calendar)
        #expect(normalLayout.startHour == 0)
        #expect(normalLayout.endHour == 24)

        let early = makeEvent(title: "Early", start: makeDate(day: 14, hour: 4, minute: 15), end: makeDate(day: 14, hour: 5, minute: 30))
        let late = makeEvent(title: "Late", start: makeDate(day: 14, hour: 22, minute: 45), end: makeDate(day: 14, hour: 23, minute: 30))
        let expandedLayout = ScheduleTimelineEngine.buildWeekLayout(days: [day], events: [early, late], calendar: calendar)
        #expect(expandedLayout.startHour == 0)
        #expect(expandedLayout.endHour == 24)
    }

    @Test func overlapPackingClustersIndependently() throws {
        let day = makeDate(day: 14)
        let a = makeEvent(title: "A", start: makeDate(day: 14, hour: 7, minute: 10), end: makeDate(day: 14, hour: 9, minute: 15))
        let b = makeEvent(title: "B", start: makeDate(day: 14, hour: 8, minute: 0), end: makeDate(day: 14, hour: 10, minute: 0))
        let c = makeEvent(title: "C", start: makeDate(day: 14, hour: 9, minute: 30), end: makeDate(day: 14, hour: 11, minute: 0))
        let soloAfternoon = makeEvent(title: "Solo", start: makeDate(day: 14, hour: 14, minute: 0), end: makeDate(day: 14, hour: 16, minute: 0))

        let layout = ScheduleTimelineEngine.buildWeekLayout(
            days: [day],
            events: [a, b, c, soloAfternoon],
            calendar: calendar
        )
        let blocks = try #require(layout.columns.first?.blocks)
        let blockA = try #require(blocks.first { $0.event.event.title == "A" })
        let blockB = try #require(blocks.first { $0.event.event.title == "B" })
        let blockC = try #require(blocks.first { $0.event.event.title == "C" })
        let blockSolo = try #require(blocks.first { $0.event.event.title == "Solo" })

        #expect(blockA.columnCount == 2)
        #expect(blockB.columnCount == 2)
        #expect(blockC.columnCount == 2)
        #expect(blockA.columnIndex == 0)
        #expect(blockB.columnIndex == 1)
        #expect(blockC.columnIndex == 0)
        #expect(blockSolo.columnCount == 1)
        #expect(blockSolo.columnIndex == 0)
    }

    @Test func tapDateAndCurrentTimeHelpers() {
        let day = makeDate(day: 14)

        let topTap = ScheduleTimelineEngine.dateForTap(
            yOffset: -20,
            hourHeight: 60,
            startHour: 5,
            endHour: 23,
            day: day,
            calendar: calendar
        )
        #expect(calendar.component(.hour, from: topTap) == 5)
        #expect(calendar.component(.minute, from: topTap) == 0)

        let midTap = ScheduleTimelineEngine.dateForTap(
            yOffset: 60 * 5 + 40,
            hourHeight: 60,
            startHour: 5,
            endHour: 23,
            day: day,
            calendar: calendar
        )
        #expect(calendar.component(.hour, from: midTap) == 10)
        #expect(calendar.component(.minute, from: midTap) == 30)

        let bottomTap = ScheduleTimelineEngine.dateForTap(
            yOffset: 60 * 25,
            hourHeight: 60,
            startHour: 5,
            endHour: 23,
            day: day,
            calendar: calendar
        )
        #expect(calendar.component(.hour, from: bottomTap) == 22)
        #expect(calendar.component(.minute, from: bottomTap) == 30)

        let inRange = ScheduleTimelineEngine.currentTimeMinutes(
            now: makeDate(day: 14, hour: 15, minute: 30),
            startHour: 5,
            endHour: 23,
            calendar: calendar
        )
        #expect(inRange == Double(15 * 60 + 30))

        let outOfRange = ScheduleTimelineEngine.currentTimeMinutes(
            now: makeDate(day: 14, hour: 3, minute: 0),
            startHour: 5,
            endHour: 23,
            calendar: calendar
        )
        #expect(outOfRange == nil)
    }

    @Test(arguments: [1, 3, 7])
    func bufferedDaysCountsAndAlignment(visibleCount: Int) {
        let start = makeDate(day: 17)
        let buffer = ScheduleTimelineEngine.bufferedDays(
            visibleStart: start,
            visibleCount: visibleCount,
            bufferDaysEachSide: 7,
            calendar: calendar
        )
        #expect(buffer.count == visibleCount + 14)
        #expect(calendar.isDate(buffer[7], inSameDayAs: start))
    }

    @Test(arguments: [
        (0.10, 0.0, 0),
        (0.35, 0.0, 1),
        (-0.35, 0.0, -1),
        (0.10, 1.5, 1),
        (3.6, 0.0, 4),
        (11.2, 0.0, 7),
        (-9.4, 0.0, -7)
    ])
    func clampedDayShiftSteps(projected: Double, velocityHint: Double, expected: Int) {
        let result = ScheduleTimelineEngine.clampedDayShift(
            projectedDays: projected,
            maxDays: 7,
            snapThreshold: 0.22,
            velocityHint: velocityHint
        )
        #expect(result == expected)
    }

    @Test func anchoredZoomPreservesHourUnderPointer() {
        let oldHeight = 58.0
        let newHeight = 92.0
        let topInset = 12.0
        let currentOffset = 280.0
        let pointerY = 190.0
        let hourBefore = (currentOffset + pointerY - topInset) / oldHeight

        let adjusted = ScheduleTimelineEngine.anchoredZoomOffset(
            currentOffsetY: currentOffset,
            anchorViewportY: pointerY,
            gridTopInset: topInset,
            oldHourHeight: oldHeight,
            newHourHeight: newHeight,
            contentHeight: 18 * newHeight + 30,
            viewportHeight: 500
        )
        let hourAfter = (adjusted + pointerY - topInset) / newHeight
        #expect(abs(hourAfter - hourBefore) < 1e-6)

        let clampedTop = ScheduleTimelineEngine.anchoredZoomOffset(
            currentOffsetY: 0,
            anchorViewportY: 100,
            gridTopInset: topInset,
            oldHourHeight: 90,
            newHourHeight: 40,
            contentHeight: 18 * 40 + 30,
            viewportHeight: 500
        )
        #expect(clampedTop == 0)
    }

    @Test func minimumHourHeightFitsViewportWithInsets() {
        let fitMac = ScheduleTimelineEngine.minimumHourHeight(
            viewportHeight: 620,
            totalHours: 24,
            gridTopInset: 12,
            gridBottomInset: 24
        )
        #expect(abs(fitMac - (584.0 / 24.0)) < 1e-6)

        let fitSmallIOS = ScheduleTimelineEngine.minimumHourHeight(
            viewportHeight: 350,
            totalHours: 24,
            gridTopInset: 12,
            gridBottomInset: 24,
            floorHourHeight: 16
        )
        #expect(fitSmallIOS == 16)

        let fitTall = ScheduleTimelineEngine.minimumHourHeight(
            viewportHeight: 2000,
            totalHours: 24,
            gridTopInset: 12,
            gridBottomInset: 24,
            maxHourHeight: 58
        )
        #expect(fitTall == 58)

        let fallback = ScheduleTimelineEngine.minimumHourHeight(
            viewportHeight: 0,
            totalHours: 24,
            gridTopInset: 12,
            gridBottomInset: 24,
            fallbackHourHeight: 32
        )
        #expect(fallback == 32)
    }

    @Test func cardMetricsAdaptsLinesWithoutOverflow() {
        let tinyIOS = ScheduleTimelineEngine.cardMetrics(blockHeight: 24, blockWidth: 105, hasRoom: true, hasAlias: true, style: .ios)
        #expect(tinyIOS.showTime == false)
        #expect(tinyIOS.showRoom == false)
        #expect(tinyIOS.titleMode == .aliasOnly)
        #expect(tinyIOS.titleLineLimit == 1)

        let overlapIOS = ScheduleTimelineEngine.cardMetrics(blockHeight: 42, blockWidth: 52, hasRoom: false, hasAlias: true, style: .ios)
        #expect(overlapIOS.titleMode == .aliasOnly)

        let compactIOS = ScheduleTimelineEngine.cardMetrics(blockHeight: 42, blockWidth: 105, hasRoom: false, hasAlias: true, style: .ios)
        #expect(compactIOS.showTime == true)
        #expect(compactIOS.titleMode == .aliasWithCompact)
        #expect(compactIOS.titleLineLimit == 2)

        let midIOSNoRoom = ScheduleTimelineEngine.cardMetrics(blockHeight: 70, blockWidth: 105, hasRoom: false, hasAlias: true, style: .ios)
        #expect(midIOSNoRoom.showTime == true)
        #expect(midIOSNoRoom.showRoom == false)
        #expect(midIOSNoRoom.titleMode == .aliasWithCompact)
        #expect(midIOSNoRoom.titleLineLimit == 3)

        let midIOSWithRoom = ScheduleTimelineEngine.cardMetrics(blockHeight: 70, blockWidth: 105, hasRoom: true, hasAlias: true, style: .ios)
        #expect(midIOSWithRoom.showRoom == true)
        #expect(midIOSWithRoom.inlineRoomWithTime == false)
        #expect(midIOSWithRoom.titleLineLimit == 2)

        let expandedHeightIOS = ScheduleTimelineEngine.cardMetrics(blockHeight: 80, blockWidth: 105, hasRoom: true, hasAlias: true, style: .ios)
        #expect(expandedHeightIOS.titleMode == .fullTitle)

        let wideOneDayIOS = ScheduleTimelineEngine.cardMetrics(blockHeight: 42, blockWidth: 330, hasRoom: true, hasAlias: true, style: .ios)
        #expect(wideOneDayIOS.titleMode == .fullTitle)
        #expect(wideOneDayIOS.showRoom == true)
        #expect(wideOneDayIOS.inlineRoomWithTime == true)

        let compactTitleItem = makeEvent(
            title: "Computer Network (lecture 02)",
            start: makeDate(day: 14, hour: 7, minute: 10),
            end: makeDate(day: 14, hour: 9, minute: 15)
        )
        let aliasedItem = AcademicEventWithCourse(
            semesterID: compactTitleItem.semesterID,
            semesterName: compactTitleItem.semesterName,
            courseID: compactTitleItem.courseID,
            courseName: "Computer Network",
            courseAlias: "CNE",
            courseCode: compactTitleItem.courseCode,
            defaultRoom: compactTitleItem.defaultRoom,
            defaultShiftCode: compactTitleItem.defaultShiftCode,
            event: compactTitleItem.event
        )
        #expect(aliasedItem.displayCompactTitle == "lecture 02")

        for style in [ScheduleTimelineCardStyle.ios, .macos] {
            for hasRoom in [false, true] {
                for width in [52.0, 105.0, 330.0] {
                    for height in stride(from: 24.0, through: 160.0, by: 6.0) {
                        let m = ScheduleTimelineEngine.cardMetrics(
                            blockHeight: height,
                            blockWidth: width,
                            hasRoom: hasRoom,
                            hasAlias: true,
                            style: style
                        )
                        let extraLines = (m.showTime ? 1 : 0) + (((m.showRoom && !m.inlineRoomWithTime) || m.showCourseTag) ? 1 : 0)
                        let used = m.verticalPadding * 2
                            + Double(m.titleLineLimit) * m.titleLineHeight
                            + Double(extraLines) * (m.metaLineHeight + m.spacing)
                        #expect(used <= height + 1e-6)
                    }
                }
            }
        }
    }

    @Test func initialScrollCollisionAndZeroPaddedClockFormatting() {
        let day = makeDate(day: 17)
        let layout = ScheduleTimelineEngine.buildWeekLayout(days: [day], events: [], calendar: calendar)
        let now = makeDate(day: 17, hour: 16, minute: 25)

        let todayOffset = ScheduleTimelineEngine.initialScrollOffsetY(
            layout: layout,
            hourHeight: 60,
            gridTopInset: 12,
            containsToday: true,
            now: now,
            calendar: calendar
        )
        // Target is 15:25 (15h25m from 00:00 = 925pt)
        #expect(abs(todayOffset - 925.0) < 1e-6)

        let otherWeekOffset = ScheduleTimelineEngine.initialScrollOffsetY(
            layout: layout,
            hourHeight: 60,
            gridTopInset: 12,
            containsToday: false,
            now: now,
            calendar: calendar
        )
        // Target is 07:00 (7h from 00:00 = 420pt)
        #expect(abs(otherWeekOffset - 420.0) < 1e-6)

        let currentMins = Double(16 * 60 + 10)
        #expect(ScheduleTimelineEngine.shouldHideHourLabel(hour: 16, currentMinutes: currentMins, hourHeight: 60))
        #expect(ScheduleTimelineEngine.shouldHideHourLabel(hour: 17, currentMinutes: currentMins, hourHeight: 60) == false)

        let lecture = AcademicEvent(title: "CN", kind: .lecture, startDate: makeDate(day: 17, hour: 8, minute: 5), endDate: makeDate(day: 17, hour: 9, minute: 30))
        let deadline = AcademicEvent(title: "HW", kind: .deadline, startDate: makeDate(day: 17, hour: 17, minute: 28), endDate: nil)
        #expect(ScheduleTimelineEngine.formattedClockTimeRange(for: lecture, calendar: calendar) == "08:05–09:30")
        #expect(ScheduleTimelineEngine.formattedClockTimeRange(for: deadline, calendar: calendar) == "17:28")
    }

    @Test func overnightEventContinuesAfterMidnightAndAcrossRangeStart() throws {
        let day14 = makeDate(day: 14)
        let day15 = makeDate(day: 15)
        let overnight = makeEvent(
            title: "Night Shift Lab",
            kind: .tutorial,
            start: makeDate(day: 14, hour: 22, minute: 0),
            end: makeDate(day: 15, hour: 1, minute: 0)
        )
        let exactMidnightEnd = makeEvent(
            title: "Midnight Finish",
            kind: .lecture,
            start: makeDate(day: 14, hour: 21, minute: 0),
            end: makeDate(day: 15, hour: 0, minute: 0)
        )

        let twoDayLayout = ScheduleTimelineEngine.buildWeekLayout(
            days: [day14, day15],
            events: [overnight, exactMidnightEnd],
            calendar: calendar
        )
        #expect(twoDayLayout.startHour == 0)
        #expect(twoDayLayout.endHour == 24)
        #expect(twoDayLayout.columns.count == 2)

        let day14Overnight = try #require(twoDayLayout.columns[0].blocks.first { $0.event.event.title == "Night Shift Lab" })
        let day15Overnight = try #require(twoDayLayout.columns[1].blocks.first { $0.event.event.title == "Night Shift Lab" })
        #expect(day14Overnight.startMinute == 22 * 60)
        #expect(day14Overnight.endMinute == 1440)
        #expect(day15Overnight.startMinute == 0)
        #expect(day15Overnight.endMinute == 60)
        #expect(day14Overnight.id != day15Overnight.id)
        #expect(twoDayLayout.columns[1].blocks.contains { $0.event.event.title == "Midnight Finish" } == false)

        let tuesdayOnlyLayout = ScheduleTimelineEngine.buildWeekLayout(
            days: [day15],
            events: [overnight],
            calendar: calendar
        )
        let resumedBlock = try #require(tuesdayOnlyLayout.columns.first?.blocks.first)
        #expect(resumedBlock.startMinute == 0)
        #expect(resumedBlock.endMinute == 60)
        #expect(tuesdayOnlyLayout.startHour == 0)
    }

    @Test func snappedMinuteAndDragRangeSnapTo15Minutes() {
        #expect(ScheduleTimelineEngine.snappedMinute(
            yOffset: 0,
            hourHeight: 60,
            startHour: 5,
            endHour: 23,
            snapMinutes: 15,
            rounding: .down
        ) == 5 * 60)

        #expect(ScheduleTimelineEngine.snappedMinute(
            yOffset: 44,
            hourHeight: 60,
            startHour: 5,
            endHour: 23,
            snapMinutes: 15,
            rounding: .down
        ) == 5 * 60 + 30)

        #expect(ScheduleTimelineEngine.snappedMinute(
            yOffset: 52,
            hourHeight: 60,
            startHour: 5,
            endHour: 23,
            snapMinutes: 15,
            rounding: .toNearestOrAwayFromZero
        ) == 5 * 60 + 45)

        let downward = ScheduleTimelineEngine.dragRangeMinutes(
            anchorMinute: 8 * 60 + 15,
            currentMinute: 9 * 60 + 45,
            startHour: 5,
            endHour: 23
        )
        #expect(downward.start == 8 * 60 + 15)
        #expect(downward.end == 9 * 60 + 45)

        let upward = ScheduleTimelineEngine.dragRangeMinutes(
            anchorMinute: 10 * 60,
            currentMinute: 8 * 60 + 30,
            startHour: 5,
            endHour: 23
        )
        #expect(upward.start == 8 * 60 + 30)
        #expect(upward.end == 10 * 60)

        let tiny = ScheduleTimelineEngine.dragRangeMinutes(
            anchorMinute: 11 * 60,
            currentMinute: 11 * 60,
            minDurationMinutes: 15,
            startHour: 5,
            endHour: 23
        )
        #expect(tiny.start == 11 * 60)
        #expect(tiny.end == 11 * 60 + 15)

        let lateDay = ScheduleTimelineEngine.dragRangeMinutes(
            anchorMinute: 23 * 60,
            currentMinute: 23 * 60,
            minDurationMinutes: 15,
            startHour: 5,
            endHour: 23
        )
        #expect(lateDay.start == 22 * 60 + 45)
        #expect(lateDay.end == 23 * 60)
    }
}
