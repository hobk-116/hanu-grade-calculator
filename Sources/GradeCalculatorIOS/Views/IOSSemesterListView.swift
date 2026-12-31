import SwiftUI
import GradeCalculatorCore
import GradeCalculatorSymbols

struct IOSSemesterListView: View {
    @Bindable var store: GradeStore
    let updateChecker: AppUpdateChecker
    @Binding var pinnedSemesterID: UUID?
    let referenceDate: Date
    let onSelectSettingsTab: () -> Void

    @Binding var navigationPath: [IOSRoute]
    let searchText: String
    var header: AnyView? = nil
    var scrollToTopTrigger: Int = 0
    var isMasterDetailLayout: Bool = false
    @Binding var selectedSemesterID: UUID?

    @State private var expandedSemesterIDs: Set<UUID> = []
    @State private var showNewSemesterSheet = false
    @State private var editingSemester: Semester?
    @State private var newCourseTargetSemesterID: UUID?
    @State private var showNewCourseSheet = false
    @State private var editingCourse: Course?
    @State private var showUpdateSheet = false
    @State private var semesterPendingDelete: Semester?
    @State private var coursePendingDelete: Course?

    private var resolvedSelectedSemesterID: UUID? {
        if let selected = selectedSemesterID, store.semester(for: selected) != nil {
            return selected
        }
        return store.currentSemester(referenceDate: referenceDate, preferredID: pinnedSemesterID)?.id
            ?? store.data.semesters.first?.id
    }

