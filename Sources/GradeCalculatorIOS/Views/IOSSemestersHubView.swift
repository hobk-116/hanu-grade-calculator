import SwiftUI
import UIKit
import GradeCalculatorCore

private enum IOSSemestersHubMode: String, CaseIterable, Identifiable {
    case current
    case all

    var id: String { rawValue }

    func localizedTitle(for language: AppLanguage) -> String {
        switch self {
        case .current: return language.pick("Học kỳ này", "Current")
        case .all: return language.pick("Tất cả kỳ", "All Semesters")
        }
    }
}

struct IOSSemestersHubView: View {
    let store: GradeStore
    let updateChecker: AppUpdateChecker
    @Binding var pinnedSemesterID: UUID?
    let referenceDate: Date
    let onSelectSettingsTab: () -> Void
    var reselectTrigger: Int = 0
    var newCourseTrigger: Int = 0
    var focusSearchTrigger: Int = 0

    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @State private var containerWidth: CGFloat = 0
    @State private var hubMode: IOSSemestersHubMode = .current
    @State private var searchText = ""
    @State private var isSearchPresented = false
    @State private var selectedAllModeSemesterID: UUID? = nil
    @State private var navigationPath: [IOSRoute] = []
    @State private var editingSemester: Semester?
    @State private var deletingSemester: Semester?
    @State private var courseSemester: Semester?
    @State private var creatingSemester = false
    @State private var scrollToTopTrigger = 0

    private var isWideMasterDetail: Bool {
        UIDevice.current.userInterfaceIdiom == .pad
            && horizontalSizeClass == .regular
            && containerWidth >= 780
    }

    private var effectiveMode: IOSSemestersHubMode {
        isWideMasterDetail ? .all : hubMode
    }

