import SwiftUI
import GradeCalculatorCore
import GradeCalculatorSymbols

struct IOSSemesterOverviewView: View {
    @Bindable var store: GradeStore
    let semesterID: UUID
    let onOpenCourse: (UUID) -> Void
    var onEditSemester: ((Semester) -> Void)? = nil
    var onAddCourse: ((Semester) -> Void)? = nil
    var searchText: String = ""
    var isEmbeddedInHub: Bool = false
    var header: AnyView? = nil
    var scrollToTopTrigger: Int = 0

    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @State private var containerWidth: CGFloat = 0
    @State private var filter: CourseFilter = .all
    @State private var sortOrder: CourseSortOrder = .defaultOrder
    @State private var editingCourse: Course?
    @State private var coursePendingDelete: Course?

    private var isWideLayout: Bool {
        horizontalSizeClass == .regular && containerWidth >= 640
    }

    private var useFourColumnMetrics: Bool {
        horizontalSizeClass == .regular && containerWidth >= 760
    }

    private var semester: Semester? {
        store.semester(for: semesterID)
    }

    var body: some View {
        Group {
            if isEmbeddedInHub {
                overviewContent
            } else {
                if let semester, onEditSemester != nil || onAddCourse != nil {
                    overviewContent
                        .navigationTitle(semester.name)
                        .navigationBarTitleDisplayMode(.inline)
                        .toolbar {
                            if let onEditSemester {
                                ToolbarItem(placement: .topBarTrailing) {
                                    Button(store.L("Sửa kỳ", "Edit Semester")) { onEditSemester(semester) }
                                }
                            }
                            if let onAddCourse {
                                ToolbarItem(placement: .topBarTrailing) {
                                    Button { onAddCourse(semester) } label: { Image(systemName: "plus") }
                                        .accessibilityLabel(store.L("Thêm lớp học", "Add Course"))
                                }
                            }
                        }
                } else {
                    overviewContent
                        .navigationTitle(semester?.name ?? store.L("Tổng quan kỳ", "Semester Overview"))
                        .navigationBarTitleDisplayMode(.inline)
                }
            }
        }
    }

