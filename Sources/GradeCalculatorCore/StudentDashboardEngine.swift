import Foundation

public enum CourseAttendanceHealth: String, Codable, Equatable, Sendable {
    case retake
    case atRisk
    case completed
    case incompleteAfterEnd
    case notStarted
    case inProgress

    public var isWarning: Bool {
        self == .retake || self == .atRisk
    }

    public var sfSymbol: String {
        switch self {
        case .retake: return "exclamationmark.octagon.fill"
        case .atRisk: return "exclamationmark.triangle.fill"
        case .completed: return "checkmark.seal.fill"
        case .incompleteAfterEnd: return "clock.badge.exclamationmark"
        case .notStarted: return "calendar"
        case .inProgress: return "checkmark.circle"
        }
    }

    public func localizedTitle(for language: AppLanguage = AppLocalization.currentLanguage) -> String {
        switch self {
        case .retake: return language.pick("Nguy cơ cấm thi", "Exam Ban Risk")
        case .atRisk: return language.pick("Cần chú ý chuyên cần", "At Risk")
        case .completed: return language.pick("Hoàn thành chuyên cần", "Completed")
        case .incompleteAfterEnd: return language.pick("Chưa chốt hết buổi", "Unfinished Log")
        case .notStarted: return language.pick("Chưa bắt đầu", "Not Started")
        case .inProgress: return language.pick("An toàn", "On Track")
        }
    }

    public func compactBadgeTitle(for language: AppLanguage = AppLocalization.currentLanguage) -> String {
        switch self {
        case .retake: return language.pick("Cấm thi", "Re-take")
        case .atRisk: return language.pick("Nguy cơ", "At Risk")
        case .completed: return language.pick("Hoàn tất", "Done")
        case .incompleteAfterEnd: return language.pick("Chưa chốt", "Pending")
        case .notStarted: return language.pick("Chưa học", "Upcoming")
        case .inProgress: return language.pick("An toàn", "Safe")
        }
    }
}

public struct AttendanceSummary: Equatable, Sendable {
    public let plannedLectureCount: Int
    public let plannedTutorialCount: Int
    public let totalPlannedSessions: Int
    public let scheduledLectureCount: Int
    public let scheduledTutorialCount: Int
    public let markedLectureCount: Int
    public let markedTutorialCount: Int
    public let totalMarkedSessions: Int
    public let unmarkedPastCount: Int
    public let presentCount: Int
    public let lateCount: Int
    public let excusedCount: Int
    public let unexcusedCount: Int
    public let penaltyUsed: Double
    public let maxAllowedPenalty: Double
    public let remainingPenaltyBudget: Double
    public let canSkipCount: Int
    public let canLateCount: Int
    public let attendanceRateOnMarked: Double?
    public let progressRateOnPlanned: Double?
    public let health: CourseAttendanceHealth

    public var attendanceProgressText: String {
        "Lec \(markedLectureCount)/\(max(plannedLectureCount, scheduledLectureCount)), Tut \(markedTutorialCount)/\(max(plannedTutorialCount, scheduledTutorialCount))"
    }

    public var effectiveTotalSessions: Int {
        max(totalPlannedSessions, scheduledLectureCount + scheduledTutorialCount)
    }

    public var isTracked: Bool {
        totalPlannedSessions > 0 || scheduledLectureCount > 0 || scheduledTutorialCount > 0
    }
}

public struct AttendanceSimulationResult: Equatable, Sendable {
    public let baseline: AttendanceSummary
    public let extraUnexcused: Int
    public let extraLate: Int
    public let extraExcused: Int
    public let projectedPenaltyUsed: Double
    public let projectedRemainingBudget: Double
    public let projectedCanSkipCount: Int
    public let projectedCanLateCount: Int
    public let projectedAttendanceRate: Double?
    public let projectedHealth: CourseAttendanceHealth
}

public struct AcademicEventWithCourse: Identifiable, Equatable, Sendable {
    public var id: UUID { event.id }
    public let semesterID: UUID
    public let semesterName: String
    public let courseID: UUID
    public let courseName: String
    public let courseAlias: String
    public let courseCode: String
    public let defaultRoom: String
    public let defaultShiftCode: String
    public let event: AcademicEvent

    public var displayCourseTag: String {
        if !courseAlias.isEmpty { return courseAlias }
        if !courseCode.isEmpty { return courseCode }
        return courseName
    }

