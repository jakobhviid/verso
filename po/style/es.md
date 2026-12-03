# How Verso speaks Spanish

Spanish as Spanish speakers read it about technology: the words they see in their iPhone, their Mac and their
desktop. Verso writes one Spanish for everyone, as Apple's `es` localization does: the Spanish of Spain in its
words ("vídeo", "Ajustes"), in a register that reads naturally in the Americas too. The glossary
(`../glossary.md`) has the terms in English; this guide gives their Spanish (Terms, at the end) and the rest, with
the reason for each choice where the sources disagree.

Status: made by a model, not yet read by a Spanish speaker (ROADMAP.md, "Translations, English first").

The sources, in order of weight:
- **Apple's Spanish** (`es`), which most Spanish speakers with an iPhone or a Mac read every day: Photos, Finder and
  Settings on iOS 27 and macOS, searched at [applelocalization.com](https://applelocalization.com) (an unofficial
  index of the systems' own string tables): "Álbumes compartidos", "Ajustar ubicación", "Nuevo álbum inteligente",
  "Tipos de contenido", "Colecciones", "Quitar del álbum", "Añadir a álbum", "Añadir a favoritos", "Eliminar
  permanentemente", "Mostrar en el Finder", "Actividades en directo", "Pantalla de bloqueo", "Más información",
  "Realizar copia de seguridad ahora", "Modo de datos reducidos", "Reducir movimiento", "Buscar actualizaciones",
  "OK" for Done.
- **GNOME's Spanish**, made by [GNOME's Spanish team](https://l10n.gnome.org/teams/es/): the `po/es.po` of nautilus,
  gnome-shell and gnome-keyring on [gitlab.gnome.org](https://gitlab.gnome.org/GNOME): "Archivos", "Papelera",
  "Mover a la papelera", "_Montar", "_Desmontar", "Barra superior", "Barra lateral", "Configuración", "Mostrar
  aplicaciones", "Tablero", "depósito de claves", "_Reintentar".
- **Immich's Spanish**, [`i18n/es.json`](https://github.com/immich-app/immich/blob/main/i18n/es.json), which the
  server's own web app shows: its terms are used where they are good ("Where Verso differs from Immich", below).
- **Microsoft's Spanish style guide**, for punctuation and numbers where the platforms do not settle them.

## The voice

- **"Tú"**, never "usted" or "vosotros", as Apple's Spanish addresses people in Photos ("Inicia sesión", "Elige un
  álbum"). GNOME's Spanish often uses "usted"; Verso follows Apple everywhere, Linux included, so one Spanish reads
  the same on every platform.
- **Short and plain,** as the English is: what happened, and what to do. No "por favor", no "Lo sentimos", no "Vaya".
- **No exclamation marks,** so no "¡".
- **Active, and the verb early:** "Verso muestra su icono en la barra superior". The impersonal "se" is the
  passive where the English is passive on purpose: "El archivo se conserva en {folder}", "Las fotos se quedan en tu
  fototeca".
- **A failure is "No se ha podido …"**, as Apple's Spanish writes it: "No se ha podido cargar el álbum", "No se ha
  podido añadir al álbum: {error}". A state that is not a past attempt is "No se puede …": "No se puede acceder a
  {host}". An English "X failed: {error}" becomes "No se ha podido X: {error}".
- **"This cannot be undone" is always "Esta acción no se puede deshacer."**, wherever it shows and however the
  English words it ("This can't be undone", "and cannot be undone").
- **A question in a title asks with the infinitive,** as Apple's do: "¿Eliminar el álbum?", "¿Mover a la papelera?",
  "¿Cerrar sesión?".
- **Welcome assumes no gender:** "Te damos la bienvenida a Verso", Apple's own form, never "Bienvenido".
- **No sentence assumes the reader's gender.** A participle that would describe the reader is turned into a state of
  the thing: "Sesión iniciada como", "No has iniciado sesión", "Tienes la sesión iniciada"; never "Estás conectado".
  Third persons whose gender is unknown take a neutral turn ("las personas", "quien tenga el enlace", "cualquiera");
  "compañeros" and "usuarios" are the generic plural Immich and Apple use.
- **Verso never says "I".** A switch the English words in the first person ("Tell me when a new version is out") is
  written as what the switch does: "Avisa cuando sale una versión nueva". The person's own first person stays where
  the English has it on purpose ("Compartido conmigo", "Tomadas por mí").

## Words: the loanword rule

Use the word Spanish speakers see in their devices, which is mostly a Spanish one. The test is what Apple's, GNOME's
or Immich's Spanish shows, and where they differ, the word most people see (Apple's) or the shorter one.

English words Verso keeps, as Spanish does:

| Word | Why |
|---|---|
| app (feminine: `la app`, `las apps`) | Apple's Spanish everywhere; GNOME's "aplicación" is kept only for GNOME's own place names (`cuadrícula de aplicaciones`) |
| widget (masculine: `el widget`, `los widgets`) | Apple |
| Live Photo (feminine, plural `Live Photos`), Top Shelf, AirPlay, Face ID, Touch ID | Apple's own names, unchanged in Apple's Spanish |
| script, proxy, socket, sidecar | Technical words with no everyday Spanish one; they show only in technical texts |
| URL, HTTP, GPS, OCR, ZIP, MCP, SSO | Abbreviations, unchanged |

Spanish words where Spanish speakers see Spanish ones:

| English | Spanish | Why |
|---|---|---|
| download | descargar (`Descargar`, `descarga`) | Apple, GNOME, Immich; the plain verb, never "realizar la descarga" |
| upload | subir (`Subir`, `subida`, `subido`) | Immich ("Subir"), and what Spanish speakers say |
| delete, remove | eliminar; quitar | Apple: "Eliminar" for what goes for good or to the trash, "Quitar del álbum" for what leaves a collection only. The two never swap |
| share, select | compartir, seleccionar | Apple's Photos |
| folder | carpeta | Everyone |
| trash | papelera (lower case in a sentence: `la papelera`) | GNOME ("Mover a la papelera"), Immich |
| settings, preferences | ajustes (`Ajustes`) | Apple ("Ajustes", "Ajustes del Sistema"); one word for both English ones, on every platform. GNOME's system settings keep their own name, Configuración |
| library | fototeca (`la fototeca`) | Apple's Photos ("Fototeca"); Immich's "biblioteca" is kept for an External Library, the server's own word |
| thumbnail, preview | miniatura, previsualización | GNOME and Apple ("miniatura"); "previsualización" (Immich's "Previsualizar") stays apart from Quick Look, Apple's "Vista Rápida" |
| keychain (Apple), keyring (GNOME) | llavero; depósito de claves | Each platform's own word: Apple ("Llavero de iCloud"), gnome-keyring ("depósito de claves") |
| shortcuts | Atajos (Apple's app), atajos de teclado (keys) | Apple, GNOME |
| password | contraseña | Everyone |
| notification | notificación | Apple, GNOME |
| item | elemento (plural `elementos`) | Apple; Immich's "recursos" for assets is never shown |
| computer | equipo (`este equipo`); `este Mac` on the Mac | Neutral where Apple's Spain-only "ordenador" would read as foreign in the Americas; Windows says "Este equipo" on both sides of the Atlantic |
| email | correo, correo electrónico in a field's title | Apple |
| back up, backup | hacer una copia de seguridad; copia de seguridad | Apple ("Realizar copia de seguridad ahora"), Immich ("Copia de seguridad"); a short label says "copia" where the sentence already names it |

**Photo is "foto", picture is "imagen".** "Foto" is feminine (`la foto`, `las fotos`), as in Apple's Photos, which
Spanish speakers know as Fotos. "Imagen" is kept for a picture that is not a library photo: an account's picture
("imagen de perfil"), the app icon's picture, a copied image.

**Video is "vídeo",** with its accent, as Apple's and Immich's Spanish write it (`el vídeo`, `los vídeos`).

**A photo's place is "ubicación"** where Apple says so ("Ajustar ubicación", "Asignar ubicación", "Sin ubicación");
"lugar" is a place as Places lists it (Lugares), and Linux's dialog "Set the Place" ("Establecer el lugar").

**Groups:** a stack (Immich's) is a "pila", stacking "apilar", Unstack "Desapilar", as Immich's Spanish; the groups of
alike photos that Find Similar Photos makes into stacks are "series", so the two never read the same. The groups of
duplicates stay "grupos".

**A few more words,** settled while translating:
- **Lens is "objetivo"** for a camera's and the menu bar icon's lens in a sentence, and "Lente" as the short title of
  the app icon's choice.
- **Trust a certificate is "confiar en"**, a trusted one "de confianza", its fingerprint "huella digital".
- **Like is "Me gusta"** for the button and the noun, as Apple and Immich; Unlike is "Ya no me gusta"; "Les gusta a
  {names}".
- **Delete Forever is "Eliminar para siempre",** Delete Permanently "Eliminar permanentemente": two English texts, two
  Spanish ones.
- **Restore** is "Recuperar" for photos from the trash, as Apple's Photos; an account restored by the server is
  "Restaurar usuario".
- **Merge is "Combinar"**, the faces "caras", a person's face photo "foto de la cara".
- **The date scroller is the "barra de fechas"**, everywhere, so it is not confused with the timeline it moves
  through.
- **A permission** is "permiso" ("necesita el permiso {permission}").
- **Jobs** (the server's background work) are "tareas", a queue "cola".
- **Partner** is "compañero" (generic, as Immich's Spanish), the feature "Compartir con compañeros".
- **The system's own names** where a text points to them: Modo de datos reducidos (Low Data Mode), Reducir movimiento
  (Reduce Motion), Datos móviles (Cellular), Explorar (Files' Browse), Privacidad y seguridad (Privacy & Security),
  Apple Maps, Vista Rápida (Quick Look), Acceso completo (Full Access), Ítems de inicio y extensiones (Login Items &
  Extensions), Eliminado (Photos' Recently Deleted), Oculto (Photos' Hidden), Fototeca compartida en iCloud (iCloud
  Shared Library), Fotos en iCloud (iCloud Photos); the Finder's sidebar: Favoritos, Escritorio, Documentos,
  Ubicaciones; GNOME's home folder "Carpeta personal" and "Descargas".

## The platforms' names

A text that names a place in the system uses that platform's own Spanish name, so a person finds it.

| The place | Apple | GNOME |
|---|---|---|
| The file manager | el Finder (Mac), Archivos (iPhone, iPad: `la app Archivos`) | Archivos |
| The bar at the top | la barra de menús | la barra superior |
| A window's sidebar | la barra lateral | la barra lateral |
| The system's settings | Ajustes del Sistema (Mac), Ajustes (iPhone, iPad, Apple TV) | Configuración |
| Apps in the shell | el Dock | la cuadrícula de aplicaciones, el tablero |

GNOME's file manager and Apple's file app are both "Archivos" in Spanish, so a text shown on both says "en Archivos".

## Names that stay as they are

Verso, Verso Drive, Verso Dev, Verso Gallery, Immich, Immich Mount, Immich Crosslink, and Apple's and GNOME's product
names (iCloud, Live Photo, Face ID, Finder, Dock, Spotlight, GNOME, Flatpak, AppImage, Homebrew). Spanish takes no
genitive ending: "los ajustes de Verso", "la app web de Immich", "el Finder" and "el Dock" with their article as Apple
writes them.

**Genders, settled once:**
- **Verso** takes no article. Where a sentence needs agreement it is turned so it needs none ("{app} está al día",
  "{app} se ha desinstalado", "Si instalas Verso con Homebrew"); where it cannot be, Verso and any `{app}` agree as an
  app does, in the feminine (`la app`).
- **Verso Drive** is feminine, as "la unidad" it is: "Verso Drive está activada", "no está montada". In a sentence it
  is "Verso Drive" or "la unidad".
- **Verso Gallery** is feminine, as "la galería".
- **An app** is feminine (`la app`, `esta app`, "No encontrada").
- **A photo** is feminine (`la foto`); an item masculine (`el elemento`); a video and an album masculine.
- **The Apple TV** is masculine, as Apple's Spanish writes it: `el Apple TV`, `este Apple TV`. A `{device}` (iPhone,
  iPad, Mac) is masculine too: `este {device}`.
- **A person** is feminine (`la persona`), so a person's states agree with it: "Oculta", "Favorita".

**The drive's folder names stay English** (`../glossary.md`), after a word that says what they are: "Mostrar la
sección People", "la carpeta Upload".

## Capitals

- **Sentence case everywhere:** titles, buttons, menu items, tabs, switches ("Álbumes compartidos", "Buscar
  actualizaciones", "Montar al iniciar sesión"), as Apple's and GNOME's Spanish write them. English title case never
  carries over.
- **A place named as the person sees it keeps its capital** inside a sentence: "en Eliminado", "en la Carpeta
  protegida", "en Ajustes", "en Opciones de visualización", "Todas las fotos". A place described is lower case: "tu
  fototeca", "los ajustes de Verso", "la papelera".
- **Days and months** are lower case, and come from the system anyway.

## Punctuation

- **Questions open with "¿"**, at the start of the question itself: "¿Eliminar “{name}”?".
- **Quotation marks: “…”,** as Apple's Spanish writes them ("la carpeta “Recién eliminadas”"), not «…» (GNOME's) and
  not straight quotes.
- **The ellipsis** is the one character `…`, straight after the word: "Iniciar sesión…", "Exportar…".
- **No dashes for a pause** (AGENTS.md has no em-dashes): a colon, a comma, parentheses or two sentences. A range of
  days keeps its en dash (`{first_day}–{last_day}`).
- **Percent** follows the number after a space, as the English template does: "({percent} %)".
- **A list's last item** takes "y" with no comma before it: "{list} y {last}".

## Verbs

- **Buttons and menu items are infinitives,** as on both platforms: Eliminar, Compartir, Descargar, Seleccionar,
  Copiar enlace, Añadir a álbum. A body text that tells the person what to do uses the "tú" imperative: "Elige una
  carpeta", "Introduce tu código PIN", "Vuelve a iniciar sesión".
- **A status reads as ongoing or done, never as a command:** a gerund for what is under way ("Descargando…",
  "Subiendo {name} a Immich", "Comprobando con Immich…", "Haciendo copia de seguridad"), a participle or a state for
  what is done ("Subido", "Montada", "Sesión cerrada", "Al día"). A toast with a count puts the count first: "{count}
  elementos añadidos al álbum".
- **Add to** is "Añadir a" (Apple: "Añadir a álbum", "Añadir a favoritos"), never Latin America's "Agregar".
- **Sign in, sign out** are "Iniciar sesión" and "Cerrar sesión" (Apple); the state "Sesión iniciada", "Sesión
  cerrada", "No has iniciado sesión".
- **Turn on, turn off** are "Activar" and "Desactivar"; a setting's value is "Sí" and "No".
- **Try again** is "Reintentar" on a button, "vuelve a intentarlo" in a sentence.

## Numbers, dates and units

- **Numbers** take a decimal comma and a thousands point (`0,5`, `1.234`); where a value comes in a placeholder the
  app has formatted it.
- **A unit** follows the number after a space: `12 MB`, `1024 px`.
- **Dates and times** come from the system's formatters. Where a pattern places them, Spanish writes the day first
  with "de": `{day} de {month} de {year}`, `{weekday}, {day} de {month} de {year}`, `{month} de {year}`; a date in a
  sentence takes "el" and a time "a las": "Caduca el {date} a las {time}", "Creada el {date}".

## Placeholders

- **Keep every `{name}` as it is,** spelled as in the English; `po/i18n.py check` fails when one is dropped.
  `${applicationName}` stays as it is.
- **Move them** where Spanish word order wants them: "Tagged {count} items “{tag}”" is "Etiqueta “{tag}” añadida a
  {count} elementos".
- **Gender:** see "Names that stay as they are". Where the comment does not say what a value is, choose a sentence
  that needs no agreement: "No se ha podido abrir {app}: {error}".
- **"{failed} failed"** becomes a label: "Con error: {failed}", which reads for any number.

## Plurals

Spanish has two forms, as English: the first for 1, the second for every other count, 0 included
(`nplurals=2; plural=(n != 1);`).
- `{count} foto` / `{count} fotos`, `{count} vídeo` / `{count} vídeos`, `{count} álbum` / `{count} álbumes`,
  `{count} elemento` / `{count} elementos`, `{count} persona` / `{count} personas`.
- The count stays in both forms where the English has it.
- Participles and verbs agree with the noun: "{count} elemento eliminado" / "{count} elementos eliminados"; "{count}
  foto no se ha podido comparar" / "{count} fotos no se han podido comparar".
- "Me gusta" does not change: "{count} Me gusta" in both forms.

## Length

Spanish runs about a fifth to a quarter longer than English, and a button, a menu item, a tab and a switch's title
have no more room than the English uses.
- Drop articles a title does not need: "Eliminar álbum", not "Eliminar el álbum"; a question keeps them ("¿Eliminar
  el álbum?").
- Prefer the platforms' short forms: "OK" for Done, "Reintentar" for Try Again, "Ajustes" for Settings.
- The Backup page's short status lines say "copia" where the line already sits under the Backup title ("Copia
  detenida", "Hacer copia ahora").
- Descriptions and messages may run longer.

## Mnemonics

GTK's texts mark a key with `_` before a letter. The Spanish keeps exactly one `_`, before a letter of its own word,
preferably the first ("_Editar barra lateral", "_Cancelar"); within one menu no two items share a letter, which is
why the main menu has "Nuevo á_lbum…" beside "_Ajustes", and "Ata_jos de teclado" beside "_Te damos la bienvenida a
Verso…". Apple's texts have no mnemonics.

## Where Verso differs from Immich

Immich's Spanish is the server's, and many of its terms are Verso's too (Recuerdos, Lugares, Personas, Duplicados,
Liberar espacio, Clave API, Bibliotecas externas, Utilidades, Pila, Apilar, Etiquetas). It differs where Immich's
Spanish disagrees with Apple's, which most readers know, or is inconsistent:
- **Fototeca,** not "Biblioteca", for the library, as Apple's Photos; "biblioteca" stays for External Libraries.
- **Línea de tiempo** for the timeline, as Immich writes it in its sentences ("Mostrar en la línea de tiempo"), never
  its "Cronología", which reads as a history.
- **Carpeta protegida** for the Locked Folder, as Immich: it is a name, capitalised in a sentence ("la Carpeta
  protegida").
- **Eliminar permanentemente,** not "Borrar permanentemente", as Apple.
- **Quitar de favoritos,** not "Retirar favorito", as Apple.
- **Lo que muestran las fotos** (Linux) for the search by what photos show, which says what it does; the Mac's
  search keeps Immich's own name for the mode, "Contexto".
- **Sentence case** where Immich mixes title case.

## Terms

The Spanish of each term in `../glossary.md`.

### Names that are never translated

| English | es |
|---|---|
| Verso | Verso (`los ajustes de Verso`; feminine agreement where unavoidable) |
| Verso for Immich | Verso for Immich |
| Verso Drive | Verso Drive (feminine); `la unidad` for "the drive" |
| Verso Dev, Verso Gallery | Verso Dev, Verso Gallery |
| Immich | Immich (`servidor Immich`, `enlace de Immich`, `la app web de Immich`) |
| Immich Mount, Immich Drive, Immich Crosslink | Unchanged |
| iCloud, Live Photo, Face ID, Touch ID, Finder, Dock, Apple TV, TestFlight, App Store, GNOME, Flatpak | Unchanged: `el Finder`, `el Dock`, `el Apple TV`, `las Live Photos` |

### Verso Drive's folders

| English | es |
|---|---|
| Photos, Albums, People, Places, Favorites, Archive | `la sección People`: Mostrar la sección People |
| Upload | `la carpeta Upload`: Mostrar la carpeta Upload |

### Immich's terms, and Verso's

| English | es |
|---|---|
| Library | Fototeca (`tu fototeca`) |
| Timeline | Línea de tiempo (`en la línea de tiempo`) |
| Photo | Foto (feminine) |
| Video | Vídeo (masculine) |
| Item | Elemento |
| Asset | Not used: `foto`, `vídeo` or `elemento` |
| Picture | Imagen |
| Album | Álbum (plural `álbumes`) |
| Shared Album | Álbum compartido |
| Shared Link | Enlace compartido; a public one `enlace público` |
| Partner Sharing, Partner | Compartir con compañeros; compañero |
| People, Person | Personas; persona |
| Places, Place | Lugares; lugar |
| Map | Mapa |
| Memories, Memory | Recuerdos; recuerdo |
| Tags, Tag | Etiquetas; etiqueta (the verb `etiquetar`) |
| Folders | Carpetas; carpeta |
| Archive (the page) | Archivo (`en el Archivo`) |
| Archive, Unarchive (the actions) | Archivar; Desarchivar |
| Favorites, Favorite | Favoritos; favorito (a photo or a person: `favorita`); Añadir a favoritos, Quitar de favoritos |
| Locked Folder | Carpeta protegida (`la Carpeta protegida`) |
| PIN code | Código PIN |
| Trash (Linux) | Papelera (`la papelera`); Mover a la papelera; Vaciar papelera |
| Recently Deleted (Apple) | Eliminado |
| Restore | Recuperar |
| Delete Permanently | Eliminar permanentemente (Delete Forever: `Eliminar para siempre`) |
| Upload | Subir; subida; subido |
| Back Up, Backup | Hacer una copia de seguridad; copia de seguridad; Hacer copia ahora |
| Free Up Space | Liberar espacio |
| Stack, Unstack, Remove from Stack | Pila, Apilar; Desapilar; Quitar de la pila |
| Duplicates | Duplicados; duplicado |
| Smart Search | Búsqueda inteligente |
| Smart Album | Álbum inteligente (plural `álbumes inteligentes`) |
| Context (Mac), What Photos Show (Linux) | Contexto; Lo que muestran las fotos |
| File Name | Nombre de archivo |
| Description | Descripción |
| Text in Images, Text in Photos | Texto en imágenes; Texto en las fotos |
| Location | Ubicación; Ajustar ubicación |
| Date and Time | Fecha y hora; Ajustar fecha y hora |
| External Library | Biblioteca externa |
| Server | Servidor (`dirección del servidor`) |
| API Key | Clave API (plural `claves API`) |
| Sign In, Sign Out | Iniciar sesión; Cerrar sesión; `sesión iniciada`, `sesión cerrada` |
| Sign-in | Inicio de sesión |
| Account | Cuenta |
| Password | Contraseña |
| User | Usuario |
| Administration | Administración; administrador |
| Explore | Explorar |
| Utilities (Linux) | Utilidades |

### The platforms' terms

| English | es |
|---|---|
| Photos (the app) | Fotos |
| Library, Collections, Albums | Fototeca, Colecciones, Álbumes |
| Hidden | Oculto (`el álbum Oculto`) |
| Media Types | Tipos de contenido |
| Finder | el Finder (`Mostrar en el Finder`) |
| Files (GNOME) | Archivos (`Abrir en Archivos`) |
| Files (iPhone, iPad) | Archivos (`la app Archivos`) |
| Menu bar | Barra de menús |
| Top bar | Barra superior |
| Sidebar | Barra lateral |
| Settings (the system's) | Ajustes (Apple), Configuración (GNOME) |
| System Settings | Ajustes del Sistema |
| Settings, Preferences (Verso's) | Ajustes |
| Shortcuts | Atajos |
| Keyboard Shortcuts | Atajos de teclado |
| Widget | Widget |
| Live Activity | Actividad en directo |
| Home Screen, Lock Screen | Pantalla de inicio; pantalla de bloqueo |
| Top Shelf | Top Shelf |
| Keychain (Apple), keyring (GNOME) | Llavero; depósito de claves |
| Notification | Notificación |
| App | App (feminine) |
| App grid, dash | Cuadrícula de aplicaciones; tablero |
| Browser | Navegador |
| Web app | App web |
| Thumbnail | Miniatura |
| Preview | Previsualización |
| Original | Original |
| Cache | Caché |
| Mount, Unmount | Montar; Desmontar |

### The interface's verbs

| English | es |
|---|---|
| Share | Compartir |
| Copy Link | Copiar enlace |
| Copy Immich Link | Copiar enlace de Immich |
| Open in Immich | Abrir en Immich |
| Show in {app} | Mostrar en {app} |
| Download | Descargar |
| Delete | Eliminar |
| Remove | Quitar |
| Remove from Album | Quitar del álbum |
| Add to Album | Añadir a álbum |
| New Album | Nuevo álbum |
| Select, Select All | Seleccionar; Seleccionar todo |
| Zoom In, Zoom Out | Acercar; Alejar |
| Edit | Editar |
| Rename | Renombrar |
| Cancel | Cancelar |
| Done | OK |
| Undo | Deshacer |
| Open, Close | Abrir; Cerrar |
| Quit {app} | Salir de {app} |
| Check for Updates | Buscar actualizaciones |
| Turn On, Turn Off | Activar; Desactivar |
| Try Again | Reintentar |
| Learn More | Más información |
