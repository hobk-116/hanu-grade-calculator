import Foundation

public enum IPASourceClient: String, CaseIterable, Sendable, Identifiable {
    case feather = "Feather"
    case altStore = "AltStore"
    case sideStore = "SideStore"

    public var id: String { rawValue }
    public var displayName: String { rawValue }
}

public enum AppReleaseConfig {
    public static let owner = "hobk-116"
    public static let repo = "hanu-grade-calculator"
    public static let fallbackVersion = "0.3.0"
    public static let fallbackBuild = 12
    public static let macBundleIdentifier = "com.local.hanustudentdashboard"
    public static let releasesPageURL = URL(string: "https://github.com/hobk-116/hanu-grade-calculator/releases")!
    public static let latestReleaseAPIURL = URL(string: "https://api.github.com/repos/hobk-116/hanu-grade-calculator/releases/latest")!
    public static let releasesAPIURL = URL(string: "https://api.github.com/repos/hobk-116/hanu-grade-calculator/releases?per_page=30")!
    public static let ipaStableSourceURL = URL(string: "https://raw.githubusercontent.com/hobk-116/hanu-grade-calculator/main/source.json")!
    public static let ipaBetaSourceURL = URL(string: "https://raw.githubusercontent.com/hobk-116/hanu-grade-calculator/main/source-beta.json")!

    public static func ipaSourceURL(includeBeta: Bool) -> URL {
        includeBeta ? ipaBetaSourceURL : ipaStableSourceURL
    }

    public static func ipaSourceDeepLinkURL(for client: IPASourceClient, includeBeta: Bool) -> URL {
        let source = ipaSourceURL(includeBeta: includeBeta).absoluteString
        switch client {
        case .feather:
            return URL(string: "feather://source/\(source)")!
        case .altStore:
            var components = URLComponents()
            components.scheme = "altstore"
            components.host = "source"
            components.queryItems = [URLQueryItem(name: "url", value: source)]
            return components.url!
        case .sideStore:
            var components = URLComponents()
            components.scheme = "sidestore"
            components.host = "source"
            components.queryItems = [URLQueryItem(name: "url", value: source)]
            return components.url!
        }
    }
}

public struct AppVersion: Sendable, Equatable, Comparable, Codable, Hashable {
    public let major: Int
    public let minor: Int
    public let patch: Int
    public let build: Int?
    public let prereleaseIdentifiers: [String]
    public var isPrerelease: Bool { !prereleaseIdentifiers.isEmpty }

    public init(major: Int, minor: Int, patch: Int, build: Int? = nil, prereleaseIdentifiers: [String] = []) {
        self.major = major
        self.minor = minor
        self.patch = patch
        self.build = build
        self.prereleaseIdentifiers = prereleaseIdentifiers
    }

    public init?(parsing raw: String, build: Int? = nil) {
        var text = raw
        if text.first == "v" || text.first == "V" { text.removeFirst() }
        text = String(text.split(separator: "+", maxSplits: 1, omittingEmptySubsequences: false)[0])
        let parts = text.split(separator: "-", maxSplits: 1, omittingEmptySubsequences: false)
        guard !parts[0].isEmpty, parts.count == 1 || !parts[1].isEmpty else { return nil }
        let numbers = parts[0].split(separator: ".", omittingEmptySubsequences: false)
        guard (2...3).contains(numbers.count),
              numbers.allSatisfy({ !$0.isEmpty && $0.allSatisfy(\.isNumber) }),
              let major = Int(numbers[0]), let minor = Int(numbers[1]),
              let patch = numbers.count == 3 ? Int(numbers[2]) : 0 else { return nil }
        self.major = major
        self.minor = minor
        self.patch = patch
        self.build = build
        let identifiers = parts.count == 2 ? parts[1].split(separator: ".", omittingEmptySubsequences: false).map(String.init) : []
        guard identifiers.allSatisfy({ !$0.isEmpty && $0.utf8.allSatisfy { (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0) || $0 == 45 } }) else { return nil }
        self.prereleaseIdentifiers = identifiers
    }

