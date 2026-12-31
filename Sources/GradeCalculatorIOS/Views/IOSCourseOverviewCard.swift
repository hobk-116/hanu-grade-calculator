import SwiftUI
import GradeCalculatorCore
import GradeCalculatorSymbols

struct IOSCourseOverviewCard: View {
    let store: GradeStore
    let course: Course
    let onOpen: () -> Void
    let onEdit: () -> Void
    let onDuplicate: () -> Void
    let onDelete: () -> Void

    var body: some View {
        Button(action: onOpen) {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: DesignTokens.spaceS) {
                VStack(alignment: .leading, spacing: 2) {
                    (Text(AppSymbols.inlineImage(named: course.resolvedSymbolName))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color.accentColor)
                    + Text(" ")
                    + Text(course.name))
                        .font(.headline)
                        .foregroundStyle(.primary)
                        .multilineTextAlignment(.leading)
                        .lineLimit(2)

                    if let meta = metaLine {
                        Text(meta)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                Spacer(minLength: 6)

                if course.mode == .gamify {
                    Image(systemName: "gamecontroller.fill")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, DesignTokens.spaceS)
                        .padding(.vertical, 4)
                        .background(Color(uiColor: .tertiarySystemFill))
                        .clipShape(Capsule())
                        .accessibilityLabel(course.mode.displayName(for: store.language))
                }
            }

            scoreRow
                .frame(minHeight: 42, alignment: .center)

            Divider()

            statusLine
                .frame(minHeight: 28, alignment: .center)

            if course.hasAttendanceTracking && !store.isCourseFinalized(course) {
                attendanceStatusLine
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(uiColor: .secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: DesignTokens.radiusL))
        .contentShape(RoundedRectangle(cornerRadius: DesignTokens.radiusL))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .contextMenu {
            Button(store.L("Mở chi tiết", "Open Details"), action: onOpen)
            if course.mode == .gamify {
                Button(course.isGamifyCompleted
                       ? store.L("Bỏ đánh dấu hoàn tất", "Mark as Incomplete")
                       : store.L("Đánh dấu hoàn tất", "Mark as Completed")) {
                    store.setGamifyCompleted(courseID: course.id, isCompleted: !course.isGamifyCompleted)
                }
            }
            Button(store.L("Sửa thông tin lớp", "Edit Course"), action: onEdit)
            Button(store.L("Nhân bản lớp", "Duplicate Course"), action: onDuplicate)
            Divider()
            Button(store.L("Xóa lớp học", "Delete Course"), role: .destructive, action: onDelete)
        }
    }

