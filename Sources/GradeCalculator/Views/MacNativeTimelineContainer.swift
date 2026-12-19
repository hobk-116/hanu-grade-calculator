import SwiftUI
import AppKit
import GradeCalculatorCore

enum MacTimelinePopoverRequest {
    case create(startDate: Date, endDate: Date)
    case edit(AcademicEventWithCourse)
}

struct MacNativeTimelineContainer<MenuContent: View, PopoverContent: View>: NSViewRepresentable {
    let layout: ScheduleTimelineWeekLayout
    let visibleCount: Int
    let bufferEachSide: Int
    let weekStartDate: Date
    let calendar: Calendar
    let language: AppLanguage
    let canAddEvent: Bool
    let scrollToNowTrigger: Int
    @Binding var savedHourHeight: Double
    let onShiftDays: (Int) -> Void
    @ViewBuilder let contextMenuBuilder: (AcademicEventWithCourse) -> MenuContent
    @ViewBuilder let popoverContentBuilder: (MacTimelinePopoverRequest, @escaping () -> Void) -> PopoverContent

    func makeNSView(context: Context) -> MacTimelineRootView {
        let root = MacTimelineRootView(
            initialHourHeight: CGFloat(savedHourHeight),
            calendar: calendar,
            language: language,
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
            timelineLayout: layout,
            visibleCount: visibleCount,
            bufferEachSide: bufferEachSide,
            referenceDate: weekStartDate,
            calendar: calendar,
            language: language,
            canAddEvent: canAddEvent,
            scrollToNowTrigger: scrollToNowTrigger,
            onCommitHourHeight: { newHeight in
                savedHourHeight = newHeight
            },
            onShiftDays: onShiftDays,
            contextMenuBuilder: { AnyView(contextMenuBuilder($0)) },
            popoverContentBuilder: { req, close in AnyView(popoverContentBuilder(req, close)) }
        )
    }
}

@MainActor
final class MacTimelineRootView: NSView, NSPopoverDelegate {
    private let timeAxisWidth: CGFloat = 58
    private let headerHeight: CGFloat = 38
    private let gridTopInset: CGFloat = 12
    private let gridBottomInset: CGFloat = 24
    private let fallbackMinHourHeight: CGFloat = 32
    private let floorHourHeight: CGFloat = 16
    private let maxHourHeight: CGFloat = 130
    private let defaultHourHeight: CGFloat = 58

    private var effectiveMinHourHeight: CGFloat {
        CGFloat(
            ScheduleTimelineEngine.minimumHourHeight(
                viewportHeight: Double(scrollView.contentView.bounds.height),
                totalHours: timelineLayout.totalHours,
                gridTopInset: Double(gridTopInset),
                gridBottomInset: Double(gridBottomInset),
                floorHourHeight: Double(floorHourHeight),
                maxHourHeight: Double(defaultHourHeight),
                fallbackHourHeight: Double(fallbackMinHourHeight)
            )
        )
    }
    private let minGridViewportWidth: CGFloat = 620

    private var timelineLayout = ScheduleTimelineWeekLayout(startHour: 0, endHour: 24, columns: [])
    private var visibleCount: Int = 7
    private var bufferEachSide: Int = 7
    private var referenceDate: Date = Date()
    private var calendar: Calendar
    private var language: AppLanguage
    private var canAddEvent: Bool = true
    private var lastScrollToNowTrigger: Int = 0
    private var hourHeight: CGFloat

    private var onCommitHourHeight: ((Double) -> Void)?
    private var onShiftDays: ((Int) -> Void)?
    private var contextMenuBuilder: (AcademicEventWithCourse) -> AnyView
    private var popoverContentBuilder: (MacTimelinePopoverRequest, @escaping () -> Void) -> AnyView

    private struct DraftTimeSlot {
        let columnIndex: Int
        let startMinute: Int
        let endMinute: Int
    }

    private let headerContainer = NSView()
    private let cornerLabel = NSTextField(labelWithString: "")
    private let headerClipView = NSView()
    private let headerTrackView = NSView()
    private let headerSeparator = NSView()

    private let allDayContainer = NSView()
    private let allDayTitleLabel = NSTextField(labelWithString: "")
    private let allDayClipView = NSView()
    private let allDayTrackView = NSView()
    private let allDaySeparator = NSView()

    private let bodyContainer = NSView()
    private let timeAxisView = MacTimeAxisDrawingView()
    private let scrollView = MacTimelineScrollView()
    private let documentContainer = MacFlippedContainerView()
    private let gridCanvasView = MacTimelineGridCanvasView()
    private let cardsLayer = MacTimelineCardsLayerView()
    private let draftPreviewView = MacTimelineDraftPreviewView()

    private var headerColumnViews: [MacTimelineHeaderColumnView] = []
    private var allDayColumnContainers: [NSView] = []
    private var allDayHostViews: [NSView] = []
    private var mountedCards: [ScheduleTimelineBlock.ID: MountedCardEntry] = [:]
    private var mountedCardRange: Range<Int>?
    private var activeDraftSlot: DraftTimeSlot?
    private weak var activePopover: NSPopover?

