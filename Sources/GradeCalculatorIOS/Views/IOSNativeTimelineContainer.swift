import SwiftUI
import UIKit
import GradeCalculatorCore

struct IOSNativeTimelineContainer<MenuContent: View>: UIViewControllerRepresentable {
    let eventIndex: ScheduleTimelineEventIndex
    let indexKey: IOSTimelineIndexKey
    let calendarEvents: [CalendarAllDayEvent]
    let visibleCount: Int
    let effectiveStartDay: Date
    let selectedDay: Date
    let calendar: Calendar
    let language: AppLanguage
    let canAddEvent: Bool
    let scrollToNowTrigger: Int
    @Binding var savedHourHeight: Double
    let onSelectDay: (Date) -> Void
    let onSelectEvent: (AcademicEventWithCourse) -> Void
    let onTapEmptySlot: (Date) -> Void
    let onTapAllDaySlot: (Date) -> Void
    let onSelectCalendarAllDayEvent: (CalendarAllDayEvent) -> Void
    let onVisibleStartDayChanged: (Date) -> Void
    let nativeContextMenuProvider: (AcademicEventWithCourse) -> UIMenu
    @ViewBuilder let contextMenuBuilder: (AcademicEventWithCourse) -> MenuContent

    func makeUIViewController(context: Context) -> IOSTimelineViewController<MenuContent> {
        let controller = IOSTimelineViewController<MenuContent>(
            initialHourHeight: CGFloat(savedHourHeight),
            initialReferenceDate: effectiveStartDay,
            calendar: calendar,
            language: language,
            nativeContextMenuProvider: nativeContextMenuProvider,
            contextMenuBuilder: contextMenuBuilder
        )
        applyProps(to: controller)
        return controller
    }

    func updateUIViewController(_ uiViewController: IOSTimelineViewController<MenuContent>, context: Context) {
        applyProps(to: uiViewController)
    }

    private func applyProps(to controller: IOSTimelineViewController<MenuContent>) {
        controller.update(
            eventIndex: eventIndex,
            indexKey: indexKey,
            calendarEvents: calendarEvents,
            visibleCount: visibleCount,
            effectiveStartDay: effectiveStartDay,
            selectedDay: selectedDay,
            calendar: calendar,
            language: language,
            canAddEvent: canAddEvent,
            scrollToNowTrigger: scrollToNowTrigger,
            onCommitHourHeight: { newHeight in
                savedHourHeight = newHeight
            },
            onSelectDay: onSelectDay,
            onSelectEvent: onSelectEvent,
            onTapEmptySlot: onTapEmptySlot,
            onTapAllDaySlot: onTapAllDaySlot,
            onSelectCalendarAllDayEvent: onSelectCalendarAllDayEvent,
            onVisibleStartDayChanged: onVisibleStartDayChanged,
            nativeContextMenuProvider: nativeContextMenuProvider,
            contextMenuBuilder: contextMenuBuilder
        )
    }
}

@MainActor
final class IOSTimelineViewController<MenuContent: View>: UIViewController, UIScrollViewDelegate, UIGestureRecognizerDelegate {
    private let startHour = 0
    private let endHour = 24
    private var totalHours: Int { endHour - startHour }
    private let virtualRadius = 180
    private var virtualCenterIndex: Int { virtualRadius }
    private var totalVirtualColumns: Int { virtualRadius * 2 + 1 }
    private let recenterIdleThreshold = 60
    private let recenterDragThreshold = 140
    private let cardMountOverscan = 4
    private let prefetchOverscan = 3
    private let allDayOverscan = 2
    private let maxCachedDays = 90
    private let maxPendingEchoes = 16

    private let timeAxisWidth: CGFloat = 54
    private let headerHeight: CGFloat = 38
    private let minAllDayHeight: CGFloat = 26
    private let gridTopInset: CGFloat = 12
    private let gridBottomInset: CGFloat = 24
    private let fallbackMinHourHeight: CGFloat = 34
    private let floorHourHeight: CGFloat = 16
    private let maxHourHeight: CGFloat = 130
    private let defaultHourHeight: CGFloat = 58

    private var effectiveMinHourHeight: CGFloat {
        let visibleViewportHeight = scrollView.bounds.height
            - scrollView.adjustedContentInset.top
            - scrollView.adjustedContentInset.bottom
        return CGFloat(
            ScheduleTimelineEngine.minimumHourHeight(
                viewportHeight: Double(visibleViewportHeight),
                totalHours: totalHours,
                gridTopInset: Double(gridTopInset),
                gridBottomInset: Double(gridBottomInset),
                floorHourHeight: Double(floorHourHeight),
                maxHourHeight: Double(defaultHourHeight),
                fallbackHourHeight: Double(fallbackMinHourHeight)
            )
        )
    }

    private var eventIndex: ScheduleTimelineEventIndex = .empty
    private var indexKey: IOSTimelineIndexKey?
    private var calendarEvents: [CalendarAllDayEvent] = []
    private var visibleCount: Int = 3
    private var originDay: Date
    private var selectedDay: Date = Date()
    private var calendar: Calendar
    private var language: AppLanguage
    private var canAddEvent: Bool = true
    private var lastScrollToNowTrigger: Int = 0
    private var hourHeight: CGFloat

    private var onCommitHourHeight: ((Double) -> Void)?
    private var onSelectDay: ((Date) -> Void)?
    private var onSelectEvent: ((AcademicEventWithCourse) -> Void)?
    private var onTapEmptySlot: ((Date) -> Void)?
    private var onTapAllDaySlot: ((Date) -> Void)?
    private var onSelectCalendarAllDayEvent: ((CalendarAllDayEvent) -> Void)?
    private var onVisibleStartDayChanged: ((Date) -> Void)?
    private var nativeContextMenuProvider: (AcademicEventWithCourse) -> UIMenu
    private var contextMenuBuilder: (AcademicEventWithCourse) -> MenuContent

    private let headerContainer = UIView()
    private let cornerLabel = UILabel()
    private let headerClipView = UIView()
    private let headerTrackView = UIView()
    private let headerSeparator = UIView()

    private let allDayContainer = UIView()
    private let allDayTitleLabel = UILabel()
    private let allDayClipView = UIView()
    private let allDayTrackView = UIView()
    private let allDaySeparator = UIView()

    private let bodyContainer = UIView()
    private let timeAxisView = IOSTimeAxisDrawingView()
    private let scrollView = UIScrollView()
    private let contentContainer = UIView()
    private let gridCanvasView = IOSTimelineGridCanvasView()
    private let cardsLayer = UIView()

    private var headerColumnPool: [Int: IOSTimelineHeaderColumnView] = [:]
    private var reusableHeaderViews: [IOSTimelineHeaderColumnView] = []
    private var shortWeekdayCache: [Int: String] = [:]

    private var allDayColumnContainers: [Int: UIView] = [:]
    private var allDayHostControllers: [UIViewController] = []
    private var currentAllDayHeight: CGFloat = 26
    private var lastHydratedAllDayRange: Range<Int>?
    private var lastRenderedAllDaySpans: [TimelineAllDaySpanItem]?
    private var lastAllDayWidth: CGFloat = 0

    private var dayColumnCache: [Date: ScheduleTimelineDayColumn] = [:]
    private var dayColumnCacheOrder: [Date] = []

    private var mountedCards: [ScheduleTimelineBlock.ID: MountedCardEntry] = [:]
    private var reusableCardPool: [IOSNativeTimelineCardView] = []
    private let maxReusableCardPool = 40
    private var mountedColumnIndexes: Set<Int> = []

    private var pendingReportedStartDays: [Date] = []
    private var lastExternalStartDay: Date?

    private enum ScrollAxis { case horizontal, vertical }
    private var activeScrollAxis: ScrollAxis?
    private var isEnforcingAxisLock = false
    private var dragStartOffset: CGPoint = .zero

    private var lastViewportWidth: CGFloat = 0
    private var lastDayWidth: CGFloat = 0
    private var lastScrollOrigin: CGPoint = .zero
    private var didInitialAutoScroll = false
    private var isRecenteringHorizontal = false
    private var pinchBaseHourHeight: CGFloat = 58
    private var hydrationTask: Task<Void, Never>?
    private var hydrationDebounceTask: Task<Void, Never>?
    private var hydrationGeneration: UInt64 = 0
    private var minuteTask: Task<Void, Never>?
    private var lastObservedDay: Date

    private struct MountedCardEntry {
        let view: IOSNativeTimelineCardView
        let columnIndex: Int
        let block: ScheduleTimelineBlock
        let lastBlockSize: CGSize
    }

