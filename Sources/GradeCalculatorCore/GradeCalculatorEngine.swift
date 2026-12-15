import Foundation

public struct WeightedGradeSummary: Equatable, Sendable {
    public let accumulatedScore: Double
    public let totalWeight: Double
    public let enteredWeight: Double
    public let enteredCount: Int
    public let isWeightComplete: Bool
    public let allComponentsEntered: Bool
    public let letterGrade: LetterGradeResult?
    public let combinedTargetHint: String?
    public let isPassingImpossible: Bool
}

public struct GamifyGradeSummary: Equatable, Sendable {
    public let xp: Double
    public let grade: Double
    public let tier: GamifyTierConfig?
    public let letterGrade: LetterGradeResult?
    public let combinedTargetHint: String?
    public let gradeAHint: String?
    public let hasPassed: Bool
}

public struct GPASummary: Equatable, Sendable {
    public let gpa4: Double?
    public let average10: Double?
    public let totalCredits: Int
    public let gradedCredits: Int
    public let completedCourseCount: Int
    public let gradedCourseCount: Int
    public let totalCourseCount: Int
    public let coursesMissingCredits: Int
}

public enum GradeCalculatorEngine {
    public static func calculateWeighted(
        components: [GradeComponent],
        passingScore: Double = 5.0,
        gradeATargetScore: Double = 8.5
    ) -> WeightedGradeSummary {
        var totalWeight = 0.0
        var enteredWeight = 0.0
        var accumulated = 0.0
        var enteredCount = 0

        for item in components {
            let weight = max(0, item.weightPercent ?? 0)
            totalWeight += weight
            if let rawScore = item.score {
                let score = GradeFormatter.roundToTenth(min(10, max(0, rawScore)))
                enteredCount += 1
                enteredWeight += weight
                accumulated += score * (weight / 100.0)
            }
        }

        let roundedAccumulated = GradeFormatter.roundToTenth(accumulated)
        let isWeightComplete = !components.isEmpty && abs(totalWeight - 100.0) < 0.001
        let allEntered = !components.isEmpty && enteredCount == components.count

        let letterGrade: LetterGradeResult? = (isWeightComplete && (allEntered || roundedAccumulated >= gradeATargetScore))
            ? LetterGradeResult.from(score: roundedAccumulated)
            : nil

        var combinedTargetHint: String?
        var isPassingImpossible = false

        // Gợi ý gộp mốc qua môn (5.0) và mốc A (8.5) khi đủ 100%, đã ghi >= 2 đầu điểm và chỉ còn đầu điểm cuối chưa ghi.
        if isWeightComplete,
           !allEntered,
           components.count >= 2,
           let finalComponent = components.last,
           finalComponent.score == nil,
           let finalWeight = finalComponent.weightPercent,
           finalWeight > 0 {
            let precedingComponents = components.dropLast()
            let precedingEnteredCount = precedingComponents.filter { $0.score != nil }.count
            let allPrecedingEntered = precedingEnteredCount == precedingComponents.count

            if allPrecedingEntered && precedingEnteredCount >= 2 {
                let targetName = finalComponent.name.trimmingCharacters(in: .whitespacesAndNewlines)
                let label = targetName.isEmpty ? "cuối kỳ" : targetName.lowercased()

                let neededPass = neededFinalScore(targetScore: passingScore, accumulated: accumulated, finalWeight: finalWeight)
                let neededA = neededFinalScore(targetScore: gradeATargetScore, accumulated: accumulated, finalWeight: finalWeight)

                if let neededPass {
                    isPassingImpossible = neededPass > 10.0
                    let passText = GradeFormatter.formatScore(neededPass, minFractionDigits: 0, maxFractionDigits: 1)
                    if let neededA {
                        let aText = GradeFormatter.formatScore(neededA, minFractionDigits: 0, maxFractionDigits: 1)
                        if neededPass > 10.0 {
                            combinedTargetHint = "Cần \(passText) điểm \(label) để qua môn (vượt thang 10), \(aText) để đạt A"
                        } else if neededA > 10.0 {
                            combinedTargetHint = "Cần \(passText) điểm \(label) để qua môn, \(aText) để đạt A (vượt thang 10)"
                        } else {
                            combinedTargetHint = "Cần \(passText) điểm \(label) để qua môn, \(aText) để đạt A"
                        }
                    } else {
                        combinedTargetHint = neededPass > 10.0
                            ? "Cần \(passText) điểm \(label) để qua môn (vượt thang 10)"
                            : "Cần \(passText) điểm \(label) để qua môn"
                    }
                } else if let neededA {
                    let aText = GradeFormatter.formatScore(neededA, minFractionDigits: 0, maxFractionDigits: 1)
                    combinedTargetHint = neededA > 10.0
                        ? "Cần \(aText) điểm \(label) để đạt A (vượt thang 10)"
                        : "Cần \(aText) điểm \(label) để đạt A"
                }
            }
        }

        return WeightedGradeSummary(
            accumulatedScore: roundedAccumulated,
            totalWeight: (totalWeight * 100).rounded() / 100.0,
            enteredWeight: (enteredWeight * 100).rounded() / 100.0,
            enteredCount: enteredCount,
            isWeightComplete: isWeightComplete,
            allComponentsEntered: allEntered,
            letterGrade: letterGrade,
            combinedTargetHint: combinedTargetHint,
            isPassingImpossible: isPassingImpossible
        )
    }

