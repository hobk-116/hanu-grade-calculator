import Foundation

// MARK: - Grading & Course Models

public enum GradingMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case standard
    case gamify
    case custom

    public var id: String { rawValue }

    public var displayName: String {
        displayName(for: AppLocalization.currentLanguage)
    }

    public func displayName(for language: AppLanguage) -> String {
        switch self {
        case .standard: return language.pick("Mặc định", "Default")
        case .gamify: return "Gamify"
        case .custom: return "Custom"
        }
    }
}

public struct GradeComponent: Identifiable, Codable, Equatable, Sendable {
    public var id: UUID
    public var name: String
    public var weightPercent: Double?
    public var weightPlaceholder: String?
    public var score: Double?

    public init(
        id: UUID = UUID(),
        name: String,
        weightPercent: Double? = nil,
        weightPlaceholder: String? = nil,
        score: Double? = nil
    ) {
        self.id = id
        self.name = name
        self.weightPercent = weightPercent
        self.weightPlaceholder = weightPlaceholder
        self.score = score
    }
}

public struct GamifyXPItem: Identifiable, Codable, Equatable, Sendable {
    public var id: UUID
    public var title: String
    public var xp: Double

    public init(id: UUID = UUID(), title: String, xp: Double) {
        self.id = id
        self.title = title
        self.xp = xp
    }
}

public struct Course: Identifiable, Codable, Equatable, Sendable {
    public var id: UUID
    public var name: String
    public var code: String
    public var group: String
    public var subGroup: String
    public var lecturer: String
    public var room: String
    public var hasLecture: Bool
    public var hasPractice: Bool
    public var lectureLecturer: String
    public var lectureRoom: String
    public var practiceLecturer: String
    public var practiceRoom: String
    public var mode: GradingMode
    public var components: [GradeComponent]
    public var gamifyBaseXP: Double
    public var gamifyItems: [GamifyXPItem]
    public var credits: Int?
    public var lastGamifyXPDelta: Double?
    public var lastGamifyXPUpdatedAt: Date?
    public var isGamifyCompleted: Bool
    public var didAutoCompleteGamify: Bool
    public var excludeFromCumulativeGPA: Bool
    public var alias: String
    public var symbolName: String?
    public var departmentTrackID: String?
    public var startDate: Date?
    public var endDate: Date?
    public var lectureWeekday: Int?
    public var lectureShiftCode: String
    public var plannedLectureCount: Int
    public var practiceWeekday: Int?
    public var practiceShiftCode: String
    public var plannedPracticeCount: Int
    public var absenceLimitPercent: Double
    public var excusedAbsencePenaltyWeight: Double
    public var events: [AcademicEvent]
    public var deletedOccurrenceKeys: [String]
    public var notebook: CourseNotebook
    public var lastDashboardUpdatedAt: Date?
    public var lastGradeUpdatedAt: Date?

