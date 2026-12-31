import SwiftUI
import UIKit
import GradeCalculatorCore

@MainActor
enum IOSCardAssetCache {
    struct LayerColors {
        let compositeFill: CGColor
        let border: CGColor
        let accent: CGColor
    }

    struct CardMetricsKey: Equatable {
        let titleFontSizeTenths: Int
        let metaFontSizeTenths: Int
        let titleMode: ScheduleTimelineTitleMode
        let titleLineLimit: Int
        let showTime: Bool
        let showRoom: Bool
        let inlineRoomWithTime: Bool
    }

    final class CachedBitmap {
        let image: CGImage
        let size: CGSize

        init(image: CGImage, size: CGSize) {
            self.image = image
            self.size = size
        }
    }

    struct AllDayPillColors {
        let compositeFill: CGColor
        let accent: CGColor
        let border: CGColor
        let borderWidth: CGFloat
        let titleOpacity: Float
    }

    struct AllDayTitleKey: Equatable {
        let payloadKey: String
        let widthBucket: Int
        let scaleTenths: Int
        let isDark: Bool
    }

    private struct ColorKey: Hashable {
        let kind: AcademicEventKind
        let isDark: Bool
        let isPastDimmed: Bool
    }

    private struct AllDayColorKey: Hashable {
        let isCalendarEvent: Bool
        let colorKey: String
        let isDark: Bool
        let isPastDimmed: Bool
    }

    private struct TintedSymbolKey: Hashable {
        let name: String
        let pointSizeTenths: Int
        let colorKey: String
        let isDark: Bool
    }

    static let singleLineParagraphStyle: NSParagraphStyle = {
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = .byTruncatingTail
        return style.copy() as! NSParagraphStyle
    }()

    static let wrappingParagraphStyle: NSParagraphStyle = {
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = .byWordWrapping
        return style.copy() as! NSParagraphStyle
    }()

    private static var fontCache: [String: UIFont] = [:]
    private static var symbolCache: [String: UIImage] = [:]
    private static var tintedSymbolCache: [TintedSymbolKey: UIImage] = [:]
    private static var layerColorCache: [ColorKey: LayerColors] = [:]
    private static var allDayColorCache: [AllDayColorKey: AllDayPillColors] = [:]
    private static var allDayNaturalTitleWidthCache: [String: CGFloat] = [:]

    private static let cardTextImageCache: NSCache<NSString, CachedBitmap> = {
        let cache = NSCache<NSString, CachedBitmap>()
        cache.countLimit = 384
        return cache
    }()

    private static let allDayTitleImageCache: NSCache<NSString, CachedBitmap> = {
        let cache = NSCache<NSString, CachedBitmap>()
        cache.countLimit = 192
        return cache
    }()

    private static let timeAxisBitmapCache: NSCache<NSString, CachedBitmap> = {
        let cache = NSCache<NSString, CachedBitmap>()
        cache.countLimit = 96
        return cache
    }()

    static func kindUIColor(for kind: AcademicEventKind) -> UIColor {
        switch kind {
        case .lecture: return .systemBlue
        case .tutorial: return .systemTeal
        case .deadline: return .systemOrange
        case .exam: return .systemRed
        }
    }

    static func font(size: CGFloat, weight: UIFont.Weight, monospaced: Bool = false) -> UIFont {
        let key = "\(Int((size * 10).rounded())):\(weight.rawValue):\(monospaced ? 1 : 0)"
        if let cached = fontCache[key] { return cached }
        let created = monospaced
            ? UIFont.monospacedDigitSystemFont(ofSize: size, weight: weight)
            : UIFont.systemFont(ofSize: size, weight: weight)
        fontCache[key] = created
        return created
    }

    private static func baseSymbol(name: String, pointSize: CGFloat) -> UIImage? {
        let key = "\(name):\(Int((pointSize * 10).rounded()))"
        if let cached = symbolCache[key] { return cached }
        let config = UIImage.SymbolConfiguration(pointSize: pointSize, weight: .semibold)
        guard let image = UIImage(systemName: name, withConfiguration: config) else { return nil }
        symbolCache[key] = image
        return image
    }

    static func tintedSymbol(
        name: String,
        pointSize: CGFloat,
        colorKey: String,
        tintColor: UIColor,
        traits: UITraitCollection
    ) -> UIImage? {
        let isDark = traits.userInterfaceStyle == .dark
        let key = TintedSymbolKey(
            name: name,
            pointSizeTenths: Int((pointSize * 10).rounded()),
            colorKey: colorKey,
            isDark: isDark
        )
        if let cached = tintedSymbolCache[key] { return cached }
        guard let base = baseSymbol(name: name, pointSize: pointSize) else { return nil }
        let resolvedColor = tintColor.resolvedColor(with: traits)
        let tinted = base.withTintColor(resolvedColor, renderingMode: .alwaysOriginal)
        tintedSymbolCache[key] = tinted
        return tinted
    }

