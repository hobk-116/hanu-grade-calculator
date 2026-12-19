import Foundation
import Testing
@testable import GradeCalculatorCore

@Suite("GradeCalculator Core Tests", .serialized)
struct GradeCalculatorEngineTests {
    init() {
        AppLocalization.currentLanguage = .vietnamese
    }

    @Test("Gamify tính đúng các mốc khớp biểu đồ Exp chart và hỗ trợ >130 XP cũng như XP thập phân", arguments: [
            (0, 0.0, nil),
            (0.5, 0.1, "Plastic"),
            (1, 0.1, "Plastic"),
            (15.5, 1.6, "Plastic"),
            (19, 1.9, "Plastic"),
            (19.5, 1.9, "Plastic"),
            (20, 2.0, "Bronze"),
            (39, 3.9, "Bronze"),
            (40, 4.0, "Gold"),
            (49.5, 5.0, "Gold"),
            (50, 5.0, "Gold"),
            (59, 5.9, "Gold"),
            (60, 6.0, "Diamond"),
            (63, 6.2, "Diamond"),
            (67, 6.5, "Diamond"),
            (67.5, 6.5, "Diamond"),
            (72, 6.8, "Diamond"),
            (77, 7.1, "Diamond"),
            (82, 7.4, "Diamond"),
            (89, 7.9, "Diamond"),
            (90, 8.0, "Elite"),
            (92, 8.1, "Elite"),
            (96, 8.3, "Elite"),
            (99.2, 8.4, "Elite"),
            (99.3, 8.5, "Elite"),
            (100, 8.5, "Elite"),
            (101, 8.5, "Elite"),
            (106, 8.8, "Elite"),
            (111, 9.0, "Elite"),
            (126, 9.8, "Elite"),
            (129, 9.9, "Elite"),
            (130, 10.0, "Challenger"),
            (135.5, 10.0, "Challenger"),
            (250, 10.0, "Challenger")
        ] as [(Double, Double, String?)])
    func gamifyChartInterpolation(item: (Double, Double, String?)) {
        let (xp, grade, titlePrefix) = item
        let result = GradeCalculatorEngine.calculateGamify(xp: xp)
        #expect(abs(result.grade - grade) < 0.001)
        if let titlePrefix {
            #expect(result.tier?.title.hasPrefix(titlePrefix) == true)
        } else {
            #expect(result.tier == nil)
        }
    }

    @Test(arguments: [
        (9.0, "A+", 4.0, true), (8.5, "A", 3.7, true),
        (8.0, "B+", 3.5, true), (7.0, "B", 3.0, true),
        (6.0, "C+", 2.5, true), (5.5, "C", 2.0, true),
        (5.0, "D+", 1.5, true), (4.5, "D", 1.0, false),
        (3.9, "F", 0.0, false)
    ])
    func letterThreshold(item: (Double, String, Double, Bool)) {
        let (score, letter, gpa, passing) = item
        #expect(LetterGradeResult.from(score: score) == LetterGradeResult(letter: letter, gpa4: gpa, isPassing: passing))
    }

    @Test(arguments: [
        ("Chuyên cần", "CC"), ("Giữa kỳ", "GK"), ("Cuối kỳ", "CK"),
        ("Quiz", "Quiz"), ("Thực hành 1", "TH1")
    ])
    func shortLabel(item: (String, String)) {
        let (name, expected) = item
        #expect(GradeFormatter.shortComponentLabel(name) == expected)
    }

    @Test("Gamify luôn giữ Rank và chỉ ẩn dòng gợi ý qua môn từ 50 XP trở lên")
    func gamifyRankAndPassingHint() {
        let under50 = GradeCalculatorEngine.calculateGamify(xp: 35.5)
        #expect(under50.tier?.title == "Bronze - Đồng")
        #expect(under50.letterGrade == nil)
        #expect(under50.combinedTargetHint == "Cần 14,5 EXP để qua môn, 63,8 EXP để đạt A")
        #expect(under50.hasPassed == false)

        let at50 = GradeCalculatorEngine.calculateGamify(xp: 50)
        #expect(at50.tier?.title == "Gold - Vàng")
        #expect(at50.combinedTargetHint == nil)
        #expect(at50.letterGrade == LetterGradeResult(letter: "D+", isPassing: true))
        #expect(at50.gradeAHint == "Cần 49,3 EXP nữa để đạt A")
        #expect(at50.hasPassed == true)

        let at993 = GradeCalculatorEngine.calculateGamify(xp: 99.3)
        #expect(at993.grade == 8.5)
        #expect(at993.letterGrade == LetterGradeResult(letter: "A", isPassing: true))
        #expect(at993.gradeAHint == nil)

        let over130 = GradeCalculatorEngine.calculateGamify(xp: 175)
        #expect(over130.xp == 175)
        #expect(over130.grade == 10.0)
        #expect(over130.tier?.title == "Challenger - Thách đấu")
        #expect(over130.letterGrade == LetterGradeResult(letter: "A+", isPassing: true))
        #expect(over130.combinedTargetHint == nil)
        #expect(over130.gradeAHint == nil)
    }

