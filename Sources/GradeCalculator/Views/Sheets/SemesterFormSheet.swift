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
                        SemesterScrollableYearPicker(
                            accessibilityLabel: AppLocalization.pick("Từ năm", "Start Year"),
                            selection: $startYear,
                            years: availableStartYears
                        )

                        Text("-")
                            .foregroundStyle(.secondary)

                        SemesterScrollableYearPicker(
                            accessibilityLabel: AppLocalization.pick("Đến năm", "End Year"),
                            selection: $endYear,
                            years: Array(startYear...(startYear + 5))
                        )

                        Spacer(minLength: 0)
                    }
                }
            }
            .textFieldStyle(.roundedBorder)

            Toggle(AppLocalization.pick("Có ngày bắt đầu", "Has start date"), isOn: $hasStartDate)
            if hasStartDate {
                LabeledContent(AppLocalization.pick("Ngày bắt đầu", "Start date")) {
                    MacModernDatePicker(
                        selection: $startDate,
                        includesTime: false,
                        language: AppLocalization.currentLanguage
                    )
                }
            }
            Toggle(AppLocalization.pick("Có ngày kết thúc", "Has end date"), isOn: $hasEndDate)
            if hasEndDate {
                LabeledContent(AppLocalization.pick("Ngày kết thúc", "End date")) {
                    MacModernDatePicker(
                        selection: $endDate,
                        minimumDate: hasStartDate ? startDate : nil,
                        includesTime: false,
                        language: AppLocalization.currentLanguage
                    )
                }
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

private struct SemesterScrollableYearPicker: View {
    let accessibilityLabel: String
    @Binding var selection: Int
    let years: [Int]

    @State private var isPopoverPresented = false
    @State private var hoveredYear: Int?

    var body: some View {
        Button {
            isPopoverPresented.toggle()
        } label: {
            HStack(spacing: 6) {
                Text(String(selection))
                    .monospacedDigit()
                    .foregroundStyle(.primary)
                Spacer(minLength: 2)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .frame(width: 96)
            .background(
                Color(nsColor: .controlBackgroundColor),
                in: RoundedRectangle(cornerRadius: 7, style: .continuous)
            )
            .overlay {
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .strokeBorder(Color(nsColor: .separatorColor).opacity(0.65), lineWidth: 0.75)
            }
            .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accessibilityLabel)
        .popover(isPresented: $isPopoverPresented, arrowEdge: .bottom) {
            ScrollViewReader { proxy in
                ScrollView(.vertical) {
                    VStack(spacing: 2) {
                        ForEach(years, id: \.self) { year in
                            let isSelected = year == selection
                            let isHovered = hoveredYear == year
                            Button {
                                selection = year
                                isPopoverPresented = false
                            } label: {
                                HStack(spacing: 6) {
                                    Image(systemName: "checkmark")
                                        .font(.caption.weight(.semibold))
                                        .opacity(isSelected ? 1 : 0)
                                    Text(String(year))
                                        .font(.callout.weight(isSelected ? .semibold : .regular))
                                        .monospacedDigit()
                                    Spacer(minLength: 0)
                                }
                                .foregroundStyle(isSelected ? Color.white : Color.primary)
                                .padding(.horizontal, 10)
                                .frame(height: 30)
                                .background {
                                    if isSelected {
                                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                                            .fill(Color.accentColor)
                                    } else if isHovered {
                                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                                            .fill(Color.primary.opacity(0.08))
                                    }
                                }
                                .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                            }
                            .buttonStyle(.plain)
                            .id(year)
                            .onHover { hovering in
                                hoveredYear = hovering ? year : (hoveredYear == year ? nil : hoveredYear)
                            }
                        }
                    }
                    .padding(6)
                }
                .scrollIndicators(.visible)
                .onAppear {
                    DispatchQueue.main.async {
                        proxy.scrollTo(selection, anchor: .center)
                    }
                }
            }
            .frame(width: 112, height: min(CGFloat(years.count) * 32 + 12, 200))
        }
    }
}
