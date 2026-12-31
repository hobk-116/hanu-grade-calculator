import SwiftUI
import GradeCalculatorCore
import GradeCalculatorSymbols

struct IOSCourseSymbolPickerSheet: View {
    @Environment(\.dismiss) private var dismiss

    let courseName: String
    var courseCode: String = ""
    let language: AppLanguage
    @Binding var selectedSymbolName: String?
    var onCommit: ((String?) -> Void)? = nil

    @State private var searchText = ""
    @State private var sourceFilter: CourseSymbolSource = .all

    private var suggestedSymbol: String {
        CourseSymbolCatalog.suggestedSymbol(for: courseName, courseCode: courseCode)
    }

    private var activeSymbol: String {
        let trimmed = selectedSymbolName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? suggestedSymbol : trimmed
    }

    private var isUsingAutoSuggestion: Bool {
        let trimmed = selectedSymbolName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty
    }

    private var trimmedSearch: String {
        searchText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private let columns = [
        GridItem(.adaptive(minimum: 52, maximum: 64), spacing: 10)
    ]

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack(spacing: DesignTokens.spaceSM) {
                        AppSymbolImage(activeSymbol)
                            .font(.title2.weight(.semibold))
                            .foregroundStyle(Color.accentColor)
                            .frame(width: 44, height: 44)
                            .background(
                                Color(uiColor: .tertiarySystemFill),
                                in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                            )

                        VStack(alignment: .leading, spacing: 2) {
                            Text(isUsingAutoSuggestion
                                 ? language.pick("Đang dùng gợi ý tự động", "Using Automatic Suggestion")
                                 : language.pick("Biểu tượng đã chọn", "Selected Symbol"))
                                .font(.subheadline.weight(.semibold))
                            Text(activeSymbol)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }

                        Spacer()

                        if !isUsingAutoSuggestion {
                            Button(language.pick("Mặc định", "Auto")) {
                                applySelection(nil)
                            }
                            .font(.subheadline.weight(.medium))
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }
                    }
                    .padding(.vertical, 2)

                    Picker(language.pick("Nguồn biểu tượng", "Symbol Source"), selection: $sourceFilter) {
                        ForEach(CourseSymbolSource.allCases) { source in
                            Text(source.localizedTitle(for: language)).tag(source)
                        }
                    }
                    .pickerStyle(.segmented)
                }

                if trimmedSearch.isEmpty {
                    ForEach(CourseSymbolCategory.allCases) { category in
                        let categoryOptions = CourseSymbolCatalog.options(in: category, source: sourceFilter)
                        if !categoryOptions.isEmpty {
                            Section(category.localizedTitle(for: language)) {
                                symbolGrid(options: categoryOptions)
                                    .listRowInsets(EdgeInsets(top: 10, leading: 12, bottom: 10, trailing: 12))
                            }
                        }
                    }
                } else {
                    let matches = CourseSymbolCatalog.filteredOptions(query: trimmedSearch, source: sourceFilter)
                    Section(language.pick("Kết quả", "Results")) {
                        if matches.isEmpty {
                            VStack(alignment: .leading, spacing: 8) {
                                Text(language.pick("Không tìm thấy biểu tượng phù hợp.", "No matching symbols found."))
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                                if sourceFilter != .all {
                                    Button(language.pick("Chuyển sang Tất cả nguồn", "Show All Sources")) {
                                        sourceFilter = .all
                                    }
                                    .font(.subheadline.weight(.medium))
                                }
                            }
                        } else {
                            symbolGrid(options: matches)
                                .listRowInsets(EdgeInsets(top: 10, leading: 12, bottom: 10, trailing: 12))
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .searchable(
                text: $searchText,
                placement: .navigationBarDrawer(displayMode: .always),
                prompt: language.pick("Tìm biểu tượng (vd: network, toán, code)", "Search symbols (e.g. network, math, code)")
            )
            .navigationTitle(language.pick("Biểu tượng môn học", "Course Symbol"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(language.pick("Đóng", "Done")) {
                        dismiss()
                    }
                }
            }
            .sensoryFeedback(.selection, trigger: selectedSymbolName)
        }
    }

    private func symbolGrid(options: [CourseSymbolOption]) -> some View {
        LazyVGrid(columns: columns, spacing: 10) {
            ForEach(options) { option in
                let isSelected = activeSymbol == option.symbolName
                Button {
                    applySelection(option.symbolName)
                } label: {
                    AppSymbolImage(option.symbolName)
                        .font(.title3.weight(.medium))
                        .foregroundStyle(isSelected ? Color.accentColor : Color.primary)
                        .frame(maxWidth: .infinity)
                        .frame(height: 46)
                        .background(
                            isSelected
                                ? Color.accentColor.opacity(0.15)
                                : Color(uiColor: .tertiarySystemFill),
                            in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                        )
                        .overlay {
                            if isSelected {
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .strokeBorder(Color.accentColor, lineWidth: 1.5)
                            }
                        }
                }
                .buttonStyle(.plain)
                .accessibilityLabel(option.symbolName)
            }
        }
    }

    private func applySelection(_ symbol: String?) {
        selectedSymbolName = symbol
        onCommit?(symbol)
        dismiss()
    }
}
