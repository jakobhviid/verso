# How Verso speaks French

French as French speakers read it about technology: the words they see in their iPhone, their Mac and their desktop,
English ones among them where French uses them. The glossary (`../glossary.md`) has the terms in English; this guide
gives their French (Terms, at the end) and the rest, with the reason for each choice where the sources disagree.

Status: made by a model, not yet read by a French speaker (ROADMAP.md, "Translations, English first").

The sources, in order of weight:
- **Apple's French**, which most French speakers read every day: Photos, Finder and Réglages on iOS 27 and macOS,
  searched at [applelocalization.com](https://applelocalization.com) (an unofficial index of the systems' own string
  tables). It settles the voice, the typography and the names of Apple's places ("Supprimés récemment", "Réglages
  Système", "Ajuster le lieu", "Afficher dans le Finder", "Cette action est irréversible.").
- **GNOME's French**, made by the French team ([Traduction française de GNOME](https://l10n.gnome.org/teams/fr/)): the
  `po/fr.po` of gnome-shell and nautilus on [gitlab.gnome.org](https://gitlab.gnome.org/GNOME) ("Fichiers", "Barre
  supérieure", "Grille d'applications", "Mettre à la corbeille", "_Monter", "_Démonter").
- **Immich's French**, [`i18n/fr.json`](https://github.com/immich-app/immich/blob/main/i18n/fr.json), which the
  server's own web app shows: its terms are used where they are good ("Where Verso differs from Immich", below).

## The voice

- **"Vous"**, never "tu", as Apple's French does everywhere, Photos included ("Voulez-vous vraiment supprimer cette
  entrée ?"). Buttons and menu items take the infinitive, so they address no one.
- **Short and plain,** as the English is: what happened, and what to do. No "veuillez", no "Désolé", no "Oups".
- **No exclamation marks.**
- **A failure is "Impossible de …"**, as Apple's and GNOME's French write it: "Impossible de charger les photos",
  "Impossible d'enregistrer l'album : {error}". A toast after "X failed: {error}" is "Échec de … : {error}".
- **"This cannot be undone" is Apple's "Cette action est irréversible."**, everywhere, whatever the English wording
  ("This can't be undone", "and cannot be undone").
- **A question in a title asks with the infinitive,** as Apple's do: "Supprimer l'album ?", "Mettre à la corbeille ?".
  A body that asks uses "Voulez-vous …" only where the English asks; never "Êtes-vous sûr", which takes the reader's
  gender.
- **No sentence assumes the reader's gender.** Where English describes the person ("signed in", "only you"), French
  describes the thing or uses a noun: "Compte connecté" for Signed In As, "Visible par vous uniquement" for Only you
  can see it, "Naissance : {date}" for Born {date}, "tant que Verso est connecté" for while you are signed in.
- **Verso never says "je".** A text in the person's own voice keeps "me" and "moi" where the English has "me" ("Me
  prévenir de la sortie d'une nouvelle version", "À moi"), as Apple's French does ("Partagé avec moi").
- **Welcome** is "Bienvenue dans Verso", which needs no agreement.
- **Status lines read as ongoing:** a noun with the ellipsis, never an imperative: "Vérification…", "Importation…",
  "Téléchargement…", "Recherche de fichiers…", "Montage…". "Importation : {done} sur {total}" for a count.

## Words: the loanword rule

Use the word French speakers see on their devices. The test is what Apple's, GNOME's or Immich's French shows, and where
they differ, the word most French speakers see (Apple's) or the shorter one. French keeps fewer English words than
Danish or Italian: where Apple's French has a French word, Verso uses it.

English words Verso keeps, as Apple's French does:

| Word | Why |
|---|---|
| app (feminine: `l'app`, `une app`, `les apps`) | Apple's French, everywhere ("Apps supprimées"); GNOME's "application" is longer, and Verso follows Apple on every platform. GNOME's own name "grille d'applications" stays as GNOME writes it |
| widget (masculine) | Apple ("Ajouter un widget") |
| cache, proxy, socket, OCR | GNOME and Immich alike |
| e-mail (`adresse e-mail`, `E-mail` as a field) | Apple's French |
| Live Photo (`la Live Photo`, `les Live Photos`), Top Shelf, AirPlay, Face ID, Touch ID | Apple's own names, unchanged in Apple's French |

French words where French speakers see French ones:

| English | French | Why |
|---|---|---|
| download | télécharger (`Télécharger`, `Téléchargement…`) | Apple, GNOME, Immich |
| upload | envoyer (`Envoyer`, `envoi`, `envoyé`) | Immich ("Envoyer", "Envoyé"); "téléverser" is Québec's and reads as coined in France |
| back up, backup | sauvegarder, sauvegarde | Apple ("Sauvegarder maintenant"), Immich ("Sauvegarde") |
| import | importer, `importation` | Apple and GNOME; kept apart from upload, as the English is |
| delete | supprimer | Apple's Photos, GNOME, Immich |
| remove (from an album, a link, a stack) | retirer (`Retirer de l'album`) | Apple's Photos says "Supprimer de l'album"; Verso uses "retirer" so that taking out never reads as deleting |
| share, select | partager, sélectionner | Apple's Photos |
| folder | dossier | Everyone |
| trash (Linux) | corbeille (`la corbeille`, `Mettre à la corbeille`, `Vider la corbeille`) | GNOME ("Mettre à la corbeille"), Apple ("Vider la corbeille"), Immich |
| thumbnail, preview | vignette, aperçu | Apple and GNOME; Immich's "Aperçu" |
| keychain, keyring | trousseau | Apple ("le trousseau"), GNOME ("trousseau de clés") |
| tag | étiquette (`Étiquettes`, `Étiqueter`) | Immich ("Étiquettes"); Apple's "mots-clés" are another thing, keywords |
| timeline | chronologie (`dans la chronologie`) | Shorter than Immich's "Vue chronologique", which names the same page |
| item | élément (masculine) | Apple's Photos ("éléments sélectionnés") |
| stack | pile (`la pile`), `Empiler`, `Dépiler` | Immich ("Empiler", "Dépiler") |
| drive (Verso Drive in a sentence) | lecteur (`le lecteur`) | GNOME's word for a mounted drive |
| permission (an API key's) | autorisation | Apple's French; one word everywhere |
| passkey | clé d'identification | Apple's French |
| location (of a photo) | lieu (`Ajuster le lieu`) | Apple's Photos ("Ajuster le lieu"); Places is "Lieux" in the same app, so the two agree |

**Photo is "photo", picture is "image".** "Photo" and "vidéo" are both feminine (`la photo`, `la vidéo`), which lets a
toast about "the photo shown" agree in the feminine whether it is a photo or a video ("Mise à la corbeille",
"Restaurée"). "Image" is kept for a picture that is not a library photo: the app icon's picture, a copied image. An
account's picture is Apple's "photo de profil".

**Groups:** the groups of alike photos that Find Similar Photos makes into stacks are "groupes"; a stack is a "pile", so
the two never read the same.

## The platforms' names

| The place | Apple | GNOME |
|---|---|---|
| The file manager | le Finder (Mac), Fichiers (`l'app Fichiers`, iPhone, iPad) | Fichiers |
| The bar at the top | la barre des menus | la barre supérieure |
| A window's sidebar | la barre latérale | la barre latérale |
| The system's settings | Réglages Système (Mac), Réglages (iPhone, iPad) | Paramètres |
| Apps in the shell | le Dock | la grille d'applications, le Dash |
| The Finder's sidebar sections | Favoris, Emplacements; folders Bureau, Documents | Dossier personnel, Images, Téléchargements |
| Settings paths | Général ▸ Ouverture et extensions ▸ Fournisseurs de fichiers; Confidentialité et sécurité; Réduire les animations; Mode données faibles; Accès complet; Coup d'œil; Plans | |

GNOME's file manager and Apple's file app are both "Fichiers" in French, so a text shown on both says "dans Fichiers".

## Names that stay as they are

Verso, Verso Drive, Verso Dev, Verso Gallery, Immich, Immich Mount, Immich Crosslink, Immich Gallery, and Apple's and
GNOME's product names (iCloud, Live Photo, Face ID, Finder, Dock, GNOME, Flatpak, AppImage, Homebrew). French takes no
genitive ending: "les réglages de Verso", "l'app web d'Immich", "le Finder" with its article as Apple writes it. The
drive's folder names stay English (`../glossary.md`): "Afficher la section People", "le dossier Upload".

**Gender, settled once:**
- **Verso** is masculine, without an article, as an app's name is in Apple's French: "Verso est connecté", "Verso
  affichera la langue choisie une fois fermé puis rouvert".
- **Verso Drive** is masculine, without an article ("Verso Drive est activé"); "the drive" is "le lecteur".
- **An app** is feminine (`une app`, `{app} n'est plus installée`).
- **A photo** and **a video** are feminine; **an item** (`élément`), **an album** and **a file** are masculine.
- **The Apple TV** is feminine, as Apple writes it: `l'Apple TV`, `cette Apple TV`, "L'Apple TV est configurée".
- **iPhone, iPad and Mac** are masculine: `cet {device}` works for iPhone and iPad; a text where {device} may be Apple TV
  avoids agreement ("votre {device}").

## Capitals

- **Sentence case everywhere:** titles, buttons, menu items, tabs, switches ("Albums partagés", "Rechercher des mises à
  jour", "Monter à l'ouverture de session"), as Apple's and GNOME's French write them.
- **A place named as the person sees it keeps its capital** inside a sentence: "dans Supprimés récemment", "dans le
  Dossier verrouillé", "dans Réglages", "dans votre Bibliothèque" (the page), "dans la page Sauvegarde". A place described
  is lower case: "votre bibliothèque", "la corbeille", "les réglages de Verso".
- **A button or menu item named in a sentence** is quoted with « » and keeps its translation's case: "« Ne pas
  envoyer » garde une photo…", "Utilisez « Actualiser » pour réessayer".
- **Days and months** are lower case, and come from the system anyway.

## Punctuation

French typography, as Apple's French writes it:
- **Quotation marks: « … »** with a no-break space (U+00A0) inside each: `« {name} »`. Never “…” nor straight
  quotes.
- **A no-break space (U+00A0) before ; : ! ? and %**, as Apple's French has it ("Supprimer l'album ?",
  "Impossible d'ouvrir {app} : {error}", "30 %"). Apple uses U+00A0 rather than the narrow U+202F that
  GNOME's team often writes; Verso follows Apple on every platform.
- **The apostrophe is ’** (U+2019), as Apple's French writes it: "l’album", "d’Immich", "aujourd’hui". This guide's
  other examples are typed with the straight apostrophe and plain spaces; the catalog has ’ and the no-break spaces
  throughout.
- **The ellipsis** is the one character `…`, straight after the word: "Importer…", "Recherche de fichiers…".
- **No dashes for a pause** (AGENTS.md has no em-dashes): a colon, a semicolon, a comma, parentheses or two sentences.
  The en dash stays only in a span of dates, as the English has it.

## Verbs

- **Buttons and menu items are infinitives,** as on both platforms: Supprimer, Partager, Télécharger, Sélectionner,
  Copier le lien. A status is a past participle: "Envoyé", "Restaurée". A toast with a count puts the count first: "3
  éléments ajoutés à l'album".
- **Hints for VoiceOver** are third-person present: "Affiche les commentaires de l'album", "Modifie le lien".
- **Add to** is "Ajouter à" (Apple: "Ajouter à un album", "Ajouter aux favoris").
- **Sign in, sign out** are "Se connecter" and "Se déconnecter" (Apple); the state is said of Verso or the account,
  never of the reader: "Verso est connecté à {server}", "Compte connecté", "Déconnexion effectuée".
- **Turn on, turn off** are "Activer" and "Désactiver"; a setting's value is "Activé" and "Désactivé".
- **Trust** a certificate is "faire confiance à" for the action and "approuvé" for the state, as Apple's French writes
  both ("Faire confiance à ce certificat", "Certificat approuvé").

## Numbers, dates and units

- **Numbers** take a decimal comma and a no-break space between thousands (`0,5`, `1 234`); where a value comes in a
  placeholder the app has formatted it.
- **A unit** follows the number after a space: `12 Mo`, `1024 px`; gibibytes are `Gio`.
- **Dates and times** come from the system's formatters. Where a pattern places them, French writes the day first, no
  comma after the weekday (`{weekday} {day} {month} {year}`), and a date takes "le": "Expire le {date} à {time}",
  "Créée le {date}", "{date} à {time}".

## Placeholders

- **Keep every `{name}` as it is,** spelled as in the English; `po/i18n.py check` fails when one is dropped. Keep
  `${applicationName}` in Siri's phrases.
- **Move them** where French word order wants them: "Tagged {count} items “{tag}”" is "Étiquette « {tag} » ajoutée à
  {count} éléments".
- **Gender:** follow "Names that stay as they are"; where the comment does not say what fills a placeholder, choose a
  sentence that needs no agreement: "Impossible d'ouvrir {app} : {error}".
- **"{failed} failed"** becomes a label: "Échecs : {failed}", which reads for any number.
- **Lower-case fragments** that fill another sentence (an error's reason after "…: ", a list after "Les visiteurs
  peuvent") start lower case and end without a full stop, as the English does.

## Plurals

French has two forms, and unlike English **0 and 1 take the singular** (`nplurals=2; plural=(n > 1);`).
- `{count} photo` / `{count} photos`, `{count} vidéo` / `{count} vidéos`, `{count} album` / `{count} albums`,
  `{count} élément` / `{count} éléments`, `{count} personne` / `{count} personnes`, `{count} mois` / `{count} mois`.
- Participles agree with the noun: "{count} élément supprimé" / "{count} éléments supprimés"; "{count} photo
  sélectionnée" / "{count} photos sélectionnées".
- A form whose count is only ever large (a page's first 400 folders) may repeat the plural in both forms.

## Length

French runs about a fifth to a quarter longer than English, and a button, a menu item, a tab and a switch's title have
no more room than the English uses.
- Drop what a title does not need: "Nouvel album", "Supprimer l'album".
- Prefer the platforms' short forms: "OK" for Done (Apple's French), "Réessayer" for Try Again, "Infos" for Info.
- A mark as narrow as a year takes an abbreviation: the date scroller's Now is "Auj." (aujourd’hui, as calendars
  shorten it), its newest end being today. Linux's Library switch says "Tout" for All Photos, as iOS does, while
  sentences name the view "Toutes les photos".
- Descriptions and messages may run longer.

## Mnemonics

GTK's texts mark a key with `_` before a letter. The French keeps exactly one `_`, before a letter of its own words,
preferably the first ("_Nouvelle fenêtre", "_Annuler"); within one menu or dialog no two items share a letter, which is
why the main menu has "Nouvel _album…", "Importer des _dossiers…" and "À propos de _Verso" beside "_Importer…" and
"_Préférences", and the sign-in page has "Se connecter avec la clé _API" beside "_Se connecter". Apple's texts have no
mnemonics.

## Where Verso differs from Immich

Immich's French is the server's, and many of its terms are Verso's too (Souvenirs, Lieux, Personnes, Doublons, Libérer
de l'espace, Clé API, Bibliothèques externes, Utilitaires, Dossier verrouillé, Envoyer). It differs where Immich's
French is long or reads as translated:
- **Chronologie,** not "Vue chronologique", for the timeline.
- **Archives** for the page (the plural French uses for a place of archives), "Archiver" and "Désarchiver" for the
  actions.
- **Album intelligent,** as Apple's Photos has it.
- **Retirer** for removing from an album, a link, a memory or a stack, where Immich writes "Supprimer"; "Supprimer" is
  kept for deleting.
- **Lieu** for a photo's location (Apple's "Ajuster le lieu"), not Immich's "Localisation".
- **Contenu des photos** (Linux) and **Contenu** (Mac) for the search by what photos show: Immich's "Contexte" reads as
  surroundings.
- **Lecture seule** and **Modification** for the roles of a shared album, rather than people-nouns that take a gender.
- **Sentence case** where Immich mixes title case.

## Terms

The French of each term in `../glossary.md`.

### Names that are never translated

| English | fr |
|---|---|
| Verso | Verso (masculine, no article: `les réglages de Verso`) |
| Verso for Immich | Verso for Immich |
| Verso Drive | Verso Drive (masculine); `le lecteur` for "the drive" |
| Verso Dev, Verso Gallery | Verso Dev, Verso Gallery |
| Immich | Immich (`serveur Immich`, `lien Immich`, `d'Immich`) |
| Immich Mount, Immich Drive, Immich Crosslink | Unchanged |
| iCloud, Live Photo, Face ID, Touch ID, Finder, Dock, Apple TV, TestFlight, App Store, GNOME, Flatpak | Unchanged: `le Finder`, `le Dock`, `l'Apple TV` (feminine), `les Live Photos` |

### Verso Drive's folders

| English | fr |
|---|---|
| Photos, Albums, People, Places, Favorites, Archive | `la section People`: Afficher la section People |
| Upload | `le dossier Upload`: Afficher le dossier Upload |

### Immich's terms, and Verso's

| English | fr |
|---|---|
| Library | Bibliothèque |
| Timeline | Chronologie (`dans la chronologie`) |
| Photo | Photo (feminine) |
| Video | Vidéo (feminine) |
| Item | Élément (masculine) |
| Asset | Not used: `photo`, `vidéo` or `élément` |
| Picture | Image; an account's picture is `photo de profil` |
| Album | Album (masculine) |
| Shared Album | Album partagé |
| Shared Link | Lien partagé; a public one `lien public` |
| Partner Sharing, Partner | Partage avec les partenaires (the feature, in a sentence); Partenaires (the page, as Linux's Partners); partenaire |
| People, Person | Personnes; personne |
| Places, Place | Lieux; lieu |
| Map | Carte |
| Memories, Memory | Souvenirs; souvenir |
| Tags, Tag | Étiquettes; étiquette |
| Folders | Dossiers; dossier |
| Archive (the page) | Archives (`dans les archives`) |
| Archive, Unarchive (the actions) | Archiver; Désarchiver |
| Favorites, Favorite | Favoris; favori; Ajouter aux favoris, Retirer des favoris |
| Locked Folder | Dossier verrouillé (capitalised as a name in a sentence: `dans le Dossier verrouillé`) |
| PIN code | Code PIN; `PIN` where short |
| Trash (Linux) | Corbeille (`la corbeille`); Mettre à la corbeille; Vider la corbeille |
| Recently Deleted (Apple) | Supprimés récemment |
| Restore | Restaurer |
| Delete Permanently | Supprimer définitivement (Delete Forever too) |
| Upload | Envoyer; `envoi`, `envoyé` |
| Back Up, Backup | Sauvegarder; sauvegarde; Sauvegarder maintenant |
| Free Up Space | Libérer de l'espace |
| Stack, Unstack, Remove from Stack | Pile, Empiler; Dépiler; Retirer de la pile |
| Duplicates | Doublons; doublon |
| Smart Search | Recherche intelligente |
| Smart Album | Album intelligent |
| Context (Mac), What Photos Show (Linux) | Contenu; Contenu des photos |
| File Name | Nom de fichier |
| Description | Description |
| Text in Images, Text in Photos | Texte dans les photos |
| Location | Lieu; Ajuster le lieu |
| Date and Time | Date et heure; Ajuster la date et l'heure |
| External Library | Bibliothèque externe |
| Server | Serveur (`adresse du serveur`) |
| API Key | Clé API (Immich's page: `Clés d'API`) |
| Sign In, Sign Out | Se connecter; Se déconnecter; `connecté`, `déconnecté`, said of Verso or the account |
| Sign-in | Connexion; the kept credential `identifiants` |
| Account | Compte |
| Password | Mot de passe |
| User | Utilisateur |
| Administration | Administration; administrateur |
| Explore | Explorer |
| Utilities (Linux) | Utilitaires |

### The platforms' terms

| English | fr |
|---|---|
| Photos (the app) | Photos |
| Library, Collections, Albums | Bibliothèque, Collections, Albums |
| Hidden | Masqués (`l'album Masqués`) |
| Media Types | Types de média |
| Finder | le Finder (`Afficher dans le Finder`) |
| Files (GNOME) | Fichiers (`Ouvrir dans Fichiers`) |
| Files (iPhone, iPad) | Fichiers (`l'app Fichiers`) |
| Menu bar | Barre des menus |
| Top bar | Barre supérieure |
| Sidebar | Barre latérale |
| Settings (the system's) | Réglages (iPhone, iPad); Paramètres (GNOME) |
| System Settings | Réglages Système |
| Settings, Preferences (Verso's) | Réglages on Apple and for a setting anywhere (`un réglage`); Préférences for the Linux window |
| Shortcuts | Raccourcis |
| Keyboard Shortcuts | Raccourcis clavier |
| Widget | Widget |
| Live Activity | Activité en direct |
| Home Screen, Lock Screen | Écran d'accueil; écran verrouillé |
| Top Shelf | Top Shelf |
| Keychain (Apple), keyring (GNOME) | Trousseau |
| Notification | Notification |
| App | App (feminine) |
| App grid, dash | Grille d'applications; Dash |
| Browser | Navigateur |
| Web app | App web |
| Thumbnail | Vignette |
| Preview | Aperçu |
| Original | Original |
| Cache | Cache |
| Mount, Unmount | Monter; Démonter |

### The interface's verbs

| English | fr |
|---|---|
| Share | Partager |
| Copy Link | Copier le lien |
| Copy Immich Link | Copier le lien Immich |
| Open in Immich | Ouvrir dans Immich |
| Show in {app} | Afficher dans {app} |
| Download | Télécharger |
| Delete | Supprimer |
| Remove | Retirer |
| Remove from Album | Retirer de l'album |
| Add to Album | Ajouter à un album |
| New Album | Nouvel album |
| Select, Select All | Sélectionner; Tout sélectionner |
| Zoom In, Zoom Out | Zoom avant; Zoom arrière |
| Edit | Modifier |
| Rename | Renommer |
| Cancel | Annuler |
| Done | OK |
| Undo | Annuler |
| Open, Close | Ouvrir; Fermer |
| Quit {app} | Quitter {app} |
| Check for Updates | Rechercher des mises à jour |
| Turn On, Turn Off | Activer; Désactiver |
| Try Again | Réessayer |
| Learn More | En savoir plus |
