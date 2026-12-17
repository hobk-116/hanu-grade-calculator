import Foundation

public enum CourseFilter: String, CaseIterable, Identifiable, Sendable {
    case all = "Tất cả"
    case incomplete = "Chưa nhập xong"
    case needsAttention = "Cần chú ý"
    case attendanceRisk = "Nguy cơ chuyên cần"
    case gradeA = "Đạt A"
    public var id: String { rawValue }

    public func localizedTitle(for language: AppLanguage = AppLocalization.currentLanguage) -> String {
        switch self {
        case .all: return language.pick("Tất cả", "All")
        case .incomplete: return language.pick("Chưa nhập xong", "Incomplete")
        case .needsAttention: return language.pick("Cần chú ý", "Needs attention")
        case .attendanceRisk: return language.pick("Nguy cơ chuyên cần", "Attendance Risk")
        case .gradeA: return language.pick("Đạt A", "Grade A")
        }
    }
}

public enum CourseSortOrder: String, CaseIterable, Identifiable, Sendable {
    case defaultOrder = "Mặc định"
    case scoreDesc = "Điểm cao đến thấp"
    case scoreAsc = "Điểm thấp đến cao"
    case nameAsc = "Tên A đến Z"
    public var id: String { rawValue }

    public func localizedTitle(for language: AppLanguage = AppLocalization.currentLanguage) -> String {
        switch self {
        case .defaultOrder: return language.pick("Mặc định", "Default")
        case .scoreDesc: return language.pick("Điểm cao đến thấp", "Score: High to Low")
        case .scoreAsc: return language.pick("Điểm thấp đến cao", "Score: Low to High")
        case .nameAsc: return language.pick("Tên A đến Z", "Name: A to Z")
        }
    }
}

public struct CourseFormPayload: Sendable {
    public var semesterID: UUID
    public var name: String
    public var code: String
    public var group: String
    public var subGroup: String
    public var credits: Int?
    public var hasLecture: Bool
    public var hasPractice: Bool
    public var lectureLecturer: String
    public var lectureRoom: String
    public var practiceLecturer: String
    public var practiceRoom: String
    public var mode: GradingMode
    public var customComponents: [GradeComponent]?
    public var excludeFromCumulativeGPA: Bool
    public var alias: String?
    public var departmentTrackID: String??
    public var startDate: Date??
    public var endDate: Date??
    public var lectureWeekday: Int??
    public var lectureShiftCode: String?
    public var plannedLectureCount: Int?
    public var practiceWeekday: Int??
    public var practiceShiftCode: String?
    public var plannedPracticeCount: Int?
    public var absenceLimitPercent: Double?
    public var excusedAbsencePenaltyWeight: Double?

    public init(semesterID: UUID, name: String, code: String, group: String, subGroup: String,
                credits: Int?, hasLecture: Bool, hasPractice: Bool, lectureLecturer: String,
                lectureRoom: String, practiceLecturer: String, practiceRoom: String,
                mode: GradingMode, customComponents: [GradeComponent]?,
                excludeFromCumulativeGPA: Bool = false,
                alias: String? = nil,
                departmentTrackID: String?? = nil,
                startDate: Date?? = nil,
                endDate: Date?? = nil,
                lectureWeekday: Int?? = nil,
                lectureShiftCode: String? = nil,
                plannedLectureCount: Int? = nil,
                practiceWeekday: Int?? = nil,
                practiceShiftCode: String? = nil,
                plannedPracticeCount: Int? = nil,
                absenceLimitPercent: Double? = nil,
                excusedAbsencePenaltyWeight: Double? = nil) {
        self.semesterID = semesterID; self.name = name; self.code = code
        self.group = group; self.subGroup = subGroup; self.credits = credits
        self.hasLecture = hasLecture; self.hasPractice = hasPractice
        self.lectureLecturer = lectureLecturer; self.lectureRoom = lectureRoom
        self.practiceLecturer = practiceLecturer; self.practiceRoom = practiceRoom
        self.mode = mode; self.customComponents = customComponents
        self.excludeFromCumulativeGPA = excludeFromCumulativeGPA
        self.alias = alias
        self.departmentTrackID = departmentTrackID
        self.startDate = startDate
        self.endDate = endDate
        self.lectureWeekday = lectureWeekday
        self.lectureShiftCode = lectureShiftCode
        self.plannedLectureCount = plannedLectureCount
        self.practiceWeekday = practiceWeekday
        self.practiceShiftCode = practiceShiftCode
        self.plannedPracticeCount = plannedPracticeCount
        self.absenceLimitPercent = absenceLimitPercent
        self.excusedAbsencePenaltyWeight = excusedAbsencePenaltyWeight
    }
}

public extension GradeFormatter {
    static func componentSummaryLine(for course: Course) -> String {
        course.components.map { component in
            let score = component.score.map { formatScore($0, minFractionDigits: 0, maxFractionDigits: 2) } ?? "-"
            return "\(shortComponentLabel(component.name)) \(score)"
        }.joined(separator: "  ")
    }

    static func formatClassSummary(lecturer: String?, room: String?) -> String? {
        let name = lecturer?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let room = room?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if name.isEmpty { return room.isEmpty ? nil : room }
        return room.isEmpty ? name : "\(name) (\(room))"
    }
}

