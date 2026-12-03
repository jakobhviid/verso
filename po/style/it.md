# How Verso speaks Italian

Italian as Italians read it about technology: the words they see in their iPhone, their Mac and their desktop, English
ones among them where Italians use them. The glossary (`../glossary.md`) has the terms in English; this guide gives
their Italian (Terms, at the end) and the rest, with the reason for each choice where the sources disagree.

Status: made by a model, not yet read by an Italian speaker (ROADMAP.md, "Translations, English first").

The sources, in order of weight:
- **Apple's Italian**, which most Italians read every day: Photos, Finder and Settings on iOS 27 and macOS, searched at
  [applelocalization.com](https://applelocalization.com) (an unofficial index of the systems' own string tables).
- **GNOME's Italian**, made by the Italian team ([Traduzione italiana di GNOME](https://l10n.gnome.org/teams/it/)): the
  `po/it.po` of nautilus and gnome-shell on [gitlab.gnome.org](https://gitlab.gnome.org/GNOME).
- **Immich's Italian**, [`i18n/it.json`](https://github.com/immich-app/immich/blob/main/i18n/it.json), which the
  server's own web app shows: its terms are used where they are good ("Where Verso differs from Immich", below).
- **Microsoft's Italian style guide**, for punctuation and numbers where the platforms do not settle them.

## The voice

- **"Tu"**, never "Lei" or "voi", as Apple's Italian does ("Accedi al tuo Apple Account", "Scegli un contatto").
- **Short and plain,** as the English is: what happened, and what to do. No "per favore", no "Spiacenti", no "Ops".
- **No exclamation marks.**
- **Active, and the verb early:** "Verso mostra la sua icona nella barra superiore". The passive with "viene" is fine
  where the English is passive on purpose: "Il file viene conservato in {folder}".
- **A failure is "Impossibile …"**, as Apple's Italian writes it: "Impossibile caricare le foto", "Impossibile
  salvare l’album: {error}". "This cannot be undone" is Apple's "L’azione è irreversibile".
- **A question asks with the infinitive** in a title, as Apple's do: "Eliminare l’album?", "Spostare nel Cestino?".
- **Welcome** avoids a gendered "Benvenuto": "Verso ti dà il benvenuto", the form Apple's Italian gives where it does
  not know whom it greets ("App Store ti dà il benvenuto").

## Words: the loanword rule

Use the word Italians use about technology, which is often the English one. The test is what Apple's, GNOME's or
Immich's Italian shows, and where they differ, the word most Italians see (Apple's) or the shorter one.

English words Verso keeps, as Italians do:

| Word | Why |
|---|---|
| app (feminine, invariable: `l’app`, `le app`) | Apple's Italian, everywhere; GNOME's "applicazione" is longer and Verso follows Apple |
| backup (`il backup`, `eseguire il backup`) | Apple ("Esegui il backup adesso"), Immich ("Backup") |
| browser, link, widget, tag, cache, server, password, email | Apple, GNOME and Immich alike; all invariable |
| account (masculine, invariable) | Apple ("Apple Account", "account"); Immich's "Profilo" is a profile, not an account |
| timeline (feminine) | Immich ("Visualizza nella timeline"); "cronologia" is what "history" is (Cancella cronologia) |
| partner (invariable) | What Italians say; Immich's "Compagno" reads as a companion or a comrade |
| Live Photo, Top Shelf, AirPlay | Apple's own names, unchanged in Apple's Italian |

Italian words where Italians see Italian ones:

| English | Italian | Why |
|---|---|---|
| download (the verb) | scaricare (`Scarica`) | Apple, GNOME, Immich; the noun "download" stays ("Download in corso…") |
| upload | caricare (`Carica`, `caricamento`) | Immich ("Carica"); Italians say "caricare" |
| delete, share, select | elimina, condividi, seleziona | Apple's Photos, all three |
| folder | cartella | Everyone |
| trash | Cestino (a name, capitalised) | Apple ("Sposta nel Cestino"), GNOME, Immich |
| settings, preferences | impostazioni | Apple and GNOME; one word for both, so "Preferenze" never meets "Preferiti" |
| thumbnail, preview | miniatura, anteprima | GNOME, Apple, Immich |
| keychain, keyring | portachiavi | Apple ("Portachiavi iCloud") and GNOME |
| shortcuts | scorciatoie da tastiera | GNOME; Apple's app is "Comandi Rapidi" |
| notification | notifica | Apple, GNOME |
| item | elemento | Apple's Photos ("sono accessibili solo gli elementi che selezioni") |
| drive (Verso Drive in a sentence) | unità (`l’unità`) | GNOME's word for a mounted drive |

**Photo is "foto", picture is "immagine".** "Foto" is feminine and invariable (`la foto`, `le foto`), as in Apple's
Photos, which Italians know as Foto. "Immagine" is kept for a picture that is not a library photo: an account's
picture, the app icon's picture, a copied image.

**A photo's place is "posizione"** (Apple's "Regola posizione"); "luogo" is a place as Places lists it (Luoghi).

