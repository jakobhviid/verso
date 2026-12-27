#!/usr/bin/env bash
# Verso's releases (AGENTS.md, "Versioning"; ARCHITECTURE.md, "Verso's releases"): the three stages, each one command
# that ends in a line a step, ok or failed, with its log's path and a failed step's error lines; and the steps they are
# made of, which also run alone. The release workflow (.github/workflows/release.yml), started by hand, is the backup
# that runs `build`, the Mac's disk image and the uploads on GitHub's runners.
#
#   ci/release.sh internal [--ios] [--tvos] [--mac] [--linux] [--all] [--vm]
#                                  internal testing, no tag: each platform a change reaches since that platform's last
#                                  internal build (target/release-state), or those named. Checks what they need (the
#                                  translations; clippy and the tests where Rust changed; check.py for the Mac), then
#                                  at once: the iPhone's and the iPad's build and the Apple TV's, uploaded for
#                                  TestFlight's internal group with What to Test drafted from the commit subjects since
#                                  their last; Verso Dev built and installed on the Mac; Linux's tarball, and with --vm
#                                  installed in the GNOME lab VM
#   ci/release.sh beta [--no-publish]
#                                  external testing: check, layout, the Mac reached where it has work, push develop,
#                                  tag the next beta, then at once Linux's files (build) and on the Mac the disk image
#                                  and the iPhone's and the Apple TV's uploads, each only for a platform whose program
#                                  changed: an unchanged Mac carries the disk image of the last beta of the version,
#                                  an unchanged iPhone or Apple TV its last internal build; then the packaging matrix
#                                  and a built disk image's smoke test on the test VM, then publish: the pre-release,
#                                  the beta cask, the feeds, the page, and TestFlight's external groups for the
#                                  platforms the last beta of the version did not give them, whose What to Test holds
#                                  all since the last stable release. --no-publish stops before publishing
#   ci/release.sh stable [--no-publish]
#                                  the release: the last published beta's commit (or develop's head, where only what
#                                  does not ship changed since it), checked, laid out, made main's, tagged, built with
#                                  the Mac's disk image, the matrix and the smoke test, published to every channel,
#                                  and the App Store versions filled in and sent to review with their TestFlight builds,
#                                  for the iPhone and iPad and the Apple TV where their program changed since the last
#                                  stable release (an unchanged one keeps its App Store version)
#
# The steps:
#   ci/release.sh                  the version the next release would take (ci/version.sh) and its notes
#   ci/release.sh check [REF]      check REF (HEAD when not given) from a clean worktree of it, as a release needs:
#                                  clippy, the tests and the translations in the toolbox; the portable crates for
#                                  macOS in a container with rustup; Immich's contract tests against a lab server of
#                                  each supported version on Erebus (the lab-immich-server skill). A commit that
#                                  passes is noted in target/release-checks, which `tag` asks for
#   ci/release.sh layout           the packaging check: the tarball's, the rpm's and the deb's files laid out in the
#                                  toolbox, building nothing, against the rpm's %files and each other
#                                  (linux/packaging/layout-check.py), in seconds
#   ci/release.sh tag [VERSION [COMMIT]]
#                                  tag HEAD (or COMMIT), clean, checked and on origin/main (a beta's on
#                                  origin/develop), as vVERSION (for HEAD the suggested one when not given), signed,
#                                  and push the tag
#   ci/release.sh build TAG        build Linux's files from the tag, in a worktree of its own (the tarball, the AppImage,
#                                  the rpm and the deb, the Flatpak's source and the Flatpak, with flatpak-builder or
#                                  in a container of its own), into target/dist/TAG, and make a draft release of them
#                                  here
#   ci/release.sh mac TAG DMG BUILD  the Mac's disk image (mac/release.sh's, BUILD its app's build number), signed for
#                                  Sparkle with VERSO_SPARKLE_KEY (default ~/.config/verso-release/sparkle-ed25519.pem)
#                                  and attached to the draft, whose title and notes then name macOS
#   ci/release.sh publish TAG      publish the draft, then bump the tap's `verso` cask (not for a pre-release)
#
# The Mac is reached with ci/mac.sh (MAC_HOST, from ci/.env.local). The three stages' logs go into
# target/release-logs/STAGE-WHEN/, a file a step. Temporary files go into target/release-tmp unless TMPDIR says
# otherwise, and `check` and `build` first make sure there is room (10 and 20 GB there and in target/) and that /tmp
# takes a small file, before they start.
#
# --dry-run, anywhere on the line, changes nothing outside this checkout: every tag, push, release and cask change is
# printed in place of being made. `internal`, `beta` and `stable` print each step's command and run none; `build` still
# builds, and where the tag is not there yet it builds HEAD as tagging it would number it, so a release can be
# rehearsed whole.
set -euo pipefail
cd "$(dirname "$0")/.."
root=$PWD

repository=jakobhviid/verso
tap=jakobhviid/homebrew-tap
# The two channels' casks (AGENTS.md, "Versioning"): stable's from main's releases, beta's from develop's betas too.
cask=Casks/verso.rb
beta_cask=Casks/verso@beta.rb
tarball=verso-x86_64.tar.gz
flatpak=verso-x86_64.flatpak
appimage=verso-x86_64.AppImage
# The packages, named by the release's version (linux/packaging/verso-packages.sh).
rpm_of() { echo "verso-$1.x86_64.rpm"; }
deb_of() { echo "verso_$1_amd64.deb"; }
flathub=https://dl.flathub.org/repo/flathub.flatpakrepo
version_pattern='^[0-9]+\.[0-9]+\.[0-9]+(-[0-9A-Za-z.]+)?$'
# The Immich versions a release's contract tests run against: the oldest Verso supports (SPEC.md, "Supported
# versions"), the newest 3.x, which Verso keeps working with until Immich v5, and the newest the lab is made for.
# CI's weekly run adds Immich's newest release.
contract_versions=(v3.2.0 v3.4.3 v4.0.0)
# Commits that passed `check`, one file each, named by the commit.
checked_dir=$root/target/release-checks
# What does not ship: no program, package, app or embedded doc (`verso-service --llm` carries SPEC, ARCHITECTURE,
# WORKFLOWS, README, ROADMAP and PRINCIPLES) holds it. Only these may change between a beta and its release.
unshipped='^(AGENTS\.md|CLAUDE\.md|DESIGN\.md|CREDITS\.md|SECURITY\.md|\.claude/|\.github/|ci/|lab/|site/|docs/screenshots/|ios/AppStore/|ios/tools/|ios/VersoUITests/|ios/TVUITests/|mac/Verso/Tests/|mac/Verso/check\.py)'

usage() {
  echo "usage: ci/release.sh [internal [--ios] [--tvos] [--mac] [--linux] [--all] [--vm] | beta [--no-publish] |" \
    "stable [--no-publish] | check [REF] | layout | tag [VERSION [COMMIT]] | build TAG | mac TAG DMG BUILD |" \
    "publish TAG]" \
    "[--dry-run]" >&2
  exit 2
}

dry_run=no
arguments=()
for argument in "$@"; do
  case "$argument" in
    --dry-run) dry_run=yes ;;
    -h | --help) sed -n '2,/^set /{/^set /d;s/^# \{0,1\}//;p}' "$0"; exit 0 ;;
    --ios | --tvos | --mac | --linux | --all | --vm | --no-publish) arguments+=("$argument") ;;
    -*) usage ;;
    *) arguments+=("$argument") ;;
  esac
done
set -- ${arguments[@]+"${arguments[@]}"}

die() {
  echo "ci/release.sh: $*" >&2
  exit 1
}

# Stop at what a release must not go past; a dry run says so and goes on, to show the rest.
refuse() {
  [ "$dry_run" = yes ] || die "$*"
  echo "dry run: a real run stops here: $*"
}

# Make a change outside this checkout, or with --dry-run print it.
change() {
  if [ "$dry_run" = yes ]; then
    printf 'dry run, would run:'
    printf ' %q' "$@"
    printf '\n'
  else
    "$@"
  fi
}

is_prerelease() { [[ $1 == *-* ]]; }

# Temporary files go into the checkout's own folder unless TMPDIR says otherwise: the workstation's /tmp is small and
# shared (a tmpfs with a quota for each user, which other sessions fill too).
export TMPDIR=${TMPDIR:-$root/target/release-tmp}
mkdir -p "$TMPDIR"

# Room for a step that builds, before it starts rather than halfway through: GIGABYTES free where TMPDIR is and where
# the files go, and /tmp taking a small file, as some tools write there whatever TMPDIR says (glibc's tmpfile). df does
# not show a quota, so /tmp is tried with a write.
need_space() {
  local gigabytes=$1 folder free probe
  for folder in "$TMPDIR" "$root/target"; do
    free=$(df -Pk "$folder" | awk 'NR == 2 { print int($4 / 1048576) }')
    [ "$free" -ge "$gigabytes" ] || die "$free GB free in $folder; this step needs $gigabytes GB"
  done
  probe=$(mktemp -p /tmp verso-space.XXXXXX 2>/dev/null) || die "/tmp takes no file: it is full, or this user's quota there is"
  if ! dd if=/dev/zero of="$probe" bs=1M count=64 status=none 2>/dev/null || [ "$(stat -c %s "$probe")" -lt $((64 << 20)) ]; then
    rm -f "$probe"
    echo "ci/release.sh: /tmp takes less than 64 MB (full, or this user's quota there); the AppImage packs with a" \
      "/tmp of its own, but other tools may fail: free it or raise the quota" >&2
    return
  fi
  rm -f "$probe"
}