    init(
        initialHourHeight: CGFloat,
        initialReferenceDate: Date,
        calendar: Calendar,
        language: AppLanguage,
        nativeContextMenuProvider: @escaping (AcademicEventWithCourse) -> UIMenu,
        contextMenuBuilder: @escaping (AcademicEventWithCourse) -> MenuContent
    ) {
        self.hourHeight = max(floorHourHeight, min(maxHourHeight, initialHourHeight))
        self.originDay = calendar.startOfDay(for: initialReferenceDate)
        self.calendar = calendar
        self.language = language
        self.nativeContextMenuProvider = nativeContextMenuProvider
        self.contextMenuBuilder = contextMenuBuilder
        self.lastObservedDay = calendar.startOfDay(for: Date())
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        setupHierarchy()
        setupGestures()
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (self: IOSTimelineViewController, _) in
            self.refreshCurrentTimeDrawing()
        }
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        handleClockTick()
        startMinuteTimer()
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        minuteTask?.cancel()
        minuteTask = nil
        cancelHydration()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        layoutContainers(forceCardSync: true)
    }

    private func setupHierarchy() {
        headerContainer.backgroundColor = .secondarySystemGroupedBackground
        view.addSubview(headerContainer)

        cornerLabel.font = .monospacedDigitSystemFont(ofSize: 10, weight: .medium)
        cornerLabel.textColor = .tertiaryLabel
        cornerLabel.textAlignment = .right
        cornerLabel.isUserInteractionEnabled = true
        headerContainer.addSubview(cornerLabel)

        headerClipView.clipsToBounds = true
        headerContainer.addSubview(headerClipView)
        headerClipView.addSubview(headerTrackView)

        headerSeparator.backgroundColor = UIColor.label.withAlphaComponent(0.07)
        headerContainer.addSubview(headerSeparator)

        allDayContainer.backgroundColor = .secondarySystemGroupedBackground
        allDayContainer.isHidden = false
        view.addSubview(allDayContainer)

        allDayTitleLabel.font = .systemFont(ofSize: 10, weight: .medium)
        allDayTitleLabel.textColor = .secondaryLabel
        allDayTitleLabel.textAlignment = .right
        allDayContainer.addSubview(allDayTitleLabel)

        allDayClipView.clipsToBounds = true
        allDayContainer.addSubview(allDayClipView)
        allDayClipView.addSubview(allDayTrackView)

        allDaySeparator.backgroundColor = UIColor.label.withAlphaComponent(0.07)
        allDayContainer.addSubview(allDaySeparator)

        bodyContainer.backgroundColor = .systemBackground
        view.addSubview(bodyContainer)

        timeAxisView.isOpaque = false
        timeAxisView.clipsToBounds = true
        timeAxisView.backgroundColor = .clear
        timeAxisView.gridTopInset = gridTopInset
        bodyContainer.addSubview(timeAxisView)

        gridCanvasView.isOpaque = false
        gridCanvasView.clipsToBounds = true
        gridCanvasView.backgroundColor = .systemBackground
        gridCanvasView.isUserInteractionEnabled = false
        gridCanvasView.gridTopInset = gridTopInset
        bodyContainer.addSubview(gridCanvasView)

        scrollView.delegate = self
        scrollView.isDirectionalLockEnabled = true
        scrollView.isPagingEnabled = false
        scrollView.decelerationRate = .fast
        scrollView.showsHorizontalScrollIndicator = false
        scrollView.showsVerticalScrollIndicator = true
        scrollView.bounces = true
        scrollView.alwaysBounceVertical = true
        scrollView.alwaysBounceHorizontal = true
        scrollView.backgroundColor = .clear
        scrollView.isOpaque = false
        bodyContainer.addSubview(scrollView)

        scrollView.addSubview(contentContainer)

        cardsLayer.backgroundColor = .clear
        contentContainer.addSubview(cardsLayer)
    }

    private func setupGestures() {
        let doubleTap = UITapGestureRecognizer(target: self, action: #selector(handleDoubleTapResetZoom))
        doubleTap.numberOfTapsRequired = 2
        cornerLabel.addGestureRecognizer(doubleTap)

        let pinch = UIPinchGestureRecognizer(target: self, action: #selector(handlePinch(_:)))
        pinch.cancelsTouchesInView = false
        pinch.delegate = self
        scrollView.addGestureRecognizer(pinch)

        let tap = UITapGestureRecognizer(target: self, action: #selector(handleEmptySlotTap(_:)))
        tap.cancelsTouchesInView = false
        tap.delegate = self
        cardsLayer.addGestureRecognizer(tap)

        let allDayTap = UITapGestureRecognizer(target: self, action: #selector(handleAllDaySlotTap(_:)))
        allDayTap.cancelsTouchesInView = false
        allDayTap.delegate = self
        allDayTrackView.addGestureRecognizer(allDayTap)
    }

    private func startMinuteTimer() {
        minuteTask?.cancel()
        minuteTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(60))
                guard !Task.isCancelled else { break }
                self?.handleClockTick()
            }
        }
    }

    private func handleClockTick() {
        let today = calendar.startOfDay(for: Date())
        if today != lastObservedDay {
            lastObservedDay = today
            updateHeaderPool(forceReconfigure: true)
            refreshCurrentTimeDrawing()
        } else {
            refreshCurrentTimeDrawing()
        }
    }

    private func date(forColumnIndex colIndex: Int) -> Date {
        let offset = colIndex - virtualCenterIndex
        return calendar.date(byAdding: .day, value: offset, to: originDay)
            ?? originDay.addingTimeInterval(Double(offset) * 86_400)
    }

    private var todayColumnIndex: Int {
        let delta = calendar.dateComponents([.day], from: originDay, to: lastObservedDay).day ?? 0
        return virtualCenterIndex + delta
    }

    private var visibleColumnRange: Range<Int> {
        let width = max(1, dayWidth)
        let first = max(0, Int(floor(scrollView.contentOffset.x / width)))
        let last = min(totalVirtualColumns - 1, max(first, Int(ceil((scrollView.contentOffset.x + scrollView.bounds.width) / width)) - 1))
        return first..<(last + 1)
    }

    private var isTodayVisible: Bool {
        visibleColumnRange.contains(todayColumnIndex)
    }

    private func cachedColumn(forColumnIndex colIndex: Int) -> ScheduleTimelineDayColumn {
        let day = date(forColumnIndex: colIndex)
        if let existing = dayColumnCache[day] {
            return existing
        }
        let built = eventIndex.column(for: day, calendar: calendar)
        dayColumnCache[day] = built
        dayColumnCacheOrder.append(day)
        if dayColumnCacheOrder.count > maxCachedDays {
            let overflow = dayColumnCacheOrder.count - maxCachedDays
            for idx in 0..<overflow {
                dayColumnCache.removeValue(forKey: dayColumnCacheOrder[idx])
            }
            dayColumnCacheOrder.removeFirst(overflow)
        }
        return built
    }

    private func clearDayColumnCache() {
        dayColumnCache.removeAll(keepingCapacity: true)
        dayColumnCacheOrder.removeAll(keepingCapacity: true)
    }

    private func refreshCurrentTimeDrawing() {
        timeAxisView.showCurrentTimeBadge = isTodayVisible
        timeAxisView.setNeedsDisplay()
        gridCanvasView.todayColumnIndexes = [todayColumnIndex]
        gridCanvasView.setNeedsDisplay()
    }

    func update(
        eventIndex: ScheduleTimelineEventIndex,
        indexKey: IOSTimelineIndexKey,
        calendarEvents: [CalendarAllDayEvent],
        visibleCount: Int,
        effectiveStartDay: Date,
        selectedDay: Date,
        calendar: Calendar,
        language: AppLanguage,
        canAddEvent: Bool,
        scrollToNowTrigger: Int,
        onCommitHourHeight: @escaping (Double) -> Void,
        onSelectDay: @escaping (Date) -> Void,
        onSelectEvent: @escaping (AcademicEventWithCourse) -> Void,
        onTapEmptySlot: @escaping (Date) -> Void,
        onTapAllDaySlot: @escaping (Date) -> Void,
        onSelectCalendarAllDayEvent: @escaping (CalendarAllDayEvent) -> Void,
        onVisibleStartDayChanged: @escaping (Date) -> Void,
        nativeContextMenuProvider: @escaping (AcademicEventWithCourse) -> UIMenu,
        contextMenuBuilder: @escaping (AcademicEventWithCourse) -> MenuContent
    ) {
        let indexChanged = self.indexKey != indexKey
        let calendarEventsChanged = self.calendarEvents != calendarEvents
        let visibleCountChanged = self.visibleCount != max(1, visibleCount)
        let langChanged = self.language != language
        let timeZoneChanged = self.calendar.timeZone.identifier != calendar.timeZone.identifier
        let selectedChanged = !self.calendar.isDate(self.selectedDay, inSameDayAs: selectedDay)

        self.eventIndex = eventIndex
        self.indexKey = indexKey
        self.calendarEvents = calendarEvents
        self.visibleCount = max(1, visibleCount)
        self.selectedDay = selectedDay
        self.calendar = calendar
        self.language = language
        self.canAddEvent = canAddEvent
        self.onCommitHourHeight = onCommitHourHeight
        self.onSelectDay = onSelectDay
        self.onSelectEvent = onSelectEvent
        self.onTapEmptySlot = onTapEmptySlot
        self.onTapAllDaySlot = onTapAllDaySlot
        self.onSelectCalendarAllDayEvent = onSelectCalendarAllDayEvent
        self.onVisibleStartDayChanged = onVisibleStartDayChanged
        self.nativeContextMenuProvider = nativeContextMenuProvider
        self.contextMenuBuilder = contextMenuBuilder

        if langChanged || timeZoneChanged {
            shortWeekdayCache.removeAll(keepingCapacity: true)
            lastObservedDay = calendar.startOfDay(for: Date())
        }

        cornerLabel.text = timeZoneShortLabel(for: effectiveStartDay)
        allDayTitleLabel.text = language.pick("Cả ngày", "All-day")

        let normalizedStart = calendar.startOfDay(for: effectiveStartDay)
        var didJumpToExternalDate = false
        if let echoIndex = pendingReportedStartDays.lastIndex(of: normalizedStart) {
            pendingReportedStartDays.removeFirst(echoIndex + 1)
        } else if lastExternalStartDay == nil {
            lastExternalStartDay = normalizedStart
            originDay = normalizedStart
        } else if normalizedStart != lastExternalStartDay {
            lastExternalStartDay = normalizedStart
            pendingReportedStartDays.removeAll(keepingCapacity: true)
            cancelHydration()
            activeScrollAxis = nil
            originDay = normalizedStart
            clearMountedCards()
            clearAllDayStrip()
            didJumpToExternalDate = true
        }

        if indexChanged || langChanged || timeZoneChanged {
            clearDayColumnCache()
            clearMountedCards()
            lastHydratedAllDayRange = nil
            lastRenderedAllDaySpans = nil
        } else if calendarEventsChanged {
            lastHydratedAllDayRange = nil
            lastRenderedAllDaySpans = nil
        }

        let triggerScrolled = scrollToNowTrigger != lastScrollToNowTrigger
        if triggerScrolled {
            lastScrollToNowTrigger = scrollToNowTrigger
        }

        layoutContainers(forceCardSync: false)

        if didJumpToExternalDate {
            snapContentOffsetToCenterWithoutAnimation()
        }

        updateHeaderPool(forceReconfigure: langChanged || timeZoneChanged || visibleCountChanged || selectedChanged || didJumpToExternalDate)

        if (indexChanged || langChanged || timeZoneChanged || visibleCountChanged || didJumpToExternalDate)
            && !scrollView.isDragging && !scrollView.isDecelerating {
            hydrateVisibleAndPrefetch(updateAllDay: true)
        } else if calendarEventsChanged && !scrollView.isDragging && !scrollView.isDecelerating {
            rebuildAllDayStrip(for: allDayTargetRange(for: visibleColumnRange), allowHeightChange: true)
        }

        if triggerScrolled && didInitialAutoScroll {
            scrollToInitialTime(animated: true)
        }
    }

    private func reportVisibleStartDay(_ day: Date) {
        let normalized = calendar.startOfDay(for: day)
        pendingReportedStartDays.append(normalized)
        if pendingReportedStartDays.count > maxPendingEchoes {
            pendingReportedStartDays.removeFirst(pendingReportedStartDays.count - maxPendingEchoes)
        }
        lastExternalStartDay = normalized
        onVisibleStartDayChanged?(normalized)
    }

    private var dayWidth: CGFloat {
        let available = max(1, view.bounds.width - timeAxisWidth)
        return available / CGFloat(max(1, visibleCount))
    }

    private var centerOffsetX: CGFloat {
        CGFloat(virtualCenterIndex) * dayWidth
    }

    private var totalGridHeight: CGFloat {
        gridTopInset + CGFloat(totalHours) * hourHeight + gridBottomInset
    }

    private func timeZoneShortLabel(for referenceDay: Date) -> String {
        let seconds = calendar.timeZone.secondsFromGMT(for: referenceDay)
        let hours = seconds / 3600
        let sign = seconds >= 0 ? "+" : "-"
        return "GMT\(sign)\(abs(hours))"
    }

    private func layoutContainers(forceCardSync: Bool) {
        let bounds = view.bounds
        guard bounds.width > 0, bounds.height > 0 else { return }

        let widthChanged = abs(bounds.width - lastViewportWidth) > 0.5
        lastViewportWidth = bounds.width

        let allDayHeight = max(minAllDayHeight, currentAllDayHeight)

        headerContainer.frame = CGRect(x: 0, y: 0, width: bounds.width, height: headerHeight)
        cornerLabel.frame = CGRect(x: 4, y: 0, width: timeAxisWidth - 10, height: headerHeight)
        headerClipView.frame = CGRect(x: timeAxisWidth, y: 0, width: bounds.width - timeAxisWidth, height: headerHeight)
        let hairline = 1 / max(1, view.traitCollection.displayScale)
        headerSeparator.frame = CGRect(x: 0, y: headerHeight - hairline * 0.5, width: bounds.width, height: hairline)

        allDayContainer.isHidden = false
        allDayContainer.frame = CGRect(x: 0, y: headerHeight, width: bounds.width, height: allDayHeight)
        allDayTitleLabel.frame = CGRect(x: 4, y: (allDayHeight - 16) * 0.5, width: timeAxisWidth - 10, height: 16)
        allDayClipView.frame = CGRect(x: timeAxisWidth, y: 0, width: bounds.width - timeAxisWidth, height: allDayHeight)
        allDaySeparator.frame = CGRect(x: 0, y: allDayHeight - hairline * 0.5, width: bounds.width, height: hairline)

        let bodyTop = headerHeight + allDayHeight
        let bodyHeight = max(1, bounds.height - bodyTop)
        bodyContainer.frame = CGRect(x: 0, y: bodyTop, width: bounds.width, height: bodyHeight)

        let colWidth = dayWidth
        let dayWidthChanged = lastDayWidth > 0 && abs(colWidth - lastDayWidth) > 0.01
        let preservedColOffset: CGFloat? = (didInitialAutoScroll && dayWidthChanged)
            ? (scrollView.contentOffset.x / lastDayWidth)
            : nil
        lastDayWidth = colWidth
        let contentWidth = CGFloat(totalVirtualColumns) * colWidth

        timeAxisView.frame = CGRect(x: 0, y: 0, width: timeAxisWidth, height: bodyHeight)
        scrollView.frame = CGRect(x: timeAxisWidth, y: 0, width: max(1, bounds.width - timeAxisWidth), height: bodyHeight)
        gridCanvasView.frame = scrollView.frame

        if !didInitialAutoScroll {
            hourHeight = max(effectiveMinHourHeight, hourHeight)
        }
        let contentHeight = max(bodyHeight, totalGridHeight)

        contentContainer.frame = CGRect(x: 0, y: 0, width: contentWidth, height: contentHeight)
        cardsLayer.frame = contentContainer.bounds
        scrollView.contentSize = CGSize(width: contentWidth, height: contentHeight)

        if let preservedColOffset, !scrollView.isDragging && !scrollView.isDecelerating {
            let maxOffsetX = max(0, contentWidth - scrollView.bounds.width)
            let targetX = max(0, min(maxOffsetX, preservedColOffset * colWidth))
            isRecenteringHorizontal = true
            UIView.performWithoutAnimation {
                let targetOrigin = CGPoint(x: targetX, y: scrollView.contentOffset.y)
                scrollView.setContentOffset(targetOrigin, animated: false)
                lastScrollOrigin = targetOrigin
                dragStartOffset = targetOrigin
            }
            isRecenteringHorizontal = false
        }

        headerTrackView.frame = CGRect(x: -scrollView.contentOffset.x, y: 0, width: contentWidth, height: headerHeight)
        if widthChanged || dayWidthChanged {
            for (colIndex, colView) in headerColumnPool {
                colView.frame = CGRect(x: CGFloat(colIndex) * colWidth, y: 0, width: colWidth, height: headerHeight)
            }
        }

        allDayTrackView.frame = CGRect(x: -scrollView.contentOffset.x, y: 0, width: contentWidth, height: allDayHeight)
        if widthChanged || dayWidthChanged {
            for (colIndex, colContainer) in allDayColumnContainers {
                colContainer.frame = CGRect(x: CGFloat(colIndex) * colWidth, y: 0, width: colWidth, height: allDayHeight)
            }
            if didInitialAutoScroll {
                rebuildAllDayStrip(for: allDayTargetRange(for: visibleColumnRange), allowHeightChange: true)
            }
        }

        if !didInitialAutoScroll {
            didInitialAutoScroll = true
            snapContentOffsetToCenterWithoutAnimation()
            scrollToInitialTime(animated: false)
            updateHeaderPool(forceReconfigure: true)
            hydrateVisibleAndPrefetch(updateAllDay: true)
        }

        syncDrawingProperties()

        if forceCardSync || widthChanged || dayWidthChanged {
            updateHeaderPool(forceReconfigure: false)
            repositionMountedCards(forceRootViewUpdate: true)
        }
    }

    private func syncDrawingProperties() {
        timeAxisView.startHour = startHour
        timeAxisView.endHour = endHour
        timeAxisView.hourHeight = hourHeight
        timeAxisView.verticalOffset = scrollView.contentOffset.y
        timeAxisView.calendar = calendar
        timeAxisView.showCurrentTimeBadge = isTodayVisible
        timeAxisView.setNeedsDisplay()

        gridCanvasView.startHour = startHour
        gridCanvasView.endHour = endHour
        gridCanvasView.hourHeight = hourHeight
        gridCanvasView.dayWidth = dayWidth
        gridCanvasView.horizontalOffset = scrollView.contentOffset.x
        gridCanvasView.verticalOffset = scrollView.contentOffset.y
        gridCanvasView.totalColumnCount = totalVirtualColumns
        gridCanvasView.todayColumnIndexes = [todayColumnIndex]
        gridCanvasView.calendar = calendar
        gridCanvasView.setNeedsDisplay()
    }

    private func snapContentOffsetToCenterWithoutAnimation() {
        let targetX = centerOffsetX
        isRecenteringHorizontal = true
        UIView.performWithoutAnimation {
            let targetOrigin = CGPoint(x: targetX, y: scrollView.contentOffset.y)
            scrollView.setContentOffset(targetOrigin, animated: false)
            lastScrollOrigin = targetOrigin
            dragStartOffset = targetOrigin
            headerTrackView.frame.origin.x = -targetX
            allDayTrackView.frame.origin.x = -targetX
            gridCanvasView.horizontalOffset = targetX
            gridCanvasView.setNeedsDisplay()
        }
        isRecenteringHorizontal = false
    }

    private func invisibleRecenterIfNeeded(forceThreshold threshold: Int) {
        guard !scrollView.isDecelerating else { return }
        let colWidth = max(1, dayWidth)
        let currentCol = Int((scrollView.contentOffset.x / colWidth).rounded())
        let colDelta = currentCol - virtualCenterIndex
        guard abs(colDelta) > threshold else { return }

        guard let newOrigin = calendar.date(byAdding: .day, value: colDelta, to: originDay) else { return }
        originDay = calendar.startOfDay(for: newOrigin)

        let deltaX = CGFloat(colDelta) * colWidth
        isRecenteringHorizontal = true
        UIView.performWithoutAnimation {
            let nextOffset = CGPoint(x: scrollView.contentOffset.x - deltaX, y: scrollView.contentOffset.y)
            scrollView.setContentOffset(nextOffset, animated: false)
            lastScrollOrigin = nextOffset
            dragStartOffset.x -= deltaX
            headerTrackView.frame.origin.x = -nextOffset.x
            allDayTrackView.frame.origin.x = -nextOffset.x

            var newHeaderPool: [Int: IOSTimelineHeaderColumnView] = [:]
            newHeaderPool.reserveCapacity(headerColumnPool.count)
            for (colIndex, view) in headerColumnPool {
                let shifted = colIndex - colDelta
                view.frame.origin.x -= deltaX
                newHeaderPool[shifted] = view
            }
            headerColumnPool = newHeaderPool

            var newAllDay: [Int: UIView] = [:]
            newAllDay.reserveCapacity(allDayColumnContainers.count)
            for (colIndex, container) in allDayColumnContainers {
                let shifted = colIndex - colDelta
                container.frame.origin.x -= deltaX
                newAllDay[shifted] = container
            }
            allDayColumnContainers = newAllDay
            for host in allDayHostControllers {
                host.view.frame.origin.x -= deltaX
            }
            if let oldRange = lastHydratedAllDayRange {
                lastHydratedAllDayRange = (oldRange.lowerBound - colDelta)..<(oldRange.upperBound - colDelta)
            }

            var newMounted: [ScheduleTimelineBlock.ID: MountedCardEntry] = [:]
            newMounted.reserveCapacity(mountedCards.count)
            for (id, entry) in mountedCards {
                let shiftedCol = entry.columnIndex - colDelta
                entry.view.frame.origin.x -= deltaX
                newMounted[id] = MountedCardEntry(
                    view: entry.view,
                    columnIndex: shiftedCol,
                    block: entry.block,
                    lastBlockSize: entry.lastBlockSize
                )
            }
            mountedCards = newMounted
            mountedColumnIndexes = Set(mountedColumnIndexes.map { $0 - colDelta })

            gridCanvasView.horizontalOffset = nextOffset.x
            gridCanvasView.todayColumnIndexes = [todayColumnIndex]
            gridCanvasView.setNeedsDisplay()
        }
        isRecenteringHorizontal = false
    }

    private func scrollToInitialTime(animated: Bool) {
        guard scrollView.bounds.height > 0 else { return }
        let dummyLayout = ScheduleTimelineWeekLayout(startHour: startHour, endHour: endHour, columns: [])
        let rawY = ScheduleTimelineEngine.initialScrollOffsetY(
            layout: dummyLayout,
            hourHeight: Double(hourHeight),
            gridTopInset: Double(gridTopInset),
            containsToday: isTodayVisible,
            calendar: calendar
        )
        let maxY = max(0, scrollView.contentSize.height - scrollView.bounds.height + scrollView.adjustedContentInset.bottom)
        let clampedY = max(-scrollView.adjustedContentInset.top, min(maxY, CGFloat(rawY)))
        scrollView.setContentOffset(CGPoint(x: scrollView.contentOffset.x, y: clampedY), animated: animated)
        syncDrawingProperties()
    }

    // MARK: - Pooled Header & All-Day Subviews

    private func shortWeekdayLabel(for day: Date) -> String {
        let weekdayNum = calendar.component(.weekday, from: day)
        if let cached = shortWeekdayCache[weekdayNum] {
            return cached
        }
        let text = ScheduleWeekday(rawValue: weekdayNum)?.shortTitle(for: language) ?? ""
        shortWeekdayCache[weekdayNum] = text
        return text
    }

    private func updateHeaderPool(forceReconfigure: Bool) {
        let range = visibleColumnRange
        let lower = max(0, range.lowerBound - 2)
        let upper = min(totalVirtualColumns, range.upperBound + 2)
        let desiredRange = lower..<upper
        let colWidth = dayWidth
        let todayCol = todayColumnIndex

        for (colIndex, view) in headerColumnPool where !desiredRange.contains(colIndex) {
            view.isHidden = true
            reusableHeaderViews.append(view)
            headerColumnPool.removeValue(forKey: colIndex)
        }

        for colIndex in desiredRange {
            let x = CGFloat(colIndex) * colWidth
            if let existing = headerColumnPool[colIndex] {
                existing.frame = CGRect(x: x, y: 0, width: colWidth, height: headerHeight)
                if forceReconfigure {
                    configureHeaderView(existing, colIndex: colIndex, todayCol: todayCol)
                }
            } else {
                let colView: IOSTimelineHeaderColumnView
                if let recycled = reusableHeaderViews.popLast() {
                    colView = recycled
                    colView.isHidden = false
                } else {
                    colView = IOSTimelineHeaderColumnView()
                    headerTrackView.addSubview(colView)
                }
                colView.frame = CGRect(x: x, y: 0, width: colWidth, height: headerHeight)
                configureHeaderView(colView, colIndex: colIndex, todayCol: todayCol)
                headerColumnPool[colIndex] = colView
            }
        }
    }

    private func configureHeaderView(_ colView: IOSTimelineHeaderColumnView, colIndex: Int, todayCol: Int) {
        let day = date(forColumnIndex: colIndex)
        let isToday = colIndex == todayCol
        let isSelected = calendar.isDate(day, inSameDayAs: selectedDay)
        let weekdayNum = calendar.component(.weekday, from: day)
        let isWeekend = weekdayNum == 1 || weekdayNum == 7
        let dayText: String
        if visibleCount == 1 {
            dayText = day.formatted(
                Date.FormatStyle().weekday(.abbreviated).day(.twoDigits).month(.abbreviated).locale(language.locale)
            )
        } else {
            dayText = shortWeekdayLabel(for: day)
        }
        let dayNum = "\(calendar.component(.day, from: day))"
        let accessibleDate = day.formatted(
            Date.FormatStyle(date: .complete, time: .omitted).locale(language.locale)
        )
        colView.configure(
            weekdayText: dayText,
            dayNumberText: dayNum,
            accessibleLabel: accessibleDate,
            singleDayMode: visibleCount == 1,
            isToday: isToday,
            isSelected: isSelected,
            isWeekend: isWeekend
        ) { [weak self] in
            guard let self else { return }
            self.onSelectDay?(day)
        }
    }

    private func clearAllDayStrip() {
        allDayHostControllers.forEach { controller in
            controller.willMove(toParent: nil)
            controller.view.removeFromSuperview()
            controller.removeFromParent()
        }
        allDayHostControllers.removeAll(keepingCapacity: true)
        allDayColumnContainers.values.forEach { $0.removeFromSuperview() }
        allDayColumnContainers.removeAll(keepingCapacity: true)
        lastHydratedAllDayRange = nil
        lastRenderedAllDaySpans = nil
    }

    private func allDayTargetRange(for visible: Range<Int>) -> Range<Int> {
        let lower = max(0, visible.lowerBound - allDayOverscan)
        let upper = min(totalVirtualColumns, visible.upperBound + allDayOverscan)
        return lower..<upper
    }

    private func rebuildAllDayStrip(for range: Range<Int>, allowHeightChange: Bool = true) {
        guard !range.isEmpty else {
            clearAllDayStrip()
            return
        }
        let visibleStartDay = date(forColumnIndex: range.lowerBound)
        var courseAllDayByOffset: [Int: [AcademicEventWithCourse]] = [:]
        courseAllDayByOffset.reserveCapacity(range.count)
        for colIndex in range {
            let events = cachedColumn(forColumnIndex: colIndex).allDayEvents
            if !events.isEmpty {
                courseAllDayByOffset[colIndex - range.lowerBound] = events
            }
        }

        let spans = ScheduleTimelineEngine.packAllDaySpans(
            visibleStartDay: visibleStartDay,
            visibleCount: range.count,
            courseAllDayByOffset: courseAllDayByOffset,
            calendarEvents: calendarEvents,
            calendar: calendar
        )
        let colWidth = dayWidth
        let visible = visibleColumnRange
        let visibleSpansForHeight = spans.filter { span in
            let absStart = range.lowerBound + span.startOffset
            let absEnd = range.lowerBound + span.endOffset
            return absEnd >= visible.lowerBound && absStart < visible.upperBound
        }
        let maxLaneCount = (visibleSpansForHeight.map(\.lane).max() ?? -1) + 1
        let maxVisibleLanes = 3
        let displayedRowCount = max(1, min(maxVisibleLanes, maxLaneCount))
        let rowHeight: CGFloat = 22
        let rowStep: CGFloat = 25
        let computedHeight: CGFloat = maxLaneCount > 0
            ? max(minAllDayHeight, CGFloat(displayedRowCount) * rowHeight + CGFloat(max(0, displayedRowCount - 1)) * 3 + 6)
            : minAllDayHeight
        let newHeight: CGFloat = allowHeightChange ? computedHeight : max(minAllDayHeight, currentAllDayHeight)
        let heightChanged = allowHeightChange && abs(newHeight - currentAllDayHeight) > 0.5

        if lastHydratedAllDayRange == range,
           lastRenderedAllDaySpans == spans,
           abs(lastAllDayWidth - colWidth) < 0.1,
           !heightChanged {
            return
        }

        clearAllDayStrip()
        lastHydratedAllDayRange = range
        lastRenderedAllDaySpans = spans
        lastAllDayWidth = colWidth

        let totalMaxLaneCount = (spans.map(\.lane).max() ?? -1) + 1
        let hasOverflow = totalMaxLaneCount > maxVisibleLanes
        let directlyRenderedLanes = hasOverflow ? (maxVisibleLanes - 1) : totalMaxLaneCount
        currentAllDayHeight = newHeight

        let hairline = 1 / max(1, view.traitCollection.displayScale)

        // Vẽ đường phân cách cột mảnh để người dùng dễ chạm đúng ô ngày tạo sự kiện cả ngày.
        for colIndex in range {
            let colContainer = UIView(frame: CGRect(
                x: CGFloat(colIndex) * colWidth,
                y: 0,
                width: colWidth,
                height: newHeight
            ))
            colContainer.isUserInteractionEnabled = false
            let separator = UIView(frame: CGRect(x: 0, y: 0, width: hairline, height: newHeight))
            separator.backgroundColor = UIColor.label.withAlphaComponent(0.07)
            separator.autoresizingMask = [.flexibleHeight]
            colContainer.addSubview(separator)
            allDayTrackView.addSubview(colContainer)
            allDayColumnContainers[colIndex] = colContainer
        }

        for span in spans where span.lane < directlyRenderedLanes {
            let x = CGFloat(range.lowerBound + span.startOffset) * colWidth + 2
            let width = max(14, CGFloat(span.columnSpan) * colWidth - 4)
            let y: CGFloat = 3 + CGFloat(span.lane) * rowStep

            switch span.payload {
            case .calendarEvent(let calEvent):
                let pill = IOSCalendarAllDaySpanPillView(
                    event: calEvent,
                    continuesBefore: span.continuesBefore,
                    continuesAfter: span.continuesAfter,
                    onSelect: { [weak self] in
                        self?.onSelectCalendarAllDayEvent?(calEvent)
                    }
                )
                let host = UIHostingController(rootView: pill)
                host.view.backgroundColor = .clear
                host.safeAreaRegions = []
                host.view.frame = CGRect(x: x, y: y, width: width, height: rowHeight)
                addChild(host)
                allDayTrackView.addSubview(host.view)
                host.didMove(toParent: self)
                allDayHostControllers.append(host)

            case .courseEvent(let item):
                let menuBuilder = self.contextMenuBuilder
                let pill = IOSAllDayPillView(
                    item: item,
                    onSelect: { [weak self] in
                        self?.onSelectEvent?(item)
                    },
                    contextMenuBuilder: { event in
                        menuBuilder(event)
                    }
                )
                let host = UIHostingController(rootView: pill)
                host.view.backgroundColor = .clear
                host.safeAreaRegions = []
                host.view.frame = CGRect(x: x, y: y, width: width, height: rowHeight)
                addChild(host)
                allDayTrackView.addSubview(host.view)
                host.didMove(toParent: self)
                allDayHostControllers.append(host)
            }
        }

        if hasOverflow {
            let overflowSpans = spans.filter { $0.lane >= directlyRenderedLanes }
            let groupedByStart = Dictionary(grouping: overflowSpans, by: \.startOffset)
            let overflowY: CGFloat = 3 + CGFloat(maxVisibleLanes - 1) * rowStep
            for (localStart, items) in groupedByStart {
                let calItems = items.compactMap { span -> CalendarAllDayEvent? in
                    if case .calendarEvent(let ev) = span.payload { return ev }
                    return nil
                }
                let courseItems = items.compactMap { span -> AcademicEventWithCourse? in
                    if case .courseEvent(let ev) = span.payload { return ev }
                    return nil
                }
                let overflowView = IOSAllDayOverflowMenuView(
                    calendarItems: calItems,
                    courseItems: courseItems,
                    language: language,
                    onSelectCalendarEvent: { [weak self] ev in
                        self?.onSelectCalendarAllDayEvent?(ev)
                    },
                    onSelectCourseEvent: { [weak self] item in
                        self?.onSelectEvent?(item)
                    }
                )
                let host = UIHostingController(rootView: overflowView)
                host.view.backgroundColor = .clear
                host.safeAreaRegions = []
                host.view.frame = CGRect(
                    x: CGFloat(range.lowerBound + localStart) * colWidth + 2,
                    y: overflowY,
                    width: max(18, colWidth - 4),
                    height: rowHeight
                )
                addChild(host)
                allDayTrackView.addSubview(host.view)
                host.didMove(toParent: self)
                allDayHostControllers.append(host)
            }
        }

        if heightChanged {
            layoutContainers(forceCardSync: false)
        }
    }

    // MARK: - Scroll-First, Load-After Event Card Hydration

    private func cancelHydration() {
        hydrationGeneration &+= 1
        hydrationDebounceTask?.cancel()
        hydrationDebounceTask = nil
        hydrationTask?.cancel()
        hydrationTask = nil
    }

    private func scheduleHydration(immediate: Bool) {
        cancelHydration()
        let generation = hydrationGeneration
        if immediate {
            hydrationTask = Task { @MainActor [weak self] in
                await self?.runHydrationPipeline(generation: generation)
            }
        } else {
            hydrationDebounceTask = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(80))
                guard let self, !Task.isCancelled, self.hydrationGeneration == generation else { return }
                self.hydrationDebounceTask = nil
                await self.runHydrationPipeline(generation: generation)
            }
        }
    }

    private func runHydrationPipeline(generation: UInt64) async {
        guard !Task.isCancelled, generation == hydrationGeneration else { return }
        let visible = visibleColumnRange
        let pruneRange = max(0, visible.lowerBound - cardMountOverscan)..<min(totalVirtualColumns, visible.upperBound + cardMountOverscan)
        mountCards(for: visible, keepingOnly: pruneRange)

        await Task.yield()
        guard !Task.isCancelled,
              generation == hydrationGeneration,
              !scrollView.isDragging,
              !scrollView.isDecelerating else {
            return
        }

        let prefetchRange = max(0, visible.lowerBound - prefetchOverscan)..<min(totalVirtualColumns, visible.upperBound + prefetchOverscan)
        mountCards(for: prefetchRange, keepingOnly: pruneRange)
        rebuildAllDayStrip(for: allDayTargetRange(for: visible), allowHeightChange: true)
    }

    private func hydrateVisibleAndPrefetch(updateAllDay: Bool) {
        cancelHydration()
        let visible = visibleColumnRange
        let pruneRange = max(0, visible.lowerBound - cardMountOverscan)..<min(totalVirtualColumns, visible.upperBound + cardMountOverscan)
        mountCards(for: visible, keepingOnly: pruneRange)
        if updateAllDay {
            rebuildAllDayStrip(for: allDayTargetRange(for: visible), allowHeightChange: true)
        }
        let generation = hydrationGeneration
        hydrationTask = Task { @MainActor [weak self] in
            await Task.yield()
            guard let self,
                  !Task.isCancelled,
                  self.hydrationGeneration == generation,
                  !self.scrollView.isDragging,
                  !self.scrollView.isDecelerating else {
                return
            }
            let curVisible = self.visibleColumnRange
            let curPrune = max(0, curVisible.lowerBound - self.cardMountOverscan)..<min(self.totalVirtualColumns, curVisible.upperBound + self.cardMountOverscan)
            let prefetchRange = max(0, curVisible.lowerBound - self.prefetchOverscan)..<min(self.totalVirtualColumns, curVisible.upperBound + self.prefetchOverscan)
            self.mountCards(for: prefetchRange, keepingOnly: curPrune)
        }
    }

    private func recycleCardView(_ view: IOSNativeTimelineCardView) {
        view.prepareForReuse()
        view.removeFromSuperview()
        if reusableCardPool.count < maxReusableCardPool {
            reusableCardPool.append(view)
        }
    }

    private func dequeueCardView() -> IOSNativeTimelineCardView {
        if let reused = reusableCardPool.popLast() {
            return reused
        }
        return IOSNativeTimelineCardView(frame: .zero)
    }

    private func clearMountedCards() {
        for entry in mountedCards.values {
            recycleCardView(entry.view)
        }
        mountedCards.removeAll(keepingCapacity: true)
        mountedColumnIndexes.removeAll(keepingCapacity: true)
    }

    private func configureCardView(_ cardView: IOSNativeTimelineCardView, block: ScheduleTimelineBlock, blockSize: CGSize, isPastDimmed: Bool) {
        let menuProvider = nativeContextMenuProvider
        cardView.configure(
            block: block,
            blockSize: blockSize,
            language: language,
            calendar: calendar,
            isPastDimmed: isPastDimmed,
            onSelect: { [weak self] in
                self?.onSelectEvent?(block.event)
            },
            contextMenuProvider: { item in
                menuProvider(item)
            }
        )
    }

    private func mountCards(for targetRange: Range<Int>, keepingOnly keepRange: Range<Int>) {
        mountCards(forIndexes: Array(targetRange), keepingOnly: keepRange)
    }

    private func catchUpCardsDuringScroll(direction: Int) {
        let visible = visibleColumnRange
        let keepRange = max(0, visible.lowerBound - cardMountOverscan)..<min(totalVirtualColumns, visible.upperBound + cardMountOverscan)
        var candidates: [Int] = []
        candidates.reserveCapacity(visible.count + 1)

        if direction >= 0 {
            for col in visible where !mountedColumnIndexes.contains(col) {
                candidates.append(col)
            }
            let lookahead = visible.upperBound
            if lookahead < totalVirtualColumns && !mountedColumnIndexes.contains(lookahead) {
                candidates.append(lookahead)
            }
        } else {
            for col in visible.reversed() where !mountedColumnIndexes.contains(col) {
                candidates.append(col)
            }
            let lookahead = visible.lowerBound - 1
            if lookahead >= 0 && !mountedColumnIndexes.contains(lookahead) {
                candidates.append(lookahead)
            }
        }

        let maxPerFrame = 2
        let batch = candidates.count > maxPerFrame ? Array(candidates.prefix(maxPerFrame)) : candidates
        if !batch.isEmpty || mountedColumnIndexes.contains(where: { !keepRange.contains($0) }) {
            mountCards(forIndexes: batch, keepingOnly: keepRange)
        }
        let needsAllDayCatchUp: Bool
        if let hydrated = lastHydratedAllDayRange {
            needsAllDayCatchUp = visible.lowerBound < hydrated.lowerBound || visible.upperBound > hydrated.upperBound
        } else {
            needsAllDayCatchUp = true
        }
        if needsAllDayCatchUp {
            rebuildAllDayStrip(for: allDayTargetRange(for: visible), allowHeightChange: false)
        }
    }

    private func mountCards(forIndexes targetIndexes: [Int], keepingOnly keepRange: Range<Int>) {
        let now = Date()
        var removedIDs: [ScheduleTimelineBlock.ID] = []
        for (id, entry) in mountedCards where !keepRange.contains(entry.columnIndex) {
            recycleCardView(entry.view)
            removedIDs.append(id)
        }
        for id in removedIDs {
            mountedCards.removeValue(forKey: id)
        }
        mountedColumnIndexes = mountedColumnIndexes.filter { keepRange.contains($0) }

        for colIndex in targetIndexes where !mountedColumnIndexes.contains(colIndex) {
            let column = cachedColumn(forColumnIndex: colIndex)
            for block in column.blocks {
                let frame = frameForBlock(block, columnIndex: colIndex)
                let isPast = block.event.event.effectiveEndDate < now && !block.event.event.needsAttention(at: now)
                if let existing = mountedCards[block.id] {
                    existing.view.frame = frame
                    configureCardView(existing.view, block: block, blockSize: frame.size, isPastDimmed: isPast)
                    mountedCards[block.id] = MountedCardEntry(
                        view: existing.view,
                        columnIndex: colIndex,
                        block: block,
                        lastBlockSize: frame.size
                    )
                } else {
                    let cardView = dequeueCardView()
                    cardView.frame = frame
                    configureCardView(cardView, block: block, blockSize: frame.size, isPastDimmed: isPast)
                    cardsLayer.addSubview(cardView)
                    mountedCards[block.id] = MountedCardEntry(
                        view: cardView,
                        columnIndex: colIndex,
                        block: block,
                        lastBlockSize: frame.size
                    )
                }
            }
            mountedColumnIndexes.insert(colIndex)
        }
    }

    private func repositionMountedCards(forceRootViewUpdate: Bool = false) {
        for (id, entry) in mountedCards {
            let frame = frameForBlock(entry.block, columnIndex: entry.columnIndex)
            entry.view.frame = frame
            if forceRootViewUpdate {
                let now = Date()
                let isPast = entry.block.event.event.effectiveEndDate < now && !entry.block.event.event.needsAttention(at: now)
                configureCardView(entry.view, block: entry.block, blockSize: frame.size, isPastDimmed: isPast)
            } else {
                entry.view.updateMetricsIfNeeded(for: frame.size)
            }
            mountedCards[id] = MountedCardEntry(
                view: entry.view,
                columnIndex: entry.columnIndex,
                block: entry.block,
                lastBlockSize: frame.size
            )
        }
    }

    private func frameForBlock(_ block: ScheduleTimelineBlock, columnIndex: Int) -> CGRect {
        let colWidth = dayWidth
        let horizontalInset: CGFloat = 1.5
        let colGap: CGFloat = 2
        let colCount = CGFloat(max(1, block.columnCount))
        let usableWidth = max(12, colWidth - horizontalInset * 2)
        let totalGap = CGFloat(max(0, block.columnCount - 1)) * colGap
        let slotWidth = max(8, (usableWidth - totalGap) / colCount)
        let rawLocalX = horizontalInset + CGFloat(block.columnIndex) * (slotWidth + colGap)
        let maxLocalX = max(horizontalInset, colWidth - horizontalInset - 8)
        let clampedLocalX = min(rawLocalX, maxLocalX)
        let clampedWidth = min(slotWidth, max(8, colWidth - horizontalInset - clampedLocalX))
        let x = CGFloat(columnIndex) * colWidth + clampedLocalX
        let y = gridTopInset + CGFloat(block.startMinute - startHour * 60) / 60.0 * hourHeight
        let rawHeight = CGFloat(block.visualEndMinute - block.startMinute) / 60.0 * hourHeight
        let height = max(block.isPointInTime ? 34 : 22, rawHeight - 1.5)
        return CGRect(x: x, y: y, width: clampedWidth, height: height)
    }

    // MARK: - UIScrollViewDelegate (Axis Lock + Unbounded Virtual Scrolling)

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        guard !isRecenteringHorizontal, !isEnforcingAxisLock else { return }

        var origin = scrollView.contentOffset

        if scrollView.isDragging {
            let dx = origin.x - dragStartOffset.x
            let dy = origin.y - dragStartOffset.y
            if activeScrollAxis == nil && (abs(dx) > 2 || abs(dy) > 2) {
                let velocity = scrollView.panGestureRecognizer.velocity(in: scrollView)
                if abs(velocity.x) > 10 || abs(velocity.y) > 10 {
                    activeScrollAxis = abs(velocity.x) >= abs(velocity.y) ? .horizontal : .vertical
                } else {
                    activeScrollAxis = abs(dx) >= abs(dy) ? .horizontal : .vertical
                }
            }
        }

        if let axis = activeScrollAxis {
            switch axis {
            case .horizontal:
                if abs(origin.y - dragStartOffset.y) > 0.01 {
                    origin.y = dragStartOffset.y
                    isEnforcingAxisLock = true
                    scrollView.contentOffset.y = dragStartOffset.y
                    isEnforcingAxisLock = false
                }
            case .vertical:
                if abs(origin.x - dragStartOffset.x) > 0.01 {
                    origin.x = dragStartOffset.x
                    isEnforcingAxisLock = true
                    scrollView.contentOffset.x = dragStartOffset.x
                    isEnforcingAxisLock = false
                }
            }
        }

        let prevX = lastScrollOrigin.x
        let xChanged = abs(origin.x - prevX) > 0.01
        let yChanged = abs(origin.y - lastScrollOrigin.y) > 0.01
        guard xChanged || yChanged else { return }
        lastScrollOrigin = origin

        if xChanged {
            headerTrackView.frame.origin.x = -origin.x
            allDayTrackView.frame.origin.x = -origin.x
            gridCanvasView.horizontalOffset = origin.x
            updateHeaderPool(forceReconfigure: false)
            if scrollView.isDragging && !scrollView.isDecelerating {
                invisibleRecenterIfNeeded(forceThreshold: recenterDragThreshold)
            }
            catchUpCardsDuringScroll(direction: origin.x >= prevX ? 1 : -1)
        }

        if yChanged {
            timeAxisView.verticalOffset = origin.y
            timeAxisView.setNeedsDisplay()
            gridCanvasView.verticalOffset = origin.y
        }
        gridCanvasView.setNeedsDisplay()
    }

    func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
        cancelHydration()
        dragStartOffset = scrollView.contentOffset
        activeScrollAxis = nil
    }

    func scrollViewWillEndDragging(
        _ scrollView: UIScrollView,
        withVelocity velocity: CGPoint,
        targetContentOffset: UnsafeMutablePointer<CGPoint>
    ) {
        let colWidth = max(1, dayWidth)
        if activeScrollAxis == nil {
            let dx = scrollView.contentOffset.x - dragStartOffset.x
            let dy = scrollView.contentOffset.y - dragStartOffset.y
            if abs(dx) > 1 || abs(dy) > 1 || abs(velocity.x) > 0.1 || abs(velocity.y) > 0.1 {
                activeScrollAxis = abs(velocity.x) >= abs(velocity.y) ? .horizontal : .vertical
            }
        }

        switch activeScrollAxis {
        case .vertical:
            targetContentOffset.pointee.x = dragStartOffset.x
            return
        case .horizontal:
            targetContentOffset.pointee.y = dragStartOffset.y
        case nil:
            return
        }

        let currentX = scrollView.contentOffset.x
        let projectedX = targetContentOffset.pointee.x

        if abs(currentX - dragStartOffset.x) < 1.5 && abs(velocity.x) < 0.15 {
            targetContentOffset.pointee.x = (dragStartOffset.x / colWidth).rounded() * colWidth
            return
        }

        let startColOffset = Double(dragStartOffset.x / colWidth)
        let currentColOffset = Double(currentX / colWidth)
        let projectedColOffset = Double(projectedX / colWidth)
        let targetCol = ScheduleTimelineEngine.projectedUnboundedDayOffset(
            startOffset: startColOffset,
            currentOffset: currentColOffset,
            projectedOffset: projectedColOffset,
            snapThreshold: 0.22,
            velocityHint: Double(velocity.x)
        )
        let clampedCol = max(0, min(totalVirtualColumns - visibleCount, targetCol))
        targetContentOffset.pointee.x = CGFloat(clampedCol) * colWidth
    }

    func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) {
        finishScrollInteraction()
    }

    func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
        if !decelerate {
            finishScrollInteraction()
        }
    }

    private func finishScrollInteraction() {
        let settledAxis = activeScrollAxis
        activeScrollAxis = nil
        let visible = visibleColumnRange
        let needsHydration = visible.contains(where: { !mountedColumnIndexes.contains($0) })
            || lastHydratedAllDayRange != visible
        if settledAxis == .horizontal || settledAxis == nil {
            invisibleRecenterIfNeeded(forceThreshold: recenterIdleThreshold)
            let colWidth = max(1, dayWidth)
            let settledCol = Int((scrollView.contentOffset.x / colWidth).rounded())
            let settledDay = date(forColumnIndex: settledCol)
            cornerLabel.text = timeZoneShortLabel(for: settledDay)
            reportVisibleStartDay(settledDay)
            scheduleHydration(immediate: true)
        } else if needsHydration {
            scheduleHydration(immediate: true)
        }
    }

    // MARK: - Gestures

    @objc private func handleDoubleTapResetZoom() {
        let viewportMidY = scrollView.bounds.height * 0.5
        let newHeight = defaultHourHeight
        let oldHeight = hourHeight
        guard abs(newHeight - oldHeight) > 0.1 else { return }

        let targetOffsetY = ScheduleTimelineEngine.anchoredZoomOffset(
            currentOffsetY: Double(scrollView.contentOffset.y),
            anchorViewportY: Double(viewportMidY),
            gridTopInset: Double(gridTopInset),
            oldHourHeight: Double(oldHeight),
            newHourHeight: Double(newHeight),
            contentHeight: Double(gridTopInset + CGFloat(totalHours) * newHeight + gridBottomInset),
            viewportHeight: Double(scrollView.bounds.height),
            topContentInset: Double(scrollView.adjustedContentInset.top),
            bottomContentInset: Double(scrollView.adjustedContentInset.bottom)
        )

        UIView.animate(withDuration: 0.22, delay: 0, options: [.curveEaseOut]) {
            self.hourHeight = newHeight
            self.layoutContainers(forceCardSync: false)
            self.scrollView.setContentOffset(CGPoint(x: self.scrollView.contentOffset.x, y: CGFloat(targetOffsetY)), animated: false)
        }
        dragStartOffset = scrollView.contentOffset
        onCommitHourHeight?(Double(newHeight))
    }

    @objc private func handlePinch(_ recognizer: UIPinchGestureRecognizer) {
        switch recognizer.state {
        case .began:
            pinchBaseHourHeight = hourHeight
            scrollView.panGestureRecognizer.isEnabled = false
        case .changed:
            let newHeight = max(effectiveMinHourHeight, min(maxHourHeight, pinchBaseHourHeight * recognizer.scale))
            let oldHeight = hourHeight
            guard abs(newHeight - oldHeight) >= 0.05 else { return }

            let pinchViewportY = recognizer.location(in: scrollView).y - scrollView.contentOffset.y
            let newContentHeight = max(scrollView.bounds.height, gridTopInset + CGFloat(totalHours) * newHeight + gridBottomInset)
            let targetOffsetY = ScheduleTimelineEngine.anchoredZoomOffset(
                currentOffsetY: Double(scrollView.contentOffset.y),
                anchorViewportY: Double(pinchViewportY),
                gridTopInset: Double(gridTopInset),
                oldHourHeight: Double(oldHeight),
                newHourHeight: Double(newHeight),
                contentHeight: Double(newContentHeight),
                viewportHeight: Double(scrollView.bounds.height),
                topContentInset: Double(scrollView.adjustedContentInset.top),
                bottomContentInset: Double(scrollView.adjustedContentInset.bottom)
            )

            UIView.performWithoutAnimation {
                hourHeight = newHeight
                let contentWidth = CGFloat(totalVirtualColumns) * dayWidth
                contentContainer.frame = CGRect(x: 0, y: 0, width: contentWidth, height: newContentHeight)
                cardsLayer.frame = contentContainer.bounds
                scrollView.contentSize = CGSize(width: contentWidth, height: newContentHeight)
                let nextOrigin = CGPoint(x: scrollView.contentOffset.x, y: CGFloat(targetOffsetY))
                isEnforcingAxisLock = true
                scrollView.setContentOffset(nextOrigin, animated: false)
                isEnforcingAxisLock = false
                lastScrollOrigin = nextOrigin
                dragStartOffset = nextOrigin
                repositionMountedCards()
                syncDrawingProperties()
            }
        case .ended, .cancelled, .failed:
            scrollView.panGestureRecognizer.isEnabled = true
            lastScrollOrigin = scrollView.contentOffset
            dragStartOffset = scrollView.contentOffset
            onCommitHourHeight?(Double(hourHeight))
        default:
            break
        }
    }

    @objc private func handleEmptySlotTap(_ recognizer: UITapGestureRecognizer) {
        guard canAddEvent, recognizer.state == .ended else { return }
        let point = recognizer.location(in: cardsLayer)
        let colIndex = Int(floor(point.x / max(1, dayWidth)))
        guard colIndex >= 0, colIndex < totalVirtualColumns else { return }

        let yInGrid = point.y - gridTopInset
        let tappedDate = ScheduleTimelineEngine.dateForTap(
            yOffset: Double(yInGrid),
            hourHeight: Double(hourHeight),
            startHour: startHour,
            endHour: endHour,
            day: date(forColumnIndex: colIndex),
            snapMinutes: 15,
            calendar: calendar
        )
        onTapEmptySlot?(tappedDate)
    }

    @objc private func handleAllDaySlotTap(_ recognizer: UITapGestureRecognizer) {
        guard recognizer.state == .ended else { return }
        let point = recognizer.location(in: allDayTrackView)
        let colIndex = Int(floor(point.x / max(1, dayWidth)))
        guard colIndex >= 0, colIndex < totalVirtualColumns else { return }
        onTapAllDaySlot?(date(forColumnIndex: colIndex))
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        if gestureRecognizer is UITapGestureRecognizer {
            if gestureRecognizer.view === allDayTrackView {
                let point = touch.location(in: allDayTrackView)
                for host in allDayHostControllers where host.view.frame.contains(point) {
                    return false
                }
                return true
            }
            let point = touch.location(in: cardsLayer)
            for entry in mountedCards.values {
                if entry.view.frame.contains(point) || (touch.view?.isDescendant(of: entry.view) == true) {
                    return false
                }
            }
        }
        return true
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {
        gestureRecognizer is UIPinchGestureRecognizer
    }
}

