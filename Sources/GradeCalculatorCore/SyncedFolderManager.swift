import Foundation

public extension AppData {
    var isEffectivelyEmpty: Bool {
        semesters.isEmpty &&
        standardPreset == .defaultPreset &&
        gamifyPreset == .defaultPreset &&
        studentProfile.isEmpty &&
        shiftSchedules == DepartmentShiftTrack.defaultTracks
    }

    var totalCourseCount: Int {
        semesters.reduce(0) { $0 + $1.courses.count }
    }

    var briefSummary: String {
        AppLocalization.pick(
            "\(semesters.count) kỳ học, \(totalCourseCount) môn học",
            "\(semesters.count) semesters, \(totalCourseCount) courses"
        )
    }
}

/// Đọc và ghi tệp store.json an toàn bằng NSFileCoordinator.
public enum CoordinatedFileIO {
    public static let storeFileName = "store.json"

    public static func storeURL(in folderURL: URL) -> URL {
        folderURL.appendingPathComponent(storeFileName, isDirectory: false)
    }

    public static func coordinatedRead(
        at fileURL: URL,
        presenter: NSFilePresenter? = nil
    ) throws -> Data? {
        var coordError: NSError?
        var innerError: Error?
        var resultData: Data?

        let coordinator = NSFileCoordinator(filePresenter: presenter)
        coordinator.coordinate(readingItemAt: fileURL, options: [], error: &coordError) { coordinatedURL in
            guard FileManager.default.fileExists(atPath: coordinatedURL.path) else {
                resultData = nil
                return
            }
            do {
                resultData = try Data(contentsOf: coordinatedURL)
            } catch {
                innerError = error
            }
        }

        if let coordError { throw coordError }
        if let innerError { throw innerError }
        return resultData
    }

    public static func coordinatedWrite(
        _ data: Data,
        to fileURL: URL,
        presenter: NSFilePresenter? = nil
    ) throws {
        let folder = fileURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

        var coordError: NSError?
        var innerError: Error?

        let coordinator = NSFileCoordinator(filePresenter: presenter)
        coordinator.coordinate(writingItemAt: fileURL, options: .forReplacing, error: &coordError) { coordinatedURL in
            do {
                try data.write(to: coordinatedURL, options: .atomic)
            } catch {
                innerError = error
            }
        }

        if let coordError { throw coordError }
        if let innerError { throw innerError }
    }

    @discardableResult
    public static func writeBackup(
        data: Data,
        prefix: String,
        in folderURL: URL
    ) -> URL? {
        let timestamp = Int(Date().timeIntervalSince1970)
        let fileName = "store.\(prefix)-\(timestamp)-\(UUID().uuidString.prefix(6)).json"
        let backupURL = folderURL.appendingPathComponent(fileName)
        do {
            try FileManager.default.createDirectory(at: folderURL, withIntermediateDirectories: true)
            try data.write(to: backupURL, options: .atomic)
            return backupURL
        } catch {
            return nil
        }
    }
}

/// Gộp dữ liệu hai chiều không làm mất kỳ học hay môn học khi phát sinh xung đột.
public enum AppDataMerger {
    public static func merge(local: AppData, remote: AppData) -> AppData {
        var mergedSemesters = local.semesters

        for remoteSemester in remote.semesters {
            if let existingIndex = mergedSemesters.firstIndex(where: { $0.id == remoteSemester.id }) {
                if mergedSemesters[existingIndex].startDate == nil && mergedSemesters[existingIndex].endDate == nil {
                    mergedSemesters[existingIndex].startDate = remoteSemester.startDate
                    mergedSemesters[existingIndex].endDate = remoteSemester.endDate
                }
                var mergedCourses = mergedSemesters[existingIndex].courses
                for remoteCourse in remoteSemester.courses {
                    if let courseIdx = mergedCourses.firstIndex(where: { $0.id == remoteCourse.id }) {
                        mergedCourses[courseIdx] = mergeCourse(
                            base: nil,
                            local: mergedCourses[courseIdx],
                            remote: remoteCourse
                        )
                    } else {
                        mergedCourses.append(remoteCourse)
                    }
                }
                mergedSemesters[existingIndex].courses = mergedCourses
                if mergedSemesters[existingIndex].academicYear.isEmpty && !remoteSemester.academicYear.isEmpty {
                    mergedSemesters[existingIndex].academicYear = remoteSemester.academicYear
                }
            } else {
                mergedSemesters.append(remoteSemester)
            }
        }

        let standardPreset = (local.standardPreset == .defaultPreset && remote.standardPreset != .defaultPreset)
            ? remote.standardPreset
            : local.standardPreset

        let gamifyPreset = (local.gamifyPreset == .defaultPreset && remote.gamifyPreset != .defaultPreset)
            ? remote.gamifyPreset
            : local.gamifyPreset

        let studentProfile = mergeProfile(base: nil, local: local.studentProfile, remote: remote.studentProfile)
        let shiftSchedules = mergeShiftSchedules(base: nil, local: local.shiftSchedules, remote: remote.shiftSchedules)
        let calendarEvents = mergeCalendarAllDayEvents(base: nil, local: local.calendarEvents, remote: remote.calendarEvents)

        return AppData(
            semesters: mergedSemesters,
            standardPreset: standardPreset,
            gamifyPreset: gamifyPreset,
            studentProfile: studentProfile,
            shiftSchedules: shiftSchedules,
            calendarEvents: calendarEvents
        )
    }

