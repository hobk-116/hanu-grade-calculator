import Foundation
import Testing
@testable import GradeCalculatorCore

@Suite struct StudentDashboardTests {
    let now = Date(timeIntervalSince1970: 1_700_000_000)

    func event(_ kind: AcademicEventKind = .lecture, _ status: AttendanceStatus = .unmarked) -> AcademicEvent {
        AcademicEvent(title: "Buổi học", kind: kind, startDate: now.addingTimeInterval(-86_400), attendanceStatus: status)
    }

    @Test(arguments: [(AttendanceStatus.present, 0.0), (.late, 0.5), (.unexcusedAbsent, 1.0), (.excusedAbsent, 0.0)])
    func penalty(status: AttendanceStatus, expected: Double) {
        let course = Course(name: "Test", plannedLectureCount: 10, events: [event(.lecture, status)])
        #expect(StudentDashboardEngine.calculateAttendance(for: course, referenceDate: now).penaltyUsed == expected)
    }

    @Test(arguments: [0.5, 1.0])
    func excusedPenalty(weight: Double) {
        let course = Course(name: "Test", plannedLectureCount: 10, excusedAbsencePenaltyWeight: weight, events: [event(.lecture, .excusedAbsent)])
        #expect(StudentDashboardEngine.calculateAttendance(for: course, referenceDate: now).penaltyUsed == weight)
    }

    @Test func attendanceAndSimulation() {
        let course = Course(name: "Test", plannedLectureCount: 10, events: [event(.lecture, .present), event(.tutorial, .late)])
        let original = course
        let summary = StudentDashboardEngine.calculateAttendance(for: course, referenceDate: now)
        #expect(summary.penaltyUsed == 0.5)
        #expect(summary.remainingPenaltyBudget == 1.5)
        #expect(summary.canSkipCount == 1)
        #expect(summary.canLateCount == 3)
        #expect(summary.attendanceRateOnMarked == 0.75)
        #expect(summary.progressRateOnPlanned == 0.2)
        #expect(summary.health == .inProgress)
        let projected = StudentDashboardEngine.simulateAttendance(for: course, extraUnexcused: 1, extraLate: 1, referenceDate: now)
        #expect(projected.projectedPenaltyUsed == 2)
        #expect(projected.projectedRemainingBudget == 0)
        #expect(projected.projectedCanSkipCount == 0)
        #expect(projected.projectedCanLateCount == 0)
        #expect(projected.projectedHealth == .atRisk)
        #expect(course == original)
    }

    @Test func attendanceProgressTextUsesSeparateSessionCounts() {
        let events = (0..<12).map { _ in event(.lecture) }
            + [event(.tutorial, .present), event(.tutorial)]
        let course = Course(name: "Test", plannedLectureCount: 10, plannedPracticeCount: 1, events: events)
        let summary = StudentDashboardEngine.calculateAttendance(for: course, referenceDate: now)
        #expect(summary.attendanceProgressText == "Lec 0/12, Tut 1/2")

        let planned = Course(name: "Test", plannedLectureCount: 15, plannedPracticeCount: 4, events: events)
        let plannedSummary = StudentDashboardEngine.calculateAttendance(for: planned, referenceDate: now)
        #expect(plannedSummary.attendanceProgressText == "Lec 0/15, Tut 1/4")
    }

    @Test func attendanceHealthStates() {
        func health(_ events: [AcademicEvent], planned: Int = 10, end: Date? = nil) -> CourseAttendanceHealth {
            StudentDashboardEngine.calculateAttendance(for: Course(name: "Test", endDate: end, plannedLectureCount: planned, events: events), referenceDate: now, calendar: StudentDashboardEngine.hanuCalendar).health
        }
        #expect(health([]) == .notStarted)
        #expect(health([event(.lecture, .present)]) == .inProgress)
        #expect(health([event(.lecture, .unexcusedAbsent)]) == .atRisk)
        #expect(health([event(.lecture, .unexcusedAbsent), event(.lecture, .unexcusedAbsent), event(.lecture, .late)]) == .retake)
        #expect(health([event(.lecture, .present)], planned: 1) == .completed)
        #expect(health([], end: now.addingTimeInterval(-172_800)) == .incompleteAfterEnd)
    }

    @Test func shiftsAndBadges() throws {
        let expected: [(String, [String])] = [
            ("fit-2.5", ["07:10-09:15", "09:30-11:35", "12:20-14:25", "14:40-16:45", "16:40-18:45", "18:55-21:00"]),
            ("standard-2", ["05:30-07:10", "07:35-09:15", "09:30-11:10", "12:45-14:25", "14:40-16:20", "17:35-19:15", "19:30-21:10"]),
            ("standard-2.5", ["05:30-07:10", "07:10-09:15", "09:30-11:35", "12:20-14:25", "14:40-16:45", "17:10-19:15", "19:30-21:35"]),
            ("gdtc-qp-2", ["05:30-07:10", "07:20-09:00", "09:10-10:50", "13:10-14:40", "14:50-16:20", "16:30-18:20"])
        ]
        for (id, ranges) in expected {
            let track = try #require(DepartmentShiftTrack.defaultTracks.first { $0.id == id })
            #expect(track.slots.map(\.compactRange) == ranges)
            for slot in track.slots {
                let resolved = try #require(StudentDashboardEngine.resolveShiftInterval(shiftCode: "Ca \(slot.shiftNumber)", trackID: id, on: now))
                #expect(resolved.formattedTimeRange == slot.formattedRange)
            }
        }
        let combo = try #require(StudentDashboardEngine.resolveShiftInterval(shiftCode: "Ca 4-5", trackID: "standard-2", on: now))
        #expect(combo.formattedTimeRange == "12:45 – 16:20")
        let evening = try #require(StudentDashboardEngine.resolveShiftInterval(shiftCode: "Ca 6-7", trackID: "standard-2", on: now))
        #expect(evening.formattedTimeRange == "17:35 – 21:10")
        #expect(StudentDashboardEngine.formatScheduleBadge(shiftCode: "Ca 2", room: " ") == "Ca 2")
        #expect(StudentDashboardEngine.formatScheduleBadge(room: "A") == "A")
        #expect(StudentDashboardEngine.formatScheduleBadge() == nil)
    }

    @Test func recurrencePreservesChanges() throws {
        var course = Course(name: "Test", startDate: now, lectureWeekday: 2, lectureShiftCode: "Ca 2", plannedLectureCount: 3)
        course.events = StudentDashboardEngine.generateRecurringSessions(for: course, semester: nil, referenceDate: now)
        #expect(course.events.count == 3)
        course.events[0].attendanceStatus = .late
        course.events[1].isManuallyEdited = true
        course.events[1].title = "Đã sửa"
        let marked = course.events[0]
        let edited = course.events[1]
        let removedKey = try #require(course.events[2].occurrenceKey)
        course.events.remove(at: 2)
        course.deletedOccurrenceKeys = [removedKey]
        let regenerated = StudentDashboardEngine.generateRecurringSessions(for: course, semester: nil, referenceDate: now)
        #expect(regenerated.count == 2)
        #expect(regenerated.contains(marked))
        #expect(regenerated.contains(edited))
        course.events = regenerated
        #expect(StudentDashboardEngine.generateRecurringSessions(for: course, semester: nil, referenceDate: now) == regenerated)
    }

