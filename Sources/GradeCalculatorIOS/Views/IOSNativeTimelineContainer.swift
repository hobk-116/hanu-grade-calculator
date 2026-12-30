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
    let bottomObstruction: CGFloat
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
            bottomObstruction: bottomObstruction,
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
    private let allDayOverscan = 4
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

    private var swiftUIBottomObstruction: CGFloat?
    private var lastEffectiveBottomInset: CGFloat = 0
    private var lastViewportHeight: CGFloat = 0
    private var wasAtMinimumZoom = false
    private var isPinching = false

    private var effectiveBottomObstruction: CGFloat {
        max(0, max(swiftUIBottomObstruction ?? 0, view.safeAreaInsets.bottom))
    }

    private var visibleViewportHeight: CGFloat {
        max(1, scrollView.bounds.height - scrollView.adjustedContentInset.top - scrollView.adjustedContentInset.bottom)
    }

    private func resolvedContentHeight(for targetHourHeight: CGFloat) -> CGFloat {
        max(visibleViewportHeight, gridTopInset + CGFloat(totalHours) * targetHourHeight + gridBottomInset)
    }

    private var verticalOffsetBounds: (minY: CGFloat, maxY: CGFloat) {
        let minY = -scrollView.adjustedContentInset.top
        let maxY = max(minY, scrollView.contentSize.height - scrollView.bounds.height + scrollView.adjustedContentInset.bottom)
        return (minY, maxY)
    }

    private var effectiveMinHourHeight: CGFloat {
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
    private let initialRequestedHourHeight: CGFloat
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
    private var columnDateCache: [Int: Date] = [:]
    private var cachedTodayColumnIndex: Int?
    private var lastHeaderDesiredRange: Range<Int>?
    private var lastHeaderColWidth: CGFloat = 0

    private var allDayIndex: ScheduleTimelineAllDayIndex = .empty
    private var allDaySeparatorLayers: [CALayer] = []
    private var mountedAllDayPills: [String: IOSNativeAllDayPillView] = [:]
    private var mountedAllDayOverflows: [Int: IOSNativeAllDayOverflowButton] = [:]
    private var reusableAllDayPillPool: [IOSNativeAllDayPillView] = []
    private let maxReusableAllDayPillPool = 32
    private var reusableAllDayOverflowPool: [IOSNativeAllDayOverflowButton] = []
    private let maxReusableAllDayOverflowPool = 16
    private var cachedAllDaySeparatorCGColor: CGColor = UIColor.label.withAlphaComponent(0.07).cgColor
    private var currentAllDayHeight: CGFloat = 26
    private var lastHydratedAllDayRange: Range<Int>?
    private var lastRenderedAllDaySpans: [TimelineAllDaySpanItem]?
    private var lastAllDayWidth: CGFloat = 0

    private var dayColumnCache: [Date: ScheduleTimelineDayColumn] = [:]
    private var dayColumnCacheOrder: [Date] = []

    private var mountedCards: [ScheduleTimelineBlock.ID: MountedCardEntry] = [:]
    private var reusableCardPool: [IOSNativeTimelineCardView] = []
    private let maxReusableCardPool = 48
    private var rollingHydrator = ScheduleTimelineRollingHydrator()
    private var hydrationDisplayLink: CADisplayLink?
    private var hydrationDisplayLinkProxy: IOSHydrationDisplayLinkProxy?
    private var needsIdleHydration = false
    private var lastHydrationDirection = 1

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
        let initialRequestedHourHeight = max(floorHourHeight, min(maxHourHeight, initialHourHeight))
        self.initialRequestedHourHeight = initialRequestedHourHeight
        self.hourHeight = initialRequestedHourHeight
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

    isolated deinit {
        hydrationDisplayLink?.invalidate()
        hydrationDisplayLink = nil
        hydrationDisplayLinkProxy = nil
        minuteTask?.cancel()
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        cachedAllDaySeparatorCGColor = UIColor.label.withAlphaComponent(0.07).resolvedColor(with: traitCollection).cgColor
        setupHierarchy()
        setContentScrollView(scrollView, for: .bottom)
        setupGestures()
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (self: IOSTimelineViewController, _) in
            self.cachedAllDaySeparatorCGColor = UIColor.label.withAlphaComponent(0.07).resolvedColor(with: self.traitCollection).cgColor
            self.updateAllDaySeparators()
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

    override func viewSafeAreaInsetsDidChange() {
        super.viewSafeAreaInsetsDidChange()
        view.setNeedsLayout()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        layoutContainers(forceCardSync: true)
    }

    private func setupHierarchy() {
        headerContainer.backgroundColor = .systemBackground
        view.addSubview(headerContainer)

        cornerLabel.font = .monospacedDigitSystemFont(ofSize: 10, weight: .medium)
        cornerLabel.textColor = .tertiaryLabel
        cornerLabel.textAlignment = .right
        cornerLabel.isUserInteractionEnabled = true
        headerContainer.addSubview(cornerLabel)

        headerClipView.clipsToBounds = true
        headerContainer.addSubview(headerClipView)
        headerClipView.addSubview(headerTrackView)

        headerSeparator.backgroundColor = UIColor.separator.withAlphaComponent(0.35)
        headerContainer.addSubview(headerSeparator)

        allDayContainer.backgroundColor = .systemBackground
        allDayContainer.isHidden = false
        view.addSubview(allDayContainer)

        allDayTitleLabel.font = .systemFont(ofSize: 10, weight: .medium)
        allDayTitleLabel.textColor = .tertiaryLabel
        allDayTitleLabel.textAlignment = .right
        allDayContainer.addSubview(allDayTitleLabel)

        allDayClipView.clipsToBounds = true
        allDayContainer.addSubview(allDayClipView)
        allDayClipView.addSubview(allDayTrackView)

        allDaySeparator.backgroundColor = UIColor.separator.withAlphaComponent(0.55)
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

        scrollView.contentInsetAdjustmentBehavior = .never
        scrollView.automaticallyAdjustsScrollIndicatorInsets = false
        scrollView.delegate = self
        scrollView.isDirectionalLockEnabled = true
        scrollView.isPagingEnabled = false
        scrollView.decelerationRate = .fast
        scrollView.showsHorizontalScrollIndicator = false
        scrollView.showsVerticalScrollIndicator = true
        scrollView.bounces = true
        scrollView.alwaysBounceVertical = false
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
            cachedTodayColumnIndex = nil
            updateHeaderPool(forceReconfigure: true)
            refreshCurrentTimeDrawing()
        } else {
            refreshCurrentTimeDrawing()
        }
    }

    private func date(forColumnIndex colIndex: Int) -> Date {
        if let date = columnDateCache[colIndex] { return date }
        let offset = colIndex - virtualCenterIndex
        let result = calendar.date(byAdding: .day, value: offset, to: originDay)
            ?? originDay.addingTimeInterval(Double(offset) * 86_400)
        if columnDateCache.count >= maxCachedDays { columnDateCache.removeAll(keepingCapacity: true) }
        columnDateCache[colIndex] = result
        return result
    }

    private var todayColumnIndex: Int {
        if let cachedTodayColumnIndex { return cachedTodayColumnIndex }
        let delta = calendar.dateComponents([.day], from: originDay, to: lastObservedDay).day ?? 0
        let result = virtualCenterIndex + delta
        cachedTodayColumnIndex = result
        return result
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
        gridCanvasView.refreshClock()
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
        bottomObstruction: CGFloat,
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
        let bottomObstructionChanged = swiftUIBottomObstruction == nil || abs((swiftUIBottomObstruction ?? 0) - bottomObstruction) > 0.5
        self.swiftUIBottomObstruction = bottomObstruction
        let indexChanged = self.indexKey != indexKey
        let revisionChanged = self.indexKey?.dataRevision != indexKey.dataRevision
        let timeZoneChanged = self.calendar.timeZone.identifier != calendar.timeZone.identifier
        let calendarEventsChanged = (self.indexKey == nil || revisionChanged || timeZoneChanged)
            && self.calendarEvents != calendarEvents
        let visibleCountChanged = self.visibleCount != max(1, visibleCount)
        let langChanged = self.language != language
        let selectedChanged = !self.calendar.isDate(self.selectedDay, inSameDayAs: selectedDay)
        let previousSelectedDay = self.selectedDay
        let triggerScrolled = scrollToNowTrigger != lastScrollToNowTrigger
        lastScrollToNowTrigger = scrollToNowTrigger

        self.onCommitHourHeight = onCommitHourHeight
        self.onSelectDay = onSelectDay
        self.onSelectEvent = onSelectEvent
        self.onTapEmptySlot = onTapEmptySlot
        self.onTapAllDaySlot = onTapAllDaySlot
        self.onSelectCalendarAllDayEvent = onSelectCalendarAllDayEvent
        self.onVisibleStartDayChanged = onVisibleStartDayChanged
        self.nativeContextMenuProvider = nativeContextMenuProvider
        self.contextMenuBuilder = contextMenuBuilder

        self.eventIndex = eventIndex
        self.indexKey = indexKey
        if calendarEventsChanged || self.indexKey == nil {
            self.calendarEvents = calendarEvents
            self.allDayIndex = ScheduleTimelineAllDayIndex(calendarEvents: calendarEvents, calendar: calendar)
        } else if timeZoneChanged {
            self.allDayIndex = ScheduleTimelineAllDayIndex(calendarEvents: self.calendarEvents, calendar: calendar)
        }
        self.visibleCount = max(1, visibleCount)
        self.selectedDay = selectedDay
        self.calendar = calendar
        self.language = language
        self.canAddEvent = canAddEvent
        if langChanged || timeZoneChanged {
            shortWeekdayCache.removeAll(keepingCapacity: true)
            lastObservedDay = calendar.startOfDay(for: Date())
            cachedTodayColumnIndex = nil
            columnDateCache.removeAll(keepingCapacity: true)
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
            columnDateCache.removeAll(keepingCapacity: true)
            cachedTodayColumnIndex = nil
        } else if normalizedStart != lastExternalStartDay {
            lastExternalStartDay = normalizedStart
            pendingReportedStartDays.removeAll(keepingCapacity: true)
            cancelHydration()
            activeScrollAxis = nil
            originDay = normalizedStart
            columnDateCache.removeAll(keepingCapacity: true)
            cachedTodayColumnIndex = nil
            clearMountedCards()
            clearAllDayStrip()
            didJumpToExternalDate = true
        }

        if indexChanged || langChanged || timeZoneChanged {
            clearDayColumnCache()
            clearMountedCards()
            if langChanged || timeZoneChanged {
                clearAllDayStrip()
            } else {
                lastHydratedAllDayRange = nil
                lastRenderedAllDaySpans = nil
            }
        } else if calendarEventsChanged {
            lastHydratedAllDayRange = nil
            lastRenderedAllDaySpans = nil
        }

        if indexChanged || calendarEventsChanged || visibleCountChanged || langChanged || timeZoneChanged || didJumpToExternalDate || bottomObstructionChanged || !didInitialAutoScroll {
            layoutContainers(forceCardSync: false)
        }

        if didJumpToExternalDate {
            snapContentOffsetToCenterWithoutAnimation()
        }

        let forceHeaders = langChanged || timeZoneChanged || visibleCountChanged || didJumpToExternalDate
        updateHeaderPool(forceReconfigure: forceHeaders)
        if selectedChanged && !forceHeaders {
            for (index, header) in headerColumnPool {
                let day = date(forColumnIndex: index)
                if calendar.isDate(day, inSameDayAs: previousSelectedDay) || calendar.isDate(day, inSameDayAs: selectedDay) {
                    configureHeaderView(header, colIndex: index, todayCol: todayColumnIndex)
                }
            }
        }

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

        let bottomInset = effectiveBottomObstruction
        let bottomInsetChanged = abs(bottomInset - lastEffectiveBottomInset) > 0.5
        lastEffectiveBottomInset = bottomInset
        if abs(scrollView.contentInset.bottom - bottomInset) > 0.25 {
            scrollView.contentInset.bottom = bottomInset
        }
        if abs(scrollView.verticalScrollIndicatorInsets.bottom - bottomInset) > 0.25 {
            scrollView.verticalScrollIndicatorInsets.bottom = bottomInset
        }
        let viewportHeightChanged = abs(visibleViewportHeight - lastViewportHeight) > 0.5
        lastViewportHeight = visibleViewportHeight
        let oldHourHeight = hourHeight
        if !didInitialAutoScroll {
            hourHeight = max(effectiveMinHourHeight, initialRequestedHourHeight)
            wasAtMinimumZoom = abs(hourHeight - effectiveMinHourHeight) <= 0.5
        } else if bottomInsetChanged || viewportHeightChanged {
            hourHeight = !isPinching && wasAtMinimumZoom ? effectiveMinHourHeight : max(effectiveMinHourHeight, hourHeight)
        }
        let hourHeightChanged = abs(hourHeight - oldHourHeight) > 0.001
        let contentHeight = resolvedContentHeight(for: hourHeight)

        contentContainer.frame = CGRect(x: 0, y: 0, width: contentWidth, height: contentHeight)
        cardsLayer.frame = contentContainer.bounds
        scrollView.contentSize = CGSize(width: contentWidth, height: contentHeight)

        let offsetBounds = verticalOffsetBounds
        let clampedY = max(offsetBounds.minY, min(offsetBounds.maxY, scrollView.contentOffset.y))
        if abs(clampedY - scrollView.contentOffset.y) > 0.01 {
            isRecenteringHorizontal = true
            UIView.performWithoutAnimation {
                scrollView.contentOffset.y = clampedY
                lastScrollOrigin = scrollView.contentOffset
                dragStartOffset = scrollView.contentOffset
            }
            isRecenteringHorizontal = false
        }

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
        updateAllDaySeparators()
        if widthChanged || dayWidthChanged {
            if didInitialAutoScroll {
                rebuildAllDayStrip(for: allDayTargetRange(for: visibleColumnRange), allowHeightChange: true)
            }
        }

        if !didInitialAutoScroll && view.window != nil && swiftUIBottomObstruction != nil
            && bounds.height > headerHeight + minAllDayHeight {
            didInitialAutoScroll = true
            wasAtMinimumZoom = abs(hourHeight - effectiveMinHourHeight) <= 0.5 || initialRequestedHourHeight <= floorHourHeight + 0.5
            snapContentOffsetToCenterWithoutAnimation()
            scrollToInitialTime(animated: false)
            updateHeaderPool(forceReconfigure: true)
            hydrateVisibleAndPrefetch(updateAllDay: true)
        }

        syncDrawingProperties()

        if hourHeightChanged || forceCardSync || widthChanged || dayWidthChanged {
            updateHeaderPool(forceReconfigure: false)
            repositionMountedCards(forceRootViewUpdate: forceCardSync || widthChanged || dayWidthChanged)
        }
    }

    private func syncDrawingProperties() {
        let axisChanged = timeAxisView.hourHeight != hourHeight
            || timeAxisView.verticalOffset != scrollView.contentOffset.y
            || timeAxisView.showCurrentTimeBadge != isTodayVisible
            || timeAxisView.calendar != calendar
        timeAxisView.startHour = startHour
        timeAxisView.endHour = endHour
        timeAxisView.hourHeight = hourHeight
        timeAxisView.verticalOffset = scrollView.contentOffset.y
        timeAxisView.calendar = calendar
        timeAxisView.showCurrentTimeBadge = isTodayVisible
        if axisChanged { timeAxisView.setNeedsDisplay() }

        gridCanvasView.startHour = startHour
        gridCanvasView.endHour = endHour
        gridCanvasView.hourHeight = hourHeight
        gridCanvasView.dayWidth = dayWidth
        gridCanvasView.horizontalOffset = scrollView.contentOffset.x
        gridCanvasView.verticalOffset = scrollView.contentOffset.y
        gridCanvasView.totalColumnCount = totalVirtualColumns
        gridCanvasView.todayColumnIndexes = [todayColumnIndex]
        gridCanvasView.calendar = calendar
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
        columnDateCache = Dictionary(uniqueKeysWithValues: columnDateCache.map { ($0.key - colDelta, $0.value) })
        if let today = cachedTodayColumnIndex { cachedTodayColumnIndex = today - colDelta }
        lastHeaderDesiredRange = nil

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

            for pill in mountedAllDayPills.values { pill.frame.origin.x -= deltaX }
            for overflow in mountedAllDayOverflows.values { overflow.frame.origin.x -= deltaX }
            mountedAllDayOverflows = Dictionary(uniqueKeysWithValues: mountedAllDayOverflows.map { ($0.key - colDelta, $0.value) })
            updateAllDaySeparators()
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
            rollingHydrator.shiftOffsets(by: -colDelta)

            gridCanvasView.horizontalOffset = nextOffset.x
            gridCanvasView.todayColumnIndexes = [todayColumnIndex]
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
        let bounds = verticalOffsetBounds
        let clampedY = max(bounds.minY, min(bounds.maxY, CGFloat(rawY)))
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
        if desiredRange == lastHeaderDesiredRange && abs(colWidth - lastHeaderColWidth) < 0.01 && !forceReconfigure { return }
        lastHeaderDesiredRange = desiredRange
        lastHeaderColWidth = colWidth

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
        let locale = language.locale
        colView.configure(
            weekdayText: dayText,
            dayNumberText: dayNum,
            accessibleLabel: { day.formatted(Date.FormatStyle(date: .complete, time: .omitted).locale(locale)) },
            singleDayMode: visibleCount == 1,
            isToday: isToday,
            isSelected: isSelected,
            isWeekend: isWeekend
        ) { [weak self] in
            guard let self else { return }
            self.onSelectDay?(day)
        }
    }

    private func recycleAllDayPill(_ pill: IOSNativeAllDayPillView) {
        pill.prepareForReuse()
        if reusableAllDayPillPool.count < maxReusableAllDayPillPool {
            reusableAllDayPillPool.append(pill)
        } else {
            pill.removeFromSuperview()
        }
    }

    private func recycleAllDayOverflow(_ button: IOSNativeAllDayOverflowButton) {
        button.prepareForReuse()
        if reusableAllDayOverflowPool.count < maxReusableAllDayOverflowPool {
            reusableAllDayOverflowPool.append(button)
        } else {
            button.removeFromSuperview()
        }
    }

    private func clearAllDayStrip() {
        for pill in mountedAllDayPills.values {
            recycleAllDayPill(pill)
        }
        for button in mountedAllDayOverflows.values {
            recycleAllDayOverflow(button)
        }
        mountedAllDayPills.removeAll(keepingCapacity: true)
        mountedAllDayOverflows.removeAll(keepingCapacity: true)
        lastHydratedAllDayRange = nil
        lastRenderedAllDaySpans = nil
    }

    private func updateAllDaySeparators() {
        let width = max(1, dayWidth)
        let scale = max(1, view.traitCollection.displayScale)
        let first = max(0, Int(floor(scrollView.contentOffset.x / width)))
        let last = min(totalVirtualColumns, Int(ceil((scrollView.contentOffset.x + allDayClipView.bounds.width) / width)))
        let count = max(0, last - first + 1)
        let separatorCGColor = cachedAllDaySeparatorCGColor
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        while allDaySeparatorLayers.count < count {
            let separator = CALayer()
            separator.backgroundColor = separatorCGColor
            allDayClipView.layer.insertSublayer(separator, at: 0)
            allDaySeparatorLayers.append(separator)
        }
        for (index, separator) in allDaySeparatorLayers.enumerated() {
            separator.isHidden = index >= count
            if index < count {
                separator.backgroundColor = separatorCGColor
                let x = CGFloat(first + index) * width - scrollView.contentOffset.x
                separator.frame = CGRect(x: (x * scale).rounded() / scale, y: 0, width: 1 / scale, height: allDayClipView.bounds.height)
            }
        }
        CATransaction.commit()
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
            allDayIndex: allDayIndex,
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

        lastHydratedAllDayRange = range
        lastRenderedAllDaySpans = spans
        lastAllDayWidth = colWidth

        let totalMaxLaneCount = (spans.map(\.lane).max() ?? -1) + 1
        let hasOverflow = totalMaxLaneCount > maxVisibleLanes
        let directlyRenderedLanes = hasOverflow ? (maxVisibleLanes - 1) : totalMaxLaneCount
        currentAllDayHeight = newHeight

        let desiredIDs = Set(spans.filter { $0.lane < directlyRenderedLanes }.map(\.id))
        for (id, pill) in mountedAllDayPills where !desiredIDs.contains(id) {
            recycleAllDayPill(pill)
            mountedAllDayPills.removeValue(forKey: id)
        }
        for span in spans where span.lane < directlyRenderedLanes {
            let x = CGFloat(range.lowerBound + span.startOffset) * colWidth + 2
            let width = max(14, CGFloat(span.columnSpan) * colWidth - 4)
            let y: CGFloat = 3 + CGFloat(span.lane) * rowStep

            let pill = mountedAllDayPills[span.id] ?? reusableAllDayPillPool.popLast() ?? IOSNativeAllDayPillView()
            if pill.superview == nil { allDayTrackView.addSubview(pill) }
            pill.frame = CGRect(x: x, y: y, width: width, height: rowHeight)
            pill.configure(span: span, onSelect: { [weak self] in
                switch span.payload {
                case .calendarEvent(let event): self?.onSelectCalendarAllDayEvent?(event)
                case .courseEvent(let event): self?.onSelectEvent?(event)
                }
            }, menuProvider: { [weak self] item in self?.nativeContextMenuProvider(item) ?? UIMenu() })
            mountedAllDayPills[span.id] = pill
        }

        var desiredOverflows: Set<Int> = []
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
                let offset = range.lowerBound + localStart
                desiredOverflows.insert(offset)
                let button = mountedAllDayOverflows[offset] ?? reusableAllDayOverflowPool.popLast() ?? IOSNativeAllDayOverflowButton()
                if button.superview == nil { allDayTrackView.addSubview(button) }
                button.frame = CGRect(x: CGFloat(offset) * colWidth + 2, y: overflowY, width: max(18, colWidth - 4), height: rowHeight)
                button.configure(calendarItems: calItems, courseItems: courseItems, language: language,
                    onCalendar: { [weak self] in self?.onSelectCalendarAllDayEvent?($0) },
                    onCourse: { [weak self] in self?.onSelectEvent?($0) })
                mountedAllDayOverflows[offset] = button
            }
        }
        for (offset, button) in mountedAllDayOverflows where !desiredOverflows.contains(offset) {
            recycleAllDayOverflow(button)
            mountedAllDayOverflows.removeValue(forKey: offset)
        }

        if heightChanged {
            layoutContainers(forceCardSync: false)
        }
    }

    // MARK: - Scroll-First, Load-After Event Card Hydration

    private func cancelHydration() {
        hydrationDisplayLink?.invalidate()
        hydrationDisplayLink = nil
        hydrationDisplayLinkProxy = nil
        needsIdleHydration = false
    }

    private func scheduleHydration(immediate: Bool) {
        needsIdleHydration = true
        enqueueHydration(direction: lastHydrationDirection)
    }

    private func enqueueHydration(direction: Int) {
        let visible = visibleColumnRange
        let keep = max(0, visible.lowerBound - cardMountOverscan)..<min(totalVirtualColumns, visible.upperBound + cardMountOverscan)
        let evicted = rollingHydrator.prune(keeping: keep)
        for (id, entry) in mountedCards where evicted.contains(entry.columnIndex) || !keep.contains(entry.columnIndex) {
            recycleCardView(entry.view)
            mountedCards.removeValue(forKey: id)
        }
        rollingHydrator.enqueueViewport(visible, direction: direction, lookahead: 1)
        drainHydration()
    }

    private func hydrateVisibleAndPrefetch(updateAllDay: Bool) {
        needsIdleHydration = true
        enqueueHydration(direction: lastHydrationDirection)
    }

    fileprivate func hydrationFrame() {
        drainHydration()
    }

    private func drainHydration() {
        let deadline = CACurrentMediaTime() + 0.0025
        let now = Date()
        var processed = false
        while (!processed || CACurrentMediaTime() < deadline), let work = rollingHydrator.nextWorkItem() {
            guard (0..<totalVirtualColumns).contains(work.offset) else {
                rollingHydrator.recordProgress(offset: work.offset, nextBlockIndex: 0, totalBlocks: 0)
                continue
            }
            let blocks = cachedColumn(forColumnIndex: work.offset).blocks
            var cursor = work.startBlockIndex
            while cursor < blocks.count && (!processed || CACurrentMediaTime() < deadline) {
                let block = blocks[cursor]
                let frame = frameForBlock(block, columnIndex: work.offset)
                let isPast = block.event.event.effectiveEndDate < now && !block.event.event.needsAttention(at: now)
                let card = mountedCards[block.id]?.view ?? dequeueCardView()
                card.frame = frame
                configureCardView(card, block: block, blockSize: frame.size, isPastDimmed: isPast)
                if card.superview == nil { cardsLayer.addSubview(card) }
                mountedCards[block.id] = MountedCardEntry(view: card, columnIndex: work.offset, block: block, lastBlockSize: frame.size)
                cursor += 1
                processed = true
            }
            rollingHydrator.recordProgress(offset: work.offset, nextBlockIndex: cursor, totalBlocks: blocks.count)
            processed = true
            if cursor < blocks.count { break }
        }
        if !rollingHydrator.hasPendingWork && needsIdleHydration && !scrollView.isDragging && !scrollView.isDecelerating {
            needsIdleHydration = false
            let visible = visibleColumnRange
            rollingHydrator.enqueueRange(max(0, visible.lowerBound - prefetchOverscan)..<min(totalVirtualColumns, visible.upperBound + prefetchOverscan))
            rebuildAllDayStrip(for: allDayTargetRange(for: visible), allowHeightChange: true)
        }
        if rollingHydrator.hasPendingWork || (needsIdleHydration && !scrollView.isDragging && !scrollView.isDecelerating) {
            if hydrationDisplayLink == nil {
                let proxy = IOSHydrationDisplayLinkProxy(onTick: { [weak self] in
                    self?.hydrationFrame()
                })
                hydrationDisplayLinkProxy = proxy
                let link = CADisplayLink(target: proxy, selector: #selector(IOSHydrationDisplayLinkProxy.tick(_:)))
                link.add(to: .main, forMode: .common)
                hydrationDisplayLink = link
            }
        } else {
            hydrationDisplayLink?.invalidate()
            hydrationDisplayLink = nil
            hydrationDisplayLinkProxy = nil
        }
    }

    private func recycleCardView(_ view: IOSNativeTimelineCardView) {
        view.prepareForReuse()
        if reusableCardPool.count < maxReusableCardPool {
            view.isHidden = true
            view.isAccessibilityElement = false
            view.frame = .zero
            reusableCardPool.append(view)
        } else {
            view.removeFromSuperview()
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
        rollingHydrator.reset()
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

    private func catchUpCardsDuringScroll(direction: Int) {
        let visible = visibleColumnRange
        lastHydrationDirection = direction
        enqueueHydration(direction: direction)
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

        let bounds = verticalOffsetBounds
        if bounds.maxY - bounds.minY <= 0.5 && abs(origin.y - bounds.minY) > 0.01 {
            origin.y = bounds.minY
            isEnforcingAxisLock = true
            scrollView.contentOffset.y = origin.y
            isEnforcingAxisLock = false
        }

        let prevX = lastScrollOrigin.x
        let xChanged = abs(origin.x - prevX) > 0.01
        let yChanged = abs(origin.y - lastScrollOrigin.y) > 0.01
        guard xChanged || yChanged else { return }
        lastScrollOrigin = origin

        if xChanged {
            headerTrackView.frame.origin.x = -origin.x
            allDayTrackView.frame.origin.x = -origin.x
            updateAllDaySeparators()
            gridCanvasView.horizontalOffset = origin.x
            let showBadge = isTodayVisible
            if timeAxisView.showCurrentTimeBadge != showBadge {
                timeAxisView.showCurrentTimeBadge = showBadge
                timeAxisView.setNeedsDisplay()
            }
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
            let bounds = verticalOffsetBounds
            if bounds.maxY - bounds.minY <= 0.5 {
                targetContentOffset.pointee.y = bounds.minY
            }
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
        let allDayContainsVisible = lastHydratedAllDayRange.map {
            $0.lowerBound <= visible.lowerBound && $0.upperBound >= visible.upperBound
        } ?? false
        let needsHydration = !rollingHydrator.isRangeComplete(visible)
            || !allDayContainsVisible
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
        let visibleMidY = scrollView.adjustedContentInset.top + visibleViewportHeight * 0.5
        let newHeight = defaultHourHeight
        let oldHeight = hourHeight
        guard abs(newHeight - oldHeight) > 0.1 else { return }

        let targetOffsetY = ScheduleTimelineEngine.anchoredZoomOffset(
            currentOffsetY: Double(scrollView.contentOffset.y),
            anchorViewportY: Double(visibleMidY),
            gridTopInset: Double(gridTopInset),
            oldHourHeight: Double(oldHeight),
            newHourHeight: Double(newHeight),
            contentHeight: Double(resolvedContentHeight(for: newHeight)),
            viewportHeight: Double(scrollView.bounds.height),
            topContentInset: Double(scrollView.adjustedContentInset.top),
            bottomContentInset: Double(scrollView.adjustedContentInset.bottom)
        )

        UIView.performWithoutAnimation {
            self.hourHeight = newHeight
            self.layoutContainers(forceCardSync: false)
            let bounds = self.verticalOffsetBounds
            let clampedY = max(bounds.minY, min(bounds.maxY, CGFloat(targetOffsetY)))
            self.scrollView.setContentOffset(CGPoint(x: self.scrollView.contentOffset.x, y: clampedY), animated: false)
            self.repositionMountedCards(forceRootViewUpdate: false)
            self.syncDrawingProperties()
            self.wasAtMinimumZoom = abs(newHeight - self.effectiveMinHourHeight) <= 0.5
        }
        dragStartOffset = scrollView.contentOffset
        onCommitHourHeight?(Double(newHeight))
    }

    @objc private func handlePinch(_ recognizer: UIPinchGestureRecognizer) {
        switch recognizer.state {
        case .began:
            isPinching = true
            pinchBaseHourHeight = hourHeight
            scrollView.panGestureRecognizer.isEnabled = false
        case .changed:
            let newHeight = max(effectiveMinHourHeight, min(maxHourHeight, pinchBaseHourHeight * recognizer.scale))
            let oldHeight = hourHeight
            guard abs(newHeight - oldHeight) >= 0.05 else { return }

            let pinchY = recognizer.location(in: scrollView).y - scrollView.contentOffset.y
            let pinchViewportY = max(scrollView.adjustedContentInset.top, min(scrollView.bounds.height - scrollView.adjustedContentInset.bottom, pinchY))
            let newContentHeight = resolvedContentHeight(for: newHeight)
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
            isPinching = false
            wasAtMinimumZoom = abs(hourHeight - effectiveMinHourHeight) <= 0.5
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
        let viewportY = recognizer.location(in: bodyContainer).y
        guard viewportY >= scrollView.adjustedContentInset.top,
              viewportY < scrollView.bounds.height - scrollView.adjustedContentInset.bottom else { return }
        let point = recognizer.location(in: cardsLayer)
        let colIndex = Int(floor(point.x / max(1, dayWidth)))
        guard colIndex >= 0, colIndex < totalVirtualColumns else { return }

        let yInGrid = point.y - gridTopInset
        guard yInGrid >= 0, yInGrid < CGFloat(totalHours) * hourHeight else { return }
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
                if mountedAllDayPills.values.contains(where: { !$0.isHidden && $0.frame.contains(point) }) {
                    return false
                }
                if mountedAllDayOverflows.values.contains(where: { !$0.isHidden && $0.frame.contains(point) }) {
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

@MainActor
private final class IOSHydrationDisplayLinkProxy: NSObject {
    private let onTick: () -> Void
    init(onTick: @escaping () -> Void) { self.onTick = onTick }
    @objc func tick(_ displayLink: CADisplayLink) { onTick() }
}

@MainActor
private final class IOSNativeAllDayPillView: UIView, UIContextMenuInteractionDelegate {
    private let title = UILabel()
    private let symbol = UIImageView()
    private let dot = UIView()
    private let accent = UIView()
    private let shape = CAShapeLayer()
    private let border = CAShapeLayer()
    private var span: TimelineAllDaySpanItem?
    private var onSelect: (() -> Void)?
    private var menuProvider: ((AcademicEventWithCourse) -> UIMenu)?
    private var lastMaskSize = CGSize.zero
    private var lastBefore = false
    private var lastAfter = false

    override init(frame: CGRect) {
        super.init(frame: frame)
        clipsToBounds = true
        layer.mask = shape
        layer.addSublayer(border)
        border.fillColor = UIColor.clear.cgColor
        [accent, symbol, dot, title].forEach {
            $0.isUserInteractionEnabled = false
            $0.isAccessibilityElement = false
            addSubview($0)
        }
        title.font = .systemFont(ofSize: 11, weight: .semibold)
        title.textColor = .label
        title.lineBreakMode = .byTruncatingTail
        symbol.contentMode = .scaleAspectFit
        symbol.image = UIImage(systemName: "calendar.badge.clock", withConfiguration: UIImage.SymbolConfiguration(pointSize: 10, weight: .semibold))
        dot.layer.cornerRadius = 2.5
        addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tapped)))
        addInteraction(UIContextMenuInteraction(delegate: self))
        accessibilityTraits = .button
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (self: IOSNativeAllDayPillView, _) in self.applyColors() }
    }
    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func prepareForReuse() {
        span = nil
        onSelect = nil
        menuProvider = nil
        accessibilityLabel = nil
        isHidden = true
        isAccessibilityElement = false
        frame = .zero
        alpha = 1
    }

    func configure(span: TimelineAllDaySpanItem, onSelect: @escaping () -> Void, menuProvider: @escaping (AcademicEventWithCourse) -> UIMenu) {
        self.span = span
        self.onSelect = onSelect
        self.menuProvider = menuProvider
        isHidden = false
        isAccessibilityElement = true
        switch span.payload {
        case .calendarEvent(let event):
            title.text = event.title
            symbol.isHidden = !event.isHoliday
            dot.isHidden = event.isHoliday
            accent.isHidden = true
            alpha = 1
        case .courseEvent(let item):
            title.text = item.event.title
            symbol.isHidden = true
            dot.isHidden = true
            accent.isHidden = span.continuesBefore
            alpha = item.event.effectiveEndDate < Date() && !item.event.needsAttention() ? 0.76 : 1
        }
        accessibilityLabel = title.text
        applyColors()
        setNeedsLayout()
    }

    private func applyColors() {
        guard let span else { return }
        let tint: UIColor
        let calendarEvent: Bool
        switch span.payload {
        case .calendarEvent(let event): tint = UIColor(hex: event.colorHex); calendarEvent = true
        case .courseEvent(let event): tint = IOSNativeTimelineCardView.kindUIColor(for: event.event.kind); calendarEvent = false
        }
        let isDarkNow = traitCollection.userInterfaceStyle == .dark
        backgroundColor = UIColor { traits in
            let isDark = traits.userInterfaceStyle == .dark
            let base = UIColor.systemBackground.resolvedColor(with: traits)
            let overlay = tint.resolvedColor(with: traits)
            var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
            var br: CGFloat = 0, bg: CGFloat = 0, bb: CGFloat = 0, ba: CGFloat = 0
            overlay.getRed(&r, green: &g, blue: &b, alpha: &a)
            base.getRed(&br, green: &bg, blue: &bb, alpha: &ba)
            let opacity: CGFloat = calendarEvent ? (isDark ? 0.24 : 0.14) : (isDark ? 0.18 : 0.10)
            return UIColor(red: br * (1-opacity) + r * opacity, green: bg * (1-opacity) + g * opacity, blue: bb * (1-opacity) + b * opacity, alpha: 1)
        }
        accent.backgroundColor = tint
        dot.backgroundColor = tint
        symbol.tintColor = tint
        border.strokeColor = tint.withAlphaComponent(isDarkNow ? 0.55 : 0.35).resolvedColor(with: traitCollection).cgColor
        border.lineWidth = calendarEvent ? 0.75 : 0
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard let span else { return }
        if bounds.size != lastMaskSize || span.continuesBefore != lastBefore || span.continuesAfter != lastAfter {
            lastMaskSize = bounds.size
            lastBefore = span.continuesBefore
            lastAfter = span.continuesAfter
            let l: CGFloat = span.continuesBefore ? 2 : 5
            let r: CGFloat = span.continuesAfter ? 2 : 5
            let b = bounds
            let path = UIBezierPath()
            path.move(to: CGPoint(x: l, y: 0))
            path.addLine(to: CGPoint(x: b.width-r, y: 0))
            path.addQuadCurve(to: CGPoint(x: b.width, y: r), controlPoint: CGPoint(x: b.width, y: 0))
            path.addLine(to: CGPoint(x: b.width, y: b.height-r))
            path.addQuadCurve(to: CGPoint(x: b.width-r, y: b.height), controlPoint: CGPoint(x: b.width, y: b.height))
            path.addLine(to: CGPoint(x: l, y: b.height))
            path.addQuadCurve(to: CGPoint(x: 0, y: b.height-l), controlPoint: CGPoint(x: 0, y: b.height))
            path.addLine(to: CGPoint(x: 0, y: l))
            path.addQuadCurve(to: CGPoint(x: l, y: 0), controlPoint: .zero)
            path.close()
            shape.path = path.cgPath
            border.path = path.cgPath
        }
        accent.frame = CGRect(x: 0, y: 0, width: 3, height: bounds.height)
        symbol.frame = CGRect(x: 6, y: (bounds.height-11)/2, width: 11, height: 11)
        dot.frame = CGRect(x: 6, y: (bounds.height-5)/2, width: 5, height: 5)
        let x: CGFloat = !symbol.isHidden ? 21 : (!dot.isHidden ? 15 : 7)
        title.frame = CGRect(x: x, y: 0, width: max(0, bounds.width-x-5), height: bounds.height)
    }
    @objc private func tapped() { onSelect?() }
    func contextMenuInteraction(_ interaction: UIContextMenuInteraction, configurationForMenuAtLocation location: CGPoint) -> UIContextMenuConfiguration? {
        guard let span, case .courseEvent(let item) = span.payload, let menuProvider else { return nil }
        return UIContextMenuConfiguration(identifier: nil, previewProvider: nil) { _ in menuProvider(item) }
    }
}

@MainActor
private final class IOSNativeAllDayOverflowButton: UIButton {
    func prepareForReuse() {
        menu = nil
        accessibilityLabel = nil
        isHidden = true
        isAccessibilityElement = false
        frame = .zero
    }

    func configure(calendarItems: [CalendarAllDayEvent], courseItems: [AcademicEventWithCourse], language: AppLanguage,
                   onCalendar: @escaping (CalendarAllDayEvent) -> Void, onCourse: @escaping (AcademicEventWithCourse) -> Void) {
        let count = calendarItems.count + courseItems.count
        isHidden = false
        isAccessibilityElement = true
        showsMenuAsPrimaryAction = true

        var config = UIButton.Configuration.plain()
        config.contentInsets = NSDirectionalEdgeInsets(top: 0, leading: 6, bottom: 0, trailing: 6)
        config.titleAlignment = .leading
        var titleAttr = AttributedString(language.pick("+\(count) thêm", "+\(count) more"))
        titleAttr.font = .systemFont(ofSize: 11, weight: .semibold)
        titleAttr.foregroundColor = .secondaryLabel
        config.attributedTitle = titleAttr
        config.background.backgroundColor = .tertiarySystemFill
        config.background.cornerRadius = 4
        configuration = config
        contentHorizontalAlignment = .leading

        accessibilityLabel = language.pick("Còn \(count) sự kiện cả ngày", "\(count) more all-day events")
        menu = UIMenu(children: [UIDeferredMenuElement.uncached { completion in
            let calendarActions = calendarItems.map { item in
                UIAction(title: item.title, image: item.isHoliday ? UIImage(systemName: "calendar.badge.clock") : nil) { _ in onCalendar(item) }
            }
            let courseActions = courseItems.map { item in UIAction(title: item.event.title) { _ in onCourse(item) } }
            completion(calendarActions + courseActions)
        }])
    }
}

@MainActor
private final class IOSTimelineHeaderButton: UIButton {
    var labelProvider: (() -> String)?
    override var accessibilityLabel: String? {
        get { labelProvider?() }
        set { }
    }
}

@MainActor
private final class IOSTimelineHeaderColumnView: UIView {
    private let button = IOSTimelineHeaderButton(type: .custom)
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
        weekdayLabel.font = .systemFont(ofSize: 12, weight: .medium)
        weekdayLabel.isAccessibilityElement = false
        addSubview(weekdayLabel)

        dayBadgeContainer.layer.cornerRadius = 11
        dayBadgeContainer.layer.cornerCurve = .continuous
        addSubview(dayBadgeContainer)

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

        let badgeWidth: CGFloat = dayBadgeContainer.isHidden ? 0 : 26
        let labelWidth = min(max(0, bounds.width - 4 - badgeWidth), ceil(weekdayLabel.sizeThatFits(bounds.size).width))
        let x = max(2, (bounds.width - labelWidth - badgeWidth) / 2)
        weekdayLabel.frame = CGRect(x: x, y: 0, width: labelWidth, height: bounds.height)
        dayBadgeContainer.frame = CGRect(x: x + labelWidth + 4, y: (bounds.height - 22) / 2, width: 22, height: 22)
        dayNumberLabel.frame = dayBadgeContainer.bounds
    }

    func configure(
        weekdayText: String,
        dayNumberText: String,
        accessibleLabel: @escaping () -> String,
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

        }

        button.labelProvider = accessibleLabel
        button.accessibilityTraits = isSelected ? [.button, .selected] : [.button]
        setNeedsLayout()
    }

    @objc private func handleTap() {
        onTap?()
    }
}

@MainActor
private final class IOSTimeAxisDrawingView: UIView {
    private static let hourLabels = (0...24).map { String(format: "%02d:00", $0) as NSString }
    private static let labelFont = UIFont.monospacedDigitSystemFont(ofSize: 11, weight: .regular)
    private static let badgeFont = UIFont.monospacedDigitSystemFont(ofSize: 10.5, weight: .bold)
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

        let labelAttrs: [NSAttributedString.Key: Any] = [
            .font: Self.labelFont,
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

            let text = Self.hourLabels[hour]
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
                let badgeAttrs: [NSAttributedString.Key: Any] = [
                    .font: Self.badgeFont,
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
    var startHour = 0 { didSet { if oldValue != startHour { updateHorizontal(); updateVerticalLineHeightsIfNeeded() } } }
    var endHour = 24 { didSet { if oldValue != endHour { updateHorizontal(); updateVerticalLineHeightsIfNeeded() } } }
    var hourHeight: CGFloat = 58 { didSet { if oldValue != hourHeight { updateHorizontal(); updateTime(); updateVerticalLineHeightsIfNeeded() } } }
    var gridTopInset: CGFloat = 12 { didSet { if oldValue != gridTopInset { updateHorizontal(); updateTime(); updateVerticalLineHeightsIfNeeded() } } }
    var dayWidth: CGFloat = 100 { didSet { if oldValue != dayWidth { updateVertical(); updateTime() } } }
    var horizontalOffset: CGFloat = 0 { didSet { if oldValue != horizontalOffset { updateVertical(); updateTime() } } }
    var verticalOffset: CGFloat = 0 { didSet { if oldValue != verticalOffset { updateHorizontal(); updateTime(); updateVerticalLineHeightsIfNeeded() } } }
    var totalColumnCount = 17 { didSet { if oldValue != totalColumnCount { updateVertical() } } }
    var todayColumnIndexes: [Int] = [] { didSet { if oldValue != todayColumnIndexes { updateTime() } } }
    var calendar: Calendar = StudentDashboardEngine.hanuCalendar { didSet { if oldValue != calendar { refreshClock() } } }
    private var cachedCurrentTimeMinutes: Double?
    private let horizontalLineLayers = (0...24).map { _ in CALayer() }
    private var verticalLineLayers: [CALayer] = []
    private let currentTimeFullLineLayer = CALayer()
    private let currentTimeTodayLineLayer = CALayer()
    private let currentTimeDotLayer = CALayer()
    private var previousBounds = CGSize.zero
    private var lastVerticalLineHeight: CGFloat?

    override init(frame: CGRect) {
        super.init(frame: frame)
        layer.masksToBounds = true
        horizontalLineLayers.forEach { layer.addSublayer($0) }
        [currentTimeFullLineLayer, currentTimeTodayLineLayer, currentTimeDotLayer].forEach { layer.addSublayer($0) }
        currentTimeDotLayer.cornerRadius = 3
        registerForTraitChanges([UITraitUserInterfaceStyle.self, UITraitDisplayScale.self]) { (self: IOSTimelineGridCanvasView, _) in
            self.refreshColors()
            self.refreshClock()
            self.updateHorizontal()
            self.updateVertical()
        }
        refreshColors()
        refreshClock()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.size != previousBounds else { return }
        previousBounds = bounds.size
        lastVerticalLineHeight = nil
        updateHorizontal()
        updateVertical()
        updateTime()
    }

    func refreshClock() {
        cachedCurrentTimeMinutes = ScheduleTimelineEngine.currentTimeMinutes(
            now: Date(), startHour: startHour, endHour: endHour, calendar: calendar
        )
        updateTime()
    }

    private func refreshColors() {
        let line = UIColor.label.withAlphaComponent(0.07).resolvedColor(with: traitCollection).cgColor
        horizontalLineLayers.forEach { $0.backgroundColor = line }
        verticalLineLayers.forEach { $0.backgroundColor = line }
        currentTimeFullLineLayer.backgroundColor = UIColor.systemRed.withAlphaComponent(0.24).resolvedColor(with: traitCollection).cgColor
        currentTimeTodayLineLayer.backgroundColor = UIColor.systemRed.resolvedColor(with: traitCollection).cgColor
        currentTimeDotLayer.backgroundColor = currentTimeTodayLineLayer.backgroundColor
    }

    private func updateHorizontal() {
        let scale = max(1, traitCollection.displayScale)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (index, line) in horizontalLineLayers.enumerated() {
            let y = gridTopInset + CGFloat(index) * hourHeight - verticalOffset
            line.frame = CGRect(x: 0, y: (y * scale).rounded() / scale, width: bounds.width, height: 1 / scale)
            line.isHidden = index > endHour - startHour
        }
        CATransaction.commit()
    }

    private func resolvedVerticalLineHeight(scale: CGFloat) -> CGFloat {
        let endOfDayY = gridTopInset + CGFloat(max(0, endHour - startHour)) * hourHeight - verticalOffset
        return (min(bounds.height, max(0, endOfDayY)) * scale).rounded() / scale
    }

    private func updateVerticalLineHeightsIfNeeded() {
        let lineHeight = resolvedVerticalLineHeight(scale: max(1, traitCollection.displayScale))
        guard lastVerticalLineHeight != lineHeight else { return }
        lastVerticalLineHeight = lineHeight
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for line in verticalLineLayers { line.frame.size.height = lineHeight }
        CATransaction.commit()
    }

    private func updateVertical() {
        let scale = max(1, traitCollection.displayScale)
        let lineHeight = resolvedVerticalLineHeight(scale: scale)
        lastVerticalLineHeight = lineHeight
        let width = max(1, dayWidth)
        let first = max(0, Int(floor(horizontalOffset / width)))
        let last = min(totalColumnCount, Int(ceil((horizontalOffset + bounds.width) / width)))
        let count = max(0, last - first + 1)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        while verticalLineLayers.count < count {
            let line = CALayer()
            line.backgroundColor = UIColor.label.withAlphaComponent(0.07).resolvedColor(with: traitCollection).cgColor
            layer.insertSublayer(line, at: 0)
            verticalLineLayers.append(line)
        }
        for (index, line) in verticalLineLayers.enumerated() {
            line.isHidden = index >= count
            if index < count {
                let x = CGFloat(first + index) * dayWidth - horizontalOffset
                line.frame = CGRect(x: (x * scale).rounded() / scale, y: 0, width: 1 / scale, height: lineHeight)
            }
        }
        CATransaction.commit()
    }

    private func updateTime() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        guard bounds.width > 0, bounds.height > 0,
              let minutes = cachedCurrentTimeMinutes,
              let today = todayColumnIndexes.first else {
            currentTimeFullLineLayer.isHidden = true
            currentTimeTodayLineLayer.isHidden = true
            currentTimeDotLayer.isHidden = true
            return
        }
        let gridBottomY = gridTopInset + CGFloat(max(1, endHour - startHour)) * hourHeight - verticalOffset
        let y = min(gridBottomY, gridTopInset + CGFloat(minutes - Double(startHour * 60)) / 60 * hourHeight - verticalOffset)
        let x = CGFloat(today) * dayWidth - horizontalOffset
        let endX = x + dayWidth
        guard endX >= -6 && x <= bounds.width + 6 && y >= -6 && y <= bounds.height + 6 else {
            currentTimeFullLineLayer.isHidden = true
            currentTimeTodayLineLayer.isHidden = true
            currentTimeDotLayer.isHidden = true
            return
        }
        currentTimeFullLineLayer.isHidden = false
        currentTimeTodayLineLayer.isHidden = false
        currentTimeDotLayer.isHidden = false
        currentTimeFullLineLayer.frame = CGRect(x: 0, y: y - 0.5, width: bounds.width, height: 1)
        currentTimeTodayLineLayer.frame = CGRect(x: x + 3, y: y - 0.875, width: max(0, dayWidth - 3), height: 1.75)
        currentTimeDotLayer.frame = CGRect(x: x, y: y - 3, width: 6, height: 6)
    }
}