    public init(
        id: UUID = UUID(),
        name: String,
        code: String = "",
        group: String = "",
        subGroup: String = "",
        lecturer: String = "",
        room: String = "",
        hasLecture: Bool? = nil,
        hasPractice: Bool? = nil,
        lectureLecturer: String? = nil,
        lectureRoom: String? = nil,
        practiceLecturer: String? = nil,
        practiceRoom: String? = nil,
        mode: GradingMode = .standard,
        components: [GradeComponent] = StandardPreset.defaultPreset.makeStandardComponents(),
        gamifyBaseXP: Double = 0,
        gamifyItems: [GamifyXPItem] = [],
        credits: Int? = nil,
        lastGamifyXPDelta: Double? = nil,
        lastGamifyXPUpdatedAt: Date? = nil,
        isGamifyCompleted: Bool = false,
        didAutoCompleteGamify: Bool = false,
        excludeFromCumulativeGPA: Bool = false,
        alias: String = "",
        symbolName: String? = nil,
        departmentTrackID: String? = nil,
        startDate: Date? = nil,
        endDate: Date? = nil,
        lectureWeekday: Int? = nil,
        lectureShiftCode: String = "",
        plannedLectureCount: Int = 0,
        practiceWeekday: Int? = nil,
        practiceShiftCode: String = "",
        plannedPracticeCount: Int = 0,
        absenceLimitPercent: Double = 20,
        excusedAbsencePenaltyWeight: Double = 0,
        events: [AcademicEvent] = [],
        deletedOccurrenceKeys: [String] = [],
        notebook: CourseNotebook = CourseNotebook(),
        lastDashboardUpdatedAt: Date? = nil,
        lastGradeUpdatedAt: Date? = nil
    ) {
        let resolvedHasLecture = hasLecture ?? true
        let resolvedHasPractice = hasPractice ?? false
        let resolvedLectureLecturer = lectureLecturer ?? (resolvedHasLecture ? lecturer : "")
        let resolvedLectureRoom = lectureRoom ?? (resolvedHasLecture ? room : "")
        let resolvedPracticeLecturer = practiceLecturer ?? (!resolvedHasLecture && resolvedHasPractice ? lecturer : "")
        let resolvedPracticeRoom = practiceRoom ?? (!resolvedHasLecture && resolvedHasPractice ? room : "")

        let summaryLecturer = !lecturer.isEmpty
            ? lecturer
            : (resolvedHasLecture && !resolvedLectureLecturer.isEmpty
                ? resolvedLectureLecturer
                : (resolvedHasPractice ? resolvedPracticeLecturer : ""))
        let summaryRoom = !room.isEmpty
            ? room
            : (resolvedHasLecture && !resolvedLectureRoom.isEmpty
                ? resolvedLectureRoom
                : (resolvedHasPractice ? resolvedPracticeRoom : ""))

        self.id = id
        self.name = name
        self.code = code
        self.group = group
        self.subGroup = subGroup
        self.lecturer = summaryLecturer
        self.room = summaryRoom
        self.hasLecture = resolvedHasLecture
        self.hasPractice = resolvedHasPractice
        self.lectureLecturer = resolvedLectureLecturer
        self.lectureRoom = resolvedLectureRoom
        self.practiceLecturer = resolvedPracticeLecturer
        self.practiceRoom = resolvedPracticeRoom
        self.mode = mode
        self.components = components
        self.gamifyBaseXP = gamifyBaseXP
        self.gamifyItems = gamifyItems
        self.credits = credits
        self.lastGamifyXPDelta = lastGamifyXPDelta
        self.lastGamifyXPUpdatedAt = lastGamifyXPUpdatedAt
        self.isGamifyCompleted = isGamifyCompleted
        self.didAutoCompleteGamify = didAutoCompleteGamify
        self.excludeFromCumulativeGPA = excludeFromCumulativeGPA
        self.alias = alias
        let trimmedSymbol = symbolName?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.symbolName = (trimmedSymbol?.isEmpty == false) ? trimmedSymbol : nil
        self.departmentTrackID = departmentTrackID
        (self.startDate, self.endDate) = Semester.normalizedDateRange(start: startDate, end: endDate)
        self.lectureWeekday = lectureWeekday
        self.lectureShiftCode = lectureShiftCode
        self.plannedLectureCount = max(0, plannedLectureCount)
        self.practiceWeekday = practiceWeekday
        self.practiceShiftCode = practiceShiftCode
        self.plannedPracticeCount = max(0, plannedPracticeCount)
        self.absenceLimitPercent = absenceLimitPercent.isFinite ? min(100, max(0, absenceLimitPercent)) : 20
        self.excusedAbsencePenaltyWeight = excusedAbsencePenaltyWeight.isFinite ? min(2, max(0, excusedAbsencePenaltyWeight)) : 0
        self.events = events
        self.deletedOccurrenceKeys = deletedOccurrenceKeys
        self.notebook = notebook
        self.lastDashboardUpdatedAt = lastDashboardUpdatedAt
        self.lastGradeUpdatedAt = lastGradeUpdatedAt
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, code, group, subGroup, lecturer, room, mode, components, gamifyBaseXP, gamifyItems
        case hasLecture, hasPractice, lectureLecturer, lectureRoom, practiceLecturer, practiceRoom
        case credits, lastGamifyXPDelta, lastGamifyXPUpdatedAt, isGamifyCompleted, didAutoCompleteGamify
        case excludeFromCumulativeGPA
        case alias, symbolName, departmentTrackID, startDate, endDate
        case lectureWeekday, lectureShiftCode, plannedLectureCount
        case practiceWeekday, practiceShiftCode, plannedPracticeCount
        case absenceLimitPercent, excusedAbsencePenaltyWeight
        case events, deletedOccurrenceKeys, notebook, lastDashboardUpdatedAt, lastGradeUpdatedAt
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        name = try container.decode(String.self, forKey: .name)
        code = try container.decodeIfPresent(String.self, forKey: .code) ?? ""
        group = try container.decodeIfPresent(String.self, forKey: .group) ?? ""
        subGroup = try container.decodeIfPresent(String.self, forKey: .subGroup) ?? ""
        let decodedLecturer = try container.decodeIfPresent(String.self, forKey: .lecturer) ?? ""
        let decodedRoom = try container.decodeIfPresent(String.self, forKey: .room) ?? ""
        lecturer = decodedLecturer
        room = decodedRoom

        let decodedHasLecture = try container.decodeIfPresent(Bool.self, forKey: .hasLecture)
        let decodedHasPractice = try container.decodeIfPresent(Bool.self, forKey: .hasPractice)
        if decodedHasLecture == nil && decodedHasPractice == nil {
            hasLecture = true
            hasPractice = false
            lectureLecturer = decodedLecturer
            lectureRoom = decodedRoom
            practiceLecturer = ""
            practiceRoom = ""
        } else {
            hasLecture = decodedHasLecture ?? true
            hasPractice = decodedHasPractice ?? false
            lectureLecturer = try container.decodeIfPresent(String.self, forKey: .lectureLecturer) ?? (hasLecture ? decodedLecturer : "")
            lectureRoom = try container.decodeIfPresent(String.self, forKey: .lectureRoom) ?? (hasLecture ? decodedRoom : "")
            practiceLecturer = try container.decodeIfPresent(String.self, forKey: .practiceLecturer) ?? ""
            practiceRoom = try container.decodeIfPresent(String.self, forKey: .practiceRoom) ?? ""
        }

        mode = try container.decodeIfPresent(GradingMode.self, forKey: .mode) ?? .standard
        components = try container.decodeIfPresent([GradeComponent].self, forKey: .components) ?? []
        gamifyBaseXP = try container.decodeIfPresent(Double.self, forKey: .gamifyBaseXP) ?? 0
        gamifyItems = try container.decodeIfPresent([GamifyXPItem].self, forKey: .gamifyItems) ?? []
        credits = try container.decodeIfPresent(Int.self, forKey: .credits)
        lastGamifyXPDelta = try container.decodeIfPresent(Double.self, forKey: .lastGamifyXPDelta)
        lastGamifyXPUpdatedAt = try container.decodeIfPresent(Date.self, forKey: .lastGamifyXPUpdatedAt)
        isGamifyCompleted = try container.decodeIfPresent(Bool.self, forKey: .isGamifyCompleted) ?? false
        didAutoCompleteGamify = try container.decodeIfPresent(Bool.self, forKey: .didAutoCompleteGamify) ?? false
        excludeFromCumulativeGPA = try container.decodeIfPresent(Bool.self, forKey: .excludeFromCumulativeGPA) ?? false
        alias = try container.decodeIfPresent(String.self, forKey: .alias) ?? ""
        let decodedSymbol = try container.decodeIfPresent(String.self, forKey: .symbolName)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        symbolName = (decodedSymbol?.isEmpty == false) ? decodedSymbol : nil
        departmentTrackID = try container.decodeIfPresent(String.self, forKey: .departmentTrackID)
        let decodedStart = try container.decodeIfPresent(Date.self, forKey: .startDate)
        let decodedEnd = try container.decodeIfPresent(Date.self, forKey: .endDate)
        (startDate, endDate) = Semester.normalizedDateRange(start: decodedStart, end: decodedEnd)
        lectureWeekday = try container.decodeIfPresent(Int.self, forKey: .lectureWeekday)
        lectureShiftCode = try container.decodeIfPresent(String.self, forKey: .lectureShiftCode) ?? ""
        plannedLectureCount = max(0, try container.decodeIfPresent(Int.self, forKey: .plannedLectureCount) ?? 0)
        practiceWeekday = try container.decodeIfPresent(Int.self, forKey: .practiceWeekday)
        practiceShiftCode = try container.decodeIfPresent(String.self, forKey: .practiceShiftCode) ?? ""
        plannedPracticeCount = max(0, try container.decodeIfPresent(Int.self, forKey: .plannedPracticeCount) ?? 0)
        let rawAbsenceLimit = try container.decodeIfPresent(Double.self, forKey: .absenceLimitPercent) ?? 20
        absenceLimitPercent = rawAbsenceLimit.isFinite ? min(100, max(0, rawAbsenceLimit)) : 20
        let rawExcusedWeight = try container.decodeIfPresent(Double.self, forKey: .excusedAbsencePenaltyWeight) ?? 0
        excusedAbsencePenaltyWeight = rawExcusedWeight.isFinite ? min(2, max(0, rawExcusedWeight)) : 0
        events = try container.decodeIfPresent([AcademicEvent].self, forKey: .events) ?? []
        deletedOccurrenceKeys = try container.decodeIfPresent([String].self, forKey: .deletedOccurrenceKeys) ?? []
        notebook = try container.decodeIfPresent(CourseNotebook.self, forKey: .notebook) ?? CourseNotebook()
        lastDashboardUpdatedAt = try container.decodeIfPresent(Date.self, forKey: .lastDashboardUpdatedAt)
        lastGradeUpdatedAt = try container.decodeIfPresent(Date.self, forKey: .lastGradeUpdatedAt)
    }