    private static func compositeOpaqueCGColor(
        tint: UIColor,
        alpha: CGFloat,
        traits: UITraitCollection
    ) -> CGColor {
        let base = UIColor.systemBackground.resolvedColor(with: traits)
        let overlay = tint.resolvedColor(with: traits)
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        var br: CGFloat = 0, bg: CGFloat = 0, bb: CGFloat = 0, ba: CGFloat = 0
        overlay.getRed(&r, green: &g, blue: &b, alpha: &a)
        base.getRed(&br, green: &bg, blue: &bb, alpha: &ba)
        return UIColor(
            red: br * (1 - alpha) + r * alpha,
            green: bg * (1 - alpha) + g * alpha,
            blue: bb * (1 - alpha) + b * alpha,
            alpha: 1.0
        ).cgColor
    }

    static func colors(
        for kind: AcademicEventKind,
        isPastDimmed: Bool,
        traits: UITraitCollection
    ) -> LayerColors {
        let isDark = traits.userInterfaceStyle == .dark
        let key = ColorKey(kind: kind, isDark: isDark, isPastDimmed: isPastDimmed)
        if let cached = layerColorCache[key] { return cached }

        let kindColor = kindUIColor(for: kind)
        let baseTintAlpha: CGFloat = isDark ? 0.18 : 0.10
        let baseBorderAlpha: CGFloat = isDark ? 0.24 : 0.28
        let dimFactor: CGFloat = isPastDimmed ? 0.72 : 1.0

        let resolved = LayerColors(
            compositeFill: compositeOpaqueCGColor(tint: kindColor, alpha: baseTintAlpha * dimFactor, traits: traits),
            border: kindColor.withAlphaComponent(baseBorderAlpha * dimFactor).resolvedColor(with: traits).cgColor,
            accent: kindColor.withAlphaComponent(dimFactor).resolvedColor(with: traits).cgColor
        )
        layerColorCache[key] = resolved
        return resolved
    }

    static func allDayPillColors(
        for span: TimelineAllDaySpanItem,
        isPastDimmed: Bool,
        traits: UITraitCollection
    ) -> AllDayPillColors {
        let isDark = traits.userInterfaceStyle == .dark
        let isCalendarEvent: Bool
        let colorKey: String
        let tintColor: UIColor
        let tintAlpha: CGFloat
        let borderAlpha: CGFloat
        let borderWidth: CGFloat
        let titleOpacity: Float

        switch span.payload {
        case .calendarEvent(let event):
            isCalendarEvent = true
            colorKey = event.colorHex
            tintColor = UIColor(hex: event.colorHex)
            tintAlpha = isDark ? 0.24 : 0.14
            borderAlpha = isDark ? 0.55 : 0.35
            borderWidth = 0.75
            titleOpacity = 1.0
        case .courseEvent(let item):
            isCalendarEvent = false
            colorKey = item.event.kind.rawValue
            tintColor = kindUIColor(for: item.event.kind)
            tintAlpha = isDark ? 0.18 : 0.10
            borderAlpha = 0
            borderWidth = 0
            titleOpacity = isPastDimmed ? 0.76 : 1.0
        }

        let key = AllDayColorKey(
            isCalendarEvent: isCalendarEvent,
            colorKey: colorKey,
            isDark: isDark,
            isPastDimmed: isPastDimmed
        )
        if let cached = allDayColorCache[key] { return cached }

        let resolved = AllDayPillColors(
            compositeFill: compositeOpaqueCGColor(tint: tintColor, alpha: tintAlpha, traits: traits),
            accent: tintColor.resolvedColor(with: traits).cgColor,
            border: tintColor.withAlphaComponent(borderAlpha).resolvedColor(with: traits).cgColor,
            borderWidth: borderWidth,
            titleOpacity: titleOpacity
        )
        allDayColorCache[key] = resolved
        return resolved
    }

    private static func renderBitmap(
        size: CGSize,
        scale: CGFloat,
        draw: (CGContext, CGRect) -> Void
    ) -> CachedBitmap? {
        guard size.width > 0, size.height > 0 else { return nil }
        let safeScale = max(1, scale)
        let format = UIGraphicsImageRendererFormat()
        format.scale = safeScale
        format.opaque = false
        format.preferredRange = .standard
        let renderer = UIGraphicsImageRenderer(size: size, format: format)
        let uiImage = renderer.image { rendererContext in
            draw(rendererContext.cgContext, CGRect(origin: .zero, size: size))
        }
        guard let cgImage = uiImage.cgImage else { return nil }
        return CachedBitmap(image: cgImage, size: size)
    }

