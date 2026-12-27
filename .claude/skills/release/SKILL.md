---
name: release
description: Use to build, publish or check a release of Verso, or when the maintainer asks to "release to TestFlight", "make a build", "make a beta" or "make a stable release" - internal testing (untagged, per platform), a build made once of every platform and checked (ci/release.sh build), and the same build published to beta, then to stable (ci/release.sh publish BUILD beta|stable), each command ending in a line a step; what each builds, checks and where it goes, the Mac's part (ci/mac.sh, mac/apple.sh), the smoke test of a disk image, and the traps. AGENTS.md, "Versioning", has the rules; this is the procedure.
---

# Releasing Verso

AGENTS.md, "Versioning", has the rules: a build made once and published twice, what passes before each step, when, who
decides; ARCHITECTURE.md, "Verso's releases", the model and its reasons. Each step is one command, run from the main
checkout on the workstation; `--dry-run` prints what it would do and changes nothing outside the checkout. `internal`
and `build` end in a summary, a line a step (ok, failed or skipped, its time and its log), with a failed step's error
lines quoted and the Mac's own steps listed; a failed step skips the steps after it.

## The commands

| The maintainer asks | Command | What it does |
|---|---|---|
| "release to TestFlight", or any time | `ci/release.sh internal [--ios] [--tvos] [--mac] [--linux] [--all] [--vm]` | Internal testing, no build kept |
| any time, and before a beta | `ci/release.sh build [REF] [--version X.Y.Z] [--vm]` | A build of every platform, checked, kept in `target/builds/` |
| "make a beta" | `ci/release.sh publish BUILD beta` | The build on the beta channel |
| "make a stable release" | `ci/release.sh publish BUILD stable` | The same build on the stable channel and the App Store |

**`internal`** builds, from a clean HEAD on `develop`, the platforms a change reaches since each one's last internal
build (`target/release-state/internal-PLATFORM`, else the last tag), or those named; it says which and why. It runs the
translations' check, clippy and the tests where Rust changed, then at once:
- on the Mac (`ci/mac.sh`), in a Terminal window of the maintainer's session: `check.py` and Verso Dev, built signed
  and installed as `/Applications/Verso Dev.app` (`--mac`); the iPhone's and the iPad's build and the Apple TV's,
  uploaded, then given What to Test, drafted from the `feat` and `fix` subjects for the platform since its last
  internal build, once App Store Connect lists them (`--ios`, `--tvos`), for TestFlight's internal group;
- Linux's tarball, into `target/dist/internal/`, from the release's kept build (`--linux`); with `--vm`, unpacked into
  `/opt/verso` in the GNOME lab VM (`ind-gnome-1`, or `GNOME_VM`), which must be up (the `lab-desktop-vm` skill).

A platform's state is written only when the whole run passed.

**`build`** makes a clean worktree of REF (default `develop`), numbers it (`ci/version.sh` there, or `--version`; the
build number is the UTC minute) and builds into `target/builds/VERSION-BUILD/`, its logs in `logs/`:
- first it says, for the iPhone and the Apple TV, whether the build uploads (`apple.txt`): nothing where the platform's
  program did not change since the last stable release; an earlier build's TestFlight number where an earlier build of
  the same version uploaded the same program; else an upload, with What to Test since the last stable release
  (`what-to-test-PLATFORM.txt`, which the external groups get too);
- `mac`, beside the rest: the worktree to the builds' checkout on the Mac, then `mac/apple.sh` there with `--dmg`, the
  uploads, `--version` and `--build`; the disk image copied back and held to the Mac's sha256;
- `check` (the gate, the portable crates, the contract tests on Erebus, from a worktree of its own), `layout` (below),
  `linux` (three lanes: Fedora's for the tarball, the AppImage and the rpm, the deb in Ubuntu, the Flatpak; the files
  named by version and build, and `SHA256SUMS`);