    public var shortLabel: String {
        let trimmedAlias = alias.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedAlias.isEmpty { return trimmedAlias }
        let trimmedCode = code.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedCode.isEmpty { return trimmedCode }
        return name
    }

    public var hasCustomSymbol: Bool {
        guard let trimmed = symbolName?.trimmingCharacters(in: .whitespacesAndNewlines) else { return false }
        return !trimmed.isEmpty
    }

    public var resolvedSymbolName: String {
        if let trimmed = symbolName?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty {
            return trimmed
        }
        return CourseSymbolCatalog.suggestedSymbol(for: name, courseCode: code)
    }

    public var hasAttendanceTracking: Bool {
        plannedLectureCount > 0 ||
        plannedPracticeCount > 0 ||
        events.contains(where: { $0.kind.isAttendanceTracked })
    }

    public static let maxXPValue: Double = 1_000_000

    public var totalXP: Double {
        let safeBase = gamifyBaseXP.isFinite ? min(Self.maxXPValue, max(0, gamifyBaseXP)) : 0
        let itemsSum = gamifyItems.reduce(0.0) { partial, item in
            let safeItem = item.xp.isFinite ? min(Self.maxXPValue, max(0, item.xp)) : 0
            return min(Self.maxXPValue, partial + safeItem)
        }
        let sum = min(Self.maxXPValue, safeBase + itemsSum)
        return GradeFormatter.roundToTenth(sum)
    }
}

// MARK: - Semester Model & Sorting

public struct Semester: Identifiable, Codable, Equatable, Sendable {
    public var id: UUID
    public var name: String
    public var academicYear: String
    public var courses: [Course]
    public var startDate: Date?
    public var endDate: Date?

