---
name: release
description: Use to cut or check a release of Verso, or when the maintainer asks to "release to TestFlight", "make a beta" or "make a stable release" - the three stages (internal, untagged and per platform; the external beta; stable), each one command of ci/release.sh (internal, beta, stable) that ends in a line a step, what each builds and checks and where it goes, the Mac's part (ci/mac.sh, mac/apple.sh), the smoke test of a disk image, and the release's traps. AGENTS.md, "Versioning", has the rules; this is the procedure.
---

# Releasing Verso

AGENTS.md, "Versioning", has the rules: the three stages, what passes before each, when, who decides, what may come
between a beta and its release. Each stage is one command, run from the main checkout on the workstation; `--dry-run`
prints its steps and runs none. Each ends in a summary, a line a step (ok, failed or skipped, its time and its log in
`target/release-logs/STAGE-WHEN/`), with a failed step's error lines quoted and the Mac's own steps listed. A failed
step skips the steps after it.

## The commands

| The maintainer asks | Command | What it does |
|---|---|---|
| "release to TestFlight", or any time | `ci/release.sh internal [--ios] [--tvos] [--mac] [--linux] [--all] [--vm]` | Internal testing, no tag |
| "make a beta" | `ci/release.sh beta [--no-publish]` | An external beta: every platform, every check, published |
| "make a stable release" | `ci/release.sh stable [--no-publish]` | The release, from the last published beta |

**`internal`** builds, from a clean HEAD on `develop`, the platforms a change reaches since each one's last internal
build (`target/release-state/internal-PLATFORM`, else the last tag), or those named; it says which and why. It runs
the translations' check, clippy and the tests where Rust changed, then at once:
- on the Mac (`ci/mac.sh`), in a Terminal window of the maintainer's session: `check.py` and Verso Dev, built signed
  and installed as `/Applications/Verso Dev.app` (`--mac`); the iPhone's and the iPad's build and the Apple TV's,
  uploaded, then given What to Test, drafted from the `feat` and `fix` subjects for the platform since its last
  internal build, once App Store Connect lists them (`--ios`, `--tvos`), for TestFlight's internal group;
- Linux's tarball, into `target/dist/internal/`, from the release's kept build (`--linux`); with `--vm`, unpacked into
  `/opt/verso` in the GNOME lab VM (`ind-gnome-1`, or `GNOME_VM`), which must be up (the `lab-desktop-vm` skill).

A platform's state is written only when the whole run passed.