    static func metricsKey(
        blockSize: CGSize,
        hasRoom: Bool,
        hasAlias: Bool
    ) -> CardMetricsKey {
        let m = ScheduleTimelineEngine.cardMetrics(
            blockHeight: Double(blockSize.height),
            blockWidth: Double(blockSize.width),
            hasRoom: hasRoom,
            hasAlias: hasAlias,
            style: .ios
        )
        return CardMetricsKey(
            titleFontSizeTenths: Int((m.titleFontSize * 10).rounded()),
            metaFontSizeTenths: Int((m.metaFontSize * 10).rounded()),
            titleMode: m.titleMode,
            titleLineLimit: m.titleLineLimit,
            showTime: m.showTime,
            showRoom: m.showRoom,
            inlineRoomWithTime: m.inlineRoomWithTime
        )
    }

    private static func cardTextCacheKey(
        block: ScheduleTimelineBlock,
        widthPx: Int,
        scaleTenths: Int,
        metricsKey: CardMetricsKey,
        isDark: Bool,
        calendar: Calendar
    ) -> NSString {
        let item = block.event
        let timeText = block.timeRangeText.isEmpty
            ? ScheduleTimelineEngine.formattedClockTimeRange(for: item.event, calendar: calendar)
            : block.timeRangeText
        let modeCode: Int
        switch metricsKey.titleMode {
        case .aliasOnly: modeCode = 0
        case .aliasWithCompact: modeCode = 1
        case .fullTitle: modeCode = 2
        }
        return "\(item.id.uuidString)|\(Int(block.day.timeIntervalSinceReferenceDate))|\(item.courseAlias)|\(item.event.title)|\(item.effectiveRoom)|\(timeText)|\(item.event.kind.rawValue)|\(block.isPointInTime ? 1 : 0)|\(widthPx)|\(scaleTenths)|\(metricsKey.titleFontSizeTenths)-\(metricsKey.metaFontSizeTenths)-\(modeCode)-\(metricsKey.titleLineLimit)-\(metricsKey.showTime ? 1 : 0)-\(metricsKey.showRoom ? 1 : 0)-\(metricsKey.inlineRoomWithTime ? 1 : 0)|\(isDark ? 1 : 0)" as NSString
    }

    static func cachedCardTextImage(
        block: ScheduleTimelineBlock,
        width: CGFloat,
        metricsKey: CardMetricsKey,
        scale: CGFloat,
        calendar: Calendar,
        isDark: Bool
    ) -> CachedBitmap? {
        let safeScale = max(1, scale)
        let widthPx = max(1, Int((max(1, width) * safeScale).rounded()))
        let scaleTenths = Int((safeScale * 10).rounded())
        let key = cardTextCacheKey(
            block: block,
            widthPx: widthPx,
            scaleTenths: scaleTenths,
            metricsKey: metricsKey,
            isDark: isDark,
            calendar: calendar
        )
        return cardTextImageCache.object(forKey: key)
    }