    @Test func agendaAndFilters() {
        var submitted = event(.deadline)
        submitted.submissionStatus = .submitted
        var completed = event(.exam)
        completed.examStatus = .completed
        let pending = event(.deadline)
        let exam = event(.exam)
        let lecture = event(.lecture)
        let tutorial = event(.tutorial)
        let future = AcademicEvent(title: "Tương lai", kind: .exam, startDate: now.addingTimeInterval(86_400))
        let later = AcademicEvent(title: "Tuần này", kind: .lecture, startDate: now.addingTimeInterval(3 * 86_400))
        let course = Course(name: "Course", alias: "ALIAS", events: [submitted, completed, pending, exam, lecture, tutorial, future, later])
        let semesters = [Semester(name: "HK", academicYear: "2024-2025", courses: [course])]
        let agenda = StudentDashboardEngine.buildAgenda(semesters: semesters, referenceDate: now)
        #expect(Set(agenda.needsAttention.map(\.id)) == Set([pending.id, exam.id, lecture.id, tutorial.id]))
        #expect(Set(agenda.nextTwoDays.map(\.id)).isDisjoint(with: Set(agenda.thisWeek.map(\.id))))
        #expect(StudentDashboardEngine.allEvents(in: semesters, searchQuery: "alias").count == 8)
        #expect(StudentDashboardEngine.allEvents(in: semesters, searchQuery: "Tương lai").map(\.id) == [future.id])
        for filter in ScheduleEventFilter.allCases {
            let found = StudentDashboardEngine.allEvents(in: semesters, filter: filter)
            let expected = course.events.filter { event in
                switch filter {
                case .all: true
                case .lecture: event.kind == .lecture
                case .tutorial: event.kind == .tutorial
                case .deadline: event.kind == .deadline
                case .exam: event.kind == .exam
                case .deadlineAndExam: event.kind == .deadline || event.kind == .exam
                }
            }
            #expect(Set(found.map(\.id)) == Set(expected.map(\.id)))
        }
    }

    @Test func thisWeekStopsAtEndOfSunday() throws {
        var mondayFirstCal = StudentDashboardEngine.hanuCalendar
        mondayFirstCal.firstWeekday = 2

        var sundayFirstCal = StudentDashboardEngine.hanuCalendar
        sundayFirstCal.firstWeekday = 1

        func makeDate(_ year: Int, _ month: Int, _ day: Int, _ hour: Int, _ minute: Int = 0) throws -> Date {
            var comps = DateComponents()
            comps.calendar = mondayFirstCal
            comps.timeZone = mondayFirstCal.timeZone
            comps.year = year
            comps.month = month
            comps.day = day
            comps.hour = hour
            comps.minute = minute
            return try #require(comps.date)
        }

        let wednesdayRef = try makeDate(2026, 12, 30, 10)
        let thuDeadline = AcademicEvent(title: "Thu deadline", kind: .deadline, startDate: try makeDate(2026, 12, 31, 23, 59))
        let friEvent = AcademicEvent(title: "Fri class", kind: .lecture, startDate: try makeDate(2027, 1, 1, 9, 0))
        let sunLateEvent = AcademicEvent(title: "Sun late", kind: .deadline, startDate: try makeDate(2027, 1, 3, 23, 30))
        let monMidnightEvent = AcademicEvent(title: "Mon midnight", kind: .deadline, startDate: try makeDate(2027, 1, 4, 0, 0))
        let monMorningEvent = AcademicEvent(title: "Mon lecture", kind: .lecture, startDate: try makeDate(2027, 1, 4, 7, 10))
        let tueEvent = AcademicEvent(title: "Tue lecture", kind: .lecture, startDate: try makeDate(2027, 1, 5, 9, 30))

        let course = Course(
            name: "Course",
            events: [thuDeadline, friEvent, sunLateEvent, monMidnightEvent, monMorningEvent, tueEvent]
        )
        let semesters = [Semester(name: "HK", academicYear: "2026-2027", courses: [course])]

        let wedAgenda = StudentDashboardEngine.buildAgenda(semesters: semesters, referenceDate: wednesdayRef, calendar: mondayFirstCal)
        #expect(wedAgenda.nextTwoDays.map(\.id) == [thuDeadline.id])
        #expect(wedAgenda.thisWeek.map(\.id) == [friEvent.id, sunLateEvent.id])

        // Đảm bảo vẫn tính Thứ 2 -> Chủ nhật bất kể calendar.firstWeekday = 1 (US).
        let wedUsAgenda = StudentDashboardEngine.buildAgenda(semesters: semesters, referenceDate: wednesdayRef, calendar: sundayFirstCal)
        #expect(wedUsAgenda.thisWeek.map(\.id) == [friEvent.id, sunLateEvent.id])

        // Thứ 7 -> Chủ nhật nằm trong Hai ngày tới, Thứ 2 tuần sau không nằm trong Tuần này.
        let saturdayRef = try makeDate(2027, 1, 2, 10)
        let satAgenda = StudentDashboardEngine.buildAgenda(semesters: semesters, referenceDate: saturdayRef, calendar: mondayFirstCal)
        #expect(satAgenda.nextTwoDays.map(\.id) == [sunLateEvent.id])
        #expect(satAgenda.thisWeek.isEmpty)

        // Chủ nhật -> chỉ hôm nay + ngày mai nằm trong Hai ngày tới, Tuần này rỗng.
        let sundayRef = try makeDate(2027, 1, 3, 10)
        let sunAgenda = StudentDashboardEngine.buildAgenda(semesters: semesters, referenceDate: sundayRef, calendar: mondayFirstCal)
        #expect(sunAgenda.nextTwoDays.map(\.id) == [sunLateEvent.id, monMidnightEvent.id, monMorningEvent.id])
        #expect(sunAgenda.thisWeek.isEmpty)

        // Kiểm tra nhãn khoảng thứ cho cả 7 ngày trong tuần (VI & EN).
        let badgeExpectations: [(day: Int, month: Int, year: Int, vi: String?, en: String?)] = [
            (28, 12, 2026, "T4 – CN", "Wed – Sun"),
            (29, 12, 2026, "T5 – CN", "Thu – Sun"),
            (30, 12, 2026, "T6 – CN", "Fri – Sun"),
            (31, 12, 2026, "T7 – CN", "Sat – Sun"),
            (1, 1, 2027, "CN", "Sun"),
            (2, 1, 2027, nil, nil),
            (3, 1, 2027, nil, nil)
        ]
        for item in badgeExpectations {
            let ref = try makeDate(item.year, item.month, item.day, 10)
            #expect(StudentDashboardEngine.thisWeekRangeBadge(referenceDate: ref, language: .vietnamese, calendar: mondayFirstCal) == item.vi)
            #expect(StudentDashboardEngine.thisWeekRangeBadge(referenceDate: ref, language: .english, calendar: mondayFirstCal) == item.en)
        }
    }

    @Test func csvAndLegacyDefaults() throws {
        let rows = NotionImportService.parseCSVRows(from: "Name,Notes\r\n\"A, B\",\"first\nsecond\"\r\n")
        try #require(rows.count == 1)
        #expect(rows[0]["Name"] == "A, B")
        #expect(rows[0]["Notes"] == "first\nsecond")
        let id = UUID()
        let json = """
        {"semesters":[{"id":"\(UUID())","name":"HK","academicYear":"2025-2026","courses":[{"id":"\(id)","name":"Test"}]}]}
        """
        let data = try JSONDecoder().decode(AppData.self, from: Data(json.utf8))
        let course = try #require(data.semesters.first?.courses.first)
        #expect(data.studentProfile == StudentProfile())
        #expect(data.shiftSchedules == DepartmentShiftTrack.defaultTracks)
        #expect(course.alias == "")
        #expect(course.events.isEmpty)
        #expect(course.notebook == CourseNotebook())
    }

