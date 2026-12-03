//! The user's language (ARCHITECTURE.md, "Translations"): the catalogs `po/i18n.py mo` compiles, read here without
//! the C library's gettext, so the static daemon reads them too. The language is chosen by gettext's own rules, so
//! the GNOME app's Blueprint texts, which GTK looks up through gettext, agree with the rest.
//!
//! Every text marked here carries a comment for translators on the lines just above it (`// Translators: ...`), which
//! `po/i18n.py extract` puts beside it in the catalogs.

use std::collections::HashMap;
use std::path::PathBuf;
use std::sync::OnceLock;

/// The catalogs' name, `<locale directory>/<language>/LC_MESSAGES/verso.mo`.
pub const DOMAIN: &str = "verso";

/// A language's translations: each text's forms by its key (the English, or its context and the English joined by
/// U+0004, as gettext joins them), and the rule that picks a plural's form.
#[derive(Default)]
struct Catalog {
    texts: HashMap<String, Vec<String>>,
    plural: Option<Plural>,
    /// The language it is, as its folder is named (`da`, `pt_BR`).
    language: Option<String>,
}

fn catalog() -> &'static Catalog {
    static CATALOG: OnceLock<Catalog> = OnceLock::new();
    CATALOG.get_or_init(|| {
        let Some(directory) = locale_directory() else { return Catalog::default() };
        languages(&|name| std::env::var(name).ok())
            .into_iter()
            .find_map(|language| {
                let bytes = std::fs::read(directory.join(&language).join("LC_MESSAGES").join(format!("{DOMAIN}.mo"))).ok()?;
                Some(Catalog { language: Some(language), ..read_mo(&bytes) })
            })
            .unwrap_or_default()
    })
}

/// The language the texts are in, as its catalog is named (`da`, `zh_CN`); `None` for English, which has no catalog.
/// Dates take the month's and the day's names in it (`verso_desktop::text`).
pub fn language() -> Option<&'static str> {
    catalog().language.as_deref()
}

/// The languages Verso can be set to (`app.language`), by their catalogs' names, each named in itself, as a list of
/// languages names them so that a person who reads only that one finds it: never translated. The same as
/// `po/i18n.py`'s `LANGUAGES`, and English.
pub const LANGUAGE_NAMES: &[(&str, &str)] = &[
    ("en", "English"),
    ("da", "Dansk"),
    ("de", "Deutsch"),
    ("es", "Español"),
    ("fr", "Français"),
    ("it", "Italiano"),
    ("ja", "日本語"),
    ("nl", "Nederlands"),
    ("pt", "Português (Brasil)"),
    ("zh_CN", "简体中文"),
];

/// A language's own name ([`LANGUAGE_NAMES`]).
pub fn language_name(language: &str) -> Option<&'static str> {
    LANGUAGE_NAMES.iter().find(|(known, _)| *known == language).map(|(_, name)| *name)
}

/// Where the person's own `LANGUAGE` is kept while Verso's setting stands in for it, empty where it was not set, so a
/// program Verso starts (the service, the window opened again) begins from the system's language, not the choice it
/// inherited.
const SYSTEM_LANGUAGE: &str = "VERSO_SYSTEM_LANGUAGE";

/// Show Verso's texts in `chosen` (`app.language`: a language of [`LANGUAGE_NAMES`], or `system`) rather than in the
/// system's language, by putting it first in `LANGUAGE`, which gettext, GTK and [`tr`] follow. Called first thing,
/// before a text is looked up and before GTK starts, while the program runs on one thread.
pub fn use_language(chosen: &str) {
    if let Some(system) = std::env::var_os(SYSTEM_LANGUAGE) {
        if system.is_empty() {
            std::env::remove_var("LANGUAGE");
        } else {
            std::env::set_var("LANGUAGE", system);
        }
        std::env::remove_var(SYSTEM_LANGUAGE);
    }
    if language_name(chosen).is_none() {
        return;
    }
    std::env::set_var(SYSTEM_LANGUAGE, std::env::var_os("LANGUAGE").unwrap_or_default());
    std::env::set_var("LANGUAGE", chosen);
}

/// [`use_language`] with the language chosen in `config.toml` (`app.language`); the system's where it cannot be read.
pub fn use_chosen_language(paths: &crate::paths::Paths) {
    let chosen = std::fs::read_to_string(paths.config_file())
        .ok()
        .and_then(|text| verso_core::settings::Config::from_toml(&text).ok())
        .map_or("system", |config| config.app_language);
    use_language(chosen);
}

