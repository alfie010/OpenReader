import Foundation
import SwiftUI

nonisolated enum AppLanguageKeys {
    static let preference = "app.language"
}

nonisolated enum AppLanguage: String, CaseIterable, Identifiable, Sendable {
    case system
    case zhHans = "zh-Hans"
    case en = "en"

    var id: String { rawValue }

    var displayTitle: String {
        switch self {
        case .system: L10n.tr("跟随系统")
        case .zhHans: "简体中文"
        case .en: "English"
        }
    }

    var resolvedIdentifier: String {
        switch self {
        case .zhHans:
            return "zh-Hans"
        case .en:
            return "en"
        case .system:
            let preferred = Locale.preferredLanguages.first ?? "zh-Hans"
            return preferred.lowercased().hasPrefix("zh") ? "zh-Hans" : "en"
        }
    }

    var resolvedLocale: Locale {
        Locale(identifier: resolvedIdentifier)
    }
}

/// Lightweight native localization bridge backed by `Localizable.xcstrings`.
/// Works identically across SwiftUI views, Models, Services, UIKit, and AppKit,
/// and honors in-app language overrides immediately.
nonisolated enum L10n {
    static var currentLanguage: AppLanguage {
        let raw = UserDefaults.standard.string(forKey: AppLanguageKeys.preference) ?? AppLanguage.system.rawValue
        return AppLanguage(rawValue: raw) ?? .system
    }

    static var isEnglish: Bool {
        currentLanguage.resolvedIdentifier == "en"
    }

    private static func activeBundle() -> Bundle {
        let code = currentLanguage.resolvedIdentifier
        if let path = Bundle.main.path(forResource: code, ofType: "lproj"),
           let bundle = Bundle(path: path) {
            return bundle
        }
        if code == "zh-Hans",
           let path = Bundle.main.path(forResource: "zh_CN", ofType: "lproj"),
           let bundle = Bundle(path: path) {
            return bundle
        }
        return .main
    }

    static func tr(_ key: String) -> String {
        activeBundle().localizedString(forKey: key, value: key, table: nil)
    }

    static func fmt(_ key: String, _ args: CVarArg...) -> String {
        let format = tr(key)
        return String(format: format, locale: currentLanguage.resolvedLocale, arguments: args)
    }
}
