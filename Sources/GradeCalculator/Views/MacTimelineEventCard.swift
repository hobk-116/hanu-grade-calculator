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

    private var titleLineLimit: Int {
        if blockHeight >= 76 { return 3 }
        if blockHeight >= 34 { return 2 }
        return 1
    }

    private var tooltipText: String {
        var parts = [
            "\(item.displayCourseTag) · \(item.event.title)",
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

    private var standardContent: some View {
        VStack(alignment: .leading, spacing: 1.5) {
            Text(item.event.title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.primary)
                .lineLimit(titleLineLimit)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)

            if blockHeight >= 30 {
                HStack(spacing: 4) {
                    if block.isPointInTime {
                        Image(systemName: item.event.kind.sfSymbol)
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(kindColor)
                    }
                    Text(timeRangeText)
                        .font(.caption2)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }

            if blockHeight >= 54, !item.effectiveRoom.isEmpty {
                Text(item.effectiveRoom)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            } else if blockHeight >= 76 {
                Text(item.displayCourseTag)
                    .font(.caption2)
                    .foregroundStyle(kindColor)
                    .lineLimit(1)
            }

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 6)
        .padding(.vertical, blockHeight < 36 ? 2 : 4)
    }
}