    static func renderCardTextImage(
        block: ScheduleTimelineBlock,
        blockSize: CGSize,
        scale: CGFloat,
        calendar: Calendar,
        traits: UITraitCollection
    ) -> (bitmap: CachedBitmap?, metricsKey: CardMetricsKey, wasCacheHit: Bool) {
        let safeScale = max(1, scale)
        let safeWidth = max(1, blockSize.width)
        let widthPx = max(1, Int((safeWidth * safeScale).rounded()))
        let scaleTenths = Int((safeScale * 10).rounded())
        let isDark = traits.userInterfaceStyle == .dark
        let item = block.event
        let hasRoom = !item.effectiveRoom.isEmpty
        let hasAlias = !item.courseAlias.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty

        let m = ScheduleTimelineEngine.cardMetrics(
            blockHeight: Double(blockSize.height),
            blockWidth: Double(safeWidth),
            hasRoom: hasRoom,
            hasAlias: hasAlias,
            style: .ios
        )
        let mKey = CardMetricsKey(
            titleFontSizeTenths: Int((m.titleFontSize * 10).rounded()),
            metaFontSizeTenths: Int((m.metaFontSize * 10).rounded()),
            titleMode: m.titleMode,
            titleLineLimit: m.titleLineLimit,
            showTime: m.showTime,
            showRoom: m.showRoom,
            inlineRoomWithTime: m.inlineRoomWithTime
        )
        let key = cardTextCacheKey(
            block: block,
            widthPx: widthPx,
            scaleTenths: scaleTenths,
            metricsKey: mKey,
            isDark: isDark,
            calendar: calendar
        )

        if let cached = cardTextImageCache.object(forKey: key) {
            return (cached, mKey, true)
        }

        let resolvedKindColor = kindUIColor(for: item.event.kind).resolvedColor(with: traits)
        let resolvedLabelColor = UIColor.label.resolvedColor(with: traits)
        let resolvedSecondaryColor = UIColor.secondaryLabel.resolvedColor(with: traits)

        let hPad = CGFloat(m.horizontalPadding)
        let vPad = CGFloat(m.verticalPadding)
        let spacing = CGFloat(m.spacing)
        let contentX = 3 + hPad
        let contentWidth = max(4, safeWidth - contentX - hPad)
        let paragraphStyle = m.titleLineLimit == 1 ? singleLineParagraphStyle : wrappingParagraphStyle

        func buildTitleAttr(fontSize: CGFloat) -> NSMutableAttributedString {
            let attr = NSMutableAttributedString()
            switch m.titleMode {
            case .aliasOnly:
                attr.append(NSAttributedString(string: item.displayCourseTag, attributes: [
                    .font: font(size: fontSize, weight: .bold),
                    .foregroundColor: resolvedKindColor,
                    .paragraphStyle: paragraphStyle
                ]))
            case .aliasWithCompact:
                attr.append(NSAttributedString(string: item.displayCourseTag + " ", attributes: [
                    .font: font(size: fontSize, weight: .bold),
                    .foregroundColor: resolvedKindColor,
                    .paragraphStyle: paragraphStyle
                ]))
                attr.append(NSAttributedString(string: item.displayCompactTitle, attributes: [
                    .font: font(size: fontSize, weight: .semibold),
                    .foregroundColor: resolvedLabelColor,
                    .paragraphStyle: paragraphStyle
                ]))
            case .fullTitle:
                attr.append(NSAttributedString(string: item.event.title, attributes: [
                    .font: font(size: fontSize, weight: .semibold),
                    .foregroundColor: resolvedLabelColor,
                    .paragraphStyle: paragraphStyle
                ]))
            }
            return attr
        }

        var titleFontSize = CGFloat(m.titleFontSize)
        var titleAttr = buildTitleAttr(fontSize: titleFontSize)
        let maxTitleHeight = max(CGFloat(m.titleLineHeight), CGFloat(m.titleLineLimit) * CGFloat(m.titleLineHeight) + 2)
        let titleH: CGFloat
        if m.titleLineLimit == 1 {
            let singleLineWidth = titleAttr.size().width
            if singleLineWidth > contentWidth && singleLineWidth > 0 {
                let scaleFactor = max(0.85, contentWidth / singleLineWidth)
                if scaleFactor < 0.995 {
                    titleFontSize *= scaleFactor
                    titleAttr = buildTitleAttr(fontSize: titleFontSize)
                }
            }
            titleH = CGFloat(m.titleLineHeight)
        } else {
            let measured = titleAttr.boundingRect(
                with: CGSize(width: contentWidth, height: maxTitleHeight),
                options: [.usesLineFragmentOrigin, .usesFontLeading],
                context: nil
            )
            titleH = min(maxTitleHeight, max(CGFloat(m.titleLineHeight), ceil(measured.height)))
        }

        var measuredHeight = vPad
        let titleY = measuredHeight
        measuredHeight += titleH + spacing

        let metaFontSize = CGFloat(m.metaFontSize)
        let metaH = ceil(CGFloat(m.metaLineHeight))
        let timeY = measuredHeight
        if m.showTime {
            measuredHeight += metaH + spacing
        }

        let showInlineRoom = m.showTime && m.inlineRoomWithTime && hasRoom
        let showStandaloneRoom = m.showRoom && !m.inlineRoomWithTime && hasRoom
        let roomY = measuredHeight
        if showStandaloneRoom {
            measuredHeight += metaH
        } else if m.showTime {
            measuredHeight = max(vPad + titleH, measuredHeight - spacing)
        } else {
            measuredHeight = vPad + titleH
        }

        let timeText = block.timeRangeText.isEmpty
            ? ScheduleTimelineEngine.formattedClockTimeRange(for: item.event, calendar: calendar)
            : block.timeRangeText

        let bitmapSize = CGSize(width: safeWidth, height: max(1, ceil(measuredHeight + vPad)))
        let bitmap = renderBitmap(size: bitmapSize, scale: safeScale) { ctx, _ in
            let titleRect = CGRect(x: contentX, y: titleY, width: contentWidth, height: titleH)
            titleAttr.draw(
                with: titleRect,
                options: [.usesLineFragmentOrigin, .usesFontLeading, .truncatesLastVisibleLine],
                context: nil
            )

            if m.showTime {
                var x = contentX
                if block.isPointInTime,
                   let symbol = tintedSymbol(
                        name: item.event.kind.sfSymbol,
                        pointSize: max(8, metaFontSize - 0.5),
                        colorKey: item.event.kind.rawValue,
                        tintColor: kindUIColor(for: item.event.kind),
                        traits: traits
                   ) {
                    let iconSize = max(9, metaFontSize + 1)
                    let iconRect = CGRect(
                        x: x,
                        y: timeY + (metaH - iconSize) * 0.5,
                        width: iconSize,
                        height: iconSize
                    )
                    symbol.draw(in: iconRect)
                    x += iconSize + 4
                }

                let timeAttributes: [NSAttributedString.Key: Any] = [
                    .font: font(size: metaFontSize, weight: .regular, monospaced: true),
                    .foregroundColor: resolvedSecondaryColor,
                    .paragraphStyle: singleLineParagraphStyle
                ]

                if showInlineRoom {
                    let maxTimeW = max(10, contentX + contentWidth - x)
                    let timeFit = min(maxTimeW, ceil((timeText as NSString).size(withAttributes: timeAttributes).width))
                    (timeText as NSString).draw(
                        with: CGRect(x: x, y: timeY, width: timeFit, height: metaH),
                        options: [.usesLineFragmentOrigin, .usesFontLeading],
                        attributes: timeAttributes,
                        context: nil
                    )
                    x += timeFit + 4

                    let sepH = max(7, metaFontSize - 1)
                    let sepRect = CGRect(x: x, y: timeY + (metaH - sepH) * 0.5, width: 1.5, height: sepH)
                    ctx.setFillColor(resolvedKindColor.withAlphaComponent(0.45).cgColor)
                    ctx.fill(sepRect)
                    x += 5.5

                    let remW = max(0, contentX + contentWidth - x)
                    if remW > 4 {
                        let roomAttributes: [NSAttributedString.Key: Any] = [
                            .font: font(size: metaFontSize, weight: .regular),
                            .foregroundColor: resolvedSecondaryColor,
                            .paragraphStyle: singleLineParagraphStyle
                        ]
                        (item.effectiveRoom as NSString).draw(
                            with: CGRect(x: x, y: timeY, width: remW, height: metaH),
                            options: [.usesLineFragmentOrigin, .usesFontLeading],
                            attributes: roomAttributes,
                            context: nil
                        )
                    }
                } else {
                    let timeWidth = max(4, contentX + contentWidth - x)
                    (timeText as NSString).draw(
                        with: CGRect(x: x, y: timeY, width: timeWidth, height: metaH),
                        options: [.usesLineFragmentOrigin, .usesFontLeading],
                        attributes: timeAttributes,
                        context: nil
                    )
                }
            }

            if showStandaloneRoom {
                let roomAttributes: [NSAttributedString.Key: Any] = [
                    .font: font(size: metaFontSize, weight: .regular),
                    .foregroundColor: resolvedSecondaryColor,
                    .paragraphStyle: singleLineParagraphStyle
                ]
                (item.effectiveRoom as NSString).draw(
                    with: CGRect(x: contentX, y: roomY, width: contentWidth, height: metaH),
                    options: [.usesLineFragmentOrigin, .usesFontLeading],
                    attributes: roomAttributes,
                    context: nil
                )
            }
        }

        if let bitmap {
            cardTextImageCache.setObject(bitmap, forKey: key)
        }
        return (bitmap, mKey, false)
    }

