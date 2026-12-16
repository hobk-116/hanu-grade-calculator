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

    private var gpaSummary: GPASummary {
        store.semesterGPASummary(for: semester)
    }

    private var cumulativeGPA: GPASummary {
        store.cumulativeGPASummary()
    }

    private var displayedCourses: [Course] {
        store.filteredAndSortedCourses(in: semester, filter: filter, sortOrder: sortOrder)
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
                store.updateCourseFromForm(courseID: course.id, payload: payload)
            }
        }
        .confirmationDialog(
            store.L("Xóa lớp học?", "Delete Course?"),
            isPresented: Binding(isPresent: $coursePendingDelete),
            titleVisibility: .visible
        ) {
            Button(store.L("Xóa", "Delete"), role: .destructive) {
                if let course = coursePendingDelete {
                    store.deleteCourse(id: course.id)
                }
                coursePendingDelete = nil
            }
            Button(store.L("Hủy", "Cancel"), role: .cancel) {
                coursePendingDelete = nil
            }
        } message: {
            if let course = coursePendingDelete {
                Text(store.L("Bạn có chắc muốn xóa lớp \"\(course.name)\"?", "Are you sure you want to delete \"\(course.name)\"?"))
            }
        }
    }

    private var headerSection: some View {
        HStack(alignment: .firstTextBaseline, spacing: DesignTokens.spaceM) {
            VStack(alignment: .leading, spacing: DesignTokens.spaceXS) {
                Text(semester.name)
                    .font(.system(size: 26, weight: .bold))

                let subtitleParts = [
                    semester.academicYear.isEmpty ? nil : store.L("Năm học \(semester.academicYear)", "Academic year \(semester.academicYear)"),
                    semester.formattedDateRange(for: store.language)
                ].compactMap { $0 }
                if !subtitleParts.isEmpty {
                    Text(subtitleParts.joined(separator: " • "))
                        .font(.subheadline)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
            }

            Spacer(minLength: DesignTokens.spaceS)

            Button(store.L("Sửa kỳ", "Edit Semester"), action: onEditSemester)
                .buttonStyle(.bordered)

            Button(action: onAddCourse) {
                Label(store.L("Thêm lớp học", "Add Course"), systemImage: "plus")
            }
            .buttonStyle(.borderedProminent)
        }
    }

    private var metricsBar: some View {
        let columns = [GridItem(.adaptive(minimum: 185, maximum: 260), spacing: DesignTokens.spaceSM)]
        return LazyVGrid(columns: columns, spacing: DesignTokens.spaceSM) {
            metricTile(
                title: store.L("GPA học kỳ (Hệ 4)", "Semester GPA (4.0)"),
                value: gpaSummary.gpa4.map { "\(GradeFormatter.formatScore($0, minFractionDigits: 2, maxFractionDigits: 2)) / 4.0" } ?? "-",
                subtitle: gpaSummary.gpa4 == nil
                    ? store.L("Nhập tín chỉ để tính", "Enter credits to calculate")
                    : (gpaSummary.coursesMissingCredits > 0
                        ? store.L("Thiếu tín chỉ ở \(gpaSummary.coursesMissingCredits) môn", "Missing credits in \(gpaSummary.coursesMissingCredits) courses")
                        : store.L("\(gpaSummary.gradedCredits) tín chỉ đã tính", "\(gpaSummary.gradedCredits) credits counted"))
            )

            metricTile(
                title: store.L("Trung bình (Hệ 10)", "Average (10.0)"),
                value: gpaSummary.average10.map { GradeFormatter.formatScore($0, minFractionDigits: 2, maxFractionDigits: 2) } ?? "-",
                subtitle: gpaSummary.gradedCredits > 0
                    ? store.L("Theo trọng số tín chỉ", "Credit-weighted")
                    : (gpaSummary.gradedCourseCount > 0 ? store.L("Trung bình cộng các môn", "Simple course average") : store.L("Chưa có điểm", "No grades yet"))
            )

            metricTile(
                title: store.L("Tiến độ", "Progress"),
                value: store.L("\(gpaSummary.completedCourseCount) / \(gpaSummary.totalCourseCount) môn", "\(gpaSummary.completedCourseCount) / \(gpaSummary.totalCourseCount) courses"),
                subtitle: gpaSummary.totalCredits > 0
                    ? store.L("\(gpaSummary.totalCredits) tín chỉ", "\(gpaSummary.totalCredits) credits")
                    : store.L("Chưa nhập tín chỉ", "No credits entered")
            )

            if store.data.semesters.count > 1 {
                metricTile(
                    title: store.L("GPA tích lũy", "Cumulative GPA"),
                    value: cumulativeGPA.gpa4.map { "\(GradeFormatter.formatScore($0, minFractionDigits: 2, maxFractionDigits: 2)) / 4.0" } ?? "-",
                    subtitle: cumulativeGPA.gradedCredits > 0
                        ? store.L("\(cumulativeGPA.gradedCredits) TC đã học, \(cumulativeGPA.passedCredits) TC đã tích lũy", "\(cumulativeGPA.gradedCredits) attempted cr, \(cumulativeGPA.passedCredits) earned cr")
                        : store.L("Chưa có môn hoàn tất", "No completed courses")
                )
            }
        }
    }

    private func metricTile(title: String, value: String, subtitle: String) -> some View {
        VStack(alignment: .leading, spacing: DesignTokens.spaceXS) {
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
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 14)
        .padding(.vertical, DesignTokens.spaceSM)
        .background(Color.primary.opacity(0.04))
        .clipShape(RoundedRectangle(cornerRadius: DesignTokens.radiusL))
        .overlay {
            RoundedRectangle(cornerRadius: DesignTokens.radiusL)
                .strokeBorder(Color(nsColor: .separatorColor).opacity(0.5), lineWidth: 1)
        }
    }

    private var filterAndSortBar: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: DesignTokens.spaceSM) {
                filterPicker
                Spacer()
                sortPicker
            }
            VStack(alignment: .leading, spacing: DesignTokens.spaceS) {
                filterPicker
                sortPicker
            }
        }
    }

    private var filterPicker: some View {
        HStack(spacing: 2) {
            ForEach(CourseFilter.allCases) { item in
                let isSelected = filter == item
                Button {
                    filter = item
                } label: {
                    Text(item.localizedTitle(for: store.language))
                        .font(.callout.weight(isSelected ? .semibold : .regular))
                        .foregroundStyle(isSelected ? Color.white : Color.primary)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 5)
                        .background(isSelected ? Color.accentColor : Color.clear)
                        .clipShape(Capsule())
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(Color.primary.opacity(0.06))
        .clipShape(Capsule())
        .accessibilityElement(children: .contain)
        .accessibilityLabel(store.L("Bộ lọc", "Filter"))
    }

    private var sortPicker: some View {
        HStack(spacing: 6) {
            Text(store.L("Sắp xếp", "Sort"))
                .font(.callout)
                .foregroundStyle(.secondary)
            Picker(store.L("Sắp xếp", "Sort"), selection: $sortOrder) {
                ForEach(CourseSortOrder.allCases) { item in
                    Text(item.localizedTitle(for: store.language)).tag(item)
                }
            }
            .labelsHidden()
            .frame(width: 175)
        }
    }

    @ViewBuilder
    private var coursesGridSection: some View {
        if semester.courses.isEmpty {
            VStack(spacing: DesignTokens.spaceSM) {
                Image(systemName: "books.vertical")
                    .font(.system(size: 32))
                    .foregroundStyle(.secondary)
                Text(store.L("Kỳ học chưa có lớp nào", "No Courses in This Semester"))
                    .font(.headline)
                Text(store.L("Thêm lớp học đầu tiên để bắt đầu theo dõi điểm thành phần và GPA.", "Add your first course to start tracking component scores and GPA."))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                Button(store.L("Thêm lớp học đầu tiên", "Add First Course"), action: onAddCourse)
                    .buttonStyle(.borderedProminent)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 48)
        } else if displayedCourses.isEmpty {
            VStack(spacing: 10) {
                Text(store.L(
                    "Không có môn học nào khớp bộ lọc \"\(filter.localizedTitle(for: store.language))\"",
                    "No courses match \"\(filter.localizedTitle(for: store.language))\""
                ))
                    .font(.headline)
                Button(store.L("Hiển thị tất cả", "Show All")) {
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
}
