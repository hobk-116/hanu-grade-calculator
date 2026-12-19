import SwiftUI
import GradeCalculatorCore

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