    public static func < (lhs: Self, rhs: Self) -> Bool {
        if lhs.major != rhs.major { return lhs.major < rhs.major }
        if lhs.minor != rhs.minor { return lhs.minor < rhs.minor }
        if lhs.patch != rhs.patch { return lhs.patch < rhs.patch }
        if lhs.isPrerelease != rhs.isPrerelease { return lhs.isPrerelease }
        for (left, right) in zip(lhs.prereleaseIdentifiers, rhs.prereleaseIdentifiers) where left != right {
            let leftNumeric = left.utf8.allSatisfy { (48...57).contains($0) }
            let rightNumeric = right.utf8.allSatisfy { (48...57).contains($0) }
            if leftNumeric && rightNumeric {
                let a = String(left.drop(while: { $0 == "0" }))
                let b = String(right.drop(while: { $0 == "0" }))
                if a.count != b.count { return a.count < b.count }
                if a != b { return a < b }
                return left < right
            } else if leftNumeric != rightNumeric {
                return leftNumeric
            } else {
                return left < right
            }
        }
        if lhs.prereleaseIdentifiers.count != rhs.prereleaseIdentifiers.count {
            return lhs.prereleaseIdentifiers.count < rhs.prereleaseIdentifiers.count
        }
        switch (lhs.build, rhs.build) {
        case (nil, nil): return false
        case (nil, _): return true
        case (_, nil): return false
        case let (left?, right?): return left < right
        }
    }
    // Chỉ đề xuất bản cùng phiên bản khi biết số build của cả hai phía.
    func isNewerRelease(than other: Self) -> Bool {
        if build == nil || other.build == nil {
            let lhs = Self(major: major, minor: minor, patch: patch, prereleaseIdentifiers: prereleaseIdentifiers)
            let rhs = Self(major: other.major, minor: other.minor, patch: other.patch, prereleaseIdentifiers: other.prereleaseIdentifiers)
            return lhs > rhs
        }
        return self > other
    }
    public var shortString: String { "\(major).\(minor).\(patch)" }
    public var releaseString: String {
        isPrerelease ? "\(shortString)-\(prereleaseIdentifiers.joined(separator: "."))" : shortString
    }
    public var displayString: String { build.map { "\(releaseString) (Build \($0))" } ?? releaseString }
    public static func current(from bundle: Bundle = .main) -> Self {
        let version = bundle.object(forInfoDictionaryKey: "AppReleaseVersion") as? String
            ?? bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        let build = (bundle.object(forInfoDictionaryKey: "CFBundleVersion") as? String).flatMap(Int.init)
        return Self(parsing: version ?? AppReleaseConfig.fallbackVersion, build: build ?? AppReleaseConfig.fallbackBuild)
            ?? Self(major: 0, minor: 2, patch: 0, build: AppReleaseConfig.fallbackBuild, prereleaseIdentifiers: ["beta", "1"])
    }
}

public struct PreparedUpdateIdentity: Equatable, Sendable {
    public let version: AppVersion
    public let includeBetaUpdates: Bool

    public init(version: AppVersion, includeBetaUpdates: Bool) {
        self.version = version
        self.includeBetaUpdates = includeBetaUpdates
    }

    public func matches(release: ReleaseUpdateInfo?, includeBetaUpdates: Bool) -> Bool {
        release?.version == version && self.includeBetaUpdates == includeBetaUpdates
    }
}

public struct UpdateArtifact: Sendable, Codable, Equatable {
    public var filename: String
    public var url: URL
    public var size: Int64
    public var sha256: String?
    public init(filename: String, url: URL, size: Int64, sha256: String? = nil) {
        self.filename = filename; self.url = url; self.size = size; self.sha256 = sha256
    }
}
public struct DeltaUpdateArtifact: Sendable, Codable, Equatable {
    public var fromVersion: String
    public var fromBuild: Int?
    public var filename: String
    public var url: URL
    public var size: Int64
    public var sha256: String?
    public init(fromVersion: String, fromBuild: Int? = nil, filename: String, url: URL, size: Int64, sha256: String? = nil) {
        self.fromVersion = fromVersion; self.fromBuild = fromBuild; self.filename = filename
        self.url = url; self.size = size; self.sha256 = sha256
    }
}
public struct MacOSManifestSection: Sendable, Codable, Equatable {
    public var fullArchive: UpdateArtifact?
    public var deltas: [DeltaUpdateArtifact]
    public init(fullArchive: UpdateArtifact? = nil, deltas: [DeltaUpdateArtifact] = []) {
        self.fullArchive = fullArchive; self.deltas = deltas
    }
}
public struct IOSManifestSection: Sendable, Codable, Equatable {
    public var ipa: UpdateArtifact?
    public init(ipa: UpdateArtifact? = nil) { self.ipa = ipa }
}
public struct UpdateManifest: Sendable, Codable, Equatable {
    public var schemaVersion: Int
    public var version: String
    public var build: Int?
    public var publishedAt: Date?
    public var releasePageURL: URL
    public var notes: String?
    public var macOS: MacOSManifestSection?
    public var iOS: IOSManifestSection?
    public init(schemaVersion: Int, version: String, build: Int? = nil, publishedAt: Date? = nil, releasePageURL: URL, notes: String? = nil, macOS: MacOSManifestSection? = nil, iOS: IOSManifestSection? = nil) {
        self.schemaVersion = schemaVersion; self.version = version; self.build = build; self.publishedAt = publishedAt
        self.releasePageURL = releasePageURL; self.notes = notes; self.macOS = macOS; self.iOS = iOS
    }
}
public enum ReleaseKind: String, Sendable, Codable, Equatable {
    case major = "Major"
    case minor = "Minor"
    case patch = "Patch"