**`beta`** numbers the next beta from `ci/version.sh` (`v1.2.0-beta.7`) and runs: `check` (the gate, the portable
crates, the contract tests on Erebus), `layout` (below), `ci/mac.sh sh true` where the Mac has work (so a beta stops
before its tag when the Mac is away and needed), `git push origin develop`, `tag`; then at once `build` (Linux's files
and the draft) and on the Mac the bridge once, the disk image, signed and notarized, and the iPhone's and the Apple
TV's uploads, each only for a platform whose program changed: an unchanged Mac carries the disk image of the version's
last published beta instead (`mac-carry`, from GitHub, without the Mac), an unchanged iPhone or Apple TV keeps the
TestFlight build of that beta or of its last internal build; then the disk image attached to the draft (`mac`); then
at once the packaging matrix on the packages (`lab/packaging/matrix.sh --packages`, signing in to the lab server of
the newest Immich the contract tests meet, brought up first) and, for a disk image built in the run, the smoke test on
the test VM (`vm.sh smoke`); then
`publish` (the pre-release, the `verso@beta` cask, the page and Sparkle's feed) and TestFlight's external groups, for
the platforms the version's last beta did not give them already, with What to Test since the last stable release, not the last beta, as a beta is a step towards its release (`ios/appstore.py
beta --external`): whole lines within TestFlight's 4,000 characters, the last saying how many more did not fit, with a
link to the pre-release. `--no-publish` stops before the last two. It names the platforms with no internal build
since their last change.

**`stable`** takes the last published beta's commit, or `develop`'s head where only what does not ship changed since
it, checks it unless that commit passed already, pushes it to `main`, tags it (`tag VERSION COMMIT`; a release stopped
after its tag goes on from it), then builds as the beta does with the disk image alone (the App Store takes the
TestFlight builds the beta had), the Mac's copy checked out at the tag for the build, as develop may have moved past
it, and synced back after for the App Store's steps, which take develop's `ios/appstore.py` and texts, the matrix and the
smoke test, `publish` (both casks, GitHub's Latest, the page) and on the Mac `ios/appstore.py push --version` and
`submit --version`, which sends the App Store versions to review, a platform at a time, for the iPhone and iPad and the
Apple TV where their program changed since the last stable release; the run names an unchanged one, which keeps its App
Store version (as the first beta of a version builds nothing for it). A version goes live once approved, unless pushed with
`--manual-release`, which waits for the maintainer in App Store Connect (a platform's version that must not reach
people before another's). A platform's first version takes no What's New. After a rejection, `submit` sends the
version again through the submission Apple turned down. The reviewers sign in to Immich's demo
(`ios/AppStore/review_notes.txt`), so `submit`, and `beta --external` where a build needs TestFlight's beta review,
first sign in there with the same account and send nothing while the demo refuses it, which would only come back
turned down: then wait for the demo, or give the reviewers another account.

The steps run alone too: `ci/release.sh` (the next version and its notes), `check [REF]`, `layout`, `tag [VERSION
[COMMIT]]`, `build TAG`, `mac TAG DMG BUILD`, `publish TAG` (`ci/release.sh --help`).

## The pieces

- **`ci/release.sh layout`:** the tarball's, the rpm's and the deb's files laid out in the toolbox with empty stand-ins
  for the programs (`verso-tarball.sh` with `VERSO_LAYOUT_ONLY`, `verso-packages.sh --layout`), held against the rpm's
  `%files` and each other by `linux/packaging/layout-check.py`, in seconds. A new file in one layout needs its place in
  the others, the spec's `%files`, or the script's `TARBALL_PLACES`, `TARBALL_ONLY` or `PACKAGES_ONLY`.
- **`ci/mac.sh`:** the Mac from the workstation, with `MAC_HOST` and `MAC_SSH_OPTIONS` from the git-ignored
  `ci/.env.local`. `sync` copies the checkout (rsync without `--delete`, `.git` and work not committed included), then
  removes on the Mac what git deleted here; `run RUN [--put FILE]... -- ARGS` writes `mac/build/runs/RUN/run.command`
  from `mac/apple.command.in`, opens it in Terminal (`open -g`), prints each of its steps as it ends and its summary;
  `get`, `put` and `sh` copy files and run a command in the Mac's checkout.
- **`mac/apple.sh`**, on the Mac: `--check`, `--dev-app`, `--dmg` (or `--dmg-not-notarized`, for the test VM), `--ios`,
  `--tvos`, `--ios-notes FILE`, `--tvos-notes FILE`, a log a step in `mac/build/runs/RUN/`. It reads `ASC_KEY_ID` and
  `ASC_ISSUER_ID` from the git-ignored `mac/.env.local` there (the key file is
  `~/.appstoreconnect/private_keys/AuthKey_<id>.p8`; the IDs are in the maintainer's notes, never in this repository),
  the team from `mac/Config/Local.xcconfig`, and gives the Developer ID profiles ("Verso Provisioning Profile", "Verso
  Drive Provisioning Profile") to the disk image's build alone.
- **`lab/mac-vm/vm.sh smoke DMG`:** a free test VM leased (its lock shared with Vox Nubis's agents; it waits up to
  `SMOKE_WAIT` minutes, 30 by default, while both are held) and reset, the image marked as downloaded and judged by
  Gatekeeper, the app installed and judged, started with its MCP server on for the run (`-ai.mcp YES`), signed in to Immich's demo with its
  Try the Demo button, the welcome gone through, Settings opened through the MCP server; a line a step and a
  screenshot's path. A release build takes no sign-in arguments (they are Verso Dev's), so the smoke test signs in as
  a person does. Where the demo refuses the sign-in it publishes (Immich's, not the build's), a warning line says so
  and it signs in to the lab server instead (`ind-immich-srv`, or `SMOKE_LAB`), which must be up: it opens the tunnel
  to the VM itself and closes what it opened.

The Apple builds carry the bare version (`1.2.0`) with the build's UTC time as their build number, so TestFlight and
Sparkle see each build as newer; TestFlight and Sparkle's beta channel, not the number, make them betas. Every release
is kept.

## What each channel gets

| Channel | Internal | External beta | Stable |
|---|---|---|---|
| GitHub release (tarball, rpm, deb, AppImage, Flatpak, the Mac's disk image) | | a pre-release, never Latest | Latest |
| The rpm's and the deb's update check | | `beta.json` | `latest.json`, and `beta.json` too |
| The AppImage's update (AppImageUpdate) | | `latest-all`, the newest of either kind | `latest` |
| Homebrew `jakobhviid/tap/verso@beta` (Linux and the Mac) | | the beta | the release |
| Homebrew `jakobhviid/tap/verso` | | | the release |
| The Mac's updates (Sparkle) | | the beta channel | the default channel, and the beta channel too |
| The maintainer's Mac | Verso Dev | | |
| The GNOME lab VM | the tarball, with `--vm` | | |
| TestFlight (iPhone, iPad, Apple TV) | the internal group | the external groups, after Apple's beta review | |
| App Store | | | the TestFlight build, sent to review; releasing it is the maintainer's |
| Verso's page | | the beta channel | the release |

## Traps

- **A clean checkout:** every stage starts from a clean HEAD, and another session's uncommitted work may be in it:
  never commit it; ask before setting it aside (`git stash push -u -- <its paths>`, then `git stash pop` after).
- **A tag left a draft is passed over** when the next release's notes are made, and when `stable` looks for its beta:
  only a published release counts.
- **The bridge in `mac/build/` is one at a time:** Verso Dev builds it debug, the disk image and the uploads release,
  so `apple.sh` runs them one after another; a walk or a build by hand after a run builds it again
  (`mac/build-rust.sh debug --ios`).
- **A build just uploaded is listed by App Store Connect some minutes later:** `appstore.py beta --build` waits up to
  45 minutes for it; adding a build to the external groups needs it processed. `beta`'s TestFlight step gives each
  platform it uploaded that run's build number, so the newest listed, still the one before, is not taken instead.
- **A build of a version that passed beta review before goes to the external testers at once:** App Store Connect
  answers its review submission with 422 ("not in a valid processing state"), so `appstore.py` reads the build's
  external state first and submits only one that needs it.
- **A build in TestFlight's beta review holds the next of its version back** until Apple is done: an external beta at
  the end of a day's work at most.
- **The first signed build after a new key or certificate stops at a keychain dialog** in the Terminal window, which
  waits for the maintainer; `ci/mac.sh run` waits up to `MAC_RUN_MINUTES` (150).
- **A Debug build (Verso Dev) starts on a test VM only where its development profile lists the VM** (the
  `mac-test-vm` skill); a Developer ID build (`mac/apple.sh RUN --dmg-not-notarized`) needs none.
- **A stuck question on the test VM:** a Gatekeeper question left open by an earlier run blocks the next start of the
  same app; `vm.sh smoke` ends it (`killall -9 CoreServicesUIAgent`).
- **`/tmp` on the workstation fills:** `ci/release.sh` keeps its temporary files in `target/release-tmp` (`TMPDIR`), and
  `check` and `build` stop before a step that has no room.
- **With the workstation or the Mac away,** the release workflow is the backup: `gh workflow run release.yml -f
  tag=TAG` builds Linux's files, the disk image and the uploads on GitHub's runners (the uploads only from Xcode 27).
  A beta whose Apple programs did not change since the version's last beta needs no Mac at all: `beta --dry-run`
  says which platforms it carries, and runs no `mac-reachable` step where none is needed.
