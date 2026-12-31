import Foundation
import Testing
#if canImport(AppKit)
import AppKit
#endif
@testable import GradeCalculatorCore

@Suite("Course Symbol Tests")
struct CourseSymbolTests {
    @Test("Giải mã Course cũ không có symbolName vẫn tương thích ngược")
    func decodeLegacyCourseWithoutSymbolName() throws {
        let json = """
        {
          "id": "11111111-1111-1111-1111-111111111111",
          "name": "Computer Network",
          "code": "61FIT2CNE"
        }
        """
        let data = try #require(json.data(using: .utf8))
        let course = try JSONDecoder().decode(Course.self, from: data)
        #expect(course.symbolName == nil)
        #expect(course.hasCustomSymbol == false)
        #expect(course.resolvedSymbolName == "network.nodes")
    }

    @Test("Gợi ý SF Symbol theo tên môn tiếng Anh và tiếng Việt")
    func suggestedSymbolsByCourseName() {
        #expect(CourseSymbolCatalog.suggestedSymbol(for: "Computer Network") == "network.nodes")
        #expect(CourseSymbolCatalog.suggestedSymbol(for: "Probability and Statistics") == "chart.histogram")
        #expect(CourseSymbolCatalog.suggestedSymbol(for: "Programming 2") == "branch")
        #expect(CourseSymbolCatalog.suggestedSymbol(for: "Network Security") == "brickwall.flame")
        #expect(CourseSymbolCatalog.suggestedSymbol(for: "Bóng chuyền 1") == "figure.volleyball")
        #expect(CourseSymbolCatalog.suggestedSymbol(for: "Bóng đá cơ bản 1") == "figure.soccer")
        #expect(CourseSymbolCatalog.suggestedSymbol(for: "Special Subject 1") == "exclamationmark.lightbulb")
        #expect(CourseSymbolCatalog.suggestedSymbol(for: "Lịch sử Đảng Cộng sản Việt Nam") == "book.closed.aged")
        #expect(CourseSymbolCatalog.suggestedSymbol(for: "Chạy bền (800m-1500m)") == "figure.run")
        #expect(CourseSymbolCatalog.suggestedSymbol(for: "Java Software Development") == "coffeebeans")
        #expect(CourseSymbolCatalog.suggestedSymbol(for: "JavaScript Programming") == "brackets")
        #expect(CourseSymbolCatalog.suggestedSymbol(for: "Môn học chưa phân loại") == CourseSymbolCatalog.defaultSymbol)
    }

    @Test("Lưu, đổi nhanh và hoàn tác biểu tượng môn học trong GradeStore")
    @MainActor
    func updateCourseSymbolSupportsUndoAndPersistence() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("course_symbol_test_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let storeURL = dir.appendingPathComponent("store.json")
        let store = GradeStore(storageURL: storeURL)
        let semester = store.addSemester(name: "Fall 2026", academicYear: "2026-2027")
        let created = try #require(
            store.addCourse(
                CourseFormPayload(
                    semesterID: semester.id,
                    name: "Computer Network",
                    code: "61FIT2CNE",
                    group: "",
                    subGroup: "",
                    credits: 3,
                    hasLecture: true,
                    hasPractice: false,
                    lectureLecturer: "",
                    lectureRoom: "",
                    practiceLecturer: "",
                    practiceRoom: "",
                    mode: .standard,
                    customComponents: nil,
                    symbolName: .some("globe")
                )
            )
        )
        #expect(created.symbolName == "globe")
        #expect(created.resolvedSymbolName == "globe")

        store.updateCourseSymbol(courseID: created.id, symbolName: "terminal")
        #expect(store.course(for: created.id)?.symbolName == "terminal")
        #expect(store.course(for: created.id)?.resolvedSymbolName == "terminal")

        store.undo()
        #expect(store.course(for: created.id)?.symbolName == "globe")

        store.updateCourseSymbol(courseID: created.id, symbolName: "   ")
        #expect(store.course(for: created.id)?.symbolName == nil)
        #expect(store.course(for: created.id)?.resolvedSymbolName == "network.nodes")