    static func timeAxisHourBitmap(
        hour: Int,
        text: String,
        scale: CGFloat,
        traits: UITraitCollection
    ) -> CachedBitmap? {
        let safeScale = max(1, scale)
        let scaleTenths = Int((safeScale * 10).rounded())
        let isDark = traits.userInterfaceStyle == .dark
        let key = "h|\(hour)|\(text)|\(scaleTenths)|\(isDark ? 1 : 0)" as NSString
        if let cached = timeAxisBitmapCache.object(forKey: key) {
            return cached
        }
        let attrs: [NSAttributedString.Key: Any] = [
            .font: font(size: 11, weight: .regular, monospaced: true),
            .foregroundColor: UIColor.secondaryLabel.resolvedColor(with: traits)
        ]
        let measured = (text as NSString).size(withAttributes: attrs)
        let size = CGSize(width: max(1, ceil(measured.width)), height: max(1, ceil(measured.height)))
        guard let bitmap = renderBitmap(size: size, scale: safeScale, draw: { _, _ in
            (text as NSString).draw(at: .zero, withAttributes: attrs)
        }) else {
            return nil
        }
        timeAxisBitmapCache.setObject(bitmap, forKey: key)
        return bitmap
    }

    static func timeAxisCurrentTimeBadgeBitmap(
        text: String,
        scale: CGFloat,
        traits: UITraitCollection
    ) -> CachedBitmap? {
        let safeScale = max(1, scale)
        let scaleTenths = Int((safeScale * 10).rounded())
        let isDark = traits.userInterfaceStyle == .dark
        let key = "b|\(text)|\(scaleTenths)|\(isDark ? 1 : 0)" as NSString
        if let cached = timeAxisBitmapCache.object(forKey: key) {
            return cached
        }
        let attrs: [NSAttributedString.Key: Any] = [
            .font: font(size: 10.5, weight: .bold, monospaced: true),
            .foregroundColor: UIColor.white
        ]
        let textSize = (text as NSString).size(withAttributes: attrs)
        let pillSize = CGSize(width: max(1, ceil(textSize.width + 8)), height: max(1, ceil(textSize.height + 3)))
        let redCG = UIColor.systemRed.resolvedColor(with: traits).cgColor
        guard let bitmap = renderBitmap(size: pillSize, scale: safeScale, draw: { ctx, b in
            let path = CGPath(roundedRect: b, cornerWidth: 4, cornerHeight: 4, transform: nil)
            ctx.addPath(path)
            ctx.setFillColor(redCG)
            ctx.fillPath()
            (text as NSString).draw(at: CGPoint(x: 4, y: 1.5), withAttributes: attrs)
        }) else {
            return nil
        }
        timeAxisBitmapCache.setObject(bitmap, forKey: key)
        return bitmap
    }