    /// Gộp ba chiều dựa trên bản gốc đồng bộ gần nhất để tôn trọng thao tác xóa kỳ học, môn học hoặc sự kiện.
    public static func mergeThreeWay(base: AppData?, local: AppData, remote: AppData) -> AppData {
        guard let base else {
            return merge(local: local, remote: remote)
        }

        let standardPreset: StandardPreset = {
            if local.standardPreset == base.standardPreset { return remote.standardPreset }
            if remote.standardPreset == base.standardPreset { return local.standardPreset }
            return local.standardPreset
        }()

        let gamifyPreset: GamifyPreset = {
            if local.gamifyPreset == base.gamifyPreset { return remote.gamifyPreset }
            if remote.gamifyPreset == base.gamifyPreset { return local.gamifyPreset }
            return local.gamifyPreset
        }()

        let studentProfile = mergeProfile(base: base.studentProfile, local: local.studentProfile, remote: remote.studentProfile)
        let shiftSchedules = mergeShiftSchedules(base: base.shiftSchedules, local: local.shiftSchedules, remote: remote.shiftSchedules)
        let calendarEvents = mergeCalendarAllDayEvents(base: base.calendarEvents, local: local.calendarEvents, remote: remote.calendarEvents)

        let baseSemestersByID = Dictionary(uniqueKeysWithValues: base.semesters.map { ($0.id, $0) })
        let remoteSemestersByID = Dictionary(uniqueKeysWithValues: remote.semesters.map { ($0.id, $0) })
        var handledIDs = Set<UUID>()
        var mergedSemesters: [Semester] = []

        for localSem in local.semesters {
            handledIDs.insert(localSem.id)
            let baseSem = baseSemestersByID[localSem.id]
            if let remoteSem = remoteSemestersByID[localSem.id] {
                mergedSemesters.append(mergeSemesterThreeWay(base: baseSem, local: localSem, remote: remoteSem))
            } else if let baseSem {
                if localSem != baseSem {
                    mergedSemesters.append(localSem)
                }
            } else {
                mergedSemesters.append(localSem)
            }
        }

        for remoteSem in remote.semesters where !handledIDs.contains(remoteSem.id) {
            if let baseSem = baseSemestersByID[remoteSem.id] {
                if remoteSem != baseSem {
                    mergedSemesters.append(remoteSem)
                }
            } else {
                mergedSemesters.append(remoteSem)
            }
        }

        return AppData(
            semesters: mergedSemesters,
            standardPreset: standardPreset,
            gamifyPreset: gamifyPreset,
            studentProfile: studentProfile,
            shiftSchedules: shiftSchedules,
            calendarEvents: calendarEvents
        )
    }

    private static func mergeCalendarAllDayEvents(
        base: [CalendarAllDayEvent]?,
        local: [CalendarAllDayEvent],
        remote: [CalendarAllDayEvent]
    ) -> [CalendarAllDayEvent] {
        func deduplicatedByID(_ items: [CalendarAllDayEvent]) -> [UUID: CalendarAllDayEvent] {
            var map: [UUID: CalendarAllDayEvent] = [:]
            map.reserveCapacity(items.count)
            for item in items {
                if let existing = map[item.id] {
                    if isNewer(item.updatedAt, than: existing.updatedAt) {
                        map[item.id] = item
                    }
                } else {
                    map[item.id] = item
                }
            }
            return map
        }

        let baseByID = deduplicatedByID(base ?? [])
        let localByID = deduplicatedByID(local)
        let remoteByID = deduplicatedByID(remote)
        var handled = Set<UUID>()
        var result: [CalendarAllDayEvent] = []

        for localItem in localByID.values {
            handled.insert(localItem.id)
            let baseItem = baseByID[localItem.id]
            if let remoteItem = remoteByID[localItem.id] {
                if localItem == remoteItem {
                    result.append(localItem)
                } else if let baseItem, localItem == baseItem {
                    result.append(remoteItem)
                } else if let baseItem, remoteItem == baseItem {
                    result.append(localItem)
                } else {
                    result.append(isNewer(remoteItem.updatedAt, than: localItem.updatedAt) ? remoteItem : localItem)
                }
            } else if let baseItem {
                if localItem != baseItem {
                    result.append(localItem)
                }
            } else {
                result.append(localItem)
            }
        }

        for remoteItem in remoteByID.values where !handled.contains(remoteItem.id) {
            if let baseItem = baseByID[remoteItem.id] {
                if remoteItem != baseItem {
                    result.append(remoteItem)
                }
            } else {
                result.append(remoteItem)
            }
        }

        return result.sorted { lhs, rhs in
            if lhs.startDate != rhs.startDate { return lhs.startDate < rhs.startDate }
            if lhs.endDate != rhs.endDate { return lhs.endDate < rhs.endDate }
            return lhs.title.localizedCaseInsensitiveCompare(rhs.title) == .orderedAscending
        }
    }