    private var lastViewportWidth: CGFloat = 0
    private var lastLayoutBoundsSize: CGSize = .zero
    private var lastScrollOrigin: NSPoint = .zero
    private var didInitialAutoScroll = false
    private var isRecenteringHorizontal = false
    private var horizontalGestureStartX: CGFloat = 0
    private var isApplyingProgrammaticOrigin = false
    private var ignoreHorizontalMomentumUntilNextGesture = false
    private enum HorizontalMotionState { case idle, dragging, decelerating }
    private var horizontalMotionState: HorizontalMotionState = .idle
    private var horizontalVelocity: CGFloat = 0
    private var lastHorizontalSampleTime: CFTimeInterval = 0
    private var horizontalDisplayLink: CADisplayLink?
    private var horizontalDisplayLinkProxy: HorizontalDisplayLinkProxy?
    private var auxiliaryDisplayLink: CADisplayLink?
    private var auxiliaryDisplayLinkProxy: AuxiliaryDisplayLinkProxy?
    private var verticalAnimation: (start: CGFloat, target: CGFloat, time: CFTimeInterval)?
    private var zoomAnimation: (start: CGFloat, target: CGFloat, time: CFTimeInterval, location: NSPoint)?
    private var horizontalGlideStarted: CFTimeInterval = 0
    private var horizontalGlideStartX: CGFloat = 0
    private var horizontalGlideTargetX: CGFloat = 0
    private var horizontalGlideSpeed: CGFloat = 0
    private var horizontalGlideTau: CGFloat = 0.1
    private var horizontalGlideActive = false
    private var horizontalSnapShift = 0
    private var horizontalSnapIsDiscrete = false
    private var discreteWheelTargetShift = 0
    private var commitHourHeightTask: Task<Void, Never>?
    private var minuteTask: Task<Void, Never>?
    private var lastObservedDay: Date

    private struct MountedCardEntry {
        let host: NSHostingView<MacTimelineEventCard<AnyView>>
        let columnIndex: Int
        let block: ScheduleTimelineBlock
        let lastBlockHeight: CGFloat
    }

    init(
        initialHourHeight: CGFloat,
        calendar: Calendar,
        language: AppLanguage,
        contextMenuBuilder: @escaping (AcademicEventWithCourse) -> AnyView,
        popoverContentBuilder: @escaping (MacTimelinePopoverRequest, @escaping () -> Void) -> AnyView
    ) {
        self.hourHeight = max(floorHourHeight, min(maxHourHeight, initialHourHeight))
        self.calendar = calendar
        self.language = language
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
        NotificationCenter.default.removeObserver(self)
    }

