import SwiftUI
import GradeCalculatorCore
import GradeCalculatorSymbols

struct IOSCourseListRow: View {
    let store: GradeStore
    let course: Course

    var body: some View {
        HStack(alignment: .center, spacing: DesignTokens.spaceSM) {
            AppSymbolImage(course.resolvedSymbolName)
                .font(.callout.weight(.semibold))
                .foregroundStyle(Color.accentColor)
                .frame(width: 20, alignment: .center)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 3) {
                Text(course.name)
                    .font(.body.weight(.medium))
                    .lineLimit(1)

                HStack(spacing: DesignTokens.spaceS) {
                    if course.mode == .gamify {
                        let summary = store.gamifySummary(for: course)
                        if let tier = summary.tier {
                            Circle()
                                .fill(Color(hex: tier.colorHex))
                                .frame(width: 7, height: 7)
                        }
                        Text("\(GradeFormatter.formatScore(course.totalXP, minFractionDigits: 0, maxFractionDigits: 1)) EXP")
                            .font(.caption)
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                        if let tier = summary.tier {
                            Text(tier.localizedTitle(for: store.language))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    } else {
                        Text(GradeFormatter.componentSummaryLine(for: course))
                            .font(.caption)
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }

                    if !course.code.isEmpty {
                        Text(course.code)
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                            .lineLimit(1)
                    }
                }
            }

            Spacer(minLength: 6)

            scoreBadge
        }
        .padding(.vertical, 2)
    }

    @ViewBuilder
    private var scoreBadge: some View {
        if course.mode == .gamify {
            let summary = store.gamifySummary(for: course)
            VStack(alignment: .trailing, spacing: 2) {
                Text(GradeFormatter.formatScore(summary.grade, minFractionDigits: 1, maxFractionDigits: 1))
                    .font(.headline.weight(.semibold))
                    .monospacedDigit()
                if let letter = summary.letterGrade {
                    Text(letter.letter)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(letter.isPassing ? Color.green : Color.orange)
                }
            }
        } else {
            let summary = store.weightedSummary(for: course)
            VStack(alignment: .trailing, spacing: 2) {
                Text(summary.enteredCount == 0 ? "-" : GradeFormatter.formatScore(summary.accumulatedScore, minFractionDigits: 1, maxFractionDigits: 1))
                    .font(.headline.weight(.semibold))
                    .monospacedDigit()
                if summary.allComponentsEntered, let letter = summary.letterGrade {
                    Text(letter.letter)
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(Color(hex: letter.colorHex))
                }
            }
        }
    }
}