    public init(
        id: UUID = UUID(),
        name: String,
        academicYear: String,
        courses: [Course] = [],
        startDate: Date? = nil,
        endDate: Date? = nil
    ) {
        self.id = id
        self.name = name
        self.academicYear = academicYear
        self.courses = courses
        (self.startDate, self.endDate) = Self.normalizedDateRange(start: startDate, end: endDate)
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, academicYear, courses, startDate, endDate
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        name = try container.decode(String.self, forKey: .name)
        academicYear = try container.decode(String.self, forKey: .academicYear)
        courses = try container.decode([Course].self, forKey: .courses)
        startDate = try container.decodeIfPresent(Date.self, forKey: .startDate)
        endDate = try container.decodeIfPresent(Date.self, forKey: .endDate)
        (startDate, endDate) = Self.normalizedDateRange(start: startDate, end: endDate)
    }

    public static func normalizedDateRange(start: Date?, end: Date?) -> (start: Date?, end: Date?) {
        if let start, let end, end < start { return (end, start) }
        return (start, end)
    }

    public func contains(date: Date, calendar: Calendar = .current) -> Bool {
        guard startDate != nil || endDate != nil else { return false }
        let day = calendar.startOfDay(for: date)
        if let startDate, day < calendar.startOfDay(for: startDate) { return false }
        if let endDate, day > calendar.startOfDay(for: endDate) { return false }
        return true
    }

    public func hasEnded(referenceDate: Date = .now, calendar: Calendar = .current) -> Bool {
        guard let endDate else { return false }
        return calendar.startOfDay(for: referenceDate) > calendar.startOfDay(for: endDate)
    }

    public static func sortedByDefaultOrder(_ semesters: [Semester]) -> [Semester] {
        semesters.sorted(by: isOrderedBefore)
    }

    public static func isOrderedBefore(_ lhs: Semester, _ rhs: Semester) -> Bool {
        let lhsKey = sortKey(for: lhs)
        let rhsKey = sortKey(for: rhs)
        if lhsKey.year != rhsKey.year {
            return lhsKey.year < rhsKey.year
        }
        if lhsKey.term != rhsKey.term {
            return lhsKey.term < rhsKey.term
        }
        if lhsKey.startDate != rhsKey.startDate {
            return lhsKey.startDate < rhsKey.startDate
        }
        if lhsKey.endDate != rhsKey.endDate {
            return lhsKey.endDate < rhsKey.endDate
        }
        return false
    }

    public static func academicYearRange(
        from text: String,
        referenceDate: Date = .now,
        calendar: Calendar = .current
    ) -> (start: Int, end: Int) {
        let years = text.split(whereSeparator: { !$0.isNumber }).compactMap { Int($0) }
        if years.count >= 2 {
            let start = years[0]
            let end = max(start, years[1])
            return (start, end)
        }
        if let only = years.first {
            return (only, only + 1)
        }
        let year = calendar.component(.year, from: referenceDate)
        let month = calendar.component(.month, from: referenceDate)
        let start = month >= 8 ? year : year - 1
        return (start, start + 1)
    }

    public static func formatAcademicYear(start: Int, end: Int) -> String {
        "\(start)-\(max(start, end))"
    }

    private struct SortKey {
        let year: Int
        let term: Int
        let startDate: Date
        let endDate: Date
    }

    private static func sortKey(for semester: Semester) -> SortKey {
        let primaryDate = semester.startDate ?? semester.endDate
        let year: Int = {
            let parsed = parsedAcademicYearSortKey(semester.academicYear)
            if parsed < Int.max - 1 {
                return parsed
            }
            if let primaryDate {
                return Calendar.current.component(.year, from: primaryDate)
            }
            return parsed
        }()

        let explicitTerm = parsedTermSortRank(semester.name)
        let term: Int = {
            if explicitTerm != Int.max {
                return explicitTerm
            }
            if let primaryDate {
                let month = Calendar.current.component(.month, from: primaryDate)
                switch month {
                case 8...12: return 1
                case 1...5: return 2
                default: return 3
                }
            }
            return Int.max
        }()

        return SortKey(
            year: year,
            term: term,
            startDate: primaryDate ?? .distantFuture,
            endDate: semester.endDate ?? primaryDate ?? .distantFuture
        )
    }

    private static func parsedAcademicYearSortKey(_ text: String) -> Int {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return Int.max }
        let digits = trimmed.split(whereSeparator: { !$0.isNumber })
        for token in digits {
            if let value = Int(token) {
                return value
            }
        }
        return Int.max - 1
    }

    private static func parsedTermSortRank(_ name: String) -> Int {
        let lower = name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let rules: [(Int, [String])] = [
            (1, ["học kỳ 1", "hoc ky 1", "hk1", "hk 1", "kỳ 1", "ky 1", "semester 1", "term 1", "fall", "autumn"]),
            (2, ["học kỳ 2", "hoc ky 2", "hk2", "hk 2", "kỳ 2", "ky 2", "semester 2", "term 2", "spring"]),
            (3, ["học kỳ 3", "hoc ky 3", "hk3", "hk 3", "kỳ 3", "ky 3", "semester 3", "term 3", "summer", "học kỳ hè", "hoc ky he", "kỳ hè", "ky he"]),
            (4, ["học kỳ 4", "hoc ky 4", "hk4", "hk 4", "kỳ 4", "ky 4", "semester 4", "term 4", "winter"])
        ]
        for (rank, keywords) in rules {
            if keywords.contains(where: { lower.contains($0) }) {
                return rank
            }
        }
        for token in lower.split(whereSeparator: { !$0.isNumber }) {
            if let value = Int(token), (1...12).contains(value) {
                return value
            }
        }
        return Int.max
    }

    public var formattedDateRange: String? {
        formattedDateRange(for: AppLocalization.currentLanguage)
    }

    public func formattedDateRange(for language: AppLanguage) -> String? {
        let style = Date.FormatStyle(date: .numeric, time: .omitted).locale(language.locale)
        switch (startDate, endDate) {
        case let (start?, end?): return "\(start.formatted(style)) - \(end.formatted(style))"
        case let (start?, nil): return language.pick("Từ \(start.formatted(style))", "From \(start.formatted(style))")
        case let (nil, end?): return language.pick("Đến \(end.formatted(style))", "Until \(end.formatted(style))")
        case (nil, nil): return nil
        }
    }
}

