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
                    if newPhase == .active {
                        Task {
                            _ = await store.reloadFromDiskIfChangedAsync()
                            _ = await store.syncWithGistNow()
                        }
                    } else if newPhase == .background {
                        _ = store.save()
                    }
                }
                .onAppear {
                    // Hỗ trợ kiểm thử tự động trên Simulator khi truyền đường dẫn store kiểm thử qua biến môi trường.
                    if let testPath = ProcessInfo.processInfo.environment["GRADE_CALCULATOR_TEST_SYNC_DIR"],
                       !testPath.isEmpty {
                        let folderURL = URL(fileURLWithPath: testPath, isDirectory: true)
                        Task {
                            _ = await store.connectSyncedFolderAsync(folderURL, persistBookmark: false)
                        }
                    } else {
                        Task { await updateChecker.checkForUpdates(manual: false) }
                        Task {
                            await store.refreshGistTokenStatus()
                            if store.isGistSyncConfigured {
                                _ = await store.syncWithGistNow()
                            }
                        }
                    }
                }
        }
    }
}
