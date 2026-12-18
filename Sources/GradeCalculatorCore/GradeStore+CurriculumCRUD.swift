import Foundation

public extension GradeStore {
    // MARK: - Semesters

    @discardableResult
    func addSemester(name: String, academicYear: String, startDate: Date? = nil, endDate: Date? = nil) -> Semester {
        recordUndoSnapshot(data)
        let semester = Semester(
            name: name.trimmingCharacters(in: .whitespacesAndNewlines),
            academicYear: academicYear.trimmingCharacters(in: .whitespacesAndNewlines),
            startDate: startDate,
            endDate: endDate
        )
        data.semesters.append(semester)
        data.semesters = Semester.sortedByDefaultOrder(data.semesters)
        selectedSemesterID = semester.id
        selectedCourseID = nil
        _ = save()
        return semester
    }

    func updateSemester(id: UUID, name: String, academicYear: String) {
        guard let semester = data.semesters.first(where: { $0.id == id }) else { return }
        updateSemester(id: id, name: name, academicYear: academicYear, startDate: semester.startDate, endDate: semester.endDate)
    }

    func updateSemester(id: UUID, name: String, academicYear: String, startDate: Date?, endDate: Date?) {
        guard let idx = data.semesters.firstIndex(where: { $0.id == id }) else { return }
        recordUndoSnapshot(data)
        data.semesters[idx].name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        data.semesters[idx].academicYear = academicYear.trimmingCharacters(in: .whitespacesAndNewlines)
        let range = Semester.normalizedDateRange(start: startDate, end: endDate)
        data.semesters[idx].startDate = range.start
        data.semesters[idx].endDate = range.end
        data.semesters = Semester.sortedByDefaultOrder(data.semesters)
        _ = autoCompleteEndedGamifyCourses()
        _ = save()
    }

    func currentSemester(referenceDate: Date = Date(), preferredID: UUID? = nil, calendar: Calendar = .current) -> Semester? {
        Self.resolveCurrentSemester(in: data.semesters, referenceDate: referenceDate, preferredID: preferredID, calendar: calendar)
    }

    func deleteSemester(id: UUID) {
        guard data.semesters.contains(where: { $0.id == id }) else { return }
        recordUndoSnapshot(data)
        if let semester = data.semesters.first(where: { $0.id == id }),
           let selectedCourseID,
           semester.courses.contains(where: { $0.id == selectedCourseID }) {
            self.selectedCourseID = nil
        }
        data.semesters.removeAll { $0.id == id }
        if selectedSemesterID == id {
            selectedSemesterID = data.semesters.first?.id
        }
        if selectedCourseID == nil && selectedSemesterID == nil {
            selectedCourseID = data.semesters.first?.courses.first?.id
            selectedSemesterID = data.semesters.first?.id
        }
        _ = save()
    }

    // MARK: - Courses

    func course(for id: UUID?) -> Course? {
        guard let id else { return nil }
        for semester in data.semesters {
            if let found = semester.courses.first(where: { $0.id == id }) {
                return found
            }
        }
        return nil
    }

    func semester(containingCourseID courseID: UUID?) -> Semester? {
        guard let courseID else { return nil }
        return data.semesters.first { semester in
            semester.courses.contains { $0.id == courseID }
        }
    }

