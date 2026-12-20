import SwiftUI
import AppKit
import GradeCalculatorCore

@MainActor
final class MacNativeTimelineCardView: NSView {
    override var isFlipped: Bool { true }

    private let tintLayer = CALayer()
    private let accentBar = CALayer()
    private let titleLabel = NSTextField(labelWithString: "")
    private let pointIconView = NSImageView()
    private let timeLabel = NSTextField(labelWithString: "")
    private let metaLabel = NSTextField(labelWithString: "")

    var movePanRecognizer: NSPanGestureRecognizer?
    var resizePanRecognizer: NSPanGestureRecognizer?
    var resizeHandleView: NSView?
    var blockID: ScheduleTimelineBlock.ID?
    var canResize: Bool = false

    private var currentBlock: ScheduleTimelineBlock?
    private var currentLanguage: AppLanguage = .vietnamese
    private var currentCalendar: Calendar = StudentDashboardEngine.hanuCalendar
    private var currentMetrics: ScheduleTimelineCardMetrics?
    private var currentKindNSColor: NSColor = .systemBlue
    private var isPastDimmed: Bool = false
    private var isHovered: Bool = false
    private var mouseDownPoint: NSPoint?
    private var trackingAreaRef: NSTrackingArea?

    var onSelect: (() -> Void)?
    var contextMenuProvider: ((AcademicEventWithCourse) -> NSMenu)?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.cornerRadius = 6
        layer?.cornerCurve = .continuous
        layer?.masksToBounds = true

        tintLayer.cornerRadius = 6
        tintLayer.cornerCurve = .continuous
        layer?.addSublayer(tintLayer)

        layer?.addSublayer(accentBar)

        titleLabel.isEditable = false
        titleLabel.isSelectable = false
        titleLabel.isBordered = false
        titleLabel.drawsBackground = false
        titleLabel.lineBreakMode = .byWordWrapping
        titleLabel.cell?.wraps = true
        titleLabel.cell?.truncatesLastVisibleLine = true
        titleLabel.cell?.usesSingleLineMode = false
        titleLabel.setAccessibilityElement(false)
        addSubview(titleLabel)

        pointIconView.imageScaling = .scaleProportionallyDown
        pointIconView.setAccessibilityElement(false)
        addSubview(pointIconView)

        timeLabel.isEditable = false
        timeLabel.isSelectable = false
        timeLabel.isBordered = false
        timeLabel.drawsBackground = false
        timeLabel.lineBreakMode = .byTruncatingTail
        timeLabel.maximumNumberOfLines = 1
        timeLabel.textColor = .secondaryLabelColor
        timeLabel.setAccessibilityElement(false)
        addSubview(timeLabel)

        metaLabel.isEditable = false
        metaLabel.isSelectable = false
        metaLabel.isBordered = false
        metaLabel.drawsBackground = false
        metaLabel.lineBreakMode = .byTruncatingTail
        metaLabel.maximumNumberOfLines = 1
        metaLabel.setAccessibilityElement(false)
        addSubview(metaLabel)