    public static func between(previous: AppVersion, next: AppVersion) -> ReleaseKind {
        if next.major > previous.major { return .major }
        if next.minor > previous.minor { return .minor }
        return .patch
    }
}

public struct ReleaseChangelogEntry: Sendable, Codable, Equatable, Identifiable {
    public var version: AppVersion
    public var title: String
    public var notes: String
    public var publishedAt: Date?
    public var kind: ReleaseKind
    public var id: String { version.releaseString }

    public init(version: AppVersion, title: String, notes: String, publishedAt: Date? = nil, kind: ReleaseKind = .patch) {
        self.version = version
        self.title = title
        self.notes = notes
        self.publishedAt = publishedAt
        self.kind = kind
    }
}

public struct ReleaseUpdateInfo: Sendable, Codable, Equatable {
    public var version: AppVersion
    public var tagName: String
    public var title: String
    public var notes: String
    public var releasePageURL: URL
    public var publishedAt: Date?
    public var macFullArchive: UpdateArtifact?
    public var macDeltas: [DeltaUpdateArtifact]
    public var iosIPA: UpdateArtifact?
    public var changelogEntries: [ReleaseChangelogEntry]

    public init(
        version: AppVersion,
        tagName: String,
        title: String,
        notes: String,
        releasePageURL: URL,
        publishedAt: Date? = nil,
        macFullArchive: UpdateArtifact? = nil,
        macDeltas: [DeltaUpdateArtifact] = [],
        iosIPA: UpdateArtifact? = nil,
        changelogEntries: [ReleaseChangelogEntry] = []
    ) {
        self.version = version; self.tagName = tagName; self.title = title; self.notes = notes
        self.releasePageURL = releasePageURL; self.publishedAt = publishedAt; self.macFullArchive = macFullArchive
        self.macDeltas = macDeltas; self.iosIPA = iosIPA; self.changelogEntries = changelogEntries
    }

    private enum CodingKeys: String, CodingKey {
        case version, tagName, title, notes, releasePageURL, publishedAt, macFullArchive, macDeltas, iosIPA, changelogEntries
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        version = try c.decode(AppVersion.self, forKey: .version)
        tagName = try c.decode(String.self, forKey: .tagName)
        title = try c.decode(String.self, forKey: .title)
        notes = try c.decode(String.self, forKey: .notes)
        releasePageURL = try c.decode(URL.self, forKey: .releasePageURL)
        publishedAt = try c.decodeIfPresent(Date.self, forKey: .publishedAt)
        macFullArchive = try c.decodeIfPresent(UpdateArtifact.self, forKey: .macFullArchive)
        macDeltas = try c.decodeIfPresent([DeltaUpdateArtifact].self, forKey: .macDeltas) ?? []
        iosIPA = try c.decodeIfPresent(UpdateArtifact.self, forKey: .iosIPA)
        changelogEntries = try c.decodeIfPresent([ReleaseChangelogEntry].self, forKey: .changelogEntries) ?? []
    }
}
public enum DeltaOperation: String, Sendable, Codable { case copy, bspatch, replace }
public struct DeltaEntry: Sendable, Codable, Equatable {
    public var relativePath: String
    public var op: DeltaOperation
    public var patchPath: String?
    public var payloadPath: String?
    public var sourceSHA256: String?
    public var targetSHA256: String
    public var permissions: Int?
    public init(relativePath: String, op: DeltaOperation, patchPath: String? = nil, payloadPath: String? = nil, sourceSHA256: String? = nil, targetSHA256: String, permissions: Int? = nil) {
        self.relativePath = relativePath; self.op = op; self.patchPath = patchPath; self.payloadPath = payloadPath
        self.sourceSHA256 = sourceSHA256; self.targetSHA256 = targetSHA256; self.permissions = permissions
    }
}
public struct DeltaManifest: Sendable, Codable, Equatable {
    public var formatVersion: Int
    public var fromVersion: String
    public var fromBuild: Int?
    public var toVersion: String
    public var toBuild: Int?
    public var appBundleName: String
    public var entries: [DeltaEntry]
    public init(formatVersion: Int, fromVersion: String, fromBuild: Int? = nil, toVersion: String, toBuild: Int? = nil, appBundleName: String, entries: [DeltaEntry]) {
        self.formatVersion = formatVersion; self.fromVersion = fromVersion; self.fromBuild = fromBuild
        self.toVersion = toVersion; self.toBuild = toBuild; self.appBundleName = appBundleName; self.entries = entries
    }
}
public enum UpdateSecurityPolicy {
    public static func isAllowedDownloadURL(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "https", url.user == nil, url.password == nil,
              url.port == nil || url.port == 443, let host = url.host?.lowercased() else { return false }
        return ["github.com", "api.github.com", "objects.githubusercontent.com", "release-assets.githubusercontent.com", "github-releases.githubusercontent.com"].contains(host)
    }
    public static func isSafeRelativePath(_ path: String) -> Bool {
        return !path.isEmpty && !path.hasPrefix("/") && !path.contains("\0") && !path.contains("\\")
            && !path.split(separator: "/", omittingEmptySubsequences: false).contains(where: { $0.isEmpty || $0 == "." || $0 == ".." })
    }
}

