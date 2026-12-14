import Foundation
import Observation

@MainActor
@Observable
public final class GradeStore {
    public var data: AppData
    public var selectedCourseID: UUID?
    public var selectedSemesterID: UUID?
    public var storageWarning: String?
    public private(set) var isPersistenceLocked: Bool = false

    private var undoStack: [AppData] = []
    private let maxUndoCount = 30
    public var canUndo: Bool { !undoStack.isEmpty }

    private let storageURL: URL
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder

    public init(storageURL: URL? = nil) {
        let resolvedURL = storageURL ?? Self.defaultStorageURL()
        self.storageURL = resolvedURL

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        self.encoder = encoder
        self.decoder = JSONDecoder()

        let loadResult = Self.loadData(from: resolvedURL, decoder: decoder)
        self.data = loadResult.data
        self.storageWarning = loadResult.warning
        self.isPersistenceLocked = loadResult.lockPersistence
        self.selectedSemesterID = loadResult.data.semesters.first?.id
        self.selectedCourseID = loadResult.data.semesters.first?.courses.first?.id
    }

    public static func defaultStorageURL() -> URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        return appSupport
            .appendingPathComponent("GradeCalculator", isDirectory: true)
            .appendingPathComponent("store.json")
    }

    private static func loadData(
        from url: URL,
        decoder: JSONDecoder
    ) -> (data: AppData, warning: String?, lockPersistence: Bool) {
        guard FileManager.default.fileExists(atPath: url.path) else {
            return (AppData(), nil, false)
        }
        do {
            let raw = try Data(contentsOf: url)
            let decoded = try decoder.decode(AppData.self, from: raw)
            let sanitized = sanitizeLoadedData(decoded)
            return (sanitized.data, sanitized.warning, false)
        } catch {
            // Chỉ mở khóa ghi khi sao lưu được bản gốc; nếu sao lưu lỗi, khóa ghi để không mất dữ liệu gốc.
            let timestamp = Int(Date().timeIntervalSince1970)
            let backupURL = url.deletingLastPathComponent()
                .appendingPathComponent("store.corrupt-\(timestamp)-\(UUID().uuidString.prefix(6)).json")
            do {
                try FileManager.default.copyItem(at: url, to: backupURL)
                return (
                    AppData(),
                    "Không đọc được dữ liệu cũ. Đã sao lưu bản gốc tại \(backupURL.lastPathComponent).",
                    false
                )
            } catch {
                return (
                    AppData(),
                    "Không đọc được dữ liệu cũ và không thể sao lưu bản gốc (\(error.localizedDescription)). Đã tạm khóa tự động ghi đè để bảo vệ dữ liệu.",
                    true
                )
            }
        }
    }

    private static func sanitizeLoadedData(_ raw: AppData) -> (data: AppData, warning: String?) {
        var clean = raw
        var warnings: [String] = []

        if clean.standardPreset.validate() != nil {
            clean.standardPreset = .defaultPreset
            warnings.append("Preset Mặc định trong tệp lưu không hợp lệ nên đã khôi phục về gốc.")
        }
        if clean.gamifyPreset.validate() != nil {
            clean.gamifyPreset = .defaultPreset
            warnings.append("Preset Gamify trong tệp lưu không hợp lệ nên đã khôi phục về gốc.")
        } else {
            clean.gamifyPreset.tiers.sort { $0.minXP < $1.minXP }
        }

        for sIdx in clean.semesters.indices {
            for cIdx in clean.semesters[sIdx].courses.indices {
                if let credits = clean.semesters[sIdx].courses[cIdx].credits {
                    clean.semesters[sIdx].courses[cIdx].credits = credits > 0 ? min(20, max(1, credits)) : nil
                }
                if let delta = clean.semesters[sIdx].courses[cIdx].lastGamifyXPDelta {
                    clean.semesters[sIdx].courses[cIdx].lastGamifyXPDelta = delta.isFinite ? (delta * 10).rounded() / 10.0 : nil
                }
                clean.semesters[sIdx].courses[cIdx].gamifyBaseXP = clean.semesters[sIdx].courses[cIdx].gamifyBaseXP.isFinite
                    ? (min(Course.maxXPValue, max(0, clean.semesters[sIdx].courses[cIdx].gamifyBaseXP)) * 10).rounded() / 10.0
                    : 0
                for iIdx in clean.semesters[sIdx].courses[cIdx].gamifyItems.indices {
                    let rawItemXP = clean.semesters[sIdx].courses[cIdx].gamifyItems[iIdx].xp
                    clean.semesters[sIdx].courses[cIdx].gamifyItems[iIdx].xp = rawItemXP.isFinite
                        ? (min(Course.maxXPValue, max(0, rawItemXP)) * 10).rounded() / 10.0
                        : 0
                }
                for compIdx in clean.semesters[sIdx].courses[cIdx].components.indices {
                    if let weight = clean.semesters[sIdx].courses[cIdx].components[compIdx].weightPercent {
                        clean.semesters[sIdx].courses[cIdx].components[compIdx].weightPercent = weight.isFinite
                            ? min(100, max(0, weight))
                            : nil
                    }
                    if let score = clean.semesters[sIdx].courses[cIdx].components[compIdx].score {
                        clean.semesters[sIdx].courses[cIdx].components[compIdx].score = score.isFinite
                            ? min(10, max(0, score))
                            : nil
                    }
                }
            }
        }

        let joinedWarning = warnings.isEmpty ? nil : warnings.joined(separator: " ")
        return (clean, joinedWarning)
    }

    @discardableResult
    public func save() -> String? {
        guard !isPersistenceLocked else {
            return "Đang tạm khóa ghi đè để bảo vệ tệp dữ liệu gốc bị lỗi."
        }
        do {
            let folder = storageURL.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let encoded = try encoder.encode(data)
            try encoded.write(to: storageURL, options: .atomic)
            return nil
        } catch {
            let message = "Không thể lưu dữ liệu: \(error.localizedDescription)"
            storageWarning = message
            return message
        }
    }

    public func unlockPersistenceAndSave() {
        isPersistenceLocked = false
        _ = save()
    }

    // MARK: - Selection & Undo

    public func selectSemester(id: UUID) {
        selectedSemesterID = id
        selectedCourseID = nil
    }

    public func selectCourse(id: UUID) {
        selectedCourseID = id
        selectedSemesterID = semester(containingCourseID: id)?.id
    }

    public func semester(for id: UUID?) -> Semester? {
        guard let id else { return nil }
        return data.semesters.first { $0.id == id }
    }

    public func undo() {
        guard let previous = undoStack.popLast() else { return }
        data = previous
        if let selectedCourseID, course(for: selectedCourseID) != nil {
            selectedSemesterID = semester(containingCourseID: selectedCourseID)?.id
        } else {
            self.selectedCourseID = nil
            if let selectedSemesterID, semester(for: selectedSemesterID) == nil {
                self.selectedSemesterID = data.semesters.first?.id
            } else if selectedSemesterID == nil {
                self.selectedSemesterID = data.semesters.first?.id
            }
        }
        _ = save()
    }

    private func recordUndoSnapshot(_ snapshot: AppData) {
        if undoStack.last == snapshot { return }
        undoStack.append(snapshot)
        if undoStack.count > maxUndoCount {
            undoStack.removeFirst(undoStack.count - maxUndoCount)
        }
    }

    // MARK: - Semesters

    @discardableResult
    public func addSemester(name: String, academicYear: String) -> Semester {
        recordUndoSnapshot(data)
        let semester = Semester(
            name: name.trimmingCharacters(in: .whitespacesAndNewlines),
            academicYear: academicYear.trimmingCharacters(in: .whitespacesAndNewlines)
        )
        data.semesters.append(semester)
        selectedSemesterID = semester.id
        selectedCourseID = nil
        _ = save()
        return semester
    }

    public func updateSemester(id: UUID, name: String, academicYear: String) {
        guard let idx = data.semesters.firstIndex(where: { $0.id == id }) else { return }
        recordUndoSnapshot(data)
        data.semesters[idx].name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        data.semesters[idx].academicYear = academicYear.trimmingCharacters(in: .whitespacesAndNewlines)
        _ = save()
    }

    public func deleteSemester(id: UUID) {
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

    public func course(for id: UUID?) -> Course? {
        guard let id else { return nil }
        for semester in data.semesters {
            if let found = semester.courses.first(where: { $0.id == id }) {
                return found
            }
        }
        return nil
    }

    public func semester(containingCourseID courseID: UUID?) -> Semester? {
        guard let courseID else { return nil }
        return data.semesters.first { semester in
            semester.courses.contains { $0.id == courseID }
        }
    }

    @discardableResult
    public func addCourse(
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
        credits: Int? = nil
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
            credits: normalizedCredits
        )

        data.semesters[idx].courses.append(course)
        selectCourse(id: course.id)
        _ = save()
        return course
    }

    public func updateCourseFromForm(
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
        credits: Int? = nil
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
            credits: credits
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

    public func updateCourseMetadata(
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
        credits: Int? = nil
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
                credits: credits
            )
        }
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
        credits: Int?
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
                credits: credits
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
        credits: Int?
    ) {
        let normalizedCredits = credits.flatMap { $0 > 0 ? min(20, max(1, $0)) : nil }
        course.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        course.code = code.trimmingCharacters(in: .whitespacesAndNewlines)
        course.group = group.trimmingCharacters(in: .whitespacesAndNewlines)
        course.subGroup = subGroup.trimmingCharacters(in: .whitespacesAndNewlines)
        course.credits = normalizedCredits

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
    }

    public func deleteCourse(id: UUID) {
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
    public func duplicateCourse(id: UUID) -> Course? {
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
                    name: "\(original.name) (Bản sao)",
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
                    lastGamifyXPUpdatedAt: nil
                )
                data.semesters[sIdx].courses.insert(duplicate, at: cIdx + 1)
                selectCourse(id: duplicate.id)
                _ = save()
                return duplicate
            }
        }
        return nil
    }

    public func moveCourse(courseID: UUID, toSemesterID targetSemesterID: UUID, atIndex: Int? = nil) {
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

    public func reorderCourses(inSemesterID semesterID: UUID, fromOffsets: IndexSet, toOffset: Int) {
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

    public func setCourseMode(courseID: UUID, mode: GradingMode) {
        mutateCourse(courseID) { course, standardPreset in
            applyModeTransition(on: &course, to: mode, standardPreset: standardPreset)
        }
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

    public func addComponent(toCourseID courseID: UUID, name: String = "Đầu điểm mới") {
        mutateCourse(courseID) { course, _ in
            let newItem = GradeComponent(
                name: name,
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

    public func removeComponent(courseID: UUID, componentID: UUID) {
        mutateCourse(courseID) { course, _ in
            guard course.components.count > 1 else { return }
            course.components.removeAll { $0.id == componentID }
            if course.mode == .standard {
                course.mode = .custom
            }
        }
    }

    @discardableResult
    public func moveComponent(courseID: UUID, from sourceID: UUID, to targetID: UUID) -> Bool {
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

    @discardableResult
    public func moveComponentToEnd(courseID: UUID, from sourceID: UUID) -> Bool {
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

    public func updateComponentName(courseID: UUID, componentID: UUID, name: String) {
        mutateCourse(courseID) { course, standardPreset in
            guard let idx = course.components.firstIndex(where: { $0.id == componentID }) else { return }
            guard course.components[idx].name != name else { return }
            course.components[idx].name = name
            if course.mode == .standard && !GradeCalculatorEngine.matchesStandardPreset(components: course.components, preset: standardPreset) {
                course.mode = .custom
            }
        }
    }

    public func updateComponentWeight(courseID: UUID, componentID: UUID, weightPercent: Double?) {
        mutateCourse(courseID) { course, standardPreset in
            guard let idx = course.components.firstIndex(where: { $0.id == componentID }) else { return }
            let clamped = weightPercent.map { min(100, max(0, $0)) }
            guard course.components[idx].weightPercent != clamped else { return }
            course.components[idx].weightPercent = clamped
            if course.mode == .standard && !GradeCalculatorEngine.matchesStandardPreset(components: course.components, preset: standardPreset) {
                course.mode = .custom
            }
        }
    }

    public func updateComponentScore(courseID: UUID, componentID: UUID, score: Double?) {
        mutateCourse(courseID) { course, _ in
            guard let idx = course.components.firstIndex(where: { $0.id == componentID }) else { return }
            let clamped = score.map { min(10, max(0, $0)) }
            guard course.components[idx].score != clamped else { return }
            course.components[idx].score = clamped
        }
    }

    // MARK: - Gamify XP

    public func setGamifyBaseXP(courseID: UUID, xp: Double) {
        mutateCourse(courseID) { course, _ in
            let safeXP = xp.isFinite ? (min(Course.maxXPValue, max(0, xp)) * 10).rounded() / 10.0 : 0
            guard abs(course.gamifyBaseXP - safeXP) > 0.0001 else { return }
            applyGamifyChange(to: &course) { $0.gamifyBaseXP = safeXP }
        }
    }

    public func adjustGamifyBaseXP(courseID: UUID, delta: Double) {
        mutateCourse(courseID) { course, _ in
            let adjusted = course.gamifyBaseXP + delta
            let safeXP = (min(Course.maxXPValue, max(0, adjusted)) * 10).rounded() / 10.0
            guard abs(course.gamifyBaseXP - safeXP) > 0.0001 else { return }
            applyGamifyChange(to: &course) { $0.gamifyBaseXP = safeXP }
        }
    }

    public func addGamifyItem(courseID: UUID, title: String, xp: Double) {
        mutateCourse(courseID) { course, _ in
            let safeXP = xp.isFinite ? (min(Course.maxXPValue, max(0, xp)) * 10).rounded() / 10.0 : 0
            let item = GamifyXPItem(
                title: title.trimmingCharacters(in: .whitespacesAndNewlines),
                xp: safeXP
            )
            applyGamifyChange(to: &course) { $0.gamifyItems.append(item) }
        }
    }

    public func updateGamifyItem(courseID: UUID, itemID: UUID, title: String, xp: Double) {
        mutateCourse(courseID) { course, _ in
            guard let idx = course.gamifyItems.firstIndex(where: { $0.id == itemID }) else { return }
            let safeXP = xp.isFinite ? (min(Course.maxXPValue, max(0, xp)) * 10).rounded() / 10.0 : 0
            applyGamifyChange(to: &course) {
                $0.gamifyItems[idx].title = title
                $0.gamifyItems[idx].xp = safeXP
            }
        }
    }

    public func removeGamifyItem(courseID: UUID, itemID: UUID) {
        mutateCourse(courseID) { course, _ in
            guard course.gamifyItems.contains(where: { $0.id == itemID }) else { return }
            applyGamifyChange(to: &course) {
                $0.gamifyItems.removeAll { $0.id == itemID }
            }
        }
    }

    private func applyGamifyChange(to course: inout Course, _ change: (inout Course) -> Void) {
        let oldTotal = course.totalXP
        change(&course)
        let delta = ((course.totalXP - oldTotal) * 10).rounded() / 10.0
        if abs(delta) >= 0.05 {
            course.lastGamifyXPDelta = delta
            course.lastGamifyXPUpdatedAt = Date()
        }
    }

    // MARK: - Presets

    @discardableResult
    public func updateStandardPreset(_ preset: StandardPreset) -> String? {
        if let error = preset.validate() {
            return error
        }
        recordUndoSnapshot(data)
        data.standardPreset = preset
        return save()
    }

    @discardableResult
    public func resetStandardPreset() -> String? {
        recordUndoSnapshot(data)
        data.standardPreset = .defaultPreset
        return save()
    }

    @discardableResult
    public func updateGamifyPreset(_ preset: GamifyPreset) -> String? {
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
    public func resetGamifyPreset() -> String? {
        recordUndoSnapshot(data)
        data.gamifyPreset = .defaultPreset
        return save()
    }

    // MARK: - Helpers

    public func weightedSummary(for course: Course) -> WeightedGradeSummary {
        GradeCalculatorEngine.calculateWeighted(
            components: course.components,
            passingScore: data.standardPreset.passingScore,
            gradeATargetScore: data.standardPreset.gradeATargetScore
        )
    }

    public func gamifySummary(for course: Course) -> GamifyGradeSummary {
        GradeCalculatorEngine.calculateGamify(
            xp: course.totalXP,
            preset: data.gamifyPreset,
            gradeATargetScore: data.standardPreset.gradeATargetScore
        )
    }

    public func semesterGPASummary(for semester: Semester) -> GPASummary {
        GradeCalculatorEngine.calculateGPA(
            courses: semester.courses,
            standardPreset: data.standardPreset,
            gamifyPreset: data.gamifyPreset
        )
    }

    public func cumulativeGPASummary() -> GPASummary {
        let allCourses = data.semesters.flatMap(\.courses)
        return GradeCalculatorEngine.calculateGPA(
            courses: allCourses,
            standardPreset: data.standardPreset,
            gamifyPreset: data.gamifyPreset
        )
    }

    /// Snapshot standardPreset trước khi mở inout trên data.semesters để tránh Swift simultaneous access trap.
    private func mutateCourse(_ courseID: UUID, _ body: (inout Course, StandardPreset) -> Void) {
        let standardPresetSnapshot = data.standardPreset
        for sIdx in data.semesters.indices {
            if let cIdx = data.semesters[sIdx].courses.firstIndex(where: { $0.id == courseID }) {
                let beforeCourse = data.semesters[sIdx].courses[cIdx]
                let beforeData = data
                body(&data.semesters[sIdx].courses[cIdx], standardPresetSnapshot)
                if data.semesters[sIdx].courses[cIdx] != beforeCourse {
                    recordUndoSnapshot(beforeData)
                    _ = save()
                }
                return
            }
        }
    }

    private func mutateCourseRaw(_ courseID: UUID, _ body: (inout Course, StandardPreset) -> Void) {
        let standardPresetSnapshot = data.standardPreset
        for sIdx in data.semesters.indices {
            if let cIdx = data.semesters[sIdx].courses.firstIndex(where: { $0.id == courseID }) {
                body(&data.semesters[sIdx].courses[cIdx], standardPresetSnapshot)
                return
            }
        }
    }
}
