import SwiftUI
import GradeCalculatorCore
import GradeCalculatorSymbols

private enum SidebarSelection: Hashable {
    case dashboard
    case schedule
    case semester(UUID)
    case course(UUID)
}

struct SidebarView: View {
    @Bindable var store: GradeStore
    let onAddSemester: () -> Void
    let onEditSemester: (Semester) -> Void
    let onAddCourse: (Semester) -> Void
    let onEditProfile: () -> Void

    @State private var semesterPendingDelete: Semester?
    @State private var coursePendingDelete: Course?
    @State private var searchText: String = ""
    @State private var dropTargetSemesterID: UUID?
    @State private var expandedSemesterIDs: Set<UUID> = []
    @State private var didInitializeExpansion = false
    @State private var isSearchPresented = false

    private var trimmedSearch: String {
        searchText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var needsAttentionCount: Int {
        store.dashboardAgenda().needsAttention.count
    }

    var body: some View {
        ScrollViewReader { proxy in
            List(selection: Binding<SidebarSelection?>(
                get: {
                    switch store.activeSection {
                    case .dashboard:
                        return .dashboard
                    case .schedule:
                        return .schedule
                    case .curriculum:
                        if let courseID = store.selectedCourseID {
                            return .course(courseID)
                        }
                        if let semesterID = store.selectedSemesterID {
                            return .semester(semesterID)
                        }
                        return nil
                    }
                },
                set: { newValue in
                    switch newValue {
                    case .dashboard:
                        store.selectDashboard()
                    case .schedule:
                        store.selectSchedule()
                    case .course(let id):
                        store.selectCourse(id: id)
                    case .semester(let id):
                        store.selectSemester(id: id)
                    case nil:
                        break
                    }
                }
            )) {
                Section {
                    Button(action: onEditProfile) {
                        HStack(spacing: DesignTokens.spaceS) {
                            AppSymbolImage("doc.person")
                                .font(.title2)
                                .foregroundStyle(Color.accentColor)
                            VStack(alignment: .leading, spacing: 1) {
                                let name = store.data.studentProfile.fullName.trimmingCharacters(in: .whitespacesAndNewlines)
                                Text(name.isEmpty ? store.L("Thiết lập hồ sơ SV", "Set Up Student Profile") : name)
                                    .font(.callout.weight(.semibold))
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)
                                Text(store.data.studentProfile.subtitleLine ?? store.L("MSSV, Lớp hành chính", "Student ID, Class"))
                                    .font(.caption)
                                    .monospacedDigit()
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            Spacer(minLength: 0)
                            Image(systemName: "chevron.right")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.tertiary)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 6)
                        .background(
                            Color.primary.opacity(0.045),
                            in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                        )
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .listRowBackground(Color.clear)
                }

                Section(store.L("Tổng quan", "Overview")) {
                    HStack {
                        Label(store.L("Bảng điều khiển", "Dashboard"), systemImage: "rectangle.grid.2x2")
                        Spacer()
                        if needsAttentionCount > 0 {
                            Text("\(needsAttentionCount)")
                                .font(.caption.bold())
                                .monospacedDigit()
                                .foregroundStyle(.white)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 1)
                                .background(Color.orange, in: Capsule())
                        }
                    }
                    .tag(SidebarSelection.dashboard)

                    Label(store.L("Lịch biểu", "Schedule"), systemImage: "calendar")
                        .tag(SidebarSelection.schedule)
                }

                let todayStart = Calendar.current.startOfDay(for: Date())
                let visibleSemesters = store.data.semesters.filter {
                    trimmedSearch.isEmpty || !matchingCourses(in: $0).isEmpty
                }
                let activeSemesters = visibleSemesters.filter { !isArchivedSemester($0, todayStart: todayStart) }
                let archivedSemesters = Array(
                    visibleSemesters
                        .filter { isArchivedSemester($0, todayStart: todayStart) }
                        .reversed()
                )

                if !activeSemesters.isEmpty {
                    Section(store.L("Học kỳ hiện tại", "Current & Upcoming")) {
                        semesterRows(activeSemesters)
                    }
                }

                if !archivedSemesters.isEmpty {
                    Section(store.L("Lưu trữ", "Archive")) {
                        semesterRows(archivedSemesters)
                    }
                }
            }
            .listStyle(.sidebar)
            .searchable(
                text: $searchText,
                isPresented: $isSearchPresented,
                placement: .sidebar,
                prompt: store.L("Tìm môn học", "Search courses")
            )
            .onReceive(NotificationCenter.default.publisher(for: .requestSearchCourses)) { _ in
                isSearchPresented = true
            }
            .onAppear {
                guard !didInitializeExpansion else { return }
                didInitializeExpansion = true
                let now = Date()
                let openIDs = Set(store.data.semesters.filter { $0.contains(date: now) }.map(\.id))
                expandedSemesterIDs = openIDs
                if store.activeSection == .curriculum,
                   let targetID = store.data.semesters.first(where: { openIDs.contains($0.id) })?.id
                    ?? store.selectedSemesterID {
                    DispatchQueue.main.async {
                        proxy.scrollTo(SidebarSelection.semester(targetID), anchor: .top)
                    }
                }
            }
            .onDeleteCommand {
                coursePendingDelete = store.course(for: store.selectedCourseID)
            }
            .safeAreaInset(edge: .bottom) {
                HStack {
                    Button(action: onAddSemester) {
                        Label(store.L("Kỳ học mới", "New Semester"), systemImage: "folder.badge.plus")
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
        }
        .confirmationDialog(
            store.L("Xóa kỳ học?", "Delete Semester?"),
            isPresented: Binding(isPresent: $semesterPendingDelete),
            titleVisibility: .visible
        ) {
            Button(store.L("Xóa", "Delete"), role: .destructive) {
                if let semester = semesterPendingDelete {
                    store.deleteSemester(id: semester.id)
                }
                semesterPendingDelete = nil
            }
            Button(store.L("Hủy", "Cancel"), role: .cancel) {
                semesterPendingDelete = nil
            }
        } message: {
            if let semester = semesterPendingDelete {
                Text(store.L(
                    "Toàn bộ \(semester.courses.count) lớp học trong \"\(semester.name)\" sẽ bị xóa.",
                    "All \(semester.courses.count) courses in \"\(semester.name)\" will be deleted."
                ))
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

    private func matchingCourses(in semester: Semester) -> [Course] {
        guard !trimmedSearch.isEmpty else { return semester.courses }
        return semester.courses.filter { course in
            course.name.localizedCaseInsensitiveContains(trimmedSearch) ||
            course.code.localizedCaseInsensitiveContains(trimmedSearch) ||
            course.alias.localizedCaseInsensitiveContains(trimmedSearch) ||
            course.events.contains(where: { $0.title.localizedCaseInsensitiveContains(trimmedSearch) })
        }
    }

    private func toggleSemesterExpanded(_ semesterID: UUID) {
        withAnimation(.easeOut(duration: 0.16)) {
            if expandedSemesterIDs.contains(semesterID) {
                expandedSemesterIDs.remove(semesterID)
            } else {
                expandedSemesterIDs.insert(semesterID)
            }
        }
    }

    private func isArchivedSemester(_ semester: Semester, todayStart: Date) -> Bool {
        guard let endDate = semester.endDate else { return false }
        return Calendar.current.startOfDay(for: endDate) < todayStart
    }

    @ViewBuilder
    private func semesterRows(_ semesters: [Semester]) -> some View {
        ForEach(semesters) { semester in
            let filteredCourses = matchingCourses(in: semester)
            let isExpanded = expandedSemesterIDs.contains(semester.id) || !trimmedSearch.isEmpty
            semesterHeaderRow(semester)
                .tag(SidebarSelection.semester(semester.id))
                .id(SidebarSelection.semester(semester.id))

            if isExpanded {
                if semester.courses.isEmpty {
                    Button {
                        onAddCourse(semester)
                    } label: {
                        Label(store.L("Thêm lớp đầu tiên", "Add First Course"), systemImage: "plus.circle")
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
                            Button(store.L("Nhân bản lớp", "Duplicate Course")) {
                                _ = store.duplicateCourse(id: course.id)
                            }
                            if store.data.semesters.count > 1 {
                                Menu(store.L("Chuyển sang kỳ khác", "Move to Semester")) {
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
                            Button(store.L("Xóa lớp học", "Delete Course"), role: .destructive) {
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

    private func semesterHeaderRow(_ semester: Semester) -> some View {
        let isDashboardActive = store.activeSection == .curriculum && store.selectedCourseID == nil && store.selectedSemesterID == semester.id
        let isDropTarget = dropTargetSemesterID == semester.id
        let isCollapsed = !expandedSemesterIDs.contains(semester.id) && trimmedSearch.isEmpty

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
            .help(isCollapsed ? store.L("Mở rộng \(semester.name)", "Expand \(semester.name)") : store.L("Thu gọn \(semester.name)", "Collapse \(semester.name)"))
            .accessibilityLabel(isCollapsed ? store.L("Mở rộng \(semester.name)", "Expand \(semester.name)") : store.L("Thu gọn \(semester.name)", "Collapse \(semester.name)"))

            let isCurrentSemester = semester.contains(date: Date())
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 6) {
                    Text(semester.name)
                        .font(.headline.weight(.semibold))
                        .lineLimit(1)
                    if isCurrentSemester {
                        Circle()
                            .fill(isDashboardActive ? Color.white.opacity(0.95) : Color.accentColor)
                            .frame(width: 6, height: 6)
                            .accessibilityLabel(store.L("Học kỳ hiện tại", "Current semester"))
                    }
                }
                if !semester.academicYear.isEmpty {
                    Text(semester.academicYear)
                        .font(.caption2)
                        .monospacedDigit()
                        .foregroundStyle(isDashboardActive ? AnyShapeStyle(Color.primary.opacity(0.8)) : AnyShapeStyle(Color.secondary))
                }
            }
            Spacer()
            Text("\(semester.courses.count)")
                .font(.caption.weight(.medium))
                .monospacedDigit()
                .foregroundStyle(isDashboardActive ? AnyShapeStyle(Color.primary.opacity(0.85)) : AnyShapeStyle(Color.secondary))
        }
        .padding(.vertical, 3)
        .padding(.horizontal, 4)
        .background(
            RoundedRectangle(cornerRadius: 6)
                .fill(isDropTarget ? Color.accentColor.opacity(0.18) : Color.clear)
        )
        .contentShape(Rectangle())
        .help(store.L("Xem tổng quan \(semester.name)", "View overview for \(semester.name)"))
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
            Button(isCollapsed ? store.L("Mở rộng danh sách", "Expand List") : store.L("Thu gọn danh sách", "Collapse List")) {
                toggleSemesterExpanded(semester.id)
            }
            Button(store.L("Xem tổng quan kỳ", "Semester Overview")) {
                store.selectSemester(id: semester.id)
            }
            Button(store.L("Thêm lớp học", "Add Course")) {
                onAddCourse(semester)
            }
            Button(store.L("Sửa kỳ học", "Edit Semester")) {
                onEditSemester(semester)
            }
            Divider()
            Button(store.L("Xóa kỳ học", "Delete Semester"), role: .destructive) {
                semesterPendingDelete = semester
            }
        }
    }
}

private struct SidebarCourseRow: View {
    let store: GradeStore
    let course: Course

    private var isSelected: Bool {
        store.activeSection == .curriculum && store.selectedCourseID == course.id
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                AppSymbolImage(course.resolvedSymbolName)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(isSelected ? Color.primary : Color.secondary)
                    .frame(width: 15, alignment: .center)
                    .accessibilityHidden(true)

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
                    Text("\(GradeFormatter.formatScore(course.totalXP, minFractionDigits: 0, maxFractionDigits: 1)) EXP")
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(isSelected ? Color.primary.opacity(0.9) : Color.secondary)

                    if let tier = summary.tier {
                        Text(tier.localizedTitle(for: store.language))
                            .font(.caption)
                            .lineLimit(1)
                            .foregroundStyle(isSelected ? Color.primary.opacity(0.85) : Color.secondary)
                    }
                } else {
                    Text(GradeFormatter.componentSummaryLine(for: course))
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

}
