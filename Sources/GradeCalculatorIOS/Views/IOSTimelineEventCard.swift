import SwiftUI
import UIKit
import GradeCalculatorCore

@MainActor
final class IOSNativeTimelineCardView: UIView, UIContextMenuInteractionDelegate {
    private static var fontCache: [String: UIFont] = [:]
    private static var symbolCache: [String: UIImage] = [:]

    private static func font(size: CGFloat, weight: UIFont.Weight, monospaced: Bool = false) -> UIFont {
        let key = "\(size):\(weight.rawValue):\(monospaced)"
        if let font = fontCache[key] { return font }
        let font = monospaced ? UIFont.monospacedDigitSystemFont(ofSize: size, weight: weight) : UIFont.systemFont(ofSize: size, weight: weight)
        fontCache[key] = font
        return font
    }

    private static func symbol(name: String, size: CGFloat) -> UIImage? {
        let key = "\(name):\(size)"
        if let image = symbolCache[key] { return image }
        let image = UIImage(systemName: name, withConfiguration: UIImage.SymbolConfiguration(pointSize: size, weight: .semibold))
        symbolCache[key] = image
        return image
    }
    private let tintView = UIView()
    private let accentBar = UIView()
    private let titleLabel = UILabel()
    private let timeIconView = UIImageView()
    private let timeLabel = UILabel()
    private let inlineSeparator = UIView()
    private let inlineRoomLabel = UILabel()
    private let roomLabel = UILabel()

    private var currentBlock: ScheduleTimelineBlock?
    private var currentLanguage: AppLanguage = .vietnamese
    private var currentCalendar: Calendar = StudentDashboardEngine.hanuCalendar
    private var currentMetrics: ScheduleTimelineCardMetrics?
    private var currentKindColor: UIColor = .systemBlue
    private var isPastDimmed: Bool = false

    var onSelect: (() -> Void)?
    var contextMenuProvider: ((AcademicEventWithCourse) -> UIMenu)?

    override var accessibilityLabel: String? {
        get {
            guard let item = currentBlock?.event else { return nil }
            return "\(item.displayCourseTag), \(item.event.title)"
        }
        set { }
    }

