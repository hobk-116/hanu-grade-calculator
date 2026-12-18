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
        #expect(course.resolvedSymbolName == "network")
    }

    @Test("Gợi ý SF Symbol theo tên môn tiếng Anh và tiếng Việt")
    func suggestedSymbolsByCourseName() {
        #expect(CourseSymbolCatalog.suggestedSymbol(for: "Probability and Statistics") == "chart.bar.xaxis")
        #expect(CourseSymbolCatalog.suggestedSymbol(for: "Programming 2") == "chevron.left.forwardslash.chevron.right")
        #expect(CourseSymbolCatalog.suggestedSymbol(for: "Network Security") == "lock.shield")
        #expect(CourseSymbolCatalog.suggestedSymbol(for: "Bóng chuyền 1") == "figure.volleyball")
        #expect(CourseSymbolCatalog.suggestedSymbol(for: "Bóng đá cơ bản 1") == "figure.soccer")
        #expect(CourseSymbolCatalog.suggestedSymbol(for: "Special Subject 1") == "sparkles")
        #expect(CourseSymbolCatalog.suggestedSymbol(for: "Lịch sử Đảng Cộng sản Việt Nam") == "scroll")
        #expect(CourseSymbolCatalog.suggestedSymbol(for: "Chạy bền (800m-1500m)") == "figure.run")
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
        #expect(store.course(for: created.id)?.resolvedSymbolName == "network")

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
        let missing = names.filter {
            NSImage(systemSymbolName: $0, accessibilityDescription: nil) == nil
        }
        #expect(missing.isEmpty, "SF Symbols missing on system: \(missing)")
        #endif
    }
}
