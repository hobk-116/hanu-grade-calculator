#if canImport(AppKit)
import AppKit
import SwiftUI
import GradeCalculatorCore

/// Native AppKit time wheel with one-way scroll ownership and smooth snapping.
@MainActor
struct MacNativeTimeWheelPicker: NSViewRepresentable {
    @Binding var selection: Date
    var minimumDate: Date?
    var language: AppLanguage

    func makeNSView(context: Context) -> NativeTimeWheelHost {
        let host = NativeTimeWheelHost()
        host.configure(selection: selection, minimumDate: minimumDate, language: language)
        host.onCommit = { date in
            guard date != selection else { return }
            selection = date
        }
        return host
    }

    func updateNSView(_ nsView: NativeTimeWheelHost, context: Context) {
        nsView.configure(selection: selection, minimumDate: minimumDate, language: language)
        nsView.onCommit = { date in
            if date != selection { selection = date }
        }
    }

    static func dismantleNSView(_ nsView: NativeTimeWheelHost, coordinator: ()) {
        nsView.flush()
    }
}

@MainActor
final class NativeTimeWheelHost: NSView {
    private var selection = Date()
    private var minimumDate: Date?
    var onCommit: ((Date) -> Void)?

    private let hourColumn = NativeTimeWheelColumn(values: 24, label: "Hour")
    private let minuteColumn = NativeTimeWheelColumn(values: 60, label: "Minute")
    private let colonLabel = NSTextField(labelWithString: ":")

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        addSubview(hourColumn)
        addSubview(minuteColumn)

        colonLabel.font = .systemFont(ofSize: 14, weight: .semibold)
        colonLabel.textColor = .secondaryLabelColor
        colonLabel.alignment = .center
        addSubview(colonLabel)

        hourColumn.onSettle = { [weak self] in self?.handleColumnSettle() }
        minuteColumn.onSettle = { [weak self] in self?.handleColumnSettle() }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    override var acceptsFirstResponder: Bool { true }

    override var isFlipped: Bool { true }
    override var intrinsicContentSize: NSSize { NSSize(width: 124, height: 84) }

    override func layout() {
        super.layout()
        hourColumn.frame = NSRect(x: 0, y: 0, width: 56, height: 84)
        colonLabel.frame = NSRect(x: 56, y: 31, width: 12, height: 22)
        minuteColumn.frame = NSRect(x: 68, y: 0, width: 56, height: 84)
    }

    func configure(selection: Date, minimumDate: Date?, language: AppLanguage) {
        self.selection = selection
        self.minimumDate = minimumDate
        hourColumn.label = language.pick("Giờ", "Hour")
        minuteColumn.label = language.pick("Phút", "Minute")
        let calendar = Calendar.current
        hourColumn.syncFromExternal(calendar.component(.hour, from: selection))
        minuteColumn.syncFromExternal(calendar.component(.minute, from: selection))
    }

    func flush() {
        hourColumn.flush()
        minuteColumn.flush()
    }

    private func handleColumnSettle() {
        let calendar = Calendar.current
        guard let candidate = calendar.date(
            bySettingHour: hourColumn.currentValue,
            minute: minuteColumn.currentValue,
            second: 0,
            of: selection
        ) else { return }

        let clamped = minimumDate.map { max(candidate, $0) } ?? candidate
        hourColumn.syncFromExternal(calendar.component(.hour, from: clamped), force: true)
        minuteColumn.syncFromExternal(calendar.component(.minute, from: clamped), force: true)
        if clamped != selection {
            selection = clamped
            onCommit?(clamped)
        }
    }
}

@MainActor
private final class NativeTimeWheelColumn: NSScrollView {
    private let count: Int
    private let rowHeight: CGFloat = 28
    private let canvas: NativeTimeWheelCanvas
    private let selectionOverlay = NativeTimeWheelSelectionOverlay()
    private var wheelSnapTask: Task<Void, Never>?
    private var isInteracting = false
    private var isProgrammaticScroll = false
    private var currentCommittedValue = 0
    private var selectedRow = 0

    var label: String {
        didSet { setAccessibilityLabel(label) }
    }
    var onSettle: (() -> Void)?

    var currentValue: Int {
        selectedRow
    }

    private var liveScrolledRow: Int {
        min(count - 1, max(0, Int((contentView.bounds.origin.y / rowHeight).rounded())))
    }