    @discardableResult
    func addCourse(
        toSemesterID semesterID: UUID,
        name: String,
        code: String,
        group: String,
        subGroup: String,
        lecturer: String = "",
        room: String = "",
        hasLecture: Bool? = nil,
        hasPractice: Bool? = nil,
        lectureLecturer: String? = nil,
        lectureRoom: String? = nil,
        practiceLecturer: String? = nil,
        practiceRoom: String? = nil,
        mode: GradingMode,
        customComponents: [GradeComponent]? = nil,
        credits: Int? = nil,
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
        excusedAbsencePenaltyWeight: Double = 0
    ) -> Course? {
        guard let idx = data.semesters.firstIndex(where: { $0.id == semesterID }) else { return nil }
        recordUndoSnapshot(data)

        let initialComponents: [GradeComponent]
        switch mode {
        case .standard, .gamify:
            initialComponents = data.standardPreset.makeStandardComponents()
        case .custom:
            if let customComponents, !customComponents.isEmpty {
                initialComponents = customComponents
            } else {
                initialComponents = data.standardPreset.makeCustomComponents()
            }
        }

        let normalizedCredits = credits.flatMap { $0 > 0 ? min(20, max(1, $0)) : nil }
        let resolvedHasLecture = hasLecture ?? true
        let resolvedHasPractice = hasPractice ?? false
        let cleanLecLecturer = (lectureLecturer ?? (resolvedHasLecture ? lecturer : "")).trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanLecRoom = (lectureRoom ?? (resolvedHasLecture ? room : "")).trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanPracLecturer = (practiceLecturer ?? (!resolvedHasLecture && resolvedHasPractice ? lecturer : "")).trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanPracRoom = (practiceRoom ?? (!resolvedHasLecture && resolvedHasPractice ? room : "")).trimmingCharacters(in: .whitespacesAndNewlines)

        let course = Course(
            name: name.trimmingCharacters(in: .whitespacesAndNewlines),
            code: code.trimmingCharacters(in: .whitespacesAndNewlines),
            group: group.trimmingCharacters(in: .whitespacesAndNewlines),
            subGroup: subGroup.trimmingCharacters(in: .whitespacesAndNewlines),
            lecturer: lecturer.trimmingCharacters(in: .whitespacesAndNewlines),
            room: room.trimmingCharacters(in: .whitespacesAndNewlines),
            hasLecture: resolvedHasLecture,
            hasPractice: resolvedHasPractice,
            lectureLecturer: cleanLecLecturer,
            lectureRoom: cleanLecRoom,
            practiceLecturer: cleanPracLecturer,
            practiceRoom: cleanPracRoom,
            mode: mode,
            components: initialComponents,
            gamifyBaseXP: 0,
            gamifyItems: [],
            credits: normalizedCredits,
            excludeFromCumulativeGPA: excludeFromCumulativeGPA,
            alias: alias.trimmingCharacters(in: .whitespacesAndNewlines),
            symbolName: symbolName,
            departmentTrackID: departmentTrackID,
            startDate: startDate,
            endDate: endDate,
            lectureWeekday: lectureWeekday,
            lectureShiftCode: lectureShiftCode.trimmingCharacters(in: .whitespacesAndNewlines),
            plannedLectureCount: max(0, plannedLectureCount),
            practiceWeekday: practiceWeekday,
            practiceShiftCode: practiceShiftCode.trimmingCharacters(in: .whitespacesAndNewlines),
            plannedPracticeCount: max(0, plannedPracticeCount),
            absenceLimitPercent: absenceLimitPercent,
            excusedAbsencePenaltyWeight: excusedAbsencePenaltyWeight,
            lastDashboardUpdatedAt: Date()
        )

        data.semesters[idx].courses.append(course)
        selectCourse(id: course.id)
        _ = save()
        return course
    }

    func updateCourseFromForm(
        courseID: UUID,
        name: String,
        code: String,
        group: String,
        subGroup: String,
        lecturer: String = "",
        room: String = "",
        hasLecture: Bool? = nil,
        hasPractice: Bool? = nil,
        lectureLecturer: String? = nil,
        lectureRoom: String? = nil,
        practiceLecturer: String? = nil,
        practiceRoom: String? = nil,
        mode: GradingMode,
        customComponents: [GradeComponent]? = nil,
        credits: Int? = nil,
        excludeFromCumulativeGPA: Bool? = nil,
        alias: String? = nil,
        symbolName: String?? = nil,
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
        excusedAbsencePenaltyWeight: Double? = nil
    ) {
        let snapshot = data
        applyCourseMetadata(
            courseID: courseID,
            name: name,
            code: code,
            group: group,
            subGroup: subGroup,
            lecturer: lecturer,
            room: room,
            hasLecture: hasLecture,
            hasPractice: hasPractice,
            lectureLecturer: lectureLecturer,
            lectureRoom: lectureRoom,
            practiceLecturer: practiceLecturer,
            practiceRoom: practiceRoom,
            credits: credits,
            excludeFromCumulativeGPA: excludeFromCumulativeGPA,
            alias: alias,
            symbolName: symbolName,
            departmentTrackID: departmentTrackID,
            startDate: startDate,
            endDate: endDate,
            lectureWeekday: lectureWeekday,
            lectureShiftCode: lectureShiftCode,
            plannedLectureCount: plannedLectureCount,
            practiceWeekday: practiceWeekday,
            practiceShiftCode: practiceShiftCode,
            plannedPracticeCount: plannedPracticeCount,
            absenceLimitPercent: absenceLimitPercent,
            excusedAbsencePenaltyWeight: excusedAbsencePenaltyWeight
        )

        if let existing = course(for: courseID), existing.mode != mode {
            applyCourseMode(courseID: courseID, mode: mode)
        }

        if mode == .custom, let customComponents, !customComponents.isEmpty {
            mutateCourseRaw(courseID) { course, _ in
                let oldComponents = course.components
                var usedOldIDs = Set<UUID>()
                var merged: [GradeComponent] = []
                for item in customComponents {
                    var updated = item
                    if let matchedByID = oldComponents.first(where: { $0.id == item.id }) {
                        updated.score = matchedByID.score
                        usedOldIDs.insert(matchedByID.id)
                    } else if let matchedByName = oldComponents.first(where: {
                        !usedOldIDs.contains($0.id) &&
                        $0.name.localizedCaseInsensitiveCompare(item.name) == .orderedSame
                    }) {
                        updated.score = matchedByName.score
                        usedOldIDs.insert(matchedByName.id)
                    }
                    merged.append(updated)
                }
                course.components = merged
            }
        }

        if data != snapshot {
            recordUndoSnapshot(snapshot)
            _ = save()
        }
    }

