# How Verso speaks Portuguese

Brazilian Portuguese as Brazilians read it about technology: the words they see on their iPhone, their Mac and their
desktop, English ones among them where Brazilians use them. The catalog is `pt`, which Linux and the Apple apps also
offer to Portugal; it is written in Brazil's Portuguese, as Apple's `pt_BR` is. The glossary (`../glossary.md`) has
the terms in English; this guide gives their Portuguese (Terms, at the end) and the rest, with the reason for each
choice where the sources disagree.

Status: made by a model, not yet read by a Portuguese speaker (ROADMAP.md, "Translations, English first").

The sources, in order of weight:
- **Apple's Brazilian Portuguese**, which most Brazilians read every day: Photos, Finder, Files and Settings on iOS 27
  and macOS, searched at [applelocalization.com](https://applelocalization.com) (an unofficial index of the systems'
  own string tables).
- **GNOME's Brazilian Portuguese**, made by the Brazilian team ([GNOME Brasil](https://l10n.gnome.org/teams/pt_BR/)):
  the `po/pt_BR.po` of nautilus, gnome-shell and libadwaita on [gitlab.gnome.org](https://gitlab.gnome.org/GNOME).
- **Immich's Brazilian Portuguese**,
  [`i18n/pt_BR.json`](https://github.com/immich-app/immich/blob/main/i18n/pt_BR.json), which the server's own web app
  shows: its terms are used where they are good ("Where Verso differs from Immich", below).

## The voice

- **"Você"**, as Apple's Brazilian Portuguese writes it ("Você pode alterar isso depois"), never "tu" or "o senhor".
  The possessive takes its article: "a sua biblioteca", "o seu servidor".
- **Short and plain,** as the English is: what happened, and what to do. No "por favor", no "Desculpe", no "Ops".
  English's "Please try again" is "Tente novamente".
- **No exclamation marks.**
- **Verso never says "I"**, and texts that speak for the person ("Tell me when a new version is out") become an
  infinitive: "Avisar quando sair uma nova versão".
- **No sentence assumes the reader's gender.** Portuguese adjectives agree with the person, so a sentence about the
  reader puts the adjective on a noun instead: "Sessão iniciada", "a sua sessão está iniciada", never "Você está
  conectado". Welcome is Apple's "Boas-vindas ao Verso", never "Bem-vindo". Roles of other people ("Visualizador",
  "Editor", "usuário", "parceiro", "proprietário") are names of roles and take the generic masculine, as Apple's and
  Immich's do; a sentence about what a role allows says "a pessoa": "Com Editor, a pessoa pode ver o álbum".
- **A failure is "Não foi possível …"**, as Apple's writes it: "Não foi possível salvar o álbum: {error}". A title
  that says it cannot be done now is "Não É Possível …". "This cannot be undone" is always Apple's "Essa ação não pode
  ser desfeita."
- **A question in a title asks with the infinitive**, as Apple's do: "Apagar o Álbum?", "Mover para a Lixeira?".
- **A status reads as ongoing, never as a command:** the gerund, as Brazilians write it ("Enviando…", "Verificando com
  o Immich…", "Aguardando o Wi-Fi"), or a participle for a state reached ("Sessão finalizada", "Backup feito").

## Words: the loanword rule

Use the word Brazilians use about technology, which is often the English one. The test is what Apple's, GNOME's or
Immich's Brazilian Portuguese shows, and where they differ, the word most Brazilians see (Apple's) or the shorter one.

English words Verso keeps, as Brazilians do:

| Word | Why |
|---|---|
| app (masculine: `o app`, `os apps`) | Apple's Brazilian Portuguese, everywhere; GNOME's "aplicativo" stays only in GNOME's own names ("grade de aplicativos") |
| backup (`o backup`, `fazer backup`) | Apple ("Fazer Backup Agora"), Immich ("Backup") |
| link, widget, cache, e-mail, download (the noun), drive | Apple, GNOME and Immich alike; all masculine |
| login único | For single sign-on, as Brazilian services say it; "login" alone is not used for Verso's own sign-in |
| Live Photo, Top Shelf, AirPlay, Face ID | Apple's own names, unchanged in Apple's Brazilian Portuguese |

Portuguese words where Brazilians see Portuguese ones:

| English | Portuguese | Why |
|---|---|---|
| download (the verb) | baixar (`Baixar`, `Baixando…`) | Apple, GNOME, Immich |
| upload | enviar (`Enviar`, `envio`, `Enviando…`) | Immich ("Enviar"); Apple keeps "upload" as a noun only in technical texts |
| delete | apagar (`Apagar`) | Apple's Photos; Immich's "Deletar" reads as slang |
| share, select | compartilhar, selecionar | Apple, GNOME, Immich |
| search | buscar (`Buscar`, `busca`) | Apple ("Buscar"); "pesquisar" is GNOME's and longer |
| folder | pasta | Everyone |
| trash | lixeira (`Mover para a Lixeira`, `Esvaziar Lixeira`) | GNOME and Immich ("Lixeira") |
| settings (Verso's) | ajustes | Apple ("Ajustes"); the Linux window keeps GNOME's name for it, "Preferências" |
| thumbnail, preview | miniatura, pré-visualização | Apple ("Miniatura", "Pré-visualização") |
| keychain, keyring | Chaves (Apple), chaveiro (GNOME) | Each platform's own name |
| notification | notificação | Apple, GNOME |
| item | item (plural `itens`) | Apple's Photos |
| browser | navegador | Apple, GNOME |
| sign in, sign out | iniciar sessão, finalizar sessão | Apple ("Iniciar Sessão", "Finalizar Sessão"); GNOME's "Sair" is its Quit, which Linux's menu also has |

**Photo is "foto", picture is "imagem".** "Foto" is feminine (`a foto`, `as fotos`), as in Apple's Fotos. "Imagem" is
kept for a picture that is not a library photo: an account's picture, the app icon's picture, a copied image.
"Vídeo" takes its accent.

**A photo's place is "localização"** (Apple's "Ajustar Localização", Immich's "Localização"); "lugar" is a place as
Places lists it (Lugares).

**Groups:** a stack (Immich's) is a "pilha", the verb "empilhar", as Immich's Brazilian Portuguese has them
("Empilhar", "Desempilhar"); the groups of alike photos that Find Similar Photos makes into stacks are "grupos".

**The date scroller** is the "barra de datas" everywhere ("Mostrar Barra de Datas"), a strip of dates along the
grid, so it never reads as a date picker ("seletor de datas").

## Gender

Settled once, and kept in every sentence:
- **Verso** is masculine, as an app is: "o Verso", "do Verso", "no Verso". **Verso Drive** is masculine too ("o
  Verso Drive"), and "the drive" is "o drive", as Brazilians say "o Google Drive"; GNOME's "unidade" is not used.
- **An app** is masculine (`o app`, `{app} não está mais instalado`).
- **A photo** is feminine (`a foto`, `foto selecionada`); a video, an album, an item and a file are masculine.
- **The Apple TV** is feminine, as Apple writes it (`a Apple TV`, `esta Apple TV`, `configurada`). An iPhone, an iPad
  and a Mac are masculine. Where `{device}` may be any of them, the sentence avoids the article: "neste dispositivo
  ({device})".
- **The Locked Folder** is feminine (`a Pasta Bloqueada`, `desbloqueie-a`); a memory feminine; a tag feminine
  (`a etiqueta`).

## The platforms' names

| The place | Apple | GNOME |
|---|---|---|
| The file manager | o Finder (Mac), Arquivos (iPhone, iPad) | Arquivos |
| The bar at the top | a barra de menus | a barra superior |
| A window's sidebar | a barra lateral | a barra lateral |
| The system's settings | Ajustes do Sistema (Mac), Ajustes (iPhone, iPad) | Configurações |
| Apps in the shell | o Dock | a grade de aplicativos, o dash |

GNOME's file manager and Apple's file app are both "Arquivos", and both are named without an article, as Apple writes
"Salvar em Arquivos": "Abrir em Arquivos", "Mostrar em Arquivos", "o app Arquivos". The Mac's own places keep macOS's
names: "Mesa", "Documentos", "Favoritos", "Localizações"; iOS's Files has "Navegar" (Browse).

## Names that stay as they are

Verso, Verso Drive, Verso Dev, Verso Gallery, Immich, Immich Mount, Immich Crosslink, and Apple's and GNOME's product
names (iCloud, Live Photo, Face ID, Finder, Dock, GNOME, Flatpak). Portuguese takes no genitive ending: "os ajustes do
Verso", "o app web do Immich". A name takes its article in a sentence ("o Immich não aceita"), and none where it opens
an error fragment after a colon ("Immich diz: {reason}"). The drive's folder names stay English (`../glossary.md`):
"Mostrar a seção People", "a pasta Upload".

## Capitals

- **Title case where the English has it,** as Apple's Brazilian Portuguese writes titles, buttons and menu items
  ("Adicionar aos Favoritos", "Novo Álbum", "Ajustes do Sistema"): every word capitalised but the short articles,
  prepositions and conjunctions (`a`, `o`, `de`, `do`, `da`, `em`, `no`, `na`, `e`, `ou`, `com`, `para`, `por`, `ao`).
  A text the English writes in sentence case stays in sentence case.
- **A place named as the person sees it keeps its capital** inside a sentence: "em Apagados", "na Pasta Bloqueada",
  "nos Ajustes", "nas Opções de Visualização". A place described is lower case: "a sua biblioteca", "a lixeira".
- **Days and months** are lower case, and come from the system anyway.

## Punctuation

- **Quotation marks: “…”,** as Apple's Brazilian Portuguese writes them, not «…» and not straight quotes.
- **The ellipsis** is the one character `…`, straight after the word: "Importar…", "Enviando…".
- **No dashes for a pause** (AGENTS.md has no em-dashes): a colon, a comma, parentheses or two sentences.
- **After a colon,** lower case, unless a name or a sentence of its own follows.
- **Percent** follows the number without a space: "30%".

## Verbs

- **Buttons and menu items are infinitives,** as Apple's Brazilian Portuguese writes them: Apagar, Compartilhar,
  Baixar, Selecionar, Copiar Link. Instructions to the person are imperatives in the "você" form: "Escolha uma pasta",
  "Digite o seu código PIN", "Toque no mapa".
- **A toast** puts the count first and ends on a participle that agrees: "3 itens adicionados ao álbum", "Álbum
  apagado".
- **Add to** is "Adicionar a" (Apple: "Adicionar ao Álbum", "Adicionar aos Favoritos").
- **Favorite** (the action) is "Favoritar", "Desfavoritar".
- **Turn on, turn off** are "Ativar" and "Desativar"; a setting's value is "Ativado" and "Desativado".

## Numbers, dates and units

- **Numbers** take a decimal comma and a thousands point (`0,5`, `1.234`); where a value comes in a placeholder the
  app has formatted it.
- **A unit** follows the number after a space: `12 MB`, `1024 px`.
- **Dates and times** come from the system's formatters. Where a pattern places them, Portuguese writes the day first
  with "de": `{day} de {month} de {year}`, `{weekday}, {day} de {month} de {year}`, `{month} de {year}`. A date takes
  "em" and a time "às": "Expira em {date} às {time}". Ago is "Há": "Há {count} dias".

## Placeholders

- **Keep every `{name}` as it is,** spelled as in the English; `po/i18n.py check` fails when one is dropped.
  `${applicationName}` stays as it is.
- **Move them** where Portuguese word order wants them: "Tagged {count} items “{tag}”" is "Etiqueta “{tag}”
  adicionada a {count} itens".
- **Gender:** see Gender, above. Where the comment does not say, choose a sentence that needs no agreement: "Não foi
  possível abrir {app}: {error}".
- **"{failed} failed"** becomes a label: "Falhas: {failed}", which reads for any number.

## Plurals

Brazilian Portuguese has two forms, and 0 takes the first, as 1 does (`nplurals=2; plural=(n > 1);`).
- `{count} foto` / `{count} fotos`, `{count} vídeo` / `{count} vídeos`, `{count} álbum` / `{count} álbuns`, `{count}
  item` / `{count} itens`, `{count} pessoa` / `{count} pessoas`.
- The first form is read for 0 too, so it is written to read for both: "{count} item adicionado".
- Participles agree with the noun: "{count} item apagado" / "{count} itens apagados"; "{count} foto selecionada" /
  "{count} fotos selecionadas".

## Length

Portuguese runs about a fifth to a third longer than English, and a button, a menu item, a tab and a switch's title
have no more room than the English uses.
- Drop articles a button does not need: "Apagar Álbum", not "Apagar o Álbum"; a question keeps it ("Apagar o Álbum?").
- Prefer the platforms' short forms: "OK" for Done, "Repetir" for Retry.
- Descriptions and messages may run longer.

## Mnemonics

GTK's texts mark a key with `_` before a letter. The Portuguese keeps exactly one `_`, before a letter of its own
word, preferably the first, and never an accented one ("_Nova Janela", "_Cancelar"); within one menu no two items
share a letter, which is why the main menu has "Importar _Pastas…" beside "Pre_ferências", and "Novo Á_lbum…" beside
"_Atalhos de Teclado". Apple's texts have no mnemonics.

## Where Verso differs from Immich

Immich's Brazilian Portuguese is the server's, and many of its terms are Verso's too (Memórias, Lugares, Pessoas,
Duplicados, Liberar espaço, Chave de API, Bibliotecas externas, Ferramentas, Linha do tempo, Empilhar). It differs
where Immich's reads as translated or meets another word:
- **Apagar,** not "Deletar", for delete: Apple's word.
- **Etiquetas,** not "Marcadores", for tags: "marcadores" are bookmarks in Apple's Brazilian Portuguese and in GNOME's
  Files ("Marcador em Vez de Drive"), and "etiquetas" are Finder's tags.
- **Pasta Bloqueada,** not "Pasta com senha", for the Locked Folder: it opens with a PIN, not a password, and
  "bloqueado" is Apple's word for locked.
- **Iniciar Sessão and Finalizar Sessão,** not "Entrar" and "Sair": Apple's words, and Linux's menu has "Sair" for
  Quit.
- **Conteúdo** for the search by what photos show (Immich's "Contexto" is surroundings).
- **Title case** as Apple writes it, where Immich mixes cases ("Novo Álbum", "Adicionar ao álbum").

## Terms

The Portuguese of each term in `../glossary.md`.

### Names that are never translated

| English | pt |
|---|---|
| Verso | Verso (`o Verso`, `os ajustes do Verso`) |
| Verso for Immich | Verso for Immich |
| Verso Drive | Verso Drive (`o Verso Drive`); `o drive` for "the drive" |
| Verso Dev, Verso Gallery | Verso Dev, Verso Gallery |
| Immich | Immich (`servidor Immich`, `link do Immich`) |
| Immich Mount, Immich Drive, Immich Crosslink | Unchanged |
| iCloud, Live Photo, Face ID, Touch ID, Finder, Dock, Apple TV, TestFlight, App Store, GNOME, Flatpak | Unchanged: `o Finder`, `o Dock`, `a Apple TV`, `as Live Photos` |

### Verso Drive's folders

| English | pt |
|---|---|
| Photos, Albums, People, Places, Favorites, Archive | `a seção People`: Mostrar a seção People |
| Upload | `a pasta Upload`: Mostrar a pasta Upload |

### Immich's terms, and Verso's

| English | pt |
|---|---|
| Library | Biblioteca |
| Timeline | Linha do tempo (`na linha do tempo`) |
| Photo | Foto (feminine) |
| Video | Vídeo |
| Item | Item (plural `itens`) |
| Asset | Not used: `foto`, `vídeo` or `item` |
| Picture | Imagem |
| Album | Álbum (plural `álbuns`) |
| Shared Album | Álbum compartilhado (plural `álbuns compartilhados`) |
| Shared Link | Link compartilhado; a public one `link público` |
| Partner Sharing, Partner | Compartilhamento com Parceiros; parceiro |
| People, Person | Pessoas; pessoa |
| Places, Place | Lugares; lugar |
| Map | Mapa |
| Memories, Memory | Memórias; memória |
| Tags, Tag | Etiquetas; etiqueta (the verb `etiquetar`) |
| Folders | Pastas; pasta |
| Archive (the page) | Arquivo |
| Archive, Unarchive (the actions) | Arquivar; Desarquivar |
| Favorites, Favorite | Favoritos; favorito; Adicionar aos Favoritos, Remover dos Favoritos; Favoritar |
| Locked Folder | Pasta Bloqueada (capitalised as a name in a sentence: `na Pasta Bloqueada`) |
| PIN code | Código PIN; PIN |
| Trash (Linux) | Lixeira; Mover para a Lixeira; Esvaziar Lixeira |
| Recently Deleted (Apple) | Apagados (Photos' album, and Verso's page, on every platform) |
| Restore | Restaurar |
| Delete Permanently | Apagar Permanentemente (Delete Forever: `Apagar para Sempre`) |
| Upload | Enviar; envio; enviado |
| Back Up, Backup | Fazer Backup; backup; Fazer Backup Agora |
| Free Up Space | Liberar Espaço |
| Stack, Unstack, Remove from Stack | Pilha, Empilhar; Desempilhar; Remover da Pilha |
| Duplicates | Duplicados; duplicado |
| Smart Search | Busca Inteligente |
| Smart Album | Álbum Inteligente (plural `álbuns inteligentes`) |
| Context (Mac), What Photos Show (Linux) | Conteúdo; O que as Fotos Mostram |
| File Name | Nome do Arquivo |
| Description | Descrição |
| Text in Images, Text in Photos | Texto nas Fotos |
| Location | Localização; Ajustar Localização |
| Date and Time | Data e Hora; Ajustar Data e Hora |
| External Library | Biblioteca Externa |
| Server | Servidor (`endereço do servidor`) |
| API Key | Chave de API (plural `chaves de API`) |
| Sign In, Sign Out | Iniciar Sessão; Finalizar Sessão; `sessão iniciada`, `sessão finalizada` |
| Sign-in | Sessão; início de sessão |
| Account | Conta |
| Password | Senha |
| User | Usuário |
| Administration | Administração; administrador |
| Explore | Explorar |
| Utilities (Linux) | Ferramentas |

### The platforms' terms

| English | pt |
|---|---|
| Photos (the app) | Fotos (`o Fotos`, `no Fotos`) |
| Library, Collections, Albums | Biblioteca, Coleções, Álbuns |
| Hidden | Ocultos (`o álbum Ocultos`) |
| Media Types | Tipos de Mídia |
| Finder | o Finder (`Mostrar no Finder`) |
| Files (GNOME) | Arquivos (`Abrir em Arquivos`) |
| Files (iPhone, iPad) | Arquivos (`o app Arquivos`) |
| Menu bar | Barra de menus |
| Top bar | Barra superior |
| Sidebar | Barra lateral |
| Settings (the system's) | Configurações (GNOME); Ajustes (iPhone, iPad) |
| System Settings | Ajustes do Sistema |
| Settings, Preferences (Verso's) | Ajustes; the Linux window `Preferências` |
| Shortcuts | Atalhos |
| Keyboard Shortcuts | Atalhos de Teclado |
| Widget | Widget |
| Live Activity | Atividade ao Vivo |
| Home Screen, Lock Screen | Tela de Início; Tela Bloqueada |
| Top Shelf | Top Shelf |
| Keychain (Apple), keyring (GNOME) | Chaves; chaveiro |
| Notification | Notificação |
| App | App |
| App grid, dash | Grade de aplicativos; dash |
| Browser | Navegador |
| Web app | App web |
| Thumbnail | Miniatura |
| Preview | Pré-visualização |
| Original | Original |
| Cache | Cache |
| Mount, Unmount | Montar; Desmontar |

### The interface's verbs

| English | pt |
|---|---|
| Share | Compartilhar |
| Copy Link | Copiar Link |
| Copy Immich Link | Copiar Link do Immich |
| Open in Immich | Abrir no Immich |
| Show in {app} | Mostrar em {app} |
| Download | Baixar |
| Delete | Apagar |
| Remove | Remover |
| Remove from Album | Remover do Álbum |
| Add to Album | Adicionar ao Álbum |
| New Album | Novo Álbum |
| Select, Select All | Selecionar; Selecionar Tudo |
| Zoom In, Zoom Out | Ampliar; Reduzir |
| Edit | Editar |
| Rename | Renomear |
| Cancel | Cancelar |
| Done | OK |
| Undo | Desfazer |
| Open, Close | Abrir; Fechar |
| Quit {app} | Encerrar {app} (Linux's shortcuts list keeps GNOME's `Sair`) |
| Check for Updates | Verificar Atualizações |
| Turn On, Turn Off | Ativar; Desativar |
| Try Again | Tentar Novamente |
| Learn More | Saiba Mais |
