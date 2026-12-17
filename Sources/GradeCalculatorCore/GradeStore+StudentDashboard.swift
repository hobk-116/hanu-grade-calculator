import Foundation

public extension GradeStore {
    // MARK: - Student Profile & Shift Schedules

    func updateStudentProfile(_ profile: StudentProfile) {
        var cleaned = profile
        cleaned.fullName = profile.fullName.trimmingCharacters(in: .whitespacesAndNewlines)
        cleaned.studentID = profile.studentID.trimmingCharacters(in: .whitespacesAndNewlines)
        cleaned.className = profile.className.trimmingCharacters(in: .whitespacesAndNewlines)
        cleaned.updatedAt = Date()
        guard cleaned != data.studentProfile else { return }
        recordUndoSnapshot(data)
        data.studentProfile = cleaned
        _ = save()
    }

    func updateShiftSchedules(_ tracks: [DepartmentShiftTrack]) {
        let sanitized = tracks.isEmpty ? DepartmentShiftTrack.defaultTracks : tracks
        guard sanitized != data.shiftSchedules else { return }
        recordUndoSnapshot(data)
        data.shiftSchedules = sanitized
        _ = save()
    }

    func resetShiftSchedules() {
        guard data.shiftSchedules != DepartmentShiftTrack.defaultTracks else { return }
        recordUndoSnapshot(data)
        data.shiftSchedules = DepartmentShiftTrack.defaultTracks
        _ = save()
    }

    func resolvedShiftTrack(for course: Course) -> DepartmentShiftTrack? {
        let targetID = course.departmentTrackID ?? data.studentProfile.defaultDepartmentTrackID
        return data.shiftSchedules.first(where: { $0.id == targetID })
            ?? data.shiftSchedules.first(where: { $0.id == DepartmentShiftTrack.fit25ID })
            ?? data.shiftSchedules.first
    }

    // MARK: - Course Dashboard Queries (Độc lập với điểm số)

    func attendanceSummary(
        for course: Course,
        semester: Semester? = nil,
        referenceDate: Date = .now,
        calendar: Calendar = .current
    ) -> AttendanceSummary {
        let resolvedSemester = semester ?? self.semester(containingCourseID: course.id)
        return StudentDashboardEngine.calculateAttendance(
            for: course,
            semester: resolvedSemester,
            referenceDate: referenceDate,
            calendar: calendar
        )
    }

    func simulateAttendance(
        for course: Course,
        semester: Semester? = nil,
        extraUnexcused: Int,
        extraLate: Int,
        extraExcused: Int = 0,
        referenceDate: Date = .now,
        calendar: Calendar = .current
    ) -> AttendanceSimulationResult {
        let resolvedSemester = semester ?? self.semester(containingCourseID: course.id)
        return StudentDashboardEngine.simulateAttendance(
            for: course,
            semester: resolvedSemester,
            extraUnexcused: extraUnexcused,
            extraLate: extraLate,
            extraExcused: extraExcused,
            referenceDate: referenceDate,
            calendar: calendar
        )
    }

    func dashboardAgenda(
        referenceDate: Date = .now,
        calendar: Calendar = .current
    ) -> DashboardAgendaSummary {
        let activeSem = currentSemester(referenceDate: referenceDate, preferredID: nil, calendar: calendar)
        return StudentDashboardEngine.buildAgenda(
            semesters: data.semesters,
            activeSemesterID: activeSem?.id,
            referenceDate: referenceDate,
            calendar: calendar
        )
    }

    func scheduleEvents(
        semesterID: UUID? = nil,
        filter: ScheduleEventFilter = .all,
        searchQuery: String = ""
    ) -> [AcademicEventWithCourse] {
        StudentDashboardEngine.allEvents(
            in: data.semesters,
            semesterID: semesterID,
            filter: filter,
            searchQuery: searchQuery
        )
    }

    // MARK: - Events, Attendance, Deadlines, Exams & Checklists

    func addEvent(toCourseID courseID: UUID, event: AcademicEvent) {
        mutateCourse(courseID) { course, _ in
            var item = event
            item.title = event.title.trimmingCharacters(in: .whitespacesAndNewlines)
            item.updatedAt = Date()
            if let key = item.occurrenceKey {
                course.deletedOccurrenceKeys.removeAll { $0 == key }
            }
            course.events.append(item)
            course.events.sort { $0.startDate < $1.startDate }
            course.lastDashboardUpdatedAt = Date()
        }
    }

    func updateEvent(courseID: UUID, event: AcademicEvent, markManuallyEdited: Bool = true) {
        mutateCourse(courseID) { course, _ in
            guard let idx = course.events.firstIndex(where: { $0.id == event.id }) else { return }
            var updated = event
            updated.title = event.title.trimmingCharacters(in: .whitespacesAndNewlines)
            if markManuallyEdited {
                updated.isManuallyEdited = true
            }
            updated.updatedAt = Date()
            course.events[idx] = updated
            course.events.sort { $0.startDate < $1.startDate }
            course.lastDashboardUpdatedAt = Date()
        }
    }

    func deleteEvent(courseID: UUID, eventID: UUID) {
        mutateCourse(courseID) { course, _ in
            guard let idx = course.events.firstIndex(where: { $0.id == eventID }) else { return }
            let removed = course.events.remove(at: idx)
            if let key = removed.occurrenceKey, !key.isEmpty, !course.deletedOccurrenceKeys.contains(key) {
                course.deletedOccurrenceKeys.append(key)
                course.deletedOccurrenceKeys.sort()
            }
            course.lastDashboardUpdatedAt = Date()
        }
    }

