import SwiftUI
import GradeCalculatorCore

struct SemesterFormSheet: View {
    @Environment(\.dismiss) private var dismiss

    let semester: Semester?
    let onSave: (String, String) -> Void

    @State private var name: String = ""
    @State private var academicYear: String = ""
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

            Divider()
            HStack {
                Spacer()
                Button("Hủy") {
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)

                Button(semester == nil ? "Tạo kỳ học" : "Lưu") {
                    onSave(name, academicYear)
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
            }
            nameFocused = true
        }
    }
}
