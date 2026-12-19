import SwiftUI
import GradeCalculatorCore

struct GamifyView: View {
    @Bindable var store: GradeStore
    let course: Course

    @State private var newItemTitle = ""
    @State private var newItemXP: Double = 10

    private var summary: GamifyGradeSummary {
        store.gamifySummary(for: course)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(spacing: 12) {
                Button {
                    store.setGamifyCompleted(courseID: course.id, isCompleted: !course.isGamifyCompleted)
                } label: {
                    Label(
                        course.isGamifyCompleted
                            ? store.L("Đã hoàn tất", "Completed")
                            : store.L("Đánh dấu hoàn tất", "Mark as Completed"),
                        systemImage: course.isGamifyCompleted ? "checkmark.circle.fill" : "checkmark.circle"
                    )
                }
                .buttonStyle(.bordered)
                .tint(course.isGamifyCompleted ? .green : .secondary)

                Text(course.isGamifyCompleted
                     ? store.L("Môn này đã được tính vào GPA tích lũy (vẫn sửa được EXP).", "Included in Cumulative GPA (EXP remains editable).")
                     : store.L("Đánh dấu hoàn tất khi môn học kết thúc để tính vào GPA tích lũy.", "Mark as completed when finished to include in Cumulative GPA."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            xpInputSection
            xpBreakdownSection
            Divider()
            rankReferenceTable
        }
    }

    private var xpInputSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .center, spacing: 12) {
                    xpDirectInputGroup
                    quickXPButtonsGroup
                    Spacer(minLength: 8)
                    totalXPSummaryView
                }

                VStack(alignment: .leading, spacing: 10) {
                    HStack(alignment: .center, spacing: 12) {
                        xpDirectInputGroup
                        Spacer(minLength: 8)
                        totalXPSummaryView
                    }
                    quickXPButtonsGroup
                }
            }

            if !course.gamifyItems.isEmpty {
                let itemsTotal = (course.gamifyItems.reduce(0.0) { $0 + $1.xp } * 10).rounded() / 10.0
                let baseText = GradeFormatter.formatScore(course.gamifyBaseXP, minFractionDigits: 0, maxFractionDigits: 1)
                let itemsText = GradeFormatter.formatScore(itemsTotal, minFractionDigits: 0, maxFractionDigits: 1)
                Text(store.L(
                    "Tổng EXP bao gồm \(baseText) EXP trực tiếp và \(itemsText) EXP từ danh sách cộng dồn.",
                    "Total EXP includes \(baseText) direct EXP and \(itemsText) EXP from the item list."
                ))
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var xpDirectInputGroup: some View {
        HStack(alignment: .center, spacing: 10) {
            Text(store.L("EXP trực tiếp", "Direct EXP"))
                .font(.body.weight(.medium))

            NumericDraftField(
                placeholder: "0",
                value: course.gamifyBaseXP,
                minValue: 0,
                maxValue: Course.maxXPValue,
                alignment: .trailing,
                accessibilityLabel: store.L("EXP trực tiếp", "Direct EXP")
            ) { newXP in
                store.setGamifyBaseXP(courseID: course.id, xp: newXP ?? 0)
            }
            .frame(width: 96)
        }
    }

    private var quickXPButtonsGroup: some View {
        HStack(spacing: 6) {
            ForEach([-5.0, -1.0, 1.0, 2.0, 3.0, 5.0], id: \.self) { delta in
                quickXPButton(delta: delta)
            }
        }
    }

    private var totalXPSummaryView: some View {
        VStack(alignment: .trailing, spacing: 2) {
            Text(store.L(
                "Tổng EXP: \(GradeFormatter.formatScore(course.totalXP, minFractionDigits: 0, maxFractionDigits: 1))",
                "Total EXP: \(GradeFormatter.formatScore(course.totalXP, minFractionDigits: 0, maxFractionDigits: 1))"
            ))
                .font(.callout.weight(.semibold))
                .monospacedDigit()

            if let delta = course.lastGamifyXPDelta {
                let sign = delta > 0 ? "+" : ""
                let deltaText = "\(sign)\(GradeFormatter.formatScore(delta, minFractionDigits: 0, maxFractionDigits: 1)) EXP"
                Text(recentDeltaText(deltaText: deltaText, date: course.lastGamifyXPUpdatedAt))
                    .font(.caption2)
                    .monospacedDigit()
                    .foregroundStyle(delta > 0 ? Color.green : Color.secondary)
            }
        }
    }

    private func quickXPButton(delta: Double) -> some View {
        let absText = GradeFormatter.formatScore(abs(delta), minFractionDigits: 0, maxFractionDigits: 1)
        let label = delta > 0 ? "+\(absText)" : "-\(absText)"
        return Button(label) {
            store.adjustGamifyBaseXP(courseID: course.id, delta: delta)
        }
        .buttonStyle(.bordered)
        .monospacedDigit()
        .disabled(delta < 0 ? course.gamifyBaseXP <= 0 : course.gamifyBaseXP >= Course.maxXPValue)
        .accessibilityLabel(store.L(
            "\(delta > 0 ? "Tăng" : "Giảm") \(absText) EXP",
            "\(delta > 0 ? "Increase" : "Decrease") \(absText) EXP"
        ))
    }

    private func recentDeltaText(deltaText: String, date: Date?) -> String {
        guard let date else {
            return store.L("Cập nhật gần nhất: \(deltaText)", "Latest update: \(deltaText)")
        }
        let formatter = RelativeDateTimeFormatter()
        formatter.locale = store.language.locale
        formatter.unitsStyle = .short
        let relative = formatter.localizedString(for: date, relativeTo: Date())
        return store.L("Gần nhất: \(deltaText) (\(relative))", "Latest: \(deltaText) (\(relative))")
    }

    private var xpBreakdownSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .center, spacing: 10) {
                    Text(store.L("Mục cộng dồn", "Bonus Items"))
                        .font(.body.weight(.medium))
                    addGamifyItemControls
                }

