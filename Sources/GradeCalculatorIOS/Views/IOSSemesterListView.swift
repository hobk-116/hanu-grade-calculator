import SwiftUI
import GradeCalculatorCore

struct IOSSemesterListView: View {
    @Bindable var store: GradeStore

    @State private var navigationPath: [IOSRoute] = []
    @State private var collapsedSemesterIDs: Set<UUID> = []
    @State private var searchText = ""
    @State private var showNewSemesterSheet = false
    @State private var editingSemester: Semester?
    @State private var newCourseTargetSemesterID: UUID?
    @State private var showNewCourseSheet = false
    @State private var editingCourse: Course?
    @State private var showSettingsSheet = false
    @State private var semesterPendingDelete: Semester?
    @State private var coursePendingDelete: Course?

    private var trimmedSearch: String {
        searchText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var cumulativeGPA: GPASummary {
        store.cumulativeGPASummary()
    }

    var body: some View {
        NavigationStack(path: $navigationPath) {
            Group {
                if store.data.semesters.isEmpty {
                    emptyHomeView
                } else {
                    semesterListContent
                }
            }
            .navigationTitle("Tính điểm")
            .navigationDestination(for: IOSRoute.self) { route in
                switch route {
                case .semesterOverview(let semesterID):
                    IOSSemesterOverviewView(
                        store: store,
                        semesterID: semesterID,
                        onOpenCourse: { courseID in
                            navigationPath.append(.courseDetail(courseID))
                        },
                        onEditSemester: { semester in
                            editingSemester = semester
                        },
                        onAddCourse: { semester in
                            presentNewCourse(for: semester.id)
                        }
                    )
                case .courseDetail(let courseID):
                    IOSCourseDetailView(store: store, courseID: courseID)
                }
            }
            .searchable(text: $searchText, prompt: "Tìm môn học hoặc mã môn")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        showSettingsSheet = true
                    } label: {
                        Image(systemName: (store.isGistSyncConfigured || store.storageMode.isSynced) ? "icloud" : "slider.horizontal.3")
                    }
                    .accessibilityLabel("Cài đặt Preset và đồng bộ")
                }

                ToolbarItemGroup(placement: .topBarTrailing) {
                    if store.canUndo {
                        Button {
                            store.undo()
                        } label: {
                            Image(systemName: "arrow.uturn.backward")
                        }
                        .accessibilityLabel("Hoàn tác")
                    }

                    Menu {
                        Button {
                            presentNewCourse(for: store.data.semesters.first?.id)
                        } label: {
                            Label("Lớp học mới", systemImage: "book.closed")
                        }
                        .disabled(store.data.semesters.isEmpty)

                        Button {
                            showNewSemesterSheet = true
                        } label: {
                            Label("Kỳ học mới", systemImage: "folder.badge.plus")
                        }
                    } label: {
                        Image(systemName: "plus")
                    }
                    .accessibilityLabel("Thêm kỳ học hoặc lớp học")
                }
            }
            .sheet(isPresented: $showNewSemesterSheet) {
                IOSSemesterFormSheet(semester: nil) { name, year in
                    store.addSemester(name: name, academicYear: year)
                }
            }
            .sheet(item: $editingSemester) { semester in
                IOSSemesterFormSheet(semester: semester) { name, year in
                    store.updateSemester(id: semester.id, name: name, academicYear: year)
                }
            }
            .sheet(isPresented: $showNewCourseSheet) {
                if let fallbackID = newCourseTargetSemesterID ?? store.data.semesters.first?.id {
                    IOSCourseFormSheet(
                        semesters: store.data.semesters,
                        initialSemesterID: fallbackID,
                        editingCourse: nil,
                        standardPreset: store.data.standardPreset
                    ) { payload in
                        if let created = store.addCourse(
                            toSemesterID: payload.semesterID,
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
                        ) {
                            navigationPath.append(.courseDetail(created.id))
                        }
                    }
                }
            }
            .sheet(item: $editingCourse) { course in
                let parentID = store.semester(containingCourseID: course.id)?.id ?? store.data.semesters.first?.id ?? UUID()
                IOSCourseFormSheet(
                    semesters: store.data.semesters,
                    initialSemesterID: parentID,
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
            .sheet(isPresented: $showSettingsSheet) {
                IOSSettingsView(store: store)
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
                Button("Hủy", role: .cancel) { semesterPendingDelete = nil }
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
                Button("Hủy", role: .cancel) { coursePendingDelete = nil }
            } message: {
                if let course = coursePendingDelete {
                    Text("Bạn có chắc muốn xóa lớp \"\(course.name)\"?")
                }
            }
            .alert(
                "Thông báo dữ liệu",
                isPresented: Binding(
                    get: { store.storageWarning != nil },
                    set: { if !$0 { store.storageWarning = nil } }
                )
            ) {
                if store.isPersistenceLocked {
                    Button("Giữ bảo vệ", role: .cancel) { store.storageWarning = nil }
                    Button("Ghi đè bằng dữ liệu mới", role: .destructive) {
                        store.unlockPersistenceAndSave()
                        store.storageWarning = nil
                    }
                } else {
                    Button("Đã hiểu", role: .cancel) { store.storageWarning = nil }
                }
            } message: {
                Text(store.storageWarning ?? "")
            }
        }
    }

