import Foundation

public struct StudentProfile: Codable, Equatable, Sendable {
    public var fullName: String
    public var studentID: String
    public var className: String
    public var defaultDepartmentTrackID: String?
    public var updatedAt: Date?

    public init(
        fullName: String = "",
        studentID: String = "",
        className: String = "",
        defaultDepartmentTrackID: String? = nil,
        updatedAt: Date? = nil
    ) {
        self.fullName = fullName
        self.studentID = studentID
        self.className = className
        self.defaultDepartmentTrackID = defaultDepartmentTrackID
        self.updatedAt = updatedAt
    }

    private enum CodingKeys: String, CodingKey {
        case fullName, studentID, className, defaultDepartmentTrackID, updatedAt
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        fullName = try container.decodeIfPresent(String.self, forKey: .fullName) ?? ""
        studentID = try container.decodeIfPresent(String.self, forKey: .studentID) ?? ""
        className = try container.decodeIfPresent(String.self, forKey: .className) ?? ""
        defaultDepartmentTrackID = try container.decodeIfPresent(String.self, forKey: .defaultDepartmentTrackID)
        updatedAt = try container.decodeIfPresent(Date.self, forKey: .updatedAt)
    }

    public var isEmpty: Bool {
        fullName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        studentID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        className.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        (defaultDepartmentTrackID?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
    }

    public var subtitleLine: String? {
        let parts = [
            studentID.trimmingCharacters(in: .whitespacesAndNewlines),
            className.trimmingCharacters(in: .whitespacesAndNewlines)
        ].filter { !$0.isEmpty }
        return parts.isEmpty ? nil : parts.joined(separator: ", ")
    }
}

public struct ShiftSlotTime: Identifiable, Codable, Equatable, Sendable {
    public var id: String
    public var shiftNumber: Int
    public var label: String
    public var startHour: Int
    public var startMinute: Int
    public var endHour: Int
    public var endMinute: Int

    public init(
        id: String? = nil,
        shiftNumber: Int,
        label: String? = nil,
        startHour: Int,
        startMinute: Int,
        endHour: Int,
        endMinute: Int
    ) {
        let clampedNumber = max(1, min(12, shiftNumber))
        self.id = id ?? "shift-\(clampedNumber)"
        self.shiftNumber = clampedNumber
        self.label = label ?? "Ca \(clampedNumber)"
        self.startHour = max(0, min(23, startHour))
        self.startMinute = max(0, min(59, startMinute))
        self.endHour = max(0, min(23, endHour))
        self.endMinute = max(0, min(59, endMinute))
    }

    private enum CodingKeys: String, CodingKey {
        case id, shiftNumber, label, startHour, startMinute, endHour, endMinute
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let decodedNumber = try container.decodeIfPresent(Int.self, forKey: .shiftNumber) ?? 1
        let clampedNumber = max(1, min(12, decodedNumber))
        id = try container.decodeIfPresent(String.self, forKey: .id) ?? "shift-\(clampedNumber)"
        shiftNumber = clampedNumber
        label = try container.decodeIfPresent(String.self, forKey: .label) ?? "Ca \(clampedNumber)"
        startHour = max(0, min(23, try container.decodeIfPresent(Int.self, forKey: .startHour) ?? 7))
        startMinute = max(0, min(59, try container.decodeIfPresent(Int.self, forKey: .startMinute) ?? 0))
        endHour = max(0, min(23, try container.decodeIfPresent(Int.self, forKey: .endHour) ?? 9))
        endMinute = max(0, min(59, try container.decodeIfPresent(Int.self, forKey: .endMinute) ?? 0))
    }

    public var startTotalMinutes: Int { startHour * 60 + startMinute }
    public var endTotalMinutes: Int { endHour * 60 + endMinute }

    public var formattedRange: String {
        String(format: "%02d:%02d – %02d:%02d", startHour, startMinute, endHour, endMinute)
    }

    public var compactRange: String {
        String(format: "%02d:%02d-%02d:%02d", startHour, startMinute, endHour, endMinute)
    }
}

public struct DepartmentShiftTrack: Identifiable, Codable, Equatable, Sendable {
    public var id: String
    public var name: String
    public var slots: [ShiftSlotTime]

