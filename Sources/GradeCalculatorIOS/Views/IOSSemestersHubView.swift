import SwiftUI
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

    @State private var hubMode: IOSSemestersHubMode = .current
    @State private var searchText = ""
    @State private var navigationPath: [IOSRoute] = []
    @State private var editingSemester: Semester?
    @State private var courseSemester: Semester?

    var body: some View {
        NavigationStack(path: $navigationPath) {
          Group {
            if hubMode == .current {
                IOSCurrentSemesterView(
                    store: store,
                    pinnedSemesterID: $pinnedSemesterID,
                    referenceDate: referenceDate,
                    navigationPath: $navigationPath,
                    searchText: searchText
                )
            } else {
                IOSSemesterListView(
                    store: store,
                    updateChecker: updateChecker,
                    pinnedSemesterID: $pinnedSemesterID,
                    referenceDate: referenceDate,
                    onSelectSettingsTab: onSelectSettingsTab,
                    navigationPath: $navigationPath,
                    searchText: searchText
                )
            }
          }
        .navigationTitle(store.L("Học kỳ", "Semesters"))
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $searchText, placement: .navigationBarDrawer(displayMode: .always), prompt: store.L("Tìm môn học hoặc mã môn", "Search courses or codes"))
        .safeAreaInset(edge: .top, spacing: 0) {
            modePicker
                .padding(.horizontal, DesignTokens.spaceM)
                .padding(.top, DesignTokens.spaceXS)
                .padding(.bottom, DesignTokens.spaceS)
                .background(Color(uiColor: .systemGroupedBackground))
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
            case .courseDetail(let id):
                IOSCourseDetailView(store: store, courseID: id)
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
                if let created = store.addCourse(payload) {
                    navigationPath.append(.courseDetail(created.id))
                }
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
    }
}
