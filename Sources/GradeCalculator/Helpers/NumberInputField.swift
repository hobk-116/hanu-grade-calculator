import SwiftUI
import GradeCalculatorCore

/// Ô nhập số thực giữ chuỗi draft cục bộ, hỗ trợ '.' và ',' và báo lỗi khi nhập ngoài [minValue, maxValue].
struct NumericDraftField: View {
    let placeholder: String
    let value: Double?
    let minValue: Double
    let maxValue: Double
    let alignment: TextAlignment
    let accessibilityLabel: String
    let rangeErrorMessage: ((Double) -> String)?
    let keepInvalidDraft: Bool
    let isRequired: Bool
    let onValidationChange: ((String?) -> Void)?
    let onCommit: (Double?) -> Void

    @State private var draft: String = ""
    @State private var localError: String?
    @FocusState private var isFocused: Bool

    init(
        placeholder: String,
        value: Double?,
        minValue: Double,
        maxValue: Double,
        alignment: TextAlignment = .trailing,
        accessibilityLabel: String = AppLocalization.pick("Giá trị", "Value"),
        rangeErrorMessage: ((Double) -> String)? = nil,
        keepInvalidDraft: Bool = false,
        isRequired: Bool = false,
        onValidationChange: ((String?) -> Void)? = nil,
        onCommit: @escaping (Double?) -> Void
    ) {
        self.placeholder = placeholder
        self.value = value
        self.minValue = minValue
        self.maxValue = maxValue
        self.alignment = alignment
        self.accessibilityLabel = accessibilityLabel
        self.rangeErrorMessage = rangeErrorMessage
        self.keepInvalidDraft = keepInvalidDraft
        self.isRequired = isRequired
        self.onValidationChange = onValidationChange
        self.onCommit = onCommit
    }

    var body: some View {
        TextField(placeholder, text: $draft)
            .textFieldStyle(.roundedBorder)
            .overlay {
                RoundedRectangle(cornerRadius: DesignTokens.radiusS)
                    .strokeBorder(localError != nil ? Color.red : Color.clear, lineWidth: 1.5)
            }
            .accessibilityLabel(accessibilityLabel)
            .multilineTextAlignment(alignment)
            .monospacedDigit()
            #if os(iOS)
            .keyboardType(.decimalPad)
            #endif
            .focused($isFocused)
            .onAppear {
                draft = formatValue(value)
                updateError(nil)
            }
            .onChange(of: draft) { _, newText in
                guard isFocused else { return }
                handleUserEdit(newText)
            }
            .onChange(of: value) { _, newValue in
                let parsedCurrent = GradeFormatter.parseNumber(draft)
                let differsFromDraft: Bool = {
                    switch (parsedCurrent, newValue) {
                    case (nil, nil): return false
                    case let (a?, b?): return abs(a - b) > 0.0001
                    default: return true
                    }
                }()
                if !isFocused || (localError == nil && !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && differsFromDraft) {
                    draft = formatValue(newValue)
                    updateError(nil)
                }
            }
            .onChange(of: isFocused) { _, focused in
                if !focused {
                    normalizeDraft()
                }
            }
            .onSubmit {
                normalizeDraft()
            }
            .help(localError ?? "")
    }