    @Test("Tính điểm Mặc định real-time và gợi ý điểm cuối kỳ")
    func weightedStandardAndPassingHint() {
        var components = StandardPreset.defaultPreset.makeStandardComponents()

        // Mới nhập 1 đầu điểm -> chưa hiện gợi ý cuối kỳ
        components[0].score = 10.0
        let step1 = GradeCalculatorEngine.calculateWeighted(components: components)
        #expect(abs(step1.accumulatedScore - 1.0) < 0.001)
        #expect(step1.combinedTargetHint == nil)
        #expect(step1.letterGrade == nil)

        // Đã nhập 2 đầu điểm (10% * 10 + 30% * 8 = 3.4) -> sau làm tròn tổng kết: cần 2,6 (3,4 + 1,56 = 4,96 -> 5,0) để qua môn, 8,5 để đạt A
        components[1].score = 8.0
        let step2 = GradeCalculatorEngine.calculateWeighted(components: components)
        #expect(abs(step2.accumulatedScore - 3.4) < 0.001)
        #expect(step2.combinedTargetHint == "Cần 2,6 điểm cuối kỳ để qua môn, 8,5 để đạt A")
        #expect(step2.isPassingImpossible == false)
        #expect(step2.letterGrade == nil)

        // Ví dụ Calculus (10% * 9,5 + 30% * 7 = 3,05) -> cần 3,2 để qua môn (3,05 + 1,92 = 4,97 -> 5,0) và 9,0 để đạt A (3,05 + 5,4 = 8,45 -> 8,5)
        let calcComponents = [
            GradeComponent(name: "Chuyên cần", weightPercent: 10, score: 9.5),
            GradeComponent(name: "Giữa kỳ", weightPercent: 30, score: 7.0),
            GradeComponent(name: "Cuối kỳ", weightPercent: 60, score: nil)
        ]
        let calcSummary = GradeCalculatorEngine.calculateWeighted(components: calcComponents)
        #expect(calcSummary.accumulatedScore == 3.1)
        #expect(calcSummary.combinedTargetHint == "Cần 3,2 điểm cuối kỳ để qua môn, 9 để đạt A")

        // Chấp nhận cả dấu ',' và '.' khi nhập điểm, hiển thị mặc định bằng dấu ','
        #expect(GradeFormatter.parseNumber("9,5") == 9.5)
        #expect(GradeFormatter.parseNumber("9.5") == 9.5)
        #expect(GradeFormatter.formatScore(9.5) == "9,5")
        #expect(GradeFormatter.formatScore(5.56) == "5,56")

        // Thành phần giữ nguyên giá trị nhập (vd 5.56), nhưng engine làm tròn thành 5.6 trước khi nhân hệ số:
        // 10% * 5.6 + 30% * 7.0 + 60% * 8.0 = 0.56 + 2.1 + 4.8 = 7.46 -> 7.5
        let unroundedInputComponents = [
            GradeComponent(name: "CC", weightPercent: 10, score: 5.56),
            GradeComponent(name: "GK", weightPercent: 30, score: 7.0),
            GradeComponent(name: "CK", weightPercent: 60, score: 8.0)
        ]
        #expect(GradeCalculatorEngine.calculateWeighted(components: unroundedInputComponents).accumulatedScore == 7.5)

        // Nhập đủ 3 đầu điểm -> thay bằng xếp loại theo bảng quy đổi
        components[2].score = 6.0
        let step3 = GradeCalculatorEngine.calculateWeighted(components: components)
        #expect(abs(step3.accumulatedScore - 7.0) < 0.001)
        #expect(step3.combinedTargetHint == nil)
        #expect(step3.letterGrade == LetterGradeResult(letter: "B", isPassing: true))

        // Làm tròn nửa lên đến 1 chữ số thập phân (< 0.05 xuống, >= 0.05 lên)
        #expect(GradeFormatter.roundToTenth(4.94) == 4.9)
        #expect(GradeFormatter.roundToTenth(4.95) == 5.0)
        #expect(LetterGradeResult.from(score: 4.94) == LetterGradeResult(letter: "D", gpa4: 1.0, isPassing: false))
        #expect(LetterGradeResult.from(score: 4.95) == LetterGradeResult(letter: "D+", gpa4: 1.5, isPassing: true))
        #expect(LetterGradeResult.from(score: 8.45) == LetterGradeResult(letter: "A", gpa4: 3.7, isPassing: true))
        #expect(LetterGradeResult.from(score: 8.95) == LetterGradeResult(letter: "A+", gpa4: 4.0, isPassing: true))
        #expect(LetterGradeResult.from(score: 3.5).colorHex == "#EF4444")
        #expect(LetterGradeResult.from(score: 5.5).colorHex == "#EAB308")
        #expect(LetterGradeResult.from(score: 9.5).colorHex == "#10B981")

        // Tổng kết trọng số: 10%*5.0 + 30%*5.0 + 60%*4.916... -> dùng đầu điểm làm tròn: 10%*5 + 30%*4.5 + 60%*5.2 = 0.5 + 1.35 + 3.12 = 4.97 -> 5.0 (D+ Đạt)
        let roundingComponents = [
            GradeComponent(name: "CC", weightPercent: 10, score: 5.0),
            GradeComponent(name: "GK", weightPercent: 30, score: 4.5),
            GradeComponent(name: "CK", weightPercent: 60, score: 5.2)
        ]
        let roundedSummary = GradeCalculatorEngine.calculateWeighted(components: roundingComponents)
        #expect(roundedSummary.accumulatedScore == 5.0)
        #expect(roundedSummary.letterGrade == LetterGradeResult(letter: "D+", gpa4: 1.5, isPassing: true))
    }

