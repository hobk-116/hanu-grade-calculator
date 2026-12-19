import SwiftUI
import GradeCalculatorCore

struct StandardPresetTab: View {
    @Bindable var store: GradeStore
    @Binding var draftPreset: StandardPreset
    @Binding var invalidFields: Set<String>
    @State private var fieldGeneration = UUID()
    @State private var errorMessage: String?
    @State private var savedFeedback = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(store.L("Chọn đầu điểm cho chế độ Mặc định và lớp Custom mới.", "Configure components for Default mode and new Custom courses."))
                .font(.callout)
                .foregroundStyle(.secondary)

            HStack(spacing: DesignTokens.spaceSM) {
                Text(store.L("Điểm qua môn", "Passing score"))
                    .font(.body.weight(.medium))
                NumericDraftField(
                    placeholder: "5",
                    value: draftPreset.passingScore,
                    minValue: 0.1,
                    maxValue: 10,
                    accessibilityLabel: store.L("Điểm qua môn", "Passing score"),
                    keepInvalidDraft: true,
                    isRequired: true,
                    onValidationChange: { error in
                        if error == nil { invalidFields.remove("passingScore") } else { invalidFields.insert("passingScore") }
                    }
                ) { newValue in
                    if let newValue {
                        draftPreset.passingScore = newValue
                        savedFeedback = false
                    }
                }
                .frame(width: 72)

                Text(store.L("Điểm đạt A", "Grade A target"))
                    .font(.body.weight(.medium))
                    .padding(.leading, DesignTokens.spaceS)
                NumericDraftField(
                    placeholder: "8.5",
                    value: draftPreset.gradeATargetScore,
                    minValue: 0.1,
                    maxValue: 10,
                    accessibilityLabel: store.L("Điểm đạt A", "Grade A target"),
                    keepInvalidDraft: true,
                    isRequired: true,
                    onValidationChange: { error in
                        if error == nil { invalidFields.remove("gradeATargetScore") } else { invalidFields.insert("gradeATargetScore") }
                    }
                ) { newValue in
                    if let newValue {
                        draftPreset.gradeATargetScore = newValue
                        savedFeedback = false
                    }
                }
                .frame(width: 72)

                Spacer()
                Text(store.L("Tổng: \(GradeFormatter.formatScore(draftPreset.totalWeight))%", "Total: \(GradeFormatter.formatScore(draftPreset.totalWeight))%"))
                    .font(.callout.weight(.medium))
                    .monospacedDigit()
                    .foregroundStyle(abs(draftPreset.totalWeight - 100.0) < 0.001 ? Color.green : Color.orange)
            }

            Divider()

            ScrollView {
                VStack(spacing: DesignTokens.spaceS) {
                    ForEach($draftPreset.components) { $item in
                        let idx = draftPreset.components.firstIndex(where: { $0.id == item.id })
                        let count = draftPreset.components.count
                        HStack(spacing: DesignTokens.spaceS) {
                            HStack(spacing: 2) {
                                Button {
                                    if let idx, idx > 0 {
                                        draftPreset.components.swapAt(idx, idx - 1)
                                        savedFeedback = false
                                    }
                                } label: {
                                    Image(systemName: "chevron.up")
                                        .font(.caption.weight(.semibold))
                                        .frame(width: 20, height: 22)
                                }
                                .buttonStyle(.plain)
                                .foregroundStyle((idx ?? 0) > 0 ? Color.secondary : Color.gray.opacity(0.35))
                                .disabled((idx ?? 0) <= 0)
                                .help(store.L("Đưa lên trên", "Move up"))
                                .accessibilityLabel(store.L("Đưa \(item.name) lên trên", "Move \(item.name) up"))

                                Button {
                                    if let idx, idx < count - 1 {
                                        draftPreset.components.swapAt(idx, idx + 1)
                                        savedFeedback = false
                                    }
                                } label: {
                                    Image(systemName: "chevron.down")
                                        .font(.caption.weight(.semibold))
                                        .frame(width: 20, height: 22)
                                }
                                .buttonStyle(.plain)
                                .foregroundStyle((idx ?? count) < count - 1 ? Color.secondary : Color.gray.opacity(0.35))
                                .disabled((idx ?? count) >= count - 1)
                                .help(store.L("Đưa xuống dưới", "Move down"))
                                .accessibilityLabel(store.L("Đưa \(item.name) xuống dưới", "Move \(item.name) down"))
                            }

                            TextField(store.L("Tên đầu điểm", "Component name"), text: $item.name)
                                .textFieldStyle(.roundedBorder)
                                .onChange(of: item.name) { _, _ in savedFeedback = false }

                            NumericDraftField(
                                placeholder: "0",
                                value: item.weightPercent,
                                minValue: 0,
                                maxValue: 100,
                                accessibilityLabel: store.L("Tỷ lệ \(item.name)", "Weight for \(item.name)"),
                                keepInvalidDraft: true,
                                onValidationChange: { error in
                                    if error == nil { invalidFields.remove("item-\(item.id)-weight") } else { invalidFields.insert("item-\(item.id)-weight") }
                                }
                            ) { newWeight in
                                item.weightPercent = newWeight ?? 0
                                savedFeedback = false
                            }
                            .frame(width: 100)

                            Text("%")
                                .foregroundStyle(.secondary)

                            Button(role: .destructive) {
                                invalidFields = invalidFields.filter { !$0.hasPrefix("item-\(item.id)-") }
                                draftPreset.components.removeAll { $0.id == item.id }
                                savedFeedback = false
                            } label: {
                                Image(systemName: "trash")
                                    .foregroundStyle(draftPreset.components.count > 1 ? Color.secondary : Color.gray.opacity(0.35))
                            }
                            .buttonStyle(.plain)
                            .disabled(draftPreset.components.count <= 1)
                            .accessibilityLabel(store.L("Xóa \(item.name)", "Delete \(item.name)"))
                        }
                    }
                }
            }

            if let errorMessage {
                Text(errorMessage)
                    .font(.callout)
                    .foregroundStyle(.red)
            } else if savedFeedback {
                Text(store.L("Đã lưu Preset Mặc định.", "Default Preset saved."))
                    .font(.callout)
                    .foregroundStyle(.green)
            }

            HStack {
                Button {
                    draftPreset.components.append(PresetComponentTemplate(name: store.L("Đầu điểm mới", "New Component"), weightPercent: 0))
                    savedFeedback = false
                } label: {
                    Label(store.L("Thêm đầu điểm", "Add Component"), systemImage: "plus")
                }

                Button(store.L("Khôi phục gốc (10 / 30 / 60)", "Restore Defaults (10 / 30 / 60)")) {
                    draftPreset = .defaultPreset
                    invalidFields.removeAll()
                    fieldGeneration = UUID()
                    errorMessage = nil
                    savedFeedback = false
                }

                Spacer()

                Button(store.L("Hủy", "Cancel")) {
                    draftPreset = store.data.standardPreset
                    invalidFields.removeAll()
                    fieldGeneration = UUID()
                    errorMessage = nil
                    savedFeedback = false
                }
                .disabled(draftPreset == store.data.standardPreset && invalidFields.isEmpty)

                Button(store.L("Lưu Preset", "Save Preset")) {
                    if let error = store.updateStandardPreset(draftPreset) {
                        errorMessage = error
                        savedFeedback = false
                    } else {
                        errorMessage = nil
                        savedFeedback = true
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(draftPreset == store.data.standardPreset || !invalidFields.isEmpty)
            }
        }
        .padding(DesignTokens.spaceS)
        .id(fieldGeneration)
    }
}
