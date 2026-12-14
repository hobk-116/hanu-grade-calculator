import SwiftUI
import UniformTypeIdentifiers
import GradeCalculatorCore

struct WeightedComponentsView: View {
    @Bindable var store: GradeStore
    let course: Course
    @Binding var isEditing: Bool

    @State private var dropTargetComponentID: UUID?
    @State private var isDroppingAtEnd = false
    @State private var fieldErrors: [String: String] = [:]
    @FocusState private var focusedScoreComponentID: UUID?

    private var activeValidationError: String? {
        fieldErrors.values.first
    }

    private var summary: WeightedGradeSummary {
        store.weightedSummary(for: course)
    }

    var body: some View {
        if isEditing {
            editingLayout
        } else {
            compactEntryLayout
        }
    }

    // MARK: - Chế độ ghi điểm gọn sạch

    private var compactEntryLayout: some View {
        VStack(alignment: .leading, spacing: DesignTokens.spaceS) {
            if !summary.isWeightComplete {
                HStack(spacing: DesignTokens.spaceS) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                    Text(weightMismatchText)
                        .font(.callout)
                        .foregroundStyle(.orange)
                    Spacer()
                    Button("Chỉnh trọng số") {
                        withAnimation(.easeOut(duration: 0.16)) {
                            isEditing = true
                        }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(Color.orange.opacity(0.08))
                .clipShape(RoundedRectangle(cornerRadius: DesignTokens.radiusM))
            }

            VStack(spacing: 0) {
                HStack(spacing: 12) {
                    Text("Đầu điểm")
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Text("Tỷ lệ")
                        .frame(width: 72, alignment: .trailing)
                    Text("Điểm (0-10)")
                        .frame(width: 96, alignment: .trailing)
                }
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)

                Divider()

                ForEach(course.components) { component in
                    HStack(spacing: 12) {
                        Text(component.name.isEmpty ? "Đầu điểm" : component.name)
                            .font(.body)
                            .frame(maxWidth: .infinity, alignment: .leading)

                        Text(formattedWeightLabel(for: component))
                            .font(.callout)
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                            .frame(width: 72, alignment: .trailing)

                        NumericDraftField(
                            placeholder: "Chưa có",
                            value: component.score,
                            minValue: 0,
                            maxValue: 10,
                            accessibilityLabel: "Điểm của \(component.name)",
                            rangeErrorMessage: { _ in
                                "Điểm của \"\(component.name)\" phải từ 0 đến 10."
                            },
                            onValidationChange: { error in
                                updateFieldError(key: "score-\(component.id)", error: error)
                            }
                        ) { newScore in
                            store.updateComponentScore(courseID: course.id, componentID: component.id, score: newScore)
                        }
                        .frame(width: 96)
                        .focused($focusedScoreComponentID, equals: component.id)
                        .onSubmit {
                            advanceFocus(after: component.id)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)

                    if component.id != course.components.last?.id {
                        Divider()
                            .padding(.leading, 16)
                    }
                }
            }
            .background(Color.primary.opacity(0.03))
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .stroke(Color(nsColor: .separatorColor).opacity(0.7), lineWidth: 1)
            )

            if let error = activeValidationError {
                validationErrorBanner(error)
            }
        }
    }

    // MARK: - Chế độ chỉnh cấu trúc đầu điểm