    private var overviewContent: some View {
        Group {
            if let semester {
                overviewScroll(for: semester)
            } else {
                ContentUnavailableView(
                    store.L("Kỳ học không còn tồn tại", "Semester no longer exists"),
                    systemImage: "folder",
                    description: Text(store.L("Kỳ học này có thể đã bị xóa hoặc cập nhật từ thiết bị khác.", "This semester may have been deleted or updated on another device."))
                )
            }
        }
        .sheet(item: $editingCourse) { course in
            if let semester {
                IOSCourseFormSheet(
                    semesters: store.data.semesters,
                    initialSemesterID: semester.id,
                    editingCourse: course,
                    standardPreset: store.data.standardPreset,
                    shiftSchedules: store.data.shiftSchedules
                ) { payload in
                    store.updateCourseFromForm(courseID: course.id, payload: payload)
                }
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
            Button(store.L("Hủy", "Cancel"), role: .cancel) { coursePendingDelete = nil }
        } message: {
            if let course = coursePendingDelete {
                Text(store.L("Bạn có chắc muốn xóa lớp \"\(course.name)\"?", "Are you sure you want to delete \"\(course.name)\"?"))
            }
        }
    }

    private func overviewScroll(for semester: Semester) -> some View {
        let gpaSummary = store.semesterGPASummary(for: semester)
        let cumulative = store.cumulativeGPASummary()
        let trimmedSearch = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        let courses = store.filteredAndSortedCourses(in: semester, filter: filter, sortOrder: sortOrder)
            .filter { course in
                trimmedSearch.isEmpty || [course.name, course.code, course.alias].contains {
                    $0.range(of: trimmedSearch, options: [.caseInsensitive, .diacriticInsensitive]) != nil
                }
            }

        let isWide = isWideLayout
        let courseColumnsCount = containerWidth >= 1040 ? 3 : 2
        let courseGridColumns = Array(repeating: GridItem(.flexible(), spacing: DesignTokens.spaceSM), count: courseColumnsCount)

        return ScrollView {
            VStack(spacing: 0) {
                IOSScrollToTopAnchor(trigger: scrollToTopTrigger, expandLargeTitle: false)
                    .frame(width: 0, height: 0)
                VStack(alignment: .leading, spacing: DesignTokens.spaceSM) {
                    if isWide {
                        HStack(alignment: .center, spacing: DesignTokens.spaceM) {
                            VStack(alignment: .leading, spacing: 4) {
                                if isEmbeddedInHub {
                                    Text(semester.name)
                                        .font(.title2.bold())
                                        .monospacedDigit()
                                }
                                let subtitleParts = [
                                    semester.academicYear.isEmpty ? nil : store.L("Năm học \(semester.academicYear)", "Academic year \(semester.academicYear)"),
                                    semester.formattedDateRange(for: store.language)
                                ].compactMap { $0 }
                                if !subtitleParts.isEmpty {
                                    SeparatedMetaLine(parts: subtitleParts, color: .accentColor)
                                        .font(.subheadline)
                                        .monospacedDigit()
                                        .foregroundStyle(.secondary)
                                }
                            }

                            Spacer(minLength: DesignTokens.spaceS)

                            if isEmbeddedInHub, let header {
                                header
                                    .fixedSize(horizontal: true, vertical: false)
                            }
                        }
                    } else {
                        if isEmbeddedInHub, let header {
                            header
                        }
                        if isEmbeddedInHub {
                            Text(semester.name)
                                .font(.title2.bold())
                                .monospacedDigit()
                        }
                        let subtitleParts = [
                            semester.academicYear.isEmpty ? nil : store.L("Năm học \(semester.academicYear)", "Academic year \(semester.academicYear)"),
                            semester.formattedDateRange(for: store.language)
                        ].compactMap { $0 }
                        if !subtitleParts.isEmpty {
                            SeparatedMetaLine(parts: subtitleParts, color: .accentColor)
                                .font(.subheadline)
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                    }

                    metricsGrid(gpa: gpaSummary, cumulative: cumulative, fourColumns: useFourColumnMetrics)

                    if !semester.courses.isEmpty {
                        filterAndSortSection
                    }

                    if semester.courses.isEmpty {
                        ContentUnavailableView {
                            Label(store.L("Kỳ học chưa có lớp nào", "No Courses in This Semester"), systemImage: "books.vertical")
                        } description: {
                            Text(store.L("Thêm lớp học đầu tiên để bắt đầu tính điểm và GPA.", "Add your first course to start tracking grades and GPA."))
                        } actions: {
                            if let onAddCourse {
                                Button(store.L("Thêm lớp học đầu tiên", "Add First Course")) {
                                    onAddCourse(semester)
                                }
                                .buttonStyle(.borderedProminent)
                                .frame(minHeight: 44)
                            }
                        }
                        .padding(.top, DesignTokens.spaceL)
                    } else if courses.isEmpty && !trimmedSearch.isEmpty {
                        ContentUnavailableView.search(text: trimmedSearch)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, DesignTokens.spaceXL)
                    } else if courses.isEmpty {
                        VStack(spacing: 10) {
                            Text(store.L(
                                "Không có môn học khớp bộ lọc \"\(filter.localizedTitle(for: store.language))\"",
                                "No courses match \"\(filter.localizedTitle(for: store.language))\""
                            ))
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(.secondary)
                            Button(store.L("Hiển thị tất cả", "Show All")) {
                                filter = .all
                            }
                            .buttonStyle(.bordered)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, DesignTokens.spaceXL)
                    } else if isWide {
                        LazyVGrid(columns: courseGridColumns, alignment: .leading, spacing: DesignTokens.spaceSM) {
                            ForEach(courses) { course in
                                IOSCourseOverviewCard(
                                    store: store,
                                    course: course,
                                    onOpen: { onOpenCourse(course.id) },
                                    onEdit: { editingCourse = course },
                                    onDuplicate: { _ = store.duplicateCourse(id: course.id) },
                                    onDelete: { coursePendingDelete = course }
                                )
                                .frame(maxHeight: .infinity, alignment: .topLeading)
                                .iosHoverHighlight(cornerRadius: DesignTokens.radiusL)
                            }
                        }
                    } else {
                        LazyVStack(spacing: DesignTokens.spaceSM) {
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
                .padding(.horizontal, isWide ? DesignTokens.spaceL : DesignTokens.spaceM)
                .padding(.top, DesignTokens.spaceS)
                .padding(.bottom, DesignTokens.spaceM)
                .iosReadableFrame(maxWidth: isWide ? 1120 : .infinity)
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { containerWidth = $0 }
        .background(Color(uiColor: .systemGroupedBackground))
    }

    private func metricsGrid(gpa: GPASummary, cumulative: GPASummary, fourColumns: Bool) -> some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: 10), count: fourColumns ? 4 : 2)
        return LazyVGrid(columns: columns, spacing: 10) {
            metricTile(
                title: store.L("GPA học kỳ (Hệ 4)", "Semester GPA (4.0)"),
                value: gpa.gpa4.map { "\(GradeFormatter.formatScore($0, minFractionDigits: 2, maxFractionDigits: 2))/4.0" } ?? "-",
                subtitle: gpa.gpa4 == nil
                    ? store.L("Nhập tín chỉ để tính", "Enter credits to calculate")
                    : (gpa.coursesMissingCredits > 0
                        ? store.L("Thiếu TC ở \(gpa.coursesMissingCredits) môn", "Missing credits in \(gpa.coursesMissingCredits) courses")
                        : store.L("\(gpa.gradedCredits) tín chỉ đã tính", "\(gpa.gradedCredits) credits counted"))
            )

            metricTile(
                title: store.L("Trung bình (Hệ 10)", "Average (10.0)"),
                value: gpa.average10.map { GradeFormatter.formatScore($0, minFractionDigits: 2, maxFractionDigits: 2) } ?? "-",
                subtitle: gpa.gradedCredits > 0
                    ? store.L("Theo trọng số tín chỉ", "Credit-weighted")
                    : (gpa.gradedCourseCount > 0 ? store.L("Trung bình các môn", "Simple average") : store.L("Chưa có điểm", "No grades yet"))
            )

            metricTile(
                title: store.L("Tiến độ", "Progress"),
                value: store.L("\(gpa.completedCourseCount)/\(gpa.totalCourseCount) môn", "\(gpa.completedCourseCount)/\(gpa.totalCourseCount) courses"),
                subtitle: gpa.totalCredits > 0 ? store.L("\(gpa.totalCredits) tín chỉ", "\(gpa.totalCredits) credits") : store.L("Chưa nhập tín chỉ", "No credits entered"),
                icon: "bars.progress"
            )

                metricTile(
                    title: store.L("GPA tích lũy", "Cumulative GPA"),
                    value: cumulative.gpa4.map { "\(GradeFormatter.formatScore($0, minFractionDigits: 2, maxFractionDigits: 2))/4.0" } ?? "-",
                    subtitle: cumulative.gradedCredits > 0 ? store.L("\(cumulative.gradedCredits) TC đã học, \(cumulative.passedCredits) TC đã tích lũy", "\(cumulative.gradedCredits) attempted cr, \(cumulative.passedCredits) earned cr") : store.L("Chưa có môn hoàn tất", "No completed courses")
                )
        }
    }

    private func metricTile(title: String, value: String, subtitle: String, icon: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: DesignTokens.spaceXS) {
            HStack(spacing: 4) {
                if let icon {
                    AppSymbolImage(icon)
                        .font(.caption2)
                        .foregroundStyle(Color.accentColor)
                }
                Text(title)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Text(value)
                .font(.title3.weight(.bold))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Text(subtitle)
                .font(.caption)
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(DesignTokens.spaceSM)
        .background(Color(uiColor: .secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: DesignTokens.radiusL))
    }

    private var filterAndSortSection: some View {
        HStack(alignment: .firstTextBaseline, spacing: DesignTokens.spaceSM) {
            Menu {
                Picker(store.L("Bộ lọc", "Filter"), selection: $filter) {
                    ForEach(CourseFilter.allCases) { item in
                        Text(item.localizedTitle(for: store.language)).tag(item)
                    }
                }
            } label: {
                Label(store.L("Lọc: \(filter.localizedTitle(for: store.language))", "Filter: \(filter.localizedTitle(for: store.language))"), systemImage: "line.3.horizontal.decrease.circle")
                    .font(.subheadline.weight(.medium))
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
            }

            Spacer()

            Menu {
                Picker(store.L("Sắp xếp", "Sort"), selection: $sortOrder) {
                    ForEach(CourseSortOrder.allCases) { item in
                        AppSymbolLabel(item.localizedTitle(for: store.language), symbol: item.sfSymbol)
                            .tag(item)
                    }
                }
            } label: {
                HStack(spacing: DesignTokens.spaceXS) {
                    Text(sortOrder.localizedTitle(for: store.language))
                        .font(.subheadline.weight(.medium))
                    AppSymbolImage(sortOrder.sfSymbol)
                        .font(.caption)
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
        }
        .padding(.horizontal, DesignTokens.spaceXS)
        .padding(.vertical, 2)
    }
}