private struct IOSAllDayPillView<MenuContent: View>: View {
    let item: AcademicEventWithCourse
    let onSelect: () -> Void
    @ViewBuilder let contextMenuBuilder: (AcademicEventWithCourse) -> MenuContent

    @Environment(\.colorScheme) private var colorScheme

    private var isPastDimmed: Bool {
        item.event.effectiveEndDate < Date() && !item.event.needsAttention()
    }

    var body: some View {
        let tint = DashboardUI.color(for: item.event.kind)
        Button(action: onSelect) {
            HStack(spacing: 4) {
                Rectangle()
                    .fill(tint.opacity(isPastDimmed ? 0.72 : 1))
                    .frame(width: 3)
                Text(item.event.title)
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(.primary.opacity(isPastDimmed ? 0.76 : 1))
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background {
                ZStack {
                    Color(uiColor: .systemBackground)
                    tint.opacity((colorScheme == .dark ? 0.18 : 0.10) * (isPastDimmed ? 0.72 : 1))
                }
                .clipShape(.rect(cornerRadius: 6))
            }
        }
        .buttonStyle(.plain)
        .contextMenu {
            contextMenuBuilder(item)
        }
    }
}

private struct IOSCalendarAllDaySpanPillView: View {
    let event: CalendarAllDayEvent
    let continuesBefore: Bool
    let continuesAfter: Bool
    let onSelect: () -> Void

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let tint = Color(hex: event.colorHex)
        let leadingRadius: CGFloat = continuesBefore ? 2 : 5
        let trailingRadius: CGFloat = continuesAfter ? 2 : 5
        let shape = UnevenRoundedRectangle(
            topLeadingRadius: leadingRadius,
            bottomLeadingRadius: leadingRadius,
            bottomTrailingRadius: trailingRadius,
            topTrailingRadius: trailingRadius,
            style: .continuous
        )
        Button(action: onSelect) {
            HStack(spacing: 4) {
                if event.isHoliday {
                    Image(systemName: "calendar.badge.clock")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(tint)
                } else {
                    Circle()
                        .fill(tint)
                        .frame(width: 5, height: 5)
                }
                Text(event.title)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 6)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background {
                ZStack {
                    Color(uiColor: .systemBackground)
                    tint.opacity(colorScheme == .dark ? 0.24 : 0.14)
                }
                .clipShape(shape)
            }
            .overlay {
                shape.strokeBorder(tint.opacity(colorScheme == .dark ? 0.55 : 0.35), lineWidth: 0.75)
            }
        }
        .buttonStyle(.plain)
    }
}

