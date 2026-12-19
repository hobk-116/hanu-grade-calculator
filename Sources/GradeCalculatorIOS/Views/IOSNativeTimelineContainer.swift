import SwiftUI
import UIKit
import GradeCalculatorCore

struct IOSNativeTimelineContainer<MenuContent: View>: UIViewControllerRepresentable {
    let layout: ScheduleTimelineWeekLayout
    let visibleCount: Int
    let bufferEachSide: Int
    let selectedDay: Date
    let calendar: Calendar
    let language: AppLanguage
    let canAddEvent: Bool
    let scrollToNowTrigger: Int
    @Binding var savedHourHeight: Double
    let onSelectDay: (Date) -> Void
    let onSelectEvent: (AcademicEventWithCourse) -> Void
    let onTapEmptySlot: (Date) -> Void
    let onShiftDays: (Int) -> Void
    @ViewBuilder let contextMenuBuilder: (AcademicEventWithCourse) -> MenuContent

    func makeUIViewController(context: Context) -> IOSTimelineViewController<MenuContent> {
        let controller = IOSTimelineViewController<MenuContent>(
            initialHourHeight: CGFloat(savedHourHeight),
            calendar: calendar,
            language: language,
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
            layout: layout,
            visibleCount: visibleCount,
            bufferEachSide: bufferEachSide,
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
            onShiftDays: onShiftDays,
            contextMenuBuilder: contextMenuBuilder
        )
    }
}

