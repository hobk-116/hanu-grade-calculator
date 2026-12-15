import SwiftUI
import GradeCalculatorCore

private enum SidebarSelection: Hashable {
    case semester(UUID)
    case course(UUID)
}

struct SidebarView: View {
    @Bindable var store: GradeStore
    let onAddSemester: () -> Void
    let onEditSemester: (Semester) -> Void
    let onAddCourse: (Semester) -> Void

    @State private var semesterPendingDelete: Semester?
    @State private var coursePendingDelete: Course?
    @State private var searchText: String = ""
    @State private var dropTargetSemesterID: UUID?
    @State private var collapsedSemesterIDs: Set<UUID> = []
    @State private var isSearchPresented = false

    private var trimmedSearch: String {
        searchText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        List(selection: Binding<SidebarSelection?>(
                get: {
                    if let courseID = store.selectedCourseID {
                        return .course(courseID)
                    }
                    if let semesterID = store.selectedSemesterID {
                        return .semester(semesterID)
                    }
                    return nil
                },
                set: { newValue in
                    switch newValue {
                    case .course(let id):
                        store.selectCourse(id: id)
                    case .semester(let id):
                        store.selectSemester(id: id)
                    case nil:
                        break
                    }
                }
            )) {
                ForEach(store.data.semesters) { semester in
                    let filteredCourses = matchingCourses(in: semester)
                    let isExpanded = !collapsedSemesterIDs.contains(semester.id) || !trimmedSearch.isEmpty
                    if trimmedSearch.isEmpty || !filteredCourses.isEmpty {
                        Section {
                            semesterHeaderRow(semester)
                                .tag(SidebarSelection.semester(semester.id))

                            if isExpanded {
                                if semester.courses.isEmpty {
                                    Button {
                                        onAddCourse(semester)
                                    } label: {
                                        Label("Thêm lớp đầu tiên", systemImage: "plus.circle")
                                            .font(.callout)
                                            .foregroundStyle(.secondary)
                                    }
                                    .buttonStyle(.plain)
                                    .padding(.vertical, 4)
                                    .padding(.leading, 22)
                                    .listRowBackground(Color.clear)
                                } else {
                                    ForEach(filteredCourses) { course in
                                        HStack(spacing: 10) {
                                            Rectangle()
                                                .fill(Color(nsColor: .separatorColor).opacity(0.55))
                                                .frame(width: 1.5)
                                                .padding(.vertical, 2)
                                            SidebarCourseRow(store: store, course: course)
                                        }
                                        .padding(.leading, 10)
                                        .tag(SidebarSelection.course(course.id))
                                            .draggable(course.id.uuidString)
                                            .contextMenu {
                                                Button("Nhân bản lớp") {
                                                    _ = store.duplicateCourse(id: course.id)
                                                }
                                                if store.data.semesters.count > 1 {
                                                    Menu("Chuyển sang kỳ khác") {
                                                        ForEach(store.data.semesters) { targetSemester in
                                                            if targetSemester.id != semester.id {
                                                                Button(targetSemester.name) {
                                                                    store.moveCourse(courseID: course.id, toSemesterID: targetSemester.id)
                                                                }
                                                            }
                                                        }
                                                    }
                                                }
                                                Divider()
                                                Button("Xóa lớp học", role: .destructive) {
                                                    coursePendingDelete = course
                                                }
                                            }
                                    }
                                    .onMove { offsets, destination in
                                        guard trimmedSearch.isEmpty else { return }
                                        store.reorderCourses(inSemesterID: semester.id, fromOffsets: offsets, toOffset: destination)
                                    }
                                }
                            }
                        }
                    }
                }
            }
            .listStyle(.sidebar)
            .searchable(
                text: $searchText,
                isPresented: $isSearchPresented,
                placement: .sidebar,
                prompt: "Tìm môn học"
            )
            .onReceive(NotificationCenter.default.publisher(for: .requestSearchCourses)) { _ in
                isSearchPresented = true
            }
            .onDeleteCommand {
                coursePendingDelete = store.course(for: store.selectedCourseID)
            }
            .safeAreaInset(edge: .bottom) {
                HStack {
                    Button(action: onAddSemester) {
                        Label("Kỳ học mới", systemImage: "folder.badge.plus")
                            .font(.callout)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.primary)

                    Spacer()
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(.bar)
            }
        .confirmationDialog(
            "Xóa kỳ học?",
            isPresented: Binding(
                get: { semesterPendingDelete != nil },
                set: { if !$0 { semesterPendingDelete = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("Xóa", role: .destructive) {
                if let semester = semesterPendingDelete {
                    store.deleteSemester(id: semester.id)
                }
                semesterPendingDelete = nil
            }
            Button("Hủy", role: .cancel) {
                semesterPendingDelete = nil
            }
        } message: {
            if let semester = semesterPendingDelete {
                Text("Toàn bộ \(semester.courses.count) lớp học trong \"\(semester.name)\" sẽ bị xóa.")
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

    private func matchingCourses(in semester: Semester) -> [Course] {
        guard !trimmedSearch.isEmpty else { return semester.courses }
        return semester.courses.filter { course in
            course.name.localizedCaseInsensitiveContains(trimmedSearch) ||
            course.code.localizedCaseInsensitiveContains(trimmedSearch)
        }
    }

    private func toggleSemesterExpanded(_ semesterID: UUID) {
        withAnimation(.easeOut(duration: 0.16)) {
            if collapsedSemesterIDs.contains(semesterID) {
                collapsedSemesterIDs.remove(semesterID)
            } else {
                collapsedSemesterIDs.insert(semesterID)
            }
        }
    }

    private func semesterHeaderRow(_ semester: Semester) -> some View {
        let isDashboardActive = store.selectedCourseID == nil && store.selectedSemesterID == semester.id
        let isDropTarget = dropTargetSemesterID == semester.id
        let isCollapsed = collapsedSemesterIDs.contains(semester.id) && trimmedSearch.isEmpty

        return HStack(spacing: 6) {
            Button {
                toggleSemesterExpanded(semester.id)
            } label: {
                Image(systemName: isCollapsed ? "chevron.right" : "chevron.down")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(isDashboardActive ? AnyShapeStyle(Color.primary.opacity(0.9)) : AnyShapeStyle(Color.secondary))
                    .frame(width: 16, height: 18)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(isCollapsed ? "Mở rộng \(semester.name)" : "Thu gọn \(semester.name)")
            .accessibilityLabel(isCollapsed ? "Mở rộng \(semester.name)" : "Thu gọn \(semester.name)")

            VStack(alignment: .leading, spacing: 1) {
                Text(semester.name)
                    .font(.headline.weight(.semibold))
                if !semester.academicYear.isEmpty {
                    Text(semester.academicYear)
                        .font(.caption2)
                        .monospacedDigit()
                        .foregroundStyle(isDashboardActive ? AnyShapeStyle(Color.primary.opacity(0.8)) : AnyShapeStyle(Color.secondary))
                }
                if let range = semester.formattedDateRange {
                    Text(range)
                        .font(.caption2)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
            }
            Spacer()
            Text("\(semester.courses.count)")
                .font(.caption2.weight(.medium))
                .monospacedDigit()
                .foregroundStyle(isDashboardActive ? AnyShapeStyle(Color.primary.opacity(0.85)) : AnyShapeStyle(Color.secondary))
            Image(systemName: "square.grid.2x2")
                .font(.caption)
                .foregroundStyle(isDashboardActive ? AnyShapeStyle(Color.primary) : AnyShapeStyle(Color.secondary))
        }
        .padding(.vertical, 3)
        .padding(.horizontal, 4)
        .background(
            RoundedRectangle(cornerRadius: 6)
                .fill(isDropTarget ? Color.accentColor.opacity(0.18) : Color.clear)
        )
        .contentShape(Rectangle())
        .help("Xem tổng quan \(semester.name)")
        .dropDestination(for: String.self) { items, _ in
            dropTargetSemesterID = nil
            guard let raw = items.first, let courseID = UUID(uuidString: raw) else {
                return false
            }
            store.moveCourse(courseID: courseID, toSemesterID: semester.id)
            return true
        } isTargeted: { targeted in
            dropTargetSemesterID = targeted ? semester.id : (dropTargetSemesterID == semester.id ? nil : dropTargetSemesterID)
        }
        .contextMenu {
            Button(isCollapsed ? "Mở rộng danh sách" : "Thu gọn danh sách") {
                toggleSemesterExpanded(semester.id)
            }
            Button("Xem tổng quan kỳ") {
                store.selectSemester(id: semester.id)
            }
            Button("Thêm lớp học") {
                onAddCourse(semester)
            }
            Button("Sửa kỳ học") {
                onEditSemester(semester)
            }
            Divider()
            Button("Xóa kỳ học", role: .destructive) {
                semesterPendingDelete = semester
            }
        }
    }
}

private struct SidebarCourseRow: View {
    let store: GradeStore
    let course: Course

    private var isSelected: Bool {
        store.selectedCourseID == course.id
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(course.name)
                    .font(.callout.weight(.medium))
                    .lineLimit(1)

                Spacer(minLength: 6)

                if course.mode == .gamify {
                    let summary = store.gamifySummary(for: course)
                    HStack(spacing: 5) {
                        if let tier = summary.tier {
                            Circle()
                                .fill(Color(hex: tier.colorHex))
                                .frame(width: 7, height: 7)
                        }
                        Text(GradeFormatter.formatScore(summary.grade, minFractionDigits: 1, maxFractionDigits: 1))
                            .font(.caption.weight(.semibold))
                            .monospacedDigit()
                            .foregroundStyle(isSelected ? Color.primary : Color.secondary)
                    }
                } else {
                    let summary = store.weightedSummary(for: course)
                    HStack(spacing: 5) {
                        if summary.allComponentsEntered, let letter = summary.letterGrade {
                            Text(letter.letter)
                                .font(.caption.weight(.bold))
                                .foregroundStyle(Color(hex: letter.colorHex))
                        }
                        Text(GradeFormatter.formatScore(summary.accumulatedScore, minFractionDigits: 1, maxFractionDigits: 1))
                            .font(.caption.weight(.semibold))
                            .monospacedDigit()
                            .foregroundStyle(isSelected ? Color.primary : Color.secondary)
                    }
                }
            }

            HStack(spacing: 10) {
                if course.mode == .gamify {
                    let summary = store.gamifySummary(for: course)
                    Text("\(GradeFormatter.formatScore(course.totalXP, minFractionDigits: 0, maxFractionDigits: 1)) XP")
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(isSelected ? Color.primary.opacity(0.9) : Color.secondary)

                    if let tier = summary.tier {
                        Text(tier.title)
                            .font(.caption)
                            .lineLimit(1)
                            .foregroundStyle(isSelected ? Color.primary.opacity(0.85) : Color.secondary)
                    }
                } else {
                    Text(componentSummaryLine)
                        .font(.caption)
                        .monospacedDigit()
                        .lineLimit(1)
                        .foregroundStyle(isSelected ? Color.primary.opacity(0.9) : Color.secondary)
                }

                Spacer(minLength: 4)

                if !course.code.isEmpty {
                    Text(course.code)
                        .font(.caption2)
                        .lineLimit(1)
                        .foregroundStyle(isSelected ? Color.primary.opacity(0.8) : Color.secondary)
                }
            }
        }
        .padding(.vertical, 3)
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
}
