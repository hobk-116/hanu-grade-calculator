import SwiftUI
import AppKit
import GradeCalculatorCore

@MainActor
enum MacCardAssetCache {
    struct LayerColors {
        let background: CGColor
        let border: CGColor
        let tint: CGColor
        let accent: CGColor
        let compositeFill: CGColor
    }

    struct CardMetricsKey: Equatable {
        let titleFontSize: Double
        let showTime: Bool
        let showRoom: Bool
        let showCourseTag: Bool
        let titleLineLimit: Int
    }

    final class CachedCardTextBitmap {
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
        let isHovered: Bool
    }

    private struct AllDayColorKey: Hashable {
        let isCalendarEvent: Bool
        let colorKey: String
        let isDark: Bool
        let isPastDimmed: Bool
        let isHovered: Bool
    }

    private struct TintedSymbolKey: Hashable {
        let name: String
        let pointSizeTenths: Int
        let kind: AcademicEventKind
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

    private static var fontCache: [String: NSFont] = [:]
    private static var symbolCache: [String: NSImage] = [:]
    private static var tintedSymbolCache: [TintedSymbolKey: NSImage] = [:]
    private static var tintedHolidaySymbolCache: [String: NSImage] = [:]
    private static var backgroundCache: [Bool: CGColor] = [:]
    private static var layerColorCache: [ColorKey: LayerColors] = [:]
    private static var allDayColorCache: [AllDayColorKey: AllDayPillColors] = [:]
    private static var allDayNaturalTitleWidthCache: [String: CGFloat] = [:]

    private static let cardTextImageCache: NSCache<NSString, CachedCardTextBitmap> = {
        let cache = NSCache<NSString, CachedCardTextBitmap>()
        cache.countLimit = 512
        return cache
    }()

    private static let allDayTitleImageCache: NSCache<NSString, CachedCardTextBitmap> = {
        let cache = NSCache<NSString, CachedCardTextBitmap>()
        cache.countLimit = 256
        return cache
    }()

    private static let timeAxisBitmapCache: NSCache<NSString, CachedCardTextBitmap> = {
        let cache = NSCache<NSString, CachedCardTextBitmap>()
        cache.countLimit = 128
        return cache
    }()

    private static let headerImageCache: NSCache<NSString, CGImage> = {
        let cache = NSCache<NSString, CGImage>()
        cache.countLimit = 128
        return cache
    }()

    private static let allDayImageCache: NSCache<NSString, CGImage> = {
        let cache = NSCache<NSString, CGImage>()
        cache.countLimit = 128
        return cache
    }()

    private static let holidaySymbol: NSImage? = {
        let cfg = NSImage.SymbolConfiguration(pointSize: 9.5, weight: .semibold)
        return NSImage(systemSymbolName: "calendar.badge.clock", accessibilityDescription: nil)?
            .withSymbolConfiguration(cfg)
    }()

    static func kindNSColor(for kind: AcademicEventKind) -> NSColor {
        switch kind {
        case .lecture: return .systemBlue
        case .tutorial: return .systemTeal
        case .deadline: return .systemOrange
        case .exam: return .systemRed
        }
    }

    static func font(size: CGFloat, weight: NSFont.Weight, monospacedDigits: Bool) -> NSFont {
        let key = "\(Int((size * 10).rounded()))-\(weight.rawValue)-\(monospacedDigits ? 1 : 0)"
        if let cached = fontCache[key] {
            return cached
        }
        let created: NSFont = monospacedDigits
            ? .monospacedDigitSystemFont(ofSize: size, weight: weight)
            : .systemFont(ofSize: size, weight: weight)
        fontCache[key] = created
        return created
    }

    static func symbolImage(name: String, pointSize: CGFloat) -> NSImage? {
        let key = "\(name)-\(Int((pointSize * 10).rounded()))"
        if let cached = symbolCache[key] {
            return cached
        }
        let config = NSImage.SymbolConfiguration(pointSize: pointSize, weight: .semibold)
        guard let image = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(config) else {
            return nil
        }
        symbolCache[key] = image
        return image
    }

