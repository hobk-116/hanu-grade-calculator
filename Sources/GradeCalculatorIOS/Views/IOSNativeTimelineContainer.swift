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
    private let allDaySeparatorTrackLayer = CALayer()
    private var allDaySeparatorLayers: [CALayer] = []
    private var lastAllDaySeparatorKey: (width: CGFloat, height: CGFloat, dayWidth: CGFloat, scale: CGFloat)?
    private var mountedAllDayPills: [String: MountedAllDayPillEntry] = [:]
    private var mountedAllDayOverflows: [Int: IOSNativeAllDayOverflowButton] = [:]
    private var reusableAllDayPillPool: [IOSNativeAllDayPillView] = []
    private let maxReusableAllDayPillPool = 32
    private var reusableAllDayOverflowPool: [IOSNativeAllDayOverflowButton] = []
    private let maxReusableAllDayOverflowPool = 16
    private var cachedAllDaySeparatorCGColor: CGColor = UIColor.label.withAlphaComponent(0.07).cgColor
    private var currentAllDayHeight: CGFloat = 26
    private var targetAllDayHeight: CGFloat = 26
    private var allDayHeightAnimation: (start: CGFloat, target: CGFloat, time: CFTimeInterval)?
    private var allDayAnimationDisplayLink: CADisplayLink?
    private var allDayAnimationProxy: IOSHydrationDisplayLinkProxy?
    private var lastHydratedAllDayRange: Range<Int>?
    private var lastRenderedAllDaySpans: [TimelineAllDaySpanItem]?
    private var lastAllDayWidth: CGFloat = 0

    private var dayColumnCache: [Date: ScheduleTimelineDayColumn] = [:]
    private var dayColumnCacheOrder: [Date] = []

    private var mountedCards: [ScheduleTimelineBlock.ID: MountedCardEntry] = [:]
    private var reusableCardPool: [IOSNativeTimelineCardView] = []
    private let maxReusableCardPool = 48
    private let prewarmTargetPoolSize = 24
    private var rollingHydrator = ScheduleTimelineRollingHydrator()
    private var hydrationDisplayLink: CADisplayLink?
    private var hydrationDisplayLinkProxy: IOSHydrationDisplayLinkProxy?
    private var needsIdleHydration = false
    private var lastHydrationDirection = 1
    private var lastCatchUpVisibleRange: Range<Int>?

    private var interactiveZoomBaseScrollY: CGFloat = 0
    private var interactiveZoomVirtualScrollY: CGFloat = 0
    private var hasDeferredZoomSync = false

    private var singleDayDateFormats: [AppLanguage: Date.FormatStyle] = [:]
    private var dayAccessibilityDateFormats: [String: Date.FormatStyle] = [:]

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

    private struct MountedAllDayPillEntry {
        let view: IOSNativeAllDayPillView
        let frame: CGRect
        let span: TimelineAllDaySpanItem
        let isPastDimmed: Bool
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
        allDayAnimationDisplayLink?.invalidate()
        allDayAnimationDisplayLink = nil
        allDayAnimationProxy = nil
        minuteTask?.cancel()
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        cachedAllDaySeparatorCGColor = UIColor.label.withAlphaComponent(0.07).resolvedColor(with: traitCollection).cgColor
        setupHierarchy()
        setContentScrollView(scrollView, for: .bottom)
        setupGestures()
        registerForTraitChanges([UITraitUserInterfaceStyle.self, UITraitDisplayScale.self]) { (self: IOSTimelineViewController, _) in
            self.cachedAllDaySeparatorCGColor = UIColor.label.withAlphaComponent(0.07).resolvedColor(with: self.traitCollection).cgColor
            self.updateAllDaySeparators(forceRebuild: true)
            self.refreshCurrentTimeDrawing()
            self.timeAxisView.refreshAppearance()
            self.repositionAllDayTitleLabel(inHeight: max(self.minAllDayHeight, self.currentAllDayHeight))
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
        stopAllDayAnimation(snapToTarget: true)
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
        allDaySeparatorTrackLayer.masksToBounds = false
        allDayClipView.layer.insertSublayer(allDaySeparatorTrackLayer, at: 0)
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
        timeAxisView.refreshClock()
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
            singleDayDateFormats.removeAll(keepingCapacity: true)
            dayAccessibilityDateFormats.removeAll(keepingCapacity: true)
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

    private func repositionAllDayTitleLabel(inHeight allDayHeight: CGFloat) {
        let scale = max(1, view.traitCollection.displayScale)
        let labelH = max(14, ceil(allDayTitleLabel.intrinsicContentSize.height))
        let centeredY = ((allDayHeight - labelH) * 0.5 * scale).rounded() / scale
        allDayTitleLabel.frame = CGRect(x: 4, y: centeredY, width: timeAxisWidth - 10, height: labelH)
    }

    private func layoutContainers(forceCardSync: Bool) {
        let bounds = view.bounds
        guard bounds.width > 0, bounds.height > 0 else { return }

        let widthChanged = abs(bounds.width - lastViewportWidth) > 0.5
        lastViewportWidth = bounds.width

        if allDayHeightAnimation != nil {
            stopAllDayAnimation(snapToTarget: false)
            currentAllDayHeight = max(minAllDayHeight, targetAllDayHeight)
        }
        let allDayHeight = max(minAllDayHeight, currentAllDayHeight)

        headerContainer.frame = CGRect(x: 0, y: 0, width: bounds.width, height: headerHeight)
        cornerLabel.frame = CGRect(x: 4, y: 0, width: timeAxisWidth - 10, height: headerHeight)
        headerClipView.frame = CGRect(x: timeAxisWidth, y: 0, width: bounds.width - timeAxisWidth, height: headerHeight)
        let hairline = 1 / max(1, view.traitCollection.displayScale)
        headerSeparator.frame = CGRect(x: 0, y: headerHeight - hairline * 0.5, width: bounds.width, height: hairline)

        allDayContainer.isHidden = false
        allDayContainer.frame = CGRect(x: 0, y: headerHeight, width: bounds.width, height: allDayHeight)
        repositionAllDayTitleLabel(inHeight: allDayHeight)
        allDayClipView.frame = CGRect(x: timeAxisWidth, y: 0, width: bounds.width - timeAxisWidth, height: allDayHeight)
        allDaySeparator.frame = CGRect(x: 0, y: allDayHeight - hairline * 0.5, width: bounds.width, height: hairline)
        allDaySeparatorTrackLayer.frame = CGRect(x: 0, y: 0, width: allDayClipView.bounds.width, height: allDayHeight)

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
        updateAllDaySeparators(forceRebuild: widthChanged || dayWidthChanged)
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

    private func applyAllDayHeightLayout(_ rawHeight: CGFloat) {
        let bounds = view.bounds
        guard bounds.width > 0, bounds.height > 0 else { return }
        let allDayHeight = max(minAllDayHeight, rawHeight)
        currentAllDayHeight = allDayHeight

        let hairline = 1 / max(1, view.traitCollection.displayScale)
        let bodyTop = headerHeight + allDayHeight
        let bodyHeight = max(1, bounds.height - bodyTop)

        CATransaction.begin()
        CATransaction.setDisableActions(true)

        allDayContainer.frame = CGRect(x: 0, y: headerHeight, width: bounds.width, height: allDayHeight)
        repositionAllDayTitleLabel(inHeight: allDayHeight)
        allDayClipView.frame = CGRect(x: timeAxisWidth, y: 0, width: bounds.width - timeAxisWidth, height: allDayHeight)
        allDaySeparator.frame = CGRect(x: 0, y: allDayHeight - hairline * 0.5, width: bounds.width, height: hairline)
        allDaySeparatorTrackLayer.frame = CGRect(x: 0, y: 0, width: allDayClipView.bounds.width, height: allDayHeight)
        allDayTrackView.frame = CGRect(x: -scrollView.contentOffset.x, y: 0, width: contentContainer.bounds.width, height: allDayHeight)
        updateAllDaySeparators()

        bodyContainer.frame = CGRect(x: 0, y: bodyTop, width: bounds.width, height: bodyHeight)
        timeAxisView.frame = CGRect(x: 0, y: 0, width: timeAxisWidth, height: bodyHeight)
        scrollView.frame = CGRect(x: timeAxisWidth, y: 0, width: max(1, bounds.width - timeAxisWidth), height: bodyHeight)
        gridCanvasView.frame = scrollView.frame

        let activeHourHeight = !isPinching && (wasAtMinimumZoom || hourHeight < effectiveMinHourHeight)
            ? effectiveMinHourHeight
            : hourHeight
        let hourHeightChanged = abs(activeHourHeight - hourHeight) > 0.001
        hourHeight = activeHourHeight
        lastViewportHeight = visibleViewportHeight

        let contentWidth = CGFloat(totalVirtualColumns) * dayWidth
        let contentHeight = resolvedContentHeight(for: hourHeight)
        if abs(contentContainer.frame.height - contentHeight) > 0.5 {
            contentContainer.frame = CGRect(x: 0, y: 0, width: contentWidth, height: contentHeight)
            cardsLayer.frame = contentContainer.bounds
            scrollView.contentSize = CGSize(width: contentWidth, height: contentHeight)
        }

        let offsetBounds = verticalOffsetBounds
        let clampedY = max(offsetBounds.minY, min(offsetBounds.maxY, scrollView.contentOffset.y))
        if abs(clampedY - scrollView.contentOffset.y) > 0.01 {
            isEnforcingAxisLock = true
            scrollView.contentOffset.y = clampedY
            isEnforcingAxisLock = false
            lastScrollOrigin = scrollView.contentOffset
            dragStartOffset = scrollView.contentOffset
        }

        if hourHeightChanged {
            repositionMountedCards(forceRootViewUpdate: false)
        }
        syncDrawingProperties()
        CATransaction.commit()
    }

    private func ensureAllDayAnimationDisplayLink() {
        guard allDayAnimationDisplayLink == nil else { return }
        let proxy = IOSHydrationDisplayLinkProxy { [weak self] in
            self?.advanceAllDayHeightAnimation()
        }
        allDayAnimationProxy = proxy
        let link = CADisplayLink(target: proxy, selector: #selector(IOSHydrationDisplayLinkProxy.tick(_:)))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
        link.add(to: .main, forMode: .common)
        allDayAnimationDisplayLink = link
    }

    private func stopAllDayAnimation(snapToTarget: Bool) {
        let target = allDayHeightAnimation?.target
        allDayHeightAnimation = nil
        allDayAnimationDisplayLink?.invalidate()
        allDayAnimationDisplayLink = nil
        allDayAnimationProxy = nil
        if snapToTarget, let target {
            applyAllDayHeightLayout(target)
        }
    }

    private func finishAllDayHeightAnimationIfNeeded(snapToTarget: Bool) {
        guard allDayHeightAnimation != nil else { return }
        stopAllDayAnimation(snapToTarget: snapToTarget)
    }

    private func advanceAllDayHeightAnimation() {
        guard let animation = allDayHeightAnimation else {
            stopAllDayAnimation(snapToTarget: false)
            return
        }
        let progress = min(1, (CACurrentMediaTime() - animation.time) / 0.16)
        let eased = 1 - pow(1 - progress, 3)
        let nextHeight = animation.start + (animation.target - animation.start) * CGFloat(eased)
        applyAllDayHeightLayout(nextHeight)
        if progress >= 1 {
            stopAllDayAnimation(snapToTarget: false)
        }
    }

    private func syncDrawingProperties() {
        let activeVerticalOffset = isPinching ? interactiveZoomVirtualScrollY : scrollView.contentOffset.y
        timeAxisView.updateLayout(
            startHour: startHour,
            endHour: endHour,
            hourHeight: hourHeight,
            verticalOffset: activeVerticalOffset,
            showCurrentTimeBadge: isTodayVisible,
            calendar: calendar
        )

        gridCanvasView.startHour = startHour
        gridCanvasView.endHour = endHour
        gridCanvasView.hourHeight = hourHeight
        gridCanvasView.dayWidth = dayWidth
        gridCanvasView.horizontalOffset = scrollView.contentOffset.x
        gridCanvasView.verticalOffset = activeVerticalOffset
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
            updateStickyAllDayTitles()
            updateAllDaySeparators()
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

            for entry in mountedAllDayPills.values {
                entry.view.frame.origin.x -= deltaX
                mountedAllDayPills[entry.span.id] = MountedAllDayPillEntry(
                    view: entry.view,
                    frame: entry.view.frame,
                    span: entry.span,
                    isPastDimmed: entry.isPastDimmed
                )
            }
            for overflow in mountedAllDayOverflows.values { overflow.frame.origin.x -= deltaX }
            mountedAllDayOverflows = Dictionary(uniqueKeysWithValues: mountedAllDayOverflows.map { ($0.key - colDelta, $0.value) })
            updateStickyAllDayTitles()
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
            lastCatchUpVisibleRange = nil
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
            let fmt: Date.FormatStyle
            if let existing = singleDayDateFormats[language] {
                fmt = existing
            } else {
                let created = Date.FormatStyle().weekday(.abbreviated).day(.twoDigits).month(.abbreviated).locale(language.locale)
                singleDayDateFormats[language] = created
                fmt = created
            }
            dayText = day.formatted(fmt)
        } else {
            dayText = shortWeekdayLabel(for: day)
        }
        let dayNum = "\(calendar.component(.day, from: day))"
        let formatKey = "\(language.rawValue)|\(calendar.timeZone.identifier)"
        let accessibilityFormat: Date.FormatStyle
        if let existing = dayAccessibilityDateFormats[formatKey] {
            accessibilityFormat = existing
        } else {
            var created = Date.FormatStyle(date: .complete, time: .omitted).locale(language.locale)
            created.timeZone = calendar.timeZone
            dayAccessibilityDateFormats[formatKey] = created
            accessibilityFormat = created
        }
        colView.configure(
            weekdayText: dayText,
            dayNumberText: dayNum,
            accessibleLabel: { day.formatted(accessibilityFormat) },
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
        for entry in mountedAllDayPills.values {
            recycleAllDayPill(entry.view)
        }
        for button in mountedAllDayOverflows.values {
            recycleAllDayOverflow(button)
        }
        mountedAllDayPills.removeAll(keepingCapacity: true)
        mountedAllDayOverflows.removeAll(keepingCapacity: true)
        lastHydratedAllDayRange = nil
        lastRenderedAllDaySpans = nil
    }

    private func stickyTitleOriginX(forFrame frame: CGRect, continuesBefore: Bool, hasLeadingAccent: Bool, titleWidth: CGFloat) -> CGFloat {
        let baseX: CGFloat = hasLeadingAccent ? 7 : 6
        let pillLeftInClip = frame.minX - scrollView.contentOffset.x
        guard pillLeftInClip < 0 else { return baseX }
        let stickyX = -pillLeftInClip + baseX
        let maxX = max(baseX, frame.width - titleWidth - 5)
        return min(max(baseX, stickyX), maxX)
    }

    private func updateStickyAllDayTitles() {
        for entry in mountedAllDayPills.values {
            let x = stickyTitleOriginX(
                forFrame: entry.frame,
                continuesBefore: entry.span.continuesBefore,
                hasLeadingAccent: entry.view.hasLeadingAccentBar,
                titleWidth: entry.view.titleWidth
            )
            entry.view.updateTitleOriginX(x)
        }
    }

    private func updateAllDaySeparators(forceRebuild: Bool = false) {
        let width = max(1, dayWidth)
        let clipWidth = allDayClipView.bounds.width
        let clipHeight = allDayClipView.bounds.height
        guard clipWidth > 0, clipHeight > 0 else { return }

        let scale = max(1, view.traitCollection.displayScale)
        let offsetCols = scrollView.contentOffset.x / width
        let frac = offsetCols - floor(offsetCols)
        let tx = CATransform3DMakeTranslation(-frac * width, 0, 0)

        let key = (width: clipWidth, height: clipHeight, dayWidth: width, scale: scale)
        if !forceRebuild,
           let lastKey = lastAllDaySeparatorKey,
           abs(lastKey.width - key.width) < 0.25,
           abs(lastKey.height - key.height) < 0.25,
           abs(lastKey.dayWidth - key.dayWidth) < 0.05,
           abs(lastKey.scale - key.scale) < 0.05 {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            allDaySeparatorTrackLayer.sublayerTransform = tx
            CATransaction.commit()
            return
        }
        lastAllDaySeparatorKey = key

        let hairline = 1 / scale
        let maxCol = Int(ceil(clipWidth / width)) + 2
        let separatorCGColor = cachedAllDaySeparatorCGColor
        var usedCount = 0

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        allDaySeparatorTrackLayer.sublayerTransform = tx
        for col in -1...maxCol {
            let x = (CGFloat(col) * width * scale).rounded() / scale
            let separator: CALayer
            if usedCount < allDaySeparatorLayers.count {
                separator = allDaySeparatorLayers[usedCount]
            } else {
                separator = CALayer()
                allDaySeparatorTrackLayer.addSublayer(separator)
                allDaySeparatorLayers.append(separator)
            }
            separator.backgroundColor = separatorCGColor
            separator.isHidden = false
            separator.frame = CGRect(x: x, y: 0, width: hairline, height: clipHeight)
            usedCount += 1
        }
        while usedCount < allDaySeparatorLayers.count {
            allDaySeparatorLayers[usedCount].isHidden = true
            usedCount += 1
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
        let spansUnchanged = lastHydratedAllDayRange == range
            && lastRenderedAllDaySpans == spans
            && abs(lastAllDayWidth - colWidth) < 0.1
        if spansUnchanged && !allowHeightChange {
            return
        }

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

        let baselineTarget = max(minAllDayHeight, targetAllDayHeight > 0 ? targetAllDayHeight : currentAllDayHeight)
        let desiredTargetHeight: CGFloat = allowHeightChange ? computedHeight : baselineTarget
        let activeHeight = max(minAllDayHeight, currentAllDayHeight)
        let targetHeightChanged = allowHeightChange && (
            abs(desiredTargetHeight - baselineTarget) > 0.5
            || (allDayHeightAnimation == nil && abs(desiredTargetHeight - activeHeight) > 0.5)
        )

        if spansUnchanged && !targetHeightChanged {
            return
        }

        if !spansUnchanged {
            lastHydratedAllDayRange = range
            lastRenderedAllDaySpans = spans
            lastAllDayWidth = colWidth

            let totalMaxLaneCount = (spans.map(\.lane).max() ?? -1) + 1
            let hasOverflow = totalMaxLaneCount > maxVisibleLanes
            let directlyRenderedLanes = hasOverflow ? (maxVisibleLanes - 1) : totalMaxLaneCount
            let now = Date()

            let desiredSpans = spans.filter { $0.lane < directlyRenderedLanes }
            let desiredIDs = Set(desiredSpans.map(\.id))
            for (id, entry) in mountedAllDayPills where !desiredIDs.contains(id) {
                recycleAllDayPill(entry.view)
                mountedAllDayPills.removeValue(forKey: id)
            }
            for span in desiredSpans {
                let x = CGFloat(range.lowerBound + span.startOffset) * colWidth + 2
                let width = max(14, CGFloat(span.columnSpan) * colWidth - 4)
                let y: CGFloat = 3 + CGFloat(span.lane) * rowStep
                let frame = CGRect(x: x, y: y, width: width, height: rowHeight)
                let isPast: Bool
                switch span.payload {
                case .calendarEvent: isPast = false
                case .courseEvent(let item): isPast = item.event.effectiveEndDate < now && !item.event.needsAttention(at: now)
                }

                if let existing = mountedAllDayPills[span.id] {
                    existing.view.frame = frame
                    let needsReconfigure = existing.span != span
                        || existing.isPastDimmed != isPast
                        || abs(existing.frame.width - frame.width) > 0.25
                        || existing.view.titleKey == nil
                    if needsReconfigure {
                        existing.view.configure(
                            span: span,
                            frame: frame,
                            isPastDimmed: isPast,
                            stickyOriginX: { [weak self] hasAccent, titleWidth in
                                self?.stickyTitleOriginX(
                                    forFrame: frame,
                                    continuesBefore: span.continuesBefore,
                                    hasLeadingAccent: hasAccent,
                                    titleWidth: titleWidth
                                ) ?? (hasAccent ? 7 : 6)
                            },
                            onSelect: { [weak self] in
                                switch span.payload {
                                case .calendarEvent(let event): self?.onSelectCalendarAllDayEvent?(event)
                                case .courseEvent(let event): self?.onSelectEvent?(event)
                                }
                            },
                            menuProvider: { [weak self] item in self?.nativeContextMenuProvider(item) ?? UIMenu() }
                        )
                    } else {
                        let stickyX = stickyTitleOriginX(
                            forFrame: frame,
                            continuesBefore: span.continuesBefore,
                            hasLeadingAccent: existing.view.hasLeadingAccentBar,
                            titleWidth: existing.view.titleWidth
                        )
                        existing.view.updateTitleOriginX(stickyX)
                    }
                    mountedAllDayPills[span.id] = MountedAllDayPillEntry(
                        view: existing.view,
                        frame: frame,
                        span: span,
                        isPastDimmed: isPast
                    )
                } else {
                    let pill = reusableAllDayPillPool.popLast() ?? IOSNativeAllDayPillView()
                    if pill.superview == nil { allDayTrackView.addSubview(pill) }
                    pill.frame = frame
                    pill.configure(
                        span: span,
                        frame: frame,
                        isPastDimmed: isPast,
                        stickyOriginX: { [weak self] hasAccent, titleWidth in
                            self?.stickyTitleOriginX(
                                forFrame: frame,
                                continuesBefore: span.continuesBefore,
                                hasLeadingAccent: hasAccent,
                                titleWidth: titleWidth
                            ) ?? (hasAccent ? 7 : 6)
                        },
                        onSelect: { [weak self] in
                            switch span.payload {
                            case .calendarEvent(let event): self?.onSelectCalendarAllDayEvent?(event)
                            case .courseEvent(let event): self?.onSelectEvent?(event)
                            }
                        },
                        menuProvider: { [weak self] item in self?.nativeContextMenuProvider(item) ?? UIMenu() }
                    )
                    mountedAllDayPills[span.id] = MountedAllDayPillEntry(
                        view: pill,
                        frame: frame,
                        span: span,
                        isPastDimmed: isPast
                    )
                }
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
        }

        if targetHeightChanged {
            targetAllDayHeight = desiredTargetHeight
            if !didInitialAutoScroll || view.bounds.width <= 0 || view.bounds.height <= 0 || abs(desiredTargetHeight - activeHeight) < 0.5 {
                stopAllDayAnimation(snapToTarget: false)
                if view.bounds.width > 0 && view.bounds.height > 0 {
                    applyAllDayHeightLayout(desiredTargetHeight)
                } else {
                    currentAllDayHeight = desiredTargetHeight
                }
            } else {
                allDayHeightAnimation = (start: activeHeight, target: desiredTargetHeight, time: CACurrentMediaTime())
                ensureAllDayAnimationDisplayLink()
            }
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
        if !evicted.isEmpty || mountedCards.values.contains(where: { !keep.contains($0.columnIndex) }) {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            for (id, entry) in mountedCards where evicted.contains(entry.columnIndex) || !keep.contains(entry.columnIndex) {
                recycleCardView(entry.view)
                mountedCards.removeValue(forKey: id)
            }
            CATransaction.commit()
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

    private func prewarmCardPoolBatchIfNeeded(limit: Int = 4) -> Bool {
        let currentTotal = reusableCardPool.count + mountedCards.count
        guard currentTotal < prewarmTargetPoolSize else { return false }
        let needed = min(limit, prewarmTargetPoolSize - currentTotal)
        for _ in 0..<needed {
            let card = IOSNativeTimelineCardView(frame: .zero)
            card.isHidden = true
            card.isAccessibilityElement = false
            reusableCardPool.append(card)
        }
        return (reusableCardPool.count + mountedCards.count) < prewarmTargetPoolSize
    }

    private func drainHydration() {
        let isActiveScroll = scrollView.isDragging || scrollView.isDecelerating
        let budgetSeconds: CFTimeInterval = isActiveScroll ? 0.0022 : 0.0038
        let maxCards = isActiveScroll ? 8 : 14
        let maxUncachedRenders = isActiveScroll ? 3 : 6
        let deadline = CACurrentMediaTime() + budgetSeconds
        let now = Date()
        var mountedCount = 0
        var uncachedRenders = 0
        var didStopByLimit = false

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        while !didStopByLimit && (mountedCount == 0 || (mountedCount < maxCards && uncachedRenders < maxUncachedRenders && CACurrentMediaTime() < deadline)),
              let work = rollingHydrator.nextWorkItem() {
            guard (0..<totalVirtualColumns).contains(work.offset) else {
                rollingHydrator.recordProgress(offset: work.offset, nextBlockIndex: 0, totalBlocks: 0)
                continue
            }
            let blocks = cachedColumn(forColumnIndex: work.offset).blocks
            var cursor = work.startBlockIndex
            while cursor < blocks.count {
                if mountedCount >= maxCards || (mountedCount > 0 && (uncachedRenders >= maxUncachedRenders || CACurrentMediaTime() >= deadline)) {
                    didStopByLimit = true
                    break
                }
                let block = blocks[cursor]
                let frame = frameForBlock(block, columnIndex: work.offset)
                let isPast = block.event.event.effectiveEndDate < now && !block.event.event.needsAttention(at: now)
                let card = mountedCards[block.id]?.view ?? dequeueCardView()
                card.frame = frame
                let wasCacheHit = configureCardView(card, block: block, blockSize: frame.size, isPastDimmed: isPast)
                if !wasCacheHit {
                    uncachedRenders += 1
                }
                if card.superview == nil { cardsLayer.addSubview(card) }
                mountedCards[block.id] = MountedCardEntry(view: card, columnIndex: work.offset, block: block, lastBlockSize: frame.size)
                cursor += 1
                mountedCount += 1
            }
            rollingHydrator.recordProgress(offset: work.offset, nextBlockIndex: cursor, totalBlocks: blocks.count)
            if cursor < blocks.count { break }
        }
        CATransaction.commit()

        if !rollingHydrator.hasPendingWork && needsIdleHydration && !isActiveScroll {
            needsIdleHydration = false
            let visible = visibleColumnRange
            rollingHydrator.enqueueRange(max(0, visible.lowerBound - prefetchOverscan)..<min(totalVirtualColumns, visible.upperBound + prefetchOverscan))
            rebuildAllDayStrip(for: allDayTargetRange(for: visible), allowHeightChange: true)
        }

        var needsMorePoolPrewarm = false
        if !rollingHydrator.hasPendingWork && !needsIdleHydration && !isActiveScroll {
            needsMorePoolPrewarm = prewarmCardPoolBatchIfNeeded(limit: 4)
        }

        if rollingHydrator.hasPendingWork || (needsIdleHydration && !isActiveScroll) || needsMorePoolPrewarm {
            if hydrationDisplayLink == nil {
                let proxy = IOSHydrationDisplayLinkProxy(onTick: { [weak self] in
                    self?.hydrationFrame()
                })
                hydrationDisplayLinkProxy = proxy
                let link = CADisplayLink(target: proxy, selector: #selector(IOSHydrationDisplayLinkProxy.tick(_:)))
                link.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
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
        lastCatchUpVisibleRange = nil
        rollingHydrator.reset()
    }

    @discardableResult
    private func configureCardView(_ cardView: IOSNativeTimelineCardView, block: ScheduleTimelineBlock, blockSize: CGSize, isPastDimmed: Bool) -> Bool {
        let menuProvider = nativeContextMenuProvider
        return cardView.configure(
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
        if lastCatchUpVisibleRange != visible {
            lastCatchUpVisibleRange = visible
            enqueueHydration(direction: direction)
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

    private func repositionVisibleCardsForInteractiveZoom() {
        let scale = max(1, view.traitCollection.displayScale)
        let isDark = view.traitCollection.userInterfaceStyle == .dark
        let visible = visibleColumnRange
        hasDeferredZoomSync = true
        for (id, entry) in mountedCards where visible.contains(entry.columnIndex) {
            let frame = frameForBlock(entry.block, columnIndex: entry.columnIndex)
            entry.view.frame = frame
            entry.view.updateForInteractiveZoom(blockSize: frame.size, scale: scale, isDark: isDark)
            mountedCards[id] = MountedCardEntry(
                view: entry.view,
                columnIndex: entry.columnIndex,
                block: entry.block,
                lastBlockSize: frame.size
            )
        }
    }

    private func repositionMountedCards(forceRootViewUpdate: Bool = false) {
        let now = Date()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (id, entry) in mountedCards {
            let frame = frameForBlock(entry.block, columnIndex: entry.columnIndex)
            entry.view.frame = frame
            if forceRootViewUpdate {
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
        CATransaction.commit()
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
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            headerTrackView.frame.origin.x = -origin.x
            allDayTrackView.frame.origin.x = -origin.x
            updateStickyAllDayTitles()
            updateAllDaySeparators()
            gridCanvasView.horizontalOffset = origin.x
            let showBadge = isTodayVisible
            if timeAxisView.showCurrentTimeBadge != showBadge {
                timeAxisView.showCurrentTimeBadge = showBadge
                timeAxisView.updateVerticalOffset(origin.y)
            }
            CATransaction.commit()
            updateHeaderPool(forceReconfigure: false)
            if scrollView.isDragging && !scrollView.isDecelerating {
                invisibleRecenterIfNeeded(forceThreshold: recenterDragThreshold)
            }
            catchUpCardsDuringScroll(direction: origin.x >= prevX ? 1 : -1)
        }

        if yChanged {
            timeAxisView.updateVerticalOffset(origin.y)
            gridCanvasView.updateVerticalOffset(origin.y)
        }
    }

    func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
        cancelHydration()
        stopAllDayAnimation(snapToTarget: true)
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
        finishAllDayHeightAnimationIfNeeded(snapToTarget: true)
        if isPinching || hasDeferredZoomSync {
            finishInteractiveZoom()
        }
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
        lastScrollOrigin = scrollView.contentOffset
        dragStartOffset = scrollView.contentOffset
        onCommitHourHeight?(Double(newHeight))
    }

    private func finishInteractiveZoom() {
        guard isPinching || hasDeferredZoomSync else { return }
        let wasInteractive = isPinching
        isPinching = false

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        cardsLayer.layer.sublayerTransform = CATransform3DIdentity
        if wasInteractive {
            let contentWidth = CGFloat(totalVirtualColumns) * dayWidth
            let finalContentHeight = resolvedContentHeight(for: hourHeight)
            contentContainer.frame = CGRect(x: 0, y: 0, width: contentWidth, height: finalContentHeight)
            cardsLayer.frame = contentContainer.bounds
            scrollView.contentSize = CGSize(width: contentWidth, height: finalContentHeight)
            let bounds = verticalOffsetBounds
            let finalScrollY = max(bounds.minY, min(bounds.maxY, interactiveZoomVirtualScrollY))
            let clampedOrigin = CGPoint(x: scrollView.contentOffset.x, y: finalScrollY)
            isEnforcingAxisLock = true
            scrollView.setContentOffset(clampedOrigin, animated: false)
            isEnforcingAxisLock = false
            lastScrollOrigin = clampedOrigin
            dragStartOffset = clampedOrigin
        }
        if hasDeferredZoomSync {
            hasDeferredZoomSync = false
            repositionMountedCards(forceRootViewUpdate: false)
        }
        syncDrawingProperties()
        CATransaction.commit()

        wasAtMinimumZoom = abs(hourHeight - effectiveMinHourHeight) <= 0.5
        scrollView.panGestureRecognizer.isEnabled = true
        onCommitHourHeight?(Double(hourHeight))
        if needsIdleHydration || rollingHydrator.hasPendingWork {
            scheduleHydration(immediate: true)
        }
    }

    @objc private func handlePinch(_ recognizer: UIPinchGestureRecognizer) {
        switch recognizer.state {
        case .began:
            finishAllDayHeightAnimationIfNeeded(snapToTarget: true)
            cancelHydration()
            scrollView.setContentOffset(scrollView.contentOffset, animated: false)
            scrollView.panGestureRecognizer.isEnabled = false
            isPinching = true
            pinchBaseHourHeight = hourHeight
            interactiveZoomBaseScrollY = scrollView.contentOffset.y
            interactiveZoomVirtualScrollY = interactiveZoomBaseScrollY
            hasDeferredZoomSync = false
        case .changed:
            let newHeight = max(effectiveMinHourHeight, min(maxHourHeight, pinchBaseHourHeight * recognizer.scale))
            let oldHeight = hourHeight
            guard abs(newHeight - oldHeight) >= 0.05 else { return }

            let pinchY = recognizer.location(in: bodyContainer).y
            let pinchViewportY = max(
                scrollView.adjustedContentInset.top,
                min(scrollView.bounds.height - scrollView.adjustedContentInset.bottom, pinchY)
            )
            let newContentHeight = resolvedContentHeight(for: newHeight)
            let targetOffsetY = ScheduleTimelineEngine.anchoredZoomOffset(
                currentOffsetY: Double(interactiveZoomVirtualScrollY),
                anchorViewportY: Double(pinchViewportY),
                gridTopInset: Double(gridTopInset),
                oldHourHeight: Double(oldHeight),
                newHourHeight: Double(newHeight),
                contentHeight: Double(newContentHeight),
                viewportHeight: Double(scrollView.bounds.height),
                topContentInset: Double(scrollView.adjustedContentInset.top),
                bottomContentInset: Double(scrollView.adjustedContentInset.bottom)
            )

            hourHeight = newHeight
            interactiveZoomVirtualScrollY = CGFloat(targetOffsetY)
            let verticalShiftY = interactiveZoomBaseScrollY - interactiveZoomVirtualScrollY

            CATransaction.begin()
            CATransaction.setDisableActions(true)
            cardsLayer.layer.sublayerTransform = CATransform3DMakeTranslation(0, verticalShiftY, 0)
            repositionVisibleCardsForInteractiveZoom()
            timeAxisView.updateVerticalZoom(hourHeight: newHeight, verticalOffset: interactiveZoomVirtualScrollY)
            gridCanvasView.updateVerticalZoom(hourHeight: newHeight, verticalOffset: interactiveZoomVirtualScrollY)
            CATransaction.commit()
        case .ended, .cancelled, .failed:
            finishInteractiveZoom()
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
                if mountedAllDayPills.values.contains(where: { !$0.view.isHidden && $0.frame.contains(point) }) {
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
    private let accentLayer = CALayer()
    private let titleLayer = CALayer()

    private var span: TimelineAllDaySpanItem?
    private var onSelect: (() -> Void)?
    private var menuProvider: ((AcademicEventWithCourse) -> UIMenu)?
    private var isPastDimmed = false
    private(set) var titleWidth: CGFloat = 0
    private(set) var titleKey: IOSCardAssetCache.AllDayTitleKey?
    private(set) var hasLeadingAccentBar = false
    private var currentTitleX: CGFloat = 0
    private var lastContinuesBefore: Bool?
    private var lastContinuesAfter: Bool?
    private var lastHeight: CGFloat = 0

    override init(frame: CGRect) {
        super.init(frame: frame)
        clipsToBounds = true
        isOpaque = true
        layer.cornerCurve = .continuous
        layer.addSublayer(accentLayer)
        layer.addSublayer(titleLayer)

        addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tapped)))
        addInteraction(UIContextMenuInteraction(delegate: self))
        accessibilityTraits = .button

        registerForTraitChanges([UITraitUserInterfaceStyle.self, UITraitDisplayScale.self]) { (self: IOSNativeAllDayPillView, _) in
            self.refreshForTraitChange()
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func prepareForReuse() {
        span = nil
        onSelect = nil
        menuProvider = nil
        isPastDimmed = false
        titleKey = nil
        titleWidth = 0
        hasLeadingAccentBar = false
        currentTitleX = 0
        lastContinuesBefore = nil
        lastContinuesAfter = nil
        lastHeight = 0
        accessibilityLabel = nil
        isHidden = true
        isAccessibilityElement = false
        frame = .zero
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        titleLayer.contents = nil
        CATransaction.commit()
    }

    func configure(
        span: TimelineAllDaySpanItem,
        frame: CGRect,
        isPastDimmed: Bool,
        stickyOriginX: (Bool, CGFloat) -> CGFloat,
        onSelect: @escaping () -> Void,
        menuProvider: @escaping (AcademicEventWithCourse) -> UIMenu
    ) {
        self.span = span
        self.isPastDimmed = isPastDimmed
        self.onSelect = onSelect
        self.menuProvider = menuProvider
        isHidden = false
        isAccessibilityElement = true

        let showAccentBar: Bool
        switch span.payload {
        case .calendarEvent(let event):
            accessibilityLabel = event.title
            showAccentBar = false
        case .courseEvent(let item):
            accessibilityLabel = item.event.title
            showAccentBar = !span.continuesBefore
        }
        self.hasLeadingAccentBar = showAccentBar

        applyChromeAndTitle(frame: frame, showAccentBar: showAccentBar, stickyOriginX: stickyOriginX, forceTitleRedraw: false)
    }

    func updateTitleOriginX(_ x: CGFloat) {
        guard abs(x - currentTitleX) > 0.25 else { return }
        currentTitleX = x
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        titleLayer.frame.origin.x = x
        CATransaction.commit()
    }

    private func refreshForTraitChange() {
        guard span != nil, !isHidden, bounds.width > 0, bounds.height > 0 else { return }
        applyChromeAndTitle(
            frame: bounds,
            showAccentBar: hasLeadingAccentBar,
            stickyOriginX: { _, _ in self.currentTitleX },
            forceTitleRedraw: true
        )
    }

    private func applyChromeAndTitle(
        frame: CGRect,
        showAccentBar: Bool,
        stickyOriginX: (Bool, CGFloat) -> CGFloat,
        forceTitleRedraw: Bool
    ) {
        guard let span else { return }
        let traits = traitCollection
        let scale = max(1, traits.displayScale)
        let colors = IOSCardAssetCache.allDayPillColors(for: span, isPastDimmed: isPastDimmed, traits: traits)

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.backgroundColor = colors.compositeFill
        layer.borderColor = colors.border
        layer.borderWidth = colors.borderWidth
        accentLayer.backgroundColor = colors.accent
        accentLayer.isHidden = !showAccentBar
        if showAccentBar && (abs(frame.height - lastHeight) > 0.25 || forceTitleRedraw) {
            accentLayer.frame = CGRect(x: 0, y: 0, width: 3, height: frame.height)
            lastHeight = frame.height
        }
        if lastContinuesBefore != span.continuesBefore || lastContinuesAfter != span.continuesAfter {
            lastContinuesBefore = span.continuesBefore
            lastContinuesAfter = span.continuesAfter
            switch (span.continuesBefore, span.continuesAfter) {
            case (false, false):
                layer.cornerRadius = 5
                layer.maskedCorners = [.layerMinXMinYCorner, .layerMaxXMinYCorner, .layerMinXMaxYCorner, .layerMaxXMaxYCorner]
            case (true, true):
                layer.cornerRadius = 0
                layer.maskedCorners = [.layerMinXMinYCorner, .layerMaxXMinYCorner, .layerMinXMaxYCorner, .layerMaxXMaxYCorner]
            case (true, false):
                layer.cornerRadius = 5
                layer.maskedCorners = [.layerMaxXMinYCorner, .layerMaxXMaxYCorner]
            case (false, true):
                layer.cornerRadius = 5
                layer.maskedCorners = [.layerMinXMinYCorner, .layerMinXMaxYCorner]
            }
        }

        let baseLeadingX: CGFloat = showAccentBar ? 7 : 6
        let maxTextWidth = max(4, frame.width - baseLeadingX - 5)
        let rendered = IOSCardAssetCache.renderAllDayTitleImage(
            span: span,
            maxTextWidth: maxTextWidth,
            pillHeight: frame.height,
            scale: scale,
            traits: traits
        )
        titleLayer.opacity = colors.titleOpacity
        if forceTitleRedraw || titleKey != rendered.titleKey || titleLayer.contents == nil {
            titleKey = rendered.titleKey
            titleLayer.contentsScale = scale
            titleLayer.contents = rendered.bitmap?.image
            let w = rendered.bitmap?.size.width ?? 0
            let h = rendered.bitmap?.size.height ?? frame.height
            titleWidth = w
            let originX = stickyOriginX(showAccentBar, w)
            currentTitleX = originX
            titleLayer.frame = CGRect(x: originX, y: 0, width: w, height: h)
        } else {
            let originX = stickyOriginX(showAccentBar, titleWidth)
            if abs(originX - currentTitleX) > 0.25 {
                currentTitleX = originX
                titleLayer.frame.origin.x = originX
            }
        }
        CATransaction.commit()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        if hasLeadingAccentBar && abs(bounds.height - lastHeight) > 0.25 {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            accentLayer.frame = CGRect(x: 0, y: 0, width: 3, height: bounds.height)
            CATransaction.commit()
            lastHeight = bounds.height
        }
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
    private var lastConfigKey: HeaderConfigKey?

    private struct HeaderConfigKey: Equatable {
        let weekdayText: String
        let dayNumberText: String
        let singleDayMode: Bool
        let isToday: Bool
        let isSelected: Bool
        let isWeekend: Bool
    }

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
        button.labelProvider = accessibleLabel
        button.accessibilityTraits = isSelected ? [.button, .selected] : [.button]

        let key = HeaderConfigKey(
            weekdayText: weekdayText,
            dayNumberText: dayNumberText,
            singleDayMode: singleDayMode,
            isToday: isToday,
            isSelected: isSelected,
            isWeekend: isWeekend
        )
        guard lastConfigKey != key else { return }
        lastConfigKey = key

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

        setNeedsLayout()
    }

    @objc private func handleTap() {
        onTap?()
    }
}

@MainActor
private final class IOSTimeAxisDrawingView: UIView {
    private static let hourLabels = (0...24).map { String(format: "%02d:00", $0) }
    var startHour: Int = 0
    var endHour: Int = 24
    var hourHeight: CGFloat = 58
    var gridTopInset: CGFloat = 12
    var verticalOffset: CGFloat = 0
    var showCurrentTimeBadge: Bool = false
    var calendar: Calendar = StudentDashboardEngine.hanuCalendar

    private let hourLabelLayers = (0...24).map { _ in CALayer() }
    private let currentTimeBadgeLayer = CALayer()
    private var cachedHourBitmaps: [IOSCardAssetCache.CachedBitmap?] = Array(repeating: nil, count: 25)
    private var cachedHourBitmapState: (isDark: Bool, scaleTenths: Int)?
    private var cachedBadgeBitmap: IOSCardAssetCache.CachedBitmap?
    private var cachedBadgeState: (text: String, isDark: Bool, scaleTenths: Int)?
    private var cachedCurrentTimeMinutes: Double?
    private var cachedClockText: String = ""
    private var lastAxisSize: CGSize = .zero
    private var lastLayoutKey: AxisLayoutKey?

    private struct AxisLayoutKey: Equatable {
        let width: CGFloat
        let height: CGFloat
        let startHour: Int
        let endHour: Int
        let hourHeight: CGFloat
        let verticalOffset: CGFloat
        let showBadge: Bool
        let scaleTenths: Int
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        layer.masksToBounds = true
        for labelLayer in hourLabelLayers {
            labelLayer.isHidden = true
            layer.addSublayer(labelLayer)
        }
        currentTimeBadgeLayer.zPosition = 2
        currentTimeBadgeLayer.isHidden = true
        layer.addSublayer(currentTimeBadgeLayer)

        registerForTraitChanges([UITraitUserInterfaceStyle.self, UITraitDisplayScale.self]) { (self: IOSTimeAxisDrawingView, _) in
            self.refreshAppearance()
        }
        refreshClock()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard abs(bounds.width - lastAxisSize.width) > 0.25 || abs(bounds.height - lastAxisSize.height) > 0.25 else {
            return
        }
        lastAxisSize = bounds.size
        updateLabels(force: true)
    }

    func refreshAppearance() {
        cachedHourBitmapState = nil
        cachedBadgeState = nil
        updateLabels(force: true)
    }

    func refreshClock() {
        let now = Date()
        cachedCurrentTimeMinutes = ScheduleTimelineEngine.currentTimeMinutes(
            now: now,
            startHour: startHour,
            endHour: endHour,
            calendar: calendar
        )
        cachedClockText = ScheduleTimelineEngine.formattedClockTime(now, calendar: calendar)
        updateLabels(force: true)
    }

    func updateLayout(
        startHour: Int,
        endHour: Int,
        hourHeight: CGFloat,
        verticalOffset: CGFloat,
        showCurrentTimeBadge: Bool,
        calendar: Calendar
    ) {
        let calendarChanged = self.calendar.timeZone.identifier != calendar.timeZone.identifier
            || self.startHour != startHour
            || self.endHour != endHour
        self.startHour = startHour
        self.endHour = endHour
        self.hourHeight = hourHeight
        self.verticalOffset = verticalOffset
        self.showCurrentTimeBadge = showCurrentTimeBadge
        self.calendar = calendar
        if calendarChanged || (showCurrentTimeBadge && cachedCurrentTimeMinutes == nil) {
            let now = Date()
            cachedCurrentTimeMinutes = ScheduleTimelineEngine.currentTimeMinutes(
                now: now,
                startHour: startHour,
                endHour: endHour,
                calendar: calendar
            )
            cachedClockText = ScheduleTimelineEngine.formattedClockTime(now, calendar: calendar)
        }
        updateLabels(force: false)
    }

    func updateVerticalZoom(hourHeight: CGFloat, verticalOffset: CGFloat) {
        self.hourHeight = hourHeight
        self.verticalOffset = verticalOffset
        updateLabels(force: false)
    }

    func updateVerticalOffset(_ verticalOffset: CGFloat) {
        self.verticalOffset = verticalOffset
        updateLabels(force: false)
    }

    private func ensureHourBitmaps(scale: CGFloat, scaleTenths: Int, traits: UITraitCollection) {
        let isDark = traits.userInterfaceStyle == .dark
        if let cached = cachedHourBitmapState, cached.isDark == isDark, cached.scaleTenths == scaleTenths {
            return
        }
        cachedHourBitmapState = (isDark, scaleTenths)
        for hour in 0...24 {
            let bitmap = IOSCardAssetCache.timeAxisHourBitmap(
                hour: hour,
                text: Self.hourLabels[hour],
                scale: scale,
                traits: traits
            )
            cachedHourBitmaps[hour] = bitmap
            if hour < hourLabelLayers.count {
                hourLabelLayers[hour].contentsScale = scale
                hourLabelLayers[hour].contents = bitmap?.image
            }
        }
    }

    private func updateLabels(force: Bool) {
        let b = bounds
        guard b.width > 0, b.height > 0 else { return }
        let traits = traitCollection
        let scale = max(1, traits.displayScale)
        let scaleTenths = Int((scale * 10).rounded())
        let isDark = traits.userInterfaceStyle == .dark
        let key = AxisLayoutKey(
            width: b.width,
            height: b.height,
            startHour: startHour,
            endHour: endHour,
            hourHeight: hourHeight,
            verticalOffset: verticalOffset,
            showBadge: showCurrentTimeBadge,
            scaleTenths: scaleTenths
        )
        if !force, let last = lastLayoutKey, last == key {
            return
        }
        lastLayoutKey = key

        ensureHourBitmaps(scale: scale, scaleTenths: scaleTenths, traits: traits)

        let currentMinutes = showCurrentTimeBadge ? cachedCurrentTimeMinutes : nil
        let trailingPad: CGFloat = 8

        CATransaction.begin()
        CATransaction.setDisableActions(true)

        for hour in 0..<hourLabelLayers.count {
            let labelLayer = hourLabelLayers[hour]
            guard hour >= startHour, hour <= endHour,
                  let bitmap = cachedHourBitmaps[hour],
                  !ScheduleTimelineEngine.shouldHideHourLabel(
                      hour: hour,
                      currentMinutes: currentMinutes,
                      hourHeight: Double(hourHeight),
                      minClearancePt: 18
                  ) else {
                labelLayer.isHidden = true
                continue
            }

            let y = gridTopInset + CGFloat(hour - startHour) * hourHeight - verticalOffset
            if y < -12 || y > b.height + 12 {
                labelLayer.isHidden = true
                continue
            }

            let x = max(2, floor((b.width - trailingPad - bitmap.size.width) * scale) / scale)
            let alignedY = floor((y - bitmap.size.height * 0.5) * scale) / scale
            labelLayer.isHidden = false
            labelLayer.frame = CGRect(x: x, y: alignedY, width: bitmap.size.width, height: bitmap.size.height)
        }

        if let currentMinutes {
            let y = gridTopInset + CGFloat(currentMinutes - Double(startHour * 60)) / 60.0 * hourHeight - verticalOffset
            if y >= -10 && y <= b.height + 10 {
                let text = cachedClockText
                let bitmap: IOSCardAssetCache.CachedBitmap?
                if let cachedState = cachedBadgeState,
                   cachedState.text == text,
                   cachedState.isDark == isDark,
                   cachedState.scaleTenths == scaleTenths {
                    bitmap = cachedBadgeBitmap
                } else {
                    bitmap = IOSCardAssetCache.timeAxisCurrentTimeBadgeBitmap(
                        text: text,
                        scale: scale,
                        traits: traits
                    )
                    cachedBadgeBitmap = bitmap
                    cachedBadgeState = (text, isDark, scaleTenths)
                }
                if let bitmap {
                    let x = max(2, floor((b.width - trailingPad + 2 - bitmap.size.width) * scale) / scale)
                    let alignedY = floor((y - bitmap.size.height * 0.5) * scale) / scale
                    currentTimeBadgeLayer.contentsScale = scale
                    currentTimeBadgeLayer.contents = bitmap.image
                    currentTimeBadgeLayer.isHidden = false
                    currentTimeBadgeLayer.frame = CGRect(x: x, y: alignedY, width: bitmap.size.width, height: bitmap.size.height)
                } else {
                    currentTimeBadgeLayer.isHidden = true
                }
            } else {
                currentTimeBadgeLayer.isHidden = true
            }
        } else {
            currentTimeBadgeLayer.isHidden = true
        }

        CATransaction.commit()
    }
}

@MainActor
private final class IOSTimelineGridCanvasView: UIView {
    var startHour = 0 { didSet { if oldValue != startHour { updateHorizontal(); updateVerticalLineHeightsIfNeeded() } } }
    var endHour = 24 { didSet { if oldValue != endHour { updateHorizontal(); updateVerticalLineHeightsIfNeeded() } } }
    var hourHeight: CGFloat = 58 { didSet { if oldValue != hourHeight { updateHorizontal(); updateTime(); updateVerticalLineHeightsIfNeeded() } } }
    var gridTopInset: CGFloat = 12 { didSet { if oldValue != gridTopInset { updateHorizontal(); updateTime(); updateVerticalLineHeightsIfNeeded() } } }
    var dayWidth: CGFloat = 100 { didSet { if abs(oldValue - dayWidth) > 0.01 { updateVertical(); updateTime() } } }
    var horizontalOffset: CGFloat = 0 { didSet { if abs(oldValue - horizontalOffset) > 0.01 { updateVertical(); updateTime() } } }
    var verticalOffset: CGFloat = 0 { didSet { if abs(oldValue - verticalOffset) > 0.01 { updateHorizontal(); updateTime(); updateVerticalLineHeightsIfNeeded() } } }
    var totalColumnCount = 17 { didSet { if oldValue != totalColumnCount { updateVertical() } } }
    var todayColumnIndexes: [Int] = [] { didSet { if oldValue != todayColumnIndexes { updateTime() } } }
    var calendar: Calendar = StudentDashboardEngine.hanuCalendar { didSet { if oldValue.timeZone.identifier != calendar.timeZone.identifier { refreshClock() } } }
    private var cachedCurrentTimeMinutes: Double?
    private let verticalLinesTrackLayer = CALayer()
    private let horizontalLineLayers = (0...24).map { _ in CALayer() }
    private var verticalLineLayers: [CALayer] = []
    private let currentTimeFullLineLayer = CALayer()
    private let currentTimeTodayLineLayer = CALayer()
    private let currentTimeDotLayer = CALayer()
    private var previousBounds = CGSize.zero
    private var lastVerticalLineHeight: CGFloat?
    private var lastVerticalGridKey: (width: CGFloat, dayWidth: CGFloat, lineHeight: CGFloat, scale: CGFloat)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        layer.masksToBounds = true
        verticalLinesTrackLayer.masksToBounds = false
        layer.insertSublayer(verticalLinesTrackLayer, at: 0)
        horizontalLineLayers.forEach { layer.addSublayer($0) }
        [currentTimeFullLineLayer, currentTimeTodayLineLayer, currentTimeDotLayer].forEach { layer.addSublayer($0) }
        currentTimeDotLayer.cornerRadius = 3
        registerForTraitChanges([UITraitUserInterfaceStyle.self, UITraitDisplayScale.self]) { (self: IOSTimelineGridCanvasView, _) in
            self.lastVerticalGridKey = nil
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
        verticalLinesTrackLayer.frame = bounds
        lastVerticalLineHeight = nil
        lastVerticalGridKey = nil
        updateHorizontal()
        updateVertical()
        updateTime()
    }

    func updateVerticalOffset(_ verticalOffset: CGFloat) {
        self.verticalOffset = verticalOffset
    }

    func updateVerticalZoom(hourHeight: CGFloat, verticalOffset: CGFloat) {
        self.hourHeight = hourHeight
        self.verticalOffset = verticalOffset
    }

    func refreshClock() {
        cachedCurrentTimeMinutes = ScheduleTimelineEngine.currentTimeMinutes(
            now: Date(), startHour: startHour, endHour: endHour, calendar: calendar
        )
        updateTime()
    }

    private func refreshColors() {
        let line = UIColor.label.withAlphaComponent(0.07).resolvedColor(with: traitCollection).cgColor
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        horizontalLineLayers.forEach { $0.backgroundColor = line }
        verticalLineLayers.forEach { $0.backgroundColor = line }
        currentTimeFullLineLayer.backgroundColor = UIColor.systemRed.withAlphaComponent(0.24).resolvedColor(with: traitCollection).cgColor
        currentTimeTodayLineLayer.backgroundColor = UIColor.systemRed.resolvedColor(with: traitCollection).cgColor
        currentTimeDotLayer.backgroundColor = currentTimeTodayLineLayer.backgroundColor
        CATransaction.commit()
    }

    private func updateHorizontal() {
        guard bounds.width > 0, bounds.height > 0 else { return }
        let scale = max(1, traitCollection.displayScale)
        let hairline = 1 / scale
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (index, line) in horizontalLineLayers.enumerated() {
            if index > endHour - startHour {
                line.isHidden = true
                continue
            }
            let y = gridTopInset + CGFloat(index) * hourHeight - verticalOffset
            if y < -2 || y > bounds.height + 2 {
                line.isHidden = true
            } else {
                line.isHidden = false
                line.frame = CGRect(x: 0, y: (y * scale).rounded() / scale, width: bounds.width, height: hairline)
            }
        }
        CATransaction.commit()
    }

    private func resolvedVerticalLineHeight(scale: CGFloat) -> CGFloat {
        let endOfDayY = gridTopInset + CGFloat(max(0, endHour - startHour)) * hourHeight - verticalOffset
        return (min(bounds.height, max(0, endOfDayY)) * scale).rounded() / scale
    }

    private func updateVerticalLineHeightsIfNeeded() {
        guard bounds.width > 0, bounds.height > 0 else { return }
        let scale = max(1, traitCollection.displayScale)
        let lineHeight = resolvedVerticalLineHeight(scale: scale)
        guard lastVerticalLineHeight != lineHeight else { return }
        lastVerticalLineHeight = lineHeight
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for line in verticalLineLayers where !line.isHidden {
            line.frame.size.height = lineHeight
        }
        CATransaction.commit()
    }

    private func updateVertical() {
        guard bounds.width > 0, bounds.height > 0, dayWidth > 0 else { return }
        let scale = max(1, traitCollection.displayScale)
        let width = max(1, dayWidth)
        let offsetCols = horizontalOffset / width
        let frac = offsetCols - floor(offsetCols)
        let lineTx = CATransform3DMakeTranslation(-frac * width, 0, 0)
        let lineHeight = resolvedVerticalLineHeight(scale: scale)
        lastVerticalLineHeight = lineHeight

        if let key = lastVerticalGridKey,
           abs(key.width - bounds.width) < 0.25,
           abs(key.dayWidth - width) < 0.05,
           abs(key.lineHeight - lineHeight) < 0.25,
           abs(key.scale - scale) < 0.05 {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            verticalLinesTrackLayer.sublayerTransform = lineTx
            CATransaction.commit()
            return
        }
        lastVerticalGridKey = (width: bounds.width, dayWidth: width, lineHeight: lineHeight, scale: scale)

        let hairline = 1 / scale
        let gridColor = UIColor.label.withAlphaComponent(0.07).resolvedColor(with: traitCollection).cgColor
        let maxCol = Int(ceil(bounds.width / width)) + 2
        var usedCount = 0

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        verticalLinesTrackLayer.sublayerTransform = lineTx
        for col in -1...maxCol {
            let x = (CGFloat(col) * width * scale).rounded() / scale
            let line: CALayer
            if usedCount < verticalLineLayers.count {
                line = verticalLineLayers[usedCount]
            } else {
                line = CALayer()
                verticalLinesTrackLayer.addSublayer(line)
                verticalLineLayers.append(line)
            }
            line.backgroundColor = gridColor
            line.isHidden = false
            line.frame = CGRect(x: x, y: 0, width: hairline, height: lineHeight)
            usedCount += 1
        }
        while usedCount < verticalLineLayers.count {
            verticalLineLayers[usedCount].isHidden = true
            usedCount += 1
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