    private var trimmedSearch: String {
        searchText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var cumulativeGPA: GPASummary {
        store.cumulativeGPASummary()
    }

    var body: some View {
        ScrollViewReader { proxy in
            Group {
                if store.data.semesters.isEmpty {
                    ScrollView {
                        VStack(spacing: DesignTokens.spaceS) {
                            if let header { header.id("semester-hub-header") }
                            emptyHomeView
                                .frame(maxWidth: 520)
                                .frame(maxWidth: .infinity)
                        }
                        .padding(DesignTokens.spaceM)
                    }
                } else if isMasterDetailLayout {
                    masterDetailContent
                } else {
                    semesterListContent
                }
            }
            .onAppear {
                if selectedSemesterID == nil {
                    selectedSemesterID = resolvedSelectedSemesterID
                }
            }
            .sheet(isPresented: $showNewSemesterSheet) {
                IOSSemesterFormSheet(semester: nil) { name, year, start, end in
                    store.addSemester(name: name, academicYear: year, startDate: start, endDate: end)
                }
            }
            .sheet(item: $editingSemester) { semester in
                IOSSemesterFormSheet(semester: semester) { name, year, start, end in
                    store.updateSemester(id: semester.id, name: name, academicYear: year, startDate: start, endDate: end)
                }
            }
            .sheet(isPresented: $showNewCourseSheet) {
                if let fallbackID = newCourseTargetSemesterID ?? store.data.semesters.first?.id {
                    IOSCourseFormSheet(
                        semesters: store.data.semesters,
                        initialSemesterID: fallbackID,
                        editingCourse: nil,
                        standardPreset: store.data.standardPreset,
                        shiftSchedules: store.data.shiftSchedules
                    ) { payload in
                        if let created = store.addCourse(payload) {
                            navigationPath.append(.courseDetail(created.id))
                        }
                    }
                }
            }
            .sheet(item: $editingCourse) { course in
                if let parentID = store.semester(containingCourseID: course.id)?.id ?? store.data.semesters.first?.id {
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
            .sheet(isPresented: $showUpdateSheet) {
                IOSUpdateSheet(updateChecker: updateChecker, language: store.language)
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
                Button(store.L("Hủy", "Cancel"), role: .cancel) { semesterPendingDelete = nil }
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
                Button(store.L("Hủy", "Cancel"), role: .cancel) { coursePendingDelete = nil }
            } message: {
                if let course = coursePendingDelete {
                    Text(store.L("Bạn có chắc muốn xóa lớp \"\(course.name)\"?", "Are you sure you want to delete \"\(course.name)\"?"))
                }
            }
            .alert(
                store.L("Thông báo dữ liệu", "Data Notice"),
                isPresented: Binding(isPresent: $store.storageWarning)
            ) {
                if store.isPersistenceLocked {
                    Button(store.L("Giữ bảo vệ", "Keep Protected"), role: .cancel) { store.storageWarning = nil }
                    Button(store.L("Ghi đè bằng dữ liệu mới", "Overwrite with New Data"), role: .destructive) {
                        store.unlockPersistenceAndSave()
                        store.storageWarning = nil
                    }
                } else {
                    Button(store.L("Đã hiểu", "OK"), role: .cancel) { store.storageWarning = nil }
                }
            } message: {
                Text(store.storageWarning ?? "")
            }
            .onChange(of: scrollToTopTrigger) { _, _ in
                withAnimation { proxy.scrollTo("semester-list-top", anchor: .top) }
            }
        }
    }

    private var emptyHomeView: some View {
        ContentUnavailableView {
            Label(store.L("Chưa có kỳ học nào", "No Semesters Yet"), systemImage: "graduationcap")
        } description: {
            Text(store.L(
                "Tạo kỳ học đầu tiên hoặc thiết lập đồng bộ đám mây để tải dữ liệu từ máy khác.",
                "Create your first semester or set up cloud sync to load data from another device."
            ))
        } actions: {
            Button(store.L("Cài đặt đồng bộ", "Sync Settings")) {
                onSelectSettingsTab()
            }
            .buttonStyle(.borderedProminent)

            Button(store.L("Tạo kỳ học mới", "Create New Semester")) {
                showNewSemesterSheet = true
            }
            .buttonStyle(.bordered)
        }
    }

    private var masterDetailContent: some View {
        let activeID = resolvedSelectedSemesterID
        return HStack(spacing: 0) {
            List {
                if let header {
                    Section {
                        header.id("semester-hub-header")
                            .frame(maxWidth: .infinity)
                            .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                    }
                }

                if trimmedSearch.isEmpty {
                    Section {
                        cumulativeSummaryRow
                            .id("semester-list-top")
                        syncStatusRow
                        if updateChecker.hasUnignoredUpdate, let release = updateChecker.availableRelease {
                            Button { showUpdateSheet = true } label: {
                                HStack {
                                    Label(store.L(
                                        "Có phiên bản mới \(release.version.releaseString)",
                                        "Update available: \(release.version.releaseString)"
                                    ), systemImage: "arrow.down.circle.fill")
                                    Spacer()
                                    Image(systemName: "chevron.right").foregroundStyle(.secondary)
                                }
                                .monospacedDigit()
                                .foregroundStyle(Color.accentColor)
                            }
                        }
                    }
                }

                Section(store.L("Các kỳ học", "Semesters")) {
                    ForEach(Array(store.data.semesters.enumerated()), id: \.element.id) { index, semester in
                        let filtered = matchingCourses(in: semester)
                        if trimmedSearch.isEmpty || !filtered.isEmpty {
                            let isSelected = activeID == semester.id
                            let gpa = store.semesterGPASummary(for: semester)
                            let isCurrent = store.currentSemester(referenceDate: referenceDate, preferredID: pinnedSemesterID)?.id == semester.id

                            VStack(alignment: .leading, spacing: 4) {
                                Button {
                                    selectedSemesterID = semester.id
                                } label: {
                                    VStack(alignment: .leading, spacing: 4) {
                                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                                            Text(semester.name)
                                                .font(.headline)
                                                .foregroundStyle(.primary)
                                            if isCurrent {
                                                Text(store.L("Hiện tại", "Current"))
                                                    .font(.caption2.weight(.semibold))
                                                    .padding(.horizontal, 6)
                                                    .padding(.vertical, 2)
                                                    .background(Color.accentColor.opacity(0.14), in: Capsule())
                                                    .foregroundStyle(Color.accentColor)
                                            }
                                            Spacer()
                                            Text(gpa.gpa4.map { GradeFormatter.formatScore($0, minFractionDigits: 2, maxFractionDigits: 2) } ?? "-")
                                                .font(.subheadline.weight(.semibold))
                                                .monospacedDigit()
                                                .foregroundStyle(.secondary)
                                        }

                                        Text(store.L(
                                            "\(semester.courses.count) lớp · \(gpa.totalCredits) tín chỉ",
                                            "\(semester.courses.count) courses · \(gpa.totalCredits) cr"
                                        ))
                                        .font(.caption)
                                        .monospacedDigit()
                                        .foregroundStyle(.secondary)
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)

                                if !trimmedSearch.isEmpty {
                                    ForEach(filtered) { course in
                                        Button {
                                            selectedSemesterID = semester.id
                                            navigationPath.append(.courseDetail(course.id))
                                        } label: {
                                            HStack(spacing: 6) {
                                                AppSymbolImage(course.resolvedSymbolName)
                                                    .font(.caption)
                                                    .foregroundStyle(Color.accentColor)
                                                    .frame(width: 14)
                                                Text(course.name)
                                                    .font(.caption.weight(.medium))
                                                    .foregroundStyle(.primary)
                                                    .lineLimit(1)
                                            }
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                            .padding(.vertical, 3)
                                            .contentShape(Rectangle())
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                            }
                            .padding(.vertical, 4)
                            .padding(.horizontal, 6)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(
                                isSelected ? Color.accentColor.opacity(0.12) : Color.clear,
                                in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                            )
                            .iosHoverHighlight(cornerRadius: 8)
                            .id(!trimmedSearch.isEmpty && index == 0 ? "semester-list-top" : nil)
                            .contextMenu {
                                semesterContextMenu(semester)
                            }
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .listSectionSpacing(12)
            .frame(width: 320)

            Divider()

            if let activeID {
                IOSSemesterOverviewView(
                    store: store,
                    semesterID: activeID,
                    onOpenCourse: { navigationPath.append(.courseDetail($0)) },
                    onEditSemester: { editingSemester = $0 },
                    onAddCourse: { presentNewCourse(for: $0.id) },
                    searchText: searchText,
                    isEmbeddedInHub: true,
                    scrollToTopTrigger: scrollToTopTrigger
                )
                .id(activeID)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(Color(uiColor: .systemGroupedBackground))
    }

    private var semesterListContent: some View {
        List {
            if let header {
                Section {
                    header.id("semester-list-top")
                        .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                }
            }
            if trimmedSearch.isEmpty {
                Section {
                    cumulativeSummaryRow
                        .id(header == nil ? "semester-list-top" : nil)
                    syncStatusRow
                    if updateChecker.hasUnignoredUpdate, let release = updateChecker.availableRelease {
                        Button { showUpdateSheet = true } label: {
                            HStack {
                                Label(store.L(
                                    "Có phiên bản mới \(release.version.releaseString)",
                                    "Update available: \(release.version.releaseString)"
                                ), systemImage: "arrow.down.circle.fill")
                                Spacer()
                                Image(systemName: "chevron.right").foregroundStyle(.secondary)
                            }
                            .monospacedDigit()
                            .foregroundStyle(Color.accentColor)
                        }
                    }
                }
            }

            ForEach(Array(store.data.semesters.enumerated()), id: \.element.id) { index, semester in
                let filtered = matchingCourses(in: semester)
                let isExpanded = expandedSemesterIDs.contains(semester.id) || !trimmedSearch.isEmpty

                if trimmedSearch.isEmpty || !filtered.isEmpty {
                    Section {
                        semesterToggleCardRow(semester, isExpanded: isExpanded)

                        if isExpanded {
                            if semester.courses.isEmpty {
                                Button {
                                    presentNewCourse(for: semester.id)
                                } label: {
                                    Label(store.L("Thêm lớp học đầu tiên", "Add First Course"), systemImage: "plus.circle")
                                        .foregroundStyle(.secondary)
                                }
                            } else {
                                ForEach(filtered) { course in
                                    NavigationLink(value: IOSRoute.courseDetail(course.id)) {
                                        IOSCourseListRow(store: store, course: course)
                                    }
                                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                        Button(store.L("Xóa", "Delete"), role: .destructive) {
                                            coursePendingDelete = course
                                        }
                                        Button(store.L("Nhân bản", "Duplicate")) {
                                            _ = store.duplicateCourse(id: course.id)
                                        }
                                        .tint(.indigo)
                                    }
                                    .contextMenu {
                                        Button {
                                            editingCourse = course
                                        } label: {
                                            Label(store.L("Sửa thông tin lớp", "Edit Course"), systemImage: "pencil")
                                        }
                                        Button {
                                            _ = store.duplicateCourse(id: course.id)
                                        } label: {
                                            Label(store.L("Nhân bản lớp", "Duplicate Course"), systemImage: "doc.on.doc")
                                        }
                                        if store.data.semesters.count > 1 {
                                            Menu(store.L("Chuyển sang kỳ khác", "Move to Semester")) {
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
                                            Label(store.L("Xóa lớp học", "Delete Course"), systemImage: "trash")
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
                        if index == 0 {
                            Text(store.L("Các kỳ học", "Semesters"))
                        }
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .listSectionSpacing(14)
        .refreshable {
            _ = await store.syncWithCloudNow(trigger: .pullToRefresh)
        }
    }

    private var cumulativeSummaryRow: some View {
        HStack(spacing: DesignTokens.spaceM) {
            VStack(alignment: .leading, spacing: 2) {
                Text(store.L("GPA tích lũy (Hệ 4)", "Cumulative GPA (4.0)"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(cumulativeGPA.gpa4.map { GradeFormatter.formatScore($0, minFractionDigits: 2, maxFractionDigits: 2) } ?? "-")
                    .font(.title.weight(.bold))
                    .monospacedDigit()
                    .contentTransition(.numericText())
            }

            Spacer()

            VStack(alignment: .trailing, spacing: 2) {
                Text(store.L(
                    "TB hệ 10: \(cumulativeGPA.average10.map { GradeFormatter.formatScore($0, minFractionDigits: 2, maxFractionDigits: 2) } ?? "-")",
                    "Avg (10.0): \(cumulativeGPA.average10.map { GradeFormatter.formatScore($0, minFractionDigits: 2, maxFractionDigits: 2) } ?? "-")"
                ))
                    .font(.subheadline.weight(.semibold))
                    .monospacedDigit()
                Text(store.L(
                    "\(cumulativeGPA.gradedCredits) TC đã học, \(cumulativeGPA.passedCredits) TC đã tích lũy",
                    "\(cumulativeGPA.gradedCredits) attempted cr, \(cumulativeGPA.passedCredits) earned cr"
                ))
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.trailing)
            }
        }
        .padding(.vertical, DesignTokens.spaceXS)
    }

    private var syncStatusRow: some View {
        Button {
            onSelectSettingsTab()
        } label: {
            let titleText = iosCloudTitle(store)
            let syncedTime = store.isCloudSyncConfigured ? store.cloudLastSyncedAt : nil

            HStack(spacing: 10) {
                AppSymbolImage(iosCloudSymbol(store.cloudSyncState))
                    .foregroundStyle(iosCloudColor(store.cloudSyncState))
                VStack(alignment: .leading, spacing: 1) {
                    Text(titleText)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.primary)
                    if let syncedTime {
                        Text(store.L(
                            "Cập nhật lúc \(syncedTime.formatted(Date.FormatStyle(date: .omitted, time: .shortened).locale(store.language.locale)))",
                            "Updated at \(syncedTime.formatted(Date.FormatStyle(date: .omitted, time: .shortened).locale(store.language.locale)))"
                        ))
                            .font(.caption)
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    } else {
                        Text(store.L("Chạm để cấu hình đồng bộ với máy Mac", "Tap to set up sync with your Mac"))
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

    private func semesterToggleCardRow(_ semester: Semester, isExpanded: Bool) -> some View {
        let gpa = store.semesterGPASummary(for: semester)
        let isCurrent = store.currentSemester(referenceDate: referenceDate, preferredID: pinnedSemesterID)?.id == semester.id
        return VStack(alignment: .leading, spacing: 6) {
            Button {
                guard trimmedSearch.isEmpty else { return }
                withAnimation(.snappy(duration: 0.25)) {
                    if expandedSemesterIDs.contains(semester.id) {
                        expandedSemesterIDs.remove(semester.id)
                    } else {
                        expandedSemesterIDs.insert(semester.id)
                    }
                }
            } label: {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .firstTextBaseline, spacing: DesignTokens.spaceS) {
                        HStack(alignment: .firstTextBaseline, spacing: DesignTokens.spaceS) {
                            Text(semester.name)
                                .font(.headline)
                                .foregroundStyle(.primary)
                            if isCurrent {
                                Text(store.L("Học kỳ này", "Current"))
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(Color.accentColor)
                            }
                        }
                        Spacer(minLength: DesignTokens.spaceS)
                        HStack(alignment: .center, spacing: 6) {
                            Text(gpa.gpa4.map { GradeFormatter.formatScore($0, minFractionDigits: 2, maxFractionDigits: 2) } ?? "-")
                                .font(.headline.weight(.semibold))
                                .monospacedDigit()
                                .foregroundStyle(.primary)
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.tertiary)
                                .rotationEffect(.degrees(isExpanded ? 90 : 0))
                        }
                    }

                    if !semester.academicYear.isEmpty {
                        Text(semester.academicYear)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }

                    if let dates = semester.formattedDateRange(for: store.language) {
                        Text(dates)
                            .font(.subheadline)
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel([semester.name, "GPA \(gpa.gpa4.map { GradeFormatter.formatScore($0, minFractionDigits: 2, maxFractionDigits: 2) } ?? "-")", semester.academicYear, semester.formattedDateRange(for: store.language) ?? ""].filter { !$0.isEmpty }.joined(separator: ", "))
            .accessibilityValue(isExpanded ? store.L("Đang mở", "Expanded") : store.L("Đang thu gọn", "Collapsed"))

            HStack(alignment: .center, spacing: DesignTokens.spaceS) {
                Text(store.L(
                    "\(semester.courses.count) lớp, \(gpa.totalCredits) tín chỉ",
                    "\(semester.courses.count) courses, \(gpa.totalCredits) credits"
                ))
                    .font(.subheadline)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)

                Spacer(minLength: DesignTokens.spaceS)

                Button {
                    navigationPath.append(.semesterOverview(semester.id))
                } label: {
                    Label(store.L("Tổng quan", "Overview"), systemImage: "square.grid.2x2")
                        .font(.subheadline.weight(.medium))
                }
                .buttonStyle(.bordered)
                .controlSize(.regular)
                .frame(minHeight: 44)
            }
            .padding(.top, 2)
        }
        .padding(.vertical, DesignTokens.spaceXS)
        .contextMenu {
            semesterContextMenu(semester)
        }
    }

    @ViewBuilder
    private func semesterContextMenu(_ semester: Semester) -> some View {
        if !isMasterDetailLayout {
            Button {
                navigationPath.append(.semesterOverview(semester.id))
            } label: {
                Label(store.L("Mở tổng quan kỳ", "Open Semester Overview"), systemImage: "square.grid.2x2")
            }
        }
        if pinnedSemesterID == semester.id {
            Button {
                pinnedSemesterID = nil
            } label: {
                Label(store.L("Tự động theo thời gian kỳ", "Auto by Semester Dates"), systemImage: "calendar")
            }
        } else {
            Button {
                pinnedSemesterID = semester.id
            } label: {
                Label(store.L("Đặt làm học kỳ này", "Set as Current Semester"), systemImage: "calendar.badge.checkmark")
            }
        }
        Button {
            presentNewCourse(for: semester.id)
        } label: {
            Label(store.L("Thêm lớp học", "Add Course"), systemImage: "plus")
        }
        Button {
            showNewSemesterSheet = true
        } label: {
            Label(store.L("Thêm kỳ học mới", "Add New Semester"), systemImage: "folder.badge.plus")
        }
        Button {
            editingSemester = semester
        } label: {
            Label(store.L("Sửa kỳ học", "Edit Semester"), systemImage: "pencil")
        }
        Divider()
        Button(role: .destructive) {
            semesterPendingDelete = semester
        } label: {
            Label(store.L("Xóa kỳ học", "Delete Semester"), systemImage: "trash")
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

    private func presentNewCourse(for semesterID: UUID?) {
        newCourseTargetSemesterID = semesterID ?? store.data.semesters.first?.id
        if newCourseTargetSemesterID == nil {
            showNewSemesterSheet = true
        } else {
            showNewCourseSheet = true
        }
    }
}
