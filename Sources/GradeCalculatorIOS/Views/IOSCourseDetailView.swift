import SwiftUI
import UIKit
import GradeCalculatorCore
import GradeCalculatorSymbols

private struct IOSCourseMetadataItem: Identifiable {
    var id: String { label }
    let label: String
    let value: String
    var icon: String? = nil
}

private enum IOSCourseDetailTab: String, CaseIterable, Identifiable {
    case gradesAndSchedule
    case notebook

    var id: String { rawValue }

    func localizedTitle(for language: AppLanguage) -> String {
        switch self {
        case .gradesAndSchedule: return language.pick("Điểm & Lịch", "Grades & Schedule")
        case .notebook: return language.pick("Sổ tay", "Notebook")
        }
    }
}

struct IOSCourseDetailView: View {
    @Bindable var store: GradeStore
    let courseID: UUID
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @ScaledMetric(relativeTo: .largeTitle) private var heroScoreSize: CGFloat = 40

    @State private var containerWidth: CGFloat = 0
    @State private var selectedTab: IOSCourseDetailTab = .gradesAndSchedule
    @State private var showEditCourseSheet = false
    @State private var showSymbolPicker = false
    @State private var isEditingComponents = false
    @State private var editingBackup: Course?
    @State private var isEditingGamify = false
    @State private var gamifyBackup: Course?
    @State private var draggingComponentID: UUID?
    @State private var fieldErrors: [String: String] = [:]
    @State private var newGamifyTitle = ""
    @State private var newGamifyXP: Double = 10
    @State private var xpFeedbackCount = 0
    @State private var showWhatIf = false
    @State private var simulatedScores: [UUID: Double] = [:]
    @State private var simulatedExtraXP: Double = 0

    private var course: Course? {
        store.course(for: courseID)
    }

    private var semester: Semester? {
        store.semester(containingCourseID: courseID)
    }

