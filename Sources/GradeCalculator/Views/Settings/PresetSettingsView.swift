import SwiftUI
import GradeCalculatorCore

struct PresetSettingsSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Bindable var store: GradeStore

    var body: some View {
        PresetSettingsView(store: store, allowsClose: true)
    }
}

struct PresetSettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @Bindable var store: GradeStore
    var allowsClose = false
    @State private var standardDraft: StandardPreset
    @State private var gamifyDraft: GamifyPreset
    @State private var selectedTab = 0
    @State private var confirmDiscard = false

    init(store: GradeStore, allowsClose: Bool = false) {
        self.store = store
        self.allowsClose = allowsClose
        _standardDraft = State(initialValue: store.data.standardPreset)
        _gamifyDraft = State(initialValue: store.data.gamifyPreset)
    }

    var body: some View {
        VStack(spacing: 16) {
            HStack {
                Picker("Mẫu tính điểm", selection: $selectedTab) {
                    Text("Mặc định (và Custom)").tag(0)
                    Text("Gamify (XP & Hạng)").tag(1)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                if allowsClose {
                    Button("Đóng") {
                        if standardDraft != store.data.standardPreset || gamifyDraft != store.data.gamifyPreset {
                            confirmDiscard = true
                        } else {
                            dismiss()
                        }
                    }.keyboardShortcut(.cancelAction)
                }
            }
            if selectedTab == 0 {
                StandardPresetTab(store: store, draftPreset: $standardDraft)
            } else {
                GamifyPresetTab(store: store, draftPreset: $gamifyDraft)
            }
        }
        .padding(20)
        .frame(width: 760, height: 540)
        .interactiveDismissDisabled(standardDraft != store.data.standardPreset || gamifyDraft != store.data.gamifyPreset)
        .confirmationDialog("Bỏ các thay đổi chưa lưu?", isPresented: $confirmDiscard) {
            Button("Bỏ thay đổi", role: .destructive) { dismiss() }
            Button("Tiếp tục chỉnh sửa", role: .cancel) {}
        }
    }
}

private struct StandardPresetTab: View {
    @Bindable var store: GradeStore
    @Binding var draftPreset: StandardPreset
    @State private var errorMessage: String?
    @State private var savedFeedback = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Chọn đầu điểm cho chế độ Mặc định và lớp Custom mới.")
                .font(.callout)
                .foregroundStyle(.secondary)

            HStack(spacing: 12) {
                Text("Điểm qua môn")
                    .font(.body.weight(.medium))
                NumericDraftField(
                    placeholder: "5",
                    value: draftPreset.passingScore,
                    minValue: 0.1,
                    maxValue: 10,
                    accessibilityLabel: "Điểm qua môn"
                ) { newValue in
                    if let newValue {
                        draftPreset.passingScore = newValue
                        savedFeedback = false
                    }
                }
                .frame(width: 72)

                Text("Điểm đạt A")
                    .font(.body.weight(.medium))
                    .padding(.leading, 8)
                NumericDraftField(
                    placeholder: "8.5",
                    value: draftPreset.gradeATargetScore,
                    minValue: 0.1,
                    maxValue: 10,
                    accessibilityLabel: "Điểm đạt A"
                ) { newValue in
                    if let newValue {
                        draftPreset.gradeATargetScore = newValue
                        savedFeedback = false
                    }
                }
                .frame(width: 72)

                Spacer()
                Text("Tổng: \(GradeFormatter.formatScore(draftPreset.totalWeight))%")
                    .font(.callout.weight(.medium))
                    .monospacedDigit()
                    .foregroundStyle(abs(draftPreset.totalWeight - 100.0) < 0.001 ? Color.green : Color.orange)
            }

            Divider()

            ScrollView {
                VStack(spacing: 8) {
                    ForEach($draftPreset.components) { $item in
                        HStack(spacing: 10) {
                            TextField("Tên đầu điểm", text: $item.name)
                                .textFieldStyle(.roundedBorder)
                                .onChange(of: item.name) { _, _ in savedFeedback = false }

                            NumericDraftField(
                                placeholder: "0",
                                value: item.weightPercent,
                                minValue: 0,
                                maxValue: 100
                            ) { newWeight in
                                item.weightPercent = newWeight ?? 0
                                savedFeedback = false
                            }
                            .frame(width: 100)

                            Text("%")
                                .foregroundStyle(.secondary)

                            Button(role: .destructive) {
                                draftPreset.components.removeAll { $0.id == item.id }
                                savedFeedback = false
                            } label: {
                                Image(systemName: "trash")
                                    .foregroundStyle(draftPreset.components.count > 1 ? Color.secondary : Color.gray.opacity(0.35))
                            }
                            .buttonStyle(.plain)
                            .disabled(draftPreset.components.count <= 1)
                        }
                    }
                }
            }