    private static func neededFinalScore(
        targetScore: Double,
        accumulated: Double,
        finalWeight: Double
    ) -> Double? {
        let normalizedTarget = GradeFormatter.roundToTenth(targetScore)
        if GradeFormatter.roundToTenth(accumulated) + 0.0001 >= normalizedTarget {
            return nil
        }
        let weightRatio = finalWeight / 100.0
        for step in 0...100 {
            let candidate = Double(step) / 10.0
            let projected = GradeFormatter.roundToTenth(accumulated + candidate * weightRatio)
            if projected + 0.0001 >= normalizedTarget {
                return candidate
            }
        }
        let effectiveTarget = max(0, normalizedTarget - 0.05)
        let rawNeeded = max(0, effectiveTarget - accumulated) / weightRatio
        return ceil((rawNeeded - 1e-9) * 10.0) / 10.0
    }

    public static func calculateGamify(
        xp rawXP: Double,
        preset: GamifyPreset = .defaultPreset,
        gradeATargetScore: Double = 8.5
    ) -> GamifyGradeSummary {
        let clamped = rawXP.isFinite ? min(Course.maxXPValue, max(0, rawXP)) : 0
        let xp = GradeFormatter.roundToTenth(clamped)
        let sortedTiers = preset.tiers.sorted { $0.minXP < $1.minXP }

        let matchedTier: GamifyTierConfig?
        let grade: Double

        if sortedTiers.isEmpty {
            matchedTier = nil
            grade = 0.0
        } else if xp < sortedTiers[0].minXP {
            if xp <= 0 {
                matchedTier = nil
                grade = 0.0
            } else {
                // XP nhỏ hơn minXP của bậc đầu (vd 0.5 XP): nội suy từ (0, 0) lên (minXP, minGrade).
                matchedTier = sortedTiers[0]
                let ratio = xp / max(0.1, sortedTiers[0].minXP)
                grade = GradeFormatter.roundToTenth(ratio * sortedTiers[0].minGrade)
            }
        } else if let matched = sortedTiers.last(where: { xp >= $0.minXP }) {
            matchedTier = matched
            grade = interpolateGrade(xp: xp, in: matched)
        } else {
            matchedTier = nil
            grade = 0.0
        }

        let roundedGrade = GradeFormatter.roundToTenth(grade)
        let hasPassed = xp + 0.0001 >= preset.passingXP

        // Khi >= 50 XP (đã qua môn): thay dòng gợi ý qua môn bằng xếp loại chữ theo bảng quy đổi.
        let letterGrade: LetterGradeResult? = hasPassed
            ? LetterGradeResult.from(score: roundedGrade)
            : nil

        let targetAXP = minimumXP(forGrade: gradeATargetScore, tiers: sortedTiers)
        let neededA: Double? = {
            guard roundedGrade + 0.0001 < gradeATargetScore,
                  let targetAXP,
                  targetAXP > xp + 0.0001 else { return nil }
            return ((targetAXP - xp) * 10).rounded() / 10.0
        }()

        let combinedTargetHint: String?
        if !hasPassed {
            let neededPass = max(0.1, ((preset.passingXP - xp) * 10).rounded() / 10.0)
            let passText = GradeFormatter.formatScore(neededPass, minFractionDigits: 0, maxFractionDigits: 1)
            if let neededA {
                let aText = GradeFormatter.formatScore(neededA, minFractionDigits: 0, maxFractionDigits: 1)
                combinedTargetHint = "Cần \(passText) exp để qua môn, \(aText) exp để đạt A"
            } else {
                combinedTargetHint = "Cần \(passText) exp nữa để qua môn"
            }
        } else {
            combinedTargetHint = nil
        }

        // Ở Gamify, sau khi qua 50 XP vẫn giữ nguyên dòng cần exp để đạt A nếu điểm chưa tới 8.5.
        let gradeAHint: String? = {
            guard hasPassed, let neededA else { return nil }
            let aText = GradeFormatter.formatScore(neededA, minFractionDigits: 0, maxFractionDigits: 1)
            return "Cần \(aText) exp nữa để đạt A"
        }()

        return GamifyGradeSummary(
            xp: xp,
            grade: roundedGrade,
            tier: matchedTier,
            letterGrade: letterGrade,
            combinedTargetHint: combinedTargetHint,
            gradeAHint: gradeAHint,
            hasPassed: hasPassed
        )
    }