// MARK: - Standard & Gamify Presets

public struct PresetComponentTemplate: Identifiable, Codable, Equatable, Sendable {
    public var id: UUID
    public var name: String
    public var weightPercent: Double

    public init(id: UUID = UUID(), name: String, weightPercent: Double) {
        self.id = id
        self.name = name
        self.weightPercent = weightPercent
    }
}

public struct StandardPreset: Codable, Equatable, Sendable {
    public var components: [PresetComponentTemplate]
    public var passingScore: Double
    public var gradeATargetScore: Double

    enum CodingKeys: String, CodingKey {
        case components
        case passingScore
        case gradeATargetScore
    }

    public init(
        components: [PresetComponentTemplate],
        passingScore: Double = 5.0,
        gradeATargetScore: Double = 8.5
    ) {
        self.components = components
        self.passingScore = passingScore
        self.gradeATargetScore = gradeATargetScore
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.components = try container.decode([PresetComponentTemplate].self, forKey: .components)
        self.passingScore = try container.decodeIfPresent(Double.self, forKey: .passingScore) ?? 5.0
        self.gradeATargetScore = try container.decodeIfPresent(Double.self, forKey: .gradeATargetScore) ?? 8.5
    }

    public static let defaultPreset = StandardPreset(
        components: [
            PresetComponentTemplate(name: "Chuyên cần", weightPercent: 10),
            PresetComponentTemplate(name: "Giữa kỳ", weightPercent: 30),
            PresetComponentTemplate(name: "Cuối kỳ", weightPercent: 60)
        ],
        passingScore: 5.0,
        gradeATargetScore: 8.5
    )

    public var totalWeight: Double {
        components.reduce(0) { $0 + $1.weightPercent }
    }

    public var isValid: Bool {
        validate() == nil
    }

    /// Kiểm tra hợp lệ: tên không rỗng, trọng số dương, tổng đúng 100% và ngưỡng qua môn trong 0..10.
    public func validate() -> String? {
        guard !components.isEmpty else {
            return "Cần ít nhất 1 đầu điểm mặc định."
        }
        for item in components {
            if item.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return "Tên đầu điểm không được để trống."
            }
            if !item.weightPercent.isFinite || item.weightPercent <= 0 {
                return "Trọng số của \"\(item.name)\" phải lớn hơn 0%."
            }
        }
        guard abs(totalWeight - 100.0) < 0.001 else {
            return "Tổng trọng số phải bằng 100% (hiện tại là \(GradeFormatter.formatScore(totalWeight))%)."
        }
        guard passingScore.isFinite && passingScore > 0 && passingScore <= 10 else {
            return "Điểm qua môn phải nằm trong khoảng 0 đến 10."
        }
        guard gradeATargetScore.isFinite && gradeATargetScore > 0 && gradeATargetScore <= 10 else {
            return "Điểm đạt A phải nằm trong khoảng 0 đến 10."
        }
        return nil
    }

    public func makeStandardComponents() -> [GradeComponent] {
        components.map { template in
            GradeComponent(
                name: template.name,
                weightPercent: template.weightPercent,
                weightPlaceholder: Self.formatWeight(template.weightPercent),
                score: nil
            )
        }
    }

    /// Preset Custom ánh xạ tên và placeholder % từ Preset Mặc định, nhưng để trống giá trị %.
    public func makeCustomComponents() -> [GradeComponent] {
        components.map { template in
            GradeComponent(
                name: template.name,
                weightPercent: nil,
                weightPlaceholder: Self.formatWeight(template.weightPercent),
                score: nil
            )
        }
    }

    public static func formatWeight(_ value: Double) -> String {
        if value.truncatingRemainder(dividingBy: 1) == 0 {
            return String(Int(value))
        }
        return String(format: "%.1f", value)
    }
}

public struct GamifyTierConfig: Identifiable, Codable, Equatable, Sendable {
    public var id: UUID
    public var title: String
    public var minXP: Double
    public var maxXP: Double? // nil = không giới hạn trên (130+)
    public var minGrade: Double
    public var maxGrade: Double
    public var colorHex: String

    public init(
        id: UUID = UUID(),
        title: String,
        minXP: Double,
        maxXP: Double?,
        minGrade: Double,
        maxGrade: Double,
        colorHex: String
    ) {
        self.id = id
        self.title = title
        self.minXP = minXP
        self.maxXP = maxXP
        self.minGrade = minGrade
        self.maxGrade = maxGrade
        self.colorHex = colorHex
    }