    static func renderAllDayTitleImage(
        span: TimelineAllDaySpanItem,
        maxTextWidth: CGFloat,
        pillHeight: CGFloat,
        scale: CGFloat,
        traits: UITraitCollection
    ) -> (bitmap: CachedBitmap?, titleKey: AllDayTitleKey) {
        let payloadKey: String
        let colorKey: String
        let tintColor: UIColor
        let showHolidayIcon: Bool
        let showDot: Bool
        let title: String

        switch span.payload {
        case .calendarEvent(let event):
            payloadKey = "cal|\(event.colorHex)|\(event.title)|\(event.isHoliday ? 1 : 0)"
            colorKey = event.colorHex
            tintColor = UIColor(hex: event.colorHex)
            showHolidayIcon = event.isHoliday
            showDot = !event.isHoliday
            title = event.title
        case .courseEvent(let item):
            payloadKey = "course|\(item.event.kind.rawValue)|\(item.event.title)"
            colorKey = item.event.kind.rawValue
            tintColor = kindUIColor(for: item.event.kind)
            showHolidayIcon = false
            showDot = false
            title = item.event.title
        }

        let titleFont = font(size: 11, weight: .semibold)
        let leadWidth: CGFloat = showHolidayIcon ? 15 : (showDot ? 9 : 0)
        let naturalWidth: CGFloat
        if let cachedWidth = allDayNaturalTitleWidthCache[payloadKey] {
            naturalWidth = cachedWidth
        } else {
            let measured = (title as NSString).size(withAttributes: [.font: titleFont]).width
            let clamped = min(480, max(4, ceil(measured + leadWidth)))
            allDayNaturalTitleWidthCache[payloadKey] = clamped
            naturalWidth = clamped
        }

        let safeMaxW = max(4, maxTextWidth)
        let widthBucket: Int
        let renderWidth: CGFloat
        if naturalWidth <= safeMaxW {
            widthBucket = 0
            renderWidth = naturalWidth
        } else {
            widthBucket = max(4, Int((safeMaxW / 4.0).rounded(.down)) * 4)
            renderWidth = CGFloat(widthBucket)
        }

        let safeScale = max(1, scale)
        let scaleTenths = Int((safeScale * 10).rounded())
        let isDark = traits.userInterfaceStyle == .dark
        let titleKey = AllDayTitleKey(
            payloadKey: payloadKey,
            widthBucket: widthBucket,
            scaleTenths: scaleTenths,
            isDark: isDark
        )
        let cacheKey = "\(payloadKey)|\(widthBucket)|\(scaleTenths)|\(isDark ? 1 : 0)" as NSString
        if let cached = allDayTitleImageCache.object(forKey: cacheKey) {
            return (cached, titleKey)
        }

        let resolvedLabelColor = UIColor.label.resolvedColor(with: traits)
        let resolvedTintCG = tintColor.resolvedColor(with: traits).cgColor
        let bitmapSize = CGSize(width: renderWidth, height: max(1, pillHeight))
        let bitmap = renderBitmap(size: bitmapSize, scale: safeScale) { ctx, b in
            var textX: CGFloat = 0
            if showHolidayIcon,
               let icon = tintedSymbol(
                    name: "calendar.badge.clock",
                    pointSize: 10,
                    colorKey: colorKey,
                    tintColor: tintColor,
                    traits: traits
               ) {
                let iconSize: CGFloat = 11
                icon.draw(in: CGRect(x: 0, y: (b.height - iconSize) * 0.5, width: iconSize, height: iconSize))
                textX = iconSize + 4
            } else if showDot {
                let dotSize: CGFloat = 5
                ctx.setFillColor(resolvedTintCG)
                ctx.fillEllipse(in: CGRect(x: 0, y: (b.height - dotSize) * 0.5, width: dotSize, height: dotSize))
                textX = dotSize + 4
            }

            let labelH = min(b.height, max(13, ceil(titleFont.lineHeight)))
            let textRect = CGRect(
                x: textX,
                y: (b.height - labelH) * 0.5,
                width: max(4, b.width - textX),
                height: labelH
            )
            let attrs: [NSAttributedString.Key: Any] = [
                .font: titleFont,
                .foregroundColor: resolvedLabelColor,
                .paragraphStyle: singleLineParagraphStyle
            ]
            (title as NSString).draw(
                with: textRect,
                options: [.usesLineFragmentOrigin, .usesFontLeading],
                attributes: attrs,
                context: nil
            )
        }

        if let bitmap {
            allDayTitleImageCache.setObject(bitmap, forKey: cacheKey)
        }
        return (bitmap, titleKey)
    }
}

