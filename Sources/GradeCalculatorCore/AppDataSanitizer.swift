import Foundation

extension GradeStore {
    static func sanitizeLoadedData(_ raw: AppData) -> (data: AppData, warning: String?) {
        var clean = raw
        var warnings: [String] = []

        if clean.standardPreset.validate() != nil {
            clean.standardPreset = .defaultPreset
            warnings.append(AppLocalization.pick(
                "Preset Mặc định trong tệp lưu không hợp lệ nên đã khôi phục về gốc.",
                "The saved Default Preset was invalid and has been restored to default."
            ))
        }
        if clean.gamifyPreset.validate() != nil {
            clean.gamifyPreset = .defaultPreset
            warnings.append(AppLocalization.pick(
                "Preset Gamify trong tệp lưu không hợp lệ nên đã khôi phục về gốc.",
                "The saved Gamify Preset was invalid and has been restored to default."
            ))
        } else {
            clean.gamifyPreset.tiers.sort { $0.minXP < $1.minXP }
        }

        for sIdx in clean.semesters.indices {
            for cIdx in clean.semesters[sIdx].courses.indices {
                if let credits = clean.semesters[sIdx].courses[cIdx].credits {
                    clean.semesters[sIdx].courses[cIdx].credits = credits > 0 ? min(20, max(1, credits)) : nil
                }
                if let delta = clean.semesters[sIdx].courses[cIdx].lastGamifyXPDelta {
                    clean.semesters[sIdx].courses[cIdx].lastGamifyXPDelta = delta.isFinite ? (delta * 10).rounded() / 10.0 : nil
                }
                clean.semesters[sIdx].courses[cIdx].gamifyBaseXP = clean.semesters[sIdx].courses[cIdx].gamifyBaseXP.isFinite
                    ? (min(Course.maxXPValue, max(0, clean.semesters[sIdx].courses[cIdx].gamifyBaseXP)) * 10).rounded() / 10.0
                    : 0
                for iIdx in clean.semesters[sIdx].courses[cIdx].gamifyItems.indices {
                    let rawItemXP = clean.semesters[sIdx].courses[cIdx].gamifyItems[iIdx].xp
                    clean.semesters[sIdx].courses[cIdx].gamifyItems[iIdx].xp = rawItemXP.isFinite
                        ? (min(Course.maxXPValue, max(0, rawItemXP)) * 10).rounded() / 10.0
                        : 0
                }
                for compIdx in clean.semesters[sIdx].courses[cIdx].components.indices {
                    if let weight = clean.semesters[sIdx].courses[cIdx].components[compIdx].weightPercent {
                        clean.semesters[sIdx].courses[cIdx].components[compIdx].weightPercent = weight.isFinite
                            ? min(100, max(0, weight))
                            : nil
                    }
                    if let score = clean.semesters[sIdx].courses[cIdx].components[compIdx].score {
                        clean.semesters[sIdx].courses[cIdx].components[compIdx].score = score.isFinite
                            ? min(10, max(0, score))
                            : nil
                    }
                }
            }
        }

        clean.semesters = Semester.sortedByDefaultOrder(clean.semesters)

        let joinedWarning = warnings.isEmpty ? nil : warnings.joined(separator: " ")
        return (clean, joinedWarning)
    }
}