    var body: some View {
        Group {
            if let course {
                detailContent(course)
            } else {
                ContentUnavailableView(
                    store.L("Lớp học không còn tồn tại", "Course No Longer Exists"),
                    systemImage: "book.closed",
                    description: Text(store.L("Lớp học này có thể đã bị xóa trên thiết bị khác.", "This course may have been deleted on another device."))
                )
            }
        }
        .navigationTitle(course?.name ?? store.L("Chi tiết môn", "Course Details"))
        .navigationBarTitleDisplayMode(.inline)
        .scrollDismissesKeyboard(.interactively)
        .toolbar {
            if course != nil {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(store.L("Sửa", "Edit")) {
                        showEditCourseSheet = true
                    }
                    .disabled(semester == nil && store.data.semesters.isEmpty)
                }
            }
        }
        .sheet(isPresented: $showEditCourseSheet) {
            if let course,
               let parentID = semester?.id ?? store.data.semesters.first?.id {
                IOSCourseFormSheet(
                    semesters: store.data.semesters,
                    initialSemesterID: parentID,
                    editingCourse: course,
                    standardPreset: store.data.standardPreset,
                    shiftSchedules: store.data.shiftSchedules
                ) { payload in
                    store.updateCourseFromForm(courseID: course.id, payload: payload)
                }
            }
        }
        .sheet(isPresented: Binding(
            get: { showSymbolPicker && horizontalSizeClass != .regular },
            set: { if !$0 { showSymbolPicker = false } }
        )) {
            if let course {
                IOSCourseSymbolPickerSheet(
                    courseName: course.name,
                    courseCode: course.code,
                    language: store.language,
                    selectedSymbolName: Binding(
                        get: { store.course(for: course.id)?.symbolName },
                        set: { store.updateCourseSymbol(courseID: course.id, symbolName: $0) }
                    )
                )
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { containerWidth = $0 }
        .sensoryFeedback(.impact(weight: .light), trigger: xpFeedbackCount)
    }

    private func detailContent(_ course: Course) -> some View {
        let isRegular = horizontalSizeClass == .regular
        let useInlineTabHeader = isRegular && containerWidth >= 700
        let useTwoColumnDetail = isRegular && containerWidth >= 940
        let useTwoColumnNotebook = isRegular && containerWidth >= 860

        return ScrollView {
            VStack(alignment: .leading, spacing: DesignTokens.spaceM) {
                if useInlineTabHeader {
                    HStack(alignment: .center, spacing: DesignTokens.spaceM) {
                        courseHeaderBar(course)
                        sectionPicker
                            .frame(width: 240)
                    }
                } else {
                    courseHeaderBar(course)
                    sectionPicker
                }

                switch selectedTab {
                case .gradesAndSchedule:
                    if useTwoColumnDetail {
                        HStack(alignment: .top, spacing: DesignTokens.spaceM) {
                            VStack(alignment: .leading, spacing: DesignTokens.spaceM) {
                                scoreSummaryCard(course)
                                gradeComponentsSection(course)
                                IOSWhatIfSection(
                                    store: store,
                                    course: course,
                                    showWhatIf: $showWhatIf,
                                    simulatedScores: $simulatedScores,
                                    simulatedExtraXP: $simulatedExtraXP
                                )
                            }
                            .frame(maxWidth: .infinity, alignment: .topLeading)

                            IOSCourseAttendanceSection(
                                store: store,
                                course: course,
                                semester: semester
                            )
                            .frame(width: min(440, max(360, containerWidth * 0.40)), alignment: .topLeading)
                        }
                    } else {
                        VStack(alignment: .leading, spacing: DesignTokens.spaceM) {
                            scoreSummaryCard(course)
                            gradeComponentsSection(course)
                            IOSWhatIfSection(
                                store: store,
                                course: course,
                                showWhatIf: $showWhatIf,
                                simulatedScores: $simulatedScores,
                                simulatedExtraXP: $simulatedExtraXP
                            )
                            IOSCourseAttendanceSection(
                                store: store,
                                course: course,
                                semester: semester
                            )
                        }
                        .frame(maxWidth: isRegular ? 780 : .infinity, alignment: .leading)
                        .frame(maxWidth: .infinity, alignment: .center)
                    }

                case .notebook:
                    IOSCourseNotebookSection(
                        store: store,
                        course: course,
                        isWideLayout: useTwoColumnNotebook
                    )
                    .frame(maxWidth: useTwoColumnNotebook ? .infinity : (isRegular ? 860 : .infinity), alignment: .leading)
                    .frame(maxWidth: .infinity, alignment: .center)
                }
            }
            .padding(isRegular ? DesignTokens.spaceL : DesignTokens.spaceM)
            .padding(.bottom, DesignTokens.spaceL)
            .iosReadableFrame(maxWidth: isRegular ? 1120 : .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Color(uiColor: .systemGroupedBackground))
    }

    private var sectionPicker: some View {
        Picker(store.L("Phân khu", "Section"), selection: $selectedTab) {
            ForEach(IOSCourseDetailTab.allCases) { tab in
                Text(tab.localizedTitle(for: store.language)).tag(tab)
            }
        }
        .pickerStyle(.segmented)
    }

    @ViewBuilder
    private func gradeComponentsSection(_ course: Course) -> some View {
        if course.mode == .gamify {
            IOSGamifySection(
                store: store,
                course: course,
                isEditingGamify: $isEditingGamify,
                gamifyBackup: $gamifyBackup,
                newGamifyTitle: $newGamifyTitle,
                newGamifyXP: $newGamifyXP,
                xpFeedbackCount: $xpFeedbackCount,
                onDismissKeyboard: dismissKeyboard
            )
        } else {
            IOSWeightedComponentsSection(
                store: store,
                course: course,
                isEditingComponents: $isEditingComponents,
                editingBackup: $editingBackup,
                draggingComponentID: $draggingComponentID,
                fieldErrors: $fieldErrors,
                onUpdateFieldError: updateFieldError,
                onDismissKeyboard: dismissKeyboard
            )
        }
    }

    // MARK: - Thẻ tổng kết điểm

    private func courseHeaderBar(_ course: Course) -> some View {
        HStack(spacing: DesignTokens.spaceSM) {
            Button {
                showSymbolPicker = true
            } label: {
                AppSymbolImage(course.resolvedSymbolName)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Color.accentColor)
                    .frame(width: 34, height: 34)
                    .background(
                        Color(uiColor: .secondarySystemGroupedBackground),
                        in: RoundedRectangle(cornerRadius: 9, style: .continuous)
                    )
                    .overlay(alignment: .bottomTrailing) {
                        Image(systemName: "pencil.circle.fill")
                            .font(.caption2)
                            .foregroundStyle(.secondary, Color(uiColor: .secondarySystemGroupedBackground))
                            .offset(x: 3, y: 3)
                    }
            }
            .buttonStyle(.plain)
            .iosHoverHighlight(cornerRadius: 9)
            .accessibilityLabel(store.L("Đổi biểu tượng môn học", "Change course symbol"))
            .popover(isPresented: Binding(
                get: { showSymbolPicker && horizontalSizeClass == .regular },
                set: { if !$0 { showSymbolPicker = false } }
            )) {
                IOSCourseSymbolPickerSheet(
                    courseName: course.name,
                    courseCode: course.code,
                    language: store.language,
                    selectedSymbolName: Binding(
                        get: { store.course(for: course.id)?.symbolName },
                        set: { store.updateCourseSymbol(courseID: course.id, symbolName: $0) }
                    )
                )
                .frame(width: 380, height: 480)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(course.name)
                    .font(.headline)
                    .foregroundStyle(.primary)
                    .lineLimit(2)

                let subtitleParts = [
                    course.alias.trimmingCharacters(in: .whitespacesAndNewlines),
                    course.code.trimmingCharacters(in: .whitespacesAndNewlines),
                    semester?.name ?? ""
                ].filter { !$0.isEmpty }
                if !subtitleParts.isEmpty {
                    SeparatedMetaLine(parts: subtitleParts, color: .accentColor)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Spacer(minLength: 0)
        }
    }

    private func scoreSummaryCard(_ course: Course) -> some View {
        VStack(alignment: .leading, spacing: DesignTokens.spaceSM) {
            HStack(alignment: .firstTextBaseline) {
                if course.mode == .gamify {
                    let summary = store.gamifySummary(for: course)
                    HStack(alignment: .firstTextBaseline, spacing: 5) {
                        Text(GradeFormatter.formatScore(summary.grade, minFractionDigits: 1, maxFractionDigits: 1))
                            .font(.system(size: heroScoreSize, weight: .bold))
                            .monospacedDigit()
                            .contentTransition(.numericText())
                        Text("/ 10")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    if let tier = summary.tier {
                        HStack(spacing: 6) {
                            Circle()
                                .fill(Color(hex: tier.colorHex))
                                .frame(width: 9, height: 9)
                            Text(tier.localizedTitle(for: store.language))
                                .font(.subheadline.weight(.semibold))
                        }
                    } else {
                        Text(store.L("Chưa có hạng", "No Rank"))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                } else {
                    let summary = store.weightedSummary(for: course)
                    HStack(alignment: .firstTextBaseline, spacing: 5) {
                        Text(summary.enteredCount == 0 ? "-" : GradeFormatter.formatScore(summary.accumulatedScore, minFractionDigits: 1, maxFractionDigits: 1))
                            .font(.system(size: heroScoreSize, weight: .bold))
                            .foregroundStyle(summary.enteredCount == 0 ? Color.secondary : Color.primary)
                            .monospacedDigit()
                            .contentTransition(.numericText())
                        Text("/ 10")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                }
            }

            summaryHints(course)

            let meta = metadataItems(for: course)
            if !meta.isEmpty {
                Divider()
                VStack(alignment: .leading, spacing: DesignTokens.spaceXS) {
                    ForEach(meta) { item in
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            if let icon = item.icon {
                                AppSymbolImage(icon)
                                    .font(.caption2)
                                    .foregroundStyle(Color.accentColor)
                            }
                            Text(item.label)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Text(item.value)
                                .font(.caption.weight(.medium))
                                .foregroundStyle(.primary)
                        }
                    }
                }
            }
        }
        .padding(DesignTokens.spaceM)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(uiColor: .secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 14))
    }

    @ViewBuilder
    private func summaryHints(_ course: Course) -> some View {
        if course.mode == .gamify {
            let summary = store.gamifySummary(for: course)
            VStack(alignment: .leading, spacing: DesignTokens.spaceXS) {
                if let letter = summary.letterGrade {
                    Text(letter.displayText)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color(hex: letter.colorHex))
                } else if let hint = summary.combinedTargetHint {
                    Text(hint)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                if let aHint = summary.gradeAHint {
                    Text(aHint)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
        } else {
            let summary = store.weightedSummary(for: course)
            if let letter = summary.letterGrade {
                Text(letter.displayText)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color(hex: letter.colorHex))
            } else if let hint = summary.combinedTargetHint {
                Text(hint)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(summary.isPassingImpossible ? Color.orange : Color.primary)
            } else {
                Text(store.L("Điểm tích lũy hiện tại", "Current Accumulated Score"))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func metadataItems(for course: Course) -> [IOSCourseMetadataItem] {
        var items: [IOSCourseMetadataItem] = []
        var line1: [String] = []
        if !course.code.isEmpty { line1.append(course.code) }
        if let credits = course.credits, credits > 0 { line1.append(store.L("\(credits) tín chỉ", "\(credits) credits")) }
        if !course.group.isEmpty { line1.append(store.L("Nhóm \(course.group)", "Group \(course.group)")) }
        if !course.subGroup.isEmpty { line1.append(store.L("Tổ \(course.subGroup)", "Subgroup \(course.subGroup)")) }
        if !line1.isEmpty {
            items.append(IOSCourseMetadataItem(label: store.L("Thông tin:", "Info:"), value: line1.joined(separator: ", ")))
        }
        if course.hasLecture {
            let summary = GradeFormatter.formatClassSummary(lecturer: course.lectureLecturer, room: course.lectureRoom) ?? store.L("Chưa xếp", "Unassigned")
            items.append(IOSCourseMetadataItem(label: store.L("Lí thuyết:", "Lecture:"), value: summary, icon: "person.and.board"))
        }
        if course.hasPractice {
            let summary = GradeFormatter.formatClassSummary(lecturer: course.practiceLecturer, room: course.practiceRoom) ?? store.L("Chưa xếp", "Unassigned")
            items.append(IOSCourseMetadataItem(label: store.L("Thực hành:", "Practice:"), value: summary))
        }
        return items
    }

    private func updateFieldError(key: String, error: String?) {
        if let error {
            fieldErrors[key] = error
        } else {
            fieldErrors.removeValue(forKey: key)
        }
    }

    private func dismissKeyboard() {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }
}
