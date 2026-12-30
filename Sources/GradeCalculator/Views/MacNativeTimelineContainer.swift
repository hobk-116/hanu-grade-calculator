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
    private let allDayVerticalInset: CGFloat = 6
    private let allDayPillHeight: CGFloat = 20
    private let allDayLaneGap: CGFloat = 4
    private let minAllDayHeight: CGFloat = 32
    private let gridTopInset: CGFloat = 12
    private let gridBottomInset: CGFloat = 24
    private let fallbackMinHourHeight: CGFloat = 32
    private let floorHourHeight: CGFloat = 16
    private let maxHourHeight: CGFloat = 130
    private let defaultHourHeight: CGFloat = 58
    private let minGridViewportWidth: CGFloat = 620
    private let cardMountOverscan = 5
    private let headerOverscan = 3
    private let prefetchOverscan = 3
    private let allDayOverscan = 7
    private let maxCachedDays = 90
    private let maxDateOffsetCache = 256
    private let maxPendingEchoes = 16
    private let rebaseThresholdDays: Double = 10_000
    private let activeScrollHydrationBudgetSeconds: CFTimeInterval = 0.0020
    private let activeScrollMaxCardsPerFrame = 16
    private let activeScrollMaxUncachedRendersPerFrame = 2
    private let idleHydrationBudgetSeconds: CFTimeInterval = 0.004
    private let idleHydrationMaxCardsPerFrame = 16
    private let prewarmTargetPoolSize = 48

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
    private var allDayIndex: ScheduleTimelineAllDayIndex = .empty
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
    private var isDarkAppearance: Bool = false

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
    private let headerClipView = MacTimelineHeaderClipView()
    private let headerTrackLayer = CALayer()
    private let headerSeparator = NSView()

    private let allDayContainer = MacFlippedContainerView()
    private let allDayTitleLabel = NSTextField(labelWithString: "")
    private let allDayClipView = MacTimelineInteractiveClipView()
    private let allDaySeparatorTrackLayer = CALayer()
    private let allDayTrackLayer = CALayer()
    private let allDaySeparator = MacTimelinePassthroughLineView()

    private let bodyContainer = NSView()
    private let timeAxisView = MacTimeAxisDrawingView()
    private let scrollView = MacTimelineScrollView()
    private let documentContainer = MacFlippedContainerView()
    private let gridCanvasView = MacTimelineGridCanvasView()
    private let cardsLayer = MacTimelineCardsLayerView()
    private let cardsTrackLayer = CALayer()
    private let resizeIndicatorLayer = CALayer()
    private let draftPreviewView = MacTimelineDraftPreviewView()

    private struct MountedHeaderEntry {
        let layer: CALayer
        var frame: CGRect
        let weekdayText: String
        let dayNumberText: String
        let isToday: Bool
        let isWeekend: Bool
    }

    private struct MountedAllDayPillEntry {
        let layer: MacTimelineAllDayPillLayer
        var frame: CGRect
        let span: TimelineAllDaySpanItem
        let absoluteDayStartOffset: Int
        let isPastDimmed: Bool
        var titleKey: MacCardAssetCache.AllDayTitleKey?
    }

    private struct MountedAllDayOverflowEntry {
        let layer: CALayer
        var frame: CGRect
        let absoluteOffset: Int
        let calendarEvents: [CalendarAllDayEvent]
        let courseEvents: [AcademicEventWithCourse]
        let title: String
    }

    private var headerLayerPool: [Int: MountedHeaderEntry] = [:]
    private var reusableHeaderLayers: [CALayer] = []
    private var lastHeaderDesiredRange: Range<Int>?
    private var lastHeaderColWidth: CGFloat = 0
    private var lastHeaderAnchorOffset: Int = 0
    private var weekdayLabelCache: [Int: String] = [:]

    private var allDaySeparatorLayers: [CALayer] = []
    private var allDaySepLastWidth: CGFloat = 0
    private var allDaySepLastHeight: CGFloat = 0
    private var allDaySepLastColWidth: CGFloat = 0
    private var allDaySepLastScale: CGFloat = 0
    private var mountedAllDayPills: [String: MountedAllDayPillEntry] = [:]
    private var reusableAllDayPillLayers: [MacTimelineAllDayPillLayer] = []
    private let maxReusableAllDayPillPool = 32
    private var mountedAllDayOverflows: [Int: MountedAllDayOverflowEntry] = [:]
    private var reusableAllDayOverflowLayers: [CALayer] = []
    private let maxReusableAllDayOverflowPool = 16
    private var currentAllDayHeight: CGFloat = 0
    private var targetAllDayHeight: CGFloat = 0
    private var lastHydratedAllDayRange: Range<Int>?
    private var lastRenderedAllDaySpans: [TimelineAllDaySpanItem]?
    private var lastAllDayWidth: CGFloat = 0
    private var needsAllDayHeightSettlement = false

    private var dayColumnCache: [Date: ScheduleTimelineDayColumn] = [:]
    private var dayColumnCacheOrder: [Date] = []
    private var dateOffsetCache: [Int: Date] = [:]
    private var cachedTodayDayOffset: Int = 0

    private var mountedCards: [ScheduleTimelineBlock.ID: MountedCardEntry] = [:]
    private var mountedCardOrder: [ScheduleTimelineBlock.ID] = []
    private var reusableCardLayers: [MacTimelineCardLayer] = []
    private let maxReusableCardPool = 80
    private var rollingHydrator = ScheduleTimelineRollingHydrator()
    private var activeDraftSlot: DraftTimeSlot?
    private weak var activePopover: NSPopover?
    private var hoveredCardID: ScheduleTimelineBlock.ID?
    private var hoveredResizeCardID: ScheduleTimelineBlock.ID?
    private var hoveredAllDayPillID: String?
    private var currentTrackX: CGFloat = 0

    private var pendingReportedStartDays: [Date] = []
    private var lastExternalReferenceDate: Date?

    private var lastViewportWidth: CGFloat = 0
    private var lastLayoutBoundsSize: CGSize = .zero
    private var lastVerticalScrollY: CGFloat = 0
    private var lastTimeAxisShowCurrentTimeBadge: Bool?
    private var lastCornerTimeZoneLabel: String = ""
    private var lastAllDayTitleText: String = ""
    private var lastDataRevision: UInt64 = 0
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
    private var hydrationDisplayLink: CADisplayLink?
    private var hydrationDisplayLinkProxy: HydrationDisplayLinkProxy?
    private var pendingIdlePrefetch = false
    private var auxiliaryDisplayLink: CADisplayLink?
    private var auxiliaryDisplayLinkProxy: AuxiliaryDisplayLinkProxy?
    private var verticalAnimation: (start: CGFloat, target: CGFloat, time: CFTimeInterval)?
    private var zoomAnimation: (start: CGFloat, target: CGFloat, time: CFTimeInterval, location: NSPoint)?
    private var allDayHeightAnimation: (start: CGFloat, target: CGFloat, time: CFTimeInterval)?
    private var isInteractiveZooming = false
    private var interactiveZoomBaseScrollY: CGFloat = 0
    private var interactiveZoomVirtualScrollY: CGFloat = 0
    private var hasDeferredZoomSync = false
    private var interactiveZoomEndWorkItem: DispatchWorkItem?
    private var horizontalGlideStarted: CFTimeInterval = 0
    private var horizontalGlideStartOffset: Double = 0
    private var horizontalGlideTargetOffset: Double = 0
    private var horizontalGlideSpeedDays: Double = 0
    private var horizontalGlideTau: CGFloat = 10.05
    private var horizontalGlideActive = false
    private var horizontalSnapDayOffset = 0
    private var horizontalSnapIsDiscrete = false
    private var discreteWheelTargetDayOffset = 0
    private var unphasedGestureStartDayOffset: Double = 0
    private var unphasedWheelTargetDayOffset: Double = 0
    private var unphasedWheelDirection: Int = 1
    private var lastUnphasedEventTime: TimeInterval = 0
    private var lastDragHydrationTime: CFTimeInterval = 0
    private var lastGlideDisplayTimestamp: CFTimeInterval = 0
    private var unphasedScrollSettleTask: Task<Void, Never>?
    private var touchMayBeginIdleTask: Task<Void, Never>?
    private var commitHourHeightTask: Task<Void, Never>?
    private var minuteTask: Task<Void, Never>?
    private var lastObservedDay: Date
    private var cachedGridCGColor: CGColor = MacTimelinePalette.gridCGColor

    private struct MountedCardEntry {
        let layer: MacTimelineCardLayer
        var frame: CGRect
        let dayOffset: Int
        let block: ScheduleTimelineBlock
        let canResize: Bool
        let isPastDimmed: Bool
        var metricsKey: MacCardAssetCache.CardMetricsKey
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
        recomputeCachedTodayDayOffset()
        isDarkAppearance = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        effectiveAppearance.performAsCurrentDrawingAppearance {
            cachedGridCGColor = MacTimelinePalette.gridCGColor
        }
        setupHierarchy()
        startMinuteTimer()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    isolated deinit {
        horizontalDisplayLink?.invalidate()
        hydrationDisplayLink?.invalidate()
        auxiliaryDisplayLink?.invalidate()
        cardDragAutoPanLink?.invalidate()
        if let monitor = cardDragEscapeMonitor {
            NSEvent.removeMonitor(monitor)
        }
        unphasedScrollSettleTask?.cancel()
        touchMayBeginIdleTask?.cancel()
        minuteTask?.cancel()
        commitHourHeightTask?.cancel()
        NotificationCenter.default.removeObserver(self)
    }

    override var isFlipped: Bool { true }

    private var currentBackingScale: CGFloat {
        max(1, window?.backingScaleFactor ?? 2)
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        isDarkAppearance = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        MacCardAssetCache.invalidateColorCache()
        var resolvedGridColor: CGColor = MacTimelinePalette.gridCGColor
        effectiveAppearance.performAsCurrentDrawingAppearance {
            gridCanvasView.layer?.backgroundColor = MacTimelinePalette.background.cgColor
            headerSeparator.layer?.backgroundColor = MacTimelinePalette.gridCGColor
            allDaySeparator.layer?.backgroundColor = MacTimelinePalette.gridCGColor
            resolvedGridColor = MacTimelinePalette.gridCGColor
        }
        cachedGridCGColor = resolvedGridColor
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for sep in allDaySeparatorLayers {
            sep.backgroundColor = resolvedGridColor
        }
        CATransaction.commit()
        rerenderMountedHeaders()
        rerenderMountedAllDay()
        rerenderMountedCards()
        timeAxisView.refreshAppearance()
        gridCanvasView.refreshAppearance()
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        updateAllDaySeparatorLayers(
            colWidth: dayWidth,
            height: max(minAllDayHeight, currentAllDayHeight),
            forceRebuild: true
        )
        rerenderMountedHeaders()
        rerenderMountedAllDay()
        rerenderMountedCards()
        timeAxisView.refreshAppearance()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil {
            minuteTask?.cancel()
            minuteTask = nil
            interactiveZoomEndWorkItem?.cancel()
            interactiveZoomEndWorkItem = nil
            isInteractiveZooming = false
            interactiveZoomBaseScrollY = 0
            interactiveZoomVirtualScrollY = 0
            hasDeferredZoomSync = false
            unphasedScrollSettleTask?.cancel()
            unphasedScrollSettleTask = nil
            touchMayBeginIdleTask?.cancel()
            touchMayBeginIdleTask = nil
            stopHydrationDisplayLink()
            pendingIdlePrefetch = false
            cancelActiveCardDrag()
            stopHorizontalDisplayLink()
            horizontalGlideActive = false
            horizontalMotionState = .idle
            horizontalSnapIsDiscrete = false
            clearAllHoverStates()
            dismissActivePopover(clearDraft: true)
            stopAuxiliaryAnimations()
            if commitHourHeightTask != nil {
                commitHourHeightTask?.cancel()
                commitHourHeightTask = nil
                onCommitHourHeight?(Double(hourHeight))
            }
        } else {
            isDarkAppearance = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            handleClockTick()
            if minuteTask == nil {
                startMinuteTimer()
            }
        }
    }

    private func setupHierarchy() {
        wantsLayer = true
        layerContentsRedrawPolicy = .never

        headerContainer.wantsLayer = true
        headerContainer.layerContentsRedrawPolicy = .never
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
        headerClipView.layerContentsRedrawPolicy = .never
        headerClipView.layer?.masksToBounds = true
        headerClipView.accessibilityChildrenProvider = { [weak self] in
            self?.visibleHeaderAccessibleElements() ?? []
        }
        headerContainer.addSubview(headerClipView)
        headerTrackLayer.masksToBounds = false
        headerClipView.layer?.addSublayer(headerTrackLayer)

        headerSeparator.wantsLayer = true
        headerSeparator.layer?.backgroundColor = MacTimelinePalette.gridCGColor
        headerContainer.addSubview(headerSeparator)

        allDayContainer.wantsLayer = true
        allDayContainer.layerContentsRedrawPolicy = .never
        allDayContainer.isHidden = false
        addSubview(allDayContainer)

        allDayTitleLabel.font = .systemFont(ofSize: 10, weight: .medium)
        allDayTitleLabel.textColor = .secondaryLabelColor
        allDayTitleLabel.alignment = .right
        allDayTitleLabel.maximumNumberOfLines = 1
        allDayTitleLabel.lineBreakMode = .byTruncatingTail
        allDayContainer.addSubview(allDayTitleLabel)

        allDayClipView.wantsLayer = true
        allDayClipView.layerContentsRedrawPolicy = .never
        allDayClipView.layer?.masksToBounds = true
        allDayClipView.onPointerMoved = { [weak self] clipPoint in
            self?.handleAllDayPointerMoved(at: clipPoint)
        }
        allDayClipView.onPointerExited = { [weak self] in
            self?.clearAllDayHoverState()
        }
        allDayClipView.tooltipProvider = { [weak self] clipPoint in
            self?.allDayTooltip(at: clipPoint)
        }
        allDayClipView.contextMenuProvider = { [weak self] clipPoint in
            self?.allDayContextMenu(at: clipPoint)
        }
        allDayClipView.accessibilityChildrenProvider = { [weak self] in
            self?.visibleAllDayAccessibleElements() ?? []
        }
        allDayContainer.addSubview(allDayClipView)

        allDaySeparatorTrackLayer.masksToBounds = false
        allDayClipView.layer?.addSublayer(allDaySeparatorTrackLayer)
        allDayTrackLayer.masksToBounds = false
        allDayClipView.layer?.addSublayer(allDayTrackLayer)

        allDayDraftPreview.wantsLayer = true
        allDayDraftPreview.layer?.cornerRadius = 5
        allDayDraftPreview.layer?.borderWidth = 1
        allDayDraftPreview.layer?.backgroundColor = NSColor.controlAccentColor.withAlphaComponent(0.18).cgColor
        allDayDraftPreview.layer?.borderColor = NSColor.controlAccentColor.withAlphaComponent(0.6).cgColor
        allDayDraftPreview.isHidden = true
        allDayClipView.addSubview(allDayDraftPreview)

        let allDayPan = NSPanGestureRecognizer(target: self, action: #selector(handleAllDayPan(_:)))
        allDayPan.buttonMask = 0x1
        allDayPan.delegate = self
        allDayClipView.addGestureRecognizer(allDayPan)

        allDayClipView.isInteractiveAtPoint = { [weak self] clipPoint in
            guard let self else { return false }
            return self.hasAllDayInteractiveView(at: self.trackPoint(fromAllDayClipPoint: clipPoint))
        }
        allDayClipView.onSingleClick = { [weak self] clipPoint in
            self?.handleAllDaySingleClick(at: clipPoint)
        }
        allDayClipView.onDoubleClickEmpty = { [weak self] clipPoint in
            self?.handleAllDayDoubleClick(at: clipPoint)
        }

        allDaySeparator.wantsLayer = true
        allDaySeparator.layer?.backgroundColor = MacTimelinePalette.gridCGColor
        allDayContainer.addSubview(allDaySeparator)

        bodyContainer.wantsLayer = true
        bodyContainer.layerContentsRedrawPolicy = .never
        addSubview(bodyContainer)

        timeAxisView.wantsLayer = true
        timeAxisView.layerContentsRedrawPolicy = .never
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

        scrollView.onMagnify = { [weak self] magnification, phase, locationInWindow in
            self?.handleMagnify(magnification: magnification, phase: phase, locationInWindow: locationInWindow)
        }
        scrollView.onCommandScroll = { [weak self] deltaY, hasPrecise, locationInWindow in
            self?.handleCommandScroll(deltaY: deltaY, hasPrecise: hasPrecise, locationInWindow: locationInWindow)
        }
        scrollView.onBeginVerticalGesture = { [weak self] in
            self?.handleBeginVerticalGesture()
        }
        scrollView.onTouchMayBegin = { [weak self] in
            self?.handleTouchMayBegin()
        }
        scrollView.onHorizontalPan = { [weak self] deltaX, phase, momentumPhase, hasPrecise, timestamp in
            self?.handleHorizontalScroll(deltaX: deltaX, phase: phase, momentumPhase: momentumPhase, hasPrecise: hasPrecise, timestamp: timestamp)
        }

        bodyContainer.addSubview(scrollView)

        documentContainer.wantsLayer = true
        documentContainer.layerContentsRedrawPolicy = .never
        documentContainer.clipsToBounds = false
        documentContainer.layer?.masksToBounds = false
        documentContainer.addSubview(cardsLayer)

        cardsLayer.wantsLayer = true
        cardsLayer.layerContentsRedrawPolicy = .never
        cardsLayer.clipsToBounds = false
        cardsLayer.layer?.masksToBounds = false
        cardsTrackLayer.masksToBounds = false
        cardsLayer.layer?.addSublayer(cardsTrackLayer)

        resizeIndicatorLayer.cornerRadius = 1.5
        resizeIndicatorLayer.zPosition = 50
        resizeIndicatorLayer.isHidden = true
        cardsTrackLayer.addSublayer(resizeIndicatorLayer)

        draftPreviewView.isHidden = true
        cardsLayer.addSubview(draftPreviewView)

        cardDragPreviewView.isHidden = true
        cardsLayer.addSubview(cardDragPreviewView)

        cardsLayer.cardHitTest = { [weak self] point in
            guard let self else { return false }
            let trackPoint = self.trackPoint(fromCardsLayerPoint: point)
            return self.hitCardEntry(at: trackPoint) != nil
        }
        cardsLayer.canInteractAtPoint = { [weak self] point in
            guard let self else { return false }
            let trackPoint = self.trackPoint(fromCardsLayerPoint: point)
            return self.hitCardEntry(at: trackPoint) == nil
        }
        cardsLayer.onClickCard = { [weak self] point in
            guard let self, self.activeCardDrag == nil, self.horizontalMotionState == .idle else { return }
            let trackPoint = self.trackPoint(fromCardsLayerPoint: point)
            guard let entry = self.hitCardEntry(at: trackPoint) else { return }
            let rectInLayer = entry.frame.offsetBy(dx: self.currentTrackX, dy: 0)
            let rectInScroll = self.scrollView.convert(rectInLayer, from: self.cardsLayer)
            self.presentPopover(for: .edit(entry.block.event), anchorRectInScrollView: rectInScroll)
        }
        cardsLayer.contextMenuProvider = { [weak self] point in
            guard let self, self.horizontalMotionState == .idle else { return nil }
            let trackPoint = self.trackPoint(fromCardsLayerPoint: point)
            guard let entry = self.hitCardEntry(at: trackPoint) else { return nil }
            return self.nativeContextMenuProvider(entry.block.event)
        }
        cardsLayer.accessibilityChildrenProvider = { [weak self] in
            self?.visibleCardAccessibleElements() ?? []
        }

        let cardPan = NSPanGestureRecognizer(target: self, action: #selector(handleCardInteractionPan(_:)))
        cardPan.buttonMask = 0x1
        cardPan.delegate = self
        cardsLayer.addGestureRecognizer(cardPan)

        cardsLayer.onPointerMoved = { [weak self] point in
            self?.handleCardsPointerMoved(at: point)
        }
        cardsLayer.onPointerExited = { [weak self] in
            self?.clearCardHoverStates()
        }
        cardsLayer.tooltipProvider = { [weak self] point in
            self?.cardsTooltip(at: point)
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
            recomputeCachedTodayDayOffset()
            updateHeaderPool(forceReconfigure: true)
            gridCanvasView.refreshCurrentTime()
            timeAxisView.refreshCurrentTime()
            syncDrawingProperties()
        } else {
            gridCanvasView.refreshCurrentTime()
            if lastTimeAxisShowCurrentTimeBadge == true {
                timeAxisView.refreshCurrentTime()
            }
        }
    }

    private func recomputeCachedTodayDayOffset() {
        cachedTodayDayOffset = dayOffset(for: lastObservedDay)
    }

    private func date(forDayOffset offset: Int) -> Date {
        if let cached = dateOffsetCache[offset] {
            return cached
        }
        let computed = calendar.date(byAdding: .day, value: offset, to: originDay)
            ?? originDay.addingTimeInterval(Double(offset) * 86_400)
        if dateOffsetCache.count >= maxDateOffsetCache {
            dateOffsetCache.removeAll(keepingCapacity: true)
        }
        dateOffsetCache[offset] = computed
        return computed
    }

    private func dayOffset(for date: Date) -> Int {
        let normalized = calendar.startOfDay(for: date)
        return calendar.dateComponents([.day], from: originDay, to: normalized).day ?? 0
    }

    private var todayDayOffset: Int {
        cachedTodayDayOffset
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
        let revisionChanged = indexKey.dataRevision != lastDataRevision
        let timeZoneChanged = self.calendar.timeZone.identifier != calendar.timeZone.identifier
        let calendarEventsChanged = (self.indexKey == nil || revisionChanged || timeZoneChanged)
            ? (self.calendarEvents != calendarEvents)
            : false
        let visibleCountChanged = self.visibleCount != max(1, visibleCount)
        let langChanged = self.language != language

        self.eventIndex = eventIndex
        if calendarEventsChanged || self.indexKey == nil {
            self.calendarEvents = calendarEvents
            self.allDayIndex = ScheduleTimelineAllDayIndex(calendarEvents: calendarEvents, calendar: calendar)
        } else if timeZoneChanged {
            self.allDayIndex = ScheduleTimelineAllDayIndex(calendarEvents: self.calendarEvents, calendar: calendar)
        }
        self.indexKey = indexKey
        self.lastDataRevision = indexKey.dataRevision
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
            dateOffsetCache.removeAll(keepingCapacity: true)
            recomputeCachedTodayDayOffset()
        }

        let nextCornerLabel = timeZoneLabel(for: date(forDayOffset: Int(continuousDayOffset.rounded())))
        if nextCornerLabel != lastCornerTimeZoneLabel {
            lastCornerTimeZoneLabel = nextCornerLabel
            cornerLabel.stringValue = nextCornerLabel
        }
        if langChanged || lastAllDayTitleText.isEmpty {
            let nextAllDayTitle = language.pick("Cả ngày", "All-day")
            if nextAllDayTitle != lastAllDayTitleText {
                lastAllDayTitleText = nextAllDayTitle
                allDayTitleLabel.stringValue = nextAllDayTitle
                if bounds.width > 0 {
                    positionAllDayTitleLabel(inHeight: max(minAllDayHeight, currentAllDayHeight))
                }
            }
            cornerLabel.toolTip = language.pick(
                "Thu phóng bằng touchpad hoặc Command + cuộn; Shift + cuộn để chuyển ngày; nhấn đúp để đặt lại cỡ mặc định",
                "Zoom with trackpad pinch or Command + scroll; Shift + scroll to change days; double-click to reset"
            )
        }

        let normalizedRef = calendar.startOfDay(for: referenceDate)
        var didJumpToExternalDate = false
        if let echoIndex = pendingReportedStartDays.lastIndex(of: normalizedRef) {
            pendingReportedStartDays.removeFirst(echoIndex + 1)
        } else if lastExternalReferenceDate == nil {
            lastExternalReferenceDate = normalizedRef
            originDay = normalizedRef
            continuousDayOffset = 0
            cardsTrackAnchorOffset = 0
            dateOffsetCache.removeAll(keepingCapacity: true)
            recomputeCachedTodayDayOffset()
        } else if normalizedRef != lastExternalReferenceDate {
            lastExternalReferenceDate = normalizedRef
            pendingReportedStartDays.removeAll(keepingCapacity: true)
            stopHorizontalGlideForExternalJump()
            originDay = normalizedRef
            continuousDayOffset = 0
            cardsTrackAnchorOffset = 0
            dateOffsetCache.removeAll(keepingCapacity: true)
            recomputeCachedTodayDayOffset()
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

        let triggerScrolled = scrollToNowTrigger != lastScrollToNowTrigger
        if triggerScrolled {
            lastScrollToNowTrigger = scrollToNowTrigger
        }

        let zoomTriggerActive: Bool
        if let zoomCommand, zoomCommand.trigger != lastZoomCommandTrigger {
            lastZoomCommandTrigger = zoomCommand.trigger
            zoomTriggerActive = true
        } else {
            zoomTriggerActive = false
        }

        let needsDataOrLayoutUpdate = !didInitialAutoScroll
            || indexChanged
            || calendarEventsChanged
            || langChanged
            || timeZoneChanged
            || visibleCountChanged
            || didJumpToExternalDate

        if needsDataOrLayoutUpdate {
            layoutContainers(forceCardSync: false)
            syncHorizontalTrackFrames()
            updateHeaderPool(forceReconfigure: langChanged || timeZoneChanged || didJumpToExternalDate)
        }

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

        if zoomTriggerActive, let zoomCommand, didInitialAutoScroll {
            applyKeyboardZoom(zoomCommand.action)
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
        finishAllDayHeightAnimationIfNeeded(snapToTarget: true)
        unphasedScrollSettleTask?.cancel()
        unphasedScrollSettleTask = nil
        touchMayBeginIdleTask?.cancel()
        touchMayBeginIdleTask = nil
        lastUnphasedEventTime = 0
        cancelHydration()
        horizontalGlideActive = false
        stopHorizontalDisplayLink()
        horizontalMotionState = .idle
        horizontalSnapIsDiscrete = false
        discreteWheelTargetDayOffset = 0
        unphasedGestureStartDayOffset = continuousDayOffset
        unphasedWheelTargetDayOffset = continuousDayOffset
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

    private func positionAllDayTitleLabel(inHeight allDayHeight: CGFloat) {
        let scale = currentBackingScale
        let labelH = max(13, ceil(allDayTitleLabel.fittingSize.height))
        let centeredY = round((allDayHeight - labelH) * 0.5 * scale) / scale
        allDayTitleLabel.frame = NSRect(x: 4, y: centeredY, width: timeAxisWidth - 12, height: labelH)
    }

    private func layoutContainers(forceCardSync: Bool) {
        guard bounds.width > 0, bounds.height > 0 else { return }

        let widthChanged = abs(bounds.width - lastViewportWidth) > 0.5
        lastViewportWidth = bounds.width

        if allDayHeightAnimation != nil {
            allDayHeightAnimation = nil
            allDayClipView.suppressTrackingRebuild = false
            currentAllDayHeight = max(minAllDayHeight, targetAllDayHeight)
        }
        let allDayHeight = max(minAllDayHeight, currentAllDayHeight)
        let viewportWidth = max(1, bounds.width - timeAxisWidth)

        headerContainer.frame = NSRect(x: 0, y: 0, width: bounds.width, height: headerHeight)
        cornerLabel.frame = NSRect(x: 4, y: 12, width: timeAxisWidth - 12, height: 18)
        headerClipView.frame = NSRect(x: timeAxisWidth, y: 0, width: viewportWidth, height: headerHeight)
        let hairline = 1.0 / currentBackingScale
        headerSeparator.frame = NSRect(x: 0, y: headerHeight - hairline, width: bounds.width, height: hairline)

        allDayContainer.isHidden = false
        allDayContainer.frame = NSRect(x: 0, y: headerHeight, width: bounds.width, height: allDayHeight)
        positionAllDayTitleLabel(inHeight: allDayHeight)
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
        let trackX = (CGFloat(cardsTrackAnchorOffset) - CGFloat(continuousDayOffset)) * colWidth
        currentTrackX = trackX
        let tx = CATransform3DMakeTranslation(trackX, 0, 0)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        headerTrackLayer.frame = CGRect(x: 0, y: 0, width: viewportWidth, height: headerHeight)
        headerTrackLayer.sublayerTransform = tx
        allDaySeparatorTrackLayer.frame = CGRect(x: 0, y: 0, width: viewportWidth, height: allDayHeight)
        allDayTrackLayer.frame = CGRect(x: 0, y: 0, width: viewportWidth, height: allDayHeight)
        allDayTrackLayer.sublayerTransform = tx
        cardsTrackLayer.frame = CGRect(x: 0, y: 0, width: viewportWidth, height: contentHeight)
        cardsTrackLayer.sublayerTransform = tx
        CATransaction.commit()

        if widthChanged {
            let scale = currentBackingScale
            let isDark = isDarkAppearance
            let appearance = effectiveAppearance
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            for (offset, entry) in headerLayerPool {
                let frame = CGRect(x: CGFloat(offset - cardsTrackAnchorOffset) * colWidth, y: 0, width: colWidth, height: headerHeight)
                entry.layer.frame = frame
                let rendered = MacCardAssetCache.renderHeaderImage(
                    weekdayText: entry.weekdayText,
                    dayNumberText: entry.dayNumberText,
                    isToday: entry.isToday,
                    isWeekend: entry.isWeekend,
                    size: frame.size,
                    scale: scale,
                    isDark: isDark,
                    appearance: appearance
                )
                entry.layer.contentsScale = scale
                entry.layer.contents = rendered.image
                var updated = entry
                updated.frame = frame
                headerLayerPool[offset] = updated
            }
            for (id, entry) in mountedAllDayPills {
                let x = CGFloat(entry.absoluteDayStartOffset - cardsTrackAnchorOffset) * colWidth + 2
                let width = max(16, CGFloat(entry.span.columnSpan) * colWidth - 4)
                let frame = CGRect(x: x, y: entry.frame.minY, width: width, height: entry.frame.height)
                entry.layer.frame = frame
                let newTitleKey = configureAllDayPillLayer(
                    entry.layer,
                    span: entry.span,
                    frame: frame,
                    isPastDimmed: entry.isPastDimmed,
                    isHovered: hoveredAllDayPillID == id,
                    existingTitleKey: entry.titleKey,
                    scale: scale,
                    isDark: isDark,
                    appearance: appearance
                )
                var updated = entry
                updated.frame = frame
                updated.titleKey = newTitleKey
                mountedAllDayPills[id] = updated
            }
            for (offset, entry) in mountedAllDayOverflows {
                let x = CGFloat(entry.absoluteOffset - cardsTrackAnchorOffset) * colWidth + 2
                let width = max(20, colWidth - 4)
                let frame = CGRect(x: x, y: entry.frame.minY, width: width, height: entry.frame.height)
                entry.layer.frame = frame
                let rendered = MacCardAssetCache.renderAllDayOverflowImage(
                    title: entry.title,
                    size: frame.size,
                    scale: scale,
                    isDark: isDark,
                    appearance: appearance
                )
                entry.layer.contentsScale = scale
                entry.layer.contents = rendered.image
                var updated = entry
                updated.frame = frame
                mountedAllDayOverflows[offset] = updated
            }
            CATransaction.commit()
        }
        updateAllDaySeparatorLayers(colWidth: colWidth, height: allDayHeight, forceRebuild: widthChanged)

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

    private func applyAllDayHeightLayout(_ rawHeight: CGFloat) {
        guard bounds.width > 0, bounds.height > 0 else { return }
        let allDayHeight = max(minAllDayHeight, rawHeight)
        currentAllDayHeight = allDayHeight

        let viewportWidth = max(1, bounds.width - timeAxisWidth)
        let hairline = 1.0 / currentBackingScale
        let bodyTop = headerHeight + allDayHeight
        let bodyHeight = max(1, bounds.height - bodyTop)
        let targetContentHeight = max(bodyHeight, totalGridHeight)

        CATransaction.begin()
        CATransaction.setDisableActions(true)

        allDayContainer.frame = NSRect(x: 0, y: headerHeight, width: bounds.width, height: allDayHeight)
        positionAllDayTitleLabel(inHeight: allDayHeight)
        allDayClipView.frame = NSRect(x: timeAxisWidth, y: 0, width: viewportWidth, height: allDayHeight)
        allDaySeparator.frame = NSRect(x: 0, y: allDayHeight - hairline, width: bounds.width, height: hairline)
        allDaySeparatorTrackLayer.frame = CGRect(x: 0, y: 0, width: viewportWidth, height: allDayHeight)
        allDayTrackLayer.frame = CGRect(x: 0, y: 0, width: viewportWidth, height: allDayHeight)
        updateAllDaySeparatorLayers(colWidth: dayWidth, height: allDayHeight)

        bodyContainer.frame = NSRect(x: 0, y: bodyTop, width: bounds.width, height: bodyHeight)
        timeAxisView.frame = NSRect(x: 0, y: 0, width: timeAxisWidth, height: bodyHeight)
        scrollView.frame = NSRect(x: timeAxisWidth, y: 0, width: viewportWidth, height: bodyHeight)
        gridCanvasView.frame = scrollView.frame

        let wasApplying = isApplyingProgrammaticOrigin
        isApplyingProgrammaticOrigin = true
        if abs(documentContainer.frame.height - targetContentHeight) > 0.5 {
            documentContainer.frame = NSRect(x: 0, y: 0, width: viewportWidth, height: targetContentHeight)
            cardsLayer.frame = documentContainer.bounds
            cardsTrackLayer.frame = CGRect(x: 0, y: 0, width: viewportWidth, height: targetContentHeight)
        }
        let currentOriginY = scrollView.contentView.bounds.origin.y
        let maxY = max(0, documentContainer.frame.height - bodyHeight)
        let clampedY = max(0, min(maxY, currentOriginY))
        if abs(clampedY - currentOriginY) > 0.01 {
            let clampedOrigin = NSPoint(x: 0, y: clampedY)
            scrollView.contentView.setBoundsOrigin(clampedOrigin)
            scrollView.reflectScrolledClipView(scrollView.contentView)
            lastVerticalScrollY = clampedY
        }
        isApplyingProgrammaticOrigin = wasApplying

        syncDrawingProperties()
        if !allDayDraftPreview.isHidden {
            updateAllDayDraftPreview()
        }
        CATransaction.commit()
    }

    private func finishAllDayHeightAnimationIfNeeded(snapToTarget: Bool) {
        guard let anim = allDayHeightAnimation else { return }
        allDayHeightAnimation = nil
        allDayClipView.suppressTrackingRebuild = false
        if snapToTarget {
            applyAllDayHeightLayout(anim.target)
        }
        allDayClipView.updateTrackingAreas()
        stopAuxiliaryDisplayLinkIfIdle()
    }

    private func syncHorizontalTrackFrames() {
        let colWidth = dayWidth
        let trackX = (CGFloat(cardsTrackAnchorOffset) - CGFloat(continuousDayOffset)) * colWidth
        currentTrackX = trackX
        let tx = CATransform3DMakeTranslation(trackX, 0, 0)
        let frac = continuousDayOffset - floor(continuousDayOffset)
        let lineTx = CATransform3DMakeTranslation(-CGFloat(frac) * colWidth, 0, 0)

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        headerTrackLayer.sublayerTransform = tx
        allDayTrackLayer.sublayerTransform = tx
        updateStickyAllDayTitles()
        cardsTrackLayer.sublayerTransform = tx
        allDaySeparatorTrackLayer.sublayerTransform = lineTx
        CATransaction.commit()

        updateAllDaySeparatorLayers(colWidth: colWidth, height: max(minAllDayHeight, currentAllDayHeight))
        if !draftPreviewView.isHidden {
            updateDraftPreviewFrame()
        }
        gridCanvasView.updateHorizontalLayout(
            dayWidth: colWidth,
            horizontalDayOffset: continuousDayOffset,
            visibleColumnCount: visibleColumnCount,
            todayDayOffset: todayDayOffset
        )
        let showTodayBadge = isTodayVisible
        if lastTimeAxisShowCurrentTimeBadge != showTodayBadge {
            lastTimeAxisShowCurrentTimeBadge = showTodayBadge
            timeAxisView.updateLayout(
                startHour: startHour,
                endHour: endHour,
                hourHeight: hourHeight,
                verticalOffset: scrollView.contentView.bounds.origin.y,
                showCurrentTimeBadge: showTodayBadge,
                calendar: calendar
            )
        }
    }

    private func updateAllDaySeparatorLayers(colWidth: CGFloat, height: CGFloat, forceRebuild: Bool = false) {
        let clipWidth = allDayClipView.bounds.width
        guard clipWidth > 0, colWidth > 0 else { return }
        let scale = currentBackingScale
        let frac = continuousDayOffset - floor(continuousDayOffset)
        let lineTx = CATransform3DMakeTranslation(-CGFloat(frac) * colWidth, 0, 0)

        if !forceRebuild,
           !allDaySeparatorLayers.isEmpty,
           abs(clipWidth - allDaySepLastWidth) < 0.25,
           abs(colWidth - allDaySepLastColWidth) < 0.05,
           abs(scale - allDaySepLastScale) < 0.1 {
            let heightChanged = abs(height - allDaySepLastHeight) >= 0.25
            if heightChanged {
                allDaySepLastHeight = height
            }
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            allDaySeparatorTrackLayer.sublayerTransform = lineTx
            if heightChanged {
                for sepLayer in allDaySeparatorLayers where !sepLayer.isHidden {
                    sepLayer.frame.size.height = height
                }
            }
            CATransaction.commit()
            return
        }

        allDaySepLastWidth = clipWidth
        allDaySepLastHeight = height
        allDaySepLastColWidth = colWidth
        allDaySepLastScale = scale

        let hairline = 1.0 / scale
        let gridColor = cachedGridCGColor
        let maxIndex = Int(ceil(clipWidth / colWidth)) + 2
        var layerIndex = 0

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        allDaySeparatorTrackLayer.sublayerTransform = lineTx
        for idx in -1...maxIndex {
            let x = CGFloat(idx) * colWidth
            let sepLayer: CALayer
            if layerIndex < allDaySeparatorLayers.count {
                sepLayer = allDaySeparatorLayers[layerIndex]
            } else {
                sepLayer = CALayer()
                allDaySeparatorTrackLayer.addSublayer(sepLayer)
                allDaySeparatorLayers.append(sepLayer)
            }
            sepLayer.backgroundColor = gridColor
            sepLayer.isHidden = false
            sepLayer.frame = CGRect(x: x, y: 0, width: hairline, height: height)
            layerIndex += 1
        }
        while layerIndex < allDaySeparatorLayers.count {
            allDaySeparatorLayers[layerIndex].isHidden = true
            layerIndex += 1
        }
        CATransaction.commit()
    }

    private func rebaseOriginIfNeeded() {
        guard abs(continuousDayOffset) > rebaseThresholdDays else { return }
        let wholeShift = Int(continuousDayOffset.rounded())
        guard wholeShift != 0 else { return }
        originDay = date(forDayOffset: wholeShift)
        continuousDayOffset -= Double(wholeShift)
        horizontalGestureStartDayOffset -= Double(wholeShift)
        discreteWheelTargetDayOffset -= wholeShift
        unphasedGestureStartDayOffset -= Double(wholeShift)
        unphasedWheelTargetDayOffset -= Double(wholeShift)
        horizontalGlideStartOffset -= Double(wholeShift)
        horizontalGlideTargetOffset -= Double(wholeShift)
        horizontalSnapDayOffset -= wholeShift
        cardsTrackAnchorOffset -= wholeShift
        dateOffsetCache.removeAll(keepingCapacity: true)
        recomputeCachedTodayDayOffset()
        lastHeaderDesiredRange = nil

        var newHeaderPool: [Int: MountedHeaderEntry] = [:]
        newHeaderPool.reserveCapacity(headerLayerPool.count)
        for (offset, entry) in headerLayerPool {
            newHeaderPool[offset - wholeShift] = entry
        }
        headerLayerPool = newHeaderPool

        var newAllDayPills: [String: MountedAllDayPillEntry] = [:]
        newAllDayPills.reserveCapacity(mountedAllDayPills.count)
        for (id, entry) in mountedAllDayPills {
            newAllDayPills[id] = MountedAllDayPillEntry(
                layer: entry.layer,
                frame: entry.frame,
                span: entry.span,
                absoluteDayStartOffset: entry.absoluteDayStartOffset - wholeShift,
                isPastDimmed: entry.isPastDimmed,
                titleKey: entry.titleKey
            )
        }
        mountedAllDayPills = newAllDayPills

        var newAllDayOverflows: [Int: MountedAllDayOverflowEntry] = [:]
        newAllDayOverflows.reserveCapacity(mountedAllDayOverflows.count)
        for (offset, entry) in mountedAllDayOverflows {
            let shifted = offset - wholeShift
            newAllDayOverflows[shifted] = MountedAllDayOverflowEntry(
                layer: entry.layer,
                frame: entry.frame,
                absoluteOffset: shifted,
                calendarEvents: entry.calendarEvents,
                courseEvents: entry.courseEvents,
                title: entry.title
            )
        }
        mountedAllDayOverflows = newAllDayOverflows

        if let oldRange = lastHydratedAllDayRange {
            lastHydratedAllDayRange = (oldRange.lowerBound - wholeShift)..<(oldRange.upperBound - wholeShift)
        }

        var newMounted: [ScheduleTimelineBlock.ID: MountedCardEntry] = [:]
        newMounted.reserveCapacity(mountedCards.count)
        for (id, entry) in mountedCards {
            newMounted[id] = MountedCardEntry(
                layer: entry.layer,
                frame: entry.frame,
                dayOffset: entry.dayOffset - wholeShift,
                block: entry.block,
                canResize: entry.canResize,
                isPastDimmed: entry.isPastDimmed,
                metricsKey: entry.metricsKey
            )
        }
        mountedCards = newMounted
        rollingHydrator.shiftOffsets(by: -wholeShift)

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
        currentTrackX = (CGFloat(cardsTrackAnchorOffset) - CGFloat(continuousDayOffset)) * dayWidth
    }

    private func syncDrawingProperties() {
        let originY = scrollView.contentView.bounds.origin.y
        let showToday = isTodayVisible
        lastTimeAxisShowCurrentTimeBadge = showToday
        timeAxisView.updateLayout(
            startHour: startHour,
            endHour: endHour,
            hourHeight: hourHeight,
            verticalOffset: originY,
            showCurrentTimeBadge: showToday,
            calendar: calendar
        )

        gridCanvasView.updateAllLayout(
            startHour: startHour,
            endHour: endHour,
            hourHeight: hourHeight,
            dayWidth: dayWidth,
            horizontalDayOffset: continuousDayOffset,
            visibleColumnCount: visibleColumnCount,
            verticalOffset: originY,
            todayDayOffset: todayDayOffset,
            calendar: calendar
        )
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
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
        auxiliaryDisplayLink = link
        link.add(to: .main, forMode: .common)
    }

    private func stopAuxiliaryDisplayLinkIfIdle() {
        guard verticalAnimation == nil, zoomAnimation == nil, allDayHeightAnimation == nil else {
            return
        }
        auxiliaryDisplayLink?.invalidate()
        auxiliaryDisplayLink = nil
        auxiliaryDisplayLinkProxy = nil
    }

    private func stopAuxiliaryAnimations() {
        verticalAnimation = nil
        zoomAnimation = nil
        allDayHeightAnimation = nil
        allDayClipView.suppressTrackingRebuild = false
        interactiveZoomEndWorkItem?.cancel()
        interactiveZoomEndWorkItem = nil
        isInteractiveZooming = false
        hasDeferredZoomSync = false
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
        if let animation = allDayHeightAnimation {
            let progress = min(1, (now - animation.time) / 0.16)
            let eased = 1 - pow(1 - progress, 3)
            let h = animation.start + (animation.target - animation.start) * CGFloat(eased)
            applyAllDayHeightLayout(h)
            if progress >= 1 {
                allDayHeightAnimation = nil
                allDayClipView.suppressTrackingRebuild = false
                allDayClipView.updateTrackingAreas()
            }
        }
        if let animation = zoomAnimation {
            if !isInteractiveZooming {
                beginInteractiveZoom()
                zoomAnimation = animation
            }
            let progress = min(1, (now - animation.time) / 0.18)
            let eased = 1 - pow(1 - progress, 3)
            let height = animation.start + (animation.target - animation.start) * CGFloat(eased)
            applyInteractiveZoomFrame(factor: height / hourHeight, locationInWindow: animation.location)
            if progress >= 1 {
                zoomAnimation = nil
                finishInteractiveZoom()
            }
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
        timeAxisView.updateVerticalOffset(origin.y)
        gridCanvasView.updateVerticalOffset(origin.y)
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
        let desiredLower = range.lowerBound - headerOverscan
        let desiredUpper = range.upperBound + headerOverscan
        let desiredRange = desiredLower..<desiredUpper
        let colWidth = dayWidth

        if !forceReconfigure,
           lastHeaderDesiredRange == desiredRange,
           abs(lastHeaderColWidth - colWidth) < 0.01,
           lastHeaderAnchorOffset == cardsTrackAnchorOffset {
            return
        }

        let geometryChanged = abs(lastHeaderColWidth - colWidth) >= 0.01 || lastHeaderAnchorOffset != cardsTrackAnchorOffset
        lastHeaderDesiredRange = desiredRange
        lastHeaderColWidth = colWidth
        lastHeaderAnchorOffset = cardsTrackAnchorOffset

        let todayOffset = todayDayOffset
        let scale = currentBackingScale
        let isDark = isDarkAppearance
        let appearance = effectiveAppearance

        CATransaction.begin()
        CATransaction.setDisableActions(true)

        for (offset, entry) in headerLayerPool where !desiredRange.contains(offset) {
            entry.layer.isHidden = true
            entry.layer.contents = nil
            reusableHeaderLayers.append(entry.layer)
            headerLayerPool.removeValue(forKey: offset)
        }

        for offset in desiredRange {
            let x = CGFloat(offset - cardsTrackAnchorOffset) * colWidth
            let frame = CGRect(x: x, y: 0, width: colWidth, height: headerHeight)
            if let existing = headerLayerPool[offset] {
                if geometryChanged {
                    existing.layer.frame = frame
                }
                if forceReconfigure || geometryChanged {
                    headerLayerPool[offset] = configuredHeaderEntry(
                        layer: existing.layer,
                        frame: frame,
                        dayOffset: offset,
                        todayOffset: todayOffset,
                        scale: scale,
                        isDark: isDark,
                        appearance: appearance
                    )
                }
            } else {
                let colLayer: CALayer
                if let recycled = reusableHeaderLayers.popLast() {
                    colLayer = recycled
                    colLayer.isHidden = false
                } else {
                    colLayer = CALayer()
                    colLayer.masksToBounds = false
                    headerTrackLayer.addSublayer(colLayer)
                }
                colLayer.frame = frame
                headerLayerPool[offset] = configuredHeaderEntry(
                    layer: colLayer,
                    frame: frame,
                    dayOffset: offset,
                    todayOffset: todayOffset,
                    scale: scale,
                    isDark: isDark,
                    appearance: appearance
                )
            }
        }

        CATransaction.commit()
    }

    private func configuredHeaderEntry(
        layer: CALayer,
        frame: CGRect,
        dayOffset: Int,
        todayOffset: Int,
        scale: CGFloat,
        isDark: Bool,
        appearance: NSAppearance
    ) -> MountedHeaderEntry {
        let day = date(forDayOffset: dayOffset)
        let weekdayNum = calendar.component(.weekday, from: day)
        let isWeekend = weekdayNum == 1 || weekdayNum == 7
        let weekdayText = weekdayLabel(for: day)
        let dayNumberText = "\(calendar.component(.day, from: day))"
        let isToday = dayOffset == todayOffset

        let rendered = MacCardAssetCache.renderHeaderImage(
            weekdayText: weekdayText,
            dayNumberText: dayNumberText,
            isToday: isToday,
            isWeekend: isWeekend,
            size: frame.size,
            scale: scale,
            isDark: isDark,
            appearance: appearance
        )
        layer.contentsScale = scale
        layer.contents = rendered.image
        return MountedHeaderEntry(
            layer: layer,
            frame: frame,
            weekdayText: weekdayText,
            dayNumberText: dayNumberText,
            isToday: isToday,
            isWeekend: isWeekend
        )
    }

    private func rerenderMountedHeaders() {
        let scale = currentBackingScale
        let isDark = isDarkAppearance
        let appearance = effectiveAppearance
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for entry in headerLayerPool.values {
            let rendered = MacCardAssetCache.renderHeaderImage(
                weekdayText: entry.weekdayText,
                dayNumberText: entry.dayNumberText,
                isToday: entry.isToday,
                isWeekend: entry.isWeekend,
                size: entry.frame.size,
                scale: scale,
                isDark: isDark,
                appearance: appearance
            )
            entry.layer.contentsScale = scale
            entry.layer.contents = rendered.image
        }
        CATransaction.commit()
    }

    private func recycleAllDayPillLayer(_ layer: MacTimelineAllDayPillLayer) {
        layer.resetForReuse()
        if reusableAllDayPillLayers.count < maxReusableAllDayPillPool {
            reusableAllDayPillLayers.append(layer)
        } else {
            layer.removeFromSuperlayer()
        }
    }

    private func dequeueAllDayPillLayer() -> MacTimelineAllDayPillLayer {
        if let recycled = reusableAllDayPillLayers.popLast() {
            recycled.isHidden = false
            return recycled
        }
        let layer = MacTimelineAllDayPillLayer()
        allDayTrackLayer.addSublayer(layer)
        return layer
    }

    private func stickyTitleOriginX(forFrame frame: CGRect, continuesBefore: Bool, titleWidth: CGFloat) -> CGFloat {
        let baseX: CGFloat = continuesBefore ? 6 : 7
        let pillLeftInClip = frame.minX + currentTrackX
        guard pillLeftInClip < 0 else { return baseX }
        let stickyX = -pillLeftInClip + 7
        let maxX = max(baseX, frame.width - titleWidth - 4)
        return min(max(baseX, stickyX), maxX)
    }

    private func updateStickyAllDayTitles() {
        for entry in mountedAllDayPills.values {
            let x = stickyTitleOriginX(
                forFrame: entry.frame,
                continuesBefore: entry.span.continuesBefore,
                titleWidth: entry.layer.titleWidth
            )
            entry.layer.updateTitleOriginX(x)
        }
    }

    private func configureAllDayPillLayer(
        _ layer: MacTimelineAllDayPillLayer,
        span: TimelineAllDaySpanItem,
        frame: CGRect,
        isPastDimmed: Bool,
        isHovered: Bool,
        existingTitleKey: MacCardAssetCache.AllDayTitleKey?,
        scale: CGFloat,
        isDark: Bool,
        appearance: NSAppearance
    ) -> MacCardAssetCache.AllDayTitleKey? {
        let colors = MacCardAssetCache.allDayPillColors(
            for: span,
            isDark: isDark,
            isPastDimmed: isPastDimmed,
            isHovered: isHovered,
            appearance: appearance
        )
        layer.applyChrome(colors: colors)

        let showAccentBar: Bool
        switch span.payload {
        case .calendarEvent:
            showAccentBar = !span.continuesBefore
        case .courseEvent:
            showAccentBar = true
        }
        layer.applyGeometry(
            size: frame.size,
            continuesBefore: span.continuesBefore,
            continuesAfter: span.continuesAfter,
            showAccentBar: showAccentBar
        )

        let baseLeadingX: CGFloat = span.continuesBefore ? 6 : 7
        let maxTextWidth = max(4, frame.width - baseLeadingX - 4)
        let rendered = MacCardAssetCache.renderAllDayTitleImage(
            span: span,
            maxTextWidth: maxTextWidth,
            pillHeight: frame.height,
            scale: scale,
            isDark: isDark,
            appearance: appearance
        )
        if existingTitleKey != rendered.titleKey || layer.titleLayer.contents == nil {
            let originX = stickyTitleOriginX(
                forFrame: frame,
                continuesBefore: span.continuesBefore,
                titleWidth: rendered.bitmap?.size.width ?? 0
            )
            layer.applyTitleBitmap(rendered.bitmap, scale: scale, originX: originX)
        } else {
            let originX = stickyTitleOriginX(
                forFrame: frame,
                continuesBefore: span.continuesBefore,
                titleWidth: layer.titleWidth
            )
            layer.updateTitleOriginX(originX)
        }
        return rendered.titleKey
    }

    private func recycleAllDayOverflowLayer(_ layer: CALayer) {
        layer.isHidden = true
        layer.contents = nil
        if reusableAllDayOverflowLayers.count < maxReusableAllDayOverflowPool {
            reusableAllDayOverflowLayers.append(layer)
        } else {
            layer.removeFromSuperlayer()
        }
    }

    private func dequeueAllDayOverflowLayer() -> CALayer {
        if let recycled = reusableAllDayOverflowLayers.popLast() {
            recycled.isHidden = false
            return recycled
        }
        let layer = CALayer()
        layer.masksToBounds = false
        allDayTrackLayer.addSublayer(layer)
        return layer
    }

    private func clearAllDayStrip() {
        hoveredAllDayPillID = nil
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for entry in mountedAllDayPills.values {
            recycleAllDayPillLayer(entry.layer)
        }
        mountedAllDayPills.removeAll(keepingCapacity: true)
        for entry in mountedAllDayOverflows.values {
            recycleAllDayOverflowLayer(entry.layer)
        }
        mountedAllDayOverflows.removeAll(keepingCapacity: true)
        CATransaction.commit()
        lastHydratedAllDayRange = nil
        lastRenderedAllDaySpans = nil
    }

    private func allDayTargetRange(for visible: Range<Int>) -> Range<Int> {
        (visible.lowerBound - allDayOverscan)..<(visible.upperBound + allDayOverscan)
    }

    private func allDayHydratedRangeContains(_ visible: Range<Int>) -> Bool {
        guard let hydrated = lastHydratedAllDayRange else { return false }
        return hydrated.lowerBound <= visible.lowerBound && hydrated.upperBound >= visible.upperBound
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

        let visible = visibleDayRange
        let visibleSpansForHeight = spans.filter { span in
            let absStart = range.lowerBound + span.startOffset
            let absEnd = range.lowerBound + span.endOffset
            return absEnd >= visible.lowerBound && absStart < visible.upperBound
        }
        let maxLaneCount = (visibleSpansForHeight.map(\.lane).max() ?? -1) + 1
        let maxVisibleLanes = 3
        let visibleRowCount = max(1, min(maxVisibleLanes, maxLaneCount))
        let laneStride = allDayPillHeight + allDayLaneGap
        let computedHeight: CGFloat = maxLaneCount > 0
            ? max(minAllDayHeight, allDayVerticalInset * 2 + CGFloat(visibleRowCount) * allDayPillHeight + CGFloat(max(0, visibleRowCount - 1)) * allDayLaneGap)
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
            var activeSpanIDs: Set<String> = []
            let visibleSpans = spans.filter { $0.lane < directlyRenderedLanes }
            activeSpanIDs.reserveCapacity(visibleSpans.count)

            let scale = currentBackingScale
            let isDark = isDarkAppearance
            let appearance = effectiveAppearance

            CATransaction.begin()
            CATransaction.setDisableActions(true)

            for span in visibleSpans {
                activeSpanIDs.insert(span.id)
                let absStartOffset = range.lowerBound + span.startOffset
                let x = CGFloat(absStartOffset - cardsTrackAnchorOffset) * colWidth + 2
                let width = max(16, CGFloat(span.columnSpan) * colWidth - 4)
                let y: CGFloat = allDayVerticalInset + CGFloat(span.lane) * laneStride
                let frame = CGRect(x: x, y: y, width: width, height: allDayPillHeight)
                let isPast: Bool
                switch span.payload {
                case .calendarEvent:
                    isPast = false
                case .courseEvent(let item):
                    isPast = item.event.effectiveEndDate < now && !item.event.needsAttention(at: now)
                }

                if let existing = mountedAllDayPills[span.id] {
                    existing.layer.frame = frame
                    let needsReconfigure = existing.span != span
                        || existing.absoluteDayStartOffset != absStartOffset
                        || existing.isPastDimmed != isPast
                        || abs(existing.frame.width - frame.width) > 0.25
                        || existing.titleKey == nil
                    if needsReconfigure {
                        let newTitleKey = configureAllDayPillLayer(
                            existing.layer,
                            span: span,
                            frame: frame,
                            isPastDimmed: isPast,
                            isHovered: hoveredAllDayPillID == span.id,
                            existingTitleKey: existing.titleKey,
                            scale: scale,
                            isDark: isDark,
                            appearance: appearance
                        )
                        mountedAllDayPills[span.id] = MountedAllDayPillEntry(
                            layer: existing.layer,
                            frame: frame,
                            span: span,
                            absoluteDayStartOffset: absStartOffset,
                            isPastDimmed: isPast,
                            titleKey: newTitleKey
                        )
                    } else {
                        let originX = stickyTitleOriginX(
                            forFrame: frame,
                            continuesBefore: span.continuesBefore,
                            titleWidth: existing.layer.titleWidth
                        )
                        existing.layer.updateTitleOriginX(originX)
                        if existing.frame != frame {
                            var updated = existing
                            updated.frame = frame
                            mountedAllDayPills[span.id] = updated
                        }
                    }
                } else {
                    let pillLayer = dequeueAllDayPillLayer()
                    pillLayer.frame = frame
                    let newTitleKey = configureAllDayPillLayer(
                        pillLayer,
                        span: span,
                        frame: frame,
                        isPastDimmed: isPast,
                        isHovered: hoveredAllDayPillID == span.id,
                        existingTitleKey: nil,
                        scale: scale,
                        isDark: isDark,
                        appearance: appearance
                    )
                    mountedAllDayPills[span.id] = MountedAllDayPillEntry(
                        layer: pillLayer,
                        frame: frame,
                        span: span,
                        absoluteDayStartOffset: absStartOffset,
                        isPastDimmed: isPast,
                        titleKey: newTitleKey
                    )
                }
            }

            var staleSpanIDs: [String] = []
            for id in mountedAllDayPills.keys where !activeSpanIDs.contains(id) {
                staleSpanIDs.append(id)
            }
            for id in staleSpanIDs {
                if let entry = mountedAllDayPills.removeValue(forKey: id) {
                    if hoveredAllDayPillID == id {
                        hoveredAllDayPillID = nil
                    }
                    recycleAllDayPillLayer(entry.layer)
                }
            }

            var activeOverflowOffsets: Set<Int> = []
            if hasOverflow {
                let overflowSpans = spans.filter { $0.lane >= directlyRenderedLanes }
                let groupedByStart = Dictionary(grouping: overflowSpans, by: \.startOffset)
                for (localStart, items) in groupedByStart {
                    let absOffset = range.lowerBound + localStart
                    activeOverflowOffsets.insert(absOffset)
                    let calItems = items.compactMap { span -> CalendarAllDayEvent? in
                        if case .calendarEvent(let e) = span.payload { return e }; return nil
                    }
                    let courseItems = items.compactMap { span -> AcademicEventWithCourse? in
                        if case .courseEvent(let e) = span.payload { return e }; return nil
                    }
                    let total = calItems.count + courseItems.count
                    let title = language.pick("+\(total) thêm", "+\(total) more")
                    let x = CGFloat(absOffset - cardsTrackAnchorOffset) * colWidth + 2
                    let frame = CGRect(
                        x: x,
                        y: allDayVerticalInset + CGFloat(maxVisibleLanes - 1) * laneStride,
                        width: max(20, colWidth - 4),
                        height: allDayPillHeight
                    )
                    if let existing = mountedAllDayOverflows[absOffset] {
                        existing.layer.frame = frame
                        if existing.calendarEvents != calItems
                            || existing.courseEvents != courseItems
                            || existing.title != title
                            || abs(existing.frame.width - frame.width) > 0.25 {
                            let rendered = MacCardAssetCache.renderAllDayOverflowImage(
                                title: title,
                                size: frame.size,
                                scale: scale,
                                isDark: isDark,
                                appearance: appearance
                            )
                            existing.layer.contentsScale = scale
                            existing.layer.contents = rendered.image
                            mountedAllDayOverflows[absOffset] = MountedAllDayOverflowEntry(
                                layer: existing.layer,
                                frame: frame,
                                absoluteOffset: absOffset,
                                calendarEvents: calItems,
                                courseEvents: courseItems,
                                title: title
                            )
                        } else if existing.frame != frame {
                            var updated = existing
                            updated.frame = frame
                            mountedAllDayOverflows[absOffset] = updated
                        }
                    } else {
                        let overflowLayer = dequeueAllDayOverflowLayer()
                        overflowLayer.frame = frame
                        let rendered = MacCardAssetCache.renderAllDayOverflowImage(
                            title: title,
                            size: frame.size,
                            scale: scale,
                            isDark: isDark,
                            appearance: appearance
                        )
                        overflowLayer.contentsScale = scale
                        overflowLayer.contents = rendered.image
                        mountedAllDayOverflows[absOffset] = MountedAllDayOverflowEntry(
                            layer: overflowLayer,
                            frame: frame,
                            absoluteOffset: absOffset,
                            calendarEvents: calItems,
                            courseEvents: courseItems,
                            title: title
                        )
                    }
                }
            }

            var staleOverflowOffsets: [Int] = []
            for offset in mountedAllDayOverflows.keys where !activeOverflowOffsets.contains(offset) {
                staleOverflowOffsets.append(offset)
            }
            for offset in staleOverflowOffsets {
                if let entry = mountedAllDayOverflows.removeValue(forKey: offset) {
                    recycleAllDayOverflowLayer(entry.layer)
                }
            }

            CATransaction.commit()
        }

        if targetHeightChanged {
            targetAllDayHeight = desiredTargetHeight
            if !didInitialAutoScroll || bounds.width <= 0 || bounds.height <= 0 || abs(desiredTargetHeight - activeHeight) < 0.5 {
                allDayHeightAnimation = nil
                allDayClipView.suppressTrackingRebuild = false
                if bounds.width > 0 && bounds.height > 0 {
                    applyAllDayHeightLayout(desiredTargetHeight)
                } else {
                    currentAllDayHeight = desiredTargetHeight
                }
            } else {
                allDayClipView.suppressTrackingRebuild = true
                allDayHeightAnimation = (start: activeHeight, target: desiredTargetHeight, time: CACurrentMediaTime())
                ensureAuxiliaryDisplayLink()
            }
        }
    }

    private func rerenderMountedAllDay() {
        let scale = currentBackingScale
        let isDark = isDarkAppearance
        let appearance = effectiveAppearance
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (id, entry) in mountedAllDayPills {
            let newTitleKey = configureAllDayPillLayer(
                entry.layer,
                span: entry.span,
                frame: entry.frame,
                isPastDimmed: entry.isPastDimmed,
                isHovered: hoveredAllDayPillID == id,
                existingTitleKey: nil,
                scale: scale,
                isDark: isDark,
                appearance: appearance
            )
            var updated = entry
            updated.titleKey = newTitleKey
            mountedAllDayPills[id] = updated
        }
        for entry in mountedAllDayOverflows.values {
            let rendered = MacCardAssetCache.renderAllDayOverflowImage(
                title: entry.title,
                size: entry.frame.size,
                scale: scale,
                isDark: isDark,
                appearance: appearance
            )
            entry.layer.contentsScale = scale
            entry.layer.contents = rendered.image
        }
        CATransaction.commit()
    }

    private func hitAllDayPill(at trackPoint: NSPoint) -> MountedAllDayPillEntry? {
        for entry in mountedAllDayPills.values where entry.frame.contains(trackPoint) {
            return entry
        }
        return nil
    }

    private func hitAllDayOverflow(at trackPoint: NSPoint) -> MountedAllDayOverflowEntry? {
        for entry in mountedAllDayOverflows.values where entry.frame.contains(trackPoint) {
            return entry
        }
        return nil
    }

    private func hasAllDayInteractiveView(at trackPoint: NSPoint) -> Bool {
        hitAllDayPill(at: trackPoint) != nil || hitAllDayOverflow(at: trackPoint) != nil
    }

    private func handleAllDaySingleClick(at clipPoint: NSPoint) {
        guard horizontalMotionState == .idle else { return }
        let trackPoint = trackPoint(fromAllDayClipPoint: clipPoint)
        if let pill = hitAllDayPill(at: trackPoint) {
            presentAllDayPillPopover(pill, atClipPoint: clipPoint)
            return
        }
        if let overflow = hitAllDayOverflow(at: trackPoint) {
            presentAllDayOverflowMenu(for: overflow, atClipPoint: clipPoint)
            return
        }
        dismissActivePopover(clearDraft: true)
    }

    private func handleAllDayDoubleClick(at clipPoint: NSPoint) {
        guard horizontalMotionState == .idle else { return }
        let trackPoint = trackPoint(fromAllDayClipPoint: clipPoint)
        guard !hasAllDayInteractiveView(at: trackPoint) else { return }
        let dayOffset = cardsTrackAnchorOffset + Int(floor(trackPoint.x / max(1, dayWidth)))
        let day = date(forDayOffset: dayOffset)
        let colX = CGFloat(dayOffset - cardsTrackAnchorOffset) * dayWidth + currentTrackX
        let anchorRect = NSRect(
            x: colX,
            y: 0,
            width: dayWidth,
            height: max(minAllDayHeight, currentAllDayHeight)
        )
        presentAllDayPopover(for: .createAllDay(startDate: day, endDate: day), anchorRectInAllDayClip: anchorRect)
    }

    private func presentAllDayPillPopover(_ entry: MountedAllDayPillEntry, atClipPoint clipPoint: NSPoint? = nil) {
        let pillRectInClip = entry.frame.offsetBy(dx: currentTrackX, dy: 0)
        let anchorRect: NSRect
        if let clipPoint {
            let trackPt = trackPoint(fromAllDayClipPoint: clipPoint)
            let dayOffset = cardsTrackAnchorOffset + Int(floor(trackPt.x / max(1, dayWidth)))
            let colX = CGFloat(dayOffset - cardsTrackAnchorOffset) * dayWidth + currentTrackX
            let colRect = NSRect(x: colX, y: pillRectInClip.minY, width: dayWidth, height: pillRectInClip.height)
            let intersected = pillRectInClip.intersection(colRect)
            anchorRect = (intersected.isNull || intersected.isEmpty) ? pillRectInClip : intersected
        } else {
            anchorRect = pillRectInClip
        }
        switch entry.span.payload {
        case .calendarEvent(let calEvent):
            presentAllDayPopover(for: .editAllDay(calEvent), anchorRectInAllDayClip: anchorRect)
        case .courseEvent(let item):
            presentAllDayPopover(for: .edit(item), anchorRectInAllDayClip: anchorRect)
        }
    }

    private func presentAllDayOverflowMenu(for entry: MountedAllDayOverflowEntry, atClipPoint clipPoint: NSPoint? = nil) {
        let menu = NSMenu()
        let anchorRectInClip = entry.frame.offsetBy(dx: currentTrackX, dy: 0)
        for calEvent in entry.calendarEvents {
            let item = NSMenuItem(title: calEvent.title, action: #selector(handleAllDayOverflowMenuItem(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = AllDayOverflowMenuPayload(calendarEvent: calEvent, courseEvent: nil, anchorFrameInClip: anchorRectInClip)
            menu.addItem(item)
        }
        if !entry.calendarEvents.isEmpty && !entry.courseEvents.isEmpty {
            menu.addItem(.separator())
        }
        for courseEvent in entry.courseEvents {
            let item = NSMenuItem(title: courseEvent.event.title, action: #selector(handleAllDayOverflowMenuItem(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = AllDayOverflowMenuPayload(calendarEvent: nil, courseEvent: courseEvent, anchorFrameInClip: anchorRectInClip)
            menu.addItem(item)
        }
        let point = clipPoint ?? NSPoint(x: anchorRectInClip.minX, y: anchorRectInClip.maxY + 2)
        menu.popUp(positioning: nil, at: point, in: allDayClipView)
    }

    @objc private func handleAllDayOverflowMenuItem(_ sender: NSMenuItem) {
        guard let payload = sender.representedObject as? AllDayOverflowMenuPayload else { return }
        if let calEvent = payload.calendarEvent {
            presentAllDayPopover(for: .editAllDay(calEvent), anchorRectInAllDayClip: payload.anchorFrameInClip)
        } else if let courseEvent = payload.courseEvent {
            presentAllDayPopover(for: .edit(courseEvent), anchorRectInAllDayClip: payload.anchorFrameInClip)
        }
    }

    @objc private func handleAllDayPan(_ recognizer: NSPanGestureRecognizer) {
        let trackPoint = trackPoint(fromAllDayClipPoint: recognizer.location(in: allDayClipView))
        let currentOffset = cardsTrackAnchorOffset + Int(floor(trackPoint.x / max(1, dayWidth)))
        switch recognizer.state {
        case .began:
            guard !hasAllDayInteractiveView(at: trackPoint) else {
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
                let x = CGFloat(lower - cardsTrackAnchorOffset) * dayWidth + currentTrackX
                let width = CGFloat(upper - lower + 1) * dayWidth
                let anchorRect = NSRect(x: x, y: 0, width: width, height: max(minAllDayHeight, currentAllDayHeight))
                presentAllDayPopover(for: .createAllDay(startDate: startDay, endDate: endDay), anchorRectInAllDayClip: anchorRect)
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
        let x = CGFloat(lower - cardsTrackAnchorOffset) * dayWidth + currentTrackX + 2
        let width = max(16, CGFloat(upper - lower + 1) * dayWidth - 4)
        allDayDraftPreview.frame = NSRect(
            x: x,
            y: allDayVerticalInset,
            width: width,
            height: max(allDayPillHeight, currentAllDayHeight - allDayVerticalInset * 2)
        )
        allDayDraftPreview.isHidden = false
    }

    // MARK: - Rolling Frame-Budgeted Hydration

    private func stopHydrationDisplayLink() {
        hydrationDisplayLink?.invalidate()
        hydrationDisplayLink = nil
        hydrationDisplayLinkProxy = nil
    }

    private func ensureHydrationDisplayLink() {
        guard hydrationDisplayLink == nil, !horizontalGlideActive, window != nil else { return }
        let proxy = HydrationDisplayLinkProxy(owner: self)
        hydrationDisplayLinkProxy = proxy
        let link = gridCanvasView.displayLink(target: proxy, selector: #selector(HydrationDisplayLinkProxy.tick(_:)))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
        hydrationDisplayLink = link
        link.add(to: .main, forMode: .common)
    }

    fileprivate func advanceHydrationDisplayLink() {
        if horizontalGlideActive {
            stopHydrationDisplayLink()
            return
        }
        let visible = visibleDayRange
        let keepRange = (visible.lowerBound - cardMountOverscan)..<(visible.upperBound + cardMountOverscan)
        pruneCardsOutside(keepRange)

        let isActive = horizontalMotionState != .idle
        let allowHeightSettle = !isActive && needsAllDayHeightSettlement
        drainRollingHydration(
            budgetSeconds: isActive ? activeScrollHydrationBudgetSeconds : idleHydrationBudgetSeconds,
            maxCards: isActive ? activeScrollMaxCardsPerFrame : idleHydrationMaxCardsPerFrame,
            maxUncachedRenders: isActive ? activeScrollMaxUncachedRendersPerFrame : idleHydrationMaxCardsPerFrame,
            allowAllDayHeightChange: allowHeightSettle
        )

        if !allDayHydratedRangeContains(visible) {
            rebuildAllDayStrip(for: allDayTargetRange(for: visible), allowHeightChange: allowHeightSettle)
        }

        if !rollingHydrator.hasPendingWork {
            if horizontalMotionState == .idle {
                if pendingIdlePrefetch {
                    pendingIdlePrefetch = false
                    let prefetchRange = (visible.lowerBound - prefetchOverscan)..<(visible.upperBound + prefetchOverscan)
                    rollingHydrator.enqueueRange(prefetchRange)
                    drainRollingHydration(
                        budgetSeconds: idleHydrationBudgetSeconds,
                        maxCards: idleHydrationMaxCardsPerFrame,
                        maxUncachedRenders: idleHydrationMaxCardsPerFrame,
                        allowAllDayHeightChange: true
                    )
                }
                if needsAllDayHeightSettlement || !allDayHydratedRangeContains(visible) {
                    needsAllDayHeightSettlement = false
                    rebuildAllDayStrip(for: allDayTargetRange(for: visible), allowHeightChange: true)
                }
                if !rollingHydrator.hasPendingWork && prewarmCardPoolBatchIfNeeded() {
                    return
                }
            }
            if !rollingHydrator.hasPendingWork {
                stopHydrationDisplayLink()
            }
        }
    }

    private func cancelHydration() {
        pendingIdlePrefetch = false
        needsAllDayHeightSettlement = false
        stopHydrationDisplayLink()
    }

    private func scheduleRollingHydrationOnIdle() {
        let visible = visibleDayRange
        let keepRange = (visible.lowerBound - cardMountOverscan)..<(visible.upperBound + cardMountOverscan)
        pruneCardsOutside(keepRange)
        needsAllDayHeightSettlement = false
        rebuildAllDayStrip(for: allDayTargetRange(for: visible), allowHeightChange: true)
        rollingHydrator.enqueueViewport(visible, direction: 1, lookahead: 2)
        pendingIdlePrefetch = true
        drainRollingHydration(
            budgetSeconds: idleHydrationBudgetSeconds,
            maxCards: idleHydrationMaxCardsPerFrame,
            maxUncachedRenders: idleHydrationMaxCardsPerFrame,
            allowAllDayHeightChange: false
        )

        if rollingHydrator.hasPendingWork || !allDayHydratedRangeContains(visible) {
            ensureHydrationDisplayLink()
        } else {
            let prefetchRange = (visible.lowerBound - prefetchOverscan)..<(visible.upperBound + prefetchOverscan)
            rollingHydrator.enqueueRange(prefetchRange)
            drainRollingHydration(
                budgetSeconds: idleHydrationBudgetSeconds,
                maxCards: idleHydrationMaxCardsPerFrame,
                maxUncachedRenders: idleHydrationMaxCardsPerFrame,
                allowAllDayHeightChange: true
            )
            if rollingHydrator.hasPendingWork {
                ensureHydrationDisplayLink()
            } else {
                pendingIdlePrefetch = false
                needsAllDayHeightSettlement = false
                rebuildAllDayStrip(for: allDayTargetRange(for: visible), allowHeightChange: true)
                if (reusableCardLayers.count + mountedCards.count) < prewarmTargetPoolSize {
                    ensureHydrationDisplayLink()
                } else {
                    stopHydrationDisplayLink()
                }
            }
        }
    }

    private func hydrateVisibleAndPrefetch(updateAllDay: Bool) {
        cancelHydration()
        let visible = visibleDayRange
        let keepRange = (visible.lowerBound - cardMountOverscan)..<(visible.upperBound + cardMountOverscan)
        pruneCardsOutside(keepRange)
        rollingHydrator.enqueueViewport(visible, direction: 1, lookahead: 2)
        let prefetchRange = (visible.lowerBound - prefetchOverscan)..<(visible.upperBound + prefetchOverscan)
        rollingHydrator.enqueueRange(prefetchRange)
        drainRollingHydration(
            budgetSeconds: 0.008,
            maxCards: 32,
            maxUncachedRenders: 32,
            allowAllDayHeightChange: updateAllDay
        )
        if updateAllDay {
            rebuildAllDayStrip(for: allDayTargetRange(for: visible), allowHeightChange: true)
        }
        if rollingHydrator.hasPendingWork || (reusableCardLayers.count + mountedCards.count) < prewarmTargetPoolSize {
            pendingIdlePrefetch = true
            needsAllDayHeightSettlement = updateAllDay
            ensureHydrationDisplayLink()
        }
    }

    private func recycleCardLayer(_ layer: MacTimelineCardLayer, blockID: ScheduleTimelineBlock.ID) {
        if hoveredCardID == blockID {
            hoveredCardID = nil
        }
        if hoveredResizeCardID == blockID {
            hoveredResizeCardID = nil
            resizeIndicatorLayer.isHidden = true
            NSCursor.arrow.set()
        }
        layer.isHidden = true
        layer.textLayer.contents = nil
        layer.opacity = 1.0
        if reusableCardLayers.count < maxReusableCardPool {
            reusableCardLayers.append(layer)
        } else {
            layer.removeFromSuperlayer()
        }
    }

    private func clearMountedCards() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (id, entry) in mountedCards {
            if activeCardDrag?.blockID == id { continue }
            recycleCardLayer(entry.layer, blockID: id)
        }
        rollingHydrator.reset()
        if let dragID = activeCardDrag?.blockID, let kept = mountedCards[dragID] {
            mountedCards = [dragID: kept]
            mountedCardOrder = [dragID]
            rollingHydrator.recordProgress(offset: kept.dayOffset, nextBlockIndex: 1, totalBlocks: 1)
        } else {
            mountedCards.removeAll(keepingCapacity: true)
            mountedCardOrder.removeAll(keepingCapacity: true)
        }
        CATransaction.commit()
    }

    private func createPooledCardLayer() -> MacTimelineCardLayer {
        let cardLayer = MacTimelineCardLayer()
        cardsTrackLayer.addSublayer(cardLayer)
        return cardLayer
    }

    private func prewarmCardPoolBatchIfNeeded(limit: Int = 6) -> Bool {
        let currentTotal = reusableCardLayers.count + mountedCards.count
        guard currentTotal < prewarmTargetPoolSize else { return false }
        let needed = min(limit, prewarmTargetPoolSize - currentTotal)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for _ in 0..<needed {
            let cardLayer = createPooledCardLayer()
            cardLayer.isHidden = true
            reusableCardLayers.append(cardLayer)
        }
        CATransaction.commit()
        return (reusableCardLayers.count + mountedCards.count) < prewarmTargetPoolSize
    }

    private func dequeueCardLayer() -> MacTimelineCardLayer {
        if let reused = reusableCardLayers.popLast() {
            reused.isHidden = false
            reused.opacity = 1.0
            return reused
        }
        return createPooledCardLayer()
    }

    private func pruneCardsOutside(_ keepRange: Range<Int>) {
        var protectedOffsets: Set<Int> = []
        if let drag = activeCardDrag {
            protectedOffsets.insert(drag.originalDayOffset)
        }
        let evictedOffsets = rollingHydrator.prune(keeping: keepRange, protectedOffsets: protectedOffsets)
        guard !evictedOffsets.isEmpty || mountedCards.values.contains(where: { !keepRange.contains($0.dayOffset) && activeCardDrag?.blockID != $0.block.id }) else {
            return
        }
        var removedIDs: Set<ScheduleTimelineBlock.ID> = []
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (id, entry) in mountedCards where !keepRange.contains(entry.dayOffset) && activeCardDrag?.blockID != id {
            recycleCardLayer(entry.layer, blockID: id)
            removedIDs.insert(id)
        }
        CATransaction.commit()
        for id in removedIDs {
            mountedCards.removeValue(forKey: id)
        }
        if !removedIDs.isEmpty {
            mountedCardOrder.removeAll { removedIDs.contains($0) }
        }
    }

    private func enqueueVisibleForActiveScroll(direction: Int) {
        let visible = visibleDayRange
        let keepRange = (visible.lowerBound - cardMountOverscan)..<(visible.upperBound + cardMountOverscan)
        pruneCardsOutside(keepRange)
        rollingHydrator.enqueueViewport(visible, direction: direction, lookahead: 2)
        if rollingHydrator.hasPendingWork || !allDayHydratedRangeContains(visible) {
            ensureHydrationDisplayLink()
        }
    }

    private func catchUpCardsDuringMotion(direction: Int) {
        let visible = visibleDayRange
        let keepRange = (visible.lowerBound - cardMountOverscan)..<(visible.upperBound + cardMountOverscan)
        pruneCardsOutside(keepRange)
        rollingHydrator.enqueueViewport(visible, direction: direction, lookahead: 2)
        drainRollingHydration(
            budgetSeconds: activeScrollHydrationBudgetSeconds,
            maxCards: activeScrollMaxCardsPerFrame,
            maxUncachedRenders: activeScrollMaxUncachedRendersPerFrame,
            allowAllDayHeightChange: false
        )

        if !allDayHydratedRangeContains(visible) {
            rebuildAllDayStrip(for: allDayTargetRange(for: visible), allowHeightChange: false)
        }
    }

    private func drainRollingHydration(
        budgetSeconds: CFTimeInterval,
        maxCards: Int,
        maxUncachedRenders: Int,
        allowAllDayHeightChange: Bool
    ) {
        guard rollingHydrator.hasPendingWork else { return }
        let deadline = CACurrentMediaTime() + budgetSeconds
        let now = Date()
        let scale = currentBackingScale
        let isDark = isDarkAppearance
        let appearance = effectiveAppearance
        var mountedCount = 0
        var uncachedRenders = 0
        var didStopByLimit = false

        CATransaction.begin()
        CATransaction.setDisableActions(true)

        while (!didStopByLimit && (mountedCount == 0 || (mountedCount < maxCards && uncachedRenders < maxUncachedRenders && CACurrentMediaTime() < deadline))),
              let item = rollingHydrator.nextWorkItem() {
            let column = cachedColumn(forDayOffset: item.offset)
            let blocks = column.blocks
            let total = blocks.count
            var idx = item.startBlockIndex

            if idx >= total {
                rollingHydrator.recordProgress(offset: item.offset, nextBlockIndex: total, totalBlocks: total)
                continue
            }

            while idx < total {
                if mountedCount >= maxCards || (mountedCount > 0 && (uncachedRenders >= maxUncachedRenders || CACurrentMediaTime() >= deadline)) {
                    didStopByLimit = true
                    break
                }
                let block = blocks[idx]
                let frame = frameForBlock(block, dayOffset: item.offset)
                let canResize = !block.isPointInTime && block.event.event.endDate != nil && segmentFlags(for: block).isEndSegment
                let isPast = block.event.event.effectiveEndDate < now && !block.event.event.needsAttention(at: now)
                let isHovered = hoveredCardID == block.id
                let kindColor = MacCardAssetCache.kindNSColor(for: block.event.event.kind)
                let resolvedColors = MacCardAssetCache.colors(
                    for: block.event.event.kind,
                    kindColor: kindColor,
                    isDark: isDark,
                    isPastDimmed: isPast,
                    isHovered: isHovered,
                    appearance: appearance
                )
                let rendered = MacCardAssetCache.renderCardTextImage(
                    block: block,
                    width: frame.width,
                    blockHeight: frame.height,
                    scale: scale,
                    calendar: calendar,
                    isDark: isDark,
                    appearance: appearance
                )
                if !rendered.wasCacheHit {
                    uncachedRenders += 1
                }

                if let existing = mountedCards[block.id] {
                    existing.layer.frame = frame
                    existing.layer.updateSize(frame.size)
                    existing.layer.applyChrome(colors: resolvedColors, isPastDimmed: isPast, isHovered: isHovered)
                    existing.layer.applyTextBitmap(rendered.bitmap, scale: scale)
                    mountedCards[block.id] = MountedCardEntry(
                        layer: existing.layer,
                        frame: frame,
                        dayOffset: item.offset,
                        block: block,
                        canResize: canResize,
                        isPastDimmed: isPast,
                        metricsKey: rendered.metricsKey
                    )
                } else {
                    let cardLayer = dequeueCardLayer()
                    cardLayer.frame = frame
                    cardLayer.updateSize(frame.size)
                    cardLayer.applyChrome(colors: resolvedColors, isPastDimmed: isPast, isHovered: isHovered)
                    cardLayer.applyTextBitmap(rendered.bitmap, scale: scale)
                    cardLayer.opacity = activeCardDrag?.blockID == block.id ? 0.35 : 1.0
                    mountedCards[block.id] = MountedCardEntry(
                        layer: cardLayer,
                        frame: frame,
                        dayOffset: item.offset,
                        block: block,
                        canResize: canResize,
                        isPastDimmed: isPast,
                        metricsKey: rendered.metricsKey
                    )
                    mountedCardOrder.append(block.id)
                }
                idx += 1
                mountedCount += 1
            }

            rollingHydrator.recordProgress(offset: item.offset, nextBlockIndex: idx, totalBlocks: total)
            if idx < total {
                break
            }
        }

        CATransaction.commit()

        if mountedCount > 0 {
            updateDraftPreviewFrame()
        }
        if allowAllDayHeightChange && !rollingHydrator.hasPendingWork {
            rebuildAllDayStrip(for: allDayTargetRange(for: visibleDayRange), allowHeightChange: true)
        }
    }

    private func rerenderMountedCards() {
        let scale = currentBackingScale
        let isDark = isDarkAppearance
        let appearance = effectiveAppearance
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (id, entry) in mountedCards {
            let isHovered = hoveredCardID == id
            let kindColor = MacCardAssetCache.kindNSColor(for: entry.block.event.event.kind)
            let resolvedColors = MacCardAssetCache.colors(
                for: entry.block.event.event.kind,
                kindColor: kindColor,
                isDark: isDark,
                isPastDimmed: entry.isPastDimmed,
                isHovered: isHovered,
                appearance: appearance
            )
            let rendered = MacCardAssetCache.renderCardTextImage(
                block: entry.block,
                width: entry.frame.width,
                blockHeight: entry.frame.height,
                scale: scale,
                calendar: calendar,
                isDark: isDark,
                appearance: appearance
            )
            entry.layer.applyChrome(colors: resolvedColors, isPastDimmed: entry.isPastDimmed, isHovered: isHovered)
            entry.layer.applyTextBitmap(rendered.bitmap, scale: scale)
            if rendered.metricsKey != entry.metricsKey {
                mountedCards[id] = MountedCardEntry(
                    layer: entry.layer,
                    frame: entry.frame,
                    dayOffset: entry.dayOffset,
                    block: entry.block,
                    canResize: entry.canResize,
                    isPastDimmed: entry.isPastDimmed,
                    metricsKey: rendered.metricsKey
                )
            }
        }
        CATransaction.commit()
    }

    private func rerenderSingleCard(id: ScheduleTimelineBlock.ID, isHovered: Bool) {
        guard let entry = mountedCards[id] else { return }
        let kindColor = MacCardAssetCache.kindNSColor(for: entry.block.event.event.kind)
        let resolvedColors = MacCardAssetCache.colors(
            for: entry.block.event.event.kind,
            kindColor: kindColor,
            isDark: isDarkAppearance,
            isPastDimmed: entry.isPastDimmed,
            isHovered: isHovered,
            appearance: effectiveAppearance
        )
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        entry.layer.applyChrome(colors: resolvedColors, isPastDimmed: entry.isPastDimmed, isHovered: isHovered)
        CATransaction.commit()
    }

    private func hitCardEntry(at trackPoint: NSPoint) -> MountedCardEntry? {
        for id in mountedCardOrder.reversed() {
            guard let entry = mountedCards[id], entry.frame.contains(trackPoint) else { continue }
            return entry
        }
        return nil
    }

    private func trackPoint(fromCardsLayerPoint layerPoint: NSPoint) -> NSPoint {
        NSPoint(x: layerPoint.x - currentTrackX, y: layerPoint.y)
    }

    private func trackPoint(fromAllDayClipPoint clipPoint: NSPoint) -> NSPoint {
        NSPoint(x: clipPoint.x - currentTrackX, y: clipPoint.y)
    }

    private func clearCardHoverStates() {
        if let prevID = hoveredCardID {
            hoveredCardID = nil
            rerenderSingleCard(id: prevID, isHovered: false)
        }
        if hoveredResizeCardID != nil {
            hoveredResizeCardID = nil
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            resizeIndicatorLayer.isHidden = true
            CATransaction.commit()
            NSCursor.arrow.set()
        }
    }

    private func clearAllDayHoverState() {
        guard let prevID = hoveredAllDayPillID else { return }
        hoveredAllDayPillID = nil
        if let entry = mountedAllDayPills[prevID] {
            let colors = MacCardAssetCache.allDayPillColors(
                for: entry.span,
                isDark: isDarkAppearance,
                isPastDimmed: entry.isPastDimmed,
                isHovered: false,
                appearance: effectiveAppearance
            )
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            entry.layer.applyChrome(colors: colors)
            CATransaction.commit()
        }
    }

    private func clearAllHoverStates() {
        clearCardHoverStates()
        clearAllDayHoverState()
    }

    private func updateCardHover(atTrackPoint trackPoint: NSPoint) {
        let hitEntry = hitCardEntry(at: trackPoint)
        let nextID = hitEntry?.block.id

        if hoveredCardID != nextID {
            let oldID = hoveredCardID
            hoveredCardID = nextID
            if let oldID {
                rerenderSingleCard(id: oldID, isHovered: false)
            }
            if let nextID {
                rerenderSingleCard(id: nextID, isHovered: true)
            }
        }

        var nextResizeID: ScheduleTimelineBlock.ID?
        if let hitEntry, hitEntry.canResize, hitEntry.frame.height >= 16 {
            let localY = trackPoint.y - hitEntry.frame.minY
            if localY >= hitEntry.frame.height - 6 {
                nextResizeID = hitEntry.block.id
            }
        }

        if hoveredResizeCardID != nextResizeID {
            hoveredResizeCardID = nextResizeID
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            if let nextResizeID, let entry = mountedCards[nextResizeID] {
                let width = min(24, max(10, entry.frame.width - 16))
                resizeIndicatorLayer.frame = CGRect(
                    x: entry.frame.minX + (entry.frame.width - width) * 0.5,
                    y: entry.frame.maxY - 4.5,
                    width: width,
                    height: 2.5
                )
                resizeIndicatorLayer.backgroundColor = MacCardAssetCache.kindNSColor(for: entry.block.event.event.kind)
                    .withAlphaComponent(0.85).cgColor
                resizeIndicatorLayer.isHidden = false
                NSCursor.resizeUpDown.set()
            } else {
                resizeIndicatorLayer.isHidden = true
                NSCursor.arrow.set()
            }
            CATransaction.commit()
        }
    }

    private func handleCardsPointerMoved(at layerPoint: NSPoint) {
        guard horizontalMotionState == .idle, activeCardDrag == nil else {
            clearCardHoverStates()
            return
        }
        updateCardHover(atTrackPoint: trackPoint(fromCardsLayerPoint: layerPoint))
    }

    private func cardsTooltip(at layerPoint: NSPoint) -> String? {
        guard horizontalMotionState == .idle, activeCardDrag == nil else { return nil }
        let trackPt = trackPoint(fromCardsLayerPoint: layerPoint)
        guard let hit = hitCardEntry(at: trackPt) else { return nil }
        return MacCardAssetCache.cardTooltipText(block: hit.block, language: language, calendar: calendar)
    }

    private func handleAllDayPointerMoved(at clipPoint: NSPoint) {
        guard horizontalMotionState == .idle, activeCardDrag == nil else {
            clearAllDayHoverState()
            return
        }
        let trackPt = trackPoint(fromAllDayClipPoint: clipPoint)
        let hitEntry = hitAllDayPill(at: trackPt)
        let nextID = hitEntry?.span.id

        if hoveredAllDayPillID != nextID {
            let oldID = hoveredAllDayPillID
            hoveredAllDayPillID = nextID
            let isDark = isDarkAppearance
            let appearance = effectiveAppearance
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            if let oldID, let oldEntry = mountedAllDayPills[oldID] {
                let colors = MacCardAssetCache.allDayPillColors(
                    for: oldEntry.span,
                    isDark: isDark,
                    isPastDimmed: oldEntry.isPastDimmed,
                    isHovered: false,
                    appearance: appearance
                )
                oldEntry.layer.applyChrome(colors: colors)
            }
            if let nextID, let newEntry = mountedAllDayPills[nextID] {
                let colors = MacCardAssetCache.allDayPillColors(
                    for: newEntry.span,
                    isDark: isDark,
                    isPastDimmed: newEntry.isPastDimmed,
                    isHovered: true,
                    appearance: appearance
                )
                newEntry.layer.applyChrome(colors: colors)
            }
            CATransaction.commit()
        }
    }

    private func allDayTooltip(at clipPoint: NSPoint) -> String? {
        guard horizontalMotionState == .idle, activeCardDrag == nil else { return nil }
        let trackPt = trackPoint(fromAllDayClipPoint: clipPoint)
        guard let pill = hitAllDayPill(at: trackPt) else { return nil }
        switch pill.span.payload {
        case .calendarEvent(let calEvent):
            return calEvent.isHoliday ? "\(calEvent.title)\n(Ngày nghỉ lễ / Tết)" : calEvent.title
        case .courseEvent(let item):
            return item.event.title
        }
    }

    private func allDayContextMenu(at clipPoint: NSPoint) -> NSMenu? {
        guard horizontalMotionState == .idle, activeCardDrag == nil else { return nil }
        let trackPt = trackPoint(fromAllDayClipPoint: clipPoint)
        guard let pill = hitAllDayPill(at: trackPt),
              case .courseEvent(let item) = pill.span.payload else { return nil }
        return nativeContextMenuProvider(item)
    }

    private func visibleHeaderAccessibleElements() -> [Any] {
        guard horizontalMotionState == .idle else { return [] }
        let clipBounds = headerClipView.bounds
        guard clipBounds.width > 0 else { return [] }
        var result: [MacTimelineAccessibleElement] = []
        for offset in headerLayerPool.keys.sorted() {
            guard let entry = headerLayerPool[offset] else { continue }
            let frameInParent = entry.frame.offsetBy(dx: currentTrackX, dy: 0)
            guard frameInParent.maxX > 0 && frameInParent.minX < clipBounds.width else { continue }
            let el = MacTimelineAccessibleElement()
            el.configure(
                parentView: headerClipView,
                role: .staticText,
                frameInParent: frameInParent,
                label: "\(entry.weekdayText) \(entry.dayNumberText)"
            )
            result.append(el)
        }
        return result
    }

    private func visibleAllDayAccessibleElements() -> [Any] {
        guard horizontalMotionState == .idle else { return [] }
        let clipBounds = allDayClipView.bounds
        guard clipBounds.width > 0 else { return [] }
        var result: [MacTimelineAccessibleElement] = []
        for entry in mountedAllDayPills.values {
            let frameInParent = entry.frame.offsetBy(dx: currentTrackX, dy: 0)
            guard frameInParent.maxX > 0 && frameInParent.minX < clipBounds.width else { continue }
            let label: String
            switch entry.span.payload {
            case .calendarEvent(let calEvent):
                label = calEvent.title
            case .courseEvent(let item):
                label = "\(item.displayCourseTag), \(item.event.title)"
            }
            let el = MacTimelineAccessibleElement()
            el.configure(
                parentView: allDayClipView,
                role: .button,
                frameInParent: frameInParent,
                label: label,
                pressHandler: { [weak self] in
                    guard let self else { return false }
                    self.presentAllDayPillPopover(entry)
                    return true
                }
            )
            result.append(el)
        }
        for entry in mountedAllDayOverflows.values {
            let frameInParent = entry.frame.offsetBy(dx: currentTrackX, dy: 0)
            guard frameInParent.maxX > 0 && frameInParent.minX < clipBounds.width else { continue }
            let total = entry.calendarEvents.count + entry.courseEvents.count
            let el = MacTimelineAccessibleElement()
            el.configure(
                parentView: allDayClipView,
                role: .popUpButton,
                frameInParent: frameInParent,
                label: language.pick("Còn \(total) sự kiện cả ngày", "\(total) more all-day events"),
                pressHandler: { [weak self] in
                    guard let self else { return false }
                    self.presentAllDayOverflowMenu(for: entry)
                    return true
                }
            )
            result.append(el)
        }
        return result
    }

    private func visibleCardAccessibleElements() -> [Any] {
        guard horizontalMotionState == .idle else { return [] }
        let visibleViewport = cardsLayer.bounds
        guard visibleViewport.width > 0 else { return [] }
        var result: [MacTimelineAccessibleElement] = []
        result.reserveCapacity(mountedCardOrder.count)
        for id in mountedCardOrder {
            guard let entry = mountedCards[id] else { continue }
            let frameInParent = entry.frame.offsetBy(dx: currentTrackX, dy: 0)
            guard frameInParent.maxX > 0 && frameInParent.minX < visibleViewport.width else { continue }
            let el = MacTimelineAccessibleElement()
            el.configure(
                parentView: cardsLayer,
                role: .button,
                frameInParent: frameInParent,
                label: MacCardAssetCache.cardAccessibilityLabel(block: entry.block),
                value: MacCardAssetCache.cardAccessibilityValue(block: entry.block, language: language, calendar: calendar),
                pressHandler: { [weak self] in
                    guard let self, self.activeCardDrag == nil else { return false }
                    let rectInScroll = self.scrollView.convert(frameInParent, from: self.cardsLayer)
                    self.presentPopover(for: .edit(entry.block.event), anchorRectInScrollView: rectInScroll)
                    return true
                }
            )
            result.append(el)
        }
        return result
    }

    private func restoreHoverUnderPointer() {
        guard horizontalMotionState == .idle, activeCardDrag == nil, let window else { return }
        let windowPoint = window.mouseLocationOutsideOfEventStream
        let pointInCards = cardsLayer.convert(windowPoint, from: nil)
        if cardsLayer.visibleRect.contains(pointInCards) {
            updateCardHover(atTrackPoint: trackPoint(fromCardsLayerPoint: pointInCards))
        } else {
            clearCardHoverStates()
        }
        let pointInAllDay = allDayClipView.convert(windowPoint, from: nil)
        if allDayClipView.bounds.contains(pointInAllDay) {
            handleAllDayPointerMoved(at: pointInAllDay)
        } else {
            clearAllDayHoverState()
        }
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
        if let pan = gestureRecognizer as? NSPanGestureRecognizer,
           let targetView = pan.view {
            if horizontalMotionState != .idle { return false }
            let location = pan.location(in: targetView)
            if targetView === allDayClipView {
                return !hasAllDayInteractiveView(at: trackPoint(fromAllDayClipPoint: location))
            }
            if targetView === cardsLayer {
                return hitCardEntry(at: trackPoint(fromCardsLayerPoint: location)) != nil
            }
        }
        return true
    }

    private func color(for kind: AcademicEventKind) -> NSColor {
        MacCardAssetCache.kindNSColor(for: kind)
    }

    @objc private func handleCardInteractionPan(_ recognizer: NSPanGestureRecognizer) {
        let layerPoint = recognizer.location(in: cardsLayer)
        let trackPoint = trackPoint(fromCardsLayerPoint: layerPoint)

        switch recognizer.state {
        case .began:
            guard let entry = hitCardEntry(at: trackPoint) else {
                recognizer.state = .cancelled
                return
            }
            unphasedScrollSettleTask?.cancel()
            unphasedScrollSettleTask = nil
            touchMayBeginIdleTask?.cancel()
            touchMayBeginIdleTask = nil
            dismissActivePopover(clearDraft: true)
            cancelHydration()
            clearAllHoverStates()

            let isResize = entry.canResize
                && entry.frame.height >= 16
                && (trackPoint.y - entry.frame.minY) >= entry.frame.height - 6
                && !entry.block.isPointInTime

            if isResize {
                activeCardDrag = ActiveCardDrag(
                    blockID: entry.block.id,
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
            } else {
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
                    blockID: entry.block.id,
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
            }

            CATransaction.begin()
            CATransaction.setDisableActions(true)
            entry.layer.opacity = 0.35
            CATransaction.commit()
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

            let layerPoint = NSPoint(x: trackPoint.x + currentTrackX, y: trackPoint.y)
            let clipPoint = scrollView.convert(layerPoint, from: cardsLayer)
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

        let x = CGFloat(drag.targetDayOffset - cardsTrackAnchorOffset) * colWidth + currentTrackX + 2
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
        if cardDragPreviewView.superview === cardsLayer {
            cardsLayer.addSubview(cardDragPreviewView, positioned: .above, relativeTo: nil)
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
            let layerPoint = cardsLayer.convert(window.mouseLocationOutsideOfEventStream, from: nil)
            updateCardDragPreview(with: trackPoint(fromCardsLayerPoint: layerPoint))
        }
    }

    private func finishActiveCardDrag(commit: Bool) {
        stopCardDragAutoPanLink()
        removeCardDragEscapeMonitor()
        cardDragPreviewView.isHidden = true
        guard let drag = activeCardDrag else { return }
        activeCardDrag = nil
        if let entry = mountedCards[drag.blockID] {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            entry.layer.opacity = 1.0
            CATransaction.commit()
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
        scheduleRollingHydrationOnIdle()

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

    private func repositionVisibleCardsForInteractiveZoom() {
        let scale = currentBackingScale
        let isDark = isDarkAppearance
        let visible = visibleDayRange
        hasDeferredZoomSync = true
        for (id, entry) in mountedCards where visible.contains(entry.dayOffset) {
            let frame = frameForBlock(entry.block, dayOffset: entry.dayOffset)
            entry.layer.frame = frame
            entry.layer.updateSize(frame.size)
            let newMetricsKey = MacCardAssetCache.metricsKey(
                blockHeight: Double(frame.height),
                hasRoom: !entry.block.event.effectiveRoom.isEmpty
            )
            var resolvedMetricsKey = entry.metricsKey
            if newMetricsKey != entry.metricsKey,
               let cachedBitmap = MacCardAssetCache.cachedCardTextImage(
                    block: entry.block,
                    width: frame.width,
                    metricsKey: newMetricsKey,
                    scale: scale,
                    calendar: calendar,
                    isDark: isDark
               ) {
                entry.layer.applyTextBitmap(cachedBitmap, scale: scale)
                resolvedMetricsKey = newMetricsKey
            }
            mountedCards[id] = MountedCardEntry(
                layer: entry.layer,
                frame: frame,
                dayOffset: entry.dayOffset,
                block: entry.block,
                canResize: entry.canResize,
                isPastDimmed: entry.isPastDimmed,
                metricsKey: resolvedMetricsKey
            )
        }
        if !draftPreviewView.isHidden {
            updateDraftPreviewFrame()
        }
    }

    private func repositionMountedCards(forceRootViewUpdate: Bool = false) {
        let scale = currentBackingScale
        let isDark = isDarkAppearance
        let appearance = effectiveAppearance
        let now = Date()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (id, entry) in mountedCards {
            let frame = frameForBlock(entry.block, dayOffset: entry.dayOffset)
            let widthChanged = abs(entry.frame.width - frame.width) > 0.25
            let newMetricsKey = MacCardAssetCache.metricsKey(
                blockHeight: Double(frame.height),
                hasRoom: !entry.block.event.effectiveRoom.isEmpty
            )
            let needsTextUpdate = forceRootViewUpdate || widthChanged || newMetricsKey != entry.metricsKey
            entry.layer.frame = frame
            entry.layer.updateSize(frame.size)
            let canResize = forceRootViewUpdate
                ? (!entry.block.isPointInTime && entry.block.event.event.endDate != nil && segmentFlags(for: entry.block).isEndSegment)
                : entry.canResize
            let isPast = forceRootViewUpdate
                ? (entry.block.event.event.effectiveEndDate < now && !entry.block.event.event.needsAttention(at: now))
                : entry.isPastDimmed
            if forceRootViewUpdate {
                let isHovered = hoveredCardID == id
                let kindColor = MacCardAssetCache.kindNSColor(for: entry.block.event.event.kind)
                let resolvedColors = MacCardAssetCache.colors(
                    for: entry.block.event.event.kind,
                    kindColor: kindColor,
                    isDark: isDark,
                    isPastDimmed: isPast,
                    isHovered: isHovered,
                    appearance: appearance
                )
                entry.layer.applyChrome(colors: resolvedColors, isPastDimmed: isPast, isHovered: isHovered)
            }
            var resolvedMetricsKey = entry.metricsKey
            if needsTextUpdate {
                if !forceRootViewUpdate,
                   let cachedBitmap = MacCardAssetCache.cachedCardTextImage(
                        block: entry.block,
                        width: frame.width,
                        metricsKey: newMetricsKey,
                        scale: scale,
                        calendar: calendar,
                        isDark: isDark
                   ) {
                    entry.layer.applyTextBitmap(cachedBitmap, scale: scale)
                    resolvedMetricsKey = newMetricsKey
                } else {
                    let rendered = MacCardAssetCache.renderCardTextImage(
                        block: entry.block,
                        width: frame.width,
                        blockHeight: frame.height,
                        scale: scale,
                        calendar: calendar,
                        isDark: isDark,
                        appearance: appearance
                    )
                    entry.layer.applyTextBitmap(rendered.bitmap, scale: scale)
                    resolvedMetricsKey = rendered.metricsKey
                }
            }
            mountedCards[id] = MountedCardEntry(
                layer: entry.layer,
                frame: frame,
                dayOffset: entry.dayOffset,
                block: entry.block,
                canResize: canResize,
                isPastDimmed: isPast,
                metricsKey: resolvedMetricsKey
            )
        }
        CATransaction.commit()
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
        finishAllDayHeightAnimationIfNeeded(snapToTarget: true)
        if isInteractiveZooming || hasDeferredZoomSync {
            finishInteractiveZoom()
        }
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
        isApplyingProgrammaticOrigin = true
        documentContainer.frame.size.height = newContentHeight
        cardsLayer.frame = documentContainer.bounds
        cardsTrackLayer.frame.size.height = newContentHeight
        isApplyingProgrammaticOrigin = false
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

    private func beginInteractiveZoom() {
        finishAllDayHeightAnimationIfNeeded(snapToTarget: true)
        verticalAnimation = nil
        zoomAnimation = nil
        commitHourHeightTask?.cancel()
        commitHourHeightTask = nil
        interactiveZoomEndWorkItem?.cancel()
        interactiveZoomEndWorkItem = nil
        guard !isInteractiveZooming else { return }
        isInteractiveZooming = true
        interactiveZoomBaseScrollY = scrollView.contentView.bounds.origin.y
        interactiveZoomVirtualScrollY = interactiveZoomBaseScrollY
        stopHydrationDisplayLink()
        clearAllHoverStates()
        dismissActivePopover(clearDraft: true)
    }

    private func applyInteractiveZoomFrame(factor: CGFloat, locationInWindow: NSPoint) {
        let oldHeight = hourHeight
        let newHeight = max(effectiveMinHourHeight, min(maxHourHeight, oldHeight * factor))
        guard abs(newHeight - oldHeight) >= 0.001 else { return }

        let clipView = scrollView.contentView
        let viewportY = clipView.convert(locationInWindow, from: nil).y - clipView.bounds.origin.y
        let newContentHeight = max(bodyContainer.bounds.height, gridTopInset + CGFloat(totalHours) * newHeight + gridBottomInset)
        let targetY = ScheduleTimelineEngine.anchoredZoomOffset(
            currentOffsetY: Double(interactiveZoomVirtualScrollY),
            anchorViewportY: Double(viewportY),
            gridTopInset: Double(gridTopInset),
            oldHourHeight: Double(oldHeight),
            newHourHeight: Double(newHeight),
            contentHeight: Double(newContentHeight),
            viewportHeight: Double(clipView.bounds.height)
        )

        hourHeight = newHeight
        interactiveZoomVirtualScrollY = CGFloat(targetY)
        let verticalShiftY = interactiveZoomBaseScrollY - interactiveZoomVirtualScrollY

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        cardsTrackLayer.sublayerTransform = CATransform3DMakeTranslation(currentTrackX, verticalShiftY, 0)
        repositionVisibleCardsForInteractiveZoom()
        timeAxisView.updateVerticalZoom(hourHeight: newHeight, verticalOffset: interactiveZoomVirtualScrollY)
        gridCanvasView.updateVerticalZoom(hourHeight: newHeight, verticalOffset: interactiveZoomVirtualScrollY)
        CATransaction.commit()
    }

    private func handleMagnify(magnification: CGFloat, phase: NSEvent.Phase, locationInWindow: NSPoint) {
        if phase == .began || !isInteractiveZooming {
            beginInteractiveZoom()
        }
        if abs(magnification) > 0.00001 {
            let stepFactor = exp(max(-0.28, min(0.28, magnification * 1.15)))
            applyInteractiveZoomFrame(factor: stepFactor, locationInWindow: locationInWindow)
        }
        if phase == .ended || phase == .cancelled {
            finishInteractiveZoom()
        } else if phase.isEmpty {
            scheduleInteractiveZoomEndFallback()
        }
    }

    private func handleCommandScroll(deltaY: CGFloat, hasPrecise: Bool, locationInWindow: NSPoint) {
        if hasPrecise {
            guard abs(deltaY) > 0.0001 else { return }
            beginInteractiveZoom()
            let delta = max(-0.22, min(0.22, deltaY * 0.008))
            applyInteractiveZoomFrame(factor: exp(delta), locationInWindow: locationInWindow)
            scheduleInteractiveZoomEndFallback()
        } else {
            guard deltaY != 0 else { return }
            let direction: CGFloat = deltaY >= 0 ? 1 : -1
            let base = zoomAnimation?.target ?? hourHeight
            let targetHeight = max(effectiveMinHourHeight, min(maxHourHeight, (base / 4).rounded() * 4 + direction * 4))
            zoomAnimation = (hourHeight, targetHeight, CACurrentMediaTime(), locationInWindow)
            ensureAuxiliaryDisplayLink()
        }
    }

    private func scheduleInteractiveZoomEndFallback() {
        interactiveZoomEndWorkItem?.cancel()
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.interactiveZoomEndWorkItem = nil
                self.finishInteractiveZoom()
            }
        }
        interactiveZoomEndWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.22, execute: work)
    }

    private func finishInteractiveZoom() {
        interactiveZoomEndWorkItem?.cancel()
        interactiveZoomEndWorkItem = nil
        guard isInteractiveZooming || hasDeferredZoomSync else { return }
        let wasInteractive = isInteractiveZooming
        isInteractiveZooming = false

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if wasInteractive {
            let clipBounds = scrollView.contentView.bounds
            let finalContentHeight = max(bodyContainer.bounds.height, totalGridHeight)
            let finalMaxY = max(0, finalContentHeight - clipBounds.height)
            let finalScrollY = max(0, min(finalMaxY, interactiveZoomVirtualScrollY))
            isApplyingProgrammaticOrigin = true
            documentContainer.frame.size.height = finalContentHeight
            cardsLayer.frame = documentContainer.bounds
            cardsTrackLayer.frame.size.height = finalContentHeight
            cardsTrackLayer.sublayerTransform = CATransform3DMakeTranslation(currentTrackX, 0, 0)
            let clampedOrigin = NSPoint(x: 0, y: finalScrollY)
            scrollView.contentView.setBoundsOrigin(clampedOrigin)
            scrollView.reflectScrolledClipView(scrollView.contentView)
            lastVerticalScrollY = finalScrollY
            isApplyingProgrammaticOrigin = false
        }
        if hasDeferredZoomSync {
            hasDeferredZoomSync = false
            repositionMountedCards(forceRootViewUpdate: false)
        }
        syncDrawingProperties()
        CATransaction.commit()

        scheduleCommitHourHeight(Double(hourHeight))
        scheduleRollingHydrationOnIdle()
        restoreHoverUnderPointer()
        stopAuxiliaryDisplayLinkIfIdle()
    }

    private func applyAnchoredZoom(factor: CGFloat, locationInWindow: NSPoint) {
        if isInteractiveZooming || hasDeferredZoomSync {
            finishInteractiveZoom()
        }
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
        isApplyingProgrammaticOrigin = true
        documentContainer.frame.size.height = newContentHeight
        cardsLayer.frame = documentContainer.bounds
        cardsTrackLayer.frame.size.height = newContentHeight
        isApplyingProgrammaticOrigin = false
        repositionMountedCards()
        applyScrollOrigin(NSPoint(x: 0, y: CGFloat(targetY)))
        syncDrawingProperties()
        CATransaction.commit()

        scheduleCommitHourHeight(Double(newHeight))
    }

    private func handleTouchMayBegin() {
        unphasedScrollSettleTask?.cancel()
        unphasedScrollSettleTask = nil
        touchMayBeginIdleTask?.cancel()
        touchMayBeginIdleTask = nil
        lastUnphasedEventTime = 0
        if horizontalGlideActive {
            horizontalGlideActive = false
            stopHorizontalDisplayLink()
            horizontalMotionState = .idle
            horizontalSnapIsDiscrete = false
            horizontalVelocity = 0
            touchMayBeginIdleTask = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(120))
                guard let self, !Task.isCancelled else { return }
                self.touchMayBeginIdleTask = nil
                guard self.horizontalMotionState == .idle else { return }
                self.scheduleRollingHydrationOnIdle()
                self.restoreHoverUnderPointer()
            }
        }
    }

    private func scheduleUnphasedSettleSnap(isDiscrete: Bool) {
        unphasedScrollSettleTask?.cancel()
        unphasedScrollSettleTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(200))
            guard let self, !Task.isCancelled else { return }
            self.unphasedScrollSettleTask = nil
            guard self.horizontalMotionState != .idle else { return }
            let snappedTarget = ScheduleTimelineEngine.projectedUnboundedDayOffset(
                startOffset: self.unphasedGestureStartDayOffset,
                currentOffset: self.unphasedWheelTargetDayOffset,
                projectedOffset: self.unphasedWheelTargetDayOffset,
                snapThreshold: 0.18,
                velocityHint: Double(self.unphasedWheelDirection)
            )
            self.unphasedWheelTargetDayOffset = Double(snappedTarget)
            let now = self.lastGlideDisplayTimestamp > 0 ? self.lastGlideDisplayTimestamp : CACurrentMediaTime()
            let preservedVelocity = self.currentHorizontalGlideVelocityDays(at: now)
            self.startHorizontalGlide(
                targetDayOffset: snappedTarget,
                isDiscrete: isDiscrete,
                preservedVelocityDays: preservedVelocity
            )
        }
    }

    private func currentHorizontalGlideVelocityDays(at now: CFTimeInterval) -> Double {
        guard horizontalGlideActive else { return 0 }
        let t = max(0, now - horizontalGlideStarted)
        let d = horizontalGlideTargetOffset - horizontalGlideStartOffset
        let k = Double(horizontalGlideTau)
        let v0 = horizontalGlideSpeedDays
        return (v0 + k * (k * d - v0) * t) * exp(-k * t)
    }

    private func handleHorizontalScroll(
        deltaX: CGFloat,
        phase: NSEvent.Phase,
        momentumPhase: NSEvent.Phase,
        hasPrecise: Bool,
        timestamp: TimeInterval
    ) {
        if isInteractiveZooming || hasDeferredZoomSync {
            if phase == .began || (phase.isEmpty && momentumPhase.isEmpty && abs(deltaX) > 0.001) {
                finishInteractiveZoom()
            }
        }
        if phase == .began {
            unphasedScrollSettleTask?.cancel()
            unphasedScrollSettleTask = nil
            touchMayBeginIdleTask?.cancel()
            touchMayBeginIdleTask = nil
            lastUnphasedEventTime = 0
            lastDragHydrationTime = 0
            dismissActivePopover(clearDraft: true)
            cancelHydration()
            clearAllHoverStates()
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

        if phase.isEmpty && momentumPhase.isEmpty {
            if abs(deltaX) > 0.001 {
                handleUnphasedHorizontalWheel(
                    deltaX: deltaX,
                    hasPrecise: hasPrecise,
                    timestamp: timestamp
                )
            }
            return
        }

        if phase == .began || (horizontalMotionState == .idle && abs(deltaX) > 0.01) {
            touchMayBeginIdleTask?.cancel()
            touchMayBeginIdleTask = nil
            cancelHydration()
            clearAllHoverStates()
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
        if dt > 0.12 {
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
            CATransaction.commit()
            let direction = step >= 0 ? 1 : -1
            let mediaNow = CACurrentMediaTime()
            if (mediaNow - lastDragHydrationTime) >= 0.008 {
                lastDragHydrationTime = mediaNow
                catchUpCardsDuringMotion(direction: direction)
            } else {
                enqueueVisibleForActiveScroll(direction: direction)
            }
        }

        if phase == .cancelled || momentumPhase == .ended || momentumPhase == .cancelled {
            unphasedScrollSettleTask?.cancel()
            unphasedScrollSettleTask = nil
            if phase == .cancelled { horizontalVelocity = 0 }
            ignoreHorizontalMomentumUntilNextGesture = false
            commitHorizontalSnap()
        } else if phase == .ended {
            unphasedScrollSettleTask?.cancel()
            unphasedScrollSettleTask = nil
            if timestamp - lastHorizontalSampleTime > 0.09 {
                horizontalVelocity = 0
            }
            ignoreHorizontalMomentumUntilNextGesture = true
            horizontalMotionState = .decelerating
            startHorizontalGlide()
        }
    }

    private func handleUnphasedHorizontalWheel(
        deltaX: CGFloat,
        hasPrecise: Bool,
        timestamp: TimeInterval
    ) {
        touchMayBeginIdleTask?.cancel()
        touchMayBeginIdleTask = nil
        dismissActivePopover(clearDraft: true)
        cancelHydration()
        clearAllHoverStates()
        ignoreHorizontalMomentumUntilNextGesture = false
        horizontalVelocity = 0

        let now = lastGlideDisplayTimestamp > 0 ? lastGlideDisplayTimestamp : CACurrentMediaTime()
        let preservedVelocity = currentHorizontalGlideVelocityDays(at: now)
        let dt = lastUnphasedEventTime > 0 ? (timestamp - lastUnphasedEventTime) : 1.0
        lastUnphasedEventTime = timestamp

        let wasStartingFromIdle = horizontalMotionState == .idle || !horizontalGlideActive
        if wasStartingFromIdle {
            unphasedGestureStartDayOffset = continuousDayOffset
        }

        if !hasPrecise {
            if wasStartingFromIdle || !horizontalSnapIsDiscrete {
                unphasedWheelTargetDayOffset = continuousDayOffset.rounded()
            }
            let magnitude = abs(deltaX) <= 3.5 ? 1 : min(3, Int((abs(deltaX) / 3.0).rounded(.up)))
            let signedStep = deltaX >= 0 ? -Double(magnitude) : Double(magnitude)
            unphasedWheelTargetDayOffset += signedStep
            discreteWheelTargetDayOffset = Int(unphasedWheelTargetDayOffset.rounded())
        } else {
            if wasStartingFromIdle {
                unphasedWheelTargetDayOffset = continuousDayOffset
            }
            let colWidth = max(1, dayWidth)
            unphasedWheelTargetDayOffset += Double(-deltaX / colWidth)
        }
        unphasedWheelDirection = deltaX >= 0 ? -1 : 1

        let stiffness: CGFloat = !hasPrecise ? 10.5 : (dt < 0.025 ? 18.0 : 9.5)
        startContinuousUnphasedGlide(
            targetOffset: unphasedWheelTargetDayOffset,
            preservedVelocityDays: preservedVelocity,
            stiffness: stiffness,
            isDiscrete: !hasPrecise,
            now: now
        )

        if hasPrecise {
            scheduleUnphasedSettleSnap(isDiscrete: false)
        } else {
            unphasedScrollSettleTask?.cancel()
            unphasedScrollSettleTask = nil
        }
    }

    private func startContinuousUnphasedGlide(
        targetOffset: Double,
        preservedVelocityDays: Double,
        stiffness: CGFloat,
        isDiscrete: Bool,
        now: CFTimeInterval
    ) {
        let startOffset = continuousDayOffset
        let distanceDays = targetOffset - startOffset
        let alignedSpeed = preservedVelocityDays * distanceDays > 0 ? preservedVelocityDays : 0
        let k: CGFloat = abs(distanceDays) > 0.0001
            ? max(stiffness, min(18.0, CGFloat(abs(alignedSpeed / max(0.08, abs(distanceDays))))))
            : stiffness
        horizontalMotionState = .decelerating
        horizontalGlideStarted = now
        horizontalGlideStartOffset = startOffset
        horizontalGlideTargetOffset = targetOffset
        horizontalGlideSpeedDays = alignedSpeed
        horizontalGlideTau = k
        horizontalGlideActive = true
        horizontalSnapDayOffset = Int(targetOffset.rounded())
        horizontalSnapIsDiscrete = isDiscrete
        ensureHorizontalDisplayLink()
    }

    private func startHorizontalGlide(
        targetDayOffset explicitOffset: Int? = nil,
        isDiscrete: Bool = false,
        preservedVelocityDays: Double? = nil
    ) {
        horizontalGlideActive = false
        cancelHydration()
        let initialVelocityPt = horizontalVelocity
        let startOffset = continuousDayOffset
        let colWidth = max(1, dayWidth)
        let projectedOffset = startOffset + Double(initialVelocityPt * 0.24 / colWidth)
        let targetOffset = explicitOffset ?? ScheduleTimelineEngine.projectedUnboundedDayOffset(
            startOffset: horizontalGestureStartDayOffset,
            currentOffset: startOffset,
            projectedOffset: projectedOffset,
            snapThreshold: 0.22,
            velocityHint: Double(initialVelocityPt / 1000)
        )
        let distanceDays = Double(targetOffset) - startOffset
        let velocityDays = preservedVelocityDays ?? Double(initialVelocityPt / colWidth)
        let alignedSpeed = velocityDays * distanceDays > 0 ? velocityDays : 0
        let k = abs(distanceDays) > 0.0001 ? max(6.8, min(14.0, abs(alignedSpeed / distanceDays))) : 8.5
        let now = lastGlideDisplayTimestamp > 0 ? lastGlideDisplayTimestamp : CACurrentMediaTime()
        horizontalGlideStarted = now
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
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
        horizontalDisplayLink = link
        link.add(to: .main, forMode: .common)
    }

    fileprivate func advanceHorizontalGlide(targetTimestamp: CFTimeInterval) {
        guard horizontalGlideActive else { return }
        lastGlideDisplayTimestamp = targetTimestamp
        let elapsed = max(0, targetTimestamp - horizontalGlideStarted)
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
        CATransaction.commit()
        catchUpCardsDuringMotion(direction: nextOffset >= prevOffset ? 1 : -1)

        let scale = currentBackingScale
        let remainingPt = abs(horizontalGlideTargetOffset - nextOffset) * Double(dayWidth)
        if unphasedScrollSettleTask == nil && (elapsed >= 1.2 || remainingPt <= 0.5 / Double(scale)) {
            continuousDayOffset = horizontalGlideTargetOffset
            rebaseOriginIfNeeded()
            horizontalGlideActive = false
            stopHorizontalDisplayLink()
            horizontalMotionState = .idle
            if horizontalSnapIsDiscrete { horizontalSnapIsDiscrete = false }
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            syncHorizontalTrackFrames()
            updateHeaderPool(forceReconfigure: false)
            CATransaction.commit()
            let settledDay = date(forDayOffset: Int(continuousDayOffset.rounded()))
            let nextCorner = timeZoneLabel(for: settledDay)
            if nextCorner != lastCornerTimeZoneLabel {
                lastCornerTimeZoneLabel = nextCorner
                cornerLabel.stringValue = nextCorner
            }
            reportVisibleStartDay(settledDay)
            scheduleRollingHydrationOnIdle()
            restoreHoverUnderPointer()
        }
    }

    private func handleBeginVerticalGesture() {
        if isInteractiveZooming || hasDeferredZoomSync {
            finishInteractiveZoom()
        }
        unphasedScrollSettleTask?.cancel()
        unphasedScrollSettleTask = nil
        touchMayBeginIdleTask?.cancel()
        touchMayBeginIdleTask = nil
        lastUnphasedEventTime = 0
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
            let nextCorner = timeZoneLabel(for: settledDay)
            if nextCorner != lastCornerTimeZoneLabel {
                lastCornerTimeZoneLabel = nextCorner
                cornerLabel.stringValue = nextCorner
            }
            reportVisibleStartDay(settledDay)
            scheduleRollingHydrationOnIdle()
            restoreHoverUnderPointer()
        }
    }

    private func stopHorizontalDisplayLink() {
        horizontalDisplayLink?.invalidate()
        horizontalDisplayLink = nil
        horizontalDisplayLinkProxy = nil
        lastGlideDisplayTimestamp = 0
    }

    private func commitHorizontalSnap() {
        guard horizontalMotionState != .idle else { return }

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
            horizontalMotionState = .idle
            continuousDayOffset = Double(targetOffset)
            syncHorizontalTrackFrames()
            updateHeaderPool(forceReconfigure: false)
            let settledDay = date(forDayOffset: targetOffset)
            let nextCorner = timeZoneLabel(for: settledDay)
            if nextCorner != lastCornerTimeZoneLabel {
                lastCornerTimeZoneLabel = nextCorner
                cornerLabel.stringValue = nextCorner
            }
            reportVisibleStartDay(settledDay)
            scheduleRollingHydrationOnIdle()
            restoreHoverUnderPointer()
        }
    }

    // MARK: - Create / Edit Popover & Draft Interactions

    private var dragSession: (dayOffset: Int, anchorMinute: Int)?

    private func handleEmptySlotDoubleClick(at point: NSPoint) {
        guard canAddEvent else { return }
        let trackPoint = trackPoint(fromCardsLayerPoint: point)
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
        let trackPoint = trackPoint(fromCardsLayerPoint: point)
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
        let anchorInScroll = scrollView.convert(draftPreviewView.frame, from: cardsLayer)
        presentPopover(for: .create(startDate: startDate, endDate: endDate), anchorRectInScrollView: anchorInScroll)
    }

    private func updateDraftPreviewFrame() {
        guard let slot = activeDraftSlot else {
            draftPreviewView.isHidden = true
            return
        }
        let colWidth = dayWidth
        let x = CGFloat(slot.dayOffset - cardsTrackAnchorOffset) * colWidth + currentTrackX + 2
        let y = gridTopInset + CGFloat(slot.startMinute - startHour * 60) / 60.0 * hourHeight
        let rawH = CGFloat(slot.endMinute - slot.startMinute) / 60.0 * hourHeight
        let height = max(18, rawH - 1.5)
        draftPreviewView.frame = NSRect(x: x, y: y, width: max(12, colWidth - 4), height: height)
        draftPreviewView.configure(
            startMinute: slot.startMinute,
            endMinute: slot.endMinute
        )
        draftPreviewView.isHidden = false
        if draftPreviewView.superview === cardsLayer {
            cardsLayer.addSubview(draftPreviewView, positioned: .above, relativeTo: nil)
        }
    }

    private func clearDraftPreview() {
        activeDraftSlot = nil
        draftPreviewView.isHidden = true
    }

    private func presentPopover(for request: MacTimelinePopoverRequest, anchorRectInScrollView rect: NSRect) {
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
        showPopover(for: request, relativeTo: anchorRect, of: scrollView, preferredEdge: preferredEdge)
    }

    private func presentAllDayPopover(for request: MacTimelinePopoverRequest, anchorRectInAllDayClip rect: NSRect) {
        let visibleBounds = allDayClipView.bounds
        guard visibleBounds.width > 0, visibleBounds.height > 0 else { return }
        let minX = max(visibleBounds.minX, min(visibleBounds.maxX - 12, rect.minX))
        let maxX = max(minX + 12, min(visibleBounds.maxX, rect.maxX))
        let minY = max(visibleBounds.minY, min(visibleBounds.maxY - 12, rect.minY))
        let maxY = max(minY + 12, min(visibleBounds.maxY, rect.maxY))
        let anchorRect = NSRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
        showPopover(for: request, relativeTo: anchorRect, of: allDayClipView, preferredEdge: .maxY)
    }

    private func showPopover(
        for request: MacTimelinePopoverRequest,
        relativeTo anchorRect: NSRect,
        of positioningView: NSView,
        preferredEdge: NSRectEdge
    ) {
        guard window != nil else { return }
        if let existing = activePopover {
            activePopover = nil
            existing.delegate = nil
            existing.close()
        }
        if case .edit = request {
            clearDraftPreview()
        }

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
        popover.show(relativeTo: anchorRect, of: positioningView, preferredEdge: preferredEdge)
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
private final class AllDayOverflowMenuPayload: NSObject {
    let calendarEvent: CalendarAllDayEvent?
    let courseEvent: AcademicEventWithCourse?
    let anchorFrameInClip: NSRect

    init(calendarEvent: CalendarAllDayEvent?, courseEvent: AcademicEventWithCourse?, anchorFrameInClip: NSRect) {
        self.calendarEvent = calendarEvent
        self.courseEvent = courseEvent
        self.anchorFrameInClip = anchorFrameInClip
    }
}

@MainActor
private final class MacTimelineAccessibleElement: NSAccessibilityElement {
    private weak var parentView: NSView?
    private var frameInParentView: NSRect = .zero
    private var pressHandler: (() -> Bool)?

    func configure(
        parentView: NSView,
        role: NSAccessibility.Role,
        frameInParent: NSRect,
        label: String?,
        value: String? = nil,
        pressHandler: (() -> Bool)? = nil
    ) {
        self.parentView = parentView
        self.frameInParentView = frameInParent
        self.pressHandler = pressHandler
        setAccessibilityParent(parentView)
        setAccessibilityRole(role)
        setAccessibilityLabel(label)
        if let value {
            setAccessibilityValue(value)
        }
    }

    override func accessibilityFrame() -> NSRect {
        guard let parentView else { return .zero }
        return NSAccessibility.screenRect(fromView: parentView, rect: frameInParentView)
    }

    override func accessibilityPerformPress() -> Bool {
        pressHandler?() ?? false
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
        owner?.advanceHorizontalGlide(targetTimestamp: displayLink.targetTimestamp)
    }
}

@MainActor
private final class HydrationDisplayLinkProxy: NSObject {
    weak var owner: MacTimelineRootView?
    init(owner: MacTimelineRootView) { self.owner = owner }
    @objc func tick(_ displayLink: CADisplayLink) { owner?.advanceHydrationDisplayLink() }
}

@MainActor
private final class AuxiliaryDisplayLinkProxy: NSObject {
    weak var owner: MacTimelineRootView?
    init(owner: MacTimelineRootView) { self.owner = owner }
    @objc func tick(_ displayLink: CADisplayLink) { owner?.advanceAuxiliaryAnimations() }
}

@MainActor
private final class MacTimelineHeaderClipView: NSView {
    var accessibilityChildrenProvider: (() -> [Any])?

    override var isFlipped: Bool { true }

    override func accessibilityChildren() -> [Any]? {
        accessibilityChildrenProvider?() ?? super.accessibilityChildren()
    }
}

@MainActor
private final class MacTimelineInteractiveClipView: NSView, NSViewToolTipOwner {
    var onPointerMoved: ((NSPoint) -> Void)?
    var onPointerExited: (() -> Void)?
    var tooltipProvider: ((NSPoint) -> String?)?
    var contextMenuProvider: ((NSPoint) -> NSMenu?)?
    var accessibilityChildrenProvider: (() -> [Any])?
    var isInteractiveAtPoint: ((NSPoint) -> Bool)?
    var onSingleClick: ((NSPoint) -> Void)?
    var onDoubleClickEmpty: ((NSPoint) -> Void)?
    var suppressTrackingRebuild = false

    private var mouseDownPoint: NSPoint?
    private var didMoveBeyondClickSlop = false
    private var trackingAreaRef: NSTrackingArea?
    private var lastTrackingSize: NSSize = .zero
    private var toolTipTagRef: NSView.ToolTipTag?
    private var lastToolTipSize: NSSize = .zero

    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        guard !suppressTrackingRebuild else { return }
        guard bounds.width > 0, bounds.height > 0 else { return }
        if trackingAreaRef == nil || abs(lastTrackingSize.width - bounds.width) > 0.5 || abs(lastTrackingSize.height - bounds.height) > 0.5 {
            if let existing = trackingAreaRef {
                removeTrackingArea(existing)
            }
            let area = NSTrackingArea(
                rect: bounds,
                options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
                owner: self,
                userInfo: nil
            )
            addTrackingArea(area)
            trackingAreaRef = area
            lastTrackingSize = bounds.size
        }
        if toolTipTagRef == nil || abs(lastToolTipSize.width - bounds.width) > 0.5 || abs(lastToolTipSize.height - bounds.height) > 0.5 {
            if let existingTag = toolTipTagRef {
                removeToolTip(existingTag)
            }
            toolTipTagRef = addToolTip(bounds, owner: self, userData: nil)
            lastToolTipSize = bounds.size
        }
    }

    override func mouseMoved(with event: NSEvent) {
        onPointerMoved?(convert(event.locationInWindow, from: nil))
    }

    override func mouseExited(with event: NSEvent) {
        onPointerExited?()
    }

    func view(_ view: NSView, stringForToolTip tag: NSView.ToolTipTag, point: NSPoint, userData data: UnsafeMutableRawPointer?) -> String {
        tooltipProvider?(point) ?? ""
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        contextMenuProvider?(convert(event.locationInWindow, from: nil))
    }

    override func accessibilityChildren() -> [Any]? {
        accessibilityChildrenProvider?() ?? super.accessibilityChildren()
    }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        if event.clickCount >= 2 && !(isInteractiveAtPoint?(point) ?? false) {
            mouseDownPoint = nil
            didMoveBeyondClickSlop = false
            onDoubleClickEmpty?(point)
            return
        }
        mouseDownPoint = point
        didMoveBeyondClickSlop = false
    }

    override func mouseDragged(with event: NSEvent) {
        if let start = mouseDownPoint {
            let current = convert(event.locationInWindow, from: nil)
            if hypot(current.x - start.x, current.y - start.y) >= 4 {
                didMoveBeyondClickSlop = true
            }
        }
        super.mouseDragged(with: event)
    }

    override func mouseUp(with event: NSEvent) {
        guard let start = mouseDownPoint else {
            super.mouseUp(with: event)
            return
        }
        let up = convert(event.locationInWindow, from: nil)
        let moved = didMoveBeyondClickSlop || hypot(up.x - start.x, up.y - start.y) >= 4
        mouseDownPoint = nil
        didMoveBeyondClickSlop = false
        if !moved {
            onSingleClick?(up)
        }
    }
}

@MainActor
private final class MacTimelineCardsLayerView: NSView, NSViewToolTipOwner {
    var canInteractAtPoint: ((NSPoint) -> Bool)?
    var cardHitTest: ((NSPoint) -> Bool)?
    var onClickCard: ((NSPoint) -> Void)?
    var onSingleClickEmpty: (() -> Void)?
    var onDoubleClickEmpty: ((NSPoint) -> Void)?
    var onDragBegan: ((NSPoint) -> Bool)?
    var onDragChanged: ((NSPoint, NSPoint) -> Void)?
    var onDragEnded: (() -> Void)?
    var onDragCancelled: (() -> Void)?
    var onPointerMoved: ((NSPoint) -> Void)?
    var onPointerExited: (() -> Void)?
    var tooltipProvider: ((NSPoint) -> String?)?
    var contextMenuProvider: ((NSPoint) -> NSMenu?)?
    var accessibilityChildrenProvider: (() -> [Any])?

    private var mouseDownPoint: NSPoint?
    private var cardMouseDownPoint: NSPoint?
    private var didDrag = false
    private var dragAccepted = false
    private var trackingAreaRef: NSTrackingArea?
    private var lastTrackingSize: NSSize = .zero
    private var toolTipTagRef: NSView.ToolTipTag?
    private var lastToolTipSize: NSSize = .zero

    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        guard bounds.width > 0, bounds.height > 0 else { return }
        if trackingAreaRef == nil || abs(lastTrackingSize.width - bounds.width) > 0.5 || abs(lastTrackingSize.height - bounds.height) > 0.5 {
            if let existing = trackingAreaRef {
                removeTrackingArea(existing)
            }
            let area = NSTrackingArea(
                rect: bounds,
                options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
                owner: self,
                userInfo: nil
            )
            addTrackingArea(area)
            trackingAreaRef = area
            lastTrackingSize = bounds.size
        }
        if toolTipTagRef == nil || abs(lastToolTipSize.width - bounds.width) > 0.5 || abs(lastToolTipSize.height - bounds.height) > 0.5 {
            if let existingTag = toolTipTagRef {
                removeToolTip(existingTag)
            }
            toolTipTagRef = addToolTip(bounds, owner: self, userData: nil)
            lastToolTipSize = bounds.size
        }
    }

    override func mouseMoved(with event: NSEvent) {
        onPointerMoved?(convert(event.locationInWindow, from: nil))
    }

    override func mouseExited(with event: NSEvent) {
        onPointerExited?()
    }

    func view(_ view: NSView, stringForToolTip tag: NSView.ToolTipTag, point: NSPoint, userData data: UnsafeMutableRawPointer?) -> String {
        tooltipProvider?(point) ?? ""
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        contextMenuProvider?(convert(event.locationInWindow, from: nil))
    }

    override func accessibilityChildren() -> [Any]? {
        accessibilityChildrenProvider?() ?? super.accessibilityChildren()
    }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        if cardHitTest?(point) == true {
            cardMouseDownPoint = point
            mouseDownPoint = nil
            didDrag = false
            dragAccepted = false
            return
        }
        cardMouseDownPoint = nil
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
        if let cardDown = cardMouseDownPoint {
            let current = convert(event.locationInWindow, from: nil)
            if hypot(current.x - cardDown.x, current.y - cardDown.y) >= 4 {
                cardMouseDownPoint = nil
            }
            return
        }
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
        if let cardDown = cardMouseDownPoint {
            cardMouseDownPoint = nil
            let up = convert(event.locationInWindow, from: nil)
            if hypot(up.x - cardDown.x, up.y - cardDown.y) < 4 {
                onClickCard?(up)
            }
            return
        }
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
    var onMagnify: ((_ magnification: CGFloat, _ phase: NSEvent.Phase, _ locationInWindow: NSPoint) -> Void)?
    var onCommandScroll: ((_ deltaY: CGFloat, _ hasPrecise: Bool, _ locationInWindow: NSPoint) -> Void)?
    var onBeginVerticalGesture: (() -> Void)?
    var onTouchMayBegin: (() -> Void)?
    var onHorizontalPan: ((_ deltaX: CGFloat, _ phase: NSEvent.Phase, _ momentumPhase: NSEvent.Phase, _ hasPrecise: Bool, _ timestamp: TimeInterval) -> Void)?

    override func magnify(with event: NSEvent) {
        onMagnify?(event.magnification, event.phase, event.locationInWindow)
    }

    override func scrollWheel(with event: NSEvent) {
        if event.modifierFlags.contains(.command) {
            onCommandScroll?(event.scrollingDeltaY, event.hasPreciseScrollingDeltas, event.locationInWindow)
            return
        }

        if event.phase == .mayBegin {
            onTouchMayBegin?()
            super.scrollWheel(with: event)
            return
        }

        if event.phase == .began {
            lockedAxis = nil
        }
        let isUnphased = event.phase.isEmpty && event.momentumPhase.isEmpty
        if isUnphased {
            if event.timestamp - lastUnphasedScrollTime > 0.18 {
                lockedAxis = nil
            }
            lastUnphasedScrollTime = event.timestamp
        }
        let previousAxis = lockedAxis
        if isUnphased {
            if event.modifierFlags.contains(.shift) {
                lockedAxis = .horizontal
            } else if abs(event.scrollingDeltaX) > 0.05 && abs(event.scrollingDeltaX) >= abs(event.scrollingDeltaY) {
                lockedAxis = .horizontal
            } else if abs(event.scrollingDeltaY) > 0.05 && abs(event.scrollingDeltaY) > abs(event.scrollingDeltaX) {
                if previousAxis != .vertical {
                    onBeginVerticalGesture?()
                }
                lockedAxis = .vertical
            }
        } else if lockedAxis == nil {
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

@MainActor
private final class MacTimelineCardLayer: CALayer {
    let accentLayer = CALayer()
    let textLayer = CALayer()

    override init() {
        super.init()
        MainActor.assumeIsolated {
            setup()
        }
    }

    override init(layer: Any) {
        super.init(layer: layer)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setup() {
        masksToBounds = true
        cornerRadius = 6
        cornerCurve = .continuous
        accentLayer.frame = CGRect(x: 0, y: 0, width: 3, height: 0)
        addSublayer(accentLayer)
        addSublayer(textLayer)
    }

    func applyChrome(colors: MacCardAssetCache.LayerColors, isPastDimmed: Bool, isHovered: Bool) {
        backgroundColor = colors.compositeFill
        borderColor = colors.border
        borderWidth = isHovered ? 1.0 : 0.5
        accentLayer.backgroundColor = colors.accent
        textLayer.opacity = (isPastDimmed && !isHovered) ? 0.76 : 1.0
    }

    func updateSize(_ size: CGSize) {
        accentLayer.frame = CGRect(x: 0, y: 0, width: 3, height: size.height)
    }

    func applyTextBitmap(_ bitmap: MacCardAssetCache.CachedCardTextBitmap?, scale: CGFloat) {
        textLayer.contentsScale = scale
        textLayer.contents = bitmap?.image
        textLayer.frame = CGRect(origin: .zero, size: bitmap?.size ?? .zero)
    }
}

@MainActor
private final class MacTimelineAllDayPillLayer: CALayer {
    let accentLayer = CALayer()
    let titleLayer = CALayer()

    private(set) var titleWidth: CGFloat = 0
    private var currentTitleX: CGFloat = 0
    private var lastContinuesBefore: Bool?
    private var lastContinuesAfter: Bool?
    private var lastHeight: CGFloat = 0

    override init() {
        super.init()
        MainActor.assumeIsolated {
            setup()
        }
    }

    override init(layer: Any) {
        super.init(layer: layer)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setup() {
        masksToBounds = true
        cornerCurve = .continuous
        addSublayer(accentLayer)
        addSublayer(titleLayer)
    }

    func applyChrome(colors: MacCardAssetCache.AllDayPillColors) {
        backgroundColor = colors.compositeFill
        accentLayer.backgroundColor = colors.accent
        titleLayer.opacity = colors.titleOpacity
    }

    func applyGeometry(size: CGSize, continuesBefore: Bool, continuesAfter: Bool, showAccentBar: Bool) {
        accentLayer.isHidden = !showAccentBar
        if showAccentBar && abs(size.height - lastHeight) > 0.25 {
            accentLayer.frame = CGRect(x: 0, y: 0, width: 3, height: size.height)
            lastHeight = size.height
        }
        if lastContinuesBefore != continuesBefore || lastContinuesAfter != continuesAfter {
            lastContinuesBefore = continuesBefore
            lastContinuesAfter = continuesAfter
            switch (continuesBefore, continuesAfter) {
            case (false, false):
                cornerRadius = 6
                maskedCorners = [.layerMinXMinYCorner, .layerMaxXMinYCorner, .layerMinXMaxYCorner, .layerMaxXMaxYCorner]
            case (true, true):
                cornerRadius = 0
                maskedCorners = [.layerMinXMinYCorner, .layerMaxXMinYCorner, .layerMinXMaxYCorner, .layerMaxXMaxYCorner]
            case (true, false):
                cornerRadius = 6
                maskedCorners = [.layerMaxXMinYCorner, .layerMaxXMaxYCorner]
            case (false, true):
                cornerRadius = 6
                maskedCorners = [.layerMinXMinYCorner, .layerMinXMaxYCorner]
            }
        }
    }

    func applyTitleBitmap(_ bitmap: MacCardAssetCache.CachedCardTextBitmap?, scale: CGFloat, originX: CGFloat) {
        titleLayer.contentsScale = scale
        titleLayer.contents = bitmap?.image
        let w = bitmap?.size.width ?? 0
        let h = bitmap?.size.height ?? bounds.height
        titleWidth = w
        currentTitleX = originX
        titleLayer.frame = CGRect(x: originX, y: 0, width: w, height: h)
    }

    func updateTitleOriginX(_ x: CGFloat) {
        guard abs(x - currentTitleX) > 0.25 else { return }
        currentTitleX = x
        titleLayer.frame.origin.x = x
    }

    func resetForReuse() {
        isHidden = true
        titleLayer.contents = nil
        titleWidth = 0
        currentTitleX = 0
        lastContinuesBefore = nil
        lastContinuesAfter = nil
        lastHeight = 0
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

    private static let hourLabels: [String] = (0...24).map { String(format: "%02d:00", $0) }
    private var hourLabelLayers: [CALayer] = []
    private let currentTimeBadgeLayer = CALayer()
    private var cachedHourBitmaps: [MacCardAssetCache.CachedCardTextBitmap?] = Array(repeating: nil, count: 25)
    private var cachedHourBitmapState: (isDark: Bool, scaleTenths: Int)?
    private var cachedBadgeBitmap: MacCardAssetCache.CachedCardTextBitmap?
    private var cachedBadgeState: (text: String, isDark: Bool, scaleTenths: Int)?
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

    private var cachedCurrentTimeMinutes: Double?
    private var cachedClockText: String = ""
    private var lastAxisSize: NSSize = .zero
    private var lastLayoutKey: AxisLayoutKey?

    override var isFlipped: Bool { true }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setupLayers()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setupLayers() {
        wantsLayer = true
        layerContentsRedrawPolicy = .never
        layer?.masksToBounds = true
        for _ in 0...24 {
            let labelLayer = CALayer()
            labelLayer.isHidden = true
            layer?.addSublayer(labelLayer)
            hourLabelLayers.append(labelLayer)
        }
        currentTimeBadgeLayer.zPosition = 2
        currentTimeBadgeLayer.isHidden = true
        layer?.addSublayer(currentTimeBadgeLayer)
        refreshAppearance()
        refreshCurrentTime()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        refreshAppearance()
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        cachedHourBitmapState = nil
        cachedBadgeState = nil
        updateLabels(force: true)
    }

    override func layout() {
        super.layout()
        guard abs(bounds.width - lastAxisSize.width) > 0.25 || abs(bounds.height - lastAxisSize.height) > 0.25 else {
            return
        }
        lastAxisSize = bounds.size
        updateLabels(force: true)
    }

    func refreshAppearance() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            layer?.backgroundColor = MacTimelinePalette.background.cgColor
            CATransaction.commit()
        }
        cachedHourBitmapState = nil
        cachedBadgeState = nil
        updateLabels(force: true)
    }

    func refreshCurrentTime() {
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

    private func ensureHourBitmaps(scale: CGFloat, scaleTenths: Int, isDark: Bool) {
        if let cached = cachedHourBitmapState, cached.isDark == isDark, cached.scaleTenths == scaleTenths {
            return
        }
        cachedHourBitmapState = (isDark, scaleTenths)
        let appearance = effectiveAppearance
        for hour in 0...24 {
            let text = Self.hourLabels[hour]
            let bitmap = MacCardAssetCache.timeAxisHourBitmap(
                hour: hour,
                text: text,
                scale: scale,
                isDark: isDark,
                appearance: appearance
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
        let scale = max(1, window?.backingScaleFactor ?? 2)
        let scaleTenths = Int((scale * 10).rounded())
        let isDark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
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

        ensureHourBitmaps(scale: scale, scaleTenths: scaleTenths, isDark: isDark)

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
                let bitmap: MacCardAssetCache.CachedCardTextBitmap?
                if let cachedState = cachedBadgeState,
                   cachedState.text == text,
                   cachedState.isDark == isDark,
                   cachedState.scaleTenths == scaleTenths {
                    bitmap = cachedBadgeBitmap
                } else {
                    bitmap = MacCardAssetCache.timeAxisCurrentTimeBadgeBitmap(
                        text: text,
                        scale: scale,
                        isDark: isDark,
                        appearance: effectiveAppearance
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

    private var horizontalLineLayers: [CALayer] = []
    private let verticalLinesTrackLayer = CALayer()
    private var verticalLineLayers: [CALayer] = []
    private let currentTimeFullLineLayer = CALayer()
    private let currentTimeTodayLineLayer = CALayer()
    private let currentTimeDotLayer = CALayer()
    private var cachedCurrentTimeMinutes: Double?
    private var cachedGridCGColor: CGColor = MacTimelinePalette.gridCGColor
    private var lastGridSize: NSSize = .zero
    private var lastVerticalKey: (CGFloat, CGFloat, CGFloat, CGFloat) = (0, 0, 0, 0)
    private var lastHorizontalGridKey: (CGFloat, CGFloat, CGFloat, CGFloat) = (0, 0, 0, 0)

    override var isFlipped: Bool { true }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setupLayers()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setupLayers() {
        wantsLayer = true
        layerContentsRedrawPolicy = .never
        layer?.masksToBounds = true

        verticalLinesTrackLayer.masksToBounds = false
        layer?.insertSublayer(verticalLinesTrackLayer, at: 0)

        currentTimeFullLineLayer.isHidden = true
        currentTimeTodayLineLayer.isHidden = true
        currentTimeDotLayer.isHidden = true
        currentTimeDotLayer.cornerRadius = 3

        layer?.addSublayer(currentTimeFullLineLayer)
        layer?.addSublayer(currentTimeTodayLineLayer)
        layer?.addSublayer(currentTimeDotLayer)

        refreshAppearance()
        refreshCurrentTime()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        refreshAppearance()
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        updateVerticalLayout(force: true)
        updateHorizontalLines(force: true)
    }

    override func layout() {
        super.layout()
        guard abs(bounds.width - lastGridSize.width) > 0.25 || abs(bounds.height - lastGridSize.height) > 0.25 else {
            return
        }
        lastGridSize = bounds.size
        verticalLinesTrackLayer.frame = bounds
        updateVerticalLayout(force: true)
        updateHorizontalLines(force: true)
    }

    func refreshAppearance() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            let gridColor = MacTimelinePalette.gridCGColor
            cachedGridCGColor = gridColor
            let redFull = NSColor.systemRed.withAlphaComponent(0.24).cgColor
            let redSolid = NSColor.systemRed.cgColor

            CATransaction.begin()
            CATransaction.setDisableActions(true)
            layer?.backgroundColor = MacTimelinePalette.background.cgColor
            for l in horizontalLineLayers { l.backgroundColor = gridColor }
            for l in verticalLineLayers { l.backgroundColor = gridColor }
            currentTimeFullLineLayer.backgroundColor = redFull
            currentTimeTodayLineLayer.backgroundColor = redSolid
            currentTimeDotLayer.backgroundColor = redSolid
            CATransaction.commit()
        }
    }

    func refreshCurrentTime() {
        cachedCurrentTimeMinutes = ScheduleTimelineEngine.currentTimeMinutes(
            now: Date(),
            startHour: startHour,
            endHour: endHour,
            calendar: calendar
        )
        updateCurrentTimeGeometry()
    }

    func updateAllLayout(
        startHour: Int,
        endHour: Int,
        hourHeight: CGFloat,
        dayWidth: CGFloat,
        horizontalDayOffset: Double,
        visibleColumnCount: CGFloat,
        verticalOffset: CGFloat,
        todayDayOffset: Int?,
        calendar: Calendar
    ) {
        let calendarChanged = self.calendar.timeZone.identifier != calendar.timeZone.identifier
            || self.startHour != startHour
            || self.endHour != endHour
        self.startHour = startHour
        self.endHour = endHour
        self.hourHeight = hourHeight
        self.dayWidth = dayWidth
        self.horizontalDayOffset = horizontalDayOffset
        self.visibleColumnCount = visibleColumnCount
        self.verticalOffset = verticalOffset
        self.todayDayOffset = todayDayOffset
        self.calendar = calendar
        if calendarChanged {
            cachedCurrentTimeMinutes = ScheduleTimelineEngine.currentTimeMinutes(
                now: Date(),
                startHour: startHour,
                endHour: endHour,
                calendar: calendar
            )
        }
        updateVerticalLayout(force: false)
        updateHorizontalLines(force: false)
    }

    func updateVerticalOffset(_ verticalOffset: CGFloat) {
        self.verticalOffset = verticalOffset
        updateVerticalLayout(force: false)
        updateCurrentTimeGeometry()
    }

    func updateVerticalZoom(hourHeight: CGFloat, verticalOffset: CGFloat) {
        self.hourHeight = hourHeight
        self.verticalOffset = verticalOffset
        updateVerticalLayout(force: false)
    }

    func updateHorizontalLayout(
        dayWidth: CGFloat,
        horizontalDayOffset: Double,
        visibleColumnCount: CGFloat,
        todayDayOffset: Int?
    ) {
        self.dayWidth = dayWidth
        self.horizontalDayOffset = horizontalDayOffset
        self.visibleColumnCount = visibleColumnCount
        self.todayDayOffset = todayDayOffset
        updateHorizontalLines(force: false)
    }

    private func updateVerticalLayout(force: Bool) {
        let b = bounds
        guard b.width > 0, b.height > 0 else { return }
        let scale = max(1, window?.backingScaleFactor ?? 2)
        let key = (b.width, b.height, hourHeight, verticalOffset)
        if !force && key == lastVerticalKey {
            return
        }
        lastVerticalKey = key

        let hairline = 1.0 / scale
        let gridColor = cachedGridCGColor
        let totalHoursCount = max(0, endHour - startHour + 1)

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        while horizontalLineLayers.count < totalHoursCount {
            let l = CALayer()
            l.backgroundColor = gridColor
            layer?.insertSublayer(l, at: 0)
            horizontalLineLayers.append(l)
        }
        for idx in 0..<horizontalLineLayers.count {
            let lineLayer = horizontalLineLayers[idx]
            if idx >= totalHoursCount {
                lineLayer.isHidden = true
                continue
            }
            let hour = startHour + idx
            let rawY = gridTopInset + CGFloat(hour - startHour) * hourHeight - verticalOffset
            if rawY < -2 || rawY > b.height + 2 {
                lineLayer.isHidden = true
            } else {
                let alignedY = floor(rawY * scale) / scale
                lineLayer.isHidden = false
                lineLayer.frame = CGRect(x: 0, y: alignedY, width: b.width, height: hairline)
            }
        }
        CATransaction.commit()
        updateCurrentTimeGeometry()
    }

    private func updateHorizontalLines(force: Bool) {
        let b = bounds
        guard b.width > 0, b.height > 0, dayWidth > 0 else { return }
        let scale = max(1, window?.backingScaleFactor ?? 2)
        let frac = horizontalDayOffset - floor(horizontalDayOffset)
        let lineTx = CATransform3DMakeTranslation(-CGFloat(frac) * dayWidth, 0, 0)
        let key = (b.width, b.height, dayWidth, scale)

        guard force || key != lastHorizontalGridKey else {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            verticalLinesTrackLayer.sublayerTransform = lineTx
            CATransaction.commit()
            updateCurrentTimeGeometry()
            return
        }
        lastHorizontalGridKey = key

        let hairline = 1.0 / scale
        let gridColor = cachedGridCGColor
        let maxCol = Int(ceil(b.width / dayWidth)) + 2
        var usedCount = 0

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        verticalLinesTrackLayer.sublayerTransform = lineTx
        for col in -1...maxCol {
            let x = CGFloat(col) * dayWidth
            let lineLayer: CALayer
            if usedCount < verticalLineLayers.count {
                lineLayer = verticalLineLayers[usedCount]
            } else {
                lineLayer = CALayer()
                verticalLinesTrackLayer.addSublayer(lineLayer)
                verticalLineLayers.append(lineLayer)
            }
            lineLayer.backgroundColor = gridColor
            lineLayer.isHidden = false
            lineLayer.frame = CGRect(x: x, y: 0, width: hairline, height: b.height)
            usedCount += 1
        }
        while usedCount < verticalLineLayers.count {
            verticalLineLayers[usedCount].isHidden = true
            usedCount += 1
        }
        CATransaction.commit()
        updateCurrentTimeGeometry()
    }

    private func updateCurrentTimeGeometry() {
        let b = bounds
        guard b.width > 0, b.height > 0,
              let todayOffset = todayDayOffset,
              let currentMinutes = cachedCurrentTimeMinutes else {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            currentTimeFullLineLayer.isHidden = true
            currentTimeTodayLineLayer.isHidden = true
            currentTimeDotLayer.isHidden = true
            CATransaction.commit()
            return
        }

        let startX = (CGFloat(todayOffset) - CGFloat(horizontalDayOffset)) * dayWidth
        let endX = startX + dayWidth
        let gridBottomY = gridTopInset + CGFloat(max(1, endHour - startHour)) * hourHeight - verticalOffset
        let y = min(gridBottomY, gridTopInset + CGFloat(currentMinutes - Double(startHour * 60)) / 60.0 * hourHeight - verticalOffset)

        let visible = endX >= -6 && startX <= b.width + 6 && y >= -6 && y <= b.height + 6
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if visible {
            currentTimeFullLineLayer.isHidden = false
            currentTimeTodayLineLayer.isHidden = false
            currentTimeDotLayer.isHidden = false
            currentTimeFullLineLayer.frame = CGRect(x: 0, y: y - 0.5, width: b.width, height: 1.0)
            currentTimeTodayLineLayer.frame = CGRect(x: startX + 3, y: y - 0.875, width: max(0, dayWidth - 3), height: 1.75)
            currentTimeDotLayer.frame = CGRect(x: startX, y: y - 3, width: 6, height: 6)
        } else {
            currentTimeFullLineLayer.isHidden = true
            currentTimeTodayLineLayer.isHidden = true
            currentTimeDotLayer.isHidden = true
        }
        CATransaction.commit()
    }
}

@MainActor
private final class MacTimelinePassthroughLineView: NSView {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}
