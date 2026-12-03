#!/usr/bin/env python3
"""The translations' one tool (ARCHITECTURE.md, "Translations"). The catalogs in this folder are the single source for
every platform: one `<language>.po` per language, made from `verso.pot`, which this tool extracts from the sources.

    po/i18n.py extract            write verso.pot from the sources, and bring every .po in line with it (a text
                                  whose English changes only in its mnemonic, `_`, keeps its translation)
    po/i18n.py check              fail when the template is stale, a text has no comment for translators, a
                                  translation drops a placeholder, a plural lacks its forms, or a Swift text in a
                                  folder of ENFORCED is shown without tr() (CI runs it)
    po/i18n.py unmarked [PATH...] list the Swift texts a person sees that do not go through tr() yet, under PATHs
    po/i18n.py languages          the languages offered: those with 95% of their texts translated
    po/i18n.py mo DIRECTORY       compile DIRECTORY/<language>/LC_MESSAGES/verso.mo, for Linux, and
                                  DIRECTORY/verso-languages, the languages offered
    po/i18n.py apple DIRECTORY    write the Apple targets' tables into DIRECTORY (`apple_tables` says which)
    po/i18n.py desktop IN OUT     write the desktop entry IN with its Comment and Keywords in every language, as OUT
    po/i18n.py touched BASE       the sources, one a line, of every text whose English or translation changed since
                                  the git revision BASE: which platforms a change of the catalogs reaches
                                  (ci/release.sh internal)

The text in English is the key (gettext's msgid) on every platform, with a context where one English text has two
meanings, and `{name}` marks a value filled in at run time. Every text carries a comment in English for whoever
translates it: what it means and where it shows. Texts are marked so:

    Rust        tr("Sign In"), tr_in("verb", "Archive"), tr_n("{count} photo", "{count} photos", count), and
                to_translate("...") in a table of texts translated where they show (to_translate_in!("settings",
                "Albums") in a context), each with a `// Translators: ...` comment on the lines just above
    Swift       tr("Sign In", comment: "..."), tr("Archive", context: "verb", comment: "..."),
                tr("Files: {count}", ["count": count], comment: "..."),
                tr(one: "{count} photo", other: "{count} photos", count: count, comment: "..."), and
                LocalizedStringResource("Open Album", table: "Verso", comment: "...") where App Intents need a
                text they read at build time; an App Shortcut's phrases with a `// Translators: ...` comment
                above, `\\(.applicationName)` written `${applicationName}` in the catalogs
    Blueprint   _("Sign In") and C_("verb", "Archive"), with a `/* Translators: ... */` comment above
    C, Python   dgettext(TEXT_DOMAIN, "...") and translate("..."), with a `Translators:` comment above

A Swift text a person sees that stays English on purpose (a name, an example, a contract such as the AI agents'
tools) carries `// Untranslated: why` on its line or the line above, which `unmarked` and `check` take as said.

Python's standard library only, so it runs on the Mac and in every build container as it is.
"""

import json
import plistlib
import re
import struct
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
PO = ROOT / "po"
TEMPLATE = PO / "verso.pot"
# Texts allowed to wait for their comment for translators, one [context, English] a line; none do, and without the file
# the check fails on every text without a comment. It fails too on a line here whose text has one or is gone.
UNCOMMENTED = PO / "uncommented.txt"
DOMAIN = "verso"
# The Apple targets' table tr() and the App Intents' LocalizedStringResource look texts up in (`apple`).
APPLE_TABLE = "Verso"

# The languages, by gettext's code, with Apple's where it differs. `pt` is Brazilian Portuguese, which both platforms
# also offer for Portugal; `en` is the source and has no catalog.
LANGUAGES = {
    "da": "da", "de": "de", "es": "es", "fr": "fr", "it": "it", "ja": "ja", "nl": "nl", "pt": "pt", "zh_CN": "zh-Hans",
}

# Each language's plural rule as gettext writes it, and the forms in its order by CLDR's names, which Apple's
# .stringsdict uses: the rule for whole numbers, which is what Verso counts.
ONE_OTHER = ("nplurals=2; plural=(n != 1);", ["one", "other"])
ZERO_AND_ONE = ("nplurals=2; plural=(n > 1);", ["one", "other"])
ONLY_OTHER = ("nplurals=1; plural=0;", ["other"])
PLURALS = {
    "en": ONE_OTHER, "da": ONE_OTHER, "de": ONE_OTHER, "es": ONE_OTHER, "fr": ZERO_AND_ONE, "it": ONE_OTHER,
    "ja": ONLY_OTHER, "nl": ONE_OTHER, "pt": ZERO_AND_ONE, "zh_CN": ONLY_OTHER,
}

# A language is offered (in the apps' language settings, and as an Apple localization) once this share of its texts
# is translated, so nobody chooses a language and meets English on every other screen.
OFFERED_SHARE = 0.95

LITERAL = r'"((?:[^"\\]|\\.)*)"'
# A row of a table of titles: a key in lower case, then its title in English, which the app translates where it
# shows it, as `("grouping", "Date Folders")`.
TITLE_ROW = r'\("[a-z.]+", ' + LITERAL

# Where the marked texts are: Rust, Swift, Blueprint, C and Python, read call by call.
CALL_SOURCES = [
    ("linux/**/*.rs", "rust"),
    ("shared/**/*.rs", "rust"),
    ("linux/verso/src/*.blp", "blueprint"),
    ("linux/files-extension/*.c", "c"),
    ("linux/files-extension/*.py", "python"),
    ("mac/**/*.swift", "swift"),
    ("ios/**/*.swift", "swift"),
]
# Tests, tools and walks hold no texts anyone sees.
SKIPPED = ("/tests/", "Tests/", "/tools/", "/build/", "/target/", "/.build/")

