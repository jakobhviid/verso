// The person's language (ARCHITECTURE.md, "Translations"): the texts every Apple target shows, looked up in the
// `Verso` tables `po/i18n.py apple` writes from po/, the one source for every platform. Each text is marked with tr()
// and a comment for whoever translates it, which po/i18n.py extract puts beside it in the catalogs:
//
//     tr("Sign In", comment: "The button that signs in to the server with what was typed above it.")
//     tr("Archive", context: "verb", comment: "The menu item that moves the selected photos to Immich's Archive.")
//     tr("Files in Upload: {count}", ["count": count.formatted()], comment: "...")
//     tr(one: "{count} photo", other: "{count} photos", count: count, comment: "...")
//
// The English is the key and stays as it is where a language has no translation of it. `{name}` marks a value, which
// a translation may move; the values are filled in after the lookup.

import Foundation

/// A text in the person's language.
public func tr(_ text: String, context: String? = nil, comment: StaticString) -> String {
    Translation.look(text, context: context)
}

/// A text in the person's language, its `{name}` placeholders filled in with `values`.
public func tr(_ text: String, _ values: KeyValuePairs<String, any CustomStringConvertible>, context: String? = nil,
               comment: StaticString) -> String {
    Translation.fill(Translation.look(text, context: context), values)
}

/// A text marked for translation where it is written rather than here, as the core's tables of titles are (the
/// settings' descriptions and choices, which po/i18n.py reads from the Rust): looked up where it shows.
public func tr(marked text: String) -> String {
    Translation.look(text, context: nil)
}

/// A text with a count in it, in the form the person's language gives `count`: `one` and `other` are English's, and
/// `{count}` is filled in with the count as the person's locale writes numbers, along with `values`.
public func tr(one: String, other: String, count: Int, _ values: KeyValuePairs<String, any CustomStringConvertible> = [:],
               context: String? = nil, comment: StaticString) -> String {
    let form = Translation.plural(one: one, other: other, count: count, context: context)
    return Translation.fill(form.replacingOccurrences(of: "{count}", with: count.formatted()), values)
}

public enum Translation {
    /// The tables' name in each target's `<language>.lproj`.
    static let table = "Verso"
    /// What a lookup gives back for a text the table lacks; a text never is it.
    private static let missing = "\u{1}"

    /// A text's key in the tables: the English, or its context and the English joined as gettext joins them.
    static func key(_ text: String, context: String?) -> String {
        context.map { "\($0)\u{4}\(text)" } ?? text
    }

    static func look(_ text: String, context: String?) -> String {
        let found = Bundle.main.localizedString(forKey: key(text, context: context), value: missing, table: table)
        return found == missing ? text : found
    }

    /// The form for `count`: the table's `.stringsdict` picks it by the language's rule; without one, English's.
    static func plural(one: String, other: String, count: Int, context: String?) -> String {
        let format = Bundle.main.localizedString(forKey: key(one, context: context), value: missing, table: table)
        guard format != missing else { return count == 1 ? one : other }
        return String.localizedStringWithFormat(format, count)
    }

    static func fill(_ text: String, _ values: KeyValuePairs<String, any CustomStringConvertible>) -> String {
        values.reduce(text) { filled, value in
            filled.replacingOccurrences(of: "{\(value.key)}", with: value.value.description)
        }
    }

    /// The languages Verso's texts are in, as the build put them: English and those with 95% of their texts translated
    /// (`po/i18n.py languages`), by their codes, for a choice of language in Settings.
    public static var languages: [String] {
        Bundle.main.localizations.filter {
            Bundle.main.path(forResource: table, ofType: "strings", inDirectory: nil, forLocalization: $0) != nil
        }.sorted()
    }

    /// The language chosen for Verso alone, or nil for the system's: Apple's own per-app setting, which iOS's and
    /// macOS's Settings write and which a choice in Verso's Settings writes too. It takes effect when Verso starts.
    public static var chosen: String? {
        get { (UserDefaults.standard.persistentDomain(forName: Bundle.main.bundleIdentifier ?? "")?["AppleLanguages"] as? [String])?.first }
        set {
            if let newValue { UserDefaults.standard.set([newValue], forKey: "AppleLanguages") }
            else { UserDefaults.standard.removeObject(forKey: "AppleLanguages") }
        }
    }

    /// The language Verso's texts are in as it runs, which it took when it started.
    public static var current: String {
        Bundle.main.preferredLocalizations.first ?? "en"
    }

    /// The language Verso's texts are in when it follows the system's: the first of the system's languages it has.
    public static var system: String {
        let preferred = UserDefaults.standard.persistentDomain(forName: UserDefaults.globalDomain)?["AppleLanguages"]
            as? [String] ?? Locale.preferredLanguages
        return Bundle.preferredLocalizations(from: languages, forPreferences: preferred).first ?? "en"
    }

    /// A language's name in that language (Dansk, Deutsch), as a list of languages shows each.
    public static func name(of code: String) -> String {
        let locale = Locale(identifier: code)
        return locale.localizedString(forIdentifier: code)?.capitalized(with: locale) ?? code
    }
}