    func updateCourseMetadata(
        courseID: UUID,
        name: String,
        code: String,
        group: String,
        subGroup: String,
        lecturer: String = "",
        room: String = "",
        hasLecture: Bool? = nil,
        hasPractice: Bool? = nil,
        lectureLecturer: String? = nil,
        lectureRoom: String? = nil,
        practiceLecturer: String? = nil,
        practiceRoom: String? = nil,
        credits: Int? = nil,
        excludeFromCumulativeGPA: Bool? = nil,
        symbolName: String?? = nil
    ) {
        mutateCourse(courseID) { course, _ in
            Self.writeMetadata(
                to: &course,
                name: name,
                code: code,
                group: group,
                subGroup: subGroup,
                lecturer: lecturer,
                room: room,
                hasLecture: hasLecture,
                hasPractice: hasPractice,
                lectureLecturer: lectureLecturer,
                lectureRoom: lectureRoom,
                practiceLecturer: practiceLecturer,
                practiceRoom: practiceRoom,
                credits: credits,
                excludeFromCumulativeGPA: excludeFromCumulativeGPA,
                symbolName: symbolName
            )
        }
    }

    func updateCourseSymbol(courseID: UUID, symbolName: String?) {
        let trimmed = symbolName?.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalized = (trimmed?.isEmpty == false) ? trimmed : nil
        mutateCourse(courseID) { course, _ in
            guard course.symbolName != normalized else { return }
            course.symbolName = normalized
            course.lastDashboardUpdatedAt = Date()
        }
    }

    func deleteCourse(id: UUID) {
        guard course(for: id) != nil else { return }
        recordUndoSnapshot(data)
        let parentSemesterID = semester(containingCourseID: id)?.id
        for idx in data.semesters.indices {
            data.semesters[idx].courses.removeAll { $0.id == id }
        }
        if selectedCourseID == id {
            selectedCourseID = nil
            selectedSemesterID = parentSemesterID ?? data.semesters.first?.id
        }
        _ = save()
    }

