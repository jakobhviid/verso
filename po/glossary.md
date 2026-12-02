# Glossary

The terms that read the same wherever they show, on every platform: Verso's own names, Immich's, the platforms', and
the interface's verbs. A translation uses them as written here, in the form its sentence needs; a word not here
follows the language's style guide (`style/<language>.md`, and `style/README.md` for how a translation is made). Each
language has a column; a new language adds one, and its style guide gives the evidence for the choices that needed
it.

Where Apple, GNOME or Immich names a thing, the column holds that name as their own translation writes it in the
language, so a person finds what the text points to. The Danish column rests on Apple's Danish (iOS 27 and macOS,
searched at [applelocalization.com](https://applelocalization.com)), GNOME's Danish catalogs (`po/da.po` in
[GNOME's projects](https://gitlab.gnome.org/GNOME): gnome-shell, nautilus, gnome-control-center, gtk, libadwaita,
loupe, epiphany) and Immich's Danish ([`i18n/da.json`](https://github.com/immich-app/immich/blob/main/i18n/da.json));
`style/da.md` says where they disagree and why Verso chose as it did.

Danish nouns are given in the singular, with the plural where it is irregular or where the sources disagree
(`album`, plural `album`); a title takes sentence case (`Delte album`), and a word in running text is lower case
unless it names a place (`style/da.md`, "Capitals").

## Names that are never translated

| English | What it is | da |
|---|---|---|
| Verso | The app, on every platform | Verso (`Versos` in the genitive) |
| Verso for Immich | The name where Immich stands beside it: the App Store, the cask, the README | Verso for Immich |
| Verso Drive | The library as folders in Files or Finder; "the drive" in a sentence | Verso Drive; `drevet` for "the drive" |
| Verso Dev | The development build | Verso Dev |
| Verso Gallery | Verso's window, as it takes part in Immich Crosslink | Verso Gallery |
| Immich | The server and its web app, and nothing else (DESIGN.md, "Type and words") | Immich (`Immichs`; `Immich-server`, `Immich-link`) |
| Immich Mount, Immich Drive | Other apps, named in texts about them | Immich Mount, Immich Drive |
| Immich Crosslink | The protocol by which Immich apps show each other's items | Immich Crosslink |
| iCloud, Live Photo, Face ID, Touch ID, Finder, Dock, Apple TV, TestFlight, App Store, GNOME, Flatpak | The platforms' product names, as their own translation writes them | Unchanged: `Live Photo`, `Face ID`, `Finder`, `Dock` |

## Verso Drive's folders: English in every language

The drive's folder names are part of its contract and stay English in every language (SPEC.md, "Names";
`po/i18n.py`'s `UNTRANSLATED` keeps the bare names out of the catalogs): **Photos, Albums, People, Places, Favorites,
Archive, Upload**, and the date folders (`03 March`, `Unknown Year`). A translated sentence that names one of these
folders uses the English name, as a name, after a word that says what it is. The same English words as the app's own
pages (People, the page) are translated: the comment for translators says which is meant.

| English, as a folder | Example in English | da |
|---|---|---|
| Photos, Albums, People, Places, Favorites, Archive | Show the People section | `sektionen People`: Vis sektionen People |
| Upload | Show the Upload folder | `mappen Upload`: Vis mappen Upload |

## Immich's terms, and Verso's

| English | In Verso | da |
|---|---|---|
| Library | Everything in the account; on Apple the first tab | Bibliotek |
| Timeline | The photos and videos by date, without the archive and the Locked Folder | Tidslinje (`på tidslinjen`) |
| Photo | A photo; with videos, what the library holds | Foto (plural `fotos`) |
| Video | A video | Video (plural `videoer`) |
| Item | A photo or a video, where the text means either | Emne (plural `emner`) |
| Asset | Immich's word for an item; never shown in the interface | Not used: `foto`, `video` or `emne` |
| Picture | A picture that is not a library photo: an account's picture, the app icon's picture | Billede |
| Album | An Immich album | Album (plural `album`; `albummet`, `albummene`) |
| Shared Album | An album shared with other users of the server | Delt album (plural `delte album`) |
| Shared Link | A public link to an album or photos, with or without a password | Delt link (plural `delte links`) |
| Partner Sharing, Partner | A whole library shared with another user of the server | Partnerdeling; partner (plural `partnere`) |
| People, Person | The faces Immich has found and grouped, named or not | Personer; person |
| Places, Place | Countries and cities, from the photos' locations | Steder; sted |
| Map | Photos on a map | Kort |
| Memories, Memory | Immich's "on this day" stories | Minder; minde |
| Tags, Tag | Immich's tags, which may nest | Tags; tag (plural `tags`; the verb `tagge`) |
| Folders | The server's folders: the paths photos were uploaded from | Mapper; mappe |
| Archive (the page) | Photos kept out of the timeline | Arkiv |
| Archive, Unarchive (the actions) | Moving photos into the archive and out (context `verb`) | Arkiver; Fjern fra arkiv |
| Favorites, Favorite | Photos marked as favorites | Favoritter; favorit; Føj til favoritter, Fjern fra favoritter |
| Locked Folder | Immich's hidden photos, opened with a PIN code | Låst mappe as a title; `den låste mappe` in a sentence |
| PIN code | The Locked Folder's six digits | Pinkode |
| Trash (Linux) | Deleted photos, restorable until emptied | Papirkurv (`papirkurven`); Flyt til papirkurv; Tøm papirkurv |
| Recently Deleted (Apple) | The same trash, by Photos' name | Slettet for nylig |
| Restore | Taking photos back from the trash | Gendan |
| Delete Permanently | Deleting for good, past the trash | Slet permanent |
| Upload | Sending photos to the server; the noun and the verb | Upload (a button), uploade (`uploader`, `uploadet`), upload (the noun) |
| Back Up, Backup | The iPhone's and iPad's photos sent to Immich in the background | Sikkerhedskopier (the verb, `sikkerhedskopiere`); sikkerhedskopi (the noun); Sikkerhedskopier nu |
| Free Up Space | Removing photos from the iPhone once Immich has them | Frigør plads |
| Stack, Unstack, Remove from Stack | Photos grouped under one, such as a burst; Unstack takes them all apart | Stak (the noun and the verb); Opløs stak; Fjern fra stak |
| Duplicates | Photos Immich found to be the same | Dubletter; dublet |
| Smart Search | Search by what photos show, Immich's machine learning | Smart søgning |
| Smart Album | Verso's saved search, kept in iCloud | Smart album (plural `smarte album`) |
| Context (Mac), What Photos Show (Linux) | The search mode by what photos show | Indhold |
| File Name | The search mode by file name | Filnavn |
| Description | A photo's description, and its search mode | Beskrivelse |
| Text in Images, Text in Photos | The search mode by text in the photos (OCR) | Tekst i fotos |
| Location | Where a photo was taken | Lokalitet; Juster lokalitet |
| Date and Time | When a photo was taken | Dato og tid; Juster dato og tid |
| External Library | Photos the server reads from a folder of its own | Eksternt bibliotek |
| Server | The Immich server | Server (`serveren`; `serveradresse`) |
| API Key | A key for signing in without a password | API-nøgle (plural `API-nøgler`) |
| Sign In, Sign Out | Connecting the app to an account, and leaving it | Log ind; Log ud; `logget ind`, `logget ud` |
| Sign-in | The connection itself, as a noun | Login |
| Account | A user's account on the server | Konto (plural `konti`) |
| Password | An account's password, or a shared link's | Adgangskode |
| User | Another person with an account on the server | Bruger |
| Administration | The server's settings, for an admin | Administration; administrator |
| Explore | Immich's page of people, places and things | Udforsk |
| Utilities (Linux) | Immich's tools: duplicates, large files | Værktøjer |

## The platforms' terms

| English | Where | da |
|---|---|---|
| Photos (the app) | Apple's photo app | Fotos |
| Library, Collections, Albums | Photos' tabs and sections on the iPhone and the iPad | Bibliotek, Samlinger, Album |
| Hidden | Photos' hidden album | Skjult (`albummet Skjult`) |
| Media Types | Photos' section of videos, Live Photos and screenshots | Medietyper |
| Finder | The Mac's file manager | Finder (`Vis i Finder`) |
| Files (GNOME) | GNOME's file manager | Filer (`Åbn i Filer`) |
| Files (iPhone, iPad) | Apple's file app | Arkiver (`Åbn i Arkiver`) |
| Menu bar | The Mac's bar at the top of the screen | Menulinje (`på menulinjen`) |
| Top bar | GNOME's bar at the top of the screen | Toppanel (`i toppanelet`) |
| Sidebar | A window's list of places on the left | GNOME: sidebjælke; the Mac: indholdsoversigt |
| Settings (the system's) | GNOME's and iOS's settings app | Indstillinger |
| System Settings | The Mac's settings app | Systemindstillinger |
| Settings, Preferences (Verso's) | Verso's own settings, on every platform | Indstillinger |
| Shortcuts | Apple's Shortcuts app and its actions | Genveje |
| Keyboard Shortcuts | Keys for commands | Tastaturgenveje |
| Widget | A widget on the desktop, the Home Screen or the Lock Screen | Widget (plural `widgets`) |
| Live Activity | The iPhone's live view of a backup on the Lock Screen | Liveaktivitet |
| Home Screen, Lock Screen | The iPhone's and iPad's screens | Hjemmeskærm; låseskærm |
| Top Shelf | The Apple TV's row above the apps | Top Shelf |
| Keychain (Apple), keyring (GNOME) | Where the sign-in is kept | Nøglering (`nøgleringen`) |
| Notification | A message from the system's notifications | Notifikation |
| App | Any app, Verso included | App (plural `apps`; `appen`) |
| App grid, dash | GNOME's list of apps and its dock | Programgitter; favoritområde |
| Browser | The web browser | Browser |
| Web app | Immich's web interface | Webapp |
| Thumbnail | A small picture of a photo, in a grid or in Files | Miniature |
| Preview | A larger picture of a photo, smaller than the original | Forhåndsvisning |
| Original | The photo's file as uploaded | Original (plural `originaler`) |
| Cache | Files kept on the device to be opened again | Cache |
| Mount, Unmount | Verso Drive on Linux, appearing in Files and leaving it | Monter; Afmonter |

## The interface's verbs

| English | da |
|---|---|
| Share | Del |
| Copy Link | Kopier link |
| Copy Immich Link | Kopier Immich-link |
| Open in Immich | Åbn i Immich |
| Show in {app} | Vis i {app} |
| Download | Hent |
| Delete | Slet |
| Remove | Fjern |
| Remove from Album | Fjern fra album |
| Add to Album | Føj til album |
| New Album | Nyt album |
| Select, Select All | Vælg; Vælg alt |
| Zoom In, Zoom Out | Zoom ind; Zoom ud |
| Edit | Rediger |
| Rename | Omdøb |
| Cancel | Annuller |
| Done | OK |
| Undo | Fortryd |
| Open, Close | Åbn; Luk |
| Quit {app} | Afslut {app} (Linux; the Mac's own app menu says `Slut`) |
| Check for Updates | Søg efter opdateringer |
| Turn On, Turn Off | Slå til; Slå fra |
| Try Again | Prøv igen |
| Learn More | Få mere at vide |
