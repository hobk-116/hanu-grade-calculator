import AppKit
import Foundation
import Observation
import os
import GradeCalculatorCore

private final class UpdateDownloadDelegate: NSObject, URLSessionDownloadDelegate, Sendable {
    private struct ThrottleState: Sendable {
        var lastTimestamp: TimeInterval = 0
        var lastFraction: Double = -1
    }

    let progress: @Sendable (Int64, Int64) -> Void
    private let throttle = OSAllocatedUnfairLock(initialState: ThrottleState())

    init(progress: @escaping @Sendable (Int64, Int64) -> Void) {
        self.progress = progress
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                    didWriteData bytesWritten: Int64, totalBytesWritten: Int64,
                    totalBytesExpectedToWrite: Int64) {
        let now = Date.timeIntervalSinceReferenceDate
        let fraction = totalBytesExpectedToWrite > 0
            ? min(1, Double(totalBytesWritten) / Double(totalBytesExpectedToWrite))
            : 0
        let isComplete = totalBytesExpectedToWrite > 0 && totalBytesWritten >= totalBytesExpectedToWrite
        let shouldReport = throttle.withLock { state in
            if isComplete || state.lastFraction < 0 || (now - state.lastTimestamp) >= 0.08 || abs(fraction - state.lastFraction) >= 0.01 {
                state.lastTimestamp = now
                state.lastFraction = fraction
                return true
            }
            return false
        }
        if shouldReport {
            progress(totalBytesWritten, totalBytesExpectedToWrite)
        }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                    didFinishDownloadingTo location: URL) {}

    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                    completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        guard let url = request.url, UpdateSecurityPolicy.isAllowedDownloadURL(url) else {
            completionHandler(nil)
            return
        }
        completionHandler(request)
    }
}

@MainActor @Observable
final class MacUpdateCoordinator {
    enum UpdateInstallPhase: Equatable {
        case idle
        case downloading(progress: Double, isDelta: Bool, downloadedBytes: Int64, totalBytes: Int64)
        case verifying(isDelta: Bool)
        case patchingDelta
        case extractingFull
        case readyToInstall(stagedAppURL: URL, release: ReleaseUpdateInfo, usedDelta: Bool, fallbackReason: String?)
        case installing
        case failed(String)
    }

    enum InstallEligibility: Equatable {
        case eligible(appURL: URL)
        case ineligible(reason: String)
    }

    private(set) var phase: UpdateInstallPhase = .idle
    private var workspace: URL?
    private var session: URLSession?
    private var activeTask: Task<Void, Never>?
    private var generation = 0
    private var preparing = false
    private var preparedIdentity: PreparedUpdateIdentity?

    func matches(release: ReleaseUpdateInfo?, checker: AppUpdateChecker) -> Bool {
        preparedIdentity?.matches(release: release, includeBetaUpdates: checker.includeBetaUpdates) == true
    }

    func reconcile(with checker: AppUpdateChecker) {
        guard let identity = preparedIdentity else { return }
        if identity.includeBetaUpdates != checker.includeBetaUpdates { reset(); return }
        switch checker.state {
        case .updateAvailable(let release):
            if !identity.matches(release: release, includeBetaUpdates: checker.includeBetaUpdates) { reset() }
        case .upToDate:
            reset()
        case .idle, .checking, .failed:
            break
        }
    }

    var eligibility: InstallEligibility {
        let app = Bundle.main.bundleURL
        guard app.pathExtension.lowercased() == "app" else {
            return .ineligible(reason: AppLocalization.pick(
                "Không thể cập nhật khi chạy từ bản phát triển hoặc SwiftPM.",
                "Cannot self-update when running from a development or SwiftPM build."
            ))
        }
        guard !app.path.contains("/AppTranslocation/") else {
            return .ineligible(reason: AppLocalization.pick(
                "Hãy chuyển ứng dụng vào thư mục Applications trước khi cập nhật.",
                "Please move the app to the Applications folder before updating."
            ))
        }
        guard FileManager.default.isWritableFile(atPath: app.deletingLastPathComponent().path) else {
            return .ineligible(reason: AppLocalization.pick(
                "Thư mục chứa ứng dụng không cho phép ghi. Hãy chuyển ứng dụng khỏi ổ đĩa chỉ đọc.",
                "The application folder is not writable. Please move the app off a read-only volume."
            ))
        }
        return .eligible(appURL: app)
    }

    func cancelDownload() {
        generation += 1
        activeTask?.cancel()
        session?.invalidateAndCancel()
        session = nil
        phase = .idle
        preparedIdentity = nil
    }

    func reset() {
        cancelDownload()
        if !preparing, let workspace {
            try? FileManager.default.removeItem(at: workspace)
            self.workspace = nil
        }
    }