    private func handleUserEdit(_ newText: String) {
        let trimmed = newText.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            if isRequired {
                updateError(AppLocalization.pick("Cần nhập giá trị", "A value is required"))
                return
            }
            updateError(nil)
            if value != nil { onCommit(nil) }
            return
        }
        if let parsed = GradeFormatter.parseNumber(trimmed) {
            if parsed < minValue || parsed > maxValue {
                updateError(makeRangeError(for: parsed))
                return
            }
            updateError(nil)
            if value != parsed { onCommit(parsed) }
        } else if keepInvalidDraft || (trimmed != "-" && !trimmed.hasSuffix(".") && !trimmed.hasSuffix(",")) {
            updateError(AppLocalization.pick("Giá trị không hợp lệ", "Invalid value"))
        }
    }

    private func normalizeDraft() {
        let trimmed = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            if isRequired {
                updateError(AppLocalization.pick("Cần nhập giá trị", "A value is required"))
                return
            }
            draft = ""
            updateError(nil)
            if value != nil {
                onCommit(nil)
            }
            return
        }
        if let parsed = GradeFormatter.parseNumber(trimmed) {
            if parsed < minValue || parsed > maxValue {
                updateError(makeRangeError(for: parsed))
                return
            }
            updateError(nil)
            if value == nil || abs((value ?? 0) - parsed) > 0.0001 {
                onCommit(parsed)
            }
            draft = formatValue(parsed)
        } else if keepInvalidDraft {
            updateError(AppLocalization.pick("Giá trị không hợp lệ", "Invalid value"))
        } else {
            updateError(nil)
            draft = formatValue(value)
        }
    }

    private func makeRangeError(for parsed: Double) -> String {
        if let rangeErrorMessage {
            return rangeErrorMessage(parsed)
        }
        let minText = GradeFormatter.formatScore(minValue, minFractionDigits: 0, maxFractionDigits: 2)
        let maxText = GradeFormatter.formatScore(maxValue, minFractionDigits: 0, maxFractionDigits: 2)
        return AppLocalization.pick(
            "Giá trị phải nằm trong khoảng \(minText) đến \(maxText)",
            "Value must be between \(minText) and \(maxText)"
        )
    }

    private func updateError(_ message: String?) {
        if localError != message {
            localError = message
            onValidationChange?(message)
        }
    }

    private func formatValue(_ val: Double?) -> String {
        guard let val else { return "" }
        return GradeFormatter.formatScore(val, minFractionDigits: 0, maxFractionDigits: 2)
    }
}

struct OptionalIntDraftField: View {
    let placeholder: String
    let value: Int?
    let minValue: Int
    let maxValue: Int
    let alignment: TextAlignment
    let accessibilityLabel: String
    let onCommit: (Int?) -> Void

    @State private var draft = ""
    @FocusState private var isFocused: Bool

    init(
        placeholder: String = "∞",
        value: Int?,
        minValue: Int = 0,
        maxValue: Int = Int(Course.maxXPValue),
        alignment: TextAlignment = .trailing,
        accessibilityLabel: String = AppLocalization.pick("Giá trị", "Value"),
        onCommit: @escaping (Int?) -> Void
    ) {
        self.placeholder = placeholder
        self.value = value
        self.minValue = minValue
        self.maxValue = maxValue
        self.alignment = alignment
        self.accessibilityLabel = accessibilityLabel
        self.onCommit = onCommit
    }

    var body: some View {
        TextField(placeholder, text: $draft)
        .textFieldStyle(.roundedBorder)
        .multilineTextAlignment(alignment)
        .monospacedDigit()
        .accessibilityLabel(accessibilityLabel)
        #if os(iOS)
        .keyboardType(.numberPad)
        #endif
        .focused($isFocused)
        .onAppear { draft = value.map(String.init) ?? "" }
        .onChange(of: draft) { _, text in
            guard isFocused else { return }
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty {
                if value != nil { onCommit(nil) }
            } else if let number = Int(trimmed) {
                let safe = min(maxValue, max(minValue, number))
                if value != safe { onCommit(safe) }
            }
        }
        .onChange(of: value) { _, newValue in
            if Int(draft.trimmingCharacters(in: .whitespacesAndNewlines)) != newValue {
                draft = newValue.map(String.init) ?? ""
            }
        }
        .onChange(of: isFocused) { _, focused in
            if !focused { normalize() }
        }
        .onSubmit { normalize() }
    }

    private func normalize() {
        let trimmed = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            if value != nil { onCommit(nil) }
            draft = ""
        } else if let number = Int(trimmed) {
            let safe = min(maxValue, max(minValue, number))
            if value != safe { onCommit(safe) }
            draft = String(safe)
        } else {
            draft = value.map(String.init) ?? ""
        }
    }
}

extension Binding where Value == Bool {
    /// Tạo binding Bool gắn với trạng thái khác nil của một giá trị tùy chọn cho dialog/alert.
    @MainActor
    init<T: Sendable>(isPresent binding: Binding<T?>) {
        self.init(
            get: { binding.wrappedValue != nil },
            set: { isPresented in
                if !isPresented {
                    binding.wrappedValue = nil
                }
            }
        )
    }
}
