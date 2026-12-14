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
        accessibilityLabel: String = "Giá trị",
        rangeErrorMessage: ((Double) -> String)? = nil,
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
        self.onValidationChange = onValidationChange
        self.onCommit = onCommit
    }

    var body: some View {
        TextField(placeholder, text: Binding(get: { draft }, set: { newText in
            draft = newText
            handleUserEdit(newText)
        }))
            .textFieldStyle(.roundedBorder)
            .overlay(
                RoundedRectangle(cornerRadius: 6)
                    .stroke(localError != nil ? Color.red : Color.clear, lineWidth: 1.5)
            )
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
        } else if trimmed != "-" && !trimmed.hasSuffix(".") && !trimmed.hasSuffix(",") {
            updateError("Giá trị không hợp lệ")
        }
    }

    private func normalizeDraft() {
        let trimmed = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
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
        return "Giá trị phải nằm trong khoảng \(minText) đến \(maxText)"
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

/// Ô nhập số nguyên cho XP (cho phép vượt 130+ trong giới hạn an toàn Course.maxXPValue).
struct IntegerDraftField: View {
    let placeholder: String
    let value: Int
    let minValue: Int
    let maxValue: Int
    let alignment: TextAlignment
    let accessibilityLabel: String
    let onCommit: (Int) -> Void

    @State private var draft: String = ""
    @FocusState private var isFocused: Bool

    init(
        placeholder: String = "0",
        value: Int,
        minValue: Int = 0,
        maxValue: Int = Int(Course.maxXPValue),
        alignment: TextAlignment = .trailing,
        accessibilityLabel: String = "Giá trị",
        onCommit: @escaping (Int) -> Void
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
        TextField(placeholder, text: Binding(get: { draft }, set: { newText in
            draft = newText
            if let parsed = Int(newText.trimmingCharacters(in: .whitespacesAndNewlines)) {
                let clamped = min(maxValue, max(minValue, parsed))
                if value != clamped { onCommit(clamped) }
            }
        }))
            .textFieldStyle(.roundedBorder)
            .accessibilityLabel(accessibilityLabel)
            .multilineTextAlignment(alignment)
            .monospacedDigit()
            #if os(iOS)
            .keyboardType(.numberPad)
            #endif
            .focused($isFocused)
            .onAppear {
                syncDraft("\(value)")
            }
            .onChange(of: value) { _, newValue in
                let parsedCurrent = Int(draft.trimmingCharacters(in: .whitespacesAndNewlines))
                if !isFocused || parsedCurrent != newValue {
                    syncDraft("\(newValue)")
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
    }

    private func syncDraft(_ newText: String) {
        draft = newText
    }

    private func normalizeDraft() {
        let trimmed = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            if value != minValue { onCommit(minValue) }
            syncDraft("\(minValue)")
        } else if let parsed = Int(trimmed) {
            let safe = min(maxValue, max(minValue, parsed))
            if value != safe {
                onCommit(safe)
            }
            syncDraft("\(safe)")
        } else {
            syncDraft("\(value)")
        }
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
        accessibilityLabel: String = "Giá trị",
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
        TextField(placeholder, text: Binding(get: { draft }, set: { text in
            draft = text
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty {
                if value != nil { onCommit(nil) }
            } else if let number = Int(trimmed) {
                let safe = min(maxValue, max(minValue, number))
                if value != safe { onCommit(safe) }
            }
        }))
        .textFieldStyle(.roundedBorder)
        .multilineTextAlignment(alignment)
        .monospacedDigit()
        .accessibilityLabel(accessibilityLabel)
        #if os(iOS)
        .keyboardType(.numberPad)
        #endif
        .focused($isFocused)
        .onAppear { draft = value.map(String.init) ?? "" }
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
