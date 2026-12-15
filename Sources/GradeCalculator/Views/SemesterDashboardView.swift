import SwiftUI
import GradeCalculatorCore

struct SemesterDashboardView: View {
    @Bindable var store: GradeStore
    let semester: Semester
    let onAddCourse: () -> Void
    let onEditSemester: () -> Void

    @State private var filter: CourseFilter = .all
    @State private var sortOrder: CourseSortOrder = .defaultOrder
    @State private var editingCourse: Course?
    @State private var coursePendingDelete: Course?

    private enum CourseFilter: String, CaseIterable, Identifiable {
        case all = "Tất cả"
        case incomplete = "Chưa nhập xong"
        case needsAttention = "Cần chú ý"
        case gradeA = "Đạt A"

        var id: String { rawValue }
    }

    private enum CourseSortOrder: String, CaseIterable, Identifiable {
        case defaultOrder = "Mặc định"
        case scoreDesc = "Điểm cao đến thấp"
        case scoreAsc = "Điểm thấp đến cao"
        case nameAsc = "Tên A đến Z"

        var id: String { rawValue }
    }

    private var gpaSummary: GPASummary {
        store.semesterGPASummary(for: semester)
    }

    private var cumulativeGPA: GPASummary {
        store.cumulativeGPASummary()
    }