# Texts in tables that are not calls: rows of titles, and the settings table, which the core keeps unmarked.
PATTERN_SOURCES = [
    *[(f"linux/verso-desktop/src/{name}.rs", [TITLE_ROW]) for name in ("lib", "preferences", "instance", "session")],
    # The settings pages' layout: each page's and group's title, and the lines under rows.
    ("linux/verso-desktop/src/preferences.rs", [r"\btitle: " + LITERAL, r"\bSome\(\s*" + LITERAL,
                                                r'\b(?:row|section)\(\s*"[a-z._]+",\s*' + LITERAL,
                                                r'\("[a-z._]+", ' + LITERAL]),
    ("linux/verso/src/drive_preferences.rs", [TITLE_ROW]),
    ("shared/verso-core/src/settings.rs", [r"description: " + LITERAL, r'"[A-Za-z0-9-]+" => ' + LITERAL]),
    ("shared/verso-bridge/src/lib.rs", [TITLE_ROW]),
]

# Each kind of source: the calls that mark a text, and their arguments by name or place.
CALLS = {
    "rust": {"tr": ["text"], "tr_in": ["context", "text"], "tr_n": ["text", "plural"], "to_translate": ["text"],
             "to_translate_in!": ["context", "text"]},
    "swift": {"tr": ["text"], "LocalizedStringResource": ["text"]},
    "blueprint": {"_": ["text"], "C_": ["context", "text"]},
    "c": {"dgettext": [None, "text"]},
    "python": {"translate": ["text"]},
}
# Swift's named arguments, as the catalog names them.
SWIFT_LABELS = {"context": "context", "comment": "comment", "one": "text", "other": "plural"}

# Names and examples, never translated: the drive's own folders among them, which keep their names in every
# language (SPEC.md, "Names"), so a switch or a setting that names one names it as the drive shows it. The same English
# as the gallery's page, heading or filter is translated in a context of its own (`tr_in("page", "Albums")`).
UNTRANSLATED = {
    "Immich Mount", "Immich Drive", "Immich", "Immich Crosslink", "photos.example.org",
    "Photos", "Albums", "People", "Places", "Favorites", "Archive", "Upload",
}

# The launcher entries, whose Comment and Keywords every package carries in every language (`desktop`): the tarball's,
# the rpm's and the deb's, and the Flatpak's and the AppImage's, which say the same but for the drive they lack.
DESKTOP_ENTRIES = [
    ROOT / "linux/packaging/desktop/dev.hviid.Verso.desktop.in",
    ROOT / "linux/packaging/flatpak/dev.hviid.Verso.desktop",
    ROOT / "linux/packaging/appimage/dev.hviid.Verso.desktop",
]
DESKTOP_ENTRY_COMMENTS = {
    "Comment": "The app's one-line description in the desktop's list of apps and its search, under the name Verso.",
    "Keywords": "Words the desktop's app search finds Verso by. Keep the semicolons: each ends one word or phrase.",
}

# The texts the system shows from an Info.plist's top level, by key (InfoPlist.strings names no deeper key), and what
# each is, for whoever translates it. The Mac app's table goes beside the others; each other plist's in a folder of
# its own (`apple_tables`).
INFO_PLIST_COMMENTS = {
    "NSHumanReadableCopyright": "The copyright notice in the app's About window and the system's information about it.",
    "NSLocalNetworkUsageDescription": "The system's question whether Verso may reach devices on the local network, "
                                      "where an Immich server at home often is. Says why Verso asks.",
    "NSFaceIDUsageDescription": "The system's question whether Verso may use Face ID, to open the Locked Folder.",
    "NSPhotoLibraryAddUsageDescription": "The system's question whether Verso may add photos to the phone's Photos "
                                         "library, as Save to Photos does.",
    "NSPhotoLibraryUsageDescription": "The system's question whether Verso may read the phone's Photos library, to "
                                      "back it up to Immich.",
}
# The usage description of each service DeviceDiscoveryUI connects (`NSApplicationServices`, its `Advertises` and
# `Browses`: Set Up Apple TV), which sits below the top level. DeviceDiscoveryUI looks it up in InfoPlist.strings
# under a key of its own, the service's identifier and `-UsageDescription` (`verso-tv-setup-UsageDescription`), by the
# plist it is in.
SERVICE_USAGE_COMMENTS = {
    "ios": "What the iPhone says when an Apple TV asks to be set up with it, from Set Up Apple TV in Verso's "
           "Settings: why Verso connects to the TV.",
    "tv": "What the Apple TV says in the system's list of iPhones nearby to set Verso up with (Set Up with iPhone): "
          "why Verso connects to an iPhone.",
}
INFO_PLISTS = {
    "mac": ROOT / "mac/Verso/Config/Info.plist",
    "ios": ROOT / "ios/Config/Info.plist",
    "tv": ROOT / "ios/Config/TV-Info.plist",
}

# The File Provider extension's actions, which Finder names from its Info.plist. Finder looks their names up in the
# extension's Localizable.strings, by the English name, rather than in InfoPlist.strings; the extension carries the
# app's tables for that.
FILE_PROVIDER_PLIST = ROOT / "mac/Verso/Config/VersoDrive-Info.plist"
FILE_PROVIDER_COMMENT = "The name of an action in Finder's menu for a photo or folder in Verso Drive, in the Finder."


