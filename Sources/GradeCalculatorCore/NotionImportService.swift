import Foundation

public struct NotionImportedCourse: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let name: String
    public let code: String
    public let alias: String
    public let departmentRaw: String
    public let departmentTrackID: String?
    public let semesterName: String
    public let academicYear: String
    public let group: String
    public let subGroup: String
    public let lectureLecturer: String
    public let lectureRoom: String
    public let lectureShiftCode: String
    public let plannedLectureCount: Int
    public let practiceLecturer: String
    public let practiceRoom: String
    public let practiceShiftCode: String
    public let plannedPracticeCount: Int
    public let startDate: Date?
    public let endDate: Date?
    public let enrollmentKey: String
    public let teamName: String
    public let notes: String
    public let links: [CourseResourceLink]
    public let excludeFromGPA: Bool

    public init(
        id: UUID = UUID(),
        name: String,
        code: String = "",
        alias: String = "",
        departmentRaw: String = "",
        departmentTrackID: String? = nil,
        semesterName: String = "",
        academicYear: String = "",
        group: String = "",
        subGroup: String = "",
        lectureLecturer: String = "",
        lectureRoom: String = "",
        lectureShiftCode: String = "",
        plannedLectureCount: Int = 0,
        practiceLecturer: String = "",
        practiceRoom: String = "",
        practiceShiftCode: String = "",
        plannedPracticeCount: Int = 0,
        startDate: Date? = nil,
        endDate: Date? = nil,
        enrollmentKey: String = "",
        teamName: String = "",
        notes: String = "",
        links: [CourseResourceLink] = [],
        excludeFromGPA: Bool = false
    ) {
        self.id = id
        self.name = name
        self.code = code
        self.alias = alias
        self.departmentRaw = departmentRaw
        self.departmentTrackID = departmentTrackID
        self.semesterName = semesterName
        self.academicYear = academicYear
        self.group = group
        self.subGroup = subGroup
        self.lectureLecturer = lectureLecturer
        self.lectureRoom = lectureRoom
        self.lectureShiftCode = lectureShiftCode
        self.plannedLectureCount = plannedLectureCount
        self.practiceLecturer = practiceLecturer
        self.practiceRoom = practiceRoom
        self.practiceShiftCode = practiceShiftCode
        self.plannedPracticeCount = plannedPracticeCount
        self.startDate = startDate
        self.endDate = endDate
        self.enrollmentKey = enrollmentKey
        self.teamName = teamName
        self.notes = notes
        self.links = links
        self.excludeFromGPA = excludeFromGPA
    }
}

public struct NotionImportedEvent: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let title: String
    public let courseReference: String
    public let kind: AcademicEventKind
    public let startDate: Date
    public let endDate: Date?
    public let attendanceStatus: AttendanceStatus
    public let submissionStatus: SubmissionStatus
    public let submissionPlatform: SubmissionPlatform?
    public let examStatus: ExamStatus
    public let externalLink: String
    public let roomOverride: String
    public let shiftOverride: String
    public let notes: String
    public let checklist: [EventChecklistItem]

    public init(
        id: UUID = UUID(),
        title: String,
        courseReference: String,
        kind: AcademicEventKind,
        startDate: Date,
        endDate: Date? = nil,
        attendanceStatus: AttendanceStatus = .unmarked,
        submissionStatus: SubmissionStatus = .pending,
        submissionPlatform: SubmissionPlatform? = nil,
        examStatus: ExamStatus = .upcoming,
        externalLink: String = "",
        roomOverride: String = "",
        shiftOverride: String = "",
        notes: String = "",
        checklist: [EventChecklistItem] = []
    ) {
        self.id = id
        self.title = title
        self.courseReference = courseReference
        self.kind = kind
        self.startDate = startDate
        self.endDate = endDate
        self.attendanceStatus = attendanceStatus
        self.submissionStatus = submissionStatus
        self.submissionPlatform = submissionPlatform
        self.examStatus = examStatus
        self.externalLink = externalLink
        self.roomOverride = roomOverride
        self.shiftOverride = shiftOverride
        self.notes = notes
        self.checklist = checklist
    }
}

public struct NotionImportPreview: Equatable, Sendable {
    public let courses: [NotionImportedCourse]
    public let events: [NotionImportedEvent]
    public let newSemesterCount: Int
    public let newCourseCount: Int
    public let updatedCourseCount: Int
    public let newEventCount: Int
    public let skippedDuplicateEventCount: Int
    public let unmatchedEventCount: Int
    public let skippedTempRecords: Int
    public let warnings: [String]

    public var hasImportableData: Bool {
        !courses.isEmpty || !events.isEmpty
    }
}

public struct NotionImportResult: Equatable, Sendable {
    public let createdSemesters: Int
    public let createdCourses: Int
    public let updatedCourses: Int
    public let createdEvents: Int
    public let skippedDuplicateEvents: Int
    public let unmatchedEvents: Int
}

public enum NotionImportError: LocalizedError, Sendable {
    case unreadableFile(String)
    case noRecognizedData

    public var errorDescription: String? {
        switch self {
        case .unreadableFile(let name):
            return AppLocalization.pick(
                "Không thể đọc tệp \(name).",
                "Could not read file \(name)."
            )
        case .noRecognizedData:
            return AppLocalization.pick(
                "Không nhận diện được cột dữ liệu của Main Database hoặc Nhật ký điểm danh & deadlines từ Notion.",
                "No recognized Main Database or Attendance/Deadlines Notion columns were found."
            )
        }
    }
}

public enum NotionImportService {
    // MARK: - Public Entrypoints