    public var xpRangeText: String {
        let minText = GradeFormatter.formatScore(minXP, minFractionDigits: 0, maxFractionDigits: 1)
        if let maxXP {
            let maxText = GradeFormatter.formatScore(maxXP, minFractionDigits: 0, maxFractionDigits: 1)
            return "\(minText) - \(maxText)"
        }
        return "\(minText)+"
    }

    public var gradeRangeText: String {
        if abs(minGrade - maxGrade) < 0.001 {
            return GradeFormatter.formatScore(maxGrade)
        }
        return "\(GradeFormatter.formatScore(minGrade, minFractionDigits: 1)) - \(GradeFormatter.formatScore(maxGrade, minFractionDigits: 1))"
    }

    /// Tách tên các bậc Rank mặc định thành 2 ngôn ngữ độc lập; giữ nguyên tên tùy chỉnh của người dùng.
    public func localizedTitle(for language: AppLanguage = AppLocalization.currentLanguage) -> String {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        switch trimmed.lowercased() {
        case "plastic - nhựa", "plastic", "nhựa":
            return language.pick("Nhựa", "Plastic")
        case "bronze - đồng", "bronze", "đồng":
            return language.pick("Đồng", "Bronze")
        case "gold - vàng", "gold", "vàng":
            return language.pick("Vàng", "Gold")
        case "diamond - kim cương", "diamond", "kim cương":
            return language.pick("Kim cương", "Diamond")
        case "elite - tinh anh", "elite", "tinh anh":
            return language.pick("Tinh anh", "Elite")
        case "challenger - thách đấu", "challenger", "thách đấu":
            return language.pick("Thách đấu", "Challenger")
        default:
            return title
        }
    }
}

public struct GamifyPreset: Codable, Equatable, Sendable {
    public var tiers: [GamifyTierConfig]
    public var passingXP: Double

    public init(tiers: [GamifyTierConfig], passingXP: Double = 50) {
        self.tiers = tiers
        self.passingXP = passingXP
    }

    public mutating func appendNewTier() {
        let newTierTitle = AppLocalization.pick("Bậc mới", "New Tier")
        var sorted = tiers.sorted { $0.minXP < $1.minXP }
        if var last = sorted.popLast() {
            let cap = last.maxXP ?? min(Course.maxXPValue - 1, last.minXP + 19)
            last.maxXP = cap
            sorted.append(last)
            sorted.append(GamifyTierConfig(title: newTierTitle, minXP: min(Course.maxXPValue, cap + 1),
                maxXP: nil, minGrade: min(10, last.maxGrade), maxGrade: 10, colorHex: "#6366F1"))
            tiers = sorted
        } else {
            tiers = [GamifyTierConfig(title: newTierTitle, minXP: 1, maxXP: nil,
                minGrade: 0.1, maxGrade: 10, colorHex: "#6366F1")]
        }
    }

    public static let defaultPreset = GamifyPreset(
        tiers: [
            GamifyTierConfig(
                title: "Plastic - Nhựa",
                minXP: 1,
                maxXP: 19,
                minGrade: 0.1,
                maxGrade: 1.9,
                colorHex: "#E0EEDF"
            ),
            GamifyTierConfig(
                title: "Bronze - Đồng",
                minXP: 20,
                maxXP: 39,
                minGrade: 2.0,
                maxGrade: 3.9,
                colorHex: "#B59600"
            ),
            GamifyTierConfig(
                title: "Gold - Vàng",
                minXP: 40,
                maxXP: 59,
                minGrade: 4.0,
                maxGrade: 5.9,
                colorHex: "#FFDE00"
            ),
            GamifyTierConfig(
                title: "Diamond - Kim cương",
                minXP: 60,
                maxXP: 89,
                minGrade: 6.0,
                maxGrade: 7.9,
                colorHex: "#2CF5F7"
            ),
            GamifyTierConfig(
                title: "Elite - Tinh anh",
                minXP: 90,
                maxXP: 129,
                minGrade: 8.0,
                maxGrade: 9.9,
                colorHex: "#38F942"
            ),
            GamifyTierConfig(
                title: "Challenger - Thách đấu",
                minXP: 130,
                maxXP: nil,
                minGrade: 10.0,
                maxGrade: 10.0,
                colorHex: "#EC3D30"
            )
        ],
        passingXP: 50
    )

    public var isValid: Bool {
        validate() == nil
    }

