import CoreFoundation
import Foundation

/// Supported UI language choices in Pith (defaulting to automatic macOS system language detection).
enum AppLanguage: String, CaseIterable, Identifiable, Codable {
    case system = "system"
    case zhHans = "zh-Hans"
    case zhHant = "zh-Hant"
    case en = "en"
    case ja = "ja"
    case ko = "ko"
    case de = "de"
    case fr = "fr"
    case es = "es"

    var id: String { rawValue }

    /// Display name in Settings (explicit languages always show their native autonym so users can never get lost).
    var displayName: String {
        switch self {
        case .system:
            return L10n.tr("settings.language.system")
        case .zhHans:
            return "简体中文"
        case .zhHant:
            return "繁體中文"
        case .en:
            return "English"
        case .ja:
            return "日本語"
        case .ko:
            return "한국어"
        case .de:
            return "Deutsch"
        case .fr:
            return "Français"
        case .es:
            return "Español"
        }
    }

    /// Resolves `.system` against `PITH_LANG` (if set) or global macOS system preferred languages.
    var resolvedCode: String {
        if let envOverride = ProcessInfo.processInfo.environment["PITH_LANG"],
           let matched = Self.matchSupportedCode(envOverride) {
            return matched
        }
        if self != .system {
            return self.rawValue
        }
        for preferred in Self.systemPreferredLanguages() {
            if let matched = Self.matchSupportedCode(preferred) {
                return matched
            }
        }
        return "en"
    }

    var resolvedLocale: Locale {
        Locale(identifier: resolvedCode)
    }

    /// Reads the true global macOS preferred languages unaffected by app-domain `AppleLanguages` overrides.
    private static func systemPreferredLanguages() -> [String] {
        if let global = CFPreferencesCopyValue(
            "AppleLanguages" as CFString,
            kCFPreferencesAnyApplication,
            kCFPreferencesCurrentUser,
            kCFPreferencesAnyHost
        ) as? [String], !global.isEmpty {
            return global
        }
        return Locale.preferredLanguages
    }

    /// Keeps app-domain `AppleLanguages` aligned so native AppKit panels/chrome also follow explicit overrides.
    static func syncAppleLanguagesOverride(_ language: AppLanguage) {
        if language == .system {
            UserDefaults.standard.removeObject(forKey: "AppleLanguages")
        } else {
            UserDefaults.standard.set([language.rawValue], forKey: "AppleLanguages")
        }
    }

    private static func matchSupportedCode(_ rawTag: String) -> String? {
        let tag = rawTag.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !tag.isEmpty else { return nil }

        if tag.hasPrefix("zh") {
            if tag.contains("hant")
                || tag.contains("-tw")
                || tag.contains("-hk")
                || tag.contains("-mo")
                || tag.contains("_tw")
                || tag.contains("_hk")
                || tag.contains("_mo")
            {
                return "zh-Hant"
            }
            return "zh-Hans"
        }
        for code in ["en", "ja", "ko", "de", "fr", "es"] {
            if tag == code || tag.hasPrefix("\(code)-") || tag.hasPrefix("\(code)_") {
                return code
            }
        }
        return nil
    }
}

/// Fast, zero-restart localization lookup backed by `Contents/Resources/<lang>.lproj/Localizable.strings`.
enum L10n {
    private static let lock = NSLock()
    private static var bundleCache: [String: Bundle] = [:]

    static var activeLanguageCode: String {
        let raw = UserDefaults.standard.string(forKey: "pith.appLanguage") ?? AppLanguage.system.rawValue
        let choice = AppLanguage(rawValue: raw) ?? .system
        return choice.resolvedCode
    }

    static var activeLocale: Locale {
        Locale(identifier: activeLanguageCode)
    }

    private static func bundle(for code: String) -> Bundle? {
        lock.lock()
        if let cached = bundleCache[code] {
            lock.unlock()
            return cached
        }
        lock.unlock()

        var resolved: Bundle?
        if let path = Bundle.main.path(forResource: code, ofType: "lproj"),
           let b = Bundle(path: path) {
            resolved = b
        } else {
            let fm = FileManager.default
            let cwd = URL(fileURLWithPath: fm.currentDirectoryPath)
            let candidates = [
                cwd.appendingPathComponent("macos/PithApp/Resources/\(code).lproj"),
                cwd.appendingPathComponent("Resources/\(code).lproj")
            ]
            for dir in candidates where fm.fileExists(atPath: dir.path) {
                if let b = Bundle(url: dir) {
                    resolved = b
                    break
                }
            }
        }

        if let resolved {
            lock.lock()
            bundleCache[code] = resolved
            lock.unlock()
        }
        return resolved
    }

    static func tr(_ key: String) -> String {
        let code = activeLanguageCode
        if let b = bundle(for: code) {
            let val = b.localizedString(forKey: key, value: nil, table: "Localizable")
            if val != key {
                return val
            }
        }
        if code != "en", let enBundle = bundle(for: "en") {
            let fallback = enBundle.localizedString(forKey: key, value: nil, table: "Localizable")
            if fallback != key {
                return fallback
            }
        }
        return key
    }

    static func fmt(_ key: String, _ args: CVarArg...) -> String {
        let format = tr(key)
        return String(format: format, locale: activeLocale, arguments: args)
    }
}