        let reloaded = GradeStore(storageURL: storeURL)
        #expect(reloaded.course(for: created.id)?.symbolName == nil)
    }

    @Test("Danh mục SF Symbol không trùng lặp, có mục Khác ở cuối và toàn bộ symbol tồn tại trên hệ thống")
    func catalogIntegrityAndAvailability() {
        #expect(CourseSymbolCategory.allCases.last == .other)
        let names = CourseSymbolCatalog.options.map(\.symbolName)
        #expect(Set(names).count == names.count)
        for category in CourseSymbolCategory.allCases {
            #expect(!CourseSymbolCatalog.options(in: category).isEmpty)
        }
        #if canImport(AppKit)
        let missing = CourseSymbolCatalog.options.filter { !$0.isSFGiant }.map(\.symbolName).filter {
            NSImage(systemSymbolName: $0, accessibilityDescription: nil) == nil
        }
        #expect(missing.isEmpty, "SF Symbols missing on system: \(missing)")
        #endif
    }

    @Test("Gợi ý theo mã môn trong chương trình FIT.HTTT", arguments: [
        ("61FIT3SAD", "blueprint"), ("61FIT3REQ", "doc.2.tree"),
        ("61FIT3JSD", "coffeebeans"), ("61FIT3BDM", "pickaxe"),
        ("61FIT3DBA", "tablecells.split"), ("61FIT3HCI", "hand.point.up.and.arrow.left.and.right"),
        ("61FIT4MLA", "cpu.brain"), ("61FIT4GRP", "book.closed.tabs"),
        ("61FIT4INT", "shirt.tie"), ("61PML3HCM", "torch"),
        ("61PML2GEL", "gavel"), ("61NDE1NDS", "building.shield"),
        ("61FIT2ESY", "circuitboard"), ("61FIT2DMA", "matrix"),
        ("61FIT2CAL", "equation.on.board"), ("61PED1AB1", "mat.rolled"),
        ("61PED1LJP", "figure.flying"), ("61PED1PP1", "paddle.tabletennis"),
        ("ITEC102", "book.and.wifi"), ("LIB5100", "bookshelf"), ("LIB5101", "book.eyeglasses")
    ])
    func suggestionsByCode(item: (String, String)) {
        #expect(CourseSymbolCatalog.suggestedSymbol(for: "Môn chưa phân loại", courseCode: item.0) == item.1)
    }

    @Test("Lọc nguồn và tìm kiếm kết hợp")
    func symbolSources() {
        let giant = CourseSymbolCategory.allCases.flatMap { CourseSymbolCatalog.options(in: $0, source: .sfGiant) }
        let system = CourseSymbolCategory.allCases.flatMap { CourseSymbolCatalog.options(in: $0, source: .system) }
        #expect(giant.count == 92)
        #expect(giant.allSatisfy { $0.isSFGiant })
        #expect(!system.isEmpty && system.allSatisfy { !$0.isSFGiant })
        let allMatches = CourseSymbolCatalog.filteredOptions(query: "network", source: .all)
        let giantMatches = CourseSymbolCatalog.filteredOptions(query: "network", source: .sfGiant)
        let systemMatches = CourseSymbolCatalog.filteredOptions(query: "network", source: .system)
        #expect(!giantMatches.isEmpty && !systemMatches.isEmpty)
        #expect(Set(allMatches.map(\.symbolName)) == Set((giantMatches + systemMatches).map(\.symbolName)))
    }

    @Test("Nhận diện tên miền và tên miền phụ liên kết", arguments: [
        ("github.com", "logo.github"), ("gitlab.com", "logo.gitlab"),
        ("figma.com", "logo.figma"), ("discord.com", "logo.discord"),
        ("slack.com", "logo.slack"), ("youtube.com", "logo.youtube"),
        ("openai.com", "logo.openai"), ("claude.ai", "logo.claude"),
        ("notion.so", "logo.notion"), ("chatgpt.com", "logo.openai")
    ])
    func resourceBrands(item: (String, String)) {
        for url in ["https://\(item.0)/path", "https://www.\(item.0)/path", "\(item.0)/path"] {
            let link = CourseResourceLink(title: "Link", urlString: url, category: .lms)
            #expect(link.resolvedSymbolName == item.1)
        }
        #expect(CourseResourceLink.resolvedSymbolName(for: "https://unknown.example", category: .lms) == "globe.and.book")
        #expect(CourseResourceLink.resolvedSymbolName(for: "https://github.com.evil.example", category: .lms) == "globe.and.book")
    }
}