    /// Kiểm tra danh sách bậc Rank tăng dần nghiêm ngặt, không chồng chéo và ngưỡng điểm hợp lệ.
    public func validate() -> String? {
        guard !tiers.isEmpty else {
            return AppLocalization.pick("Cần ít nhất 1 bậc Rank Gamify.", "At least 1 Gamify Rank tier is required.")
        }
        guard passingXP.isFinite && passingXP > 0 else {
            return AppLocalization.pick("Ngưỡng EXP qua môn phải lớn hơn 0.", "Passing EXP threshold must be greater than 0.")
        }

        let ordered = tiers.sorted { $0.minXP < $1.minXP }
        var previousMaxXP: Double?
        var previousMaxGrade: Double?

        for (index, tier) in ordered.enumerated() {
            if tier.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return AppLocalization.pick("Tên bậc Rank không được để trống.", "Rank tier name cannot be empty.")
            }
            let tierName = tier.localizedTitle()
            if !tier.minXP.isFinite || tier.minXP < 0 || tier.minXP > Course.maxXPValue {
                return AppLocalization.pick(
                    "Min EXP của \"\(tierName)\" phải nằm trong 0 đến \(Int(Course.maxXPValue)).",
                    "Min EXP of \"\(tierName)\" must be between 0 and \(Int(Course.maxXPValue))."
                )
            }
            if let maxXP = tier.maxXP {
                if !maxXP.isFinite || maxXP < tier.minXP {
                    return AppLocalization.pick(
                        "Max EXP của \"\(tierName)\" phải lớn hơn hoặc bằng Min EXP.",
                        "Max EXP of \"\(tierName)\" must be greater than or equal to Min EXP."
                    )
                }
                if maxXP > Course.maxXPValue {
                    return AppLocalization.pick(
                        "Max EXP của \"\(tierName)\" không được vượt quá \(Int(Course.maxXPValue)).",
                        "Max EXP of \"\(tierName)\" cannot exceed \(Int(Course.maxXPValue))."
                    )
                }
            }
            if tier.maxXP == nil && index < ordered.count - 1 {
                return AppLocalization.pick(
                    "Chỉ bậc cao nhất mới được để trống Max EXP.",
                    "Only the highest tier can have an empty Max EXP."
                )
            }
            if let prevMax = previousMaxXP {
                if tier.minXP <= prevMax {
                    return AppLocalization.pick(
                        "Khoảng EXP của \"\(tierName)\" bị trùng hoặc chồng chéo với bậc trước.",
                        "EXP range of \"\(tierName)\" overlaps with the previous tier."
                    )
                }
                if tier.minXP > prevMax + 1.0001 {
                    let prevText = GradeFormatter.formatScore(prevMax, maxFractionDigits: 1)
                    let minText = GradeFormatter.formatScore(tier.minXP, maxFractionDigits: 1)
                    return AppLocalization.pick(
                        "Khoảng EXP giữa bậc trước (\(prevText)) và \"\(tierName)\" (\(minText)) không được có khoảng trống.",
                        "There cannot be a gap between the previous tier (\(prevText)) and \"\(tierName)\" (\(minText))."
                    )
                }
            }
            if index > 0, ordered[index - 1].minXP == tier.minXP {
                return AppLocalization.pick(
                    "Các bậc không được trùng Min EXP.",
                    "Tiers cannot have duplicate Min EXP."
                )
            }
            if !tier.minGrade.isFinite || !tier.maxGrade.isFinite ||
                tier.minGrade < 0 || tier.maxGrade > 10 || tier.minGrade > tier.maxGrade {
                return AppLocalization.pick(
                    "Khoảng điểm của \"\(tierName)\" phải nằm trong 0 đến 10 và Min <= Max.",
                    "Grade range of \"\(tierName)\" must be within 0 to 10 with Min <= Max."
                )
            }
            if let prevGrade = previousMaxGrade, tier.minGrade < prevGrade {
                return AppLocalization.pick(
                    "Điểm tối thiểu của \"\(tierName)\" phải lớn hơn hoặc bằng điểm tối đa bậc trước.",
                    "Min grade of \"\(tierName)\" must be greater than or equal to the previous tier's max grade."
                )
            }
            previousMaxXP = tier.maxXP
            previousMaxGrade = tier.maxGrade
        }
        return nil
    }
}

// MARK: - AppData Root

public struct AppData: Codable, Equatable, Sendable {
    public var semesters: [Semester]
    public var standardPreset: StandardPreset
    public var gamifyPreset: GamifyPreset
    public var studentProfile: StudentProfile
    public var shiftSchedules: [DepartmentShiftTrack]
    public var calendarEvents: [CalendarAllDayEvent]

    private enum CodingKeys: String, CodingKey {
        case semesters, standardPreset, gamifyPreset, studentProfile, shiftSchedules, calendarEvents
    }

    public init(
        semesters: [Semester] = [],
        standardPreset: StandardPreset = .defaultPreset,
        gamifyPreset: GamifyPreset = .defaultPreset,
        studentProfile: StudentProfile = StudentProfile(),
        shiftSchedules: [DepartmentShiftTrack] = DepartmentShiftTrack.defaultTracks,
        calendarEvents: [CalendarAllDayEvent] = []
    ) {
        self.semesters = semesters
        self.standardPreset = standardPreset
        self.gamifyPreset = gamifyPreset
        self.studentProfile = studentProfile
        self.shiftSchedules = shiftSchedules.isEmpty ? DepartmentShiftTrack.defaultTracks : shiftSchedules
        self.calendarEvents = calendarEvents
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        semesters = try container.decodeIfPresent([Semester].self, forKey: .semesters) ?? []
        standardPreset = try container.decodeIfPresent(StandardPreset.self, forKey: .standardPreset) ?? .defaultPreset
        gamifyPreset = try container.decodeIfPresent(GamifyPreset.self, forKey: .gamifyPreset) ?? .defaultPreset
        studentProfile = try container.decodeIfPresent(StudentProfile.self, forKey: .studentProfile) ?? StudentProfile()
        let decodedTracks = try container.decodeIfPresent([DepartmentShiftTrack].self, forKey: .shiftSchedules) ?? []
        shiftSchedules = decodedTracks.isEmpty ? DepartmentShiftTrack.defaultTracks : decodedTracks
        calendarEvents = try container.decodeIfPresent([CalendarAllDayEvent].self, forKey: .calendarEvents) ?? []
    }
}