/// The system's language among those Verso can be set to, as the person's settings give it before Verso's own
/// ([`use_language`]): what "System" stands for in Preferences. `None` when it is none of them (Verso is then in
/// English).
pub fn system_language() -> Option<&'static str> {
    let kept = std::env::var(SYSTEM_LANGUAGE).ok();
    let variable = |name: &str| match (&kept, name) {
        (Some(kept), "LANGUAGE") => Some(kept.clone()),
        _ => std::env::var(name).ok(),
    };
    known_language(&languages(&variable))
}

/// The first of `wanted` (gettext's list, `da_DK` then `da`) that Verso can be set to.
fn known_language(wanted: &[String]) -> Option<&'static str> {
    wanted.iter().find_map(|language| LANGUAGE_NAMES.iter().find(|(known, _)| known == language).map(|(known, _)| *known))
}

/// The languages offered (`verso-languages` beside the catalogs, which `po/i18n.py mo` writes): those with nearly
/// every text translated, which Preferences lets a person choose.
pub fn offered_languages() -> Vec<&'static str> {
    let listed = locale_directory().and_then(|directory| std::fs::read_to_string(directory.join("verso-languages")).ok()).unwrap_or_default();
    listed.lines().filter_map(|line| LANGUAGE_NAMES.iter().find(|(known, _)| *known == line.trim()).map(|(known, _)| *known)).collect()
}

/// A text in the user's language, or as it is when the language has no catalog or the catalog lacks the text.
/// `{name}` placeholders are left for the caller to fill in with `replace`. A table's text in a context
/// (`to_translate_in!`) comes joined to it, and without a translation is its English alone.
pub fn tr(text: &str) -> &str {
    catalog().texts.get(text).and_then(|forms| forms.first()).map_or_else(|| english(text), String::as_str)
}

/// A text's English, without the context `to_translate_in!` joins to it.
fn english(text: &str) -> &str {
    text.split_once('\u{4}').map_or(text, |(_, english)| english)
}

/// A text whose English has more than one meaning, told apart by `context` (Archive the action, `"verb"`, and Archive
/// the page): the translation of that meaning.
pub fn tr_in<'a>(context: &str, text: &'a str) -> &'a str {
    catalog().texts.get(&format!("{context}\u{4}{text}")).and_then(|forms| forms.first()).map_or(text, String::as_str)
}

/// A text with a count in it, in the form the user's language gives `count`: `one` and `other` are English's, as
/// `tr_n("{count} photo", "{count} photos", count)`, and the caller fills in `{count}`.
pub fn tr_n<'a>(one: &'a str, other: &'a str, count: u64) -> &'a str {
    let catalog = catalog();
    let translated = catalog.texts.get(one).filter(|forms| forms.len() > 1);
    match (translated, &catalog.plural) {
        (Some(forms), Some(plural)) => forms.get(plural.form(count)).or(forms.last()).map_or(other, String::as_str),
        _ if count == 1 => one,
        _ => other,
    }
}