    public static func inspectURLs(
        _ urls: [URL],
        against existingData: AppData
    ) throws -> NotionImportPreview {
        var resolvedFiles: [URL] = []
        let fm = FileManager.default
        for url in urls {
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: url.path, isDirectory: &isDir) else { continue }
            if isDir.boolValue {
                if let enumerator = fm.enumerator(
                    at: url,
                    includingPropertiesForKeys: [.isRegularFileKey],
                    options: [.skipsHiddenFiles]
                ) {
                    for case let fileURL as URL in enumerator {
                        let ext = fileURL.pathExtension.lowercased()
                        if ext == "csv" || ext == "json" {
                            resolvedFiles.append(fileURL)
                        }
                    }
                }
            } else {
                let ext = url.pathExtension.lowercased()
                if ext == "csv" || ext == "json" {
                    resolvedFiles.append(url)
                }
            }
        }

        var payloads: [(filename: String, data: Data)] = []
        for fileURL in resolvedFiles.sorted(by: { $0.path < $1.path }) {
            do {
                let data = try Data(contentsOf: fileURL)
                payloads.append((fileURL.lastPathComponent, data))
            } catch {
                throw NotionImportError.unreadableFile(fileURL.lastPathComponent)
            }
        }

        return try buildPreview(from: payloads, against: existingData)
    }

    public static func buildPreview(
        from files: [(filename: String, data: Data)],
        against existingData: AppData
    ) throws -> NotionImportPreview {
        var parsedCourses: [NotionImportedCourse] = []
        var parsedEvents: [NotionImportedEvent] = []
        var skippedTemp = 0
        var warnings: [String] = []

        for file in files {
            let ext = URL(fileURLWithPath: file.filename).pathExtension.lowercased()
            let rows: [[String: String]]
            if ext == "json" {
                rows = parseJSONRows(from: file.data)
            } else {
                guard let text = String(data: file.data, encoding: .utf8) ?? String(data: file.data, encoding: .utf16) else {
                    warnings.append(AppLocalization.pick(
                        "Bỏ qua \(file.filename): không giải mã được UTF-8.",
                        "Skipped \(file.filename): unable to decode UTF-8."
                    ))
                    continue
                }
                let csvParsed = parseCSVRowsValidated(from: text)
                if csvParsed.hadUnclosedQuote {
                    warnings.append(AppLocalization.pick(
                        "Tệp \(file.filename) có dấu ngoặc kép chưa đóng hợp lệ; hãy kiểm tra lại tệp CSV xuất từ Notion.",
                        "File \(file.filename) has an unclosed quote; please verify the Notion CSV export."
                    ))
                }
                rows = csvParsed.rows
            }

            guard let firstRow = rows.first else { continue }
            let kind = detectTableKind(headers: Array(firstRow.keys), filename: file.filename)

            switch kind {
            case .mainDatabase:
                for row in rows {
                    if isTemporaryTrashRecord(row) {
                        skippedTemp += 1
                        continue
                    }
                    if let course = parseCourseRow(row, tracks: existingData.shiftSchedules) {
                        parsedCourses.append(course)
                    }
                }
            case .attendanceLog:
                for row in rows {
                    if isTemporaryTrashRecord(row) {
                        skippedTemp += 1
                        continue
                    }
                    if let event = parseEventRow(row) {
                        parsedEvents.append(event)
                    }
                }
            case .unknown:
                warnings.append(AppLocalization.pick(
                    "Bỏ qua \(file.filename): không khớp cấu trúc bảng Notion.",
                    "Skipped \(file.filename): did not match a Notion table schema."
                ))
            }
        }

        if parsedCourses.isEmpty && parsedEvents.isEmpty {
            throw NotionImportError.noRecognizedData
        }

        var simulated = existingData
        let result = apply(courses: parsedCourses, events: parsedEvents, into: &simulated)

        if result.unmatchedEvents > 0 {
            warnings.append(AppLocalization.pick(
                "\(result.unmatchedEvents) sự kiện chưa tìm thấy môn học tương ứng nên chưa được gắn vào lớp.",
                "\(result.unmatchedEvents) events could not be matched to a course and were skipped."
            ))
        }

        return NotionImportPreview(
            courses: parsedCourses,
            events: parsedEvents,
            newSemesterCount: result.createdSemesters,
            newCourseCount: result.createdCourses,
            updatedCourseCount: result.updatedCourses,
            newEventCount: result.createdEvents,
            skippedDuplicateEventCount: result.skippedDuplicateEvents,
            unmatchedEventCount: result.unmatchedEvents,
            skippedTempRecords: skippedTemp,
            warnings: warnings
        )
    }

    @discardableResult
    public static func applyImport(
        preview: NotionImportPreview,
        into data: inout AppData
    ) -> NotionImportResult {
        apply(courses: preview.courses, events: preview.events, into: &data)
    }

    // MARK: - Apply Logic

    private static func apply(
        courses: [NotionImportedCourse],
        events: [NotionImportedEvent],
        into data: inout AppData
    ) -> NotionImportResult {
        var createdSemesters = 0
        var createdCourses = 0
        var updatedCourses = 0
        var createdEvents = 0
        var skippedDuplicateEvents = 0
        var unmatchedEvents = 0
        let now = Date()

        for imported in courses {
            let semName = imported.semesterName.isEmpty
                ? AppLocalization.pick("Học kỳ nhập từ Notion", "Notion Imported Semester")
                : imported.semesterName
            let semYear = imported.academicYear

            let semesterIndex: Int
            if let existingIdx = data.semesters.firstIndex(where: {
                normalizedMatchKey($0.name) == normalizedMatchKey(semName) &&
                (semYear.isEmpty || $0.academicYear.isEmpty || normalizedMatchKey($0.academicYear) == normalizedMatchKey(semYear))
            }) {
                semesterIndex = existingIdx
                if data.semesters[semesterIndex].academicYear.isEmpty && !semYear.isEmpty {
                    data.semesters[semesterIndex].academicYear = semYear
                }
            } else {
                let newSem = Semester(
                    name: semName,
                    academicYear: semYear,
                    startDate: imported.startDate,
                    endDate: imported.endDate
                )
                data.semesters.append(newSem)
                semesterIndex = data.semesters.count - 1
                createdSemesters += 1
            }

            if let courseIdx = findMatchingCourseIndex(
                in: data.semesters[semesterIndex].courses,
                name: imported.name,
                code: imported.code,
                alias: imported.alias
            ) {
                var existing = data.semesters[semesterIndex].courses[courseIdx]
                if existing.code.isEmpty && !imported.code.isEmpty { existing.code = imported.code }
                if existing.alias.isEmpty && !imported.alias.isEmpty { existing.alias = imported.alias }
                if existing.group.isEmpty && !imported.group.isEmpty { existing.group = imported.group }
                if existing.subGroup.isEmpty && !imported.subGroup.isEmpty { existing.subGroup = imported.subGroup }
                if existing.departmentTrackID == nil { existing.departmentTrackID = imported.departmentTrackID }
                if existing.lectureLecturer.isEmpty && !imported.lectureLecturer.isEmpty { existing.lectureLecturer = imported.lectureLecturer }
                if existing.lectureRoom.isEmpty && !imported.lectureRoom.isEmpty { existing.lectureRoom = imported.lectureRoom }
                if existing.lectureShiftCode.isEmpty && !imported.lectureShiftCode.isEmpty { existing.lectureShiftCode = imported.lectureShiftCode }
                if existing.plannedLectureCount == 0 && imported.plannedLectureCount > 0 { existing.plannedLectureCount = imported.plannedLectureCount }
                if !imported.practiceLecturer.isEmpty || !imported.practiceRoom.isEmpty || !imported.practiceShiftCode.isEmpty || imported.plannedPracticeCount > 0 {
                    existing.hasPractice = true
                    if existing.practiceLecturer.isEmpty && !imported.practiceLecturer.isEmpty { existing.practiceLecturer = imported.practiceLecturer }
                    if existing.practiceRoom.isEmpty && !imported.practiceRoom.isEmpty { existing.practiceRoom = imported.practiceRoom }
                    if existing.practiceShiftCode.isEmpty && !imported.practiceShiftCode.isEmpty { existing.practiceShiftCode = imported.practiceShiftCode }
                    if existing.plannedPracticeCount == 0 && imported.plannedPracticeCount > 0 { existing.plannedPracticeCount = imported.plannedPracticeCount }
                }
                if existing.startDate == nil { existing.startDate = imported.startDate }
                if existing.endDate == nil { existing.endDate = imported.endDate }
                if existing.notebook.enrollmentKey.isEmpty && !imported.enrollmentKey.isEmpty {
                    existing.notebook.enrollmentKey = imported.enrollmentKey
                }
                if existing.notebook.teamName.isEmpty && !imported.teamName.isEmpty {
                    existing.notebook.teamName = imported.teamName
                }
                if existing.notebook.notes.isEmpty && !imported.notes.isEmpty {
                    existing.notebook.notes = imported.notes
                }
                for link in imported.links {
                    if !existing.notebook.links.contains(where: { $0.urlString.caseInsensitiveCompare(link.urlString) == .orderedSame }) {
                        existing.notebook.links.append(link)
                    }
                }
                existing.lastDashboardUpdatedAt = now
                data.semesters[semesterIndex].courses[courseIdx] = existing
                updatedCourses += 1
            } else {
                let hasPractice = !imported.practiceLecturer.isEmpty ||
                    !imported.practiceRoom.isEmpty ||
                    !imported.practiceShiftCode.isEmpty ||
                    imported.plannedPracticeCount > 0
                let hasLecture = !imported.lectureLecturer.isEmpty ||
                    !imported.lectureRoom.isEmpty ||
                    !imported.lectureShiftCode.isEmpty ||
                    imported.plannedLectureCount > 0 ||
                    !hasPractice

                let notebook = CourseNotebook(
                    enrollmentKey: imported.enrollmentKey,
                    teamName: imported.teamName,
                    links: imported.links,
                    teammates: [],
                    notes: imported.notes,
                    updatedAt: now
                )
                let newCourse = Course(
                    name: imported.name,
                    code: imported.code,
                    group: imported.group,
                    subGroup: imported.subGroup,
                    hasLecture: hasLecture,
                    hasPractice: hasPractice,
                    lectureLecturer: imported.lectureLecturer,
                    lectureRoom: imported.lectureRoom,
                    practiceLecturer: imported.practiceLecturer,
                    practiceRoom: imported.practiceRoom,
                    mode: .standard,
                    components: data.standardPreset.makeStandardComponents(),
                    excludeFromCumulativeGPA: imported.excludeFromGPA,
                    alias: imported.alias,
                    departmentTrackID: imported.departmentTrackID,
                    startDate: imported.startDate,
                    endDate: imported.endDate,
                    lectureShiftCode: imported.lectureShiftCode,
                    plannedLectureCount: imported.plannedLectureCount,
                    practiceShiftCode: imported.practiceShiftCode,
                    plannedPracticeCount: imported.plannedPracticeCount,
                    notebook: notebook,
                    lastDashboardUpdatedAt: now
                )
                data.semesters[semesterIndex].courses.append(newCourse)
                createdCourses += 1
            }
        }

        let calendar = StudentDashboardEngine.hanuCalendar
        for importedEvent in events {
            guard let match = findCourseLocation(
                in: data.semesters,
                reference: importedEvent.courseReference,
                eventTitle: importedEvent.title,
                eventDate: importedEvent.startDate,
                calendar: calendar
            ) else {
                unmatchedEvents += 1
                continue
            }

            let existingEvents = data.semesters[match.semesterIdx].courses[match.courseIdx].events
            let isDuplicate = existingEvents.contains { existing in
                existing.kind == importedEvent.kind &&
                normalizedMatchKey(existing.title) == normalizedMatchKey(importedEvent.title) &&
                calendar.isDate(existing.startDate, inSameDayAs: importedEvent.startDate)
            }
            if isDuplicate {
                skippedDuplicateEvents += 1
                continue
            }

            var resolvedStart = importedEvent.startDate
            var resolvedEnd = importedEvent.endDate
            let course = data.semesters[match.semesterIdx].courses[match.courseIdx]
            let shiftToUse = !importedEvent.shiftOverride.isEmpty
                ? importedEvent.shiftOverride
                : (importedEvent.kind == .lecture ? course.lectureShiftCode : (importedEvent.kind == .tutorial ? course.practiceShiftCode : ""))

            let comps = calendar.dateComponents([.hour, .minute], from: resolvedStart)
            if (comps.hour ?? 0) == 0 && (comps.minute ?? 0) == 0,
               !shiftToUse.isEmpty,
               let interval = StudentDashboardEngine.resolveShiftInterval(
                   shiftCode: shiftToUse,
                   trackID: course.departmentTrackID ?? data.studentProfile.defaultDepartmentTrackID,
                   tracks: data.shiftSchedules,
                   on: resolvedStart,
                   calendar: calendar
               ) {
                resolvedStart = interval.startDate
                resolvedEnd = interval.endDate
            }

            let event = AcademicEvent(
                title: importedEvent.title,
                kind: importedEvent.kind,
                startDate: resolvedStart,
                endDate: resolvedEnd,
                roomOverride: importedEvent.roomOverride,
                shiftOverride: importedEvent.shiftOverride,
                attendanceStatus: importedEvent.attendanceStatus,
                submissionStatus: importedEvent.submissionStatus,
                submissionPlatform: importedEvent.submissionPlatform,
                examStatus: importedEvent.examStatus,
                externalLink: importedEvent.externalLink,
                checklist: importedEvent.checklist,
                notes: importedEvent.notes,
                isManuallyEdited: false,
                updatedAt: now
            )
            data.semesters[match.semesterIdx].courses[match.courseIdx].events.append(event)
            data.semesters[match.semesterIdx].courses[match.courseIdx].events.sort { $0.startDate < $1.startDate }
            data.semesters[match.semesterIdx].courses[match.courseIdx].lastDashboardUpdatedAt = now
            createdEvents += 1
        }

        data.semesters = Semester.sortedByDefaultOrder(data.semesters)

        return NotionImportResult(
            createdSemesters: createdSemesters,
            createdCourses: createdCourses,
            updatedCourses: updatedCourses,
            createdEvents: createdEvents,
            skippedDuplicateEvents: skippedDuplicateEvents,
            unmatchedEvents: unmatchedEvents
        )
    }

    // MARK: - Table Detection & Row Parsing

    private enum TableKind {
        case mainDatabase
        case attendanceLog
        case unknown
    }

    private static func detectTableKind(headers: [String], filename: String) -> TableKind {
        let normalizedHeaders = Set(headers.map { normalizedMatchKey($0) })
        let lowerFile = filename.lowercased()

        let hasCourseColumns = normalizedHeaders.contains("ten mon") ||
            normalizedHeaders.contains("ma mon") ||
            normalizedHeaders.contains("tong lecture") ||
            normalizedHeaders.contains("tong tutorials") ||
            normalizedHeaders.contains("ca (lecture)")
        if hasCourseColumns {
            return .mainDatabase
        }

        let hasEventColumns = normalizedHeaders.contains("buoi") ||
            normalizedHeaders.contains("trang thai nop") ||
            normalizedHeaders.contains("nop tren") ||
            (normalizedHeaders.contains("loai") && (normalizedHeaders.contains("thoi gian") || normalizedHeaders.contains("mon hoc")))
        if hasEventColumns {
            return .attendanceLog
        }

        if lowerFile.contains("main database") { return .mainDatabase }
        if lowerFile.contains("diem danh") || lowerFile.contains("deadline") { return .attendanceLog }
        return .unknown
    }

    private static func isTemporaryTrashRecord(_ row: [String: String]) -> Bool {
        for value in row.values {
            let upper = value.uppercased()
            if upper.contains("TEMP DUPLICATE") || upper.contains("SAFE TO TRASH") {
                return true
            }
        }
        return false
    }

    private static func parseCourseRow(_ row: [String: String], tracks: [DepartmentShiftTrack]) -> NotionImportedCourse? {
        let name = cleanNotionValue(value(in: row, keys: ["Tên môn", "Ten mon", "Name", "Môn học", "Course", "Title"]))
        guard !name.isEmpty else { return nil }

        let code = cleanNotionValue(value(in: row, keys: ["Mã môn", "Ma mon", "Code", "Course Code"]))
        let alias = cleanNotionValue(value(in: row, keys: ["Alias", "Viết tắt", "Viet tat"]))
        let departmentRaw = cleanNotionValue(value(in: row, keys: ["Khoa", "Department", "Hệ", "Track"]))
        let trackID = DepartmentShiftTrack.matchingTrackID(for: departmentRaw, in: tracks)
        let semesterName = cleanNotionValue(value(in: row, keys: ["Kỳ Học", "Kỳ học", "Ky hoc", "Semester"]))
        let academicYear = cleanNotionValue(value(in: row, keys: ["Năm Học", "Năm học", "Nam hoc", "Academic Year"]))
        let group = cleanNotionValue(value(in: row, keys: ["Nhóm", "Nhom", "Group"]))
        let subGroup = cleanNotionValue(value(in: row, keys: ["Tổ", "To", "Subgroup"]))

        let lectureLecturer = cleanNotionValue(value(in: row, keys: ["Giảng viên (Lecture)", "GV Lecture", "Giảng viên LT", "Lecturer"]))
        let lectureRoom = cleanNotionValue(value(in: row, keys: ["Phòng (Lecture)", "Phong (Lecture)", "Phòng LT", "Room"]))
        let lectureShiftCode = cleanNotionValue(value(in: row, keys: ["Ca (Lecture)", "Ca LT"]))
        let plannedLectures = parsePositiveInt(value(in: row, keys: ["Tổng Lecture", "Tong Lecture", "Total Lectures"])) ?? 0

        let practiceLecturer = cleanNotionValue(value(in: row, keys: ["Giảng viên (Tutorial)", "Giảng viên (Practice)", "GV Tutorial", "Giảng viên TH"]))
        let practiceRoom = cleanNotionValue(value(in: row, keys: ["Phòng (Tutorial)", "Phòng (Practice)", "Phong (Tutorial)", "Phòng TH"]))
        let practiceShiftCode = cleanNotionValue(value(in: row, keys: ["Ca (Tutorial)", "Ca (Practice)", "Ca TH"]))
        let plannedPractice = parsePositiveInt(value(in: row, keys: ["Tổng Tutorials", "Tổng Tutorial", "Tong Tutorials", "Total Tutorials"])) ?? 0

        let dateRangeRaw = value(in: row, keys: ["Thời gian học", "Thoi gian hoc", "Thời gian", "Date Range"])
        let (startDate, endDate) = parseDateRange(dateRangeRaw)

        let enrollmentKey = cleanNotionValue(value(in: row, keys: ["Enrollment Key", "Mã ghi danh", "Ma ghi danh", "Key"]))
        let teamName = cleanNotionValue(value(in: row, keys: ["Team", "Clan", "Nhóm BTL"]))
        let notes = value(in: row, keys: ["Ghi chú", "Notes"]).trimmingCharacters(in: .whitespacesAndNewlines)

        var links: [CourseResourceLink] = []
        let lmsLink = cleanNotionURL(value(in: row, keys: ["LMS", "Link LMS"]))
        if !lmsLink.isEmpty {
            links.append(CourseResourceLink(title: "LMS", urlString: lmsLink, category: .lms))
        }
        let driveLink = cleanNotionURL(value(in: row, keys: ["Drive", "Google Drive", "Link Drive", "Tài liệu"]))
        if !driveLink.isEmpty {
            links.append(CourseResourceLink(title: "Google Drive", urlString: driveLink, category: .drive))
        }

        let isGDTC = trackID == DepartmentShiftTrack.gdtcQP2ID
        return NotionImportedCourse(
            name: name,
            code: code,
            alias: alias,
            departmentRaw: departmentRaw,
            departmentTrackID: trackID,
            semesterName: semesterName,
            academicYear: academicYear,
            group: group,
            subGroup: subGroup,
            lectureLecturer: lectureLecturer,
            lectureRoom: lectureRoom,
            lectureShiftCode: lectureShiftCode,
            plannedLectureCount: plannedLectures,
            practiceLecturer: practiceLecturer,
            practiceRoom: practiceRoom,
            practiceShiftCode: practiceShiftCode,
            plannedPracticeCount: plannedPractice,
            startDate: startDate,
            endDate: endDate,
            enrollmentKey: enrollmentKey,
            teamName: teamName,
            notes: notes,
            links: links,
            excludeFromGPA: isGDTC
        )
    }

    private static func parseEventRow(_ row: [String: String]) -> NotionImportedEvent? {
        let title = cleanNotionValue(value(in: row, keys: ["Buổi", "Buoi", "Name", "Title", "Sự kiện", "Event"]))
        guard !title.isEmpty else { return nil }

        let courseRef = cleanNotionValue(value(in: row, keys: ["Môn học", "Mon hoc", "Course", "Môn"]))
        let statusRaw = normalizedMatchKey(value(in: row, keys: ["Trạng thái", "Trang thai", "Status", "Điểm danh"]))
        let submissionRaw = normalizedMatchKey(value(in: row, keys: ["Trạng thái nộp", "Trang thai nop", "Submission Status"]))

        let kindRaw = normalizedMatchKey(value(in: row, keys: ["Loại", "Loai", "Type", "Kind"]))
        let hasDeadlineTag = kindRaw.contains("deadline") || kindRaw.contains("bai tap") || kindRaw.contains("assignment") || kindRaw.contains("nop")
        let hasExamTag = kindRaw.contains("thi") || kindRaw.contains("exam") || kindRaw.contains("final") || kindRaw.contains("midterm test")
        let kind: AcademicEventKind
        if hasDeadlineTag && hasExamTag {
            // Một số mục Notion gắn cả hai nhãn (vd "Deadline, Thi" cho Submission & Interview): ưu tiên Deadline nếu có Trạng thái nộp.
            kind = (!submissionRaw.isEmpty || normalizedMatchKey(title).contains("submission")) ? .deadline : .exam
        } else if hasExamTag {
            kind = .exam
        } else if hasDeadlineTag {
            kind = .deadline
        } else if kindRaw.contains("thuc hanh") || kindRaw.contains("tutorial") || kindRaw.contains("lab") || kindRaw.contains("practice") {
            kind = .tutorial
        } else {
            kind = .lecture
        }

        let timeRaw = value(in: row, keys: ["Thời gian", "Thoi gian", "Date", "Ngày", "Due Date"])
        let (parsedStart, parsedEnd) = parseDateRange(timeRaw)
        guard let startDate = parsedStart else { return nil }

        let attendanceStatus: AttendanceStatus = {
            guard kind.isAttendanceTracked else { return .unmarked }
            if statusRaw.isEmpty || statusRaw == "chua diem danh" || statusRaw == "unmarked" { return .unmarked }
            if statusRaw == "co mat" || statusRaw == "present" || statusRaw.contains("co mat") { return .present }
            if statusRaw == "muon" || statusRaw == "late" || statusRaw.contains("muon") || statusRaw.contains("di muon") { return .late }
            if statusRaw.contains("unexcused") || statusRaw.contains("khong phep") { return .unexcusedAbsent }
            if statusRaw.contains("excused") || statusRaw.contains("co phep") { return .excusedAbsent }
            if statusRaw.contains("vang") || statusRaw.contains("absent") || statusRaw.contains("nghi") {
                return .unexcusedAbsent
            }
            return .unmarked
        }()

        let submissionStatus: SubmissionStatus = {
            guard kind == .deadline else { return .pending }
            let combined = "\(submissionRaw) \(statusRaw)"
            if combined.contains("nop muon") || combined.contains("submitted late") {
                return .submittedLate
            }
            if combined.contains("da nop") || combined.contains("submitted") || combined.contains("done") || combined.contains("hoan thanh") {
                return .submitted
            }
            return .pending
        }()

        let examStatus: ExamStatus = {
            guard kind == .exam else { return .upcoming }
            if statusRaw.contains("da thi") || statusRaw.contains("completed") || statusRaw.contains("xong") || statusRaw.contains("co mat") {
                return .completed
            }
            if statusRaw.contains("vang") || statusRaw.contains("absent") {
                return .absent
            }
            return .upcoming
        }()

        let platformRaw = normalizedMatchKey(value(in: row, keys: ["Nộp trên", "Nop tren", "Platform"]))
        let platform: SubmissionPlatform? = {
            guard !platformRaw.isEmpty else { return nil }
            if platformRaw.contains("lms") { return .lms }
            if platformRaw.contains("drive") { return .googleDrive }
            if platformRaw.contains("truc tiep") || platformRaw.contains("in person") || platformRaw.contains("lop") { return .inPerson }
            return .other
        }()

        let link = cleanNotionURL(value(in: row, keys: ["Link", "URL", "Liên kết"]))
        let roomOverride = cleanNotionValue(value(in: row, keys: ["Phòng (ghi đè)", "Phong (ghi de)", "Phòng", "Room"]))
        let shiftOverride = cleanNotionValue(value(in: row, keys: ["Ca (ghi đè)", "Ca (ghi de)", "Ca", "Shift"]))
        let notes = value(in: row, keys: ["Ghi chú", "Notes"]).trimmingCharacters(in: .whitespacesAndNewlines)

        return NotionImportedEvent(
            title: title,
            courseReference: courseRef,
            kind: kind,
            startDate: startDate,
            endDate: parsedEnd,
            attendanceStatus: attendanceStatus,
            submissionStatus: submissionStatus,
            submissionPlatform: platform,
            examStatus: examStatus,
            externalLink: link,
            roomOverride: roomOverride,
            shiftOverride: shiftOverride,
            notes: notes
        )
    }

    // MARK: - RFC 4180 CSV & JSON Parsers

    public static func parseCSVRows(from rawText: String) -> [[String: String]] {
        parseCSVRowsValidated(from: rawText).rows
    }

    public static func parseCSVRowsValidated(from rawText: String) -> (rows: [[String: String]], hadUnclosedQuote: Bool) {
        let cleaned = rawText.hasPrefix("\u{FEFF}") ? String(rawText.dropFirst()) : rawText
        var table: [[String]] = []
        var row: [String] = []
        var field = ""
        var inQuotes = false

        let chars = Array(cleaned)
        var i = 0
        while i < chars.count {
            let ch = chars[i]
            if inQuotes {
                if ch == "\"" {
                    if i + 1 < chars.count && chars[i + 1] == "\"" {
                        field.append("\"")
                        i += 1
                    } else {
                        inQuotes = false
                    }
                } else {
                    field.append(ch)
                }
            } else {
                if ch == "\"" {
                    inQuotes = true
                } else if ch == "," {
                    row.append(field)
                    field = ""
                } else if ch == "\r\n" || ch == "\r" || ch == "\n" {
                    row.append(field)
                    if row.contains(where: { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) {
                        table.append(row)
                    }
                    row = []
                    field = ""
                } else {
                    field.append(ch)
                }
            }
            i += 1
        }

        let hadUnclosedQuote = inQuotes
        row.append(field)
        if !hadUnclosedQuote && row.contains(where: { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) {
            table.append(row)
        }

        guard let headers = table.first, !headers.isEmpty else { return ([], hadUnclosedQuote) }
        let trimmedHeaders = headers.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        var result: [[String: String]] = []
        for dataRow in table.dropFirst() {
            var dict: [String: String] = [:]
            for (idx, header) in trimmedHeaders.enumerated() where !header.isEmpty {
                dict[header] = idx < dataRow.count ? dataRow[idx] : ""
            }
            result.append(dict)
        }
        return (result, hadUnclosedQuote)
    }

    private static func parseJSONRows(from data: Data) -> [[String: String]] {
        guard let object = try? JSONSerialization.jsonObject(with: data) else { return [] }
        let items: [[String: Any]]
        if let array = object as? [[String: Any]] {
            items = array
        } else if let dict = object as? [String: Any] {
            if let results = dict["results"] as? [[String: Any]] {
                items = results
            } else if let rows = dict["rows"] as? [[String: Any]] {
                items = rows
            } else if let courses = dict["courses"] as? [[String: Any]] {
                items = courses
            } else if let events = dict["events"] as? [[String: Any]] {
                items = events
            } else {
                items = [dict]
            }
        } else {
            return []
        }

        return items.map { item in
            let source = (item["properties"] as? [String: Any]) ?? item
            var flat: [String: String] = [:]
            for (key, val) in source {
                flat[key] = stringifyJSONValue(val)
            }
            return flat
        }
    }

    private static func stringifyJSONValue(_ value: Any) -> String {
        if let str = value as? String { return str }
        if let num = value as? NSNumber { return num.stringValue }
        if let arr = value as? [Any] {
            return arr.map { stringifyJSONValue($0) }.filter { !$0.isEmpty }.joined(separator: ", ")
        }
        if let dict = value as? [String: Any] {
            if let start = dict["start"] as? String {
                if let end = dict["end"] as? String, !end.isEmpty {
                    return "\(start) -> \(end)"
                }
                return start
            }
            if let name = dict["name"] as? String { return name }
            if let plain = dict["plain_text"] as? String { return plain }
            if let title = dict["title"] as? [[String: Any]] {
                return title.compactMap { $0["plain_text"] as? String }.joined()
            }
            if let rich = dict["rich_text"] as? [[String: Any]] {
                return rich.compactMap { $0["plain_text"] as? String }.joined()
            }
            if let select = dict["select"] as? [String: Any], let name = select["name"] as? String {
                return name
            }
            if let status = dict["status"] as? [String: Any], let name = status["name"] as? String {
                return name
            }
            if let dateObj = dict["date"] {
                return stringifyJSONValue(dateObj)
            }
            if let url = dict["url"] as? String { return url }
            if let number = dict["number"] as? NSNumber { return number.stringValue }
        }
        return ""
    }

    // MARK: - Helpers

    private static func value(in row: [String: String], keys: [String]) -> String {
        for key in keys {
            if let exact = row[key], !exact.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return exact
            }
        }
        let targetKeys = Set(keys.map { normalizedMatchKey($0) })
        for (rawKey, rawVal) in row where !rawVal.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            if targetKeys.contains(normalizedMatchKey(rawKey)) {
                return rawVal
            }
        }
        return ""
    }

    /// Xóa hậu tố link Notion dạng `"Tên môn (https://www.notion.so/...)"`.
    private static func cleanNotionValue(_ raw: String) -> String {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if let range = text.range(of: #"\s*\(https?://[^)]+\)\s*$"#, options: .regularExpression) {
            text.removeSubrange(range)
        }
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func cleanNotionURL(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        if let match = trimmed.range(of: #"https?://[^\s)]+"#, options: .regularExpression) {
            return String(trimmed[match])
        }
        return trimmed
    }

    private static func parsePositiveInt(_ raw: String) -> Int? {
        let digits = raw.split(whereSeparator: { !$0.isNumber })
        guard let first = digits.first, let num = Int(first), num > 0 else { return nil }
        return num
    }

    public static func parseDateRange(_ raw: String) -> (start: Date?, end: Date?) {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return (nil, nil) }

        let separators = [" → ", " -> ", "→", "->", " – ", " — "]
        for sep in separators {
            if let range = trimmed.range(of: sep) {
                let left = String(trimmed[..<range.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
                let right = String(trimmed[range.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
                let start = parseSingleDate(left)
                let end = parseSingleDate(right, referenceDay: start)
                return Semester.normalizedDateRange(start: start, end: end)
            }
        }
        return (parseSingleDate(trimmed), nil)
    }

    private static func parseSingleDate(_ raw: String, referenceDay: Date? = nil) -> Date? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        // Nếu phần kết thúc chỉ có giờ (vd "09:15" khi start là "15/12/2026 07:10")
        if let referenceDay, trimmed.count <= 8, trimmed.contains(":") {
            let parts = trimmed.split(separator: ":").compactMap { Int($0.filter(\.isNumber)) }
            if parts.count >= 2 {
                let cal = StudentDashboardEngine.hanuCalendar
                var comps = cal.dateComponents([.year, .month, .day], from: referenceDay)
                comps.hour = parts[0]
                comps.minute = parts[1]
                return cal.date(from: comps)
            }
        }

        let isoWithFractional = ISO8601DateFormatter()
        isoWithFractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = isoWithFractional.date(from: trimmed) { return d }

        let isoStandard = ISO8601DateFormatter()
        isoStandard.formatOptions = [.withInternetDateTime]
        if let d = isoStandard.date(from: trimmed) { return d }

        let timeZone = TimeZone(identifier: "Asia/Ho_Chi_Minh") ?? .current
        let formats: [(String, Locale)] = [
            ("yyyy-MM-dd HH:mm:ss", Locale(identifier: "en_US_POSIX")),
            ("yyyy-MM-dd HH:mm", Locale(identifier: "en_US_POSIX")),
            ("yyyy-MM-dd", Locale(identifier: "en_US_POSIX")),
            ("dd/MM/yyyy HH:mm", Locale(identifier: "vi_VN")),
            ("dd/MM/yyyy", Locale(identifier: "vi_VN")),
            ("d/M/yyyy HH:mm", Locale(identifier: "vi_VN")),
            ("d/M/yyyy", Locale(identifier: "vi_VN")),
            ("MMMM d, yyyy h:mm a", Locale(identifier: "en_US_POSIX")),
            ("MMMM d, yyyy HH:mm", Locale(identifier: "en_US_POSIX")),
            ("MMMM d, yyyy", Locale(identifier: "en_US_POSIX")),
            ("MMM d, yyyy h:mm a", Locale(identifier: "en_US_POSIX")),
            ("MMM d, yyyy", Locale(identifier: "en_US_POSIX")),
            ("MM/dd/yyyy HH:mm", Locale(identifier: "en_US_POSIX")),
            ("MM/dd/yyyy", Locale(identifier: "en_US_POSIX"))
        ]

        let formatter = DateFormatter()
        formatter.timeZone = timeZone
        for (format, locale) in formats {
            formatter.locale = locale
            formatter.dateFormat = format
            if let date = formatter.date(from: trimmed) {
                return date
            }
        }
        return nil
    }

    private static func findMatchingCourseIndex(
        in courses: [Course],
        name: String,
        code: String,
        alias: String
    ) -> Int? {
        let normCode = normalizedMatchKey(code)
        let normName = normalizedMatchKey(name)
        let normAlias = normalizedMatchKey(alias)

        if !normCode.isEmpty,
           let idx = courses.firstIndex(where: { !normalizedMatchKey($0.code).isEmpty && normalizedMatchKey($0.code) == normCode }) {
            return idx
        }
        if let idx = courses.firstIndex(where: { normalizedMatchKey($0.name) == normName }) {
            return idx
        }
        if !normAlias.isEmpty,
           let idx = courses.firstIndex(where: { !normalizedMatchKey($0.alias).isEmpty && normalizedMatchKey($0.alias) == normAlias }) {
            return idx
        }
        return nil
    }

    private static func findCourseLocation(
        in semesters: [Semester],
        reference: String,
        eventTitle: String,
        eventDate: Date,
        calendar: Calendar
    ) -> (semesterIdx: Int, courseIdx: Int)? {
        let normRef = normalizedMatchKey(reference)
        let normTitle = normalizedMatchKey(eventTitle)

        var candidates: [(semesterIdx: Int, courseIdx: Int, matchPriority: Int)] = []

        for sIdx in semesters.indices {
            for cIdx in semesters[sIdx].courses.indices {
                let c = semesters[sIdx].courses[cIdx]
                if !normRef.isEmpty {
                    let keys = [c.name, c.code, c.alias].map(normalizedMatchKey).filter { !$0.isEmpty }
                    if keys.contains(normRef) {
                        candidates.append((sIdx, cIdx, 3))
                        continue
                    }
                    let nameKey = normalizedMatchKey(c.name)
                    if !nameKey.isEmpty && (normRef.contains(nameKey) || nameKey.contains(normRef)) {
                        candidates.append((sIdx, cIdx, 2))
                        continue
                    }
                }
                if !normTitle.isEmpty {
                    let titleKeys = [c.alias, c.code, c.name].map(normalizedMatchKey).filter { $0.count >= 2 }
                    if titleKeys.contains(where: { normTitle.contains($0) }) {
                        candidates.append((sIdx, cIdx, 1))
                    }
                }
            }
        }

        guard !candidates.isEmpty else { return nil }
        let maxPriority = candidates.map(\.matchPriority).max() ?? 1
        let bestMatches = candidates.filter { $0.matchPriority == maxPriority }
        if bestMatches.count == 1 {
            return (bestMatches[0].semesterIdx, bestMatches[0].courseIdx)
        }

        // Khi cùng mã/tên môn tồn tại ở nhiều kỳ (vd học lại), ưu tiên môn/kỳ chứa ngày diễn ra sự kiện.
        func dateScore(for candidate: (semesterIdx: Int, courseIdx: Int, matchPriority: Int)) -> (inRange: Int, distance: TimeInterval) {
            let sem = semesters[candidate.semesterIdx]
            let course = sem.courses[candidate.courseIdx]
            let day = calendar.startOfDay(for: eventDate)
            if let cStart = course.startDate, let cEnd = course.endDate,
               day >= calendar.startOfDay(for: cStart) && day <= calendar.startOfDay(for: cEnd) {
                return (2, 0)
            }
            if sem.contains(date: eventDate, calendar: calendar) {
                return (1, 0)
            }
            let anchor = course.startDate ?? sem.startDate ?? sem.endDate
            let dist = anchor.map { abs($0.timeIntervalSince(eventDate)) } ?? .greatestFiniteMagnitude
            return (0, dist)
        }

        let chosen = bestMatches.min { lhs, rhs in
            let lScore = dateScore(for: lhs)
            let rScore = dateScore(for: rhs)
            if lScore.inRange != rScore.inRange { return lScore.inRange > rScore.inRange }
            return lScore.distance < rScore.distance
        }
        return chosen.map { ($0.semesterIdx, $0.courseIdx) }
    }

    private static func normalizedMatchKey(_ text: String) -> String {
        text
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "đ", with: "d")
            .replacingOccurrences(of: "Đ", with: "d")
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "vi_VN"))
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
    }
}