        setAccessibilityElement(true)
        setAccessibilityRole(.button)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if trackingAreaRef == nil {
            let area = NSTrackingArea(
                rect: bounds,
                options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
                owner: self,
                userInfo: nil
            )
            addTrackingArea(area)
            trackingAreaRef = area
        }
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        applyColorsAndText()
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        currentBlock = nil
        blockID = nil
        canResize = false
        isHovered = false
        isPastDimmed = false
        mouseDownPoint = nil
        alphaValue = 1.0
        toolTip = nil
        onSelect = nil
        contextMenuProvider = nil
        resizeHandleView?.isHidden = true
        setAccessibilityLabel(nil)
        setAccessibilityValue(nil)
    }

    func configure(
        block: ScheduleTimelineBlock,
        blockHeight: CGFloat,
        language: AppLanguage,
        calendar: Calendar,
        canResize: Bool,
        isPastDimmed: Bool,
        onSelect: @escaping () -> Void,
        contextMenuProvider: @escaping (AcademicEventWithCourse) -> NSMenu
    ) {
        self.blockID = block.id
        self.currentBlock = block
        self.currentLanguage = language
        self.currentCalendar = calendar
        self.canResize = canResize
        self.isPastDimmed = isPastDimmed
        self.onSelect = onSelect
        self.contextMenuProvider = contextMenuProvider

        let item = block.event
        self.currentKindNSColor = Self.kindNSColor(for: item.event.kind)
        self.currentMetrics = ScheduleTimelineEngine.cardMetrics(
            blockHeight: Double(blockHeight),
            hasRoom: !item.effectiveRoom.isEmpty,
            style: .macos
        )

        resizeHandleView?.isHidden = !canResize

        let timeText = block.timeRangeText.isEmpty
            ? ScheduleTimelineEngine.formattedClockTimeRange(for: item.event, calendar: calendar)
            : block.timeRangeText

        var tooltipParts = [
            "\(item.displayCourseTag) - \(item.event.title)",
            timeText
        ]
        if !item.effectiveRoom.isEmpty {
            tooltipParts.append(item.effectiveRoom)
        }
        tooltipParts.append(item.event.localizedStatusLabel(language: language))
        toolTip = tooltipParts.joined(separator: "\n")

        setAccessibilityLabel("\(item.displayCourseTag), \(item.event.title)")
        setAccessibilityValue("\(timeText)\(item.effectiveRoom.isEmpty ? "" : ", \(item.effectiveRoom)"), \(item.event.localizedStatusLabel(language: language))")

        applyColorsAndText()
        needsLayout = true
    }

    func updateMetricsIfNeeded(for blockHeight: CGFloat) {
        guard let block = currentBlock else { return }
        let nextMetrics = ScheduleTimelineEngine.cardMetrics(
            blockHeight: Double(blockHeight),
            hasRoom: !block.event.effectiveRoom.isEmpty,
            style: .macos
        )
        if nextMetrics != currentMetrics {
            currentMetrics = nextMetrics
            applyColorsAndText()
        }
        needsLayout = true
    }

    private static func kindNSColor(for kind: AcademicEventKind) -> NSColor {
        switch kind {
        case .lecture: return .systemBlue
        case .tutorial: return .systemTeal
        case .deadline: return .systemOrange
        case .exam: return .systemRed
        }
    }

    private func applyColorsAndText() {
        guard let block = currentBlock, let m = currentMetrics else { return }
        let item = block.event
        let kindColor = currentKindNSColor
        var isDark = false
        effectiveAppearance.performAsCurrentDrawingAppearance {
            let best = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua])
            isDark = best == .darkAqua

            let bgAlpha: CGFloat
            if isHovered {
                bgAlpha = isDark ? 0.30 : 0.20
            } else if isPastDimmed {
                bgAlpha = isDark ? 0.16 : 0.09
            } else {
                bgAlpha = isDark ? 0.24 : 0.14
            }

            let borderAlpha: CGFloat = isDark
                ? (isHovered ? 0.55 : 0.26)
                : (isHovered ? 0.60 : 0.36)

            CATransaction.begin()
            CATransaction.setDisableActions(true)
            layer?.backgroundColor = MacTimelinePalette.background.cgColor
            layer?.borderColor = kindColor.withAlphaComponent(borderAlpha).cgColor
            layer?.borderWidth = isHovered ? 1.0 : 0.5
            tintLayer.backgroundColor = kindColor.withAlphaComponent(bgAlpha).cgColor
            accentBar.backgroundColor = kindColor.withAlphaComponent(isPastDimmed && !isHovered ? 0.68 : 1.0).cgColor
            CATransaction.commit()
        }

        let contentAlpha: CGFloat = (isPastDimmed && !isHovered) ? 0.76 : 1.0
        titleLabel.alphaValue = contentAlpha
        pointIconView.alphaValue = contentAlpha
        timeLabel.alphaValue = contentAlpha
        metaLabel.alphaValue = contentAlpha

        let hasAlias = !item.courseAlias.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let attr = NSMutableAttributedString()
        let titleFontSize = CGFloat(m.titleFontSize)
        if hasAlias {
            attr.append(NSAttributedString(string: item.displayCourseTag + " ", attributes: [
                .font: NSFont.systemFont(ofSize: titleFontSize, weight: .bold),
                .foregroundColor: kindColor
            ]))
            attr.append(NSAttributedString(string: item.displayCompactTitle, attributes: [
                .font: NSFont.systemFont(ofSize: titleFontSize, weight: .semibold),
                .foregroundColor: NSColor.labelColor
            ]))
        } else {
            attr.append(NSAttributedString(string: item.event.title, attributes: [
                .font: NSFont.systemFont(ofSize: titleFontSize, weight: .semibold),
                .foregroundColor: NSColor.labelColor
            ]))
        }
        titleLabel.maximumNumberOfLines = m.titleLineLimit
        titleLabel.lineBreakMode = m.titleLineLimit == 1 ? .byTruncatingTail : .byWordWrapping
        titleLabel.attributedStringValue = attr

        let timeText = block.timeRangeText.isEmpty
            ? ScheduleTimelineEngine.formattedClockTimeRange(for: item.event, calendar: currentCalendar)
            : block.timeRangeText
        let metaFontSize = CGFloat(m.metaFontSize)
        timeLabel.isHidden = !m.showTime
        timeLabel.font = .monospacedDigitSystemFont(ofSize: metaFontSize, weight: .regular)
        timeLabel.stringValue = timeText

        let showIcon = m.showTime && block.isPointInTime
        pointIconView.isHidden = !showIcon
        if showIcon {
            let symbolConfig = NSImage.SymbolConfiguration(pointSize: max(8, metaFontSize - 0.5), weight: .semibold)
            pointIconView.image = NSImage(systemSymbolName: item.event.kind.sfSymbol, accessibilityDescription: nil)?
                .withSymbolConfiguration(symbolConfig)
            pointIconView.contentTintColor = kindColor
        }

        if m.showRoom {
            metaLabel.isHidden = false
            metaLabel.font = .systemFont(ofSize: metaFontSize, weight: .regular)
            metaLabel.textColor = .secondaryLabelColor
            metaLabel.stringValue = item.effectiveRoom
        } else if m.showCourseTag {
            metaLabel.isHidden = false
            metaLabel.font = .systemFont(ofSize: metaFontSize, weight: .regular)
            metaLabel.textColor = kindColor
            metaLabel.stringValue = item.displayCourseTag
        } else {
            metaLabel.isHidden = true
            metaLabel.stringValue = ""
        }
    }

    override func layout() {
        super.layout()
        let b = bounds
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        tintLayer.frame = b
        accentBar.frame = NSRect(x: 0, y: 0, width: 3, height: b.height)
        CATransaction.commit()

        if let handle = resizeHandleView {
            handle.frame = NSRect(x: 4, y: max(0, b.height - 6), width: max(8, b.width - 8), height: 6)
        }

        guard let m = currentMetrics else { return }
        let hPad = CGFloat(m.horizontalPadding)
        let vPad = CGFloat(m.verticalPadding)
        let spacing = CGFloat(m.spacing)
        let contentX = 3 + hPad
        let contentWidth = max(4, b.width - contentX - hPad)
        var y = vPad

        let maxTitleHeight = max(CGFloat(m.titleLineHeight), CGFloat(m.titleLineLimit) * CGFloat(m.titleLineHeight) + 2)
        titleLabel.preferredMaxLayoutWidth = contentWidth
        let measuredTitle = titleLabel.attributedStringValue.boundingRect(
            with: NSSize(width: contentWidth, height: maxTitleHeight),
            options: [.usesLineFragmentOrigin, .usesFontLeading]
        )
        let titleH = min(maxTitleHeight, max(CGFloat(m.titleLineHeight), ceil(measuredTitle.height)))
        titleLabel.frame = NSRect(x: contentX, y: y, width: contentWidth, height: titleH)
        y += titleH + spacing

        if m.showTime {
            let metaH = ceil(CGFloat(m.metaLineHeight))
            var timeX = contentX
            if !pointIconView.isHidden {
                let iconSize = max(9, CGFloat(m.metaFontSize) + 1)
                pointIconView.frame = NSRect(x: timeX, y: y + (metaH - iconSize) * 0.5, width: iconSize, height: iconSize)
                timeX += iconSize + 3
            }
            timeLabel.frame = NSRect(x: timeX, y: y, width: max(4, contentX + contentWidth - timeX), height: metaH)
            y += metaH + spacing
        }

        if !metaLabel.isHidden {
            let metaH = ceil(CGFloat(m.metaLineHeight))
            metaLabel.frame = NSRect(x: contentX, y: y, width: contentWidth, height: metaH)
        }
    }

    override func mouseEntered(with event: NSEvent) {
        isHovered = true
        applyColorsAndText()
    }

    override func mouseExited(with event: NSEvent) {
        isHovered = false
        applyColorsAndText()
    }

    override func mouseDown(with event: NSEvent) {
        mouseDownPoint = convert(event.locationInWindow, from: nil)
    }

    override func mouseUp(with event: NSEvent) {
        defer { mouseDownPoint = nil }
        guard let down = mouseDownPoint else { return }
        let up = convert(event.locationInWindow, from: nil)
        let distance = hypot(up.x - down.x, up.y - down.y)
        if distance < 4 {
            onSelect?()
        }
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        guard let block = currentBlock else { return nil }
        return contextMenuProvider?(block.event)
    }
}