    override var isFlipped: Bool { true }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        effectiveAppearance.performAsCurrentDrawingAppearance {
            gridCanvasView.layer?.backgroundColor = MacTimelinePalette.background.cgColor
            headerSeparator.layer?.backgroundColor = MacTimelinePalette.gridCGColor
            allDaySeparator.layer?.backgroundColor = MacTimelinePalette.gridCGColor
            for colContainer in allDayColumnContainers {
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
            stopHorizontalDisplayLink()
            horizontalGlideActive = false
            horizontalMotionState = .idle
            horizontalSnapIsDiscrete = false
            discreteWheelTargetShift = 0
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
        allDayContainer.isHidden = true
        addSubview(allDayContainer)

        allDayTitleLabel.font = .systemFont(ofSize: 10, weight: .medium)
        allDayTitleLabel.textColor = .secondaryLabelColor
        allDayTitleLabel.alignment = .right
        allDayContainer.addSubview(allDayTitleLabel)

        allDayClipView.wantsLayer = true
        allDayClipView.layer?.masksToBounds = true
        allDayContainer.addSubview(allDayClipView)
        allDayClipView.addSubview(allDayTrackView)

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
        scrollView.shouldInterceptHorizontalScroll = { [weak self] in
            guard let self else { return false }
            return self.horizontalMotionState != .idle || self.ignoreHorizontalMomentumUntilNextGesture
        }
        scrollView.onBeginVerticalGesture = { [weak self] in
            self?.ignoreHorizontalMomentumUntilNextGesture = false
        }
        scrollView.onHorizontalPan = { [weak self] deltaX, phase, momentumPhase, hasPrecise, timestamp in
            self?.handleHorizontalScroll(deltaX: deltaX, phase: phase, momentumPhase: momentumPhase, hasPrecise: hasPrecise, timestamp: timestamp)
        }

        bodyContainer.addSubview(scrollView)

        documentContainer.addSubview(cardsLayer)

        draftPreviewView.isHidden = true
        cardsLayer.addSubview(draftPreviewView)

        cardsLayer.canInteractAtPoint = { [weak self] point in
            guard let self else { return false }
            return !self.mountedCards.values.contains { $0.host.frame.contains(point) }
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
            rebuildHeaderColumns()
            layoutContainers(forceCardSync: true)
        } else {
            timeAxisView.needsDisplay = true
            gridCanvasView.needsDisplay = true
        }
    }

    func update(
        timelineLayout: ScheduleTimelineWeekLayout,
        visibleCount: Int,
        bufferEachSide: Int,
        referenceDate: Date,
        calendar: Calendar,
        language: AppLanguage,
        canAddEvent: Bool,
        scrollToNowTrigger: Int,
        onCommitHourHeight: @escaping (Double) -> Void,
        onShiftDays: @escaping (Int) -> Void,
        contextMenuBuilder: @escaping (AcademicEventWithCourse) -> AnyView,
        popoverContentBuilder: @escaping (MacTimelinePopoverRequest, @escaping () -> Void) -> AnyView
    ) {
        let oldStartHour = self.timelineLayout.startHour
        let layoutChanged = self.timelineLayout != timelineLayout || self.visibleCount != visibleCount || self.bufferEachSide != bufferEachSide
        let langChanged = self.language != language

        self.timelineLayout = timelineLayout
        self.visibleCount = max(1, visibleCount)
        self.bufferEachSide = max(0, bufferEachSide)
        self.referenceDate = referenceDate
        self.calendar = calendar
        self.language = language
        self.canAddEvent = canAddEvent
        self.onCommitHourHeight = onCommitHourHeight
        self.onShiftDays = onShiftDays
        self.contextMenuBuilder = contextMenuBuilder
        self.popoverContentBuilder = popoverContentBuilder

        cornerLabel.stringValue = timeZoneLabel
        cornerLabel.toolTip = language.pick(
            "Thu phóng bằng touchpad hoặc Command + cuộn; Shift + cuộn để chuyển ngày; nhấn đúp để đặt lại cỡ mặc định",
            "Zoom with trackpad pinch or Command + scroll; Shift + scroll to change days; double-click to reset"
        )
        allDayTitleLabel.stringValue = language.pick("Cả ngày", "All-day")

        if layoutChanged || langChanged {
            rebuildHeaderColumns()
            rebuildAllDayStrip()
            clearMountedCards()

            if oldStartHour != timelineLayout.startHour, didInitialAutoScroll {
                let deltaY = CGFloat(oldStartHour - timelineLayout.startHour) * hourHeight
                let currentOrigin = scrollView.contentView.bounds.origin
                applyScrollOrigin(NSPoint(x: currentOrigin.x, y: max(0, currentOrigin.y + deltaY)))
            }
        }

        let triggerScrolled = scrollToNowTrigger != lastScrollToNowTrigger
        if triggerScrolled {
            lastScrollToNowTrigger = scrollToNowTrigger
        }

        layoutContainers(forceCardSync: false)

        if layoutChanged && horizontalMotionState == .idle {
            recenterHorizontalOffset()
        } else if layoutChanged || langChanged {
            updateVisibleCardRangeAndFrames(forceReposition: true)
        }

        if triggerScrolled && didInitialAutoScroll {
            scrollToNow(animated: true)
        }
    }

    private var dayWidth: CGFloat {
        let viewportW = max(minGridViewportWidth, bounds.width - timeAxisWidth)
        return viewportW / CGFloat(max(1, visibleCount))
    }

    private var centerOffsetX: CGFloat {
        CGFloat(bufferEachSide) * dayWidth
    }

    private var totalGridHeight: CGFloat {
        gridTopInset + CGFloat(timelineLayout.totalHours) * hourHeight + gridBottomInset
    }

    private var timeZoneLabel: String {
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

        let allDayHeight: CGFloat = timelineLayout.hasAnyAllDayEvents ? computeAllDayHeight() : 0

        headerContainer.frame = NSRect(x: 0, y: 0, width: bounds.width, height: headerHeight)
        cornerLabel.frame = NSRect(x: 4, y: 12, width: timeAxisWidth - 12, height: 18)
        headerClipView.frame = NSRect(x: timeAxisWidth, y: 0, width: max(1, bounds.width - timeAxisWidth), height: headerHeight)
        let hairline = 1.0 / max(1, window?.backingScaleFactor ?? 1)
        headerSeparator.frame = NSRect(x: 0, y: headerHeight - hairline, width: bounds.width, height: hairline)

        if allDayHeight > 0 {
            allDayContainer.isHidden = false
            allDayContainer.frame = NSRect(x: 0, y: headerHeight, width: bounds.width, height: allDayHeight)
            allDayTitleLabel.frame = NSRect(x: 4, y: 6, width: timeAxisWidth - 12, height: 16)
            allDayClipView.frame = NSRect(x: timeAxisWidth, y: 0, width: max(1, bounds.width - timeAxisWidth), height: allDayHeight)
            allDaySeparator.frame = NSRect(x: 0, y: allDayHeight - hairline, width: bounds.width, height: hairline)
        } else {
            allDayContainer.isHidden = true
            allDayContainer.frame = .zero
        }

        let bodyTop = headerHeight + allDayHeight
        let bodyHeight = max(1, bounds.height - bodyTop)
        bodyContainer.frame = NSRect(x: 0, y: bodyTop, width: bounds.width, height: bodyHeight)

        let colWidth = dayWidth
        let totalCols = max(1, timelineLayout.columns.count)
        let contentWidth = CGFloat(totalCols) * colWidth

        timeAxisView.frame = NSRect(x: 0, y: 0, width: timeAxisWidth, height: bodyHeight)
        scrollView.frame = NSRect(x: timeAxisWidth, y: 0, width: max(1, bounds.width - timeAxisWidth), height: bodyHeight)
        gridCanvasView.frame = scrollView.frame

        if !didInitialAutoScroll {
            hourHeight = max(effectiveMinHourHeight, hourHeight)
        }
        let contentHeight = max(bodyHeight, totalGridHeight)

        let currentOrigin = scrollView.contentView.bounds.origin
        documentContainer.frame = NSRect(x: 0, y: 0, width: contentWidth, height: contentHeight)
        cardsLayer.frame = documentContainer.bounds

        headerTrackView.frame = NSRect(x: -currentOrigin.x, y: 0, width: contentWidth, height: headerHeight)
        for (idx, colView) in headerColumnViews.enumerated() {
            colView.frame = NSRect(x: CGFloat(idx) * colWidth, y: 0, width: colWidth, height: headerHeight)
        }

        if allDayHeight > 0 {
            allDayTrackView.frame = NSRect(x: -currentOrigin.x, y: 0, width: contentWidth, height: allDayHeight)
            for (idx, colContainer) in allDayColumnContainers.enumerated() {
                colContainer.frame = NSRect(x: CGFloat(idx) * colWidth, y: 0, width: colWidth, height: allDayHeight)
                colContainer.subviews.first?.frame = NSRect(x: 0, y: 0, width: hairline, height: allDayHeight)
            }
        }

        syncDrawingProperties()

        if !didInitialAutoScroll {
            didInitialAutoScroll = true
            recenterHorizontalOffset()
            scrollToInitialTime(animated: false)
        } else if widthChanged && horizontalMotionState == .idle {
            recenterHorizontalOffset()
        }

        if forceCardSync || widthChanged {
            updateVisibleCardRangeAndFrames(forceReposition: true)
        }
    }

    private func computeAllDayHeight() -> CGFloat {
        let maxCount = timelineLayout.columns.map(\.allDayEvents.count).max() ?? 0
        guard maxCount > 0 else { return 0 }
        let visibleRows = min(3, maxCount)
        return CGFloat(visibleRows) * 20 + CGFloat(max(0, visibleRows - 1)) * 3 + 8
    }

    private func syncDrawingProperties() {
        let origin = scrollView.contentView.bounds.origin
        timeAxisView.startHour = timelineLayout.startHour
        timeAxisView.endHour = timelineLayout.endHour
        timeAxisView.hourHeight = hourHeight
        timeAxisView.verticalOffset = origin.y
        timeAxisView.calendar = calendar
        timeAxisView.showCurrentTimeBadge = timelineLayout.columns.contains { calendar.isDateInToday($0.day) }
        timeAxisView.needsDisplay = true

        gridCanvasView.startHour = timelineLayout.startHour
        gridCanvasView.endHour = timelineLayout.endHour
        gridCanvasView.hourHeight = hourHeight
        gridCanvasView.dayWidth = dayWidth
        gridCanvasView.horizontalOffset = origin.x
        gridCanvasView.verticalOffset = origin.y
        gridCanvasView.totalColumnCount = max(1, timelineLayout.columns.count)
        gridCanvasView.todayColumnIndexes = timelineLayout.columns.enumerated().compactMap { idx, col in
            calendar.isDateInToday(col.day) ? idx : nil
        }
        gridCanvasView.calendar = calendar
        gridCanvasView.needsDisplay = true
    }

    private func recenterHorizontalOffset() {
        let targetX = centerOffsetX
        dismissActivePopover(clearDraft: true)
        isRecenteringHorizontal = true
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let currentY = scrollView.contentView.bounds.origin.y
        let targetOrigin = NSPoint(x: targetX, y: currentY)
        applyScrollOrigin(targetOrigin)
        headerTrackView.frame.origin.x = -targetX
        allDayTrackView.frame.origin.x = -targetX
        gridCanvasView.horizontalOffset = targetX
        gridCanvasView.needsDisplay = true
        CATransaction.commit()
        isRecenteringHorizontal = false
        updateVisibleCardRangeAndFrames(forceReposition: true)
    }

    private func scrollToInitialTime(animated: Bool) {
        let viewportHeight = scrollView.contentView.bounds.height
        guard viewportHeight > 0 else { return }
        verticalAnimation = nil
        let containsToday = timelineLayout.columns.contains { calendar.isDateInToday($0.day) }
        let rawY = ScheduleTimelineEngine.initialScrollOffsetY(
            layout: timelineLayout,
            hourHeight: Double(hourHeight),
            gridTopInset: Double(gridTopInset),
            containsToday: containsToday,
            calendar: calendar
        )
        let maxY = max(0, documentContainer.bounds.height - viewportHeight)
        let clampedY = max(0, min(maxY, CGFloat(rawY)))
        let startOrigin = scrollView.contentView.bounds.origin
        let targetPoint = NSPoint(x: startOrigin.x, y: clampedY)

        if animated && abs(startOrigin.y - clampedY) > 1.0 {
            verticalAnimation = (startOrigin.y, clampedY, CACurrentMediaTime())
            ensureAuxiliaryDisplayLink()
        } else {
            applyScrollOrigin(targetPoint)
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
            applyScrollOrigin(NSPoint(x: scrollView.contentView.bounds.origin.x, y: y))
            syncDrawingProperties()
            updateVisibleCardRangeAndFrames(forceReposition: false)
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
        // The engine uses the current-time position when today is visible.
        scrollToInitialTime(animated: animated)
    }

    private func applyScrollOrigin(_ origin: NSPoint) {
        isApplyingProgrammaticOrigin = true
        scrollView.contentView.setBoundsOrigin(origin)
        scrollView.reflectScrolledClipView(scrollView.contentView)
        lastScrollOrigin = origin
        isApplyingProgrammaticOrigin = false
    }

    @objc private func handleClipBoundsDidChange(_ notification: Notification) {
        guard !isRecenteringHorizontal, !isApplyingProgrammaticOrigin else { return }
        let origin = scrollView.contentView.bounds.origin
        let xChanged = abs(origin.x - lastScrollOrigin.x) > 0.01
        let yChanged = abs(origin.y - lastScrollOrigin.y) > 0.01
        guard xChanged || yChanged else { return }
        lastScrollOrigin = origin

        if xChanged {
            headerTrackView.frame.origin.x = -origin.x
            allDayTrackView.frame.origin.x = -origin.x
            gridCanvasView.horizontalOffset = origin.x
            updateVisibleCardRangeAndFrames(forceReposition: false)
        }
        if yChanged {
            timeAxisView.verticalOffset = origin.y
            timeAxisView.needsDisplay = true
            gridCanvasView.verticalOffset = origin.y
        }
        gridCanvasView.needsDisplay = true
    }

    // MARK: - Header & All-Day Builders

    private func rebuildHeaderColumns() {
        headerColumnViews.forEach { $0.removeFromSuperview() }
        headerColumnViews.removeAll(keepingCapacity: true)

        for column in timelineLayout.columns {
            let colView = MacTimelineHeaderColumnView()
            let isToday = calendar.isDateInToday(column.day)
            let weekdayNum = calendar.component(.weekday, from: column.day)
            let isWeekend = weekdayNum == 1 || weekdayNum == 7
            let weekdayText = column.day.formatted(
                Date.FormatStyle().weekday(.abbreviated).locale(language.locale)
            )
            let dayNum = "\(calendar.component(.day, from: column.day))"
            colView.configure(
                weekdayText: weekdayText,
                dayNumberText: dayNum,
                isToday: isToday,
                isWeekend: isWeekend
            )
            headerTrackView.addSubview(colView)
            headerColumnViews.append(colView)
        }
    }

    private func rebuildAllDayStrip() {
        allDayHostViews.forEach { $0.removeFromSuperview() }
        allDayHostViews.removeAll(keepingCapacity: true)
        allDayColumnContainers.forEach { $0.removeFromSuperview() }
        allDayColumnContainers.removeAll(keepingCapacity: true)

        guard timelineLayout.hasAnyAllDayEvents else { return }

        for column in timelineLayout.columns {
            let container = NSView()
            container.wantsLayer = true
            let leftLine = NSView(frame: NSRect(x: 0, y: 0, width: 1, height: 100))
            leftLine.autoresizingMask = [.height]
            leftLine.wantsLayer = true
            leftLine.layer?.backgroundColor = MacTimelinePalette.gridCGColor
            container.addSubview(leftLine)

            let events = column.allDayEvents
            let hasOverflow = events.count > 3
            let visibleItems = hasOverflow ? Array(events.prefix(2)) : Array(events.prefix(3))
            var y: CGFloat = 4
            for item in visibleItems {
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
                host.frame = NSRect(x: 4, y: y, width: max(10, dayWidth - 8), height: 20)
                host.autoresizingMask = [.width]
                container.addSubview(host)
                allDayHostViews.append(host)
                y += 23
            }

            if hasOverflow {
                let remaining = Array(events.dropFirst(2))
                let overflowView = MacAllDayOverflowMenuView(
                    items: remaining,
                    language: language,
                    onSelect: { [weak self] item in
                        guard let self else { return }
                        let rectInScroll = self.scrollView.convert(container.bounds, from: container)
                        self.presentPopover(for: .edit(item), anchorRectInScrollView: rectInScroll)
                    }
                )
                let host = NSHostingView(rootView: overflowView)
                host.frame = NSRect(x: 4, y: y, width: max(10, dayWidth - 8), height: 20)
                host.autoresizingMask = [.width]
                container.addSubview(host)
                allDayHostViews.append(host)
            }

            allDayTrackView.addSubview(container)
            allDayColumnContainers.append(container)
        }
    }

    // MARK: - Virtualized Event Cards

    private func visibleColumnRangeWithOverscan() -> Range<Int> {
        guard !timelineLayout.columns.isEmpty else { return 0..<0 }
        let width = max(1, dayWidth)
        let originX = scrollView.contentView.bounds.origin.x
        let viewportWidth = scrollView.contentView.bounds.width
        let firstVisible = Int(floor(originX / width))
        let lastVisible = Int(ceil((originX + viewportWidth) / width))
        let lower = max(0, firstVisible - 2)
        let upper = min(timelineLayout.columns.count, max(lower, lastVisible + 2))
        return lower..<upper
    }

    private func clearMountedCards() {
        for entry in mountedCards.values {
            entry.host.removeFromSuperview()
        }
        mountedCards.removeAll(keepingCapacity: true)
        mountedCardRange = nil
    }

    private func cardMetrics(for height: CGFloat, block: ScheduleTimelineBlock) -> ScheduleTimelineCardMetrics {
        ScheduleTimelineEngine.cardMetrics(
            blockHeight: Double(height),
            hasRoom: !block.event.effectiveRoom.isEmpty,
            style: .macos
        )
    }

    private func updateVisibleCardRangeAndFrames(forceReposition: Bool = false) {
        let targetRange = visibleColumnRangeWithOverscan()
        if mountedCardRange != targetRange {
            mountedCardRange = targetRange

            var desiredIDs: Set<ScheduleTimelineBlock.ID> = []
            for colIndex in targetRange {
                for block in timelineLayout.columns[colIndex].blocks {
                    desiredIDs.insert(block.id)
                }
            }

            for (id, entry) in mountedCards where !desiredIDs.contains(id) {
                entry.host.removeFromSuperview()
                mountedCards.removeValue(forKey: id)
            }

            for colIndex in targetRange {
                for block in timelineLayout.columns[colIndex].blocks {
                    let frame = frameForBlock(block, columnIndex: colIndex)
                    if let existing = mountedCards[block.id] {
                        let needsRootUpdate = forceReposition
                            || cardMetrics(for: existing.lastBlockHeight, block: existing.block)
                                != cardMetrics(for: frame.height, block: block)
                        if needsRootUpdate {
                            existing.host.rootView = makeCardView(block: block, blockHeight: frame.height)
                        }
                        existing.host.frame = frame
                        mountedCards[block.id] = MountedCardEntry(
                            host: existing.host,
                            columnIndex: colIndex,
                            block: block,
                            lastBlockHeight: frame.height
                        )
                    } else {
                        let cardView = makeCardView(block: block, blockHeight: frame.height)
                        let host = NSHostingView(rootView: cardView)
                        host.frame = frame
                        cardsLayer.addSubview(host)
                        mountedCards[block.id] = MountedCardEntry(
                            host: host,
                            columnIndex: colIndex,
                            block: block,
                            lastBlockHeight: frame.height
                        )
                    }
                }
            }
        } else if forceReposition {
            repositionMountedCards(forceRootViewUpdate: true)
        }
        updateDraftPreviewFrame()
    }

    private func repositionMountedCards(forceRootViewUpdate: Bool = false) {
        for (id, entry) in mountedCards {
            let frame = frameForBlock(entry.block, columnIndex: entry.columnIndex)
            entry.host.frame = frame
            let needsRootUpdate = forceRootViewUpdate
                || cardMetrics(for: entry.lastBlockHeight, block: entry.block)
                    != cardMetrics(for: frame.height, block: entry.block)
            if needsRootUpdate {
                entry.host.rootView = makeCardView(block: entry.block, blockHeight: frame.height)
            }
            mountedCards[id] = MountedCardEntry(
                host: entry.host,
                columnIndex: entry.columnIndex,
                block: entry.block,
                lastBlockHeight: frame.height
            )
        }
        updateDraftPreviewFrame()
    }

    private func makeCardView(block: ScheduleTimelineBlock, blockHeight: CGFloat) -> MacTimelineEventCard<AnyView> {
        let menuBuilder = contextMenuBuilder
        return MacTimelineEventCard(
            block: block,
            blockHeight: blockHeight,
            language: language,
            calendar: calendar,
            onSelect: { [weak self] in
                guard let self else { return }
                let rectInCards = self.mountedCards[block.id]?.host.frame ?? self.frameForBlock(block, columnIndex: block.columnIndex)
                let rectInScroll = self.scrollView.convert(rectInCards, from: self.cardsLayer)
                self.presentPopover(for: .edit(block.event), anchorRectInScrollView: rectInScroll)
            },
            contextMenuBuilder: { item in
                menuBuilder(item)
            }
        )
    }

    private func frameForBlock(_ block: ScheduleTimelineBlock, columnIndex: Int) -> NSRect {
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
        let x = CGFloat(columnIndex) * colWidth + clampedLocalX
        let y = gridTopInset + CGFloat(block.startMinute - timelineLayout.startHour * 60) / 60.0 * hourHeight
        let rawHeight = CGFloat(block.visualEndMinute - block.startMinute) / 60.0 * hourHeight
        let height = max(block.isPointInTime ? 32 : 20, rawHeight - 1.5)
        return NSRect(x: x, y: y, width: clampedWidth, height: height)
    }

    // MARK: - Zoom & Horizontal Day Sliding

    @objc private func handleDoubleClickResetZoom() {
        let newHeight = defaultHourHeight
        let oldHeight = hourHeight
        guard abs(newHeight - oldHeight) > 0.1 else { return }

        let viewportMidY = scrollView.contentView.bounds.height * 0.5
        let newContentHeight = max(bodyContainer.bounds.height, gridTopInset + CGFloat(timelineLayout.totalHours) * newHeight + gridBottomInset)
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
        repositionMountedCards()
        let nextOrigin = NSPoint(x: scrollView.contentView.bounds.origin.x, y: CGFloat(targetY))
        applyScrollOrigin(nextOrigin)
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
        let newContentHeight = max(bodyContainer.bounds.height, gridTopInset + CGFloat(timelineLayout.totalHours) * newHeight + gridBottomInset)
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
        repositionMountedCards()
        let nextOrigin = NSPoint(x: clipView.bounds.origin.x, y: CGFloat(targetY))
        applyScrollOrigin(nextOrigin)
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
            horizontalSnapIsDiscrete = false
            discreteWheelTargetShift = 0
            horizontalGlideActive = false
            stopHorizontalDisplayLink()
            ignoreHorizontalMomentumUntilNextGesture = false
            horizontalMotionState = .dragging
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
            horizontalGestureStartX = centerOffsetX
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

        let minAllowedX = max(0, horizontalGestureStartX - 7 * colWidth)
        let maxAllowedX = min(max(0, documentContainer.bounds.width - scrollView.contentView.bounds.width), horizontalGestureStartX + 7 * colWidth)
        let currentOrigin = scrollView.contentView.bounds.origin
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
        let nextX = max(minAllowedX, min(maxAllowedX, currentOrigin.x + step))

        if abs(step) > 0.001 {
            let nextOrigin = NSPoint(x: nextX, y: currentOrigin.y)
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            applyScrollOrigin(nextOrigin)
            headerTrackView.frame.origin.x = -nextX
            allDayTrackView.frame.origin.x = -nextX
            gridCanvasView.horizontalOffset = nextX
            gridCanvasView.needsDisplay = true
            CATransaction.commit()
            updateVisibleCardRangeAndFrames(forceReposition: false)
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
        } else if !momentumPhase.isEmpty && (nextX <= minAllowedX + 0.5 || nextX >= maxAllowedX - 0.5) {
            ignoreHorizontalMomentumUntilNextGesture = true
            commitHorizontalSnap()
        }
    }

    private func retargetDiscreteWheel(deltaX: CGFloat) {
        horizontalVelocity = 0
        if horizontalMotionState == .idle || !horizontalSnapIsDiscrete {
            discreteWheelTargetShift = Int(((scrollView.contentView.bounds.origin.x - centerOffsetX) / max(1, dayWidth)).rounded())
        }
        horizontalMotionState = .decelerating
        discreteWheelTargetShift += deltaX >= 0 ? -1 : 1
        discreteWheelTargetShift = max(-max(1, min(7, bufferEachSide)), min(max(1, min(7, bufferEachSide)), discreteWheelTargetShift))
        startHorizontalGlide(targetShift: discreteWheelTargetShift, isDiscrete: true)
    }

    private func startHorizontalGlide(targetShift explicitShift: Int? = nil, isDiscrete: Bool = false) {
        horizontalGlideActive = false
        stopHorizontalDisplayLink()
        let initialVelocity = horizontalVelocity
        let startX = scrollView.contentView.bounds.origin.x
        let colWidth = max(1, dayWidth)
        let maxDays = max(1, min(7, bufferEachSide))
        let currentDays = Double((startX - centerOffsetX) / colWidth)
        let projectedDays = currentDays + Double(initialVelocity * 0.099 / colWidth)
        let shift = explicitShift ?? ScheduleTimelineEngine.clampedDayShift(projectedDays: projectedDays, maxDays: maxDays, snapThreshold: 0.22, velocityHint: Double(initialVelocity / 1000))
        let targetX = max(0, min(max(0, documentContainer.bounds.width - scrollView.contentView.bounds.width), centerOffsetX + CGFloat(shift) * colWidth))
        let distance = targetX - startX
        let velocity = initialVelocity * distance > 0 ? initialVelocity : 0
        let k = abs(distance) > 0.0001 ? max(10.05, abs(velocity / distance)) : 10.05
        horizontalGlideStarted = CACurrentMediaTime()
        horizontalGlideStartX = startX
        horizontalGlideTargetX = targetX
        horizontalGlideSpeed = velocity
        horizontalGlideTau = k
        horizontalGlideActive = true
        horizontalSnapShift = shift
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
        let t = CGFloat(elapsed)
        let d = horizontalGlideTargetX - horizontalGlideStartX
        let k = horizontalGlideTau
        let x = horizontalGlideTargetX - (d + (k * d - horizontalGlideSpeed) * t) * exp(-k * t)
        setHorizontalOrigin(x)
        let scale = max(1, window?.backingScaleFactor ?? 1)
        if elapsed >= 1.2 || abs(horizontalGlideTargetX - x) <= 0.5 / scale {
            setHorizontalOrigin(horizontalGlideTargetX)
            horizontalGlideActive = false
            stopHorizontalDisplayLink()
            horizontalMotionState = .idle
            let shift = horizontalSnapShift
            if horizontalSnapIsDiscrete { discreteWheelTargetShift = 0 }
            if shift != 0 { onShiftDays?(shift) } else { recenterHorizontalOffset() }
        }
    }

    private func stopHorizontalDisplayLink() {
        horizontalDisplayLink?.invalidate()
        horizontalDisplayLink = nil
        horizontalDisplayLinkProxy = nil
    }

    private func setHorizontalOrigin(_ x: CGFloat) {
        let origin = NSPoint(x: x, y: scrollView.contentView.bounds.origin.y)
        applyScrollOrigin(origin)
        headerTrackView.frame.origin.x = -x
        allDayTrackView.frame.origin.x = -x
        gridCanvasView.horizontalOffset = x
        gridCanvasView.needsDisplay = true
        updateVisibleCardRangeAndFrames(forceReposition: false)
    }

    private func commitHorizontalSnap() {
        guard horizontalMotionState != .idle else { return }
        horizontalMotionState = .idle

        let colWidth = max(1, dayWidth)
        let currentOrigin = scrollView.contentView.bounds.origin
        let projectedDays = Double((currentOrigin.x - centerOffsetX) / colWidth)
        let shift = ScheduleTimelineEngine.clampedDayShift(
            projectedDays: projectedDays,
            maxDays: max(1, min(7, bufferEachSide)),
            snapThreshold: 0.22
        )
        let targetX = max(0, min(max(0, documentContainer.bounds.width - scrollView.contentView.bounds.width), centerOffsetX + CGFloat(shift) * colWidth))

        if abs(currentOrigin.x - targetX) > 1.0 {
            horizontalMotionState = .decelerating
            startHorizontalGlide(targetShift: shift)
        } else if shift != 0 {
            onShiftDays?(shift)
        } else {
            recenterHorizontalOffset()
        }
    }

    // MARK: - Create / Edit Popover & Draft Interactions

    private var dragSession: (columnIndex: Int, anchorMinute: Int)?

    private func handleEmptySlotDoubleClick(at point: NSPoint) {
        guard canAddEvent else { return }
        let colIndex = Int(floor(point.x / max(1, dayWidth)))
        guard colIndex >= 0, colIndex < timelineLayout.columns.count else { return }

        let maxEndMin = min(1440, timelineLayout.endHour * 60)
        let rawStart = ScheduleTimelineEngine.snappedMinute(
            yOffset: Double(point.y - gridTopInset),
            hourHeight: Double(hourHeight),
            startHour: timelineLayout.startHour,
            endHour: timelineLayout.endHour,
            snapMinutes: 15,
            rounding: .down
        )
        let startMin = min(rawStart, maxEndMin - 15)
        let endMin = min(maxEndMin, startMin + 60)
        presentDraftAndCreatePopover(columnIndex: colIndex, startMinute: startMin, endMinute: endMin)
    }

    private func handleEmptySlotDragBegan(at point: NSPoint) -> Bool {
        dismissActivePopover(clearDraft: true)
        let colIndex = Int(floor(point.x / max(1, dayWidth)))
        guard canAddEvent, colIndex >= 0, colIndex < timelineLayout.columns.count else {
            dragSession = nil
            return false
        }
        let anchorMin = ScheduleTimelineEngine.snappedMinute(
            yOffset: Double(point.y - gridTopInset),
            hourHeight: Double(hourHeight),
            startHour: timelineLayout.startHour,
            endHour: timelineLayout.endHour,
            snapMinutes: 15,
            rounding: .down
        )
        dragSession = (colIndex, anchorMin)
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
            startHour: timelineLayout.startHour,
            endHour: timelineLayout.endHour,
            snapMinutes: 15,
            rounding: .toNearestOrAwayFromZero
        )
        let range = ScheduleTimelineEngine.dragRangeMinutes(
            anchorMinute: drag.anchorMinute,
            currentMinute: currentMin,
            minDurationMinutes: 15,
            startHour: timelineLayout.startHour,
            endHour: timelineLayout.endHour
        )
        activeDraftSlot = DraftTimeSlot(columnIndex: drag.columnIndex, startMinute: range.start, endMinute: range.end)
        updateDraftPreviewFrame()
    }

    private func handleEmptySlotDragEnded() {
        let finalSlot = activeDraftSlot
        dragSession = nil
        if let finalSlot {
            presentDraftAndCreatePopover(
                columnIndex: finalSlot.columnIndex,
                startMinute: finalSlot.startMinute,
                endMinute: finalSlot.endMinute
            )
        } else {
            clearDraftPreview()
        }
    }

    private func presentDraftAndCreatePopover(columnIndex: Int, startMinute: Int, endMinute: Int) {
        guard columnIndex >= 0, columnIndex < timelineLayout.columns.count else { return }
        activeDraftSlot = DraftTimeSlot(columnIndex: columnIndex, startMinute: startMinute, endMinute: endMinute)
        updateDraftPreviewFrame()

        let dayStart = calendar.startOfDay(for: timelineLayout.columns[columnIndex].day)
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
        let x = CGFloat(slot.columnIndex) * colWidth + 2
        let y = gridTopInset + CGFloat(slot.startMinute - timelineLayout.startHour * 60) / 60.0 * hourHeight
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
private final class MacTimelineDraftPreviewView: NSView {
    private let stripe = NSView()
    private let timeLabel = NSTextField(labelWithString: "")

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
            layer?.backgroundColor = NSColor.systemGreen.withAlphaComponent(0.18).cgColor
            layer?.borderColor = NSColor.systemGreen.withAlphaComponent(0.55).cgColor
            stripe.layer?.backgroundColor = NSColor.systemGreen.cgColor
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

    func configure(startMinute: Int, endMinute: Int) {
        let sh = startMinute / 60
        let sm = startMinute % 60
        let eh = (endMinute / 60) % 24
        let em = endMinute % 60
        let endLabel = endMinute >= 1440 ? "24:00" : String(format: "%02d:%02d", eh, em)
        timeLabel.stringValue = String(format: "%02d:%02d – %@", sh, sm, endLabel)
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
private final class MacFlippedContainerView: NSView {
    override var isFlipped: Bool { true }
}

@MainActor
private final class MacFlippedClipView: NSClipView {
    override var isFlipped: Bool { true }
}

@MainActor
private final class MacTimelineScrollView: NSScrollView {
    var onMagnify: ((_ magnification: CGFloat, _ locationInWindow: NSPoint) -> Void)?
    var onCommandScroll: ((_ deltaY: CGFloat, _ hasPrecise: Bool, _ locationInWindow: NSPoint) -> Void)?
    var shouldInterceptHorizontalScroll: (() -> Bool)?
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

        if event.phase == .began && !event.modifierFlags.contains(.shift) &&
            abs(event.scrollingDeltaY) >= abs(event.scrollingDeltaX) * 1.25 {
            onBeginVerticalGesture?()
            super.scrollWheel(with: event)
            return
        }

        if shouldInterceptHorizontalScroll?() == true &&
            (event.phase == .ended || event.phase == .cancelled || !event.momentumPhase.isEmpty) {
            let primaryDelta = abs(event.scrollingDeltaX) >= abs(event.scrollingDeltaY)
                ? event.scrollingDeltaX
                : (event.modifierFlags.contains(.shift) ? event.scrollingDeltaY : 0)
            onHorizontalPan?(primaryDelta, event.phase, event.momentumPhase, event.hasPreciseScrollingDeltas, event.timestamp)
            return
        }

        if event.modifierFlags.contains(.shift) {
            let primaryDelta = abs(event.scrollingDeltaX) >= abs(event.scrollingDeltaY)
                ? event.scrollingDeltaX
                : event.scrollingDeltaY
            onHorizontalPan?(primaryDelta, event.phase, event.momentumPhase, event.hasPreciseScrollingDeltas, event.timestamp)
            return
        }

        if abs(event.scrollingDeltaX) > abs(event.scrollingDeltaY) * 1.25 && abs(event.scrollingDeltaX) > 0.2 {
            onHorizontalPan?(event.scrollingDeltaX, event.phase, event.momentumPhase, event.hasPreciseScrollingDeltas, event.timestamp)
            return
        }

        super.scrollWheel(with: event)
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
    var horizontalOffset: CGFloat = 0
    var verticalOffset: CGFloat = 0
    var totalColumnCount: Int = 21
    var todayColumnIndexes: [Int] = []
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

        // Vertical column separators (visible viewport slice only)
        ctx.setLineWidth(hairline)
        ctx.setStrokeColor(gridColor)
        let safeDayWidth = max(1, dayWidth)
        let firstCol = max(0, Int(floor(horizontalOffset / safeDayWidth)))
        let lastCol = min(totalColumnCount, Int(ceil((horizontalOffset + bounds.width) / safeDayWidth)))
        if firstCol <= lastCol {
            for col in firstCol...lastCol {
                let rawX = CGFloat(col) * dayWidth - horizontalOffset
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
        if !todayColumnIndexes.isEmpty,
           let currentMinutes = ScheduleTimelineEngine.currentTimeMinutes(
                now: Date(),
                startHour: startHour,
                endHour: endHour,
                calendar: calendar
           ) {
            let y = min(gridBottomY, gridTopInset + CGFloat(currentMinutes - Double(startHour * 60)) / 60.0 * hourHeight - verticalOffset)
            guard y >= -6 && y <= bounds.height + 6 else { return }

            ctx.setLineWidth(1.0)
            ctx.setStrokeColor(NSColor.systemRed.withAlphaComponent(0.24).cgColor)
            ctx.move(to: CGPoint(x: 0, y: y))
            ctx.addLine(to: CGPoint(x: bounds.width, y: y))
            ctx.strokePath()

            for colIndex in todayColumnIndexes {
                let startX = CGFloat(colIndex) * dayWidth - horizontalOffset
                let endX = startX + dayWidth
                guard endX >= -6 && startX <= bounds.width + 6 else { continue }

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
}