    @discardableResult
    func duplicateCourse(id: UUID) -> Course? {
        for sIdx in data.semesters.indices {
            if let cIdx = data.semesters[sIdx].courses.firstIndex(where: { $0.id == id }) {
                recordUndoSnapshot(data)
                let original = data.semesters[sIdx].courses[cIdx]
                let copiedComponents = original.components.map {
                    GradeComponent(
                        id: UUID(),
                        name: $0.name,
                        weightPercent: $0.weightPercent,
                        weightPlaceholder: $0.weightPlaceholder,
                        score: $0.score
                    )
                }
                let copiedItems = original.gamifyItems.map {
                    GamifyXPItem(id: UUID(), title: $0.title, xp: $0.xp)
                }
                let duplicate = Course(
                    id: UUID(),
                    name: "\(original.name) (\(L("Bản sao", "Copy")))",
                    code: original.code,
                    group: original.group,
                    subGroup: original.subGroup,
                    lecturer: original.lecturer,
                    room: original.room,
                    hasLecture: original.hasLecture,
                    hasPractice: original.hasPractice,
                    lectureLecturer: original.lectureLecturer,
                    lectureRoom: original.lectureRoom,
                    practiceLecturer: original.practiceLecturer,
                    practiceRoom: original.practiceRoom,
                    mode: original.mode,
                    components: copiedComponents,
                    gamifyBaseXP: original.gamifyBaseXP,
                    gamifyItems: copiedItems,
                    credits: original.credits,
                    lastGamifyXPDelta: nil,
                    lastGamifyXPUpdatedAt: nil,
                    excludeFromCumulativeGPA: original.excludeFromCumulativeGPA,
                    alias: original.alias,
                    departmentTrackID: original.departmentTrackID,
                    startDate: original.startDate,
                    endDate: original.endDate,
                    lectureWeekday: original.lectureWeekday,
                    lectureShiftCode: original.lectureShiftCode,
                    plannedLectureCount: original.plannedLectureCount,
                    practiceWeekday: original.practiceWeekday,
                    practiceShiftCode: original.practiceShiftCode,
                    plannedPracticeCount: original.plannedPracticeCount,
                    absenceLimitPercent: original.absenceLimitPercent,
                    excusedAbsencePenaltyWeight: original.excusedAbsencePenaltyWeight,
                    events: [],
                    deletedOccurrenceKeys: [],
                    notebook: original.notebook,
                    lastDashboardUpdatedAt: Date()
                )
                data.semesters[sIdx].courses.insert(duplicate, at: cIdx + 1)
                selectCourse(id: duplicate.id)
                _ = save()
                return duplicate
            }
        }
        return nil
    }

    func moveCourse(courseID: UUID, toSemesterID targetSemesterID: UUID, atIndex: Int? = nil) {
        guard let targetSIdx = data.semesters.firstIndex(where: { $0.id == targetSemesterID }) else { return }
        for sIdx in data.semesters.indices {
            if let cIdx = data.semesters[sIdx].courses.firstIndex(where: { $0.id == courseID }) {
                if sIdx == targetSIdx && atIndex == nil {
                    return
                }
                recordUndoSnapshot(data)
                let moved = data.semesters[sIdx].courses.remove(at: cIdx)
                if let atIndex {
                    let adjusted = (sIdx == targetSIdx && atIndex > cIdx) ? atIndex - 1 : atIndex
                    let clampedIndex = min(data.semesters[targetSIdx].courses.count, max(0, adjusted))
                    data.semesters[targetSIdx].courses.insert(moved, at: clampedIndex)
                } else {
                    data.semesters[targetSIdx].courses.append(moved)
                }
                if selectedCourseID == courseID {
                    selectedSemesterID = targetSemesterID
                }
                _ = save()
                return
            }
        }
    }

    func reorderCourses(inSemesterID semesterID: UUID, fromOffsets: IndexSet, toOffset: Int) {
        guard let sIdx = data.semesters.firstIndex(where: { $0.id == semesterID }),
              !fromOffsets.isEmpty else { return }
        let sortedOffsets = fromOffsets.sorted()
        guard let first = sortedOffsets.first, let last = sortedOffsets.last,
              first >= 0, last < data.semesters[sIdx].courses.count else { return }

        recordUndoSnapshot(data)
        var courses = data.semesters[sIdx].courses
        let movingItems = sortedOffsets.map { courses[$0] }
        let removedBeforeDestination = sortedOffsets.filter { $0 < toOffset }.count
        for index in sortedOffsets.reversed() {
            courses.remove(at: index)
        }
        let insertIndex = min(courses.count, max(0, toOffset - removedBeforeDestination))
        courses.insert(contentsOf: movingItems, at: insertIndex)
        data.semesters[sIdx].courses = courses
        _ = save()
    }

    // MARK: - Mode & Components

    func setCourseMode(courseID: UUID, mode: GradingMode) {
        mutateCourse(courseID) { course, standardPreset in
            applyModeTransition(on: &course, to: mode, standardPreset: standardPreset)
        }
    }

    func addComponent(toCourseID courseID: UUID, name: String? = nil) {
        let resolvedName = name ?? L("Đầu điểm mới", "New Component")
        mutateCourse(courseID) { course, _ in
            let newItem = GradeComponent(
                name: resolvedName,
                weightPercent: nil,
                weightPlaceholder: "0",
                score: nil
            )
            course.components.append(newItem)
            if course.mode == .standard {
                course.mode = .custom
            }
        }
    }

    func removeComponent(courseID: UUID, componentID: UUID) {
        mutateCourse(courseID) { course, _ in
            guard course.components.count > 1 else { return }
            course.components.removeAll { $0.id == componentID }
            if course.mode == .standard {
                course.mode = .custom
            }
        }
    }

