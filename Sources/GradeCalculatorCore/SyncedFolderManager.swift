import Foundation

public extension AppData {
    var isEffectivelyEmpty: Bool {
        semesters.isEmpty && standardPreset == .defaultPreset && gamifyPreset == .defaultPreset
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
                        mergedCourses[courseIdx] = pickRicherCourse(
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

        return AppData(
            semesters: mergedSemesters,
            standardPreset: standardPreset,
            gamifyPreset: gamifyPreset
        )
    }

    /// Gộp ba chiều dựa trên bản gốc đồng bộ gần nhất để tôn trọng thao tác xóa kỳ học hoặc môn học.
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
                // Nếu phía remote đã xóa và phía local không sửa đổi kỳ này, chấp nhận xóa.
                if localSem != baseSem {
                    mergedSemesters.append(localSem)
                }
            } else {
                mergedSemesters.append(localSem)
            }
        }

        for remoteSem in remote.semesters where !handledIDs.contains(remoteSem.id) {
            if let baseSem = baseSemestersByID[remoteSem.id] {
                // Nếu phía local đã xóa và phía remote không sửa đổi kỳ này, giữ trạng thái đã xóa.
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
            gamifyPreset: gamifyPreset
        )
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
                        mergedCourses.append(pickRicherCourse(local: localCourse, remote: remoteCourse))
                    }
                } else {
                    mergedCourses.append(pickRicherCourse(local: localCourse, remote: remoteCourse))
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

    private static func pickRicherCourse(local: Course, remote: Course) -> Course {
        if local == remote { return local }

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
}
