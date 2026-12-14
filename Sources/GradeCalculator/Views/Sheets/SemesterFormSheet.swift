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
            Text(semester == nil ? "Kỳ học mới" : "Sửa kỳ học")
                .font(.title3.weight(.semibold))

            Grid(alignment: .trailing, horizontalSpacing: 12, verticalSpacing: 12) {
                GridRow {
                    Text("Tên kỳ học").frame(width: 115, alignment: .trailing)
                    TextField("Tên kỳ học", text: $name, prompt: Text("Ví dụ: Spring 2027"))
                        .labelsHidden().focused($nameFocused)
                }
                GridRow {
                    Text("Năm học")
                    TextField("Năm học", text: $academicYear, prompt: Text("Ví dụ: 2026-2027"))
                        .labelsHidden()
                }
            }
            .textFieldStyle(.roundedBorder)

            Toggle("Có ngày bắt đầu", isOn: $hasStartDate)
            if hasStartDate {
                DatePicker("Ngày bắt đầu", selection: $startDate, displayedComponents: .date)
            }
            Toggle("Có ngày kết thúc", isOn: $hasEndDate)
            if hasEndDate {
                DatePicker("Ngày kết thúc", selection: $endDate, in: (hasStartDate ? startDate : .distantPast)..., displayedComponents: .date)
            }

            Divider()
            HStack {
                Spacer()
                Button("Hủy") {
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)

                Button(semester == nil ? "Tạo kỳ học" : "Lưu") {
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
