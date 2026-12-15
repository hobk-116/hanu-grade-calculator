import Foundation
import Testing
@testable import GradeCalculatorCore

@Suite struct SemesterDateTests {
@Test func semesterDatesDecodeAndContainDays() throws {
    let id = UUID()
    let json = #"{"id":"\#(id)","name":"Kỳ","academicYear":"2026","courses":[]}"#
    let old = try JSONDecoder().decode(Semester.self, from: Data(json.utf8))
    #expect(old.startDate == nil)
    #expect(old.endDate == nil)
    let inverted = #"{"id":"\#(id)","name":"Kỳ","academicYear":"2026","courses":[],"startDate":2000,"endDate":1000}"#
    let decoded = try JSONDecoder().decode(Semester.self, from: Data(inverted.utf8))
    #expect(decoded.startDate == Date(timeIntervalSinceReferenceDate: 1000))
    #expect(decoded.endDate == Date(timeIntervalSinceReferenceDate: 2000))
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone.gmt
    let start = Date(timeIntervalSince1970: 1_800_000_000)
    let end = start.addingTimeInterval(86_400 * 3)
    let semester = Semester(name: "Kỳ", academicYear: "2026", startDate: end, endDate: start)
    #expect(semester.startDate == start)
    #expect(semester.contains(date: calendar.startOfDay(for: end), calendar: calendar))
    #expect(semester.contains(date: start.addingTimeInterval(-86_400), calendar: calendar) == false)
    #expect(old.contains(date: start, calendar: calendar) == false)
}

@Test func semesterDateMergeIsAtomic() {
    let id = UUID()
    let start = Date(timeIntervalSince1970: 1000)
    let end = Date(timeIntervalSince1970: 2000)
    let local = Semester(id: id, name: "Kỳ", academicYear: "", startDate: start)
    let remote = Semester(id: id, name: "Kỳ", academicYear: "", endDate: end)
    let merged = AppDataMerger.merge(local: AppData(semesters: [local]), remote: AppData(semesters: [remote]))
    #expect(merged.semesters[0].startDate == start)
    #expect(merged.semesters[0].endDate == nil)
    let empty = Semester(id: id, name: "Kỳ", academicYear: "")
    let filled = AppDataMerger.merge(local: AppData(semesters: [empty]), remote: AppData(semesters: [remote]))
    #expect(filled.semesters[0].endDate == end)
}
}