struct MacTimelineEventCard<MenuContent: View>: View {
    let block: ScheduleTimelineBlock
    let blockHeight: CGFloat
    let language: AppLanguage
    let calendar: Calendar
    let onSelect: () -> Void
    @ViewBuilder let contextMenuBuilder: (AcademicEventWithCourse) -> MenuContent

    @Environment(\.colorScheme) private var colorScheme
    @State private var isHovered = false

    private var item: AcademicEventWithCourse { block.event }
    private var kindColor: Color { DashboardUI.color(for: item.event.kind) }

    private var isPastDimmed: Bool {
        item.event.effectiveEndDate < Date() && !item.event.needsAttention()
    }

    private var timeRangeText: String {
        ScheduleTimelineEngine.formattedClockTimeRange(for: item.event, calendar: calendar)
    }

    private var metrics: ScheduleTimelineCardMetrics {
        ScheduleTimelineEngine.cardMetrics(
            blockHeight: Double(blockHeight),
            hasRoom: !item.effectiveRoom.isEmpty,
            style: .macos
        )
    }

    private var tooltipText: String {
        var parts = [
            "\(item.displayCourseTag) - \(item.event.title)",
            timeRangeText
        ]
        if !item.effectiveRoom.isEmpty {
            parts.append(item.effectiveRoom)
        }
        parts.append(item.event.localizedStatusLabel(language: language))
        return parts.joined(separator: "\n")
    }

