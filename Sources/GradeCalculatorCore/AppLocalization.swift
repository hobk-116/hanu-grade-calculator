import Foundation
import os

public enum AppLanguage: String, CaseIterable, Codable, Sendable, Identifiable {
    case vietnamese = "vi"
    case english = "en"

    public var id: String { rawValue }

    public var flag: String {
        switch self {
        case .vietnamese: return "🇻🇳"
        case .english: return "🇺🇸"
        }
    }

    public var nativeName: String {
        switch self {
        case .vietnamese: return "Tiếng Việt"
        case .english: return "English"
        }
    }

    public var flaggedTitle: String {
        "\(flag) \(nativeName)"
    }

    public var locale: Locale {
        switch self {
        case .vietnamese: return Locale(identifier: "vi_VN")
        case .english: return Locale(identifier: "en_US")
        }
    }

    public func pick(_ vietnamese: String, _ english: String) -> String {
        switch self {
        case .vietnamese: return vietnamese
        case .english: return english
        }
    }
}

public enum AppLocalization {
    public static let defaultDefaultsKey = "HANUStudentDashboard.appLanguage"
    private static let languageLock = OSAllocatedUnfairLock<AppLanguage>(initialState: loadInitialLanguage())

    public static var currentLanguage: AppLanguage {
        get { languageLock.withLock { $0 } }
        set { languageLock.withLock { $0 = newValue } }
    }

    public static func pick(_ vietnamese: String, _ english: String, language: AppLanguage = currentLanguage) -> String {
        language.pick(vietnamese, english)
    }

    public static func systemDefaultLanguage(preferredLanguages: [String] = Locale.preferredLanguages) -> AppLanguage {
        for identifier in preferredLanguages {
            let lowered = identifier.lowercased()
            if lowered == "vi" || lowered.hasPrefix("vi-") || lowered.hasPrefix("vi_") {
                return .vietnamese
            }
            if lowered == "en" || lowered.hasPrefix("en-") || lowered.hasPrefix("en_") {
                return .english
            }
        }
        return .english
    }

    public static func loadLanguage(
        from defaults: UserDefaults = .standard,
        key: String = defaultDefaultsKey,
        preferredLanguages: [String] = Locale.preferredLanguages
    ) -> AppLanguage {
        guard let raw = defaults.string(forKey: key), let language = AppLanguage(rawValue: raw) else {
            return systemDefaultLanguage(preferredLanguages: preferredLanguages)
        }
        return language
    }

    private static func loadInitialLanguage() -> AppLanguage {
        loadLanguage(from: .standard, key: defaultDefaultsKey)
    }
}