    @discardableResult
    func moveComponent(courseID: UUID, from sourceID: UUID, to targetID: UUID) -> Bool {
        guard sourceID != targetID else { return false }
        var didMove = false
        mutateCourse(courseID) { course, standardPreset in
            guard let fromIndex = course.components.firstIndex(where: { $0.id == sourceID }),
                  let toIndex = course.components.firstIndex(where: { $0.id == targetID }) else {
                return
            }
            let moved = course.components.remove(at: fromIndex)
            course.components.insert(moved, at: toIndex)
            didMove = true
            if course.mode == .standard && !GradeCalculatorEngine.matchesStandardPreset(components: course.components, preset: standardPreset) {
                course.mode = .custom
            }
        }
        return didMove
    }

    func restoreCourseSnapshot(_ snapshot: Course) {
        mutateCourse(snapshot.id) { course, _ in
            course.mode = snapshot.mode
            course.components = snapshot.components
            course.gamifyBaseXP = snapshot.gamifyBaseXP
            course.gamifyItems = snapshot.gamifyItems
            course.lastGamifyXPDelta = snapshot.lastGamifyXPDelta
            course.lastGamifyXPUpdatedAt = snapshot.lastGamifyXPUpdatedAt
        }
    }

    @discardableResult
    func moveComponentToEnd(courseID: UUID, from sourceID: UUID) -> Bool {
        var didMove = false
        mutateCourse(courseID) { course, standardPreset in
            guard let fromIndex = course.components.firstIndex(where: { $0.id == sourceID }),
                  fromIndex < course.components.count - 1 else {
                return
            }
            let moved = course.components.remove(at: fromIndex)
            course.components.append(moved)
            didMove = true
            if course.mode == .standard && !GradeCalculatorEngine.matchesStandardPreset(components: course.components, preset: standardPreset) {
                course.mode = .custom
            }
        }
        return didMove
    }

    func updateComponentName(courseID: UUID, componentID: UUID, name: String) {
        mutateCourse(courseID) { course, standardPreset in
            guard let idx = course.components.firstIndex(where: { $0.id == componentID }) else { return }
            guard course.components[idx].name != name else { return }
            course.components[idx].name = name
            if course.mode == .standard && !GradeCalculatorEngine.matchesStandardPreset(components: course.components, preset: standardPreset) {
                course.mode = .custom
            }
            course.lastGradeUpdatedAt = Date()
        }
    }

    func updateComponentWeight(courseID: UUID, componentID: UUID, weightPercent: Double?) {
        mutateCourse(courseID) { course, standardPreset in
            guard let idx = course.components.firstIndex(where: { $0.id == componentID }) else { return }
            let clamped = weightPercent.map { min(100, max(0, $0)) }
            guard course.components[idx].weightPercent != clamped else { return }
            course.components[idx].weightPercent = clamped
            if course.mode == .standard && !GradeCalculatorEngine.matchesStandardPreset(components: course.components, preset: standardPreset) {
                course.mode = .custom
            }
            course.lastGradeUpdatedAt = Date()
        }
    }

    func updateComponentScore(courseID: UUID, componentID: UUID, score: Double?) {
        mutateCourse(courseID) { course, _ in
            guard let idx = course.components.firstIndex(where: { $0.id == componentID }) else { return }
            let clamped = score.map { min(10, max(0, $0)) }
            guard course.components[idx].score != clamped else { return }
            course.components[idx].score = clamped
            course.lastGradeUpdatedAt = Date()
        }
    }

    // MARK: - Gamify XP

    func setGamifyCompleted(courseID: UUID, isCompleted: Bool) {
        mutateCourse(courseID) { course, _ in
            guard course.mode == .gamify else { return }
            let changed = course.isGamifyCompleted != isCompleted || (!isCompleted && !course.didAutoCompleteGamify)
            guard changed else { return }
            course.isGamifyCompleted = isCompleted
            if !isCompleted {
                course.didAutoCompleteGamify = true
            }
        }
    }