- then at once the packaging matrix on the packages (`lab/packaging/matrix.sh --packages`, signed in to the contract
  tests' newest lab server) and the disk image's smoke test on a test VM (`vm.sh smoke`);
- then `manifest.json`, only where every step passed. `--no-mac` and `--no-gate` (no check, layout, matrix or smoke)
  make a build for the lab alone, which `publish` refuses. `--vm` puts the tarball into `/opt/verso` in the GNOME lab
  VM after (also `ci/release.sh vm [BUILD]`). `ci/release.sh builds` lists the builds and where each was published.

**`publish BUILD beta|stable`** (BUILD: the build number, `VERSION-BUILD`, a folder, or `latest`) holds the files to
the manifest, signs the disk image for Sparkle, tags the commit (`vX.Y.Z-build.N` for beta, `vX.Y.Z` for stable, which
must be on `origin/develop`), makes the release a draft, holds its files to the build's and publishes it, moves the
casks (beta: `verso@beta`; stable: both), pushes the feeds (beta) or the page with them (stable) to `gh-pages`, then on
the Mac, through the everyday checkout synced first (develop's `ios/appstore.py` and texts): beta gives each platform's
TestFlight build to TestFlight's external groups with its What to Test (`appstore.py beta --external --build`); stable
fills in each App Store version and sends it to App Review with the same build (`push --version`, `submit --version
--build`), for the platforms with a TestFlight build in the build, an unchanged one keeping its App Store version.
Stable also moves `main` (to the build's commit, or to develop's head where only what does not ship changed since) and
takes the notes from `docs/releases/VERSION.md` (or `--notes FILE`); it refuses a build that was never on beta unless
`--straight`. A version goes live on the App Store once approved, unless pushed with `--manual-release`, which waits
for the maintainer in App Store Connect. A platform's first version takes no What's New. After a rejection, `submit`
sends the version again through the submission Apple turned down. The reviewers sign in to Immich's demo
(`ios/AppStore/review_notes.txt`), so `submit`, and `beta --external` where a build needs TestFlight's beta review,
first sign in there with the same account and send nothing while the demo refuses it: then wait for the demo, or give
the reviewers another account. A failed TestFlight or App Store step is named at the end, after the rest is published;
`ios/appstore.py` on the Mac takes it again.

The steps run alone too: `ci/release.sh` (the next version and its notes), `check [REF]`, `layout`, `page` (the page
and the feeds built again from GitHub's releases and pushed, `ci/release.sh --help`).

## The pieces

- **`ci/release.sh layout`:** the tarball's, the rpm's and the deb's files laid out in the toolbox with empty stand-ins
  for the programs (`verso-tarball.sh` with `VERSO_LAYOUT_ONLY`, `verso-packages.sh --layout`), held against the rpm's
  `%files` and each other by `linux/packaging/layout-check.py`, in seconds. A new file in one layout needs its place in
  the others, the spec's `%files`, or the script's `TARBALL_PLACES`, `TARBALL_ONLY` or `PACKAGES_ONLY`.
- **`ci/mac.sh`:** the Mac from the workstation, with `MAC_HOST` and `MAC_SSH_OPTIONS` from the git-ignored
  `ci/.env.local`. `sync` copies the checkout (rsync without `--delete`, `.git` and work not committed included), then
  removes on the Mac what git deleted here; a build gives it its worktree (`MAC_SYNC_SOURCE`) and a checkout of the
  builds' own on the Mac (`MAC_CHECKOUT`, `Developer/Private/verso-release`), whose team and key IDs are copied there
  from the everyday checkout's; `run RUN [--put FILE]... -- ARGS` writes `mac/build/runs/RUN/run.command`
  from `mac/apple.command.in`, opens it in Terminal (`open -g`), prints each of its steps as it ends and its summary;
  `get`, `put` and `sh` copy files and run a command in the Mac's checkout.
- **`mac/apple.sh`**, on the Mac: `--check`, `--dev-app`, `--dmg` (or `--dmg-not-notarized`, for the test VM), `--ios`,
  `--tvos`, `--ios-notes FILE`, `--tvos-notes FILE`, `--version` and `--build` (a build's; else ci/version.sh's and one
  number for the run), a log a step in `mac/build/runs/RUN/`. It reads `ASC_KEY_ID` and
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

## What each channel gets

| Channel | Internal | A build | Beta | Stable |
|---|---|---|---|---|
| GitHub release (tarball, rpm, deb, AppImage, Flatpak, the Mac's disk image, `SHA256SUMS`) | | kept in `target/builds/` | a pre-release, never Latest | Latest, the same files |
| The rpm's and the deb's update check | | | `beta.json`, where Get Beta Versions is on | `latest.json`, and `beta.json` |
| The AppImage's update (AppImageUpdate) | | | | `latest` |
| Homebrew `jakobhviid/tap/verso@beta` (Linux and the Mac) | | | the build | the build |
| Homebrew `jakobhviid/tap/verso` | | | | the build |
| The Mac's updates (Sparkle) | | | the beta channel, where Get Beta Versions is on | the default channel |
| The maintainer's Mac | Verso Dev | | | |
| The GNOME lab VM | the tarball, with `--vm` | the tarball, with `--vm` | | |
| TestFlight (iPhone, iPad, Apple TV) | the internal group | the internal group | the external groups, after Apple's beta review | |
| App Store | | | | the same TestFlight build, sent to review; releasing it is the maintainer's |
| Verso's page | | | the feeds | the page and the feeds |

The Apple builds carry the version with the build number of the build they are in, so TestFlight and Sparkle see each
build as newer; TestFlight's groups and Get Beta Versions, not the number, make a build a beta. Every release is kept.

## Traps

- **A build is of a commit, not of the checkout:** `build` makes a clean worktree of REF, so work not committed is not
  in it, and another session's uncommitted work in the checkout does not matter. `internal` builds from a clean HEAD:
  never commit another session's work; ask before setting it aside (`git stash push -u -- <its paths>`, then `git
  stash pop` after). `publish` needs the build's commit on `origin/develop`: push develop first.
- **A tag left a draft is passed over** when the next build's notes are made, and when stable looks for its beta:
  only a published release counts.
- **A beta's notes are the commit subjects:** where one reads oddly to the people who use Verso, take the text from
  `publish BUILD beta --dry-run` (the lines after "its notes:", without the `  | `), put the line in words, and
  publish with `--notes FILE`; the build's `what-to-test-PLATFORM.txt` files, TestFlight's text, may be edited the same
  way before publishing.
- **Stable needs its notes:** `docs/releases/VERSION.md`, written for the people who use Verso and approved by the
  maintainer, committed on develop; `publish` refuses without it (or `--notes FILE`). Draft it from `ci/release.sh`
  (the notes since the last stable release) and the betas' notes, and show it to the maintainer before committing.
- **Tags from before builds** (`v1.3.1-beta.1`) stay as they are: `ci/version.sh` reads them as the least the next
  version takes, and the page reads their files by their old names.
- **GitHub Pages serves the `gh-pages` branch** (Settings, Pages, from a branch), with no workflow: `publish` and `page`
  push there, and GitHub serves each push within a minute or two. Nothing but those two writes to the branch.
- **The bridge in `mac/build/` is one at a time:** Verso Dev builds it debug, the disk image and the uploads release,
  so `apple.sh` runs them one after another; a walk or a build by hand after a run builds it again
  (`mac/build-rust.sh debug --ios`).
- **A build just uploaded is listed by App Store Connect some minutes later:** `appstore.py beta --build` waits up to
  45 minutes for it; adding a build to the external groups needs it processed. `publish` gives each platform the
  TestFlight build the manifest names, never the newest listed, and `submit --build` sends that one to App Review.
- **A build of a version that passed beta review before goes to the external testers at once:** App Store Connect
  answers its review submission with 422 ("not in a valid processing state"), so `appstore.py` reads the build's
  external state first and submits only one that needs it.
- **A build in TestFlight's beta review holds the next of its version back** until Apple is done: a beta at the end
  of a day's work at most.
- **The first signed build after a new key or certificate stops at a keychain dialog** in the Terminal window, which
  waits for the maintainer; `ci/mac.sh run` waits up to `MAC_RUN_MINUTES` (150).
- **A Debug build (Verso Dev) starts on a test VM only where its development profile lists the VM** (the
  `mac-test-vm` skill); a Developer ID build (`mac/apple.sh RUN --dmg-not-notarized`) needs none.
- **A stuck question on the test VM:** a Gatekeeper question left open by an earlier run blocks the next start of the
  same app; `vm.sh smoke` ends it (`killall -9 CoreServicesUIAgent`).
- **`/tmp` on the workstation fills:** `ci/release.sh` keeps its temporary files in `target/release-tmp` (`TMPDIR`), and
  `check` and `build` stop before a step that has no room.
- **With the Mac away,** there is no build to publish: every build carries the Mac, and nothing builds a release on
  GitHub. `build --no-mac` makes Linux's files for the lab alone.