            if let errorMessage {
                Text(errorMessage)
                    .font(.callout)
                    .foregroundStyle(.red)
            } else if savedFeedback {
                Text("Đã lưu Preset Mặc định.")
                    .font(.callout)
                    .foregroundStyle(.green)
            }

            HStack {
                Button {
                    draftPreset.components.append(PresetComponentTemplate(name: "Đầu điểm mới", weightPercent: 0))
                    savedFeedback = false
                } label: {
                    Label("Thêm đầu điểm", systemImage: "plus")
                }

                Button("Khôi phục gốc (10 / 30 / 60)") {
                    draftPreset = .defaultPreset
                    errorMessage = nil
                    savedFeedback = false
                }

                Spacer()

                Button("Lưu Preset") {
                    if let error = store.updateStandardPreset(draftPreset) {
                        errorMessage = error
                        savedFeedback = false
                    } else {
                        errorMessage = nil
                        savedFeedback = true
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(draftPreset == store.data.standardPreset)
            }
        }
        .padding(8)
    }
}

private struct GamifyPresetTab: View {
    @Bindable var store: GradeStore
    @Binding var draftPreset: GamifyPreset
    @State private var errorMessage: String?
    @State private var savedFeedback = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                Text("Ngưỡng XP qua môn (tự ẩn gợi ý khi đạt)")
                    .font(.body.weight(.medium))
                NumericDraftField(
                    placeholder: "50",
                    value: draftPreset.passingXP,
                    minValue: 0.1,
                    maxValue: Course.maxXPValue,
                    alignment: .trailing,
                    accessibilityLabel: "Ngưỡng XP qua môn"
                ) { newXP in
                    if let newXP {
                        draftPreset.passingXP = newXP
                        savedFeedback = false
                    }
                }
                .frame(width: 90)
                Spacer()
            }

            Divider()

            ScrollView {
                VStack(spacing: 8) {
            HStack(spacing: 8) {
                Text("Hạng")
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text("XP tối thiểu")
                    .frame(width: 86, alignment: .trailing)
                Text("XP tối đa")
                    .frame(width: 86, alignment: .trailing)
                Text("Điểm tối thiểu")
                    .frame(width: 86, alignment: .trailing)
                Text("Điểm tối đa")
                    .frame(width: 86, alignment: .trailing)
                Text("Màu")
                    .frame(width: 40, alignment: .center)
                Color.clear.frame(width: 24, height: 1)
            }
            .font(.caption.weight(.medium))
            .foregroundStyle(.secondary)

                    ForEach($draftPreset.tiers) { $tier in
                        HStack(spacing: 8) {
                            TextField("Tên hạng", text: $tier.title)
                                .textFieldStyle(.roundedBorder)
                                .frame(maxWidth: .infinity)
                                .onChange(of: tier.title) { _, _ in savedFeedback = false }

                            NumericDraftField(
                                placeholder: "0",
                                value: tier.minXP,
                                minValue: 0,
                                maxValue: Course.maxXPValue,
                                accessibilityLabel: "XP tối thiểu của \(tier.title)"
                            ) { val in
                                tier.minXP = val ?? 0
                                savedFeedback = false
                            }
                            .frame(width: 86)

                            NumericDraftField(
                                placeholder: "∞",
                                value: tier.maxXP,
                                minValue: 0,
                                maxValue: Course.maxXPValue,
                                accessibilityLabel: "XP tối đa của \(tier.title)"
                            ) { val in
                                tier.maxXP = val
                                savedFeedback = false
                            }
                            .frame(width: 86)

                            NumericDraftField(placeholder: "0", value: tier.minGrade, minValue: 0, maxValue: 10, accessibilityLabel: "Điểm tối thiểu của \(tier.title)") { val in
                                tier.minGrade = val ?? 0
                                savedFeedback = false
                            }
                            .frame(width: 86)

                            NumericDraftField(placeholder: "10", value: tier.maxGrade, minValue: 0, maxValue: 10, accessibilityLabel: "Điểm tối đa của \(tier.title)") { val in
                                tier.maxGrade = val ?? 10
                                savedFeedback = false
                            }
                            .frame(width: 86)

                            ColorPicker(
                                "",
                                selection: Binding(
                                    get: { Color(hex: tier.colorHex) },
                                    set: { newColor in
                                        tier.colorHex = newColor.toHexString()
                                        savedFeedback = false
                                    }
                                ),
                                supportsOpacity: false
                            )
                            .labelsHidden()
                            .accessibilityLabel("Màu của \(tier.title)")
                            .frame(width: 40)

                            Button(role: .destructive) {
                                draftPreset.tiers.removeAll { $0.id == tier.id }
                                savedFeedback = false
                            } label: {
                                Image(systemName: "trash")
                                    .foregroundStyle(draftPreset.tiers.count > 1 ? Color.secondary : Color.gray.opacity(0.35))
                            }
                            .buttonStyle(.plain)
                            .disabled(draftPreset.tiers.count <= 1)
                            .frame(width: 24)
                        }
                    }
                }
            }

            if let errorMessage {
                Text(errorMessage)
                    .font(.callout)
                    .foregroundStyle(.red)
            } else if savedFeedback {
                Text("Đã lưu Preset Gamify.")
                    .font(.callout)
                    .foregroundStyle(.green)
            }

            HStack {
                Button {
                    addNewTierSafely()
                } label: {
                    Label("Thêm hạng", systemImage: "plus")
                }

                Button("Khôi phục bảng gốc") {
                    draftPreset = .defaultPreset
                    errorMessage = nil
                    savedFeedback = false
                }

                Spacer()

                Button("Lưu Preset") {
                    if let error = store.updateGamifyPreset(draftPreset) {
                        errorMessage = error
                        savedFeedback = false
                    } else {
                        errorMessage = nil
                        savedFeedback = true
                        draftPreset = store.data.gamifyPreset
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(draftPreset == store.data.gamifyPreset)
            }
        }
        .padding(8)
    }

    private func addNewTierSafely() {
        var sorted = draftPreset.tiers.sorted { $0.minXP < $1.minXP }
        if var last = sorted.popLast() {
            let cappedMaxXP = last.maxXP ?? min(Course.maxXPValue - 1, last.minXP + 19)
            last.maxXP = cappedMaxXP
            sorted.append(last)

            let nextMin = min(Course.maxXPValue, cappedMaxXP + 1)
            let startGrade = min(10.0, last.maxGrade)
            sorted.append(
                GamifyTierConfig(
                    title: "Bậc mới",
                    minXP: nextMin,
                    maxXP: nil,
                    minGrade: startGrade,
                    maxGrade: 10.0,
                    colorHex: "#6366F1"
                )
            )
            draftPreset.tiers = sorted
        } else {
            draftPreset.tiers = [
                GamifyTierConfig(
                    title: "Bậc mới",
                    minXP: 1,
                    maxXP: nil,
                    minGrade: 0.1,
                    maxGrade: 10.0,
                    colorHex: "#6366F1"
                )
            ]
        }
        errorMessage = nil
        savedFeedback = false
    }
}