    private var emptyHomeView: some View {
        ContentUnavailableView {
            Label("Chưa có kỳ học nào", systemImage: "graduationcap")
        } description: {
            Text("Tạo kỳ học đầu tiên hoặc kết nối thư mục iCloud Drive để tải dữ liệu từ máy Mac.")
        } actions: {
            Button("Chọn thư mục iCloud Drive") {
                showSettingsSheet = true
            }
            .buttonStyle(.borderedProminent)

            Button("Tạo kỳ học mới") {
                showNewSemesterSheet = true
            }
            .buttonStyle(.bordered)
        }
    }

    private var semesterListContent: some View {
        List {
            if trimmedSearch.isEmpty {
                Section {
                    cumulativeSummaryRow
                    syncStatusRow
                }
            }

            ForEach(store.data.semesters) { semester in
                let filtered = matchingCourses(in: semester)
                let isExpanded = !collapsedSemesterIDs.contains(semester.id) || !trimmedSearch.isEmpty

                if trimmedSearch.isEmpty || !filtered.isEmpty {
                    Section {
                        if isExpanded {
                            if semester.courses.isEmpty {
                                Button {
                                    presentNewCourse(for: semester.id)
                                } label: {
                                    Label("Thêm lớp học đầu tiên", systemImage: "plus.circle")
                                        .foregroundStyle(.secondary)
                                }
                            } else {
                                ForEach(filtered) { course in
                                    NavigationLink(value: IOSRoute.courseDetail(course.id)) {
                                        IOSCourseListRow(store: store, course: course)
                                    }
                                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                        Button("Xóa", role: .destructive) {
                                            coursePendingDelete = course
                                        }
                                        Button("Nhân bản") {
                                            _ = store.duplicateCourse(id: course.id)
                                        }
                                        .tint(.indigo)
                                    }
                                    .contextMenu {
                                        Button {
                                            editingCourse = course
                                        } label: {
                                            Label("Sửa thông tin lớp", systemImage: "pencil")
                                        }
                                        Button {
                                            _ = store.duplicateCourse(id: course.id)
                                        } label: {
                                            Label("Nhân bản lớp", systemImage: "doc.on.doc")
                                        }
                                        if store.data.semesters.count > 1 {
                                            Menu("Chuyển sang kỳ khác") {
                                                ForEach(store.data.semesters) { target in
                                                    if target.id != semester.id {
                                                        Button(target.name) {
                                                            store.moveCourse(courseID: course.id, toSemesterID: target.id)
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                        Divider()
                                        Button(role: .destructive) {
                                            coursePendingDelete = course
                                        } label: {
                                            Label("Xóa lớp học", systemImage: "trash")
                                        }
                                    }
                                }
                                .onMove { offsets, destination in
                                    guard trimmedSearch.isEmpty else { return }
                                    store.reorderCourses(
                                        inSemesterID: semester.id,
                                        fromOffsets: offsets,
                                        toOffset: destination
                                    )
                                }
                            }
                        }
                    } header: {
                        semesterSectionHeader(semester, isExpanded: isExpanded)
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .refreshable {
            _ = await store.reloadFromDiskIfChangedAsync()
            _ = await store.syncWithGistNow()
        }
    }

    private var cumulativeSummaryRow: some View {
        HStack(spacing: DesignTokens.spaceM) {
            VStack(alignment: .leading, spacing: 2) {
                Text("GPA tích lũy (Hệ 4)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(cumulativeGPA.gpa4.map { GradeFormatter.formatScore($0, minFractionDigits: 2, maxFractionDigits: 2) } ?? "-")
                    .font(.title.weight(.bold))
                    .monospacedDigit()
                    .contentTransition(.numericText())
            }

            Spacer()

            VStack(alignment: .trailing, spacing: 2) {
                Text("TB hệ 10: \(cumulativeGPA.average10.map { GradeFormatter.formatScore($0, minFractionDigits: 2, maxFractionDigits: 2) } ?? "-")")
                    .font(.subheadline.weight(.semibold))
                    .monospacedDigit()
                Text("\(cumulativeGPA.completedCourseCount)/\(cumulativeGPA.totalCourseCount) môn, \(cumulativeGPA.totalCredits) TC")
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
    }

    private var syncStatusRow: some View {
        Button {
            showSettingsSheet = true
        } label: {
            let isCloudConnected = store.isGistSyncConfigured || store.storageMode.isSynced
            let titleText: String = {
                if store.isGistSyncConfigured {
                    return store.isGistSyncing ? "Đang đồng bộ GitHub Gist…" : "Đồng bộ: GitHub Gist"
                } else if store.storageMode.isSynced {
                    return "Đồng bộ: \(store.storageMode.displayName)"
                } else {
                    return "Chưa bật đồng bộ tự động"
                }
            }()
            let syncedTime = store.isGistSyncConfigured ? store.gistLastSyncedAt : store.lastSyncedAt

            HStack(spacing: 10) {
                Image(systemName: isCloudConnected ? "icloud.fill" : "internaldrive")
                    .foregroundStyle(isCloudConnected ? Color.accentColor : Color.secondary)
                VStack(alignment: .leading, spacing: 1) {
                    Text(titleText)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.primary)
                    if let syncedTime {
                        Text("Cập nhật lúc \(syncedTime.formatted(date: .omitted, time: .shortened))")
                            .font(.caption)
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    } else {
                        Text("Chạm để cấu hình đồng bộ với máy Mac")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func semesterSectionHeader(_ semester: Semester, isExpanded: Bool) -> some View {
        let gpa = store.semesterGPASummary(for: semester)
        return HStack(spacing: 8) {
            Button {
                withAnimation(.easeOut(duration: 0.18)) {
                    if collapsedSemesterIDs.contains(semester.id) {
                        collapsedSemesterIDs.remove(semester.id)
                    } else {
                        collapsedSemesterIDs.insert(semester.id)
                    }
                }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 16)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(semester.name)
                            .font(.headline)
                            .foregroundStyle(.primary)
                        if !semester.academicYear.isEmpty {
                            Text(semester.academicYear)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .frame(minHeight: 36, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Spacer(minLength: 8)

            if let gpa4 = gpa.gpa4 {
                Text("\(GradeFormatter.formatScore(gpa4, minFractionDigits: 2, maxFractionDigits: 2))/4")
                    .font(.caption.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }

            Button {
                navigationPath.append(.semesterOverview(semester.id))
            } label: {
                Label("Tổng quan", systemImage: "square.grid.2x2")
                    .labelStyle(.titleAndIcon)
                    .font(.caption.weight(.medium))
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
        .textCase(nil)
        .contextMenu {
            Button {
                navigationPath.append(.semesterOverview(semester.id))
            } label: {
                Label("Mở tổng quan kỳ", systemImage: "square.grid.2x2")
            }
            Button {
                presentNewCourse(for: semester.id)
            } label: {
                Label("Thêm lớp học", systemImage: "plus")
            }
            Button {
                editingSemester = semester
            } label: {
                Label("Sửa kỳ học", systemImage: "pencil")
            }
            Divider()
            Button(role: .destructive) {
                semesterPendingDelete = semester
            } label: {
                Label("Xóa kỳ học", systemImage: "trash")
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

    private func presentNewCourse(for semesterID: UUID?) {
        newCourseTargetSemesterID = semesterID ?? store.data.semesters.first?.id
        if newCourseTargetSemesterID == nil {
            showNewSemesterSheet = true
        } else {
            showNewCourseSheet = true
        }
    }
}

private struct IOSCourseListRow: View {
    let store: GradeStore
    let course: Course

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(course.name)
                    .font(.body.weight(.medium))
                    .lineLimit(1)

                HStack(spacing: 8) {
                    if course.mode == .gamify {
                        let summary = store.gamifySummary(for: course)
                        if let tier = summary.tier {
                            Circle()
                                .fill(Color(hex: tier.colorHex))
                                .frame(width: 7, height: 7)
                        }
                        Text("\(GradeFormatter.formatScore(course.totalXP, minFractionDigits: 0, maxFractionDigits: 1)) XP")
                            .font(.caption)
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                        if let tier = summary.tier {
                            Text(tier.title)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    } else {
                        Text(componentSummaryLine)
                            .font(.caption)
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }

                    if !course.code.isEmpty {
                        Text(course.code)
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                            .lineLimit(1)
                    }
                }
            }

            Spacer(minLength: 6)

            scoreBadge
        }
        .padding(.vertical, 2)
    }

    @ViewBuilder
    private var scoreBadge: some View {
        if course.mode == .gamify {
            let summary = store.gamifySummary(for: course)
            VStack(alignment: .trailing, spacing: 2) {
                Text(GradeFormatter.formatScore(summary.grade, minFractionDigits: 1, maxFractionDigits: 1))
                    .font(.headline.weight(.semibold))
                    .monospacedDigit()
                if let letter = summary.letterGrade {
                    Text(letter.letter)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(letter.isPassing ? Color.green : Color.orange)
                }
            }
        } else {
            let summary = store.weightedSummary(for: course)
            VStack(alignment: .trailing, spacing: 2) {
                Text(GradeFormatter.formatScore(summary.accumulatedScore, minFractionDigits: 2, maxFractionDigits: 2))
                    .font(.headline.weight(.semibold))
                    .monospacedDigit()
                if let letter = summary.letterGrade {
                    Text(letter.letter)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(letter.isPassing ? Color.green : Color.orange)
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
}