    func downloadAndPrepare(release: ReleaseUpdateInfo, preferredDelta: DeltaUpdateArtifact?, checker: AppUpdateChecker) async {
        let identity = PreparedUpdateIdentity(version: release.version, includeBetaUpdates: checker.includeBetaUpdates)
        guard identity.matches(release: checker.availableRelease, includeBetaUpdates: checker.includeBetaUpdates) else { return }
        if let existing = activeTask {
            cancelDownload()
            let cancellation = generation
            await existing.value
            guard generation == cancellation else { return }
        }
        guard identity.matches(release: checker.availableRelease, includeBetaUpdates: checker.includeBetaUpdates) else { return }
        reset()
        guard case let .eligible(target) = eligibility else {
            if case let .ineligible(reason) = eligibility { phase = .failed(reason) }
            return
        }
        preparedIdentity = identity
        let task = Task { [weak self] in
            guard let self, !Task.isCancelled, self.preparedIdentity == identity else { return }
            await self.performDownloadAndPrepare(release: release, preferredDelta: preferredDelta, target: target)
        }
        activeTask = task
        await task.value
        if activeTask == task {
            activeTask = nil
        }
    }

    private func performDownloadAndPrepare(release: ReleaseUpdateInfo, preferredDelta: DeltaUpdateArtifact?, target: URL) async {
        preparing = true
        generation += 1
        let run = generation
        defer { preparing = false }
        do {
            let fm = FileManager.default
            let dir: URL
            do {
                dir = try fm.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: target, create: true)
            } catch {
                let fallback = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
                let sourceVolume = try target.resourceValues(forKeys: [.volumeIdentifierKey]).volumeIdentifier
                let tempVolume = try fm.temporaryDirectory.resourceValues(forKeys: [.volumeIdentifierKey]).volumeIdentifier
                guard let sourceVolume, let tempVolume, String(describing: sourceVolume) == String(describing: tempVolume) else {
                    throw error
                }
                try fm.createDirectory(at: fallback, withIntermediateDirectories: true)
                dir = fallback
            }
            workspace = dir
            var fallbackReason: String?
            if let delta = preferredDelta {
                do {
                    let archive = try await download(url: delta.url, hash: delta.sha256, isDelta: true, workspace: dir, run: run)
                    guard run == generation else { throw CancellationError() }
                    try Task.checkCancellation()
                    phase = .patchingDelta
                    let staged = dir.appendingPathComponent("staged.app")
                    let extracted = dir.appendingPathComponent("delta")
                    try await UpdateBackgroundWorker.applyDelta(
                        archive: archive,
                        extracted: extracted,
                        target: target,
                        staged: staged,
                        expectedVersion: release.version.releaseString,
                        expectedBuild: release.version.build
                    )
                    guard run == generation else { throw CancellationError() }
                    phase = .readyToInstall(stagedAppURL: staged, release: release, usedDelta: true, fallbackReason: nil)
                    return
                } catch is CancellationError {
                    throw CancellationError()
                } catch {
                    guard run == generation else { throw CancellationError() }
                    fallbackReason = error.localizedDescription
                }
            }
            guard let full = release.macFullArchive else {
                throw NSError(domain: "Update", code: 1, userInfo: [NSLocalizedDescriptionKey: fallbackReason ?? AppLocalization.pick("Không tìm thấy bản tải đầy đủ.", "Full download package not found.")])
            }
            let archive = try await download(url: full.url, hash: full.sha256, isDelta: false, workspace: dir, run: run)
            guard run == generation else { throw CancellationError() }
            try Task.checkCancellation()
            phase = .extractingFull
            let extracted = dir.appendingPathComponent("full")
            let staged = extracted.appendingPathComponent("HANU Student Dashboard.app")
            try await UpdateBackgroundWorker.extractAndValidateFull(
                archive: archive,
                extracted: extracted,
                staged: staged,
                expectedVersion: release.version.releaseString,
                expectedBuild: release.version.build
            )
            guard run == generation else { throw CancellationError() }
            phase = .readyToInstall(stagedAppURL: staged, release: release, usedDelta: false, fallbackReason: fallbackReason)
        } catch is CancellationError {
            if let workspace { try? FileManager.default.removeItem(at: workspace); self.workspace = nil }
            if run == generation { phase = .idle }
        } catch {
            if let workspace { try? FileManager.default.removeItem(at: workspace); self.workspace = nil }
            if run == generation { phase = .failed(error.localizedDescription) }
        }
    }

    private func download(url: URL, hash: String?, isDelta: Bool, workspace: URL, run: Int) async throws -> URL {
        guard let hash, !hash.isEmpty else {
            throw NSError(domain: "Update", code: 2, userInfo: [NSLocalizedDescriptionKey: AppLocalization.pick(
                "Bản phát hành không có mã kiểm tra SHA-256. Vui lòng tải trực tiếp từ trang Release.",
                "Release is missing a SHA-256 checksum. Please download directly from the Release page."
            )])
        }
        guard UpdateSecurityPolicy.isAllowedDownloadURL(url) else { throw UpdateCheckError.disallowedURL }
        phase = .downloading(progress: 0, isDelta: isDelta, downloadedBytes: 0, totalBytes: 0)
        let delegate = UpdateDownloadDelegate { [weak self] written, total in
            Task { @MainActor in
                guard let self, self.generation == run,
                      case .downloading = self.phase else { return }
                self.phase = .downloading(progress: total > 0 ? min(1, Double(written) / Double(total)) : 0,
                                          isDelta: isDelta, downloadedBytes: written, totalBytes: total)
            }
        }
        let session = URLSession(configuration: .ephemeral, delegate: delegate, delegateQueue: nil)
        self.session = session
        defer { session.invalidateAndCancel(); self.session = nil }
        let (temporary, response) = try await session.download(from: url)
        guard let response = response as? HTTPURLResponse, (200...299).contains(response.statusCode),
              let finalURL = response.url, UpdateSecurityPolicy.isAllowedDownloadURL(finalURL) else {
            throw UpdateCheckError.invalidResponse
        }
        guard run == generation else { throw CancellationError() }
        let archive = workspace.appendingPathComponent(isDelta ? "delta.zip" : "full.zip")
        try FileManager.default.moveItem(at: temporary, to: archive)
        phase = .verifying(isDelta: isDelta)
        try Task.checkCancellation()
        let actual = try await UpdateBackgroundWorker.sha256Hex(ofFileAt: archive)
        try Task.checkCancellation()
        guard actual.lowercased() == hash.lowercased() else {
            throw NSError(domain: "Update", code: 2, userInfo: [NSLocalizedDescriptionKey: AppLocalization.pick("Mã SHA-256 không khớp.", "SHA-256 checksum mismatch.")])
        }
        return archive
    }

    func installPreparedUpdateAndRelaunch(store: GradeStore, checker: AppUpdateChecker) throws {
        guard case let .readyToInstall(staged, release, _, _) = phase,
              matches(release: release, checker: checker),
              preparedIdentity?.matches(release: checker.availableRelease, includeBetaUpdates: checker.includeBetaUpdates) == true,
              case let .eligible(target) = eligibility, let workspace else { return }
        store.setForegroundSyncActive(false)
        if let error = store.save() {
            throw NSError(domain: "Update", code: 3, userInfo: [NSLocalizedDescriptionKey: error])
        }
        let script = FileManager.default.temporaryDirectory.appendingPathComponent("grade-update-\(UUID().uuidString).sh")
        let body = """
        #!/bin/sh
        trap 'rm -f "$0"' EXIT
        i=0
        while kill -0 "$1" 2>/dev/null; do
          [ "$i" -ge 10 ] && exit 1
          sleep 1
          i=$((i + 1))
        done
        xattr -dr com.apple.quarantine "$3" 2>/dev/null || true
        swap() {
          /usr/bin/osascript -l JavaScript - "$3" "$2" <<'JXA'
        ObjC.import("stdlib");
        ObjC.bindFunction("renameatx_np", ["int", ["int", "string", "int", "string", "unsigned int"]]);
        function run(argv) {
          var rc = $.renameatx_np(-2, argv[0], -2, argv[1], 2);
          if (rc !== 0) { $.exit(1); }
        }
        JXA
        }
        swap "$@" || exit 1
        started=0
        if open "$2"; then
          i=0
          while [ "$i" -lt 4 ]; do
            if ps -Ao comm= | grep -F -x -- "$2/Contents/MacOS/HANUStudentDashboard" >/dev/null 2>&1; then
              started=1
              break
            fi
            sleep 1
            i=$((i + 1))
          done
        fi
        if [ "$started" -ne 1 ]; then
          swap "$@" || exit 1
          exit 1
        fi
        rm -rf "$4"
        """
        try body.write(to: script, atomically: true, encoding: .utf8)
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = [script.path, String(ProcessInfo.processInfo.processIdentifier), target.path, staged.path, workspace.path]
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do { try process.run() }
        catch { try? FileManager.default.removeItem(at: script); throw error }
        phase = .installing
        DispatchQueue.main.async {
            for window in NSApp.windows {
                for sheet in window.sheets {
                    window.endSheet(sheet)
                }
            }
            NSApp.terminate(nil)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
                exit(0)
            }
        }
    }
}