**Groups:** a stack (Immich's) is a "gruppo", as Immich's Italian "Raggruppa" and "Separa dal gruppo"; the groups of
alike photos that Find Similar Photos makes into stacks are "serie", so the two never read the same.

## The platforms' names

| The place | Apple | GNOME |
|---|---|---|
| The file manager | il Finder (Mac), File (iPhone, iPad) | File |
| The bar at the top | la barra dei menu | la barra superiore |
| A window's sidebar | la barra laterale | la barra laterale |
| The system's settings | Impostazioni di Sistema (Mac), Impostazioni (iPhone, iPad) | Impostazioni |
| Apps in the shell | il Dock | la griglia delle app, la dash |

GNOME's file manager and Apple's file app are both "File" in Italian, so a text shown on both says "in File".

## Names that stay as they are

Verso, Verso Drive, Verso Dev, Verso Gallery, Immich, Immich Mount, Immich Crosslink, and Apple's and GNOME's product
names (iCloud, Live Photo, Face ID, Finder, Dock, GNOME, Flatpak). Italian takes no genitive ending: "le impostazioni di
Verso", "l’app web di Immich", "il Finder" with its article as Apple writes it. The drive's folder names stay English
(`../glossary.md`): "Mostra la sezione People", "la cartella Upload".

## Capitals

- **Sentence case everywhere:** titles, buttons, menu items, tabs, switches ("Album condivisi", "Verifica
  aggiornamenti", "Monta all’accesso"), as Apple's and GNOME's Italian write them.
- **A place named as the person sees it keeps its capital** inside a sentence: "in Eliminati di recente", "nella
  Cartella privata", "in Impostazioni", "nel Cestino", "in Opzioni vista". A place described is lower case: "la tua
  libreria", "le impostazioni di Verso".
- **Days and months** are lower case, and come from the system anyway.

## Punctuation

- **Quotation marks: “…”,** as Apple's Italian writes them ("L’album “Eliminati di recente”"), not «…» and not
  straight quotes.
- **The apostrophe is ’** (U+2019), as Apple's Italian writes it: "l’album", "un’altra app", "dell’account".
- **The ellipsis** is the one character `…`, straight after the word: "Accedi…", "Esporta…".
- **No dashes for a pause** (AGENTS.md has no em-dashes): a colon, a comma, parentheses or two sentences.
- **Percent** follows the number without a space: "30%".

## Verbs

- **Buttons and menu items are imperatives in the "tu" form:** Elimina, Condividi, Scarica, Seleziona, Copia link,
  as on both platforms. A status is a participle: "Caricato", "Ripristinata". A toast with a count puts the count
  first: "3 elementi aggiunti all’album".
- **Add to** is "Aggiungi a" (Apple: "Aggiungi ad album", "Aggiungi ai preferiti").
- **Sign in, sign out** are "Accedi" and "Esci" (Apple); being signed in is "hai eseguito l’accesso", the state
  "Accesso eseguito", a signed-out state "Disconnesso".
- **Turn on, turn off** are "Attiva" and "Disattiva"; a setting's value is "Sì" and "No".

## Numbers, dates and units

- **Numbers** take a decimal comma and a thousands point (`0,5`, `1.234`); where a value comes in a placeholder the
  app has formatted it.
- **A unit** follows the number after a space: `12 MB`, `1024 px`.
- **Dates and times** come from the system's formatters. Where a pattern places them, Italian writes the day first
  and no comma after the weekday (`{weekday} {day} {month} {year}`), and a date takes "il": "Scade il {date} alle
  {time}", "Creata il {date}".

## Placeholders

- **Keep every `{name}` as it is,** spelled as in the English; `po/i18n.py check` fails when one is dropped.
- **Move them** where Italian word order wants them: "Tagged {count} items “{tag}”" is "Tag “{tag}” aggiunto a
  {count} elementi".
- **Gender:** a value that is an app is feminine (`{app} non è più installata`); a photo feminine; a video, an album,
  a file and a device masculine; Apple TV feminine (`questa Apple TV`). Where the comment does not say, choose a
  sentence that needs no agreement: "Impossibile aprire {app}: {error}".
- **"{failed} failed"** becomes a label: "Non riusciti: {failed}", which reads for any number.

## Plurals

Italian has two forms, as English: the first for 1, the second for every other count, 0 included
(`nplurals=2; plural=(n != 1);`).
- `{count} foto` / `{count} foto`, `{count} video` / `{count} video`, `{count} album` / `{count} album`, `{count}
  elemento` / `{count} elementi`, `{count} persona` / `{count} persone`.
- The count stays in both forms where the English has it.
- Participles agree with the noun: "{count} elemento eliminato" / "{count} elementi eliminati"; "{count} foto
  selezionata" / "{count} foto selezionate".

## Length

Italian runs about a quarter longer than English, and a button, a menu item, a tab and a switch's title have no more
room than the English uses.
- Drop articles a title does not need: "Elimina album", not "Elimina l’album".
- Prefer the platforms' short forms: "Fine" for Done, "Riprova" for Try Again.
- Descriptions and messages may run longer.

## Mnemonics

GTK's texts mark a key with `_` before a letter. The Italian keeps exactly one `_`, before a letter of its own word,
preferably the first ("_Modifica barra laterale", "_Annulla"); within one menu no two items share a letter, which is
why the main menu has "Imp_ostazioni" beside "_Importa…" and "Informazioni s_u Verso". Apple's texts have no
mnemonics.

## Where Verso differs from Immich

Immich's Italian is the server's, and many of its terms are Verso's too (Ricordi, Luoghi, Persone, Duplicati, Libera
spazio, Chiave API, Librerie esterne, Utilità). It differs where Immich's Italian is inconsistent or reads as
translated:
- **Condivisione con partner,** not "Condivisione Compagno".
- **Account,** not "Profilo", for the account itself; "Profilo" is the account's name and picture.
- **Timeline** for the page, as Immich itself writes it in places; its "Cronologia" would collide with "Cancella
  cronologia" (Clear History).
- **Contenuto delle foto** (Linux) and **Contenuto** (Mac) for the search by what photos show: Immich's "Contesto" is
  surroundings in Italian.
- **Sentence case** where Immich mixes title case ("Nuovo Album", "Cartella Privata").

## Terms

The Italian of each term in `../glossary.md`.

### Names that are never translated

| English | it |
|---|---|
| Verso | Verso (`le impostazioni di Verso`) |
| Verso for Immich | Verso for Immich |
| Verso Drive | Verso Drive; `l’unità` for "the drive" |
| Verso Dev, Verso Gallery | Verso Dev, Verso Gallery |
| Immich | Immich (`server Immich`, `link Immich`) |
| Immich Mount, Immich Drive, Immich Crosslink | Unchanged |
| iCloud, Live Photo, Face ID, Touch ID, Finder, Dock, Apple TV, TestFlight, App Store, GNOME, Flatpak | Unchanged: `il Finder`, `il Dock`, `la Apple TV`, `le Live Photo` |

### Verso Drive's folders

| English | it |
|---|---|
| Photos, Albums, People, Places, Favorites, Archive | `la sezione People`: Mostra la sezione People |
| Upload | `la cartella Upload`: Mostra la cartella Upload |

### Immich's terms, and Verso's

| English | it |
|---|---|
| Library | Libreria |
| Timeline | Timeline (`nella timeline`) |
| Photo | Foto (feminine, invariable) |
| Video | Video (masculine, invariable) |
| Item | Elemento (plural `elementi`) |
| Asset | Not used: `foto`, `video` or `elemento` |
| Picture | Immagine |
| Album | Album (masculine, invariable) |
| Shared Album | Album condiviso (plural `album condivisi`) |
| Shared Link | Link condiviso (plural `link condivisi`); a public one `link pubblico` |
| Partner Sharing, Partner | Condivisione con partner; partner |
| People, Person | Persone; persona |
| Places, Place | Luoghi; luogo |
| Map | Mappa |
| Memories, Memory | Ricordi; ricordo |
| Tags, Tag | Tag; tag |
| Folders | Cartelle; cartella |
| Archive (the page) | Archivio |
| Archive, Unarchive (the actions) | Archivia; Rimuovi dall’archivio |
| Favorites, Favorite | Preferiti; preferito; Aggiungi ai preferiti, Rimuovi dai preferiti |
| Locked Folder | Cartella privata (capitalised as a name in a sentence: `nella Cartella privata`) |
| PIN code | Codice PIN |
| Trash (Linux) | Cestino; Sposta nel Cestino; Svuota Cestino |
| Recently Deleted (Apple) | Eliminati di recente |
| Restore | Ripristina |
| Delete Permanently | Elimina definitivamente (Delete Forever: `Elimina per sempre`) |
| Upload | Carica; caricare, `caricamento`, `caricato` |
| Back Up, Backup | Esegui il backup; backup; Esegui il backup adesso |
| Free Up Space | Libera spazio |
| Stack, Unstack, Remove from Stack | Gruppo, Raggruppa; Separa gruppo; Rimuovi dal gruppo |
| Duplicates | Duplicati; duplicato |
| Smart Search | Ricerca intelligente |
| Smart Album | Album smart (plural `album smart`) |
| Context (Mac), What Photos Show (Linux) | Contenuto; Contenuto delle foto |
| File Name | Nome file |
| Description | Descrizione |
| Text in Images, Text in Photos | Testo nelle foto |
| Location | Posizione; Regola posizione |
| Date and Time | Data e ora; Regola data e ora |
| External Library | Libreria esterna |
| Server | Server (`indirizzo del server`) |
| API Key | Chiave API (plural `chiavi API`) |
| Sign In, Sign Out | Accedi; Esci; `hai eseguito l’accesso`, `disconnesso` |
| Sign-in | Accesso |
| Account | Account |
| Password | Password |
| User | Utente |
| Administration | Amministrazione; amministratore |
| Explore | Esplora |
| Utilities (Linux) | Utilità |

### The platforms' terms

| English | it |
|---|---|
| Photos (the app) | Foto |
| Library, Collections, Albums | Libreria, Raccolte, Album |
| Hidden | Nascosti (`l’album Nascosti`) |
| Media Types | Tipi di file multimediali |
| Finder | il Finder (`Mostra nel Finder`) |
| Files (GNOME) | File (`Apri in File`) |
| Files (iPhone, iPad) | File (`l’app File`) |
| Menu bar | Barra dei menu |
| Top bar | Barra superiore |
| Sidebar | Barra laterale |
| Settings (the system's) | Impostazioni |
| System Settings | Impostazioni di Sistema |
| Settings, Preferences (Verso's) | Impostazioni |
| Shortcuts | Comandi Rapidi |
| Keyboard Shortcuts | Scorciatoie da tastiera |
| Widget | Widget |
| Live Activity | Attività in tempo reale |
| Home Screen, Lock Screen | Schermata Home; schermata di blocco |
| Top Shelf | Top Shelf |
| Keychain (Apple), keyring (GNOME) | Portachiavi |
| Notification | Notifica |
| App | App |
| App grid, dash | Griglia delle app; dash |
| Browser | Browser |
| Web app | App web |
| Thumbnail | Miniatura |
| Preview | Anteprima |
| Original | Originale |
| Cache | Cache |
| Mount, Unmount | Monta; Smonta |

### The interface's verbs

| English | it |
|---|---|
| Share | Condividi |
| Copy Link | Copia link |
| Copy Immich Link | Copia link Immich |
| Open in Immich | Apri in Immich |
| Show in {app} | Mostra in {app} |
| Download | Scarica |
| Delete | Elimina |
| Remove | Rimuovi |
| Remove from Album | Rimuovi dall’album |
| Add to Album | Aggiungi ad album |
| New Album | Nuovo album |
| Select, Select All | Seleziona; Seleziona tutto |
| Zoom In, Zoom Out | Ingrandisci; Riduci |
| Edit | Modifica |
| Rename | Rinomina |
| Cancel | Annulla |
| Done | Fine |
| Undo | Annulla |
| Open, Close | Apri; Chiudi |
| Quit {app} | Esci da {app} |
| Check for Updates | Verifica aggiornamenti |
| Turn On, Turn Off | Attiva; Disattiva |
| Try Again | Riprova |
| Learn More | Scopri di più |