    public init(id: String, name: String, slots: [ShiftSlotTime]) {
        self.id = id
        self.name = name
        self.slots = slots.sorted { $0.shiftNumber < $1.shiftNumber }
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, slots
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        name = try container.decodeIfPresent(String.self, forKey: .name) ?? id
        let decodedSlots = try container.decodeIfPresent([ShiftSlotTime].self, forKey: .slots) ?? []
        slots = decodedSlots.sorted { $0.shiftNumber < $1.shiftNumber }
    }

    public static let standard2ID = "standard-2"
    public static let standard25ID = "standard-2.5"
    public static let fit25ID = "fit-2.5"
    public static let gdtcQP2ID = "gdtc-qp-2"

    /// Bảng thời gian biểu Ca 1 đến Ca 7 theo 4 hệ đào tạo tại HANU.
    public static let defaultTracks: [DepartmentShiftTrack] = [
        DepartmentShiftTrack(
            id: fit25ID,
            name: "FIT (2,5)",
            slots: [
                ShiftSlotTime(shiftNumber: 2, startHour: 7, startMinute: 10, endHour: 9, endMinute: 15),
                ShiftSlotTime(shiftNumber: 3, startHour: 9, startMinute: 30, endHour: 11, endMinute: 35),
                ShiftSlotTime(shiftNumber: 4, startHour: 12, startMinute: 20, endHour: 14, endMinute: 25),
                ShiftSlotTime(shiftNumber: 5, startHour: 14, startMinute: 40, endHour: 16, endMinute: 45),
                ShiftSlotTime(shiftNumber: 6, startHour: 16, startMinute: 40, endHour: 18, endMinute: 45),
                ShiftSlotTime(shiftNumber: 7, startHour: 18, startMinute: 55, endHour: 21, endMinute: 0)
            ]
        ),
        DepartmentShiftTrack(
            id: standard2ID,
            name: "Tiêu Chuẩn (2)",
            slots: [
                ShiftSlotTime(shiftNumber: 1, startHour: 5, startMinute: 30, endHour: 7, endMinute: 10),
                ShiftSlotTime(shiftNumber: 2, startHour: 7, startMinute: 35, endHour: 9, endMinute: 15),
                ShiftSlotTime(shiftNumber: 3, startHour: 9, startMinute: 30, endHour: 11, endMinute: 10),
                ShiftSlotTime(shiftNumber: 4, startHour: 12, startMinute: 45, endHour: 14, endMinute: 25),
                ShiftSlotTime(shiftNumber: 5, startHour: 14, startMinute: 40, endHour: 16, endMinute: 20),
                ShiftSlotTime(shiftNumber: 6, startHour: 17, startMinute: 35, endHour: 19, endMinute: 15),
                ShiftSlotTime(shiftNumber: 7, startHour: 19, startMinute: 30, endHour: 21, endMinute: 10)
            ]
        ),
        DepartmentShiftTrack(
            id: standard25ID,
            name: "Tiêu Chuẩn (2,5)",
            slots: [
                ShiftSlotTime(shiftNumber: 1, startHour: 5, startMinute: 30, endHour: 7, endMinute: 10),
                ShiftSlotTime(shiftNumber: 2, startHour: 7, startMinute: 10, endHour: 9, endMinute: 15),
                ShiftSlotTime(shiftNumber: 3, startHour: 9, startMinute: 30, endHour: 11, endMinute: 35),
                ShiftSlotTime(shiftNumber: 4, startHour: 12, startMinute: 20, endHour: 14, endMinute: 25),
                ShiftSlotTime(shiftNumber: 5, startHour: 14, startMinute: 40, endHour: 16, endMinute: 45),
                ShiftSlotTime(shiftNumber: 6, startHour: 17, startMinute: 10, endHour: 19, endMinute: 15),
                ShiftSlotTime(shiftNumber: 7, startHour: 19, startMinute: 30, endHour: 21, endMinute: 35)
            ]
        ),
        DepartmentShiftTrack(
            id: gdtcQP2ID,
            name: "GDTC - QP (2)",
            slots: [
                ShiftSlotTime(shiftNumber: 1, startHour: 5, startMinute: 30, endHour: 7, endMinute: 10),
                ShiftSlotTime(shiftNumber: 2, startHour: 7, startMinute: 20, endHour: 9, endMinute: 0),
                ShiftSlotTime(shiftNumber: 3, startHour: 9, startMinute: 10, endHour: 10, endMinute: 50),
                ShiftSlotTime(shiftNumber: 4, startHour: 13, startMinute: 10, endHour: 14, endMinute: 40),
                ShiftSlotTime(shiftNumber: 5, startHour: 14, startMinute: 50, endHour: 16, endMinute: 20),
                ShiftSlotTime(shiftNumber: 6, startHour: 16, startMinute: 30, endHour: 18, endMinute: 20)
            ]
        )
    ]

