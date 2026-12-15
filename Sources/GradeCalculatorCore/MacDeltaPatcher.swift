import Foundation
import CryptoKit

public enum UpdateCrypto {
    public static func sha256Hex(of data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
    public static func sha256Hex(ofFileAt url: URL) throws -> String {
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        var hash = SHA256()
        while let data = try file.read(upToCount: 1024 * 1024), !data.isEmpty { hash.update(data: data) }
        return hash.finalize().map { String(format: "%02x", $0) }.joined()
    }
}
public enum DeltaPatchError: LocalizedError, Sendable {
    case invalidManifest, unsupportedFormatVersion, unsafePath(String), missingSourceFile(String)
    case sourceHashMismatch(String), targetHashMismatch(String), missingPatchFile(String)
    case bspatchUnavailable, bspatchFailed(Int32, String), extractionFailed(String), invalidStagedBundle(String)
    public var errorDescription: String? {
        switch self {
        case .invalidManifest:
            return AppLocalization.pick("Tệp mô tả bản vá không hợp lệ.", "Invalid patch manifest.")
        case .unsupportedFormatVersion:
            return AppLocalization.pick("Phiên bản bản vá không được hỗ trợ.", "Unsupported patch format version.")
        case .unsafePath(let path):
            return AppLocalization.pick("Đường dẫn không an toàn: \(path)", "Unsafe path: \(path)")
        case .missingSourceFile(let path):
            return AppLocalization.pick("Thiếu tệp nguồn: \(path)", "Missing source file: \(path)")
        case .sourceHashMismatch(let path):
            return AppLocalization.pick("Mã băm tệp nguồn không khớp: \(path)", "Source file hash mismatch: \(path)")
        case .targetHashMismatch(let path):
            return AppLocalization.pick("Mã băm tệp đích không khớp: \(path)", "Target file hash mismatch: \(path)")
        case .missingPatchFile(let path):
            return AppLocalization.pick("Thiếu tệp bản vá: \(path)", "Missing patch file: \(path)")
        case .bspatchUnavailable:
            return AppLocalization.pick("Không tìm thấy công cụ bspatch.", "bspatch tool not found.")
        case .bspatchFailed(let code, let detail):
            return AppLocalization.pick("bspatch thất bại (\(code)): \(detail)", "bspatch failed (\(code)): \(detail)")
        case .extractionFailed(let detail):
            return AppLocalization.pick("Không thể giải nén: \(detail)", "Failed to extract archive: \(detail)")
        case .invalidStagedBundle(let detail):
            return AppLocalization.pick("Ứng dụng sau khi vá không hợp lệ: \(detail)", "Patched app bundle is invalid: \(detail)")
        }
    }
}

#if os(macOS)
public enum MacDeltaPatcher {
    private static func run(_ executable: String, _ arguments: [String]) throws -> (Int32, String) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        let pipe = Pipe()
        process.standardError = pipe
        process.standardOutput = FileHandle.nullDevice
        try process.run()
        let error = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return (process.terminationStatus, String(decoding: error, as: UTF8.self))
    }
    public static func extractZip(at zipURL: URL, to destinationDir: URL) throws {
        let fm = FileManager.default
        guard !fm.fileExists(atPath: destinationDir.path) else {
            throw DeltaPatchError.extractionFailed(AppLocalization.pick("Thư mục đích đã tồn tại.", "Destination folder already exists."))
        }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/zipinfo")
        process.arguments = ["-1", zipURL.path]
        let output = Pipe()
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        try process.run()
        let entries = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0, let listing = String(data: entries, encoding: .utf8) else {
            throw DeltaPatchError.extractionFailed(AppLocalization.pick("Không đọc được danh sách tệp ZIP.", "Could not read ZIP file listing."))
        }
        for entry in listing.split(separator: "\n", omittingEmptySubsequences: true) {
            let path = String(entry)
            guard !path.hasPrefix("/"), !path.contains("\\"), !path.contains("\0"),
                  !path.split(separator: "/").contains("..") else {
                throw DeltaPatchError.unsafePath(path)
            }
        }
        let permissions = Process()
        permissions.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
        permissions.arguments = ["-Z", "-s", zipURL.path]
        let permissionOutput = Pipe()
        permissions.standardOutput = permissionOutput
        permissions.standardError = FileHandle.nullDevice
        try permissions.run()
        let permissionData = permissionOutput.fileHandleForReading.readDataToEndOfFile()
        permissions.waitUntilExit()
        guard permissions.terminationStatus == 0, let permissionListing = String(data: permissionData, encoding: .utf8) else {
            throw DeltaPatchError.extractionFailed(AppLocalization.pick("Không đọc được quyền tệp ZIP.", "Could not read ZIP file permissions."))
        }
        for line in permissionListing.split(separator: "\n") {
            if let first = line.first, "lbcps".contains(first) {
                throw DeltaPatchError.unsafePath(String(line))
            }
        }
        do {
            try fm.createDirectory(at: destinationDir, withIntermediateDirectories: true)
            let (status, detail) = try run("/usr/bin/ditto", ["-xk", zipURL.path, destinationDir.path])
            guard status == 0 else { throw DeltaPatchError.extractionFailed(detail) }
            guard let enumerator = fm.enumerator(at: destinationDir, includingPropertiesForKeys: [.isSymbolicLinkKey]) else {
                throw DeltaPatchError.extractionFailed(AppLocalization.pick("Không đọc được thư mục.", "Could not enumerate directory."))
            }
            let root = destinationDir.resolvingSymlinksInPath().standardizedFileURL.path + "/"
            for case let url as URL in enumerator {
                if try url.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink == true,
                   !url.resolvingSymlinksInPath().standardizedFileURL.path.hasPrefix(root) {
                    throw DeltaPatchError.unsafePath(url.path)
                }
            }
        } catch {
            try? fm.removeItem(at: destinationDir)
            throw error
        }
    }
    private static func safeURL(_ path: String, root: URL) throws -> URL {
        guard UpdateSecurityPolicy.isSafeRelativePath(path) else { throw DeltaPatchError.unsafePath(path) }
        let base = root.resolvingSymlinksInPath().standardizedFileURL.path
        let url = root.appendingPathComponent(path).resolvingSymlinksInPath().standardizedFileURL
        guard url.path.hasPrefix(base + "/") else { throw DeltaPatchError.unsafePath(path) }
        return url
    }
    public static func applyDelta(deltaDirectory: URL, sourceAppURL: URL, stagingAppURL: URL,
                                  expectedBundleID: String = AppReleaseConfig.macBundleIdentifier,
                                  expectedVersion: String? = nil, expectedBuild: Int? = nil, bspatchPath: String = "/usr/bin/bspatch") throws -> DeltaManifest {
        let fm = FileManager.default
        guard let data = try? Data(contentsOf: deltaDirectory.appendingPathComponent("delta-manifest.json")),
              let manifest = try? JSONDecoder().decode(DeltaManifest.self, from: data) else { throw DeltaPatchError.invalidManifest }
        guard manifest.formatVersion == 1 else { throw DeltaPatchError.unsupportedFormatVersion }
        guard !fm.fileExists(atPath: stagingAppURL.path) else { throw DeltaPatchError.invalidStagedBundle("Thư mục đích đã tồn tại.") }
        do {
        try fm.createDirectory(at: stagingAppURL, withIntermediateDirectories: true)
        for entry in manifest.entries {
            let target = try safeURL(entry.relativePath, root: stagingAppURL)
            try fm.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            switch entry.op {
            case .copy, .bspatch:
                let source = try safeURL(entry.relativePath, root: sourceAppURL)
                guard fm.fileExists(atPath: source.path) else { throw DeltaPatchError.missingSourceFile(entry.relativePath) }
                guard let hash = entry.sourceSHA256, try UpdateCrypto.sha256Hex(ofFileAt: source).lowercased() == hash.lowercased() else {
                    throw DeltaPatchError.sourceHashMismatch(entry.relativePath)
                }
                if entry.op == .copy {
                    try fm.copyItem(at: source, to: target)
                } else {
                    guard let path = entry.patchPath else { throw DeltaPatchError.invalidManifest }
                    let patch = try safeURL(path, root: deltaDirectory)
                    guard fm.fileExists(atPath: patch.path) else { throw DeltaPatchError.missingPatchFile(path) }
                    guard fm.isExecutableFile(atPath: bspatchPath) else { throw DeltaPatchError.bspatchUnavailable }
                    let (status, detail) = try run(bspatchPath, [source.path, target.path, patch.path])
                    guard status == 0 else { throw DeltaPatchError.bspatchFailed(status, detail) }
                }
            case .replace:
                guard let path = entry.payloadPath else { throw DeltaPatchError.invalidManifest }
                let payload = try safeURL(path, root: deltaDirectory)
                guard fm.fileExists(atPath: payload.path) else { throw DeltaPatchError.missingPatchFile(path) }
                try fm.copyItem(at: payload, to: target)
            }
            guard try UpdateCrypto.sha256Hex(ofFileAt: target).lowercased() == entry.targetSHA256.lowercased() else {
                throw DeltaPatchError.targetHashMismatch(entry.relativePath)
            }
            if let permissions = entry.permissions {
                try fm.setAttributes([.posixPermissions: permissions], ofItemAtPath: target.path)
            }
        }
        try validateAppBundle(at: stagingAppURL, expectedBundleID: expectedBundleID, expectedVersion: expectedVersion, expectedBuild: expectedBuild)
        return manifest
        } catch {
            try? fm.removeItem(at: stagingAppURL)
            throw error
        }
    }
    public static func validateAppBundle(at appURL: URL, expectedBundleID: String, expectedVersion: String? = nil, expectedBuild: Int? = nil) throws {
        let infoURL = appURL.appendingPathComponent("Contents/Info.plist")
        let data = try Data(contentsOf: infoURL)
        let plist = try PropertyListSerialization.propertyList(from: data, format: nil)
        guard let info = plist as? [String: Any],
              info["CFBundleIdentifier"] as? String == expectedBundleID else {
            throw DeltaPatchError.invalidStagedBundle(appURL.lastPathComponent)
        }
        let releaseVersion = (info["AppReleaseVersion"] as? String) ?? (info["CFBundleShortVersionString"] as? String)
        let shortVersion = info["CFBundleShortVersionString"] as? String
        if let expectedVersion,
           releaseVersion != expectedVersion && shortVersion != expectedVersion {
            throw DeltaPatchError.invalidStagedBundle(appURL.lastPathComponent)
        }
        if let expectedBuild,
           (info["CFBundleVersion"] as? String).flatMap(Int.init) != expectedBuild {
            throw DeltaPatchError.invalidStagedBundle(appURL.lastPathComponent)
        }
        guard let executable = info["CFBundleExecutable"] as? String,
              UpdateSecurityPolicy.isSafeRelativePath(executable), !executable.contains("/"),
              !executable.isEmpty else {
            throw DeltaPatchError.invalidStagedBundle(appURL.lastPathComponent)
        }
        let executableURL = try safeURL("Contents/MacOS/\(executable)", root: appURL)
        guard FileManager.default.isExecutableFile(atPath: executableURL.path) else {
            throw DeltaPatchError.invalidStagedBundle(AppLocalization.pick("Không tìm thấy tệp thực thi.", "Executable file not found."))
        }
        if Bundle.main.bundleURL.pathExtension.lowercased() == "app",
           let currentTeam = teamIdentifier(of: Bundle.main.bundleURL) {
            let (status, detail) = try run("/usr/bin/codesign", ["--verify", "--deep", "--strict", appURL.path])
            guard status == 0 else { throw DeltaPatchError.invalidStagedBundle(detail) }
            guard teamIdentifier(of: appURL) == currentTeam else {
                throw DeltaPatchError.invalidStagedBundle(AppLocalization.pick(
                    "Chữ ký nhà phát triển không khớp với ứng dụng hiện tại.",
                    "Developer signature does not match the current app."
                ))
            }
        }
    }

    private static func teamIdentifier(of appURL: URL) -> String? {
        guard let (status, detail) = try? run("/usr/bin/codesign", ["-dv", "--verbose=2", appURL.path]),
              status == 0 else {
            return nil
        }
        for line in detail.split(whereSeparator: \.isNewline) {
            let text = line.trimmingCharacters(in: .whitespacesAndNewlines)
            if text.hasPrefix("TeamIdentifier=") {
                let team = String(text.dropFirst("TeamIdentifier=".count))
                return team.isEmpty || team == "not set" ? nil : team
            }
        }
        return nil
    }
}
#endif