// MARK: - Grade Formatting & Letter Conversion

public enum GradeFormatter {
    /// Làm tròn đến chữ số thập phân thứ nhất theo quy tắc nửa lên (< 0.05 xuống, >= 0.05 lên).
    public static func roundToTenth(_ value: Double) -> Double {
        guard value.isFinite else { return 0 }
        if value >= 0 {
            return floor(value * 10.0 + 0.5 + 1e-9) / 10.0
        } else {
            return -floor(-value * 10.0 + 0.5 + 1e-9) / 10.0
        }
    }

    public static func formatScore(
        _ value: Double,
        minFractionDigits: Int = 0,
        maxFractionDigits: Int = 2,
        locale: Locale = AppLocalization.currentLanguage.locale
    ) -> String {
        value.formatted(.number.locale(locale)
            .grouping(.never)
            .precision(.fractionLength(minFractionDigits...maxFractionDigits)))
    }

    /// Hỗ trợ phân tích số thập phân dùng cả dấu '.' và dấu ',' khi người dùng gõ.
    public static func parseNumber(_ text: String) -> Double? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let normalized = trimmed.replacingOccurrences(of: ",", with: ".")
        guard let value = Double(normalized), value.isFinite else { return nil }
        return value
    }

    /// Rút gọn tên đầu điểm hiển thị gọn trên Sidebar (vd: "Chuyên cần" -> "CC", "Thực hành 1" -> "TH1").
    public static func shortComponentLabel(_ name: String) -> String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return AppLocalization.pick("ĐĐ", "Comp") }
        if trimmed.count <= 4 {
            return trimmed
        }
        let words = trimmed.split(whereSeparator: { $0.isWhitespace })
        if words.count == 1 {
            return String(trimmed.prefix(4))
        }
        var result = ""
        for word in words {
            if let first = word.first {
                if first.isNumber {
                    result.append(contentsOf: word)
                } else {
                    let upper = String(first).uppercased(with: AppLocalization.currentLanguage.locale)
                    result.append(upper)
                }
            }
            if result.count >= 5 { break }
        }
        return result.isEmpty ? String(trimmed.prefix(4)) : String(result.prefix(5))
    }
}

public struct LetterGradeResult: Equatable, Sendable {
    public let letter: String
    public let gpa4: Double
    public let isPassing: Bool

    public init(letter: String, gpa4: Double? = nil, isPassing: Bool) {
        self.letter = letter
        self.gpa4 = gpa4 ?? Self.defaultGPA4(forLetter: letter)
        self.isPassing = isPassing
    }

    public var displayText: String {
        let gpaText = GradeFormatter.formatScore(gpa4, minFractionDigits: 1, maxFractionDigits: 1)
        return AppLocalization.pick(
            "Xếp loại: \(letter) (\(gpaText)/4, \(isPassing ? "Đạt" : "Không đạt"))",
            "Grade: \(letter) (\(gpaText)/4, \(isPassing ? "Pass" : "Fail"))"
        )
    }

    /// Màu chuyển dần theo nhóm: Đỏ (F, D) -> Vàng (D+, C, C+, B) -> Xanh (B+, A, A+).
    public var colorHex: String {
        switch letter {
        case "A+": return "#10B981"
        case "A":  return "#22C55E"
        case "B+": return "#4ADE80"
        case "B":  return "#84CC16"
        case "C+": return "#C4C914"
        case "C":  return "#EAB308"
        case "D+": return "#F59E0B"
        case "D":  return "#F95E2B"
        default:   return "#EF4444"
        }
    }

    public static func defaultGPA4(forLetter letter: String) -> Double {
        switch letter {
        case "A+": return 4.0
        case "A": return 3.7
        case "B+": return 3.5
        case "B": return 3.0
        case "C+": return 2.5
        case "C": return 2.0
        case "D+": return 1.5
        case "D": return 1.0
        default: return 0.0
        }
    }

    public static func from(score rawScore: Double) -> LetterGradeResult {
        let score = GradeFormatter.roundToTenth(rawScore)
        switch score {
        case 9.0...:
            return LetterGradeResult(letter: "A+", gpa4: 4.0, isPassing: true)
        case 8.5...:
            return LetterGradeResult(letter: "A", gpa4: 3.7, isPassing: true)
        case 8.0...:
            return LetterGradeResult(letter: "B+", gpa4: 3.5, isPassing: true)
        case 7.0...:
            return LetterGradeResult(letter: "B", gpa4: 3.0, isPassing: true)
        case 6.0...:
            return LetterGradeResult(letter: "C+", gpa4: 2.5, isPassing: true)
        case 5.5...:
            return LetterGradeResult(letter: "C", gpa4: 2.0, isPassing: true)
        case 5.0...:
            return LetterGradeResult(letter: "D+", gpa4: 1.5, isPassing: true)
        case 4.0...:
            return LetterGradeResult(letter: "D", gpa4: 1.0, isPassing: false)
        default:
            return LetterGradeResult(letter: "F", gpa4: 0.0, isPassing: false)
        }
    }
}
