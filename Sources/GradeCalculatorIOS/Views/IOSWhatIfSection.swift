import SwiftUI
import GradeCalculatorCore

struct IOSWhatIfSection: View {
    let store: GradeStore
    let course: Course
    @Binding var showWhatIf: Bool
    @Binding var simulatedScores: [UUID: Double]
    @Binding var simulatedExtraXP: Double

    var body: some View {
        DisclosureGroup(isExpanded: $showWhatIf) {
            VStack(alignment: .leading, spacing: DesignTokens.spaceSM) {
                Text(store.L("Chỉ dùng để xem thử, không làm thay đổi điểm thật.", "For preview only; does not change your actual grades."))
                    .font(.caption)
                    .foregroundStyle(.secondary)

                if course.mode == .gamify {
                    gamifyWhatIf
                } else {
                    weightedWhatIf
                }
            }
            .padding(.top, DesignTokens.spaceS)
        } label: {
            Text(store.L("Thử kịch bản điểm", "What-If Scenario"))
                .frame(minHeight: 44)
        }
        .padding(14)
        .background(Color(uiColor: .secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: DesignTokens.radiusL))
    }

    private var weightedWhatIf: some View {
        let simulatedComponents: [GradeComponent] = course.components.map { component in
            var copy = component
            if let sim = simulatedScores[component.id] {
                copy.score = sim
            }
            return copy
        }
        let simSummary = GradeCalculatorEngine.calculateWeighted(
            components: simulatedComponents,
            passingScore: store.data.standardPreset.passingScore,
            gradeATargetScore: store.data.standardPreset.gradeATargetScore
        )
        let simLetter = LetterGradeResult.from(score: simSummary.accumulatedScore)

        return VStack(alignment: .leading, spacing: 10) {
            ForEach(course.components) { component in
                let value = simulatedScores[component.id] ?? component.score ?? 0
                let isOverridden = simulatedScores[component.id] != nil
                VStack(alignment: .leading, spacing: 2) {
                    HStack {
                        Text(component.name.isEmpty ? store.L("Đầu điểm", "Component") : component.name)
                            .font(.subheadline)
                        Spacer()
                        Text(GradeFormatter.formatScore(value, minFractionDigits: 1, maxFractionDigits: 1))
                            .font(.subheadline.weight(isOverridden ? .semibold : .regular))
                            .monospacedDigit()
                            .foregroundStyle(isOverridden ? Color.accentColor : Color.secondary)
                    }
                    Slider(
                        value: Binding(
                            get: { value },
                            set: { simulatedScores[component.id] = GradeFormatter.roundToTenth($0) }
                        ),
                        in: 0...10,
                        step: 0.1
                    )
                }
            }

            Divider()

            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(store.L(
                        "Dự kiến: \(GradeFormatter.formatScore(simSummary.accumulatedScore, minFractionDigits: 1, maxFractionDigits: 1)) / 10",
                        "Projected: \(GradeFormatter.formatScore(simSummary.accumulatedScore, minFractionDigits: 1, maxFractionDigits: 1)) / 10"
                    ))
                        .font(.subheadline.weight(.semibold))
                        .monospacedDigit()
                    Text(simLetter.displayText)
                        .font(.caption)
                        .foregroundStyle(simLetter.isPassing ? Color.green : Color.orange)
                }
                Spacer()
                if !simulatedScores.isEmpty {
                    Button(store.L("Đặt lại", "Reset")) {
                        simulatedScores.removeAll()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }
        }
    }

    private var gamifyWhatIf: some View {
        let previewXP = min(Course.maxXPValue, max(0, course.totalXP + simulatedExtraXP))
        let simSummary = GradeCalculatorEngine.calculateGamify(
            xp: previewXP,
            preset: store.data.gamifyPreset,
            gradeATargetScore: store.data.standardPreset.gradeATargetScore
        )
        let simLetter = LetterGradeResult.from(score: simSummary.grade)

        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(store.L("Cộng thêm EXP", "Add Extra EXP"))
                    .font(.subheadline)
                Spacer()
                Text("+\(GradeFormatter.formatScore(simulatedExtraXP, minFractionDigits: 0, maxFractionDigits: 1)) EXP")
                    .font(.subheadline.weight(.semibold))
                    .monospacedDigit()
            }

            Slider(value: $simulatedExtraXP, in: 0...130, step: 0.5)

            HStack(spacing: DesignTokens.spaceS) {
                ForEach([5.0, 10.0, 20.0], id: \.self) { step in
                    Button("+\(Int(step))") {
                        simulatedExtraXP = min(130, simulatedExtraXP + step)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
                Spacer()
                if simulatedExtraXP > 0 {
                    Button(store.L("Đặt lại", "Reset")) {
                        simulatedExtraXP = 0
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }

            Divider()

            VStack(alignment: .leading, spacing: 3) {
                Text(store.L(
                    "Dự kiến: \(GradeFormatter.formatScore(previewXP, minFractionDigits: 0, maxFractionDigits: 1)) EXP, điểm \(GradeFormatter.formatScore(simSummary.grade, minFractionDigits: 1, maxFractionDigits: 1)) / 10",
                    "Projected: \(GradeFormatter.formatScore(previewXP, minFractionDigits: 0, maxFractionDigits: 1)) EXP, grade \(GradeFormatter.formatScore(simSummary.grade, minFractionDigits: 1, maxFractionDigits: 1)) / 10"
                ))
                    .font(.subheadline.weight(.semibold))
                    .monospacedDigit()
                HStack(spacing: DesignTokens.spaceS) {
                    Text(simLetter.displayText)
                        .font(.caption)
                        .foregroundStyle(simLetter.isPassing ? Color.green : Color.orange)
                    if let tier = simSummary.tier {
                        Spacer()
                        HStack(spacing: DesignTokens.spaceXS) {
                            Circle()
                                .fill(Color(hex: tier.colorHex))
                                .frame(width: 7, height: 7)
                            Text(tier.localizedTitle(for: store.language))
                                .font(.caption)
                        }
                    }
                }
            }
        }
    }
}