private enum UpdateBackgroundWorker {
    static func applyDelta(
        archive: URL,
        extracted: URL,
        target: URL,
        staged: URL,
        expectedVersion: String,
        expectedBuild: Int?
    ) async throws {
        try Task.checkCancellation()
        try MacDeltaPatcher.extractZip(at: archive, to: extracted)
        try Task.checkCancellation()
        _ = try MacDeltaPatcher.applyDelta(
            deltaDirectory: extracted,
            sourceAppURL: target,
            stagingAppURL: staged,
            expectedVersion: expectedVersion,
            expectedBuild: expectedBuild
        )
    }

    static func extractAndValidateFull(
        archive: URL,
        extracted: URL,
        staged: URL,
        expectedVersion: String,
        expectedBuild: Int?
    ) async throws {
        try Task.checkCancellation()
        try MacDeltaPatcher.extractZip(at: archive, to: extracted)
        try Task.checkCancellation()
        try MacDeltaPatcher.validateAppBundle(
            at: staged,
            expectedBundleID: AppReleaseConfig.macBundleIdentifier,
            expectedVersion: expectedVersion,
            expectedBuild: expectedBuild
        )
    }

    static func sha256Hex(ofFileAt archive: URL) async throws -> String {
        try Task.checkCancellation()
        return try UpdateCrypto.sha256Hex(ofFileAt: archive)
    }
}