class Entry:
    """A text to translate: its English, its plural in English, its context, the comments for translators, and where
    it is used."""

    def __init__(self, text, plural=None, context=None):
        self.text = text
        self.plural = plural
        self.context = context
        self.comments = []
        self.places = []
        # An App Shortcut's phrase, which goes in the AppShortcuts table as well.
        self.phrase = False

    @property
    def key(self):
        return entry_key(self.context, self.text)


def entry_key(context, text):
    return f"{context}\x04{text}" if context else text


def unescape(text):
    """A source literal's value: Rust's line continuation, Unicode escapes (Rust's and Swift's `\\u{201c}`,
    JavaScript's `\\u201c`), and the escapes every one of these languages shares."""
    text = re.sub(r"\\\n\s*", "", text)
    return re.sub(r'\\(u\{[0-9a-fA-F]+\}|u[0-9a-fA-F]{4}|.)', unescape_one, text)


def unescape_one(match):
    escape = match.group(1)
    if escape.startswith("u") and len(escape) > 1:
        return chr(int(escape.strip("u{}"), 16))
    return {"n": "\n", "t": "\t"}.get(escape, escape)


def translators_comment(lines, line_index):
    """The comment for translators just above a line, or at its end: a `Translators:` comment, and the comment lines
    that follow it down to the line."""
    trailing = re.search(r"(?://|#|/\*)\s*Translators:\s*(.*?)\s*(?:\*/)?\s*$", lines[line_index])
    if trailing:
        return trailing.group(1)
    block = []
    index = line_index - 1
    while index >= 0:
        stripped = lines[index].strip()
        if not re.match(r"(//|#(?!\[)|/\*|\*)", stripped):
            break
        block.insert(0, re.sub(r"^(?:///?|#|/\*+|\*+/?)\s?", "", stripped).removesuffix("*/").strip())
        index -= 1
    text = " ".join(part for part in block if part)
    found = text.find("Translators:")
    return text[found + len("Translators:"):].strip() if found >= 0 else None


def string_at(source, index):
    """The string literal starting at `index` (a quote), and the index past it; None when there is no literal."""
    if source.startswith('"""', index):
        return None
    if index >= len(source) or source[index] != '"':
        return None
    position = index + 1
    while position < len(source):
        character = source[position]
        if character == "\\":
            position += 2
            continue
        if character == '"':
            return source[index + 1:position], position + 1
        position += 1
    return None


def call_arguments(source, start):
    """The arguments of the call whose opening parenthesis is at `start`, each as (label, literal or None): the label
    a Swift argument is given, and the string literal raw as written when the argument is one literal alone; None when
    the call does not close."""
    spans = []
    depth = 0
    position = start + 1
    begin = position
    while position < len(source):
        character = source[position]
        if character == '"':
            found = string_at(source, position)
            if not found:
                return None
            position = found[1]
            continue
        if character in "([{":
            depth += 1
        elif character in ")]}":
            if depth == 0:
                spans.append(source[begin:position])
                break
            depth -= 1
        elif character == "," and depth == 0:
            spans.append(source[begin:position])
            begin = position + 1
        position += 1
    else:
        return None
    arguments = []
    for span in spans:
        labelled = re.match(r"\s*([A-Za-z_]\w*)\s*:(?!:)", span)
        label = labelled.group(1) if labelled else None
        rest = span[labelled.end():] if labelled else span
        literal = re.fullmatch(r"\s*" + LITERAL + r"\s*", rest, re.S)
        arguments.append((label, literal.group(1) if literal else None))
    return arguments


def extract_calls(path, kind, found, problems):
    relative = path.relative_to(ROOT)
    source = path.read_text(encoding="utf-8")
    if kind == "rust":
        source = source.split("\n#[cfg(test)]", 1)[0]
    lines = source.split("\n")
    names = "|".join(re.escape(name) for name in CALLS[kind])
    for match in re.finditer(rf"(?<![\w.])({names})\(", source):
        before = source[max(0, match.start() - 8):match.start()]
        if re.search(r"\b(fn|func|def)\s+$", before):
            continue
        line_start = source.rfind("\n", 0, match.start()) + 1
        if re.search(r"(//|^\s*#|^\s*\*)", source[line_start:match.start()]):
            continue
        line = source.count("\n", 0, match.start()) + 1
        arguments = call_arguments(source, match.end() - 1)
        if arguments is None:
            continue
        values = {}
        if kind == "swift":
            for index, (label, literal) in enumerate(arguments):
                name = SWIFT_LABELS.get(label) if label else ("text" if index == 0 else None)
                if name:
                    values[name] = literal
        else:
            for name, (_, literal) in zip(CALLS[kind][match.group(1)], arguments):
                if name:
                    values[name] = literal
        if values.get("text") is None:
            # A variable: the text is marked where it is written (a table, `to_translate`), or it is not a text at all.
            continue
        raw = values["text"]
        if "\\(" in raw or "\\(" in (values.get("plural") or ""):
            problems.append(f"{relative}:{line}: an interpolated text cannot be looked up; use {{name}} placeholders "
                            f"and fill them in: {raw}")
            continue
        text = unescape(raw)
        context = unescape(values["context"]) if values.get("context") else None
        # A name kept in every language is left out, but not the same English in a context of its own (Archive the
        # action, `tr_in("verb", "Archive")`, beside Archive the drive's folder).
        if not re.search(r"[A-Za-z]", text) or text in UNTRANSLATED and not context:
            continue
        if kind == "swift" and match.group(1) == "LocalizedStringResource" and \
                (dict(arguments).get("table") != APPLE_TABLE or not values.get("comment")):
            problems.append(f"{relative}:{line}: LocalizedStringResource({raw!r}) needs table: \"{APPLE_TABLE}\", "
                            f"where po/i18n.py apple puts its texts, and a comment:")
        comment = unescape(values["comment"]) if values.get("comment") else translators_comment(lines, line - 1)
        add(found, problems, text, unescape(values["plural"]) if values.get("plural") else None, context, comment,
            f"{relative}:{line}")