private struct IOSAllDayOverflowMenuView: View {
    let calendarItems: [CalendarAllDayEvent]
    let courseItems: [AcademicEventWithCourse]
    let language: AppLanguage
    let onSelectCalendarEvent: (CalendarAllDayEvent) -> Void
    let onSelectCourseEvent: (AcademicEventWithCourse) -> Void

    private var totalCount: Int {
        calendarItems.count + courseItems.count
    }

    var body: some View {
        Menu {
            ForEach(calendarItems) { ev in
                Button {
                    onSelectCalendarEvent(ev)
                } label: {
                    if ev.isHoliday {
                        Label(ev.title, systemImage: "calendar.badge.clock")
                    } else {
                        Text(ev.title)
                    }
                }
            }
            if !calendarItems.isEmpty && !courseItems.isEmpty {
                Divider()
            }
            ForEach(courseItems) { item in
                Button(item.event.title) {
                    onSelectCourseEvent(item)
                }
            }
        } label: {
            Text(language.pick("+\(totalCount) thêm", "+\(totalCount) more"))
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .padding(.horizontal, 6)
                .background(Color(uiColor: .tertiarySystemFill), in: .rect(cornerRadius: 4))
        }
        .accessibilityLabel(language.pick("Còn \(totalCount) sự kiện cả ngày", "\(totalCount) more all-day events"))
    }
}

