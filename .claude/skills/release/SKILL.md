---
name: release
description: Use to cut or check a release of Verso, or when the maintainer asks to "release to TestFlight", "make a beta" or "make a stable release" - the four stages (development, internal testing, external testing, release), what each machine and channel gets at each, the commands from ci/release.sh check to publish and the App Store, the Mac's and the Apple devices' builds, what to check before each stage, what saves time, and the release's traps. AGENTS.md, "Versioning", has the rules; this is the procedure.
---

# Releasing Verso

AGENTS.md, "Versioning", has the rules: the four stages, who decides, what may come between a beta and its release.
This is how each is done.

## The stages, by machine and by channel

How a build gets onto a machine that checks it:

| Machine | 1. Development | 2. Internal testing | 3. External testing | 4. Release |
|---|---|---|---|---|
| The Mac that builds (Verso Dev) | built there | built there | | |
| The macOS test VM (`mac-test-vm` skill) | copied: Verso Dev from the Mac (`vm.sh install-mac`), or a Developer ID build, not notarized (`mac/release.sh --not-notarized`) | copied: the draft's disk image | from the channel (Sparkle's beta) | from the channel |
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

## The maintainer's requests

- **"Release to TestFlight"** (from `develop`): `ios/release.sh` and `ios/release.sh --tvos` on the Mac, then
  `ios/appstore.py beta`, which sets each build's What to Test (`ios/AppStore/what_to_test.txt`) for the internal
  testers. Then ask the maintainer whether it goes to the external testers too; only on their yes, `ios/appstore.py beta
  --external` puts it in the external groups and sends it to beta review. That is the maintainer's call, usually at the
  end of a day's work: a build in beta review holds the next of its version back until Apple is done with it.
- **"Make a beta"** (from `develop`), stages 2 and 3: `ci/release.sh check`, `ci/release.sh tag VERSION-beta.N`, then
  `build`, the Mac's disk image and `ci/release.sh mac`, the packaging matrix on the draft and the disk image on the test
  VM, with the TestFlight release above; then, on the maintainer's yes, `publish`, which bumps `verso@beta` and rebuilds
  the page's feed, and `ios/appstore.py beta --external`.
