import SwiftUI
import GradeCalculatorCore

struct IOSSemesterFormSheet: View {
    @Environment(\.dismiss) private var dismiss

    let semester: Semester?
    let onSave: (String, String, Date?, Date?) -> Void

    @State private var name = ""
    @State private var startYear: Int
    @State private var endYear: Int
    @State private var isEditingAcademicYear = false
    @State private var hasStartDate = false
    @State private var hasEndDate = false
    @State private var startDate = Date()
    @State private var endDate = Date()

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
        NavigationStack {
            Form {
                Section(AppLocalization.pick("Thông tin kỳ học", "Semester Info")) {
                    TextField(AppLocalization.pick("Tên kỳ học (vd: Spring 2027)", "Semester name (e.g. Spring 2027)"), text: $name)
                    HStack {
                        Text(AppLocalization.pick("Năm học", "Academic Year"))
                        Spacer()
                        Button {
                            withAnimation(.easeInOut(duration: 0.2)) {
                                isEditingAcademicYear.toggle()
                            }
                        } label: {
                            HStack(spacing: 4) {
                                Text("\(String(startYear)) – \(String(endYear))")
                                    .monospacedDigit()
                                Image(systemName: "chevron.up.chevron.down")
                                    .font(.caption.weight(.semibold))
                            }
                            .foregroundStyle(isEditingAcademicYear ? Color.accentColor : Color.primary)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(Color(uiColor: .tertiarySystemFill), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                        .accessibilityLabel(AppLocalization.pick("Năm học", "Academic Year"))
                        .accessibilityValue("\(startYear) – \(endYear)")
                    }

                    if isEditingAcademicYear {
                        HStack(spacing: 0) {
                            Picker(AppLocalization.pick("Từ năm", "Start Year"), selection: $startYear) {
                                ForEach(availableStartYears, id: \.self) { year in
                                    Text(String(year))
                                        .monospacedDigit()
                                        .tag(year)
                                }
                            }
                            .pickerStyle(.wheel)
                            .labelsHidden()
                            .frame(maxWidth: .infinity)
                            .clipped()

                            Text("–")
                                .font(.headline)
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 4)

                            Picker(AppLocalization.pick("Đến năm", "End Year"), selection: $endYear) {
                                ForEach(startYear...(startYear + 5), id: \.self) { year in
                                    Text(String(year))
                                        .monospacedDigit()
                                        .tag(year)
                                }
                            }
                            .pickerStyle(.wheel)
                            .labelsHidden()
                            .frame(maxWidth: .infinity)
                            .clipped()
                        }
                        .frame(height: 140)
                    }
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
                        let formattedYear = Semester.formatAcademicYear(start: startYear, end: endYear)
                        onSave(name, formattedYear, hasStartDate ? startDate : nil, hasEndDate ? endDate : nil)
                        dismiss()
                    }
                    .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .onChange(of: startYear) { _, newValue in
                endYear = newValue + 1
            }
            .onAppear {
                if let semester {
                    name = semester.name
                    let range = Semester.academicYearRange(from: semester.academicYear)
                    startYear = range.start
                    endYear = range.end
                    hasStartDate = semester.startDate != nil
                    hasEndDate = semester.endDate != nil
                    startDate = semester.startDate ?? semester.endDate ?? Date()
                    endDate = max(startDate, semester.endDate ?? startDate)
                }
            }
        }
    }
}
