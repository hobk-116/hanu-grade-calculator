import SwiftUI
import UIKit
import GradeCalculatorCore

struct IOSScrollToTopAnchor: UIViewRepresentable {
    let trigger: Int
    var expandLargeTitle: Bool = false

    final class Coordinator {
        var lastTrigger: Int
        init(trigger: Int) { self.lastTrigger = trigger }
    }

    func makeCoordinator() -> Coordinator { Coordinator(trigger: trigger) }

    func makeUIView(context: Context) -> UIView {
        let view = UIView(frame: .zero)
        view.isUserInteractionEnabled = false
        view.backgroundColor = .clear
        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        guard trigger != context.coordinator.lastTrigger else { return }
        context.coordinator.lastTrigger = trigger
        guard let scrollView = enclosingScrollView(from: uiView) else { return }

        let navBarHeight = enclosingNavigationController(from: scrollView)?.navigationBar.bounds.height ?? 0
        let needsLargeTitleExpansion = expandLargeTitle && navBarHeight > 0 && navBarHeight < 80
        let extraTop: CGFloat = needsLargeTitleExpansion ? 64 : 0
        let targetY = -scrollView.adjustedContentInset.top - extraTop
        scrollView.setContentOffset(CGPoint(x: scrollView.contentOffset.x, y: targetY), animated: true)
    }

    private func enclosingScrollView(from view: UIView) -> UIScrollView? {
        var current = view.superview
        while let candidate = current {
            if let scrollView = candidate as? UIScrollView { return scrollView }
            current = candidate.superview
        }
        return nil
    }

    private func enclosingNavigationController(from view: UIView) -> UINavigationController? {
        var responder: UIResponder? = view
        while let current = responder {
            if let vc = current as? UIViewController, let nav = vc.navigationController { return nav }
            responder = current.next
        }
        return nil
    }
}

struct IOSRootTabView: View {
    let store: GradeStore
    let updateChecker: AppUpdateChecker
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("HANUStudentDashboard.ios.pinnedCurrentSemesterID") private var pinnedID = ""
    @State private var referenceDate = Date()
    @State private var selectedTab = 0
    @State private var tabReselectCounts: [Int: Int] = [:]

    private var tabSelectionBinding: Binding<Int> {
        Binding(
            get: { selectedTab },
            set: { newValue in
                if newValue == selectedTab {
                    tabReselectCounts[newValue, default: 0] += 1
                } else {
                    selectedTab = newValue
                }
            }
        )
    }

    private var pinnedSemesterID: Binding<UUID?> {
        Binding(get: { UUID(uuidString: pinnedID) }, set: { pinnedID = $0?.uuidString ?? "" })
    }

    private var needsAttentionCount: Int {
        store.dashboardAgenda(referenceDate: referenceDate).needsAttention.count
    }

    var body: some View {
        configuredTabContent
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
        .onAppear {
            clearStalePin()
        }
        .onChange(of: store.data.semesters.map(\.id)) { _, _ in clearStalePin() }
    }

    @ViewBuilder
    private var configuredTabContent: some View {
        if #available(iOS 26.0, *) {
            tabContent
                .tabBarMinimizeBehavior(.never)
        } else {
            tabContent
        }
    }

    @ViewBuilder
    private var tabContent: some View {
            if #available(iOS 18.0, *) {
              TabView(selection: tabSelectionBinding) {
                Tab(store.L("Tổng quan", "Dashboard"), systemImage: "rectangle.grid.2x2", value: 0) {
                    dashboard
                }
                .badge(needsAttentionCount)
                Tab(store.L("Lịch biểu", "Schedule"), systemImage: "calendar", value: 1) {
                    IOSScheduleView(store: store, onOpenSettingsTab: { selectedTab = 3 }, reselectTrigger: tabReselectCounts[1, default: 0])
                }
                Tab(store.L("Học kỳ", "Semesters"), systemImage: "graduationcap", value: 2) {
                    semesters
                }
                Tab(store.L("Cài đặt", "Settings"), systemImage: "gearshape", value: 3) {
                    settings
                }
              }
            } else {
            TabView(selection: tabSelectionBinding) {
            dashboard
            .tabItem { Label(store.L("Tổng quan", "Dashboard"), systemImage: "rectangle.grid.2x2") }
            .badge(needsAttentionCount)
            .tag(0)

            IOSScheduleView(store: store, onOpenSettingsTab: { selectedTab = 3 }, reselectTrigger: tabReselectCounts[1, default: 0])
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
            onOpenSettingsTab: { selectedTab = 3 }, reselectTrigger: tabReselectCounts[0, default: 0])
    }

    private var semesters: some View {
        IOSSemestersHubView(store: store, updateChecker: updateChecker, pinnedSemesterID: pinnedSemesterID,
            referenceDate: referenceDate, onSelectSettingsTab: { selectedTab = 3 }, reselectTrigger: tabReselectCounts[2, default: 0])
    }

    private var settings: some View {
        IOSSettingsView(store: store, updateChecker: updateChecker, reselectTrigger: tabReselectCounts[3, default: 0])
    }

    private func clearStalePin() {
        if !pinnedID.isEmpty,
           !store.data.semesters.contains(where: { $0.id == pinnedSemesterID.wrappedValue }) {
            pinnedID = ""
            UserDefaults.standard.removeObject(forKey: "HANUStudentDashboard.ios.pinnedCurrentSemesterID")
        }
    }
}
