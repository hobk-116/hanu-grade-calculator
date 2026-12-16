import SwiftUI
import GradeCalculatorCore

struct MainSplitView: View {
    @Bindable var store: GradeStore
    @Bindable var updateChecker: AppUpdateChecker
    @Bindable var updateCoordinator: MacUpdateCoordinator
    @Binding var showUpdateSheet: Bool
    @Binding var showNewSemesterSheet: Bool
    @Binding var showNewCourseSheet: Bool
    @Binding var showPresetSettingsSheet: Bool

    @State private var targetSemesterForNewCourse: Semester?
    @State private var editingSemester: Semester?

    var body: some View {
        NavigationSplitView {
            SidebarView(
                store: store,
                onAddSemester: { showNewSemesterSheet = true },
                onEditSemester: { semester in editingSemester = semester },
                onAddCourse: { semester in
                    presentNewCourseSheet(for: semester)
                }
            )
            .navigationSplitViewColumnWidth(min: 240, ideal: 270, max: 340)
        } detail: {
            if let course = store.course(for: store.selectedCourseID),
               let semester = store.semester(containingCourseID: course.id) {
                CourseDetailView(store: store, course: course, semester: semester)
                    .id(course.id)
            } else if let semester = store.semester(for: store.selectedSemesterID) {
                SemesterDashboardView(
                    store: store,
                    semester: semester,
                    onAddCourse: { presentNewCourseSheet(for: semester) },
                    onEditSemester: { editingSemester = semester }
                )
                .id(semester.id)
            } else {
                emptyStateView
            }
        }
        .toolbarBackground(.hidden, for: .windowToolbar)
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                if updateChecker.hasUnignoredUpdate {
                    Button { showUpdateSheet = true } label: {
                        Label(store.L("Có bản cập nhật", "Update Available"), systemImage: "arrow.down.circle.fill")
                            .foregroundStyle(Color.accentColor)
                    }
                    .help(store.L("Có bản cập nhật", "Update Available"))
                }
                Button {
                    presentNewCourseSheet()
                } label: {
                    Label(store.L("Thêm lớp học", "Add Course"), systemImage: "plus")
                }
                .help(store.L("Thêm lớp học mới (⌘N)", "Add New Course (⌘N)"))

                Button {
                    showPresetSettingsSheet = true
                } label: {
                    Label(store.L("Cài đặt", "Settings"), systemImage: "gearshape")
                }
                .help(store.L("Cài đặt ứng dụng (⌘,)", "App Settings (⌘,)"))
            }
        }
        .sheet(isPresented: $showNewSemesterSheet) {
            SemesterFormSheet(semester: nil) { name, academicYear, startDate, endDate in
                store.addSemester(name: name, academicYear: academicYear, startDate: startDate, endDate: endDate)
            }
        }
        .sheet(item: $editingSemester) { semester in
            SemesterFormSheet(semester: semester) { name, academicYear, startDate, endDate in
                store.updateSemester(id: semester.id, name: name, academicYear: academicYear, startDate: startDate, endDate: endDate)
            }
        }
        .sheet(isPresented: $showNewCourseSheet, onDismiss: {
            targetSemesterForNewCourse = nil
        }) {
            let defaultSemester = store.data.semesters.first(where: { $0.id == targetSemesterForNewCourse?.id })
                ?? store.semester(containingCourseID: store.selectedCourseID)
                ?? store.data.semesters.first
            if let defaultSemester {
                CourseFormSheet(
                    semesters: store.data.semesters,
                    initialSemesterID: defaultSemester.id,
                    editingCourse: nil,
                    standardPreset: store.data.standardPreset
                ) { payload in
                    store.addCourse(payload)
                }
            }
        }
        .sheet(isPresented: $showPresetSettingsSheet) {
            PresetSettingsView(
                store: store,
                updateChecker: updateChecker,
                updateCoordinator: updateCoordinator,
                allowsClose: true
            )
        }
        .sheet(isPresented: $showUpdateSheet) {
            UpdateAvailableSheet(store: store, updateChecker: updateChecker, updateCoordinator: updateCoordinator)
        }
        .onReceive(NotificationCenter.default.publisher(for: .requestNewCourse)) { _ in
            presentNewCourseSheet()
        }
        .alert(
            store.L("Thông báo dữ liệu", "Data Notice"),
            isPresented: Binding(isPresent: $store.storageWarning)
        ) {
            if store.isPersistenceLocked {
                Button(store.L("Giữ bảo vệ (không ghi đè)", "Keep Protected (Do Not Overwrite)"), role: .cancel) {
                    store.storageWarning = nil
                }
                Button(store.L("Ghi đè bằng dữ liệu mới", "Overwrite with New Data"), role: .destructive) {
                    store.unlockPersistenceAndSave()
                    store.storageWarning = nil
                }
            } else {
                Button(store.L("Đã hiểu", "OK"), role: .cancel) {
                    store.storageWarning = nil
                }
            }
        } message: {
            Text(store.storageWarning ?? "")
        }
    }

    @ViewBuilder
    private var emptyStateView: some View {
        VStack(spacing: 14) {
            if store.data.semesters.isEmpty {
                Image(systemName: "graduationcap")
                    .font(.system(size: 36, weight: .regular))
                    .foregroundStyle(.secondary)
                Text(store.L("Chưa có kỳ học nào", "No Semesters Yet"))
                    .font(.title3.weight(.semibold))
                Text(store.L(
                    "Tạo kỳ học đầu tiên để bắt đầu theo dõi các lớp và tính điểm thành phần.",
                    "Create your first semester to start tracking courses and grades."
                ))
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 340)
                Button(store.L("Tạo kỳ học mới", "Create New Semester")) {
                    showNewSemesterSheet = true
                }
                .buttonStyle(.borderedProminent)
            } else {
                Image(systemName: "square.text.square")
                    .font(.system(size: 36, weight: .regular))
                    .foregroundStyle(.secondary)
                Text(store.L("Chọn hoặc tạo một lớp học", "Select or Create a Course"))
                    .font(.title3.weight(.semibold))
                Text(store.L(
                    "Chọn lớp ở thanh bên trái hoặc thêm lớp mới vào kỳ học hiện có.",
                    "Select a course from the sidebar or add a new course to the current semester."
                ))
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 340)
                Button(store.L("Thêm lớp học mới", "Add New Course")) {
                    presentNewCourseSheet()
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(32)
    }

    private func presentNewCourseSheet(for semester: Semester? = nil) {
        targetSemesterForNewCourse = store.data.semesters.first(where: { $0.id == semester?.id })
            ?? store.semester(containingCourseID: store.selectedCourseID)
            ?? store.semester(for: store.selectedSemesterID)
            ?? store.data.semesters.first
        if targetSemesterForNewCourse == nil {
            showNewSemesterSheet = true
        } else {
            showNewCourseSheet = true
        }
    }
}
