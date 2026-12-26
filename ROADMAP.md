# ROADMAP

The single home for what is not built: milestones, open questions, and ideas parked on purpose. There is no
TODO.md and there are no stray TODO comments. Every milestone ends with an end-to-end check on Erebus (AGENTS.md,
"Testing on Erebus"). A finished milestone keeps a short entry: what it delivered, and where SPEC.md and
ARCHITECTURE.md describe it.

## M0. Design and spikes

Done: the docs with their credits, and the spikes in the GNOME VM and on the lab's Immich server that settled
thumbnail seeding, range reads, change tracking, the v3.2.0 floor and the drive's names (ARCHITECTURE, "Thumbnails",
"The Immich API layer" and "Version policy"; SPEC, "Verso Drive").

## M1. Read-only mount

Done: the core (`immich-api`, `verso-core`), the Linux adapter and the command line: the tree with its names and
attributes, membership from Immich's timeline, the metadata store with freshness windows, the block content cache with
range reads, the user service, and CI's gate with the core's portability check (SPEC, "Verso Drive" and "Content";
ARCHITECTURE, "Freshness").

## M2. Thumbnails, sign-in and live changes

Done: thumbnail seeding with the search-crawl rule and the safety net; the block cache's read-ahead, eviction and
offline behaviour; browser and password sign-in, kept in the keyring; changes from the sync stream; and Dex beside the
lab server for sign-in tests (`lab/immich-server/oidc.sh`) (SPEC, "Thumbnails", "Content" and "Signing in and
credentials"; ARCHITECTURE, "Thumbnails" and "Freshness"). Left: Pocket ID (passkeys) beside Dex, for a sign-in
checked by hand; and Sign In with a Passkey on Immich v4 (ARCHITECTURE, "A passkey signs in on the server's own page")
checked end to end, on each platform, against an https lab server with a passkey of its own.

## M3. Uploads

Done: staging, upload on close, receipts, temporary names, duplicates and trashed duplicates, the errors programs see,
notifications, and folders copied into Upload with their albums, on Linux and the Mac, each through an adversarial
review (SPEC, "Uploads" and "Folders copied into Upload"; ARCHITECTURE, "Uploads" and "Folders copied into Upload").
Left to see:
- a Cancel in Files' progress popover, by hand
- what macOS does with a copied folder the extension deletes while it still holds a file it has not handed over (the
  pending set is read first to avoid it)

## M4. The GNOME app

Done, as Immich Mount's settings app: first run, sign-in by all three methods, the settings from the shared settings
table, status, About with the notice, and start at login. Its pages live on as Verso's Preferences (ARCHITECTURE, "One
layout for every settings window").

## M5. First release

Done, for Immich Mount: rpm and deb packages, Homebrew's cask and headless formula, the install matrix, README
screenshots, AppStream metadata, its download page, and a public repository whose history is one commit. Immich
Mount's releases, and the lab checks of them, go on in its own repository; Verso's are M9, step 6.

## M6. KDE edition

Done, for Immich Mount: a Kirigami app, and the drive in Dolphin with its previews and KWallet. KDE left this
repository with Immich Mount (M9); the drive's Plasma integration lives in Immich Mount's repository, for a native KDE
frontend to take ("Parked on purpose").

## M7. macOS edition

Done, for Immich Mount: Finder through Apple's File Provider on the same core, with live changes, sign-in and settings
as on Linux, uploads, and a notarized disk image that updates itself and installs with Homebrew (ARCHITECTURE, "Verso
Drive on the Mac"). Verso Drive on the Mac is the same extension (M8, "Verso on the Mac").

Open:
- **Apple silicon only** (decided by the maintainer on 2026-12-24: Intel Mac builds are deprecated and not
  supported, as in Vox Nubis): build the Mac app for `arm64` alone, without `x86_64-apple-darwin` in the bridge
  (`mac/build-rust.sh`), the archive and the disk image, and have the cask's macOS part depend on `arm64`. macOS 26
  is the last release for Intel Macs (Apple, WWDC 2025), so macOS 27 runs on Apple silicon only, and no one the
  maintainer knows uses an Intel Mac; meanwhile every Mac release builds the bridge a second time, for Intel. Easily
  added back, should an Intel user ask.
- **The Local Network prompt,** with a server on the LAN: macOS asks only before an app reaches a local address, so
  a server whose address is public never brings it.
- **How Finder shows a refused upload,** and **signing out with a file waiting in Upload** (removed with
  `preserveDirtyUserData`: where macOS keeps the file, and that Finder opens that folder).
- **Three points the milestone's review could not check without a Mac:** that a location the system paused after
  "server unreachable" resumes once the app reports the server back (`signalErrorResolved`); what macOS does with
  files waiting in Upload when `uploads.enabled` is turned off; and that a reimport after a settings change, which
  matches items by name, never keeps an old file's bytes under a name that moved to another Asset.
- **A new item format without a reimport** (ARCHITECTURE, "Verso Drive on the Mac", "Content"): the reimport leaves
  items unmatched until macOS runs a deferred import. Expiring the change anchor would have the system enumerate
  again without dropping its database; whether that refreshes the items it holds outside the working set is to be
  tried before the next format change.
- **Partial content** (`NSFileProviderPartialContentFetching`): a video that plays before it is fully downloaded,
  with the block cache back in use. Worth it once whole downloads are measured on a slow link.
- **What the poll cannot see** (a swap that keeps a month's count): on Linux the freshness windows catch it at the
  next visit, but the system revisits nothing it holds. Listing held folders again in the background, slowly?
- **A command line on macOS** (`status`, `doctor`), or none: the sandbox keeps the store and the credential out of
  reach of a plain program.

## M8. Verso

One app with a gallery, the drive and the tray, as Immich Gallery is on the Mac, on the same crates (ARCHITECTURE,
"Verso"). Built in this repository, public since 2026-11-24, and released on the one version line in three stages
(AGENTS.md, "Versioning"), which Homebrew's casks, Sparkle, TestFlight, the App Store and Verso's page take.

Built on Linux: the gallery's window with Immich Gallery's pages (ARCHITECTURE, "Verso's window"), and Verso's service
with the tray and the drive, off until switched on; named apart from Immich Mount so both can be installed, and taking
Immich Mount's account over on request (SPEC, "Signing in and credentials"). Not yet checked against a server:
resolving duplicates (which needs the lab server built with machine learning, `up.sh --ml`), stacking similar photos,
the import panel, Change Password and the profile picture.

1. **On a real GNOME desktop** (`lab/gnome-vm/`), still to see: Open With's chooser (the lab session starts no
   `xdg-desktop-portal` by itself; the `lab-desktop-vm` skill starts it by hand), a sign-in by single sign-on (the
   `app.immich` redirect, which Verso and Immich Mount's app both claim), drops from Files, and how the grid scrolls
   through a large library.
2. **Check `edited=true` on thumbnails against Immich v3.2.0,** the floor, on the lab's v3.2.0 server: the spec check
   (`tests/contract_spec.rs`) holds the endpoints and their permissions, not their parameters. What Linux lacks of
   the Mac's is in "Linux, to match the Mac".
3. **A native KDE frontend,** parked (below).
4. **AppStream's data** (the metainfo file the rpm, the deb and the Flatpak would carry, for software centres) is not
   written. The packages themselves are built: the tarball, the AppImage, the rpm, the deb and the test Flatpak, each
   by `ci/release.sh build` (ARCHITECTURE, "The rpm and the deb", "Verso as a Flatpak").
5. **`verso-releases`,** the private, archived repository that carried the evaluation builds before the launch, is to
   be deleted after 25 May 2027. Verso went public on 2026-11-24, MIT and free on every platform (README, "License";
   the earlier history in git bundles in `~/developer/Backups/verso/` and the private `jakobhviid/verso-history`).

### Verso on the Mac

Verso on the Mac starts from the maintainer's fork of [Immich Gallery](https://github.com/IGOLz/ImmichGallery),
Alessandro Craciun's native Mac client for Immich (MIT), and is adapted to this repository's way, not the other way
round. Alessandro gets the credit: CREDITS.md and the README's credits link to his repository and say the Mac edition
is built from his app, and its MIT notice stays in THIRD-PARTY-NOTICES.md, which names the Mac edition beside
`verso-desktop`.

**Where it starts:** the fork's `integration` branch (`jakobhviid/ImmichGallery`, checked out at `../ImmichGallery`),
upstream's main with the maintainer's pull requests merged in, taken at `50bb4c3` (CREDITS.md records it).

**The first version** is built (ARCHITECTURE, "Verso on the Mac"):
1. **Copied** into `mac/Verso/`: the app and its widget, with Immich Gallery's offline checks (`check.py`), and Verso
   Drive in place of its Finder extension.
2. **Immich through our Rust crates:** the views' endpoint calls go through the core's client (`check-core.sh` checks
   each), and what the views need and the crates lack is added to the crates, so Linux has it too. Next, checked on
   the Mac:
   - finding the server and browser sign-in through the core's sign-in, as Immich Mount's Mac app does (a password
     sign-in and signing out go through it): first settle whether the core reads `/.well-known/immich` and tries
     `http://` after `https://` for an address typed without a scheme, as the Mac's discovery does and the core's
     does not, and check browser sign-in through the lab's Dex from the Mac
   - uploads and downloads through the core's upload and download calls, as Verso Drive's uploads go
   - pictures through the core, once it keeps a cache for them on the Mac
3. **Immich 3.2 and newer only,** as on Linux. What tells 3.2 from 3.3 (people filtered on the server) stays while 3.2
   is supported.
4. **No trace of the old name** but the credit. The About panel carries the credits, the AI disclosure and the
   non-affiliation notice.
5. **Updates from Verso's own feed,** never Immich Gallery's: Sparkle with Verso's own key (ARCHITECTURE, "Verso on
   the Mac", "Updates with Sparkle, from Verso's own feed").
6. **Verso's identifiers:** `dev.hviid.Verso` and `dev.hviid.Verso.Dev`, each with `.FileProvider` and `.Widget`,
   and an App Group of its own, with their App IDs, App Groups and Developer ID profiles in the developer account
   (`mac/apple.sh`). Verso Dev is built signed with automatic signing.
7. **Verso's icons,** drawn by `mac/Verso/make-icons.py` (DESIGN.md, "The icon family") and approved by the
   maintainer; the Icon Composer documents' glass, tinted and clear appearances are unseen.

**Immich Gallery's design notes** (`docs/` in the fork at `50bb4c3`), which no code here cites: what ARCHITECTURE.md
and SPEC.md lack of them, the widgets' feed of photos above all, goes in when that code next changes.

**What the Mac takes from the iPhone:** the iPhone app, built after the Mac's, found how to make a grid, a pinch, Live
Photos and sharing feel native, and the Mac follows it where that applies; backing up, Free Up Space and the iPhone's
video bar stay the iPhone's (the Mac's floating video controls are its own native look). In order:
1. **The photo grid on AppKit's collection view** (`NSCollectionView` with a layout of Verso's own): built
   (ARCHITECTURE, "The photo grid on the Mac"). Left: photos taken out sliding into their new places.
2. **The pinch as the iPhone's,** on that grid: built (ARCHITECTURE, "Pinching between sizes").
3. **Live Photos as the iPhone's:** built (ARCHITECTURE, "Verso on the Mac", "Live Photos move as the iPhone's").
4. **Share opens the system's picker at once:** built (ARCHITECTURE, "Verso on the Mac", "Share opens the system's
   share picker at once"; SPEC, "Sharing from the Mac").
5. **Card pages pinch and keep their place:** built (ARCHITECTURE, "Verso on the Mac", "A pinch goes through the card
   sizes"). Left: the iPhone's motion, the cards zooming as one grid with the fingers, once the cards are on the photo
   grid's collection view (steps 1 and 2).
6. **Notifications:** Clear All in a section of more than one, and the bell orange while one needs a look, built
   (ARCHITECTURE, "Verso on the Mac", "An import shows at the foot of the sidebar"). Left, with the maintainer at the
   Mac: the orange bell in the light and dark sidebars, and Clear All of the server's notifications on a server that
   has several.
7. **The date scroller ticks** on a Force Touch trackpad at each month a drag crosses: built (ARCHITECTURE, "The date
   scroller"). Left, with the maintainer at the Mac: feeling it on the trackpad, months apart and close together.
8. **The details under a photo settle at two stops,** the photo alone or the details at rest, once measured against
   Photos on the Mac; the maintainer finds the plain scroll fine, so it comes last.

**Next, with the maintainer at the Mac:** the library and the viewer as they look, the widget, the icons as macOS
draws them, and the pages built after Linux's designs (ARCHITECTURE, "Verso on the Mac", "Pages after Linux's
designs"), which build and pass the checks but nobody has looked at yet: a link's page and the photo picker, the Share
sheet and the sharing icon, memory cards, the banner when the server cannot be reached, album covers and cards with −
and +, cities with their names, people as rounded squares, Shared Links as cards, and Search's people. On each, that a
small button on a card (an album's sharing chip, a memory's bookmark) takes its own click. The map under the toolbar
and the sidebar (ARCHITECTURE, "Verso on the Mac", "The map goes under the toolbar"): its top's blur beside the other
pages', in the light and dark appearances, MapKit's controls and Legal label, and the map fitted to the photos as it
first shows.

**Face boxes on an edited photo:** none show (`PhotoFaces.swift`), as on Linux: Immich measures faces on the unedited
photo, and the viewer shows the edited one. Showing them needs each box carried through the photo's edits (its crop,
turns and mirrors).

**Verso Drive** is Immich Mount's drive, as on Linux (ARCHITECTURE, "Verso on the Mac"): built, switched on from the
app, its location added with the gallery's account. Next:
- the location as Finder shows it (its root and sections are served): browsing into the folders, opening,
  thumbnails, uploads (Immich Mount's Finder check, `lab/mac/check.sh` in its repository, shows what to check)
- the question about folders copied into Upload, as Immich Mount's app has it (its SPEC.md, "In Finder"), and the
  notice of what came of a copy's albums: the bridge has both (`folder_questions`, `answer_folder_question`,
  `take_folder_notices`), and the app calls neither (SPEC, "In Finder"); and Show in Which App? as a list once there
  are more than six apps, as Immich Mount's
- unmounting that only unmounts, as on Linux: the location disconnected (`NSFileProviderManager.disconnect`) with the
  switch left on
- starting at login while signed in and the drive is on, as Verso's service does on Linux, so changes keep reaching
  Finder
- **Settings as a sidebar,** as the Mac's System Settings and Verso's Preferences on Linux have it, with its icons at
  the side: easier to navigate, to group into categories and to hide pages in. (Immich Mount's Settings on the Mac
  switch their panes from the toolbar.) Its look is the maintainer's to settle. Verso Drive's switch then shows two more
  entries, its Status and its settings, as Verso's Preferences do on Linux

**Building and releasing:** on the Mac (`mac/release.sh`, signed with Developer ID and notarized), or by the release
workflow's Mac job, the backup; never on the Linux workstation, which cannot. Built: the disk image and
its update file put on the tag's release (`ci/release.sh mac`, which writes the macOS section of the notes), its title
naming macOS, and the tap's `verso` cask with a part and a version per system, which Homebrew's audit takes. Left
(ARCHITECTURE, "Verso's releases"):
- a release's notes split by platform, as the Mac's section is (`ci/release-notes.sh --platform`): the main notes
  take every platform's commits

**The Mac App Store,** a third way to the Mac beside the disk image and Homebrew, which stay. The app is ready for it
in what matters: sandboxed in every build, the disk image's included, its extensions (Verso Drive's File Provider, the
widget) and everything else it uses allowed in the store, its App Group named with the team's prefix, as the store
wants, and its category named (Photography). Verso Drive goes in with it: a File Provider extension is what the
iPhone's Verso already ships through the App Store, and what store apps such as OneDrive use on the Mac, unlike
Linux's drive, which the Flatpak leaves out (ARCHITECTURE.md, "What the Flatpak leaves out"). It shares the iPhone's
bundle identifier, so it is the same App Store record, "Verso for Immich", with macOS added as a platform (a universal
purchase): one listing, and TestFlight for macOS as its testing stages (the `release` skill's channels). To do:
1. **First, a spike:** the store's target built, archived and put through App Store validation without uploading, so
   whatever besides Sparkle the store refuses shows before any of the rest is built.
2. **A store build without Sparkle:** a second app target from the same sources (an XcodeGen target template) that
   links no Sparkle and turns `Updates.swift` into a stub by a compile condition, so neither the updater nor **Check
   for Updates…** is in it, with entitlements without the sandbox's temporary exception Sparkle's installer needs
   (the `-spks` and `-spki` mach-lookup names). Hiding the updater is not enough: Sparkle's own helper services in
   its framework fail the store's validation. The disk image keeps Sparkle.
3. **Signing for the store:** the Apple Distribution certificate the iPhone's uploads use serves the Mac too; new are
   a Mac Installer Distribution certificate and Mac App Store profiles for the app, Verso Drive's extension and the
   widget, made in the developer account or through App Store Connect's API with the key the Mac has, and macOS added
   to the record as a platform in App Store Connect (the maintainer's).
4. **Building and sending:** a store path in `mac/apple.sh` (`--mac-store`: archive, export for the App Store, upload
   the package), after `ios/release.sh`, and macOS in `ios/appstore.py`: the listing's Mac screenshots (16:10, up to
   2880 × 1800, from the test VM through Verso's MCP server), TestFlight's What to Test, and review.
5. **The review's notes:** the demo server to sign in with, as the iPhone's; that Verso Drive waits for Enable in
   Finder; that the AI agents' server is off by default, a local socket only. Its questions follow the iPhone's review
   (the name, signing in through the person's own server).
6. **Both on one Mac:** the store's build and the disk image are the same app, so switching keeps the sign-in and the
   settings; the store's replaces the other in Applications, and never runs Sparkle.
7. **Into the release matrix:** the Mac App Store becomes a row of the `release` skill's channels, with what it takes
   at each stage (TestFlight for macOS internal, then external, then App Review), the checks before each and the
   commands, and AGENTS.md's rules name it, as Android's channels will be when Android comes.

**The menu bar item and the top bar icon,** on every desktop alike, the Mac and Linux, Verso Drive's and there only
while the drive is on (ARCHITECTURE.md, "The service runs while Verso Drive is on"):
1. **What the uploads are doing, on the menu's first line:** "Uploading 4 photos", "2 files waiting", "Up to date",
   whether what was copied in has reached Immich, the question a drive's icon is there to answer. The service and the
   extension know it already: the staging area's files in flight on Linux (`Uploads` on D-Bus), the system's pending
   set on the Mac (`filesWaitingInUpload`).
2. **The icon's activity and attention states:** uploading, and something waiting on the person (an upload that
   failed, files waiting in Upload), beside signed out, out of reach and unmounted; drawn in the icon family
   (DESIGN.md, "The icon family"), symbolic and in colour, for Linux and the Mac.

## M9. The repository becomes Verso's alone

Immich Mount lives on in its own repository and has left this one, and nothing here keeps its name. KDE left with it:
without a maintainer who uses KDE every day, it is not kept.

**Sorted by where it runs: shared, then Linux, then the Mac, then iOS.** One rule decides: what more than one
platform uses goes in `shared/`, what one platform alone uses goes in its folder. `shared/` over `libraries/`, as the
maintainer asked and Kotlin Multiplatform lays its projects out (`shared/` beside an app per platform): it answers the
same question its neighbours do (where it runs), where "libraries" says what kind of code it is, and Linux holds
libraries too. What is in it is named by what it does, never "common" or "utils", so it does not become a drawer.

```
shared/             used by more than one platform
  immich-api/       the Immich client and models
  verso-core/       the portable core: the library as a model, naming, membership, the store, uploads, links, the
                    sign-in flow, the settings table, the product's names
  verso-bridge/     the uniffi bridge Swift calls on the Mac; the Swift it generates is built, not kept
linux/
  verso/            the GTK window, with Verso Drive's settings pages
  verso-desktop/    what the window does, without a toolkit: sign-in, the drive's switch, the library's sections,
                    the grid's layout, imports, notifications
  verso-linux/      FUSE, the keyring, D-Bus, thumbnails, the tray: what the service and the window share on Linux
  verso-service/    the drive's daemon, the tray and the command line
  files-extension/  the Files extension (Nautilus)
  packaging/        the tarball, the AppImage, the rpm and the deb, the Flatpak, the desktop entry, the service
                    unit, the icons
mac/                Verso/ (the Xcode project: the app, the widget, the checks), FileProvider/ (Verso Drive's
                    extension), Shared/, build-rust.sh (the bridge for Xcode)
ios/                the iPhone and iPad app (M10) and the Apple TV's (TV/, TVTopShelf/)
lab/                the GNOME and Bazzite VMs, the Immich server, the packaging matrix, the macOS test VM, the Mac's
                    helpers
```

Translations stay in `po/` at the root, where gettext's tools look, and serve every platform.

**Two crates where the first sketch had one:** `verso-linux` stays free of GTK, so the service never links it; the
drive's settings pages, which are GTK, live in the window (`verso`), and what the window does without a toolkit is
`verso-desktop`, from Immich Mount's desktop crate and the gallery's together. Later, an area at a time (step 8): the
library as files leaves `verso-core` for a `verso-drive`, and what is portable in `verso-desktop` moves into
`verso-core`. Whether the Swift the Mac and iOS share gets a folder of its own is open (M10, "VersoKit").

**What still names Immich Mount,** on purpose: the credit to Kartax's app (Verso's drive comes from Immich Mount),
Immich Crosslink, the protocol between apps, and the takeover of Immich Mount's account.

**The order:** steps 1 to 5 are done: the work under way committed, Immich Mount's apps, KDE and their packaging
removed, the tree moved and renamed, the names inside the code made Verso's, and the docs Verso's alone. The principles
stand as written, KDE's among them, for the native KDE frontend that may come ("Parked on purpose").
6. **Releases:** built (AGENTS.md, "Versioning"; ARCHITECTURE, "Verso's releases"; the `release` skill). Left: Verso's
   release check, built after Immich Mount's (`lab/check/` and `lab/mac/check.sh` in its repository); `beta` and
   `stable` run the packaging matrix and the disk image's smoke test meanwhile.
7. **Verso's page** at `jakob.hviid.phd/verso/`: built (`site/`; DESIGN.md, "The website"), served from this
   repository's GitHub Pages and rebuilt by `ci/release.sh publish`. Left: its place at the top of
   `jakob.hviid.phd/software`.
8. **The Swift twins into the core,** an area at a time: what the Mac does in Swift and Linux in Rust moves into
   `verso-core`, the Mac and the iPhone call it through the bridge (`arrangements`, or a module of the area's own, as
   the date scroller's `rail`), and the Swift twin goes (ARCHITECTURE.md, "Verso on the Mac", "What the gallery
   arranges comes from the core"). Each area keeps its behaviour, the Swift checks' cases in the core's and the
   bridge's tests.
   - Done: the Library's Years and Months (`verso_core::overview`), the map's clusters (`verso_core::map`),
     duplicates' order and shared links' filter (`verso_core::duplicates`, `verso_core::shared_links`), people's
     filter (`verso_core::people`), Places' groups and order (`verso_core::places`), the albums' view settings and
     collapsed groups (`verso_core::albums`), a photo page's view options and the timeline's query they make
     (`verso_core::grid_options`), the date scroller (`verso_core::rail`; ARCHITECTURE.md, "The date scroller"), the
     sidebar's layout, kept in each platform's form (`verso_core::sidebar`), the recent searches and Verso's own
     notifications, kept the same way (`verso_core::recent_searches`, `verso_core::notifications`), and how far an
     album or a link reaches (`verso_core::sharing`). Left: the Mac's rail and Linux's scrubber, tried by hand.
   - Next, in this order, the easiest and most shared first (the Swift files in `mac/Verso/Verso/App/`):
     1. Imports: `UploadQueue.swift` and `uploads.rs`, the largest, around each platform's file access.
     2. The Immich client's calls: the typed calls (ARCHITECTURE.md, "Typed calls") bring immich-api's models, and
        the Swift models and `ImmichClient` go as the views take the bridge's records.

## M10. Verso on iOS

Built: Verso on the iPhone and the iPad, in Liquid Glass, on the same crates and Swift as the Mac, with Verso Drive in
the Files app, Verso in Messages, backing up and Free Up Space, through TestFlight and the App Store on the one version
line (ARCHITECTURE, "Verso on the iPhone", "Verso on the iPad", "Backing the iPhone up"; SPEC, "On the iPad"). Left:
- **A share extension:** Verso in every share sheet, to the library or an album.
- **The walkthrough video** (below).
- **What only a real device shows** (below, and "The smaller gaps on the iPhone").

**What only a real iPad shows** (ARCHITECTURE, "Verso on the iPad"): Esc and ⌘⌫ from a hardware keyboard (the
Simulator's test keys never reach an app) and the list ⌘ held shows; a drag out into Files, Mail and Notes, and a drop
from Photos and Files, a Live Photo among them; a trackpad's pointer over the cards and rows; Stage Manager's small
windows and two windows side by side; and whether the navigation bar's buttons always stand in the tab bar's row, as
Photos' do, where the Simulator sometimes gives them a row of their own under it. A selection dragged out as one is
not built.

**VersoKit, open:** the Swift the Mac's app and iOS's share (the API layer, the core's wrapper, the drive's account,
the models in `App/` that import Foundation alone) is compiled into each Apple app where it is in `mac/` (ARCHITECTURE,
"Verso on the iPhone", "How it is built"), and both apps build so. Whether it moves to `shared/VersoKit` in one commit
(the paths in the projects, `check.py` and `check-core.sh` with it), as M9's layout planned, or stays where it is, is
to decide; the widgets' and the intents' code would join it once iOS has widgets.

### Backing the iPhone up, and Free Up Space

**Backing up is built** (ARCHITECTURE, "Backing the iPhone up"; SPEC, "Backing the iPhone up"), and so are hidden
photos, into Immich's Locked Folder while Hidden Photos is on. What is left:
- **Hidden photos on a real iPhone:** the hidden album with Use Face ID off, a hidden Live Photo, the review's PIN and
  Face ID, and an account without a PIN.
- **What only a real iPhone shows:** uploads going on while Verso is suspended and after it is killed; Back Up Now's
  progress and its Stop; runs on its own overnight, with and without Only While Charging; originals only in iCloud, and
  a download that fails; a library of thousands (the listing's time, the store's size, the tally while it checks);
  cellular and Low Data Mode; Live Photos, edits, bursts and RAW+JPEG, with their stacks and pairing in Immich; Quick
  Start to a new iPhone; a full server, a revoked key, an emptied trash, and a server restored from an older backup;
  coming to the foreground after a real suspension; a wake-up for the session's answers topping the uploads up while
  Verso is suspended, so backing up goes on past the first batch; an outage's pause with a server at home and the phone
  away, ending as it comes home; the Live Activity on the Lock Screen and in the Dynamic Island, kept up to date while
  Verso is suspended and taking over after the system's ended; Ready to back up's Start Backup from a locked phone; the
  first run's check four files at a time on an Optimize Storage library. An edited photo arrives as two tiles until its
  stack is made.
- **Immich's own app's iCloud identifiers** are read and written for photos never edited (ARCHITECTURE, "Known by
  Immich's own app's iCloud identifiers"). Edited photos would need the time of the edit, which that app reads through
  a key of PhotoKit's that is not public; a Live Photo's video carries none. Whether it pays on a real library (Verso
  Dev counts the fingerprints so known) is to see on a device.

**Free Up Space is built** (ARCHITECTURE, "Free Up Space"; SPEC, "Free Up Space"). What only a real iPhone shows:
- what Don't Allow on iOS's delete question returns (PhotoKit's user cancelled, taken as no with nothing changed, in the
  Simulator);
- the delete of 48 MP ProRAW photos, in a request of its own with 90 seconds;
- the check of a fingerprint borrowed from Immich, which reads the photo, from iCloud where it is only there;
- the warning when a freed photo leaves Immich within its 30 days;
- the card for a phone short of space, on a phone that is.

**The system's own uploads.** iOS 26.1 has PhotoKit's background upload extension
(`PHBackgroundResourceUploadExtension`): the system schedules the uploads, fetches iCloud originals itself and resumes
them. Immich takes raw request bodies through its resumable uploads from v4 (`/uploads`, Alpha), and Apple has a
reported bug where the extension never runs while iCloud Photos is on. Verso's transport sits behind a protocol, so
the extension takes over once both are settled and it is shown to cover every case backing up handles (ARCHITECTURE,
"Backing the iPhone up"): the Live Photo's order, stacks, the metadata set after an upload, and the checks.

**To check:** an upload into the Locked Folder with a session token not unlocked (an API key's needs none).

### The walkthrough video

Once the iPhone app is near done: one long screen recording of the release build (Verso, not Verso Dev) against the
lab's showcase server and its free photos (backing up is never offered on Immich's demo), for Reddit and to show
Immich's team everything worth taking, which the README invites them to (README, "License"). It walks the main
features in order: backing up switched on from the Library's card, the first run's check and Start, its Live Activity
in the Dynamic Island and on the Lock Screen, the Library's line while it syncs and the Backup page it opens, Free Up
Space; Verso Drive in the Files app; the Library and its zoom levels; albums as cards and an album's page; moving
through photos in the viewer, and the details; memories, people, places, Collections and Search. Recorded on the
Mac's iPhone Simulator, with the Lock Screen and Files shown as iOS draws them, and left in the Mac's home folder.

### Verso in the system's places

Every idea below is a possible choice, none chosen yet:
- **Widgets:** today's memory, opening its story, for the Home Screen and StandBy; an album or a person, chosen in the
  widget's settings, its photos in turn; backing up, the lens in its ring with what is left ("34 to go", "Backed Up",
  "2.1 GB to Free"), small and on the Lock Screen, opening the Backup page.
- **Shortcuts** (App Intents, the Mac's where it has them): Back Up Now and how backing up stands; Find Photos, by text,
  person, place or date, giving photos or files; Upload to Immich, of what a shortcut is given, into an album if asked;
  Add to Album; Share Link, giving its URL; Open an album, a person, a memory or Search; and App Shortcuts, so Siri and
  Spotlight offer "Show my memories in Verso".
- **Control Center and the Lock Screen:** Back Up Now with the run's state, Pause Backing Up for an hour, Open Search,
  Open Memories; through them, the Action button too.
- **Spotlight:** the albums and people indexed, found from the Home Screen's search.

### The smaller gaps on the iPhone

- Selecting by holding a photo and dragging, as Photos does, in a way that leaves the grid's scrolling alone (the
  gesture tried took every touch from it).
- Verso in Messages: Recents and Favorites read only the newest month as the picker opens. The grid asks for more each
  time its count of photos changes (`PickerGrid`'s `.task(id: feed.photos.count)`), and the feed adds a month at a
  time, so the first month's photos restart the task while its read still runs, and the new one finds it loading and
  stops; a page added at once would load on. On This iPhone, the phone's own newest photos from PhotoKit with those on
  their way to Immich, and videos; and what only a real iPhone shows: its memory, sending, large originals, a server
  on the local network, and the icon.
- Share on an iPhone: Messages, Mail and AirDrop, a large video on a slow network (the sheet shows no progress while an
  original downloads), Save Image, and the phone's own photos.
- Save to Photos for a Live Photo and a video, and the phone's own tiles' menu.
- The viewer on a phone: Live Photos, the Locked Folder and light mode.
- A viewer walk on the lab server; Verso Drive's settings; editing an external library's paths; saving an edit
  checked against the lab server.
- A server with a certificate of its own (ARCHITECTURE.md, "A certificate of the server's own") on a real iPhone and in
  the signed Mac app: backing up in the background to it, Verso in Messages and Verso Drive (Files, Finder) with it,
  AirPlay of its videos, and the Mac's sheet, banner and Forget… in Settings.
- Verso Drive switched off: the Files app still lists an empty location named after the app, as iOS keeps an
  extension's own default location while its app has none (SPEC, "In the Files app"; ARCHITECTURE, "Verso Drive on
  the iPhone and the iPad"). Whether it can go.

## Parity

Each app of a group keeps up with the others of its group (PRINCIPLES.md, 14): mobile (the iPhone and the iPad, one
app), the living room (the Apple TV), the desktop (the Mac and Linux). The table is the state of each feature; a gap
that is not on purpose is a line under it, and goes when it is closed. ✓ built; partial, with what is missing;
none, not there; *by design*, with the reason, where a group goes without it for good.

| Feature | iPhone, iPad | Apple TV | Mac | Linux |
|---|---|---|---|---|
| Timeline (years, months, all) | ✓ | ✓ | ✓ | ✓ |
| Date scroller, viewer's zoom | ✓ | *by design: the remote has no drag or pinch* | ✓ | ✓ |
| Live Photos, videos | ✓ | ✓ | ✓ | ✓ (the AppImage plays no H.264 or H.265) |
| A photo's details | ✓ | partial: place and date | ✓ | ✓ |
| Memories, as stories | ✓ | ✓ | as a gallery, *by design* (ARCHITECTURE.md) | ✓ |
| Albums, People, Places (by country, then cities) | ✓ | ✓, to look at | ✓ | ✓ (no sort by last visit) |
| Changing anything (albums, people, edits, tags, favourites, the trash) | ✓ | partial: Manage Photos (favourite, add to an album, archive, the Locked Folder, delete), once the iPhone allows it | ✓ | ✓ |
| Sharing (with people, links, comments and likes) | ✓ | *by design* | ✓ | ✓ |
| Map | ✓ | none | ✓ | ✓ |
| Search: smart, filters, text in photos and names | ✓ | smart, with quick chips | ✓ | ✓ |
| Smart albums, kept by Verso (in iCloud on the Apple devices) | ✓, off until switched on | none | ✓, off until switched on | ✓, off until switched on |
| Favorites, Archive | ✓ | ✓, to look at | ✓ | ✓ |
| Trash | ✓ | *by design* | ✓ | ✓ |
| Locked Folder | ✓ | from the iPhone, each time | ✓ | ✓ |
| The Locked Folder opened by a face or a finger | ✓ (Face ID) | ✓ (the iPhone's Face ID) | ✓ (Touch ID) | none yet: the PIN is typed each time |
| Folders, Duplicates | ✓ | none | ✓ | ✓ |
| Tags | partial: no editing or deleting a tag | *by design* | ✓ | ✓ |
| Partners | partial: no adding or removing one | follows Immich's setting | ✓ | ✓ |
| Stacks, and Find Similar Photos | stacks; Similar not shown | none | ✓ | ✓ |
| Assign Location | none | none | ✓ | ✓ |
| Import | ✓ (a share extension to come) | *by design* | ✓ | ✓ |
| Backing up, Free Up Space | ✓ | *by design* | *by design: the phone takes the photos* | *by design: the phone takes the photos* |
| Verso Drive | ✓ (Files) | *by design: tvOS has no Files* | ✓ | ✓ |
| Share, Copy, Save to Photos | ✓ | *by design* | ✓ | partial: no system share picker |
| Notifications | ✓ | none | ✓ | ✓ |
| Administration | ✓ | *by design* | ✓ | partial: users only shown, links to Immich |
| App icon choice | ✓ | partial: Night waits (above, "Verso on the Apple TV") | ✓ | ✓ |
| Widgets, Shortcuts, Control Center | partial: backing up's Live Activity | the Top Shelf | ✓ (eight widgets, three actions) | none |
| Menu bar or top bar icon | *by design: iOS has neither* | none | ✓ | ✓ |
| Immich Crosslink | *by design: iOS cannot target an app* | none | ✓ | ✓ |
| Sign-in | ✓ (OIDC, password, API key, the demo) | from the iPhone | ✓ | ✓ |
| Updates | the App Store, TestFlight | the App Store, TestFlight | Sparkle | the rpm and the deb tell; Homebrew's and the AppImage update themselves; the test Flatpak is installed again by hand |
| Translations | ✓ (English and nine others) | ✓ | ✓ | ✓ |

The gaps within a group, not on purpose:
- **Mobile:** tag editing, adding a partner, Find Similar Photos and Assign Location, which the desktop has; the share
  extension and Home Screen widgets (above, "Verso in the system's places").
- **Desktop, Linux behind the Mac:** widgets and Shortcuts, Administration's editors, a system share picker, Places'
  sort by last visit and window tabs ("Linux, to match the Mac").
- **Desktop, the Mac behind Linux:** Verso Drive's unmount without switching it off and its
  start at login ("Verso on the Mac").

## The library as Photos or as Immich, and the welcome

Built, from issue #26: a photo grid's Month Headings and Newest at the Bottom or at the Top on every platform, with
Photos' defaults, and the welcome that shows them and the features people would not otherwise find (SPEC.md, "The
welcome"; ARCHITECTURE.md, "The welcome, and the library as Photos or as Immich").

## Translations

Built: every text a person sees, on every platform, goes through translation with a comment for whoever translates
it, and Verso is in English and nine other languages, each translated by a model from the English, its comments,
the glossary and the language's style guide, and checked by a second (ARCHITECTURE.md, "Translations";
`po/style/`). Each app has a Language setting. Left:
1. **Speakers' reading.** Each translation stays marked as made by a model until someone who speaks it has read it:
   the maintainer reads Danish; German was offered in #19, Dutch is the reporter's of #24, #28 and #29. Each style
   guide lists its open questions.
2. **On real devices, in the beta:** that Set Up Apple TV's question and its answer show translated on an Apple TV
   and an iPhone (InfoPlist.strings' `verso-tv-setup-UsageDescription`, DeviceDiscoveryUI's key; the Simulator has no
   devices to pair); and that Verso Settings' Language row on an iPhone opens Verso's own page in Settings, as
   `openSettingsURLString` promises (the iOS 27.2 Simulator opens Settings' first page).
3. **Linux's decimal mark,** parked: Linux writes a size's or a count's decimals with a point in every language
   ("351.8 MB", where Danish writes "351,8 MB"), in the middle of translated sentences, and the comma is not worth
   much work there. Units stay as they are (MB in every language), and the Apple apps use the system's formatters.
4. **AppStream's data** carries its translations once it is written (M8, step 5).

Staying English on purpose: the command line and the MCP server's answers (a contract), logs, Verso Drive's folder
names (SPEC.md, "Names"), the server's own messages, TestFlight's notes and the release notes. The App Store listing
and Verso's page in other languages come after, if at all; their screenshots stay English. Android, when it comes,
takes its tables from `po/` the same way. Flatpak impact: none; the catalogs travel in the app's own
`share/locale`.

## Next, in order

Agreed with the maintainer; each item's detail is where it points.
1. Releases: build once, publish the same files (below, "A release in one command"), first: approved by the
   maintainer on 2026-12-25 for Vox Nubis, Verso and Cera.
2. The Swift twins into the Rust core (M9, step 8), an area at a time.
3. The iPad on a real iPad (M10, "What only a real iPad shows").
4. Verso's page in its place at the top of `jakob.hviid.phd/software` (M9, step 7).
5. Verso in the system's places, and the smaller gaps on the iPhone (M10).
6. The walkthrough video (M10).
7. Smart albums' and folder covers' iCloud (ARCHITECTURE.md, "Smart albums" and "The server's folders"): a smart album
   made and a folder's cover chosen on the Mac seen on an iPhone of the same iCloud account, with TestFlight's builds
   (Verso Dev keeps them on the device).
8. The iPhone's and the iPad's grid levels as Photos': their feel judged on a real iPhone (below).
9. **Smaller debug builds** (approved by the maintainer on 2026-12-26, for Vox Nubis, Verso and Cera), right after a
   release, as it costs one cold dev rebuild: in `Cargo.toml`, `[profile.dev.package."*"] debug = "line-tables-only"`.
   Dependencies keep file and line for backtraces; in Vox Nubis it cut test binaries by 58%. Kairos's hourly
   `cargo-target-gc` (stacks, `hosts/maintenance/cargo-target-gc/`) already prunes stale build copies in `target/`,
   keeping what builds use and the newest of `target/release-cache/*`; its first run freed 113 GB here.

## A release in one command

Done: each stage one command, `ci/release.sh internal`, `beta` and `stable`, the packaging checked before a tag
(AGENTS.md, "Versioning"; the `release` skill).

**Approved, to build: build once, publish the same files to beta or stable** (the maintainer, 2026-12-25, for Vox
Nubis, Verso and Cera; built and proved first in Vox Nubis, whose 2.0.0 went out this way on 2026-12-25). The worked
example is `~/developer/Private/vox-nubis`: `ci/release.sh` (`build`, `builds`, `publish BUILD beta|stable`, `vm`),
ARCHITECTURE.md "Releases", AGENTS.md "Versioning", its `release` skill, `ci/cask.py`, `mac/release-profile.py` and
`docs/releases/`. The pattern:
- **A build is made once,** locally, from a clean worktree of a commit: Linux's packages here, the Mac's signed and
  notarized disk image on the Mac, in parallel (Vox Nubis: under 10 minutes, against 27 on GitHub). It lands in
  `target/builds/<version>-<build>/` with a manifest (commit, version, build number) and every file's sha256. Most
  builds are never published; they are what the lab and the test VMs run.
- **Publishing puts one build's files, byte for byte,** on beta and later on stable, with `gh`: nothing is built for a
  channel, so stable is exactly what beta tested. Sparkle's signature is made at publishing, from the build's update
  file.
- **A version and a build number, nothing else:** "2.0.0 (build 202612252007)" in About, `--version`, Sparkle's window
  and the files' names. No "beta.N", no channel in the app. The build number is the build's UTC time to the minute.
  A beta is tag `vX.Y.Z-build.<build>` as a pre-release; stable is tag `vX.Y.Z` on the same commit, the same files,
  marked Latest. Casks carry `version "X.Y.Z,BUILD"`; the appcast has the build as `sparkle:version` and the version as
  `shortVersionString`, with the beta channel on beta items only.
- **A stable release's notes** are the story the maintainer approved, committed as `docs/releases/X.Y.Z.md` on develop
  before publishing; a beta's come from the commit subjects. The build's commit must be on `origin/develop`.
- **The page and the feed** are pushed to a `gh-pages` branch by the publish (GitHub Pages from that branch, builds on
  each push); no Pages workflow.
- **GitHub keeps `ci.yml` alone** (pull requests from others, the weekly contract run); the release and Pages workflows
  and CI's `macos` job go once a real beta and stable have gone out through the script.
- **On an update,** a running app restarts as the new version in the same mode (window or background), after a call
  or upload in progress where there is one; one that was not running is not started (the casks' `uninstall quit:` and
  the Linux restart step; Sparkle's install on quit).
- **Provisioning profiles** are copied into `~/Library/Developer/Xcode/UserData/Provisioning Profiles` on the Mac and
  named by UUID (`mac/release-profile.py fetch`), never installed by opening them.
- No Linux aarch64 builds unless a need shows.

For Verso this replaces the stage-per-command flow above (internal, beta, stable each building), keeps TestFlight and
the App Store as channels of their own for the iPhone, iPad and Apple TV, and drops what was left of it: the contract
tests skipped where `immich-api` has not changed, and the matrix started per package as its lane finishes, both
replaced by a build that is checked once and then published as it is.

## The iPhone's and the iPad's grid levels, as Photos'

Built, from issue #28: Photos' levels on iOS 27 one a pinch, light tiles and month and year labels at the dense
levels, and a pinch on into Months and Years (ARCHITECTURE.md, "Pinching between sizes" and "The photo grid on the
iPhone"). Left:
- **The feel against Photos,** judged on a real iPhone in the beta; then, if it is wanted, the pinch recorded beside
  Photos' (`ios/tools/live/record.sh`, `PhotosReferenceTests`, `GridPinchWalkTests`) and compared frame by frame.
  XCUITest leaves Photos' View Options open after a Zoom Out (no tap it makes outside the menu closes it on iOS
  27.2), and Photos ignores its closing pinches, so Photos' levels are reached and its menu closed another way first.
- **A pinch that follows the fingers** between the grid and Months, should the zoom and fade feel flat.
- **An iPhone on its side:** Photos counts its dense levels from the screen's whole width (31 and 67 a row on a
  402-point iPhone 17 Pro), its photos running under the camera housing at the sides; Verso's grid stays inside the
  safe area there, so it counts from some 750 points and shows fewer a row. The grid would run under the sides as it
  runs under the bars, the date scroller and the edges' layout kept clear of them.

## The full Immich API

Done: `immich-api` covers the API a full Immich client needs, each endpoint in the spec check, with contract tests
against the lab server, the machine-learning ones on a server built with `up.sh --ml`, and against Immich in Docker in
CI (`contract` in `.github/workflows/ci.yml`) (ARCHITECTURE.md, "The Immich API layer").

## Open in Immich, and links between apps (Immich Crosslink)

Right-click items in the file manager that open what it shows somewhere else: in Immich's own web app, and in other
Immich apps on the same computer; the other way round, any app can ask Verso to show a photo, album, person or place.
Apps find each other through [Immich Crosslink](https://github.com/jakobhviid/immich-crosslink), a small open protocol
published at <https://jakob.hviid.phd/immich-crosslink/>; Verso implements version 1. When this section and the
protocol differ, the protocol wins and this section is the bug. Neither app signs in for the other: a link carries ids
and the server's address, and works when both apps are signed in to that server. SPEC.md, "Links to Immich", "Links
from other apps" and "Show in other apps", has what Verso does; ARCHITECTURE.md, "Links to Immich", why.

### The item map

Built: one module in `verso-core` (`links.rs`) maps an item's key to its Immich path, the path of Immich's web app for
it, and back, and makes the web address and the crosslink of a path, so the same item gives the same link on every
platform. SPEC.md, "Links to Immich", has the map; the protocol's test links
(`shared/verso-core/tests/crosslink-links.json`) run in its tests.

### The steps

1. **Open in Immich and Copy Immich Link,** in Files, Finder, Verso's window and the terminal: built. Left: a release
   check line for the items, once Verso has a release check (M9, step 6).
2. **Show in Verso, from any app:** built on Linux (Verso Gallery and Verso Drive) and the Mac (Verso's window).
3. **Show in other apps:** built on Linux. Left: for a second or so after the service starts, an item in a folder it
   has not listed yet gets no items; the desktop VMs' check of the settings' rows for the apps (Not found, Forget,
   Learn More). The Mac has Finder's Show in Another App… (SPEC.md, "Show in other apps").
4. **Immich Gallery takes crosslinks** (upstream): merged into IGOLz/ImmichGallery (#47).

### Open, to settle on each desktop
- **Mac (step 3):** how soon Finder offers or drops an action after an app is installed or removed: the menu bar app
  re-reads the items when it sees an app launch, which an install alone does not do.

## Verso on the Apple TV

Built (ARCHITECTURE.md, "Verso on the Apple TV"; DESIGN.md, "On the Apple TV"): the eight places and Settings in tvOS's
sidebar, the viewer with its videos, the filters, sign-in and the Locked Folder from the iPhone, Manage Photos, the Top
Shelf, and the simpler interface and the video fallbacks for the older boxes. **Left:**
1. **The Night icon as the app's alternate,** which Settings offers as App Icon, Day or Night, once the app carries it
   (`TVAppIcon.offered`): the asset catalog registers a tvOS alternate only as an image stack beside the brand assets
   (`AppIconNight`, which `make-tv-icons.py` writes), and App Store validation then turns the build down, "Missing the
   Alternate Icon asset", as it carries no App Store size (1280 × 768); in brand assets of its own, with that size, the
   asset catalog does not find it at all. Open: how a tvOS alternate carries its App Store size.
2. **More walks of the remote** in `ios/TVUITests`: a memory's story, and Years to Months to All Photos keeping the
   photo in view.
3. **The older box's videos, on the box:** whether the Apple TV 4K (1st generation) plays an iPhone's HDR video through
   the SDR conversion, and the original where the server's version is AV1. The Simulator plays no video composition,
   so only the box can say.
4. **A HEIC photo sharp on a 4K screen.** The viewer shows a photo at Immich's full-size image fitted to the screen,
   which for a HEIC or RAW photo is its 1440-pixel preview unless the server makes full-size images: half the 2880
   pixels a 4:3 photo fills on a 4K screen. Its original, decoded to fit, would be sharp, at a download of a few
   megabytes per photo and a full decode on the box, the costlier on an older one. Open: whether that is worth it,
   and on which boxes.

## Linux, to match the Mac

What the Mac has and Linux's window lacks (Parity):
- **Window tabs,** as Immich Gallery's on the Mac (several accounts are left out on both: Verso signs in to one).
- **Places sorted by when each city was last visited,** as the core sorts them for the Mac (`verso_core::places`;
  the window reads no visits yet).
- **Administration's editors:** Linux shows the users and links to Immich for the rest.
- **A system share picker,** where the desktop offers one.
- **Widgets and Shortcuts:** GNOME's counterpart, a Shell search provider, is parked.

## Package repositories

The real fix for updates on Linux (ARCHITECTURE.md, "Updates on Linux"): with a repository behind the rpm and the deb
(ARCHITECTURE.md, "The rpm and the deb"), GNOME Software and Discover offer each release like any other update, and
the daemon's own look can stop for them.
1. **COPR for Fedora** (and Fedora's atomic desktops through `rpm-ostree`), built from the release's rpms or its
   sources. Needs the maintainer's Fedora account and a COPR project.
2. **An apt repository for Ubuntu,** signed, served beside the download page.
3. **Then:** packages from a repository leave out the channel file, so they do not look for releases themselves
   (ARCHITECTURE.md, "Updates on Linux").

## An AppImage beside the Flatpak

Done: `verso-x86_64.AppImage` with its zsync file, built beside the tarball by `ci/release.sh build`, the Flatpak's
Verso for older systems without its sandbox, checked on Ubuntu 24.04 in the packaging matrix and offered in the notes
and on Verso's page (ARCHITECTURE, "Verso as an AppImage"; SPEC, "Files on disk"; WORKFLOWS, section 1). Left:
- **Video:** H.264 and H.265 do not play, as Fedora carries no decoder and Cisco's OpenH264 may only be fetched from
  Cisco. Options: fetch OpenH264 at first use, as a Flatpak's extension does, or open such a video in the system's
  player.
- **Browser sign-in without an AppImage tool:** the `app.immich` redirect needs the AppImage added to the desktop. An
  entry written by Verso itself, naming the file and written again where it moved, would do; it was left out, as the
  entry is a file of Verso's that outlives a deleted AppImage.
- **To see by hand, in a GNOME session:** the AppImage added by Gear Lever (the matrix runs it unpacked, under a
  headless compositor).

## Watch upstream

- **Immich v5.** It removes the `PUT` twins of the updates, which Verso does not send (ARCHITECTURE.md, "Version
  policy"), and answers `null` for the strings v4 answers empty (a person's or user's name, an album's description, a
  session's device), which the Rust client and the Swift models read as empty. It may also remove what Verso still
  uses that an earlier version deprecated, none with a replacement through v4 (ARCHITECTURE.md, "Deprecated
  endpoints"): `GET /server/features` and `GET /server/config` for what a server offers beyond sign-in, and `PUT
  /jobs/{name}` to start a queue or clear its failed jobs. `POST /people/{id}/merge` goes with the v3 floor, and the
  gallery search's flat fields (Mac, iPhone) give way to `filter` with a `cursor`, which pages smart search from v4.
  The spec check lists them, and the weekly CI run meets v5 the week it is released.
- **Immich's resumable uploads** (`/uploads`) are Alpha in v4, which lets them change in any release. Verso sends a
  file larger than 50 MiB through them (ARCHITECTURE.md, "Uploads"), and a server without them answers 404, so the
  file goes in one request; the contract tests and the weekly CI run catch any other change.

- **Blueprint and GTK 5 interface definitions.** The GNOME app's screens are written in Blueprint, which still
  calls itself experimental. Follow its releases, and GTK's GTK 5 planning on how interfaces are defined (an
  intermediate format was floated in April 2026). Pin the Blueprint version in the build, and migrate deliberately
  when the direction settles.
- **zbus 6 and oo7 0.7.** zbus 6 folds `zvariant` and `zbus_names` into itself, and RustSec marks the standalone
  crates unmaintained (RUSTSEC-2026-0370, -0371, -0372; informational, no vulnerability). The keyring goes through
  oo7, whose zbus 6 release (0.7) is in beta; move both together once oo7 0.7 is released, so one zbus is linked.
- **fuser and `FUSE_REQUEST_TIMEOUT`.** Once fuser can set the request timeout in its init reply, the daemon asks
  the kernel for a long one instead of shortening its own waits (ARCHITECTURE.md, "Uploads").

## Verso for AI agents, still open

Built (ARCHITECTURE, "Verso for AI agents"). Left:
- On the Mac, `open_photo` answers the square the photo came from and the area the viewer fits it in
  (`contentFrame`), not the photo's own frame once open, as Linux does.
- On Linux, `get_log` holds GLib's and GTK's lines, not Verso's own (which go to stderr and the journal).
- The Flatpak's `verso --mcp`, which asks for Verso to be opened first, and the AppImage's and the packages' commands,
  not yet run.
- **The protocol's current revisions:** `verso_core::mcp` answers 2024-11-05 to 2025-06-18. The current ones are
  2025-11-25 (JSON Schema 2020-12 as the default dialect, experimental tasks, URL elicitation, the extensions
  framework) and 2026-07-28, which makes the protocol stateless and deprecates HTTP+SSE. Read both changelogs
  (modelcontextprotocol.io/specification/2025-11-25/changelog and .../2026-07-28/changelog), answer them in
  `initialize`, and check what statelessness asks of a stdio server that passes lines to a socket (likely little, but
  the per-session state the bridge keeps should be named).
- **Add and Remove per client** on the AI page, in place of the one Claude Code command with Copy: the MCP clients
  found on this computer, each Added, Not added, or Added with an old path (the app moved), with Add or Remove. Only
  Verso's own entry is touched, the file's form and comments kept, a backup first; a client's own command where it
  has one (`claude mcp add -s user`, `codex mcp add/remove`, `opencode mcp add --global`, `gemini mcp add -s user`).
  Clients and their user configuration: Claude Code `~/.claude.json`; Claude Desktop `claude_desktop_config.json` (or
  a one-click `.mcpb` bundle); Codex `~/.codex/config.toml` (`[mcp_servers.verso]`); opencode
  `~/.config/opencode/opencode.json` (`mcp`, `"type": "local"`, the command as an array); Gemini CLI
  `~/.gemini/settings.json` (`mcpServers`); Cursor `~/.cursor/mcp.json` (and its install deep link); VS Code the
  profile's `mcp.json` (`vscode:mcp/install`, `code --add-mcp`). Codex's and opencode's forms have changed between
  versions: tests against real files of each. The sandboxes: the Mac app cannot write those files (temporary-exception
  entitlements per path where the Mac app is not in the App Store, deep links or `.mcpb` where a client has one); the
  Flatpak falls back to copyable commands or one file through the file chooser portal.
- **What each agent did:** the AI page shows how many agents are connected; a list of each one's recent tool calls
  (which tool, when) would let the person see what an agent looked at.
- **Shared with Vox Nubis:** Vox Nubis plans the same server (its ROADMAP, "Vox Nubis for AI agents"); the protocol
  handling and the client registration could live in one crate both use rather than twice.

## Performance

Where opening a folder stands, measured on Bazzite 44 GNOME against the lab server, a month of 450 photos the daemon
had not seen (`lab/bazzite-vm/freeze.sh`; the second figure with 20 ms added to every request):
- The folder appears in 0.5 s (1.3 s): its listing, then its small thumbnails seeded.
- Files' main thread is busy for 0.4 to 1 s, and responsive again 2 to 2.5 s after the click.
- rom-properties, which Bazzite's Files loads, gets through the folder in 1.5 s (1.9 s); with every file's edges
  already on disk it takes 0.7 s (0.9 s), the most any prefetch of originals could give.

These are the options for when that is not enough on a real server, with what each gains and costs
(ARCHITECTURE, "Content" and "Thumbnails", has the measurements behind them).

| Option | What it gains | What it costs |
|---|---|---|
| **Principle 2 and the edge prefetch** (decide) | Keeping the prefetch keeps rom-properties' pass at 1.5 s (1.9 s); without it, 3.4 s (12.9 s), growing with the files and the round trip | It fetches the start and end of files a program has not opened yet, though it reads them within seconds: the same bytes either way, unless the folder is left early. Amend the principle to allow that, or drop the prefetch |
| **Start the edge prefetch when a folder is listed,** once a program was seen peeking in this session | Most of what is left of rom-properties' pass (1.5 s towards 0.7 s), since the edges come while the folder's thumbnails are seeded; not measured | The same bytes as today, fetched earlier; a folder left at once still gets its edges, up to 80 MB |
| **Edges for counted subfolders** | The best case (0.7 s) on the next click | 80 KB for every file of every subfolder shown: opening a year of 3,000 photos fetches 240 MB, most of it for folders never opened. Against principle 2 |
| **Originals ahead,** a photo's neighbours when one is opened | Little: image viewers load the next and previous photo themselves | 2 to 10 MB a photo, gigabytes a folder: a mirror, against principle 2 |
| **Prefetching thumbnails beyond what file managers list** | Folders two levels down open as fast as the next click does | The folders one level below are seeded ahead already, since Files and Dolphin list them to count their items; going further fetches thumbnails for folders nobody shows, multiplied by People and Places |
| **Thumbhash placeholders** | A folder appears after a short wait whatever the server: Immich sends a thumbhash with every Asset, a blurred image in a few dozen bytes, and a seed made from it where the real one is late records no failure | A new dependency, and blurs instead of thumbnails on the first visit of a slow folder until the next. Seeding takes 0.5 s (1.1 s) for 450 photos |
| **More small-thumbnail fetches at once** (12) | The folder's 0.5 s (1.3 s) on a slow link: the lab server answers 500 small requests a second eight at a time, 145 one at a time | More load on the server, whose limits differ from the lab's |
| **Kept listings at once after a restart** | A folder's first visit after a login answers without waiting for its listing | It would need to know which kept listings changed while the daemon was down: the first sync stream of a run only sets the baseline, and a listing the change poll forgot must never come back from the store |
| **The daemon's copy of Immich's thumbnails in `cache.limit`** | Bounded disk: at 30,000 photos the copy holds 13 GB (17 KB thumbnail and 415 KB preview each), and nothing evicts it before signing out | An evicted preview is fetched again when its folder is seeded again |
| **Sharp thumbnails and GNOME's 512 MB thumbnail cache** | Revisits without seeding again | A sharp seed is 1.1 MB, written twice where home is a symlink: GNOME's housekeeping keeps about 200 photos' worth and deletes the rest, which the daemon writes again on the next visit (CPU, no download). Default PNG compression makes seeds 16% smaller for 30 times the CPU; sharp thumbnails off cuts a photo's seeds to 0.29 MB |

## Parked on purpose

| Idea | Why it waits |
|---|---|
| **Verso Drive in the Flatpak, and Flathub** | The Flatpak is a test build without the drive (ARCHITECTURE, "Verso as a Flatpak"), installed from a release's bundle, which no repository stands behind. The drive needs host-command access for FUSE (the Pika Backup pattern), and Flathub's acceptance of that is uncertain. When it comes: our own repository first, then Flathub. The design follows the Flatpak readiness rules in ARCHITECTURE until then |
| **A sealed headless credential** | Without a keyring the credential is a 0600 file, as SSH keys and most CLIs keep theirs. Encrypting it with a key kept beside it would add nothing; `systemd-creds encrypt --user` could seal it to the machine (and its TPM), so disk copies and backups never carry it readable |
| **Partners in Verso Drive** | Partners' photos belong to someone else's timeline; a `Partners/` section, far ahead (the maintainer's choice) |
| **Offline albums** | Pin chosen albums in the cache, showing the size first. Never the whole library |
| **A loopback sign-in redirect** | The RFC 8252 norm, but the admin must register it at the identity provider. An option for servers without mobile sign-in configured |
| **GNOME Shell search provider** | Immich smart search in the Activities overview: a Linux-only extra |
| **A native KDE frontend** | A Kirigami window over `verso-desktop`, as the GTK one is, may come once someone who uses KDE every day can keep it. Until then Verso runs on Plasma as on GNOME, the GTK window and Verso Drive. The drive's Plasma integration (Dolphin's Places, the doctor's check of Dolphin's remote previews, KDE's thumbnail sizes, Plasma's notifications, Klipper for copied links) lives in Immich Mount's repository, verified with its KDE edition: a KDE window takes it from there (ARCHITECTURE.md, "What Verso is") |
| **Nautilus extension, beyond its links** | More menu items in Files, beside Open in Immich and Show in *app* (above) |
| **Several servers or accounts** | The cache already separates accounts, so this is additive |
| **Undo on the Mac and Linux** | ⌘Z and Ctrl+Z, and Undo in GNOME's toast, for Favorite, Archive, Add to Album, Move to Trash and the edits: what pointer platforms expect, rather than a question (DESIGN.md, "How each platform is used"). Each action needs its reverse on the server and a history per window; until then what cannot be taken back with one command asks first |
| **"Move to Trash" mapped to Immich's trash** | It makes a library-wide change one keystroke away in a file manager. Needs careful thought first |
| **Folder names in the user's language** | The interface is translated (ARCHITECTURE, "Translations"), the folders are not: a section's or a month's name is part of the mount's contract (SPEC, "Names"), and a path that changes with the desktop's language breaks scripts, links and bookmarks |
| **A Mac build server in the lab** | It would build and run the Mac's checks unattended, as the Linux VMs do. The Mac's builds come from the maintainer's laptop meanwhile, in sessions, and the macOS test VM runs them but never builds (no Apple ID is on it) |
| **More languages** | Next by reach: Persian, Swahili, Tagalog, Punjabi and Hausa, once someone asks or offers to check them |
| **The websocket for `all` API keys** | Every credential is polled every 10 seconds, so changes show within seconds already; the websocket would shave those seconds for one kind of key, at the price of a socket.io client and a second connection |
| **fanotify pre-content events** | Real placeholder files, the closest Linux match to macOS and Windows. They need root today |