    public func slot(for number: Int) -> ShiftSlotTime? {
        slots.first { $0.shiftNumber == number }
    }

    public static func matchingTrackID(for rawDepartment: String, in tracks: [DepartmentShiftTrack] = defaultTracks) -> String? {
        let normalized = rawDepartment
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "đ", with: "d")
            .replacingOccurrences(of: "Đ", with: "d")
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "vi_VN"))
        guard !normalized.isEmpty else { return nil }

        if let exact = tracks.first(where: {
            $0.id.caseInsensitiveCompare(rawDepartment.trimmingCharacters(in: .whitespacesAndNewlines)) == .orderedSame ||
            $0.name.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "vi_VN")) == normalized
        }) {
            return exact.id
        }

        if normalized.contains("fit") || normalized.contains("cntt") {
            return tracks.first(where: { $0.id == fit25ID })?.id ?? tracks.first?.id
        }
        if normalized.contains("gdtc") || normalized.contains("gdqp") || normalized.contains("the chat") || normalized.contains("quoc phong") || normalized.contains("qp") {
            return tracks.first(where: { $0.id == gdtcQP2ID })?.id ?? tracks.first?.id
        }
        if normalized.contains("2,5") || normalized.contains("2.5") {
            return tracks.first(where: { $0.id == standard25ID })?.id ?? tracks.first?.id
        }
        if normalized.contains("tieu chuan") || normalized.contains("standard") || normalized.contains("gdct") || normalized.contains("ly luan") {
            return tracks.first(where: { $0.id == standard2ID })?.id ?? tracks.first?.id
        }
        return nil
    }
}

public enum AcademicEventKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case lecture
    case tutorial
    case deadline
    case exam

    public var id: String { rawValue }

    public var isAttendanceTracked: Bool {
        self == .lecture || self == .tutorial
    }

    public var sfSymbol: String {
        switch self {
        case .lecture: return "book"
        case .tutorial: return "laptopcomputer"
        case .deadline: return "flag.fill"
        case .exam: return "doc.text.fill"
        }
    }

    public func localizedTitle(for language: AppLanguage = AppLocalization.currentLanguage) -> String {
        switch self {
        case .lecture: return language.pick("Lí thuyết", "Lecture")
        case .tutorial: return language.pick("Thực hành", "Tutorial")
        case .deadline: return "Deadline"
        case .exam: return language.pick("Thi", "Exam")
        }
    }
}

public enum AttendanceStatus: String, Codable, CaseIterable, Identifiable, Sendable {
    case unmarked
    case present
    case late
    case excusedAbsent
    case unexcusedAbsent

    public var id: String { rawValue }

    public var sfSymbol: String {
        switch self {
        case .unmarked: return "circle.dashed"
        case .present: return "checkmark.circle.fill"
        case .late: return "clock.fill"
        case .excusedAbsent: return "envelope.open.fill"
        case .unexcusedAbsent: return "xmark.circle.fill"
        }
    }

    public func localizedTitle(for language: AppLanguage = AppLocalization.currentLanguage) -> String {
        switch self {
        case .unmarked: return language.pick("Chưa điểm danh", "Unmarked")
        case .present: return language.pick("Có mặt", "Present")
        case .late: return language.pick("Muộn", "Late")
        case .excusedAbsent: return language.pick("Vắng có phép", "Excused")
        case .unexcusedAbsent: return language.pick("Vắng không phép", "Unexcused")
        }
    }

    public func shortLabel(for language: AppLanguage = AppLocalization.currentLanguage) -> String {
        switch self {
        case .unmarked: return language.pick("Chưa ĐD", "Unmarked")
        case .present: return language.pick("Có mặt", "Present")
        case .late: return language.pick("Muộn", "Late")
        case .excusedAbsent: return language.pick("Vắng CP", "Excused")
        case .unexcusedAbsent: return language.pick("Vắng KP", "Absent")
        }
    }
}

public enum SubmissionStatus: String, Codable, CaseIterable, Identifiable, Sendable {
    case pending
    case submitted
    case submittedLate

    public var id: String { rawValue }

    public var sfSymbol: String {
        switch self {
        case .pending: return "circle"
        case .submitted: return "checkmark.circle.fill"
        case .submittedLate: return "clock.badge.checkmark"
        }
    }

