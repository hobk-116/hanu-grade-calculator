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

        if clean.shiftSchedules.isEmpty {
            clean.shiftSchedules = DepartmentShiftTrack.defaultTracks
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
                let rawLimit = clean.semesters[sIdx].courses[cIdx].absenceLimitPercent
                clean.semesters[sIdx].courses[cIdx].absenceLimitPercent = rawLimit.isFinite ? min(100, max(0, rawLimit)) : 20
                let rawExcused = clean.semesters[sIdx].courses[cIdx].excusedAbsencePenaltyWeight
                clean.semesters[sIdx].courses[cIdx].excusedAbsencePenaltyWeight = rawExcused.isFinite ? min(2, max(0, rawExcused)) : 0
                clean.semesters[sIdx].courses[cIdx].plannedLectureCount = max(0, clean.semesters[sIdx].courses[cIdx].plannedLectureCount)
                clean.semesters[sIdx].courses[cIdx].plannedPracticeCount = max(0, clean.semesters[sIdx].courses[cIdx].plannedPracticeCount)
                let (normStart, normEnd) = Semester.normalizedDateRange(
                    start: clean.semesters[sIdx].courses[cIdx].startDate,
                    end: clean.semesters[sIdx].courses[cIdx].endDate
                )
                clean.semesters[sIdx].courses[cIdx].startDate = normStart
                clean.semesters[sIdx].courses[cIdx].endDate = normEnd
                if let w = clean.semesters[sIdx].courses[cIdx].lectureWeekday, !(1...7).contains(w) {
                    clean.semesters[sIdx].courses[cIdx].lectureWeekday = nil
                }
                if let w = clean.semesters[sIdx].courses[cIdx].practiceWeekday, !(1...7).contains(w) {
                    clean.semesters[sIdx].courses[cIdx].practiceWeekday = nil
                }
                clean.semesters[sIdx].courses[cIdx].deletedOccurrenceKeys = Array(
                    Set(clean.semesters[sIdx].courses[cIdx].deletedOccurrenceKeys)
                ).sorted()
                for eIdx in clean.semesters[sIdx].courses[cIdx].events.indices {
                    if let end = clean.semesters[sIdx].courses[cIdx].events[eIdx].endDate,
                       end < clean.semesters[sIdx].courses[cIdx].events[eIdx].startDate {
                        clean.semesters[sIdx].courses[cIdx].events[eIdx].endDate = clean.semesters[sIdx].courses[cIdx].events[eIdx].startDate
                    }
                }
            }
        }

        clean.semesters = Semester.sortedByDefaultOrder(clean.semesters)

        let cal = StudentDashboardEngine.hanuCalendar
        clean.calendarEvents = clean.calendarEvents.compactMap { rawEvent in
            var event = rawEvent
            event.title = rawEvent.title.trimmingCharacters(in: .whitespacesAndNewlines)
            event.notes = rawEvent.notes.trimmingCharacters(in: .whitespacesAndNewlines)
            event.startDate = cal.startOfDay(for: rawEvent.startDate)
            event.endDate = max(event.startDate, cal.startOfDay(for: rawEvent.endDate))
            if event.colorHex.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                event.colorHex = event.isHoliday
                    ? CalendarAllDayEvent.defaultHolidayColorHex
                    : CalendarAllDayEvent.defaultEventColorHex
            }
            return event.title.isEmpty ? nil : event
        }.sorted { lhs, rhs in
            if lhs.startDate != rhs.startDate { return lhs.startDate < rhs.startDate }
            if lhs.endDate != rhs.endDate { return lhs.endDate < rhs.endDate }
            return lhs.title.localizedCaseInsensitiveCompare(rhs.title) == .orderedAscending
        }

        let joinedWarning = warnings.isEmpty ? nil : warnings.joined(separator: " ")
        return (clean, joinedWarning)
    }
}