public enum ReleaseNotesBlock: Equatable, Sendable {
    case heading(level: Int, text: String)
    case bullet(text: String)
    case paragraph(text: String)
}

public enum ReleaseNotesMarkdownParser {
    public static func parse(_ markdown: String) -> [ReleaseNotesBlock] {
        var blocks: [ReleaseNotesBlock] = []
        let lines = markdown
            .replacingOccurrences(of: "\r\n", with: "\n")
            .split(separator: "\n", omittingEmptySubsequences: false)

        for rawLine in lines {
            let trimmed = rawLine.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty { continue }

            if let heading = parseHeading(trimmed) {
                blocks.append(.heading(level: heading.level, text: heading.text))
            } else if trimmed.hasPrefix("- ") || trimmed.hasPrefix("* ") {
                let item = String(trimmed.dropFirst(2)).trimmingCharacters(in: .whitespaces)
                if !item.isEmpty {
                    blocks.append(.bullet(text: item))
                }
            } else {
                blocks.append(.paragraph(text: trimmed))
            }
        }
        return blocks
    }

    private static func parseHeading(_ line: String) -> (level: Int, text: String)? {
        var hashes = 0
        for char in line {
            if char == "#" {
                hashes += 1
            } else {
                break
            }
        }
        guard (1...6).contains(hashes),
              line.dropFirst(hashes).first == " " else {
            return nil
        }
        let title = String(line.dropFirst(hashes + 1)).trimmingCharacters(in: .whitespaces)
        guard !title.isEmpty else { return nil }
        return (hashes, title)
    }
}

public enum ReleaseChangelogBuilder {
    public struct RawRelease: Sendable {
        public let version: AppVersion
        public let title: String
        public let notes: String
        public let publishedAt: Date?
        public let isDraft: Bool
        public let isPrerelease: Bool

        public init(version: AppVersion, title: String, notes: String, publishedAt: Date? = nil, isDraft: Bool = false, isPrerelease: Bool = false) {
            self.version = version
            self.title = title
            self.notes = notes
            self.publishedAt = publishedAt
            self.isDraft = isDraft
            self.isPrerelease = isPrerelease
        }
    }

    public static func collectEntries(
        currentVersion: AppVersion,
        latestInfo: ReleaseUpdateInfo,
        candidates: [RawRelease],
        includePrereleases: Bool = false
    ) -> [ReleaseChangelogEntry] {
        var byVersion: [String: RawRelease] = [:]
        for item in candidates where !item.isDraft && (includePrereleases || !item.isPrerelease) {
            if item.version.isNewerRelease(than: currentVersion) && !item.version.isNewerRelease(than: latestInfo.version) {
                byVersion[item.version.releaseString] = item
            }
        }
        // Luôn bảo đảm bản đích (latestInfo) có mặt với nội dung chuẩn từ manifest/latest release.
        byVersion[latestInfo.version.releaseString] = RawRelease(
            version: latestInfo.version,
            title: latestInfo.title,
            notes: latestInfo.notes,
            publishedAt: latestInfo.publishedAt
        )

        let ascending = byVersion.values.sorted { $0.version < $1.version }
        var previousVersion = currentVersion
        var entries: [ReleaseChangelogEntry] = []
        for item in ascending {
            let kind = ReleaseKind.between(previous: previousVersion, next: item.version)
            entries.append(ReleaseChangelogEntry(
                version: item.version,
                title: item.title,
                notes: item.notes,
                publishedAt: item.publishedAt,
                kind: kind
            ))
            previousVersion = item.version
        }
        return entries.reversed()
    }
}