    var body: some View {
        NavigationStack(path: $navigationPath) {
            Group {
                if effectiveMode == .current {
                    IOSCurrentSemesterView(
                        store: store,
                        pinnedSemesterID: $pinnedSemesterID,
                        referenceDate: referenceDate,
                        navigationPath: $navigationPath,
                        searchText: searchText,
                        header: AnyView(modePicker),
                        scrollToTopTrigger: scrollToTopTrigger,
                        onCreateSemester: { creatingSemester = true },
                        onAddCourse: { courseSemester = $0 }
                    )
                } else {
                    IOSSemesterListView(
                        store: store,
                        updateChecker: updateChecker,
                        pinnedSemesterID: $pinnedSemesterID,
                        referenceDate: referenceDate,
                        onSelectSettingsTab: onSelectSettingsTab,
                        navigationPath: $navigationPath,
                        searchText: searchText,
                        header: isWideMasterDetail ? nil : AnyView(modePicker),
                        scrollToTopTrigger: scrollToTopTrigger,
                        isMasterDetailLayout: isWideMasterDetail && !store.data.semesters.isEmpty,
                        selectedSemesterID: $selectedAllModeSemesterID
                    )
                }
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { containerWidth = $0 }
            .navigationTitle(store.L("Học kỳ", "Semesters"))
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $searchText, isPresented: $isSearchPresented, placement: .navigationBarDrawer(displayMode: .automatic), prompt: store.L("Tìm môn học hoặc mã môn", "Search courses or codes"))
            .toolbar {
                if effectiveMode == .current {
                    ToolbarItem(placement: .topBarLeading) { semesterSelector }
                }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    if store.canUndo {
                        Button { store.undo() } label: { Image(systemName: "arrow.uturn.backward") }
                            .accessibilityLabel(store.L("Hoàn tác", "Undo"))
                    }
                    if effectiveMode == .current {
                        Button { addCourseToCurrentSemester() } label: { Image(systemName: "plus") }
                            .accessibilityLabel(currentSemester == nil ? store.L("Tạo kỳ học mới", "Create New Semester") : store.L("Thêm lớp học", "Add Course"))
                    } else {
                        Menu {
                            Button { addCourseInAllSemesters() } label: {
                                Label(store.L("Lớp học mới", "New Course"), systemImage: "book.closed")
                            }
                            .disabled(store.data.semesters.isEmpty)
                            Button { creatingSemester = true } label: {
                                Label(store.L("Kỳ học mới", "New Semester"), systemImage: "folder.badge.plus")
                            }
                        } label: { Image(systemName: "plus") }
                        .accessibilityLabel(store.L("Thêm kỳ học hoặc lớp học", "Add semester or course"))
                    }
                }
            }
            .navigationDestination(for: IOSRoute.self) { route in
                switch route {
                case .semesterOverview(let id):
                    IOSSemesterOverviewView(
                        store: store, semesterID: id,
                        onOpenCourse: { navigationPath.append(.courseDetail($0)) },
                        onEditSemester: { editingSemester = $0 },
                        onAddCourse: { courseSemester = $0 }
                    )
                case .courseDetail(let id): IOSCourseDetailView(store: store, courseID: id)
                }
            }
            .sheet(isPresented: $creatingSemester) {
                IOSSemesterFormSheet(semester: nil) { name, year, start, end in
                    let created = store.addSemester(name: name, academicYear: year, startDate: start, endDate: end)
                    selectedAllModeSemesterID = created.id
                }
            }
            .sheet(item: $editingSemester) { item in
                IOSSemesterFormSheet(semester: item) { name, year, start, end in
                    store.updateSemester(id: item.id, name: name, academicYear: year, startDate: start, endDate: end)
                }
            }
            .sheet(item: $courseSemester) { semester in
                IOSCourseFormSheet(semesters: store.data.semesters, initialSemesterID: semester.id,
                                   editingCourse: nil, standardPreset: store.data.standardPreset,
                                   shiftSchedules: store.data.shiftSchedules) { payload in
                    if let created = store.addCourse(payload) { navigationPath.append(.courseDetail(created.id)) }
                }
            }
            .confirmationDialog(store.L("Xóa kỳ học?", "Delete Semester?"), isPresented: Binding(isPresent: $deletingSemester), titleVisibility: .visible) {
                Button(store.L("Xóa", "Delete"), role: .destructive) {
                    if let item = deletingSemester { store.deleteSemester(id: item.id) }
                    deletingSemester = nil
                }
                Button(store.L("Hủy", "Cancel"), role: .cancel) { deletingSemester = nil }
            } message: {
                if let item = deletingSemester {
                    Text(store.L("Toàn bộ \(item.courses.count) lớp học trong \"\(item.name)\" sẽ bị xóa.", "All \(item.courses.count) courses in \"\(item.name)\" will be deleted."))
                }
            }
            .onChange(of: reselectTrigger) { _, _ in
                if !navigationPath.isEmpty { navigationPath.removeAll() }
                else { scrollToTopTrigger += 1 }
            }
            .onChange(of: newCourseTrigger) { _, _ in
                if effectiveMode == .current {
                    addCourseToCurrentSemester()
                } else {
                    addCourseInAllSemesters()
                }
            }
            .onChange(of: focusSearchTrigger) { _, _ in
                if !navigationPath.isEmpty { navigationPath.removeAll() }
                isSearchPresented = true
            }
            .onChange(of: store.data.semesters.map(\.id)) { _, ids in
                if let selectedAllModeSemesterID, !ids.contains(selectedAllModeSemesterID) {
                    self.selectedAllModeSemesterID = currentSemester?.id ?? ids.first
                }
            }
        }
    }

    private var modePicker: some View {
        Picker(store.L("Chế độ học kỳ", "Semester View"), selection: $hubMode) {
            ForEach(IOSSemestersHubMode.allCases) { item in
                Text(item.localizedTitle(for: store.language)).tag(item)
            }
        }
        .pickerStyle(.segmented)
        .frame(maxWidth: horizontalSizeClass == .regular ? 300 : .infinity)
    }

    private var semesterSelector: some View {
        Menu {
            Button { pinnedSemesterID = nil } label: {
                if pinnedSemesterID == nil { Label(store.L("Tự động theo thời gian kỳ", "Auto by Semester Dates"), systemImage: "checkmark") }
                else { Text(store.L("Tự động theo thời gian kỳ", "Auto by Semester Dates")) }
            }
            if !store.data.semesters.isEmpty { Divider() }
            ForEach(store.data.semesters) { semester in
                Button { pinnedSemesterID = semester.id } label: {
                    if pinnedSemesterID == semester.id { Label(semester.name, systemImage: "checkmark") }
                    else { Text(semester.name) }
                }
            }
            Divider()
            Button { creatingSemester = true } label: {
                Label(store.L("Thêm kỳ học mới", "Add New Semester"), systemImage: "folder.badge.plus")
            }
            if let semester = currentSemester {
                Button { editingSemester = semester } label: {
                    Label(store.L("Sửa kỳ học này", "Edit This Semester"), systemImage: "pencil")
                }
                Button(role: .destructive) { deletingSemester = semester } label: {
                    Label(store.L("Xóa kỳ học này", "Delete This Semester"), systemImage: "trash")
                }
            }
        } label: {
            Image(systemName: "calendar")
        }
        .accessibilityLabel(store.L("Chọn hoặc quản lý học kỳ", "Select or manage semester"))
    }

    private var currentSemester: Semester? {
        store.currentSemester(referenceDate: referenceDate, preferredID: pinnedSemesterID)
    }

    private var targetSemesterForNewCourse: Semester? {
        selectedAllModeSemesterID.flatMap { store.semester(for: $0) }
            ?? currentSemester
            ?? store.data.semesters.first
    }

    private func addCourseInAllSemesters() {
        guard let semester = targetSemesterForNewCourse else {
            creatingSemester = true
            return
        }
        courseSemester = semester
    }

    private func addCourseToCurrentSemester() {
        guard let semester = currentSemester else {
            creatingSemester = true
            return
        }
        courseSemester = semester
    }
}