private struct OptionalIntField: View {
    let placeholder: String
    let value: Int?
    let onCommit: (Int?) -> Void

    @State private var draft: String = ""
    @FocusState private var isFocused: Bool

    var body: some View {
        TextField(placeholder, text: $draft)
            .textFieldStyle(.roundedBorder)
            .multilineTextAlignment(.trailing)
            .monospacedDigit()
            .focused($isFocused)
            .onAppear {
                draft = value.map(String.init) ?? ""
            }
            .onChange(of: value) { _, newValue in
                if !isFocused {
                    draft = newValue.map(String.init) ?? ""
                }
            }
            .onChange(of: draft) { _, newText in
                let trimmed = newText.trimmingCharacters(in: .whitespacesAndNewlines)
                if trimmed.isEmpty {
                    onCommit(nil)
                } else if let parsed = Int(trimmed) {
                    onCommit(max(0, parsed))
                }
            }
            .onChange(of: isFocused) { _, focused in
                if !focused {
                    let trimmed = draft.trimmingCharacters(in: .whitespacesAndNewlines)
                    if trimmed.isEmpty {
                        onCommit(nil)
                        draft = ""
                    } else if let parsed = Int(trimmed) {
                        let safe = max(0, parsed)
                        onCommit(safe)
                        draft = "\(safe)"
                    } else {
                        draft = value.map(String.init) ?? ""
                    }
                }
            }
    }
}