    public var displayCompactTitle: String {
        let trimmedAlias = courseAlias.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedTitle = event.title.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedCourseName = courseName.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedCode = courseCode.trimmingCharacters(in: .whitespacesAndNewlines)

        guard !trimmedAlias.isEmpty, !trimmedTitle.isEmpty else {
            return event.title
        }

        let candidates = [trimmedCourseName, trimmedAlias, trimmedCode]
            .filter { !$0.isEmpty }
            .sorted { $0.count > $1.count }

        func stripLeadingCourseIdentifier(from text: String) -> String? {
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            for candidate in candidates {
                if let range = trimmed.range(of: candidate, options: [.caseInsensitive, .anchored]) {
                    let remainder = String(trimmed[range.upperBound...])
                    if remainder.isEmpty || remainder.first?.isLetter == false {
                        return remainder
                    }
                }
            }
            if trimmedCourseName.count >= 8 {
                let commonLen = zip(trimmed.lowercased(), trimmedCourseName.lowercased())
                    .prefix { $0 == $1 }
                    .count
                if commonLen >= 8 {
                    let splitIndex = trimmed.index(trimmed.startIndex, offsetBy: commonLen)
                    let afterMatch = trimmed[splitIndex...]
                    let wordEnd = afterMatch.firstIndex(where: { !$0.isLetter }) ?? trimmed.endIndex
                    return String(trimmed[wordEnd...])
                }
            }
            return nil
        }

        func unwrapLeadingParens(_ text: String) -> String {
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard trimmed.hasPrefix("("), let closeIdx = trimmed.firstIndex(of: ")") else {
                return trimmed
            }
            let inner = String(trimmed[trimmed.index(after: trimmed.startIndex)..<closeIdx])
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let after = String(trimmed[trimmed.index(after: closeIdx)...])
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !inner.isEmpty else { return trimmed }
            return after.isEmpty ? inner : "\(inner) \(after)"
        }

        if trimmedTitle.hasPrefix("("), let closeIdx = trimmedTitle.firstIndex(of: ")") {
            let front = String(trimmedTitle[trimmedTitle.index(after: trimmedTitle.startIndex)..<closeIdx])
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let rest = String(trimmedTitle[trimmedTitle.index(after: closeIdx)...])
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if !front.isEmpty, let afterCourse = stripLeadingCourseIdentifier(from: rest) {
                let tail = afterCourse.trimmingCharacters(in: .whitespacesAndNewlines)
                return tail.isEmpty ? front : "\(front) \(tail)"
            }
        }

        if var detail = stripLeadingCourseIdentifier(from: trimmedTitle) {
            detail = detail.trimmingCharacters(in: .whitespacesAndNewlines)
            while let first = detail.first, "-:–—·".contains(first) {
                detail.removeFirst()
                detail = detail.trimmingCharacters(in: .whitespacesAndNewlines)
            }
            let unwrapped = unwrapLeadingParens(detail)
            return unwrapped.isEmpty ? event.title : unwrapped
        }

        return event.title
    }

    public var effectiveRoom: String {
        let overrideRoom = event.roomOverride.trimmingCharacters(in: .whitespacesAndNewlines)
        return overrideRoom.isEmpty ? defaultRoom : overrideRoom
    }

    public var effectiveShiftCode: String {
        let overrideShift = event.shiftOverride.trimmingCharacters(in: .whitespacesAndNewlines)
        return overrideShift.isEmpty ? defaultShiftCode : overrideShift
    }
}

public struct CourseAttendanceAlert: Identifiable, Equatable, Sendable {
    public var id: UUID { course.id }
    public let semesterID: UUID
    public let semesterName: String
    public let course: Course
    public let summary: AttendanceSummary
}

public struct DashboardAgendaSummary: Equatable, Sendable {
    public let needsAttention: [AcademicEventWithCourse]
    public let nextTwoDays: [AcademicEventWithCourse]
    public let thisWeek: [AcademicEventWithCourse]
    public let upcomingDeadlinesAndExams: [AcademicEventWithCourse]
    public let atRiskCourses: [CourseAttendanceAlert]
    public let trackedCourseCount: Int
    public let safeAttendanceCourseCount: Int
}

public enum ScheduleEventFilter: String, CaseIterable, Identifiable, Sendable {
    case all
    case lecture
    case tutorial
    case deadline
    case exam
    case deadlineAndExam

    public var id: String { rawValue }