    private static func mergeSemesterThreeWay(base: Semester?, local: Semester, remote: Semester) -> Semester {
        var result = local
        if let base {
            if local.name == base.name { result.name = remote.name }
            if local.academicYear == base.academicYear { result.academicYear = remote.academicYear }
            if local.startDate == base.startDate && local.endDate == base.endDate {
                result.startDate = remote.startDate
                result.endDate = remote.endDate
            }
        } else if local.startDate == nil && local.endDate == nil {
            result.startDate = remote.startDate
            result.endDate = remote.endDate
        }
        if result.academicYear.isEmpty && !remote.academicYear.isEmpty {
            result.academicYear = remote.academicYear
        }

        let baseCourses = Dictionary(uniqueKeysWithValues: (base?.courses ?? []).map { ($0.id, $0) })
        let remoteCourses = Dictionary(uniqueKeysWithValues: remote.courses.map { ($0.id, $0) })
        var handledCourseIDs = Set<UUID>()
        var mergedCourses: [Course] = []

        for localCourse in local.courses {
            handledCourseIDs.insert(localCourse.id)
            let baseCourse = baseCourses[localCourse.id]
            if let remoteCourse = remoteCourses[localCourse.id] {
                if let baseCourse {
                    if localCourse == baseCourse {
                        mergedCourses.append(remoteCourse)
                    } else if remoteCourse == baseCourse {
                        mergedCourses.append(localCourse)
                    } else {
                        mergedCourses.append(mergeCourse(base: baseCourse, local: localCourse, remote: remoteCourse))
                    }
                } else {
                    mergedCourses.append(mergeCourse(base: nil, local: localCourse, remote: remoteCourse))
                }
            } else if let baseCourse {
                if localCourse != baseCourse {
                    mergedCourses.append(localCourse)
                }
            } else {
                mergedCourses.append(localCourse)
            }
        }

        for remoteCourse in remote.courses where !handledCourseIDs.contains(remoteCourse.id) {
            if let baseCourse = baseCourses[remoteCourse.id] {
                if remoteCourse != baseCourse {
                    mergedCourses.append(remoteCourse)
                }
            } else {
                mergedCourses.append(remoteCourse)
            }
        }

        result.courses = mergedCourses
        return result
    }

    // MARK: - Independent Field-Group Course Merge (Điểm số & Điểm danh / Sổ tay độc lập)