    @discardableResult
    func autoCompleteEndedGamifyCourses(referenceDate: Date = Date(), calendar: Calendar = .current) -> Bool {
        var didChange = false
        let gradeATarget = data.standardPreset.gradeATargetScore
        let gamifyPreset = data.gamifyPreset

        for sIdx in data.semesters.indices {
            guard data.semesters[sIdx].hasEnded(referenceDate: referenceDate, calendar: calendar) else {
                continue
            }
            for cIdx in data.semesters[sIdx].courses.indices {
                let course = data.semesters[sIdx].courses[cIdx]
                guard course.mode == .gamify,
                      !course.isGamifyCompleted,
                      !course.didAutoCompleteGamify else {
                    continue
                }
                let summary = GradeCalculatorEngine.calculateGamify(
                    xp: course.totalXP,
                    preset: gamifyPreset,
                    gradeATargetScore: gradeATarget
                )
                let reachedA = summary.grade + 0.0001 >= gradeATarget
                guard !reachedA else { continue }
                data.semesters[sIdx].courses[cIdx].isGamifyCompleted = true
                data.semesters[sIdx].courses[cIdx].didAutoCompleteGamify = true
                didChange = true
            }
        }
        return didChange
    }

    func setGamifyBaseXP(courseID: UUID, xp: Double) {
        mutateCourse(courseID) { course, _ in
            let safeXP = xp.isFinite ? GradeFormatter.roundToTenth(min(Course.maxXPValue, max(0, xp))) : 0
            guard abs(course.gamifyBaseXP - safeXP) > 0.0001 else { return }
            applyGamifyChange(to: &course) { $0.gamifyBaseXP = safeXP }
        }
    }

    func adjustGamifyBaseXP(courseID: UUID, delta: Double) {
        guard delta.isFinite else { return }
        mutateCourse(courseID) { course, _ in
            let adjusted = course.gamifyBaseXP + delta
            let safeXP = GradeFormatter.roundToTenth(min(Course.maxXPValue, max(0, adjusted)))
            guard abs(course.gamifyBaseXP - safeXP) > 0.0001 else { return }
            applyGamifyChange(to: &course) { $0.gamifyBaseXP = safeXP }
        }
    }

    func addGamifyItem(courseID: UUID, title: String, xp: Double) {
        mutateCourse(courseID) { course, _ in
            let safeXP = xp.isFinite ? GradeFormatter.roundToTenth(min(Course.maxXPValue, max(0, xp))) : 0
            let item = GamifyXPItem(
                title: title.trimmingCharacters(in: .whitespacesAndNewlines),
                xp: safeXP
            )
            applyGamifyChange(to: &course) { $0.gamifyItems.append(item) }
        }
    }

    func updateGamifyItem(courseID: UUID, itemID: UUID, title: String, xp: Double) {
        mutateCourse(courseID) { course, _ in
            guard let idx = course.gamifyItems.firstIndex(where: { $0.id == itemID }) else { return }
            let safeXP = xp.isFinite ? GradeFormatter.roundToTenth(min(Course.maxXPValue, max(0, xp))) : 0
            applyGamifyChange(to: &course) {
                $0.gamifyItems[idx].title = title
                $0.gamifyItems[idx].xp = safeXP
            }
        }
    }

    func removeGamifyItem(courseID: UUID, itemID: UUID) {
        mutateCourse(courseID) { course, _ in
            guard course.gamifyItems.contains(where: { $0.id == itemID }) else { return }
            applyGamifyChange(to: &course) {
                $0.gamifyItems.removeAll { $0.id == itemID }
            }
        }
    }

    // MARK: - Presets

    @discardableResult
    func updateStandardPreset(_ preset: StandardPreset) -> String? {
        if let error = preset.validate() {
            return error
        }
        recordUndoSnapshot(data)
        data.standardPreset = preset
        return save()
    }

    @discardableResult
    func resetStandardPreset() -> String? {
        recordUndoSnapshot(data)
        data.standardPreset = .defaultPreset
        return save()
    }

    @discardableResult
    func updateGamifyPreset(_ preset: GamifyPreset) -> String? {
        if let error = preset.validate() {
            return error
        }
        recordUndoSnapshot(data)
        var sorted = preset
        sorted.tiers = preset.tiers.sorted { $0.minXP < $1.minXP }
        data.gamifyPreset = sorted
        return save()
    }

    @discardableResult
    func resetGamifyPreset() -> String? {
        recordUndoSnapshot(data)
        data.gamifyPreset = .defaultPreset
        return save()
    }
}