    private var attendanceStatusLine: some View {
        let att = store.attendanceSummary(for: course)
        let isWarn = att.health.isWarning
        let tint: Color = isWarn ? DashboardUI.color(for: att.health) : .secondary
        return HStack(spacing: DesignTokens.spaceS) {
            Label {
                if att.totalMarkedSessions > 0 {
                    SeparatedMetaLine(
                        parts: [
                            store.L("Chuyên cần \(DashboardUI.formatPercent(att.attendanceRateOnMarked))", "Attendance \(DashboardUI.formatPercent(att.attendanceRateOnMarked))"),
                            store.L("Nghỉ còn \(att.canSkipCount)", "Skip \(att.canSkipCount) left")
                        ],
                        color: tint
                    )
                    .monospacedDigit()
                } else {
                    SeparatedMetaLine(
                        parts: [
                            store.L("Chuyên cần", "Attendance"),
                            store.L("\(att.effectiveTotalSessions) buổi", "\(att.effectiveTotalSessions) sessions")
                        ],
                        color: tint
                    )
                    .monospacedDigit()
                }
            } icon: {
                Image(systemName: att.health.sfSymbol)
            }
            .font(.caption)
            .foregroundStyle(tint)
            .lineLimit(1)

            Spacer(minLength: 4)

            if isWarn {
                Text(att.health.compactBadgeTitle(for: store.language))
                    .font(.caption.bold())
                    .foregroundStyle(tint)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 2)
                    .background(tint.opacity(0.14), in: Capsule())
            }
        }
    }

    private var metaLine: String? {
        var parts: [String] = []
        if !course.code.isEmpty { parts.append(course.code) }
        if let credits = course.credits, credits > 0 { parts.append(store.L("\(credits) TC", "\(credits) cr")) }
        return parts.isEmpty ? nil : parts.joined(separator: ", ")
    }

    @ViewBuilder
    private var scoreRow: some View {
        if course.mode == .gamify {
            let summary = store.gamifySummary(for: course)
            HStack(alignment: .center, spacing: DesignTokens.spaceS) {
                Text(GradeFormatter.formatScore(summary.grade, minFractionDigits: 1, maxFractionDigits: 1))
                    .font(.title.weight(.bold))
                    .monospacedDigit()
                    .foregroundStyle(.primary)

                Spacer()

                VStack(alignment: .trailing, spacing: 3) {
                    Text("\(GradeFormatter.formatScore(course.totalXP, minFractionDigits: 0, maxFractionDigits: 1)) EXP")
                        .font(.caption.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)

                    if let tier = summary.tier {
                        HStack(spacing: 5) {
                            Circle()
                                .fill(Color(hex: tier.colorHex))
                                .frame(width: 7, height: 7)
                            Text(tier.localizedTitle(for: store.language))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
        } else {
            let summary = store.weightedSummary(for: course)
            HStack(alignment: .firstTextBaseline, spacing: DesignTokens.spaceS) {
                Text(summary.enteredCount == 0 ? "-" : GradeFormatter.formatScore(summary.accumulatedScore, minFractionDigits: 1, maxFractionDigits: 1))
                    .font(.title.weight(.bold))
                    .monospacedDigit()
                    .foregroundStyle(summary.enteredCount == 0 ? Color.secondary : Color.primary)

                Spacer()

                if summary.enteredCount > 0 {
                    Text(GradeFormatter.componentSummaryLine(for: course))
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                } else {
                    Text(store.L("Chưa có điểm", "No grades yet"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private func letterPill(_ letter: LetterGradeResult) -> some View {
        let gpaText = GradeFormatter.formatScore(letter.gpa4, minFractionDigits: 1, maxFractionDigits: 1)
        let tint = Color(hex: letter.colorHex)
        return Text("\(letter.letter), \(gpaText)/4")
            .font(.caption.weight(.semibold))
            .monospacedDigit()
            .foregroundStyle(tint)
            .padding(.horizontal, DesignTokens.spaceS)
            .padding(.vertical, 3)
            .background(tint.opacity(0.16))
            .clipShape(Capsule())
    }

    @ViewBuilder
    private var statusLine: some View {
        if course.mode == .gamify {
            let summary = store.gamifySummary(for: course)
            let reachedA = summary.grade + 0.0001 >= store.data.standardPreset.gradeATargetScore
            if course.isGamifyCompleted {
                let finalLetter = summary.letterGrade ?? LetterGradeResult.from(score: summary.grade)
                HStack(alignment: .center, spacing: DesignTokens.spaceS) {
                    AppSymbolLabel(
                        finalLetter.isPassing ? store.L("Đã hoàn tất", "Completed") : store.L("Chưa đạt", "Failed"),
                        symbol: finalLetter.isPassing ? "checkmark.2" : "exclamationmark.triangle.fill"
                    )
                    .font(.caption.weight(.medium))
                    .foregroundStyle(finalLetter.isPassing ? Color.green : Color.orange)

                    Spacer(minLength: DesignTokens.spaceS)

                    letterPill(finalLetter)
                }
            } else if reachedA {
                let finalLetter = summary.letterGrade ?? LetterGradeResult.from(score: summary.grade)
                HStack(alignment: .center, spacing: DesignTokens.spaceS) {
                    Label(store.L("Chưa hoàn tất", "Incomplete"), systemImage: "clock.fill")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(Color.yellow)

                    Spacer(minLength: DesignTokens.spaceS)

                    letterPill(finalLetter)
                }
            } else if let letter = summary.letterGrade {
                HStack(alignment: .center, spacing: DesignTokens.spaceS) {
                    if let aHint = summary.gradeAHint {
                        Text(aHint)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    } else {
                        Label(store.L("Đã qua môn", "Passed"), systemImage: "checkmark.circle.fill")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.green)
                    }

                    Spacer(minLength: DesignTokens.spaceS)

                    letterPill(letter)
                }
            } else if let hint = summary.combinedTargetHint {
                Text(hint)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                Text(store.L("Chưa nhập EXP", "No EXP entered"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        } else {
            let summary = store.weightedSummary(for: course)
            if let letter = summary.letterGrade, summary.allComponentsEntered {
                HStack(alignment: .center, spacing: DesignTokens.spaceS) {
                    AppSymbolLabel(
                        letter.isPassing ? store.L("Đã hoàn tất", "Completed") : store.L("Chưa đạt", "Failed"),
                        symbol: letter.isPassing ? "checkmark.2" : "exclamationmark.triangle.fill"
                    )
                    .font(.caption.weight(.medium))
                    .foregroundStyle(letter.isPassing ? Color.green : Color.orange)

                    Spacer(minLength: DesignTokens.spaceS)

                    letterPill(letter)
                }
            } else if let hint = summary.combinedTargetHint {
                Text(hint)
                    .font(.caption)
                    .foregroundStyle(summary.isPassingImpossible ? Color.orange : Color.secondary)
                    .lineLimit(2)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else if summary.enteredCount > 0 {
                Text(store.L(
                    "Đã nhập \(summary.enteredCount)/\(course.components.count) đầu điểm",
                    "Entered \(summary.enteredCount)/\(course.components.count) components"
                ))
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                Text(store.L("Chưa nhập điểm thành phần", "No component grades yet"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}