    private static func mergeCourse(base: Course?, local: Course, remote: Course) -> Course {
        if local == remote { return local }

        let gradingWinner = pickRicherGradingCourse(base: base, local: local, remote: remote)
        var result = local

        // 1. Khối Điểm số & Gamify (giữ nguyên heuristic chọn bản điểm tốt hơn khi xung đột)
        result.mode = gradingWinner.mode
        result.components = gradingWinner.components
        result.gamifyBaseXP = gradingWinner.gamifyBaseXP
        result.gamifyItems = gradingWinner.gamifyItems
        result.lastGamifyXPDelta = gradingWinner.lastGamifyXPDelta
        result.lastGamifyXPUpdatedAt = gradingWinner.lastGamifyXPUpdatedAt
        result.isGamifyCompleted = gradingWinner.isGamifyCompleted
        result.didAutoCompleteGamify = gradingWinner.didAutoCompleteGamify
        result.lastGradeUpdatedAt = latestDate(local.lastGradeUpdatedAt, remote.lastGradeUpdatedAt)
        result.credits = resolveScalar(base: base?.credits, local: local.credits, remote: remote.credits, preferRemoteIfEmpty: local.credits == nil)
        result.excludeFromCumulativeGPA = resolveScalar(base: base?.excludeFromCumulativeGPA, local: local.excludeFromCumulativeGPA, remote: remote.excludeFromCumulativeGPA)

        // 2. Khối Metadata & Lịch học / Chính sách chuyên cần
        let preferRemoteDashboard = isNewer(remote.lastDashboardUpdatedAt, than: local.lastDashboardUpdatedAt)
        result.name = resolveString(base: base?.name, local: local.name, remote: remote.name, preferRemoteOnConflict: preferRemoteDashboard)
        result.code = resolveString(base: base?.code, local: local.code, remote: remote.code, preferRemoteOnConflict: preferRemoteDashboard)
        result.symbolName = resolveScalar(
            base: base.map { $0.symbolName }, local: local.symbolName, remote: remote.symbolName,
            preferRemoteIfEmpty: local.symbolName == nil,
            preferRemoteOnConflict: preferRemoteDashboard && (base != nil || remote.symbolName != nil)
        )
        result.alias = resolveString(base: base?.alias, local: local.alias, remote: remote.alias, preferRemoteOnConflict: preferRemoteDashboard)
        result.group = resolveString(base: base?.group, local: local.group, remote: remote.group, preferRemoteOnConflict: preferRemoteDashboard)
        result.subGroup = resolveString(base: base?.subGroup, local: local.subGroup, remote: remote.subGroup, preferRemoteOnConflict: preferRemoteDashboard)
        result.lecturer = resolveString(base: base?.lecturer, local: local.lecturer, remote: remote.lecturer, preferRemoteOnConflict: preferRemoteDashboard)
        result.room = resolveString(base: base?.room, local: local.room, remote: remote.room, preferRemoteOnConflict: preferRemoteDashboard)
        result.hasLecture = resolveScalar(base: base?.hasLecture, local: local.hasLecture, remote: remote.hasLecture, preferRemoteOnConflict: preferRemoteDashboard)
        result.hasPractice = resolveScalar(base: base?.hasPractice, local: local.hasPractice, remote: remote.hasPractice, preferRemoteOnConflict: preferRemoteDashboard)
        result.lectureLecturer = resolveString(base: base?.lectureLecturer, local: local.lectureLecturer, remote: remote.lectureLecturer, preferRemoteOnConflict: preferRemoteDashboard)
        result.lectureRoom = resolveString(base: base?.lectureRoom, local: local.lectureRoom, remote: remote.lectureRoom, preferRemoteOnConflict: preferRemoteDashboard)
        result.practiceLecturer = resolveString(base: base?.practiceLecturer, local: local.practiceLecturer, remote: remote.practiceLecturer, preferRemoteOnConflict: preferRemoteDashboard)
        result.practiceRoom = resolveString(base: base?.practiceRoom, local: local.practiceRoom, remote: remote.practiceRoom, preferRemoteOnConflict: preferRemoteDashboard)

        result.departmentTrackID = resolveScalar(
            base: base?.departmentTrackID,
            local: local.departmentTrackID,
            remote: remote.departmentTrackID,
            preferRemoteIfEmpty: local.departmentTrackID == nil,
            preferRemoteOnConflict: preferRemoteDashboard
        )
        result.startDate = resolveScalar(
            base: base?.startDate,
            local: local.startDate,
            remote: remote.startDate,
            preferRemoteIfEmpty: local.startDate == nil,
            preferRemoteOnConflict: preferRemoteDashboard
        )
        result.endDate = resolveScalar(
            base: base?.endDate,
            local: local.endDate,
            remote: remote.endDate,
            preferRemoteIfEmpty: local.endDate == nil,
            preferRemoteOnConflict: preferRemoteDashboard
        )
        result.lectureWeekday = resolveScalar(
            base: base?.lectureWeekday,
            local: local.lectureWeekday,
            remote: remote.lectureWeekday,
            preferRemoteIfEmpty: local.lectureWeekday == nil,
            preferRemoteOnConflict: preferRemoteDashboard
        )
        result.lectureShiftCode = resolveString(base: base?.lectureShiftCode, local: local.lectureShiftCode, remote: remote.lectureShiftCode, preferRemoteOnConflict: preferRemoteDashboard)
        result.plannedLectureCount = resolveScalar(
            base: base?.plannedLectureCount,
            local: local.plannedLectureCount,
            remote: remote.plannedLectureCount,
            preferRemoteIfEmpty: local.plannedLectureCount == 0 && remote.plannedLectureCount > 0,
            preferRemoteOnConflict: preferRemoteDashboard
        )
        result.practiceWeekday = resolveScalar(
            base: base?.practiceWeekday,
            local: local.practiceWeekday,
            remote: remote.practiceWeekday,
            preferRemoteIfEmpty: local.practiceWeekday == nil,
            preferRemoteOnConflict: preferRemoteDashboard
        )
        result.practiceShiftCode = resolveString(base: base?.practiceShiftCode, local: local.practiceShiftCode, remote: remote.practiceShiftCode, preferRemoteOnConflict: preferRemoteDashboard)
        result.plannedPracticeCount = resolveScalar(
            base: base?.plannedPracticeCount,
            local: local.plannedPracticeCount,
            remote: remote.plannedPracticeCount,
            preferRemoteIfEmpty: local.plannedPracticeCount == 0 && remote.plannedPracticeCount > 0,
            preferRemoteOnConflict: preferRemoteDashboard
        )
        result.absenceLimitPercent = resolveScalar(base: base?.absenceLimitPercent, local: local.absenceLimitPercent, remote: remote.absenceLimitPercent, preferRemoteOnConflict: preferRemoteDashboard)
        result.excusedAbsencePenaltyWeight = resolveScalar(base: base?.excusedAbsencePenaltyWeight, local: local.excusedAbsencePenaltyWeight, remote: remote.excusedAbsencePenaltyWeight, preferRemoteOnConflict: preferRemoteDashboard)

        // 3. Khối Sự kiện & Điểm danh (hợp nhất theo UUID + occurrenceKey, tôn trọng xóa 3 chiều)
        let mergedTombstones = mergeDeletedOccurrenceKeys(
            base: base?.deletedOccurrenceKeys,
            local: local.deletedOccurrenceKeys,
            remote: remote.deletedOccurrenceKeys
        )
        result.events = mergeEvents(
            base: base?.events,
            local: local.events,
            remote: remote.events,
            deletedOccurrenceKeys: mergedTombstones
        )
        let activeOccurrenceKeys = Set(result.events.compactMap(\.occurrenceKey))
        result.deletedOccurrenceKeys = mergedTombstones.subtracting(activeOccurrenceKeys).sorted()

        // 4. Khối Sổ tay môn học
        result.notebook = mergeNotebook(base: base?.notebook, local: local.notebook, remote: remote.notebook)
        result.lastDashboardUpdatedAt = latestDate(local.lastDashboardUpdatedAt, remote.lastDashboardUpdatedAt)

        return result
    }

