import Foundation

/// Localized UI text. The English text is the key, so English is shown by default and whenever a
/// translation is missing. Translations live in `Resources/<lang>.lproj/Localizable.strings`, which
/// `scripts/build-app.sh` copies into the app bundle; macOS then picks the language from system settings.
enum L {
    private static var override: Bundle?

    private static var bundle: Bundle { override ?? Bundle.main }

    /// The language actually in use, e.g. "en" or "zh-Hans".
    static var language: String {
        if let override { return override.bundleURL.deletingPathExtension().lastPathComponent }
        return Bundle.main.preferredLocalizations.first ?? "en"
    }

    static var isChinese: Bool { language.hasPrefix("zh") }

    static var locale: Locale { Locale(identifier: isChinese ? "zh_CN" : "en_US") }

    static func t(_ key: String) -> String {
        bundle.localizedString(forKey: key, value: key, table: nil)
    }

    static func f(_ key: String, _ args: CVarArg...) -> String {
        String(format: t(key), locale: locale, arguments: args)
    }

    /// Forces a language from an `.lproj` folder, used by `--snapshot --lang`.
    static func use(lproj path: String) {
        override = Bundle(path: path)
    }
}