    static func tintedSymbolImage(
        name: String,
        pointSize: CGFloat,
        kind: AcademicEventKind,
        kindColor: NSColor,
        isDark: Bool,
        appearance: NSAppearance
    ) -> NSImage? {
        let tenths = Int((pointSize * 10).rounded())
        let key = TintedSymbolKey(name: name, pointSizeTenths: tenths, kind: kind, isDark: isDark)
        if let cached = tintedSymbolCache[key] {
            return cached
        }
        guard let base = symbolImage(name: name, pointSize: pointSize) else {
            return nil
        }
        var tinted: NSImage?
        appearance.performAsCurrentDrawingAppearance {
            let size = base.size
            guard size.width > 0, size.height > 0 else { return }
            let image = NSImage(size: size, flipped: false) { rect in
                base.draw(in: rect)
                kindColor.setFill()
                rect.fill(using: .sourceAtop)
                return true
            }
            image.isTemplate = false
            tinted = image
        }
        if let tinted {
            tintedSymbolCache[key] = tinted
        }
        return tinted
    }

    static func tintedHolidaySymbol(for color: NSColor, isDark: Bool, appearance: NSAppearance) -> NSImage? {
        var resolvedHexKey = ""
        appearance.performAsCurrentDrawingAppearance {
            let srgb = color.usingColorSpace(.sRGB) ?? color
            resolvedHexKey = "\(isDark)-\(Int((srgb.redComponent * 255).rounded()))-\(Int((srgb.greenComponent * 255).rounded()))-\(Int((srgb.blueComponent * 255).rounded()))"
        }
        if let cached = tintedHolidaySymbolCache[resolvedHexKey] {
            return cached
        }
        guard let base = holidaySymbol else { return nil }
        var created: NSImage?
        appearance.performAsCurrentDrawingAppearance {
            let size = base.size
            guard size.width > 0, size.height > 0 else { return }
            let image = NSImage(size: size, flipped: false) { rect in
                base.draw(in: rect)
                color.setFill()
                rect.fill(using: .sourceAtop)
                return true
            }
            image.isTemplate = false
            created = image
        }
        if let created {
            tintedHolidaySymbolCache[resolvedHexKey] = created
        }
        return created
    }

    static func invalidateColorCache() {
        backgroundCache.removeAll(keepingCapacity: true)
        layerColorCache.removeAll(keepingCapacity: true)
        allDayColorCache.removeAll(keepingCapacity: true)
        allDayNaturalTitleWidthCache.removeAll(keepingCapacity: true)
        tintedSymbolCache.removeAll(keepingCapacity: true)
        tintedHolidaySymbolCache.removeAll(keepingCapacity: true)
        cardTextImageCache.removeAllObjects()
        allDayTitleImageCache.removeAllObjects()
        timeAxisBitmapCache.removeAllObjects()
        headerImageCache.removeAllObjects()
        allDayImageCache.removeAllObjects()
    }

    static func backgroundCGColor(isDark: Bool, appearance: NSAppearance) -> CGColor {
        if let cached = backgroundCache[isDark] {
            return cached
        }
        var resolved: CGColor = MacTimelinePalette.background.cgColor
        appearance.performAsCurrentDrawingAppearance {
            resolved = MacTimelinePalette.background.cgColor
        }
        backgroundCache[isDark] = resolved
        return resolved
    }

    static func colors(
        for kind: AcademicEventKind,
        kindColor: NSColor,
        isDark: Bool,
        isPastDimmed: Bool,
        isHovered: Bool,
        appearance: NSAppearance
    ) -> LayerColors {
        let key = ColorKey(kind: kind, isDark: isDark, isPastDimmed: isPastDimmed, isHovered: isHovered)
        if let cached = layerColorCache[key] {
            return cached
        }
        var resolved: LayerColors?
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
        let accentAlpha: CGFloat = (isPastDimmed && !isHovered) ? 0.68 : 1.0

        appearance.performAsCurrentDrawingAppearance {
            let bgColor = MacTimelinePalette.background
            let bgSRGB = bgColor.usingColorSpace(.sRGB) ?? NSColor.windowBackgroundColor.usingColorSpace(.sRGB)
            let tintSRGB = kindColor.usingColorSpace(.sRGB) ?? kindColor
            let compositeFill: CGColor
            if let bgSRGB {
                let r = bgSRGB.redComponent * (1 - bgAlpha) + tintSRGB.redComponent * bgAlpha
                let g = bgSRGB.greenComponent * (1 - bgAlpha) + tintSRGB.greenComponent * bgAlpha
                let b = bgSRGB.blueComponent * (1 - bgAlpha) + tintSRGB.blueComponent * bgAlpha
                compositeFill = NSColor(srgbRed: r, green: g, blue: b, alpha: 1.0).cgColor
            } else {
                compositeFill = bgColor.cgColor
            }
            resolved = LayerColors(
                background: bgColor.cgColor,
                border: kindColor.withAlphaComponent(borderAlpha).cgColor,
                tint: kindColor.withAlphaComponent(bgAlpha).cgColor,
                accent: kindColor.withAlphaComponent(accentAlpha).cgColor,
                compositeFill: compositeFill
            )
        }
        let result = resolved!
        layerColorCache[key] = result
        return result
    }

