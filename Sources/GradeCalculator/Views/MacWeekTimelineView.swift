import SwiftUI
import GradeCalculatorCore

struct MacTimelineIndexKey: Equatable {
    let timeZoneID: String
    let dataRevision: UInt64
    let filterKey: ScheduleEventFilter
    let semesterKey: UUID?
}

enum MacTimelineZoomAction: Equatable {
    case zoomIn
    case zoomOut
    case reset
}

struct MacTimelineZoomCommand: Equatable {
    let action: MacTimelineZoomAction
    let trigger: Int
}

struct MacWeekTimelineView<MenuContent: View, PopoverContent: View>: View {
    let store: GradeStore
    let days: [Date]
    let events: [AcademicEventWithCourse]
    let calendarEvents: [CalendarAllDayEvent]
    let dataRevision: UInt64
    let filterKey: ScheduleEventFilter
    let semesterKey: UUID?
    let calendar: Calendar
    let scrollToNowTrigger: Int
    let zoomCommand: MacTimelineZoomCommand?
    let onVisibleStartDayChanged: (Date) -> Void
    let onMoveOrResizeEvent: (UUID, AcademicEvent, Date, Date?) -> Void
    let nativeContextMenuProvider: (AcademicEventWithCourse) -> NSMenu
    @ViewBuilder let contextMenuBuilder: (AcademicEventWithCourse) -> MenuContent
    @ViewBuilder let popoverContentBuilder: (MacTimelinePopoverRequest, @escaping () -> Void) -> PopoverContent

    @AppStorage("schedule.macTimelineHourHeight") private var savedHourHeight: Double = 58
    @State private var indexCache = MacTimelineIndexCacheBox()

    private let visibleCount = 7

    private var weekStartDay: Date {
        days.first.map { calendar.startOfDay(for: $0) } ?? calendar.startOfDay(for: Date())
    }

    private var indexKey: MacTimelineIndexKey {
        MacTimelineIndexKey(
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
        MacNativeTimelineContainer(
            eventIndex: activeIndex,
            indexKey: indexKey,
            calendarEvents: calendarEvents,
            visibleCount: visibleCount,
            weekStartDate: weekStartDay,
            calendar: calendar,
            language: store.language,
            canAddEvent: store.data.totalCourseCount > 0,
            scrollToNowTrigger: scrollToNowTrigger,
            zoomCommand: zoomCommand,
            savedHourHeight: $savedHourHeight,
            onVisibleStartDayChanged: onVisibleStartDayChanged,
            onMoveOrResizeEvent: onMoveOrResizeEvent,
            nativeContextMenuProvider: nativeContextMenuProvider,
            contextMenuBuilder: contextMenuBuilder,
            popoverContentBuilder: popoverContentBuilder
        )
    }
}

private struct CachedIndexEntry {
    let key: MacTimelineIndexKey
    let index: ScheduleTimelineEventIndex
}

@MainActor
private final class MacTimelineIndexCacheBox {
    var entry: CachedIndexEntry?
}