    init(values: Int, label: String) {
        self.count = values
        self.label = label
        self.canvas = NativeTimeWheelCanvas(count: values)
        super.init(frame: .zero)

        drawsBackground = false
        borderType = .noBorder
        hasVerticalScroller = false
        hasHorizontalScroller = false
        verticalScrollElasticity = .allowed
        horizontalScrollElasticity = .none
        usesPredominantAxisScrolling = true

        let clip = NSClipView()
        clip.drawsBackground = false
        clip.postsBoundsChangedNotifications = true
        contentView = clip
        documentView = canvas
        canvas.owner = self

        selectionOverlay.wantsLayer = true
        selectionOverlay.frame = NSRect(x: 0, y: 0, width: 56, height: 84)
        selectionOverlay.autoresizingMask = [.width, .height]
        addSubview(selectionOverlay)

        wantsLayer = true
        applyFadeMask()

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleLiveScrollStart(_:)),
            name: NSScrollView.willStartLiveScrollNotification,
            object: self
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleLiveScrollDidChange(_:)),
            name: NSScrollView.didLiveScrollNotification,
            object: self
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleLiveScrollEnd(_:)),
            name: NSScrollView.didEndLiveScrollNotification,
            object: self
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleBoundsChange(_:)),
            name: NSView.boundsDidChangeNotification,
            object: clip
        )

        setAccessibilityElement(true)
        setAccessibilityRole(.incrementor)
        setAccessibilityLabel(label)
        setAccessibilityValue("00")
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    override var acceptsFirstResponder: Bool { true }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil {
            wheelSnapTask?.cancel()
            wheelSnapTask = nil
        }
    }

    override var isFlipped: Bool { true }

    override func layout() {
        super.layout()
        applyFadeMask()
    }

    private func applyFadeMask() {
        guard let hostLayer = layer else { return }
        let maskLayer = CAGradientLayer()
        maskLayer.frame = bounds
        maskLayer.colors = [
            NSColor.clear.cgColor,
            NSColor.black.cgColor,
            NSColor.black.cgColor,
            NSColor.clear.cgColor
        ]
        maskLayer.locations = [0, 0.28, 0.72, 1]
        maskLayer.startPoint = CGPoint(x: 0.5, y: 0)
        maskLayer.endPoint = CGPoint(x: 0.5, y: 1)
        hostLayer.mask = maskLayer
    }

    func syncFromExternal(_ value: Int, force: Bool = false) {
        guard force || !isInteracting else { return }
        let clamped = min(count - 1, max(0, value))
        guard force || clamped != selectedRow else { return }
        selectedRow = clamped
        currentCommittedValue = clamped
        scrollToRow(clamped, animated: false)
    }

    func flush() {
        wheelSnapTask?.cancel()
        wheelSnapTask = nil
        let targetRow = isInteracting ? liveScrolledRow : selectedRow
        selectedRow = targetRow
        currentCommittedValue = targetRow
        scrollToRow(targetRow, animated: false)
        isInteracting = false
        onSettle?()
    }

    private func scrollToRow(_ row: Int, animated: Bool) {
        let targetY = CGFloat(min(count - 1, max(0, row))) * rowHeight
        let targetPoint = NSPoint(x: 0, y: targetY)
        isProgrammaticScroll = true
        if animated {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.14
                context.timingFunction = CAMediaTimingFunction(name: .easeOut)
                contentView.animator().setBoundsOrigin(targetPoint)
            } completionHandler: { [weak self] in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.reflectScrolledClipView(self.contentView)
                    self.canvas.needsDisplay = true
                    self.isProgrammaticScroll = false
                    self.setAccessibilityValue(String(format: "%02d", row))
                }
            }
        } else {
            contentView.setBoundsOrigin(targetPoint)
            reflectScrolledClipView(contentView)
            canvas.needsDisplay = true
            isProgrammaticScroll = false
            setAccessibilityValue(String(format: "%02d", row))
        }
    }

    @objc private func handleLiveScrollStart(_ notification: Notification) {
        isInteracting = true
        wheelSnapTask?.cancel()
    }

    @objc private func handleLiveScrollDidChange(_ notification: Notification) {
        canvas.needsDisplay = true
        let liveRow = liveScrolledRow
        selectedRow = liveRow
        setAccessibilityValue(String(format: "%02d", liveRow))
    }

    @objc private func handleLiveScrollEnd(_ notification: Notification) {
        snapAndCommit()
    }

    @objc private func handleBoundsChange(_ notification: Notification) {
        canvas.needsDisplay = true
        guard !isProgrammaticScroll else { return }
        let liveRow = liveScrolledRow
        selectedRow = liveRow
        setAccessibilityValue(String(format: "%02d", liveRow))
    }

    override func scrollWheel(with event: NSEvent) {
        isInteracting = true
        wheelSnapTask?.cancel()
        super.scrollWheel(with: event)

        if event.phase.isEmpty && event.momentumPhase.isEmpty {
            wheelSnapTask = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(140))
                guard !Task.isCancelled else { return }
                self?.snapAndCommit()
            }
        }
    }

    private func snapAndCommit() {
        wheelSnapTask?.cancel()
        wheelSnapTask = nil
        let targetRow = liveScrolledRow
        selectedRow = targetRow
        currentCommittedValue = targetRow
        let targetPoint = NSPoint(x: 0, y: CGFloat(targetRow) * rowHeight)

        if abs(contentView.bounds.origin.y - targetPoint.y) > 0.5 {
            isProgrammaticScroll = true
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.12
                context.timingFunction = CAMediaTimingFunction(name: .easeOut)
                contentView.animator().setBoundsOrigin(targetPoint)
            } completionHandler: { [weak self] in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.reflectScrolledClipView(self.contentView)
                    self.canvas.needsDisplay = true
                    self.isProgrammaticScroll = false
                    self.isInteracting = false
                    self.setAccessibilityValue(String(format: "%02d", targetRow))
                    self.onSettle?()
                }
            }
        } else {
            isInteracting = false
            setAccessibilityValue(String(format: "%02d", targetRow))
            onSettle?()
        }
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        let localPoint = convert(event.locationInWindow, from: nil)
        let rowOffset = Int(((localPoint.y - bounds.midY) / rowHeight).rounded())
        let targetRow = min(count - 1, max(0, liveScrolledRow + rowOffset))
        isInteracting = true
        selectedRow = targetRow
        currentCommittedValue = targetRow
        scrollToRow(targetRow, animated: true)
        isInteracting = false
        onSettle?()
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 126 {
            _ = adjustBy(-1)
        } else if event.keyCode == 125 {
            _ = adjustBy(1)
        } else {
            super.keyDown(with: event)
        }
    }

    override func accessibilityPerformIncrement() -> Bool {
        adjustBy(1)
    }

    override func accessibilityPerformDecrement() -> Bool {
        adjustBy(-1)
    }

    private func adjustBy(_ delta: Int) -> Bool {
        let next = min(count - 1, max(0, selectedRow + delta))
        selectedRow = next
        currentCommittedValue = next
        scrollToRow(next, animated: true)
        onSettle?()
        return true
    }
}