    override var accessibilityValue: String? {
        get {
            guard let block = currentBlock else { return nil }
            let item = block.event
            let time = block.timeRangeText.isEmpty
                ? ScheduleTimelineEngine.formattedClockTimeRange(for: item.event, calendar: currentCalendar)
                : block.timeRangeText
            return "\(time)\(item.effectiveRoom.isEmpty ? "" : ", \(item.effectiveRoom)"), \(item.event.localizedStatusLabel(language: currentLanguage))"
        }
        set { }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        clipsToBounds = true
        layer.cornerRadius = 6
        layer.cornerCurve = .continuous
        layer.borderWidth = 0.5
        backgroundColor = .systemBackground

        tintView.isUserInteractionEnabled = false
        addSubview(tintView)

        accentBar.isUserInteractionEnabled = false
        addSubview(accentBar)

        titleLabel.numberOfLines = 1
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.isAccessibilityElement = false
        addSubview(titleLabel)

        timeIconView.contentMode = .scaleAspectFit
        timeIconView.isAccessibilityElement = false
        addSubview(timeIconView)

        timeLabel.numberOfLines = 1
        timeLabel.lineBreakMode = .byTruncatingTail
        timeLabel.textColor = .secondaryLabel
        timeLabel.isAccessibilityElement = false
        addSubview(timeLabel)

        inlineSeparator.isUserInteractionEnabled = false
        addSubview(inlineSeparator)

        inlineRoomLabel.numberOfLines = 1
        inlineRoomLabel.lineBreakMode = .byTruncatingTail
        inlineRoomLabel.textColor = .secondaryLabel
        inlineRoomLabel.isAccessibilityElement = false
        addSubview(inlineRoomLabel)

        roomLabel.numberOfLines = 1
        roomLabel.lineBreakMode = .byTruncatingTail
        roomLabel.textColor = .secondaryLabel
        roomLabel.isAccessibilityElement = false
        addSubview(roomLabel)

        isAccessibilityElement = true
        accessibilityTraits = [.button]

        let tap = UITapGestureRecognizer(target: self, action: #selector(handleTap))
        addGestureRecognizer(tap)

        let menuInteraction = UIContextMenuInteraction(delegate: self)
        addInteraction(menuInteraction)

        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (self: IOSNativeTimelineCardView, _) in
            self.applyThemeColors()
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func prepareForReuse() {
        currentBlock = nil
        currentMetrics = nil
        isPastDimmed = false
        onSelect = nil
        contextMenuProvider = nil
        alpha = 1.0
    }

    func configure(
        block: ScheduleTimelineBlock,
        blockSize: CGSize,
        language: AppLanguage,
        calendar: Calendar,
        isPastDimmed: Bool,
        onSelect: @escaping () -> Void,
        contextMenuProvider: @escaping (AcademicEventWithCourse) -> UIMenu
    ) {
        self.currentBlock = block
        self.currentLanguage = language
        self.currentCalendar = calendar
        self.isPastDimmed = isPastDimmed
        self.onSelect = onSelect
        self.contextMenuProvider = contextMenuProvider
        isHidden = false
        isAccessibilityElement = true

        let item = block.event
        self.currentKindColor = Self.kindUIColor(for: item.event.kind)
        let hasAlias = !item.courseAlias.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        self.currentMetrics = ScheduleTimelineEngine.cardMetrics(
            blockHeight: Double(blockSize.height),
            blockWidth: Double(blockSize.width),
            hasRoom: !item.effectiveRoom.isEmpty,
            hasAlias: hasAlias,
            style: .ios
        )

        applyThemeColors()
        applyContent()
        setNeedsLayout()
    }

    func updateMetricsIfNeeded(for blockSize: CGSize) {
        guard let block = currentBlock else { return }
        let item = block.event
        let hasAlias = !item.courseAlias.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let nextMetrics = ScheduleTimelineEngine.cardMetrics(
            blockHeight: Double(blockSize.height),
            blockWidth: Double(blockSize.width),
            hasRoom: !item.effectiveRoom.isEmpty,
            hasAlias: hasAlias,
            style: .ios
        )
        if nextMetrics != currentMetrics {
            currentMetrics = nextMetrics
            applyContent()
        }
        setNeedsLayout()
    }

    static func kindUIColor(for kind: AcademicEventKind) -> UIColor {
        switch kind {
        case .lecture: return .systemBlue
        case .tutorial: return .systemTeal
        case .deadline: return .systemOrange
        case .exam: return .systemRed
        }
    }

    private func applyThemeColors() {
        let isDark = traitCollection.userInterfaceStyle == .dark
        let baseTintAlpha: CGFloat = isDark ? 0.18 : 0.10
        let baseBorderAlpha: CGFloat = isDark ? 0.24 : 0.28
        let dimFactor: CGFloat = isPastDimmed ? 0.72 : 1.0

        backgroundColor = .systemBackground
        tintView.backgroundColor = currentKindColor.withAlphaComponent(baseTintAlpha * dimFactor)
        accentBar.backgroundColor = currentKindColor.withAlphaComponent(dimFactor)
        layer.borderColor = currentKindColor.withAlphaComponent(baseBorderAlpha * dimFactor).cgColor
        inlineSeparator.backgroundColor = currentKindColor.withAlphaComponent(0.45)

        let contentAlpha: CGFloat = isPastDimmed ? 0.76 : 1.0
        titleLabel.alpha = contentAlpha
        timeIconView.alpha = contentAlpha
        timeLabel.alpha = contentAlpha
        inlineSeparator.alpha = contentAlpha
        inlineRoomLabel.alpha = contentAlpha
        roomLabel.alpha = contentAlpha
    }

    private func applyContent() {
        guard let block = currentBlock, let m = currentMetrics else { return }
        let item = block.event
        let kindColor = currentKindColor
        let titleFontSize = CGFloat(m.titleFontSize)
        let metaFontSize = CGFloat(m.metaFontSize)

        let attr = NSMutableAttributedString()
        switch m.titleMode {
        case .aliasOnly:
            attr.append(NSAttributedString(string: item.displayCourseTag, attributes: [
                .font: Self.font(size: titleFontSize, weight: .bold),
                .foregroundColor: kindColor
            ]))
        case .aliasWithCompact:
            attr.append(NSAttributedString(string: item.displayCourseTag + " ", attributes: [
                .font: Self.font(size: titleFontSize, weight: .bold),
                .foregroundColor: kindColor
            ]))
            attr.append(NSAttributedString(string: item.displayCompactTitle, attributes: [
                .font: Self.font(size: titleFontSize, weight: .semibold),
                .foregroundColor: UIColor.label
            ]))
        case .fullTitle:
            attr.append(NSAttributedString(string: item.event.title, attributes: [
                .font: Self.font(size: titleFontSize, weight: .semibold),
                .foregroundColor: UIColor.label
            ]))
        }
        titleLabel.numberOfLines = m.titleLineLimit
        titleLabel.adjustsFontSizeToFitWidth = m.titleLineLimit == 1
        titleLabel.minimumScaleFactor = m.titleLineLimit == 1 ? 0.85 : 1.0
        titleLabel.lineBreakMode = m.titleLineLimit == 1 ? .byTruncatingTail : .byWordWrapping
        titleLabel.attributedText = attr

        let timeText = block.timeRangeText.isEmpty
            ? ScheduleTimelineEngine.formattedClockTimeRange(for: item.event, calendar: currentCalendar)
            : block.timeRangeText
        timeLabel.isHidden = !m.showTime
        timeLabel.font = Self.font(size: metaFontSize, weight: .regular, monospaced: true)
        timeLabel.text = timeText

        let showIcon = m.showTime && block.isPointInTime
        timeIconView.isHidden = !showIcon
        if showIcon {
            timeIconView.image = Self.symbol(name: item.event.kind.sfSymbol, size: max(8, metaFontSize - 0.5))
            timeIconView.tintColor = kindColor
        }

        let showInlineRoom = m.showTime && m.inlineRoomWithTime && !item.effectiveRoom.isEmpty
        inlineSeparator.isHidden = !showInlineRoom
        inlineRoomLabel.isHidden = !showInlineRoom
        if showInlineRoom {
            inlineRoomLabel.font = Self.font(size: metaFontSize, weight: .regular)
            inlineRoomLabel.text = item.effectiveRoom
        }

        let showStandaloneRoom = m.showRoom && !m.inlineRoomWithTime && !item.effectiveRoom.isEmpty
        roomLabel.isHidden = !showStandaloneRoom
        if showStandaloneRoom {
            roomLabel.font = Self.font(size: metaFontSize, weight: .regular)
            roomLabel.text = item.effectiveRoom
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let b = bounds
        tintView.frame = b
        accentBar.frame = CGRect(x: 0, y: 0, width: 3, height: b.height)

        guard let m = currentMetrics else { return }
        let hPad = CGFloat(m.horizontalPadding)
        let vPad = CGFloat(m.verticalPadding)
        let spacing = CGFloat(m.spacing)
        let contentX = 3 + hPad
        let contentWidth = max(4, b.width - contentX - hPad)
        var y = vPad

        let maxTitleHeight = max(CGFloat(m.titleLineHeight), CGFloat(m.titleLineLimit) * CGFloat(m.titleLineHeight) + 2)
        let fitSize = titleLabel.sizeThatFits(CGSize(width: contentWidth, height: maxTitleHeight))
        let titleH = min(maxTitleHeight, max(CGFloat(m.titleLineHeight), ceil(fitSize.height)))
        titleLabel.frame = CGRect(x: contentX, y: y, width: contentWidth, height: titleH)
        y += titleH + spacing

        if m.showTime {
            let metaH = ceil(CGFloat(m.metaLineHeight))
            var x = contentX
            if !timeIconView.isHidden {
                let iconSize = max(9, CGFloat(m.metaFontSize) + 1)
                timeIconView.frame = CGRect(x: x, y: y + (metaH - iconSize) * 0.5, width: iconSize, height: iconSize)
                x += iconSize + 4
            }
            if !inlineRoomLabel.isHidden {
                let maxTimeW = max(10, contentX + contentWidth - x)
                let timeFit = min(maxTimeW, ceil(timeLabel.sizeThatFits(CGSize(width: maxTimeW, height: metaH)).width))
                timeLabel.frame = CGRect(x: x, y: y, width: timeFit, height: metaH)
                x += timeFit + 4
                let sepH = max(7, CGFloat(m.metaFontSize) - 1)
                inlineSeparator.frame = CGRect(x: x, y: y + (metaH - sepH) * 0.5, width: 1.5, height: sepH)
                x += 5.5
                let remW = max(0, contentX + contentWidth - x)
                inlineRoomLabel.frame = CGRect(x: x, y: y, width: remW, height: metaH)
            } else {
                timeLabel.frame = CGRect(x: x, y: y, width: max(4, contentX + contentWidth - x), height: metaH)
            }
            y += metaH + spacing
        }

        if !roomLabel.isHidden {
            let metaH = ceil(CGFloat(m.metaLineHeight))
            roomLabel.frame = CGRect(x: contentX, y: y, width: contentWidth, height: metaH)
        }
    }

    @objc private func handleTap() {
        onSelect?()
    }

    func contextMenuInteraction(
        _ interaction: UIContextMenuInteraction,
        configurationForMenuAtLocation location: CGPoint
    ) -> UIContextMenuConfiguration? {
        guard let block = currentBlock, let provider = contextMenuProvider else { return nil }
        let capturedItem = block.event
        return UIContextMenuConfiguration(identifier: nil, previewProvider: nil) { _ in
            provider(capturedItem)
        }
    }
}

struct IOSTimelineEventCard<MenuContent: View>: View {
    let block: ScheduleTimelineBlock
    let blockWidth: CGFloat
    let blockHeight: CGFloat
    let language: AppLanguage
    let calendar: Calendar
    let onSelect: () -> Void
    @ViewBuilder let contextMenuBuilder: (AcademicEventWithCourse) -> MenuContent

    @Environment(\.colorScheme) private var colorScheme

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
            blockWidth: Double(blockWidth),
            hasRoom: !item.effectiveRoom.isEmpty,
            hasAlias: hasAlias,
            style: .ios
        )
    }

    var body: some View {
        let tintOpacity = colorScheme == .dark ? 0.18 : 0.10
        let borderOpacity = colorScheme == .dark ? 0.24 : 0.28

        Button(action: onSelect) {
            HStack(spacing: 0) {
                Rectangle()
                    .fill(kindColor.opacity(isPastDimmed ? 0.72 : 1))
                    .frame(width: 3)

                standardContent
                    .opacity(isPastDimmed ? 0.76 : 1)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background {
                ZStack {
                    Color(uiColor: .systemBackground)
                    kindColor.opacity(tintOpacity * (isPastDimmed ? 0.72 : 1))
                }
                .clipShape(.rect(cornerRadius: 6))
            }
            .overlay {
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .strokeBorder(kindColor.opacity(borderOpacity * (isPastDimmed ? 0.72 : 1)), lineWidth: 0.5)
            }
            .clipShape(.rect(cornerRadius: 6))
            .contentShape(.rect(cornerRadius: 6))
        }
        .buttonStyle(.plain)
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

    private func titleText(fontSize: CGFloat, mode: ScheduleTimelineTitleMode) -> Text {
        switch mode {
        case .aliasOnly:
            return Text(item.displayCourseTag)
                .font(.system(size: fontSize, weight: .bold))
                .foregroundStyle(kindColor)
        case .aliasWithCompact:
            return Text(item.displayCourseTag)
                .font(.system(size: fontSize, weight: .bold))
                .foregroundStyle(kindColor)
            + Text(" ")
            + Text(item.displayCompactTitle)
                .font(.system(size: fontSize, weight: .semibold))
                .foregroundStyle(.primary)
        case .fullTitle:
            return Text(item.event.title)
                .font(.system(size: fontSize, weight: .semibold))
                .foregroundStyle(.primary)
        }
    }

    private var standardContent: some View {
        let m = metrics
        return VStack(alignment: .leading, spacing: m.spacing) {
            titleText(fontSize: m.titleFontSize, mode: m.titleMode)
                .lineLimit(m.titleLineLimit)
                .allowsTightening(true)
                .minimumScaleFactor(m.titleLineLimit == 1 ? 0.85 : 1.0)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .topLeading)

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

                    if m.inlineRoomWithTime {
                        MetaSeparatorBar(color: kindColor, height: max(7, m.metaFontSize - 1))
                        Text(item.effectiveRoom)
                            .font(.system(size: m.metaFontSize))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .allowsTightening(true)
                    }
                }
            }

            if m.showRoom && !m.inlineRoomWithTime {
                Text(item.effectiveRoom)
                    .font(.system(size: m.metaFontSize))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .allowsTightening(true)
            }

            Spacer(minLength: 0)
        }
        .padding(.horizontal, m.horizontalPadding)
        .padding(.vertical, m.verticalPadding)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}
