import SwiftUI
import GradeCalculatorCore

struct IOSSemesterOverviewView: View {
    @Bindable var store: GradeStore
    let semesterID: UUID
    let onOpenCourse: (UUID) -> Void
    let onEditSemester: (Semester) -> Void
    let onAddCourse: (Semester) -> Void

    @State private var filter: CourseFilter = .all
    @State private var sortOrder: CourseSortOrder = .defaultOrder
    @State private var editingCourse: Course?
    @State private var coursePendingDelete: Course?

    private enum CourseFilter: String, CaseIterable, Identifiable {
        case all = "Tất cả"
        case incomplete = "Chưa xong"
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

    private var semester: Semester? {
        store.semester(for: semesterID)
    }

    var body: some View {
        Group {
            if let semester {
                overviewScroll(for: semester)
            } else {
                ContentUnavailableView(
                    "Kỳ học không còn tồn tại",
                    systemImage: "folder",
                    description: Text("Kỳ học này có thể đã bị xóa hoặc cập nhật từ thiết bị khác.")
                )
            }
        }
        .navigationTitle(semester?.name ?? "Tổng quan kỳ")
        .navigationBarTitleDisplayMode(.large)
        .toolbar {
            if let semester {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button("Sửa kỳ") {
                        onEditSemester(semester)
                    }
                    Button {
                        onAddCourse(semester)
                    } label: {
                        Image(systemName: "plus")
                    }
                    .accessibilityLabel("Thêm lớp học")
                }
            }
        }
        .sheet(item: $editingCourse) { course in
            if let semester {
                IOSCourseFormSheet(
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
            Button("Hủy", role: .cancel) { coursePendingDelete = nil }
        } message: {
            if let course = coursePendingDelete {
                Text("Bạn có chắc muốn xóa lớp \"\(course.name)\"?")
            }
        }
    }

    private func overviewScroll(for semester: Semester) -> some View {
        let gpaSummary = store.semesterGPASummary(for: semester)
        let cumulative = store.cumulativeGPASummary()
        let courses = displayedCourses(in: semester)

        return ScrollView {
            VStack(alignment: .leading, spacing: 12) {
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

                metricsGrid(gpa: gpaSummary, cumulative: cumulative)

                if !semester.courses.isEmpty {
                    filterAndSortSection
                }

                if semester.courses.isEmpty {
                    ContentUnavailableView {
                        Label("Kỳ học chưa có lớp nào", systemImage: "books.vertical")
                    } description: {
                        Text("Thêm lớp học đầu tiên để bắt đầu tính điểm và GPA.")
                    } actions: {
                        Button("Thêm lớp học đầu tiên") {
                            onAddCourse(semester)
                        }
                        .buttonStyle(.borderedProminent)
                    }
                    .padding(.top, 24)
                } else if courses.isEmpty {
                    VStack(spacing: 10) {
                        Text("Không có môn học khớp bộ lọc \"\(filter.rawValue)\"")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(.secondary)
                        Button("Hiển thị tất cả") {
                            filter = .all
                        }
                        .buttonStyle(.bordered)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 32)
                } else {
                    LazyVStack(spacing: 12) {
                        ForEach(courses) { course in
                            IOSCourseOverviewCard(
                                store: store,
                                course: course,
                                onOpen: { onOpenCourse(course.id) },
                                onEdit: { editingCourse = course },
                                onDuplicate: { _ = store.duplicateCourse(id: course.id) },
                                onDelete: { coursePendingDelete = course }
                            )
                        }
                    }
                }
            }
            .padding(.horizontal, DesignTokens.spaceM)
            .padding(.top, 2)
            .padding(.bottom, DesignTokens.spaceM)
        }
        .background(Color(uiColor: .systemGroupedBackground))
        .refreshable {
            _ = store.reloadFromDiskIfChanged()
        }
    }

    private func metricsGrid(gpa: GPASummary, cumulative: GPASummary) -> some View {
        let columns = [
            GridItem(.flexible(), spacing: 10),
            GridItem(.flexible(), spacing: 10)
        ]
        return LazyVGrid(columns: columns, spacing: 10) {
            metricTile(
                title: "GPA học kỳ (Hệ 4)",
                value: gpa.gpa4.map { "\(GradeFormatter.formatScore($0, minFractionDigits: 2, maxFractionDigits: 2))/4.0" } ?? "-",
                subtitle: gpa.gpa4 == nil
                    ? "Nhập tín chỉ để tính"
                    : (gpa.coursesMissingCredits > 0
                        ? "Thiếu TC ở \(gpa.coursesMissingCredits) môn"
                        : "\(gpa.gradedCredits) tín chỉ đã tính")
            )

            metricTile(
                title: "Trung bình (Hệ 10)",
                value: gpa.average10.map { GradeFormatter.formatScore($0, minFractionDigits: 2, maxFractionDigits: 2) } ?? "-",
                subtitle: gpa.gradedCredits > 0
                    ? "Theo trọng số tín chỉ"
                    : (gpa.gradedCourseCount > 0 ? "Trung bình các môn" : "Chưa có điểm")
            )

            metricTile(
                title: "Tiến độ",
                value: "\(gpa.completedCourseCount)/\(gpa.totalCourseCount) môn",
                subtitle: gpa.totalCredits > 0 ? "\(gpa.totalCredits) tín chỉ" : "Chưa nhập tín chỉ"
            )

            if store.data.semesters.count > 1 {
                metricTile(
                    title: "GPA tích lũy",
                    value: cumulative.gpa4.map { "\(GradeFormatter.formatScore($0, minFractionDigits: 2, maxFractionDigits: 2))/4.0" } ?? "-",
                    subtitle: cumulative.gradedCredits > 0 ? "\(cumulative.gradedCredits) TC toàn khóa" : "Nhập tín chỉ ở các kỳ"
                )
            }
        }
    }

    private func metricTile(title: String, value: String, subtitle: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Text(value)
                .font(.title3.weight(.bold))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Text(subtitle)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Color(uiColor: .secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    private var filterAndSortSection: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Menu {
                Picker("Bộ lọc", selection: $filter) {
                    ForEach(CourseFilter.allCases) { item in
                        Text(item.rawValue).tag(item)
                    }
                }
            } label: {
                Label("Lọc: \(filter.rawValue)", systemImage: "line.3.horizontal.decrease.circle")
                    .font(.subheadline.weight(.medium))
            }

            Spacer()

            Menu {
                Picker("Sắp xếp", selection: $sortOrder) {
                    ForEach(CourseSortOrder.allCases) { item in
                        Text(item.rawValue).tag(item)
                    }
                }
            } label: {
                HStack(spacing: 4) {
                    Text(sortOrder.rawValue)
                        .font(.subheadline.weight(.medium))
                    Image(systemName: "arrow.up.arrow.down")
                        .font(.caption)
                }
            }
        }
        .padding(.horizontal, 4)
        .padding(.vertical, 2)
    }

    private func displayedCourses(in semester: Semester) -> [Course] {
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
                return currentScore10(for: course) + 0.0001 >= store.data.standardPreset.gradeATargetScore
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

    private func currentScore10(for course: Course) -> Double {
        if course.mode == .gamify {
            return store.gamifySummary(for: course).grade
        }
        return store.weightedSummary(for: course).accumulatedScore
    }
}

private struct IOSCourseOverviewCard: View {
    let store: GradeStore
    let course: Course
    let onOpen: () -> Void
    let onEdit: () -> Void
    let onDuplicate: () -> Void
    let onDelete: () -> Void

    var body: some View {
        Button(action: onOpen) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top, spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(course.name)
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

                    Text(course.mode.displayName)
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Color(uiColor: .tertiarySystemFill))
                        .clipShape(Capsule())
                }

                scoreRow
                    .frame(minHeight: 42, alignment: .center)

                Divider()

                statusLine
                    .frame(minHeight: 28, alignment: .center)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(uiColor: .secondarySystemGroupedBackground))
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .contentShape(RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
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
        if !course.code.isEmpty { parts.append(course.code) }
        if let credits = course.credits, credits > 0 { parts.append("\(credits) TC") }
        return parts.isEmpty ? nil : parts.joined(separator: ", ")
    }

    @ViewBuilder
    private var scoreRow: some View {
        if course.mode == .gamify {
            let summary = store.gamifySummary(for: course)
            HStack(alignment: .center, spacing: 8) {
                Text(GradeFormatter.formatScore(summary.grade, minFractionDigits: 1, maxFractionDigits: 1))
                    .font(.title.weight(.bold))
                    .monospacedDigit()
                    .foregroundStyle(.primary)

                Spacer()

                VStack(alignment: .trailing, spacing: 3) {
                    Text("\(GradeFormatter.formatScore(course.totalXP, minFractionDigits: 0, maxFractionDigits: 1)) XP")
                        .font(.caption.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)

                    if let tier = summary.tier {
                        HStack(spacing: 5) {
                            Circle()
                                .fill(Color(hex: tier.colorHex))
                                .frame(width: 7, height: 7)
                            Text(tier.title)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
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
                    .foregroundStyle(.primary)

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