@MainActor
private final class NativeTimeWheelCanvas: NSView {
    let count: Int
    weak var owner: NativeTimeWheelColumn?
    private let rowHeight: CGFloat = 28

    init(count: Int) {
        self.count = count
        super.init(frame: NSRect(x: 0, y: 0, width: 56, height: CGFloat(count) * 28 + 56))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    override var acceptsFirstResponder: Bool { true }

    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        guard let owner else { return }
        let centerY = owner.contentView.bounds.origin.y + 42
        let first = max(0, Int((centerY - 56) / rowHeight))
        let last = min(count - 1, Int((centerY + 56) / rowHeight))
        guard first <= last else { return }

        for value in first...last {
            let y = CGFloat(value) * rowHeight + 28
            let distance = abs(y + rowHeight * 0.5 - centerY)
            let isSelected = distance < rowHeight * 0.4
            let alpha = max(0.32, 1.0 - Double(distance / 64.0))
            let font = NSFont.monospacedDigitSystemFont(ofSize: isSelected ? 14 : 12.5, weight: isSelected ? .semibold : .regular)
            let text = String(format: "%02d", value) as NSString
            let attrs: [NSAttributedString.Key: Any] = [
                .font: font,
                .foregroundColor: NSColor.labelColor.withAlphaComponent(alpha)
            ]
            let size = text.size(withAttributes: attrs)
            text.draw(
                at: NSPoint(x: (bounds.width - size.width) * 0.5, y: y + (rowHeight - size.height) * 0.5),
                withAttributes: attrs
            )
        }
    }
}

@MainActor
private final class NativeTimeWheelSelectionOverlay: NSView {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.labelColor.withAlphaComponent(0.08).setFill()
        NSBezierPath(roundedRect: NSRect(x: 2, y: 28, width: bounds.width - 4, height: 28), xRadius: 6, yRadius: 6).fill()
    }
}
#endif