@MainActor
private final class IOSTimelineHeaderColumnView: UIView {
    private let button = UIButton(type: .custom)
    private let contentStack = UIStackView()
    private let weekdayLabel = UILabel()
    private let dayBadgeContainer = UIView()
    private let dayNumberLabel = UILabel()
    private var onTap: (() -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        setup()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setup() {
        contentStack.axis = .horizontal
        contentStack.alignment = .center
        contentStack.spacing = 4
        contentStack.isUserInteractionEnabled = false
        contentStack.accessibilityElementsHidden = true
        addSubview(contentStack)

        weekdayLabel.font = .systemFont(ofSize: 12, weight: .medium)
        weekdayLabel.isAccessibilityElement = false
        contentStack.addArrangedSubview(weekdayLabel)

        dayBadgeContainer.layer.cornerRadius = 11
        dayBadgeContainer.layer.cornerCurve = .continuous
        contentStack.addArrangedSubview(dayBadgeContainer)

        dayNumberLabel.font = .monospacedDigitSystemFont(ofSize: 12, weight: .bold)
        dayNumberLabel.textAlignment = .center
        dayNumberLabel.isAccessibilityElement = false
        dayBadgeContainer.addSubview(dayNumberLabel)

        button.addTarget(self, action: #selector(handleTap), for: .touchUpInside)
        addSubview(button)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        button.frame = bounds

        let stackSize = contentStack.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize)
        contentStack.frame = CGRect(
            x: max(2, (bounds.width - stackSize.width) / 2),
            y: (bounds.height - stackSize.height) / 2,
            width: min(bounds.width - 4, stackSize.width),
            height: stackSize.height
        )
    }

    func configure(
        weekdayText: String,
        dayNumberText: String,
        accessibleLabel: String,
        singleDayMode: Bool,
        isToday: Bool,
        isSelected: Bool,
        isWeekend: Bool,
        onTap: @escaping () -> Void
    ) {
        self.onTap = onTap

        if singleDayMode {
            weekdayLabel.text = weekdayText
            weekdayLabel.textColor = isToday ? .systemRed : (isWeekend ? .secondaryLabel : .label)
            weekdayLabel.font = .systemFont(ofSize: 13, weight: isToday ? .semibold : .medium)
            dayBadgeContainer.isHidden = true
        } else {
            weekdayLabel.text = weekdayText
            weekdayLabel.textColor = isToday ? .systemRed : (isWeekend ? .secondaryLabel : (isSelected ? .label : .secondaryLabel))
            weekdayLabel.font = .systemFont(ofSize: 12, weight: isToday || isSelected ? .semibold : .medium)

            dayBadgeContainer.isHidden = false
            dayNumberLabel.text = dayNumberText
            dayBadgeContainer.backgroundColor = isToday ? .systemRed : .clear
            dayNumberLabel.textColor = isToday ? .white : (isWeekend ? .secondaryLabel : .label)

            let badgeSize: CGFloat = 22
            dayBadgeContainer.constraints.forEach { dayBadgeContainer.removeConstraint($0) }
            NSLayoutConstraint.activate([
                dayBadgeContainer.widthAnchor.constraint(equalToConstant: badgeSize),
                dayBadgeContainer.heightAnchor.constraint(equalToConstant: badgeSize)
            ])
            dayNumberLabel.frame = CGRect(x: 0, y: 0, width: badgeSize, height: badgeSize)
        }

        button.accessibilityLabel = accessibleLabel
        button.accessibilityTraits = isSelected ? [.button, .selected] : [.button]
        setNeedsLayout()
    }

    @objc private func handleTap() {
        onTap?()
    }
}

@MainActor
private final class IOSTimeAxisDrawingView: UIView {
    var startHour: Int = 0
    var endHour: Int = 24
    var hourHeight: CGFloat = 58
    var gridTopInset: CGFloat = 12
    var verticalOffset: CGFloat = 0
    var showCurrentTimeBadge: Bool = false
    var calendar: Calendar = StudentDashboardEngine.hanuCalendar