def add(found, problems, text, plural, context, comment, place):
    key = entry_key(context, text)
    entry = found.get(key)
    if entry is None:
        entry = found[key] = Entry(text, plural, context)
    elif (entry.plural or None) != (plural or None):
        problems.append(f"{place}: {text!r} is used with and without the same plural ({entry.plural!r}, {plural!r}); "
                        f"give one of them a context")
    if comment and comment not in entry.comments:
        entry.comments.append(comment)
    entry.places.append(place)


def extract_phrases(path, found, problems):
    """An App Shortcut's phrases, which Siri and Spotlight look up in the app's AppShortcuts table, with the comment
    above the AppShortcut: `\\(.applicationName)` as the table writes it, `${applicationName}`, and a parameter
    `\\(\\.$album)` as `${album}`."""
    relative = path.relative_to(ROOT)
    source = path.read_text(encoding="utf-8")
    lines = source.split("\n")
    for match in re.finditer(r"\bphrases:\s*\[", source):
        end = source.find("]", match.end())
        line = source.count("\n", 0, match.start()) + 1
        for literal in re.finditer(LITERAL, source[match.end():end]):
            text = re.sub(r"\\\(\.applicationName\)", "${applicationName}", literal.group(1))
            text = re.sub(r"\\\(\\\.\$(\w+)\)", r"${\1}", text)
            if "\\(" in text:
                problems.append(f"{relative}:{line}: a phrase takes only the app's name and parameters: {text}")
                continue
            text = unescape(text)
            add(found, problems, text, None, None, translators_comment(lines, line - 1), f"{relative}:{line}")
            found[text].phrase = True


def skipped(path):
    text = "/" + path.relative_to(ROOT).as_posix()
    return any(part in text for part in SKIPPED)


def extract():
    """Every translatable text, in the order first seen, by key."""
    found = {}
    problems = []
    for pattern, kind in CALL_SOURCES:
        for path in sorted(ROOT.glob(pattern)):
            if not skipped(path):
                extract_calls(path, kind, found, problems)
    for pattern, expressions in PATTERN_SOURCES:
        for path in sorted(ROOT.glob(pattern)):
            source = path.read_text(encoding="utf-8").split("\n#[cfg(test)]", 1)[0]
            lines = source.split("\n")
            relative = path.relative_to(ROOT)
            for expression in expressions:
                for match in re.finditer(expression, source):
                    text = unescape(match.group(1))
                    line = source.count("\n", 0, match.start()) + 1
                    if not re.search(r"[A-Za-z]", text) or text in UNTRANSLATED:
                        continue
                    add(found, problems, text, None, None, translators_comment(lines, line - 1), f"{relative}:{line}")
    for entry in DESKTOP_ENTRIES:
        for line in desktop_entry_lines(entry):
            key, _, value = line.partition("=")
            add(found, problems, value, None, None, DESKTOP_ENTRY_COMMENTS[key], f"{entry.relative_to(ROOT)} ({key})")
    for name, plist in INFO_PLISTS.items():
        for key, (value, comment) in info_plist_texts(name, plist).items():
            add(found, problems, value, None, None, comment, f"{plist.relative_to(ROOT)} ({key})")
    for pattern, kind in CALL_SOURCES:
        if kind == "swift":
            for path in sorted(ROOT.glob(pattern)):
                if not skipped(path):
                    extract_phrases(path, found, problems)
    for name in file_provider_action_names():
        add(found, problems, name, None, None, FILE_PROVIDER_COMMENT,
            f"{FILE_PROVIDER_PLIST.relative_to(ROOT)} (NSExtensionFileProviderActionName)")
    return found, problems


def info_plist_texts(name, plist):
    """The plist's texts by their key in InfoPlist.strings, each with its comment for translators: the top level's,
    and each service's usage description under DeviceDiscoveryUI's key for it."""
    with plist.open("rb") as file:
        values = plistlib.load(file)
    texts = {key: (values[key], INFO_PLIST_COMMENTS[key]) for key in INFO_PLIST_COMMENTS if isinstance(values.get(key), str)}
    for role in ("Advertises", "Browses"):
        for service in values.get("NSApplicationServices", {}).get(role, []):
            usage = service.get("NSApplicationServiceUsageDescription")
            if isinstance(usage, str):
                texts[f"{service['NSApplicationServiceIdentifier']}-UsageDescription"] = (usage, SERVICE_USAGE_COMMENTS[name])
    return texts


def file_provider_action_names():
    """The names of the extension's Finder actions. Its Info.plist holds build settings (`$(...)`), which plistlib
    reads as the strings they are."""
    with FILE_PROVIDER_PLIST.open("rb") as file:
        extension = plistlib.load(file).get("NSExtension", {})
    return [action["NSExtensionFileProviderActionName"] for action in extension.get("NSExtensionFileProviderActions", [])]


def desktop_entry_lines(path):
    return [line for line in path.read_text(encoding="utf-8").splitlines() if line.split("=")[0] in DESKTOP_ENTRY_COMMENTS]


