import SwiftUI
import UniformTypeIdentifiers
import GradeCalculatorCore

struct IOSWeightedComponentsSection: View {
    @Bindable var store: GradeStore
    let course: Course
    @Binding var isEditingComponents: Bool
    @Binding var editingBackup: Course?
    @Binding var draggingComponentID: UUID?
    @Binding var fieldErrors: [String: String]
    let onUpdateFieldError: (String, String?) -> Void
    let onDismissKeyboard: () -> Void

    var body: some View {
        let summary = store.weightedSummary(for: course)
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Text(store.L("Điểm thành phần", "Grade Components"))
                    .font(.headline)
                Spacer()
                if isEditingComponents {
                    Button(store.L("Hủy", "Cancel")) {
                        if let editingBackup {
                            store.restoreCourseSnapshot(editingBackup)
                        }
                        fieldErrors.removeAll()
                        withAnimation(.easeOut(duration: 0.16)) {
                            editingBackup = nil
                            isEditingComponents = false
                        }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                    Button(store.L("Xong", "Done")) {
                        onDismissKeyboard()
                        withAnimation(.easeOut(duration: 0.16)) {
                            editingBackup = nil
                            isEditingComponents = false
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                } else {
                    Button(store.L("Chỉnh đầu điểm", "Edit Components")) {
                        editingBackup = course
                        withAnimation(.easeOut(duration: 0.16)) {
                            isEditingComponents = true
                        }
                    }
                    .font(.subheadline.weight(.medium))
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
            }

            if !summary.isWeightComplete {
                let diff = 100.0 - summary.totalWeight
                let text = diff > 0
                    ? store.L(
                        "Tổng trọng số là \(GradeFormatter.formatScore(summary.totalWeight))% (thiếu \(GradeFormatter.formatScore(diff))%).",
                        "Total weight is \(GradeFormatter.formatScore(summary.totalWeight))% (\(GradeFormatter.formatScore(diff))% remaining)."
                    )
                    : store.L(
                        "Tổng trọng số là \(GradeFormatter.formatScore(summary.totalWeight))% (vượt \(GradeFormatter.formatScore(abs(diff)))%).",
                        "Total weight is \(GradeFormatter.formatScore(summary.totalWeight))% (\(GradeFormatter.formatScore(abs(diff)))% over)."
                    )
                HStack(spacing: DesignTokens.spaceS) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                    Text(text)
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
                .padding(DesignTokens.spaceSM)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.orange.opacity(0.1))
                .clipShape(RoundedRectangle(cornerRadius: DesignTokens.radiusM))
            }

            VStack(spacing: 0) {
                ForEach(Array(course.components.enumerated()), id: \.element.id) { index, component in
                    if isEditingComponents {
                        editableComponentRow(component)
                            .onDrag {
                                draggingComponentID = component.id
                                return NSItemProvider(object: component.id.uuidString as NSString)
                            }
                            .onDrop(
                                of: [.text],
                                delegate: IOSComponentDropDelegate(
                                    targetID: component.id,
                                    draggingID: $draggingComponentID,
                                    onMove: { sourceID, targetID in
                                        store.moveComponent(courseID: course.id, from: sourceID, to: targetID)
                                    }
                                )
                            )
                    } else {
                        compactComponentRow(component)
                    }

                    if index < course.components.count - 1 {
                        Divider()
                            .padding(.leading, 14)
                    }
                }
            }
            .background(Color(uiColor: .secondarySystemGroupedBackground))
            .clipShape(RoundedRectangle(cornerRadius: DesignTokens.radiusL))

            if isEditingComponents {
                Button {
                    withAnimation(.easeOut(duration: 0.16)) {
                        store.addComponent(toCourseID: course.id)
                    }
                } label: {
                    Label(store.L("Thêm đầu điểm", "Add Component"), systemImage: "plus")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .controlSize(.regular)
            }

            if let error = fieldErrors.values.first {
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.circle.fill")
                        .foregroundStyle(.red)
                    Text(error)
                        .font(.caption)
                        .foregroundStyle(.red)
                }
            }
        }
    }

    private func compactComponentRow(_ component: GradeComponent) -> some View {
        HStack(spacing: DesignTokens.spaceSM) {
            VStack(alignment: .leading, spacing: 2) {
                Text(component.name.isEmpty ? store.L("Đầu điểm", "Component") : component.name)
                    .font(.body)
                Text(component.weightPercent.map { "\(StandardPreset.formatWeight($0))%" } ?? "--%")
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: DesignTokens.spaceS)

            NumericDraftField(
                placeholder: "0 - 10",
                value: component.score,
                minValue: 0,
                maxValue: 10,
                accessibilityLabel: store.L("Điểm của \(component.name)", "Score for \(component.name)"),
                rangeErrorMessage: { _ in
                    store.L("Điểm của \"\(component.name)\" phải từ 0 đến 10.", "Score for \"\(component.name)\" must be from 0 to 10.")
                },
                onValidationChange: { error in
                    onUpdateFieldError("score-\(component.id)", error)
                }
            ) { newScore in
                store.updateComponentScore(courseID: course.id, componentID: component.id, score: newScore)
            }
            .frame(width: 96)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .frame(minHeight: 54)
    }

    private func editableComponentRow(_ component: GradeComponent) -> some View {
        VStack(alignment: .leading, spacing: DesignTokens.spaceS) {
            HStack(spacing: DesignTokens.spaceS) {
                Image(systemName: "line.3.horizontal")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.tertiary)
                    .frame(width: 24, height: 32)
                    .contentShape(Rectangle())

                TextField(
                    store.L("Tên đầu điểm", "Component name"),
                    text: Binding(
                        get: { component.name },
                        set: { store.updateComponentName(courseID: course.id, componentID: component.id, name: $0) }
                    )
                )
                .textFieldStyle(.roundedBorder)

                Button(role: .destructive) {
                    onUpdateFieldError("weight-\(component.id)", nil)
                    onUpdateFieldError("score-\(component.id)", nil)
                    store.removeComponent(courseID: course.id, componentID: component.id)
                } label: {
                    Image(systemName: "trash")
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.bordered)
                .disabled(course.components.count <= 1)
                .accessibilityLabel(store.L("Xóa đầu điểm \(component.name)", "Delete component \(component.name)"))
            }

            HStack(spacing: DesignTokens.spaceSM) {
                HStack(spacing: 6) {
                    Text(store.L("Tỷ lệ %", "Weight %"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    NumericDraftField(
                        placeholder: component.weightPlaceholder ?? "0",
                        value: component.weightPercent,
                        minValue: 0,
                        maxValue: 100,
                        accessibilityLabel: store.L("Trọng số của \(component.name)", "Weight for \(component.name)"),
                        rangeErrorMessage: { _ in
                            store.L("Trọng số của \"\(component.name)\" phải từ 0% đến 100%.", "Weight for \"\(component.name)\" must be from 0% to 100%.")
                        },
                        onValidationChange: { error in
                            onUpdateFieldError("weight-\(component.id)", error)
                        }
                    ) { newWeight in
                        store.updateComponentWeight(courseID: course.id, componentID: component.id, weightPercent: newWeight)
                    }
                    .frame(width: 78)
                }

                Spacer()

                HStack(spacing: 6) {
                    Text(store.L("Điểm", "Score"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    NumericDraftField(
                        placeholder: "0 - 10",
                        value: component.score,
                        minValue: 0,
                        maxValue: 10,
                        accessibilityLabel: store.L("Điểm của \(component.name)", "Score for \(component.name)"),
                        rangeErrorMessage: { _ in
                            store.L("Điểm của \"\(component.name)\" phải từ 0 đến 10.", "Score for \"\(component.name)\" must be from 0 to 10.")
                        },
                        onValidationChange: { error in
                            onUpdateFieldError("score-\(component.id)", error)
                        }
                    ) { newScore in
                        store.updateComponentScore(courseID: course.id, componentID: component.id, score: newScore)
                    }
                    .frame(width: 78)
                }
            }
        }
        .padding(14)
    }
}

private struct IOSComponentDropDelegate: DropDelegate {
    let targetID: UUID
    @Binding var draggingID: UUID?
    let onMove: (UUID, UUID) -> Void

    func dropEntered(info: DropInfo) {
        guard let sourceID = draggingID, sourceID != targetID else { return }
        withAnimation(.easeOut(duration: 0.16)) {
            onMove(sourceID, targetID)
        }
    }

    func performDrop(info: DropInfo) -> Bool {
        draggingID = nil
        return true
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        DropProposal(operation: .move)
    }
}
