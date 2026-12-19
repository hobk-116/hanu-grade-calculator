import SwiftUI
import GradeCalculatorCore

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