# The catalogs on disk.

def quote(text):
    escaped = text.replace("\\", "\\\\").replace('"', '\\"').replace("\t", "\\t")
    if "\n" not in escaped:
        return '"' + escaped + '"'
    parts = escaped.split("\n")
    lines = [part + "\\n" for part in parts[:-1]] + ([parts[-1]] if parts[-1] else [])
    return '""\n' + "\n".join('"' + line + '"' for line in lines)


def plural_rule(language):
    return PLURALS[language or "en"]


def header(language):
    lines = [
        "Project-Id-Version: verso",
        "Report-Msgid-Bugs-To: https://github.com/jakobhviid/verso/issues",
        f"Language: {language}" if language else "Language: ",
        "MIME-Version: 1.0",
        "Content-Type: text/plain; charset=UTF-8",
        "Content-Transfer-Encoding: 8bit",
        f"Plural-Forms: {plural_rule(language)[0]}",
    ]
    return "".join(line + "\n" for line in lines)


def write_catalog(path, entries, translations, language, title):
    """Write a template (no language) or a catalog: the entries in order, each with its translation, the header
    first."""
    forms = len(plural_rule(language)[1]) if language else 2
    out = [f"# {title}", "# This file is part of Verso, under the MIT license. Made by po/i18n.py.", "#",
           'msgid ""', "msgstr " + quote(header(language)), ""]
    for entry in entries:
        out += [f"#. {comment}" for comment in entry.comments]
        out += [f"#: {place}" for place in entry.places]
        if entry.context:
            out.append("msgctxt " + quote(entry.context))
        out.append("msgid " + quote(entry.text))
        translated = translations.get(entry.key, [])
        if entry.plural:
            out.append("msgid_plural " + quote(entry.plural))
            out += [f"msgstr[{index}] " + quote(translated[index] if index < len(translated) else "")
                    for index in range(forms)]
        else:
            out.append("msgstr " + quote(translated[0] if translated else ""))
        out.append("")
    path.write_text("\n".join(out), encoding="utf-8")


def read_catalog(path):
    """The translations of a .po file by key, each a list of forms (one, or a plural's), empty when untranslated, the
    header left out; and the entries' plurals by key."""
    translations = {}
    plurals = {}
    current = {}
    field = None

    def flush():
        if current.get("msgid"):
            key = entry_key(current.get("msgctxt"), current["msgid"])
            forms = [current[name] for name in sorted(name for name in current if name.startswith("msgstr"))]
            translations[key] = forms if any(forms) else []
            if "msgid_plural" in current:
                plurals[key] = current["msgid_plural"]

    for line in path.read_text(encoding="utf-8").splitlines():
        line = line.strip()
        keyword = re.match(r"(msgctxt|msgid_plural|msgid|msgstr(?:\[\d+\])?) ", line)
        if keyword:
            name = keyword.group(1)
            # An entry starts at its context, or at its text when it has none.
            if name == "msgctxt" or name == "msgid" and "msgid" in current:
                flush()
                current = {}
            if name.startswith("msgstr["):
                name = f"msgstr[{int(name[7:-1]):03d}]"
            field = name
            current[field] = unescape_po(line[keyword.end():])
        elif line.startswith('"') and field:
            current[field] += unescape_po(line)
        elif not line or line.startswith("#"):
            field = None
    flush()
    return translations, plurals


def unescape_po(quoted):
    inner = quoted.strip()[1:-1]
    return re.sub(r'\\(.)', lambda match: {"n": "\n", "t": "\t"}.get(match.group(1), match.group(1)), inner)


def catalogs():
    return {language: read_catalog(PO / f"{language}.po")[0]
            for language in LANGUAGES if (PO / f"{language}.po").exists()}


def placeholders(text):
    return sorted(re.findall(r"\$?\{[A-Za-z_]+\}", text))


def read_uncommented():
    if not UNCOMMENTED.exists():
        return []
    return [tuple(json.loads(line)) for line in UNCOMMENTED.read_text(encoding="utf-8").splitlines()
            if line.strip() and not line.startswith("#")]


def offered(found, translations):
    """Whether a language is offered: 95% of its texts translated."""
    if not found:
        return False
    done = sum(1 for key in found if translations.get(key))
    return done / len(found) >= OFFERED_SHARE


# The commands.

def command_extract():
    found, problems = extract()
    for problem in problems:
        print(problem, file=sys.stderr)
    write_catalog(TEMPLATE, found.values(), {}, None, "The texts of Verso to translate.")
    for language in LANGUAGES:
        path = PO / f"{language}.po"
        existing = read_catalog(path)[0] if path.exists() else {}
        dropped = [key for key in existing if key not in found]
        # A text whose English changed only in its mnemonic (the letter after `_`, which a menu underlines) keeps its
        # translation, and the translation its own mnemonic, which goes with its own words.
        renamed = {key.replace("_", ""): key for key in dropped if existing[key]}
        for key in found:
            if not existing.get(key) and key.replace("_", "") in renamed:
                existing[key] = existing[renamed[key.replace("_", "")]]
        write_catalog(path, found.values(), existing, language, f"Verso in {language}.")
        missing = sum(1 for key in found if not existing.get(key))
        print(f"{language}: {len(found) - missing} of {len(found)} translated, {len(dropped)} dropped")
    return 1 if problems else 0