    private static func minimumXP(forGrade target: Double, tiers: [GamifyTierConfig]) -> Double? {
        for tier in tiers {
            if tier.maxGrade + 0.0001 < target { continue }
            if tier.minGrade + 0.0001 >= target { return tier.minXP }
            guard let maxXP = tier.maxXP, maxXP > tier.minXP else {
                return tier.minXP
            }
            // Giải trực tiếp theo bước 0.1 XP để khớp tuyệt đối với điểm đã làm tròn 1 chữ số thập phân.
            let minSteps = Int((tier.minXP * 10).rounded())
            let maxSteps = Int((maxXP * 10).rounded())
            for step in minSteps...maxSteps {
                let candidate = Double(step) / 10.0
                if interpolateGrade(xp: candidate, in: tier) + 0.0001 >= target {
                    return candidate
                }
            }
        }
        return nil
    }

    private static func interpolateGrade(xp: Double, in tier: GamifyTierConfig) -> Double {
        guard let maxXP = tier.maxXP, maxXP > tier.minXP else {
            return GradeFormatter.roundToTenth(tier.maxGrade)
        }
        let ratio = (xp - tier.minXP) / (maxXP - tier.minXP)
        let raw = tier.minGrade + ratio * (tier.maxGrade - tier.minGrade)
        return min(tier.maxGrade, max(tier.minGrade, GradeFormatter.roundToTenth(raw)))
    }

    public static func matchesStandardPreset(
        components: [GradeComponent],
        preset: StandardPreset
    ) -> Bool {
        guard components.count == preset.components.count else { return false }
        for (component, template) in zip(components, preset.components) {
            guard let weight = component.weightPercent,
                  abs(weight - template.weightPercent) < 0.001,
                  component.name == template.name else {
                return false
            }
        }
        return true
    }

    public static func calculateGPA(
        courses: [Course],
        standardPreset: StandardPreset = .defaultPreset,
        gamifyPreset: GamifyPreset = .defaultPreset
    ) -> GPASummary {
        var totalCredits = 0
        var gradedCredits = 0
        var completedCourseCount = 0
        var gradedCourseCount = 0
        var coursesMissingCredits = 0
        var weightedGPA4Sum = 0.0
        var weightedScore10Sum = 0.0
        var unweightedScore10Sum = 0.0

        for course in courses {
            let hasGrade: Bool
            let score10: Double
            let isComplete: Bool

            if course.mode == .gamify {
                let summary = calculateGamify(
                    xp: course.totalXP,
                    preset: gamifyPreset,
                    gradeATargetScore: standardPreset.gradeATargetScore
                )
                hasGrade = course.totalXP > 0
                score10 = summary.grade
                isComplete = course.totalXP + 0.0001 >= gamifyPreset.passingXP
            } else {
                let summary = calculateWeighted(
                    components: course.components,
                    passingScore: standardPreset.passingScore,
                    gradeATargetScore: standardPreset.gradeATargetScore
                )
                hasGrade = summary.enteredCount > 0
                score10 = summary.accumulatedScore
                isComplete = summary.isWeightComplete && summary.allComponentsEntered
            }

            if isComplete {
                completedCourseCount += 1
            }

            let validCredits: Int? = {
                guard let c = course.credits, c > 0 else { return nil }
                return c
            }()

            if let c = validCredits {
                totalCredits += c
            }

            if hasGrade {
                gradedCourseCount += 1
                unweightedScore10Sum += score10
                if let c = validCredits {
                    let letter = LetterGradeResult.from(score: score10)
                    weightedGPA4Sum += letter.gpa4 * Double(c)
                    weightedScore10Sum += score10 * Double(c)
                    gradedCredits += c
                } else {
                    coursesMissingCredits += 1
                }
            }
        }

        let gpa4: Double? = gradedCredits > 0 ? weightedGPA4Sum / Double(gradedCredits) : nil
        let average10: Double? = {
            if gradedCredits > 0 {
                return weightedScore10Sum / Double(gradedCredits)
            }
            if gradedCourseCount > 0 {
                return unweightedScore10Sum / Double(gradedCourseCount)
            }
            return nil
        }()

        return GPASummary(
            gpa4: gpa4,
            average10: average10,
            totalCredits: totalCredits,
            gradedCredits: gradedCredits,
            completedCourseCount: completedCourseCount,
            gradedCourseCount: gradedCourseCount,
            totalCourseCount: courses.count,
            coursesMissingCredits: coursesMissingCredits
        )
    }
}