    public func localizedTitle(for language: AppLanguage = AppLocalization.currentLanguage) -> String {
        switch self {
        case .pending: return language.pick("Chưa nộp", "Pending")
        case .submitted: return language.pick("Đã nộp", "Submitted")
        case .submittedLate: return language.pick("Nộp muộn", "Submitted Late")
        }
    }
}

public enum SubmissionPlatform: String, Codable, CaseIterable, Identifiable, Sendable {
    case lms
    case googleDrive
    case inPerson
    case other

    public var id: String { rawValue }

    public func localizedTitle(for language: AppLanguage = AppLocalization.currentLanguage) -> String {
        switch self {
        case .lms: return "LMS"
        case .googleDrive: return "Google Drive"
        case .inPerson: return language.pick("Nộp trực tiếp", "In Person")
        case .other: return language.pick("Khác", "Other")
        }
    }
}

public enum ExamStatus: String, Codable, CaseIterable, Identifiable, Sendable {
    case upcoming
    case completed
    case absent

    public var id: String { rawValue }

    public var sfSymbol: String {
        switch self {
        case .upcoming: return "calendar.badge.clock"
        case .completed: return "checkmark.seal.fill"
        case .absent: return "xmark.seal.fill"
        }
    }

    public func localizedTitle(for language: AppLanguage = AppLocalization.currentLanguage) -> String {
        switch self {
        case .upcoming: return language.pick("Sắp thi", "Upcoming")
        case .completed: return language.pick("Đã thi", "Completed")
        case .absent: return language.pick("Vắng thi", "Absent")
        }
    }
}

public struct EventChecklistItem: Identifiable, Codable, Equatable, Sendable {
    public var id: UUID
    public var title: String
    public var isCompleted: Bool
    public var updatedAt: Date?

    public init(
        id: UUID = UUID(),
        title: String,
        isCompleted: Bool = false,
        updatedAt: Date? = nil
    ) {
        self.id = id
        self.title = title
        self.isCompleted = isCompleted
        self.updatedAt = updatedAt
    }

    private enum CodingKeys: String, CodingKey {
        case id, title, isCompleted, updatedAt
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        title = try container.decodeIfPresent(String.self, forKey: .title) ?? ""
        isCompleted = try container.decodeIfPresent(Bool.self, forKey: .isCompleted) ?? false
        updatedAt = try container.decodeIfPresent(Date.self, forKey: .updatedAt)
    }
}

public struct AcademicEvent: Identifiable, Codable, Equatable, Sendable {
    public var id: UUID
    public var title: String
    public var kind: AcademicEventKind
    public var startDate: Date
    public var endDate: Date?
    public var roomOverride: String
    public var shiftOverride: String
    public var attendanceStatus: AttendanceStatus
    public var exemptFromAttendancePenalty: Bool
    public var submissionStatus: SubmissionStatus
    public var submissionPlatform: SubmissionPlatform?
    public var examStatus: ExamStatus
    public var externalLink: String
    public var checklist: [EventChecklistItem]
    public var notes: String
    public var occurrenceKey: String?
    public var isManuallyEdited: Bool
    public var updatedAt: Date?

    public init(
        id: UUID = UUID(),
        title: String,
        kind: AcademicEventKind,
        startDate: Date,
        endDate: Date? = nil,
        roomOverride: String = "",
        shiftOverride: String = "",
        attendanceStatus: AttendanceStatus = .unmarked,
        exemptFromAttendancePenalty: Bool = false,
        submissionStatus: SubmissionStatus = .pending,
        submissionPlatform: SubmissionPlatform? = nil,
        examStatus: ExamStatus = .upcoming,
        externalLink: String = "",
        checklist: [EventChecklistItem] = [],
        notes: String = "",
        occurrenceKey: String? = nil,
        isManuallyEdited: Bool = false,
        updatedAt: Date? = nil
    ) {
        self.id = id
        self.title = title
        self.kind = kind
        self.startDate = startDate
        self.endDate = endDate.map { max($0, startDate) }
        self.roomOverride = roomOverride
        self.shiftOverride = shiftOverride
        self.attendanceStatus = attendanceStatus
        self.exemptFromAttendancePenalty = exemptFromAttendancePenalty
        self.submissionStatus = submissionStatus
        self.submissionPlatform = submissionPlatform
        self.examStatus = examStatus
        self.externalLink = externalLink
        self.checklist = checklist
        self.notes = notes
        self.occurrenceKey = occurrenceKey
        self.isManuallyEdited = isManuallyEdited
        self.updatedAt = updatedAt
    }

