# How Verso speaks Dutch

Dutch as Dutch and Flemish speakers read it about technology: the words they see on their iPhone, their Mac and their
desktop, English ones among them where Dutch uses them. The glossary (`../glossary.md`) lists the terms in English; the
Dutch for each is in "Terms", below, until the glossary has a Dutch column. This guide has the rest, and the reason
for each choice where the sources disagree.

**Status:** `po/nl.po` is translated in full, made by a model following this guide and the glossary; no Dutch speaker
has read it yet.

The sources, in order of weight:
- **Apple's Dutch**, which most Dutch speakers with an iPhone or a Mac read every day: Photos, Finder and Settings on
  iOS 27 and macOS, searched at [applelocalization.com](https://applelocalization.com) (an unofficial index of the
  systems' own string tables): "Recent verwijderd", "Verborgen", "Gedeelde albums", "Verzamelingen", "Mediatypen",
  "Pas locatie aan", "Nieuw slim album", "Beginscherm", "Meer informatie", "Maak nu back-up", "Gereed", "Annuleer",
  "Bewaar", "Kopieer link", "Zet in album", "Zet in favorieten", "Verwijder definitief", "Zet terug", "Toon in Finder",
  "Navigatiekolom", "Databesparingsmodus", "Verminder beweging", "Privacy en beveiliging", "Inlogonderdelen en
  extensies", "Bestandsaanbieders", "Dit kan niet ongedaan worden gemaakt.", "Album verwijderen?".
- **GNOME's Dutch**, made by [GNOME's Dutch team](https://l10n.gnome.org/teams/nl/): the `po/nl.po` of nautilus and
  gnome-shell on [gitlab.gnome.org](https://gitlab.gnome.org/GNOME): "Bestanden", "Prullenbak", "Persoonlijke map",
  "_Koppelen", "_Ontkoppelen", "Zijpaneel", "Ongedaan maken", "Afsluiten", "de bovenste balk", "Instellingen".
- **Immich's Dutch**, [`i18n/nl.json`](https://github.com/immich-app/immich/blob/main/i18n/nl.json), which the
  server's own web app shows: its terms are used where they are good ("Where Verso differs from Immich", below):
  "Tijdlijn", "Herinneringen", "Vergrendelde map", "Duplicaten", "Gedeelde links", "Delen met partner", "API-sleutel",
  "Beheer", "Zijbalk".
- **Microsoft's Dutch style guide**, among
  [Microsoft's style guides](https://learn.microsoft.com/globalization/reference/microsoft-style-guides), for
  punctuation and numbers where the platforms do not settle them.

## The voice

- **"Je"** and **"jij"**, never "u", as Apple's Dutch addresses people ("Weet je zeker dat je …"), and Immich's. "Jij"
  only where the stress falls on the person ("zoals jij"); "je" and "jouw" otherwise.
- **Short and plain,** as the English is: what happened, and what to do. No "alsjeblieft", no "helaas", no "oeps".
- **No exclamation marks.**
- **Verso never says "ik".** A switch's own words from the person's side ("Laat het me weten als er een nieuwe versie
  is") are the person's, not Verso's.
- **No sentence assumes a gender.** Another person is "diegene", or the sentence is turned ("De gebruiker wordt met
  alle foto's en video's verwijderd"), never "hij of zij" or "zijn of haar".
- **A question asks** with the infinitive, as Apple's and GNOME's Dutch do: "Album verwijderen?", "Uitloggen?".

## Words: the loanword rule

Use the word Dutch speakers use about technology, which is often the English one. The test is what Apple's, GNOME's
or Immich's Dutch shows, and where they differ, the word most Dutch speakers see (Apple's) or the shorter one. Never
a word coined to avoid English that nobody says.

English words Verso keeps, as Dutch does:

| Word | Why |
|---|---|
| app (`de app`, `apps`) | Apple's Dutch everywhere; GNOME's "toepassing" stays only in GNOME's own place names |
| browser, webapp | Apple, GNOME, Immich ("webapp") |
| link (`de link`, `links`) | Apple ("Kopieer link"), Immich ("Gedeelde links") |
| widget (`de widget`, `widgets`) | Apple |
| tag (`de tag`, `tags`; the verb `taggen`) | Immich ("Tags") |
| online, offline, cache, server, account | Everyone |
| back-up (`de back-up`), upload, download | Apple ("Maak nu back-up"), Immich ("Uploaden", "Downloaden"); the verbs are `uploaden`, `downloaden`, `een back-up maken` |
| like (`de like`, `likes`) | The noun; the button is Immich's "Vind ik leuk" |
| Live Photo, Live-activiteit | Apple's own names |

Dutch words where Dutch speakers see Dutch ones:

| English | Dutch | Why |
|---|---|---|
| delete, remove | verwijderen | Apple's Dutch uses "Verwijder" for both; "Verwijder uit album" and "Verwijder definitief" tell them apart where it matters |
| share, select | delen, selecteren | Apple's Photos |
| folder | map | Everyone |
| trash | prullenbak | GNOME and Immich; the Mac's Finder says "prullenmand", which Verso names nowhere |
| settings, preferences | instellingen; voorkeuren | Apple and GNOME: Settings is "Instellingen", GNOME's Preferences window "Voorkeuren" |
| thumbnail, preview | miniatuur, voorvertoning | "Voorbeeld" also reads as "example" |
| keychain, keyring | sleutelhanger (Apple), sleutelbos (GNOME) | Each platform's own word |
| shortcuts | Opdrachten (Apple's app), sneltoetsen (keys) | Apple ("Opdrachten"), GNOME ("Sneltoetsen") |
| password | wachtwoord | Everyone |
| notification | melding | Apple and GNOME alike |
| item | onderdeel (`het onderdeel`, `onderdelen`) | Apple's Photos ("Geselecteerd onderdeel verwijderen?"); Immich's "items" is kept out so one word serves |
| library | bibliotheek | Apple's Photos and Immich agree |
| sign in, sign out | inloggen, uitloggen | Apple ("Log in", "Log uit") and Immich; the connection itself is "de inlog", what is stored "de inloggegevens" |
| single sign-on | eenmalige aanmelding | The usual Dutch for it; "SSO" only where the English writes SSO |
| cover | omslag (`de omslag`; `albumomslag`, `mapomslag`) | Immich ("Albumomslag", "Stel in als albumomslag"), and Dutch |
| permission | bevoegdheid | Used for an API key's permissions everywhere, never "toestemming" or "recht" |
| icon | symbool | Apple ("App-symbool"); GNOME's "pictogram" is not used |

**Photo is "foto", picture is "afbeelding".** A photo in the library is a "foto" (plural `foto's`), as in Apple's
Photos, which Dutch speakers know as Foto's. "Afbeelding" is kept for a picture that is not a library photo: an
account's picture, the app icon's picture, a copied image.

**A photo's place:** "locatie" where Apple's Photos says it (Pas locatie aan, Wijs locatie toe), "plaats" for
Immich's Places and a place on the map ("Stel de plaats in", "Plaatsen").

**A few more words,** settled while translating:
- **Lens is "lens",** a camera's and the one drawn on the app icon alike.
- **Trust a certificate is "vertrouwen"** ("Vertrouw dit certificaat").
- **Like is "Vind ik leuk"** for the button, as Immich's Dutch; Unlike is "Vind ik niet meer leuk".
- **Delete Forever and Delete Permanently are both "Verwijder definitief",** as Apple's Dutch writes both.
- **Restore is "Zet terug"** ("teruggezet"), Apple's Photos for Recently Deleted, so it never meets Undo.
- **Undo is "Maak ongedaan",** and "This cannot be undone" is always "Dit kan niet ongedaan worden gemaakt."
- **Reset is "Herstel"** (Herstel zijbalk, Herstel filters).
- **Turn On, Turn Off are "Schakel in", "Schakel uit";** a state is "staat aan", "staat uit".
- **The date scroller is the "datumschuifbalk",** the strip of years and months dragged to move through the timeline.
- **The viewer** (the photo viewer) stays "viewer"; a role in a shared album is "kijker", beside "bewerker".
- **The system's own names** where a text points to them: Databesparingsmodus (Low Data Mode), Verminder beweging
  (Reduce Motion), Mobiel netwerk (Cellular), wifi, Bladeren (Files' Browse), Privacy en beveiliging, Apple Kaarten,
  Snelle weergave (Quick Look), Berichten (Messages), Volledige toegang (Full Access), Bureaublad, Documenten,
  Locaties, Recent.

**Compounds** are one word where Dutch writes one (`albumcover`, `serveradres`, `dagmappen`), and take a hyphen after
an abbreviation, a name or an English word that would otherwise read badly (`API-sleutel`, `Immich-link`,
`Immich-server`, `SHA-256-vingerafdruk`, `iCloud-foto's`). A name of two words is not compounded: the sentence is
turned ("de map “Upload” van Verso Drive").

## The platforms' names

A text that names a place in the system uses that platform's own Dutch name, so a person finds it, even where the
loanword rule would choose otherwise. The comment for translators says on which platform a text shows.

| The place | Apple | GNOME |
|---|---|---|
| The file manager | Finder (Mac), Bestanden (iPhone, iPad: `de app Bestanden`) | Bestanden |
| The bar at the top | de menubalk | de bovenste balk |
| A window's sidebar | de navigatiekolom (Finder's) | het zijpaneel (Files') |
| The system's settings | Systeeminstellingen (Mac), Instellingen (iPhone, iPad) | Instellingen |
| Apps in the shell | het Dock | het toepassingenoverzicht, de dash |

Verso's own window has a "zijbalk", Immich's word, on every platform; Finder's sidebar is the "navigatiekolom" and
Files' the "zijpaneel", where a text names them.

## Names that stay as they are

Verso, Verso Drive, Verso Dev, Verso Gallery, Immich, Immich Mount, Immich Crosslink, and Apple's and GNOME's product
names (iCloud, Live Photo, Face ID, Finder, GNOME, Flatpak). They take no endings; a genitive is turned with "van"
("de instellingen van Verso", "de webapp van Immich").

**Their gender, kept everywhere:**
- **Verso** takes no article; a pronoun is "het" ("Verso toont de gekozen taal zodra je het opnieuw opent").
- **Verso Drive** takes no article; in a sentence it is "de schijf" (`hij`, `hem`).
- **An app** is "de app" (`hij`).
- **A photo** is "de foto" (`hij`, `hem`), a video "de video", an item "het onderdeel" (`het`), an album "het album"
  (`het`), a person "de persoon", a memory "de herinnering" (`ze`, `haar`).
- **The Apple TV** is "de Apple TV" (`hij`), as Apple's Dutch writes it; the iPhone, the iPad and the Mac are "de".
- **The Locked Folder** is "de vergrendelde map" (`hij`, `hem`).

**The drive's folder names stay English** (`../glossary.md`), in quotation marks after a word that says what they
are: "de map “Upload”", "de sectie “People”".

## Capitals

- **Sentence case:** titles, buttons, menu items, tabs, switches ("Gedeelde albums", "Zoek naar updates", "Koppel aan
  bij inloggen"). English title case never carries over (DESIGN.md, "Type and words").
- **A place named as the person sees it keeps its capital,** without quotation marks where it reads as a name: "in
  Recent verwijderd", "in Bestanden", "onder Bladeren". A place described rather than named is lower case: "de
  vergrendelde map", "de prullenbak", "je bibliotheek".
- **A button named in a sentence** goes in quotation marks when its words would read as part of the sentence:
  "“Verstuur niet” houdt een foto alleen op deze iPhone".
- **After a colon,** lower case, unless a full sentence or a name follows.

## Punctuation

- **Quotation marks: “…”,** as Apple's Dutch writes them (“%@”), not GNOME's ‘…’, and not straight quotes.
- **The ellipsis** is the one character `…`, straight after the word: "Deel…", "Importeer…".
- **Commas** as Dutch sets them: after a subordinate clause that comes first ("Bestanden die je eerder opende,
  blijven beschikbaar"), and between two main clauses.
- **No dashes for a pause** (AGENTS.md has no em-dashes): a colon, a comma, parentheses or two sentences.
- **The apostrophe** makes the plurals of words ending in a long vowel (`foto's`, `video's`, `Apple TV's`) and
  nothing else.
- **No-break spaces** in the English (Face ID, a number and its unit) stay.

## Verbs

- **Buttons and menu items are imperatives,** as Apple's Dutch writes them: "Verwijder", "Deel", "Kopieer link",
  "Verwijder album…", "Verplaats naar prullenbak". GNOME's infinitives ("Verwijderen") are not used, so one form serves
  both platforms.
- **A status is ongoing:** an infinitive with an ellipsis ("Controleren…", "Bestanden zoeken…", "{done} van {total}
  foto's vergelijken…"), a "wordt" phrase ("wordt geüpload") or a noun phrase ("Importeren: {done} van {total}",
  "Wachten op wifi"). Never an imperative, which would read as a command.
- **A finished state is a participle:** "Geüpload", "Teruggezet", "Gekopieerd".
- **"Cannot" is "Kan … niet"** ("Kan album niet laden") or the passive ("kon niet worden gelezen").
- **Add to** is "Voeg toe aan", but Apple's "Zet in album", "Zet in favorieten" for albums and favorites.
- **Done** is Apple's "Gereed"; **Cancel** "Annuleer"; **Save** "Bewaar"; **Quit** "Stop" on the Mac (its app menu),
  "Sluit af" on Linux (GNOME's "Afsluiten").

## Numbers, dates and units

- **Numbers** take a decimal comma and a thousands point (`0,5`, `1.234`); where a value comes in a placeholder the
  app has formatted it.
- **A unit** follows the number after a space: `12 MB`, `1024 px`, `50 %`.
- **Dates and times** come from the system's formatters in the person's language (ROADMAP.md, "Translations, English
  first", step 6). A translation never writes a date's order or a month's name; the day comes before the month, so
  the English patterns `{day} {month} {year}` stay, and a weekday takes no comma ("zaterdag 17 november 2018").
- **Times** are the 24-hour clock, from the system; "at" a time is "om".

## Placeholders

- **Keep every `{name}` as it is,** spelled as in the English; `po/i18n.py check` fails when one is dropped. Never
  translate the name inside the braces.
- **Move them** where Dutch word order wants them, the verb often last: "Uploading {name} to Immich" is "{name} wordt
  naar Immich geüpload".
- **A placeholder takes no ending.** "{app}'s sign-in" is "de inlog van {app}".
- **Gender:** `{device}` is "deze {device}" (de iPhone, de iPad, de Mac); `{app}` is an app (de); `{album}`, `{name}`
  and `{tag}` stand in quotation marks after a noun or need no article ("Toegevoegd aan “{album}”"). Where the
  comment does not say what a value is, choose a sentence that needs no article, often with a colon.

## Plurals

Dutch has two forms, as English: the first for 1, the second for every other count, 0 included
(`nplurals=2; plural=(n != 1);`).
- `{count} foto` / `{count} foto's`, `{count} video` / `{count} video's`, `{count} onderdeel` / `{count} onderdelen`,
  `{count} album` / `{count} albums`, `{count} persoon` / `{count} personen`; `{count} jaar` and `{count} uur` stay
  the same after a number.
- The count stays in both forms where the English has it.
- A sentence whose verb, article or adjective changes with the count is written out in each form ("kon" / "konden",
  "het" / "de", "geselecteerd" / "geselecteerde").

## Length

Dutch runs about a fifth longer than English, and a button, a menu item, a tab and a switch's title have no more room
than the English uses.
- Drop articles and small words a title does not need: "Album verwijderen?", not "Het album verwijderen?".
- Prefer Apple's short forms: "Gereed" for Done, "Toon info" for Show Info, "Meer informatie" for Learn More.
- Compounds are written as one word where Dutch writes them so; a phrase that would need several is turned, never
  abbreviated.

## Mnemonics

GTK's texts mark a key with `_` before a letter (`_Edit Sidebar`, `_Cancel`), which Alt and the letter press. The
Dutch keeps exactly one `_`, before a letter of its own word, preferably the first ("_Wijzig zijbalk", "_Annuleer"),
as GNOME's Dutch does; within one menu or dialog no two items share a letter (the main menu: N, A, I, M, W, V, S, K,
O; the sign-in page: G, P, L, S). Apple's texts have no mnemonics, and a `_` in a text that has none in English is not
added.

## Where Verso differs from Immich

Immich's Dutch is the server's, and many of its terms are Verso's too (Tijdlijn, Herinneringen, Vergrendelde map,
Stapel, Duplicaten, API-sleutel, Beheer, Verkennen, Gedeelde links, Delen met partner, Zijbalk). It differs where
Immich's Dutch is inconsistent or reads as translated:
- **Personen, not Mensen,** for People: Apple's Photos, and one word with "persoon".
- **Onderdeel, not item,** for an item: Apple's Photos.
- **Haal uit archief, not Herstellen uit archief,** as "Verwijder uit favorieten" and "Verwijder uit album", and
  apart from Restore.
- **Hef stapel op, not Ontstapelen,** for Unstack, beside "Verwijder uit stapel".
- **Maak ruimte vrij, not Maak opslag vrij:** the room on the device, as Apple's Dutch speaks of "ruimte".
- **Inhoud for the search by what photos show,** on the Mac (Context) and on Linux (What Photos Show) alike: Immich's
  "Context" says surroundings, not content.
- **Hulpmiddelen, not Gereedschap,** for Utilities: plural, and the word for a set of tools.
- **Verwijder uit stapel, not Verwijder van stapel,** as "Verwijder uit album".
- **Herinneringen** stays, though Apple's Photos calls its own memories "Terugblikken": Verso shows Immich's memories,
  and their Dutch name is Immich's.

## Terms

The Dutch for each term of `../glossary.md`, in the form a sentence needs; nouns with their article where it matters.

**Names never translated:** Verso, Verso for Immich, Verso Drive (`de schijf` for "the drive"), Verso Dev, Verso
Gallery, Immich (`Immich-server`, `Immich-link`), Immich Mount, Immich Drive, Immich Crosslink, iCloud, Live Photo,
Face ID, Touch ID, Finder, Dock, Apple TV, TestFlight, App Store, GNOME, Flatpak.

**The drive's folders:** Photos, Albums, People, Places, Favorites, Archive, Upload, in “…” after a noun: "Toon de
sectie “People”", "de map “Upload”".

| English | nl |
|---|---|
| Library | Bibliotheek |
| Timeline | Tijdlijn (`in de tijdlijn`) |
| Photo | Foto (`de foto`, plural `foto's`) |
| Video | Video (`de video`, plural `video's`) |
| Item | Onderdeel (`het onderdeel`, plural `onderdelen`) |
| Asset | Not used: `foto`, `video` or `onderdeel` |
| Picture | Afbeelding |
| Album | Album (`het album`, plural `albums`) |
| Shared Album | Gedeeld album (plural `Gedeelde albums`) |
| Shared Link | Gedeelde link (plural `Gedeelde links`); a link anyone opens is `openbare link` |
| Partner Sharing, Partner | Delen met partner; Partner (plural `partners`) |
| People, Person | Personen; Persoon |
| Places, Place | Plaatsen; Plaats |
| Map | Kaart |
| Memories, Memory | Herinneringen; Herinnering (`ze`) |
| Tags, Tag | Tags; Tag (`de tag`; the verb `taggen`) |
| Folders | Mappen |
| Archive (the page) | Archief |
| Archive, Unarchive (the actions) | Archiveer; Haal uit archief |
| Favorites, Favorite | Favorieten; Favoriet; Zet in favorieten, Verwijder uit favorieten |
| Locked Folder | Vergrendelde map as a title; `de vergrendelde map` in a sentence |
| PIN code | Pincode |
| Trash (Linux) | Prullenbak; Verplaats naar prullenbak; Leeg prullenbak |
| Recently Deleted (Apple) | Recent verwijderd |
| Restore | Zet terug; `teruggezet` |
| Delete Permanently | Verwijder definitief |
| Upload | Uploaden (the verb), upload (the noun); the drive's folder stays Upload |
| Back Up, Backup | Een back-up maken; Back-up (`de back-up`); Maak nu back-up |
| Free Up Space | Maak ruimte vrij |
| Stack, Unstack, Remove from Stack | Stapel (the noun and the verb); Hef stapel op; Verwijder uit stapel |
| Duplicates | Duplicaten; Duplicaat |
| Smart Search | Slim zoeken |
| Smart Album | Slim album (plural `Slimme albums`) |
| Context (Mac), What Photos Show (Linux) | Inhoud |
| File Name | Bestandsnaam |
| Description | Beschrijving |
| Text in Images, Text in Photos | Tekst in afbeeldingen; Tekst in foto's |
| Location | Locatie; Pas locatie aan |
| Date and Time | Datum en tijd; Pas datum en tijd aan |
| External Library | Externe bibliotheek |
| Server | Server (`de server`; `serveradres`) |
| API Key | API-sleutel |
| Sign In, Sign Out | Log in; Log uit; `ingelogd`, `uitgelogd` |
| Sign-in | Inlog (`de inlog`); what is kept, `inloggegevens` |
| Account | Account (`het account`) |
| Password | Wachtwoord |
| User | Gebruiker |
| Administration | Beheer; Beheerder |
| Explore | Verkennen |
| Utilities (Linux) | Hulpmiddelen |
| Photos (the app) | Foto's |
| Library, Collections, Albums (Photos' tabs) | Bibliotheek, Verzamelingen, Albums |
| Hidden | Verborgen; Verberg, Hef verbergen op |
| Media Types | Mediatypen |
| Finder | Finder (`Toon in Finder`) |
| Files (GNOME) | Bestanden (`Open in Bestanden`) |
| Files (iPhone, iPad) | Bestanden (`in de app Bestanden`) |
| Menu bar | Menubalk (`in de menubalk`) |
| Top bar | Bovenste balk (`in de bovenste balk`) |
| Sidebar | Zijbalk (Verso's and Immich's); navigatiekolom (Finder's); zijpaneel (Files') |
| Settings (the system's) | Instellingen |
| System Settings | Systeeminstellingen |
| Settings, Preferences (Verso's) | Instellingen; Voorkeuren (Linux's Preferences window) |
| Shortcuts | Opdrachten |
| Keyboard Shortcuts | Sneltoetsen |
| Widget | Widget (`de widget`, plural `widgets`) |
| Live Activity | Live-activiteit |
| Home Screen, Lock Screen | Beginscherm; Toegangsscherm |
| Top Shelf | Top Shelf |
| Keychain, keyring | Sleutelhanger (Apple); sleutelbos (GNOME) |
| Notification | Melding |
| App | App (`de app`, plural `apps`) |
| App grid, dash | Toepassingenoverzicht; dash |
| Browser | Browser |
| Web app | Webapp |
| Thumbnail | Miniatuur (plural `miniaturen`) |
| Preview | Voorvertoning |
| Original | Origineel (plural `originelen`) |
| Cache | Cache |
| Mount, Unmount | Koppel aan, `aangekoppeld`; Ontkoppel, `ontkoppeld` |
| Share | Deel |
| Copy Link | Kopieer link |
| Copy Immich Link | Kopieer Immich-link |
| Open in Immich | Open in Immich |
| Show in {app} | Toon in {app} |
| Download | Download (the button); downloaden |
| Delete | Verwijder |
| Remove | Verwijder |
| Remove from Album | Verwijder uit album |
| Add to Album | Zet in album |
| New Album | Nieuw album |
| Select, Select All | Selecteer; Selecteer alles |
| Zoom In, Zoom Out | Zoom in; Zoom uit |
| Edit | Wijzig |
| Rename | Wijzig naam |
| Cancel | Annuleer |
| Done | Gereed |
| Undo | Maak ongedaan |
| Open, Close | Open; Sluit |
| Quit {app} | Stop {app} (the Mac); Sluit {app} af (Linux) |
| Check for Updates | Zoek naar updates |
| Turn On, Turn Off | Schakel in; Schakel uit |
| Try Again | Probeer opnieuw |
| Learn More | Meer informatie |