@MainActor
final class IOSTimelineViewController<MenuContent: View>: UIViewController, UIScrollViewDelegate, UIGestureRecognizerDelegate {
    private let timeAxisWidth: CGFloat = 54
    private let headerHeight: CGFloat = 38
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
                totalHours: layout.totalHours,
                gridTopInset: Double(gridTopInset),
                gridBottomInset: Double(gridBottomInset),
                floorHourHeight: Double(floorHourHeight),
                maxHourHeight: Double(defaultHourHeight),
                fallbackHourHeight: Double(fallbackMinHourHeight)
            )
        )
    }

    private var layout = ScheduleTimelineWeekLayout(startHour: 0, endHour: 24, columns: [])
    private var visibleCount: Int = 3
    private var bufferEachSide: Int = 7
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
    private var onShiftDays: ((Int) -> Void)?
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

    private var headerColumnViews: [IOSTimelineHeaderColumnView] = []
    private var allDayColumnContainers: [UIView] = []
    private var allDayHostControllers: [UIViewController] = []
    private var mountedCards: [ScheduleTimelineBlock.ID: MountedCardEntry] = [:]
    private var mountedCardRange: Range<Int>?

    private var lastViewportWidth: CGFloat = 0
    private var lastScrollOrigin: CGPoint = .zero
    private var didInitialAutoScroll = false
    private var isRecenteringHorizontal = false
    private var dragStartOffsetX: CGFloat = 0
    private var pinchBaseHourHeight: CGFloat = 58
    private var minuteTask: Task<Void, Never>?
    private var currentAllDayHeight: CGFloat = 0
    private var lastObservedDay: Date

    private struct MountedCardEntry {
        let controller: UIHostingController<IOSTimelineEventCard<MenuContent>>
        let columnIndex: Int
        let block: ScheduleTimelineBlock
        let lastBlockSize: CGSize
    }

    init(
        initialHourHeight: CGFloat,
        calendar: Calendar,
        language: AppLanguage,
        contextMenuBuilder: @escaping (AcademicEventWithCourse) -> MenuContent
    ) {
        self.hourHeight = max(floorHourHeight, min(maxHourHeight, initialHourHeight))
        self.calendar = calendar
        self.language = language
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
        allDayContainer.isHidden = true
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
            refreshCurrentTimeDrawing()
        }
    }

    private func refreshCurrentTimeDrawing() {
        timeAxisView.setNeedsDisplay()
        gridCanvasView.setNeedsDisplay()
    }

    func update(
        layout: ScheduleTimelineWeekLayout,
        visibleCount: Int,
        bufferEachSide: Int,
        selectedDay: Date,
        calendar: Calendar,
        language: AppLanguage,
        canAddEvent: Bool,
        scrollToNowTrigger: Int,
        onCommitHourHeight: @escaping (Double) -> Void,
        onSelectDay: @escaping (Date) -> Void,
        onSelectEvent: @escaping (AcademicEventWithCourse) -> Void,
        onTapEmptySlot: @escaping (Date) -> Void,
        onShiftDays: @escaping (Int) -> Void,
        contextMenuBuilder: @escaping (AcademicEventWithCourse) -> MenuContent
    ) {
        let oldStartHour = self.layout.startHour
        let layoutChanged = self.layout != layout || self.visibleCount != visibleCount || self.bufferEachSide != bufferEachSide
        let dayChanged = !self.calendar.isDate(self.selectedDay, inSameDayAs: selectedDay) || self.language != language

        self.layout = layout
        self.visibleCount = max(1, visibleCount)
        self.bufferEachSide = max(0, bufferEachSide)
        self.selectedDay = selectedDay
        self.calendar = calendar
        self.language = language
        self.canAddEvent = canAddEvent
        self.onCommitHourHeight = onCommitHourHeight
        self.onSelectDay = onSelectDay
        self.onSelectEvent = onSelectEvent
        self.onTapEmptySlot = onTapEmptySlot
        self.onShiftDays = onShiftDays
        self.contextMenuBuilder = contextMenuBuilder

        cornerLabel.text = timeZoneShortLabel
        allDayTitleLabel.text = language.pick("Cả ngày", "All-day")

        if layoutChanged || dayChanged {
            rebuildHeaderColumns()
            rebuildAllDayStrip()
            clearMountedCards()

            if oldStartHour != layout.startHour, didInitialAutoScroll {
                let deltaY = CGFloat(oldStartHour - layout.startHour) * hourHeight
                scrollView.contentOffset.y = max(0, scrollView.contentOffset.y + deltaY)
            }
        }

        let triggerScrolled = scrollToNowTrigger != lastScrollToNowTrigger
        if triggerScrolled {
            lastScrollToNowTrigger = scrollToNowTrigger
        }

        layoutContainers(forceCardSync: false)

        if !scrollView.isDragging && !scrollView.isDecelerating &&
            (layoutChanged || abs(scrollView.contentOffset.x - centerOffsetX) > 0.5) {
            recenterHorizontalOffset()
        } else if layoutChanged || dayChanged {
            updateVisibleCardRangeAndFrames(forceReposition: true)
        }

        if triggerScrolled && didInitialAutoScroll {
            scrollToInitialTime(animated: true)
        }
    }

    private var dayWidth: CGFloat {
        let available = max(1, view.bounds.width - timeAxisWidth)
        return available / CGFloat(max(1, visibleCount))
    }

    private var centerOffsetX: CGFloat {
        CGFloat(bufferEachSide) * dayWidth
    }

    private var totalGridHeight: CGFloat {
        gridTopInset + CGFloat(layout.totalHours) * hourHeight + gridBottomInset
    }

    private var timeZoneShortLabel: String {
        let seconds = calendar.timeZone.secondsFromGMT(for: selectedDay)
        let hours = seconds / 3600
        let sign = seconds >= 0 ? "+" : "-"
        return "GMT\(sign)\(abs(hours))"
    }

    private func layoutContainers(forceCardSync: Bool) {
        let bounds = view.bounds
        guard bounds.width > 0, bounds.height > 0 else { return }

        let widthChanged = abs(bounds.width - lastViewportWidth) > 0.5
        lastViewportWidth = bounds.width

        let allDayHeight: CGFloat = layout.hasAnyAllDayEvents ? computeAllDayHeight() : 0
        currentAllDayHeight = allDayHeight

        headerContainer.frame = CGRect(x: 0, y: 0, width: bounds.width, height: headerHeight)
        cornerLabel.frame = CGRect(x: 4, y: 0, width: timeAxisWidth - 10, height: headerHeight)
        headerClipView.frame = CGRect(x: timeAxisWidth, y: 0, width: bounds.width - timeAxisWidth, height: headerHeight)
        let hairline = 1 / max(1, view.traitCollection.displayScale)
        headerSeparator.frame = CGRect(x: 0, y: headerHeight - hairline * 0.5, width: bounds.width, height: hairline)

        if allDayHeight > 0 {
            allDayContainer.isHidden = false
            allDayContainer.frame = CGRect(x: 0, y: headerHeight, width: bounds.width, height: allDayHeight)
            allDayTitleLabel.frame = CGRect(x: 4, y: 6, width: timeAxisWidth - 10, height: 16)
            allDayClipView.frame = CGRect(x: timeAxisWidth, y: 0, width: bounds.width - timeAxisWidth, height: allDayHeight)
            allDaySeparator.frame = CGRect(x: 0, y: allDayHeight - hairline * 0.5, width: bounds.width, height: hairline)
        } else {
            allDayContainer.isHidden = true
            allDayContainer.frame = .zero
        }

        let bodyTop = headerHeight + allDayHeight
        let bodyHeight = max(1, bounds.height - bodyTop)
        bodyContainer.frame = CGRect(x: 0, y: bodyTop, width: bounds.width, height: bodyHeight)

        let colWidth = dayWidth
        let totalCols = max(1, layout.columns.count)
        let contentWidth = CGFloat(totalCols) * colWidth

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

        headerTrackView.frame = CGRect(x: -scrollView.contentOffset.x, y: 0, width: contentWidth, height: headerHeight)
        for (idx, colView) in headerColumnViews.enumerated() {
            colView.frame = CGRect(x: CGFloat(idx) * colWidth, y: 0, width: colWidth, height: headerHeight)
        }

        if allDayHeight > 0 {
            allDayTrackView.frame = CGRect(x: -scrollView.contentOffset.x, y: 0, width: contentWidth, height: allDayHeight)
            for (idx, colContainer) in allDayColumnContainers.enumerated() {
                colContainer.frame = CGRect(x: CGFloat(idx) * colWidth, y: 0, width: colWidth, height: allDayHeight)
            }
        }

        syncDrawingProperties()

        if !didInitialAutoScroll {
            didInitialAutoScroll = true
            recenterHorizontalOffset()
            scrollToInitialTime(animated: false)
        } else if widthChanged && !scrollView.isDragging && !scrollView.isDecelerating {
            recenterHorizontalOffset()
        }

        if forceCardSync || widthChanged {
            updateVisibleCardRangeAndFrames(forceReposition: true)
        }
    }

    private func computeAllDayHeight() -> CGFloat {
        let maxCount = layout.columns.map(\.allDayEvents.count).max() ?? 0
        guard maxCount > 0 else { return 0 }
        let visibleRows = min(3, maxCount)
        return CGFloat(visibleRows) * 22 + CGFloat(max(0, visibleRows - 1)) * 3 + 8
    }

    private func syncDrawingProperties() {
        timeAxisView.startHour = layout.startHour
        timeAxisView.endHour = layout.endHour
        timeAxisView.hourHeight = hourHeight
        timeAxisView.verticalOffset = scrollView.contentOffset.y
        timeAxisView.calendar = calendar
        timeAxisView.showCurrentTimeBadge = layout.columns.contains { calendar.isDateInToday($0.day) }
        timeAxisView.setNeedsDisplay()

        gridCanvasView.startHour = layout.startHour
        gridCanvasView.endHour = layout.endHour
        gridCanvasView.hourHeight = hourHeight
        gridCanvasView.dayWidth = dayWidth
        gridCanvasView.horizontalOffset = scrollView.contentOffset.x
        gridCanvasView.verticalOffset = scrollView.contentOffset.y
        gridCanvasView.totalColumnCount = max(1, layout.columns.count)
        gridCanvasView.todayColumnIndexes = layout.columns.enumerated().compactMap { idx, col in
            calendar.isDateInToday(col.day) ? idx : nil
        }
        gridCanvasView.calendar = calendar
        gridCanvasView.setNeedsDisplay()
    }

    private func recenterHorizontalOffset() {
        let targetX = centerOffsetX
        isRecenteringHorizontal = true
        UIView.performWithoutAnimation {
            let targetOrigin = CGPoint(x: targetX, y: scrollView.contentOffset.y)
            scrollView.setContentOffset(targetOrigin, animated: false)
            lastScrollOrigin = targetOrigin
            headerTrackView.frame.origin.x = -targetX
            allDayTrackView.frame.origin.x = -targetX
            gridCanvasView.horizontalOffset = targetX
            gridCanvasView.setNeedsDisplay()
        }
        isRecenteringHorizontal = false
        updateVisibleCardRangeAndFrames(forceReposition: true)
    }

    private func scrollToInitialTime(animated: Bool) {
        guard scrollView.bounds.height > 0 else { return }
        let containsToday = layout.columns.contains { calendar.isDateInToday($0.day) }
        let rawY = ScheduleTimelineEngine.initialScrollOffsetY(
            layout: layout,
            hourHeight: Double(hourHeight),
            gridTopInset: Double(gridTopInset),
            containsToday: containsToday,
            calendar: calendar
        )
        let maxY = max(0, scrollView.contentSize.height - scrollView.bounds.height + scrollView.adjustedContentInset.bottom)
        let clampedY = max(-scrollView.adjustedContentInset.top, min(maxY, CGFloat(rawY)))
        scrollView.setContentOffset(CGPoint(x: scrollView.contentOffset.x, y: clampedY), animated: animated)
        syncDrawingProperties()
    }

    // MARK: - Header & All-Day Subviews

    private func rebuildHeaderColumns() {
        headerColumnViews.forEach { $0.removeFromSuperview() }
        headerColumnViews.removeAll(keepingCapacity: true)

        for (index, column) in layout.columns.enumerated() {
            let colView = IOSTimelineHeaderColumnView()
            let isToday = calendar.isDateInToday(column.day)
            let isSelected = calendar.isDate(column.day, inSameDayAs: selectedDay)
            let weekdayNum = calendar.component(.weekday, from: column.day)
            let isWeekend = weekdayNum == 1 || weekdayNum == 7
            let dayText: String
            if visibleCount == 1 {
                dayText = column.day.formatted(
                    Date.FormatStyle().weekday(.abbreviated).day(.twoDigits).month(.abbreviated).locale(language.locale)
                )
            } else {
                let shortWeekday = ScheduleWeekday(rawValue: weekdayNum)?.shortTitle(for: language) ?? ""
                dayText = "\(shortWeekday)"
            }
            let dayNum = "\(calendar.component(.day, from: column.day))"
            let accessibleDate = column.day.formatted(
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
                guard let self, index < self.layout.columns.count else { return }
                self.onSelectDay?(self.layout.columns[index].day)
            }
            headerTrackView.addSubview(colView)
            headerColumnViews.append(colView)
        }
    }

    private func rebuildAllDayStrip() {
        allDayHostControllers.forEach { controller in
            controller.willMove(toParent: nil)
            controller.view.removeFromSuperview()
            controller.removeFromParent()
        }
        allDayHostControllers.removeAll(keepingCapacity: true)
        allDayColumnContainers.forEach { $0.removeFromSuperview() }
        allDayColumnContainers.removeAll(keepingCapacity: true)

        guard layout.hasAnyAllDayEvents else { return }

        let rowHeight: CGFloat = 22
        let rowStep: CGFloat = 25
        for column in layout.columns {
            let colContainer = UIView()
            let events = column.allDayEvents
            let hasOverflow = events.count > 3
            let visibleItems = hasOverflow ? Array(events.prefix(2)) : Array(events.prefix(3))
            var y: CGFloat = 4

            for item in visibleItems {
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
                host.view.frame = CGRect(x: 3, y: y, width: max(10, dayWidth - 6), height: rowHeight)
                host.view.autoresizingMask = [.flexibleWidth]
                addChild(host)
                colContainer.addSubview(host.view)
                host.didMove(toParent: self)
                allDayHostControllers.append(host)
                y += rowStep
            }

            if hasOverflow {
                let remaining = Array(events.dropFirst(2))
                let overflowView = IOSAllDayOverflowMenuView(
                    items: remaining,
                    language: language,
                    onSelect: { [weak self] item in
                        self?.onSelectEvent?(item)
                    }
                )
                let host = UIHostingController(rootView: overflowView)
                host.view.backgroundColor = .clear
                host.view.frame = CGRect(x: 3, y: y, width: max(10, dayWidth - 6), height: rowHeight)
                host.view.autoresizingMask = [.flexibleWidth]
                addChild(host)
                colContainer.addSubview(host.view)
                host.didMove(toParent: self)
                allDayHostControllers.append(host)
            }

            allDayTrackView.addSubview(colContainer)
            allDayColumnContainers.append(colContainer)
        }
    }

    // MARK: - Virtualized Event Card Mounting

    private func visibleColumnRangeWithOverscan() -> Range<Int> {
        guard !layout.columns.isEmpty else { return 0..<0 }
        let width = max(1, dayWidth)
        let firstVisible = Int(floor(scrollView.contentOffset.x / width))
        let lastVisible = Int(ceil((scrollView.contentOffset.x + scrollView.bounds.width) / width))
        let lower = max(0, firstVisible - 2)
        let upper = min(layout.columns.count, max(lower, lastVisible + 2))
        return lower..<upper
    }

    private func clearMountedCards() {
        for entry in mountedCards.values {
            entry.controller.willMove(toParent: nil)
            entry.controller.view.removeFromSuperview()
            entry.controller.removeFromParent()
        }
        mountedCards.removeAll(keepingCapacity: true)
        mountedCardRange = nil
    }

    private func cardMetrics(for size: CGSize, block: ScheduleTimelineBlock) -> ScheduleTimelineCardMetrics {
        ScheduleTimelineEngine.cardMetrics(
            blockHeight: Double(size.height),
            blockWidth: Double(size.width),
            hasRoom: !block.event.effectiveRoom.isEmpty,
            hasAlias: !block.event.courseAlias.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
            style: .ios
        )
    }

    private func updateVisibleCardRangeAndFrames(forceReposition: Bool = false) {
        let targetRange = visibleColumnRangeWithOverscan()
        if mountedCardRange != targetRange {
            mountedCardRange = targetRange

            var desiredIDs: Set<ScheduleTimelineBlock.ID> = []
            for colIndex in targetRange {
                for block in layout.columns[colIndex].blocks {
                    desiredIDs.insert(block.id)
                }
            }

            for (id, entry) in mountedCards where !desiredIDs.contains(id) {
                entry.controller.willMove(toParent: nil)
                entry.controller.view.removeFromSuperview()
                entry.controller.removeFromParent()
                mountedCards.removeValue(forKey: id)
            }

            for colIndex in targetRange {
                for block in layout.columns[colIndex].blocks {
                    let frame = frameForBlock(block, columnIndex: colIndex)
                    if let existing = mountedCards[block.id] {
                        let needsRootUpdate = forceReposition
                            || cardMetrics(for: existing.lastBlockSize, block: existing.block)
                                != cardMetrics(for: frame.size, block: block)
                        if needsRootUpdate {
                            existing.controller.rootView = makeCardView(block: block, blockSize: frame.size)
                        }
                        existing.controller.view.frame = frame
                        mountedCards[block.id] = MountedCardEntry(
                            controller: existing.controller,
                            columnIndex: colIndex,
                            block: block,
                            lastBlockSize: frame.size
                        )
                    } else {
                        let cardView = makeCardView(block: block, blockSize: frame.size)
                        let host = UIHostingController(rootView: cardView)
                        host.view.backgroundColor = .clear
                        host.safeAreaRegions = []
                        host.view.frame = frame
                        addChild(host)
                        cardsLayer.addSubview(host.view)
                        host.didMove(toParent: self)
                        mountedCards[block.id] = MountedCardEntry(
                            controller: host,
                            columnIndex: colIndex,
                            block: block,
                            lastBlockSize: frame.size
                        )
                    }
                }
            }
        } else if forceReposition {
            repositionMountedCards(forceRootViewUpdate: true)
        }
    }

    private func repositionMountedCards(forceRootViewUpdate: Bool = false) {
        for (id, entry) in mountedCards {
            let frame = frameForBlock(entry.block, columnIndex: entry.columnIndex)
            entry.controller.view.frame = frame
            let needsRootUpdate = forceRootViewUpdate
                || cardMetrics(for: entry.lastBlockSize, block: entry.block)
                    != cardMetrics(for: frame.size, block: entry.block)
            if needsRootUpdate {
                entry.controller.rootView = makeCardView(block: entry.block, blockSize: frame.size)
            }
            mountedCards[id] = MountedCardEntry(
                controller: entry.controller,
                columnIndex: entry.columnIndex,
                block: entry.block,
                lastBlockSize: frame.size
            )
        }
    }

    private func makeCardView(block: ScheduleTimelineBlock, blockSize: CGSize) -> IOSTimelineEventCard<MenuContent> {
        let menuBuilder = self.contextMenuBuilder
        return IOSTimelineEventCard(
            block: block,
            blockWidth: blockSize.width,
            blockHeight: blockSize.height,
            language: language,
            calendar: calendar,
            onSelect: { [weak self] in
                self?.onSelectEvent?(block.event)
            },
            contextMenuBuilder: { item in
                menuBuilder(item)
            }
        )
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
        let y = gridTopInset + CGFloat(block.startMinute - layout.startHour * 60) / 60.0 * hourHeight
        let rawHeight = CGFloat(block.visualEndMinute - block.startMinute) / 60.0 * hourHeight
        let height = max(block.isPointInTime ? 34 : 22, rawHeight - 1.5)
        return CGRect(x: x, y: y, width: clampedWidth, height: height)
    }

    // MARK: - UIScrollViewDelegate

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        guard !isRecenteringHorizontal else { return }

        let origin = scrollView.contentOffset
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
            timeAxisView.setNeedsDisplay()
            gridCanvasView.verticalOffset = origin.y
        }
        gridCanvasView.setNeedsDisplay()
    }

    func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
        dragStartOffsetX = centerOffsetX
    }

    func scrollViewWillEndDragging(
        _ scrollView: UIScrollView,
        withVelocity velocity: CGPoint,
        targetContentOffset: UnsafeMutablePointer<CGPoint>
    ) {
        let currentX = scrollView.contentOffset.x
        let projectedX = targetContentOffset.pointee.x
        let colWidth = max(1, dayWidth)

        if abs(currentX - dragStartOffsetX) < 1.5 && abs(velocity.x) < 0.15 {
            targetContentOffset.pointee.x = dragStartOffsetX
            return
        }

        let projectedDays = Double((projectedX - dragStartOffsetX) / colWidth)
        let velocityHint = Double(velocity.x)
        let shift = ScheduleTimelineEngine.clampedDayShift(
            projectedDays: projectedDays,
            maxDays: 7,
            snapThreshold: 0.22,
            velocityHint: velocityHint
        )
        let clampedX = max(0, min(scrollView.contentSize.width - scrollView.bounds.width, dragStartOffsetX + CGFloat(shift) * colWidth))
        targetContentOffset.pointee.x = clampedX
    }

    func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) {
        commitHorizontalShiftIfSettled()
    }

    func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
        if !decelerate {
            commitHorizontalShiftIfSettled()
        }
    }

    private func commitHorizontalShiftIfSettled() {
        let colWidth = max(1, dayWidth)
        let deltaDays = Int(((scrollView.contentOffset.x - centerOffsetX) / colWidth).rounded())
        guard deltaDays != 0 else {
            if abs(scrollView.contentOffset.x - centerOffsetX) > 0.5 {
                recenterHorizontalOffset()
            }
            return
        }
        let clampedDelta = max(-7, min(7, deltaDays))
        onShiftDays?(clampedDelta)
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
            contentHeight: Double(gridTopInset + CGFloat(layout.totalHours) * newHeight + gridBottomInset),
            viewportHeight: Double(scrollView.bounds.height),
            topContentInset: Double(scrollView.adjustedContentInset.top),
            bottomContentInset: Double(scrollView.adjustedContentInset.bottom)
        )

        UIView.animate(withDuration: 0.22, delay: 0, options: [.curveEaseOut]) {
            self.hourHeight = newHeight
            self.layoutContainers(forceCardSync: false)
            self.scrollView.setContentOffset(CGPoint(x: self.scrollView.contentOffset.x, y: CGFloat(targetOffsetY)), animated: false)
        }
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
            let newContentHeight = max(scrollView.bounds.height, gridTopInset + CGFloat(layout.totalHours) * newHeight + gridBottomInset)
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
                let totalCols = max(1, layout.columns.count)
                let contentWidth = CGFloat(totalCols) * dayWidth
                contentContainer.frame = CGRect(x: 0, y: 0, width: contentWidth, height: newContentHeight)
                cardsLayer.frame = contentContainer.bounds
                scrollView.contentSize = CGSize(width: contentWidth, height: newContentHeight)
                let nextOrigin = CGPoint(x: scrollView.contentOffset.x, y: CGFloat(targetOffsetY))
                scrollView.setContentOffset(nextOrigin, animated: false)
                lastScrollOrigin = nextOrigin
                repositionMountedCards()
                syncDrawingProperties()
            }
        case .ended, .cancelled, .failed:
            scrollView.panGestureRecognizer.isEnabled = true
            onCommitHourHeight?(Double(hourHeight))
        default:
            break
        }
    }

    @objc private func handleEmptySlotTap(_ recognizer: UITapGestureRecognizer) {
        guard canAddEvent, recognizer.state == .ended else { return }
        let point = recognizer.location(in: cardsLayer)
        let colIndex = Int(floor(point.x / max(1, dayWidth)))
        guard colIndex >= 0, colIndex < layout.columns.count else { return }

        let yInGrid = point.y - gridTopInset
        let tappedDate = ScheduleTimelineEngine.dateForTap(
            yOffset: Double(yInGrid),
            hourHeight: Double(hourHeight),
            startHour: layout.startHour,
            endHour: layout.endHour,
            day: layout.columns[colIndex].day,
            snapMinutes: 15,
            calendar: calendar
        )
        onTapEmptySlot?(tappedDate)
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        if gestureRecognizer is UITapGestureRecognizer {
            let point = touch.location(in: cardsLayer)
            for entry in mountedCards.values where entry.controller.view.frame.contains(point) {
                return false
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

private struct IOSAllDayOverflowMenuView: View {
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
                .background(Color(uiColor: .tertiarySystemFill), in: .rect(cornerRadius: 4))
        }
        .accessibilityLabel(language.pick("Còn \(items.count) sự kiện cả ngày", "\(items.count) more all-day events"))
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
