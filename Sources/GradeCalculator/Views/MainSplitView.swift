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
                        Label("Có bản cập nhật", systemImage: "arrow.down.circle.fill")
                            .foregroundStyle(Color.accentColor)
                    }
                    .help("Có bản cập nhật")
                }
                Button {
                    presentNewCourseSheet()
                } label: {
                    Label("Thêm lớp học", systemImage: "plus")
                }
                .help("Thêm lớp học mới (⌘N)")

                Button {
                    showPresetSettingsSheet = true
                } label: {
                    Label("Cài đặt", systemImage: store.storageMode.isSynced ? "icloud" : "slider.horizontal.3")
                }
                .help("Cài đặt Preset điểm và đồng bộ iCloud Drive (⌘,)")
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
                    store.addCourse(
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
                    )
                }
            }
        }
        .sheet(isPresented: $showPresetSettingsSheet) {
            PresetSettingsSheet(store: store, updateChecker: updateChecker, updateCoordinator: updateCoordinator)
        }
        .sheet(isPresented: $showUpdateSheet) {
            UpdateAvailableSheet(store: store, updateChecker: updateChecker, updateCoordinator: updateCoordinator)
        }
        .onReceive(NotificationCenter.default.publisher(for: .requestNewCourse)) { _ in
            presentNewCourseSheet()
        }
        .alert(
            "Thông báo dữ liệu",
            isPresented: Binding(
                get: { store.storageWarning != nil },
                set: { if !$0 { store.storageWarning = nil } }
            )
        ) {
            if store.isPersistenceLocked {
                Button("Giữ bảo vệ (không ghi đè)", role: .cancel) {
                    store.storageWarning = nil
                }
                Button("Ghi đè bằng dữ liệu mới", role: .destructive) {
                    store.unlockPersistenceAndSave()
                    store.storageWarning = nil
                }
            } else {
                Button("Đã hiểu", role: .cancel) {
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
                Text("Chưa có kỳ học nào")
                    .font(.title3.weight(.semibold))
                Text("Tạo kỳ học đầu tiên để bắt đầu theo dõi các lớp và tính điểm thành phần.")
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 340)
                Button("Tạo kỳ học mới") {
                    showNewSemesterSheet = true
                }
                .buttonStyle(.borderedProminent)
            } else {
                Image(systemName: "square.text.square")
                    .font(.system(size: 36, weight: .regular))
                    .foregroundStyle(.secondary)
                Text("Chọn hoặc tạo một lớp học")
                    .font(.title3.weight(.semibold))
                Text("Chọn lớp ở thanh bên trái hoặc thêm lớp mới vào kỳ học hiện có.")
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 340)
                Button("Thêm lớp học mới") {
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