    private enum CodingKeys: String, CodingKey {
        case id, title, kind, startDate, endDate, roomOverride, shiftOverride
        case attendanceStatus, exemptFromAttendancePenalty, submissionStatus, submissionPlatform, examStatus
        case externalLink, checklist, notes, occurrenceKey, isManuallyEdited, updatedAt
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        title = try container.decodeIfPresent(String.self, forKey: .title) ?? ""
        kind = try container.decodeIfPresent(AcademicEventKind.self, forKey: .kind) ?? .lecture
        let decodedStart = try container.decode(Date.self, forKey: .startDate)
        startDate = decodedStart
        let decodedEnd = try container.decodeIfPresent(Date.self, forKey: .endDate)
        endDate = decodedEnd.map { max($0, decodedStart) }
        roomOverride = try container.decodeIfPresent(String.self, forKey: .roomOverride) ?? ""
        shiftOverride = try container.decodeIfPresent(String.self, forKey: .shiftOverride) ?? ""
        attendanceStatus = try container.decodeIfPresent(AttendanceStatus.self, forKey: .attendanceStatus) ?? .unmarked
        exemptFromAttendancePenalty = try container.decodeIfPresent(Bool.self, forKey: .exemptFromAttendancePenalty) ?? false
        submissionStatus = try container.decodeIfPresent(SubmissionStatus.self, forKey: .submissionStatus) ?? .pending
        submissionPlatform = try container.decodeIfPresent(SubmissionPlatform.self, forKey: .submissionPlatform)
        examStatus = try container.decodeIfPresent(ExamStatus.self, forKey: .examStatus) ?? .upcoming
        externalLink = try container.decodeIfPresent(String.self, forKey: .externalLink) ?? ""
        checklist = try container.decodeIfPresent([EventChecklistItem].self, forKey: .checklist) ?? []
        notes = try container.decodeIfPresent(String.self, forKey: .notes) ?? ""
        occurrenceKey = try container.decodeIfPresent(String.self, forKey: .occurrenceKey)
        isManuallyEdited = try container.decodeIfPresent(Bool.self, forKey: .isManuallyEdited) ?? false
        updatedAt = try container.decodeIfPresent(Date.self, forKey: .updatedAt)
    }

    public var effectiveEndDate: Date {
        if let endDate {
            return max(endDate, startDate)
        }
        return startDate
    }

    public func isOverdue(at referenceDate: Date = .now) -> Bool {
        kind == .deadline && submissionStatus == .pending && referenceDate > effectiveEndDate
    }

    public func needsAttention(at referenceDate: Date = .now) -> Bool {
        switch kind {
        case .lecture, .tutorial:
            return attendanceStatus == .unmarked && referenceDate > effectiveEndDate
        case .deadline:
            return isOverdue(at: referenceDate)
        case .exam:
            return examStatus == .upcoming && referenceDate > effectiveEndDate
        }
    }

    public var checklistProgress: (completed: Int, total: Int) {
        (checklist.filter(\.isCompleted).count, checklist.count)
    }

    public func localizedStatusLabel(
        at referenceDate: Date = .now,
        language: AppLanguage = AppLocalization.currentLanguage
    ) -> String {
        switch kind {
        case .lecture, .tutorial:
            if attendanceStatus == .excusedAbsent || attendanceStatus == .unexcusedAbsent {
                return attendanceStatus.shortLabel(for: language)
            }
            return attendanceStatus.localizedTitle(for: language)
        case .deadline:
            if isOverdue(at: referenceDate) {
                return language.pick("Quá hạn", "Overdue")
            }
            return submissionStatus.localizedTitle(for: language)
        case .exam:
            return examStatus.localizedTitle(for: language)
        }
    }
}

public enum CourseResourceCategory: String, Codable, CaseIterable, Identifiable, Sendable {
    case lms
    case drive
    case slides
    case syllabus
    case other

    public var id: String { rawValue }

    public var sfSymbol: String {
        switch self {
        case .lms: return "globe.and.book"
        case .drive: return "externaldrive.badge.icloud"
        case .slides: return "rectangle.stack"
        case .syllabus: return "doc.text"
        case .other: return "link"
        }
    }

