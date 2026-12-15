import SwiftUI
import GradeCalculatorCore

enum IOSRoute: Hashable {
    case semesterOverview(UUID)
    case courseDetail(UUID)
}

@main
struct GradeCalculatorIOSApp: App {
    @Environment(\.scenePhase) private var scenePhase
    @State private var store = GradeStore()
    @State private var updateChecker = AppUpdateChecker()

    var body: some Scene {
        WindowGroup {
            IOSRootTabView(store: store, updateChecker: updateChecker)
                .onChange(of: scenePhase) { _, newPhase in
                    store.setForegroundSyncActive(newPhase == .active)
                    if newPhase == .active {
                        Task {
                            if store.isCloudSyncConfigured {
                                _ = await store.syncWithCloudNow(silentIfUnchanged: true)
                            }
                            if store.isGistSyncConfigured {
                                _ = await store.syncWithGistNow()
                            }
                        }
                    } else if newPhase == .background {
                        _ = store.save()
                    }
                }
                .onAppear {
                    Task { await updateChecker.checkForUpdates(manual: false) }
                    Task {
                        await store.refreshCloudSyncStatus()
                        store.setForegroundSyncActive(scenePhase == .active)
                        if store.isCloudSyncConfigured {
                            _ = await store.syncWithCloudNow(silentIfUnchanged: true)
                        }
                        await store.refreshGistTokenStatus()
                        if store.isGistSyncConfigured {
                            _ = await store.syncWithGistNow()
                        }
                    }
                }
        }
    }
}
