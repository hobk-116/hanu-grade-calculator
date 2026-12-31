import SwiftUI
import UIKit
import GradeCalculatorCore

struct IOSTimelineIndexKey: Equatable {
    let timeZoneID: String
    let dataRevision: UInt64
    let filterKey: ScheduleEventFilter
    let semesterKey: UUID?
}

struct IOSWeekTimelineView<MenuContent: View>: View {
    let store: GradeStore
    let selectedDay: Date
    let regularWeekStart: Date
    let spanDays: Int
    var ipadSpanDays: Int = 7
    let events: [AcademicEventWithCourse]
    let calendarEvents: [CalendarAllDayEvent]
    let dataRevision: UInt64
    let filterKey: ScheduleEventFilter
    let semesterKey: UUID?
    let calendar: Calendar
    let scrollToNowTrigger: Int
    let onSelectDay: (Date) -> Void
    let onSelectEvent: (AcademicEventWithCourse) -> Void
    let onTapEmptySlot: (Date) -> Void
    let onTapAllDaySlot: (Date) -> Void
    let onSelectCalendarAllDayEvent: (CalendarAllDayEvent) -> Void
    let onVisibleStartDayChanged: (Date) -> Void
    let nativeContextMenuProvider: (AcademicEventWithCourse) -> UIMenu
    @ViewBuilder let contextMenuBuilder: (AcademicEventWithCourse) -> MenuContent

    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @AppStorage("schedule.iosTimelineHourHeight") private var savedHourHeight: Double = 58
    @State private var indexCache = IOSTimelineIndexCacheBox()

    private var indexKey: IOSTimelineIndexKey {
        IOSTimelineIndexKey(
            timeZoneID: calendar.timeZone.identifier,
            dataRevision: dataRevision,
            filterKey: filterKey,
            semesterKey: semesterKey
        )
    }

    private var activeIndex: ScheduleTimelineEventIndex {
        let key = indexKey
        if let cached = indexCache.entry, cached.key == key {
            return cached.index
        }
        let built = ScheduleTimelineEventIndex(events: events, calendar: calendar)
        indexCache.entry = CachedIndexEntry(key: key, index: built)
        return built
    }

    var body: some View {
        GeometryReader { safeProxy in
            let bottomObstruction = max(0, safeProxy.safeAreaInsets.bottom)
            let effectiveVisibleCount = horizontalSizeClass == .regular
                ? (safeProxy.size.width < 680 ? 3 : ([3, 5, 7].contains(ipadSpanDays) ? ipadSpanDays : 7))
                : (spanDays <= 1 ? 1 : 3)
            let effectiveStartDay = calendar.startOfDay(for: effectiveVisibleCount == 7 ? regularWeekStart : selectedDay)
            IOSNativeTimelineContainer(
                eventIndex: activeIndex,
                indexKey: indexKey,
                calendarEvents: calendarEvents,
                visibleCount: effectiveVisibleCount,
                effectiveStartDay: effectiveStartDay,
                selectedDay: selectedDay,
                calendar: calendar,
                language: store.language,
                canAddEvent: store.data.totalCourseCount > 0,
                scrollToNowTrigger: scrollToNowTrigger,
                bottomObstruction: bottomObstruction,
                savedHourHeight: $savedHourHeight,
                onSelectDay: onSelectDay,
                onSelectEvent: onSelectEvent,
                onTapEmptySlot: onTapEmptySlot,
                onTapAllDaySlot: onTapAllDaySlot,
                onSelectCalendarAllDayEvent: onSelectCalendarAllDayEvent,
                onVisibleStartDayChanged: onVisibleStartDayChanged,
                nativeContextMenuProvider: nativeContextMenuProvider,
                contextMenuBuilder: contextMenuBuilder
            )
            .frame(width: safeProxy.size.width, height: safeProxy.size.height + bottomObstruction, alignment: .top)
            .ignoresSafeArea(.container, edges: .bottom)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .ignoresSafeArea(.keyboard, edges: .bottom)
    }
}

private struct CachedIndexEntry {
    let key: IOSTimelineIndexKey
    let index: ScheduleTimelineEventIndex
}

@MainActor
private final class IOSTimelineIndexCacheBox {
    var entry: CachedIndexEntry?
}
