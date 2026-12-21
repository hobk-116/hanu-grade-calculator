import SwiftUI
import GradeCalculatorCore

struct IOSRootTabView: View {
    let store: GradeStore
    let updateChecker: AppUpdateChecker
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("HANUStudentDashboard.ios.pinnedCurrentSemesterID") private var pinnedID = ""
    @State private var referenceDate = Date()
    @State private var selectedTab = 0

    private var pinnedSemesterID: Binding<UUID?> {
        Binding(get: { UUID(uuidString: pinnedID) }, set: { pinnedID = $0?.uuidString ?? "" })
    }

    private var needsAttentionCount: Int {
        store.dashboardAgenda(referenceDate: referenceDate).needsAttention.count
    }

    var body: some View {
        tabContent
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { referenceDate = Date() }
        }
        .task(id: scenePhase) {
            guard scenePhase == .active else { return }
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(60))
                if !Task.isCancelled {
                    referenceDate = Date()
                }
            }
        }
        .onAppear { clearStalePin() }
        .onChange(of: store.data.semesters.map(\.id)) { _, _ in clearStalePin() }
    }

    @ViewBuilder
    private var tabContent: some View {
            if #available(iOS 18.0, *) {
              TabView(selection: $selectedTab) {
                Tab(store.L("Tổng quan", "Dashboard"), systemImage: "rectangle.grid.2x2", value: 0) {
                    dashboard
                }
                .badge(needsAttentionCount)
                Tab(store.L("Lịch biểu", "Schedule"), systemImage: "calendar", value: 1) {
                    IOSScheduleView(store: store, onOpenSettingsTab: { selectedTab = 3 })
                }
                Tab(store.L("Học kỳ", "Semesters"), systemImage: "graduationcap", value: 2) {
                    semesters
                }
                Tab(store.L("Cài đặt", "Settings"), systemImage: "gearshape", value: 3) {
                    settings
                }
              }
            } else {
            TabView(selection: $selectedTab) {
            dashboard
            .tabItem { Label(store.L("Tổng quan", "Dashboard"), systemImage: "rectangle.grid.2x2") }
            .badge(needsAttentionCount)
            .tag(0)

            IOSScheduleView(store: store, onOpenSettingsTab: { selectedTab = 3 })
                .tabItem { Label(store.L("Lịch biểu", "Schedule"), systemImage: "calendar") }
                .tag(1)

            semesters
            .tabItem { Label(store.L("Học kỳ", "Semesters"), systemImage: "graduationcap") }
            .tag(2)

            settings
            .tabItem { Label(store.L("Cài đặt", "Settings"), systemImage: "gearshape") }
            .tag(3)
            }
            }
    }

    private var dashboard: some View {
        IOSStudentDashboardView(store: store, updateChecker: updateChecker,
            pinnedSemesterID: pinnedSemesterID.wrappedValue, referenceDate: referenceDate,
            onOpenScheduleTab: { selectedTab = 1 }, onOpenSemestersTab: { selectedTab = 2 },
            onOpenSettingsTab: { selectedTab = 3 })
    }

    private var semesters: some View {
        IOSSemestersHubView(store: store, updateChecker: updateChecker, pinnedSemesterID: pinnedSemesterID,
            referenceDate: referenceDate, onSelectSettingsTab: { selectedTab = 3 })
    }

    private var settings: some View {
        NavigationStack {
            IOSSettingsView(store: store, updateChecker: updateChecker)
        }
    }

    private func clearStalePin() {
        if !pinnedID.isEmpty,
           !store.data.semesters.contains(where: { $0.id == pinnedSemesterID.wrappedValue }) {
            pinnedID = ""
            UserDefaults.standard.removeObject(forKey: "HANUStudentDashboard.ios.pinnedCurrentSemesterID")
        }
    }
}