def command_check():
    found, problems = extract()
    template, template_plurals = read_catalog(TEMPLATE) if TEMPLATE.exists() else ({}, {})
    if set(template) != set(found) or template_plurals != {key: entry.plural for key, entry in found.items()
                                                           if entry.plural}:
        problems.append("po/verso.pot is out of date: run po/i18n.py extract")
    allowed = {entry_key(context or None, text) for context, text in read_uncommented()}
    for key, entry in found.items():
        if not entry.comments and key not in allowed:
            problems.append(f"{entry.places[0]}: {entry.text!r} has no comment for translators "
                            f"(a `Translators:` comment, or Swift's `comment:`)")
        if entry.comments and key in allowed:
            problems.append(f"po/uncommented.txt: {entry.text!r} has a comment now; take its line out")
    for key in allowed - set(found):
        problems.append(f"po/uncommented.txt: {key!r} is no longer a text; take its line out")
    for path, line, code in unmarked(ENFORCED):
        problems.append(f"{path}:{line}: a text shown without tr(), or without `{UNTRANSLATED_MARK} why`: {code[:80]}")
    for language, translations in catalogs().items():
        forms = len(plural_rule(language)[1])
        if set(translations) != set(found):
            problems.append(f"po/{language}.po does not match the template: run po/i18n.py extract")
        for key, translated in translations.items():
            entry = found.get(key)
            if not entry or not translated:
                continue
            if entry.plural and (len(translated) != forms or not all(translated)):
                problems.append(f"po/{language}.po: {entry.text!r} needs all {forms} of its plural forms")
            for form in translated:
                if form and placeholders(form) != placeholders(entry.text):
                    problems.append(f"po/{language}.po: the placeholders of {entry.text!r} differ in {form!r}")
                if form and form.endswith("\n") != entry.text.endswith("\n"):
                    problems.append(f"po/{language}.po: {entry.text!r} and its translation end differently")
        untranslated = sum(1 for key in found if not translations.get(key))
        if untranslated:
            print(f"{language}: {untranslated} of {len(found)} texts untranslated, shown in English")
    for problem in problems:
        print(problem, file=sys.stderr)
    return 1 if problems else 0


# Where a Swift text a person sees is written without tr(), each with a literal that holds words of its own:
# - SwiftUI's views, scenes and modifiers given a literal, which they show as it is (or look up in a String Catalog,
#   which Verso has none of), and Apple's own lookups, String(localized:) and a LocalizedStringResource's literal;
# - the texts an alert, a panel, a notification or an error is given, and labelled arguments that name a text;
# - a switch's case or a return giving a title or a sentence.
SWIFT_SHOWN = [
    r"\b(?:Text|Button|Label|Toggle|Picker|Section|Menu|LabeledContent|TextField|SecureField|Link|"
    r"ContentUnavailableView|ProgressView|GroupBox|DisclosureGroup|Stepper|NavigationLink|ShareLink|ControlGroup|"
    r"CommandMenu|WindowGroup|Window|MenuBarExtra|Tab|DatePicker|Marker|Annotation|ColorPicker|Slider|navigationTitle|navigationSubtitle|help|alert|"
    r"confirmationDialog|accessibilityLabel|accessibilityHint|accessibilityValue|badge|configurationDisplayName|"
    r"description|AppShortcut|IntentDescription|TypeDisplayRepresentation|DisplayRepresentation|Summary|"
    r"LocalizedStringResource|LocalizedStringKey|NSLocalizedString)\(\s*" + LITERAL,
    r"\bString\(localized:\s*" + LITERAL,
    r"\b(?:LocalizedStringResource|TypeDisplayRepresentation|DisplayRepresentation)\s*=\s*" + LITERAL,
    r"^\s*\.[a-z]\w*:\s*" + LITERAL,
    r"\b(?:messageText|informativeText|prompt|message|title|subtitle|body|nameFieldLabel|toolTip|placeholderString)"
    r"\s*=\s*" + LITERAL,
    r"\bNSLocalizedDescriptionKey:\s*" + LITERAL,
    r"\b(?:title|subtitle|message|label|prompt|placeholder|detail|caption|hint|summary|explanation|heading|footer|"
    r"header|description|notice|reason|shortTitle)\s*:\s*" + LITERAL,
    r"\b(?:case\s[^:\n]+|default):\s*" + LITERAL,
    r"\breturn\s+" + LITERAL,
    r"\?\?\s*" + LITERAL,
    # A ternary choosing between texts.
    r"[^?]\?\s+" + LITERAL,
    r"\s:\s+" + LITERAL,
]
# A Swift text that stays English on purpose says so on its line or the line above.
UNTRANSLATED_MARK = "// Untranslated:"
# The folders whose Swift has every text a person sees through tr(): `check` fails on one that is not.
ENFORCED = ["mac/", "ios/"]