                VStack(alignment: .leading, spacing: 8) {
                    Text(store.L("Mục cộng dồn", "Bonus Items"))
                        .font(.body.weight(.medium))
                    addGamifyItemControls
                }
            }

            if !course.gamifyItems.isEmpty {
                ForEach(course.gamifyItems) { item in
                    GamifyItemRow(
                        item: item,
                        onChange: { title, xp in
                            store.updateGamifyItem(courseID: course.id, itemID: item.id, title: title, xp: xp)
                        },
                        onDelete: {
                            store.removeGamifyItem(courseID: course.id, itemID: item.id)
                        }
                    )
                }
            }
        }
    }

    private var addGamifyItemControls: some View {
        HStack(spacing: 8) {
            TextField(store.L("Tên mục (Lab, Bonus...)", "Item name (Lab, Bonus...)"), text: $newItemTitle)
                .textFieldStyle(.roundedBorder)

            NumericDraftField(
                placeholder: "0",
                value: newItemXP,
                minValue: 0,
                maxValue: Course.maxXPValue,
                alignment: .trailing,
                accessibilityLabel: store.L("EXP của mục mới", "New item EXP")
            ) { xp in
                newItemXP = xp ?? 0
            }
            .frame(width: 78)
            Text("EXP").foregroundStyle(.secondary)

            Button(store.L("Thêm", "Add")) {
                let cleanTitle = newItemTitle.trimmingCharacters(in: .whitespacesAndNewlines)
                let finalTitle = cleanTitle.isEmpty ? store.L("Mục EXP #\(course.gamifyItems.count + 1)", "EXP Item #\(course.gamifyItems.count + 1)") : cleanTitle
                store.addGamifyItem(courseID: course.id, title: finalTitle, xp: newItemXP)
                newItemTitle = ""
                newItemXP = 10
            }
            .buttonStyle(.bordered)
        }
    }

    private var rankReferenceTable: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(store.L("Bảng quy đổi Rank", "Rank Conversion Table"))
                    .font(.body.weight(.medium))
                Spacer()
                Text(store.L(
                    "Mốc qua môn: \(GradeFormatter.formatScore(store.data.gamifyPreset.passingXP, minFractionDigits: 0, maxFractionDigits: 1)) EXP",
                    "Passing EXP: \(GradeFormatter.formatScore(store.data.gamifyPreset.passingXP, minFractionDigits: 0, maxFractionDigits: 1)) EXP"
                ))
                    .font(.callout)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }

            VStack(spacing: 0) {
                HStack(spacing: 12) {
                    Text(store.L("Hạng", "Rank"))
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Text("Min - Max EXP")
                        .frame(width: 130, alignment: .leading)
                    Text(store.L("Điểm quy đổi", "Grade Range"))
                        .frame(width: 110, alignment: .trailing)
                }
                .font(.callout.weight(.medium))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)

                Divider()

                ForEach(store.data.gamifyPreset.tiers.sorted { $0.minXP < $1.minXP }) { tier in
                    let isCurrent = summary.tier?.id == tier.id
                    let color = Color(hex: tier.colorHex)

                    HStack(spacing: 12) {
                        HStack(spacing: 8) {
                            Circle()
                                .fill(color)
                                .frame(width: 8, height: 8)
                            Text(tier.localizedTitle(for: store.language))
                                .fontWeight(isCurrent ? .semibold : .regular)
                                .foregroundStyle(.primary)
                            if isCurrent {
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundStyle(.green)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)

                        Text(tier.xpRangeText)
                            .monospacedDigit()
                            .foregroundStyle(isCurrent ? .primary : .secondary)
                            .frame(width: 130, alignment: .leading)

                        Text(tier.gradeRangeText)
                            .monospacedDigit()
                            .foregroundStyle(isCurrent ? .primary : .secondary)
                            .frame(width: 110, alignment: .trailing)
                    }
                    .font(.body)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(isCurrent ? color.opacity(0.12) : Color.clear)

                    if tier.id != store.data.gamifyPreset.tiers.sorted(by: { $0.minXP < $1.minXP }).last?.id {
                        Divider()
                    }
                }
            }
            .background(Color(nsColor: .controlBackgroundColor).opacity(0.5))
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .overlay {
                RoundedRectangle(cornerRadius: 8)
                    .strokeBorder(Color(nsColor: .separatorColor), lineWidth: 1)
            }
        }
    }
}

