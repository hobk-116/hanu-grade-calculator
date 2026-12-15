import SwiftUI
import GradeCalculatorCore

struct IOSSemesterFormSheet: View {
    @Environment(\.dismiss) private var dismiss

    let semester: Semester?
    let onSave: (String, String, Date?, Date?) -> Void

    @State private var name = ""
    @State private var academicYear = ""
    @State private var hasStartDate = false
    @State private var hasEndDate = false
    @State private var startDate = Date()
    @State private var endDate = Date()

    var body: some View {
        NavigationStack {
            Form {
                Section(AppLocalization.pick("Thông tin kỳ học", "Semester Info")) {
                    TextField(AppLocalization.pick("Tên kỳ học (vd: Spring 2027)", "Semester name (e.g. Spring 2027)"), text: $name)
                    TextField(AppLocalization.pick("Năm học (vd: 2026-2027)", "Academic year (e.g. 2026-2027)"), text: $academicYear)
                    Toggle(AppLocalization.pick("Có ngày bắt đầu", "Has start date"), isOn: $hasStartDate)
                    if hasStartDate {
                        DatePicker(AppLocalization.pick("Ngày bắt đầu", "Start date"), selection: $startDate, displayedComponents: .date)
                            .onChange(of: startDate) { _, value in
                                if endDate < value { endDate = value }
                            }
                    }
                    Toggle(AppLocalization.pick("Có ngày kết thúc", "Has end date"), isOn: $hasEndDate)
                    if hasEndDate {
                        DatePicker(AppLocalization.pick("Ngày kết thúc", "End date"), selection: $endDate, in: (hasStartDate ? startDate : .distantPast)..., displayedComponents: .date)
                    }
                }
            }
            .navigationTitle(semester == nil
                             ? AppLocalization.pick("Kỳ học mới", "New Semester")
                             : AppLocalization.pick("Sửa kỳ học", "Edit Semester"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(AppLocalization.pick("Hủy", "Cancel")) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(semester == nil ? AppLocalization.pick("Tạo", "Create") : AppLocalization.pick("Lưu", "Save")) {
                        onSave(name, academicYear, hasStartDate ? startDate : nil, hasEndDate ? endDate : nil)
                        dismiss()
                    }
                    .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .onAppear {
                if let semester {
                    name = semester.name
                    academicYear = semester.academicYear
                    hasStartDate = semester.startDate != nil
                    hasEndDate = semester.endDate != nil
                    startDate = semester.startDate ?? semester.endDate ?? Date()
                    endDate = max(startDate, semester.endDate ?? startDate)
                }
            }
        }
    }
}
