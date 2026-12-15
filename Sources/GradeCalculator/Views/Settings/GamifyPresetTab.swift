import SwiftUI
import GradeCalculatorCore

struct GamifyPresetTab: View {
    @Bindable var store: GradeStore
    @Binding var draftPreset: GamifyPreset
    @State private var errorMessage: String?
    @State private var savedFeedback = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: DesignTokens.spaceSM) {
                Text(store.L("Ngưỡng XP qua môn (tự ẩn gợi ý khi đạt)", "Passing XP threshold (hides hints once reached)"))
                    .font(.body.weight(.medium))
                NumericDraftField(
                    placeholder: "50",
                    value: draftPreset.passingXP,
                    minValue: 0.1,
                    maxValue: Course.maxXPValue,
                    alignment: .trailing,
                    accessibilityLabel: store.L("Ngưỡng XP qua môn", "Passing XP threshold")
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
                VStack(spacing: DesignTokens.spaceS) {
                    HStack(spacing: DesignTokens.spaceS) {
                        Text(store.L("Hạng", "Rank"))
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Text(store.L("XP tối thiểu", "Min XP"))
                            .frame(width: 86, alignment: .trailing)
                        Text(store.L("XP tối đa", "Max XP"))
                            .frame(width: 86, alignment: .trailing)
                        Text(store.L("Điểm tối thiểu", "Min Grade"))
                            .frame(width: 86, alignment: .trailing)
                        Text(store.L("Điểm tối đa", "Max Grade"))
                            .frame(width: 86, alignment: .trailing)
                        Text(store.L("Màu", "Color"))
                            .frame(width: 40, alignment: .center)
                        Color.clear.frame(width: 24, height: 1)
                    }
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)

                    ForEach($draftPreset.tiers) { $tier in
                        let displayTitle = tier.localizedTitle(for: store.language)
                        HStack(spacing: DesignTokens.spaceS) {
                            TextField(store.L("Tên hạng", "Rank name"), text: $tier.title)
                                .textFieldStyle(.roundedBorder)
                                .frame(maxWidth: .infinity)
                                .onChange(of: tier.title) { _, _ in savedFeedback = false }

                            NumericDraftField(
                                placeholder: "0",
                                value: tier.minXP,
                                minValue: 0,
                                maxValue: Course.maxXPValue,
                                accessibilityLabel: store.L("XP tối thiểu của \(displayTitle)", "Min XP for \(displayTitle)")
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
                                accessibilityLabel: store.L("XP tối đa của \(displayTitle)", "Max XP for \(displayTitle)")
                            ) { val in
                                tier.maxXP = val
                                savedFeedback = false
                            }
                            .frame(width: 86)

                            NumericDraftField(
                                placeholder: "0",
                                value: tier.minGrade,
                                minValue: 0,
                                maxValue: 10,
                                accessibilityLabel: store.L("Điểm tối thiểu của \(displayTitle)", "Min grade for \(displayTitle)")
                            ) { val in
                                tier.minGrade = val ?? 0
                                savedFeedback = false
                            }
                            .frame(width: 86)

                            NumericDraftField(
                                placeholder: "10",
                                value: tier.maxGrade,
                                minValue: 0,
                                maxValue: 10,
                                accessibilityLabel: store.L("Điểm tối đa của \(displayTitle)", "Max grade for \(displayTitle)")
                            ) { val in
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
                            .accessibilityLabel(store.L("Màu của \(displayTitle)", "Color for \(displayTitle)"))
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
                            .accessibilityLabel(store.L("Xóa \(displayTitle)", "Delete \(displayTitle)"))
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
                Text(store.L("Đã lưu Preset Gamify.", "Gamify Preset saved."))
                    .font(.callout)
                    .foregroundStyle(.green)
            }

            HStack {
                Button {
                    draftPreset.appendNewTier()
                    errorMessage = nil
                    savedFeedback = false
                } label: {
                    Label(store.L("Thêm hạng", "Add Tier"), systemImage: "plus")
                }

                Button(store.L("Khôi phục bảng gốc", "Restore Defaults")) {
                    draftPreset = .defaultPreset
                    errorMessage = nil
                    savedFeedback = false
                }

                Spacer()

                Button(store.L("Hủy", "Cancel")) {
                    draftPreset = store.data.gamifyPreset
                    errorMessage = nil
                    savedFeedback = false
                }
                .disabled(draftPreset == store.data.gamifyPreset)

                Button(store.L("Lưu Preset", "Save Preset")) {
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
        .padding(DesignTokens.spaceS)
    }
}
