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
                Text("Tổng XP bao gồm \(baseText) XP trực tiếp và \(itemsText) XP từ danh sách cộng dồn.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var xpDirectInputGroup: some View {
        HStack(alignment: .center, spacing: 10) {
            Text("XP trực tiếp")
                .font(.body.weight(.medium))

            NumericDraftField(
                placeholder: "0",
                value: course.gamifyBaseXP,
                minValue: 0,
                maxValue: Course.maxXPValue,
                alignment: .trailing,
                accessibilityLabel: "XP trực tiếp"
            ) { newXP in
                store.setGamifyBaseXP(courseID: course.id, xp: newXP ?? 0)
            }
            .frame(width: 96)
        }
    }

    private var quickXPButtonsGroup: some View {
        HStack(spacing: 6) {
            quickXPButton(delta: -5)
            quickXPButton(delta: -1)
            quickXPButton(delta: 0.5)
            quickXPButton(delta: 1)
            quickXPButton(delta: 5)
            quickXPButton(delta: 10)
        }
    }

    private var totalXPSummaryView: some View {
        VStack(alignment: .trailing, spacing: 2) {
            Text("Tổng XP: \(GradeFormatter.formatScore(course.totalXP, minFractionDigits: 0, maxFractionDigits: 1))")
                .font(.callout.weight(.semibold))
                .monospacedDigit()

            if let delta = course.lastGamifyXPDelta {
                let sign = delta > 0 ? "+" : ""
                let deltaText = "\(sign)\(GradeFormatter.formatScore(delta, minFractionDigits: 0, maxFractionDigits: 1)) XP"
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
        .accessibilityLabel("\(delta > 0 ? "Tăng" : "Giảm") \(absText) XP")
    }

    private func recentDeltaText(deltaText: String, date: Date?) -> String {
        guard let date else {
            return "Cập nhật gần nhất: \(deltaText)"
        }
        let formatter = RelativeDateTimeFormatter()
        formatter.locale = Locale(identifier: "vi_VN")
        formatter.unitsStyle = .short
        let relative = formatter.localizedString(for: date, relativeTo: Date())
        return "Gần nhất: \(deltaText) (\(relative))"
    }

    private var xpBreakdownSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .center, spacing: 10) {
                    Text("Mục cộng dồn")
                        .font(.body.weight(.medium))
                    addGamifyItemControls
                }

                VStack(alignment: .leading, spacing: 8) {
                    Text("Mục cộng dồn")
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
            TextField("Tên mục (Lab, Bonus...)", text: $newItemTitle)
                .textFieldStyle(.roundedBorder)

            NumericDraftField(
                placeholder: "0",
                value: newItemXP,
                minValue: 0,
                maxValue: Course.maxXPValue,
                alignment: .trailing,
                accessibilityLabel: "XP của mục mới"
            ) { xp in
                newItemXP = xp ?? 0
            }
            .frame(width: 78)
            Text("XP").foregroundStyle(.secondary)

            Button("Thêm") {
                let cleanTitle = newItemTitle.trimmingCharacters(in: .whitespacesAndNewlines)
                let finalTitle = cleanTitle.isEmpty ? "Mục XP #\(course.gamifyItems.count + 1)" : cleanTitle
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
                Text("Bảng quy đổi Rank")
                    .font(.body.weight(.medium))
                Spacer()
                Text("Mốc qua môn: \(GradeFormatter.formatScore(store.data.gamifyPreset.passingXP, minFractionDigits: 0, maxFractionDigits: 1)) XP")
                    .font(.callout)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }

            VStack(spacing: 0) {
                HStack(spacing: 12) {
                    Text("Hạng")
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Text("Min - Max XP")
                        .frame(width: 130, alignment: .leading)
                    Text("Điểm quy đổi")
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
                            Text(tier.title)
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
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .stroke(Color(nsColor: .separatorColor), lineWidth: 1)
            )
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
            TextField("Tên mục", text: Binding(get: { titleDraft }, set: {
                titleDraft = $0
                onChange($0, item.xp)
            }))
                .textFieldStyle(.roundedBorder)
                .focused($isTitleFocused)
                .onAppear { titleDraft = item.title }
                .onChange(of: item.title) { _, newValue in
                    if !isTitleFocused { titleDraft = newValue }
                }

            NumericDraftField(
                placeholder: "0",
                value: item.xp,
                minValue: 0,
                maxValue: Course.maxXPValue,
                alignment: .trailing,
                accessibilityLabel: "XP của \(item.title)"
            ) { newXP in
                onChange(titleDraft, newXP ?? 0)
            }
            .frame(width: 90)
            Text("XP").foregroundStyle(.secondary)

            Button(role: .destructive, action: onDelete) {
                Image(systemName: "trash")
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .frame(width: 24)
        }
    }
}
