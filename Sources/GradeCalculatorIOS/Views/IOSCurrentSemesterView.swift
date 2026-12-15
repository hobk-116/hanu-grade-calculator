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
                        Label(store.L("Chưa có kỳ học nào", "No Semesters Yet"), systemImage: "calendar")
                    } description: {
                        Text(store.L("Tạo kỳ học đầu tiên để xem tổng quan học kỳ hiện tại.", "Create your first semester to view the current semester overview."))
                    } actions: {
                        Button(store.L("Tạo kỳ học mới", "Create New Semester")) { newSemester = true }
                            .buttonStyle(.borderedProminent)
                    }
                    .navigationTitle(store.L("Học kỳ này", "Current"))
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
                                Label(store.L("Tự động theo thời gian kỳ", "Auto by Semester Dates"), systemImage: "checkmark")
                            } else {
                                Text(store.L("Tự động theo thời gian kỳ", "Auto by Semester Dates"))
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
                            Label(store.L("Thêm kỳ học mới", "Add New Semester"), systemImage: "folder.badge.plus")
                        }
                        if let semester {
                            Button {
                                editingSemester = semester
                            } label: {
                                Label(store.L("Sửa kỳ học này", "Edit This Semester"), systemImage: "pencil")
                            }
                            Button(role: .destructive) {
                                deletingSemester = semester
                            } label: {
                                Label(store.L("Xóa kỳ học này", "Delete This Semester"), systemImage: "trash")
                            }
                        }
                    } label: {
                        Image(systemName: "calendar")
                    }
                    .accessibilityLabel(store.L("Chọn hoặc quản lý học kỳ", "Select or manage semester"))
                }

                if store.canUndo {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            store.undo()
                        } label: {
                            Image(systemName: "arrow.uturn.backward")
                        }
                        .accessibilityLabel(store.L("Hoàn tác", "Undo"))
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
                        if let created = store.addCourse(payload) {
                            navigationPath.append(.courseDetail(created.id))
                        }
                    }
                }
            }
            .confirmationDialog(
                store.L("Xóa kỳ học?", "Delete Semester?"),
                isPresented: Binding(isPresent: $deletingSemester),
                titleVisibility: .visible
            ) {
                Button(store.L("Xóa", "Delete"), role: .destructive) {
                    if let item = deletingSemester { store.deleteSemester(id: item.id) }
                    deletingSemester = nil
                }
                Button(store.L("Hủy", "Cancel"), role: .cancel) { deletingSemester = nil }
            } message: {
                if let item = deletingSemester {
                    Text(store.L(
                        "Toàn bộ \(item.courses.count) lớp học trong \"\(item.name)\" sẽ bị xóa.",
                        "All \(item.courses.count) courses in \"\(item.name)\" will be deleted."
                    ))
                }
            }
        }
    }
}