    private static func renderBitmapCGImage(
        size: CGSize,
        scale: CGFloat,
        appearance: NSAppearance,
        draw: (CGContext, CGRect) -> Void
    ) -> CGImage? {
        guard size.width > 0, size.height > 0 else { return nil }
        let safeScale = max(1, scale)
        let widthPx = max(1, Int((size.width * safeScale).rounded()))
        let heightPx = max(1, Int((size.height * safeScale).rounded()))
        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(
                data: nil,
                width: widthPx,
                height: heightPx,
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
              ) else {
            return nil
        }

        ctx.scaleBy(x: CGFloat(widthPx) / size.width, y: CGFloat(heightPx) / size.height)
        ctx.translateBy(x: 0, y: size.height)
        ctx.scaleBy(x: 1, y: -1)

        let gctx = NSGraphicsContext(cgContext: ctx, flipped: true)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = gctx
        appearance.performAsCurrentDrawingAppearance {
            draw(ctx, CGRect(origin: .zero, size: size))
        }
        NSGraphicsContext.restoreGraphicsState()
        return ctx.makeImage()
    }

    static func cardTooltipText(
        block: ScheduleTimelineBlock,
        language: AppLanguage,
        calendar: Calendar
    ) -> String {
        let item = block.event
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
        return tooltipParts.joined(separator: "\n")
    }

    static func cardAccessibilityLabel(block: ScheduleTimelineBlock) -> String {
        let item = block.event
        return "\(item.displayCourseTag), \(item.event.title)"
    }

    static func cardAccessibilityValue(
        block: ScheduleTimelineBlock,
        language: AppLanguage,
        calendar: Calendar
    ) -> String {
        let item = block.event
        let timeText = block.timeRangeText.isEmpty
            ? ScheduleTimelineEngine.formattedClockTimeRange(for: item.event, calendar: calendar)
            : block.timeRangeText
        return "\(timeText)\(item.effectiveRoom.isEmpty ? "" : ", \(item.effectiveRoom)"), \(item.event.localizedStatusLabel(language: language))"
    }