    public func localizedTitle(for language: AppLanguage = AppLocalization.currentLanguage) -> String {
        switch self {
        case .lms: return "LMS"
        case .drive: return "Google Drive"
        case .slides: return language.pick("Slide / Tài liệu", "Slides / Docs")
        case .syllabus: return language.pick("Đề cương", "Syllabus")
        case .other: return language.pick("Liên kết khác", "Other Link")
        }
    }
}

public struct CalendarAllDayEvent: Identifiable, Codable, Equatable, Sendable {
    public static let defaultHolidayColorHex = "#F59E0B"
    public static let defaultEventColorHex = "#0EA5E9"

    public static let presetColors: [(nameVI: String, nameEN: String, hex: String)] = [
        ("Xanh dương", "Blue", "#0EA5E9"),
        ("Vàng cam", "Amber", "#F59E0B"),
        ("Đỏ san hô", "Coral", "#EF4444"),
        ("Xanh lá", "Green", "#10B981"),
        ("Tím", "Purple", "#8B5CF6"),
        ("Xám", "Slate", "#64748B")
    ]

    public var id: UUID
    public var title: String
    public var startDate: Date
    public var endDate: Date
    public var colorHex: String
    public var isHoliday: Bool
    public var notes: String
    public var updatedAt: Date?

    public init(
        id: UUID = UUID(),
        title: String,
        startDate: Date,
        endDate: Date? = nil,
        colorHex: String? = nil,
        isHoliday: Bool = false,
        notes: String = "",
        updatedAt: Date? = nil,
        calendar: Calendar = StudentDashboardEngine.hanuCalendar
    ) {
        let normalizedStart = calendar.startOfDay(for: startDate)
        let normalizedEnd = calendar.startOfDay(for: endDate ?? startDate)
        self.id = id
        self.title = title
        self.startDate = normalizedStart
        self.endDate = max(normalizedStart, normalizedEnd)
        self.isHoliday = isHoliday
        self.colorHex = colorHex ?? (isHoliday ? Self.defaultHolidayColorHex : Self.defaultEventColorHex)
        self.notes = notes
        self.updatedAt = updatedAt
    }

    private enum CodingKeys: String, CodingKey {
        case id, title, startDate, endDate, colorHex, isHoliday, notes, updatedAt
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        title = try container.decodeIfPresent(String.self, forKey: .title) ?? ""
        let rawStart = try container.decodeIfPresent(Date.self, forKey: .startDate) ?? Date()
        let rawEnd = try container.decodeIfPresent(Date.self, forKey: .endDate) ?? rawStart
        let cal = StudentDashboardEngine.hanuCalendar
        startDate = cal.startOfDay(for: rawStart)
        endDate = max(startDate, cal.startOfDay(for: rawEnd))
        isHoliday = try container.decodeIfPresent(Bool.self, forKey: .isHoliday) ?? false
        colorHex = try container.decodeIfPresent(String.self, forKey: .colorHex)
            ?? (isHoliday ? Self.defaultHolidayColorHex : Self.defaultEventColorHex)
        notes = try container.decodeIfPresent(String.self, forKey: .notes) ?? ""
        updatedAt = try container.decodeIfPresent(Date.self, forKey: .updatedAt)
    }

    public func contains(
        day: Date,
        calendar: Calendar = StudentDashboardEngine.hanuCalendar
    ) -> Bool {
        let target = calendar.startOfDay(for: day)
        let start = calendar.startOfDay(for: startDate)
        let end = max(start, calendar.startOfDay(for: endDate))
        return target >= start && target <= end
    }

    public func overlaps(
        startDay: Date,
        endDayInclusive: Date,
        calendar: Calendar = StudentDashboardEngine.hanuCalendar
    ) -> Bool {
        let rangeStart = calendar.startOfDay(for: startDay)
        let rangeEnd = max(rangeStart, calendar.startOfDay(for: endDayInclusive))
        let start = calendar.startOfDay(for: startDate)
        let end = max(start, calendar.startOfDay(for: endDate))
        return start <= rangeEnd && end >= rangeStart
    }
}

public struct CourseResourceLink: Identifiable, Codable, Equatable, Sendable {
    public var id: UUID
    public var title: String
    public var urlString: String
    public var category: CourseResourceCategory
    public var updatedAt: Date?

    public init(
        id: UUID = UUID(),
        title: String,
        urlString: String,
        category: CourseResourceCategory = .other,
        updatedAt: Date? = nil
    ) {
        self.id = id
        self.title = title
        self.urlString = urlString
        self.category = category
        self.updatedAt = updatedAt
    }