@MainActor
final class IOSNativeTimelineCardView: UIView, UIContextMenuInteractionDelegate {
    private let accentLayer = CALayer()
    private let textLayer = CALayer()

    private var currentBlock: ScheduleTimelineBlock?
    private var currentLanguage: AppLanguage = .vietnamese
    private var currentCalendar: Calendar = StudentDashboardEngine.hanuCalendar
    private(set) var currentMetricsKey: IOSCardAssetCache.CardMetricsKey?
    private var lastRenderedWidthPx: Int = 0
    private var lastRenderedScaleTenths: Int = 0
    private var lastRenderedIsDark: Bool?
    private var lastAccentHeight: CGFloat = 0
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
        isOpaque = true
        layer.cornerRadius = 6
        layer.cornerCurve = .continuous
        layer.borderWidth = 0.5

        accentLayer.frame = CGRect(x: 0, y: 0, width: 3, height: 0)
        layer.addSublayer(accentLayer)
        layer.addSublayer(textLayer)

        isAccessibilityElement = true
        accessibilityTraits = [.button]

        let tap = UITapGestureRecognizer(target: self, action: #selector(handleTap))
        addGestureRecognizer(tap)

        let menuInteraction = UIContextMenuInteraction(delegate: self)
        addInteraction(menuInteraction)

        registerForTraitChanges([UITraitUserInterfaceStyle.self, UITraitDisplayScale.self]) { (self: IOSNativeTimelineCardView, _) in
            self.refreshForTraitChange()
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func prepareForReuse() {
        currentBlock = nil
        currentMetricsKey = nil
        lastRenderedWidthPx = 0
        lastRenderedScaleTenths = 0
        lastRenderedIsDark = nil
        lastAccentHeight = 0
        isPastDimmed = false
        onSelect = nil
        contextMenuProvider = nil
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        textLayer.contents = nil
        CATransaction.commit()
        alpha = 1.0
    }

    @discardableResult
    func configure(
        block: ScheduleTimelineBlock,
        blockSize: CGSize,
        language: AppLanguage,
        calendar: Calendar,
        isPastDimmed: Bool,
        onSelect: @escaping () -> Void,
        contextMenuProvider: @escaping (AcademicEventWithCourse) -> UIMenu
    ) -> Bool {
        self.currentBlock = block
        self.currentLanguage = language
        self.currentCalendar = calendar
        self.isPastDimmed = isPastDimmed
        self.onSelect = onSelect
        self.contextMenuProvider = contextMenuProvider
        isHidden = false
        isAccessibilityElement = true

        let traits = traitCollection
        let scale = max(1, traits.displayScale)
        let isDark = traits.userInterfaceStyle == .dark
        let colors = IOSCardAssetCache.colors(for: block.event.event.kind, isPastDimmed: isPastDimmed, traits: traits)
        let rendered = IOSCardAssetCache.renderCardTextImage(
            block: block,
            blockSize: blockSize,
            scale: scale,
            calendar: calendar,
            traits: traits
        )

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.backgroundColor = colors.compositeFill
        layer.borderColor = colors.border
        accentLayer.backgroundColor = colors.accent
        accentLayer.frame = CGRect(x: 0, y: 0, width: 3, height: blockSize.height)
        lastAccentHeight = blockSize.height
        applyTextBitmap(rendered.bitmap, scale: scale, isPastDimmed: isPastDimmed)
        CATransaction.commit()

        currentMetricsKey = rendered.metricsKey
        lastRenderedWidthPx = max(1, Int((max(1, blockSize.width) * scale).rounded()))
        lastRenderedScaleTenths = Int((scale * 10).rounded())
        lastRenderedIsDark = isDark
        return rendered.wasCacheHit
    }

    func updateForInteractiveZoom(blockSize: CGSize, scale: CGFloat, isDark: Bool) {
        if abs(blockSize.height - lastAccentHeight) > 0.25 {
            accentLayer.frame = CGRect(x: 0, y: 0, width: 3, height: blockSize.height)
            lastAccentHeight = blockSize.height
        }
        guard let block = currentBlock else { return }
        let item = block.event
        let hasAlias = !item.courseAlias.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let nextKey = IOSCardAssetCache.metricsKey(
            blockSize: blockSize,
            hasRoom: !item.effectiveRoom.isEmpty,
            hasAlias: hasAlias
        )
        if nextKey != currentMetricsKey,
           let cached = IOSCardAssetCache.cachedCardTextImage(
                block: block,
                width: blockSize.width,
                metricsKey: nextKey,
                scale: scale,
                calendar: currentCalendar,
                isDark: isDark
           ) {
            applyTextBitmap(cached, scale: scale, isPastDimmed: isPastDimmed)
            currentMetricsKey = nextKey
            lastRenderedWidthPx = max(1, Int((max(1, blockSize.width) * scale).rounded()))
            lastRenderedScaleTenths = Int((scale * 10).rounded())
            lastRenderedIsDark = isDark
        }
    }

    func updateMetricsIfNeeded(for blockSize: CGSize) {
        if abs(blockSize.height - lastAccentHeight) > 0.25 {
            accentLayer.frame = CGRect(x: 0, y: 0, width: 3, height: blockSize.height)
            lastAccentHeight = blockSize.height
        }
        guard let block = currentBlock else { return }
        let traits = traitCollection
        let scale = max(1, traits.displayScale)
        let isDark = traits.userInterfaceStyle == .dark
        let widthPx = max(1, Int((max(1, blockSize.width) * scale).rounded()))
        let scaleTenths = Int((scale * 10).rounded())
        let item = block.event
        let hasAlias = !item.courseAlias.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let nextKey = IOSCardAssetCache.metricsKey(
            blockSize: blockSize,
            hasRoom: !item.effectiveRoom.isEmpty,
            hasAlias: hasAlias
        )
        guard nextKey != currentMetricsKey
            || widthPx != lastRenderedWidthPx
            || scaleTenths != lastRenderedScaleTenths
            || isDark != lastRenderedIsDark else {
            return
        }

        let rendered = IOSCardAssetCache.renderCardTextImage(
            block: block,
            blockSize: blockSize,
            scale: scale,
            calendar: currentCalendar,
            traits: traits
        )
        applyTextBitmap(rendered.bitmap, scale: scale, isPastDimmed: isPastDimmed)
        currentMetricsKey = rendered.metricsKey
        lastRenderedWidthPx = widthPx
        lastRenderedScaleTenths = scaleTenths
        lastRenderedIsDark = isDark
    }

    private func refreshForTraitChange() {
        guard let block = currentBlock, !isHidden, bounds.width > 0, bounds.height > 0 else { return }
        let traits = traitCollection
        let scale = max(1, traits.displayScale)
        let isDark = traits.userInterfaceStyle == .dark
        let colors = IOSCardAssetCache.colors(for: block.event.event.kind, isPastDimmed: isPastDimmed, traits: traits)
        let rendered = IOSCardAssetCache.renderCardTextImage(
            block: block,
            blockSize: bounds.size,
            scale: scale,
            calendar: currentCalendar,
            traits: traits
        )
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.backgroundColor = colors.compositeFill
        layer.borderColor = colors.border
        accentLayer.backgroundColor = colors.accent
        applyTextBitmap(rendered.bitmap, scale: scale, isPastDimmed: isPastDimmed)
        CATransaction.commit()
        currentMetricsKey = rendered.metricsKey
        lastRenderedWidthPx = max(1, Int((max(1, bounds.width) * scale).rounded()))
        lastRenderedScaleTenths = Int((scale * 10).rounded())
        lastRenderedIsDark = isDark
    }

    private func applyTextBitmap(_ bitmap: IOSCardAssetCache.CachedBitmap?, scale: CGFloat, isPastDimmed: Bool) {
        textLayer.contentsScale = scale
        textLayer.contents = bitmap?.image
        textLayer.frame = CGRect(origin: .zero, size: bitmap?.size ?? .zero)
        textLayer.opacity = isPastDimmed ? 0.76 : 1.0
    }

    static func kindUIColor(for kind: AcademicEventKind) -> UIColor {
        IOSCardAssetCache.kindUIColor(for: kind)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let h = bounds.height
        if abs(h - lastAccentHeight) > 0.25 {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            accentLayer.frame = CGRect(x: 0, y: 0, width: 3, height: h)
            CATransaction.commit()
            lastAccentHeight = h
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