extension GradeStore {
    static func resolveCurrentSemester(
        in semesters: [Semester],
        referenceDate: Date,
        preferredID: UUID?,
        calendar: Calendar
    ) -> Semester? {
        if let preferredID, let preferred = semesters.first(where: { $0.id == preferredID }) {
            return preferred
        }
        let matching = semesters.filter { $0.contains(date: referenceDate, calendar: calendar) }
        if !matching.isEmpty {
            return matching.max { ($0.startDate ?? .distantPast) < ($1.startDate ?? .distantPast) }
        }
        return semesters.compactMap { semester in
            semester.startDate.map { (semester, abs($0.timeIntervalSince(referenceDate))) }
        }.min { $0.1 < $1.1 }?.0 ?? semesters.first
    }

    private func applyCourseMetadata(
        courseID: UUID,
        name: String,
        code: String,
        group: String,
        subGroup: String,
        lecturer: String,
        room: String,
        hasLecture: Bool?,
        hasPractice: Bool?,
        lectureLecturer: String?,
        lectureRoom: String?,
        practiceLecturer: String?,
        practiceRoom: String?,
        credits: Int?,
        excludeFromCumulativeGPA: Bool?,
        alias: String? = nil,
        symbolName: String?? = nil,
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
        excusedAbsencePenaltyWeight: Double? = nil
    ) {
        mutateCourseRaw(courseID) { course, _ in
            Self.writeMetadata(
                to: &course,
                name: name,
                code: code,
                group: group,
                subGroup: subGroup,
                lecturer: lecturer,
                room: room,
                hasLecture: hasLecture,
                hasPractice: hasPractice,
                lectureLecturer: lectureLecturer,
                lectureRoom: lectureRoom,
                practiceLecturer: practiceLecturer,
                practiceRoom: practiceRoom,
                credits: credits,
                excludeFromCumulativeGPA: excludeFromCumulativeGPA,
                alias: alias,
                symbolName: symbolName,
                departmentTrackID: departmentTrackID,
                startDate: startDate,
                endDate: endDate,
                lectureWeekday: lectureWeekday,
                lectureShiftCode: lectureShiftCode,
                plannedLectureCount: plannedLectureCount,
                practiceWeekday: practiceWeekday,
                practiceShiftCode: practiceShiftCode,
                plannedPracticeCount: plannedPracticeCount,
                absenceLimitPercent: absenceLimitPercent,
                excusedAbsencePenaltyWeight: excusedAbsencePenaltyWeight
            )
        }
    }