def unmarked(prefixes=None):
    """The Swift texts a person sees without tr(), as (path, line, the code), under the paths given."""
    found = []
    for pattern, kind in CALL_SOURCES:
        if kind != "swift":
            continue
        for path in sorted(ROOT.glob(pattern)):
            relative = path.relative_to(ROOT).as_posix()
            if skipped(path) or prefixes is not None and not any(relative.startswith(prefix) for prefix in prefixes):
                continue
            source = path.read_text(encoding="utf-8")
            lines = source.split("\n")
            seen = set()
            for expression in SWIFT_SHOWN:
                for match in re.finditer(expression, source, re.M):
                    # An App Intents text in Verso's table is marked.
                    if re.match(r'\s*,\s*table:\s*"' + APPLE_TABLE + '"', source[match.end():]):
                        continue
                    text = re.sub(r"\\\((?:[^()]|\([^()]*\))*\)", "", match.group(1))
                    # Words of its own, not only values put in; for a case or a return, a title or a sentence.
                    # tr()'s own comment and context are no texts shown.
                    if re.search(r"\b(?:comment|context|one|other):\s*$", source[max(0, match.start(1) - 40):match.start(1) - 1]):
                        continue
                    # An identifier (dev.hviid.Verso.agent, a queue's label) is no text.
                    if not re.search(r"[A-Za-z]", text) or re.fullmatch(r"[\w-]+(?:\.[\w-]+)+", text):
                        continue
                    if expression in SWIFT_SHOWN[-5:] and not re.match(r"[A-Z][a-z]+(?:[ ,.…?!’]|$)", text):
                        continue
                    line = source.count("\n", 0, match.start(1)) + 1
                    if line in seen or any(UNTRANSLATED_MARK in lines[index] for index in (line - 1, line - 2)
                                           if index >= 0):
                        continue
                    if re.match(r"\s*//", lines[line - 1]):
                        continue
                    seen.add(line)
                    found.append((relative, line, lines[line - 1].strip()))
    return sorted(found)


def command_unmarked(*prefixes):
    texts = unmarked(list(prefixes) or None)
    for path, line, code in texts:
        print(f"{path}:{line}: {code[:110]}")
    print(f"{len(texts)} texts shown without tr()", file=sys.stderr)
    return 0


def command_languages():
    found, _ = extract()
    for language, translations in sorted(catalogs().items()):
        if offered(found, translations):
            print(language)
    return 0


def command_mo(directory):
    found, _ = extract()
    for language, translations in catalogs().items():
        _, plurals = read_catalog(PO / f"{language}.po")
        entries = {}
        for key, translated in translations.items():
            if not translated:
                continue
            original = key + ("\0" + plurals[key] if key in plurals else "")
            entries[original] = "\0".join(translated)
        entries[""] = header(language)
        keys = sorted(entries, key=lambda text: text.encode("utf-8"))
        ids = b""
        strings = b""
        offsets = []
        for key in keys:
            original = key.encode("utf-8")
            translated = entries[key].encode("utf-8")
            offsets.append((len(ids), len(original), len(strings), len(translated)))
            ids += original + b"\0"
            strings += translated + b"\0"
        # The layout of GNU gettext's .mo: a header, the table of originals, the table of translations, the texts.
        start_of_ids = 7 * 4 + 16 * len(keys)
        start_of_strings = start_of_ids + len(ids)
        original_table = b"".join(struct.pack("<II", length, start_of_ids + offset)
                                  for offset, length, _, _ in offsets)
        translation_table = b"".join(struct.pack("<II", length, start_of_strings + offset)
                                     for _, _, offset, length in offsets)
        out = struct.pack("<Iiiiiii", 0x950412DE, 0, len(keys), 7 * 4, 7 * 4 + 8 * len(keys), 0, 0)
        target = Path(directory) / language / "LC_MESSAGES" / f"{DOMAIN}.mo"
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_bytes(out + original_table + translation_table + ids + strings)
    languages = [language for language, translations in sorted(catalogs().items()) if offered(found, translations)]
    Path(directory).mkdir(parents=True, exist_ok=True)
    (Path(directory) / "verso-languages").write_text("".join(language + "\n" for language in languages),
                                                     encoding="utf-8")
    return 0


def apple_quote(text):
    escaped = text.replace("\\", "\\\\").replace('"', '\\"').replace("\n", "\\n")
    # Other control characters, as the context's U+0004, as the format's own escape.
    return '"' + re.sub(r"[\x00-\x1f]", lambda match: f"\\U{ord(match.group(0)):04x}", escaped) + '"'


def strings_file(pairs):
    return "/* Made by po/i18n.py from po/. */\n" + "".join(f"{apple_quote(key)} = {apple_quote(value)};\n"
                                                          for key, value in pairs)


def command_apple(directory):
    """The Apple targets' tables, in DIRECTORY, each in a folder a target carries whole as its resources:
    - `App/<language>.lproj/Verso.strings` and `Verso.stringsdict`: every text tr() and the App Intents'
      LocalizedStringResource look up, by its key (the English, or its context and the English joined by U+0004), the
      plurals in the .stringsdict by CLDR's form names. Every target that shows texts carries them: an app's
      localizations are its bundle's `.lproj` folders, so only the languages offered get them, and English, which keeps
      a device whose first language is English and second one of those in English.
    - `Shortcuts/<language>.lproj/AppShortcuts.strings`: the App Shortcuts' phrases, which Siri and Spotlight read from
      the app's AppShortcuts table, for the languages offered.
    - `InfoPlist-<platform>/<language>.lproj/InfoPlist.strings`: the Mac's, the iPhone's and the TV's Info.plist texts,
      for the languages offered.
    - `Drive/<language>.lproj/Localizable.strings`, the texts by their English alone, which Finder looks Verso Drive's
      actions up in: Verso Drive's extension carries them, in every language that has a catalog."""
    found, _ = extract()
    root = Path(directory)
    every = catalogs()
    for language, translations in [("en", {})] + sorted(every.items()):
        apple = LANGUAGES.get(language, language)
        drive = root / "Drive" / f"{apple}.lproj"
        drive.mkdir(parents=True, exist_ok=True)
        by_text = [(entry.text, translations[key][0]) for key, entry in found.items()
                   if not entry.context and not entry.plural and translations.get(key)]
        (drive / "Localizable.strings").write_text(strings_file(by_text), encoding="utf-8")
        if language != "en" and not offered(found, translations):
            continue
        app = root / "App" / f"{apple}.lproj"
        app.mkdir(parents=True, exist_ok=True)
        singles = [(key, translations[key][0]) for key, entry in found.items()
                   if not entry.plural and translations.get(key)]
        (app / f"{APPLE_TABLE}.strings").write_text(strings_file(singles), encoding="utf-8")
        names = plural_rule(language if language != "en" else None)[1]
        dictionary = {}
        for key, entry in found.items():
            if entry.plural and translations.get(key):
                variable = {"NSStringFormatSpecTypeKey": "NSStringPluralRuleType", "NSStringFormatValueTypeKey": "d"}
                variable.update(dict(zip(names, translations[key])))
                dictionary[key] = {"NSStringLocalizedFormatKey": "%#@count@", "count": variable}
        (app / f"{APPLE_TABLE}.stringsdict").write_bytes(stringsdict(dictionary))
        shortcuts = root / "Shortcuts" / f"{apple}.lproj"
        shortcuts.mkdir(parents=True, exist_ok=True)
        phrases = [(entry.text, translations[key][0]) for key, entry in found.items()
                   if entry.phrase and translations.get(key)]
        (shortcuts / "AppShortcuts.strings").write_text(strings_file(phrases), encoding="utf-8")
        for platform, plist in INFO_PLISTS.items():
            target = root / f"InfoPlist-{platform}" / f"{apple}.lproj"
            target.mkdir(parents=True, exist_ok=True)
            (target / "InfoPlist.strings").write_text(strings_file(info_plist_pairs(platform, plist, translations)),
                                                      encoding="utf-8")
    return 0


