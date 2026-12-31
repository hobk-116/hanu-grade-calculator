import SwiftUI
import GradeCalculatorCore

struct IOSCurrentSemesterView: View {
    @Bindable var store: GradeStore
    @Binding var pinnedSemesterID: UUID?
    let referenceDate: Date
    @Binding var navigationPath: [IOSRoute]
    let searchText: String
    let header: AnyView
    let scrollToTopTrigger: Int
    let onCreateSemester: () -> Void
    let onAddCourse: (Semester) -> Void

    private var semester: Semester? {
        store.currentSemester(referenceDate: referenceDate, preferredID: pinnedSemesterID)
    }

    var body: some View {
        ScrollViewReader { proxy in
            Group {
                if let semester {
                    IOSSemesterOverviewView(
                        store: store,
                        semesterID: semester.id,
                        onOpenCourse: { navigationPath.append(.courseDetail($0)) },
                        onEditSemester: nil,
                        onAddCourse: { onAddCourse($0) },
                        searchText: searchText,
                        isEmbeddedInHub: true,
                        header: header,
                        scrollToTopTrigger: scrollToTopTrigger
                    )
                    .id(semester.id)
                } else {
                    ScrollView {
                        VStack(spacing: DesignTokens.spaceS) {
                            header.id("semester-hub-header")
                            ContentUnavailableView {
                                Label(store.L("Chưa có kỳ học nào", "No Semesters Yet"), systemImage: "calendar")
                            } description: {
                                Text(store.L("Tạo kỳ học đầu tiên để xem tổng quan học kỳ hiện tại.", "Create your first semester to view the current semester overview."))
                            } actions: {
                                Button(store.L("Tạo kỳ học mới", "Create New Semester"), action: onCreateSemester)
                                    .buttonStyle(.borderedProminent)
                                    .frame(minHeight: 44)
                            }
                            .frame(maxWidth: 520, minHeight: 280)
                            .frame(maxWidth: .infinity)
                        }
                        .padding(DesignTokens.spaceM)
                    }
                }
            }
            .onChange(of: scrollToTopTrigger) { _, _ in
                if semester == nil {
                    withAnimation { proxy.scrollTo("semester-hub-header", anchor: .top) }
                }
            }
        }
    }
}