public extension GradeStore {
    func filteredAndSortedCourses(in semester: Semester, filter: CourseFilter,
                                  sortOrder: CourseSortOrder, searchQuery: String = "") -> [Course] {
        let query = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        func score(_ course: Course) -> Double {
            course.mode == .gamify ? gamifySummary(for: course).grade : weightedSummary(for: course).accumulatedScore
        }
        let courses = semester.courses.filter { course in
            guard query.isEmpty || course.name.localizedCaseInsensitiveContains(query)
                    || course.code.localizedCaseInsensitiveContains(query)
                    || course.alias.localizedCaseInsensitiveContains(query)
                    || course.events.contains(where: { $0.title.localizedCaseInsensitiveContains(query) }) else { return false }
            switch filter {
            case .all: return true
            case .incomplete:
                if course.mode == .gamify { return !course.isGamifyCompleted }
                let summary = weightedSummary(for: course)
                return !(summary.isWeightComplete && summary.allComponentsEntered)
            case .needsAttention:
                if course.mode == .gamify { return course.totalXP < data.gamifyPreset.passingXP }
                let summary = weightedSummary(for: course)
                return summary.isPassingImpossible || summary.letterGrade?.isPassing == false
                    || (summary.enteredCount > 0 && summary.accumulatedScore + 0.0001 < data.standardPreset.passingScore)
            case .attendanceRisk:
                return !isCourseFinalized(course) && attendanceSummary(for: course, semester: semester).health.isWarning
            case .gradeA:
                return score(course) + 0.0001 >= data.standardPreset.gradeATargetScore
            }
        }
        switch sortOrder {
        case .defaultOrder: return courses
        case .scoreDesc: return courses.sorted { score($0) > score($1) }
        case .scoreAsc: return courses.sorted { score($0) < score($1) }
        case .nameAsc: return courses.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        }
    }

    /// Trả về `true` khi môn học đã chốt kết quả cuối cùng ("Đã hoàn tất" hoặc "Chưa đạt").
    func isCourseFinalized(_ course: Course) -> Bool {
        GradeCalculatorEngine.isCourseFinalized(course, standardPreset: data.standardPreset)
    }

    @discardableResult
    func addCourse(_ payload: CourseFormPayload) -> Course? {
        addCourse(toSemesterID: payload.semesterID, name: payload.name, code: payload.code,
                  group: payload.group, subGroup: payload.subGroup, hasLecture: payload.hasLecture,
                  hasPractice: payload.hasPractice, lectureLecturer: payload.lectureLecturer,
                  lectureRoom: payload.lectureRoom, practiceLecturer: payload.practiceLecturer,
                  practiceRoom: payload.practiceRoom, mode: payload.mode,
                  customComponents: payload.customComponents, credits: payload.credits,
                  excludeFromCumulativeGPA: payload.excludeFromCumulativeGPA,
                  alias: payload.alias ?? "",
                  departmentTrackID: payload.departmentTrackID ?? nil,
                  startDate: payload.startDate ?? nil,
                  endDate: payload.endDate ?? nil,
                  lectureWeekday: payload.lectureWeekday ?? nil,
                  lectureShiftCode: payload.lectureShiftCode ?? "",
                  plannedLectureCount: payload.plannedLectureCount ?? 0,
                  practiceWeekday: payload.practiceWeekday ?? nil,
                  practiceShiftCode: payload.practiceShiftCode ?? "",
                  plannedPracticeCount: payload.plannedPracticeCount ?? 0,
                  absenceLimitPercent: payload.absenceLimitPercent ?? 20,
                  excusedAbsencePenaltyWeight: payload.excusedAbsencePenaltyWeight ?? 0)
    }

    func updateCourseFromForm(courseID: UUID, payload: CourseFormPayload) {
        updateCourseFromForm(courseID: courseID, name: payload.name, code: payload.code,
            group: payload.group, subGroup: payload.subGroup, hasLecture: payload.hasLecture,
            hasPractice: payload.hasPractice, lectureLecturer: payload.lectureLecturer,
            lectureRoom: payload.lectureRoom, practiceLecturer: payload.practiceLecturer,
            practiceRoom: payload.practiceRoom, mode: payload.mode,
            customComponents: payload.customComponents, credits: payload.credits,
            excludeFromCumulativeGPA: payload.excludeFromCumulativeGPA,
            alias: payload.alias,
            departmentTrackID: payload.departmentTrackID,
            startDate: payload.startDate,
            endDate: payload.endDate,
            lectureWeekday: payload.lectureWeekday,
            lectureShiftCode: payload.lectureShiftCode,
            plannedLectureCount: payload.plannedLectureCount,
            practiceWeekday: payload.practiceWeekday,
            practiceShiftCode: payload.practiceShiftCode,
            plannedPracticeCount: payload.plannedPracticeCount,
            absenceLimitPercent: payload.absenceLimitPercent,
            excusedAbsencePenaltyWeight: payload.excusedAbsencePenaltyWeight)
    }
}

public extension Course {
    /// Tự động gợi ý Alias từ 3 ký tự cuối của mã môn học (in hoa).
    static func suggestedAlias(fromCode code: String) -> String {
        let trimmed = code.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 3 else { return "" }
        return String(trimmed.suffix(3)).uppercased()
    }
}