    private static func pickRicherGradingCourse(base: Course?, local: Course, remote: Course) -> Course {
        if let base {
            let localGradingChanged = !gradingEquals(local, base)
            let remoteGradingChanged = !gradingEquals(remote, base)
            if !localGradingChanged && remoteGradingChanged { return remote }
            if localGradingChanged && !remoteGradingChanged { return local }
        }

        if let localGradeDate = local.lastGradeUpdatedAt, let remoteGradeDate = remote.lastGradeUpdatedAt {
            if remoteGradeDate > localGradeDate { return remote }
            if localGradeDate > remoteGradeDate { return local }
        } else if remote.lastGradeUpdatedAt != nil && local.lastGradeUpdatedAt == nil {
            return remote
        } else if local.lastGradeUpdatedAt != nil && remote.lastGradeUpdatedAt == nil {
            return local
        }

        if local.mode == .gamify && remote.mode == .gamify {
            if let localDate = local.lastGamifyXPUpdatedAt, let remoteDate = remote.lastGamifyXPUpdatedAt {
                if remoteDate > localDate { return remote }
                if localDate > remoteDate { return local }
            } else if remote.lastGamifyXPUpdatedAt != nil && local.lastGamifyXPUpdatedAt == nil {
                return remote
            }
        }

        let localScoreCount = local.components.filter { $0.score != nil }.count
        let remoteScoreCount = remote.components.filter { $0.score != nil }.count
        if remoteScoreCount != localScoreCount {
            return remoteScoreCount > localScoreCount ? remote : local
        }

        if remote.totalXP != local.totalXP {
            return remote.totalXP > local.totalXP ? remote : local
        }

        return local
    }

    private static func gradingEquals(_ lhs: Course, _ rhs: Course) -> Bool {
        lhs.mode == rhs.mode &&
        lhs.components == rhs.components &&
        lhs.gamifyBaseXP == rhs.gamifyBaseXP &&
        lhs.gamifyItems == rhs.gamifyItems &&
        lhs.isGamifyCompleted == rhs.isGamifyCompleted &&
        lhs.didAutoCompleteGamify == rhs.didAutoCompleteGamify
    }

    private static func mergeDeletedOccurrenceKeys(
        base: [String]?,
        local: [String],
        remote: [String]
    ) -> Set<String> {
        let localSet = Set(local)
        let remoteSet = Set(remote)
        guard let base else {
            return localSet.union(remoteSet)
        }
        let baseSet = Set(base)
        // Giữ khóa nếu cả hai còn, hoặc một bên mới thêm vào tombstone (chưa có ở base).
        let keptFromBase = baseSet.intersection(localSet).intersection(remoteSet)
        let addedByLocal = localSet.subtracting(baseSet)
        let addedByRemote = remoteSet.subtracting(baseSet)
        return keptFromBase.union(addedByLocal).union(addedByRemote)
    }

    private static func mergeEvents(
        base: [AcademicEvent]?,
        local: [AcademicEvent],
        remote: [AcademicEvent],
        deletedOccurrenceKeys: Set<String>
    ) -> [AcademicEvent] {
        let baseByID = Dictionary(uniqueKeysWithValues: (base ?? []).map { ($0.id, $0) })
        var baseByOccurrence: [String: AcademicEvent] = [:]
        for item in base ?? [] {
            if let key = item.occurrenceKey, !key.isEmpty {
                baseByOccurrence[key] = item
            }
        }
        let remoteByID = Dictionary(uniqueKeysWithValues: remote.map { ($0.id, $0) })
        var handledRemoteIDs = Set<UUID>()
        var merged: [AcademicEvent] = []

        var remoteByOccurrence: [String: AcademicEvent] = [:]
        for item in remote {
            if let key = item.occurrenceKey, !key.isEmpty {
                remoteByOccurrence[key] = item
            }
        }

        for localEvent in local {
            let matchedRemote: AcademicEvent?
            if let byID = remoteByID[localEvent.id] {
                matchedRemote = byID
            } else if let key = localEvent.occurrenceKey, let byKey = remoteByOccurrence[key] {
                matchedRemote = byKey
            } else {
                matchedRemote = nil
            }

            let matchedBase = baseByID[localEvent.id]
                ?? matchedRemote.flatMap { baseByID[$0.id] }
                ?? localEvent.occurrenceKey.flatMap { baseByOccurrence[$0] }

            if let remoteEvent = matchedRemote {
                handledRemoteIDs.insert(remoteEvent.id)
                merged.append(mergeSingleEvent(base: matchedBase, local: localEvent, remote: remoteEvent))
            } else if let baseEvent = matchedBase {
                if !eventContentEquals(localEvent, baseEvent) {
                    merged.append(localEvent)
                }
            } else {
                if let key = localEvent.occurrenceKey, deletedOccurrenceKeys.contains(key),
                   localEvent.attendanceStatus == .unmarked && !localEvent.isManuallyEdited {
                    continue
                }
                merged.append(localEvent)
            }
        }

        for remoteEvent in remote where !handledRemoteIDs.contains(remoteEvent.id) {
            let matchedBase = baseByID[remoteEvent.id]
                ?? remoteEvent.occurrenceKey.flatMap { baseByOccurrence[$0] }
            if let baseEvent = matchedBase {
                if !eventContentEquals(remoteEvent, baseEvent) {
                    merged.append(remoteEvent)
                }
            } else {
                if let key = remoteEvent.occurrenceKey, deletedOccurrenceKeys.contains(key),
                   remoteEvent.attendanceStatus == .unmarked && !remoteEvent.isManuallyEdited {
                    continue
                }
                merged.append(remoteEvent)
            }
        }

        return merged.sorted { lhs, rhs in
            if lhs.startDate != rhs.startDate { return lhs.startDate < rhs.startDate }
            return lhs.id.uuidString < rhs.id.uuidString
        }
    }