    override func draw(_ rect: CGRect) {
        guard let ctx = UIGraphicsGetCurrentContext() else { return }
        UIColor.systemBackground.setFill()
        ctx.fill(rect)

        let now = Date()
        let currentMinutes = showCurrentTimeBadge
            ? ScheduleTimelineEngine.currentTimeMinutes(now: now, startHour: startHour, endHour: endHour, calendar: calendar)
            : nil

        let labelFont = UIFont.monospacedDigitSystemFont(ofSize: 11, weight: .regular)
        let labelAttrs: [NSAttributedString.Key: Any] = [
            .font: labelFont,
            .foregroundColor: UIColor.secondaryLabel
        ]

        let trailingPad: CGFloat = 8
        for hour in startHour...endHour {
            if ScheduleTimelineEngine.shouldHideHourLabel(
                hour: hour,
                currentMinutes: currentMinutes,
                hourHeight: Double(hourHeight),
                minClearancePt: 18
            ) {
                continue
            }

            let y = gridTopInset + CGFloat(hour - startHour) * hourHeight - verticalOffset
            guard y >= -12 && y <= rect.height + 12 else { continue }

            let text = String(format: "%02d:00", hour) as NSString
            let size = text.size(withAttributes: labelAttrs)
            let drawRect = CGRect(
                x: max(2, rect.width - trailingPad - size.width),
                y: y - size.height * 0.5,
                width: size.width,
                height: size.height
            )
            text.draw(in: drawRect, withAttributes: labelAttrs)
        }

        if let currentMinutes {
            let y = gridTopInset + CGFloat(currentMinutes - Double(startHour * 60)) / 60.0 * hourHeight - verticalOffset
            if y >= -10 && y <= rect.height + 10 {
                let text = ScheduleTimelineEngine.formattedClockTime(now, calendar: calendar) as NSString
                let badgeFont = UIFont.monospacedDigitSystemFont(ofSize: 10.5, weight: .bold)
                let badgeAttrs: [NSAttributedString.Key: Any] = [
                    .font: badgeFont,
                    .foregroundColor: UIColor.white
                ]
                let textSize = text.size(withAttributes: badgeAttrs)
                let pillW = textSize.width + 8
                let pillH = textSize.height + 3
                let pillRect = CGRect(
                    x: max(2, rect.width - trailingPad + 2 - pillW),
                    y: y - pillH * 0.5,
                    width: pillW,
                    height: pillH
                )
                let path = UIBezierPath(roundedRect: pillRect, cornerRadius: 4)
                UIColor.systemRed.setFill()
                path.fill()

                let textRect = CGRect(
                    x: pillRect.minX + 4,
                    y: pillRect.minY + 1.5,
                    width: textSize.width,
                    height: textSize.height
                )
                text.draw(in: textRect, withAttributes: badgeAttrs)
            }
        }
    }
}

@MainActor
private final class IOSTimelineGridCanvasView: UIView {
    var startHour: Int = 0
    var endHour: Int = 24
    var hourHeight: CGFloat = 58
    var gridTopInset: CGFloat = 12
    var dayWidth: CGFloat = 100
    var horizontalOffset: CGFloat = 0
    var verticalOffset: CGFloat = 0
    var totalColumnCount: Int = 17
    var todayColumnIndexes: [Int] = []
    var calendar: Calendar = StudentDashboardEngine.hanuCalendar

