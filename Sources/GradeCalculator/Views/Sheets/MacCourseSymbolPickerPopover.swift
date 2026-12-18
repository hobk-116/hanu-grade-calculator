import SwiftUI
import GradeCalculatorCore

struct MacCourseSymbolPickerPopover: View {
    @Environment(\.dismiss) private var dismiss

    let courseName: String
    let language: AppLanguage
    @Binding var selectedSymbolName: String?
    var onCommit: ((String?) -> Void)? = nil

    @State private var searchText = ""

    private var suggestedSymbol: String {
        CourseSymbolCatalog.suggestedSymbol(for: courseName)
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

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 6), count: 6)

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: activeSymbol)
                    .font(.headline)
                    .foregroundStyle(Color.accentColor)
                    .frame(width: 28, height: 28)
                    .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 7))

                VStack(alignment: .leading, spacing: 1) {
                    Text(language.pick("Biểu tượng môn học", "Course Symbol"))
                        .font(.callout.weight(.semibold))
                    Text(isUsingAutoSuggestion
                         ? language.pick("Đang dùng gợi ý tự động", "Automatic suggestion")
                         : activeSymbol)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer(minLength: 4)

                if !isUsingAutoSuggestion {
                    Button(language.pick("Mặc định", "Auto")) {
                        applySelection(nil)
                    }
                    .controlSize(.small)
                }
            }

            TextField(
                language.pick("Tìm biểu tượng…", "Search symbols…"),
                text: $searchText
            )
            .textFieldStyle(.roundedBorder)

            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if trimmedSearch.isEmpty {
                        ForEach(CourseSymbolCategory.allCases) { category in
                            VStack(alignment: .leading, spacing: 6) {
                                Text(category.localizedTitle(for: language))
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.secondary)
                                symbolGrid(options: CourseSymbolCatalog.options(in: category))
                            }
                        }
                    } else {
                        let matches = CourseSymbolCatalog.filteredOptions(query: trimmedSearch)
                        if matches.isEmpty {
                            Text(language.pick("Không tìm thấy biểu tượng phù hợp.", "No matching symbols found."))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity, alignment: .center)
                                .padding(.vertical, 24)
                        } else {
                            symbolGrid(options: matches)
                        }
                    }
                }
                .padding(.vertical, 2)
            }
        }
        .padding(12)
        .frame(width: 310, height: 340)
    }

    private func symbolGrid(options: [CourseSymbolOption]) -> some View {
        LazyVGrid(columns: columns, spacing: 6) {
            ForEach(options) { option in
                let isSelected = activeSymbol == option.symbolName
                Button {
                    applySelection(option.symbolName)
                } label: {
                    Image(systemName: option.symbolName)
                        .font(.body)
                        .foregroundStyle(isSelected ? Color.accentColor : Color.primary)
                        .frame(maxWidth: .infinity)
                        .frame(height: 36)
                        .background(
                            isSelected ? Color.accentColor.opacity(0.14) : Color.primary.opacity(0.045),
                            in: RoundedRectangle(cornerRadius: 7)
                        )
                        .overlay {
                            if isSelected {
                                RoundedRectangle(cornerRadius: 7)
                                    .strokeBorder(Color.accentColor, lineWidth: 1.5)
                            }
                        }
                }
                .buttonStyle(.plain)
                .help(option.symbolName)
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