    private static func eventContentEquals(_ lhs: AcademicEvent, _ rhs: AcademicEvent) -> Bool {
        lhs.title == rhs.title &&
        lhs.kind == rhs.kind &&
        lhs.startDate == rhs.startDate &&
        lhs.endDate == rhs.endDate &&
        lhs.roomOverride == rhs.roomOverride &&
        lhs.shiftOverride == rhs.shiftOverride &&
        lhs.attendanceStatus == rhs.attendanceStatus &&
        lhs.exemptFromAttendancePenalty == rhs.exemptFromAttendancePenalty &&
        lhs.submissionStatus == rhs.submissionStatus &&
        lhs.submissionPlatform == rhs.submissionPlatform &&
        lhs.examStatus == rhs.examStatus &&
        lhs.externalLink == rhs.externalLink &&
        lhs.checklist == rhs.checklist &&
        lhs.notes == rhs.notes &&
        lhs.occurrenceKey == rhs.occurrenceKey &&
        lhs.isManuallyEdited == rhs.isManuallyEdited
    }

    private static func mergeSingleEvent(base: AcademicEvent?, local: AcademicEvent, remote: AcademicEvent) -> AcademicEvent {
        if local == remote { return local }
        if let base {
            if eventContentEquals(local, base) {
                var r = remote
                r.id = local.id
                return r
            }
            if eventContentEquals(remote, base) { return local }
        }

        let preferRemote = isNewer(remote.updatedAt, than: local.updatedAt)

        // Merge từng trường độc lập dựa trên baseline để đổi lịch (giờ/phòng) và đổi trạng thái không ghi đè nhau.
        let mergedAttendance: AttendanceStatus = {
            if let base {
                return resolveScalar(base: base.attendanceStatus, local: local.attendanceStatus, remote: remote.attendanceStatus, preferRemoteOnConflict: preferRemote)
            }
            if local.attendanceStatus == .unmarked && remote.attendanceStatus != .unmarked { return remote.attendanceStatus }
            if remote.attendanceStatus == .unmarked && local.attendanceStatus != .unmarked { return local.attendanceStatus }
            return preferRemote ? remote.attendanceStatus : local.attendanceStatus
        }()

        let mergedSubmission = resolveScalar(
            base: base?.submissionStatus,
            local: local.submissionStatus,
            remote: remote.submissionStatus,
            preferRemoteOnConflict: preferRemote
        )
        let mergedExam = resolveScalar(
            base: base?.examStatus,
            local: local.examStatus,
            remote: remote.examStatus,
            preferRemoteOnConflict: preferRemote
        )

        return AcademicEvent(
            id: local.id,
            title: resolveString(base: base?.title, local: local.title, remote: remote.title, preferRemoteOnConflict: preferRemote),
            kind: resolveScalar(base: base?.kind, local: local.kind, remote: remote.kind, preferRemoteOnConflict: preferRemote),
            startDate: resolveScalar(base: base?.startDate, local: local.startDate, remote: remote.startDate, preferRemoteOnConflict: preferRemote),
            endDate: resolveScalar(base: base?.endDate, local: local.endDate, remote: remote.endDate, preferRemoteIfEmpty: local.endDate == nil, preferRemoteOnConflict: preferRemote),
            roomOverride: resolveString(base: base?.roomOverride, local: local.roomOverride, remote: remote.roomOverride, preferRemoteOnConflict: preferRemote),
            shiftOverride: resolveString(base: base?.shiftOverride, local: local.shiftOverride, remote: remote.shiftOverride, preferRemoteOnConflict: preferRemote),
            attendanceStatus: mergedAttendance,
            exemptFromAttendancePenalty: resolveScalar(
                base: base?.exemptFromAttendancePenalty,
                local: local.exemptFromAttendancePenalty,
                remote: remote.exemptFromAttendancePenalty,
                preferRemoteOnConflict: preferRemote
            ),
            submissionStatus: mergedSubmission,
            submissionPlatform: resolveScalar(base: base?.submissionPlatform, local: local.submissionPlatform, remote: remote.submissionPlatform, preferRemoteIfEmpty: local.submissionPlatform == nil, preferRemoteOnConflict: preferRemote),
            examStatus: mergedExam,
            externalLink: resolveString(base: base?.externalLink, local: local.externalLink, remote: remote.externalLink, preferRemoteOnConflict: preferRemote),
            checklist: mergeChecklist(base: base?.checklist, local: local.checklist, remote: remote.checklist),
            notes: resolveString(base: base?.notes, local: local.notes, remote: remote.notes, preferRemoteOnConflict: preferRemote),
            occurrenceKey: local.occurrenceKey ?? remote.occurrenceKey,
            isManuallyEdited: local.isManuallyEdited || remote.isManuallyEdited,
            updatedAt: latestDate(local.updatedAt, remote.updatedAt)
        )
    }