def stringsdict(dictionary):
    """The plurals' table as an XML property list, which Xcode's build copies (it takes no binary one). A key in a
    context holds U+0004, which plistlib refuses in XML, so it goes in as the character reference `&#4;`, which
    Foundation's reader turns back into U+0004."""
    standin = ""
    keyed = {key.replace("\x04", standin): value for key, value in dictionary.items()}
    return plistlib.dumps(keyed, fmt=plistlib.FMT_XML).replace(standin.encode(), b"&#4;")


def info_plist_pairs(name, plist, translations):
    return [(key, translations[value][0]) for key, (value, _) in info_plist_texts(name, plist).items() if translations.get(value)]


def command_desktop(source, target):
    translated = catalogs()
    out = []
    for line in Path(source).read_text(encoding="utf-8").splitlines():
        out.append(line)
        key, _, value = line.partition("=")
        if key in DESKTOP_ENTRY_COMMENTS:
            out += [f"{key}[{language}]={translations[value][0]}"
                    for language, translations in sorted(translated.items()) if translations.get(value)]
    Path(target).parent.mkdir(parents=True, exist_ok=True)
    Path(target).write_text("\n".join(out) + "\n", encoding="utf-8")
    return 0


def catalog_entries(text):
    """A catalog's entries by key, each its places in the sources (paths without line numbers), its plural and its
    translated forms."""
    entries, current, places, pending, field = {}, {}, [], [], None

    def flush():
        if current.get("msgid"):
            forms = tuple(current[name] for name in sorted(name for name in current if name.startswith("msgstr")))
            entries[entry_key(current.get("msgctxt"), current["msgid"])] = (places, current.get("msgid_plural"), forms)

    for line in text.splitlines():
        line = line.strip()
        if line.startswith("#:"):
            pending += [re.sub(r":\d+$", "", place) for place in line[2:].split()]
            continue
        keyword = re.match(r"(msgctxt|msgid_plural|msgid|msgstr(?:\[\d+\])?) ", line)
        if keyword:
            name = keyword.group(1)
            # An entry starts at its context, or at its text when it has none.
            if name == "msgctxt" or name == "msgid" and not ("msgctxt" in current and "msgid" not in current):
                flush()
                current, places, pending = {}, pending, []
            field = name
            current[field] = unescape_po(line[keyword.end():])
        elif line.startswith('"') and field:
            current[field] += unescape_po(line)
        elif not line or line.startswith("#"):
            field = None
    flush()
    return entries


def command_touched(base):
    import subprocess
    sources = set()
    template = {}
    for path in [PO / "verso.pot"] + sorted(PO.glob("*.po")):
        relative = path.relative_to(ROOT).as_posix()
        old = subprocess.run(["git", "-C", str(ROOT), "show", f"{base}:{relative}"], capture_output=True,
                             text=True).stdout
        before = catalog_entries(old)
        after = catalog_entries(path.read_text(encoding="utf-8")) if path.exists() else {}
        if path.suffix == ".pot":
            template = {**before, **after}
        for key in before.keys() | after.keys():
            if before.get(key, ([], None, None))[1:] != after.get(key, ([], None, None))[1:]:
                for entry in (before.get(key), after.get(key), template.get(key)):
                    if entry:
                        sources.update(entry[0])
    for source in sorted(sources):
        print(source)
    return 0


def main(arguments):
    commands = {"extract": (command_extract, 0), "check": (command_check, 0), "unmarked": (command_unmarked, 0),
                "languages": (command_languages, 0), "mo": (command_mo, 1), "apple": (command_apple, 1),
                "desktop": (command_desktop, 2), "touched": (command_touched, 1)}
    variadic = {"unmarked"}
    if not arguments or arguments[0] not in commands or \
            arguments[0] not in variadic and len(arguments) - 1 != commands[arguments[0]][1]:
        print(__doc__, file=sys.stderr)
        return 2
    command, _ = commands[arguments[0]]
    return command(*arguments[1:])


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
