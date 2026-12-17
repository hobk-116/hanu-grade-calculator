import SwiftUI
import GradeCalculatorCore

struct MacWeekTimelineView<MenuContent: View, PopoverContent: View>: View {
    let store: GradeStore
    let days: [Date]
    let events: [AcademicEventWithCourse]
    let dataRevision: UInt64
    let filterKey: ScheduleEventFilter
    let semesterKey: UUID?
    let calendar: Calendar
    let scrollToNowTrigger: Int
    let onShiftDays: (Int) -> Void
    @ViewBuilder let contextMenuBuilder: (AcademicEventWithCourse) -> MenuContent
    @ViewBuilder let popoverContentBuilder: (MacTimelinePopoverRequest, @escaping () -> Void) -> PopoverContent

    @AppStorage("schedule.macTimelineHourHeight") private var savedHourHeight: Double = 58
    @State private var cachedLayoutEntry: CachedLayoutEntry?

    private let bufferEachSide = 7
    private let visibleCount = 7

    private var weekStartDay: Date {
        days.first.map { calendar.startOfDay(for: $0) } ?? calendar.startOfDay(for: Date())
    }

    private var bufferedDays: [Date] {
        ScheduleTimelineEngine.bufferedDays(
            visibleStart: weekStartDay,
            visibleCount: visibleCount,
            bufferDaysEachSide: bufferEachSide,
            calendar: calendar
        )
    }

    private var layoutCacheKey: LayoutCacheKey {
        LayoutCacheKey(
            startDay: weekStartDay,
            timeZoneID: calendar.timeZone.identifier,
            dataRevision: dataRevision,
            filterKey: filterKey,
            semesterKey: semesterKey
        )
    }

    private var activeLayout: ScheduleTimelineWeekLayout {
        if let cachedLayoutEntry, cachedLayoutEntry.key == layoutCacheKey {
            return cachedLayoutEntry.layout
        }
        return ScheduleTimelineEngine.buildWeekLayout(
            days: bufferedDays,
            events: events,
            calendar: calendar
        )
    }

    var body: some View {
        MacNativeTimelineContainer(
            layout: activeLayout,
            visibleCount: visibleCount,
            bufferEachSide: bufferEachSide,
            weekStartDate: weekStartDay,
            calendar: calendar,
            language: store.language,
            canAddEvent: store.data.totalCourseCount > 0,
            scrollToNowTrigger: scrollToNowTrigger,
            savedHourHeight: $savedHourHeight,
            onShiftDays: onShiftDays,
            contextMenuBuilder: contextMenuBuilder,
            popoverContentBuilder: popoverContentBuilder
        )
        .onAppear {
            rebuildLayout()
        }
        .onChange(of: layoutCacheKey) { _, _ in
            rebuildLayout()
        }
    }

    private func rebuildLayout() {
        cachedLayoutEntry = CachedLayoutEntry(
            key: layoutCacheKey,
            layout: ScheduleTimelineEngine.buildWeekLayout(
                days: bufferedDays,
                events: events,
                calendar: calendar
            )
        )
    }
}

private struct CachedLayoutEntry {
    let key: LayoutCacheKey
    let layout: ScheduleTimelineWeekLayout
}

private struct LayoutCacheKey: Equatable {
    let startDay: Date
    let timeZoneID: String
    let dataRevision: UInt64
    let filterKey: ScheduleEventFilter
    let semesterKey: UUID?
}