    private var editingLayout: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                Color.clear
                    .frame(width: 20, height: 1)
                Text("Đầu điểm")
                    .font(.callout.weight(.medium))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text("Trọng số (%)")
                    .font(.callout.weight(.medium))
                    .foregroundStyle(.secondary)
                    .frame(width: 88, alignment: .trailing)
                Text("Điểm (0-10)")
                    .font(.callout.weight(.medium))
                    .foregroundStyle(.secondary)
                    .frame(width: 88, alignment: .trailing)
                Color.clear
                    .frame(width: 28, height: 1)
            }
            .padding(.horizontal, 8)

            VStack(spacing: 0) {
                ForEach(course.components) { component in
                    let index = course.components.firstIndex(where: { $0.id == component.id }) ?? 0
                    ComponentRow(
                        component: component,
                        canDelete: course.components.count > 1,
                        isDropTarget: dropTargetComponentID == component.id,
                        onNameChange: { newName in
                            store.updateComponentName(courseID: course.id, componentID: component.id, name: newName)
                        },
                        onWeightChange: { newWeight in
                            store.updateComponentWeight(courseID: course.id, componentID: component.id, weightPercent: newWeight)
                        },
                        onScoreChange: { newScore in
                            store.updateComponentScore(courseID: course.id, componentID: component.id, score: newScore)
                        },
                        onValidationChange: { key, error in
                            updateFieldError(key: key, error: error)
                        },
                        onDelete: {
                            updateFieldError(key: "weight-\(component.id)", error: nil)
                            updateFieldError(key: "score-\(component.id)", error: nil)
                            store.removeComponent(courseID: course.id, componentID: component.id)
                        }
                    )
                    .contextMenu {
                        Button("Di chuyển lên") { move(component, to: index - 1) }.disabled(index == 0)
                        Button("Di chuyển xuống") { move(component, to: index + 1) }.disabled(index == course.components.count - 1)
                    }
                    .accessibilityAction(named: "Di chuyển lên") { if index > 0 { move(component, to: index - 1) } }
                    .accessibilityAction(named: "Di chuyển xuống") { if index < course.components.count - 1 { move(component, to: index + 1) } }
                    .dropDestination(for: String.self) { items, _ in
                        dropTargetComponentID = nil
                        guard let raw = items.first,
                              let sourceID = UUID(uuidString: raw),
                              sourceID != component.id else {
                            return false
                        }
                        var moved = false
                        withAnimation(.easeOut(duration: 0.16)) {
                            moved = store.moveComponent(courseID: course.id, from: sourceID, to: component.id)
                        }
                        return moved
                    } isTargeted: { targeted in
                        dropTargetComponentID = targeted ? component.id : (dropTargetComponentID == component.id ? nil : dropTargetComponentID)
                    }
                    Divider()
                }

                Rectangle()
                    .fill(Color.clear)
                    .frame(height: 24)
                    .overlay(alignment: .top) {
                        if isDroppingAtEnd { Rectangle().fill(Color.accentColor).frame(height: 2) }
                    }
                    .contentShape(Rectangle())
                    .dropDestination(for: String.self) { items, _ in
                        isDroppingAtEnd = false
                        guard let raw = items.first,
                              let sourceID = UUID(uuidString: raw) else {
                            return false
                        }
                        var moved = false
                        withAnimation(.easeOut(duration: 0.16)) {
                            moved = store.moveComponentToEnd(courseID: course.id, from: sourceID)
                        }
                        return moved
                    } isTargeted: { targeted in
                        isDroppingAtEnd = targeted
                    }
            }

            ViewThatFits(in: .horizontal) {
                HStack { addButton; Spacer(); weightStatusView }
                VStack(alignment: .leading, spacing: 8) { addButton; weightStatusView }
            }
            .padding(.top, 4)

            if let error = activeValidationError {
                validationErrorBanner(error)
            }
        }
    }

    private func updateFieldError(key: String, error: String?) {
        if let error {
            fieldErrors[key] = error
        } else {
            fieldErrors.removeValue(forKey: key)
        }
    }

    private func validationErrorBanner(_ message: String) -> some View {
        HStack(spacing: DesignTokens.spaceS) {
            Image(systemName: "exclamationmark.circle.fill")
                .foregroundStyle(.red)
            Text(message)
                .font(.callout)
                .foregroundStyle(.red)
        }
        .padding(.top, 4)
    }

    private func formattedWeightLabel(for component: GradeComponent) -> String {
        if let weight = component.weightPercent {
            return "\(StandardPreset.formatWeight(weight))%"
        }
        return "--%"
    }

    private var weightMismatchText: String {
        let total = summary.totalWeight
        let diff = 100.0 - total
        if diff > 0 {
            return "Tổng trọng số hiện tại là \(GradeFormatter.formatScore(total))% (còn thiếu \(GradeFormatter.formatScore(diff))%)"
        }
        return "Tổng trọng số hiện tại là \(GradeFormatter.formatScore(total))% (vượt \(GradeFormatter.formatScore(abs(diff)))%)"
    }

    private var addButton: some View {
        Button {
            withAnimation(.easeOut(duration: 0.16)) {
                store.addComponent(toCourseID: course.id)
            }
        } label: {
            Label("Thêm đầu điểm", systemImage: "plus")
        }
        .buttonStyle(.bordered)
    }

    private func move(_ component: GradeComponent, to index: Int) {
        guard course.components.indices.contains(index) else { return }
        store.moveComponent(courseID: course.id, from: component.id, to: course.components[index].id)
    }

    private func advanceFocus(after componentID: UUID) {
        guard let idx = course.components.firstIndex(where: { $0.id == componentID }) else { return }
        let nextIndex = idx + 1
        if nextIndex < course.components.count {
            focusedScoreComponentID = course.components[nextIndex].id
        } else {
            focusedScoreComponentID = nil
        }
    }

    @ViewBuilder
    private var weightStatusView: some View {
        let total = summary.totalWeight
        let diff = 100.0 - total
        if summary.isWeightComplete {
            HStack(spacing: 6) {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(.green)
                    .font(.callout)
                Text("Tổng 100%")
                    .font(.callout)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
        } else {
            let statusText: String = diff > 0
                ? "Tổng \(GradeFormatter.formatScore(total))% (thiếu \(GradeFormatter.formatScore(diff))%)"
                : "Tổng \(GradeFormatter.formatScore(total))% (vượt \(GradeFormatter.formatScore(abs(diff)))%)"
            HStack(spacing: 6) {
                Image(systemName: "exclamationmark.circle.fill")
                    .foregroundStyle(.orange)
                    .font(.callout)
                Text(statusText)
                    .font(.callout)
                    .monospacedDigit()
                    .foregroundStyle(.orange)
            }
        }
    }
}