    @Test("Gợi ý tự ngắt nếu đã đủ >= 5.0 trước cuối kỳ hoặc cảnh báo khi vượt thang 10")
    func weightedEdgeHints() {
        // Trường hợp trọng số 25% / 35% / 40% đã đạt >= 5.0 trước cuối kỳ
        let alreadyPassed = [
            GradeComponent(name: "Chuyên cần", weightPercent: 25, score: 10),
            GradeComponent(name: "Giữa kỳ", weightPercent: 35, score: 8),
            GradeComponent(name: "Cuối kỳ", weightPercent: 40, score: nil)
        ]
        let summaryPassed = GradeCalculatorEngine.calculateWeighted(components: alreadyPassed)
        #expect(abs(summaryPassed.accumulatedScore - 5.3) < 0.001)
        #expect(summaryPassed.combinedTargetHint == "Cần 7,9 điểm cuối kỳ để đạt A")

        // Trường hợp cần > 10 điểm cuối kỳ (10%*0 + 30%*0 = 0, cần 5.0/0.4 = 12.5 nếu cuối kỳ 40%...)
        let impossible = [
            GradeComponent(name: "A", weightPercent: 30, score: 1),
            GradeComponent(name: "B", weightPercent: 30, score: 1),
            GradeComponent(name: "Cuối kỳ", weightPercent: 40, score: nil)
        ]
        let summaryImpossible = GradeCalculatorEngine.calculateWeighted(components: impossible)
        #expect(summaryImpossible.isPassingImpossible == true)
        #expect(summaryImpossible.combinedTargetHint?.contains("vượt thang 10") == true)
    }

    @Test("Custom ánh xạ Preset Mặc định với trọng số trống và auto-switch Mặc định -> Custom")
    @MainActor
    func customMappingAndAutoSwitch() throws {
        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("grade_store_test_\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: tempURL) }

        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(AppLanguage.vietnamese.rawValue, forKey: AppLocalization.defaultDefaultsKey)
        let store = GradeStore(storageURL: tempURL, bookmarkDefaults: defaults)
        let customPreset = StandardPreset(
            components: [
                PresetComponentTemplate(name: "Chuyên cần", weightPercent: 20),
                PresetComponentTemplate(name: "Giữa kỳ", weightPercent: 30),
                PresetComponentTemplate(name: "Cuối kỳ", weightPercent: 50)
            ],
            passingScore: 5.0
        )
        #expect(store.updateStandardPreset(customPreset) == nil)

        let semester = store.addSemester(name: "Spring 2027", academicYear: "2026-2027")
        let customCourse = try #require(
            store.addCourse(
                toSemesterID: semester.id,
                name: "Lập trình Swift",
                code: "INT3306",
                group: "01",
                subGroup: "02",
                lecturer: "TS. A",
                room: "302-G2",
                mode: .custom
            )
        )

        #expect(customCourse.components.count == 3)
        #expect(customCourse.components.allSatisfy { $0.weightPercent == nil })
        #expect(customCourse.components.map(\.weightPlaceholder) == ["20", "30", "50"])

        // Tạo lớp Mặc định, nhập điểm rồi bấm thêm đầu điểm -> tự chuyển sang Custom và giữ điểm
        let stdCourse = try #require(
            store.addCourse(
                toSemesterID: semester.id,
                name: "Cấu trúc dữ liệu",
                code: "INT2203",
                group: "02",
                subGroup: "",
                lecturer: "",
                room: "",
                mode: .standard
            )
        )
        store.updateComponentScore(courseID: stdCourse.id, componentID: stdCourse.components[0].id, score: 9.0)
        store.addComponent(toCourseID: stdCourse.id, name: "Thực hành")

        let updated = try #require(store.course(for: stdCourse.id))
        #expect(updated.mode == .custom)
        #expect(updated.components.count == 4)
        #expect(updated.components[0].score == 9.0)