    static func metricsKey(blockHeight: Double, hasRoom: Bool) -> CardMetricsKey {
        let m = ScheduleTimelineEngine.cardMetrics(
            blockHeight: blockHeight,
            hasRoom: hasRoom,
            style: .macos
        )
        return CardMetricsKey(
            titleFontSize: m.titleFontSize,
            showTime: m.showTime,
            showRoom: m.showRoom,
            showCourseTag: m.showCourseTag,
            titleLineLimit: m.titleLineLimit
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
        return "\(item.id.uuidString)|\(Int(block.day.timeIntervalSinceReferenceDate))|\(item.courseAlias)|\(item.event.title)|\(item.effectiveRoom)|\(timeText)|\(item.event.kind.rawValue)|\(block.isPointInTime ? 1 : 0)|\(widthPx)|\(scaleTenths)|\(Int((metricsKey.titleFontSize * 10).rounded()))-\(metricsKey.showTime ? 1 : 0)-\(metricsKey.showRoom ? 1 : 0)-\(metricsKey.showCourseTag ? 1 : 0)-\(metricsKey.titleLineLimit)|\(isDark ? 1 : 0)" as NSString
    }

    static func cachedCardTextImage(
        block: ScheduleTimelineBlock,
        width: CGFloat,
        metricsKey: CardMetricsKey,
        scale: CGFloat,
        calendar: Calendar,
        isDark: Bool
    ) -> CachedCardTextBitmap? {
        let safeScale = max(1, scale)
        let widthPx = max(1, Int((width * safeScale).rounded()))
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
        width: CGFloat,
        blockHeight: CGFloat,
        scale: CGFloat,
        calendar: Calendar,
        isDark: Bool,
        appearance: NSAppearance
    ) -> (bitmap: CachedCardTextBitmap?, metricsKey: CardMetricsKey, wasCacheHit: Bool) {
        let safeScale = max(1, scale)
        let safeWidth = max(1, width)
        let widthPx = max(1, Int((safeWidth * safeScale).rounded()))
        let scaleTenths = Int((safeScale * 10).rounded())
        let item = block.event
        let m = ScheduleTimelineEngine.cardMetrics(
            blockHeight: Double(blockHeight),
            hasRoom: !item.effectiveRoom.isEmpty,
            style: .macos
        )
        let mKey = CardMetricsKey(
            titleFontSize: m.titleFontSize,
            showTime: m.showTime,
            showRoom: m.showRoom,
            showCourseTag: m.showCourseTag,
            titleLineLimit: m.titleLineLimit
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

        let timeText = block.timeRangeText.isEmpty
            ? ScheduleTimelineEngine.formattedClockTimeRange(for: item.event, calendar: calendar)
            : block.timeRangeText
        let kindColor = kindNSColor(for: item.event.kind)

        let hPad = CGFloat(m.horizontalPadding)
        let vPad = CGFloat(m.verticalPadding)
        let spacing = CGFloat(m.spacing)
        let contentX = 3 + hPad
        let contentWidth = max(4, safeWidth - contentX - hPad)

        let paragraphStyle = m.titleLineLimit == 1 ? singleLineParagraphStyle : wrappingParagraphStyle
        let hasAlias = !item.courseAlias.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        var measuredHeight: CGFloat = vPad
        var titleAttr = NSMutableAttributedString()
        var titleH: CGFloat = 0

        appearance.performAsCurrentDrawingAppearance {
            titleAttr = NSMutableAttributedString()
            let titleFontSize = CGFloat(m.titleFontSize)
            if hasAlias {
                titleAttr.append(NSAttributedString(string: item.displayCourseTag + " ", attributes: [
                    .font: font(size: titleFontSize, weight: .bold, monospacedDigits: false),
                    .foregroundColor: kindColor,
                    .paragraphStyle: paragraphStyle
                ]))
                titleAttr.append(NSAttributedString(string: item.displayCompactTitle, attributes: [
                    .font: font(size: titleFontSize, weight: .semibold, monospacedDigits: false),
                    .foregroundColor: NSColor.labelColor,
                    .paragraphStyle: paragraphStyle
                ]))
            } else {
                titleAttr.append(NSAttributedString(string: item.event.title, attributes: [
                    .font: font(size: titleFontSize, weight: .semibold, monospacedDigits: false),
                    .foregroundColor: NSColor.labelColor,
                    .paragraphStyle: paragraphStyle
                ]))
            }

            let maxTitleHeight = max(CGFloat(m.titleLineHeight), CGFloat(m.titleLineLimit) * CGFloat(m.titleLineHeight) + 2)
            if m.titleLineLimit == 1 {
                titleH = CGFloat(m.titleLineHeight)
            } else {
                let measured = titleAttr.boundingRect(
                    with: NSSize(width: contentWidth, height: maxTitleHeight),
                    options: [.usesLineFragmentOrigin, .usesFontLeading]
                )
                titleH = min(maxTitleHeight, max(CGFloat(m.titleLineHeight), ceil(measured.height)))
            }
        }

        let titleY = measuredHeight
        measuredHeight += titleH + spacing

        let metaFontSize = CGFloat(m.metaFontSize)
        let metaH = ceil(CGFloat(m.metaLineHeight))
        let timeY = measuredHeight
        if m.showTime {
            measuredHeight += metaH + spacing
        }

        let metaText: String
        let metaUsesKindColor: Bool
        if m.showRoom {
            metaText = item.effectiveRoom
            metaUsesKindColor = false
        } else if m.showCourseTag {
            metaText = item.displayCourseTag
            metaUsesKindColor = true
        } else {
            metaText = ""
            metaUsesKindColor = false
        }

        let metaY = measuredHeight
        if !metaText.isEmpty {
            measuredHeight += metaH
        } else if m.showTime {
            measuredHeight = max(vPad + titleH, measuredHeight - spacing)
        } else {
            measuredHeight = vPad + titleH
        }

        let bitmapSize = CGSize(width: safeWidth, height: max(1, ceil(measuredHeight + vPad)))
        let image = renderBitmapCGImage(size: bitmapSize, scale: safeScale, appearance: appearance) { _, _ in
            let titleRect = NSRect(x: contentX, y: titleY, width: contentWidth, height: titleH)
            titleAttr.draw(
                with: titleRect,
                options: [.usesLineFragmentOrigin, .usesFontLeading, .truncatesLastVisibleLine]
            )

            if m.showTime {
                var timeX = contentX
                if block.isPointInTime,
                   let symbol = tintedSymbolImage(
                        name: item.event.kind.sfSymbol,
                        pointSize: max(8, metaFontSize - 0.5),
                        kind: item.event.kind,
                        kindColor: kindColor,
                        isDark: isDark,
                        appearance: appearance
                   ) {
                    let iconSize = max(9, metaFontSize + 1)
                    let iconRect = NSRect(
                        x: timeX,
                        y: timeY + (metaH - iconSize) * 0.5,
                        width: iconSize,
                        height: iconSize
                    )
                    symbol.draw(in: iconRect, from: .zero, operation: .sourceOver, fraction: 1.0)
                    timeX += iconSize + 3
                }
                let timeWidth = max(4, contentX + contentWidth - timeX)
                let timeRect = NSRect(x: timeX, y: timeY, width: timeWidth, height: metaH)
                let timeAttributes: [NSAttributedString.Key: Any] = [
                    .font: font(size: metaFontSize, weight: .regular, monospacedDigits: true),
                    .foregroundColor: NSColor.secondaryLabelColor,
                    .paragraphStyle: singleLineParagraphStyle
                ]
                (timeText as NSString).draw(
                    with: timeRect,
                    options: [.usesLineFragmentOrigin, .usesFontLeading],
                    attributes: timeAttributes
                )
            }

            if !metaText.isEmpty {
                let metaRect = NSRect(x: contentX, y: metaY, width: contentWidth, height: metaH)
                let metaAttributes: [NSAttributedString.Key: Any] = [
                    .font: font(size: metaFontSize, weight: .regular, monospacedDigits: false),
                    .foregroundColor: metaUsesKindColor ? kindColor : NSColor.secondaryLabelColor,
                    .paragraphStyle: singleLineParagraphStyle
                ]
                (metaText as NSString).draw(
                    with: metaRect,
                    options: [.usesLineFragmentOrigin, .usesFontLeading],
                    attributes: metaAttributes
                )
            }
        }

        if let image {
            let wrapped = CachedCardTextBitmap(image: image, size: bitmapSize)
            cardTextImageCache.setObject(wrapped, forKey: key)
            return (wrapped, mKey, false)
        }
        return (nil, mKey, false)
    }

    static func timeAxisHourBitmap(
        hour: Int,
        text: String,
        scale: CGFloat,
        isDark: Bool,
        appearance: NSAppearance
    ) -> CachedCardTextBitmap? {
        let safeScale = max(1, scale)
        let scaleTenths = Int((safeScale * 10).rounded())
        let key = "h|\(hour)|\(text)|\(scaleTenths)|\(isDark ? 1 : 0)" as NSString
        if let cached = timeAxisBitmapCache.object(forKey: key) {
            return cached
        }
        let attrs: [NSAttributedString.Key: Any] = [
            .font: font(size: 10.5, weight: .regular, monospacedDigits: true),
            .foregroundColor: NSColor.secondaryLabelColor
        ]
        var measured = NSSize.zero
        appearance.performAsCurrentDrawingAppearance {
            measured = (text as NSString).size(withAttributes: attrs)
        }
        let size = CGSize(width: max(1, ceil(measured.width)), height: max(1, ceil(measured.height)))
        guard let image = renderBitmapCGImage(size: size, scale: safeScale, appearance: appearance, draw: { _, _ in
            (text as NSString).draw(at: .zero, withAttributes: attrs)
        }) else {
            return nil
        }
        let wrapped = CachedCardTextBitmap(image: image, size: size)
        timeAxisBitmapCache.setObject(wrapped, forKey: key)
        return wrapped
    }

    static func timeAxisCurrentTimeBadgeBitmap(
        text: String,
        scale: CGFloat,
        isDark: Bool,
        appearance: NSAppearance
    ) -> CachedCardTextBitmap? {
        let safeScale = max(1, scale)
        let scaleTenths = Int((safeScale * 10).rounded())
        let key = "b|\(text)|\(scaleTenths)|\(isDark ? 1 : 0)" as NSString
        if let cached = timeAxisBitmapCache.object(forKey: key) {
            return cached
        }
        let attrs: [NSAttributedString.Key: Any] = [
            .font: font(size: 10.5, weight: .bold, monospacedDigits: true),
            .foregroundColor: NSColor.white
        ]
        var textSize = NSSize.zero
        appearance.performAsCurrentDrawingAppearance {
            textSize = (text as NSString).size(withAttributes: attrs)
        }
        let pillSize = CGSize(width: max(1, ceil(textSize.width + 8)), height: max(1, ceil(textSize.height + 3)))
        guard let image = renderBitmapCGImage(size: pillSize, scale: safeScale, appearance: appearance, draw: { ctx, b in
            let path = CGPath(roundedRect: b, cornerWidth: 4, cornerHeight: 4, transform: nil)
            ctx.addPath(path)
            ctx.setFillColor(NSColor.systemRed.cgColor)
            ctx.fillPath()
            (text as NSString).draw(at: NSPoint(x: 4, y: 1.5), withAttributes: attrs)
        }) else {
            return nil
        }
        let wrapped = CachedCardTextBitmap(image: image, size: pillSize)
        timeAxisBitmapCache.setObject(wrapped, forKey: key)
        return wrapped
    }

    static func renderHeaderImage(
        weekdayText: String,
        dayNumberText: String,
        isToday: Bool,
        isWeekend: Bool,
        size: CGSize,
        scale: CGFloat,
        isDark: Bool,
        appearance: NSAppearance
    ) -> (image: CGImage?, wasCacheHit: Bool) {
        let safeScale = max(1, scale)
        let widthPx = max(1, Int((size.width * safeScale).rounded()))
        let heightPx = max(1, Int((size.height * safeScale).rounded()))
        let key = "\(weekdayText)|\(dayNumberText)|\(isToday ? 1 : 0)|\(isWeekend ? 1 : 0)|\(widthPx)x\(heightPx)|\(isDark ? 1 : 0)" as NSString

        if let cached = headerImageCache.object(forKey: key) {
            return (cached, true)
        }

        let image = renderBitmapCGImage(size: size, scale: safeScale, appearance: appearance) { ctx, b in
            let weekdayFont = font(size: 12, weight: isToday ? .semibold : .medium, monospacedDigits: false)
            let dayFont = font(size: 12, weight: .bold, monospacedDigits: false)
            let weekdayColor: NSColor = isToday ? .systemRed : (isWeekend ? .secondaryLabelColor : .labelColor)
            let dayColor: NSColor = isToday ? .white : (isWeekend ? .secondaryLabelColor : .labelColor)

            let weekdayAttr = NSAttributedString(
                string: weekdayText,
                attributes: [.font: weekdayFont, .foregroundColor: weekdayColor]
            )
            let dayAttr = NSAttributedString(
                string: dayNumberText,
                attributes: [.font: dayFont, .foregroundColor: dayColor]
            )

            let wSize = weekdayAttr.size()
            let dSize = dayAttr.size()
            let spacing: CGFloat = 5
            let badgeSize: CGFloat = 22

            if isToday {
                let totalWidth = wSize.width + spacing + badgeSize
                let startX = (b.width - totalWidth) * 0.5
                let weekdayY = (b.height - wSize.height) * 0.5
                weekdayAttr.draw(at: NSPoint(x: startX, y: weekdayY))

                let badgeRect = CGRect(
                    x: startX + wSize.width + spacing,
                    y: (b.height - badgeSize) * 0.5,
                    width: badgeSize,
                    height: badgeSize
                )
                ctx.setFillColor(NSColor.systemRed.cgColor)
                ctx.fillEllipse(in: badgeRect)

                let dayPoint = NSPoint(
                    x: badgeRect.midX - dSize.width * 0.5,
                    y: badgeRect.midY - dSize.height * 0.5
                )
                dayAttr.draw(at: dayPoint)
            } else {
                let totalWidth = wSize.width + spacing + dSize.width
                let startX = (b.width - totalWidth) * 0.5
                weekdayAttr.draw(at: NSPoint(x: startX, y: (b.height - wSize.height) * 0.5))
                dayAttr.draw(at: NSPoint(x: startX + wSize.width + spacing, y: (b.height - dSize.height) * 0.5))
            }
        }

        if let image {
            headerImageCache.setObject(image, forKey: key)
        }
        return (image, false)
    }

    static func allDayPillColors(
        for span: TimelineAllDaySpanItem,
        isDark: Bool,
        isPastDimmed: Bool,
        isHovered: Bool,
        appearance: NSAppearance
    ) -> AllDayPillColors {
        let isCalendarEvent: Bool
        let colorKey: String
        let tintNSColor: NSColor
        let tintAlpha: CGFloat
        let accentAlpha: CGFloat
        let titleOpacity: Float

        switch span.payload {
        case .calendarEvent(let calEvent):
            isCalendarEvent = true
            colorKey = calEvent.colorHex
            tintNSColor = NSColor(hex: calEvent.colorHex)
            tintAlpha = isHovered ? (isDark ? 0.34 : 0.24) : (isDark ? 0.24 : 0.14)
            accentAlpha = 1.0
            titleOpacity = 1.0
        case .courseEvent(let item):
            isCalendarEvent = false
            colorKey = item.event.kind.rawValue
            tintNSColor = kindNSColor(for: item.event.kind)
            if isHovered {
                tintAlpha = isDark ? 0.30 : 0.20
                accentAlpha = 1.0
                titleOpacity = 1.0
            } else if isPastDimmed {
                tintAlpha = isDark ? 0.16 : 0.09
                accentAlpha = 0.68
                titleOpacity = 0.76
            } else {
                tintAlpha = isDark ? 0.24 : 0.14
                accentAlpha = 1.0
                titleOpacity = 1.0
            }
        }

        let key = AllDayColorKey(
            isCalendarEvent: isCalendarEvent,
            colorKey: colorKey,
            isDark: isDark,
            isPastDimmed: isPastDimmed,
            isHovered: isHovered
        )
        if let cached = allDayColorCache[key] {
            return cached
        }

        var resolved: AllDayPillColors?
        appearance.performAsCurrentDrawingAppearance {
            let bgColor = MacTimelinePalette.background
            let bgSRGB = bgColor.usingColorSpace(.sRGB) ?? NSColor.windowBackgroundColor.usingColorSpace(.sRGB)
            let tintSRGB = tintNSColor.usingColorSpace(.sRGB) ?? tintNSColor
            let compositeFill: CGColor
            if let bgSRGB {
                let r = bgSRGB.redComponent * (1 - tintAlpha) + tintSRGB.redComponent * tintAlpha
                let g = bgSRGB.greenComponent * (1 - tintAlpha) + tintSRGB.greenComponent * tintAlpha
                let b = bgSRGB.blueComponent * (1 - tintAlpha) + tintSRGB.blueComponent * tintAlpha
                compositeFill = NSColor(srgbRed: r, green: g, blue: b, alpha: 1.0).cgColor
            } else {
                compositeFill = bgColor.cgColor
            }
            resolved = AllDayPillColors(
                compositeFill: compositeFill,
                accent: tintNSColor.withAlphaComponent(accentAlpha).cgColor,
                titleOpacity: titleOpacity
            )
        }
        let result = resolved!
        allDayColorCache[key] = result
        return result
    }

    static func renderAllDayTitleImage(
        span: TimelineAllDaySpanItem,
        maxTextWidth: CGFloat,
        pillHeight: CGFloat,
        scale: CGFloat,
        isDark: Bool,
        appearance: NSAppearance
    ) -> (bitmap: CachedCardTextBitmap?, titleKey: AllDayTitleKey) {
        let payloadKey: String
        let tintNSColor: NSColor
        let showHolidayIcon: Bool
        let title: String
        let titleFont: NSFont

        switch span.payload {
        case .calendarEvent(let calEvent):
            payloadKey = "cal|\(calEvent.colorHex)|\(calEvent.title)|\(calEvent.isHoliday ? 1 : 0)"
            tintNSColor = NSColor(hex: calEvent.colorHex)
            showHolidayIcon = calEvent.isHoliday
            title = calEvent.title
            titleFont = font(size: 10.5, weight: .semibold, monospacedDigits: false)
        case .courseEvent(let item):
            payloadKey = "course|\(item.event.kind.rawValue)|\(item.event.title)"
            tintNSColor = kindNSColor(for: item.event.kind)
            showHolidayIcon = false
            title = item.event.title
            titleFont = font(size: 10.5, weight: .medium, monospacedDigits: false)
        }

        let naturalWidth: CGFloat
        if let cachedWidth = allDayNaturalTitleWidthCache[payloadKey] {
            naturalWidth = cachedWidth
        } else {
            var measuredWidth: CGFloat = 0
            appearance.performAsCurrentDrawingAppearance {
                measuredWidth = (title as NSString).size(withAttributes: [.font: titleFont]).width
            }
            let iconLead: CGFloat = showHolidayIcon ? 15 : 0
            let clamped = min(480, max(4, ceil(measuredWidth + iconLead)))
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

        let bitmapSize = CGSize(width: renderWidth, height: max(1, pillHeight))
        let image = renderBitmapCGImage(size: bitmapSize, scale: safeScale, appearance: appearance) { _, b in
            var textX: CGFloat = 0
            if showHolidayIcon,
               let icon = tintedHolidaySymbol(for: tintNSColor, isDark: isDark, appearance: appearance) {
                let iconSize: CGFloat = 11
                let iconRect = NSRect(x: 0, y: (b.height - iconSize) * 0.5, width: iconSize, height: iconSize)
                icon.draw(in: iconRect, from: .zero, operation: .sourceOver, fraction: 1.0)
                textX = iconSize + 4
            }

            let labelH = min(b.height, max(12, ceil(titleFont.boundingRectForFont.height)))
            let textRect = NSRect(x: textX, y: (b.height - labelH) * 0.5, width: max(4, b.width - textX), height: labelH)
            let attrs: [NSAttributedString.Key: Any] = [
                .font: titleFont,
                .foregroundColor: NSColor.labelColor,
                .paragraphStyle: singleLineParagraphStyle
            ]
            (title as NSString).draw(
                with: textRect,
                options: [.usesLineFragmentOrigin, .usesFontLeading],
                attributes: attrs
            )
        }

        if let image {
            let wrapped = CachedCardTextBitmap(image: image, size: bitmapSize)
            allDayTitleImageCache.setObject(wrapped, forKey: cacheKey)
            return (wrapped, titleKey)
        }
        return (nil, titleKey)
    }

    static func renderAllDayOverflowImage(
        title: String,
        size: CGSize,
        scale: CGFloat,
        isDark: Bool,
        appearance: NSAppearance
    ) -> (image: CGImage?, wasCacheHit: Bool) {
        let safeScale = max(1, scale)
        let widthPx = max(1, Int((size.width * safeScale).rounded()))
        let heightPx = max(1, Int((size.height * safeScale).rounded()))
        let key = "overflow|\(title)|\(widthPx)x\(heightPx)|\(isDark ? 1 : 0)" as NSString

        if let cached = allDayImageCache.object(forKey: key) {
            return (cached, true)
        }

        let image = renderBitmapCGImage(size: size, scale: safeScale, appearance: appearance) { ctx, b in
            let r = min(4, min(b.width, b.height) * 0.5)
            let clipPath = CGPath(roundedRect: b, cornerWidth: r, cornerHeight: r, transform: nil)
            ctx.saveGState()
            ctx.addPath(clipPath)
            ctx.clip()
            ctx.setFillColor(NSColor.labelColor.withAlphaComponent(0.06).cgColor)
            ctx.fill(b)

            let badgeFont = font(size: 10.5, weight: .semibold, monospacedDigits: false)
            let labelH = min(b.height, max(12, ceil(badgeFont.boundingRectForFont.height)))
            let textRect = NSRect(x: 6, y: (b.height - labelH) * 0.5, width: max(4, b.width - 12), height: labelH)
            let attrs: [NSAttributedString.Key: Any] = [
                .font: badgeFont,
                .foregroundColor: NSColor.secondaryLabelColor,
                .paragraphStyle: singleLineParagraphStyle
            ]
            (title as NSString).draw(
                with: textRect,
                options: [.usesLineFragmentOrigin, .usesFontLeading],
                attributes: attrs
            )
            ctx.restoreGState()
        }

        if let image {
            allDayImageCache.setObject(image, forKey: key)
        }
        return (image, false)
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
