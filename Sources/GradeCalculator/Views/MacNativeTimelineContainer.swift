import SwiftUI
import AppKit
import GradeCalculatorCore

enum MacTimelinePopoverRequest {
    case create(startDate: Date, endDate: Date)
    case edit(AcademicEventWithCourse)
    case createAllDay(startDate: Date, endDate: Date)
    case editAllDay(CalendarAllDayEvent)
}

struct MacNativeTimelineContainer<MenuContent: View, PopoverContent: View>: NSViewRepresentable {
    let eventIndex: ScheduleTimelineEventIndex
    let indexKey: MacTimelineIndexKey
    let calendarEvents: [CalendarAllDayEvent]
    let visibleCount: Int
    let weekStartDate: Date
    let calendar: Calendar
    let language: AppLanguage
    let canAddEvent: Bool
    let scrollToNowTrigger: Int
    let zoomCommand: MacTimelineZoomCommand?
    @Binding var savedHourHeight: Double
    let onVisibleStartDayChanged: (Date) -> Void
    let onMoveOrResizeEvent: (UUID, AcademicEvent, Date, Date?) -> Void
    let nativeContextMenuProvider: (AcademicEventWithCourse) -> NSMenu
    @ViewBuilder let contextMenuBuilder: (AcademicEventWithCourse) -> MenuContent
    @ViewBuilder let popoverContentBuilder: (MacTimelinePopoverRequest, @escaping () -> Void) -> PopoverContent

    func makeNSView(context: Context) -> MacTimelineRootView {
        let root = MacTimelineRootView(
            initialHourHeight: CGFloat(savedHourHeight),
            initialReferenceDate: weekStartDate,
            calendar: calendar,
            language: language,
            nativeContextMenuProvider: nativeContextMenuProvider,
            contextMenuBuilder: { AnyView(contextMenuBuilder($0)) },
            popoverContentBuilder: { req, close in AnyView(popoverContentBuilder(req, close)) }
        )
        applyProps(to: root)
        return root
    }

    func updateNSView(_ nsView: MacTimelineRootView, context: Context) {
        applyProps(to: nsView)
    }

    private func applyProps(to root: MacTimelineRootView) {
        root.update(
            eventIndex: eventIndex,
            indexKey: indexKey,
            calendarEvents: calendarEvents,
            visibleCount: visibleCount,
            referenceDate: weekStartDate,
            calendar: calendar,
            language: language,
            canAddEvent: canAddEvent,
            scrollToNowTrigger: scrollToNowTrigger,
            zoomCommand: zoomCommand,
            onCommitHourHeight: { newHeight in
                savedHourHeight = newHeight
            },
            onVisibleStartDayChanged: onVisibleStartDayChanged,
            onMoveOrResizeEvent: onMoveOrResizeEvent,
            nativeContextMenuProvider: nativeContextMenuProvider,
            contextMenuBuilder: { AnyView(contextMenuBuilder($0)) },
            popoverContentBuilder: { req, close in AnyView(popoverContentBuilder(req, close)) }
        )
    }
}

@MainActor
final class MacTimelineRootView: NSView, NSPopoverDelegate, NSGestureRecognizerDelegate {
    private let startHour = 0
    private let endHour = 24
    private var totalHours: Int { endHour - startHour }
    private let timeAxisWidth: CGFloat = 58
    private let headerHeight: CGFloat = 38
    private let minAllDayHeight: CGFloat = 26
    private let gridTopInset: CGFloat = 12
    private let gridBottomInset: CGFloat = 24
    private let fallbackMinHourHeight: CGFloat = 32
    private let floorHourHeight: CGFloat = 16
    private let maxHourHeight: CGFloat = 130
    private let defaultHourHeight: CGFloat = 58
    private let minGridViewportWidth: CGFloat = 620
    private let cardMountOverscan = 4
    private let prefetchOverscan = 3
    private let allDayOverscan = 2
    private let maxCachedDays = 90
    private let maxPendingEchoes = 16
    private let rebaseThresholdDays: Double = 10_000

