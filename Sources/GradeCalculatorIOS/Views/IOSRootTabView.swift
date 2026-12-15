import SwiftUI
import GradeCalculatorCore

struct IOSRootTabView: View {
    let store: GradeStore
    let updateChecker: AppUpdateChecker
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("GradeCalculator.ios.pinnedCurrentSemesterID") private var pinnedID = ""
    @State private var referenceDate = Date()
    @State private var selectedTab = 1

    private var pinnedSemesterID: Binding<UUID?> {
        Binding(get: { UUID(uuidString: pinnedID) }, set: { pinnedID = $0?.uuidString ?? "" })
    }

    var body: some View {
        TabView(selection: $selectedTab) {
            IOSSemesterListView(store: store, updateChecker: updateChecker, pinnedSemesterID: pinnedSemesterID, referenceDate: referenceDate) {
                selectedTab = 2
            }
            .tabItem { Label(store.L("Tổng quan", "Overview"), systemImage: "square.grid.2x2") }
            .tag(0)

            IOSCurrentSemesterView(store: store, pinnedSemesterID: pinnedSemesterID, referenceDate: referenceDate)
                .tabItem { Label(store.L("Học kỳ này", "Current"), systemImage: "calendar") }
                .tag(1)

            NavigationStack {
                IOSSettingsView(store: store, updateChecker: updateChecker, isEmbeddedInTab: true)
            }
            .tabItem { Label(store.L("Cài đặt", "Settings"), systemImage: "gearshape") }
            .tag(2)
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { referenceDate = Date() }
        }
        .onAppear { clearStalePin() }
        .onChange(of: store.data.semesters.map(\.id)) { _, _ in clearStalePin() }
    }

    private func clearStalePin() {
        if !pinnedID.isEmpty,
           !store.data.semesters.contains(where: { $0.id == pinnedSemesterID.wrappedValue }) {
            pinnedID = ""
            UserDefaults.standard.removeObject(forKey: "GradeCalculator.ios.pinnedCurrentSemesterID")
        }
    }
}