    func setAttendanceStatus(courseID: UUID, eventID: UUID, status: AttendanceStatus, exemptFromPenalty: Bool? = nil) {
        mutateCourse(courseID) { course, _ in
            guard let idx = course.events.firstIndex(where: { $0.id == eventID }),
                  course.events[idx].kind.isAttendanceTracked else { return }
            let targetExempt: Bool
            if status == .excusedAbsent || status == .unexcusedAbsent {
                targetExempt = exemptFromPenalty ?? false
            } else {
                targetExempt = false
            }
            guard course.events[idx].attendanceStatus != status ||
                  course.events[idx].exemptFromAttendancePenalty != targetExempt else { return }
            course.events[idx].attendanceStatus = status
            course.events[idx].exemptFromAttendancePenalty = targetExempt
            course.events[idx].updatedAt = Date()
            course.lastDashboardUpdatedAt = Date()
        }
    }

    func setSubmissionStatus(courseID: UUID, eventID: UUID, status: SubmissionStatus) {
        mutateCourse(courseID) { course, _ in
            guard let idx = course.events.firstIndex(where: { $0.id == eventID }),
                  course.events[idx].kind == .deadline else { return }
            guard course.events[idx].submissionStatus != status else { return }
            course.events[idx].submissionStatus = status
            course.events[idx].updatedAt = Date()
            course.lastDashboardUpdatedAt = Date()
        }
    }

    func setExamStatus(courseID: UUID, eventID: UUID, status: ExamStatus) {
        mutateCourse(courseID) { course, _ in
            guard let idx = course.events.firstIndex(where: { $0.id == eventID }),
                  course.events[idx].kind == .exam else { return }
            guard course.events[idx].examStatus != status else { return }
            course.events[idx].examStatus = status
            course.events[idx].updatedAt = Date()
            course.lastDashboardUpdatedAt = Date()
        }
    }

    func toggleChecklistItem(courseID: UUID, eventID: UUID, itemID: UUID) {
        mutateCourse(courseID) { course, _ in
            guard let eIdx = course.events.firstIndex(where: { $0.id == eventID }),
                  let cIdx = course.events[eIdx].checklist.firstIndex(where: { $0.id == itemID }) else { return }
            course.events[eIdx].checklist[cIdx].isCompleted.toggle()
            course.events[eIdx].checklist[cIdx].updatedAt = Date()
            course.events[eIdx].updatedAt = Date()
            course.lastDashboardUpdatedAt = Date()
        }
    }

    func addChecklistItem(courseID: UUID, eventID: UUID, title: String) {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        mutateCourse(courseID) { course, _ in
            guard let eIdx = course.events.firstIndex(where: { $0.id == eventID }) else { return }
            let item = EventChecklistItem(title: trimmed, isCompleted: false, updatedAt: Date())
            course.events[eIdx].checklist.append(item)
            course.events[eIdx].updatedAt = Date()
            course.lastDashboardUpdatedAt = Date()
        }
    }

    func deleteChecklistItem(courseID: UUID, eventID: UUID, itemID: UUID) {
        mutateCourse(courseID) { course, _ in
            guard let eIdx = course.events.firstIndex(where: { $0.id == eventID }) else { return }
            guard course.events[eIdx].checklist.contains(where: { $0.id == itemID }) else { return }
            course.events[eIdx].checklist.removeAll { $0.id == itemID }
            course.events[eIdx].updatedAt = Date()
            course.lastDashboardUpdatedAt = Date()
        }
    }

    @discardableResult
    func generateRecurringSessions(
        forCourseID courseID: UUID,
        referenceDate: Date = .now,
        calendar: Calendar = StudentDashboardEngine.hanuCalendar
    ) -> Int {
        let semester = self.semester(containingCourseID: courseID)
        let tracks = data.shiftSchedules
        let defaultTrackID = data.studentProfile.defaultDepartmentTrackID
        var deltaCount = 0

        mutateCourse(courseID) { course, _ in
            let beforeCount = course.events.count
            let generated = StudentDashboardEngine.generateRecurringSessions(
                for: course,
                semester: semester,
                tracks: tracks,
                defaultTrackID: defaultTrackID,
                calendar: calendar,
                referenceDate: referenceDate
            )
            deltaCount = max(0, generated.count - beforeCount)
            if generated != course.events {
                course.events = generated
                course.lastDashboardUpdatedAt = referenceDate
            }
        }
        return deltaCount
    }

    // MARK: - Course Notebook

    func updateCourseNotebook(courseID: UUID, notebook: CourseNotebook) {
        mutateCourse(courseID) { course, _ in
            var updated = notebook
            updated.enrollmentKey = notebook.enrollmentKey.trimmingCharacters(in: .whitespacesAndNewlines)
            updated.teamName = notebook.teamName.trimmingCharacters(in: .whitespacesAndNewlines)
            updated.updatedAt = Date()
            course.notebook = updated
            course.lastDashboardUpdatedAt = Date()
        }
    }

    // MARK: - Notion Import

    func previewNotionImport(from urls: [URL]) throws -> NotionImportPreview {
        var accessed: [URL] = []
        for url in urls {
            if url.startAccessingSecurityScopedResource() {
                accessed.append(url)
            }
        }
        defer {
            for url in accessed {
                url.stopAccessingSecurityScopedResource()
            }
        }
        return try NotionImportService.inspectURLs(urls, against: data)
    }

    @discardableResult
    func applyNotionImport(_ preview: NotionImportPreview) -> NotionImportResult {
        var next = data
        let result = NotionImportService.applyImport(preview: preview, into: &next)
        let sanitized = Self.sanitizeLoadedData(next).data
        if sanitized != data {
            recordUndoSnapshot(data)
            data = sanitized
            reconcileSelectionAfterReload()
            _ = save()
        }
        return result
    }
}