/// A text in a table, translated where it shows (with `tr` on the table's value): marks it for `po/i18n.py`, which
/// finds it here with its comment, and gives it back as it is.
pub const fn to_translate(text: &'static str) -> &'static str {
    text
}

/// A text in a table whose English has more than one meaning, told apart by its context (Albums the heading in
/// Preferences, `to_translate_in!("settings", "Albums")`, beside Albums the drive's folder, which keeps its name):
/// marks it for `po/i18n.py` as `to_translate` does, and gives back the context and the text joined by U+0004, as
/// gettext joins them, which `tr` looks up where it shows.
#[macro_export]
macro_rules! to_translate_in {
    ($context:literal, $text:literal) => {
        concat!($context, "\u{4}", $text)
    };
}

/// Where the catalogs are, beside the install's programs: `share/locale` in its folder (the tarball, which Homebrew's
/// cask installs, keeps everything in one folder), or in `../share/locale` (`/usr/bin` and `/usr/share/locale`, and a
/// Flatpak's `/app`).
pub fn locale_directory() -> Option<PathBuf> {
    let folder = crate::programs::install_folder()?;
    [folder.join("share/locale"), folder.join("../share/locale")].into_iter().find(|candidate| candidate.is_dir())
}

/// The catalogs to try, most wanted first, by gettext's rules: `LANGUAGE`'s list, unless the locale is C, then the
/// first of `LC_ALL`, `LC_MESSAGES` and `LANG` that is set. Each as `da_DK`, then `da`.
pub(crate) fn languages(variable: &dyn Fn(&str) -> Option<String>) -> Vec<String> {
    let locale = ["LC_ALL", "LC_MESSAGES", "LANG"].iter().find_map(|name| variable(name).filter(|value| !value.is_empty()));
    let Some(locale) = locale else { return Vec::new() };
    if locale == "C" || locale == "POSIX" || locale.starts_with("C.") {
        return Vec::new();
    }
    let wanted = variable("LANGUAGE").filter(|value| !value.is_empty()).unwrap_or_else(|| locale.clone());
    let mut out = Vec::new();
    for entry in wanted.split(':') {
        let name = entry.split(['.', '@']).next().unwrap_or_default();
        if name.is_empty() {
            continue;
        }
        for candidate in [Some(name), name.split('_').next()].into_iter().flatten() {
            if !out.iter().any(|known: &String| known == candidate) {
                out.push(candidate.to_owned());
            }
        }
    }
    out
}

/// The translations of a GNU `.mo` file, and its plural rule; empty when it is not one.
fn read_mo(bytes: &[u8]) -> Catalog {
    let word = |at: usize, big_endian: bool| -> Option<usize> {
        let field: [u8; 4] = bytes.get(at..at + 4)?.try_into().ok()?;
        Some(if big_endian { u32::from_be_bytes(field) } else { u32::from_le_bytes(field) } as usize)
    };
    let big_endian = match word(0, false) {
        Some(0x950412de) => false,
        Some(0xde120495) => true,
        _ => return Catalog::default(),
    };
    let text = |table: usize, index: usize| -> Option<String> {
        let length = word(table + 8 * index, big_endian)?;
        let offset = word(table + 8 * index + 4, big_endian)?;
        String::from_utf8(bytes.get(offset..offset + length)?.to_vec()).ok()
    };
    let (Some(count), Some(originals), Some(translations)) =
        (word(8, big_endian), word(12, big_endian), word(16, big_endian))
    else {
        return Catalog::default();
    };
    let mut catalog = Catalog::default();
    for index in 0..count {
        let (Some(original), Some(translated)) = (text(originals, index), text(translations, index)) else { continue };
        if original.is_empty() {
            // The header: its plural rule, as `Plural-Forms: nplurals=2; plural=(n != 1);`.
            catalog.plural = translated
                .lines()
                .find_map(|line| line.strip_prefix("Plural-Forms:"))
                .and_then(|rule| rule.split("plural=").nth(1))
                .and_then(|expression| Plural::parse(expression.trim().trim_end_matches(';')));
            continue;
        }
        // A plural's original is its English singular and plural, apart by a zero byte, and its translation every
        // form so; the singular is the key.
        let key = original.split('\0').next().unwrap_or_default().to_owned();
        catalog.texts.insert(key, translated.split('\0').map(str::to_owned).collect());
    }
    catalog
}

/// A plural rule as gettext writes it (`n%10==1 && n%100!=11 ? 0 : 1`), parsed once: C's operators on whole numbers.
#[derive(Debug, Clone, PartialEq)]
enum Plural {
    Count,
    Number(u64),
    Not(Box<Plural>),
    Binary(Box<Plural>, Operator, Box<Plural>),
    Choice(Box<Plural>, Box<Plural>, Box<Plural>),
}

#[derive(Debug, Clone, Copy, PartialEq)]
enum Operator {
    Or,
    And,
    Equal,
    NotEqual,
    Less,
    LessOrEqual,
    Greater,
    GreaterOrEqual,
    Plus,
    Minus,
    Times,
    Divided,
    Remainder,
}

impl Plural {
    /// The form for `count`.
    fn form(&self, count: u64) -> usize {
        self.value(count) as usize
    }

    fn value(&self, count: u64) -> u64 {
        match self {
            Plural::Count => count,
            Plural::Number(number) => *number,
            Plural::Not(inner) => u64::from(inner.value(count) == 0),
            Plural::Choice(test, yes, no) => if test.value(count) != 0 { yes.value(count) } else { no.value(count) },
            Plural::Binary(left, operator, right) => {
                let (left, right) = (left.value(count), right.value(count));
                match operator {
                    Operator::Or => u64::from(left != 0 || right != 0),
                    Operator::And => u64::from(left != 0 && right != 0),
                    Operator::Equal => u64::from(left == right),
                    Operator::NotEqual => u64::from(left != right),
                    Operator::Less => u64::from(left < right),
                    Operator::LessOrEqual => u64::from(left <= right),
                    Operator::Greater => u64::from(left > right),
                    Operator::GreaterOrEqual => u64::from(left >= right),
                    Operator::Plus => left.wrapping_add(right),
                    Operator::Minus => left.wrapping_sub(right),
                    Operator::Times => left.wrapping_mul(right),
                    Operator::Divided => left.checked_div(right).unwrap_or(0),
                    Operator::Remainder => left.checked_rem(right).unwrap_or(0),
                }
            }
        }
    }

    fn parse(expression: &str) -> Option<Plural> {
        let tokens = tokens(expression)?;
        let mut position = 0;
        let rule = choice(&tokens, &mut position)?;
        (position == tokens.len()).then_some(rule)
    }
}

#[derive(Debug, Clone, PartialEq)]
enum Token {
    Count,
    Number(u64),
    Symbol(&'static str),
}

fn tokens(expression: &str) -> Option<Vec<Token>> {
    const SYMBOLS: [&str; 18] =
        ["||", "&&", "==", "!=", "<=", ">=", "<", ">", "+", "-", "*", "/", "%", "!", "?", ":", "(", ")"];
    let mut out = Vec::new();
    let mut rest = expression;
    while let Some(first) = rest.chars().next() {
        if first.is_whitespace() {
            rest = &rest[first.len_utf8()..];
        } else if first == 'n' {
            out.push(Token::Count);
            rest = &rest[1..];
        } else if first.is_ascii_digit() {
            let digits = rest.find(|character: char| !character.is_ascii_digit()).unwrap_or(rest.len());
            out.push(Token::Number(rest[..digits].parse().ok()?));
            rest = &rest[digits..];
        } else {
            let symbol = SYMBOLS.iter().find(|symbol| rest.starts_with(**symbol))?;
            out.push(Token::Symbol(symbol));
            rest = &rest[symbol.len()..];
        }
    }
    Some(out)
}

/// `test ? yes : no`, the loosest, and right to left.
fn choice(tokens: &[Token], position: &mut usize) -> Option<Plural> {
    let test = binary(tokens, position, 0)?;
    if tokens.get(*position) != Some(&Token::Symbol("?")) {
        return Some(test);
    }
    *position += 1;
    let yes = choice(tokens, position)?;
    if tokens.get(*position) != Some(&Token::Symbol(":")) {
        return None;
    }
    *position += 1;
    let no = choice(tokens, position)?;
    Some(Plural::Choice(Box::new(test), Box::new(yes), Box::new(no)))
}

/// C's binary operators, loosest first.
const LEVELS: [&[(&str, Operator)]; 6] = [
    &[("||", Operator::Or)],
    &[("&&", Operator::And)],
    &[("==", Operator::Equal), ("!=", Operator::NotEqual)],
    &[("<=", Operator::LessOrEqual), (">=", Operator::GreaterOrEqual), ("<", Operator::Less), (">", Operator::Greater)],
    &[("+", Operator::Plus), ("-", Operator::Minus)],
    &[("*", Operator::Times), ("/", Operator::Divided), ("%", Operator::Remainder)],
];

fn binary(tokens: &[Token], position: &mut usize, level: usize) -> Option<Plural> {
    let Some(operators) = LEVELS.get(level) else { return unary(tokens, position) };
    let mut left = binary(tokens, position, level + 1)?;
    while let Some(Token::Symbol(symbol)) = tokens.get(*position) {
        let Some((_, operator)) = operators.iter().find(|(name, _)| name == symbol) else { break };
        *position += 1;
        let right = binary(tokens, position, level + 1)?;
        left = Plural::Binary(Box::new(left), *operator, Box::new(right));
    }
    Some(left)
}

fn unary(tokens: &[Token], position: &mut usize) -> Option<Plural> {
    let token = tokens.get(*position)?.clone();
    *position += 1;
    match token {
        Token::Count => Some(Plural::Count),
        Token::Number(number) => Some(Plural::Number(number)),
        Token::Symbol("!") => Some(Plural::Not(Box::new(unary(tokens, position)?))),
        Token::Symbol("(") => {
            let inner = choice(tokens, position)?;
            (tokens.get(*position) == Some(&Token::Symbol(")"))).then(|| *position += 1)?;
            Some(inner)
        }
        Token::Symbol(_) => None,
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::path::Path;

    fn environment(pairs: &[(&str, &str)]) -> impl Fn(&str) -> Option<String> {
        let pairs: Vec<(String, String)> = pairs.iter().map(|(name, value)| (name.to_string(), value.to_string())).collect();
        move |name| pairs.iter().find(|(known, _)| known == name).map(|(_, value)| value.clone())
    }

    #[test]
    fn languages_follow_gettexts_rules() {
        assert_eq!(languages(&environment(&[("LANG", "da_DK.UTF-8")])), ["da_DK", "da"]);
        assert_eq!(languages(&environment(&[("LANG", "en_US.UTF-8"), ("LC_ALL", "de_DE.UTF-8")])), ["de_DE", "de"]);
        assert_eq!(languages(&environment(&[("LANG", "da_DK.UTF-8"), ("LANGUAGE", "pt_BR:fr")])), ["pt_BR", "pt", "fr"]);
        assert_eq!(languages(&environment(&[("LANG", "sr_RS@latin")])), ["sr_RS", "sr"]);
        // LANGUAGE is ignored under the C locale, as gettext ignores it.
        assert!(languages(&environment(&[("LANG", "C.UTF-8"), ("LANGUAGE", "da")])).is_empty());
        assert!(languages(&environment(&[])).is_empty());
    }

    #[test]
    fn the_systems_language_is_the_first_verso_can_be_set_to() {
        let known = |pairs: &[(&str, &str)]| known_language(&languages(&environment(pairs)));
        assert_eq!(known(&[("LANG", "da_DK.UTF-8")]), Some("da"));
        assert_eq!(known(&[("LANG", "zh_CN.UTF-8")]), Some("zh_CN"));
        assert_eq!(known(&[("LANG", "en_US.UTF-8")]), Some("en"));
        assert_eq!(known(&[("LANG", "sv_SE.UTF-8"), ("LANGUAGE", "sv:de")]), Some("de"));
        assert_eq!(known(&[("LANG", "sv_SE.UTF-8")]), None);
    }

    #[test]
    fn every_catalog_has_a_name_in_its_own_language() {
        let tool = std::fs::read_to_string(Path::new(env!("CARGO_MANIFEST_DIR")).join("../../po/i18n.py")).expect("po/i18n.py is read");
        let start = tool.find("LANGUAGES = {").expect("po/i18n.py names its languages");
        let table = &tool[start..start + tool[start..].find('}').expect("the table ends")];
        let catalogs: Vec<&str> = table.split('"').skip(1).step_by(4).collect();
        let named: Vec<&str> = LANGUAGE_NAMES.iter().map(|(language, _)| *language).filter(|language| *language != "en").collect();
        assert_eq!(catalogs, named);
    }

    #[test]
    fn reads_the_catalogs_the_tool_compiles() {
        let directory = tempfile::tempdir().expect("a temporary directory");
        let catalog = directory.path().join("da.po");
        std::fs::write(&catalog, "msgid \"\"\nmsgstr \"Content-Type: text/plain; charset=UTF-8\\n\"\n\nmsgid \"Sign In\"\nmsgstr \"Log ind\"\n\nmsgid \"Back\"\nmsgstr \"\"\n")
            .expect("the catalog is written");
        let compiled = compile(directory.path(), &catalog, "da");
        let translations = read_mo(&std::fs::read(compiled).expect("the tool compiled it")).texts;
        assert_eq!(translations.get("Sign In").map(|forms| forms[0].as_str()), Some("Log ind"));
        assert_eq!(translations.len(), 1, "untranslated texts and the header are left out: {translations:?}");
        assert!(read_mo(b"not a catalog").texts.is_empty());
    }

    #[test]
    fn reads_plurals_and_contexts_by_the_languages_rule() {
        let directory = tempfile::tempdir().expect("a temporary directory");
        let catalog = directory.path().join("ru.po");
        std::fs::write(
            &catalog,
            "msgid \"\"\nmsgstr \"Content-Type: text/plain; charset=UTF-8\\n\"\n\n\
             msgid \"{count} photo\"\nmsgid_plural \"{count} photos\"\n\
             msgstr[0] \"{count} фотография\"\nmsgstr[1] \"{count} фотографии\"\nmsgstr[2] \"{count} фотографий\"\n\n\
             msgctxt \"verb\"\nmsgid \"Archive\"\nmsgstr \"Архивировать\"\n",
        )
        .expect("the catalog is written");
        let compiled = read_mo(&std::fs::read(compile(directory.path(), &catalog, "ru")).expect("the tool compiled it"));
        let plural = compiled.plural.clone().expect("the header's plural rule is read");
        let forms = &compiled.texts["{count} photo"];
        let form = |count: u64| forms[plural.form(count)].as_str();
        assert_eq!(form(1), "{count} фотография");
        assert_eq!(form(3), "{count} фотографии");
        assert_eq!(form(5), "{count} фотографий");
        assert_eq!(form(11), "{count} фотографий");
        assert_eq!(form(21), "{count} фотография");
        assert_eq!(form(22), "{count} фотографии");
        assert_eq!(compiled.texts["verb\u{4}Archive"], ["Архивировать"]);
    }

    #[test]
    fn plural_rules_follow_c() {
        let arabic = Plural::parse("(n==0 ? 0 : n==1 ? 1 : n==2 ? 2 : n%100>=3 && n%100<=10 ? 3 : n%100>=11 ? 4 : 5)")
            .expect("Arabic's rule parses");
        let forms: Vec<usize> = [0, 1, 2, 3, 10, 11, 99, 100, 102, 103].iter().map(|count| arabic.form(*count)).collect();
        assert_eq!(forms, [0, 1, 2, 3, 3, 4, 4, 5, 5, 3]);
        let french = Plural::parse("(n > 1)").expect("French's rule parses");
        assert_eq!([0, 1, 2].map(|count| french.form(count)), [0, 0, 1]);
        assert_eq!(Plural::parse("0").map(|rule| rule.form(7)), Some(0));
        assert_eq!(Plural::parse("!n").map(|rule| rule.form(0)), Some(1));
        assert!(Plural::parse("n ==").is_none());
        assert!(Plural::parse("(n != 1").is_none());
    }

    #[test]
    fn english_counts_without_a_catalog() {
        assert_eq!(tr_n("{count} photo", "{count} photos", 1), "{count} photo");
        assert_eq!(tr_n("{count} photo", "{count} photos", 0), "{count} photos");
        assert_eq!(tr_in("verb", "Archive"), "Archive");
        assert_eq!(to_translate("Date Folders"), "Date Folders");
        assert_eq!(crate::to_translate_in!("page", "Albums"), "page\u{4}Albums");
        assert_eq!(tr(crate::to_translate_in!("page", "Albums")), "Albums");
    }

    /// Compile one catalog with `po/i18n.py`'s own compiler, by loading the tool as a module.
    fn compile(directory: &Path, catalog: &Path, language: &str) -> PathBuf {
        let tool = Path::new(env!("CARGO_MANIFEST_DIR")).join("../../po/i18n.py");
        let script = "import importlib.util, sys\nfrom pathlib import Path\nspec = importlib.util.spec_from_file_location('i18n', sys.argv[1])\ntool = importlib.util.module_from_spec(spec)\nspec.loader.exec_module(tool)\ntool.LANGUAGES = {sys.argv[4]: sys.argv[4]}\ntool.PLURALS.setdefault('ru', ('nplurals=3; plural=(n%10==1 && n%100!=11 ? 0 : n%10>=2 && n%10<=4 && (n%100<12 || n%100>14) ? 1 : 2);', ['one', 'few', 'many']))\ntool.PO = Path(sys.argv[2]).parent\ntool.extract = lambda: ({}, [])\ntool.command_mo(sys.argv[3])\n";
        let status = std::process::Command::new("python3")
            .args(["-c", script])
            .arg(&tool)
            .arg(catalog)
            .arg(directory.join("locale"))
            .arg(language)
            .status()
            .expect("python3 runs");
        assert!(status.success());
        directory.join("locale").join(language).join("LC_MESSAGES").join(format!("{DOMAIN}.mo"))
    }
}
