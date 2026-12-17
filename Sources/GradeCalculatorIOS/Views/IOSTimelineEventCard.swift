import SwiftUI
import GradeCalculatorCore

struct IOSTimelineEventCard<MenuContent: View>: View {
    let block: ScheduleTimelineBlock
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

    private var titleLineLimit: Int {
        if blockHeight >= 78 { return 3 }
        if blockHeight >= 40 { return 2 }
        return 1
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

            if blockHeight >= 56, !item.effectiveRoom.isEmpty {
                Text(item.effectiveRoom)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 5)
        .padding(.vertical, blockHeight < 36 ? 2 : 4)
    }
}