    public static func detectedBrandSymbol(for urlString: String) -> String? {
        let trimmed = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let normalized = trimmed.contains("://") ? trimmed : "https://\(trimmed)"
        guard let host = URLComponents(string: normalized)?.host?.lowercased(), !host.isEmpty else {
            return nil
        }

        let rules: [(domains: [String], symbol: String)] = [
            (["github.com"], "logo.github"),
            (["gitlab.com"], "logo.gitlab"),
            (["figma.com"], "logo.figma"),
            (["discord.gg", "discord.com"], "logo.discord"),
            (["slack.com"], "logo.slack"),
            (["youtube.com", "youtu.be"], "logo.youtube"),
            (["chatgpt.com", "openai.com"], "logo.openai"),
            (["claude.ai"], "logo.claude"),
            (["notion.so", "notion.site"], "logo.notion")
        ]

        for rule in rules {
            if rule.domains.contains(where: { host == $0 || host.hasSuffix(".\($0)") }) {
                return rule.symbol
            }
        }
        return nil
    }

    public static func resolvedSymbolName(for urlString: String, category: CourseResourceCategory) -> String {
        detectedBrandSymbol(for: urlString) ?? category.sfSymbol
    }

    public var resolvedSymbolName: String {
        Self.resolvedSymbolName(for: urlString, category: category)
    }

    private enum CodingKeys: String, CodingKey {
        case id, title, urlString, category, updatedAt
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        title = try container.decodeIfPresent(String.self, forKey: .title) ?? ""
        urlString = try container.decodeIfPresent(String.self, forKey: .urlString) ?? ""
        category = try container.decodeIfPresent(CourseResourceCategory.self, forKey: .category) ?? .other
        updatedAt = try container.decodeIfPresent(Date.self, forKey: .updatedAt)
    }
}

public struct CourseTeammate: Identifiable, Codable, Equatable, Sendable {
    public var id: UUID
    public var name: String
    public var studentID: String
    public var role: String
    public var contact: String
    public var updatedAt: Date?

    public init(
        id: UUID = UUID(),
        name: String,
        studentID: String = "",
        role: String = "",
        contact: String = "",
        updatedAt: Date? = nil
    ) {
        self.id = id
        self.name = name
        self.studentID = studentID
        self.role = role
        self.contact = contact
        self.updatedAt = updatedAt
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, studentID, role, contact, updatedAt
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        name = try container.decodeIfPresent(String.self, forKey: .name) ?? ""
        studentID = try container.decodeIfPresent(String.self, forKey: .studentID) ?? ""
        role = try container.decodeIfPresent(String.self, forKey: .role) ?? ""
        contact = try container.decodeIfPresent(String.self, forKey: .contact) ?? ""
        updatedAt = try container.decodeIfPresent(Date.self, forKey: .updatedAt)
    }
}

public struct CourseNotebook: Codable, Equatable, Sendable {
    public var enrollmentKey: String
    public var teamName: String
    public var links: [CourseResourceLink]
    public var teammates: [CourseTeammate]
    public var notes: String
    public var updatedAt: Date?

    public init(
        enrollmentKey: String = "",
        teamName: String = "",
        links: [CourseResourceLink] = [],
        teammates: [CourseTeammate] = [],
        notes: String = "",
        updatedAt: Date? = nil
    ) {
        self.enrollmentKey = enrollmentKey
        self.teamName = teamName
        self.links = links
        self.teammates = teammates
        self.notes = notes
        self.updatedAt = updatedAt
    }

    private enum CodingKeys: String, CodingKey {
        case enrollmentKey, teamName, links, teammates, notes, updatedAt
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        enrollmentKey = try container.decodeIfPresent(String.self, forKey: .enrollmentKey) ?? ""
        teamName = try container.decodeIfPresent(String.self, forKey: .teamName) ?? ""
        links = try container.decodeIfPresent([CourseResourceLink].self, forKey: .links) ?? []
        teammates = try container.decodeIfPresent([CourseTeammate].self, forKey: .teammates) ?? []
        notes = try container.decodeIfPresent(String.self, forKey: .notes) ?? ""
        updatedAt = try container.decodeIfPresent(Date.self, forKey: .updatedAt)
    }