    private static func writeMetadata(
        to course: inout Course,
        name: String,
        code: String,
        group: String,
        subGroup: String,
        lecturer: String,
        room: String,
        hasLecture: Bool?,
        hasPractice: Bool?,
        lectureLecturer: String?,
        lectureRoom: String?,
        practiceLecturer: String?,
        practiceRoom: String?,
        credits: Int?,
        excludeFromCumulativeGPA: Bool?,
        alias: String? = nil,
        symbolName: String?? = nil,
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
        excusedAbsencePenaltyWeight: Double? = nil
    ) {
        let normalizedCredits = credits.flatMap { $0 > 0 ? min(20, max(1, $0)) : nil }
        course.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        course.code = code.trimmingCharacters(in: .whitespacesAndNewlines)
        course.group = group.trimmingCharacters(in: .whitespacesAndNewlines)
        course.subGroup = subGroup.trimmingCharacters(in: .whitespacesAndNewlines)
        course.credits = normalizedCredits
        if let excludeFromCumulativeGPA {
            course.excludeFromCumulativeGPA = excludeFromCumulativeGPA
        }
        if let alias {
            course.alias = alias.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if let symbolName {
            let trimmedSymbol = symbolName?.trimmingCharacters(in: .whitespacesAndNewlines)
            course.symbolName = (trimmedSymbol?.isEmpty == false) ? trimmedSymbol : nil
        }
        if let departmentTrackID {
            course.departmentTrackID = departmentTrackID
        }
        if startDate != nil || endDate != nil {
            let nextStart = startDate ?? course.startDate
            let nextEnd = endDate ?? course.endDate
            (course.startDate, course.endDate) = Semester.normalizedDateRange(start: nextStart, end: nextEnd)
        }
        if let lectureWeekday {
            course.lectureWeekday = lectureWeekday
        }
        if let lectureShiftCode {
            course.lectureShiftCode = lectureShiftCode.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if let plannedLectureCount {
            course.plannedLectureCount = max(0, plannedLectureCount)
        }
        if let practiceWeekday {
            course.practiceWeekday = practiceWeekday
        }
        if let practiceShiftCode {
            course.practiceShiftCode = practiceShiftCode.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if let plannedPracticeCount {
            course.plannedPracticeCount = max(0, plannedPracticeCount)
        }
        if let absenceLimitPercent {
            course.absenceLimitPercent = absenceLimitPercent.isFinite ? min(100, max(0, absenceLimitPercent)) : 20
        }
        if let excusedAbsencePenaltyWeight {
            course.excusedAbsencePenaltyWeight = excusedAbsencePenaltyWeight.isFinite ? min(2, max(0, excusedAbsencePenaltyWeight)) : 0
        }

        if let hasLecture { course.hasLecture = hasLecture }
        if let hasPractice { course.hasPractice = hasPractice }

        if let lectureLecturer {
            course.lectureLecturer = lectureLecturer.trimmingCharacters(in: .whitespacesAndNewlines)
        } else if !lecturer.isEmpty && course.hasLecture {
            course.lectureLecturer = lecturer.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if let lectureRoom {
            course.lectureRoom = lectureRoom.trimmingCharacters(in: .whitespacesAndNewlines)
        } else if !room.isEmpty && course.hasLecture {
            course.lectureRoom = room.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if let practiceLecturer {
            course.practiceLecturer = practiceLecturer.trimmingCharacters(in: .whitespacesAndNewlines)
        } else if !lecturer.isEmpty && !course.hasLecture && course.hasPractice {
            course.practiceLecturer = lecturer.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if let practiceRoom {
            course.practiceRoom = practiceRoom.trimmingCharacters(in: .whitespacesAndNewlines)
        } else if !room.isEmpty && !course.hasLecture && course.hasPractice {
            course.practiceRoom = room.trimmingCharacters(in: .whitespacesAndNewlines)
        }

        course.lecturer = (course.hasLecture && !course.lectureLecturer.isEmpty)
            ? course.lectureLecturer
            : (course.hasPractice ? course.practiceLecturer : lecturer.trimmingCharacters(in: .whitespacesAndNewlines))
        course.room = (course.hasLecture && !course.lectureRoom.isEmpty)
            ? course.lectureRoom
            : (course.hasPractice ? course.practiceRoom : room.trimmingCharacters(in: .whitespacesAndNewlines))
        course.lastDashboardUpdatedAt = Date()
    }

    private func applyCourseMode(courseID: UUID, mode: GradingMode) {
        mutateCourseRaw(courseID) { course, standardPreset in
            applyModeTransition(on: &course, to: mode, standardPreset: standardPreset)
        }
    }

    private func applyModeTransition(on course: inout Course, to mode: GradingMode, standardPreset: StandardPreset) {
        guard course.mode != mode else { return }
        course.mode = mode

        switch mode {
        case .standard:
            let oldComponents = course.components
            var rebuilt = standardPreset.makeStandardComponents()
            var usedOldIndices = Set<Int>()

            // Bước 1: khớp chính xác theo tên (mỗi đầu điểm cũ chỉ dùng tối đa 1 lần).
            for idx in rebuilt.indices {
                if let oldIdx = oldComponents.indices.first(where: { candidateIdx in
                    !usedOldIndices.contains(candidateIdx) &&
                    oldComponents[candidateIdx].name.localizedCaseInsensitiveCompare(rebuilt[idx].name) == .orderedSame
                }) {
                    rebuilt[idx].score = oldComponents[oldIdx].score
                    usedOldIndices.insert(oldIdx)
                }
            }

            // Bước 2: fallback theo vị trí chỉ cho đầu điểm chưa được ghép.
            for idx in rebuilt.indices where rebuilt[idx].score == nil {
                if idx < oldComponents.count && !usedOldIndices.contains(idx) {
                    rebuilt[idx].score = oldComponents[idx].score
                    usedOldIndices.insert(idx)
                }
            }

            course.components = rebuilt

        case .custom:
            // Bảo toàn tên, trọng số và thứ tự Custom hiện có; chỉ khởi tạo khi chưa có đầu điểm nào.
            if course.components.isEmpty {
                course.components = standardPreset.makeCustomComponents()
            }

        case .gamify:
            break
        }
    }

    private func applyGamifyChange(to course: inout Course, _ change: (inout Course) -> Void) {
        let oldTotal = course.totalXP
        change(&course)
        let delta = GradeFormatter.roundToTenth(course.totalXP - oldTotal)
        if abs(delta) >= 0.05 {
            course.lastGamifyXPDelta = delta
            course.lastGamifyXPUpdatedAt = Date()
            course.lastGradeUpdatedAt = Date()
        }
    }
}