    public func localizedTitle(for language: AppLanguage = AppLocalization.currentLanguage) -> String {
        switch self {
        case .all: return language.pick("Tất cả", "All")
        case .lecture: return language.pick("Lí thuyết", "Lecture")
        case .tutorial: return language.pick("Thực hành", "Tutorial")
        case .deadline: return "Deadline"
        case .exam: return language.pick("Thi", "Exam")
        case .deadlineAndExam: return language.pick("Deadline & Thi", "Deadlines & Exams")
        }
    }

    public func matches(_ kind: AcademicEventKind) -> Bool {
        switch self {
        case .all: return true
        case .lecture: return kind == .lecture
        case .tutorial: return kind == .tutorial
        case .deadline: return kind == .deadline
        case .exam: return kind == .exam
        case .deadlineAndExam: return kind == .deadline || kind == .exam
        }
    }
}

public struct ResolvedShiftInterval: Equatable, Sendable {
    public let shiftNumbers: [Int]
    public let startDate: Date
    public let endDate: Date
    public let formattedTimeRange: String
}

/// Bộ máy tính chuyên cần, lịch biểu và triage — hoàn toàn độc lập với GradeCalculatorEngine.
public enum StudentDashboardEngine {
    public static let hanuCalendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Ho_Chi_Minh") ?? .current
        calendar.firstWeekday = 2 // Thứ 2 đầu tuần
        return calendar
    }()

    // MARK: - Attendance Calculation (Độc lập hoàn toàn với điểm số)

    public static func calculateAttendance(
        for course: Course,
        semester: Semester? = nil,
        referenceDate: Date = .now,
        calendar: Calendar = .current
    ) -> AttendanceSummary {
        let attendanceEvents = course.events.filter { $0.kind.isAttendanceTracked }
        let scheduledLectures = attendanceEvents.filter { $0.kind == .lecture }
        let scheduledTutorials = attendanceEvents.filter { $0.kind == .tutorial }

        let markedEvents = attendanceEvents.filter { $0.attendanceStatus != .unmarked }
        let markedLectureCount = scheduledLectures.filter { $0.attendanceStatus != .unmarked }.count
        let markedTutorialCount = scheduledTutorials.filter { $0.attendanceStatus != .unmarked }.count

        let unmarkedPastCount = attendanceEvents.filter { $0.needsAttention(at: referenceDate) }.count

        let presentCount = markedEvents.filter { $0.attendanceStatus == .present }.count
        let lateCount = markedEvents.filter { $0.attendanceStatus == .late }.count
        let excusedCount = markedEvents.filter { $0.attendanceStatus == .excusedAbsent }.count
        let unexcusedCount = markedEvents.filter { $0.attendanceStatus == .unexcusedAbsent }.count

        let penalizedEvents = markedEvents.filter { !$0.exemptFromAttendancePenalty }
        let penalizedLateCount = penalizedEvents.filter { $0.attendanceStatus == .late }.count
        let penalizedExcusedCount = penalizedEvents.filter { $0.attendanceStatus == .excusedAbsent }.count
        let penalizedUnexcusedCount = penalizedEvents.filter { $0.attendanceStatus == .unexcusedAbsent }.count

        let plannedLecture = max(0, course.plannedLectureCount)
        let plannedTutorial = max(0, course.plannedPracticeCount)
        let totalPlanned = plannedLecture + plannedTutorial
        let effectiveTotal = max(totalPlanned, attendanceEvents.count)

        let penaltyUsed = computePenalty(
            lateCount: penalizedLateCount,
            excusedCount: penalizedExcusedCount,
            unexcusedCount: penalizedUnexcusedCount,
            excusedWeight: course.excusedAbsencePenaltyWeight
        )

        let limitRatio = min(1.0, max(0.0, course.absenceLimitPercent / 100.0))
        let maxAllowedPenalty = effectiveTotal > 0 ? floor(Double(effectiveTotal) * limitRatio * 2.0 + 1e-9) / 2.0 : 0.0
        let remainingBudget = max(0.0, maxAllowedPenalty - penaltyUsed)

        let canSkipCount = effectiveTotal > 0 ? max(0, Int(floor(remainingBudget + 1e-9))) : 0
        let canLateCount = effectiveTotal > 0 ? max(0, Int(floor(remainingBudget * 2.0 + 1e-9))) : 0

        let totalMarked = markedEvents.count
        let attendanceRateOnMarked: Double? = totalMarked > 0
            ? max(0.0, min(1.0, (Double(totalMarked) - penaltyUsed) / Double(totalMarked)))
            : nil

        let progressRateOnPlanned: Double? = effectiveTotal > 0
            ? min(1.0, Double(totalMarked) / Double(effectiveTotal))
            : nil

        let health = resolveHealth(
            effectiveTotal: effectiveTotal,
            totalMarked: totalMarked,
            penaltyUsed: penaltyUsed,
            maxAllowedPenalty: maxAllowedPenalty,
            courseEndDate: course.endDate ?? semester?.endDate,
            referenceDate: referenceDate,
            calendar: calendar
        )

        return AttendanceSummary(
            plannedLectureCount: plannedLecture,
            plannedTutorialCount: plannedTutorial,
            totalPlannedSessions: totalPlanned,
            scheduledLectureCount: scheduledLectures.count,
            scheduledTutorialCount: scheduledTutorials.count,
            markedLectureCount: markedLectureCount,
            markedTutorialCount: markedTutorialCount,
            totalMarkedSessions: totalMarked,
            unmarkedPastCount: unmarkedPastCount,
            presentCount: presentCount,
            lateCount: lateCount,
            excusedCount: excusedCount,
            unexcusedCount: unexcusedCount,
            penaltyUsed: penaltyUsed,
            maxAllowedPenalty: maxAllowedPenalty,
            remainingPenaltyBudget: remainingBudget,
            canSkipCount: canSkipCount,
            canLateCount: canLateCount,
            attendanceRateOnMarked: attendanceRateOnMarked,
            progressRateOnPlanned: progressRateOnPlanned,
            health: health
        )
    }

    public static func simulateAttendance(
        for course: Course,
        semester: Semester? = nil,
        extraUnexcused: Int,
        extraLate: Int,
        extraExcused: Int = 0,
        referenceDate: Date = .now,
        calendar: Calendar = .current
    ) -> AttendanceSimulationResult {
        let baseline = calculateAttendance(for: course, semester: semester, referenceDate: referenceDate, calendar: calendar)
        let safeUnexcused = max(0, extraUnexcused)
        let safeLate = max(0, extraLate)
        let safeExcused = max(0, extraExcused)

        let addedPenalty = computePenalty(
            lateCount: safeLate,
            excusedCount: safeExcused,
            unexcusedCount: safeUnexcused,
            excusedWeight: course.excusedAbsencePenaltyWeight
        )
        let projectedPenalty = baseline.penaltyUsed + addedPenalty
        let projectedRemaining = max(0.0, baseline.maxAllowedPenalty - projectedPenalty)
        let effectiveTotal = baseline.effectiveTotalSessions
        let projectedCanSkip = effectiveTotal > 0 ? max(0, Int(floor(projectedRemaining + 1e-9))) : 0
        let projectedCanLate = effectiveTotal > 0 ? max(0, Int(floor(projectedRemaining * 2.0 + 1e-9))) : 0

        let projectedMarked = baseline.totalMarkedSessions + safeUnexcused + safeLate + safeExcused
        let projectedRate: Double? = projectedMarked > 0
            ? max(0.0, min(1.0, (Double(projectedMarked) - projectedPenalty) / Double(projectedMarked)))
            : nil

        let projectedHealth = resolveHealth(
            effectiveTotal: effectiveTotal,
            totalMarked: projectedMarked,
            penaltyUsed: projectedPenalty,
            maxAllowedPenalty: baseline.maxAllowedPenalty,
            courseEndDate: course.endDate ?? semester?.endDate,
            referenceDate: referenceDate,
            calendar: calendar
        )

        return AttendanceSimulationResult(
            baseline: baseline,
            extraUnexcused: safeUnexcused,
            extraLate: safeLate,
            extraExcused: safeExcused,
            projectedPenaltyUsed: projectedPenalty,
            projectedRemainingBudget: projectedRemaining,
            projectedCanSkipCount: projectedCanSkip,
            projectedCanLateCount: projectedCanLate,
            projectedAttendanceRate: projectedRate,
            projectedHealth: projectedHealth
        )
    }

    private static func computePenalty(
        lateCount: Int,
        excusedCount: Int,
        unexcusedCount: Int,
        excusedWeight: Double
    ) -> Double {
        let clampedExcusedWeight = excusedWeight.isFinite ? min(2.0, max(0.0, excusedWeight)) : 0.0
        let raw = Double(unexcusedCount) + (Double(lateCount) * 0.5) + (Double(excusedCount) * clampedExcusedWeight)
        return (raw * 100.0).rounded() / 100.0
    }

    private static func resolveHealth(
        effectiveTotal: Int,
        totalMarked: Int,
        penaltyUsed: Double,
        maxAllowedPenalty: Double,
        courseEndDate: Date?,
        referenceDate: Date,
        calendar: Calendar
    ) -> CourseAttendanceHealth {
        guard effectiveTotal > 0 else { return .notStarted }

        if penaltyUsed > maxAllowedPenalty + 1e-9 {
            return .retake
        }
        let remaining = maxAllowedPenalty - penaltyUsed
        if maxAllowedPenalty > 0 && remaining <= 1.0 + 1e-9 && penaltyUsed > 0 {
            return .atRisk
        }
        if totalMarked >= effectiveTotal {
            return .completed
        }
        if let endDate = courseEndDate,
           calendar.startOfDay(for: referenceDate) > calendar.startOfDay(for: endDate) {
            return .incompleteAfterEnd
        }
        if totalMarked == 0 {
            return .notStarted
        }
        return .inProgress
    }

    // MARK: - Shift Resolution & Formatting

    /// Phân giải mã ca đơn (`Ca 2`, `2`) hoặc ca ghép (`Ca 4-5`, `Ca 6-7`, `4,5`) thành dãy số ca.
    public static func parseShiftNumbers(from shiftCode: String) -> [Int] {
        let trimmed = shiftCode.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }

        let normalized = trimmed
            .replacingOccurrences(of: "–", with: "-")
            .replacingOccurrences(of: "—", with: "-")
            .replacingOccurrences(of: "đến", with: "-", options: .caseInsensitive)
            .replacingOccurrences(of: "to", with: "-", options: .caseInsensitive)

        // Trường hợp khoảng ghép ví dụ "Ca 4-5" hoặc "6-7"
        let rangeTokens = normalized.split(separator: "-")
        if rangeTokens.count == 2,
           let startNum = extractFirstInt(from: String(rangeTokens[0])),
           let endNum = extractFirstInt(from: String(rangeTokens[1])),
           startNum >= 1, endNum <= 12 {
            let low = min(startNum, endNum)
            let high = max(startNum, endNum)
            return Array(low...high)
        }

        // Trường hợp liệt kê hoặc ca đơn ví dụ "Ca 3", "Ca 4, 5"
        var numbers: [Int] = []
        var current = ""
        for ch in normalized {
            if ch.isNumber {
                current.append(ch)
            } else if !current.isEmpty {
                if let value = Int(current), (1...12).contains(value), !numbers.contains(value) {
                    numbers.append(value)
                }
                current = ""
            }
        }
        if !current.isEmpty, let value = Int(current), (1...12).contains(value), !numbers.contains(value) {
            numbers.append(value)
        }
        return numbers.sorted()
    }

    private static func extractFirstInt(from text: String) -> Int? {
        let digits = text.split(whereSeparator: { !$0.isNumber })
        guard let first = digits.first else { return nil }
        return Int(first)
    }

    public static func resolveShiftInterval(
        shiftCode: String,
        trackID: String?,
        tracks: [DepartmentShiftTrack] = DepartmentShiftTrack.defaultTracks,
        on day: Date,
        calendar: Calendar = hanuCalendar
    ) -> ResolvedShiftInterval? {
        let numbers = parseShiftNumbers(from: shiftCode)
        guard !numbers.isEmpty else { return nil }

        let activeTrack = tracks.first(where: { $0.id == trackID })
            ?? tracks.first(where: { $0.id == DepartmentShiftTrack.fit25ID })
            ?? tracks.first
        guard let activeTrack else { return nil }

        let matchedSlots = numbers.compactMap { activeTrack.slot(for: $0) }
        guard let firstSlot = matchedSlots.min(by: { $0.startTotalMinutes < $1.startTotalMinutes }),
              let lastSlot = matchedSlots.max(by: { $0.endTotalMinutes < $1.endTotalMinutes }) else {
            return nil
        }

        let dayStart = calendar.startOfDay(for: day)
        var startComponents = calendar.dateComponents([.year, .month, .day], from: dayStart)
        startComponents.hour = firstSlot.startHour
        startComponents.minute = firstSlot.startMinute

        var endComponents = calendar.dateComponents([.year, .month, .day], from: dayStart)
        endComponents.hour = lastSlot.endHour
        endComponents.minute = lastSlot.endMinute

        guard let startDate = calendar.date(from: startComponents),
              let endDate = calendar.date(from: endComponents) else {
            return nil
        }

        let formatted = String(
            format: "%02d:%02d – %02d:%02d",
            firstSlot.startHour, firstSlot.startMinute,
            lastSlot.endHour, lastSlot.endMinute
        )
        return ResolvedShiftInterval(
            shiftNumbers: numbers,
            startDate: startDate,
            endDate: max(endDate, startDate),
            formattedTimeRange: formatted
        )
    }

    /// Ghép chuỗi hiển thị lịch học gọn gàng, ẩn hoàn toàn phần trống.
    public static func formatScheduleBadge(
        weekday: Int? = nil,
        shiftCode: String = "",
        room: String = "",
        language: AppLanguage = AppLocalization.currentLanguage
    ) -> String? {
        var parts: [String] = []
        if let weekday, let w = ScheduleWeekday(rawValue: weekday) {
            parts.append(w.shortTitle(for: language))
        }
        let cleanShift = shiftCode.trimmingCharacters(in: .whitespacesAndNewlines)
        if !cleanShift.isEmpty {
            parts.append(cleanShift)
        }
        let cleanRoom = room.trimmingCharacters(in: .whitespacesAndNewlines)
        if !cleanRoom.isEmpty {
            parts.append(cleanRoom)
        }
        return parts.isEmpty ? nil : parts.joined(separator: ", ")
    }

    // MARK: - Recurring Session Generator

    /// Tự sinh lịch buổi học định kỳ cho Lí thuyết và Thực hành.
    /// - Bảo toàn toàn bộ buổi đã điểm danh, buổi người dùng chỉnh sửa thủ công và tôn trọng `deletedOccurrenceKeys`.
    public static func generateRecurringSessions(
        for course: Course,
        semester: Semester?,
        tracks: [DepartmentShiftTrack] = DepartmentShiftTrack.defaultTracks,
        defaultTrackID: String? = nil,
        calendar: Calendar = hanuCalendar,
        referenceDate: Date = .now
    ) -> [AcademicEvent] {
        let rangeStart = course.startDate ?? semester?.startDate ?? calendar.startOfDay(for: referenceDate)
        let rangeEnd = course.endDate ?? semester?.endDate
        let effectiveTrackID = course.departmentTrackID ?? defaultTrackID

        var existingEvents = course.events
        let deletedKeys = Set(course.deletedOccurrenceKeys)

        func generateSeries(
            kind: AcademicEventKind,
            weekday: Int?,
            shiftCode: String,
            plannedCount: Int
        ) {
            guard let weekday, (1...7).contains(weekday) else { return }
            let cleanShift = shiftCode.trimmingCharacters(in: .whitespacesAndNewlines)
            let countLimit: Int
            if plannedCount > 0 {
                countLimit = plannedCount
            } else if rangeEnd != nil {
                countLimit = 40
            } else {
                return
            }

            guard let firstMatch = nextOrSameWeekday(weekday, onOrAfter: rangeStart, calendar: calendar) else { return }

            let shortCourse = course.shortLabel
            let kindLabel = kind == .lecture ? "Lecture" : "Tutorial"
            let normalizedShiftKey = parseShiftNumbers(from: cleanShift).map(String.init).joined(separator: "-")
            let slotTag = normalizedShiftKey.isEmpty ? "default" : "s\(normalizedShiftKey)"
            var generatedKeysForSeries = Set<String>()

            for index in 0..<countLimit {
                guard let sessionDay = calendar.date(byAdding: .day, value: index * 7, to: firstMatch) else { break }
                if let rangeEnd, calendar.startOfDay(for: sessionDay) > calendar.startOfDay(for: rangeEnd) {
                    break
                }

                let dateKey = occurrenceDateKey(for: sessionDay, calendar: calendar)
                let key = "\(kind.rawValue):\(dateKey):\(slotTag)"
                generatedKeysForSeries.insert(key)
                if deletedKeys.contains(key) {
                    continue
                }

                let resolvedInterval = resolveShiftInterval(
                    shiftCode: cleanShift,
                    trackID: effectiveTrackID,
                    tracks: tracks,
                    on: sessionDay,
                    calendar: calendar
                )
                let startDate: Date
                let endDate: Date?
                if let resolvedInterval {
                    startDate = resolvedInterval.startDate
                    endDate = resolvedInterval.endDate
                } else {
                    startDate = calendar.date(bySettingHour: 7, minute: 30, second: 0, of: sessionDay) ?? sessionDay
                    endDate = calendar.date(byAdding: .minute, value: 120, to: startDate)
                }

                let title = String(format: "%@ - %@ %02d", shortCourse, kindLabel, index + 1)

                if let existingIdx = existingEvents.firstIndex(where: { $0.occurrenceKey == key }) {
                    // Chỉ cập nhật thời gian nếu người dùng chưa điểm danh và chưa sửa thủ công.
                    if existingEvents[existingIdx].attendanceStatus == .unmarked && !existingEvents[existingIdx].isManuallyEdited &&
                        (existingEvents[existingIdx].startDate != startDate || existingEvents[existingIdx].endDate != endDate || existingEvents[existingIdx].title != title) {
                        existingEvents[existingIdx].startDate = startDate
                        existingEvents[existingIdx].endDate = endDate
                        existingEvents[existingIdx].title = title
                        existingEvents[existingIdx].updatedAt = referenceDate
                    }
                } else if !existingEvents.contains(where: {
                    $0.kind == kind && calendar.isDate($0.startDate, inSameDayAs: sessionDay) &&
                    ($0.attendanceStatus != .unmarked || $0.isManuallyEdited || $0.occurrenceKey == nil || $0.occurrenceKey == key)
                }) {
                    let event = AcademicEvent(
                        title: title,
                        kind: kind,
                        startDate: startDate,
                        endDate: endDate,
                        roomOverride: "",
                        shiftOverride: "",
                        attendanceStatus: .unmarked,
                        occurrenceKey: key,
                        isManuallyEdited: false,
                        updatedAt: referenceDate
                    )
                    existingEvents.append(event)
                }
            }

            // Loại bỏ các buổi tự sinh chưa điểm danh và chưa sửa tay thuộc ca/thứ cũ không còn khớp lịch mới.
            existingEvents.removeAll { event in
                event.kind == kind &&
                event.occurrenceKey != nil &&
                event.attendanceStatus == .unmarked &&
                !event.isManuallyEdited &&
                !generatedKeysForSeries.contains(event.occurrenceKey ?? "")
            }
        }

        if course.hasLecture {
            generateSeries(
                kind: .lecture,
                weekday: course.lectureWeekday,
                shiftCode: course.lectureShiftCode,
                plannedCount: course.plannedLectureCount
            )
        }
        if course.hasPractice {
            generateSeries(
                kind: .tutorial,
                weekday: course.practiceWeekday,
                shiftCode: course.practiceShiftCode,
                plannedCount: course.plannedPracticeCount
            )
        }

        return existingEvents.sorted { lhs, rhs in
            if lhs.startDate != rhs.startDate { return lhs.startDate < rhs.startDate }
            return lhs.title.localizedCaseInsensitiveCompare(rhs.title) == .orderedAscending
        }
    }

    public static func occurrenceDateKey(for date: Date, calendar: Calendar = hanuCalendar) -> String {
        let comps = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", comps.year ?? 0, comps.month ?? 0, comps.day ?? 0)
    }

    private static func nextOrSameWeekday(_ targetWeekday: Int, onOrAfter start: Date, calendar: Calendar) -> Date? {
        let startDay = calendar.startOfDay(for: start)
        let currentWeekday = calendar.component(.weekday, from: startDay)
        let offset = (targetWeekday - currentWeekday + 7) % 7
        return calendar.date(byAdding: .day, value: offset, to: startDay)
    }

    // MARK: - Dashboard Agenda & Filtering

    public static func allEvents(
        in semesters: [Semester],
        semesterID: UUID? = nil,
        filter: ScheduleEventFilter = .all,
        searchQuery: String = ""
    ) -> [AcademicEventWithCourse] {
        let query = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        var results: [AcademicEventWithCourse] = []

        for semester in semesters {
            if let semesterID, semester.id != semesterID { continue }
            for course in semester.courses {
                for event in course.events {
                    guard filter.matches(event.kind) else { continue }
                    if !query.isEmpty {
                        let matches = event.title.localizedCaseInsensitiveContains(query) ||
                            course.name.localizedCaseInsensitiveContains(query) ||
                            course.code.localizedCaseInsensitiveContains(query) ||
                            course.alias.localizedCaseInsensitiveContains(query) ||
                            event.roomOverride.localizedCaseInsensitiveContains(query)
                        guard matches else { continue }
                    }

                    let defaultRoom: String
                    let defaultShift: String
                    switch event.kind {
                    case .lecture:
                        defaultRoom = course.lectureRoom
                        defaultShift = course.lectureShiftCode
                    case .tutorial:
                        defaultRoom = course.practiceRoom
                        defaultShift = course.practiceShiftCode
                    case .deadline, .exam:
                        defaultRoom = ""
                        defaultShift = ""
                    }

                    results.append(AcademicEventWithCourse(
                        semesterID: semester.id,
                        semesterName: semester.name,
                        courseID: course.id,
                        courseName: course.name,
                        courseAlias: course.alias,
                        courseCode: course.code,
                        defaultRoom: defaultRoom,
                        defaultShiftCode: defaultShift,
                        event: event
                    ))
                }
            }
        }

        return results.sorted { lhs, rhs in
            if lhs.event.startDate != rhs.event.startDate {
                return lhs.event.startDate < rhs.event.startDate
            }
            return lhs.event.title.localizedCaseInsensitiveCompare(rhs.event.title) == .orderedAscending
        }
    }

    public static func buildAgenda(
        semesters: [Semester],
        activeSemesterID: UUID? = nil,
        referenceDate: Date = .now,
        calendar: Calendar = .current
    ) -> DashboardAgendaSummary {
        let items = allEvents(in: semesters)
        let startOfToday = calendar.startOfDay(for: referenceDate)
        let endOfTomorrow = calendar.date(byAdding: .day, value: 2, to: startOfToday) ?? startOfToday.addingTimeInterval(172_800)
        let endOfWeek = calendar.date(byAdding: .day, value: 7, to: startOfToday) ?? startOfToday.addingTimeInterval(604_800)

        let needsAttention = items.filter { $0.event.needsAttention(at: referenceDate) }
            .sorted { $0.event.startDate < $1.event.startDate }

        let nextTwoDays = items.filter { item in
            let date = item.event.startDate
            return date >= startOfToday && date < endOfTomorrow
        }

        let nextTwoDayIDs = Set(nextTwoDays.map(\.id))
        let thisWeek = items.filter { item in
            let date = item.event.startDate
            return date >= endOfTomorrow && date < endOfWeek && !nextTwoDayIDs.contains(item.id)
        }

        let upcomingDeadlinesAndExams = items.filter { item in
            switch item.event.kind {
            case .deadline:
                return item.event.submissionStatus == .pending
            case .exam:
                return item.event.examStatus == .upcoming
            case .lecture, .tutorial:
                return false
            }
        }

        let targetSemesters: [Semester]
        if let activeSemesterID, let found = semesters.first(where: { $0.id == activeSemesterID }) {
            targetSemesters = [found]
        } else {
            targetSemesters = semesters
        }

        var trackedCount = 0
        var safeCount = 0
        var alerts: [CourseAttendanceAlert] = []
        for semester in targetSemesters {
            for course in semester.courses {
                let summary = calculateAttendance(for: course, semester: semester, referenceDate: referenceDate, calendar: calendar)
                let finalized = GradeCalculatorEngine.isCourseFinalized(course)
                if summary.isTracked && !finalized {
                    trackedCount += 1
                    if !summary.health.isWarning {
                        safeCount += 1
                    }
                }
                if summary.health.isWarning && !finalized {
                    alerts.append(CourseAttendanceAlert(
                        semesterID: semester.id,
                        semesterName: semester.name,
                        course: course,
                        summary: summary
                    ))
                }
            }
        }
        alerts.sort { lhs, rhs in
            if lhs.summary.health != rhs.summary.health {
                return lhs.summary.health == .retake
            }
            return lhs.summary.remainingPenaltyBudget < rhs.summary.remainingPenaltyBudget
        }

        return DashboardAgendaSummary(
            needsAttention: needsAttention,
            nextTwoDays: nextTwoDays,
            thisWeek: thisWeek,
            upcomingDeadlinesAndExams: upcomingDeadlinesAndExams,
            atRiskCourses: alerts,
            trackedCourseCount: trackedCount,
            safeAttendanceCourseCount: safeCount
        )
    }

    public static func eventsGroupedByDay(
        _ events: [AcademicEventWithCourse],
        calendar: Calendar = .current
    ) -> [(day: Date, events: [AcademicEventWithCourse])] {
        let grouped = Dictionary(grouping: events) { item in
            calendar.startOfDay(for: item.event.startDate)
        }
        return grouped.keys.sorted().map { day in
            let dayEvents = (grouped[day] ?? []).sorted { $0.event.startDate < $1.event.startDate }
            return (day: day, events: dayEvents)
        }
    }
}