    public var isEmpty: Bool {
        enrollmentKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        teamName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        links.isEmpty &&
        teammates.isEmpty &&
        notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

public enum ScheduleWeekday: Int, CaseIterable, Identifiable, Sendable {
    case monday = 2
    case tuesday = 3
    case wednesday = 4
    case thursday = 5
    case friday = 6
    case saturday = 7
    case sunday = 1

    public var id: Int { rawValue }

    public func localizedTitle(for language: AppLanguage = AppLocalization.currentLanguage) -> String {
        switch self {
        case .monday: return language.pick("Thứ 2", "Monday")
        case .tuesday: return language.pick("Thứ 3", "Tuesday")
        case .wednesday: return language.pick("Thứ 4", "Wednesday")
        case .thursday: return language.pick("Thứ 5", "Thursday")
        case .friday: return language.pick("Thứ 6", "Friday")
        case .saturday: return language.pick("Thứ 7", "Saturday")
        case .sunday: return language.pick("Chủ nhật", "Sunday")
        }
    }

    public func shortTitle(for language: AppLanguage = AppLocalization.currentLanguage) -> String {
        switch self {
        case .monday: return language.pick("T2", "Mon")
        case .tuesday: return language.pick("T3", "Tue")
        case .wednesday: return language.pick("T4", "Wed")
        case .thursday: return language.pick("T5", "Thu")
        case .friday: return language.pick("T6", "Fri")
        case .saturday: return language.pick("T7", "Sat")
        case .sunday: return language.pick("CN", "Sun")
        }
    }
}

/// Giữ phần người dùng đã sửa, lấy các giá trị còn lại từ dữ liệu mới nhất.
public enum SettingsDraftMerge {
    public static func profile(base: StudentProfile, draft: StudentProfile, latest: StudentProfile) -> StudentProfile {
        var result = latest
        if draft.fullName != base.fullName { result.fullName = draft.fullName }
        if draft.studentID != base.studentID { result.studentID = draft.studentID }
        if draft.className != base.className { result.className = draft.className }
        if draft.defaultDepartmentTrackID != base.defaultDepartmentTrackID { result.defaultDepartmentTrackID = draft.defaultDepartmentTrackID }
        return result
    }

    public static func tracks(base: [DepartmentShiftTrack], draft: [DepartmentShiftTrack], latest: [DepartmentShiftTrack]) -> [DepartmentShiftTrack] {
        if draft == base { return latest }
        var result = latest
        for local in draft {
            guard let old = base.first(where: { $0.id == local.id }) else {
                if !result.contains(where: { $0.id == local.id }) { result.append(local) }
                continue
            }
            guard let index = result.firstIndex(where: { $0.id == local.id }) else {
                if local != old { result.append(local) }
                continue
            }
            if local.name != old.name { result[index].name = local.name }
            let numbers = Set(old.slots.map(\.shiftNumber) + local.slots.map(\.shiftNumber))
            for number in numbers {
                let before = old.slots.first { $0.shiftNumber == number }
                let edited = local.slots.first { $0.shiftNumber == number }
                guard before != edited else { continue }
                if let before, let edited,
                   let slot = result[index].slots.firstIndex(where: { $0.shiftNumber == number }) {
                    if (edited.startHour, edited.startMinute) != (before.startHour, before.startMinute) {
                        result[index].slots[slot].startHour = edited.startHour
                        result[index].slots[slot].startMinute = edited.startMinute
                    }
                    if (edited.endHour, edited.endMinute) != (before.endHour, before.endMinute) {
                        result[index].slots[slot].endHour = edited.endHour
                        result[index].slots[slot].endMinute = edited.endMinute
                    }
                } else {
                    result[index].slots.removeAll { $0.shiftNumber == number }
                    if let edited { result[index].slots.append(edited) }
                }
            }
            result[index].slots.sort { $0.shiftNumber < $1.shiftNumber }
        }
        return result
    }
}

/// Theo dõi yêu cầu đèn đang chờ để bỏ qua kết quả cũ.
public struct TorchRequestTracker: Sendable {
    private var generation = 0
    public init() {}
    public private(set) var requested: Bool?

    public mutating func begin(enabled: Bool) -> Int? {
        guard requested != enabled else { return nil }
        generation += 1
        requested = enabled
        return generation
    }

    public mutating func complete(_ request: Int, actual: Bool) -> Bool {
        guard request == generation else { return false }
        requested = actual
        return true
    }

    public mutating func invalidate() {
        generation += 1
        requested = nil
    }
}
