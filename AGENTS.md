# AGENTS.md

Instructions for any AI coding agent (Claude Code, opencode, and others) and for humans. Read this first.
`CLAUDE.md` is a symlink to this file, so there is exactly one copy of the rules. Edit `AGENTS.md`, never the link.

This repository is Verso's: Verso for Immich, a native gallery for an Immich library with its drive, Verso Drive, on
Linux (GNOME) and the Mac. It follows the maintainer's house style for Rust command-line tools,
`rust-cli-guidelines` (a private guide: governance, code style, CLI patterns, release). Where those guidelines assume
a pure CLI, the adaptation is written down in ARCHITECTURE.md, "Note for the house guidelines".

## Hard rules

- **Never add AI attribution** to commits or pull requests: no `Co-Authored-By` trailer for an assistant, no
  "Generated with" line. Author every commit as the repository owner. AI use is disclosed once, in the README's
  "AI disclosure" section.
- **No em-dashes** in anything written here: docs, code comments, commit messages. Use a hyphen, comma, colon or
  parentheses, or rewrite the sentence.
- **Do not commit or push unless the maintainer asks.** Use Conventional Commit prefixes when you do (see
  Versioning).
- **Keep the credit.** Verso Drive, the service and the Immich API layer come from
  [Immich Mount](https://github.com/jakobhviid/immich-mount), which is inspired by
  [Kartax/immich-desktop-app](https://github.com/Kartax/immich-desktop-app). Verso on the Mac starts from
  [Immich Gallery](https://github.com/IGOLz/ImmichGallery) by Alessandro Craciun, with contributions by the maintainer.
  Immich Gallery is credited the same way everywhere: Alessandro Craciun first, then Jakob Hviid, with a link to its
  repository; never with shares of who wrote what.
  - Every project we take ideas or code from is credited in the README's credits section and in
    [CREDITS.md](CREDITS.md), the way open-source projects usually credit: a line on what it is and what it gave
    us, not an inventory. No per-file headers.
  - MIT-licensed code may be copied and adapted freely; keep its notice once, in `THIRD-PARTY-NOTICES.md`.
  - Code, text or graphics without a license (Kartax's app, for one) are never copied, only learned from. Its app
    icon, logo and screenshots are never used, nor anything drawn after them.
  - Never remove or dilute the credit.
- **Say that we are unofficial.** The non-affiliation notice (SPEC.md) appears in the README, the About window on
  every platform, and every AppStream file and package description. The Immich logo is never our icon or branding;
  our icons (`linux/packaging/icons/`, and the Mac's drawn from them) take Immich's colours, never its shapes.
- **Keep the core portable.** No FUSE, D-Bus, GTK or OS-specific code in `immich-api` or `verso-core`
  (`shared/`). Platform specifics go in adapters, behind traits.
- **Keep a future Flatpak possible.** Verso's Flatpak is a test build without Verso Drive, which needs access
  outside the sandbox (ARCHITECTURE.md, "Verso as a Flatpak"). Every design change states its Flatpak impact against
  the readiness rules in ARCHITECTURE.md.

## The docs, and which one to change

The docs are load-bearing. They are embedded into `verso-service --llm`, and a behaviour change ships with its doc
change in the same commit. When code and docs disagree, the code wins and the doc is the bug.

| File | Holds | Change it when |
|---|---|---|
| [README.md](README.md) | The landing page: what Verso is, keywords, install, credits, AI disclosure | The pitch, the install story or the credits change |
| [WORKFLOWS.md](WORKFLOWS.md) | What you run: install, sign in, status, doctor, settings, troubleshooting, JSON shapes | A command, a flag, an output or a recipe changes |
| [SPEC.md](SPEC.md) | The contract, what Verso does: vocabulary, Verso Drive's layout, names and attributes, content, thumbnails, uploads, sign-in, config keys, the `verso-service` command, D-Bus, files, errors | Observable behaviour changes |
| [ARCHITECTURE.md](ARCHITECTURE.md) | The model and every design decision with its reason, plus the alternatives that lost where a question tends to recur | A design decision is made or changed |
| [PRINCIPLES.md](PRINCIPLES.md) | The invariants, and what earned them | Rarely: only after discussing it with the maintainer |
| [DESIGN.md](DESIGN.md) | The look: the icon family on each platform, the colours, type and words, screenshots, and the apps' interfaces | An icon or the apps' look changes |
| [ROADMAP.md](ROADMAP.md) | What is not built: the milestones' open steps, open questions, ideas parked on purpose, and a line for each finished milestone | Plans change, a question opens or closes, something is deferred, or a step is finished (it shrinks to a line) |
| [CREDITS.md](CREDITS.md) | Who we learned from or copied from, with licenses | We take anything from another project |
| [SECURITY.md](SECURITY.md) | How to report a vulnerability, and what Verso holds, sends and changes | What Verso keeps, where it connects or what it changes on the server changes |
| `.claude/skills/` | Procedures for agents: the lab environments, how to drive them, their traps, and where a check's result is recorded | A lab procedure or trap changes |

Decisions live inline in ARCHITECTURE.md (or SPEC.md, for behaviour), never in separate decision-record files. Open
questions live in ROADMAP.md.

**Describe the current state, not the change.** A doc that says what *used to* be true misleads the next reader.
Before committing, grep your own doc diff for: "now", "no longer", "used to", "previously", "was changed",
"reopened", "superseded", "instead of the old". The before and after belong in the commit message.

**The docs are not a log.** They hold what Verso is and does, each decision with its reason, and what is not built
yet. How something was found, tried, checked or measured, and what it did before, goes in the commit message. A
check's result stays in a doc only where it supports a decision or a documented claim, and then as the fact it
shows ("idle connections go after 4 s, before the server's 5 s"), not as the run that showed it. A finished
milestone keeps a line in ROADMAP.md; its story is in the history. "Not chosen" keeps only the alternatives someone
would propose again. A date stays only where the date is itself the fact.

## Branches

- **`develop` is where work goes:** every commit lands there, and it is pushed there. CI checks it as it checks main.
- **`main` holds what is released.** A release starts by moving main forward to develop (`git switch main && git merge
  --ff-only develop && git push`), and `ci/release.sh tag` tags it there. Main only ever moves forward to develop's
  commits, so both have every tag and `ci/version.sh` numbers develop as the next release.
- **A fix to a release that cannot wait** goes on main, is released from there, and main is merged into develop.
- **Verso's page** (`pages.yml`) is built from main: it describes what can be downloaded.
- **GitHub's default branch is main,** so a visitor reads the released code and README.

## Versioning

A release is cut by a signed tag (`v0.72.0`), one version line for every platform, and its version is the tag's.
`ci/version.sh` numbers any tree from the tags: at a tag, the tag's version; after one, the last tag with one bump,
by the largest kind among the commit subjects since it, which is what the next release would be. Nobody edits
`version` by hand: Cargo.toml stays at 0.0.0, which a build of one's own shows.

| Subjects since the last tag | Bump |
|---|---|
| any `type!: ...` (breaking) | major; the minor while the major is 0 |
| else any `feat: ...` | minor |
| else anything (`fix:`, `docs:`, `chore:`, ...) | patch |
| none | none: the tag's own version |

The bump is a suggestion: the maintainer tags it, or another number after the last. A `BREAKING CHANGE` footer is
not scanned; mark breaking changes with `!` in the subject. Subjects stay Conventional Commits, because they make the
release notes (`ci/release-notes.sh`: `feat` under New, `fix` under Fixed). A checkout without the tags has no
version: `ci/version.sh` stops and asks for them. A version number says nothing about maturity: 1.0 is a version like
any other.

**Four stages** take a change to the people who use Verso, the same on every platform and every channel; two channels
come out of them (PRINCIPLES.md, 15): the beta, from `develop`, and the stable release, from `main`.
1. **Development:** any commit, on any branch, built from the checkout. Nothing is published.
2. **Internal testing:** a beta tag on `develop` (`v1.0.0-beta.1`), built and checked, not public: Linux's files and
   the Mac's disk image on a draft release, TestFlight's internal group. The tree after the tag numbers itself as the
   release it leads to.
3. **External testing:** the same beta, published: everything that takes betas has it.
4. **Release:** `main` moved forward to the commit of the last beta tested, tagged (`v1.0.0`), published to every
   channel.

How a build gets onto a machine that checks it:

| Machine | 1. Development | 2. Internal testing | 3. External testing | 4. Release |
|---|---|---|---|---|
| The Mac that builds (Verso Dev) | built there | built there | | |
| The macOS test VM (`mac-test-vm` skill) | copied: a Developer ID build, not notarized (`mac/release.sh --not-notarized`) | copied: the draft's disk image | from the channel (Sparkle's beta) | from the channel |
| iPhone and iPad Simulators, the walks | built there | built there | | |
| A real iPhone or iPad | installed from the Mac (`ios/dev-iphone.sh`) | TestFlight, internal | TestFlight, external | App Store |
| The GNOME and Bazzite VMs | copied: a local build | copied: the draft's files | from the channel (`verso@beta`) | from the channel (`verso`) |
| The packaging matrix | copied: a local build | copied: the draft's files | | |

What each channel gets:

| Channel | 2. Internal testing | 3. External testing | 4. Release |
|---|---|---|---|
| GitHub release (tarball, rpm, deb, AppImage, Flatpak, the Mac's disk image) | a draft | a pre-release, never Latest | Latest |
| The rpm's and the deb's update check | | `beta.json`: the beta | `latest.json`, and `beta.json` too: the release |
| The AppImage's update (AppImageUpdate) | | a beta's AppImage follows `latest-all`, the newest of either kind | a release's follows `latest` |
| The Flatpak file | the draft | the pre-release, taken by hand | Latest, taken by hand |
| Homebrew `jakobhviid/tap/verso@beta` (Linux and the Mac) | | the beta | the release |
| Homebrew `jakobhviid/tap/verso` | | | the release, until Homebrew's own `homebrew/cask` takes it (then `tap_migrations.json` moves it) |
| The Mac's updates (Sparkle) | | the beta channel: a beta's build takes betas and releases (`VERSO_CHANNEL`) | the default channel, and the beta channel too |
| iPhone, iPad, Apple TV: TestFlight | the internal group (`ios/appstore.py beta`), also from `develop` without a tag | the external groups, after Apple's beta review (`--external`) | |
| App Store | | | the TestFlight build of the version, sent to review (`ios/appstore.py submit`); releasing it is the maintainer's |
| Verso's page | | the beta channel | the release |

The rules of the stages:
- **Every change goes through 1; every tag through 2, without exception;** a stable release with new features (a
  minor or major version) through 3 before 4. The one shortcut is a fix to a release that cannot wait (Branches,
  above): 1, 2, then 4, from `main`.
- **What passes before the next stage.** Into 2: the green gate, and on the Mac `check.py` and the walks a change
  touches. Into 3: `ci/release.sh check` on the tagged commit, the packaging matrix on the draft's packages, the Mac's
  disk image on the test VM, TestFlight's internal group, and before a milestone or a stable release the independent
  review (The green gate); then the maintainer's yes. Into 4: the maintainer's yes, the stable tag on the same commit as
  the last beta, nothing new in between.
- **Who decides:** 1 and 2 are the agent's; 3 and 4 wait for the maintainer's yes; releasing a version on the App Store
  stays the maintainer's.
- **A stage is done when every channel in its column is,** on every platform built: every release carries Linux, and
  the Apple editions join once they are built and checked on the Mac (below).
- **No stage is skipped on the way up:** no TestFlight external without a beta tag, no App Store version that was not
  in TestFlight, no stable tag on a commit no beta was cut from, but for the fix that cannot wait.

Apple's version strings are numbers alone, so a beta's Apple builds carry `0.78.0` with their rising build number;
TestFlight and Sparkle's beta channel, not the number, make them betas.

**Time and machines cost; nothing is built twice to the same bits.**
- The Linux builds keep their compiled programs between releases (`target/release-cache`), so a release compiles only
  what changed since the last; a tag whose commits change only packaging compiles nothing.
- TestFlight builds already uploaded for the version serve a later beta whose app code is the same (only Linux's
  packaging changed, say): App Store Connect takes the version, not the tag. The Mac's disk image is built again for
  each tag, as the version is built into it and it goes on its own tag's release.
- Walks run only for what a change touches, the full batch once per milestone, and in parallel on Simulators of their
  own, built once (`xcodebuild build-for-testing`, then `test-without-building` for each); a walk's narrow window or
  Photos beside it changes the Simulator for the tests after it, so a walk that needs a plain window runs on one of
  its own.
- A short probe (a test of a few lines that takes a picture and the element tree) finds why a walk fails faster than
  running the walk again.
- `ci/release.sh` keeps its temporary files in `target/release-tmp` (`TMPDIR`), and `check` and `build` first make
  sure there is room: the workstation's `/tmp` is a tmpfs in memory with a quota for each user, cleared of what is older
  than three days (`/etc/tmpfiles.d/tmp.conf`), and tools that write there whatever `TMPDIR` says (zsyncmake) are given
  a `/tmp` of their own.

The maintainer's three requests, and what each runs:
- **"Release to TestFlight"** (from `develop`): `ios/release.sh` and `ios/release.sh --tvos` on the Mac, then
  `ios/appstore.py beta`, which sets each build's What to Test (`ios/AppStore/what_to_test.txt`) for the internal
  testers. Then ask the maintainer whether it goes to the external testers too; only on their yes, `ios/appstore.py beta
  --external` puts it in the external groups and sends it to beta review. That is the maintainer's call, usually at the
  end of a day's work: a build in beta review holds the next of its version back until Apple is done with it.
- **"Make a beta"** (from `develop`), stages 2 and 3: `ci/release.sh check`, `ci/release.sh tag VERSION-beta.N`, then
  `build`, the Mac's disk image and `ci/release.sh mac`, the packaging matrix on the draft and the disk image on the test
  VM, with the TestFlight release above; then, on the maintainer's yes, `publish`, which bumps `verso@beta` and rebuilds
  the page's feed, and `ios/appstore.py beta --external`.
- **"Make a stable release"**, stage 4: `main` moves forward to the tested commit (Branches, above), then `ci/release.sh check`,
  `ci/release.sh tag`,
  `build`, the Mac's disk image and `mac`, and `publish`, which bumps both casks and rebuilds the page; then
  `ios/appstore.py push --version VERSION` and `ios/appstore.py submit`, which sends the tested TestFlight builds to App
  Review. Releasing an approved version stays the maintainer's, in App Store Connect.

**A push releases nothing.** The maintainer cuts a release with `ci/release.sh`, on the Linux workstation; `--dry-run`
on any step shows what it would do and changes nothing outside the checkout:
1. `ci/release.sh` suggests the next version and prints its notes.
2. `ci/release.sh check` checks HEAD from a clean worktree of it: the gate in the toolbox (clippy, the
   tests, the translations), the portable crates built for macOS in a container with rustup, and `immich-api`'s
   contract tests against a lab server of each supported Immich version on Erebus (`ind-immich-contract-*`, kept warm
   between releases). The Mac's side is checked as the Mac builds it: `mac/release.sh` runs `check.py` first.
3. `ci/release.sh tag [VERSION]` tags a clean, checked HEAD that is on `origin/main` (a beta's on `origin/develop`),
   signed, and pushes the tag.
4. `ci/release.sh build TAG` builds Linux's files from the tag in a worktree of its own (the tarball and the AppImage
   in the toolbox; the rpm, the deb and the Flatpak each in a container, with podman: the packages in their
   distributions', the Flatpak in a Fedora one with `flatpak-builder`, `linux/packaging/verso-flatpak.sh`, its GNOME
   runtime kept between releases), in three lanes at once with a log each in `target/dist/TAG.logs` (Fedora's, which
   builds the programs once for the tarball, the AppImage and the rpm; the deb's; the Flatpak's), at most two of their
   optimised builds at a time, for memory, their builds kept between releases in `target/release-cache`, into
   `target/dist/TAG`, and makes a draft release of them, "Verso 0.72.0 (Linux)",
   here, which Homebrew's `verso` cask and Verso's page download from. The Apple editions are built on the Mac, below.
   **Releases are built on the maintainer's machines;** the release workflow (`.github/workflows/release.yml`) is the
   backup, started by hand with the tag when the workstation or the Mac is away (`gh workflow run release.yml -f
   tag=TAG`): it does this step, the Mac's disk image and the TestFlight uploads on GitHub's runners.
5. The draft is checked (stage 2: the packaging matrix, the lab's desktop VMs, the Mac's disk image on the test VM), and
   on the maintainer's yes `ci/release.sh publish TAG` publishes both drafts and bumps the cask in
   `jakobhviid/homebrew-tap`.

The builds take the version from `ci/version.sh` and build it in (`VERSO_VERSION`, read as
`verso_core::product::VERSION`; the Flatpak's source carries it in `VERSION`, as it has no history), so the About
window, `--version` and the user agent say it. The Mac's and iOS's build number is the build's UTC time to the minute
(`20261122.1435`, written by `mac/build-rust.sh`), so it rises with every build, as TestFlight and Sparkle need. Every
release is kept.

The one version line serves Verso on Linux, macOS and iOS, and a version names a tag, not a release of every platform
at once (ARCHITECTURE.md, "Verso's releases"):
- Every release carries Linux, also one whose commits touch only the Apple editions.
- An Apple build is made on the Mac, never on the Linux workstation, and ships only after the maintainer has
  checked it there. It goes on the GitHub release of the tag it was built from, whose title then names macOS
  beside Linux ("Verso 3.9.0 (Linux and macOS)"), with a macOS section in its notes since the previous Mac release.
  `mac/release.sh` builds its disk image, signed with Developer ID and notarized, in a Terminal window on the Mac,
  while the workstation builds Linux's files; `ci/release.sh mac TAG DMG BUILD` then signs it for Sparkle on the
  workstation, attaches both to the tag's draft and names macOS in its title and notes.
- iOS ships through TestFlight and the App Store, never on GitHub: `ios/release.sh` uploads the iPhone's and the iPad's
  build, and `--tvos` the Apple TV's, from the Mac; the release workflow's `ios` job does the same as the backup, and
  only from Xcode 27 or later. `ios/appstore.py push` fills the App Store listing and TestFlight's texts from
  `ios/AppStore/`; sending a version to review is the maintainer's.
- There is no rolling "latest" release: each platform's newest is found on its own; the cask follows GitHub's Latest
  here.

## The green gate

Before every push, run in the toolbox:

```sh
cargo clippy --workspace --all-targets -- -D warnings
cargo test --workspace
cargo check -p immich-api -p verso-core --no-default-features --target aarch64-apple-darwin   # the core stays portable
```

The toolbox has every library, so the local gate covers the whole workspace. The third line needs `rustup`, which
Fedora's Rust lacks: `ci/release.sh check` runs it in a container that has it, before every release.

**Checks are local, as the builds are.** What a release is tagged from passes `ci/release.sh check` on the workstation
and Erebus (Versioning, above), and the Mac's side is checked as the Mac builds it (`mac/release.sh` runs
`mac/Verso/check.py`; the `mac-dev` skill). A push runs nothing on GitHub. CI (`.github/workflows/ci.yml`) is for what
needs no machine of the maintainer's: a pull request, which is someone else's code; a weekly run, whose contract tests
also meet Immich's newest release as it comes out; and a run by hand (`gh workflow run ci.yml`). It runs the gate on
Ubuntu with `--exclude verso`, Verso's window and the Files extension in a `fedora:44` container (GTK 4.18, libadwaita
1.8 and `blueprint-compiler`), the contract tests against Immich in Docker, and the Mac's side on a macOS runner with
the newest Xcode GitHub has. A red run is looked at the day it comes, and fixed or reported.

There is deliberately no `cargo fmt` gate. Readability is a review concern; readable names are required (no
single-letter bindings), per the house style.

Before a milestone closes, especially uploads (M3) and every release, an independent agent runs an adversarial
review covering safety, correctness, and docs against behaviour.

## Reference material

- **Immich Mount** (MIT), where Verso Drive, the service and the Immich API layer come from, and whose account Verso
  offers to take over: its own repository, `jakobhviid/immich-mount`, checked out next to this one
  (`../immich-mount`).
- **Kartax's macOS app** (read-only reference, no license, so nothing is copied): `git clone --depth 1
  https://github.com/Kartax/immich-desktop-app /tmp/immich-ref/src` if missing. The most useful files are
  `Shared/ImmichClient.swift`, `Shared/AssetUpload.swift`, `FileProviderExt/ItemEnumerator.swift` and `Tests/`.
- **immich-rs** (MIT), the source of our API layer: https://github.com/boul2gom/immich-rs at commit `60d1eb3`.
- **Immich Gallery** (MIT, Alessandro Craciun), where Verso's Mac edition starts (ROADMAP, "Verso on the Mac"): the
  maintainer's fork, `jakobhviid/ImmichGallery`, checked out next to this repository (`../ImmichGallery`), with the
  original as its `upstream` remote (`IGOLz/ImmichGallery`). Its `integration` branch, upstream's main with the
  maintainer's pull requests merged in, is the one to take from. Its code may be adapted here, with its notice kept
  once in THIRD-PARTY-NOTICES.md. Contributions back to the original go as an issue and a pull request whose text the
  maintainer reads before anything is posted.
- **The Immich API:** the server serves its OpenAPI spec at `/api/spec.json`; the immich repository has it at
  `open-api/immich-openapi-specs.json`.

## Development environment

The repository is sorted by where the code runs: `shared/` (`immich-api`, `verso-core`, `verso-bridge`), `linux/`
(the window `verso`, `verso-desktop`, `verso-linux`, `verso-service`, `files-extension`, `packaging`) and `mac/`
(ROADMAP.md, M9, has the layout). Translations are in `po/`, for Linux and the Mac alike.

Build on Fedora 44, or in a Fedora 44 toolbox (the easy way on an immutable host such as Silverblue or CoreOS:
`toolbox create -r 44 verso`).
- **Packages:** `gcc`, `cargo`, `rust`, `clippy` and `rustfmt`. The window also needs `gtk4-devel`,
  `libadwaita-devel`, `libshumate-devel` (the map) and `blueprint-compiler`, and the Files extension
  `nautilus-devel` (in a toolbox it installs only with `dnf install --allowerasing`, which swaps
  `systemd-standalone-tmpfiles` for systemd). The icons' pictures need `librsvg2-tools`
  (`linux/packaging/icons/linux-app-icon.py`). The AppImage (`linux/packaging/verso-appimage.sh`) needs `curl` and
  `binutils` for what it packs with, which it downloads itself, and `zsync` for the update file beside it.
- **Mounting** Verso Drive needs `/dev/fuse` and a setuid `fusermount3` (package `fuse3`). The service can mount it
  and be tested on the development host directly.
- **A global cargo linker the toolbox lacks** (zig through `cargo-zigbuild`, say, on a host without a C toolchain)
  is overridden with the environment, rather than by editing the global config:

  ```sh
  toolbox run -c verso bash -c 'export CARGO_TARGET_X86_64_UNKNOWN_LINUX_GNU_LINKER=cc \
    CC_x86_64_unknown_linux_gnu=cc CXX_x86_64_unknown_linux_gnu=c++ AR_x86_64_unknown_linux_gnu=ar; \
    cargo clippy --workspace --all-targets -- -D warnings && cargo test --workspace'
  ```

- **The rpm and the deb** are built on the host, not in the toolbox, with podman (or docker): each in a fresh container
  of its distribution (`linux/packaging/verso-packages.sh`; ARCHITECTURE.md, "The rpm and the deb").
- **The portability check** (`--target aarch64-apple-darwin`) runs in CI; Fedora's Rust has no `rustup` to add
  targets. It runs with `--no-default-features`, which leaves out TLS: ring's C code does not cross-compile for
  macOS on Linux.
- **Anything that needs a desktop session** is tested in a VM (below).
- **Verso on the Mac** (`mac/`; ARCHITECTURE.md, "Verso on the Mac") builds only on a Mac with Xcode. `mac/Verso/` is
  the Xcode project (the app, its widget and the checks), `mac/FileProvider/` Verso Drive's extension and `mac/Shared/`
  what both use. There: `brew install xcodegen`, `rustup target add aarch64-apple-darwin x86_64-apple-darwin`, then
  `mac/build-rust.sh` (the bridge, `shared/verso-bridge`, into `mac/build/`) and `xcodegen` in `mac/Verso`
  (`Verso.xcodeproj`, git-ignored). A development build is signed with the developer's own team, set in the git-ignored
  `mac/Config/Local.xcconfig` (`DEVELOPMENT_TEAM = ...`); a free Personal Team is enough, as a development build leaves
  out the iCloud key-value store (smart albums), which needs the Apple Developer Program and is signed into releases
  alone. Its checks run there too: `mac/Verso/check.py` (Immich Gallery's offline checks) and `mac/Verso/check-core.sh`
  (the endpoint calls through the core, live; Immich's demo server unless `IMMICH_URL` says otherwise).
  - A Debug build is **Verso Dev** (`dev.hviid.Verso.Dev`): an identity of its own (bundle identifier, App Group,
    Keychain group, URL schemes, settings, Finder location), and its app icon is the release's but for its turned
    corner, blue with DEV on it, so it runs beside an installed release. The small icons (Finder's sidebar symbol,
    the menu bar icon, Messages' icon) are the release's lens.
    `mac/Verso/dev-app.sh` builds it signed, installs it as `/Applications/Verso Dev.app` and starts it;
    `mac/Verso/dev-app.sh --remove` quits and deletes it. It signs in and out from launch arguments
    (`-signInServer` with `-signInAPIKey`, or with `-signInEmail` and `-signInPassword`; `-signOut`), as the
    `mac-dev` skill shows.
  - The Mac's copy of it comes from Linux with `rsync`, work not yet pushed included, as the `mac-dev` skill says.
- **Verso on iOS** (`ios/`; ROADMAP.md, M10) builds on the same Mac, from the same bridge (`mac/build-rust.sh debug
  --ios`) and `xcodegen` in `ios/`. Its Simulator build needs no signing and runs over SSH; the UI tests in
  `ios/VersoUITests` walk the app against Immich's demo with launch arguments and keep a screenshot of each place.
  - Verso Dev on a real iPhone or iPad: `ios/dev-iphone.sh` builds it signed with the developer's team, installs it
    on the first paired device and starts it. Signing needs the login keychain, so from SSH it runs in a Terminal
    window in the developer's session (`open -g -a Terminal ios/dev-iphone.command`).
  - Once per device: paired with the Mac (a cable, Trust This Computer) and in Developer Mode (Settings, Privacy &
    Security). Once per Mac: Xcode signed in to the team's Apple account (Settings, Accounts), or the build stops at
    "No Accounts"; Xcode then registers the device and makes its profiles itself.
- **No macOS virtual machines on Erebus:** Apple's license allows macOS VMs only on Apple hardware. The
  maintainer's Mac is a laptop in daily use, so Mac work there comes in sessions; the `mac-dev` skill covers building,
  running and debugging on it over SSH, and the rules that keep it a laptop.
- **The macOS test VM** runs on the maintainer's Apple hardware and is where a Mac build is checked to run as
  intended: built on the laptop (or a release's disk image), copied over, started, clicked through and screenshotted.
  It never builds (no Apple ID is on it), it is throwaway, agents may do anything there, and it is off most of the
  time. The `mac-test-vm` skill covers it; its address and account are in the git-ignored `lab/mac-vm/.env.local`.
  Between sessions with the laptop, CI's macOS job is the Mac.

## Testing on Erebus

**Erebus** is the maintainer's Incus host, for disposable VMs and containers. Its setup lives in a private
repository, `erebus`, checked out next to this one; `EREBUS_DIR` points elsewhere. On another Incus host, give
`EREBUS_DIR` a directory with what the `lab/` scripts use from it:
- `bin/incus`: the `incus` client, already pointed at the host
- `lib/erebus.sh`, sourced from bash, defining `inc` (runs `bin/incus`), `step` (prints a timed progress line), `die`
  (prints and exits 1), `state <project> <instance>` (the instance's status), `wait_for <project> <instance> <what>
  <command...>` (waits until the command succeeds in the instance) and `wait_cloud_init <project> <instance>`

On Erebus itself:
- Read the `erebus` repository's `AGENTS.md` and `docs/traps.md` before the first call.
- Always use its `bin/incus` wrapper, and give calls that should not read stdin `</dev/null`.
- Check access with `$EREBUS_DIR/bin/incus info </dev/null | grep auth:`; it should print `auth: trusted`.

The procedures are skills in `.claude/skills/`; agents that do not load skills read the `SKILL.md` directly.

| Environment | What it gives you | Skill |
|---|---|---|
| `lab/immich-server/` | A disposable Immich server (Docker CE in a nested Debian 13 container, no machine learning), seeded with 50 Creative Commons photos and edge cases, a full-access and a read-only API key, and optionally Dex for OIDC sign-in | `lab-immich-server` |
| `lab/gnome-vm/` | A Fedora 44 VM with a headless GNOME 50 session and Files, that you can drive, screenshot and trace | `lab-desktop-vm` |
| `lab/bazzite-vm/` | A stock Bazzite VM, GNOME or KDE edition, booted from a kept base disk built from the published bootc images: Bazzite's own Homebrew, `/home` a link to `/var/home`, SELinux enforcing, and a headless session and input helpers as in the GNOME VM | `lab-bazzite-vm` |
| `lab/packaging/` | The packaging matrix: Verso's rpm and deb, built here or from a release, installed on Fedora 44 and 43, Ubuntu 26.04 and Debian 14 in throwaway containers at once, checked (the version, the files, the libraries, the window starting, Verso Drive mounted against a lab server's checksums) and removed, and refused on Ubuntu 24.04, where the launcher says why | `lab-packaging-matrix` |

Verso's packages have the packaging matrix; Verso has no scripted release check yet (ROADMAP.md, M9, step 6), to be
built after Immich Mount's (`lab/check/` and `lab/mac/check.sh` in its own repository, `../immich-mount`). Until then
a Verso change is checked by hand, in the VMs of the `lab-desktop-vm` and `lab-bazzite-vm` skills and on the Mac
(`mac-dev`).

Rules:
- **Lab instances are disposable, and stay warm for days.** Erebus is the maintainer's own hardware: an instance costs
  only the time to set it up and the resources it holds, so a VM or server stays up between checks and between
  sessions, and is reused rather than built again. Any `ind-` instance found at the start of a session may be
  destroyed and created again at will, unless it is kept (`user.keep=true`) or another agent is using it. Warm is
  not dirty: snapshot an instance once it is set up, and restore that snapshot before each check, so no check passes
  on what an earlier one left. Give each instance `user.expires` (a UTC time; `lab/warm.sh` gives 72 hours, renewed
  as it is used); a session starts by deleting the expired ones, so an abandoned instance goes by itself. Never run the Erebus
  teardown script with `--delete`: other projects' instances run there too.
- **Prefix instance names with `ind-`,** and work in the `lab` project. Agents that run at the same time use a name
  suffix of their own (`ind-gnome-2`), and leave each other's instances alone.
- **Kept things** need `user.keep=true` and a note to the maintainer: the Bazzite base disks are kept.
- **Fixtures are Creative Commons or public domain,** and never upload personal photos to a test server.
- **Test credentials are throwaway,** generated per deployment into a gitignored `.env.local`.
- **Wait on conditions, never on bare sleeps,** with `wait_for` and `wait_cloud_init` from `lib/erebus.sh`. Incus
  reports `RUNNING` even when a VM is stuck in boot. Source the helpers from **bash**, not zsh.
- **No lab notes in git.** A check that settles a claim changes the doc where the claim lives, as the fact it shows
  (ARCHITECTURE.md for a design reason, SPEC.md for behaviour, a code comment for a quirk); the run itself, what was
  tried, when and on which machine, goes in the commit message ("The docs are not a log"). Logs and screenshots of a
  run stay out of git (`lab/**/evidence/` and `lab/**/screenshots/` are ignored); README pictures live in
  `docs/screenshots/`.
- **New traps:** Incus ones go into the Erebus repository's `docs/traps.md`, lab ones into the skill that covers
  the environment.