private struct ComponentRow: View {
    let component: GradeComponent
    let canDelete: Bool
    let isDropTarget: Bool
    let onNameChange: (String) -> Void
    let onWeightChange: (Double?) -> Void
    let onScoreChange: (Double?) -> Void
    let onValidationChange: (String, String?) -> Void
    let onDelete: () -> Void

    @State private var nameDraft: String = ""
    @FocusState private var isNameFocused: Bool

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "line.3.horizontal")
                .font(.body)
                .foregroundStyle(.secondary)
                .frame(width: 20, height: 24)
                .contentShape(Rectangle())
                .help("Kéo để đổi thứ tự")
                .draggable(component.id.uuidString) {
                    Text(component.name.isEmpty ? "Đầu điểm" : component.name)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(Color(nsColor: .controlBackgroundColor))
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                }

            TextField("Tên đầu điểm", text: Binding(get: { nameDraft }, set: {
                nameDraft = $0
                onNameChange($0)
            }))
                .textFieldStyle(.roundedBorder)
                .focused($isNameFocused)
                .onAppear {
                    nameDraft = component.name
                }
                .onChange(of: component.name) { _, newValue in
                    if !isNameFocused {
                        nameDraft = newValue
                    }
                }

            NumericDraftField(
                placeholder: component.weightPlaceholder ?? "0",
                value: component.weightPercent,
                minValue: 0,
                maxValue: 100,
                accessibilityLabel: "Trọng số của \(component.name)",
                rangeErrorMessage: { _ in
                    "Trọng số của \"\(component.name)\" phải từ 0% đến 100%."
                },
                onValidationChange: { error in
                    onValidationChange("weight-\(component.id)", error)
                }
            ) { newWeight in
                onWeightChange(newWeight)
            }
            .frame(width: 88)

            NumericDraftField(
                placeholder: "Chưa có",
                value: component.score,
                minValue: 0,
                maxValue: 10,
                accessibilityLabel: "Điểm của \(component.name)",
                rangeErrorMessage: { _ in
                    "Điểm của \"\(component.name)\" phải từ 0 đến 10."
                },
                onValidationChange: { error in
                    onValidationChange("score-\(component.id)", error)
                }
            ) { newScore in
                onScoreChange(newScore)
            }
            .frame(width: 88)

            Button(role: .destructive, action: onDelete) {
                Image(systemName: "trash")
                    .foregroundStyle(canDelete ? Color.secondary : Color.gray.opacity(0.35))
            }
            .buttonStyle(.plain)
            .disabled(!canDelete)
            .frame(width: 28, height: 24)
            .help("Xóa đầu điểm")
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .overlay(alignment: .top) {
            if isDropTarget { Rectangle().fill(Color.accentColor).frame(height: 2) }
        }
    }
}