    var body: some View {
        let borderOpacity = colorScheme == .dark ? (isHovered ? 0.55 : 0.26) : (isHovered ? 0.60 : 0.36)

        Button(action: onSelect) {
            HStack(spacing: 0) {
                Rectangle()
                    .fill(kindColor)
                    .frame(width: 3)
                    .opacity(isPastDimmed && !isHovered ? 0.68 : 1)

                standardContent
                    .opacity(isPastDimmed && !isHovered ? 0.76 : 1.0)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background {
                ZStack {
                    Color(nsColor: MacTimelinePalette.background)
                    kindColor.opacity(isHovered ? (colorScheme == .dark ? 0.30 : 0.20) : (isPastDimmed ? (colorScheme == .dark ? 0.16 : 0.09) : (colorScheme == .dark ? 0.24 : 0.14)))
                }
            }
            .overlay {
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .strokeBorder(kindColor.opacity(borderOpacity), lineWidth: isHovered ? 1 : 0.5)
            }
            .clipShape(.rect(cornerRadius: 6))
            .contentShape(.rect(cornerRadius: 6))
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            isHovered = hovering
        }
        .help(tooltipText)
        .contextMenu {
            contextMenuBuilder(item)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(item.displayCourseTag), \(item.event.title)")
        .accessibilityValue("\(timeRangeText)\(item.effectiveRoom.isEmpty ? "" : ", \(item.effectiveRoom)"), \(item.event.localizedStatusLabel(language: language))")
    }

    private var hasAlias: Bool {
        !item.courseAlias.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func titleText(fontSize: CGFloat) -> Text {
        if hasAlias {
            return Text(item.displayCourseTag)
                .font(.system(size: fontSize, weight: .bold))
                .foregroundStyle(kindColor)
            + Text(" ")
            + Text(item.displayCompactTitle)
                .font(.system(size: fontSize, weight: .semibold))
                .foregroundStyle(.primary)
        }
        return Text(item.event.title)
            .font(.system(size: fontSize, weight: .semibold))
            .foregroundStyle(.primary)
    }

    private var standardContent: some View {
        let m = metrics
        return VStack(alignment: .leading, spacing: m.spacing) {
            titleText(fontSize: m.titleFontSize)
                .lineLimit(m.titleLineLimit)
                .allowsTightening(true)
                .minimumScaleFactor(m.titleLineLimit == 1 ? 0.88 : 1.0)
                .multilineTextAlignment(.leading)
                .layoutPriority(1)

            if m.showTime {
                HStack(spacing: 4) {
                    if block.isPointInTime {
                        Image(systemName: item.event.kind.sfSymbol)
                            .font(.system(size: max(8, m.metaFontSize - 0.5), weight: .semibold))
                            .foregroundStyle(kindColor)
                    }
                    Text(timeRangeText)
                        .font(.system(size: m.metaFontSize))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .allowsTightening(true)
                }
            }

            if m.showRoom {
                Text(item.effectiveRoom)
                    .font(.system(size: m.metaFontSize))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .allowsTightening(true)
            } else if m.showCourseTag {
                Text(item.displayCourseTag)
                    .font(.system(size: m.metaFontSize))
                    .foregroundStyle(kindColor)
                    .lineLimit(1)
                    .allowsTightening(true)
            }

            Spacer(minLength: 0)
        }
        .padding(.horizontal, m.horizontalPadding)
        .padding(.vertical, m.verticalPadding)
    }
}
