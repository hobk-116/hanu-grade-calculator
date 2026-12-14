import SwiftUI
import GradeCalculatorCore

struct IOSCurrentSemesterView: View {
    @Bindable var store: GradeStore
    @Binding var pinnedSemesterID: UUID?
    let referenceDate: Date
    @State private var navigationPath: [IOSRoute] = []
    @State private var newSemester = false
    @State private var editingSemester: Semester?
    @State private var deletingSemester: Semester?
    @State private var newCourse = false

    private var semester: Semester? {
        store.currentSemester(referenceDate: referenceDate, preferredID: pinnedSemesterID)
    }

    var body: some View {
        NavigationStack(path: $navigationPath) {
            Group {
                if let semester {
                    IOSSemesterOverviewView(
                        store: store,
                        semesterID: semester.id,
                        onOpenCourse: { navigationPath.append(.courseDetail($0)) },
                        onEditSemester: { editingSemester = $0 },
                        onAddCourse: { _ in newCourse = true }
                    )
                    .id(semester.id)
                } else {
                    ContentUnavailableView {
                        Label("Chưa có kỳ học nào", systemImage: "calendar")
                    } description: {
                        Text("Tạo kỳ học đầu tiên để xem tổng quan học kỳ hiện tại.")
                    } actions: {
                        Button("Tạo kỳ học mới") { newSemester = true }
                            .buttonStyle(.borderedProminent)
                    }
                    .navigationTitle("Học kỳ này")
                }
            }
            .navigationDestination(for: IOSRoute.self) { route in
                switch route {
                case .semesterOverview(let id):
                    IOSSemesterOverviewView(
                        store: store,
                        semesterID: id,
                        onOpenCourse: { navigationPath.append(.courseDetail($0)) },
                        onEditSemester: { editingSemester = $0 },
                        onAddCourse: { _ in newCourse = true }
                    )
                case .courseDetail(let id):
                    IOSCourseDetailView(store: store, courseID: id)
                }
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Menu {
                        Button {
                            pinnedSemesterID = nil
                        } label: {
                            if pinnedSemesterID == nil {
                                Label("Tự động theo thời gian kỳ", systemImage: "checkmark")
                            } else {
                                Text("Tự động theo thời gian kỳ")
                            }
                        }
                        if !store.data.semesters.isEmpty {
                            Divider()
                            ForEach(store.data.semesters) { item in
                                Button {
                                    pinnedSemesterID = item.id
                                } label: {
                                    if pinnedSemesterID == item.id {
                                        Label(item.name, systemImage: "checkmark")
                                    } else {
                                        Text(item.name)
                                    }
                                }
                            }
                        }
                        Divider()
                        Button {
                            newSemester = true
                        } label: {
                            Label("Thêm kỳ học mới", systemImage: "folder.badge.plus")
                        }
                        if let semester {
                            Button {
                                editingSemester = semester
                            } label: {
                                Label("Sửa kỳ học này", systemImage: "pencil")
                            }
                            Button(role: .destructive) {
                                deletingSemester = semester
                            } label: {
                                Label("Xóa kỳ học này", systemImage: "trash")
                            }
                        }
                    } label: {
                        Image(systemName: "calendar")
                    }
                    .accessibilityLabel("Chọn hoặc quản lý học kỳ")
                }

                if store.canUndo {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            store.undo()
                        } label: {
                            Image(systemName: "arrow.uturn.backward")
                        }
                        .accessibilityLabel("Hoàn tác")
                    }
                }
            }
            .sheet(isPresented: $newSemester) {
                IOSSemesterFormSheet(semester: nil) { name, year, start, end in
                    store.addSemester(name: name, academicYear: year, startDate: start, endDate: end)
                }
            }
            .sheet(item: $editingSemester) { item in
                IOSSemesterFormSheet(semester: item) { name, year, start, end in
                    store.updateSemester(id: item.id, name: name, academicYear: year, startDate: start, endDate: end)
                }
            }
            .sheet(isPresented: $newCourse) {
                if let semester {
                    IOSCourseFormSheet(
                        semesters: store.data.semesters,
                        initialSemesterID: semester.id,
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
            .confirmationDialog(
                "Xóa kỳ học?",
                isPresented: Binding(get: { deletingSemester != nil }, set: { if !$0 { deletingSemester = nil } }),
                titleVisibility: .visible
            ) {
                Button("Xóa", role: .destructive) {
                    if let item = deletingSemester { store.deleteSemester(id: item.id) }
                    deletingSemester = nil
                }
                Button("Hủy", role: .cancel) { deletingSemester = nil }
            } message: {
                if let item = deletingSemester {
                    Text("Toàn bộ \(item.courses.count) lớp học trong \"\(item.name)\" sẽ bị xóa.")
                }
            }
        }
    }
}
