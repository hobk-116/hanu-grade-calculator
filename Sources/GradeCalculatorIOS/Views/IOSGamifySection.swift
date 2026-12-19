import SwiftUI
import GradeCalculatorCore

struct IOSGamifySection: View {
    @Bindable var store: GradeStore
    let course: Course
    @Binding var isEditingGamify: Bool
    @Binding var gamifyBackup: Course?
    @Binding var newGamifyTitle: String
    @Binding var newGamifyXP: Double
    @Binding var xpFeedbackCount: Int
    let onDismissKeyboard: () -> Void

    var body: some View {
        let summary = store.gamifySummary(for: course)
        let quickSteps: [Double] = [-5, -1, 1, 2, 3, 5]
        let quickColumns = [
            GridItem(.flexible(), spacing: DesignTokens.spaceS),
            GridItem(.flexible(), spacing: DesignTokens.spaceS),
            GridItem(.flexible(), spacing: DesignTokens.spaceS)
        ]

        VStack(alignment: .leading, spacing: DesignTokens.spaceM) {
            HStack(spacing: DesignTokens.spaceS) {
                Text(store.L("Điểm EXP & Cộng dồn", "EXP & Bonus Items"))
                    .font(.headline)
                Spacer()
                Button {
                    store.setGamifyCompleted(courseID: course.id, isCompleted: !course.isGamifyCompleted)
                } label: {
                    Label(
                        course.isGamifyCompleted
                            ? store.L("Đã hoàn tất", "Completed")
                            : store.L("Hoàn tất", "Complete"),
                        systemImage: course.isGamifyCompleted ? "checkmark.circle.fill" : "checkmark.circle"
                    )
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .tint(course.isGamifyCompleted ? .green : .secondary)

                if isEditingGamify {
                    Button(store.L("Hủy", "Cancel")) {
                        if let gamifyBackup {
                            store.restoreCourseSnapshot(gamifyBackup)
                        }
                        onDismissKeyboard()
                        withAnimation(.easeOut(duration: 0.16)) {
                            gamifyBackup = nil
                            isEditingGamify = false
                        }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                    Button(store.L("Xong", "Done")) {
                        onDismissKeyboard()
                        withAnimation(.easeOut(duration: 0.16)) {
                            gamifyBackup = nil
                            isEditingGamify = false
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                } else {
                    Button(store.L("Chỉnh sửa", "Edit")) {
                        gamifyBackup = course
                        withAnimation(.easeOut(duration: 0.16)) {
                            isEditingGamify = true
                        }
                    }
                    .font(.subheadline.weight(.medium))
                }
            }

            VStack(alignment: .leading, spacing: DesignTokens.spaceSM) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(store.L("EXP trực tiếp", "Direct EXP"))
                            .font(.headline)
                        Text(store.L(
                            "Tổng: \(GradeFormatter.formatScore(course.totalXP, minFractionDigits: 0, maxFractionDigits: 1)) EXP",
                            "Total: \(GradeFormatter.formatScore(course.totalXP, minFractionDigits: 0, maxFractionDigits: 1)) EXP"
                        ))
                            .font(.caption.weight(.medium))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }

                    Spacer()

                    NumericDraftField(
                        placeholder: "0",
                        value: course.gamifyBaseXP,
                        minValue: 0,
                        maxValue: Course.maxXPValue,
                        accessibilityLabel: store.L("EXP trực tiếp", "Direct EXP")
                    ) { newXP in
                        store.setGamifyBaseXP(courseID: course.id, xp: newXP ?? 0)
                    }
                    .frame(width: 104)
                }

                LazyVGrid(columns: quickColumns, spacing: DesignTokens.spaceS) {
                    ForEach(quickSteps, id: \.self) { delta in
                        let absText = GradeFormatter.formatScore(abs(delta), minFractionDigits: 0, maxFractionDigits: 1)
                        let label = delta > 0 ? "+\(absText)" : "-\(absText)"
                        Button {
                            store.adjustGamifyBaseXP(courseID: course.id, delta: delta)
                            xpFeedbackCount += 1
                        } label: {
                            Text(label)
                                .font(.subheadline.weight(.semibold))
                                .monospacedDigit()
                                .frame(maxWidth: .infinity, minHeight: 40)
                        }
                        .buttonStyle(.bordered)
                        .disabled(delta < 0 ? course.gamifyBaseXP <= 0 : course.gamifyBaseXP >= Course.maxXPValue)
                    }
                }

                if let delta = course.lastGamifyXPDelta {
                    let sign = delta > 0 ? "+" : ""
                    let text = "\(sign)\(GradeFormatter.formatScore(delta, minFractionDigits: 0, maxFractionDigits: 1)) EXP"
                    Text(store.L("Cập nhật gần nhất: \(text)", "Latest update: \(text)"))
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(delta > 0 ? Color.green : Color.secondary)
                }
            }
            .padding(DesignTokens.spaceM)
            .background(Color(uiColor: .secondarySystemGroupedBackground))
            .clipShape(RoundedRectangle(cornerRadius: DesignTokens.radiusL))

            VStack(alignment: .leading, spacing: 10) {
                Text(store.L("Mục cộng dồn", "Bonus Items"))
                    .font(.headline)

                VStack(spacing: 10) {
                    HStack(spacing: DesignTokens.spaceS) {
                        TextField(store.L("Tên mục (Lab, Quiz)", "Item name (Lab, Quiz)"), text: $newGamifyTitle)
                            .textFieldStyle(.roundedBorder)

                        NumericDraftField(
                            placeholder: "0",
                            value: newGamifyXP,
                            minValue: 0,
                            maxValue: Course.maxXPValue,
                            accessibilityLabel: store.L("EXP mục mới", "New item EXP")
                        ) { xp in
                            newGamifyXP = xp ?? 0
                        }
                        .frame(width: 76)

                        Button(store.L("Thêm", "Add")) {
                            let clean = newGamifyTitle.trimmingCharacters(in: .whitespacesAndNewlines)
                            let title = clean.isEmpty ? store.L("Mục EXP #\(course.gamifyItems.count + 1)", "EXP Item #\(course.gamifyItems.count + 1)") : clean
                            store.addGamifyItem(courseID: course.id, title: title, xp: newGamifyXP)
                            newGamifyTitle = ""
                            newGamifyXP = 10
                            xpFeedbackCount += 1
                        }
                        .buttonStyle(.borderedProminent)
                    }

                    if !course.gamifyItems.isEmpty {
                        Divider()
                        ForEach(course.gamifyItems) { item in
                            HStack(spacing: DesignTokens.spaceS) {
                                TextField(
                                    store.L("Tên mục", "Item name"),
                                    text: Binding(
                                        get: { item.title },
                                        set: { store.updateGamifyItem(courseID: course.id, itemID: item.id, title: $0, xp: item.xp) }
                                    )
                                )
                                .textFieldStyle(.roundedBorder)

                                NumericDraftField(
                                    placeholder: "0",
                                    value: item.xp,
                                    minValue: 0,
                                    maxValue: Course.maxXPValue,
                                    accessibilityLabel: store.L("EXP của \(item.title)", "EXP for \(item.title)")
                                ) { newXP in
                                    store.updateGamifyItem(courseID: course.id, itemID: item.id, title: item.title, xp: newXP ?? 0)
                                }
                                .frame(width: 78)

                                Button(role: .destructive) {
                                    store.removeGamifyItem(courseID: course.id, itemID: item.id)
                                } label: {
                                    Image(systemName: "trash")
                                        .frame(minWidth: 44, minHeight: 44)
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(.bordered)
                                .accessibilityLabel(store.L("Xóa mục \(item.title)", "Delete item \(item.title)"))
                            }
                        }
                    }
                }
                .padding(14)
                .background(Color(uiColor: .secondarySystemGroupedBackground))
                .clipShape(RoundedRectangle(cornerRadius: DesignTokens.radiusL))
            }

            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text(store.L("Bảng quy đổi Rank", "Rank Conversion Table"))
                        .font(.headline)
                    Spacer()
                    Text(store.L(
                        "Qua môn: \(GradeFormatter.formatScore(store.data.gamifyPreset.passingXP, minFractionDigits: 0, maxFractionDigits: 1)) EXP",
                        "Pass: \(GradeFormatter.formatScore(store.data.gamifyPreset.passingXP, minFractionDigits: 0, maxFractionDigits: 1)) EXP"
                    ))
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }

                let tiers = store.data.gamifyPreset.tiers.sorted { $0.minXP < $1.minXP }
                VStack(spacing: 0) {
                    ForEach(Array(tiers.enumerated()), id: \.element.id) { index, tier in
                        let isCurrent = summary.tier?.id == tier.id
                        let color = Color(hex: tier.colorHex)
                        HStack(spacing: 10) {
                            Circle()
                                .fill(color)
                                .frame(width: 9, height: 9)
                            VStack(alignment: .leading, spacing: 1) {
                                HStack(spacing: 5) {
                                    Text(tier.localizedTitle(for: store.language))
                                        .font(.subheadline.weight(isCurrent ? .semibold : .regular))
                                    if isCurrent {
                                        Image(systemName: "checkmark.circle.fill")
                                            .font(.caption)
                                            .foregroundStyle(.green)
                                    }
                                }
                                Text("\(tier.xpRangeText) EXP")
                                    .font(.caption)
                                    .monospacedDigit()
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text(tier.gradeRangeText)
                                .font(.subheadline.weight(isCurrent ? .semibold : .regular))
                                .monospacedDigit()
                                .foregroundStyle(isCurrent ? .primary : .secondary)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .background(isCurrent ? color.opacity(0.12) : Color.clear)

                        if index < tiers.count - 1 {
                            Divider().padding(.leading, DesignTokens.spaceXL)
                        }
                    }
                }
                .background(Color(uiColor: .secondarySystemGroupedBackground))
                .clipShape(RoundedRectangle(cornerRadius: DesignTokens.radiusL))
            }
        }
    }
}
