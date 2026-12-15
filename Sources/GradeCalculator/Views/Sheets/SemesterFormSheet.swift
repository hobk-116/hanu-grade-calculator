import SwiftUI
import GradeCalculatorCore

struct SemesterFormSheet: View {
    @Environment(\.dismiss) private var dismiss

    let semester: Semester?
    let onSave: (String, String, Date?, Date?) -> Void

    @State private var name: String = ""
    @State private var academicYear: String = ""
    @State private var hasStartDate = false
    @State private var hasEndDate = false
    @State private var startDate = Date()
    @State private var endDate = Date()
    @FocusState private var nameFocused: Bool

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
                    TextField(AppLocalization.pick("Năm học", "Academic Year"), text: $academicYear, prompt: Text(AppLocalization.pick("Ví dụ: 2026-2027", "e.g. 2026-2027")))
                        .labelsHidden()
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
                    onSave(name, academicYear, hasStartDate ? startDate : nil, hasEndDate ? endDate : nil)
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
                academicYear = semester.academicYear
                hasStartDate = semester.startDate != nil
                hasEndDate = semester.endDate != nil
                startDate = semester.startDate ?? semester.endDate ?? Date()
                endDate = max(semester.endDate ?? startDate, startDate)
            }
            nameFocused = true
        }
        .onChange(of: startDate) { _, newValue in
            endDate = max(endDate, newValue)
        }
    }
}