    private var displayedCourses: [Course] {
        let filtered = semester.courses.filter { course in
            switch filter {
            case .all:
                return true
            case .incomplete:
                if course.mode == .gamify {
                    return course.totalXP < store.data.gamifyPreset.passingXP
                } else {
                    let s = store.weightedSummary(for: course)
                    return !(s.isWeightComplete && s.allComponentsEntered)
                }
            case .needsAttention:
                if course.mode == .gamify {
                    return course.totalXP < store.data.gamifyPreset.passingXP
                } else {
                    let s = store.weightedSummary(for: course)
                    if s.isPassingImpossible { return true }
                    if let letter = s.letterGrade, !letter.isPassing { return true }
                    return s.enteredCount > 0 && s.accumulatedScore + 0.0001 < store.data.standardPreset.passingScore
                }
            case .gradeA:
                let score10 = currentScore10(for: course)
                return score10 + 0.0001 >= store.data.standardPreset.gradeATargetScore
            }
        }

        switch sortOrder {
        case .defaultOrder:
            return filtered
        case .scoreDesc:
            return filtered.sorted { currentScore10(for: $0) > currentScore10(for: $1) }
        case .scoreAsc:
            return filtered.sorted { currentScore10(for: $0) < currentScore10(for: $1) }
        case .nameAsc:
            return filtered.sorted {
                $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
            }
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: DesignTokens.spaceL) {
                headerSection
                metricsBar
                if !semester.courses.isEmpty {
                    filterAndSortBar
                }
                coursesGridSection
            }
            .padding(DesignTokens.spaceL)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .sheet(item: $editingCourse) { course in
            CourseFormSheet(
                semesters: store.data.semesters,
                initialSemesterID: semester.id,
                editingCourse: course,
                standardPreset: store.data.standardPreset
            ) { payload in
                store.updateCourseFromForm(
                    courseID: course.id,
                    name: payload.name,
                    code: payload.code,
                    group: payload.group,
                    subGroup: payload.subGroup,
                    hasLecture: payload.hasLecture,
                    hasPractice: payload.hasPractice,
                    lectureLecturer: payload.lectureLecturer,
                    lectureRoom: payload.lectureRoom,
                    practiceLecturer: payload.practiceLecturer,
                    practiceRoom: payload.practiceRoom,
                    mode: payload.mode,
                    customComponents: payload.customComponents,
                    credits: payload.credits
                )
            }
        }
        .confirmationDialog(
            "Xóa lớp học?",
            isPresented: Binding(
                get: { coursePendingDelete != nil },
                set: { if !$0 { coursePendingDelete = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("Xóa", role: .destructive) {
                if let course = coursePendingDelete {
                    store.deleteCourse(id: course.id)
                }
                coursePendingDelete = nil
            }
            Button("Hủy", role: .cancel) {
                coursePendingDelete = nil
            }
        } message: {
            if let course = coursePendingDelete {
                Text("Bạn có chắc muốn xóa lớp \"\(course.name)\"?")
            }
        }
    }

    private var headerSection: some View {
        HStack(alignment: .firstTextBaseline, spacing: DesignTokens.spaceM) {
            VStack(alignment: .leading, spacing: 4) {
                Text(semester.name)
                    .font(.system(size: 26, weight: .bold))

                let subtitleParts = [
                    semester.academicYear.isEmpty ? nil : "Năm học \(semester.academicYear)",
                    semester.formattedDateRange
                ].compactMap { $0 }
                if !subtitleParts.isEmpty {
                    Text(subtitleParts.joined(separator: " • "))
                        .font(.subheadline)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
            }

            Spacer(minLength: DesignTokens.spaceS)

            Button("Sửa kỳ", action: onEditSemester)
                .buttonStyle(.bordered)

            Button(action: onAddCourse) {
                Label("Thêm lớp học", systemImage: "plus")
            }
            .buttonStyle(.borderedProminent)
        }
    }

    private var metricsBar: some View {
        let columns = [GridItem(.adaptive(minimum: 185, maximum: 260), spacing: 12)]
        return LazyVGrid(columns: columns, spacing: 12) {
            metricTile(
                title: "GPA học kỳ (Hệ 4)",
                value: gpaSummary.gpa4.map { "\(GradeFormatter.formatScore($0, minFractionDigits: 2, maxFractionDigits: 2)) / 4.0" } ?? "-",
                subtitle: gpaSummary.gpa4 == nil
                    ? "Nhập tín chỉ để tính"
                    : (gpaSummary.coursesMissingCredits > 0
                        ? "Thiếu tín chỉ ở \(gpaSummary.coursesMissingCredits) môn"
                        : "\(gpaSummary.gradedCredits) tín chỉ đã tính")
            )

            metricTile(
                title: "Trung bình (Hệ 10)",
                value: gpaSummary.average10.map { GradeFormatter.formatScore($0, minFractionDigits: 2, maxFractionDigits: 2) } ?? "-",
                subtitle: gpaSummary.gradedCredits > 0
                    ? "Theo trọng số tín chỉ"
                    : (gpaSummary.gradedCourseCount > 0 ? "Trung bình cộng các môn" : "Chưa có điểm")
            )

            metricTile(
                title: "Tiến độ",
                value: "\(gpaSummary.completedCourseCount) / \(gpaSummary.totalCourseCount) môn",
                subtitle: gpaSummary.totalCredits > 0
                    ? "\(gpaSummary.totalCredits) tín chỉ"
                    : "Chưa nhập tín chỉ"
            )

            if store.data.semesters.count > 1 {
                metricTile(
                    title: "GPA tích lũy",
                    value: cumulativeGPA.gpa4.map { "\(GradeFormatter.formatScore($0, minFractionDigits: 2, maxFractionDigits: 2)) / 4.0" } ?? "-",
                    subtitle: cumulativeGPA.gradedCredits > 0
                        ? "\(cumulativeGPA.gradedCredits) tín chỉ toàn khóa"
                        : "Nhập tín chỉ ở các kỳ"
                )
            }
        }
    }

    private func metricTile(title: String, value: String, subtitle: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
            Text(value)
                .font(.title2.weight(.bold))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.85)
            Text(subtitle)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(Color.primary.opacity(0.04))
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(Color(nsColor: .separatorColor).opacity(0.5), lineWidth: 1)
        )
    }

    private var filterAndSortBar: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) {
                filterPicker
                Spacer()
                sortPicker
            }
            VStack(alignment: .leading, spacing: 8) {
                filterPicker
                sortPicker
            }
        }
    }

    private var filterPicker: some View {
        Picker("Bộ lọc", selection: $filter) {
            ForEach(CourseFilter.allCases) { item in
                Text(item.rawValue).tag(item)
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .frame(maxWidth: 460)
    }

    private var sortPicker: some View {
        HStack(spacing: 6) {
            Text("Sắp xếp")
                .font(.callout)
                .foregroundStyle(.secondary)
            Picker("Sắp xếp", selection: $sortOrder) {
                ForEach(CourseSortOrder.allCases) { item in
                    Text(item.rawValue).tag(item)
                }
            }
            .labelsHidden()
            .frame(width: 175)
        }
    }

    @ViewBuilder
    private var coursesGridSection: some View {
        if semester.courses.isEmpty {
            VStack(spacing: 12) {
                Image(systemName: "books.vertical")
                    .font(.system(size: 32))
                    .foregroundStyle(.secondary)
                Text("Kỳ học chưa có lớp nào")
                    .font(.headline)
                Text("Thêm lớp học đầu tiên để bắt đầu theo dõi điểm thành phần và GPA.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                Button("Thêm lớp học đầu tiên", action: onAddCourse)
                    .buttonStyle(.borderedProminent)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 48)
        } else if displayedCourses.isEmpty {
            VStack(spacing: 10) {
                Text("Không có môn học nào khớp bộ lọc \"\(filter.rawValue)\"")
                    .font(.headline)
                Button("Hiển thị tất cả") {
                    filter = .all
                }
                .buttonStyle(.bordered)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 36)
        } else {
            let columns = [GridItem(.adaptive(minimum: 250, maximum: 340), spacing: 14)]
            LazyVGrid(columns: columns, spacing: 14) {
                ForEach(displayedCourses) { course in
                    CourseOverviewCard(
                        store: store,
                        course: course,
                        onOpen: { store.selectCourse(id: course.id) },
                        onEdit: { editingCourse = course },
                        onDuplicate: { _ = store.duplicateCourse(id: course.id) },
                        onDelete: { coursePendingDelete = course }
                    )
                }
            }
        }
    }

    private func currentScore10(for course: Course) -> Double {
        if course.mode == .gamify {
            return store.gamifySummary(for: course).grade
        }
        return store.weightedSummary(for: course).accumulatedScore
    }
}

private struct CourseOverviewCard: View {
    let store: GradeStore
    let course: Course
    let onOpen: () -> Void
    let onEdit: () -> Void
    let onDuplicate: () -> Void
    let onDelete: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: onOpen) {
            VStack(alignment: .leading, spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(alignment: .top, spacing: 8) {
                        Text(course.name)
                            .font(.headline)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)

                        Spacer(minLength: 6)

                        Text(course.mode.displayName)
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(Color.primary.opacity(0.06))
                            .clipShape(Capsule())
                    }

                    if let metaLine {
                        Text(metaLine)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    } else {
                        Text("Chưa có mã môn")
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                            .lineLimit(1)
                    }
                }

                scoreBlock
                    .frame(minHeight: 42, alignment: .center)

                Divider()

                statusLine
                    .frame(minHeight: 28, alignment: .center)
            }
            .padding(14)
            .frame(maxWidth: .infinity, minHeight: 158, alignment: .topLeading)
            .background(Color.primary.opacity(isHovered ? 0.065 : 0.035))
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .stroke(
                        isHovered ? Color.accentColor.opacity(0.5) : Color(nsColor: .separatorColor).opacity(0.6),
                        lineWidth: 1
                    )
            )
            .contentShape(RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            isHovered = hovering
        }
        .contextMenu {
            Button("Mở chi tiết", action: onOpen)
            Button("Sửa thông tin lớp", action: onEdit)
            Button("Nhân bản lớp", action: onDuplicate)
            Divider()
            Button("Xóa lớp học", role: .destructive, action: onDelete)
        }
    }

    private var metaLine: String? {
        var parts: [String] = []
        if !course.code.isEmpty {
            parts.append(course.code)
        }
        if let credits = course.credits, credits > 0 {
            parts.append("\(credits) TC")
        }
        return parts.isEmpty ? nil : parts.joined(separator: ", ")
    }

    @ViewBuilder
    private var scoreBlock: some View {
        if course.mode == .gamify {
            let summary = store.gamifySummary(for: course)
            HStack(alignment: .center, spacing: 8) {
                Text(GradeFormatter.formatScore(summary.grade, minFractionDigits: 1, maxFractionDigits: 1))
                    .font(.title.weight(.bold))
                    .monospacedDigit()

                Spacer()

                VStack(alignment: .trailing, spacing: 2) {
                    Text("\(GradeFormatter.formatScore(course.totalXP, minFractionDigits: 0, maxFractionDigits: 1)) XP")
                        .font(.caption.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                    if let tier = summary.tier {
                        HStack(spacing: 4) {
                            Circle()
                                .fill(Color(hex: tier.colorHex))
                                .frame(width: 7, height: 7)
                            Text(tier.title)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                }
            }
        } else {
            let summary = store.weightedSummary(for: course)
            HStack(alignment: .center, spacing: 8) {
                Text(GradeFormatter.formatScore(summary.accumulatedScore, minFractionDigits: 1, maxFractionDigits: 1))
                    .font(.title.weight(.bold))
                    .monospacedDigit()

                Spacer()

                if summary.enteredCount > 0 {
                    Text(componentSummaryLine)
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                } else {
                    Text("Chưa có điểm")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }
            }
        }
    }

    private var componentSummaryLine: String {
        course.components.map { item in
            let label = GradeFormatter.shortComponentLabel(item.name)
            if let score = item.score {
                return "\(label) \(GradeFormatter.formatScore(score, minFractionDigits: 0, maxFractionDigits: 2))"
            }
            return "\(label) -"
        }
        .joined(separator: "  ")
    }

    private func letterPill(_ letter: LetterGradeResult) -> some View {
        let gpaText = GradeFormatter.formatScore(letter.gpa4, minFractionDigits: 1, maxFractionDigits: 1)
        let tint = Color(hex: letter.colorHex)
        return Text("\(letter.letter), \(gpaText)/4")
            .font(.caption.weight(.semibold))
            .monospacedDigit()
            .foregroundStyle(tint)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(tint.opacity(0.16))
            .clipShape(Capsule())
    }

    private var isSemesterEnded: Bool {
        guard let semester = store.semester(containingCourseID: course.id),
              let endDate = semester.endDate else {
            return false
        }
        let cal = Calendar.current
        return cal.startOfDay(for: Date()) > cal.startOfDay(for: endDate)
    }

    @ViewBuilder
    private var statusLine: some View {
        if course.mode == .gamify {
            let summary = store.gamifySummary(for: course)
            let reachedA = summary.grade + 0.0001 >= store.data.standardPreset.gradeATargetScore
            if reachedA || isSemesterEnded {
                let finalLetter = summary.letterGrade ?? LetterGradeResult.from(score: summary.grade)
                HStack(alignment: .center, spacing: 8) {
                    Label(
                        finalLetter.isPassing ? "Đã hoàn tất" : "Chưa đạt",
                        systemImage: finalLetter.isPassing ? "checkmark.circle.fill" : "exclamationmark.triangle.fill"
                    )
                    .font(.caption.weight(.medium))
                    .foregroundStyle(finalLetter.isPassing ? Color.green : Color.orange)

                    Spacer(minLength: 8)

                    letterPill(finalLetter)
                }
            } else if let hint = summary.combinedTargetHint {
                Text(hint)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else if let aHint = summary.gradeAHint {
                Text(aHint)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else if summary.hasPassed {
                Label("Đã qua môn", systemImage: "checkmark.circle.fill")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.green)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                Text("Chưa nhập XP")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        } else {
            let summary = store.weightedSummary(for: course)
            if let letter = summary.letterGrade, summary.allComponentsEntered {
                HStack(alignment: .center, spacing: 8) {
                    Label(
                        letter.isPassing ? "Đã hoàn tất" : "Chưa đạt",
                        systemImage: letter.isPassing ? "checkmark.circle.fill" : "exclamationmark.triangle.fill"
                    )
                    .font(.caption.weight(.medium))
                    .foregroundStyle(letter.isPassing ? Color.green : Color.orange)

                    Spacer(minLength: 8)

                    letterPill(letter)
                }
            } else if let hint = summary.combinedTargetHint {
                Text(hint)
                    .font(.caption)
                    .foregroundStyle(summary.isPassingImpossible ? Color.orange : Color.secondary)
                    .lineLimit(2)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else if summary.enteredCount > 0 {
                Text("Đã nhập \(summary.enteredCount)/\(course.components.count) đầu điểm")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                Text("Chưa nhập điểm thành phần")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}
