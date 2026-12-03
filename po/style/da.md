# How Verso speaks Danish

Danish as Danes write it about technology: the words they see in their iPhone, their Mac and their desktop, English
ones among them where Danes use them. The glossary (`../glossary.md`) has the terms; this guide has the rest, and the
reason for each choice where the sources disagree.

**Status:** `po/da.po` is translated in full, made by a model following this guide and the glossary; no Danish speaker
has read it yet.

The sources, in order of weight:
- **Apple's Danish**, which most Danes read every day: Photos, Finder and System Settings on iOS 27 and macOS, searched
  at [applelocalization.com](https://applelocalization.com) (an unofficial index of the systems' own string tables).
- **GNOME's Danish**, made by the Danish team ([Dansk-gruppen](http://www.dansk-gruppen.dk/)): the `po/da.po` of
  gnome-shell, nautilus, gnome-control-center, gtk, libadwaita, loupe and epiphany on
  [gitlab.gnome.org](https://gitlab.gnome.org/GNOME).
- **Immich's Danish**, [`i18n/da.json`](https://github.com/immich-app/immich/blob/main/i18n/da.json), which the
  server's own web app shows: its terms are used where they are good ("Where Verso differs from Immich", below).
- **Microsoft's Danish style guide**,
  [dan-dnk-StyleGuide.pdf](https://download.microsoft.com/download/8/f/9/8f99052e-43df-49ac-a877-b8364e2331d7/dan-dnk-StyleGuide.pdf),
  for punctuation and numbers where the platforms do not settle them.

## The voice

- **"Du"**, never "De", as Apple's and Microsoft's Danish do ("Din kode kræves for at se dette album"). "Man" only
  where the English says "people" in general.
- **Short and plain,** as the English is: what happened, and what to do. No "venligst", no "Beklager", no "Hov".
- **No exclamation marks,** not even where Danish custom puts one after a warning (Microsoft's "Bemærk!").
- **Active, and the verb early:** "Verso viser sit ikon i toppanelet", not "Ikonet vises af Verso". The s-passive is
  fine where the English is passive on purpose: "Filen gemmes i {folder}".
- **A question asks,** as Apple's do: "Flyt til papirkurv?", "Vil du kombinere disse album?".

## Words: the loanword rule

Use the word Danes use about technology, which is often the English one. The test is what Apple's, GNOME's or
Immich's Danish shows, and where they differ, the word most Danes see (Apple's) or the shorter one. Never a word coined
to avoid English that nobody says: the old Dansk-gruppen and KLID word list
([engelsk/dansk edb-ordliste](http://www.klid.dk/dansk/ordlister/ordliste.html)) offers "netlæser" for browser and
"dims" for widget, and neither is Danish as people write it today.

English words Verso keeps, as Danes do:

| Word | Why |
|---|---|
| app (`appen`, `apps`) | Apple's Danish, everywhere; GNOME's Danish still says "program", which Verso does not follow |
| browser, webapp | Apple ("Browser", "Webbrowser"), GNOME ("Webbrowser", "browservindue") |
| link (`linket`, `links`) | Apple ("Kopier link"), GNOME, Immich ("Delte links") |
| widget (`widgets`) | Apple ("Tilføj widgets") |
| tag (`tags`, the verb `tagge`) | Immich ("Tags"); Apple's "nøgleord" are another thing, keywords |
| login (the noun), online, offline | Apple ("Åbn ved login"), GNOME ("Onlinekonti"), Immich |
| upload, uploade | Immich ("Uploadet"), GNOME Shell ("Upload nye versioner"); see below |
| cache | GNOME ("Cache til offlinewebprogrammer"), and what Danes say |
| server, API-nøgle | Everyone: Apple ("serverfejl"), GNOME ("Serveradresse"), Immich ("API-nøgle") |
| Live Photo, liveaktivitet | Apple's own Danish names: "Live Photo" stays, Live Activity is "liveaktivitet" |

Danish words where Danes see Danish ones:

| English | Danish | Why |
|---|---|---|
| download | hent | Apple ("Hent", "Hent originaler til denne Mac"), GNOME ("_Hent"), Immich ("Hent"). The noun is best avoided: "mens den hentes" |
| delete, share, select | slet, del, vælg | Apple's Photos, all three |
| folder | mappe | Everyone |
| trash | papirkurv | Apple, GNOME, Immich |
| settings, preferences | indstillinger | Apple and GNOME, for both English words |
| back up, backup | sikkerhedskopiere, sikkerhedskopi | Apple ("Sikkerhedskopier nu", "iCloud-sikkerhedskopi"), Immich ("Sikkerhedskopier") |
| thumbnail, preview | miniature, forhåndsvisning | GNOME ("Vis _miniaturer"), Immich ("Forhåndsvisning") |
| keychain, keyring | nøglering | Apple ("iCloud-nøglering") |
| shortcuts | genveje | Apple ("Genveje") and GNOME ("Tastaturgenveje") |
| password | adgangskode | Apple and GNOME; Immich mixes it with "kodeord" |
| notification | notifikation | Apple ("Tillad notifikationer"); GNOME's "påmindelse" means a reminder |
| item | emne | Apple's Photos ("Slet emner"); Immich's "element" and "objekt" are not used |

**Photo is "foto", picture is "billede".** A photo in the library is a "foto" (plural `fotos`), as in Apple's Photos,
which Danes know as Fotos ("Alle fotos", "Del fotos"). "Billede" is kept for a picture that is not a library photo: an
account's picture, the app icon's picture. GNOME and Immich say "billeder" for photos too, which is also everyday
Danish; Verso follows Apple, so the two words keep apart what the English keeps apart.

**Upload is "uploade".** Apple's Danish says "overføre" for both directions ("Overfør senere", and "Overførsler" for
downloads), which in an app that both uploads and downloads says neither. Danes say "uploade", Immich's Danish writes
it, and the drive's folder is called Upload in every language: "Uploader {name} til Immich", "Uploadet til Immich".

**A photo's place is "lokalitet",** as Apple's Photos ("Juster lokalitet"); "placering" is where something is put or
appears, as a file or the drive ("Hvor monteringen vises").

**A few more words,** settled while translating:
- **Lens is "objektiv",** a camera's (Apple's Photos shows "Objektiv" in a photo's info) and the one drawn on the app
  icon alike; "linse" is the glass, not the camera's part.
- **The Date Scroller is "tidslinjeskyder",** the strip of years and months dragged to move through the timeline.
  Not "tidslinje", which is Immich's Timeline, the photos themselves ("Vis på tidslinjen"), nor "datobjælke", which
  reads as a bar that stays still.
- **Trust a certificate is "stole på",** and a trusted one is "betroet" (Apple's "Stol på dette certifikat", GNOME's
  "betroet certifikat").
- **Like is "synes godt om"** for the button and the status ("Synes godt om af Anna"), and the noun stays "like"
  (`likes`), as Danes write it.
- **Delete Forever is "Slet for altid",** Delete Permanently "Slet permanent": two English texts, two Danish ones.
- **The system's own names** where a text points to them: Datasparetilstand (Low Data Mode), Reducer bevægelse
  (Reduce Motion), mobildata (Cellular), Gennemse (Files' Browse), Anonymitet og sikkerhed (Privacy & Security), Apple
  Kort (Apple Maps), Lynoversigt (Quick Look); the Mac's Downloads folder is Overførsler, GNOME's Hentede filer.
- **A date written out** puts a full stop after the day: "17. november 2018", "lørdag den 17. november 2018",
  "15.–19. november 2026", as Danish writes ordinals.

**Compounds** are one word where the loanword has settled (`webapp`, `appikon`, `serveradresse`, `dagsmapper`), and
take a hyphen after an abbreviation or a name (`API-nøgle`, `Immich-link`, `Immich-server`, `SHA-256-fingeraftryk`).
A name of two words is not compounded ("Verso Drive-mappen"): the sentence is turned ("mappen i Verso Drive").

## The platforms' names

A text that names a place in the system uses that platform's own Danish name, so a person finds it, even where the
loanword rule would choose otherwise. The comment for translators says on which platform a text shows.

| The place | Apple | GNOME |
|---|---|---|
| The file manager | Finder (Mac), Arkiver (iPhone, iPad) | Filer |
| The bar at the top | menulinjen | toppanelet |
| A window's sidebar | indholdsoversigten | sidebjælken |
| The system's settings | Systemindstillinger (Mac), Indstillinger (iPhone, iPad) | Indstillinger |
| Apps in the shell | the Dock | programgitteret, favoritområdet |

A text shown on both chooses words that fit both ("drevet", "dine indstillinger"), or is two texts with a context each.

## Names that stay as they are

Verso, Verso Drive, Verso Dev, Verso Gallery, Immich, Immich Mount, Immich Crosslink, and Apple's and GNOME's product
names (iCloud, Live Photo, Face ID, Finder, GNOME, Flatpak). They take Danish endings: the genitive with a plain s
(`Versos indstillinger`, `Immichs webapp`), and a definite form only where Danish needs one (`drevet` for "the
drive"). The drive's folder names stay English (`../glossary.md`): "Vis sektionen People", "mappen Upload".

## Capitals

- **Sentence case everywhere:** titles, buttons, menu items, tabs, switches ("Delte album", "Søg efter opdateringer",
  "Monter ved login"). English title case never carries over (DESIGN.md, "Type and
  words").
- **A place named as the person sees it keeps its capital** inside a sentence, as Apple writes: "Gå til Indstillinger",
  "Gem i Minder", "i Slettet for nylig", "albummet Skjult", "Slå Immich Crosslink til". A place described rather than
  named is lower case: "Versos indstillinger", "papirkurven", "den låste mappe".
- **After a colon,** lower case, unless a full sentence follows (Microsoft's guide).
- **Days and months** are lower case ("marts"), and come from the system anyway (below).

## Punctuation

- **Quotation marks: “…”,** as Apple's and GNOME's Danish write them ("Slet “%@”", "Montér og åbn “%s”"), not the
  printed »…«, and not straight quotes.
- **The ellipsis** is the one character `…`, straight after the word: "Log ind…", "Eksporter…", as Apple's Danish and
  Microsoft's rule for interface texts. GNOME's Danish team puts a space before it ("Log ud …"); Verso does not.
- **Commas** as Apple's Danish sets them: before a subordinate clause ("filer, du har åbnet før") and between two
  main clauses ("Gå til Indstillinger, og slå iCloud-fotos til"; Microsoft: "Klik på Start, og vælg Indstillinger").
- **No dashes for a pause** (AGENTS.md has no em-dashes, and Danish's tankestreg is left out with them): a colon, a
  comma, parentheses or two sentences.
- **An apostrophe** only for the genitive after s, x or z, and for the plural of an abbreviation (`URL'er`). Where the
  genitive of a name is awkward ("Filers sidebjælke"), turn the sentence: "sidebjælken i Filer".
- **No-break spaces** in the English (Face ID, a number and its unit) stay.

## Verbs

- **Buttons and menu items are imperatives:** Slet, Del, Hent, Vælg, Kopier link, as on both platforms. A status is a
  participle: "Uploadet", "Gendannet fra papirkurven". "Cannot" is "Kan ikke": "Kan ikke overføre" (Apple).
- **No accent on the imperative** of verbs in -ere: Kopier, Rediger, Annuller, Monter, Afmonter, Sikkerhedskopier, as
  Apple's Danish writes them. GNOME's Danish writes the accent (Kopiér, Montér); Danish spelling leaves it optional
  ([Danish orthography](https://en.wikipedia.org/wiki/Danish_orthography)), and one catalog serves both platforms, so
  Verso follows the one most Danes read.
- **Add to** is "føj til" (Apple: "Føj til album", "Føj til favoritter"); "tilføj" adds something new ("Tilføj
  personer").

## Numbers, dates and units

- **Numbers** take a decimal comma and a thousands point (`0,5`, `1.234`), as Danish writes them (Microsoft's guide);
  where a value comes in a placeholder the app has formatted it.
- **A unit** follows the number after a space: `12 MB`, `1024 px`, `50 %`.
- **Dates and times** come from the system's formatters in the person's language (ROADMAP.md, "Translations, English
  first", step 6). A translation never writes a date's order or a month's name. The comment says what a `{date}`
  holds; a day takes "den" before it in Danish: "Det udløb den {date}."
- **Times** are the 24-hour clock, from the system.

## Placeholders

- **Keep every `{name}` as it is,** spelled as in the English; `po/i18n.py check` fails when one is dropped. Never
  translate the name inside the braces.
- **Move them** where Danish word order wants them: "Uploading {name} to Immich" is "Uploader {name} til Immich", but
  "{app} {version} is available" may become "{app} {version} er tilgængelig" or "Der er en ny version af {app}:
  {version}".
- **A placeholder takes no ending.** "{app}'s settings" cannot be "{app}s indstillinger" (the name may end in s, or be
  a phrase): write "indstillingerne for {app}". The same for the definite form: "{name}" stays bare.
- **Gender:** a value that is an app is "den" (en app); a photo "det" (et foto); a video "den"; an album "det". Where
  the comment does not say what a value is, choose a sentence that needs no pronoun.

## Plurals

Danish has two forms, as English: the first for 1, the second for every other count, 0 included
(`nplurals=2; plural=(n != 1);`).
- `{count} foto` / `{count} fotos`, `{count} video` / `{count} videoer`, `{count} emne` / `{count} emner`, `{count}
  album` / `{count} album`, `{count} person` / `{count} personer`.
- The count stays in both forms where the English has it; a form without `{count}` ("Ét foto") is allowed only where
  the English drops it too.
- A sentence whose verb or pronoun changes with the count ("Det" or "De") is written out in each form, not joined.

## Length

Danish runs about a fifth longer than English, and a button, a menu item, a tab and a switch's title have no more room
than the English uses.
- Drop articles and small words a title does not need: "Slet album", not "Slet dette album".
- Prefer the platforms' short forms: "OK" for Done (Apple), "Vis info" for Get Info.
- Long compounds are split by turning the phrase ("Størrelsesgrænsen for indholdscachen"), never by abbreviating.
- Descriptions and messages may run longer, but a line in a notification or the top bar's menu stays one line.

## Mnemonics

GTK's texts mark a key with `_` before a letter (`_Edit Sidebar`, `_Cancel`), which Alt and the letter press. The
Danish keeps exactly one `_`, before a letter of its own word, preferably the first ("_Rediger sidebjælke",
"_Annuller"); within one menu or dialog no two items share a letter. Apple's texts have no mnemonics, and a `_` in a
text that has none in English is not added.

## Where Verso differs from Immich

Immich's Danish is the server's, and many of its terms are Verso's too (Tidslinje, Minder, Partnerdeling, Låst mappe,
Stak, Frigør plads, API-nøgle). It differs where Immich's Danish is inconsistent or reads as translated:
- **Fotos, not billeder,** for library photos (above).
- **Album, not albummer,** in the plural: Apple's Danish ("Delte album", "Mine album"); both are correct Danish.
- **Dubletter, not duplikater:** Apple, and Immich itself in places ("Vælg alle dubletter").
- **Log ud, not log af;** adgangskode, not kodeord; lokalitet, not lokation; emne, not element or objekt: Immich mixes
  each pair, and Apple and GNOME use the first.
- **Opløs stak for Unstack,** as Verso also has "Remove from Stack" ("Fjern fra stak"), which Immich's "Fjern fra stak"
  for Un-stack would collide with.
- **Indhold for the search by what photos show:** Immich's "Kontekst" says surroundings in Danish, not content; Linux's
  English is "What Photos Show" for the same reason.
- **Pinkode,** as Danes write it, not "PIN kode".