    private static func mergeChecklist(
        base: [EventChecklistItem]?,
        local: [EventChecklistItem],
        remote: [EventChecklistItem]
    ) -> [EventChecklistItem] {
        let baseByID = Dictionary(uniqueKeysWithValues: (base ?? []).map { ($0.id, $0) })
        let remoteByID = Dictionary(uniqueKeysWithValues: remote.map { ($0.id, $0) })
        var handled = Set<UUID>()
        var result: [EventChecklistItem] = []

        for localItem in local {
            handled.insert(localItem.id)
            if let remoteItem = remoteByID[localItem.id] {
                if let baseItem = baseByID[localItem.id] {
                    if localItem == baseItem { result.append(remoteItem) }
                    else if remoteItem == baseItem { result.append(localItem) }
                    else { result.append(isNewer(remoteItem.updatedAt, than: localItem.updatedAt) ? remoteItem : localItem) }
                } else {
                    result.append(isNewer(remoteItem.updatedAt, than: localItem.updatedAt) ? remoteItem : localItem)
                }
            } else if let baseItem = baseByID[localItem.id] {
                if localItem != baseItem { result.append(localItem) }
            } else {
                result.append(localItem)
            }
        }

        for remoteItem in remote where !handled.contains(remoteItem.id) {
            if let baseItem = baseByID[remoteItem.id] {
                if remoteItem != baseItem { result.append(remoteItem) }
            } else {
                result.append(remoteItem)
            }
        }
        return result
    }

    private static func mergeNotebook(base: CourseNotebook?, local: CourseNotebook, remote: CourseNotebook) -> CourseNotebook {
        if local == remote { return local }
        if let base {
            if local == base { return remote }
            if remote == base { return local }
        }
        let preferRemote = isNewer(remote.updatedAt, than: local.updatedAt)
        return CourseNotebook(
            enrollmentKey: resolveString(base: base?.enrollmentKey, local: local.enrollmentKey, remote: remote.enrollmentKey, preferRemoteOnConflict: preferRemote),
            teamName: resolveString(base: base?.teamName, local: local.teamName, remote: remote.teamName, preferRemoteOnConflict: preferRemote),
            links: mergeIdentifiableItems(base: base?.links, local: local.links, remote: remote.links, updatedAt: \.updatedAt),
            teammates: mergeIdentifiableItems(base: base?.teammates, local: local.teammates, remote: remote.teammates, updatedAt: \.updatedAt),
            notes: resolveString(base: base?.notes, local: local.notes, remote: remote.notes, preferRemoteOnConflict: preferRemote),
            updatedAt: latestDate(local.updatedAt, remote.updatedAt)
        )
    }

    private static func mergeProfile(base: StudentProfile?, local: StudentProfile, remote: StudentProfile) -> StudentProfile {
        if local == remote { return local }
        if let base {
            if local == base { return remote }
            if remote == base { return local }
        }
        let preferRemote = isNewer(remote.updatedAt, than: local.updatedAt)
        return StudentProfile(
            fullName: resolveString(base: base?.fullName, local: local.fullName, remote: remote.fullName, preferRemoteOnConflict: preferRemote),
            studentID: resolveString(base: base?.studentID, local: local.studentID, remote: remote.studentID, preferRemoteOnConflict: preferRemote),
            className: resolveString(base: base?.className, local: local.className, remote: remote.className, preferRemoteOnConflict: preferRemote),
            defaultDepartmentTrackID: resolveScalar(
                base: base?.defaultDepartmentTrackID,
                local: local.defaultDepartmentTrackID,
                remote: remote.defaultDepartmentTrackID,
                preferRemoteIfEmpty: local.defaultDepartmentTrackID == nil,
                preferRemoteOnConflict: preferRemote
            ),
            updatedAt: latestDate(local.updatedAt, remote.updatedAt)
        )
    }

    private static func mergeShiftSchedules(
        base: [DepartmentShiftTrack]?,
        local: [DepartmentShiftTrack],
        remote: [DepartmentShiftTrack]
    ) -> [DepartmentShiftTrack] {
        if local == remote { return local }
        if let base {
            if local == base { return remote }
            if remote == base { return local }
        } else {
            if local == DepartmentShiftTrack.defaultTracks && remote != DepartmentShiftTrack.defaultTracks {
                return remote
            }
            if remote == DepartmentShiftTrack.defaultTracks && local != DepartmentShiftTrack.defaultTracks {
                return local
            }
        }

        let baseByID = Dictionary(uniqueKeysWithValues: (base ?? []).map { ($0.id, $0) })
        let remoteByID = Dictionary(uniqueKeysWithValues: remote.map { ($0.id, $0) })
        var handled = Set<String>()
        var result: [DepartmentShiftTrack] = []

        for localTrack in local {
            handled.insert(localTrack.id)
            if let remoteTrack = remoteByID[localTrack.id] {
                if let baseTrack = baseByID[localTrack.id] {
                    if localTrack == baseTrack {
                        result.append(remoteTrack)
                    } else if remoteTrack == baseTrack {
                        result.append(localTrack)
                    } else {
                        result.append(mergeSingleTrack(base: baseTrack, local: localTrack, remote: remoteTrack))
                    }
                } else {
                    result.append(mergeSingleTrack(base: nil, local: localTrack, remote: remoteTrack))
                }
            } else if let baseTrack = baseByID[localTrack.id] {
                if localTrack != baseTrack { result.append(localTrack) }
            } else {
                result.append(localTrack)
            }
        }

        for remoteTrack in remote where !handled.contains(remoteTrack.id) {
            if let baseTrack = baseByID[remoteTrack.id] {
                if remoteTrack != baseTrack { result.append(remoteTrack) }
            } else {
                result.append(remoteTrack)
            }
        }

        return result.isEmpty ? DepartmentShiftTrack.defaultTracks : result
    }

