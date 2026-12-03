# How Verso speaks German

German as German speakers read it about technology: the words they see in their iPhone, their Mac and their desktop,
English ones among them where German uses them. The glossary (`../glossary.md`) lists the terms in English; the German
for each is in "Terms", below, until the glossary has a German column. This guide has the rest, and the reason for
each choice where the sources disagree.

**Status:** `po/de.po` is translated in full, made by a model following this guide and the glossary; no German speaker
has read it yet.

The sources, in order of weight:
- **Apple's German**, which most German speakers with an iPhone or a Mac read every day: Photos, Finder and Settings
  on iOS 27 and macOS, searched at [applelocalization.com](https://applelocalization.com) (an unofficial index of the
  systems' own string tables): "Zuletzt gelöscht", "Ausgeblendet", "Geteilte Alben", "Ort anpassen", "Neues
  intelligentes Album", "Live-Aktivitäten", "Home-Bildschirm", "Weitere Infos", "Backup jetzt erstellen".
- **GNOME's German**, made by [GNOME's German team](https://l10n.gnome.org/teams/de/): the
  `po/de.po` of nautilus and gnome-shell on [gitlab.gnome.org](https://gitlab.gnome.org/GNOME): "Dateien",
  "Papierkorb", "_Einhängen", "_Aushängen", "Seitenleiste", "Obere Leiste", "Rückgängig", "Benachrichtigungen".
- **Immich's German**, [`i18n/de.json`](https://github.com/immich-app/immich/blob/main/i18n/de.json), which the
  server's own web app shows: its terms are used where they are good ("Where Verso differs from Immich", below).
- **Microsoft's German style guide**, among
  [Microsoft's style guides](https://learn.microsoft.com/globalization/reference/microsoft-style-guides), for
  punctuation and numbers where the platforms do not settle them.

## The voice

- **"Du"**, never "Sie", as Apple's German addresses people ("Möchtest du …"), and Immich's. "Du", "dein" and "dich"
  are written in lower case inside a sentence, as Apple writes them.
- **Short and plain,** as the English is: what happened, and what to do. No "bitte", no "Leider", no "Hoppla".
- **No exclamation marks.**
- **Active, and the verb early,** where German allows it: "Verso zeigt sein Symbol in der oberen Leiste". The passive
  is fine where the English is passive on purpose: "Die Datei wird in {folder} gespeichert".
- **A question asks,** as Apple's do: "In den Papierkorb legen?", "Album löschen?".

## Words: the loanword rule

Use the word German speakers use about technology, which is sometimes the English one. The test is what Apple's,
GNOME's or Immich's German shows, and where they differ, the word most German speakers see (Apple's) or the shorter
one. Never a word coined to avoid English that nobody says ("Netzseite", "Weltnetz").

English words Verso keeps, as German does:

| Word | Why |
|---|---|
| App (`die App`, `Apps`) | Apple's German everywhere; GNOME's German says "Anwendung", which Verso does not follow outside GNOME's own place names |
| Browser, Web-App | Apple ("Web-App"), GNOME, Immich |
| Link (`der Link`, `Links`) | Apple ("Link kopieren"), Immich ("Geteilte Links") |
| Widget (`das Widget`, `Widgets`) | Apple |
| Tag (`der Tag`, `Tags`; the verb `taggen`) | Immich ("Tags"); a tag is masculine, as in Immich's German |
| online, offline, Cache, Server | Everyone |
| Backup (`das Backup`) | Apple ("iCloud-Backup", "Backup jetzt erstellen"); the verb is "sichern" |
| Upload (the noun), Live Photo, Live-Aktivität | Apple's own names; "Live Photo" stays |

German words where German speakers see German ones:

| English | German | Why |
|---|---|---|
| download | herunterladen | GNOME and Immich ("Herunterladen"); Apple's "Laden" also reads as "loading", which Verso shows too |
| upload | hochladen | Immich ("Hochladen"), and what German speakers say; the noun is "Upload", the drive's folder stays Upload |
| delete, share, select | löschen, teilen, auswählen | Apple's Photos, all three |
| folder | Ordner | Everyone |
| trash | Papierkorb | Apple, GNOME, Immich |
| settings, preferences | Einstellungen | Apple and GNOME, for both English words |
| back up | sichern | Apple ("Jetzt sichern"), Immich ("Sicherung"); the noun is Apple's "Backup" |
| thumbnail, preview | Miniatur, Vorschau | Immich ("Miniaturansicht", "Vorschau"), GNOME ("Miniaturansicht"); "Miniatur" is short and stays apart from "Vorschau" |
| keychain, keyring | Schlüsselbund | Apple ("iCloud-Schlüsselbund") and GNOME |
| shortcuts | Kurzbefehle (Apple's app), Tastenkürzel (keys) | Apple ("Kurzbefehle"), GNOME ("Tastenkürzel") |
| password | Passwort | Apple, GNOME, Immich |
| notification | Mitteilung (Apple), Benachrichtigung (GNOME) | Each platform's own word; a text shown on both says "Mitteilung" only where the comment says Apple |
| item | Objekt | Apple's Photos ("Objekte löschen"); Immich's "Dateien" for assets says files, which they are not |
| library | Mediathek | Apple's Photos ("Mediathek"); Immich's "Bibliothek" is kept for an External Library, the server's own word |

**Photo is "Foto", picture is "Bild".** A photo in the library is a "Foto" (plural `Fotos`), as in Apple's Photos,
which German speakers know as Fotos. "Bild" is kept for a picture that is not a library photo: an account's picture,
the app icon's picture.

**A photo's place is "Ort",** as Apple's Photos ("Ort anpassen") and Immich's Places ("Orte"); Immich's "Standort"
is not used, so one word serves both. Where something is put or appears (a file, the drive) is "Speicherort" or
"Ort", as the sentence needs.

**A few more words,** settled while translating:
- **Lens is "Objektiv",** a camera's and the one drawn on the app icon alike.
- **Trust a certificate is "vertrauen"** ("Diesem Zertifikat vertrauen"), and a trusted one is "vertrauenswürdig".
- **Like is "Gefällt mir"** for the button, as Immich's German; Unlike is "Gefällt mir nicht mehr"; the noun is
  "Like" (`Likes`), as German speakers write it.
- **Delete Forever is "Für immer löschen",** Delete Permanently "Endgültig löschen": two English texts, two German
  ones.
- **The system's own names** where a text points to them: Modus für geringe Datennutzung (Low Data Mode), Bewegung
  reduzieren (Reduce Motion), Mobiles Netz (Cellular), Durchsuchen (Files' Browse), Datenschutz & Sicherheit (Privacy &
  Security), Apple Karten (Apple Maps), Übersicht (Quick Look); the Mac's Downloads folder is Downloads, GNOME's
  Downloads as well.
- **Save is "speichern",** as GNOME's German and everyday German say it; Apple's "sichern" for Save is kept for the
  Mac's own dialog ("Öffnen" and "Sichern"), so "sichern" stays the word for backing up.
- **Move is "verschieben"** ("In den Papierkorb legen" for the trash, as Apple's German), never "bewegen".
- **Account is "Konto":** Immich's and GNOME's German, and native; Apple's German writes "Account" for its own
  Apple Account only.
- **A text shown on both platforms** about notifications says "Benachrichtigung", GNOME's word; one the comment places
  on Apple alone says "Mitteilung".

**Compounds** are one word where German writes one (`Albumcover`, `Serveradresse`, `Tagesordner`), and take a hyphen
after an abbreviation, a name or an English word that would otherwise read badly (`API-Schlüssel`, `Immich-Link`,
`Immich-Server`, `SHA-256-Fingerabdruck`, `Web-App`). A name of two words is not compounded ("Verso-Drive-Ordner"):
the sentence is turned ("der Ordner in Verso Drive").

## The platforms' names

A text that names a place in the system uses that platform's own German name, so a person finds it, even where the
loanword rule would choose otherwise. The comment for translators says on which platform a text shows.

| The place | Apple | GNOME |
|---|---|---|
| The file manager | Finder (Mac), Dateien (iPhone, iPad) | Dateien |
| The bar at the top | die Menüleiste | die obere Leiste |
| A window's sidebar | die Seitenleiste | die Seitenleiste |
| The system's settings | Systemeinstellungen (Mac), Einstellungen (iPhone, iPad) | Einstellungen |
| Apps in the shell | das Dock | die Anwendungsübersicht, das Dash |

A text shown on both chooses words that fit both ("das Laufwerk", "deine Einstellungen"), or is two texts with a
context each.

## Names that stay as they are

Verso, Verso Drive, Verso Dev, Verso Gallery, Immich, Immich Mount, Immich Crosslink, and Apple's and GNOME's product
names (iCloud, Live Photo, Face ID, Finder, GNOME, Flatpak). They take German endings only in the genitive with a
plain s (`Versos Einstellungen`, `Immichs Web-App`); where that reads badly, the sentence is turned ("die Web-App von
Immich"). "Verso Drive" in a sentence is "Verso Drive" or "das Laufwerk".

**The drive's folder names stay English** (`../glossary.md`), in German quotation marks after a word that says what
they are: "Bereich „People“ anzeigen", "den Ordner „Upload“".

## Capitals

- **Sentence case,** with German's own capitals for nouns: titles, buttons, menu items, tabs, switches ("Geteilte
  Alben", "Nach Updates suchen", "Beim Anmelden einhängen"). English title case never carries over (DESIGN.md, "Type
  and words").
- **A place named as the person sees it keeps its name** and, where it would read as ordinary words, its quotation
  marks, as Apple writes: "in „Zuletzt gelöscht“", "das Album „Ausgeblendet“". A place described rather than named
  needs none: "Versos Einstellungen", "der Papierkorb", "der gesperrte Ordner".
- **After a colon,** lower case, unless a full sentence or a noun follows.

## Punctuation

- **Quotation marks: „…“,** as Apple's German writes them („%@“), not GNOME's »…«, and not straight quotes.
- **The ellipsis** is the one character `…`, straight after the word: "Anmelden…", "Exportieren…", as Apple's German.
- **Commas** as German sets them: before every subordinate clause ("Dateien, die du schon geöffnet hast") and before
  "und" only between two main clauses where it helps.
- **No dashes for a pause** (AGENTS.md has no em-dashes, and German's Gedankenstrich is left out with them): a colon, a
  comma, parentheses or two sentences.
- **No apostrophe** for the genitive ("Immichs", "Annas"), but after s, x or z ("Hans' Fotos").
- **No-break spaces** in the English (Face ID, a number and its unit) stay.

## Verbs

- **Buttons and menu items are infinitives,** as Apple's and GNOME's German: "Löschen", "Teilen", "Link kopieren",
  "Album löschen…", "In den Papierkorb legen". A heading that asks is the infinitive with a question mark: "Album
  löschen?". A status is a participle: "Hochgeladen", "Aus dem Papierkorb wiederhergestellt".
- **"Cannot" is "Kann nicht"** or, shorter, a participle: "{name} konnte nicht geladen werden".
- **Add to** is "hinzufügen" ("Zum Album hinzufügen", "Zu Favoriten hinzufügen").
- **Done** is Apple's "Fertig"; **Undo** is "Widerrufen" on Apple (Apple's Edit menu) and "Rückgängig" on Linux
  (GNOME's).

## Numbers, dates and units

- **Numbers** take a decimal comma and a thousands point (`0,5`, `1.234`), as German writes them; where a value comes
  in a placeholder the app has formatted it.
- **A unit** follows the number after a space: `12 MB`, `1024 px`, `50 %`.
- **Dates and times** come from the system's formatters in the person's language (ROADMAP.md, "Translations, English
  first", step 6). A translation never writes a date's order or a month's name. A day takes "am" before it: "Es ist
  am {date} abgelaufen."
- **Times** are the 24-hour clock, from the system.

## Placeholders

- **Keep every `{name}` as it is,** spelled as in the English; `po/i18n.py check` fails when one is dropped. Never
  translate the name inside the braces.
- **Move them** where German word order wants them, the verb often last: "Uploading {name} to Immich" is "{name} wird
  zu Immich hochgeladen", or shorter "Lade {name} zu Immich hoch" (a status may also be a noun phrase: "{name} wird
  hochgeladen").
- **A placeholder takes no ending.** "{app}'s settings" cannot be "{app}s Einstellungen": write "die Einstellungen
  von {app}".
- **Gender and case:** a value that is an app is "die" (die App); a photo "das" (das Foto); a video "das"; an album
  "das"; a person "die". Where the comment does not say what a value is, choose a sentence that needs no article,
  often with a colon ("Gelöscht: {name}") or quotation marks after a noun ("das Album „{name}“").
- **The names' genders:** Verso is neuter, as a program is ("Verso zeigt sein Symbol", "wenn du es schließt"); Verso
  Drive is neuter, as das Laufwerk ("Aktiviere es"); an app is feminine (die App); the Apple TV is neuter (das Apple
  TV), as Apple's German writes it; the Locked Folder is masculine (der gesperrte Ordner, "Entsperre ihn").
- **A status is ongoing, not a command:** "Wird geprüft…", "Warten auf WLAN", or a noun phrase ("Import: {done} von
  {total}"); never the imperative "Warte auf …".

## Plurals

German has two forms, as English: the first for 1, the second for every other count, 0 included
(`nplurals=2; plural=(n != 1);`).
- `{count} Foto` / `{count} Fotos`, `{count} Video` / `{count} Videos`, `{count} Objekt` / `{count} Objekte`,
  `{count} Album` / `{count} Alben`, `{count} Person` / `{count} Personen`.
- The count stays in both forms where the English has it; a form without `{count}` ("Ein Foto") is allowed only where
  the English drops it too.
- A sentence whose verb, article or adjective changes with the count is written out in each form, not joined.

## Length

German runs about a third longer than English, and a button, a menu item, a tab and a switch's title have no more
room than the English uses.
- Drop articles and small words a title does not need: "Album löschen?", not "Das Album löschen?".
- Prefer the platforms' short forms: "Fertig" for Done, "Infos" for Get Info, "Weitere Infos" for Learn More.
- Long compounds are kept where German writes them as one word; a phrase that would need several is turned, never
  abbreviated.
- Descriptions and messages may run longer, but a line in a notification or the top bar's menu stays one line.

## Mnemonics

GTK's texts mark a key with `_` before a letter (`_Edit Sidebar`, `_Cancel`), which Alt and the letter press. The
German keeps exactly one `_`, before a letter of its own word, preferably the first ("Seitenleiste _bearbeiten",
"_Abbrechen"), as GNOME's German does; within one menu or dialog no two items share a letter. Apple's texts have no
mnemonics, and a `_` in a text that has none in English is not added.

## Where Verso differs from Immich

Immich's German is the server's, and many of its terms are Verso's too (Zeitleiste, Erinnerungen, Gesperrter Ordner,
Stapel, Speicherplatz freigeben, API-Schlüssel, Duplikate, Erkunden, Verwaltung). It differs where Immich's German is
inconsistent or reads as translated:
- **Mediathek, not Bibliothek,** for the library: Apple's Photos.
- **Objekt, not Datei,** for an item: Apple's Photos; a photo is not a file in the gallery.
- **Aus Archiv entfernen, not Dearchivieren,** as "Aus Favoriten entfernen" and "Aus Album entfernen".
- **Stapel auflösen, not Entstapeln,** for Unstack, beside "Aus Stapel entfernen".
- **Partnerfreigabe, not Partner-Sharing:** German, as Apple's "Freigabe".
- **Inhalt for the search by what photos show:** Immich's "Kontext" says surroundings, not content; Linux's English
  is "What Photos Show" for the same reason.
- **Benutzer, not Nutzer:** Apple and GNOME.
- **Ort, not Standort,** for a photo's location: Apple's Photos.
- **Datum und Uhrzeit, not Datum und Zeit:** Apple.
- **Erinnerungen** stays, though Apple's Photos calls its own memories "Rückblicke": Verso shows Immich's memories, and
  their German name is Immich's.

## Terms

The German for each term of `../glossary.md`, in the form a sentence needs; nouns with their gender where it matters.

**Names never translated:** Verso (`Versos`), Verso for Immich, Verso Drive (`das Laufwerk` for "the drive"), Verso
Dev, Verso Gallery, Immich (`Immichs`; `Immich-Server`, `Immich-Link`), Immich Mount, Immich Drive, Immich Crosslink,
iCloud, Live Photo, Face ID, Touch ID, Finder, Dock, Apple TV, TestFlight, App Store, GNOME, Flatpak.

**The drive's folders:** Photos, Albums, People, Places, Favorites, Archive, Upload, in „…“ after a noun: "Bereich
„People“ anzeigen", "Ordner „Upload“ anzeigen".

| English | de |
|---|---|
| Library | Mediathek |
| Timeline | Zeitleiste (`in der Zeitleiste`) |
| Photo | Foto (`das Foto`, plural `Fotos`) |
| Video | Video (`das Video`, plural `Videos`) |
| Item | Objekt (plural `Objekte`) |
| Asset | Not used: `Foto`, `Video` or `Objekt` |
| Picture | Bild |
| Album | Album (`das Album`, plural `Alben`) |
| Shared Album | Geteiltes Album (plural `Geteilte Alben`) |
| Shared Link | Geteilter Link (plural `Geteilte Links`) |
| Partner Sharing, Partner | Partnerfreigabe; Partner (plural `Partner`) |
| People, Person | Personen; Person |
| Places, Place | Orte; Ort |
| Map | Karte |
| Memories, Memory | Erinnerungen; Erinnerung |
| Tags, Tag | Tags; Tag (`der Tag`; the verb `taggen`) |
| Folders | Ordner |
| Archive (the page) | Archiv |
| Archive, Unarchive (the actions) | Archivieren; Aus Archiv entfernen |
| Favorites, Favorite | Favoriten; Favorit; Zu Favoriten hinzufügen, Aus Favoriten entfernen |
| Locked Folder | Gesperrter Ordner as a title; `der gesperrte Ordner` in a sentence |
| PIN code | PIN-Code |
| Trash (Linux) | Papierkorb; In den Papierkorb legen; Papierkorb leeren |
| Recently Deleted (Apple) | Zuletzt gelöscht |
| Restore | Wiederherstellen |
| Delete Permanently | Endgültig löschen |
| Upload | Hochladen (the verb and a button); Upload (the noun) |
| Back Up, Backup | Sichern; Backup (`das Backup`); Jetzt sichern |
| Free Up Space | Speicherplatz freigeben |
| Stack, Unstack, Remove from Stack | Stapel, Stapeln; Stapel auflösen; Aus Stapel entfernen |
| Duplicates | Duplikate; Duplikat |
| Smart Search | Intelligente Suche |
| Smart Album | Intelligentes Album (plural `Intelligente Alben`) |
| Context (Mac), What Photos Show (Linux) | Inhalt |
| File Name | Dateiname |
| Description | Beschreibung |
| Text in Images, Text in Photos | Text in Fotos |
| Location | Ort; Ort anpassen |
| Date and Time | Datum und Uhrzeit; Datum und Uhrzeit anpassen |
| External Library | Externe Bibliothek |
| Server | Server (`der Server`; `Serveradresse`) |
| API Key | API-Schlüssel |
| Sign In, Sign Out | Anmelden; Abmelden; `angemeldet`, `abgemeldet` |
| Sign-in | Anmeldung |
| Account | Konto (plural `Konten`) |
| Password | Passwort |
| User | Benutzer |
| Administration | Verwaltung; Administrator |
| Explore | Erkunden |
| Utilities (Linux) | Werkzeuge |
| Photos (the app) | Fotos |
| Library, Collections, Albums (Photos' tabs) | Mediathek, Sammlungen, Alben |
| Hidden | Ausgeblendet (`das Album „Ausgeblendet“`) |
| Media Types | Medientypen |
| Finder | Finder (`Im Finder zeigen`) |
| Files (GNOME) | Dateien (`In Dateien öffnen`) |
| Files (iPhone, iPad) | Dateien (`in der App „Dateien“`) |
| Menu bar | Menüleiste (`in der Menüleiste`) |
| Top bar | Obere Leiste (`in der oberen Leiste`) |
| Sidebar | Seitenleiste |
| Settings (the system's) | Einstellungen |
| System Settings | Systemeinstellungen |
| Settings, Preferences (Verso's) | Einstellungen |
| Shortcuts | Kurzbefehle |
| Keyboard Shortcuts | Tastenkürzel |
| Widget | Widget (plural `Widgets`) |
| Live Activity | Live-Aktivität |
| Home Screen, Lock Screen | Home-Bildschirm; Sperrbildschirm |
| Top Shelf | Top Shelf |
| Keychain, keyring | Schlüsselbund |
| Notification | Mitteilung (Apple); Benachrichtigung (GNOME) |
| App | App (plural `Apps`; `die App`) |
| App grid, dash | Anwendungsübersicht; Dash |
| Browser | Browser |
| Web app | Web-App |
| Thumbnail | Miniatur (plural `Miniaturen`) |
| Preview | Vorschau |
| Original | Original (plural `Originale`) |
| Cache | Cache |
| Mount, Unmount | Einhängen; Aushängen |
| Share | Teilen |
| Copy Link | Link kopieren |
| Copy Immich Link | Immich-Link kopieren |
| Open in Immich | In Immich öffnen |
| Show in {app} | In {app} zeigen |
| Download | Herunterladen |
| Delete | Löschen |
| Remove | Entfernen |
| Remove from Album | Aus Album entfernen |
| Add to Album | Zum Album hinzufügen |
| New Album | Neues Album |
| Select, Select All | Auswählen; Alle auswählen |
| Zoom In, Zoom Out | Vergrößern; Verkleinern |
| Edit | Bearbeiten |
| Rename | Umbenennen |
| Cancel | Abbrechen |
| Done | Fertig |
| Undo | Widerrufen (Apple); Rückgängig (Linux) |
| Open, Close | Öffnen; Schließen |
| Quit {app} | {app} beenden |
| Check for Updates | Nach Updates suchen |
| Turn On, Turn Off | Aktivieren; Deaktivieren |
| Try Again | Erneut versuchen |
| Learn More | Weitere Infos |