    override func draw(_ rect: CGRect) {
        guard let ctx = UIGraphicsGetCurrentContext() else { return }
        UIColor.systemBackground.setFill()
        ctx.fill(rect)

        let scale = max(1, traitCollection.displayScale)
        let hairline = 1.0 / scale
        let lineColor = UIColor.label.withAlphaComponent(0.07)

        let gridBottomY = gridTopInset + CGFloat(max(1, endHour - startHour)) * hourHeight - verticalOffset

        // Vertical day separators (visible viewport slice only)
        ctx.setLineWidth(hairline)
        ctx.setStrokeColor(lineColor.cgColor)
        let safeDayWidth = max(1, dayWidth)
        let firstCol = max(0, Int(floor(horizontalOffset / safeDayWidth)))
        let lastCol = min(totalColumnCount, Int(ceil((horizontalOffset + rect.width) / safeDayWidth)))
        if firstCol <= lastCol {
            for col in firstCol...lastCol {
                let rawX = CGFloat(col) * dayWidth - horizontalOffset
                let alignedX = (floor(rawX * scale) + 0.5) / scale
                ctx.move(to: CGPoint(x: alignedX, y: 0))
                ctx.addLine(to: CGPoint(x: alignedX, y: rect.height))
            }
        }
        ctx.strokePath()

        // Horizontal hour lines (visible viewport slice only)
        ctx.setStrokeColor(lineColor.cgColor)
        for hour in startHour...endHour {
            let rawY = gridTopInset + CGFloat(hour - startHour) * hourHeight - verticalOffset
            guard rawY >= -2 && rawY <= rect.height + 2 else { continue }
            let alignedY = (floor(rawY * scale) + 0.5) / scale
            ctx.move(to: CGPoint(x: 0, y: alignedY))
            ctx.addLine(to: CGPoint(x: rect.width, y: alignedY))
        }
        ctx.strokePath()

        // Current time indicator
        if !todayColumnIndexes.isEmpty,
           let currentMinutes = ScheduleTimelineEngine.currentTimeMinutes(
                now: Date(),
                startHour: startHour,
                endHour: endHour,
                calendar: calendar
           ) {
            let y = min(gridBottomY, gridTopInset + CGFloat(currentMinutes - Double(startHour * 60)) / 60.0 * hourHeight - verticalOffset)
            guard y >= -6 && y <= rect.height + 6 else { return }

            ctx.setLineWidth(1.0)
            ctx.setStrokeColor(UIColor.systemRed.withAlphaComponent(0.24).cgColor)
            ctx.move(to: CGPoint(x: 0, y: y))
            ctx.addLine(to: CGPoint(x: rect.width, y: y))
            ctx.strokePath()

            for colIndex in todayColumnIndexes {
                let startX = CGFloat(colIndex) * dayWidth - horizontalOffset
                let endX = startX + dayWidth
                guard endX >= -6 && startX <= rect.width + 6 else { continue }

                ctx.setLineWidth(1.75)
                ctx.setStrokeColor(UIColor.systemRed.cgColor)
                ctx.move(to: CGPoint(x: startX + 3, y: y))
                ctx.addLine(to: CGPoint(x: endX, y: y))
                ctx.strokePath()

                let dotRect = CGRect(x: startX, y: y - 3, width: 6, height: 6)
                ctx.setFillColor(UIColor.systemRed.cgColor)
                ctx.fillEllipse(in: dotRect)
            }
        }
    }
}
