# Translating Verso

How a translation of Verso is made, by a person or a model (ARCHITECTURE.md, "Translations").

## Making a translation

A text is translated from four things, never from another language's translation:
1. **The English** (`msgid`, and `msgid_plural` for a count), the source on every platform.
2. **Its comment for translators** (`#.` in the catalog): what the text means, where it shows (a button, a title, a
   notification; on which platform) and what each `{name}` holds. A context (`msgctxt`) tells two meanings of one
   English text apart (Archive the action, Archive the page).
3. **The glossary** (`../glossary.md`): Verso's, Immich's and the platforms' terms, in the language's column, and the
   names that stay English, the drive's folder names among them.
4. **The language's style guide** (`<language>.md`): its voice, its loanwords, its punctuation and the rest.

The translation goes into `po/<language>.po`; `po/i18n.py check` fails on a placeholder dropped or a plural form
missing, and an untranslated text shows in English. A term the glossary lacks and the language needs in several
places goes into the glossary first, with its evidence in the style guide.

## A style guide for a new language

A language gets its glossary column and its guide before its texts. The guide has Danish's headings (`da.md`), each
settled for the language with sources a speaker would recognise: the platforms' own translation in that language
first (Apple's, at [applelocalization.com](https://applelocalization.com); GNOME's team's catalogs), then Immich's
(`i18n/<language>.json` in [immich-app/immich](https://github.com/immich-app/immich)), then a published style guide
for the language.
- **The sources**, with links.
- **The voice:** the form of address (Danish's "du", German's "du" or "Sie"), tone, exclamation marks.
- **Words: the loanword rule,** with the words kept in English and the native ones chosen, and why.
- **The platforms' names:** the file managers, the bars, the settings, as each platform writes them.
- **Names that stay as they are,** and how they take the language's endings.
- **Capitals:** titles, buttons, places named in a sentence.
- **Punctuation:** quotation marks, the ellipsis, commas, dashes, apostrophes.
- **Verbs:** the form of a button and a menu item, of a status.
- **Numbers, dates and units.**
- **Placeholders:** order, endings, gender.
- **Plurals:** the language's forms (`po/i18n.py`'s `PLURALS`) and how a sentence is written in each.
- **Length:** how much longer the language runs, and how a short label is kept short.
- **Mnemonics** in GTK's texts.
- **Where Verso differs from Immich** in that language, and why.

## Review

A language translated by a model stays marked as made by a model until someone who speaks it has read it (ROADMAP.md,
"Translations, English first"). A second pass checks every translation against its comment, the glossary and the
style guide: the terms, the placeholders, and the room a button has. Corrections from speakers come as pull requests
to the language's `.po`, and to its guide or glossary column where they change a rule.