private struct GamifyItemRow: View {
    let item: GamifyXPItem
    let onChange: (String, Double) -> Void
    let onDelete: () -> Void

    @State private var titleDraft: String = ""
    @FocusState private var isTitleFocused: Bool

    var body: some View {
        HStack(spacing: 10) {
            TextField(AppLocalization.pick("Tên mục", "Item name"), text: $titleDraft)
                .textFieldStyle(.roundedBorder)
                .focused($isTitleFocused)
                .onAppear { titleDraft = item.title }
                .onChange(of: titleDraft) { _, newValue in
                    if isTitleFocused { onChange(newValue, item.xp) }
                }
                .onChange(of: item.title) { _, newValue in
                    if !isTitleFocused { titleDraft = newValue }
                }

            NumericDraftField(
                placeholder: "0",
                value: item.xp,
                minValue: 0,
                maxValue: Course.maxXPValue,
                alignment: .trailing,
                accessibilityLabel: AppLocalization.pick("EXP của \(item.title)", "EXP for \(item.title)")
            ) { newXP in
                onChange(titleDraft, newXP ?? 0)
            }
            .frame(width: 90)
            Text("EXP").foregroundStyle(.secondary)

            Button(role: .destructive, action: onDelete) {
                Image(systemName: "trash")
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(AppLocalization.pick("Xóa \(item.title)", "Delete \(item.title)"))
            .frame(width: 24)
        }
    }
}
