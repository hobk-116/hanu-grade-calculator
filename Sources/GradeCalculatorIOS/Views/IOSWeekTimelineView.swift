import SwiftUI
import GradeCalculatorCore

struct IOSWeekTimelineView<MenuContent: View>: View {
    let store: GradeStore
    let selectedDay: Date
    let regularWeekStart: Date
    let spanDays: Int
    let events: [AcademicEventWithCourse]
    let dataRevision: UInt64
    let filterKey: ScheduleEventFilter
    let semesterKey: UUID?
    let calendar: Calendar
    let scrollToNowTrigger: Int
    let onSelectDay: (Date) -> Void
    let onSelectEvent: (AcademicEventWithCourse) -> Void
    let onTapEmptySlot: (Date) -> Void
    let onShiftDays: (Int) -> Void
    @ViewBuilder let contextMenuBuilder: (AcademicEventWithCourse) -> MenuContent

    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @AppStorage("schedule.iosTimelineHourHeight") private var savedHourHeight: Double = 58
    @State private var cachedLayoutEntry: CachedLayoutEntry?

    private let bufferEachSide = 7

    private var visibleCount: Int {
        if horizontalSizeClass == .regular {
            return 7
        }
        return spanDays <= 1 ? 1 : 3
    }

    private var effectiveStartDay: Date {
        if horizontalSizeClass == .regular {
            return calendar.startOfDay(for: regularWeekStart)
        }
        return calendar.startOfDay(for: selectedDay)
    }

    private var bufferedDays: [Date] {
        ScheduleTimelineEngine.bufferedDays(
            visibleStart: effectiveStartDay,
            visibleCount: visibleCount,
            bufferDaysEachSide: bufferEachSide,
            calendar: calendar
        )
    }

    private var layoutCacheKey: LayoutCacheKey {
        LayoutCacheKey(
            startDay: effectiveStartDay,
            visibleCount: visibleCount,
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
        IOSNativeTimelineContainer(
            layout: activeLayout,
            visibleCount: visibleCount,
            bufferEachSide: bufferEachSide,
            selectedDay: selectedDay,
            calendar: calendar,
            language: store.language,
            canAddEvent: store.data.totalCourseCount > 0,
            scrollToNowTrigger: scrollToNowTrigger,
            savedHourHeight: $savedHourHeight,
            onSelectDay: onSelectDay,
            onSelectEvent: onSelectEvent,
            onTapEmptySlot: onTapEmptySlot,
            onShiftDays: onShiftDays,
            contextMenuBuilder: contextMenuBuilder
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
    let visibleCount: Int
    let timeZoneID: String
    let dataRevision: UInt64
    let filterKey: ScheduleEventFilter
    let semesterKey: UUID?
}
