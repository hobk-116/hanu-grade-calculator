import SwiftUI
import GradeCalculatorCore

struct SemesterFormSheet: View {
    @Environment(\.dismiss) private var dismiss

    let semester: Semester?
    let onSave: (String, String, Date?, Date?) -> Void

    @State private var name: String = ""
    @State private var startYear: Int
    @State private var endYear: Int
    @State private var hasStartDate = false
    @State private var hasEndDate = false
    @State private var startDate = Date()
    @State private var endDate = Date()
    @FocusState private var nameFocused: Bool

    init(semester: Semester?, onSave: @escaping (String, String, Date?, Date?) -> Void) {
        self.semester = semester
        self.onSave = onSave
        let range = Semester.academicYearRange(from: semester?.academicYear ?? "")
        _startYear = State(initialValue: range.start)
        _endYear = State(initialValue: range.end)
    }

    private var availableStartYears: [Int] {
        let lower = min(2015, startYear)
        let upper = max(2035, startYear)
        return Array(lower...upper)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text(semester == nil
                 ? AppLocalization.pick("Kỳ học mới", "New Semester")
                 : AppLocalization.pick("Sửa kỳ học", "Edit Semester"))
                .font(.title3.weight(.semibold))

            Grid(alignment: .trailing, horizontalSpacing: 12, verticalSpacing: 12) {
                GridRow {
                    Text(AppLocalization.pick("Tên kỳ học", "Semester Name")).frame(width: 115, alignment: .trailing)
                    TextField(AppLocalization.pick("Tên kỳ học", "Semester Name"), text: $name, prompt: Text(AppLocalization.pick("Ví dụ: Spring 2027", "e.g. Spring 2027")))
                        .labelsHidden().focused($nameFocused)
                }
                GridRow {
                    Text(AppLocalization.pick("Năm học", "Academic Year"))
                    HStack(spacing: 8) {
                        Picker(AppLocalization.pick("Từ năm", "Start Year"), selection: $startYear) {
                            ForEach(availableStartYears, id: \.self) { year in
                                Text(String(year)).tag(year)
                            }
                        }
                        .labelsHidden()
                        .monospacedDigit()
                        .frame(width: 96)

                        Text("-")
                            .foregroundStyle(.secondary)

                        Picker(AppLocalization.pick("Đến năm", "End Year"), selection: $endYear) {
                            ForEach(startYear...(startYear + 5), id: \.self) { year in
                                Text(String(year)).tag(year)
                            }
                        }
                        .labelsHidden()
                        .monospacedDigit()
                        .frame(width: 96)

                        Spacer(minLength: 0)
                    }
                }
            }
            .textFieldStyle(.roundedBorder)

            Toggle(AppLocalization.pick("Có ngày bắt đầu", "Has start date"), isOn: $hasStartDate)
            if hasStartDate {
                DatePicker(AppLocalization.pick("Ngày bắt đầu", "Start date"), selection: $startDate, displayedComponents: .date)
            }
            Toggle(AppLocalization.pick("Có ngày kết thúc", "Has end date"), isOn: $hasEndDate)
            if hasEndDate {
                DatePicker(AppLocalization.pick("Ngày kết thúc", "End date"), selection: $endDate, in: (hasStartDate ? startDate : .distantPast)..., displayedComponents: .date)
            }

            Divider()
            HStack {
                Spacer()
                Button(AppLocalization.pick("Hủy", "Cancel")) {
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)

                Button(semester == nil
                       ? AppLocalization.pick("Tạo kỳ học", "Create Semester")
                       : AppLocalization.pick("Lưu", "Save")) {
                    let formattedYear = Semester.formatAcademicYear(start: startYear, end: endYear)
                    onSave(name, formattedYear, hasStartDate ? startDate : nil, hasEndDate ? endDate : nil)
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(20)
        .frame(width: 420)
        .onAppear {
            if let semester {
                name = semester.name
                let range = Semester.academicYearRange(from: semester.academicYear)
                startYear = range.start
                endYear = range.end
                hasStartDate = semester.startDate != nil
                hasEndDate = semester.endDate != nil
                startDate = semester.startDate ?? semester.endDate ?? Date()
                endDate = max(semester.endDate ?? startDate, startDate)
            }
            nameFocused = true
        }
        .onChange(of: startYear) { _, newValue in
            endYear = newValue + 1
        }
        .onChange(of: startDate) { _, newValue in
            endDate = max(endDate, newValue)
        }
    }
}