# A tag's version, or stop: v, then MAJOR.MINOR.PATCH, perhaps with -PRERELEASE.
version_of() {
  local version=${1#v}
  [[ $1 == v* && $version =~ $version_pattern ]] || die "$1 is not a release tag (v0.72.0, or v1.0.0-beta.1)"
  echo "$version"
}

# Whether version $1 comes after $2: by their numbers, and a release after its own pre-releases.
above() {
  local new=${1%%-*} old=${2%%-*}
  if [ "$new" = "$old" ]; then
    is_prerelease "$2" || return 1
    ! is_prerelease "$1" || [ "$(printf '%s\n%s\n' "$1" "$2" | sort -V | tail -n 1)" = "$1" ]
  else
    [ "$(printf '%s\n%s\n' "$new" "$old" | sort -V | tail -n 1)" = "$new" ]
  fi
}

# The tag a release's notes count from: the last stable release before COMMIT, for a beta as for a release. A beta is
# a step towards its release, not a change of its own, so its notes hold all the release will since the last one, as
# its betas before it did; a release's hold its betas' too.
previous_tag() {
  local commit=$1 exclude=(--exclude 'v*-*') tag
  # A tag whose release was never published (a draft, or none) is passed over: what it held reached nobody, so the
  # notes start from the release before it.
  while tag=$(git describe --tags --abbrev=0 --match 'v[0-9]*' ${exclude[@]+"${exclude[@]}"} "$commit^" 2>/dev/null); do
    published "$tag" && { echo "$tag"; return; }
    exclude+=(--exclude "$tag")
  done
}

# A release ships its last published beta's program (AGENTS.md, "Versioning"): since that beta, only what does not ship
# (`unshipped`) may have changed. A fix that cannot wait, from main, has no beta of its version and is not held to one.
ships_its_beta() {
  local version=$1 commit=${2:-HEAD} beta candidate changed
  for candidate in $(git tag --list "v$version-*" --sort=-v:refname); do
    published "$candidate" && { beta=$candidate; break; }
  done
  [ -n "${beta:-}" ] || { echo "No published beta of $version: a release straight from main"; return; }
  changed=$(git diff --name-only "$beta" "$commit" | grep -v -E "$unshipped" || true)
  [ -z "$changed" ] || refuse "what ships has changed since $beta, which needs another beta first: $(echo $changed)"
  echo "Ships $beta's program: since it, only what does not ship has changed"
}

# Whether the tag's release is published; where GitHub cannot be asked, it is taken as published.
published() {
  local answer
  answer=$(gh release view "$1" --repo "$repository" --json isDraft --jq .isDraft 2>&1) || {
    [[ $answer == *"not found"* ]] && return 1
    return 0
  }
  [ "$answer" = false ]
}

# The release's text: what it holds and needs, what changed for users since the previous release, and the Flatpak
# (whose runtime the tree's manifest names) and the AppImage.
release_text() {
  local version=$1 previous=$2 end=$3 tree=$4 notes runtime upgrade
  notes=$(ci/release-notes.sh "$previous" "$end")
  runtime=$(sed -n "s/^runtime-version: '\(.*\)'$/\1/p" "$tree/linux/packaging/flatpak/dev.hviid.Verso.yml")
  upgrade='Upgrade with `brew upgrade verso`.'
  is_prerelease "$version" &&
    upgrade='A beta, from the beta channel: `brew install --cask jakobhviid/tap/verso@beta` takes it, and `verso` stays at the last stable release.'
  printf "Verso for x86_64 Linux. Needs GNOME 49's libraries or newer, libadwaita 1.8 and GTK 4.18 "
  printf '(Fedora 43 and newer, Ubuntu 25.10 and 26.04 LTS, Debian 14, Arch); on an older system Verso says so as it '
  printf 'starts, and the AppImage and the Flatpak below run there, without Verso Drive. From the tarball, which Homebrew installs, '
  printf 'Verso Drive needs FUSE 3, and its menu in Files nautilus-python. %s\n\n' "$upgrade"
  printf '**Packages:** `%s` for Fedora 43 and newer (`sudo dnf install ./%s`), and `%s` for Ubuntu 26.04 and ' \
    "$(rpm_of "$version")" "$(rpm_of "$version")" "$(deb_of "$version")"
  printf 'newer and Debian 14 (`sudo apt install ./%s`): Verso with Verso Drive and its menu in Files, which your ' \
    "$(deb_of "$version")"
  printf 'package manager installs with what it needs, and refuses on an older system.\n\n'
  if [ -z "$previous" ]; then
    printf '%s\n\n' "$notes"
  elif [ -n "$notes" ]; then
    printf '## Since %s\n\n%s\n\n' "${previous#v}" "$notes"
  else
    printf 'Since %s: nothing users see changed.\n\n' "${previous#v}"
  fi
  printf '**Flatpak (test build):** `%s` is this release as a Flatpak, without Verso Drive. Install it with ' "$flatpak"
  printf '`flatpak install --user %s` (it fetches the GNOME %s runtime from Flathub) and run it with ' \
    "$flatpak" "$runtime"
  printf '`flatpak run dev.hviid.Verso`. With no keyring in the session, it keeps the sign-in in its own file.\n\n'
  printf '**AppImage:** `%s` is the same Verso, without Verso Drive, for the systems the Flatpak is for, with the ' "$appimage"
  printf 'libraries it needs inside it, the C library included, so it runs on systems as old as Ubuntu 24.04. Make it '
  printf 'executable and run it (`chmod +x %s && ./%s`); it needs FUSE 3 (`fusermount3`, which Ubuntu 24.04 has), or run ' \
    "$appimage" "$appimage"
  printf 'it with `--appimage-extract-and-run`. Videos that need an H.264 or H.265 decoder do not play in it. '
  printf 'AppImage updaters (AppImageUpdate) take its zsync file, `%s.zsync`.\n' "$appimage"
}

# The GitHub repositories a release goes to: this one, which Homebrew's cask and Verso's page download from.
release_repositories() {
  echo "$repository"
}

signed_in_to_github() {
  gh auth status >/dev/null 2>&1 || die "gh is not signed in to GitHub (gh auth login, or GH_TOKEN)"
}

# Run a build step in Fedora 44, against the libraries the tarball is made for: in the toolbox `verso` (AGENTS.md,
# "Development environment"; VERSO_TOOLBOX names another), with the linker overrides a global zig linker needs, or
# directly where this already runs in a container (the toolbox itself, the release workflow's).
in_build_environment() {
  if [ -e /run/.containerenv ] || [ -e /.dockerenv ] || ! command -v toolbox >/dev/null; then
    "$@"
  else
    toolbox run --container "${VERSO_TOOLBOX:-verso}" env \
      VERSO_TARGET_ROOT="${VERSO_TARGET_ROOT:-}" VERSO_BINARIES="${VERSO_BINARIES:-}" TMPDIR="${TMPDIR:-/tmp}" \
      CARGO_TARGET_X86_64_UNKNOWN_LINUX_GNU_LINKER=cc CC_x86_64_unknown_linux_gnu=cc \
      CXX_x86_64_unknown_linux_gnu=c++ AR_x86_64_unknown_linux_gnu=ar \
      bash -c 'cd "$1" && shift && exec "$@"' _ "$PWD" "$@"
  fi
}

# Run a command holding one of the build slots (VERSO_BUILD_SLOTS, 2 by default): an optimised build of Verso holds
# 3 to 4.5 GB in each of its two links, and three at once ran the workstation, with a desktop beside them, out of
# memory. A lane waits here for a slot; the slots are lock files the kernel frees with the process that held one.
with_build_slot() {
  local slots=${VERSO_BUILD_SLOTS:-2} slot handle status=0
  while :; do
    for slot in $(seq 1 "$slots"); do
      exec {handle}>"$slot_dir/slot-$slot.lock"
      if flock -n "$handle"; then
        "$@" || status=$?
        exec {handle}>&-
        return "$status"
      fi
      exec {handle}>&-
    done
    sleep 5
  done
}

# Fedora's lane: the programs built once, in the toolbox, for the tarball, which then the AppImage and the rpm take, so
# the three carry the same programs, which tell from where they run how they were installed (ARCHITECTURE.md, "One
# build for Fedora's files").
build_fedora() {
  with_build_slot in_build_environment linux/packaging/verso-tarball.sh "$1"
  export VERSO_BINARIES=$VERSO_TARGET_ROOT/package/release
  in_build_environment linux/packaging/verso-appimage.sh "$1"
  linux/packaging/verso-packages.sh "$1" rpm
}

# The Flatpak lane: the source archive, then the Flatpak, with flatpak-builder where it is (the release workflow's
# container), else in a container of its own (linux/packaging/verso-flatpak.sh), else none, which build then says.
build_flatpak() {
  local out=$1 cache
  linux/packaging/flatpak/source-archive.sh "$out"
  if command -v flatpak-builder >/dev/null; then
    mkdir "$out/flatpak"
    cp linux/packaging/flatpak/dev.hviid.Verso.yml "$out/verso-source.tar.gz" "$out/flatpak/"
    cd "$out/flatpak"
    # The archive's checksum beside its path, so the kept state takes a changed source for a new one.
    local sum
    sum=$(sha256sum verso-source.tar.gz | cut -d' ' -f1)
    sed -i "s|^\( *\)path: verso-source.tar.gz\$|&\n\1sha256: $sum|" dev.hviid.Verso.yml
    flatpak remote-add --user --if-not-exists flathub "$flathub"
    # A state directory kept between builds (VERSO_FLATPAK_STATE, the release workflow's cache) builds only what
    # changed; without one, everything is built afresh.
    if [ -n "${VERSO_FLATPAK_STATE:-}" ]; then
      cache=(--state-dir="$VERSO_FLATPAK_STATE")
    else
      cache=(--disable-cache)
    fi
    flatpak-builder --user --install-deps-from=flathub --force-clean "${cache[@]}" --repo=repo build \
      dev.hviid.Verso.yml
    flatpak build-bundle repo "$out/$flatpak" dev.hviid.Verso --runtime-repo="$flathub"
  elif command -v podman >/dev/null || command -v docker >/dev/null; then
    linux/packaging/verso-flatpak.sh "$out"
  fi
}

suggest() {
  [ $# -eq 0 ] || usage
  local version tag previous notes
  version=$(ci/version.sh)
  if tag=$(git describe --tags --exact-match --match 'v[0-9]*' HEAD 2>/dev/null); then
    echo "HEAD is $tag already: build it with ci/release.sh build $tag"
    return
  fi
  previous=$(previous_tag HEAD)
  echo "The next release: $version, from $(git log -1 --format='%h %s' HEAD)"
  echo "Tag it with ci/release.sh tag, or ci/release.sh tag VERSION for another number."
  echo
  notes=$(ci/release-notes.sh "$previous" HEAD)
  echo "Its notes, since ${previous:-the first commit}:"
  echo
  printf '%s\n' "${notes:-(nothing users see changed)}"
}

# One of check's steps, timed.
check_step() { printf '%6ss  %s\n' "$SECONDS" "$*"; }

# The contract tests against a lab server of one Immich version on Erebus, warm from its snapshot where it is there,
# reached through a tunnel to this host; the server stays up, warm, for the next release (AGENTS.md, "Testing on
# Erebus"). The lab's scripts run from this checkout, which has Erebus beside it; the tests from the worktree.
check_contract() {
  local version=$1 worktree=$2 name env port=2295
  name=ind-immich-contract-${version//./-}
  env=$root/lab/immich-server/.env.$name.local
  check_step "Immich $version: the contract tests, against $name on Erebus"
  IMMICH_VERSION=$version IMMICH_INSTANCE=$name lab/immich-server/up.sh
  [ -f "$env" ] || IMMICH_INSTANCE=$name lab/immich-server/seed.sh
  IMMICH_INSTANCE=$name SHOWCASE_PORT=$port lab/immich-server/tunnel.sh open
  local status=0
  (cd "$worktree" && in_build_environment env CARGO_TARGET_DIR="$root/target/release-cache/check" bash -c \
    'set -a; . "$1"; set +a; IMMICH_URL=http://127.0.0.1:$2 cargo test -q -p immich-api --tests -- --ignored --test-threads=1' \
    _ "$env" "$port") || status=$?
  IMMICH_INSTANCE=$name SHOWCASE_PORT=$port lab/immich-server/tunnel.sh close
  [ "$status" -eq 0 ] || die "the contract tests failed against Immich $version"
}

# What a release is checked by, on this machine, from a clean worktree of the commit: CI's checks, made the release's
# (ARCHITECTURE.md, "Verso's releases"). The Apple side is checked on the Mac as it is built (mac/release.sh).
check() {
  [ $# -le 1 ] || usage
  local commit worktree=${XDG_CACHE_HOME:-$HOME/.cache}/verso-check/verso
  commit=$(git rev-parse --verify --quiet "${1:-HEAD}^{commit}") || die "no commit ${1:-HEAD} here"
  need_space 10
  echo "Checking $(git log -1 --format='%h %s' "$commit")"
  # A `feat` or `fix` with no platform in its scope reaches every platform's notes, the Mac's update window among
  # them (AGENTS.md, "Versioning"): those since the last tag are listed, to be sure each is for every platform.
  local last unscoped
  if last=$(git describe --tags --abbrev=0 --match 'v[0-9]*' "$commit" 2>/dev/null); then
    unscoped=$(git log --no-merges --format='  %h %s' "$last..$commit" | grep -E '^  [0-9a-f]+ (feat|fix)(\([^)]*\))?!?: ' |
      grep -v -E '^  [0-9a-f]+ [a-z]+\([^)]*(linux|mac|ios|tvos)[^)]*\)' || true)
    [ -z "$unscoped" ] || printf 'For every platform, as their scope names none; scope those that are not:\n%s\n' "$unscoped"
  fi
  git -C "$root" worktree remove --force "$worktree" 2>/dev/null || true
  git -C "$root" worktree prune
  mkdir -p "$(dirname "$worktree")" "$root/target/release-cache/check-darwin" "$root/target/release-cache/check-registry"
  # Its paths written into the trap now: the trap runs after this returns, when its locals are gone.
  trap "git -C '$root' worktree remove --force '$worktree' 2>/dev/null || true" EXIT
  git worktree add --quiet --detach "$worktree" "$commit"
  # The lab's fixture photos, which git leaves out and seed.sh downloads into this checkout: a contract test uploads one.
  ln -s "$root/lab/immich-server/fixtures/cache" "$worktree/lab/immich-server/fixtures/cache"
  SECONDS=0

  check_step "the gate: clippy (warnings are errors), the tests and the translations, in the toolbox"
  (cd "$worktree" && in_build_environment env CARGO_TARGET_DIR="$root/target/release-cache/check" bash -c \
    'cargo clippy -q --workspace --all-targets -- -D warnings && cargo test -q --workspace && python3 po/i18n.py check') ||
    die "the gate failed"

  # Fedora's Rust has no rustup to add the target, so a container with rustup checks it.
  check_step "the portable crates build for macOS (aarch64-apple-darwin), without TLS, in a container with rustup"
  local engine
  engine=$(command -v podman || command -v docker) || die "podman or docker checks the portable crates for macOS"
  "$engine" run --rm --security-opt label=disable -v "$worktree:/src:ro" -v "$root/target/release-cache/check-darwin:/target" \
    -v "$root/target/release-cache/check-registry:/usr/local/cargo/registry" -w /src docker.io/library/rust:1 bash -c \
    'rustup target add aarch64-apple-darwin >/dev/null 2>&1 && CARGO_TARGET_DIR=/target cargo check -q --locked \
       -p immich-api -p verso-core --no-default-features --target aarch64-apple-darwin' ||
    die "the portable crates do not build for macOS"

  local version
  for version in "${contract_versions[@]}"; do check_contract "$version" "$worktree"; done

  mkdir -p "$checked_dir"
  date -u +%Y-%m-%dT%H:%M:%SZ > "$checked_dir/$commit"
  check_step "$(git log -1 --format=%h "$commit") passed: ci/release.sh tag takes it"
}

tag_head() {
  [ $# -le 2 ] || usage
  local suggested version tag last released branch head
  [ -z "$(git status --porcelain)" ] || refuse "the checkout has changes; a release is tagged on a clean HEAD"
  head=$(git rev-parse --verify --quiet "${2:-HEAD}^{commit}") || die "no commit ${2:-HEAD} here"
  # ci/version.sh numbers HEAD; another commit is tagged with the version given.
  suggested=""
  [ "$head" != "$(git rev-parse HEAD)" ] || suggested=$(ci/version.sh)
  version=${1:-$suggested}
  [ -n "$version" ] || die "a commit other than HEAD is tagged with a VERSION: ci/release.sh tag VERSION COMMIT"
  tag=v${version#v}
  version=$(version_of "$tag")
  # A release is tagged on what main holds, a beta on what develop holds (AGENTS.md, "Branches").
  branch=main
  is_prerelease "$version" && branch=develop
  git fetch --quiet origin "$branch"
  git merge-base --is-ancestor "$head" "origin/$branch" ||
    refuse "$(git rev-parse --short "$head") is not on origin/$branch; $tag is tagged on what $branch holds"
  [ -f "$checked_dir/$head" ] ||
    refuse "$(git rev-parse --short "$head") has not passed the release's checks: ci/release.sh check"
  ! git rev-parse --quiet --verify "refs/tags/$tag" >/dev/null || refuse "$tag is there already"
  ! git ls-remote --exit-code --tags origin "refs/tags/$tag" >/dev/null || refuse "$tag is on origin already"
  released=$(git tag --points-at "$head" --list 'v[0-9]*' | grep -v -- - || true)
  [ -z "$released" ] || refuse "$(git rev-parse --short "$head") is released already, as $released"
  is_prerelease "$version" || ships_its_beta "$version" "$head"
  if last=$(git describe --tags --abbrev=0 --match 'v[0-9]*' "$head" 2>/dev/null); then
    above "$version" "${last#v}" || refuse "$version does not come after ${last#v}, the last release's"
  fi
  echo "Tagging $(git log -1 --format='%h %s' "$head") as $tag"
  [ -z "$suggested" ] || [ "$version" = "$suggested" ] || echo "(the suggestion was $suggested)"
  change git tag --sign --message "Verso $version" "$tag" "$head"
  change git push origin "refs/tags/$tag"
  echo "Next: ci/release.sh build $tag (or, with this machine away, gh workflow run release.yml -f tag=$tag)"
}

build() {
  [ $# -eq 1 ] || usage
  # `work` is global: the trap that removes it runs after this returns.
  local tag=$1 version commit previous out built title repositories files release prerelease=()
  version=$(version_of "$tag")
  signed_in_to_github
  need_space 20
  if commit=$(git rev-parse --quiet --verify "refs/tags/$tag^{commit}"); then
    echo "Building $tag ($(git log -1 --format='%h %s' "$commit"))"
  elif [ "$dry_run" = yes ]; then
    commit=$(git rev-parse HEAD)
    echo "No tag $tag yet: building HEAD ($(git log -1 --format='%h %s' HEAD)) as tagging it would number it"
  else
    die "no tag $tag here: fetch it (git fetch origin tag $tag), or make it (ci/release.sh tag)"
  fi
  mapfile -t repositories < <(release_repositories)
  for release in "${repositories[@]}"; do
    if gh release view "$tag" --repo "$release" >/dev/null 2>&1; then
      refuse "$release has a release $tag already; delete its draft to build it again"
    fi
  done

  # A worktree of the tag of its own, so the files are built from exactly what the tag holds; at the same path every
  # time, so Cargo takes Verso's own crates for the same ones from release to release.
  work=${XDG_CACHE_HOME:-$HOME/.cache}/verso-release
  git -C "$root" worktree remove --force "$work/verso" 2>/dev/null || true
  rm -rf "$work"
  git -C "$root" worktree prune
  mkdir -p "$work"
  trap 'git -C "$root" worktree remove --force "$work/verso" 2>/dev/null || true; rm -rf "$work"' EXIT
  git worktree add --quiet --detach "$work/verso" "$commit"
  # The builds outside the worktree, kept between releases, so Cargo builds again only what changed: each lane's in a
  # folder of its own under target/release-cache (the release workflow gives its cache's instead).
  export VERSO_TARGET_ROOT=${VERSO_TARGET_ROOT:-$root/target/release-cache}
  mkdir -p "$VERSO_TARGET_ROOT"
  built=$(cd "$work/verso" && ci/version.sh)
  [ "$built" = "$version" ] || die "the tree at $tag numbers itself $built, not $version"

  out=$root/target/dist/$tag
  rm -rf "$out"
  mkdir -p "$out"
  # Three lanes at once, each with a build folder of its own and a log in target/dist/TAG.logs: Fedora's, whose one
  # build of the programs the tarball, the AppImage and the rpm carry; the deb's, built in Ubuntu against its
  # libraries; and the Flatpak's, from the source archive in its SDK. Two optimised builds run at once (with_build_slot).
  # A lane that fails stops the release, with its log's end.
  local logs=$out.logs lane names=() pids=() failed=()
  rm -rf "$logs"
  mkdir -p "$logs"
  slot_dir=$logs
  start_lane() {
    local name=$1
    shift
    # Its command on a line of its own, so `set -e` stops the lane at its first failure.
    (
      cd "$work/verso"
      SECONDS=0
      "$@"
      echo "the lane took $((SECONDS / 60))m $((SECONDS % 60))s"
    ) > "$logs/$name.log" 2>&1 &
    names+=("$name")
    pids+=($!)
  }
  start_lane fedora build_fedora "$out"
  start_lane deb with_build_slot linux/packaging/verso-packages.sh "$out" deb
  start_lane flatpak with_build_slot build_flatpak "$out"
  echo "Building in three lanes at once; their logs are in $logs"
  for lane in "${!pids[@]}"; do
    if wait "${pids[$lane]}"; then
      echo "  ${names[$lane]}: built, $(tail -1 "$logs/${names[$lane]}.log" | sed 's/^the lane //')"
    else
      echo "  ${names[$lane]}: failed"
      failed+=("${names[$lane]}")
    fi
  done
  for lane in ${failed[@]+"${failed[@]}"}; do
    echo
    echo "The end of $logs/$lane.log:"
    tail -20 "$logs/$lane.log"
  done
  [ ${#failed[@]} -eq 0 ] || die "${failed[*]} failed"
  files=("$out/$tarball" "$out/$appimage" "$out/$(rpm_of "$version")" "$out/$(deb_of "$version")")
  # Where zsyncmake was here, AppImage updaters have their file to read.
  [ ! -e "$out/$appimage.zsync" ] || files+=("$out/$appimage.zsync")
  [ ! -e "$out/$flatpak" ] || files+=("$out/$flatpak")
  previous=$(previous_tag "$commit")
  release_text "$version" "$previous" "$commit" "$work/verso" > "$out/notes.md"
  title="Verso $version (Linux)"
  is_prerelease "$version" && prerelease=(--prerelease)
  echo
  echo "Built into $out:"
  (cd "$out" && sha256sum -- "${files[@]##*/}")
  echo
  echo "The draft release, \"$title\":"
  echo
  cat "$out/notes.md"
  echo
  # The tag is GitHub's here; in the mirror, which holds no code, publishing makes it on its main.
  change gh release create "$tag" --repo "$repository" --draft --verify-tag --title "$title" \
    --notes-file "$out/notes.md" ${prerelease[@]+"${prerelease[@]}"} "${files[@]}"
  for release in "${repositories[@]}"; do
    [ "$release" = "$repository" ] && continue
    change gh release create "$tag" --repo "$release" --draft --target main --title "$title" \
      --notes-file "$out/notes.md" ${prerelease[@]+"${prerelease[@]}"} "${files[@]}"
  done
  if [ ! -e "$out/$flatpak" ]; then
    echo
    echo "No flatpak-builder, podman or docker here, so no Flatpak: build it with linux/packaging/verso-flatpak.sh"
    echo "where podman is, then attach it to every draft before publishing:"
    for release in "${repositories[@]}"; do
      echo "  gh release upload $tag $flatpak --repo $release"
    done
  fi
  echo
  echo "Next: check the draft, installed in the lab's desktop VMs, then ci/release.sh publish $tag"
}

# The cask from stdin with version $2 and sha256 $3 in its `on_$1` part (linux: the tarball; macos: the disk image).
# Each part has a version of its own, as a release carries the Mac only when it was built for it.
cask_at() {
  awk -v part="  on_$1 do" -v version="$2" -v sha="$3" '
    $0 == part { inside = 1 }
    inside && $0 == "  end" { inside = 0 }
    inside && /^    version "[^"]*"$/ { $0 = "    version \"" version "\"" }
    inside && /^    sha256 "[0-9a-f]+"$/ { $0 = "    sha256 \"" sha "\"" }
    { print }'
}

# The cask at version $1 with the tarball's sha256 $2, and the disk image's $3 when the release carries one.
cask_for() {
  if [ -n "$3" ]; then cask_at linux "$1" "$2" | cask_at macos "$1" "$3"; else cask_at linux "$1" "$2"; fi
}

# A cask's text in the tap; for the beta's, where the tap has none yet, the stable one's made the beta's.
cask_text() {
  local file=$1 text
  if text=$(gh api "repos/$tap/contents/$file" --jq .content 2>/dev/null); then
    printf '%s' "$text" | base64 --decode
  elif [ "$file" = "$beta_cask" ]; then
    gh api "repos/$tap/contents/$cask" --jq .content | base64 --decode | beta_cask_of
  else
    die "$tap has no $file"
  fi
}

# The beta channel's cask from the stable one's (stdin): its own name, the channel in its name and description, and a
# livecheck that takes pre-releases.
beta_cask_of() {
  sed -e 's/^cask "verso" do$/cask "verso@beta" do/' \
    -e 's/^  name "Verso for Immich"$/  name "Verso for Immich (beta)"/' \
    -e 's/^  desc "\(.*\) (unofficial)"$/  desc "\1 (unofficial, beta channel)"/' \
    -e '/^  conflicts_with cask: /d' \
    -e 's/strategy :github_latest/strategy :github_releases/'
}

# Each channel's cask names the other as one it conflicts with, as both install the same app; and neither calls the
# build an evaluation build, which is a channel's word for nothing.
cask_channels() {
  local file=$1 other=verso@beta
  [ "$file" = "$beta_cask" ] && other=verso
  # After the livecheck block, where Homebrew's stanza order has it (after name, desc, homepage and livecheck;
  # `brew style` turns it down before them), moved there from wherever it stood: the line is dropped, the blank lines
  # fold to one between stanzas and none before the cask's end (the beta's, made from the stable one's, kept the blank
  # after the line it drops), and the line goes in once, so a second run changes nothing.
  awk -v line="  conflicts_with cask: \"$other\"" '
    $0 == line { next }
    { if ($0 == "" && blank) next; blank = ($0 == ""); kept[++count] = $0 }
    END {
      for (n = 1; n < count; n++) if (kept[n] == "" && kept[n + 1] == "end") dropped[n] = 1
      place = 0
      for (n = 1; n <= count; n++) if (kept[n] == "  livecheck do") {
        for (m = n; m <= count; m++) if (kept[m] == "  end") { place = m; break }
        break
      }
      if (!place) { place = count; while (place > 1 && kept[place] != "end") place--; place-- }
      for (n = 1; n <= count; n++) {
        if (dropped[n]) continue
        print kept[n]
        if (n == place) { print ""; print line }
      }
    }' | sed 's/^      An evaluation build\. /      /'
}

bump_cask() {
  local file=$1 version=$2 sha=$3 mac_sha=${4:-} current at updated clone
  current=$(cask_text "$file")
  at=$(printf '%s\n' "$current" | awk '$0 == "  on_linux do" { inside = 1 } inside && /^    version / { gsub(/[^0-9a-z.~-]/, "", $2); print $2; exit }')
  updated=$(printf '%s\n' "$current" | cask_for "$version" "$sha" "$mac_sha" | cask_channels "$file")
  if [ "$current" = "$updated" ]; then
    echo "The cask is at $version already."
    return
  elif [ "$at" != "$version" ] && ! above "$version" "$at"; then
    echo "The cask is at $at, after $version: it stays."
    return
  fi
  grep -q "^    sha256 \"$sha\"$" <<< "$updated" || die "$tap's $file has no on_linux sha256 line to set; bump it by hand"
  echo "$file's bump, in $tap:"
  diff -u --label "a/$file" --label "b/$file" <(printf '%s\n' "$current") <(printf '%s\n' "$updated") || true
  if [ "$dry_run" = yes ]; then
    echo "dry run, would commit it to $tap's main as \"$(basename "$file" .rb) $version\" and push it"
    return
  fi
  clone=$(mktemp -d)
  gh repo clone "$tap" "$clone/tap" -- --quiet --depth 1
  printf '%s\n' "$updated" > "$clone/tap/$file"
  git -C "$clone/tap" add "$file"
  git -C "$clone/tap" commit --quiet --message "$(basename "$file" .rb) $version" -- "$file"
  git -C "$clone/tap" push --quiet origin HEAD
  rm -rf "$clone"
}

publish() {
  [ $# -eq 1 ] || usage
  local tag=$1 version repositories release draft digest flatpaks appimages packages first_digest="" mac_digest latest=(--latest)
  version=$(version_of "$tag")
  signed_in_to_github
  mapfile -t repositories < <(release_repositories)
  # Every release goes out whole: the same tarball everywhere, the packages, the AppImage and the Flatpak beside it.
  for release in "${repositories[@]}"; do
    draft=$(gh release view "$tag" --repo "$release" --json isDraft --jq .isDraft 2>/dev/null) ||
      die "$release has no release $tag; build it first (ci/release.sh build $tag)"
    digest=$(gh release view "$tag" --repo "$release" --json assets \
      --jq ".assets[] | select(.name == \"$tarball\") | .digest")
    flatpaks=$(gh release view "$tag" --repo "$release" --json assets \
      --jq "[.assets[] | select(.name == \"$flatpak\")] | length")
    appimages=$(gh release view "$tag" --repo "$release" --json assets \
      --jq "[.assets[] | select(.name == \"$appimage\")] | length")
    packages=$(gh release view "$tag" --repo "$release" --json assets --jq "[.assets[] | select(.name ==
      \"$(rpm_of "$version")\" or .name == \"$(deb_of "$version")\")] | length")
    [ -n "$digest" ] || die "$release's $tag has no $tarball"
    [ "$packages" -eq 2 ] || die "$release's $tag lacks $(rpm_of "$version") or $(deb_of "$version")"
    [ "$appimages" -gt 0 ] || die "$release's $tag has no $appimage; build it first (ci/release.sh build $tag)"
    [ "$flatpaks" -gt 0 ] || die "$release's $tag has no $flatpak; attach it first (ci/release.sh build says how)"
    [ -z "$first_digest" ] || [ "$digest" = "$first_digest" ] ||
      die "$release's $tarball is not the one in $repository ($digest, $first_digest)"
    first_digest=$digest
    echo "$release: $tag, $([ "$draft" = true ] && echo a draft || echo published), $tarball $digest"
  done
  is_prerelease "$version" && latest=(--prerelease --latest=false)
  for release in "${repositories[@]}"; do
    if [ "$(gh release view "$tag" --repo "$release" --json isDraft --jq .isDraft)" = true ]; then
      change gh release edit "$tag" --repo "$release" --draft=false "${latest[@]}"
    fi
  done
  mac_digest=$(gh release view "$tag" --repo "${repositories[-1]}" --json assets \
    --jq ".assets[] | select(.name == \"verso-$version.dmg\") | .digest")
  # A beta reaches the beta channel's cask alone; a stable release reaches both, so the beta channel takes it too.
  if is_prerelease "$version"; then
    echo "A beta: verso@beta takes it, and verso stays at the last stable release."
  else
    bump_cask "$cask" "$version" "${first_digest#sha256:}" "${mac_digest#sha256:}"
  fi
  bump_cask "$beta_cask" "$version" "${first_digest#sha256:}" "${mac_digest#sha256:}"
  # Verso's page, its latest.json and Sparkle's feed follow the release; a beta reaches the feed's beta channel.
  change gh workflow run pages.yml --repo "$repository" --ref main
}

# The Mac's disk image on the tag's draft: signed for Sparkle, attached, and the draft's title and notes naming macOS,
# with a macOS section of the Mac's changes (`ci/release-notes.sh --platform mac`) since the last stable Mac release,
# whose users skip the Linux-only ones, for a beta as for a release (`previous_tag`). Sparkle's update window shows it
# (site/build.py).
# The release workflow runs the same.
mac_release() {
  [ $# -eq 3 ] || usage
  local tag=$1 dmg=$2 build=$3 version key previous notes body title
  version=$(version_of "$tag")
  key=${VERSO_SPARKLE_KEY:-$HOME/.config/verso-release/sparkle-ed25519.pem}
  signed_in_to_github
  [ -f "$dmg" ] || die "no disk image at $dmg"
  [ "$(basename "$dmg")" = "verso-$version.dmg" ] || die "$dmg is not verso-$version.dmg"
  gh release view "$tag" --repo "$repository" >/dev/null 2>&1 || die "no release $tag yet: ci/release.sh build $tag first"
  ci/sign-mac-update.sh "$dmg" "$key" "$build"
  change gh release upload "$tag" "$dmg" "$dmg.update" --repo "$repository" --clobber
  previous=$(gh release list --repo "$repository" --limit 50 --json tagName,isDraft,isPrerelease \
    --jq '.[] | select(.isDraft | not) | select(.isPrerelease | not) | .tagName' | while read -r earlier; do
      if gh release view "$earlier" --repo "$repository" --json assets --jq '.assets[].name' | grep -q '\.dmg$'; then
        echo "$earlier"
        break
      fi
    done)
  notes=$(ci/release-notes.sh --platform mac ${previous:+"$previous"} "$tag")
  [ -n "$notes" ] || notes="No changes on the Mac in this version."
  body=$(gh release view "$tag" --repo "$repository" --json body --jq .body)
  case $body in "## macOS"*) echo "The draft names macOS already."; return ;; esac
  title=$(gh release view "$tag" --repo "$repository" --json name --jq .name | sed 's/ (Linux)$/ (Linux and macOS)/')
  printf '## macOS\n\n`verso-%s.dmg`, for macOS 15 or later, signed and notarized; Verso offers it in Check for Updates…, or `brew upgrade --cask verso`.\n\n%s\n\n## Linux\n\n%s\n' \
    "$version" "$notes" "$body" > "$root/target/dist/$tag.mac-notes.md"
  change gh release edit "$tag" --repo "$repository" --title "$title" --notes-file "$root/target/dist/$tag.mac-notes.md"
  echo "The Mac's disk image is on $tag's draft, \"$title\"."
}

# The packaging check before a tag: the files the tarball and the packages lay out, with stand-ins for the programs, in
# the toolbox (whose Nautilus is Fedora's, as the rpm's), against the rpm's %files and each other.
layout() {
  [ $# -eq 0 ] || usage
  local folder=$TMPDIR/layout
  rm -rf "$folder"
  mkdir -p "$folder"
  echo "Laying out the tarball's, the rpm's and the deb's files, building nothing, in $folder"
  in_build_environment bash -c 'set -e
    VERSO_LAYOUT_ONLY=1 linux/packaging/verso-tarball.sh "$1/tarball" > "$1/layout.log" 2>&1
    linux/packaging/verso-packages.sh --layout rpm "$1/rpm" >> "$1/layout.log" 2>&1
    linux/packaging/verso-packages.sh --layout deb "$1/deb" >> "$1/layout.log" 2>&1
    python3 linux/packaging/layout-check.py linux/packaging/rpm/verso.spec \
      "$(pkg-config --variable=extensiondir libnautilus-extension-4)" "$1/rpm" "$1/deb" "$1/tarball/verso"' _ "$folder" || {
    [ ! -f "$folder/layout.log" ] || tail -n 15 "$folder/layout.log"
    die "the packaging check failed"
  }
}

# The stages' steps: each with a log of its own in step_logs, a line when it ends, and a line in the summary.
step_logs=""
steps_failed=no
summary_lines=()
background_steps=()

minutes() { printf '%dm %02ds' $(($1 / 60)) $(($1 % 60)); }

# The lines of a log that say why a step failed, quoted: the compilers', the tools', the scripts' own.
why() {
  [ -f "$1" ] || return 0
  grep -E 'error(:|\[)|^error|[Ee]rror:|FAILED|failed|Traceback|fatal|refused|denied|^ci/[a-z]+\.sh: |^die |panicked' "$1" |
    grep -v -E ' 0 failed|^  +(ok|skipped) ' | tail -n 8 | sed 's/^/            > /'
}

# record NAME STATUS SECONDS: a step's line, and for a failed one the lines that say why.
record() {
  local name=$1 status=$2 took=$3 log=$step_logs/$1.log line
  if [ "$status" -eq 0 ]; then
    line=$(printf '  ok       %-22s %8s  %s' "$name" "$(minutes "$took")" "$log")
  else
    steps_failed=yes
    line=$(printf '  failed   %-22s %8s  %s' "$name" "$(minutes "$took")" "$log")
  fi
  echo "$line"
  summary_lines+=("$line")
  if [ "$status" -ne 0 ]; then
    local reasons
    reasons=$(why "$log")
    [ -z "$reasons" ] || { echo "$reasons"; summary_lines+=("$reasons"); }
  fi
  # A run on the Mac: its own steps' lines, from mac/apple.sh's summary.
  if [ -f "$log" ] && grep -q '^Summary of ' "$log"; then
    local inner
    inner=$(sed -n '/^Summary of /,$p' "$log" | grep -E '^  (ok|failed|skipped) ' | sed 's/^  /           on the Mac: /')
    [ -z "$inner" ] || { echo "$inner"; summary_lines+=("$inner"); }
  fi
}

# planned NAME COMMAND...: in a dry run, what a step would run.
planned() {
  local name=$1
  shift
  printf '  would run  %-22s' "$name"
  printf ' %q' "$@"
  printf '\n'
}

# step NAME COMMAND...: run it once every step before it passed. The command runs in a subshell of its own, started
# in the background and waited for, so `set -e` holds in it (a function run as `f || ...` would lose it) and a `die`
# ends the step, not the stage.
step() {
  local name=$1 start=$SECONDS status=0
  if [ "$dry_run" = yes ]; then planned "$@"; return 0; fi
  shift
  if [ "$steps_failed" = yes ]; then
    printf '  skipped  %s\n' "$name"
    summary_lines+=("$(printf '  skipped  %s' "$name")")
    return 0
  fi
  ("$@") > "$step_logs/$name.log" 2>&1 &
  wait $! || status=$?
  record "$name" "$status" $((SECONDS - start))
}

# start_step NAME COMMAND...: the same, in the background, beside the others started so; wait_steps waits for them.
start_step() {
  local name=$1
  if [ "$dry_run" = yes ]; then planned "$@"; return 0; fi
  shift
  if [ "$steps_failed" = yes ]; then
    printf '  skipped  %s\n' "$name"
    summary_lines+=("$(printf '  skipped  %s' "$name")")
    return 0
  fi
  (
    start=$SECONDS
    status=0
    ("$@") > "$step_logs/$name.log" 2>&1 &
    wait $! || status=$?
    echo "$status $((SECONDS - start))" > "$step_logs/$name.status"
  ) &
  background_steps+=("$name")
  echo "  started  $name"
}

wait_steps() {
  wait
  local name status took
  for name in ${background_steps[@]+"${background_steps[@]}"}; do
    status=1 took=0
    [ ! -f "$step_logs/$name.status" ] || read -r status took < "$step_logs/$name.status"
    record "$name" "$status" "$took"
  done
  background_steps=()
}

# summarize WHAT: the summary, every step's line; fails where a step did.
summarize() {
  echo
  if [ "$dry_run" = yes ]; then
    echo "Dry run of $1: nothing was run."
    return 0
  fi
  echo "Summary of $1, $(minutes "$SECONDS"), its logs in $step_logs:"
  printf '%s\n' "${summary_lines[@]}"
  [ "$steps_failed" = no ]
}

begin_steps() {
  step_logs=$root/target/release-logs/$1
  mkdir -p "$step_logs"
  SECONDS=0
}

# Each platform's last internal build: the commit it was made from, in target/release-state/internal-PLATFORM; where
# none was made here, the last tag's.
state_dir=$root/target/release-state
platforms=(ios tvos mac linux)
internal_base() {
  if [ -f "$state_dir/internal-$1" ]; then
    head -n 1 "$state_dir/internal-$1"
  else
    git describe --tags --abbrev=0 --match 'v[0-9]*' HEAD
  fi
}

# Where a platform's changes are counted from, in words.
since() {
  if [ -f "$state_dir/internal-$1" ]; then
    echo "its last internal build, $(git log -1 --format='%h, %cr' "$2")"
  else
    echo "$2, with no internal build recorded here"
  fi
}

# The Apple targets' sources in ios/project.yml, a line each, "ios PATH" or "tvos PATH", PATH from the repository's
# root; the test targets left out.
apple_sources() {
  awk '/^targets:/ { inside = 1 }
    inside && /^  [A-Za-z0-9_]+:$/ { target = $1 }
    inside && /^    platform:/ { platform = ($2 == "tvOS" ? "tvos" : "ios") }
    inside && /^    [a-zA-Z]+:/ { section = $1 }
    inside && section == "sources:" && target !~ /Tests:$/ && /^      - (path: )?[^ :]+$/ {
      path = $0; sub(/^      - (path: )?/, "", path); print platform, path }' ios/project.yml |
    while read -r platform path; do
      case $path in ../*) path=${path#../} ;; *) path=ios/$path ;; esac
      echo "$platform $path"
    done
}

# The platforms whose Apple targets compile FILE; none where none does.
apple_compiled() {
  awk -v file="$1" 'file == $2 || index(file, $2 "/") == 1 { print $1 }' <<<"$apple_table" | sort -u
}

# The platforms a changed file reaches (AGENTS.md, "Versioning"): shared/ every one; linux/ Linux; mac/ the Mac, and
# the iPhone and the Apple TV where their targets compile it; ios/ those of its targets, both where none compiles it
# (the project, its settings); the catalogs, the platforms of the sources of each text that changed (po/i18n.py
# touched); the docs, the lab, ci/ and the checks none.
platforms_of() {
  case $1 in
    shared/* | Cargo.toml | Cargo.lock | po/i18n.py | THIRD-PARTY-NOTICES.md) echo ios tvos mac linux ;;
    linux/*) echo linux ;;
    mac/build-rust.sh) echo mac ios tvos ;;
    mac/Verso/Tests/* | mac/Verso/check.py | mac/Verso/check-core.sh | mac/apple.sh | mac/apple.command.in | mac/release.sh) ;;
    ios/AppStore/* | ios/tools/* | ios/VersoUITests/* | ios/TVUITests/* | ios/VersoTests/* | ios/release.sh | ios/appstore.py | ios/dev-iphone.*) ;;
    mac/*) echo mac; apple_compiled "$1" ;;
    ios/*)
      local compiled
      compiled=$(apple_compiled "$1")
      echo "${compiled:-ios tvos}"
      ;;
  esac
}

# The sources of the texts whose English or translation changed from BASE to END (po/i18n.py touched, which reads the
# checkout's catalogs): for another commit than HEAD, in a worktree of it, taken away after.
touched_texts() {
  local base=$1 end=$2 folder
  if [ "$(git rev-parse "$end^{commit}")" = "$(git rev-parse HEAD)" ]; then
    python3 -I po/i18n.py touched "$base"
    return
  fi
  folder=$TMPDIR/touched-$(git rev-parse --short "$end")
  git worktree remove --force "$folder" 2>/dev/null || true
  git worktree add --quiet --detach "$folder" "$end"
  (cd "$folder" && python3 -I po/i18n.py touched "$base")
  git worktree remove --force "$folder"
}

# The platforms the changes from BASE to END (HEAD when not given) reach, one a line.
reached_since() {
  local base=$1 end=${2:-HEAD} file
  {
    while read -r file; do
      [ -n "$file" ] || continue
      case $file in
        po/*.po | po/verso.pot) ;;
        *) platforms_of "$file" ;;
      esac
    done < <(git diff --name-only "$base" "$end")
    if grep -q -E '\.pot?$' <<<"$(git diff --name-only "$base" "$end" -- po)"; then
      while read -r file; do platforms_of "$file"; done < <(touched_texts "$base" "$end")
    fi
  } | tr ' ' '\n' | sed '/^$/d' | sort -u
}

# TestFlight's What to Test for PLATFORM: the feat and fix subjects for it from BASE to HEAD (ci/release-notes.sh), in
# whole lines within TestFlight's 4,000 characters, a last line saying how many more did not fit and where they are
# (MORE). SINCE names BASE where nothing is new.
what_to_test() {
  local notes
  notes=$(ci/release-notes.sh --platform "$1" "$2" HEAD | sed -e 's/^### New$/New:/' -e 's/^### Fixed$/Fixed:/' -e '/^$/d')
  [ -n "$notes" ] || { printf 'Nothing new to test on this platform since %s.\n' "${3:-the last build}"; return; }
  printf '%s\n' "$notes" | python3 -Ic '
import sys
lines, more, limit = sys.stdin.read().splitlines(), sys.argv[1], 4000
def tail(at):
    left = sum(1 for rest in lines[at:] if rest.startswith("- "))
    return f"And {left} more: {more}"
kept, size = [], 0
for at, line in enumerate(lines):
    # The line, and room for the last line where any come after it.
    room = len(tail(at + 1)) + 1 if at + 1 < len(lines) else 0
    if size + len(line) + 1 + room > limit:
        while kept and not kept[-1].startswith("- "):
            kept.pop()
            at -= 1
        kept.append(tail(at))
        break
    kept.append(line)
    size += len(line) + 1
print("\n".join(kept))' "${4:-the commits since the last build}"
}

# The Mac's part of an internal build: the checkout copied over, then mac/apple.sh in a Terminal window there.
internal_apple() {
  local run=$1
  shift
  ci/mac.sh sync
  ci/mac.sh run "$run" "$@"
}

# Linux's part of an internal build: the tarball, from the release's kept build, and with `vm` in the GNOME lab VM.
internal_linux() {
  local out=$root/target/dist/internal vm=${GNOME_VM:-ind-gnome-1} erebus
  export VERSO_TARGET_ROOT=${VERSO_TARGET_ROOT:-$root/target/release-cache}
  in_build_environment linux/packaging/verso-tarball.sh "$out"
  [ "$1" = yes ] || return 0
  erebus=${EREBUS_DIR:-$(cd "$root/.." && pwd)/erebus}
  [ "$("$erebus/bin/incus" list --project lab --format csv --columns s "^$vm\$" </dev/null)" = RUNNING ] ||
    die "the GNOME lab VM $vm is not running: lab/gnome-vm/up.sh (the lab-desktop-vm skill)"
  "$erebus/bin/incus" file push --project lab "$out/$tarball" "$vm/root/$tarball" </dev/null
  "$erebus/bin/incus" exec --project lab "$vm" -- sh -c "rm -rf /opt/verso && tar -xzf /root/$tarball -C /opt" </dev/null
  echo "Installed in $vm as /opt/verso"
}

internal() {
  local wanted=() vm=no platform base reached selected=() stamp run notes_args=() apple_args=() rust=no changed built
  for argument in "$@"; do
    case $argument in
      --ios | --tvos | --mac | --linux) wanted+=("${argument#--}") ;;
      --all) wanted=("${platforms[@]}") ;;
      --vm) vm=yes ;;
      *) usage ;;
    esac
  done
  [ -z "$(git status --porcelain)" ] || refuse "the checkout has changes; an internal build is made from a commit"
  # The commit built, whatever is committed while the builds run.
  built=$(git rev-parse HEAD)
  apple_table=$(apple_sources)
  echo "Internal testing of $(git log -1 --format='%h %s' HEAD), Verso $(ci/version.sh):"
  local -A base_of
  for platform in "${platforms[@]}"; do
    base=$(internal_base "$platform")
    base_of[$platform]=$base
    if [ ${#wanted[@]} -gt 0 ]; then
      [[ " ${wanted[*]} " == *" $platform "* ]] && selected+=("$platform")
      continue
    fi
    reached=$(reached_since "$base")
    if grep -qx "$platform" <<<"$reached"; then
      selected+=("$platform")
      echo "  $platform: changed since $(since "$platform" "$base")"
    else
      echo "  $platform: unchanged since $(since "$platform" "$base")"
    fi
  done
  if [ ${#selected[@]} -eq 0 ]; then
    echo "Nothing to build: no platform's program changed since its last internal build."
    return 0
  fi
  echo "Building for: ${selected[*]}"
  # What the checks need: Rust's where Rust changed for any platform built.
  for platform in "${selected[@]}"; do
    changed=$(git diff --name-only "${base_of[$platform]}" HEAD)
    grep -q -E '\.rs$|(^|/)Cargo\.(toml|lock)$|^shared/' <<<"$changed" && rust=yes
  done
  stamp=$(date +%Y%m%d-%H%M%S)
  run=internal-$stamp
  begin_steps "$run"
  step translations python3 -I po/i18n.py check
  [ "$rust" = no ] || step rust-gate in_build_environment bash -c \
    'cargo clippy -q --workspace --all-targets -- -D warnings && cargo test -q --workspace'
  for platform in ios tvos; do
    [[ " ${selected[*]} " == *" $platform "* ]] || continue
    what_to_test "$platform" "${base_of[$platform]}" > "$step_logs/what-to-test-$platform.txt"
    notes_args+=(--put "$step_logs/what-to-test-$platform.txt")
    apple_args+=("--$platform" "--$platform-notes" "mac/build/runs/$run/what-to-test-$platform.txt")
  done
  [[ " ${selected[*]} " != *" mac "* ]] || apple_args=(--check --dev-app ${apple_args[@]+"${apple_args[@]}"})
  if [ ${#apple_args[@]} -gt 0 ]; then
    start_step apple internal_apple "$run" ${notes_args[@]+"${notes_args[@]}"} -- "${apple_args[@]}"
  fi
  [[ " ${selected[*]} " != *" linux "* ]] || start_step linux internal_linux "$vm"
  wait_steps
  if [ "$dry_run" = no ] && [ "$steps_failed" = no ]; then
    mkdir -p "$state_dir"
    for platform in "${selected[@]}"; do
      printf '%s\n%s\n' "$built" "$(date -u +%Y-%m-%dT%H:%M:%SZ)" > "$state_dir/internal-$platform"
    done
  fi
  summarize "internal testing (${selected[*]})"
}

# A run of mac/apple.sh for a tag: the disk image, and the uploads asked for; the disk image copied back into
# target/dist/TAG, and its path and build number written to target/dist/TAG.dmg.
apple_release() {
  local tag=$1 run line path build status=0 argument dmg=no
  shift
  for argument in "$@"; do [ "$argument" != --dmg ] || dmg=yes; done
  run=release-${tag//./}
  ci/mac.sh sync
  # The copy is this checkout, which may have moved past the tag (develop's head, for a release made from its beta's
  # commit): the Mac builds and numbers what the tag holds, then takes this checkout back for the App Store's steps.
  ci/mac.sh sh "git checkout --quiet --force --detach $tag"
  ci/mac.sh run "$run" -- "$@" || status=$?
  # The run's build number, which its disk image and its uploads share, for TestFlight's step.
  [ "$status" -ne 0 ] || ci/mac.sh sh "sed -n 's/^CURRENT_PROJECT_VERSION = //p' mac/build/Version.xcconfig" \
    > "$root/target/dist/$tag.build"
  ci/mac.sh sync
  [ "$status" -eq 0 ] || return "$status"
  [ "$dmg" = yes ] || return 0
  line=$(ci/mac.sh sh "sed -n 's/^dmg //p' mac/build/runs/$run/run.log")
  [ -n "$line" ] || die "the run on the Mac names no disk image"
  read -r path build <<<"$line"
  ci/mac.sh get "$path" "$root/target/dist/$tag"
  echo "$root/target/dist/$tag/$(basename "$path") $build" > "$root/target/dist/$tag.dmg"
}

# The newest published beta of VERSION whose release carries its disk image and the image's Sparkle file; none where
# there is none. A beta of another version cannot lend its image: the app carries its version (and its channel) inside.
beta_with_disk_image() {
  local version=$1 candidate assets
  for candidate in $(git tag --list "v$version-beta.*" --sort=-v:refname); do
    assets=$(gh release view "$candidate" --repo "$repository" --json isDraft,assets \
      --jq 'select(.isDraft | not) | .assets[].name' 2>/dev/null) || continue
    if grep -qx "verso-${candidate#v}.dmg" <<<"$assets" && grep -qx "verso-${candidate#v}.dmg.update" <<<"$assets"; then
      echo "$candidate"
      return
    fi
  done
}

# The disk image of FROM, a beta of the same version whose program for the Mac is this one's, carried to TAG: the same
# bytes under TAG's name, with FROM's build number, which `mac` signs for Sparkle again (the same signature), so a Mac
# on FROM is offered nothing and one on an earlier version gets what FROM tested, without the Mac.
carry_disk_image() {
  local from=$1 tag=$2 folder=$TMPDIR/carry-$2 build
  rm -rf "$folder"
  mkdir -p "$folder" "$root/target/dist/$tag"
  gh release download "$from" --repo "$repository" --dir "$folder" \
    --pattern "verso-${from#v}.dmg" --pattern "verso-${from#v}.dmg.update"
  build=$(sed -n 's/^build=//p' "$folder/verso-${from#v}.dmg.update")
  [ -n "$build" ] || die "$from's verso-${from#v}.dmg.update names no build"
  mv "$folder/verso-${from#v}.dmg" "$root/target/dist/$tag/verso-${tag#v}.dmg"
  echo "$root/target/dist/$tag/verso-${tag#v}.dmg $build" > "$root/target/dist/$tag.dmg"
  echo "$from's disk image, build $build, carried as verso-${tag#v}.dmg"
}

# ios/appstore.py on the Mac, over SSH, with the key's IDs from its mac/.env.local; notes files are put there first.
appstore_on_mac() {
  ci/mac.sh sh "set -a; . mac/.env.local; set +a; python3 ios/appstore.py $(printf '%q ' "$@")"
}

# TestFlight's external groups, with each platform's What to Test: RUN, the build number of the run's uploads (one for
# the disk image and every upload of a run), the platforms uploaded, then every platform to give the groups. A platform
# uploaded in the run gets that build, waited for until App Store Connect has processed it: the newest listed may
# still be the one before, minutes after an upload. Another gets its newest, which its last internal build left.
testflight_external() {
  local folder=mac/build/runs/$1 build=$2 uploaded=" $3 " platform failed=no
  shift 3
  for platform in "$@"; do
    ci/mac.sh put "$step_logs/what-to-test-$platform.txt" "$folder"
    if [[ $uploaded == *" $platform "* && -n $build ]]; then
      appstore_on_mac beta --external --platform "$platform" --build "$build" \
        --what-to-test "$folder/what-to-test-$platform.txt" || failed=yes
    else
      appstore_on_mac beta --external --platform "$platform" --what-to-test "$folder/what-to-test-$platform.txt" ||
        failed=yes
    fi
  done
  [ "$failed" = no ]
}

# The packaging matrix on a tag's packages, signing in to the lab server of the newest Immich the contract tests meet,
# brought up as check brings it up (warm where it is there), so the matrix needs no server of its own.
packaging_matrix() {
  local tag=$1 version=${contract_versions[-1]} name env
  name=ind-immich-contract-${version//./-}
  env=$root/lab/immich-server/.env.$name.local
  IMMICH_VERSION=$version IMMICH_INSTANCE=$name lab/immich-server/up.sh
  [ -f "$env" ] || IMMICH_INSTANCE=$name lab/immich-server/seed.sh
  IMMICH_ENV=$env lab/packaging/matrix.sh --packages "target/dist/$tag"
}

# The Linux and Mac builds of a tag, at once, then the disk image attached, then the matrix and the smoke test at once.
# CARRY, a beta of the same version, lends its disk image (`carry_disk_image`), which was smoke-tested as it came out;
# the Mac is asked only for what is left in the arguments (mac/apple.sh's), and not at all where none are.
build_and_test() {
  local tag=$1 carry=$2 dmg build
  shift 2
  start_step linux "$0" build "$tag"
  [ -z "$carry" ] || start_step mac-carry carry_disk_image "$carry" "$tag"
  [ $# -eq 0 ] || start_step apple apple_release "$tag" "$@"
  wait_steps
  if [ "$dry_run" = yes ]; then
    dmg="target/dist/$tag/verso-${tag#v}.dmg" build=BUILD
  elif [ -f "$root/target/dist/$tag.dmg" ]; then
    read -r dmg build < "$root/target/dist/$tag.dmg"
  fi
  step mac-attach "$0" mac "$tag" "${dmg:-none}" "${build:-none}"
  start_step matrix packaging_matrix "$tag"
  [ -n "$carry" ] || start_step smoke lab/mac-vm/vm.sh smoke "${dmg:-none}"
  wait_steps
}

beta() {
  local publish=yes version number tag previous platform base build apple_args=() uploads=() external=() carry="" last_beta
  for argument in "$@"; do
    case $argument in
      --no-publish) publish=no ;;
      *) usage ;;
    esac
  done
  [ "$(git symbolic-ref --quiet --short HEAD)" = develop ] || refuse "a beta is tagged on develop; this is $(git symbolic-ref --quiet --short HEAD || echo a detached HEAD)"
  [ -z "$(git status --porcelain)" ] || refuse "the checkout has changes; a beta is tagged on a clean HEAD"
  signed_in_to_github
  version=$(ci/version.sh)
  version=${version%%-*}
  # The first beta of a version has no earlier one: grep then finds nothing, which must not end the script.
  number=$(git tag --list "v$version-beta.*" | sed "s/^v$version-beta\\.//" | { grep -E '^[0-9]+$' || true; } | sort -n | tail -n 1)
  tag=v$version-beta.$((${number:-0} + 1))
  previous=$(previous_tag HEAD)
  apple_table=$(apple_sources)
  echo "External testing: $tag, from $(git log -1 --format='%h %s' HEAD); its notes and What to Test since ${previous:-the first commit}"
  # A platform is built only where its program changed. The Mac's disk image of the last beta of this version serves
  # where nothing reached the Mac since: its app carries the version and the beta channel, as this one's would.
  carry=$(beta_with_disk_image "$version")
  if [ -n "$carry" ] && ! grep -qx mac <<<"$(reached_since "$carry")"; then
    echo "  mac: $carry's disk image serves, unchanged since"
  else
    carry=""
    apple_args+=(--dmg)
  fi
  # An App Store platform whose program has not changed since the last stable release keeps its App Store version:
  # nothing is built for it in this version, and the release sends it to no review (`store_platforms`). Otherwise
  # TestFlight's build of the last beta of this version, or of the last internal build, serves where the iPhone's or
  # the Apple TV's program has not changed since: App Store Connect takes the version, not the tag. Its external groups
  # have the last beta's build where nothing reached the platform since that beta.
  last_beta=$(for candidate in $(git tag --list "v$version-beta.*" --sort=-v:refname); do
    published "$candidate" && { echo "$candidate"; break; }
  done)
  for platform in ios tvos; do
    base=$(internal_base "$platform")
    if [ -n "$previous" ] && ! grep -qx "$platform" <<<"$(reached_since "$previous")"; then
      echo "  $platform: unchanged since $previous, whose App Store version it keeps: nothing built or given to testers"
      continue
    fi
    if [ -n "$last_beta" ] && ! grep -qx "$platform" <<<"$(reached_since "$last_beta")"; then
      echo "  $platform: TestFlight's build of $last_beta serves, unchanged since"
    elif [ -f "$state_dir/internal-$platform" ] && ! grep -qx "$platform" <<<"$(reached_since "$base")"; then
      echo "  $platform: TestFlight's internal build of $(git log -1 --format=%h "$base") serves, unchanged since"
    else
      apple_args+=("--$platform")
      uploads+=("$platform")
    fi
    if [[ " ${uploads[*]-} " != *" $platform "* && -n $last_beta ]] && ! grep -qx "$platform" <<<"$(reached_since "$last_beta")"; then
      echo "  $platform: TestFlight's external groups have $last_beta's build, unchanged since"
    else
      external+=("$platform")
    fi
  done
  for platform in mac linux; do
    base=$(internal_base "$platform")
    ! grep -qx "$platform" <<<"$(reached_since "$base")" ||
      echo "  $platform: no internal build since $(git log -1 --format=%h "$base") (ci/release.sh internal --$platform)"
  done
  begin_steps "beta-$tag"
  for platform in ios tvos; do
    what_to_test "$platform" "${previous:-$(git rev-list --max-parents=0 HEAD | tail -n 1)}" \
      "${previous:+Verso ${previous#v}}" "https://github.com/$repository/releases/tag/$tag" \
      > "$step_logs/what-to-test-$platform.txt"
  done
  step check "$0" check
  step layout "$0" layout
  # A platform that changed needs its machine: where the Mac has work and cannot be reached, the beta stops before its
  # tag rather than come out without a platform.
  if [ ${#apple_args[@]} -gt 0 ] || { [ "$publish" = yes ] && [ ${#external[@]} -gt 0 ]; }; then
    step mac-reachable ci/mac.sh sh true
  fi
  step push change git push origin develop
  step tag "$0" tag "${tag#v}"
  build_and_test "$tag" "$carry" ${apple_args[@]+"${apple_args[@]}"}
  if [ "$publish" = yes ]; then
    step publish "$0" publish "$tag"
    if [ ${#external[@]} -gt 0 ]; then
      # The build number of this run's uploads, where it made any.
      build=""
      [ ${#uploads[@]} -eq 0 ] || [ ! -f "$root/target/dist/$tag.build" ] || read -r build < "$root/target/dist/$tag.build"
      step testflight-external testflight_external "release-${tag//./}" "$build" "${uploads[*]-}" "${external[@]}"
    fi
  else
    echo "  not published (--no-publish): ci/release.sh publish $tag, then ios/appstore.py beta --external, publish it"
  fi
  summarize "the beta $tag"
}

# The App Store platforms the release at COMMIT sends to review, in `store`: those whose program changed since the last
# stable release (`last_stable`), or every one where there is none. One that did not change keeps its App Store
# version, as re-sending the same program gives every device an update of nothing and puts it through another review,
# a fresh judgement that may turn it down; Linux and the Mac, with no review, ship every release.
store_platforms() {
  local commit=$1 platform reached
  store=()
  last_stable=$(previous_tag "$commit")
  reached=$([ -z "$last_stable" ] || reached_since "$last_stable" "$commit")
  for platform in ios tvos; do
    if [ -z "$last_stable" ] || grep -qx "$platform" <<<"$reached"; then
      store+=("$platform")
    else
      echo "  $platform: unchanged since $last_stable, whose App Store version it keeps"
    fi
  done
}

stable() {
  local publish=yes beta="" candidate version target store=() last_stable=""
  for argument in "$@"; do
    case $argument in
      --no-publish) publish=no ;;
      *) usage ;;
    esac
  done
  [ -z "$(git status --porcelain)" ] || refuse "the checkout has changes; a release is tagged on a clean HEAD"
  signed_in_to_github
  git fetch --quiet origin main develop
  for candidate in $(git tag --list 'v*-*' --sort=-v:refname); do
    published "$candidate" && { beta=$candidate; break; }
  done
  [ -n "$beta" ] || die "no published beta: a release ships what a beta tested (ci/release.sh beta)"
  version=${beta#v}
  version=${version%%-*}
  # The beta's commit, or develop's head where only what does not ship changed since it (AGENTS.md, "Versioning").
  target=$(git rev-parse "$beta^{commit}")
  if git merge-base --is-ancestor "$target" origin/develop &&
    [ -z "$(git diff --name-only "$target" origin/develop | grep -v -E "$unshipped" || true)" ]; then
    target=$(git rev-parse origin/develop)
  fi
  git merge-base --is-ancestor origin/main "$target" ||
    refuse "main has commits $(git log -1 --format=%h "$target") lacks: it moves only forward to develop's"
  echo "The release: v$version, from $(git log -1 --format='%h %s' "$target"), which $beta tested"
  store_platforms "$target"
  begin_steps "stable-v$version"
  # The beta checked its commit and laid its packages out; a later one differs only in what does not ship, so its
  # packaging lays out the same, and it is checked again only for the record `tag` asks for.
  if [ -f "$checked_dir/$target" ]; then
    echo "  $(git rev-parse --short "$target") passed the release's checks already"
  else
    step check "$0" check "$target"
  fi
  step main change git push origin "$target:refs/heads/main"
  # A release stopped after its tag goes on from it.
  if [ "$(git rev-parse --quiet --verify "refs/tags/v$version^{commit}")" = "$target" ] &&
    git ls-remote --exit-code --tags origin "refs/tags/v$version" >/dev/null; then
    echo "  v$version is on $(git rev-parse --short "$target") already: the release goes on from it"
  else
    step tag "$0" tag "$version" "$target"
  fi
  # A release builds its own disk image: the app carries its update channel, and a beta's follows the beta channel.
  build_and_test "v$version" "" --dmg
  if [ "$publish" = yes ]; then
    step publish "$0" publish "v$version"
    if [ ${#store[@]} -eq 0 ]; then
      echo "  the App Store: no platform changed since ${last_stable:-the last release}, so none is sent to review"
    fi
    for platform in ${store[@]+"${store[@]}"}; do
      step "app-store-listing-$platform" appstore_on_mac push --version "$version" --platform "$platform"
      step "app-review-$platform" appstore_on_mac submit --version "$version" --platform "$platform"
    done
  else
    echo "  not published (--no-publish): ci/release.sh publish v$version, then ios/appstore.py push and submit"
  fi
  summarize "the release v$version"
}

case "${1:-}" in
  "") suggest ;;
  internal) shift; internal "$@" ;;
  beta) shift; beta "$@" ;;
  stable) shift; stable "$@" ;;
  check) shift; check "$@" ;;
  layout) shift; layout "$@" ;;
  tag) shift; tag_head "$@" ;;
  build) shift; build "$@" ;;
  mac) shift; mac_release "$@" ;;
  publish) shift; publish "$@" ;;
  *) usage ;;
esac