- **"Make a stable release"**, stage 4: `main` moves forward to the tested commit (AGENTS.md, "Branches"), then `ci/release.sh check`,
  `ci/release.sh tag`,
  `build`, the Mac's disk image and `mac`, and `publish`, which bumps both casks and rebuilds the page; then
  `ios/appstore.py push --version VERSION` and `ios/appstore.py submit`, which sends the tested TestFlight builds to App
  Review. A version goes live once approved, unless pushed with `--manual-release`, which waits for the maintainer in
  App Store Connect: for a platform's version that must not reach people before another's (the Apple TV's 1.0 asks the
  iPhone for what only the iPhone's 1.0 answers). A platform's first version takes no What's New. After a rejection,
  `submit` sends the version again through the submission Apple turned down, its rejected items marked resolved: a new
  submission is refused a version another one holds, and leaves an empty submission behind that cannot be cancelled.


## The steps, on the workstation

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
   here, which Homebrew's `verso` cask and Verso's page download from. The Apple editions are built on the Mac (Linux and the Apple editions, below).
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

Apple's version strings are numbers alone, so a beta's Apple builds carry `0.78.0` with their rising build number;
TestFlight and Sparkle's beta channel, not the number, make them betas.

## Linux and the Apple editions

The one version line serves Verso on Linux, macOS and iOS, and a version names a tag, not a release of every platform
at once (ARCHITECTURE.md, "Verso's releases"):
- Every release carries Linux, also one whose commits touch only the Apple editions.
- An Apple build is made on the Mac, never on the Linux workstation, and ships only after the maintainer has
  checked it there. It goes on the GitHub release of the tag it was built from, whose title then names macOS
  beside Linux ("Verso 3.9.0 (Linux and macOS)"), with a macOS section in its notes: the Mac's changes since the
  previous Mac release on its channel, which Sparkle's update window shows (ARCHITECTURE.md, "Verso's releases").
  `mac/release.sh` builds its disk image, signed with Developer ID and notarized, in a Terminal window on the Mac,
  while the workstation builds Linux's files; `ci/release.sh mac TAG DMG BUILD` then signs it for Sparkle on the
  workstation, attaches both to the tag's draft and names macOS in its title and notes.
- iOS ships through TestFlight and the App Store, never on GitHub: `ios/release.sh` uploads the iPhone's and the iPad's
  build, and `--tvos` the Apple TV's, from the Mac; the release workflow's `ios` job does the same as the backup, and
  only from Xcode 27 or later. `ios/appstore.py push` fills the App Store listing and TestFlight's texts from
  `ios/AppStore/`; sending a version to review is the maintainer's.
- There is no rolling "latest" release: each platform's newest is found on its own; the cask follows GitHub's Latest
  here.


## On the Mac: the Apple builds of a tag

Signing reaches the login keychain only in the maintainer's session, so the Mac's release runs in a Terminal window
there, started over SSH (the `mac-dev` skill): a script in the git-ignored `mac/build/`, `release-<tag>.command`, made
from the last one (each holds the same lines), opened with `open -g -a Terminal mac/build/release-<tag>.command`, its
output in a log beside it that a loop over SSH waits on (`exit N` as its last line). The checkout there is the
workstation's, copied over with `rsync` first (the `mac-dev` skill), its version read from the tags (`ci/version.sh`
there says the tag's).

What the script sets, and runs:
- `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer`; `TEAM_ID` from `mac/Config/Local.xcconfig`'s
  `DEVELOPMENT_TEAM`.
- The App Store Connect API key, which notarizes and uploads: `NOTARY_KEY` (its `.p8` file, in
  `~/.appstoreconnect/private_keys/AuthKey_<id>.p8` on the Mac), `NOTARY_KEY_ID` and `NOTARY_ISSUER`, and the same IDs
  as `ASC_KEY_ID` and `ASC_ISSUER_ID` for `ios/release.sh` and `ios/appstore.py`. The key file is the secret and never
  leaves the Mac; its IDs are in the maintainer's notes, not in this public repository. notarytool's keychain profile
  is not found while the screen is locked, the key file always is.
- `APP_PROFILE="Verso Provisioning Profile"` and `EXTENSION_PROFILE="Verso Drive Provisioning Profile"`, the
  Developer ID profiles installed on the Mac.
- `mac/release.sh` (the disk image, notarized; `--not-notarized` for a test build for the test VM), then, where the
  iPhone, iPad and Apple TV builds are new, `ios/release.sh` and `ios/release.sh --tvos`. `ios/appstore.py beta` and
  `--external` run over SSH, with the two IDs in the environment.

The disk image is copied to the workstation's `target/dist/` and attached with `ci/release.sh mac TAG DMG BUILD`, BUILD
the app's `CFBundleVersion` (`PlistBuddy` on `mac/build/release/export/Verso.app/Contents/Info.plist`).

## What saves time

- The Linux builds keep their compiled programs between releases (`target/release-cache`), so a release compiles only
  what changed since the last; a tag whose commits change only packaging compiles nothing.
- TestFlight builds already uploaded for the version serve a later beta whose app code is the same (only Linux's
  packaging changed, say): App Store Connect takes the version, not the tag. The Mac's disk image is built again for
  each tag, as the version is built into it and it goes on its own tag's release.
- Walks run only for what a change touches, the full batch once per milestone, and in parallel on Simulators of their
  own, built once (`xcodebuild build-for-testing`, then `test-without-building` for each); a walk's narrow window or
  Photos beside it changes the Simulator for the tests after it, so a walk that needs a plain window runs on one of
  its own. The iPhone's walks are written for the iPhone 17 Pro Max: on a smaller one the Albums walk's menus stay
  open, its tap to close them landing elsewhere, so each parallel walk takes a Pro Max of its own. A setting a probe
  changed stays on its Simulator (Newest at the Top turns the Library walk's swipes around): remove Verso Dev from it
  (`xcrun simctl uninstall`) before a walk.
- A short probe (a test of a few lines that takes a picture and the element tree) finds why a walk fails faster than
  running the walk again.
- `ci/release.sh` keeps its temporary files in `target/release-tmp` (`TMPDIR`), and `check` and `build` first make
  sure there is room: the workstation's `/tmp` is a tmpfs in memory with a quota for each user, cleared of what is older
  than three days (`/etc/tmpfiles.d/tmp.conf`), and tools that write there whatever `TMPDIR` says (zsyncmake) are given
  a `/tmp` of their own.


## Traps

- **The tag needs a clean checkout,** and another session's uncommitted work may be in it: never commit it, and ask
  before setting it aside (`git stash push -u -- <its paths>`, then `git stash pop` right after the tag).
- **A tag left a draft is passed over** when the next release's notes are made, and when a stable tag looks for its
  beta: only a published release counts.
- **The Mac's release build leaves the bridge built for the Mac alone** (`mac/build/VersoBridge.xcframework`): before
  an iPhone, iPad or Apple TV build or walk, `mac/build-rust.sh debug --ios` (or `--tvos`) builds it again.
- **A Debug build (Verso Dev) starts on the macOS test VM only where its development profile lists the VM** (the
  `mac-test-vm` skill): Xcode makes those profiles again only from its window. A Developer ID build
  (`mac/release.sh --not-notarized`, in a Terminal window on the Mac) needs none.
- **`/tmp` on the workstation fills:** see What saves time; `ci/release.sh` stops before a step that has no room.