    @Test @MainActor func migration() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let legacy = root.appendingPathComponent("old.json")
        let target = root.appendingPathComponent("new.json")
        let bytes = Data("{}".utf8)
        try bytes.write(to: legacy)
        let migrated = GradeStore.migrateLegacyStoreIfNeeded(from: legacy, to: target)
        #expect(migrated.didMigrate)
        #expect(try Data(contentsOf: legacy) == bytes)
        #expect(try Data(contentsOf: target) == bytes)
        try Data("bad".utf8).write(to: legacy)
        #expect(!GradeStore.migrateLegacyStoreIfNeeded(from: legacy, to: target).didMigrate)
        #expect(try Data(contentsOf: target) == bytes)
        let corrupt = GradeStore.migrateLegacyStoreIfNeeded(from: legacy, to: root.appendingPathComponent("other.json"))
        #expect(!corrupt.didMigrate)
        #expect(corrupt.lockPersistence)
        #expect(corrupt.warning != nil)
    }

    @Test @MainActor func gradesAndAttendanceStrictlyIndependent() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let defaultsSuite = "test.independence.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: defaultsSuite))
        defer { defaults.removePersistentDomain(forName: defaultsSuite) }

        let store = GradeStore(
            storageURL: root.appendingPathComponent("store.json"),
            bookmarkDefaults: defaults
        )
        let semester = store.addSemester(
            name: "Học kỳ 1",
            academicYear: "2026-2027",
            startDate: now.addingTimeInterval(-30 * 86_400),
            endDate: now.addingTimeInterval(60 * 86_400)
        )
        let course = try #require(store.addCourse(
            toSemesterID: semester.id,
            name: "Calculus",
            code: "MAT101",
            group: "01",
            subGroup: "",
            mode: .standard,
            credits: 3,
            alias: "CAL",
            departmentTrackID: DepartmentShiftTrack.fit25ID,
            lectureWeekday: 2,
            lectureShiftCode: "Ca 2",
            plannedLectureCount: 5
        ))
        // Nhập điểm Chuyên cần, Giữa kỳ, Cuối kỳ
        for (idx, score) in [9.0, 8.0, 8.5].enumerated() {
            store.updateComponentScore(courseID: course.id, componentID: course.components[idx].id, score: score)
        }
        let baselineCourse = try #require(store.course(for: course.id))
        let baselineWeighted = store.weightedSummary(for: baselineCourse)
        let baselineSemGPA = store.semesterGPASummary(for: try #require(store.semester(for: semester.id)))
        let baselineCumGPA = store.cumulativeGPASummary()

        // Sinh buổi học, đánh dấu nhiều buổi vắng không phép (đẩy lên trạng thái cấm thi), thêm deadline quá hạn & vắng thi
        _ = store.generateRecurringSessions(forCourseID: course.id, referenceDate: now)
        let generated = try #require(store.course(for: course.id)).events
        #expect(generated.count == 5)
        for ev in generated.prefix(3) {
            store.setAttendanceStatus(courseID: course.id, eventID: ev.id, status: .unexcusedAbsent)
        }
        store.addEvent(toCourseID: course.id, event: AcademicEvent(
            title: "BTL Quá hạn",
            kind: .deadline,
            startDate: now.addingTimeInterval(-3600),
            submissionStatus: .pending
        ))
        store.addEvent(toCourseID: course.id, event: AcademicEvent(
            title: "Final Exam",
            kind: .exam,
            startDate: now.addingTimeInterval(-7200),
            examStatus: .absent
        ))

        let afterCourse = try #require(store.course(for: course.id))
        let attendance = store.attendanceSummary(for: afterCourse, referenceDate: now)
        #expect(attendance.health == .retake)

        // Xác minh bất biến: điểm thành phần Chuyên cần, tổng kết môn và GPA hoàn toàn không bị thay đổi.
        #expect(afterCourse.components[0].score == 9.0)
        #expect(store.weightedSummary(for: afterCourse) == baselineWeighted)
        #expect(store.semesterGPASummary(for: try #require(store.semester(for: semester.id))) == baselineSemGPA)
        #expect(store.cumulativeGPASummary() == baselineCumGPA)
    }

    @Test @MainActor func checklistUndoDeleteOccurrenceAndRiskFilter() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let defaultsSuite = "test.checklist.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: defaultsSuite))
        defer { defaults.removePersistentDomain(forName: defaultsSuite) }

        let store = GradeStore(
            storageURL: root.appendingPathComponent("store.json"),
            bookmarkDefaults: defaults
        )
        let semester = store.addSemester(
            name: "Học kỳ 1",
            academicYear: "2026-2027",
            startDate: now,
            endDate: now.addingTimeInterval(60 * 86_400)
        )
        let risky = try #require(store.addCourse(
            toSemesterID: semester.id,
            name: "Enterprise Information Systems",
            code: "FIT301",
            group: "01",
            subGroup: "",
            mode: .standard,
            alias: "EIS",
            lectureWeekday: 2,
            lectureShiftCode: "Ca 2",
            plannedLectureCount: 3
        ))
        let safe = try #require(store.addCourse(
            toSemesterID: semester.id,
            name: "Data Structures",
            code: "FIT201",
            group: "01",
            subGroup: "",
            mode: .standard,
            alias: "DSA",
            plannedLectureCount: 10
        ))

        // Sinh 3 buổi, xóa buổi đầu và kiểm tra sinh lại không tạo lại buổi đã xóa
        _ = store.generateRecurringSessions(forCourseID: risky.id, referenceDate: now)
        let firstGenerated = try #require(store.course(for: risky.id)?.events.first)
        store.deleteEvent(courseID: risky.id, eventID: firstGenerated.id)
        _ = store.generateRecurringSessions(forCourseID: risky.id, referenceDate: now)
        #expect(store.course(for: risky.id)?.events.count == 2)

        // Đánh dấu vắng không phép để đẩy sang nguy cơ chuyên cần
        let remainingSession = try #require(store.course(for: risky.id)?.events.first)
        store.setAttendanceStatus(courseID: risky.id, eventID: remainingSession.id, status: .unexcusedAbsent)

        let deadline = AcademicEvent(title: "Midterm Report", kind: .deadline, startDate: now.addingTimeInterval(86_400))
        store.addEvent(toCourseID: risky.id, event: deadline)
        store.addChecklistItem(courseID: risky.id, eventID: deadline.id, title: "Viết chương 1")
        store.addChecklistItem(courseID: risky.id, eventID: deadline.id, title: "Nộp PDF")

        let itemID = try #require(store.course(for: risky.id)?.events.first(where: { $0.id == deadline.id })?.checklist.first?.id)
        store.toggleChecklistItem(courseID: risky.id, eventID: deadline.id, itemID: itemID)
        let afterToggle = try #require(store.course(for: risky.id)?.events.first(where: { $0.id == deadline.id }))
        #expect(afterToggle.checklistProgress.completed == 1)
        #expect(afterToggle.checklistProgress.total == 2)

        store.undo()
        let afterUndo = try #require(store.course(for: risky.id)?.events.first(where: { $0.id == deadline.id }))
        #expect(afterUndo.checklistProgress.completed == 0)

        let currentSem = try #require(store.semester(for: semester.id))
        let atRisk = store.filteredAndSortedCourses(in: currentSem, filter: .attendanceRisk, sortOrder: .defaultOrder)
        #expect(atRisk.map(\.id) == [risky.id])
        #expect(!atRisk.map(\.id).contains(safe.id))

        // Tìm theo alias và tên sự kiện
        let byAlias = store.filteredAndSortedCourses(in: currentSem, filter: .all, sortOrder: .defaultOrder, searchQuery: "EIS")
        #expect(byAlias.map(\.id) == [risky.id])
        let byEvent = store.filteredAndSortedCourses(in: currentSem, filter: .all, sortOrder: .defaultOrder, searchQuery: "Midterm Report")
        #expect(byEvent.map(\.id) == [risky.id])
    }

    @Test @MainActor func notionCSVAndJSONImportIntegration() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let defaultsSuite = "test.notion.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: defaultsSuite))
        defer { defaults.removePersistentDomain(forName: defaultsSuite) }

        let store = GradeStore(
            storageURL: root.appendingPathComponent("store.json"),
            bookmarkDefaults: defaults
        )

        let mainCSV = """
        Tên môn,Mã môn,Alias,Khoa,Kỳ Học,Năm Học,Nhóm,Tổ,Giảng viên (Lecture),Ca (Lecture),Phòng (Lecture),Tổng Lecture,Tổng Tutorials,Enrollment Key
        Enterprise Information Systems,FIT301,EIS,"FIT (2,5)",Học kỳ 1,2026-2027,01,02,Thầy A,Ca 2,C402,15,15,EIS2026
        Chạy bền,PE101,CB,"GDTC - QP (2)",Học kỳ 1,2026-2027,02,,Cô B,Ca 4-5,Sân vận động,10,0,
        [TEMP DUPLICATE - SAFE TO TRASH],TMP,TMP,"FIT (2,5)",Học kỳ 1,2026-2027,,,,,,,,
        """
        let logCSV = """
        Buổi,Môn học,Loại,Thời gian,Trạng thái,Trạng thái nộp,Nộp trên,Link
        EIS - Lecture 01,"Enterprise Information Systems (https://www.notion.so/abc123)",Lí thuyết,15/09/2026,Có mặt,,,
        EIS - Lecture 01,"Enterprise Information Systems (https://www.notion.so/abc123)",Lí thuyết,15/09/2026 14:00,Có mặt,,,
        EIS Midterm Assignment,"Enterprise Information Systems (https://www.notion.so/abc123)",Deadline,20/10/2026 23:59,,Đã nộp,LMS,https://lms.hanu.vn/assign/1
        Final Exam EIS,"Enterprise Information Systems (https://www.notion.so/abc123)",Thi,15/12/2026 07:10 → 09:15,Vắng thi,,,
        [TEMP DUPLICATE - SAFE TO TRASH],EIS,Lí thuyết,16/09/2026,Có mặt,,,
        """

        let preview = try NotionImportService.buildPreview(
            from: [
                ("Main Database.csv", Data(mainCSV.utf8)),
                ("Nhật ký điểm danh & deadlines.csv", Data(logCSV.utf8))
            ],
            against: store.data
        )
        #expect(preview.newSemesterCount == 1)
        #expect(preview.newCourseCount == 2)
        #expect(preview.newEventCount == 4)
        #expect(preview.skippedTempRecords == 2)

        let result = store.applyNotionImport(preview)
        #expect(result.createdCourses == 2)
        #expect(result.createdEvents == 4)

        let eis = try #require(store.data.semesters.first?.courses.first(where: { $0.alias == "EIS" }))
        let pe = try #require(store.data.semesters.first?.courses.first(where: { $0.alias == "CB" }))
        #expect(eis.departmentTrackID == DepartmentShiftTrack.fit25ID)
        #expect(eis.notebook.enrollmentKey == "EIS2026")
        #expect(eis.excludeFromCumulativeGPA == false)
        #expect(pe.departmentTrackID == DepartmentShiftTrack.gdtcQP2ID)
        #expect(pe.excludeFromCumulativeGPA == true)
        #expect(eis.events.count == 4)
        #expect(eis.events.first(where: { $0.kind == .deadline })?.submissionStatus == .submitted)
        #expect(eis.events.first(where: { $0.kind == .exam })?.examStatus == .absent)

        // Nhập lại cùng dữ liệu -> không tạo trùng sự kiện
        let secondPreview = try NotionImportService.buildPreview(
            from: [
                ("Main Database.csv", Data(mainCSV.utf8)),
                ("Nhật ký điểm danh & deadlines.csv", Data(logCSV.utf8))
            ],
            against: store.data
        )
        #expect(secondPreview.newEventCount == 0)
        #expect(secondPreview.skippedDuplicateEventCount == 4)

        // Kiểm tra định dạng JSON xuất từ Notion
        let jsonExport = """
        [
          {
            "Tên môn": "Special Subject 1",
            "Mã môn": "FIT401",
            "Alias": "SS1",
            "Khoa": "FIT (2,5)",
            "Kỳ Học": "Học kỳ 1",
            "Năm Học": "2026-2027"
          }
        ]
        """
        let jsonPreview = try NotionImportService.buildPreview(
            from: [("main.json", Data(jsonExport.utf8))],
            against: store.data
        )
        #expect(jsonPreview.newCourseCount == 1)
    }

    @Test func symbolMergePreservesIndependentEditAndReset() throws {
        var baseCourse = Course(name: "Sample")
        baseCourse.symbolName = "book"
        let base = AppData(semesters: [Semester(name: "Test", academicYear: "2026", courses: [baseCourse])])
        var local = base
        var remote = base
        local.semesters[0].courses[0].alias = "NEW"
        remote.semesters[0].courses[0].symbolName = "star"
        let merged = AppDataMerger.mergeThreeWay(base: base, local: local, remote: remote)
        #expect(merged.semesters[0].courses[0].symbolName == "star")
        #expect(merged.semesters[0].courses[0].alias == "NEW")
        let reversed = AppDataMerger.mergeThreeWay(base: base, local: remote, remote: local)
        #expect(reversed.semesters[0].courses[0].symbolName == "star")
        #expect(reversed.semesters[0].courses[0].alias == "NEW")
        remote.semesters[0].courses[0].symbolName = nil
        let reset = AppDataMerger.mergeThreeWay(base: base, local: local, remote: remote)
        #expect(reset.semesters[0].courses[0].symbolName == nil)
        let resetReversed = AppDataMerger.mergeThreeWay(base: base, local: remote, remote: local)
        #expect(resetReversed.semesters[0].courses[0].symbolName == nil)
    }

    @Test func regeneratingUnchangedSessionsPreservesTimestamps() {
        var course = Course(name: "Test", startDate: now, lectureWeekday: 2, lectureShiftCode: "Ca 2", plannedLectureCount: 3)
        course.events = StudentDashboardEngine.generateRecurringSessions(for: course, semester: nil, referenceDate: now)
        #expect(!course.events.isEmpty)
        let regenerated = StudentDashboardEngine.generateRecurringSessions(for: course, semester: nil, referenceDate: now.addingTimeInterval(60))
        #expect(regenerated == course.events)
    }

    @Test func threeWayAndTwoWayMergePreservesIndependentEdits() throws {
        let semID = UUID()
        let courseID = UUID()
        let evKeepID = UUID()
        let evDeleteOrEditID = UUID()
        let evDeleteUnchangedID = UUID()
        let t0 = Date(timeIntervalSince1970: 1_700_000_000)
        let t1 = t0.addingTimeInterval(600)

        let baseCourse = Course(
            id: courseID,
            name: "Web Engineering",
            code: "FIT310",
            mode: .standard,
            components: [
                GradeComponent(id: UUID(), name: "Chuyên cần", weightPercent: 10, score: nil),
                GradeComponent(id: UUID(), name: "Giữa kỳ", weightPercent: 30, score: 7.0),
                GradeComponent(id: UUID(), name: "Cuối kỳ", weightPercent: 60, score: nil)
            ],
            events: [
                AcademicEvent(id: evKeepID, title: "Lec 01", kind: .lecture, startDate: t0, attendanceStatus: .unmarked, updatedAt: t0),
                AcademicEvent(id: evDeleteOrEditID, title: "Lec 02", kind: .lecture, startDate: t0.addingTimeInterval(86_400), attendanceStatus: .unmarked, updatedAt: t0),
                AcademicEvent(id: evDeleteUnchangedID, title: "Lec 03", kind: .lecture, startDate: t0.addingTimeInterval(172_800), attendanceStatus: .unmarked, updatedAt: t0)
            ],
            notebook: CourseNotebook(enrollmentKey: "OLD", notes: "Base", updatedAt: t0)
        )
        let baseData = AppData(
            semesters: [Semester(id: semID, name: "HK1", academicYear: "2026-2027", courses: [baseCourse])]
        )

        // Máy Local: nhập thêm điểm Cuối kỳ + xóa evDeleteOrEditID & evDeleteUnchangedID + sinh 1 buổi occurrenceKey
        var localData = baseData
        localData.semesters[0].courses[0].components[2].score = 8.5
        localData.semesters[0].courses[0].events.removeAll { $0.id == evDeleteOrEditID || $0.id == evDeleteUnchangedID }
        localData.semesters[0].courses[0].events.append(
            AcademicEvent(
                id: UUID(),
                title: "Web - Lecture 04",
                kind: .lecture,
                startDate: t0.addingTimeInterval(259_200),
                attendanceStatus: .unmarked,
                occurrenceKey: "lecture:2026-09-14:s2",
                updatedAt: t0
            )
        )

        // Máy Remote: không sửa điểm, nhưng điểm danh evKeepID + sửa evDeleteOrEditID + sửa notebook + sinh cùng occurrenceKey (khác UUID) + sửa hồ sơ
        var remoteData = baseData
        remoteData.studentProfile = StudentProfile(fullName: "Nguyễn Văn A", studentID: "2201040001", className: "2C-22", updatedAt: t1)
        remoteData.semesters[0].courses[0].events[0].attendanceStatus = .present
        remoteData.semesters[0].courses[0].events[0].updatedAt = t1
        remoteData.semesters[0].courses[0].events[1].attendanceStatus = .late
        remoteData.semesters[0].courses[0].events[1].updatedAt = t1
        remoteData.semesters[0].courses[0].events.append(
            AcademicEvent(
                id: UUID(),
                title: "Web - Lecture 04",
                kind: .lecture,
                startDate: t0.addingTimeInterval(259_200),
                attendanceStatus: .present,
                occurrenceKey: "lecture:2026-09-14:s2",
                updatedAt: t1
            )
        )
        remoteData.semesters[0].courses[0].notebook.enrollmentKey = "NEW-KEY"
        remoteData.semesters[0].courses[0].notebook.updatedAt = t1

        #expect(remoteData.isEffectivelyEmpty == false)
        let profileOnly = AppData(studentProfile: StudentProfile(fullName: "SV"))
        #expect(profileOnly.isEffectivelyEmpty == false)

        let merged = AppDataMerger.mergeThreeWay(base: baseData, local: localData, remote: remoteData)
        let mergedCourse = try #require(merged.semesters.first?.courses.first)

        // Điểm số từ Local được giữ nguyên
        #expect(mergedCourse.components[2].score == 8.5)
        // Điểm danh & sổ tay & hồ sơ từ Remote được giữ nguyên
        #expect(merged.studentProfile.fullName == "Nguyễn Văn A")
        #expect(mergedCourse.notebook.enrollmentKey == "NEW-KEY")
        #expect(mergedCourse.events.first(where: { $0.id == evKeepID })?.attendanceStatus == .present)
        // Xóa trên Local + không đổi trên Remote -> chấp nhận xóa
        #expect(mergedCourse.events.contains(where: { $0.id == evDeleteUnchangedID }) == false)
        // Xóa trên Local + đã sửa trên Remote -> bảo toàn bản sửa
        #expect(mergedCourse.events.first(where: { $0.id == evDeleteOrEditID })?.attendanceStatus == .late)
        // Cùng occurrenceKey khác UUID giữa 2 máy -> gộp thành 1 buổi và giữ trạng thái đã điểm danh
        let occMatches = mergedCourse.events.filter { $0.occurrenceKey == "lecture:2026-09-14:s2" }
        #expect(occMatches.count == 1)
        #expect(occMatches.first?.attendanceStatus == .present)
    }

    @Test func auditRegressionsShiftChangeNotionParsingAndEventFieldMerge() throws {
        // 1. Đổi ca học và sinh lại lịch: dọn sạch buổi tự sinh chưa điểm danh của ca cũ, giữ buổi đã điểm danh
        var course = Course(name: "Algorithms", alias: "ALG", startDate: now, lectureWeekday: 2, lectureShiftCode: "Ca 2", plannedLectureCount: 3)
        course.events = StudentDashboardEngine.generateRecurringSessions(for: course, semester: nil, referenceDate: now)
        #expect(course.events.count == 3)
        course.events[0].attendanceStatus = .present
        let preservedID = course.events[0].id

        course.lectureShiftCode = "Ca 4-5"
        let regenerated = StudentDashboardEngine.generateRecurringSessions(for: course, semester: nil, referenceDate: now)
        #expect(regenerated.count == 3)
        #expect(regenerated.contains(where: { $0.id == preservedID && $0.attendanceStatus == .present }))
        #expect(regenerated.filter { $0.attendanceStatus == .unmarked }.allSatisfy { ($0.occurrenceKey ?? "").contains(":s4-5") })

        // 2. CSV tiếng Anh: "Unexcused Absence" không bị nhận nhầm thành excusedAbsent; cảnh báo ngoặc kép chưa đóng
        let cal = StudentDashboardEngine.hanuCalendar
        let sem1Start = try #require(cal.date(from: DateComponents(year: 2025, month: 9, day: 1)))
        let sem1End = try #require(cal.date(from: DateComponents(year: 2025, month: 12, day: 31)))
        let sem2Start = try #require(cal.date(from: DateComponents(year: 2026, month: 2, day: 1)))
        let sem2End = try #require(cal.date(from: DateComponents(year: 2026, month: 5, day: 31)))

        var multiSemData = AppData(semesters: [
            Semester(name: "HK1", academicYear: "2025-2026", courses: [Course(name: "Calculus", code: "MAT101", alias: "CAL")], startDate: sem1Start, endDate: sem1End),
            Semester(name: "HK2", academicYear: "2025-2026", courses: [Course(name: "Calculus", code: "MAT101", alias: "CAL")], startDate: sem2Start, endDate: sem2End)
        ])
        let englishLogCSV = """
        Buổi,Môn học,Loại,Thời gian,Trạng thái
        CAL - Lecture 01,Calculus,Lecture,10/03/2026 07:10,Unexcused Absence
        CAL - Lecture 02,Calculus,Lecture,17/03/2026 07:10,Excused Absence
        """
        let preview = try NotionImportService.buildPreview(
            from: [("log.csv", Data(englishLogCSV.utf8))],
            against: multiSemData
        )
        _ = NotionImportService.applyImport(preview: preview, into: &multiSemData)
        // Ngày 10/03/2026 và 17/03/2026 phải gắn vào HK2, không gắn nhầm sang HK1
        #expect(multiSemData.semesters[0].courses[0].events.isEmpty)
        #expect(multiSemData.semesters[1].courses[0].events.count == 2)
        #expect(multiSemData.semesters[1].courses[0].events[0].attendanceStatus == .unexcusedAbsent)
        #expect(multiSemData.semesters[1].courses[0].events[1].attendanceStatus == .excusedAbsent)

        let brokenCSV = "Name,Notes\n\"Unclosed,hello"
        #expect(NotionImportService.parseCSVRowsValidated(from: brokenCSV).hadUnclosedQuote == true)

        // 3. Merge từng trường của sự kiện: máy 1 đổi giờ/phòng, máy 2 điểm danh sau đó -> giữ cả hai
        let evID = UUID()
        let t0 = Date(timeIntervalSince1970: 1_700_000_000)
        let t1 = t0.addingTimeInterval(300)
        let t2 = t0.addingTimeInterval(600)
        let baseEvent = AcademicEvent(id: evID, title: "Lec 1", kind: .lecture, startDate: t0, roomOverride: "C402", attendanceStatus: .unmarked, updatedAt: t0)
        let baseCourse = Course(
            id: UUID(),
            name: "SE",
            components: [GradeComponent(id: UUID(), name: "GK", weightPercent: 100, score: 7.0)],
            events: [baseEvent],
            lastGradeUpdatedAt: t0
        )
        let semID = UUID()
        let baseApp = AppData(semesters: [Semester(id: semID, name: "HK1", academicYear: "2026-2027", courses: [baseCourse])])

        var localApp = baseApp
        localApp.semesters[0].courses[0].events[0].roomOverride = "C808"
        localApp.semesters[0].courses[0].events[0].startDate = t0.addingTimeInterval(3600)
        localApp.semesters[0].courses[0].events[0].updatedAt = t1

        var remoteApp = baseApp
        remoteApp.semesters[0].courses[0].events[0].attendanceStatus = .present
        remoteApp.semesters[0].courses[0].events[0].updatedAt = t2
        remoteApp.semesters[0].courses[0].components[0].score = 8.0
        remoteApp.semesters[0].courses[0].lastGradeUpdatedAt = t2

        let merged3 = AppDataMerger.mergeThreeWay(base: baseApp, local: localApp, remote: remoteApp)
        let mergedEv = try #require(merged3.semesters[0].courses[0].events.first)
        #expect(mergedEv.roomOverride == "C808")
        #expect(mergedEv.startDate == t0.addingTimeInterval(3600))
        #expect(mergedEv.attendanceStatus == .present)

        // 4. Gộp 2 chiều (không baseline): máy Remote sửa điểm 7->8 (lastGradeUpdatedAt mới hơn) không bị bản Local chỉ điểm danh ghi đè
        let merged2 = AppDataMerger.merge(local: localApp, remote: remoteApp)
        #expect(merged2.semesters[0].courses[0].components[0].score == 8.0)

        // 5. Thực tế Notion: tag kép "Deadline, Thi" + Trạng thái nộp = "Đã Nộp", và bỏ qua dòng "[TEMP DUPLICATE - SAFE TO TRASH]"
        let realWorldNotionCSV = """
        Buổi,Môn học,Loại,Thời gian,Trạng thái,Trạng thái nộp
        (Submission & Interview) E-Business,E-Business,"Deadline, Thi",08/12/2026 14:00 -> 15:30,None,Đã Nộp
        [TEMP DUPLICATE - SAFE TO TRASH],E-Business,Lecture,09/12/2026 07:10,None,None
        """
        let mixedPreview = try NotionImportService.buildPreview(
            from: [
                ("main.csv", Data("Tên môn,Mã môn,Kỳ Học\nE-Business,61FIT3EBU,Fall 2026\n[TEMP DUPLICATE - SAFE TO TRASH],TEMP,Fall 2026\n".utf8)),
                ("log.csv", Data(realWorldNotionCSV.utf8))
            ],
            against: AppData()
        )
        #expect(mixedPreview.newCourseCount == 1)
        #expect(mixedPreview.newEventCount == 1)
        let importedSubmission = try #require(mixedPreview.events.first)
        #expect(importedSubmission.kind == .deadline)
        #expect(importedSubmission.submissionStatus == .submitted)
    }

    @Test("Không trừ chuyên cần cục bộ khi bấm vắng CP/KP")
    @MainActor
    func exemptAbsenceDoesNotDeductAttendancePenalty() throws {
        let store = GradeStore(storageURL: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        let sem = store.addSemester(name: "Fall 2026", academicYear: "2026-2027")
        let course = try #require(
            store.addCourse(
                toSemesterID: sem.id,
                name: "Test",
                code: "TST101",
                group: "",
                subGroup: "",
                mode: .standard,
                plannedLectureCount: 10,
                absenceLimitPercent: 20,
                excusedAbsencePenaltyWeight: 0.5
            )
        )
        let e1 = AcademicEvent(title: "Buổi 1", kind: .lecture, startDate: .now, attendanceStatus: .present)
        let e2 = AcademicEvent(title: "Buổi 2", kind: .lecture, startDate: .now.addingTimeInterval(3600))
        let e3 = AcademicEvent(title: "Buổi 3", kind: .lecture, startDate: .now.addingTimeInterval(7200))
        store.addEvent(toCourseID: course.id, event: e1)
        store.addEvent(toCourseID: course.id, event: e2)
        store.addEvent(toCourseID: course.id, event: e3)

        // Vắng không phép có trừ 0 phạt (Không trừ CC) + Vắng có phép có trừ 0 phạt (Không trừ CC)
        store.setAttendanceStatus(courseID: course.id, eventID: e2.id, status: .unexcusedAbsent, exemptFromPenalty: true)
        store.setAttendanceStatus(courseID: course.id, eventID: e3.id, status: .excusedAbsent, exemptFromPenalty: true)

        let updated = try #require(store.course(for: course.id))
        let summary = StudentDashboardEngine.calculateAttendance(for: updated, semester: sem)
        #expect(summary.unexcusedCount == 1)
        #expect(summary.excusedCount == 1)
        #expect(summary.penaltyUsed == 0.0)
        #expect(summary.canSkipCount == 2)
        #expect(summary.attendanceRateOnMarked == 1.0)

        // Khi chuyển sang Có mặt, cờ exemptFromAttendancePenalty phải tự reset về false
        store.setAttendanceStatus(courseID: course.id, eventID: e2.id, status: .present)
        let resetCourse = try #require(store.course(for: course.id))
        let resetEvent = try #require(resetCourse.events.first { $0.id == e2.id })
        #expect(resetEvent.exemptFromAttendancePenalty == false)
    }

    @Test("Tương thích ngược JSON cũ và gộp 3 chiều sự kiện cả ngày")
    func calendarAllDayEventDecodingAndThreeWayMerge() throws {
        // 1. JSON cũ không có calendarEvents vẫn giải mã được thành mảng rỗng
        let legacyJSON = Data("{\"semesters\":[]}".utf8)
        let decodedLegacy = try JSONDecoder().decode(AppData.self, from: legacyJSON)
        #expect(decodedLegacy.calendarEvents.isEmpty)

        // 2. Gộp 3 chiều giữ sửa đổi độc lập và tôn trọng thao tác xóa
        let cal = StudentDashboardEngine.hanuCalendar
        let d1 = try #require(cal.date(from: DateComponents(year: 2026, month: 2, day: 2)))
        let d2 = try #require(cal.date(from: DateComponents(year: 2026, month: 2, day: 15)))
        let d3 = try #require(cal.date(from: DateComponents(year: 2026, month: 4, day: 30)))
        let t0 = Date(timeIntervalSince1970: 1_700_000_000)
        let t1 = t0.addingTimeInterval(300)

        let keepEv = CalendarAllDayEvent(id: UUID(), title: "Nghỉ Tết", startDate: d1, endDate: d2, isHoliday: true, updatedAt: t0, calendar: cal)
        let deleteEv = CalendarAllDayEvent(id: UUID(), title: "Hội nghị", startDate: d3, endDate: d3, isHoliday: false, updatedAt: t0, calendar: cal)
        let base = AppData(calendarEvents: [keepEv, deleteEv])

        var local = base
        local.calendarEvents.removeAll { $0.id == deleteEv.id }

        var remote = base
        remote.calendarEvents[0].title = "Nghỉ Tết Nguyên đán"
        remote.calendarEvents[0].updatedAt = t1
        let addedRemote = CalendarAllDayEvent(id: UUID(), title: "Quốc tế Lao động", startDate: d3, endDate: d3, isHoliday: true, updatedAt: t1, calendar: cal)
        remote.calendarEvents.append(addedRemote)

        let merged = AppDataMerger.mergeThreeWay(base: base, local: local, remote: remote)
        #expect(merged.calendarEvents.contains { $0.id == deleteEv.id } == false)
        #expect(merged.calendarEvents.first { $0.id == keepEv.id }?.title == "Nghỉ Tết Nguyên đán")
        #expect(merged.calendarEvents.contains { $0.id == addedRemote.id })

        // 3. Dữ liệu trùng UUID không gây crash và chọn bản mới hơn theo updatedAt
        let dupID = UUID()
        let olderDup = CalendarAllDayEvent(id: dupID, title: "Bản cũ", startDate: d1, endDate: d1, isHoliday: false, updatedAt: t0, calendar: cal)
        let newerDup = CalendarAllDayEvent(id: dupID, title: "Bản mới", startDate: d1, endDate: d1, isHoliday: false, updatedAt: t1, calendar: cal)
        let dedupMerged = AppDataMerger.mergeThreeWay(
            base: AppData(calendarEvents: [olderDup, newerDup]),
            local: AppData(calendarEvents: [olderDup, newerDup]),
            remote: AppData(calendarEvents: [olderDup, newerDup])
        )
        #expect(dedupMerged.calendarEvents.count == 1)
        #expect(dedupMerged.calendarEvents.first?.title == "Bản mới")
    }

    @Test("Sinh lịch né ngày nghỉ lễ/Tết và vẫn đủ số buổi")
    func generateRecurringSessionsSkipsHolidays() throws {
        let cal = StudentDashboardEngine.hanuCalendar
        let start = try #require(cal.date(from: DateComponents(year: 2026, month: 1, day: 20))) // Thứ 3
        let holidayStart = try #require(cal.date(from: DateComponents(year: 2026, month: 2, day: 1)))
        let holidayEnd = try #require(cal.date(from: DateComponents(year: 2026, month: 2, day: 14)))
        let tet = CalendarAllDayEvent(
            title: "Nghỉ Tết",
            startDate: holidayStart,
            endDate: holidayEnd,
            isHoliday: true,
            calendar: cal
        )
        let course = Course(
            name: "Calculus",
            alias: "CAL",
            startDate: start,
            lectureWeekday: 3, // Thứ 3
            lectureShiftCode: "Ca 2",
            plannedLectureCount: 4
        )
        let generated = StudentDashboardEngine.generateRecurringSessions(
            for: course,
            semester: nil,
            holidays: [tet],
            calendar: cal,
            referenceDate: start
        )
        #expect(generated.count == 4)
        #expect(generated.allSatisfy { !tet.contains(day: $0.startDate, calendar: cal) })
    }

    @Test("Đổi lịch hàng loạt giữ nguyên điểm danh/ghi chú và hoàn tác 1 bước")
    @MainActor
    func bulkSessionEditPreservesFollowingMetadataAndSupportsUndo() throws {
        let cal = StudentDashboardEngine.hanuCalendar
        let store = GradeStore(storageURL: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        let sem = store.addSemester(name: "Spring 2026", academicYear: "2025-2026")
        let course = try #require(store.addCourse(toSemesterID: sem.id, name: "Networks", code: "NET101", group: "", subGroup: "", mode: .standard))

        let s1Start = try #require(cal.date(from: DateComponents(year: 2026, month: 3, day: 2, hour: 7, minute: 10)))
        let s2Start = try #require(cal.date(from: DateComponents(year: 2026, month: 3, day: 9, hour: 7, minute: 10)))
        let s3Start = try #require(cal.date(from: DateComponents(year: 2026, month: 3, day: 16, hour: 7, minute: 10)))

        let e1 = AcademicEvent(title: "Lec 1", kind: .lecture, startDate: s1Start, endDate: s1Start.addingTimeInterval(5400), roomOverride: "C401")
        let e2 = AcademicEvent(title: "Lec 2 (giữ tên)", kind: .lecture, startDate: s2Start, endDate: s2Start.addingTimeInterval(5400), roomOverride: "C401", attendanceStatus: .present, notes: "Quan trọng")
        let e3 = AcademicEvent(title: "Lec 3", kind: .lecture, startDate: s3Start, endDate: s3Start.addingTimeInterval(5400), roomOverride: "C401")
        store.addEvent(toCourseID: course.id, event: e1)
        store.addEvent(toCourseID: course.id, event: e2)
        store.addEvent(toCourseID: course.id, event: e3)

        var updatedE1 = e1
        updatedE1.startDate = try #require(cal.date(from: DateComponents(year: 2026, month: 3, day: 3, hour: 9, minute: 15)))
        updatedE1.endDate = updatedE1.startDate.addingTimeInterval(5400)
        updatedE1.roomOverride = "C505"

        store.updateEventWithScope(courseID: course.id, original: e1, updated: updatedE1, scope: .thisAndFollowing, calendar: cal)

        let afterEvents = try #require(store.course(for: course.id)).events
        let afterE2 = try #require(afterEvents.first { $0.id == e2.id })
        #expect(afterE2.title == "Lec 2 (giữ tên)")
        #expect(afterE2.attendanceStatus == .present)
        #expect(afterE2.notes == "Quan trọng")
        #expect(afterE2.roomOverride == "C505")
        #expect(cal.component(.hour, from: afterE2.startDate) == 9)
        #expect(cal.component(.minute, from: afterE2.startDate) == 15)

        // Hoàn tác 1 bước khôi phục lại toàn bộ chuỗi
        store.undo()
        let undoneE2 = try #require(store.course(for: course.id)?.events.first { $0.id == e2.id })
        #expect(undoneE2.roomOverride == "C401")
        #expect(cal.component(.hour, from: undoneE2.startDate) == 7)
    }

    @Test("Dồn lịch +1 tuần né kỳ nghỉ 2 tuần Tết và xử lý trùng ngày nghỉ 1 bước undo")
    @MainActor
    func shiftSessionsByOneWeekAndHolidayConflictResolution() throws {
        let cal = StudentDashboardEngine.hanuCalendar
        let store = GradeStore(storageURL: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        let sem = store.addSemester(name: "Spring 2026", academicYear: "2025-2026")
        let course = try #require(store.addCourse(toSemesterID: sem.id, name: "SE", code: "SE201", group: "", subGroup: "", mode: .standard))

        let tetStart = try #require(cal.date(from: DateComponents(year: 2026, month: 2, day: 1)))
        let tetEnd = try #require(cal.date(byAdding: .day, value: 13, to: tetStart))
        let tet = CalendarAllDayEvent(
            title: "Nghỉ Tết 2 tuần",
            startDate: tetStart,
            endDate: tetEnd,
            isHoliday: true,
            calendar: cal
        )
        store.addCalendarAllDayEvent(tet, calendar: cal)

        let tut1 = AcademicEvent(title: "Tut 1", kind: .tutorial, startDate: try #require(cal.date(from: DateComponents(year: 2026, month: 1, day: 27, hour: 13, minute: 30))))
        let tut2 = AcademicEvent(title: "Tut 2", kind: .tutorial, startDate: try #require(cal.date(from: DateComponents(year: 2026, month: 2, day: 3, hour: 13, minute: 30))))
        let tut3 = AcademicEvent(title: "Tut 3", kind: .tutorial, startDate: try #require(cal.date(from: DateComponents(year: 2026, month: 2, day: 10, hour: 13, minute: 30))))
        let tut4 = AcademicEvent(title: "Tut 4", kind: .tutorial, startDate: try #require(cal.date(from: DateComponents(year: 2026, month: 2, day: 17, hour: 13, minute: 30))))
        store.addEvent(toCourseID: course.id, event: tut1)
        store.addEvent(toCourseID: course.id, event: tut2)
        store.addEvent(toCourseID: course.id, event: tut3)
        store.addEvent(toCourseID: course.id, event: tut4)

        // 1. Phát hiện trùng ngày nghỉ
        let conflicts = store.holidayConflicts(for: tet, calendar: cal)
        #expect(conflicts.items.count == 2) // tut2 và tut3

        // 2. Dời các buổi trùng thoát khỏi kỳ nghỉ trong 1 bước undo
        let resolved = store.shiftSessionsConflictingWithHoliday(tet, calendar: cal)
        #expect(resolved.shiftedCount == 3) // tut2, tut3, tut4
        let afterConflict = try #require(store.course(for: course.id)).events
        let d2 = try #require(afterConflict.first { $0.id == tut2.id }).startDate
        let d3 = try #require(afterConflict.first { $0.id == tut3.id }).startDate
        let d4 = try #require(afterConflict.first { $0.id == tut4.id }).startDate
        #expect(cal.component(.day, from: d2) == 17 && cal.component(.month, from: d2) == 2)
        #expect(cal.component(.day, from: d3) == 24 && cal.component(.month, from: d3) == 2)
        #expect(cal.component(.day, from: d4) == 3 && cal.component(.month, from: d4) == 3)

        store.undo()
        let revertedD2 = try #require(store.course(for: course.id)?.events.first { $0.id == tut2.id }).startDate
        #expect(cal.component(.day, from: revertedD2) == 3 && cal.component(.month, from: revertedD2) == 2)

        // 3. Dời thủ công tut1 sang tuần sau -> tự nhảy qua 2 tuần Tết tới 17/02
        let manualShift = store.shiftSessionsByOneWeek(courseID: course.id, eventID: tut1.id, scope: .thisAndFollowing, calendar: cal)
        #expect(manualShift.shiftedCount == 4)
        #expect(manualShift.skippedHolidayWeeks >= 2)
        let afterManual = try #require(store.course(for: course.id)).events
        let m1 = try #require(afterManual.first { $0.id == tut1.id }).startDate
        let m2 = try #require(afterManual.first { $0.id == tut2.id }).startDate
        #expect(cal.component(.day, from: m1) == 17 && cal.component(.month, from: m1) == 2)
        #expect(m2 > m1)

        // 4. Dời riêng 1 buổi khi tuần kế tiếp đã có buổi cùng loại giữ nguyên -> tự nhảy thêm 1 tuần để tránh đè nhau
        let isolatedCourse = try #require(store.addCourse(toSemesterID: sem.id, name: "DB", code: "DB201", group: "", subGroup: "", mode: .standard))
        let w1 = AcademicEvent(title: "Lec 1", kind: .lecture, startDate: try #require(cal.date(from: DateComponents(year: 2026, month: 3, day: 2, hour: 9, minute: 0))), endDate: try #require(cal.date(from: DateComponents(year: 2026, month: 3, day: 2, hour: 10, minute: 30))))
        let w2 = AcademicEvent(title: "Lec 2", kind: .lecture, startDate: try #require(cal.date(from: DateComponents(year: 2026, month: 3, day: 9, hour: 9, minute: 0))), endDate: try #require(cal.date(from: DateComponents(year: 2026, month: 3, day: 9, hour: 10, minute: 30))))
        store.addEvent(toCourseID: isolatedCourse.id, event: w1)
        store.addEvent(toCourseID: isolatedCourse.id, event: w2)
        store.shiftSessionsByOneWeek(courseID: isolatedCourse.id, eventID: w1.id, scope: .thisOnly, calendar: cal)
        let afterSingle = try #require(store.course(for: isolatedCourse.id)).events
        let shiftedW1 = try #require(afterSingle.first { $0.id == w1.id }).startDate
        #expect(cal.component(.day, from: shiftedW1) == 16 && cal.component(.month, from: shiftedW1) == 3)
    }

    @Test("Bảng điều khiển gom checklist quá hạn và việc sắp tới đúng quy tắc")
    func buildAgendaSeparatesOverdueAndUpcomingChecklistTasks() throws {
        let ref = Date(timeIntervalSince1970: 1_765_000_000)
        let past = ref.addingTimeInterval(-86_400)
        let soon = ref.addingTimeInterval(86_400)
        let later = ref.addingTimeInterval(86_400 * 5)

        let submittedLateTask = EventChecklistItem(title: "Nộp phụ lục", isCompleted: false)
        let doneTask = EventChecklistItem(title: "Đã xong", isCompleted: true)
        let overdueSubmitted = AcademicEvent(
            title: "Lab 1",
            kind: .deadline,
            startDate: past,
            submissionStatus: .submittedLate,
            checklist: [submittedLateTask, doneTask]
        )
        let overduePending = AcademicEvent(
            title: "Lab 2",
            kind: .deadline,
            startDate: past,
            submissionStatus: .pending
        )
        let upcomingDeadline = AcademicEvent(
            title: "Lab 3",
            kind: .deadline,
            startDate: later,
            submissionStatus: .pending,
            checklist: [EventChecklistItem(title: "Viết báo cáo", isCompleted: false)]
        )
        let upcomingExam = AcademicEvent(
            title: "Midterm",
            kind: .exam,
            startDate: soon,
            examStatus: .upcoming,
            checklist: [EventChecklistItem(title: "Ôn chương 1", isCompleted: false)]
        )
        let overdueLecture = AcademicEvent(
            title: "Lecture 1",
            kind: .lecture,
            startDate: past,
            attendanceStatus: .present,
            checklist: [EventChecklistItem(title: "Đọc slide", isCompleted: false)]
        )
        let upcomingLecture = AcademicEvent(
            title: "Lecture 2",
            kind: .lecture,
            startDate: soon,
            attendanceStatus: .unmarked,
            checklist: [EventChecklistItem(title: "Xem trước bài", isCompleted: false)]
        )
        let sem = Semester(
            name: "Fall 2026",
            academicYear: "2026-2027",
            courses: [Course(name: "OS", alias: "OS", events: [overdueSubmitted, overduePending, upcomingDeadline, upcomingExam, overdueLecture, upcomingLecture])]
        )
        let agenda = StudentDashboardEngine.buildAgenda(semesters: [sem], activeSemesterID: sem.id, referenceDate: ref)

        // Deadline Đã nộp/Nộp muộn không nằm trong needsAttention, nhưng checklist con chưa tích quá hạn của mọi loại sự kiện vẫn hiện.
        #expect(agenda.needsAttention.map(\.event.id) == [overduePending.id])
        #expect(Set(agenda.overdueChecklistTasks.map(\.item.title)) == ["Nộp phụ lục", "Đọc slide"])

        // Việc sắp tới chỉ gồm deadline và kỳ thi, sắp theo hạn gần nhất (Midterm trước Lab 3).
        #expect(agenda.upcomingChecklistTasks.map(\.item.title) == ["Ôn chương 1", "Viết báo cáo"])
    }
}