    private static func mergeSingleTrack(
        base: DepartmentShiftTrack?,
        local: DepartmentShiftTrack,
        remote: DepartmentShiftTrack
    ) -> DepartmentShiftTrack {
        let name = resolveString(base: base?.name, local: local.name, remote: remote.name, preferRemoteOnConflict: false)
        let baseSlots = Dictionary(uniqueKeysWithValues: (base?.slots ?? []).map { ($0.id, $0) })
        let remoteSlots = Dictionary(uniqueKeysWithValues: remote.slots.map { ($0.id, $0) })
        var handled = Set<String>()
        var slots: [ShiftSlotTime] = []

        for localSlot in local.slots {
            handled.insert(localSlot.id)
            if let remoteSlot = remoteSlots[localSlot.id] {
                if let baseSlot = baseSlots[localSlot.id], localSlot == baseSlot {
                    slots.append(remoteSlot)
                } else {
                    slots.append(localSlot)
                }
            } else if let baseSlot = baseSlots[localSlot.id] {
                if localSlot != baseSlot { slots.append(localSlot) }
            } else {
                slots.append(localSlot)
            }
        }

        for remoteSlot in remote.slots where !handled.contains(remoteSlot.id) {
            if let baseSlot = baseSlots[remoteSlot.id] {
                if remoteSlot != baseSlot { slots.append(remoteSlot) }
            } else {
                slots.append(remoteSlot)
            }
        }

        return DepartmentShiftTrack(id: local.id, name: name, slots: slots)
    }

    private static func mergeIdentifiableItems<T: Identifiable & Equatable>(
        base: [T]?,
        local: [T],
        remote: [T],
        updatedAt: KeyPath<T, Date?>
    ) -> [T] {
        let baseByID = Dictionary(uniqueKeysWithValues: (base ?? []).map { ($0.id, $0) })
        let remoteByID = Dictionary(uniqueKeysWithValues: remote.map { ($0.id, $0) })
        var handled = Set<T.ID>()
        var result: [T] = []

        for localItem in local {
            handled.insert(localItem.id)
            if let remoteItem = remoteByID[localItem.id] {
                if let baseItem = baseByID[localItem.id] {
                    if localItem == baseItem { result.append(remoteItem) }
                    else if remoteItem == baseItem { result.append(localItem) }
                    else { result.append(isNewer(remoteItem[keyPath: updatedAt], than: localItem[keyPath: updatedAt]) ? remoteItem : localItem) }
                } else {
                    result.append(isNewer(remoteItem[keyPath: updatedAt], than: localItem[keyPath: updatedAt]) ? remoteItem : localItem)
                }
            } else if let baseItem = baseByID[localItem.id] {
                if localItem != baseItem { result.append(localItem) }
            } else {
                result.append(localItem)
            }
        }

        for remoteItem in remote where !handled.contains(remoteItem.id) {
            if let baseItem = baseByID[remoteItem.id] {
                if remoteItem != baseItem { result.append(remoteItem) }
            } else {
                result.append(remoteItem)
            }
        }
        return result
    }

    private static func resolveString(
        base: String?,
        local: String,
        remote: String,
        preferRemoteOnConflict: Bool
    ) -> String {
        if let base {
            if local == base { return remote }
            if remote == base { return local }
            return preferRemoteOnConflict ? remote : local
        }
        if local.isEmpty && !remote.isEmpty { return remote }
        if remote.isEmpty && !local.isEmpty { return local }
        return preferRemoteOnConflict ? remote : local
    }

    private static func resolveScalar<T: Equatable>(
        base: T?,
        local: T,
        remote: T,
        preferRemoteIfEmpty: Bool = false,
        preferRemoteOnConflict: Bool = false
    ) -> T {
        if let base {
            if local == base { return remote }
            if remote == base { return local }
            return preferRemoteOnConflict ? remote : local
        }
        if preferRemoteIfEmpty { return remote }
        return preferRemoteOnConflict ? remote : local
    }

    private static func isNewer(_ lhs: Date?, than rhs: Date?) -> Bool {
        switch (lhs, rhs) {
        case let (l?, r?): return l > r
        case (_?, nil): return true
        default: return false
        }
    }

    private static func latestDate(_ lhs: Date?, _ rhs: Date?) -> Date? {
        switch (lhs, rhs) {
        case let (l?, r?): return max(l, r)
        case let (l?, nil): return l
        case let (nil, r?): return r
        case (nil, nil): return nil
        }
    }
}