    private var effectiveMinHourHeight: CGFloat {
        CGFloat(
            ScheduleTimelineEngine.minimumHourHeight(
                viewportHeight: Double(scrollView.contentView.bounds.height),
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
    private var calendarEvents: [CalendarAllDayEvent] = []
    private var indexKey: MacTimelineIndexKey?
    private var visibleCount: Int = 7
    private var originDay: Date
    private var continuousDayOffset: Double = 0
    private var cardsTrackAnchorOffset: Int = 0
    private var calendar: Calendar
    private var language: AppLanguage
    private var canAddEvent: Bool = true
    private var lastScrollToNowTrigger: Int = 0
    private var lastZoomCommandTrigger: Int = 0
    private var hourHeight: CGFloat

    private var onCommitHourHeight: ((Double) -> Void)?
    private var onVisibleStartDayChanged: ((Date) -> Void)?
    private var onMoveOrResizeEvent: ((UUID, AcademicEvent, Date, Date?) -> Void)?
    private var nativeContextMenuProvider: (AcademicEventWithCourse) -> NSMenu
    private var contextMenuBuilder: (AcademicEventWithCourse) -> AnyView
    private var popoverContentBuilder: (MacTimelinePopoverRequest, @escaping () -> Void) -> AnyView

    private struct DraftTimeSlot {
        let dayOffset: Int
        let startMinute: Int
        let endMinute: Int
    }

    private enum CardDragMode {
        case move
        case resizeBottom
    }

    private struct ActiveCardDrag {
        let blockID: ScheduleTimelineBlock.ID
        let courseID: UUID
        let event: AcademicEvent
        let kind: AcademicEventKind
        let mode: CardDragMode
        var originalDayOffset: Int
        let originalStartMinute: Int
        let originalDurationMinutes: Int
        let pointerMinuteOffset: Int
        var targetDayOffset: Int
        var targetStartMinute: Int
        var targetEndMinute: Int
        var autoPanDirection: Int = 0
    }

    private var activeCardDrag: ActiveCardDrag?
    private var cardDragEscapeMonitor: Any?
    private var cardDragAutoPanLink: CADisplayLink?
    private var cardDragAutoPanProxy: CardDragAutoPanProxy?
    private var lastCardDragAutoPanTime: CFTimeInterval = 0
    private var allDayDragAnchorOffset: Int?
    private var allDayDragCurrentOffset: Int?
    private let allDayDraftPreview = NSView()
    private let cardDragPreviewView = MacTimelineDraftPreviewView()

    private let headerContainer = NSView()
    private let cornerLabel = NSTextField(labelWithString: "")
    private let headerClipView = NSView()
    private let headerTrackView = MacTimelinePassthroughView()
    private let headerSeparator = NSView()

    private let allDayContainer = NSView()
    private let allDayTitleLabel = NSTextField(labelWithString: "")
    private let allDayClipView = NSView()
    private let allDayTrackView = MacTimelinePassthroughView()
    private let allDaySeparator = NSView()

    private let bodyContainer = NSView()
    private let timeAxisView = MacTimeAxisDrawingView()
    private let scrollView = MacTimelineScrollView()
    private let documentContainer = MacFlippedContainerView()
    private let gridCanvasView = MacTimelineGridCanvasView()
    private let cardsLayer = MacTimelineCardsLayerView()
    private let cardsTrackView = MacTimelinePassthroughView()
    private let draftPreviewView = MacTimelineDraftPreviewView()

    private var headerColumnPool: [Int: MacTimelineHeaderColumnView] = [:]
    private var reusableHeaderViews: [MacTimelineHeaderColumnView] = []
    private var weekdayLabelCache: [Int: String] = [:]

    private var allDayColumnContainers: [Int: NSView] = [:]
    private var allDayHostViews: [NSView] = []
    private var currentAllDayHeight: CGFloat = 0
    private var lastHydratedAllDayRange: Range<Int>?
    private var lastRenderedAllDaySpans: [TimelineAllDaySpanItem]?
    private var lastAllDayWidth: CGFloat = 0

    private var dayColumnCache: [Date: ScheduleTimelineDayColumn] = [:]
    private var dayColumnCacheOrder: [Date] = []

    private var mountedCards: [ScheduleTimelineBlock.ID: MountedCardEntry] = [:]
    private var reusableCardPool: [MacNativeTimelineCardView] = []
    private let maxReusableCardPool = 60
    private var mountedDayOffsets: Set<Int> = []
    private var activeDraftSlot: DraftTimeSlot?
    private weak var activePopover: NSPopover?

    private var pendingReportedStartDays: [Date] = []
    private var lastExternalReferenceDate: Date?

    private var lastViewportWidth: CGFloat = 0
    private var lastLayoutBoundsSize: CGSize = .zero
    private var lastVerticalScrollY: CGFloat = 0
    private var didInitialAutoScroll = false
    private var isApplyingProgrammaticOrigin = false
    private var ignoreHorizontalMomentumUntilNextGesture = false
    private enum HorizontalMotionState { case idle, dragging, decelerating }
    private var horizontalMotionState: HorizontalMotionState = .idle
    private var horizontalGestureStartDayOffset: Double = 0
    private var horizontalVelocity: CGFloat = 0
    private var lastHorizontalSampleTime: CFTimeInterval = 0
    private var horizontalDisplayLink: CADisplayLink?
    private var horizontalDisplayLinkProxy: HorizontalDisplayLinkProxy?
    private var auxiliaryDisplayLink: CADisplayLink?
    private var auxiliaryDisplayLinkProxy: AuxiliaryDisplayLinkProxy?
    private var verticalAnimation: (start: CGFloat, target: CGFloat, time: CFTimeInterval)?
    private var zoomAnimation: (start: CGFloat, target: CGFloat, time: CFTimeInterval, location: NSPoint)?
    private var horizontalGlideStarted: CFTimeInterval = 0
    private var horizontalGlideStartOffset: Double = 0
    private var horizontalGlideTargetOffset: Double = 0
    private var horizontalGlideSpeedDays: Double = 0
    private var horizontalGlideTau: CGFloat = 10.05
    private var horizontalGlideActive = false
    private var horizontalSnapDayOffset = 0
    private var horizontalSnapIsDiscrete = false
    private var discreteWheelTargetDayOffset = 0
    private var commitHourHeightTask: Task<Void, Never>?
    private var hydrationTask: Task<Void, Never>?
    private var hydrationDebounceTask: Task<Void, Never>?
    private var hydrationGeneration: UInt64 = 0
    private var minuteTask: Task<Void, Never>?
    private var lastObservedDay: Date

    private struct MountedCardEntry {
        let view: MacNativeTimelineCardView
        let dayOffset: Int
        let block: ScheduleTimelineBlock
        let lastBlockHeight: CGFloat
    }

    init(
        initialHourHeight: CGFloat,
        initialReferenceDate: Date,
        calendar: Calendar,
        language: AppLanguage,
        nativeContextMenuProvider: @escaping (AcademicEventWithCourse) -> NSMenu,
        contextMenuBuilder: @escaping (AcademicEventWithCourse) -> AnyView,
        popoverContentBuilder: @escaping (MacTimelinePopoverRequest, @escaping () -> Void) -> AnyView
    ) {
        self.hourHeight = max(floorHourHeight, min(maxHourHeight, initialHourHeight))
        self.originDay = calendar.startOfDay(for: initialReferenceDate)
        self.calendar = calendar
        self.language = language
        self.nativeContextMenuProvider = nativeContextMenuProvider
        self.contextMenuBuilder = contextMenuBuilder
        self.popoverContentBuilder = popoverContentBuilder
        self.lastObservedDay = calendar.startOfDay(for: Date())
        super.init(frame: .zero)
        setupHierarchy()
        startMinuteTimer()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    isolated deinit {
        horizontalDisplayLink?.invalidate()
        auxiliaryDisplayLink?.invalidate()
        cardDragAutoPanLink?.invalidate()
        if let monitor = cardDragEscapeMonitor {
            NSEvent.removeMonitor(monitor)
        }
        hydrationTask?.cancel()
        hydrationDebounceTask?.cancel()
        NotificationCenter.default.removeObserver(self)
    }

    override var isFlipped: Bool { true }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        effectiveAppearance.performAsCurrentDrawingAppearance {
            gridCanvasView.layer?.backgroundColor = MacTimelinePalette.background.cgColor
            headerSeparator.layer?.backgroundColor = MacTimelinePalette.gridCGColor
            allDaySeparator.layer?.backgroundColor = MacTimelinePalette.gridCGColor
            for colContainer in allDayColumnContainers.values {
                colContainer.subviews.first?.layer?.backgroundColor = MacTimelinePalette.gridCGColor
            }
        }
        timeAxisView.needsDisplay = true
        gridCanvasView.needsDisplay = true
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil {
            minuteTask?.cancel()
            minuteTask = nil
            cancelHydration()
            cancelActiveCardDrag()
            stopHorizontalDisplayLink()
            horizontalGlideActive = false
            horizontalMotionState = .idle
            horizontalSnapIsDiscrete = false
            dismissActivePopover(clearDraft: true)
            stopAuxiliaryAnimations()
            if commitHourHeightTask != nil {
                commitHourHeightTask?.cancel()
                commitHourHeightTask = nil
                onCommitHourHeight?(Double(hourHeight))
            }
        } else {
            handleClockTick()
            if minuteTask == nil {
                startMinuteTimer()
            }
        }
    }

    private func setupHierarchy() {
        wantsLayer = true

        headerContainer.wantsLayer = true
        addSubview(headerContainer)

        cornerLabel.font = .monospacedDigitSystemFont(ofSize: 10, weight: .medium)
        cornerLabel.textColor = .tertiaryLabelColor
        cornerLabel.alignment = .right
        cornerLabel.toolTip = language.pick(
            "Thu phóng bằng touchpad hoặc Command + cuộn; Shift + cuộn để chuyển ngày; nhấn đúp để đặt lại cỡ mặc định",
            "Zoom with trackpad pinch or Command + scroll; Shift + scroll to change days; double-click to reset"
        )
        let doubleClick = NSClickGestureRecognizer(target: self, action: #selector(handleDoubleClickResetZoom))
        doubleClick.numberOfClicksRequired = 2
        cornerLabel.addGestureRecognizer(doubleClick)
        headerContainer.addSubview(cornerLabel)

        headerClipView.wantsLayer = true
        headerClipView.layer?.masksToBounds = true
        headerContainer.addSubview(headerClipView)
        headerClipView.addSubview(headerTrackView)

        headerSeparator.wantsLayer = true
        headerSeparator.layer?.backgroundColor = MacTimelinePalette.gridCGColor
        headerContainer.addSubview(headerSeparator)

        allDayContainer.wantsLayer = true
        allDayContainer.isHidden = false
        addSubview(allDayContainer)

        allDayTitleLabel.font = .systemFont(ofSize: 10, weight: .medium)
        allDayTitleLabel.textColor = .secondaryLabelColor
        allDayTitleLabel.alignment = .right
        allDayContainer.addSubview(allDayTitleLabel)

        allDayClipView.wantsLayer = true
        allDayClipView.layer?.masksToBounds = true
        allDayContainer.addSubview(allDayClipView)
        allDayClipView.addSubview(allDayTrackView)

        allDayDraftPreview.wantsLayer = true
        allDayDraftPreview.layer?.cornerRadius = 5
        allDayDraftPreview.layer?.borderWidth = 1
        allDayDraftPreview.layer?.backgroundColor = NSColor.controlAccentColor.withAlphaComponent(0.18).cgColor
        allDayDraftPreview.layer?.borderColor = NSColor.controlAccentColor.withAlphaComponent(0.6).cgColor
        allDayDraftPreview.isHidden = true
        allDayTrackView.addSubview(allDayDraftPreview)

        let allDayPan = NSPanGestureRecognizer(target: self, action: #selector(handleAllDayPan(_:)))
        allDayPan.buttonMask = 0x1
        allDayPan.delegate = self
        allDayClipView.addGestureRecognizer(allDayPan)

        let allDayClick = NSClickGestureRecognizer(target: self, action: #selector(handleAllDayClick(_:)))
        allDayClick.buttonMask = 0x1
        allDayClick.delegate = self
        allDayClipView.addGestureRecognizer(allDayClick)

        allDaySeparator.wantsLayer = true
        allDaySeparator.layer?.backgroundColor = MacTimelinePalette.gridCGColor
        allDayContainer.addSubview(allDaySeparator)

        addSubview(bodyContainer)

        timeAxisView.wantsLayer = true
        timeAxisView.layer?.masksToBounds = true
        timeAxisView.gridTopInset = gridTopInset
        bodyContainer.addSubview(timeAxisView)

        gridCanvasView.wantsLayer = true
        gridCanvasView.layer?.masksToBounds = true
        gridCanvasView.layer?.backgroundColor = MacTimelinePalette.background.cgColor
        gridCanvasView.gridTopInset = gridTopInset
        bodyContainer.addSubview(gridCanvasView)

        scrollView.drawsBackground = false
        scrollView.borderType = .noBorder
        scrollView.scrollerStyle = .overlay
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.verticalScrollElasticity = .allowed
        scrollView.horizontalScrollElasticity = .none
        scrollView.contentView = MacFlippedClipView()
        scrollView.contentView.drawsBackground = false
        scrollView.contentView.postsBoundsChangedNotifications = true
        scrollView.documentView = documentContainer

        scrollView.onMagnify = { [weak self] magnification, locationInWindow in
            self?.handleMagnify(magnification: magnification, locationInWindow: locationInWindow)
        }
        scrollView.onCommandScroll = { [weak self] deltaY, hasPrecise, locationInWindow in
            self?.handleCommandScroll(deltaY: deltaY, hasPrecise: hasPrecise, locationInWindow: locationInWindow)
        }
        scrollView.onBeginVerticalGesture = { [weak self] in
            self?.handleBeginVerticalGesture()
        }
        scrollView.onHorizontalPan = { [weak self] deltaX, phase, momentumPhase, hasPrecise, timestamp in
            self?.handleHorizontalScroll(deltaX: deltaX, phase: phase, momentumPhase: momentumPhase, hasPrecise: hasPrecise, timestamp: timestamp)
        }

        bodyContainer.addSubview(scrollView)

        documentContainer.addSubview(cardsLayer)
        cardsLayer.addSubview(cardsTrackView)

        draftPreviewView.isHidden = true
        cardsTrackView.addSubview(draftPreviewView)

        cardDragPreviewView.isHidden = true
        cardsTrackView.addSubview(cardDragPreviewView)

        cardsLayer.canInteractAtPoint = { [weak self] point in
            guard let self else { return false }
            let trackPoint = self.cardsTrackView.convert(point, from: self.cardsLayer)
            return !self.mountedCards.values.contains { $0.view.frame.contains(trackPoint) }
        }
        cardsLayer.onSingleClickEmpty = { [weak self] in
            self?.dismissActivePopover(clearDraft: true)
        }
        cardsLayer.onDoubleClickEmpty = { [weak self] point in
            self?.handleEmptySlotDoubleClick(at: point)
        }
        cardsLayer.onDragBegan = { [weak self] point in
            self?.handleEmptySlotDragBegan(at: point) ?? false
        }
        cardsLayer.onDragChanged = { [weak self] startPoint, currentPoint in
            self?.handleEmptySlotDragChanged(startPoint: startPoint, currentPoint: currentPoint)
        }
        cardsLayer.onDragEnded = { [weak self] in
            self?.handleEmptySlotDragEnded()
        }
        cardsLayer.onDragCancelled = { [weak self] in
            self?.clearDraftPreview()
        }

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleClipBoundsDidChange(_:)),
            name: NSView.boundsDidChangeNotification,
            object: scrollView.contentView
        )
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
            syncDrawingProperties()
        } else {
            timeAxisView.needsDisplay = true
            gridCanvasView.needsDisplay = true
        }
    }

    private func date(forDayOffset offset: Int) -> Date {
        calendar.date(byAdding: .day, value: offset, to: originDay)
            ?? originDay.addingTimeInterval(Double(offset) * 86_400)
    }

    private func dayOffset(for date: Date) -> Int {
        let normalized = calendar.startOfDay(for: date)
        return calendar.dateComponents([.day], from: originDay, to: normalized).day ?? 0
    }

    private var todayDayOffset: Int {
        dayOffset(for: lastObservedDay)
    }

    private var currentVisibleStartOffset: Int {
        Int(floor(continuousDayOffset + 0.0001))
    }

    private var visibleColumnCount: CGFloat {
        let viewportW = max(1, scrollView.contentView.bounds.width)
        return viewportW / max(1, dayWidth)
    }

    private var visibleDayRange: Range<Int> {
        let first = Int(floor(continuousDayOffset))
        let last = max(first, Int(ceil(continuousDayOffset + Double(visibleColumnCount))) - 1)
        return first..<(last + 1)
    }

    private var isTodayVisible: Bool {
        let todayOffset = todayDayOffset
        let range = visibleDayRange
        return todayOffset >= range.lowerBound && todayOffset < range.upperBound
    }

    private func cachedColumn(forDayOffset offset: Int) -> ScheduleTimelineDayColumn {
        let day = date(forDayOffset: offset)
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

    func update(
        eventIndex: ScheduleTimelineEventIndex,
        indexKey: MacTimelineIndexKey,
        calendarEvents: [CalendarAllDayEvent],
        visibleCount: Int,
        referenceDate: Date,
        calendar: Calendar,
        language: AppLanguage,
        canAddEvent: Bool,
        scrollToNowTrigger: Int,
        zoomCommand: MacTimelineZoomCommand?,
        onCommitHourHeight: @escaping (Double) -> Void,
        onVisibleStartDayChanged: @escaping (Date) -> Void,
        onMoveOrResizeEvent: @escaping (UUID, AcademicEvent, Date, Date?) -> Void,
        nativeContextMenuProvider: @escaping (AcademicEventWithCourse) -> NSMenu,
        contextMenuBuilder: @escaping (AcademicEventWithCourse) -> AnyView,
        popoverContentBuilder: @escaping (MacTimelinePopoverRequest, @escaping () -> Void) -> AnyView
    ) {
        let indexChanged = self.indexKey != indexKey
        let calendarEventsChanged = self.calendarEvents != calendarEvents
        let visibleCountChanged = self.visibleCount != max(1, visibleCount)
        let langChanged = self.language != language
        let timeZoneChanged = self.calendar.timeZone.identifier != calendar.timeZone.identifier

        self.eventIndex = eventIndex
        self.calendarEvents = calendarEvents
        self.indexKey = indexKey
        self.visibleCount = max(1, visibleCount)
        self.calendar = calendar
        self.language = language
        self.canAddEvent = canAddEvent
        self.onCommitHourHeight = onCommitHourHeight
        self.onVisibleStartDayChanged = onVisibleStartDayChanged
        self.onMoveOrResizeEvent = onMoveOrResizeEvent
        self.nativeContextMenuProvider = nativeContextMenuProvider
        self.contextMenuBuilder = contextMenuBuilder
        self.popoverContentBuilder = popoverContentBuilder

        if langChanged || timeZoneChanged {
            weekdayLabelCache.removeAll(keepingCapacity: true)
            lastObservedDay = calendar.startOfDay(for: Date())
        }

        cornerLabel.stringValue = timeZoneLabel(for: date(forDayOffset: Int(continuousDayOffset.rounded())))
        cornerLabel.toolTip = language.pick(
            "Thu phóng bằng touchpad hoặc Command + cuộn; Shift + cuộn để chuyển ngày; nhấn đúp để đặt lại cỡ mặc định",
            "Zoom with trackpad pinch or Command + scroll; Shift + scroll to change days; double-click to reset"
        )
        allDayTitleLabel.stringValue = language.pick("Cả ngày", "All-day")

        let normalizedRef = calendar.startOfDay(for: referenceDate)
        var didJumpToExternalDate = false
        if let echoIndex = pendingReportedStartDays.lastIndex(of: normalizedRef) {
            pendingReportedStartDays.removeFirst(echoIndex + 1)
        } else if lastExternalReferenceDate == nil {
            lastExternalReferenceDate = normalizedRef
            originDay = normalizedRef
            continuousDayOffset = 0
            cardsTrackAnchorOffset = 0
        } else if normalizedRef != lastExternalReferenceDate {
            lastExternalReferenceDate = normalizedRef
            pendingReportedStartDays.removeAll(keepingCapacity: true)
            stopHorizontalGlideForExternalJump()
            originDay = normalizedRef
            continuousDayOffset = 0
            cardsTrackAnchorOffset = 0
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
        syncHorizontalTrackFrames()
        updateHeaderPool(forceReconfigure: langChanged || timeZoneChanged || didJumpToExternalDate)

        if (indexChanged || calendarEventsChanged || langChanged || timeZoneChanged || visibleCountChanged || didJumpToExternalDate)
            && horizontalMotionState == .idle {
            if indexChanged || langChanged || timeZoneChanged || visibleCountChanged || didJumpToExternalDate {
                hydrateVisibleAndPrefetch(updateAllDay: true)
            } else {
                rebuildAllDayStrip(for: allDayTargetRange(for: visibleDayRange), allowHeightChange: true)
            }
        }

        if triggerScrolled && didInitialAutoScroll {
            scrollToNow(animated: true)
        }

        if let zoomCommand, zoomCommand.trigger != lastZoomCommandTrigger {
            lastZoomCommandTrigger = zoomCommand.trigger
            if didInitialAutoScroll {
                applyKeyboardZoom(zoomCommand.action)
            }
        }
    }

    private func applyKeyboardZoom(_ action: MacTimelineZoomAction) {
        switch action {
        case .reset:
            handleDoubleClickResetZoom()
        case .zoomIn, .zoomOut:
            let step: CGFloat = action == .zoomIn ? 1.18 : (1.0 / 1.18)
            let centerInWindow = scrollView.convert(NSPoint(x: scrollView.bounds.midX, y: scrollView.bounds.midY), to: nil)
            applyAnchoredZoom(factor: step, locationInWindow: centerInWindow)
        }
    }

    private func stopHorizontalGlideForExternalJump() {
        cancelHydration()
        horizontalGlideActive = false
        stopHorizontalDisplayLink()
        horizontalMotionState = .idle
        horizontalSnapIsDiscrete = false
        discreteWheelTargetDayOffset = 0
        horizontalVelocity = 0
        ignoreHorizontalMomentumUntilNextGesture = false
        dismissActivePopover(clearDraft: true)
    }

    private func reportVisibleStartDay(_ day: Date) {
        let normalized = calendar.startOfDay(for: day)
        pendingReportedStartDays.append(normalized)
        if pendingReportedStartDays.count > maxPendingEchoes {
            pendingReportedStartDays.removeFirst(pendingReportedStartDays.count - maxPendingEchoes)
        }
        lastExternalReferenceDate = normalized
        onVisibleStartDayChanged?(normalized)
    }

    private var dayWidth: CGFloat {
        let viewportW = max(minGridViewportWidth, bounds.width - timeAxisWidth)
        return viewportW / CGFloat(max(1, visibleCount))
    }

    private var totalGridHeight: CGFloat {
        gridTopInset + CGFloat(totalHours) * hourHeight + gridBottomInset
    }

    private func timeZoneLabel(for referenceDate: Date) -> String {
        let seconds = calendar.timeZone.secondsFromGMT(for: referenceDate)
        let hours = seconds / 3600
        let mins = abs(seconds % 3600) / 60
        let sign = seconds >= 0 ? "+" : "-"
        if mins == 0 {
            return "GMT\(sign)\(abs(hours))"
        }
        return String(format: "GMT%@%d:%02d", sign, abs(hours), mins)
    }

    override func layout() {
        super.layout()
        guard abs(bounds.width - lastLayoutBoundsSize.width) > 0.5
            || abs(bounds.height - lastLayoutBoundsSize.height) > 0.5 else {
            return
        }
        lastLayoutBoundsSize = bounds.size
        layoutContainers(forceCardSync: true)
    }

    private func layoutContainers(forceCardSync: Bool) {
        guard bounds.width > 0, bounds.height > 0 else { return }

        let widthChanged = abs(bounds.width - lastViewportWidth) > 0.5
        lastViewportWidth = bounds.width

        let allDayHeight = max(minAllDayHeight, currentAllDayHeight)
        let viewportWidth = max(1, bounds.width - timeAxisWidth)

        headerContainer.frame = NSRect(x: 0, y: 0, width: bounds.width, height: headerHeight)
        cornerLabel.frame = NSRect(x: 4, y: 12, width: timeAxisWidth - 12, height: 18)
        headerClipView.frame = NSRect(x: timeAxisWidth, y: 0, width: viewportWidth, height: headerHeight)
        let hairline = 1.0 / max(1, window?.backingScaleFactor ?? 1)
        headerSeparator.frame = NSRect(x: 0, y: headerHeight - hairline, width: bounds.width, height: hairline)

        allDayContainer.isHidden = false
        allDayContainer.frame = NSRect(x: 0, y: headerHeight, width: bounds.width, height: allDayHeight)
        allDayTitleLabel.frame = NSRect(x: 4, y: 6, width: timeAxisWidth - 12, height: 16)
        allDayClipView.frame = NSRect(x: timeAxisWidth, y: 0, width: viewportWidth, height: allDayHeight)
        allDaySeparator.frame = NSRect(x: 0, y: allDayHeight - hairline, width: bounds.width, height: hairline)

        let bodyTop = headerHeight + allDayHeight
        let bodyHeight = max(1, bounds.height - bodyTop)
        bodyContainer.frame = NSRect(x: 0, y: bodyTop, width: bounds.width, height: bodyHeight)

        timeAxisView.frame = NSRect(x: 0, y: 0, width: timeAxisWidth, height: bodyHeight)
        scrollView.frame = NSRect(x: timeAxisWidth, y: 0, width: viewportWidth, height: bodyHeight)
        gridCanvasView.frame = scrollView.frame

        if !didInitialAutoScroll {
            hourHeight = max(effectiveMinHourHeight, hourHeight)
        }
        let contentHeight = max(bodyHeight, totalGridHeight)

        documentContainer.frame = NSRect(x: 0, y: 0, width: viewportWidth, height: contentHeight)
        cardsLayer.frame = documentContainer.bounds

        let colWidth = dayWidth
        headerTrackView.frame = NSRect(
            x: (CGFloat(cardsTrackAnchorOffset) - CGFloat(continuousDayOffset)) * colWidth,
            y: 0,
            width: 0,
            height: headerHeight
        )
        allDayTrackView.frame = NSRect(
            x: (CGFloat(cardsTrackAnchorOffset) - CGFloat(continuousDayOffset)) * colWidth,
            y: 0,
            width: 0,
            height: allDayHeight
        )
        cardsTrackView.frame = NSRect(
            x: (CGFloat(cardsTrackAnchorOffset) - CGFloat(continuousDayOffset)) * colWidth,
            y: 0,
            width: 0,
            height: contentHeight
        )

        if widthChanged {
            for (offset, colView) in headerColumnPool {
                colView.frame = NSRect(x: CGFloat(offset - cardsTrackAnchorOffset) * colWidth, y: 0, width: colWidth, height: headerHeight)
            }
            for (offset, colContainer) in allDayColumnContainers {
                colContainer.frame = NSRect(x: CGFloat(offset - cardsTrackAnchorOffset) * colWidth, y: 0, width: colWidth, height: allDayHeight)
                colContainer.subviews.first?.frame = NSRect(x: 0, y: 0, width: hairline, height: allDayHeight)
            }
        }

        syncDrawingProperties()

        if !didInitialAutoScroll {
            didInitialAutoScroll = true
            scrollToInitialTime(animated: false)
            updateHeaderPool(forceReconfigure: true)
            hydrateVisibleAndPrefetch(updateAllDay: true)
        } else if forceCardSync || widthChanged {
            updateHeaderPool(forceReconfigure: false)
            repositionMountedCards(forceRootViewUpdate: true)
        }
    }

    private func syncHorizontalTrackFrames() {
        let colWidth = dayWidth
        let trackX = (CGFloat(cardsTrackAnchorOffset) - CGFloat(continuousDayOffset)) * colWidth
        headerTrackView.frame.origin.x = trackX
        allDayTrackView.frame.origin.x = trackX
        cardsTrackView.frame.origin.x = trackX
        gridCanvasView.dayWidth = colWidth
        gridCanvasView.horizontalDayOffset = continuousDayOffset
        gridCanvasView.visibleColumnCount = visibleColumnCount
        gridCanvasView.todayDayOffset = todayDayOffset
        gridCanvasView.needsDisplay = true
        timeAxisView.showCurrentTimeBadge = isTodayVisible
        timeAxisView.needsDisplay = true
    }

    private func rebaseOriginIfNeeded() {
        guard abs(continuousDayOffset) > rebaseThresholdDays else { return }
        let wholeShift = Int(continuousDayOffset.rounded())
        guard wholeShift != 0 else { return }
        originDay = date(forDayOffset: wholeShift)
        continuousDayOffset -= Double(wholeShift)
        horizontalGestureStartDayOffset -= Double(wholeShift)
        discreteWheelTargetDayOffset -= wholeShift
        horizontalGlideStartOffset -= Double(wholeShift)
        horizontalGlideTargetOffset -= Double(wholeShift)
        horizontalSnapDayOffset -= wholeShift
        cardsTrackAnchorOffset -= wholeShift

        var newHeaderPool: [Int: MacTimelineHeaderColumnView] = [:]
        newHeaderPool.reserveCapacity(headerColumnPool.count)
        for (offset, view) in headerColumnPool {
            newHeaderPool[offset - wholeShift] = view
        }
        headerColumnPool = newHeaderPool

        var newAllDayContainers: [Int: NSView] = [:]
        newAllDayContainers.reserveCapacity(allDayColumnContainers.count)
        for (offset, view) in allDayColumnContainers {
            newAllDayContainers[offset - wholeShift] = view
        }
        allDayColumnContainers = newAllDayContainers
        if let oldRange = lastHydratedAllDayRange {
            lastHydratedAllDayRange = (oldRange.lowerBound - wholeShift)..<(oldRange.upperBound - wholeShift)
        }

        var newMounted: [ScheduleTimelineBlock.ID: MountedCardEntry] = [:]
        newMounted.reserveCapacity(mountedCards.count)
        for (id, entry) in mountedCards {
            newMounted[id] = MountedCardEntry(
                view: entry.view,
                dayOffset: entry.dayOffset - wholeShift,
                block: entry.block,
                lastBlockHeight: entry.lastBlockHeight
            )
        }
        mountedCards = newMounted
        mountedDayOffsets = Set(mountedDayOffsets.map { $0 - wholeShift })

        if let slot = activeDraftSlot {
            activeDraftSlot = DraftTimeSlot(
                dayOffset: slot.dayOffset - wholeShift,
                startMinute: slot.startMinute,
                endMinute: slot.endMinute
            )
        }
        if let drag = dragSession {
            dragSession = (drag.dayOffset - wholeShift, drag.anchorMinute)
        }
        if activeCardDrag != nil {
            activeCardDrag?.originalDayOffset -= wholeShift
            activeCardDrag?.targetDayOffset -= wholeShift
        }
        if let anchor = allDayDragAnchorOffset {
            allDayDragAnchorOffset = anchor - wholeShift
        }
        if let current = allDayDragCurrentOffset {
            allDayDragCurrentOffset = current - wholeShift
        }
    }

    private func syncDrawingProperties() {
        let originY = scrollView.contentView.bounds.origin.y
        timeAxisView.startHour = startHour
        timeAxisView.endHour = endHour
        timeAxisView.hourHeight = hourHeight
        timeAxisView.verticalOffset = originY
        timeAxisView.calendar = calendar
        timeAxisView.showCurrentTimeBadge = isTodayVisible
        timeAxisView.needsDisplay = true

        gridCanvasView.startHour = startHour
        gridCanvasView.endHour = endHour
        gridCanvasView.hourHeight = hourHeight
        gridCanvasView.dayWidth = dayWidth
        gridCanvasView.horizontalDayOffset = continuousDayOffset
        gridCanvasView.visibleColumnCount = visibleColumnCount
        gridCanvasView.verticalOffset = originY
        gridCanvasView.todayDayOffset = todayDayOffset
        gridCanvasView.calendar = calendar
        gridCanvasView.needsDisplay = true
    }

    private func scrollToInitialTime(animated: Bool) {
        let viewportHeight = scrollView.contentView.bounds.height
        guard viewportHeight > 0 else { return }
        verticalAnimation = nil
        let dummyLayout = ScheduleTimelineWeekLayout(startHour: startHour, endHour: endHour, columns: [])
        let rawY = ScheduleTimelineEngine.initialScrollOffsetY(
            layout: dummyLayout,
            hourHeight: Double(hourHeight),
            gridTopInset: Double(gridTopInset),
            containsToday: isTodayVisible,
            calendar: calendar
        )
        let maxY = max(0, documentContainer.bounds.height - viewportHeight)
        let clampedY = max(0, min(maxY, CGFloat(rawY)))
        let startY = scrollView.contentView.bounds.origin.y

        if animated && abs(startY - clampedY) > 1.0 {
            verticalAnimation = (startY, clampedY, CACurrentMediaTime())
            ensureAuxiliaryDisplayLink()
        } else {
            applyScrollOrigin(NSPoint(x: 0, y: clampedY))
            syncDrawingProperties()
            stopAuxiliaryDisplayLinkIfIdle()
        }
    }

    private func ensureAuxiliaryDisplayLink() {
        guard auxiliaryDisplayLink == nil else { return }
        let proxy = AuxiliaryDisplayLinkProxy(owner: self)
        auxiliaryDisplayLinkProxy = proxy
        let link = displayLink(target: proxy, selector: #selector(AuxiliaryDisplayLinkProxy.tick(_:)))
        auxiliaryDisplayLink = link
        link.add(to: .main, forMode: .common)
    }

    private func stopAuxiliaryDisplayLinkIfIdle() {
        guard verticalAnimation == nil, zoomAnimation == nil else { return }
        auxiliaryDisplayLink?.invalidate()
        auxiliaryDisplayLink = nil
        auxiliaryDisplayLinkProxy = nil
    }

    private func stopAuxiliaryAnimations() {
        verticalAnimation = nil
        zoomAnimation = nil
        stopAuxiliaryDisplayLinkIfIdle()
    }

    fileprivate func advanceAuxiliaryAnimations() {
        let now = CACurrentMediaTime()
        if let animation = verticalAnimation {
            let progress = min(1, (now - animation.time) / 0.22)
            let eased = 1 - pow(1 - progress, 3)
            let y = animation.start + (animation.target - animation.start) * CGFloat(eased)
            applyScrollOrigin(NSPoint(x: 0, y: y))
            syncDrawingProperties()
            if progress >= 1 { verticalAnimation = nil }
        }
        if let animation = zoomAnimation {
            let progress = min(1, (now - animation.time) / 0.18)
            let eased = 1 - pow(1 - progress, 3)
            let height = animation.start + (animation.target - animation.start) * CGFloat(eased)
            applyAnchoredZoom(factor: height / hourHeight, locationInWindow: animation.location)
            if progress >= 1 { zoomAnimation = nil }
        }
        stopAuxiliaryDisplayLinkIfIdle()
    }

    private func scrollToNow(animated: Bool) {
        scrollToInitialTime(animated: animated)
    }

    private func applyScrollOrigin(_ origin: NSPoint) {
        isApplyingProgrammaticOrigin = true
        let clampedOrigin = NSPoint(x: 0, y: origin.y)
        scrollView.contentView.setBoundsOrigin(clampedOrigin)
        scrollView.reflectScrolledClipView(scrollView.contentView)
        lastVerticalScrollY = clampedOrigin.y
        isApplyingProgrammaticOrigin = false
    }

    @objc private func handleClipBoundsDidChange(_ notification: Notification) {
        guard !isApplyingProgrammaticOrigin else { return }
        let origin = scrollView.contentView.bounds.origin
        if origin.x != 0 {
            applyScrollOrigin(NSPoint(x: 0, y: origin.y))
        }
        let yChanged = abs(origin.y - lastVerticalScrollY) > 0.01
        guard yChanged else { return }
        lastVerticalScrollY = origin.y
        timeAxisView.verticalOffset = origin.y
        timeAxisView.needsDisplay = true
        gridCanvasView.verticalOffset = origin.y
        gridCanvasView.needsDisplay = true
    }

    // MARK: - Pooled Header & All-Day Builders

    private func weekdayLabel(for day: Date) -> String {
        let weekdayNum = calendar.component(.weekday, from: day)
        if let cached = weekdayLabelCache[weekdayNum] {
            return cached
        }
        let formatted = day.formatted(
            Date.FormatStyle().weekday(.abbreviated).locale(language.locale)
        )
        weekdayLabelCache[weekdayNum] = formatted
        return formatted
    }

    private func updateHeaderPool(forceReconfigure: Bool) {
        let range = visibleDayRange
        let desiredLower = range.lowerBound - 2
        let desiredUpper = range.upperBound + 2
        let desiredRange = desiredLower..<desiredUpper
        let colWidth = dayWidth
        let todayOffset = todayDayOffset

        for (offset, view) in headerColumnPool where !desiredRange.contains(offset) {
            view.isHidden = true
            reusableHeaderViews.append(view)
            headerColumnPool.removeValue(forKey: offset)
        }

        for offset in desiredRange {
            let x = CGFloat(offset - cardsTrackAnchorOffset) * colWidth
            if let existing = headerColumnPool[offset] {
                existing.frame = NSRect(x: x, y: 0, width: colWidth, height: headerHeight)
                if forceReconfigure {
                    configureHeaderView(existing, dayOffset: offset, todayOffset: todayOffset)
                }
            } else {
                let colView: MacTimelineHeaderColumnView
                if let recycled = reusableHeaderViews.popLast() {
                    colView = recycled
                    colView.isHidden = false
                } else {
                    colView = MacTimelineHeaderColumnView()
                    headerTrackView.addSubview(colView)
                }
                colView.frame = NSRect(x: x, y: 0, width: colWidth, height: headerHeight)
                configureHeaderView(colView, dayOffset: offset, todayOffset: todayOffset)
                headerColumnPool[offset] = colView
            }
        }
    }

    private func configureHeaderView(_ view: MacTimelineHeaderColumnView, dayOffset: Int, todayOffset: Int) {
        let day = date(forDayOffset: dayOffset)
        let weekdayNum = calendar.component(.weekday, from: day)
        let isWeekend = weekdayNum == 1 || weekdayNum == 7
        let dayNum = "\(calendar.component(.day, from: day))"
        view.configure(
            weekdayText: weekdayLabel(for: day),
            dayNumberText: dayNum,
            isToday: dayOffset == todayOffset,
            isWeekend: isWeekend
        )
    }

    private func clearAllDayStrip() {
        allDayHostViews.forEach { $0.removeFromSuperview() }
        allDayHostViews.removeAll(keepingCapacity: true)
        allDayColumnContainers.values.forEach { $0.removeFromSuperview() }
        allDayColumnContainers.removeAll(keepingCapacity: true)
        lastHydratedAllDayRange = nil
        lastRenderedAllDaySpans = nil
    }

    private func allDayTargetRange(for visible: Range<Int>) -> Range<Int> {
        (visible.lowerBound - allDayOverscan)..<(visible.upperBound + allDayOverscan)
    }

    private func rebuildAllDayStrip(for range: Range<Int>, allowHeightChange: Bool = true) {
        let visibleStartDay = date(forDayOffset: range.lowerBound)
        var courseAllDayByLocalOffset: [Int: [AcademicEventWithCourse]] = [:]
        for offset in range {
            let events = cachedColumn(forDayOffset: offset).allDayEvents
            if !events.isEmpty {
                courseAllDayByLocalOffset[offset - range.lowerBound] = events
            }
        }

        let spans = ScheduleTimelineEngine.packAllDaySpans(
            visibleStartDay: visibleStartDay,
            visibleCount: range.count,
            courseAllDayByOffset: courseAllDayByLocalOffset,
            calendarEvents: calendarEvents,
            calendar: calendar
        )
        let colWidth = dayWidth
        if lastHydratedAllDayRange == range,
           lastRenderedAllDaySpans == spans,
           abs(lastAllDayWidth - colWidth) < 0.1,
           !allowHeightChange {
            return
        }

        let visible = visibleDayRange
        let visibleSpansForHeight = spans.filter { span in
            let absStart = range.lowerBound + span.startOffset
            let absEnd = range.lowerBound + span.endOffset
            return absEnd >= visible.lowerBound && absStart < visible.upperBound
        }
        let maxLaneCount = (visibleSpansForHeight.map(\.lane).max() ?? -1) + 1
        let maxVisibleLanes = 3
        let visibleRowCount = max(1, min(maxVisibleLanes, maxLaneCount))
        let computedHeight: CGFloat = maxLaneCount > 0
            ? max(minAllDayHeight, CGFloat(visibleRowCount) * 20 + CGFloat(max(0, visibleRowCount - 1)) * 3 + 6)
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

        let hairline = 1.0 / max(1, window?.backingScaleFactor ?? 1)

        // Vẽ đường phân cách cột mảnh trên dải Cả ngày để luôn định vị ngày dễ dàng.
        for offset in range {
            let container = NSView(frame: NSRect(
                x: CGFloat(offset - cardsTrackAnchorOffset) * colWidth,
                y: 0,
                width: colWidth,
                height: newHeight
            ))
            container.wantsLayer = true
            let leftLine = NSView(frame: NSRect(x: 0, y: 0, width: hairline, height: newHeight))
            leftLine.autoresizingMask = [.height]
            leftLine.wantsLayer = true
            leftLine.layer?.backgroundColor = MacTimelinePalette.gridCGColor
            container.addSubview(leftLine)
            allDayTrackView.addSubview(container)
            allDayColumnContainers[offset] = container
        }

        let visibleSpans = spans.filter { $0.lane < directlyRenderedLanes }
        for span in visibleSpans {
            let x = CGFloat(range.lowerBound + span.startOffset - cardsTrackAnchorOffset) * colWidth + 2
            let width = max(16, CGFloat(span.columnSpan) * colWidth - 4)
            let y: CGFloat = 3 + CGFloat(span.lane) * 23

            switch span.payload {
            case .calendarEvent(let calEvent):
                let pill = MacCalendarAllDaySpanPillView(
                    event: calEvent,
                    continuesBefore: span.continuesBefore,
                    continuesAfter: span.continuesAfter,
                    onSelect: { [weak self] pillView in
                        guard let self else { return }
                        let rectInScroll = self.scrollView.convert(pillView.bounds, from: pillView)
                        self.presentPopover(for: .editAllDay(calEvent), anchorRectInScrollView: rectInScroll)
                    }
                )
                let host = NSHostingView(rootView: pill)
                host.frame = NSRect(x: x, y: y, width: width, height: 20)
                allDayTrackView.addSubview(host)
                allDayHostViews.append(host)

            case .courseEvent(let item):
                let pill = MacAllDayPillView(
                    item: item,
                    language: language,
                    onSelect: { [weak self] pillView in
                        guard let self else { return }
                        let rectInScroll = self.scrollView.convert(pillView.bounds, from: pillView)
                        self.presentPopover(for: .edit(item), anchorRectInScrollView: rectInScroll)
                    },
                    contextMenuBuilder: contextMenuBuilder
                )
                let host = NSHostingView(rootView: pill)
                host.frame = NSRect(x: x, y: y, width: width, height: 20)
                allDayTrackView.addSubview(host)
                allDayHostViews.append(host)
            }
        }

        if hasOverflow {
            let overflowSpans = spans.filter { $0.lane >= directlyRenderedLanes }
            let groupedByStart = Dictionary(grouping: overflowSpans, by: \.startOffset)
            for (localStart, items) in groupedByStart {
                let x = CGFloat(range.lowerBound + localStart - cardsTrackAnchorOffset) * colWidth + 2
                let badge = MacAllDayOverflowCountView(
                    count: items.count,
                    language: language,
                    allDayEvents: items.compactMap { if case .calendarEvent(let e) = $0.payload { return e }; return nil },
                    courseEvents: items.compactMap { if case .courseEvent(let e) = $0.payload { return e }; return nil },
                    onSelectAllDay: { [weak self] ev in
                        guard let self else { return }
                        let anchor = NSRect(x: 8, y: 8, width: 120, height: 20)
                        self.presentPopover(for: .editAllDay(ev), anchorRectInScrollView: anchor)
                    },
                    onSelectCourse: { [weak self] item in
                        guard let self else { return }
                        let anchor = NSRect(x: 8, y: 8, width: 120, height: 20)
                        self.presentPopover(for: .edit(item), anchorRectInScrollView: anchor)
                    }
                )
                let host = NSHostingView(rootView: badge)
                host.frame = NSRect(x: x, y: 3 + CGFloat(maxVisibleLanes - 1) * 23, width: max(20, colWidth - 4), height: 20)
                allDayTrackView.addSubview(host)
                allDayHostViews.append(host)
            }
        }

        if allDayDraftPreview.superview === allDayTrackView {
            allDayTrackView.addSubview(allDayDraftPreview, positioned: .above, relativeTo: nil)
        }

        if heightChanged {
            layoutContainers(forceCardSync: false)
        }
    }

    @objc private func handleAllDayClick(_ recognizer: NSClickGestureRecognizer) {
        let trackPoint = allDayTrackView.convert(recognizer.location(in: allDayClipView), from: allDayClipView)
        guard !allDayHostViews.contains(where: { $0.frame.contains(trackPoint) }) else { return }
        let dayOffset = cardsTrackAnchorOffset + Int(floor(trackPoint.x / max(1, dayWidth)))
        let day = date(forDayOffset: dayOffset)
        let colX = CGFloat(dayOffset - cardsTrackAnchorOffset) * dayWidth
        let rectInScroll = scrollView.convert(NSRect(x: colX, y: 0, width: dayWidth, height: max(minAllDayHeight, currentAllDayHeight)), from: allDayTrackView)
        presentPopover(for: .createAllDay(startDate: day, endDate: day), anchorRectInScrollView: NSRect(x: rectInScroll.minX, y: 0, width: rectInScroll.width, height: 24))
    }

    @objc private func handleAllDayPan(_ recognizer: NSPanGestureRecognizer) {
        let trackPoint = allDayTrackView.convert(recognizer.location(in: allDayClipView), from: allDayClipView)
        let currentOffset = cardsTrackAnchorOffset + Int(floor(trackPoint.x / max(1, dayWidth)))
        switch recognizer.state {
        case .began:
            guard !allDayHostViews.contains(where: { $0.frame.contains(trackPoint) }) else {
                recognizer.state = .cancelled
                return
            }
            dismissActivePopover(clearDraft: true)
            allDayDragAnchorOffset = currentOffset
            allDayDragCurrentOffset = currentOffset
            updateAllDayDraftPreview()
        case .changed:
            allDayDragCurrentOffset = currentOffset
            updateAllDayDraftPreview()
        case .ended:
            if let anchor = allDayDragAnchorOffset, let end = allDayDragCurrentOffset {
                let lower = min(anchor, end)
                let upper = max(anchor, end)
                let startDay = date(forDayOffset: lower)
                let endDay = date(forDayOffset: upper)
                let x = CGFloat(lower - cardsTrackAnchorOffset) * dayWidth
                let width = CGFloat(upper - lower + 1) * dayWidth
                let rectInScroll = scrollView.convert(NSRect(x: x, y: 0, width: width, height: 24), from: allDayTrackView)
                presentPopover(for: .createAllDay(startDate: startDay, endDate: endDay), anchorRectInScrollView: NSRect(x: rectInScroll.minX, y: 0, width: rectInScroll.width, height: 24))
            }
            allDayDragAnchorOffset = nil
            allDayDragCurrentOffset = nil
            allDayDraftPreview.isHidden = true
        case .cancelled, .failed:
            allDayDragAnchorOffset = nil
            allDayDragCurrentOffset = nil
            allDayDraftPreview.isHidden = true
        default:
            break
        }
    }

    private func updateAllDayDraftPreview() {
        guard let anchor = allDayDragAnchorOffset, let end = allDayDragCurrentOffset else {
            allDayDraftPreview.isHidden = true
            return
        }
        let lower = min(anchor, end)
        let upper = max(anchor, end)
        let x = CGFloat(lower - cardsTrackAnchorOffset) * dayWidth + 2
        let width = max(16, CGFloat(upper - lower + 1) * dayWidth - 4)
        allDayDraftPreview.frame = NSRect(x: x, y: 3, width: width, height: max(20, currentAllDayHeight - 6))
        allDayDraftPreview.isHidden = false
    }

    // MARK: - Scroll-First, Load-After Hydration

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
        let visible = visibleDayRange
        let pruneRange = (visible.lowerBound - cardMountOverscan)..<(visible.upperBound + cardMountOverscan)
        mountCards(for: visible, keepingOnly: pruneRange)

        await Task.yield()
        guard !Task.isCancelled,
              generation == hydrationGeneration,
              horizontalMotionState == .idle else {
            return
        }

        let prefetchRange = (visible.lowerBound - prefetchOverscan)..<(visible.upperBound + prefetchOverscan)
        mountCards(for: prefetchRange, keepingOnly: pruneRange)
        rebuildAllDayStrip(for: allDayTargetRange(for: visible), allowHeightChange: true)
    }

    private func hydrateVisibleAndPrefetch(updateAllDay: Bool) {
        cancelHydration()
        let visible = visibleDayRange
        let pruneRange = (visible.lowerBound - cardMountOverscan)..<(visible.upperBound + cardMountOverscan)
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
                  self.horizontalMotionState == .idle else {
                return
            }
            let curVisible = self.visibleDayRange
            let curPrune = (curVisible.lowerBound - self.cardMountOverscan)..<(curVisible.upperBound + self.cardMountOverscan)
            let prefetchRange = (curVisible.lowerBound - self.prefetchOverscan)..<(curVisible.upperBound + self.prefetchOverscan)
            self.mountCards(for: prefetchRange, keepingOnly: curPrune)
        }
    }

    private func recycleCardView(_ view: MacNativeTimelineCardView) {
        view.prepareForReuse()
        view.removeFromSuperview()
        if reusableCardPool.count < maxReusableCardPool {
            reusableCardPool.append(view)
        }
    }

    private func clearMountedCards() {
        for (id, entry) in mountedCards {
            if activeCardDrag?.blockID == id { continue }
            recycleCardView(entry.view)
        }
        if let dragID = activeCardDrag?.blockID, let kept = mountedCards[dragID] {
            mountedCards = [dragID: kept]
            mountedDayOffsets = [kept.dayOffset]
        } else {
            mountedCards.removeAll(keepingCapacity: true)
            mountedDayOffsets.removeAll(keepingCapacity: true)
        }
    }

    private func dequeueCardView() -> MacNativeTimelineCardView {
        if let reused = reusableCardPool.popLast() {
            return reused
        }
        let cardView = MacNativeTimelineCardView(frame: .zero)
        let pan = MacBlockPanGestureRecognizer(target: self, action: #selector(handleCardPan(_:)))
        pan.buttonMask = 0x1
        pan.delegate = self
        cardView.addGestureRecognizer(pan)
        cardView.movePanRecognizer = pan

        let resizeHandle = MacCardResizeHandleView()
        resizeHandle.frame = NSRect(x: 4, y: 0, width: 10, height: 6)
        resizeHandle.autoresizingMask = [.width, .minYMargin]
        let resizePan = MacBlockPanGestureRecognizer(target: self, action: #selector(handleCardResizePan(_:)))
        resizePan.buttonMask = 0x1
        resizePan.delegate = self
        resizeHandle.addGestureRecognizer(resizePan)
        cardView.addSubview(resizeHandle)
        cardView.resizeHandleView = resizeHandle
        cardView.resizePanRecognizer = resizePan
        return cardView
    }

    private func mountCards(for targetRange: Range<Int>, keepingOnly keepRange: Range<Int>) {
        mountCards(forOffsets: Array(targetRange), keepingOnly: keepRange)
    }

    private func catchUpCardsDuringScroll(direction: Int) {
        let visible = visibleDayRange
        let keepRange = (visible.lowerBound - cardMountOverscan)..<(visible.upperBound + cardMountOverscan)
        var candidates: [Int] = []
        candidates.reserveCapacity(visible.count + 1)

        if direction >= 0 {
            for offset in visible where !mountedDayOffsets.contains(offset) {
                candidates.append(offset)
            }
            let lookahead = visible.upperBound
            if !mountedDayOffsets.contains(lookahead) {
                candidates.append(lookahead)
            }
        } else {
            for offset in visible.reversed() where !mountedDayOffsets.contains(offset) {
                candidates.append(offset)
            }
            let lookahead = visible.lowerBound - 1
            if !mountedDayOffsets.contains(lookahead) {
                candidates.append(lookahead)
            }
        }

        let maxPerFrame = 2
        let batch = candidates.count > maxPerFrame ? Array(candidates.prefix(maxPerFrame)) : candidates
        if !batch.isEmpty || mountedDayOffsets.contains(where: { !keepRange.contains($0) }) {
            mountCards(forOffsets: batch, keepingOnly: keepRange)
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

    private func mountCards(forOffsets targetOffsets: [Int], keepingOnly keepRange: Range<Int>) {
        let now = Date()
        var removedIDs: [ScheduleTimelineBlock.ID] = []
        for (id, entry) in mountedCards where !keepRange.contains(entry.dayOffset) && activeCardDrag?.blockID != id {
            recycleCardView(entry.view)
            removedIDs.append(id)
        }
        for id in removedIDs {
            mountedCards.removeValue(forKey: id)
        }
        mountedDayOffsets = mountedDayOffsets.filter { keepRange.contains($0) }

        for offset in targetOffsets where !mountedDayOffsets.contains(offset) {
            let column = cachedColumn(forDayOffset: offset)
            for block in column.blocks {
                let frame = frameForBlock(block, dayOffset: offset)
                let canResize = !block.isPointInTime && block.event.event.endDate != nil && segmentFlags(for: block).isEndSegment
                let isPast = block.event.event.effectiveEndDate < now && !block.event.event.needsAttention(at: now)
                if let existing = mountedCards[block.id] {
                    existing.view.frame = frame
                    configureCardView(existing.view, block: block, dayOffset: offset, blockHeight: frame.height, canResize: canResize, isPastDimmed: isPast)
                    mountedCards[block.id] = MountedCardEntry(
                        view: existing.view,
                        dayOffset: offset,
                        block: block,
                        lastBlockHeight: frame.height
                    )
                } else {
                    let cardView = dequeueCardView()
                    cardView.frame = frame
                    configureCardView(cardView, block: block, dayOffset: offset, blockHeight: frame.height, canResize: canResize, isPastDimmed: isPast)
                    cardsTrackView.addSubview(cardView)
                    mountedCards[block.id] = MountedCardEntry(
                        view: cardView,
                        dayOffset: offset,
                        block: block,
                        lastBlockHeight: frame.height
                    )
                }
            }
            mountedDayOffsets.insert(offset)
        }
        updateDraftPreviewFrame()
    }

    private func configureCardView(
        _ cardView: MacNativeTimelineCardView,
        block: ScheduleTimelineBlock,
        dayOffset: Int,
        blockHeight: CGFloat,
        canResize: Bool,
        isPastDimmed: Bool
    ) {
        (cardView.movePanRecognizer as? MacBlockPanGestureRecognizer)?.blockID = block.id
        (cardView.resizePanRecognizer as? MacBlockPanGestureRecognizer)?.blockID = block.id
        let menuProvider = nativeContextMenuProvider
        cardView.configure(
            block: block,
            blockHeight: blockHeight,
            language: language,
            calendar: calendar,
            canResize: canResize,
            isPastDimmed: isPastDimmed,
            onSelect: { [weak self] in
                guard let self, self.activeCardDrag == nil else { return }
                let rectInTrack = self.mountedCards[block.id]?.view.frame ?? self.frameForBlock(block, dayOffset: dayOffset)
                let rectInScroll = self.scrollView.convert(rectInTrack, from: self.cardsTrackView)
                self.presentPopover(for: .edit(block.event), anchorRectInScrollView: rectInScroll)
            },
            contextMenuProvider: { item in
                menuProvider(item)
            }
        )
    }

    private func segmentFlags(for block: ScheduleTimelineBlock) -> (isStartSegment: Bool, isEndSegment: Bool) {
        guard let endDate = block.event.event.endDate, endDate > block.event.event.startDate else {
            return (true, true)
        }
        let eventStartDay = calendar.startOfDay(for: block.event.event.startDate)
        let eventEndDay = calendar.startOfDay(for: endDate.addingTimeInterval(-0.001))
        let blockDay = calendar.startOfDay(for: block.day)
        return (blockDay == eventStartDay, blockDay == eventEndDay)
    }

    func gestureRecognizerShouldBegin(_ gestureRecognizer: NSGestureRecognizer) -> Bool {
        if let pan = gestureRecognizer as? MacBlockPanGestureRecognizer,
           let targetView = pan.view {
            // Tránh xung đột nếu là click thường trên dải Cả ngày hoặc khi đang trượt ngang.
            if horizontalMotionState != .idle { return false }
            let location = pan.location(in: targetView)
            if targetView === allDayClipView { return true }
            // Không bắt đầu drag move khi chuột đang ở vùng resize mép dưới.
            if let entry = mountedCards[pan.blockID ?? ScheduleTimelineBlockID(eventID: UUID(), day: Date())],
               entry.view.canResize && targetView === entry.view {
                let inBottomEdge = targetView.isFlipped ? (location.y >= targetView.bounds.height - 6) : (location.y <= 6)
                if inBottomEdge { return false }
            }
        }
        return true
    }

    private func color(for kind: AcademicEventKind) -> NSColor {
        switch kind {
        case .lecture: return .systemBlue
        case .tutorial: return .systemTeal
        case .deadline: return .systemOrange
        case .exam: return .systemRed
        }
    }

    @objc private func handleCardPan(_ recognizer: MacBlockPanGestureRecognizer) {
        guard let blockID = recognizer.blockID, let entry = mountedCards[blockID] else { return }
        let trackPoint = recognizer.location(in: cardsTrackView)

        switch recognizer.state {
        case .began:
            dismissActivePopover(clearDraft: true)
            cancelHydration()
            let duration = max(15, entry.block.endMinute - entry.block.startMinute)
            let rawPointerMin = ScheduleTimelineEngine.snappedMinute(
                yOffset: Double(trackPoint.y - gridTopInset),
                hourHeight: Double(hourHeight),
                startHour: startHour,
                endHour: endHour,
                snapMinutes: 1,
                rounding: .toNearestOrAwayFromZero
            )
            let offsetMin = rawPointerMin - entry.block.startMinute
            activeCardDrag = ActiveCardDrag(
                blockID: blockID,
                courseID: entry.block.event.courseID,
                event: entry.block.event.event,
                kind: entry.block.event.event.kind,
                mode: .move,
                originalDayOffset: entry.dayOffset,
                originalStartMinute: entry.block.startMinute,
                originalDurationMinutes: entry.block.isPointInTime ? 0 : duration,
                pointerMinuteOffset: offsetMin,
                targetDayOffset: entry.dayOffset,
                targetStartMinute: entry.block.startMinute,
                targetEndMinute: entry.block.isPointInTime ? entry.block.startMinute : entry.block.endMinute
            )
            entry.view.alphaValue = 0.35
            installCardDragEscapeMonitor()
            updateCardDragPreview(with: trackPoint)
        case .changed:
            updateCardDragPreview(with: trackPoint)
        case .ended:
            finishActiveCardDrag(commit: true)
        case .cancelled, .failed:
            cancelActiveCardDrag()
        default:
            break
        }
    }

    @objc private func handleCardResizePan(_ recognizer: MacBlockPanGestureRecognizer) {
        guard let blockID = recognizer.blockID,
              let entry = mountedCards[blockID],
              !entry.block.isPointInTime else { return }
        let trackPoint = recognizer.location(in: cardsTrackView)

        switch recognizer.state {
        case .began:
            dismissActivePopover(clearDraft: true)
            cancelHydration()
            activeCardDrag = ActiveCardDrag(
                blockID: blockID,
                courseID: entry.block.event.courseID,
                event: entry.block.event.event,
                kind: entry.block.event.event.kind,
                mode: .resizeBottom,
                originalDayOffset: entry.dayOffset,
                originalStartMinute: entry.block.startMinute,
                originalDurationMinutes: max(15, entry.block.endMinute - entry.block.startMinute),
                pointerMinuteOffset: 0,
                targetDayOffset: entry.dayOffset,
                targetStartMinute: entry.block.startMinute,
                targetEndMinute: entry.block.endMinute
            )
            entry.view.alphaValue = 0.35
            installCardDragEscapeMonitor()
            updateCardDragPreview(with: trackPoint)
        case .changed:
            updateCardDragPreview(with: trackPoint)
        case .ended:
            finishActiveCardDrag(commit: true)
        case .cancelled, .failed:
            cancelActiveCardDrag()
        default:
            break
        }
    }

    private func updateCardDragPreview(with trackPoint: NSPoint) {
        guard var drag = activeCardDrag else { return }
        let colWidth = max(1, dayWidth)

        if drag.mode == .move {
            let newDayOffset = cardsTrackAnchorOffset + Int(floor(trackPoint.x / colWidth))
            let pointerMin = ScheduleTimelineEngine.snappedMinute(
                yOffset: Double(trackPoint.y - gridTopInset),
                hourHeight: Double(hourHeight),
                startHour: startHour,
                endHour: endHour,
                snapMinutes: 1,
                rounding: .toNearestOrAwayFromZero
            )
            let desiredStart = pointerMin - drag.pointerMinuteOffset
            let snappedRaw = Int((Double(desiredStart) / 5.0).rounded()) * 5
            let maxStart = drag.event.endDate == nil ? 1435 : max(0, 1440 - max(15, drag.originalDurationMinutes))
            let clampedStart = max(0, min(maxStart, snappedRaw))
            drag.targetDayOffset = newDayOffset
            drag.targetStartMinute = clampedStart
            drag.targetEndMinute = drag.event.endDate == nil ? clampedStart : min(1440, clampedStart + max(15, drag.originalDurationMinutes))

            let clipPoint = scrollView.convert(trackPoint, from: cardsTrackView)
            let edgeZone: CGFloat = 36
            if clipPoint.x < edgeZone {
                drag.autoPanDirection = -1
            } else if clipPoint.x > scrollView.bounds.width - edgeZone {
                drag.autoPanDirection = 1
            } else {
                drag.autoPanDirection = 0
            }
        } else {
            let snappedEnd = ScheduleTimelineEngine.snappedMinute(
                yOffset: Double(trackPoint.y - gridTopInset),
                hourHeight: Double(hourHeight),
                startHour: startHour,
                endHour: endHour,
                snapMinutes: 5,
                rounding: .toNearestOrAwayFromZero
            )
            drag.targetEndMinute = max(drag.originalStartMinute + 15, min(1440, snappedEnd))
            drag.autoPanDirection = 0
        }

        activeCardDrag = drag

        let x = CGFloat(drag.targetDayOffset - cardsTrackAnchorOffset) * colWidth + 2
        let y = gridTopInset + CGFloat(drag.targetStartMinute - startHour * 60) / 60.0 * hourHeight
        let visualEnd = drag.event.endDate == nil ? min(1440, drag.targetStartMinute + 30) : max(drag.targetStartMinute + 15, drag.targetEndMinute)
        let height = max(20, CGFloat(visualEnd - drag.targetStartMinute) / 60.0 * hourHeight - 1.5)
        cardDragPreviewView.frame = NSRect(x: x, y: y, width: max(14, colWidth - 4), height: height)
        cardDragPreviewView.configure(
            startMinute: drag.targetStartMinute,
            endMinute: drag.event.endDate == nil ? nil : drag.targetEndMinute,
            tintColor: color(for: drag.kind)
        )
        cardDragPreviewView.isHidden = false
        if cardDragPreviewView.superview === cardsTrackView {
            cardsTrackView.addSubview(cardDragPreviewView, positioned: .above, relativeTo: nil)
        }

        if drag.autoPanDirection != 0 {
            ensureCardDragAutoPanLink()
        } else {
            stopCardDragAutoPanLink()
        }
    }

    private func installCardDragEscapeMonitor() {
        if let existing = cardDragEscapeMonitor {
            NSEvent.removeMonitor(existing)
        }
        cardDragEscapeMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            if event.keyCode == 53, self?.activeCardDrag != nil {
                self?.cancelActiveCardDrag()
                return nil
            }
            return event
        }
    }

    private func removeCardDragEscapeMonitor() {
        if let existing = cardDragEscapeMonitor {
            NSEvent.removeMonitor(existing)
            cardDragEscapeMonitor = nil
        }
    }

    private func ensureCardDragAutoPanLink() {
        guard cardDragAutoPanLink == nil else { return }
        lastCardDragAutoPanTime = CACurrentMediaTime()
        let proxy = CardDragAutoPanProxy(owner: self)
        cardDragAutoPanProxy = proxy
        let link = gridCanvasView.displayLink(target: proxy, selector: #selector(CardDragAutoPanProxy.tick(_:)))
        cardDragAutoPanLink = link
        link.add(to: .main, forMode: .common)
    }

    private func stopCardDragAutoPanLink() {
        cardDragAutoPanLink?.invalidate()
        cardDragAutoPanLink = nil
        cardDragAutoPanProxy = nil
    }

    fileprivate func advanceCardDragAutoPan() {
        guard let drag = activeCardDrag, drag.autoPanDirection != 0 else {
            stopCardDragAutoPanLink()
            return
        }
        let now = CACurrentMediaTime()
        let dt = min(0.05, max(0.0, now - lastCardDragAutoPanTime))
        lastCardDragAutoPanTime = now
        continuousDayOffset += Double(drag.autoPanDirection) * dt * 4.2
        rebaseOriginIfNeeded()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        syncHorizontalTrackFrames()
        updateHeaderPool(forceReconfigure: false)
        CATransaction.commit()
        if let window = self.window {
            let trackPoint = cardsTrackView.convert(window.mouseLocationOutsideOfEventStream, from: nil)
            updateCardDragPreview(with: trackPoint)
        }
    }

    private func finishActiveCardDrag(commit: Bool) {
        stopCardDragAutoPanLink()
        removeCardDragEscapeMonitor()
        cardDragPreviewView.isHidden = true
        guard let drag = activeCardDrag else { return }
        activeCardDrag = nil
        if let entry = mountedCards[drag.blockID] {
            entry.view.alphaValue = 1.0
        }

        let settled = continuousDayOffset.rounded()
        if abs(settled - continuousDayOffset) > 0.001 {
            continuousDayOffset = settled
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            syncHorizontalTrackFrames()
            updateHeaderPool(forceReconfigure: false)
            CATransaction.commit()
            reportVisibleStartDay(date(forDayOffset: Int(settled)))
        }
        scheduleHydration(immediate: true)

        if commit {
            let changedDay = drag.targetDayOffset != drag.originalDayOffset
            let changedStart = drag.targetStartMinute != drag.originalStartMinute
            let changedEnd = drag.event.endDate != nil && drag.targetEndMinute != (drag.originalStartMinute + drag.originalDurationMinutes)
            if changedDay || changedStart || changedEnd {
                if drag.mode == .move {
                    // Tính theo độ lệch từ startDate/endDate gốc để bảo toàn nguyên vẹn sự kiện qua đêm.
                    let dayDelta = drag.targetDayOffset - drag.originalDayOffset
                    let minuteDelta = drag.targetStartMinute - drag.originalStartMinute
                    let shiftDate: (Date) -> Date = { base in
                        let dayShifted = self.calendar.date(byAdding: .day, value: dayDelta, to: base)
                            ?? base.addingTimeInterval(Double(dayDelta) * 86_400)
                        return self.calendar.date(byAdding: .minute, value: minuteDelta, to: dayShifted)
                            ?? dayShifted.addingTimeInterval(Double(minuteDelta) * 60)
                    }
                    let newStart = shiftDate(drag.event.startDate)
                    let newEnd = drag.event.endDate.map(shiftDate)
                    onMoveOrResizeEvent?(drag.courseID, drag.event, newStart, newEnd)
                } else {
                    // Chỉ chỉnh mép dưới ở đoạn cuối nên giữ nguyên startDate gốc và cập nhật endDate.
                    let targetDay = date(forDayOffset: drag.originalDayOffset)
                    let candidateEnd = calendar.date(byAdding: .minute, value: drag.targetEndMinute, to: targetDay)
                        ?? targetDay.addingTimeInterval(Double(drag.targetEndMinute) * 60)
                    let minEnd = drag.event.startDate.addingTimeInterval(15 * 60)
                    onMoveOrResizeEvent?(drag.courseID, drag.event, drag.event.startDate, max(minEnd, candidateEnd))
                }
            }
        }
    }

    private func cancelActiveCardDrag() {
        finishActiveCardDrag(commit: false)
    }

    private func repositionMountedCards(forceRootViewUpdate: Bool = false) {
        for (id, entry) in mountedCards {
            let frame = frameForBlock(entry.block, dayOffset: entry.dayOffset)
            entry.view.frame = frame
            if forceRootViewUpdate {
                let canResize = !entry.block.isPointInTime && entry.block.event.event.endDate != nil && segmentFlags(for: entry.block).isEndSegment
                let now = Date()
                let isPast = entry.block.event.event.effectiveEndDate < now && !entry.block.event.event.needsAttention(at: now)
                configureCardView(entry.view, block: entry.block, dayOffset: entry.dayOffset, blockHeight: frame.height, canResize: canResize, isPastDimmed: isPast)
            } else {
                entry.view.updateMetricsIfNeeded(for: frame.height)
            }
            mountedCards[id] = MountedCardEntry(
                view: entry.view,
                dayOffset: entry.dayOffset,
                block: entry.block,
                lastBlockHeight: frame.height
            )
        }
        updateDraftPreviewFrame()
    }

    private func frameForBlock(_ block: ScheduleTimelineBlock, dayOffset: Int) -> NSRect {
        let colWidth = dayWidth
        let horizontalInset: CGFloat = 2
        let colGap: CGFloat = 2
        let colCount = CGFloat(max(1, block.columnCount))
        let usableWidth = max(12, colWidth - horizontalInset * 2)
        let totalGap = CGFloat(max(0, block.columnCount - 1)) * colGap
        let slotWidth = max(8, (usableWidth - totalGap) / colCount)
        let rawLocalX = horizontalInset + CGFloat(block.columnIndex) * (slotWidth + colGap)
        let maxLocalX = max(horizontalInset, colWidth - horizontalInset - 8)
        let clampedLocalX = min(rawLocalX, maxLocalX)
        let clampedWidth = min(slotWidth, max(8, colWidth - horizontalInset - clampedLocalX))
        let x = CGFloat(dayOffset - cardsTrackAnchorOffset) * colWidth + clampedLocalX
        let y = gridTopInset + CGFloat(block.startMinute - startHour * 60) / 60.0 * hourHeight
        let rawHeight = CGFloat(block.visualEndMinute - block.startMinute) / 60.0 * hourHeight
        let height = max(block.isPointInTime ? 32 : 20, rawHeight - 1.5)
        return NSRect(x: x, y: y, width: clampedWidth, height: height)
    }

    // MARK: - Zoom & Unbounded Horizontal Day Sliding

    @objc private func handleDoubleClickResetZoom() {
        let newHeight = defaultHourHeight
        let oldHeight = hourHeight
        guard abs(newHeight - oldHeight) > 0.1 else { return }

        let viewportMidY = scrollView.contentView.bounds.height * 0.5
        let newContentHeight = max(bodyContainer.bounds.height, gridTopInset + CGFloat(totalHours) * newHeight + gridBottomInset)
        let targetY = ScheduleTimelineEngine.anchoredZoomOffset(
            currentOffsetY: Double(scrollView.contentView.bounds.origin.y),
            anchorViewportY: Double(viewportMidY),
            gridTopInset: Double(gridTopInset),
            oldHourHeight: Double(oldHeight),
            newHourHeight: Double(newHeight),
            contentHeight: Double(newContentHeight),
            viewportHeight: Double(scrollView.contentView.bounds.height)
        )

        verticalAnimation = nil
        hourHeight = newHeight
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        documentContainer.frame.size.height = newContentHeight
        cardsLayer.frame = documentContainer.bounds
        cardsTrackView.frame.size.height = newContentHeight
        repositionMountedCards()
        applyScrollOrigin(NSPoint(x: 0, y: CGFloat(targetY)))
        syncDrawingProperties()
        CATransaction.commit()
        commitHourHeightTask?.cancel()
        commitHourHeightTask = nil
        onCommitHourHeight?(Double(newHeight))
    }

    private func scheduleCommitHourHeight(_ height: Double) {
        commitHourHeightTask?.cancel()
        commitHourHeightTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(180))
            guard let self, !Task.isCancelled else { return }
            self.commitHourHeightTask = nil
            self.onCommitHourHeight?(height)
        }
    }

    private func handleMagnify(magnification: CGFloat, locationInWindow: NSPoint) {
        let factor = max(0.75, min(1.35, 1.0 + magnification * 1.15))
        applyAnchoredZoom(factor: factor, locationInWindow: locationInWindow)
    }

    private func handleCommandScroll(deltaY: CGFloat, hasPrecise: Bool, locationInWindow: NSPoint) {
        if hasPrecise {
            let delta = max(-0.22, min(0.22, deltaY * 0.008))
            applyAnchoredZoom(factor: exp(delta), locationInWindow: locationInWindow)
        } else {
            guard deltaY != 0 else { return }
            let direction: CGFloat = deltaY >= 0 ? 1 : -1
            let base = zoomAnimation?.target ?? hourHeight
            let targetHeight = max(effectiveMinHourHeight, min(maxHourHeight, (base / 4).rounded() * 4 + direction * 4))
            zoomAnimation = (hourHeight, targetHeight, CACurrentMediaTime(), locationInWindow)
            ensureAuxiliaryDisplayLink()
        }
    }

    private func applyAnchoredZoom(factor: CGFloat, locationInWindow: NSPoint) {
        let oldHeight = hourHeight
        let newHeight = max(effectiveMinHourHeight, min(maxHourHeight, oldHeight * factor))
        guard abs(newHeight - oldHeight) >= 0.04 else { return }

        let clipView = scrollView.contentView
        let pointerInClip = clipView.convert(locationInWindow, from: nil)
        let viewportY = pointerInClip.y - clipView.bounds.origin.y
        let newContentHeight = max(bodyContainer.bounds.height, gridTopInset + CGFloat(totalHours) * newHeight + gridBottomInset)
        let targetY = ScheduleTimelineEngine.anchoredZoomOffset(
            currentOffsetY: Double(clipView.bounds.origin.y),
            anchorViewportY: Double(viewportY),
            gridTopInset: Double(gridTopInset),
            oldHourHeight: Double(oldHeight),
            newHourHeight: Double(newHeight),
            contentHeight: Double(newContentHeight),
            viewportHeight: Double(clipView.bounds.height)
        )

        verticalAnimation = nil
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        hourHeight = newHeight
        documentContainer.frame.size.height = newContentHeight
        cardsLayer.frame = documentContainer.bounds
        cardsTrackView.frame.size.height = newContentHeight
        repositionMountedCards()
        applyScrollOrigin(NSPoint(x: 0, y: CGFloat(targetY)))
        syncDrawingProperties()
        CATransaction.commit()

        scheduleCommitHourHeight(Double(newHeight))
    }

    private func handleHorizontalScroll(
        deltaX: CGFloat,
        phase: NSEvent.Phase,
        momentumPhase: NSEvent.Phase,
        hasPrecise: Bool,
        timestamp: TimeInterval
    ) {
        if phase == .began {
            dismissActivePopover(clearDraft: true)
            cancelHydration()
            horizontalSnapIsDiscrete = false
            horizontalGlideActive = false
            stopHorizontalDisplayLink()
            ignoreHorizontalMomentumUntilNextGesture = false
            horizontalMotionState = .dragging
            horizontalGestureStartDayOffset = continuousDayOffset
            horizontalVelocity = 0
            lastHorizontalSampleTime = timestamp
        }

        if !momentumPhase.isEmpty {
            if ignoreHorizontalMomentumUntilNextGesture || horizontalMotionState == .idle {
                if momentumPhase == .ended || momentumPhase == .cancelled {
                    ignoreHorizontalMomentumUntilNextGesture = false
                }
                return
            }
        }

        if !hasPrecise && phase.isEmpty && momentumPhase.isEmpty && abs(deltaX) > 0.01 {
            retargetDiscreteWheel(deltaX: deltaX)
            return
        }

        if phase == .began || (horizontalMotionState == .idle && abs(deltaX) > 0.01) {
            cancelHydration()
            horizontalGestureStartDayOffset = continuousDayOffset
            horizontalMotionState = .dragging
        }

        let colWidth = max(1, dayWidth)
        let step: CGFloat
        if abs(deltaX) <= 0.001 {
            step = 0
        } else if hasPrecise {
            step = -deltaX
        } else {
            let sign: CGFloat = deltaX >= 0 ? -1 : 1
            let magnitude = min(colWidth * 2.5, max(colWidth * 0.65, abs(deltaX) * colWidth * 0.45))
            step = sign * magnitude
        }

        let now = timestamp
        let dt = now - lastHorizontalSampleTime
        if dt > 0.04 {
            horizontalVelocity = 0
        }
        if dt >= 0.001 && abs(deltaX) > 0.001 {
            let sample = -deltaX / CGFloat(dt)
            let alpha = 1 - exp(-CGFloat(dt) / 0.032)
            horizontalVelocity = horizontalVelocity == 0 ? sample : horizontalVelocity + alpha * (sample - horizontalVelocity)
            lastHorizontalSampleTime = now
        }

        if abs(step) > 0.001 {
            continuousDayOffset += Double(step / colWidth)
            rebaseOriginIfNeeded()
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            syncHorizontalTrackFrames()
            updateHeaderPool(forceReconfigure: false)
            catchUpCardsDuringScroll(direction: step >= 0 ? 1 : -1)
            CATransaction.commit()
        }

        if phase == .cancelled || momentumPhase == .ended || momentumPhase == .cancelled {
            if phase == .cancelled { horizontalVelocity = 0 }
            ignoreHorizontalMomentumUntilNextGesture = false
            commitHorizontalSnap()
        } else if phase == .ended {
            ignoreHorizontalMomentumUntilNextGesture = true
            horizontalMotionState = .decelerating
            startHorizontalGlide()
        } else if phase.isEmpty && momentumPhase.isEmpty {
            commitHorizontalSnap()
        }
    }

    private func retargetDiscreteWheel(deltaX: CGFloat) {
        cancelHydration()
        if horizontalMotionState == .idle || !horizontalSnapIsDiscrete {
            discreteWheelTargetDayOffset = Int(continuousDayOffset.rounded())
        }
        horizontalVelocity = 0
        horizontalMotionState = .decelerating
        discreteWheelTargetDayOffset += deltaX >= 0 ? -1 : 1
        startHorizontalGlide(targetDayOffset: discreteWheelTargetDayOffset, isDiscrete: true)
    }

    private func startHorizontalGlide(targetDayOffset explicitOffset: Int? = nil, isDiscrete: Bool = false) {
        horizontalGlideActive = false
        stopHorizontalDisplayLink()
        cancelHydration()
        let initialVelocityPt = horizontalVelocity
        let startOffset = continuousDayOffset
        let colWidth = max(1, dayWidth)
        let projectedOffset = startOffset + Double(initialVelocityPt * 0.099 / colWidth)
        let targetOffset = explicitOffset ?? ScheduleTimelineEngine.projectedUnboundedDayOffset(
            startOffset: horizontalGestureStartDayOffset,
            currentOffset: startOffset,
            projectedOffset: projectedOffset,
            snapThreshold: 0.22,
            velocityHint: Double(initialVelocityPt / 1000)
        )
        let distanceDays = Double(targetOffset) - startOffset
        let velocityDays = Double(initialVelocityPt / colWidth)
        let alignedSpeed = velocityDays * distanceDays > 0 ? velocityDays : 0
        let k = abs(distanceDays) > 0.0001 ? max(10.05, abs(alignedSpeed / distanceDays)) : 10.05
        horizontalGlideStarted = CACurrentMediaTime()
        horizontalGlideStartOffset = startOffset
        horizontalGlideTargetOffset = Double(targetOffset)
        horizontalGlideSpeedDays = alignedSpeed
        horizontalGlideTau = CGFloat(k)
        horizontalGlideActive = true
        horizontalSnapDayOffset = targetOffset
        horizontalSnapIsDiscrete = isDiscrete
        ensureHorizontalDisplayLink()
    }

    private func ensureHorizontalDisplayLink() {
        guard horizontalDisplayLink == nil else { return }
        let proxy = HorizontalDisplayLinkProxy(owner: self)
        horizontalDisplayLinkProxy = proxy
        let link = gridCanvasView.displayLink(target: proxy, selector: #selector(HorizontalDisplayLinkProxy.tick(_:)))
        horizontalDisplayLink = link
        link.add(to: .main, forMode: .common)
    }

    fileprivate func advanceHorizontalGlide() {
        guard horizontalGlideActive else { return }
        let elapsed = CACurrentMediaTime() - horizontalGlideStarted
        let t = elapsed
        let d = horizontalGlideTargetOffset - horizontalGlideStartOffset
        let k = Double(horizontalGlideTau)
        let nextOffset = horizontalGlideTargetOffset - (d + (k * d - horizontalGlideSpeedDays) * t) * exp(-k * t)
        let prevOffset = continuousDayOffset
        continuousDayOffset = nextOffset
        rebaseOriginIfNeeded()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        syncHorizontalTrackFrames()
        updateHeaderPool(forceReconfigure: false)
        catchUpCardsDuringScroll(direction: nextOffset >= prevOffset ? 1 : -1)
        CATransaction.commit()

        let scale = max(1, window?.backingScaleFactor ?? 1)
        let remainingPt = abs(horizontalGlideTargetOffset - nextOffset) * Double(dayWidth)
        if elapsed >= 1.2 || remainingPt <= 0.5 / Double(scale) {
            continuousDayOffset = horizontalGlideTargetOffset
            rebaseOriginIfNeeded()
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            syncHorizontalTrackFrames()
            updateHeaderPool(forceReconfigure: false)
            CATransaction.commit()
            horizontalGlideActive = false
            stopHorizontalDisplayLink()
            horizontalMotionState = .idle
            if horizontalSnapIsDiscrete { horizontalSnapIsDiscrete = false }
            let settledDay = date(forDayOffset: Int(continuousDayOffset.rounded()))
            cornerLabel.stringValue = timeZoneLabel(for: settledDay)
            reportVisibleStartDay(settledDay)
            scheduleHydration(immediate: true)
        }
    }

    private func handleBeginVerticalGesture() {
        ignoreHorizontalMomentumUntilNextGesture = false
        if horizontalGlideActive || horizontalMotionState != .idle {
            if horizontalGlideActive {
                continuousDayOffset = horizontalGlideTargetOffset
            } else {
                continuousDayOffset = continuousDayOffset.rounded()
            }
            horizontalGlideActive = false
            stopHorizontalDisplayLink()
            horizontalMotionState = .idle
            horizontalSnapIsDiscrete = false
            horizontalVelocity = 0
            rebaseOriginIfNeeded()
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            syncHorizontalTrackFrames()
            updateHeaderPool(forceReconfigure: false)
            CATransaction.commit()
            let settledDay = date(forDayOffset: Int(continuousDayOffset.rounded()))
            cornerLabel.stringValue = timeZoneLabel(for: settledDay)
            reportVisibleStartDay(settledDay)
            scheduleHydration(immediate: true)
        }
    }

    private func stopHorizontalDisplayLink() {
        horizontalDisplayLink?.invalidate()
        horizontalDisplayLink = nil
        horizontalDisplayLinkProxy = nil
    }

    private func commitHorizontalSnap() {
        guard horizontalMotionState != .idle else { return }
        horizontalMotionState = .idle

        let targetOffset = ScheduleTimelineEngine.projectedUnboundedDayOffset(
            startOffset: horizontalGestureStartDayOffset,
            currentOffset: continuousDayOffset,
            projectedOffset: continuousDayOffset,
            snapThreshold: 0.22
        )

        if abs(Double(targetOffset) - continuousDayOffset) * Double(dayWidth) > 1.0 {
            horizontalMotionState = .decelerating
            startHorizontalGlide(targetDayOffset: targetOffset)
        } else {
            continuousDayOffset = Double(targetOffset)
            syncHorizontalTrackFrames()
            updateHeaderPool(forceReconfigure: false)
            let settledDay = date(forDayOffset: targetOffset)
            cornerLabel.stringValue = timeZoneLabel(for: settledDay)
            reportVisibleStartDay(settledDay)
            scheduleHydration(immediate: true)
        }
    }

    // MARK: - Create / Edit Popover & Draft Interactions

    private var dragSession: (dayOffset: Int, anchorMinute: Int)?

    private func handleEmptySlotDoubleClick(at point: NSPoint) {
        guard canAddEvent else { return }
        let trackPoint = cardsTrackView.convert(point, from: cardsLayer)
        let dayOffset = cardsTrackAnchorOffset + Int(floor(trackPoint.x / max(1, dayWidth)))

        let maxEndMin = min(1440, endHour * 60)
        let rawStart = ScheduleTimelineEngine.snappedMinute(
            yOffset: Double(trackPoint.y - gridTopInset),
            hourHeight: Double(hourHeight),
            startHour: startHour,
            endHour: endHour,
            snapMinutes: 15,
            rounding: .down
        )
        let startMin = min(rawStart, maxEndMin - 15)
        let endMin = min(maxEndMin, startMin + 60)
        presentDraftAndCreatePopover(dayOffset: dayOffset, startMinute: startMin, endMinute: endMin)
    }

    private func handleEmptySlotDragBegan(at point: NSPoint) -> Bool {
        dismissActivePopover(clearDraft: true)
        guard canAddEvent else {
            dragSession = nil
            return false
        }
        let trackPoint = cardsTrackView.convert(point, from: cardsLayer)
        let dayOffset = cardsTrackAnchorOffset + Int(floor(trackPoint.x / max(1, dayWidth)))
        let anchorMin = ScheduleTimelineEngine.snappedMinute(
            yOffset: Double(trackPoint.y - gridTopInset),
            hourHeight: Double(hourHeight),
            startHour: startHour,
            endHour: endHour,
            snapMinutes: 15,
            rounding: .down
        )
        dragSession = (dayOffset, anchorMin)
        return true
    }

    private func handleEmptySlotDragChanged(startPoint: NSPoint, currentPoint: NSPoint) {
        guard let drag = dragSession else { return }
        if activeDraftSlot == nil && abs(currentPoint.y - startPoint.y) < 5 {
            return
        }
        let currentMin = ScheduleTimelineEngine.snappedMinute(
            yOffset: Double(currentPoint.y - gridTopInset),
            hourHeight: Double(hourHeight),
            startHour: startHour,
            endHour: endHour,
            snapMinutes: 15,
            rounding: .toNearestOrAwayFromZero
        )
        let range = ScheduleTimelineEngine.dragRangeMinutes(
            anchorMinute: drag.anchorMinute,
            currentMinute: currentMin,
            minDurationMinutes: 15,
            startHour: startHour,
            endHour: endHour
        )
        activeDraftSlot = DraftTimeSlot(dayOffset: drag.dayOffset, startMinute: range.start, endMinute: range.end)
        updateDraftPreviewFrame()
    }

    private func handleEmptySlotDragEnded() {
        let finalSlot = activeDraftSlot
        dragSession = nil
        if let finalSlot {
            presentDraftAndCreatePopover(
                dayOffset: finalSlot.dayOffset,
                startMinute: finalSlot.startMinute,
                endMinute: finalSlot.endMinute
            )
        } else {
            clearDraftPreview()
        }
    }

    private func presentDraftAndCreatePopover(dayOffset: Int, startMinute: Int, endMinute: Int) {
        activeDraftSlot = DraftTimeSlot(dayOffset: dayOffset, startMinute: startMinute, endMinute: endMinute)
        updateDraftPreviewFrame()

        let dayStart = date(forDayOffset: dayOffset)
        let startDate = calendar.date(byAdding: .minute, value: startMinute, to: dayStart)
            ?? dayStart.addingTimeInterval(Double(startMinute) * 60)
        let endDate = calendar.date(byAdding: .minute, value: endMinute, to: dayStart)
            ?? dayStart.addingTimeInterval(Double(endMinute) * 60)
        let anchorInScroll = scrollView.convert(draftPreviewView.frame, from: cardsTrackView)
        presentPopover(for: .create(startDate: startDate, endDate: endDate), anchorRectInScrollView: anchorInScroll)
    }

    private func updateDraftPreviewFrame() {
        guard let slot = activeDraftSlot else {
            draftPreviewView.isHidden = true
            return
        }
        let colWidth = dayWidth
        let x = CGFloat(slot.dayOffset - cardsTrackAnchorOffset) * colWidth + 2
        let y = gridTopInset + CGFloat(slot.startMinute - startHour * 60) / 60.0 * hourHeight
        let rawH = CGFloat(slot.endMinute - slot.startMinute) / 60.0 * hourHeight
        let height = max(18, rawH - 1.5)
        draftPreviewView.frame = NSRect(x: x, y: y, width: max(12, colWidth - 4), height: height)
        draftPreviewView.configure(
            startMinute: slot.startMinute,
            endMinute: slot.endMinute
        )
        draftPreviewView.isHidden = false
        if draftPreviewView.superview === cardsTrackView {
            cardsTrackView.addSubview(draftPreviewView, positioned: .above, relativeTo: nil)
        }
    }

    private func clearDraftPreview() {
        activeDraftSlot = nil
        draftPreviewView.isHidden = true
    }

    private func presentPopover(for request: MacTimelinePopoverRequest, anchorRectInScrollView rect: NSRect) {
        guard window != nil else { return }
        if let existing = activePopover {
            activePopover = nil
            existing.delegate = nil
            existing.close()
        }
        if case .edit = request {
            clearDraftPreview()
        }

        let visibleBounds = scrollView.bounds.insetBy(dx: 0, dy: 8)
        let clampedY = max(visibleBounds.minY, min(visibleBounds.maxY - 24, rect.minY))
        let clampedMaxY = max(clampedY + 24, min(visibleBounds.maxY, rect.maxY))
        let anchorRect = NSRect(
            x: rect.minX,
            y: clampedY,
            width: max(12, rect.width),
            height: max(24, clampedMaxY - clampedY)
        )
        let preferredEdge: NSRectEdge = anchorRect.midX > scrollView.bounds.width * 0.5 ? .minX : .maxX

        let popover = NSPopover()
        popover.behavior = .semitransient
        popover.animates = true
        popover.delegate = self

        let contentView = popoverContentBuilder(request) { [weak self] in
            self?.dismissActivePopover(clearDraft: true)
        }
        let host = NSHostingController(rootView: contentView)
        host.sizingOptions = .preferredContentSize
        popover.contentViewController = host

        activePopover = popover
        popover.show(relativeTo: anchorRect, of: scrollView, preferredEdge: preferredEdge)
    }

    private func dismissActivePopover(clearDraft: Bool) {
        if let popover = activePopover {
            activePopover = nil
            popover.delegate = nil
            popover.close()
        }
        if clearDraft {
            clearDraftPreview()
        }
    }

    func popoverDidClose(_ notification: Notification) {
        if let closed = notification.object as? NSPopover, closed === activePopover {
            activePopover = nil
        }
        clearDraftPreview()
    }
}

@MainActor
private final class MacBlockPanGestureRecognizer: NSPanGestureRecognizer {
    var blockID: ScheduleTimelineBlock.ID?
}

@MainActor
private final class MacCardResizeHandleView: NSView {
    private let indicator = NSView()
    private var trackingAreaRef: NSTrackingArea?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        indicator.wantsLayer = true
        indicator.layer?.backgroundColor = NSColor.labelColor.withAlphaComponent(0.35).cgColor
        indicator.layer?.cornerRadius = 1.5
        indicator.isHidden = true
        addSubview(indicator)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layout() {
        super.layout()
        let barW = min(28, max(12, bounds.width * 0.35))
        indicator.frame = NSRect(x: (bounds.width - barW) * 0.5, y: 1.5, width: barW, height: 2.5)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let existing = trackingAreaRef {
            removeTrackingArea(existing)
        }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .cursorUpdate, .activeInKeyWindow],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingAreaRef = area
    }

    override func cursorUpdate(with event: NSEvent) {
        NSCursor.resizeUpDown.set()
    }

    override func mouseEntered(with event: NSEvent) {
        indicator.isHidden = false
        NSCursor.resizeUpDown.set()
    }

    override func mouseExited(with event: NSEvent) {
        indicator.isHidden = true
        NSCursor.arrow.set()
    }
}

@MainActor
private final class CardDragAutoPanProxy: NSObject {
    weak var owner: MacTimelineRootView?
    init(owner: MacTimelineRootView) { self.owner = owner }
    @objc func tick(_ displayLink: CADisplayLink) { owner?.advanceCardDragAutoPan() }
}

@MainActor
private final class MacTimelineDraftPreviewView: NSView {
    private let stripe = NSView()
    private let timeLabel = NSTextField(labelWithString: "")
    private var tintColor: NSColor = .systemGreen

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setup()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var isFlipped: Bool { true }

    private func setup() {
        wantsLayer = true
        layer?.cornerRadius = 6
        layer?.borderWidth = 1

        stripe.wantsLayer = true
        addSubview(stripe)

        timeLabel.font = .monospacedDigitSystemFont(ofSize: 11, weight: .semibold)
        timeLabel.lineBreakMode = .byTruncatingTail
        addSubview(timeLabel)
        applyColors()
    }

    private func applyColors() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.backgroundColor = tintColor.withAlphaComponent(0.18).cgColor
            layer?.borderColor = tintColor.withAlphaComponent(0.65).cgColor
            stripe.layer?.backgroundColor = tintColor.cgColor
        }
        timeLabel.textColor = .labelColor
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        applyColors()
    }

    override func layout() {
        super.layout()
        stripe.frame = NSRect(x: 0, y: 0, width: 3, height: bounds.height)
        let labelHeight = timeLabel.intrinsicContentSize.height
        timeLabel.frame = NSRect(
            x: 8,
            y: min(6, max(2, (bounds.height - labelHeight) * 0.5)),
            width: max(10, bounds.width - 12),
            height: labelHeight
        )
    }

    func configure(startMinute: Int, endMinute: Int?, tintColor: NSColor = .systemGreen) {
        self.tintColor = tintColor
        applyColors()
        let sh = startMinute / 60
        let sm = startMinute % 60
        if let endMinute {
            let eh = (endMinute / 60) % 24
            let em = endMinute % 60
            let endLabel = endMinute >= 1440 ? "24:00" : String(format: "%02d:%02d", eh, em)
            timeLabel.stringValue = String(format: "%02d:%02d – %@", sh, sm, endLabel)
        } else {
            timeLabel.stringValue = String(format: "%02d:%02d", sh, sm)
        }
        needsLayout = true
    }
}

@MainActor
enum MacTimelinePalette {
    static let background = NSColor.windowBackgroundColor
    static var gridCGColor: CGColor { NSColor.labelColor.withAlphaComponent(0.07).cgColor }
}

@MainActor
private final class HorizontalDisplayLinkProxy: NSObject {
    weak var owner: MacTimelineRootView?

    init(owner: MacTimelineRootView) {
        self.owner = owner
    }

    @objc func tick(_ displayLink: CADisplayLink) {
        owner?.advanceHorizontalGlide()
    }
}

@MainActor
private final class AuxiliaryDisplayLinkProxy: NSObject {
    weak var owner: MacTimelineRootView?
    init(owner: MacTimelineRootView) { self.owner = owner }
    @objc func tick(_ displayLink: CADisplayLink) { owner?.advanceAuxiliaryAnimations() }
}

@MainActor
private final class MacTimelineCardsLayerView: NSView {
    var canInteractAtPoint: ((NSPoint) -> Bool)?
    var onSingleClickEmpty: (() -> Void)?
    var onDoubleClickEmpty: ((NSPoint) -> Void)?
    var onDragBegan: ((NSPoint) -> Bool)?
    var onDragChanged: ((NSPoint, NSPoint) -> Void)?
    var onDragEnded: (() -> Void)?
    var onDragCancelled: (() -> Void)?

    private var mouseDownPoint: NSPoint?
    private var didDrag = false
    private var dragAccepted = false

    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        guard canInteractAtPoint?(point) ?? true else {
            mouseDownPoint = nil
            didDrag = false
            dragAccepted = false
            super.mouseDown(with: event)
            return
        }

        if event.clickCount >= 2 {
            mouseDownPoint = nil
            didDrag = false
            dragAccepted = false
            onDoubleClickEmpty?(point)
            return
        }

        mouseDownPoint = point
        didDrag = false
        dragAccepted = onDragBegan?(point) ?? false
    }

    override func mouseDragged(with event: NSEvent) {
        guard let start = mouseDownPoint, dragAccepted else {
            super.mouseDragged(with: event)
            return
        }
        let current = convert(event.locationInWindow, from: nil)
        if !didDrag && abs(current.y - start.y) >= 5 {
            didDrag = true
        }
        onDragChanged?(start, current)
    }

    override func mouseUp(with event: NSEvent) {
        guard mouseDownPoint != nil else {
            super.mouseUp(with: event)
            return
        }
        defer {
            mouseDownPoint = nil
            didDrag = false
            dragAccepted = false
        }
        if didDrag {
            onDragEnded?()
        } else {
            onDragCancelled?()
            onSingleClickEmpty?()
        }
    }
}

@MainActor
private final class MacTimelinePassthroughView: NSView {
    override var isFlipped: Bool { true }

    override func hitTest(_ point: NSPoint) -> NSView? {
        let localPoint = superview?.convert(point, to: self) ?? point
        for subview in subviews.reversed() where !subview.isHidden {
            if let hit = subview.hitTest(localPoint) {
                return hit
            }
        }
        return nil
    }
}

@MainActor
private final class MacFlippedContainerView: NSView {
    override var isFlipped: Bool { true }
}

@MainActor
private final class MacFlippedClipView: NSClipView {
    override var isFlipped: Bool { true }
}

@MainActor
private final class MacTimelineScrollView: NSScrollView {
    private enum ScrollAxis { case horizontal, vertical }
    private var lockedAxis: ScrollAxis?
    private var lastUnphasedScrollTime: TimeInterval = 0
    var onMagnify: ((_ magnification: CGFloat, _ locationInWindow: NSPoint) -> Void)?
    var onCommandScroll: ((_ deltaY: CGFloat, _ hasPrecise: Bool, _ locationInWindow: NSPoint) -> Void)?
    var onBeginVerticalGesture: (() -> Void)?
    var onHorizontalPan: ((_ deltaX: CGFloat, _ phase: NSEvent.Phase, _ momentumPhase: NSEvent.Phase, _ hasPrecise: Bool, _ timestamp: TimeInterval) -> Void)?

    override func magnify(with event: NSEvent) {
        onMagnify?(event.magnification, event.locationInWindow)
    }

    override func scrollWheel(with event: NSEvent) {
        if event.modifierFlags.contains(.command) {
            onCommandScroll?(event.scrollingDeltaY, event.hasPreciseScrollingDeltas, event.locationInWindow)
            return
        }

        if event.phase == .began {
            lockedAxis = nil
        }
        if event.phase.isEmpty && event.momentumPhase.isEmpty {
            if event.timestamp - lastUnphasedScrollTime > 0.18 {
                lockedAxis = nil
            }
            lastUnphasedScrollTime = event.timestamp
        }
        let previousAxis = lockedAxis
        if lockedAxis == nil {
            if event.modifierFlags.contains(.shift) {
                lockedAxis = .horizontal
            } else if max(abs(event.scrollingDeltaX), abs(event.scrollingDeltaY)) > 0.25 {
                lockedAxis = abs(event.scrollingDeltaX) >= abs(event.scrollingDeltaY) ? .horizontal : .vertical
                if lockedAxis == .vertical { onBeginVerticalGesture?() }
            }
        }

        if lockedAxis == .horizontal {
            let delta = event.modifierFlags.contains(.shift) && abs(event.scrollingDeltaY) > abs(event.scrollingDeltaX)
                ? event.scrollingDeltaY : event.scrollingDeltaX
            let phase: NSEvent.Phase = previousAxis == nil && event.phase == .changed ? .began : event.phase
            onHorizontalPan?(delta, phase, event.momentumPhase, event.hasPreciseScrollingDeltas, event.timestamp)
        } else if lockedAxis == .vertical {
            let x = contentView.bounds.origin.x
            super.scrollWheel(with: event)
            if contentView.bounds.origin.x != x {
                contentView.setBoundsOrigin(NSPoint(x: x, y: contentView.bounds.origin.y))
                reflectScrolledClipView(contentView)
            }
        }
        if event.phase == .cancelled || event.momentumPhase == .ended || event.momentumPhase == .cancelled {
            lockedAxis = nil
        }
    }
}

private struct MacCalendarAllDaySpanPillView: View {
    let event: CalendarAllDayEvent
    let continuesBefore: Bool
    let continuesAfter: Bool
    let onSelect: (NSView) -> Void
    @Environment(\.colorScheme) private var colorScheme
    @State private var isHovered = false
    @State private var hostView: NSView?

    var body: some View {
        let tint = Color(hex: event.colorHex)
        let leadingRadius: CGFloat = continuesBefore ? 2 : 6
        let trailingRadius: CGFloat = continuesAfter ? 2 : 6
        let shape = UnevenRoundedRectangle(
            topLeadingRadius: leadingRadius,
            bottomLeadingRadius: leadingRadius,
            bottomTrailingRadius: trailingRadius,
            topTrailingRadius: trailingRadius,
            style: .continuous
        )
        Button {
            if let hostView {
                onSelect(hostView)
            }
        } label: {
            HStack(spacing: 4) {
                if !continuesBefore {
                    Rectangle()
                        .fill(tint)
                        .frame(width: 3)
                }
                if event.isHoliday {
                    Image(systemName: "calendar.badge.clock")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(tint)
                }
                Text(event.title)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.leading, continuesBefore ? 6 : 0)
            .padding(.trailing, 4)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background {
                ZStack {
                    Color(nsColor: MacTimelinePalette.background)
                    tint.opacity(isHovered ? (colorScheme == .dark ? 0.34 : 0.24) : (colorScheme == .dark ? 0.24 : 0.14))
                }
            }
            .clipShape(shape)
        }
        .background(MacViewAnchorReader { hostView = $0 })
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .help(event.isHoliday ? "\(event.title)\n(Ngày nghỉ lễ / Tết)" : event.title)
    }
}

private struct MacAllDayOverflowCountView: View {
    let count: Int
    let language: AppLanguage
    let allDayEvents: [CalendarAllDayEvent]
    let courseEvents: [AcademicEventWithCourse]
    let onSelectAllDay: (CalendarAllDayEvent) -> Void
    let onSelectCourse: (AcademicEventWithCourse) -> Void

    var body: some View {
        Menu {
            ForEach(allDayEvents) { ev in
                Button(ev.title) { onSelectAllDay(ev) }
            }
            ForEach(courseEvents) { item in
                Button(item.event.title) { onSelectCourse(item) }
            }
        } label: {
            Text(language.pick("+\(count) thêm", "+\(count) more"))
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .padding(.horizontal, 6)
                .background(Color.primary.opacity(0.06), in: .rect(cornerRadius: 4))
        }
        .menuStyle(.borderlessButton)
    }
}

private struct MacAllDayOverflowMenuView: View {
    let items: [AcademicEventWithCourse]
    let language: AppLanguage
    let onSelect: (AcademicEventWithCourse) -> Void

    var body: some View {
        Menu {
            ForEach(items) { item in
                Button(item.event.title) {
                    onSelect(item)
                }
            }
        } label: {
            Text(language.pick("+\(items.count) thêm", "+\(items.count) more"))
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .padding(.horizontal, 6)
                .background(Color.primary.opacity(0.06), in: .rect(cornerRadius: 4))
        }
        .menuStyle(.borderlessButton)
        .accessibilityLabel(language.pick("Còn \(items.count) sự kiện cả ngày", "\(items.count) more all-day events"))
    }
}

private struct MacAllDayPillView: View {
    let item: AcademicEventWithCourse
    let language: AppLanguage
    let onSelect: (NSView) -> Void
    let contextMenuBuilder: (AcademicEventWithCourse) -> AnyView
    @Environment(\.colorScheme) private var colorScheme
    @State private var isHovered = false
    @State private var hostView: NSView?

    var body: some View {
        let tint = DashboardUI.color(for: item.event.kind)
        let isPastDimmed = item.event.effectiveEndDate < Date() && !item.event.needsAttention()
        Button {
            if let hostView {
                onSelect(hostView)
            }
        } label: {
            HStack(spacing: 4) {
                Rectangle()
                    .fill(tint)
                    .frame(width: 3)
                    .opacity(isPastDimmed && !isHovered ? 0.68 : 1)
                Text(item.event.title)
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(.primary)
                    .opacity(isPastDimmed && !isHovered ? 0.76 : 1)
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background {
                ZStack {
                    Color(nsColor: MacTimelinePalette.background)
                    tint.opacity(isHovered ? (colorScheme == .dark ? 0.30 : 0.20) : (isPastDimmed ? (colorScheme == .dark ? 0.16 : 0.09) : (colorScheme == .dark ? 0.24 : 0.14)))
                }
            }
            .clipShape(.rect(cornerRadius: 6))
        }
        .background(MacViewAnchorReader { hostView = $0 })
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .contextMenu {
            contextMenuBuilder(item)
        }
    }
}

private struct MacViewAnchorReader: NSViewRepresentable {
    let onResolve: (NSView) -> Void
    func makeNSView(context: Context) -> NSView { NSView() }
    func updateNSView(_ nsView: NSView, context: Context) {
        DispatchQueue.main.async { onResolve(nsView) }
    }
}

@MainActor
private final class MacTimelineHeaderColumnView: NSView {
    private var weekdayText = ""
    private var dayNumberText = ""
    private var isTodayColumn = false
    private var isWeekendColumn = false

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setAccessibilityElement(true)
        setAccessibilityRole(.staticText)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var isFlipped: Bool { false }

    func configure(weekdayText: String, dayNumberText: String, isToday: Bool, isWeekend: Bool) {
        self.weekdayText = weekdayText
        self.dayNumberText = dayNumberText
        self.isTodayColumn = isToday
        self.isWeekendColumn = isWeekend
        setAccessibilityLabel("\(weekdayText) \(dayNumberText)")
        needsDisplay = true
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext, bounds.width > 0, bounds.height > 0 else { return }

        let weekdayFont = NSFont.systemFont(ofSize: 12, weight: isTodayColumn ? .semibold : .medium)
        let dayFont = NSFont.systemFont(ofSize: 12, weight: .bold)

        let weekdayColor: NSColor = isTodayColumn ? .systemRed : (isWeekendColumn ? .secondaryLabelColor : .labelColor)
        let dayColor: NSColor = isTodayColumn ? .white : (isWeekendColumn ? .secondaryLabelColor : .labelColor)

        let weekdayAttr = NSAttributedString(
            string: weekdayText,
            attributes: [.font: weekdayFont, .foregroundColor: weekdayColor]
        )
        let dayAttr = NSAttributedString(
            string: dayNumberText,
            attributes: [.font: dayFont, .foregroundColor: dayColor]
        )

        let weekdayLine = CTLineCreateWithAttributedString(weekdayAttr)
        let dayLine = CTLineCreateWithAttributedString(dayAttr)

        let wInk = CTLineGetImageBounds(weekdayLine, ctx)
        let dInk = CTLineGetImageBounds(dayLine, ctx)

        let badgeSize: CGFloat = 22
        let spacing: CGFloat = 5
        let baselineY = bounds.midY - dayFont.capHeight * 0.5

        ctx.saveGState()
        ctx.textMatrix = .identity

        let weekdayDrawX: CGFloat
        let dayDrawX: CGFloat

        if isTodayColumn {
            let totalWidth = wInk.width + spacing + badgeSize
            let startX = (bounds.width - totalWidth) * 0.5
            weekdayDrawX = startX - wInk.minX

            let badgeRect = CGRect(
                x: startX + wInk.width + spacing,
                y: bounds.midY - badgeSize * 0.5,
                width: badgeSize,
                height: badgeSize
            )
            ctx.setFillColor(NSColor.systemRed.cgColor)
            ctx.fillEllipse(in: badgeRect)

            dayDrawX = badgeRect.midX - dInk.midX
        } else {
            let totalWidth = wInk.width + spacing + dInk.width
            let startX = (bounds.width - totalWidth) * 0.5
            weekdayDrawX = startX - wInk.minX
            dayDrawX = startX + wInk.width + spacing - dInk.minX
        }

        ctx.textPosition = CGPoint(x: weekdayDrawX, y: baselineY)
        CTLineDraw(weekdayLine, ctx)

        ctx.textPosition = CGPoint(x: dayDrawX, y: baselineY)
        CTLineDraw(dayLine, ctx)

        ctx.restoreGState()
    }
}

@MainActor
private final class MacTimeAxisDrawingView: NSView {
    var startHour: Int = 0
    var endHour: Int = 24
    var hourHeight: CGFloat = 58
    var gridTopInset: CGFloat = 12
    var verticalOffset: CGFloat = 0
    var showCurrentTimeBadge: Bool = false
    var calendar: Calendar = StudentDashboardEngine.hanuCalendar

    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        MacTimelinePalette.background.setFill()
        bounds.fill()
        let now = Date()
        let currentMinutes = showCurrentTimeBadge
            ? ScheduleTimelineEngine.currentTimeMinutes(now: now, startHour: startHour, endHour: endHour, calendar: calendar)
            : nil

        let labelFont = NSFont.monospacedDigitSystemFont(ofSize: 10.5, weight: .regular)
        let labelAttrs: [NSAttributedString.Key: Any] = [
            .font: labelFont,
            .foregroundColor: NSColor.secondaryLabelColor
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
            guard y >= -12 && y <= bounds.height + 12 else { continue }

            let text = String(format: "%02d:00", hour) as NSString
            let size = text.size(withAttributes: labelAttrs)
            text.draw(
                at: NSPoint(x: max(2, bounds.width - trailingPad - size.width), y: y - size.height * 0.5),
                withAttributes: labelAttrs
            )
        }

        if let currentMinutes {
            let y = gridTopInset + CGFloat(currentMinutes - Double(startHour * 60)) / 60.0 * hourHeight - verticalOffset
            if y >= -10 && y <= bounds.height + 10 {
                let text = ScheduleTimelineEngine.formattedClockTime(now, calendar: calendar) as NSString
                let badgeFont = NSFont.monospacedDigitSystemFont(ofSize: 10.5, weight: .bold)
                let badgeAttrs: [NSAttributedString.Key: Any] = [
                    .font: badgeFont,
                    .foregroundColor: NSColor.white
                ]
                let textSize = text.size(withAttributes: badgeAttrs)
                let pillW = textSize.width + 8
                let pillH = textSize.height + 3
                let pillRect = NSRect(
                    x: max(2, bounds.width - trailingPad + 2 - pillW),
                    y: y - pillH * 0.5,
                    width: pillW,
                    height: pillH
                )
                NSColor.systemRed.setFill()
                NSBezierPath(roundedRect: pillRect, xRadius: 4, yRadius: 4).fill()
                text.draw(
                    at: NSPoint(x: pillRect.minX + 4, y: pillRect.minY + 1.5),
                    withAttributes: badgeAttrs
                )
            }
        }
    }
}

@MainActor
private final class MacTimelineGridCanvasView: NSView {
    var startHour: Int = 0
    var endHour: Int = 24
    var hourHeight: CGFloat = 58
    var gridTopInset: CGFloat = 12
    var dayWidth: CGFloat = 100
    var horizontalDayOffset: Double = 0
    var visibleColumnCount: CGFloat = 7
    var verticalOffset: CGFloat = 0
    var todayDayOffset: Int?
    var calendar: Calendar = StudentDashboardEngine.hanuCalendar

    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        MacTimelinePalette.background.setFill()
        bounds.fill()

        let scale = max(1, window?.backingScaleFactor ?? 2)
        let hairline = 1.0 / scale

        let gridColor = MacTimelinePalette.gridCGColor

        let gridBottomY = gridTopInset + CGFloat(max(1, endHour - startHour)) * hourHeight - verticalOffset

        // Vertical column separators (unbounded visible slice)
        ctx.setLineWidth(hairline)
        ctx.setStrokeColor(gridColor)
        let firstCol = Int(floor(horizontalDayOffset)) - 1
        let lastCol = Int(ceil(horizontalDayOffset + Double(visibleColumnCount))) + 1
        if firstCol <= lastCol {
            for col in firstCol...lastCol {
                let rawX = (CGFloat(col) - CGFloat(horizontalDayOffset)) * dayWidth
                guard rawX >= -2 && rawX <= bounds.width + 2 else { continue }
                let alignedX = floor(rawX * scale) / scale + hairline * 0.5
                ctx.move(to: CGPoint(x: alignedX, y: 0))
                ctx.addLine(to: CGPoint(x: alignedX, y: bounds.height))
            }
        }
        ctx.strokePath()

        // Horizontal hour lines (visible viewport slice only)
        ctx.setStrokeColor(gridColor)
        for hour in startHour...endHour {
            let rawY = gridTopInset + CGFloat(hour - startHour) * hourHeight - verticalOffset
            guard rawY >= -2 && rawY <= bounds.height + 2 else { continue }
            let alignedY = floor(rawY * scale) / scale + hairline * 0.5
            ctx.move(to: CGPoint(x: 0, y: alignedY))
            ctx.addLine(to: CGPoint(x: bounds.width, y: alignedY))
        }
        ctx.strokePath()

        // Current time indicator
        if let todayOffset = todayDayOffset,
           let currentMinutes = ScheduleTimelineEngine.currentTimeMinutes(
                now: Date(),
                startHour: startHour,
                endHour: endHour,
                calendar: calendar
           ) {
            let startX = (CGFloat(todayOffset) - CGFloat(horizontalDayOffset)) * dayWidth
            let endX = startX + dayWidth
            guard endX >= -6 && startX <= bounds.width + 6 else { return }

            let y = min(gridBottomY, gridTopInset + CGFloat(currentMinutes - Double(startHour * 60)) / 60.0 * hourHeight - verticalOffset)
            guard y >= -6 && y <= bounds.height + 6 else { return }

            ctx.setLineWidth(1.0)
            ctx.setStrokeColor(NSColor.systemRed.withAlphaComponent(0.24).cgColor)
            ctx.move(to: CGPoint(x: 0, y: y))
            ctx.addLine(to: CGPoint(x: bounds.width, y: y))
            ctx.strokePath()

            ctx.setLineWidth(1.75)
            ctx.setStrokeColor(NSColor.systemRed.cgColor)
            ctx.move(to: CGPoint(x: startX + 3, y: y))
            ctx.addLine(to: CGPoint(x: endX, y: y))
            ctx.strokePath()

            ctx.setFillColor(NSColor.systemRed.cgColor)
            ctx.fillEllipse(in: CGRect(x: startX, y: y - 3, width: 6, height: 6))
        }
    }
}
