import SwiftUI
import GradeCalculatorCore

private struct MacNewEventDraftTarget: Identifiable {
    let id = UUID()
    let initialDate: Date
}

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
    @State private var newEventDraft: MacNewEventDraftTarget?
    @State private var showProfileSheet = false

    var body: some View {
        NavigationSplitView {
            SidebarView(
                store: store,
                onAddSemester: { showNewSemesterSheet = true },
                onEditSemester: { semester in editingSemester = semester },
                onAddCourse: { semester in
                    presentNewCourseSheet(for: semester)
                },
                onEditProfile: { showProfileSheet = true }
            )
            .navigationSplitViewColumnWidth(min: 240, ideal: 270, max: 340)
        } detail: {
            detailContent
                .navigationTitle(detailTitle)
                .navigationSubtitle(detailSubtitle)
        }
        .macOSWindowToolbarBackground()
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                if updateChecker.hasUnignoredUpdate {
                    Button { showUpdateSheet = true } label: {
                        Label(store.L("Có bản cập nhật", "Update Available"), systemImage: "arrow.down.circle.fill")
                            .foregroundStyle(Color.accentColor)
                    }
                    .help(store.L("Có bản cập nhật", "Update Available"))
                }

                Menu {
                    Button {
                        newEventDraft = MacNewEventDraftTarget(initialDate: Date())
                    } label: {
                        Label(store.L("Thêm sự kiện mới", "New Event"), systemImage: "calendar.badge.plus")
                    }
                    .disabled(store.data.totalCourseCount == 0)

                    Button {
                        presentNewCourseSheet()
                    } label: {
                        Label(store.L("Thêm lớp học mới", "Add Course"), systemImage: "book.closed")
                    }
                    .disabled(store.data.semesters.isEmpty)

                    Button {
                        showNewSemesterSheet = true
                    } label: {
                        Label(store.L("Tạo kỳ học mới", "New Semester"), systemImage: "folder.badge.plus")
                    }
                } label: {
                    Label(store.L("Tạo mới", "Create"), systemImage: "plus")
                }
                .help(store.L("Thêm sự kiện, lớp học hoặc kỳ học", "Add event, course, or semester"))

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
                    standardPreset: store.data.standardPreset,
                    shiftSchedules: store.data.shiftSchedules
                ) { payload in
                    store.addCourse(payload)
                }
            }
        }
        .sheet(item: $newEventDraft) { draft in
            EventFormSheet(
                store: store,
                fixedCourseID: store.activeSection == .curriculum ? store.selectedCourseID : nil,
                initialDate: draft.initialDate
            )
        }
        .sheet(isPresented: $showProfileSheet) {
            StudentProfileSheet(store: store)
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
        .onReceive(NotificationCenter.default.publisher(for: .requestNewEvent)) { _ in
            guard store.data.totalCourseCount > 0 else {
                presentNewCourseSheet()
                return
            }
            newEventDraft = MacNewEventDraftTarget(initialDate: Date())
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
    private var detailContent: some View {
        switch store.activeSection {
        case .dashboard:
            StudentDashboardHomeView(
                store: store,
                onAddEvent: {
                    newEventDraft = MacNewEventDraftTarget(initialDate: Date())
                },
                onAddCourse: { presentNewCourseSheet() },
                onOpenSchedule: { store.selectSchedule() },
                onEditProfile: { showProfileSheet = true }
            )
        case .schedule:
            ScheduleCalendarView(
                store: store,
                onAddEvent: { date in
                    newEventDraft = MacNewEventDraftTarget(initialDate: date)
                }
            )
        case .curriculum:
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
    }

    private var detailTitle: String {
        switch store.activeSection {
        case .dashboard:
            return store.L("Bảng điều khiển", "Student Dashboard")
        case .schedule:
            return store.L("Lịch biểu", "Schedule")
        case .curriculum:
            if let course = store.course(for: store.selectedCourseID) {
                return course.name
            }
            if let semester = store.semester(for: store.selectedSemesterID) {
                return semester.name
            }
            return "HANU Student Dashboard"
        }
    }

    private var detailSubtitle: String {
        switch store.activeSection {
        case .dashboard:
            if let sem = store.currentSemester() {
                return sem.academicYear.isEmpty ? sem.name : "\(sem.name) · \(sem.academicYear)"
            }
            return ""
        case .schedule:
            return store.L("Tuần, Tháng & Hạn nộp", "Week, Month & Deadlines")
        case .curriculum:
            if let course = store.course(for: store.selectedCourseID),
               let sem = store.semester(containingCourseID: course.id) {
                let parts = [
                    course.code.isEmpty ? nil : course.code,
                    sem.name,
                    course.credits.map { store.L("\($0) TC", "\($0) cr") }
                ].compactMap { $0 }
                return parts.joined(separator: " · ")
            }
            if let semester = store.semester(for: store.selectedSemesterID) {
                return [
                    semester.academicYear.isEmpty ? nil : semester.academicYear,
                    semester.formattedDateRange(for: store.language)
                ].compactMap { $0 }.joined(separator: " · ")
            }
            return ""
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