        // Kéo thả đổi thứ tự
        let firstID = updated.components[0].id
        store.moveComponentToEnd(courseID: stdCourse.id, from: firstID)
        let reordered = try #require(store.course(for: stdCourse.id))
        #expect(reordered.components.last?.id == firstID)
    }

    @Test("Validate Preset, parse dấu phẩy/chấm và bảo vệ file JSON hỏng")
    @MainActor
    func presetValidationParsingAndCorruptionSafety() throws {
        // Parse số thập phân cả '.' và ','
        #expect(GradeFormatter.parseNumber("7,5") == 7.5)
        #expect(GradeFormatter.parseNumber("8.25") == 8.25)
        #expect(GradeFormatter.parseNumber("  ") == nil)

        // Validate StandardPreset sai tổng 100%
        let invalidStandard = StandardPreset(components: [
            PresetComponentTemplate(name: "A", weightPercent: 40),
            PresetComponentTemplate(name: "B", weightPercent: 50)
        ])
        #expect(invalidStandard.validate() != nil)

        // Validate GamifyPreset chồng chéo khoảng XP
        let invalidGamify = GamifyPreset(
            tiers: [
                GamifyTierConfig(title: "A", minXP: 1, maxXP: 30, minGrade: 0.1, maxGrade: 3.0, colorHex: "#3B82F6"),
                GamifyTierConfig(title: "B", minXP: 25, maxXP: nil, minGrade: 3.1, maxGrade: 10.0, colorHex: "#EC4899")
            ],
            passingXP: 50
        )
        #expect(invalidGamify.validate() != nil)

        // Bảo vệ file JSON hỏng + lưu bền vững
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("grade_corrupt_\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let storeURL = dir.appendingPathComponent("store.json")
        try Data("{ invalid json".utf8).write(to: storeURL)

        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let recoveredStore = GradeStore(storageURL: storeURL, bookmarkDefaults: defaults)
        #expect(recoveredStore.storageWarning != nil)
        let backups = try FileManager.default.contentsOfDirectory(atPath: dir.path).filter { $0.contains("store.corrupt-") }
        #expect(backups.count == 1)

        // Lưu lại và nạp mới
        let sem = recoveredStore.addSemester(name: "Fall 2027", academicYear: "2027-2028")
        let crs = try #require(
            recoveredStore.addCourse(
                toSemesterID: sem.id,
                name: "Hệ điều hành",
                code: "INT3303",
                group: "01",
                subGroup: "01",
                lecturer: "TS. B",
                room: "201-GĐ2",
                mode: .gamify
            )
        )
        recoveredStore.setGamifyBaseXP(courseID: crs.id, xp: 40.5)
        recoveredStore.addGamifyItem(courseID: crs.id, title: "Bonus", xp: 15.2)

        let reloadSuite = UUID().uuidString
        let reloadDefaults = try #require(UserDefaults(suiteName: reloadSuite))
        defer { reloadDefaults.removePersistentDomain(forName: reloadSuite) }
        let reloaded = GradeStore(storageURL: storeURL, bookmarkDefaults: reloadDefaults)
        let reloadedCourse = try #require(reloaded.course(for: crs.id))
        #expect(abs(reloadedCourse.totalXP - 55.7) < 0.001)
        #expect(reloaded.gamifySummary(for: reloadedCourse).hasPassed == true)
    }

    @Test("Không xung đột inout khi sửa tên/trọng số Standard, giữ Custom qua round-trip Gamify và kẹp tràn XP")
    @MainActor
    func regressionSafetyTests() throws {
        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("grade_regression_\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: tempURL) }

        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(AppLanguage.vietnamese.rawValue, forKey: AppLocalization.defaultDefaultsKey)
        let store = GradeStore(storageURL: tempURL, bookmarkDefaults: defaults)
        let sem = store.addSemester(name: "Spring 2027", academicYear: "2026-2027")
        let course = try #require(
            store.addCourse(
                toSemesterID: sem.id,
                name: "Giải tích",
                code: "MAT1001",
                group: "01",
                subGroup: "",
                lecturer: "",
                room: "",
                mode: .standard
            )
        )

        // Sửa tên & trọng số ngay từ Standard không trap exclusivity và tự chuyển sang Custom
        store.updateComponentName(courseID: course.id, componentID: course.components[0].id, name: "Bài tập")
        store.updateComponentWeight(courseID: course.id, componentID: course.components[0].id, weightPercent: 20)
        var current = try #require(store.course(for: course.id))
        #expect(current.mode == .custom)
        #expect(current.components[0].name == "Bài tập")
        #expect(current.components[0].weightPercent == 20)

        // Round-trip sang Gamify rồi quay lại Custom khi chưa ghi điểm -> phải giữ nguyên tên & trọng số Custom
        store.setCourseMode(courseID: course.id, mode: .gamify)
        store.setCourseMode(courseID: course.id, mode: .custom)
        current = try #require(store.course(for: course.id))
        #expect(current.components[0].name == "Bài tập")
        #expect(current.components[0].weightPercent == 20)

        // Quay về Standard với [Chuyên cần=9, Giữa kỳ=nil] khi đổi thành [Mới, Chuyên cần=9] không được nhân đôi điểm 9
        store.updateComponentScore(courseID: course.id, componentID: current.components[1].id, score: 8.5)
        store.setCourseMode(courseID: course.id, mode: .standard)
        current = try #require(store.course(for: course.id))
        #expect(current.components[0].score == nil)
        #expect(current.components[1].score == 8.5)
        #expect(current.components[2].score == nil)

        // XP cực lớn không tràn số
        store.setGamifyBaseXP(courseID: course.id, xp: Double.greatestFiniteMagnitude)
        store.adjustGamifyBaseXP(courseID: course.id, delta: 10)
        store.addGamifyItem(courseID: course.id, title: "Max", xp: Double.greatestFiniteMagnitude)
        current = try #require(store.course(for: course.id))
        #expect(current.totalXP == Course.maxXPValue)

        // Khoảng trống trong GamifyPreset bị từ chối
        let gapPreset = GamifyPreset(
            tiers: [
                GamifyTierConfig(title: "A", minXP: 1, maxXP: 10, minGrade: 0.1, maxGrade: 1.0, colorHex: "#3B82F6"),
                GamifyTierConfig(title: "B", minXP: 15, maxXP: nil, minGrade: 2.0, maxGrade: 10.0, colorHex: "#EC4899")
            ],
            passingXP: 50
        )
        #expect(gapPreset.validate() != nil)

        // Tạo & sửa lớp Custom kèm customComponents ngay từ hộp thoại
        let customComponents = [
            GradeComponent(name: "Quiz", weightPercent: 20, weightPlaceholder: "20"),
            GradeComponent(name: "Midterm", weightPercent: 30, weightPlaceholder: "30"),
            GradeComponent(name: "Final", weightPercent: 50, weightPlaceholder: "50")
        ]
        let customCourse = try #require(
            store.addCourse(
                toSemesterID: sem.id,
                name: "Calculus",
                code: "61FIT2CAL",
                group: "01.2025",
                subGroup: "02",
                lecturer: "",
                room: "",
                mode: .custom,
                customComponents: customComponents
            )
        )
        #expect(customCourse.components.map(\.name) == ["Quiz", "Midterm", "Final"])
        #expect(customCourse.components.compactMap(\.weightPercent) == [20, 30, 50])

        store.updateComponentScore(courseID: customCourse.id, componentID: customCourse.components[0].id, score: 9.0)
        var editedComponents = customCourse.components
        editedComponents[0].weightPercent = 25
        editedComponents[2].weightPercent = 45
        store.updateCourseFromForm(
            courseID: customCourse.id,
            name: "Calculus",
            code: "61FIT2CAL",
            group: "01.2025",
            subGroup: "02",
            lecturer: "TS. C",
            room: "101",
            mode: .custom,
            customComponents: editedComponents
        )
        let afterFormUpdate = try #require(store.course(for: customCourse.id))
        #expect(afterFormUpdate.components[0].score == 9.0)
        #expect(afterFormUpdate.components[0].weightPercent == 25)
    }

    @Test("Tính GPA hệ 4 theo trọng số tín chỉ, tương thích JSON cũ, undo, duplicate và move/reorder")
    @MainActor
    func gpaScale4UndoDuplicateMoveAndLegacyDecode() throws {
        // 1. Công thức GPA hệ 4 chuẩn: (3.7*3 + 4.0*2 + 3.5*14) / 19 = 68.1 / 19 ≈ 3.5842
        let courses = [
            Course(
                name: "Triết học",
                mode: .standard,
                components: [GradeComponent(name: "Tổng", weightPercent: 100, score: 8.8)],
                credits: 3
            ),
            Course(
                name: "Pháp luật",
                mode: .standard,
                components: [GradeComponent(name: "Tổng", weightPercent: 100, score: 9.5)],
                credits: 2
            ),
            Course(
                name: "Tiếng Anh A2",
                mode: .standard,
                components: [GradeComponent(name: "Tổng", weightPercent: 100, score: 8.2)],
                credits: 14
            )
        ]
        let gpa = GradeCalculatorEngine.calculateGPA(courses: courses)
        let gpa4 = try #require(gpa.gpa4)
        #expect(abs(gpa4 - (68.1 / 19.0)) < 0.0001)
        #expect(gpa.gradedCredits == 19)
        #expect(gpa.totalCredits == 19)

        // 2. Decode JSON cũ thiếu credits / lastGamifyXPDelta / lastGamifyXPUpdatedAt
        let legacyJSON = Data("""
        {
          "id": "\(UUID().uuidString)",
          "name": "Môn cũ",
          "code": "OLD101",
          "group": "",
          "subGroup": "",
          "lecturer": "",
          "room": "",
          "mode": "gamify",
          "components": [],
          "gamifyBaseXP": 55.5,
          "gamifyItems": []
        }
        """.utf8)
        let decodedLegacy = try JSONDecoder().decode(Course.self, from: legacyJSON)
        #expect(decodedLegacy.credits == nil)
        #expect(decodedLegacy.lastGamifyXPDelta == nil)
        #expect(decodedLegacy.totalXP == 55.5)

        // 3. GradeStore: selectSemester, undo, duplicate, move, reorder & XP delta
        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("grade_features_\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: tempURL) }

        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(AppLanguage.vietnamese.rawValue, forKey: AppLocalization.defaultDefaultsKey)
        let store = GradeStore(storageURL: tempURL, bookmarkDefaults: defaults)
        let sem1 = store.addSemester(name: "Fall 2026", academicYear: "2026-2027")
        let sem2 = store.addSemester(name: "Spring 2027", academicYear: "2026-2027")

        let c1 = try #require(store.addCourse(toSemesterID: sem1.id, name: "Môn 1", code: "C1", group: "", subGroup: "", lecturer: "", room: "", mode: .standard, credits: 3))
        let c2 = try #require(store.addCourse(toSemesterID: sem1.id, name: "Môn 2", code: "C2", group: "", subGroup: "", lecturer: "", room: "", mode: .gamify, credits: 4))

        store.setGamifyBaseXP(courseID: c2.id, xp: 42.5)
        let c2AfterFirstXP = try #require(store.course(for: c2.id))
        #expect(c2AfterFirstXP.lastGamifyXPDelta == 42.5)

        store.adjustGamifyBaseXP(courseID: c2.id, delta: 7.5)
        let c2AfterSecondXP = try #require(store.course(for: c2.id))
        #expect(c2AfterSecondXP.totalXP == 50.0)
        #expect(c2AfterSecondXP.lastGamifyXPDelta == 7.5)

        // Undo lần điều chỉnh XP +7.5
        #expect(store.canUndo)
        store.undo()
        let c2AfterUndo = try #require(store.course(for: c2.id))
        #expect(c2AfterUndo.totalXP == 42.5)

        // Chọn kỳ học -> selectedCourseID phải về nil
        store.selectSemester(id: sem1.id)
        #expect(store.selectedSemesterID == sem1.id)
        #expect(store.selectedCourseID == nil)

        // Đổi thứ tự trong kỳ
        store.reorderCourses(inSemesterID: sem1.id, fromOffsets: IndexSet(integer: 1), toOffset: 0)
        #expect(store.semester(for: sem1.id)?.courses.map(\.id) == [c2.id, c1.id])

        // Nhân bản & di chuyển sang kỳ 2
        let dup = try #require(store.duplicateCourse(id: c1.id))
        #expect(dup.name == "Môn 1 (Bản sao)")
        #expect(dup.credits == 3)
        store.moveCourse(courseID: dup.id, toSemesterID: sem2.id)
        #expect(store.semester(for: sem2.id)?.courses.map(\.id) == [dup.id])

        // 4. Lớp lí thuyết & thực hành độc lập (và tương thích ngược JSON cũ)
        #expect(decodedLegacy.hasLecture == true)
        #expect(decodedLegacy.hasPractice == false)

        let splitCourse = try #require(
            store.addCourse(
                toSemesterID: sem1.id,
                name: "EIS",
                code: "61FIT4EIS",
                group: "02.2024",
                subGroup: "01",
                hasLecture: true,
                hasPractice: true,
                lectureLecturer: "Trịnh Bảo Ngọc",
                lectureRoom: "C802",
                practiceLecturer: "Lê Mạnh Toản",
                practiceRoom: "C402",
                mode: .gamify,
                credits: 3
            )
        )
        #expect(splitCourse.hasLecture == true)
        #expect(splitCourse.hasPractice == true)
        #expect(splitCourse.lectureLecturer == "Trịnh Bảo Ngọc")
        #expect(splitCourse.lectureRoom == "C802")
        #expect(splitCourse.practiceLecturer == "Lê Mạnh Toản")
        #expect(splitCourse.practiceRoom == "C402")

        let splitDup = try #require(store.duplicateCourse(id: splitCourse.id))
        #expect(splitDup.practiceLecturer == "Lê Mạnh Toản")
        #expect(splitDup.practiceRoom == "C402")

        store.updateCourseMetadata(
            courseID: splitCourse.id,
            name: "EIS",
            code: "61FIT4EIS",
            group: "02.2024",
            subGroup: "01",
            hasLecture: false,
            hasPractice: true,
            lectureLecturer: "Trịnh Bảo Ngọc",
            lectureRoom: "C802",
            practiceLecturer: "Lê Mạnh Toản",
            practiceRoom: "C402",
            credits: 3
        )
        let afterToggle = try #require(store.course(for: splitCourse.id))
        #expect(afterToggle.hasLecture == false)
        #expect(afterToggle.hasPractice == true)
        #expect(afterToggle.lecturer == "Lê Mạnh Toản")
        #expect(afterToggle.room == "C402")
    }

    @Test("GPA tích lũy chỉ tính môn đã hoàn tất và tự động đánh dấu hoàn tất Gamify khi qua kỳ (trừ môn đạt A)")
    @MainActor
    func cumulativeGPAAndGamifyCompletion() throws {
        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("grade_cumul_\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: tempURL) }

        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let store = GradeStore(storageURL: tempURL, bookmarkDefaults: defaults)
        let now = Date()
        let pastStart = now.addingTimeInterval(-86400 * 120)
        let pastEnd = now.addingTimeInterval(-86400 * 5)

        let endedSem = store.addSemester(name: "Fall 2026", academicYear: "2026-2027", startDate: pastStart, endDate: pastEnd)
        let activeSem = store.addSemester(name: "Spring 2027", academicYear: "2026-2027", startDate: now.addingTimeInterval(-86400), endDate: now.addingTimeInterval(86400 * 90))

        // 1. Môn Standard mới nhập 1 đầu điểm (chưa hoàn tất) -> không tính vào GPA học kỳ lẫn GPA tích lũy
        let stdIncomplete = try #require(store.addCourse(toSemesterID: activeSem.id, name: "Database", code: "DB", group: "", subGroup: "", mode: .standard, credits: 3))
        store.updateComponentScore(courseID: stdIncomplete.id, componentID: stdIncomplete.components[0].id, score: 9.0)
        let refreshedActiveSem = try #require(store.semester(for: activeSem.id))
        #expect(store.semesterGPASummary(for: refreshedActiveSem).gradedCredits == 0)
        #expect(store.cumulativeGPASummary().gradedCredits == 0)
        #expect(store.cumulativeGPASummary().gpa4 == nil)

        // 2. Môn Standard nhập đủ đầu điểm -> tính vào GPA tích lũy
        let stdComplete = try #require(store.addCourse(toSemesterID: endedSem.id, name: "Graphics", code: "CG", group: "", subGroup: "", mode: .standard, credits: 3))
        for comp in stdComplete.components {
            store.updateComponentScore(courseID: stdComplete.id, componentID: comp.id, score: 10.0)
        }
        #expect(store.cumulativeGPASummary().gradedCredits == 3)
        #expect(store.cumulativeGPASummary().gpa4 == 4.0)

        // 3. Môn Gamify chưa đạt A ở kỳ đã kết thúc -> tự động đánh dấu hoàn tất nhưng vẫn sửa được điểm
        let gamifyBelowA = try #require(store.addCourse(toSemesterID: endedSem.id, name: "EIS", code: "EIS", group: "", subGroup: "", mode: .gamify, credits: 3))
        store.setGamifyBaseXP(courseID: gamifyBelowA.id, xp: 60.0)
        // Môn Gamify đã đạt A (>= 8.5, tức >= 99.3 XP) ở kỳ đã kết thúc -> KHÔNG tự động đánh dấu hoàn tất
        let gamifyA = try #require(store.addCourse(toSemesterID: endedSem.id, name: "Web", code: "WEB", group: "", subGroup: "", mode: .gamify, credits: 3))
        store.setGamifyBaseXP(courseID: gamifyA.id, xp: 100.0)

        let changed = store.autoCompleteEndedGamifyCourses(referenceDate: now)
        #expect(changed == true)
        #expect(store.course(for: gamifyBelowA.id)?.isGamifyCompleted == true)
        #expect(store.course(for: gamifyA.id)?.isGamifyCompleted == false)

        // Vẫn sửa được XP sau khi đã đánh dấu hoàn tất
        store.adjustGamifyBaseXP(courseID: gamifyBelowA.id, delta: 5.0)
        #expect(store.course(for: gamifyBelowA.id)?.totalXP == 65.0)

        // Đánh dấu hoàn tất thủ công cho môn Gamify đạt A -> được tính vào GPA tích lũy
        store.setGamifyCompleted(courseID: gamifyA.id, isCompleted: true)
        #expect(store.course(for: gamifyA.id)?.isGamifyCompleted == true)
        #expect(store.cumulativeGPASummary().gradedCredits == 9)
    }

    @Test("Học cải thiện/học lại loại bỏ môn cùng mã thấp điểm hơn khỏi GPA tích lũy nhưng giữ nguyên GPA học kỳ, hỗ trợ cờ không tính TBTL và JSON cũ")
    @MainActor
    func retakeAndExcludeFromCumulativeGPA() throws {
        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("grade_retake_\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: tempURL) }

        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let store = GradeStore(storageURL: tempURL, bookmarkDefaults: defaults)
        let sem1 = store.addSemester(name: "HK1", academicYear: "2025-2026")
        let sem2 = store.addSemester(name: "HK2", academicYear: "2025-2026")
        let sem3 = store.addSemester(name: "HK1", academicYear: "2026-2027")

        func setAllScores(_ course: Course, score: Double) {
            for comp in course.components {
                store.updateComponentScore(courseID: course.id, componentID: comp.id, score: score)
            }
        }

        // HK1: 61FIT2POP đạt 4.9 (D = 1.0), 61FIT2CAL đạt 4.2 (D = 1.0), 61PED1OMR đạt 0.9 (F = 0.0, không tính TBTL)
        let pop1 = try #require(store.addCourse(toSemesterID: sem1.id, name: "OS", code: "61FIT2POP", group: "", subGroup: "", mode: .standard, credits: 3))
        setAllScores(pop1, score: 4.9)

        let cal1 = try #require(store.addCourse(toSemesterID: sem1.id, name: "Calculus", code: "61FIT2CAL", group: "", subGroup: "", mode: .standard, credits: 3))
        setAllScores(cal1, score: 4.2)

        let pe1 = try #require(store.addCourse(toSemesterID: sem1.id, name: "Run 100m", code: "61PED1OMR", group: "", subGroup: "", mode: .standard, credits: 1, excludeFromCumulativeGPA: true))
        setAllScores(pe1, score: 0.9)

        // GPA học kỳ 1 vẫn tính các môn học lại (pop1, cal1) nhưng loại bỏ môn có cờ không tính GPA (pe1)
        let refreshedSem1 = try #require(store.semester(for: sem1.id))
        let sem1GPA = store.semesterGPASummary(for: refreshedSem1)
        #expect(sem1GPA.gradedCredits == 6)
        #expect(abs((sem1GPA.gpa4 ?? 0) - 1.0) < 0.001)

        // HK2: Học lại 61FIT2POP (khác hoa/thường và khoảng trắng) đạt 5.8 (C = 2.0)
        let pop2 = try #require(store.addCourse(toSemesterID: sem2.id, name: "OS", code: " 61fit2pop ", group: "", subGroup: "", mode: .standard, credits: 3))
        setAllScores(pop2, score: 5.8)

        // HK1 2026-2027: Đang học lại 61FIT2CAL nhưng chưa nhập đủ điểm (không hoàn tất) -> KHÔNG được loại bỏ cal1 (4.2)
        let cal2 = try #require(store.addCourse(toSemesterID: sem3.id, name: "Calculus", code: "61FIT2CAL", group: "", subGroup: "", mode: .standard, credits: 3))
        store.updateComponentScore(courseID: cal2.id, componentID: cal2.components[0].id, score: 9.0)

        // HK1 2026-2027: Môn đã có điểm 10.0 nhưng được đánh dấu không tính vào TBTL
        let cgr = try #require(store.addCourse(toSemesterID: sem3.id, name: "Graphics", code: "61FIT3CGR", group: "", subGroup: "", mode: .standard, credits: 3, excludeFromCumulativeGPA: true))
        setAllScores(cgr, score: 10.0)

        // GPA tích lũy chỉ tính: pop2 (3cr, 2.0) + cal1 (3cr, 1.0) = 6cr, TBTL = 1.5; đạt từ D+ trở lên chỉ có pop2 (3cr)
        let cumulative = store.cumulativeGPASummary()
        #expect(cumulative.gradedCredits == 6)
        #expect(cumulative.passedCredits == 3)
        #expect(cumulative.gradedCourseCount == 2)
        #expect(abs((cumulative.gpa4 ?? 0) - 1.5) < 0.001)

        // Bỏ cờ không tính TBTL qua updateCourseFromForm -> cgr (3cr, 4.0) được tính vào TBTL
        store.updateCourseFromForm(
            courseID: cgr.id,
            payload: CourseFormPayload(
                semesterID: sem3.id,
                name: cgr.name,
                code: cgr.code,
                group: cgr.group,
                subGroup: cgr.subGroup,
                credits: cgr.credits,
                hasLecture: cgr.hasLecture,
                hasPractice: cgr.hasPractice,
                lectureLecturer: cgr.lectureLecturer,
                lectureRoom: cgr.lectureRoom,
                practiceLecturer: cgr.practiceLecturer,
                practiceRoom: cgr.practiceRoom,
                mode: cgr.mode,
                customComponents: nil,
                excludeFromCumulativeGPA: false
            )
        )
        let cumulativeAfter = store.cumulativeGPASummary()
        #expect(cumulativeAfter.gradedCredits == 9)
        #expect(cumulativeAfter.passedCredits == 6)
        #expect(abs((cumulativeAfter.gpa4 ?? 0) - (21.0 / 9.0)) < 0.001)

        // Kiểm tra tương thích JSON cũ không có trường excludeFromCumulativeGPA
        let legacyJSON = """
        {
          "id": "00000000-0000-0000-0000-000000000001",
          "name": "Legacy",
          "code": "LEG101"
        }
        """.data(using: .utf8)!
        let decoded = try JSONDecoder().decode(Course.self, from: legacyJSON)
        #expect(decoded.excludeFromCumulativeGPA == false)
    }

    @Test("Sắp xếp học kỳ mặc định theo năm học rồi đến kỳ học (HK1/Fall -> HK2/Spring -> HK3/Summer)")
    @MainActor
    func defaultSemesterSortOrder() throws {
        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("grade_sort_\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: tempURL) }

        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let store = GradeStore(storageURL: tempURL, bookmarkDefaults: defaults)
        _ = store.addSemester(name: "Spring 2027", academicYear: "2026-2027")
        _ = store.addSemester(name: "Summer 2026", academicYear: "2025-2026")
        _ = store.addSemester(name: "Học kỳ 2", academicYear: "2024-2025")
        _ = store.addSemester(name: "Fall 2026", academicYear: "2026-2027")
        _ = store.addSemester(name: "Fall 2025", academicYear: "2025-2026")
        _ = store.addSemester(name: "Học kỳ 1", academicYear: "2024-2025")
        _ = store.addSemester(name: "Spring 2026", academicYear: "2025-2026")

        let ordered = store.data.semesters.map { "\($0.academicYear)|\($0.name)" }
        #expect(ordered == [
            "2024-2025|Học kỳ 1",
            "2024-2025|Học kỳ 2",
            "2025-2026|Fall 2025",
            "2025-2026|Spring 2026",
            "2025-2026|Summer 2026",
            "2026-2027|Fall 2026",
            "2026-2027|Spring 2027"
        ])

        // Cùng năm học nhưng tên tùy ý -> sắp xếp theo startDate tăng dần, không xếp theo chữ cái
        let cal = Calendar(identifier: .gregorian)
        let sep = cal.date(from: DateComponents(year: 2027, month: 9, day: 1))!
        let dec = cal.date(from: DateComponents(year: 2027, month: 12, day: 1))!
        _ = store.addSemester(name: "Đợt A", academicYear: "2027-2028", startDate: dec, endDate: dec)
        _ = store.addSemester(name: "Đợt Z", academicYear: "2027-2028", startDate: sep, endDate: sep)
        let customYearNames = store.data.semesters
            .filter { $0.academicYear == "2027-2028" }
            .map(\.name)
        #expect(customYearNames == ["Đợt Z", "Đợt A"])

        let parsed = Semester.academicYearRange(from: "2025-2026")
        #expect(parsed.start == 2025 && parsed.end == 2026)
        #expect(Semester.formatAcademicYear(start: parsed.start, end: parsed.end) == "2025-2026")
    }
}
