#!/usr/bin/env bash
# Verso's releases (AGENTS.md, "Versioning"; ARCHITECTURE.md, "Verso's releases"), on Vox Nubis's pattern: a build is
# made once, on the maintainer's own machines, and the same files are then published to the beta channel, and later to
# the stable one, nothing built again. A build has a version (the release it is a candidate for, from the tags) and a
# build number (its UTC time to the minute, 202612281530), and nothing names a channel: not the files, the apps, the
# tags or the release names. Each command ends in a line a step, ok or failed, with its time, its log's path and a
# failed step's error lines. Before builds there is internal testing, a platform at a time, which nothing publishes.
#
#   ci/release.sh                the version the next build takes (ci/version.sh) and its notes since the last stable
#                                release
#   ci/release.sh internal [--ios] [--tvos] [--mac] [--linux] [--all] [--vm]
#                                internal testing, no build kept: each platform a change reaches since that platform's
#                                last internal build (target/release-state), or those named. Checks what they need (the
#                                translations; clippy and the tests where Rust changed; check.py for the Mac), then at
#                                once: the iPhone's and the iPad's build and the Apple TV's, uploaded for TestFlight's
#                                internal group with What to Test drafted from the commit subjects since their last;
#                                Verso Dev built and installed on the Mac; Linux's tarball, and with --vm installed in
#                                the GNOME lab VM
#   ci/release.sh build [REF] [--version X.Y.Z] [--vm] [--no-mac] [--no-gate]
#                                a build of REF (default develop), from a clean worktree of its commit, into
#                                target/builds/VERSION-BUILD/: meanwhile on the Mac, in a checkout of the builds' own
#                                there and a Terminal window (ci/mac.sh run), the disk image, signed with Developer ID
#                                and notarized, and the iPhone's and the Apple TV's uploads to TestFlight's internal
#                                group, for a platform whose program changed since the last stable release, unless an
#                                earlier build of the version uploaded the same program; here `check` (the gate, the
#                                portable crates, the contract tests), `layout`, and Linux's files in three lanes (the
#                                tarball, the AppImage and the rpm from one build in the toolbox, the deb in Ubuntu,
#                                the Flatpak in its SDK); then the packaging matrix on the packages and the disk image's
#                                smoke test on a macOS test VM. The version is ci/version.sh's, or --version for one the
#                                commits do not ask for; the build number is the build's UTC time. Both are built into
#                                every platform's programs ("1.4.0 (build 202612281530)") and name the files
#                                (verso-1.4.0-202612281530-x86_64.tar.gz). A manifest (the commit, the version, the
#                                build number, the toolchains, the TestFlight builds, every file's sha256) and the
#                                steps' logs go beside them. --vm then unpacks the tarball in the GNOME lab VM (`vm`);
#                                --no-mac and --no-gate make a build for the lab alone, which `publish` refuses
#   ci/release.sh publish BUILD beta|stable [--notes FILE] [--straight]
#                                the build's files, unchanged (their sha256s held to its manifest) and under the same
#                                names on both channels. BUILD is a build number, VERSION-BUILD, a folder, or
#                                `latest`. beta: the signed tag vX.Y.Z-build.BUILD on its commit (which must be on
#                                origin/develop), a GitHub pre-release "Verso X.Y.Z (build BUILD)" with notes from the
#                                commits (--notes FILE: the whole text, made from a dry run's), the verso@beta cask, the feeds' beta channel (Sparkle's appcast and
#                                beta.json), and the build's TestFlight builds in TestFlight's external groups. stable:
#                                the signed tag vX.Y.Z on the same commit, "Verso X.Y.Z", GitHub's Latest, with the
#                                notes the maintainer approved (docs/releases/X.Y.Z.md, committed on develop; --notes
#                                FILE for another), both casks, the page and its feeds, main moved forward to the
#                                commit (or to develop's head, where only what does not ship changed since), and the
#                                App Store versions of the platforms with a TestFlight build in it sent to App Review
#                                with that build; a build that was not on beta first only with --straight. Both sign
#                                the disk image for Sparkle here (ci/sign-mac-update.sh, VERSO_SPARKLE_KEY, default
#                                ~/.config/verso-release/sparkle-ed25519.pem) and push to the gh-pages branch, which
#                                GitHub Pages serves: a beta the feeds alone, a stable release the page with them
#   ci/release.sh page           the page and its feeds built again from the releases on GitHub and pushed to gh-pages,
#                                for a change to site/ that should not wait for a release
#   ci/release.sh vm [BUILD]     the build's tarball (default the latest) unpacked into /opt/verso in the GNOME lab VM
#                                (GNOME_VM, default ind-gnome-1)
#   ci/release.sh builds         the builds in target/builds, oldest first, and where each was published
#   ci/release.sh check [REF]    check REF (HEAD when not given) from a clean worktree of it: clippy, the tests and the
#                                translations in the toolbox; the portable crates for macOS in a container with rustup;
#                                Immich's contract tests against a lab server of each supported version on Erebus (the
#                                lab-immich-server skill)
#   ci/release.sh layout         the packaging check: the tarball's, the rpm's and the deb's files laid out in the
#                                toolbox, building nothing, against the rpm's %files and each other
#                                (linux/packaging/layout-check.py), in seconds
#
# --dry-run, anywhere on the line, changes nothing outside this checkout: `publish` prints every tag, push, release,
# cask change (as a diff), commit and page it would make in place of making them; `build` and `internal` print their
# steps. The Mac is reached with ci/mac.sh (MAC_HOST, from ci/.env.local); a build has a checkout of its own there
# (VERSO_MAC_CHECKOUT, default Developer/Private/verso-release). The casks are changed in a clone of the tap,
# committed to its main and pushed; VERSO_TAP_DIR names a copy of the tap for a rehearsal (--dry-run alone), changed
# in place. Temporary files go into target/release-tmp unless TMPDIR says otherwise.
set -euo pipefail
here=$PWD
cd "$(dirname "$0")/.."
root=$PWD

repository=jakobhviid/verso
tap=jakobhviid/homebrew-tap
# The two channels' casks (AGENTS.md, "Versioning"): stable's takes the releases, beta's the betas and the releases.
cask=Casks/verso.rb
beta_cask=Casks/verso@beta.rb
# A build's files, named by its version and build number, so two builds of one version never share a name and a
# stable release carries its beta's files under the same names; the packages by their formats' own rules.
tarball_of() { echo "verso-$1-$2-x86_64.tar.gz"; }
bundle_of() { echo "verso-$1-$2-x86_64.flatpak"; }
appimage_of() { echo "verso-$1-$2-x86_64.AppImage"; }
rpm_of() { echo "verso-$1-$2.x86_64.rpm"; }
deb_of() { echo "verso_$1-$2_amd64.deb"; }
disk_image_of() { echo "verso-$1-$2.dmg"; }
sums=SHA256SUMS
# What the Linux scripts make without a build number, renamed by the build: the tarball and the Flatpak.
plain_tarball=verso-x86_64.tar.gz
flatpak=verso-x86_64.flatpak
flathub=https://dl.flathub.org/repo/flathub.flatpakrepo
builds_dir=$root/target/builds
# The Immich versions a release's contract tests run against: the oldest Verso supports (SPEC.md, "Supported
# versions"), the newest 3.x, which Verso keeps working with until Immich v5, and the newest the lab is made for.
# CI's weekly run adds Immich's newest release.
contract_versions=(v3.2.0 v3.4.3 v4.0.0)
# What does not ship: no program, package, app or embedded doc (`verso-service --llm` carries SPEC, ARCHITECTURE,
# WORKFLOWS, README, ROADMAP and PRINCIPLES) holds it. Only these may change between a build's commit and the one main
# moves to for its stable release.
unshipped='^(AGENTS\.md|CLAUDE\.md|DESIGN\.md|CREDITS\.md|SECURITY\.md|\.claude/|\.github/|ci/|lab/|site/|docs/|ios/AppStore/|ios/tools/|ios/VersoUITests/|ios/TVUITests/|mac/Verso/Tests/|mac/Verso/check\.py)'

usage() {
  echo "usage: ci/release.sh [internal [--ios] [--tvos] [--mac] [--linux] [--all] [--vm] |" \
    "build [REF] [--version X.Y.Z] [--vm] [--no-mac] [--no-gate] | publish BUILD beta|stable [--notes FILE]" \
    "[--straight] | page | vm [BUILD] | builds | check [REF] | layout] [--dry-run]" >&2
  exit 2
}

dry_run=no
to_vm=no
with_mac=yes
with_gate=yes
straight=no
given_version=""
notes_file=""
arguments=()
while [ $# -gt 0 ]; do
  case "$1" in
    --dry-run) dry_run=yes ;;
    -h | --help) sed -n '2,/^set /{/^set /d;s/^# \{0,1\}//;p}' "$0"; exit 0 ;;
    --no-mac) with_mac=no ;;
    --no-gate) with_gate=no ;;
    --straight) straight=yes ;;
    --version) given_version=${2:-}; [ -n "$given_version" ] || usage; shift ;;
    --notes) [ -n "${2:-}" ] || usage; notes_file=$(cd "$here" && realpath -m -- "$2"); shift ;;
    --vm) to_vm=yes ;;
    # `internal`'s own.
    --ios | --tvos | --mac | --linux | --all) arguments+=("$1") ;;
    -*) usage ;;
    *) arguments+=("$1") ;;
  esac
  shift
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

# Whether the tag's release is published; where GitHub cannot be asked, it is taken as published.
published() {
  local answer
  answer=$(gh release view "$1" --repo "$repository" --json isDraft --jq .isDraft 2>&1) || {
    [[ $answer == *"not found"* ]] && return 1
    return 0
  }
  [ "$answer" = false ]
}

# The last stable release before COMMIT (or at it, with `at`) whose release was published: a beta is a step towards
# its release, so a build's notes hold all the release will since the last one. A tag whose release was never
# published (a draft, or none) is passed over: what it held reached nobody.
previous_stable() {
  local commit=$1 exclude=(--exclude 'v*-*') tag start="$1^"
  [ "${2:-}" != at ] || start=$commit
  while tag=$(git describe --tags --abbrev=0 --match 'v[0-9]*' ${exclude[@]+"${exclude[@]}"} "$start" 2>/dev/null); do
    published "$tag" && { echo "$tag"; return; }
    exclude+=(--exclude "$tag")
  done
}

# Where a build's notes count from: the last stable release, or before the first one the first published release
# before COMMIT; none where there is neither, whose notes would be the whole history.
notes_base() {
  local commit=$1 tag
  tag=$(previous_stable "$commit")
  [ -z "$tag" ] || { echo "$tag"; return; }
  git rev-parse --quiet --verify "$commit^" >/dev/null || return 0
  for tag in $(git tag --list 'v[0-9]*' --sort=v:refname --merged "$commit^"); do
    published "$tag" && { echo "$tag"; return; }
  done
  return 0
}

suggest() {
  [ $# -eq 0 ] || usage
  local version base notes
  version=$(ci/version.sh)
  echo "The next build of $(git log -1 --format='%h %s' HEAD): $version (ci/release.sh build)"
  base=$(notes_base HEAD)
  notes=$(ci/release-notes.sh "$base" HEAD)
  echo
  echo "Its notes, since ${base:-the first commit}:"
  echo
  printf '%s\n' "${notes:-(nothing users see changed)}"
}

signed_in_to_github() {
  gh auth status >/dev/null 2>&1 || die "gh is not signed in to GitHub (gh auth login, or GH_TOKEN)"
}

# Run a build step in Fedora 44, against the libraries the tarball is made for: in the toolbox `verso` (AGENTS.md,
# "Development environment"; VERSO_TOOLBOX names another), with the linker overrides a global zig linker needs, or
# directly where this already runs in a container (the toolbox itself).
in_build_environment() {
  if [ -e /run/.containerenv ] || [ -e /.dockerenv ] || ! command -v toolbox >/dev/null; then
    "$@"
  else
    toolbox run --container "${VERSO_TOOLBOX:-verso}" env \
      VERSO_TARGET_ROOT="${VERSO_TARGET_ROOT:-}" VERSO_BINARIES="${VERSO_BINARIES:-}" TMPDIR="${TMPDIR:-/tmp}" \
      VERSO_VERSION="${VERSO_VERSION:-}" VERSO_BUILD="${VERSO_BUILD:-}" VERSO_LAYOUT_ONLY="${VERSO_LAYOUT_ONLY:-}" \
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

# The Flatpak lane: the source archive, then the Flatpak, with flatpak-builder where it is, else in a container of its
# own (linux/packaging/verso-flatpak.sh), else none, which build then says.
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
    # A state directory kept between builds (VERSO_FLATPAK_STATE) builds only what changed; without one, everything is
    # built afresh.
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

# What a build is checked by, on this machine, from a clean worktree of the commit: CI's checks, made the release's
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

  check_step "$(git log -1 --format=%h "$commit") passed"
}

# The packaging check before a build: the files the tarball and the packages lay out, with stand-ins for the programs, in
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

# TestFlight's What to Test for PLATFORM: the feat and fix subjects for it from BASE to END (HEAD where not given;
# ci/release-notes.sh), in whole lines within TestFlight's 4,000 characters, a last line saying how many more did not
# fit and where they are (MORE). SINCE names BASE where nothing is new.
what_to_test() {
  local notes
  notes=$(ci/release-notes.sh --platform "$1" "$2" "${5:-HEAD}" | sed -e 's/^### New$/New:/' -e 's/^### Fixed$/Fixed:/' -e '/^$/d')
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
  "$erebus/bin/incus" file push --project lab "$out/$plain_tarball" "$vm/root/$plain_tarball" </dev/null
  "$erebus/bin/incus" exec --project lab "$vm" -- sh -c "rm -rf /opt/verso && tar -xzf /root/$plain_tarball -C /opt" </dev/null
  echo "Installed in $vm as /opt/verso"
}

internal() {
  local wanted=() vm=$to_vm platform base reached selected=() stamp run notes_args=() apple_args=() rust=no changed built
  for argument in "$@"; do
    case $argument in
      --ios | --tvos | --mac | --linux) wanted+=("${argument#--}") ;;
      --all) wanted=("${platforms[@]}") ;;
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

# ios/appstore.py on the Mac, over SSH, with the key's IDs from its mac/.env.local; notes files are put there first.
appstore_on_mac() {
  ci/mac.sh sh "set -a; . mac/.env.local; set +a; python3 ios/appstore.py $(printf '%q ' "$@")"
}

# The packaging matrix on the packages in FOLDER, signing in to the lab server of the newest Immich the contract tests
# meet, brought up as check brings it up (warm where it is there), so the matrix needs no server of its own.
packaging_matrix() {
  local folder=$1 version=${contract_versions[-1]} name env
  name=ind-immich-contract-${version//./-}
  env=$root/lab/immich-server/.env.$name.local
  IMMICH_VERSION=$version IMMICH_INSTANCE=$name lab/immich-server/up.sh
  [ -f "$env" ] || IMMICH_INSTANCE=$name lab/immich-server/seed.sh
  IMMICH_ENV=$env lab/packaging/matrix.sh --packages "$folder"
}

# A clean worktree of COMMIT at PATH, made again each time at the same path, so Cargo takes Verso's own crates for the
# same ones from build to build.
fresh_worktree() {
  local path=$1 commit=$2
  git -C "$root" worktree remove --force "$path" 2>/dev/null || true
  rm -rf "$path"
  git -C "$root" worktree prune
  mkdir -p "$(dirname "$path")"
  git -C "$root" worktree add --quiet --detach "$path" "$commit"
}

# Linux's files of the worktree WORK as VERSION and build BUILD, into OUT, in three lanes at once, each with a log in
# OUT/logs: Fedora's, whose one build of the programs the tarball, the AppImage and the rpm carry (ARCHITECTURE.md, "One
# build for Fedora's files"); the deb's, built in Ubuntu against its libraries; and the Flatpak's, from the source
# archive in its SDK. Two optimised builds run at once (with_build_slot). Then the tarball and the Flatpak named by the
# version and build number, as the others name themselves, and SHA256SUMS of them all.
linux_files() {
  local work=$1 version=$2 build=$3 out=$4 lane names=() pids=() failed=() file
  slot_dir=$out/logs
  start_lane() {
    local name=$1
    shift
    # Its command on a line of its own, so `set -e` stops the lane at its first failure.
    (
      cd "$work"
      SECONDS=0
      "$@"
      echo "the lane took $((SECONDS / 60))m $((SECONDS % 60))s"
    ) > "$out/logs/lane-$name.log" 2>&1 &
    names+=("$name")
    pids+=($!)
  }
  start_lane fedora build_fedora "$out"
  start_lane deb with_build_slot linux/packaging/verso-packages.sh "$out" deb
  start_lane flatpak with_build_slot build_flatpak "$out"
  echo "Building in three lanes at once; their logs are $out/logs/lane-*.log"
  for lane in "${!pids[@]}"; do
    if wait "${pids[$lane]}"; then
      echo "  ${names[$lane]}: built, $(tail -1 "$out/logs/lane-${names[$lane]}.log" | sed 's/^the lane //')"
    else
      echo "  ${names[$lane]}: failed"
      failed+=("${names[$lane]}")
    fi
  done
  for lane in ${failed[@]+"${failed[@]}"}; do
    echo
    echo "The end of $out/logs/lane-$lane.log:"
    tail -20 "$out/logs/lane-$lane.log"
  done
  [ ${#failed[@]} -eq 0 ] || die "${failed[*]} failed"
  [ -f "$out/$flatpak" ] || die "no Flatpak: flatpak-builder, podman or docker builds it"
  mv "$out/$plain_tarball" "$out/$(tarball_of "$version" "$build")"
  mv "$out/$flatpak" "$out/$(bundle_of "$version" "$build")"
  # What the lanes left beside the files: the tarball's tree, the Flatpak's source and its build folder.
  rm -rf "$out/verso" "$out/flatpak" "$out/verso-source.tar.gz"
  for file in $(linux_files_of "$version" "$build"); do
    [ -f "$out/$file" ] || die "the lanes made no $file"
  done
  (cd "$out" && sha256sum $(linux_files_of "$version" "$build") > "$sums")
  cat "$out/$sums"
}

# Linux's files of a build, in the order they are uploaded.
linux_files_of() {
  echo "$(tarball_of "$1" "$2")" "$(appimage_of "$1" "$2")" "$(appimage_of "$1" "$2").zsync" "$(rpm_of "$1" "$2")" \
    "$(deb_of "$1" "$2")" "$(bundle_of "$1" "$2")"
}

# The files of a build that a release carries, in the order they are uploaded: the same names on beta and on stable.
release_files() {
  echo $(linux_files_of "$1" "$2") "$sums" "$(disk_image_of "$1" "$2")" "$(disk_image_of "$1" "$2").update"
}

# The Mac's settings, from ci/.env.local, and the builds' own checkout there, never the everyday one.
mac_environment() {
  if [ -z "${MAC_HOST:-}" ] && [ -f "$root/ci/.env.local" ]; then
    set -a
    # shellcheck source=/dev/null
    . "$root/ci/.env.local"
    set +a
  fi
  [ -n "${MAC_HOST:-}" ] || die "MAC_HOST is not set (ci/.env.local, the mac-dev skill)"
  export MAC_HOST MAC_SSH_OPTIONS="${MAC_SSH_OPTIONS:-}" MAC_CHECKOUT=${VERSO_MAC_CHECKOUT:-Developer/Private/verso-release}
}

# The Mac's part of a build of the worktree WORK, as VERSION and build BUILD, into OUT: the worktree copied to the
# builds' own checkout on the Mac, the signing team and the API key's IDs copied there on the Mac from the everyday
# checkout where it has none (the mac-dev skill), mac/apple.sh in a Terminal window there (ci/mac.sh run) with the
# disk image and the uploads in ARGUMENTS, and the disk image copied back, its sha256 held to the Mac's.
mac_part() {
  local work=$1 version=$2 build=$3 out=$4 run image there here puts=() platform
  shift 4
  image=$(disk_image_of "$version" "$build")
  run=build-$version-$build
  mac_environment
  echo "The Mac's checkout: $MAC_CHECKOUT"
  MAC_SYNC_SOURCE=$work "$root/ci/mac.sh" sync
  "$root/ci/mac.sh" sh 'mkdir -p mac/Config
    [ -f mac/.env.local ] || cp ~/Developer/Private/verso/mac/.env.local mac/.env.local
    [ -f mac/Config/Local.xcconfig ] || cp ~/Developer/Private/verso/mac/Config/Local.xcconfig mac/Config/Local.xcconfig'
  "$root/ci/mac.sh" sh 'echo "macOS $(sw_vers -productVersion)"; DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild -version | head -n 1
    rustc --version' > "$out/logs/mac-toolchain.txt"
  for platform in ios tvos; do
    [ ! -f "$out/what-to-test-$platform.txt" ] || puts+=(--put "$out/what-to-test-$platform.txt")
  done
  "$root/ci/mac.sh" run "$run" ${puts[@]+"${puts[@]}"} -- --dmg --version "$version" --build "$build" "$@"
  "$root/ci/mac.sh" get "mac/build/release/$image" "$out" >/dev/null
  "$root/ci/mac.sh" get "mac/build/runs/$run/run.log" "$TMPDIR" >/dev/null
  mv "$TMPDIR/run.log" "$out/logs/mac-run.log"
  "$root/ci/mac.sh" get "mac/build/runs/$run/dmg.log" "$TMPDIR" >/dev/null
  mv "$TMPDIR/dmg.log" "$out/logs/mac-dmg.log"
  there=$("$root/ci/mac.sh" sh "shasum -a 256 mac/build/release/$image" | cut -d' ' -f1)
  here=$(sha256sum "$out/$image" | cut -d' ' -f1)
  [ "$there" = "$here" ] || die "the disk image copied back is not the Mac's ($here, there $there)"
  grep -q "^built .*$image (signed and notarized)$" "$out/logs/mac-dmg.log" ||
    die "the Mac's log does not say $image was signed and notarized"
  echo "$image, signed and notarized: $here"
}

# The iPhone's and the Apple TV's TestFlight builds for a build of COMMIT as VERSION, a line each into
# OUT/apple.txt (PLATFORM BUILD COMMIT, or PLATFORM - REASON): where the platform's program changed since the last
# stable release, BUILD is the build's own upload, unless an earlier build of the same version uploaded the same
# program, whose number it carries (TestFlight and the App Store take a build of the version, not of the tag); where
# it did not, the App Store keeps its version and nothing is built for it (the version's first build likewise). Says
# which, and leaves in `uploads` the platforms this build uploads.
apple_plan() {
  local commit=$1 version=$2 build=$3 out=$4 platform base earlier line number from
  uploads=()
  base=$(previous_stable "$commit")
  apple_table=$(apple_sources)
  : > "$out/apple.txt"
  for platform in ios tvos; do
    if [ -n "$base" ] && ! grep -qx "$platform" <<<"$(reached_since "$base" "$commit")"; then
      echo "  $platform: unchanged since $base, whose App Store version it keeps: nothing built"
      echo "$platform - unchanged since $base" >> "$out/apple.txt"
      continue
    fi
    line=""
    for earlier in $(find "$builds_dir" -mindepth 2 -maxdepth 2 -name apple.txt -path "*/$version-*" -printf '%h\n' 2>/dev/null | sort -rV); do
      [ -f "$earlier/manifest.json" ] || continue
      read -r _ number from < <(grep "^$platform [0-9]" "$earlier/apple.txt") || continue
      git cat-file -e "$from^{commit}" 2>/dev/null || continue
      if ! grep -qx "$platform" <<<"$(reached_since "$from" "$commit")"; then
        line="$platform $number $from"
        echo "  $platform: the TestFlight build $number of $(basename "$earlier") serves, unchanged since"
      fi
      break
    done
    if [ -z "$line" ]; then
      line="$platform $build $commit"
      uploads+=("$platform")
      echo "  $platform: uploaded as build $build"
    fi
    echo "$line" >> "$out/apple.txt"
  done
}

# What the build is: its commit, version, build number, toolchains, gate, TestFlight builds, and every file's sha256
# and size, as JSON.
write_manifest() {
  local out=$1 commit=$2 ref=$3 version=$4 build=$5 gate=$6 rust fedora runtime
  rust=$(in_build_environment rustc --version 2>/dev/null || echo unknown)
  fedora=$(in_build_environment sh -c '. /etc/os-release && echo "$PRETTY_NAME"' 2>/dev/null || echo unknown)
  runtime=$(sed -n "s/^runtime-version: *//p" linux/packaging/flatpak/dev.hviid.Verso.yml | tr -d "'\"")
  python3 -I - "$out" "$commit" "$ref" "$version" "$build" "$gate" "$rust" "$fedora" "GNOME $runtime" <<'PYTHON'
import hashlib, json, sys
from datetime import datetime, timezone
from pathlib import Path
out, commit, ref, version, build, gate, rust, fedora, runtime = sys.argv[1:]
folder = Path(out)
files = {}
for path in sorted(folder.iterdir()):
    if path.is_file() and path.name not in ("manifest.json", "published"):
        files[path.name] = {"sha256": hashlib.sha256(path.read_bytes()).hexdigest(), "size": path.stat().st_size}
toolchains = {"linux": {"rust": rust, "system": fedora, "flatpak_runtime": runtime}}
mac = folder / "logs" / "mac-toolchain.txt"
if mac.exists():
    toolchains["mac"] = [line for line in mac.read_text().splitlines() if line.strip()]
signing = []
log = folder / "logs" / "mac-dmg.log"
if log.exists():
    signing = [line.strip() for line in log.read_text().splitlines()
               if line.startswith(("notarization", "built ", "Verso.app")) or "source=Notarized" in line
               or ": accepted" in line]
apple = {}
plan = folder / "apple.txt"
if plan.exists():
    for line in plan.read_text().splitlines():
        platform, number, rest = (line.split(" ", 2) + ["", ""])[:3]
        apple[platform] = {"build": number, "commit": rest} if number != "-" else {"build": None, "reason": rest}
manifest = {"commit": commit, "ref": ref, "version": version, "build": build,
            "made": datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"), "gate": gate,
            "toolchains": toolchains, "mac_signing": signing, "testflight": apple, "files": files}
(folder / "manifest.json").write_text(json.dumps(manifest, indent=2) + "\n")
print(json.dumps(manifest, indent=2))
PYTHON
}

# A build's folder by its name (VERSION-BUILD), its path, its build number, or `latest`.
build_folder() {
  local name=${1:-latest} folder
  if [ "$name" = latest ]; then
    folder=$(find "$builds_dir" -mindepth 2 -maxdepth 2 -name manifest.json -printf '%h\n' 2>/dev/null | sort -V | tail -n 1)
  elif [ -d "$here/$name" ] || [ -d "$name" ]; then
    folder=$(cd "$here" && cd "$name" && pwd)
  elif [[ $name =~ ^[0-9]{12}$ ]]; then
    folder=$(find "$builds_dir" -mindepth 1 -maxdepth 1 -type d -name "*-$name" 2>/dev/null | head -n 1)
  else
    folder=$builds_dir/$name
  fi
  [ -n "$folder" ] && [ -f "$folder/manifest.json" ] || die "no build ${name} (ci/release.sh builds lists them)"
  echo "$folder"
}

# A value of a build's manifest: read with python, as jq may not be there.
manifest_value() {
  python3 -I -c 'import json, sys
value = json.load(open(sys.argv[1]))
for key in sys.argv[2:]:
    value = value.get(key, "") if isinstance(value, dict) else ""
print("" if value is None else value if not isinstance(value, (dict, list)) else json.dumps(value))' "$1/manifest.json" "${@:2}"
}

# The build's tarball unpacked into /opt/verso in the GNOME lab VM (the lab-desktop-vm skill).
to_vm() {
  local out=$1 vm=${GNOME_VM:-ind-gnome-1} erebus file
  erebus=${EREBUS_DIR:-$(cd "$root/.." && pwd)/erebus}
  file=$(cd "$out" && ls verso-*-x86_64.tar.gz 2>/dev/null | head -n 1)
  [ -n "$file" ] || die "no tarball in $out"
  [ "$("$erebus/bin/incus" list --project lab --format csv --columns s "^$vm\$" </dev/null)" = RUNNING ] ||
    die "the GNOME lab VM $vm is not running: lab/gnome-vm/up.sh (the lab-desktop-vm skill)"
  "$erebus/bin/incus" file push --project lab "$out/$file" "$vm/root/$file" </dev/null
  "$erebus/bin/incus" exec --project lab "$vm" -- sh -c "rm -rf /opt/verso && tar -xzf /root/$file -C /opt && rm -f /root/$file" </dev/null
  echo "Installed in $vm as /opt/verso"
}

vm() {
  [ $# -le 1 ] || usage
  to_vm "$(build_folder "${1:-latest}")"
}

build() {
  [ $# -le 1 ] || usage
  # `work` is global: the trap that removes it runs after this returns.
  local ref=${1:-develop} commit version build id out gate=passed base platform apple_args=()
  [ "$with_gate" = yes ] || gate=skipped
  if [ "$dry_run" = yes ]; then
    echo "dry run, would build $ref into $builds_dir/VERSION-BUILD:" \
      "$([ "$with_mac" = yes ] && echo "on the Mac the disk image and the TestFlight uploads that changed," || echo 'no disk image,')" \
      "$([ "$with_gate" = yes ] && echo 'check, layout,' || echo 'no checks,') Linux's files," \
      "$([ "$with_gate" = yes ] && echo 'the matrix and the smoke test,') the manifest$([ "$to_vm" = yes ] && echo ', then the tarball on the GNOME VM')"
    return
  fi
  need_space 20
  git fetch --quiet --tags origin 2>/dev/null || echo "origin not reached: the tags here number the build"
  commit=$(git rev-parse --verify --quiet "$ref^{commit}") || die "no commit $ref here"
  work=${XDG_CACHE_HOME:-$HOME/.cache}/verso-release/verso
  # Its paths written into the trap now.
  trap "git -C '$root' worktree remove --force '$work' 2>/dev/null || true" EXIT
  fresh_worktree "$work" "$commit"
  # The commit's own rules number it; a version given (a major the commits do not ask for) holds instead.
  version=${given_version:-$(cd "$work" && ci/version.sh)}
  version=${version%%-*}
  [[ $version =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || die "$version is not a version (X.Y.Z)"
  if git rev-parse --quiet --verify "refs/tags/v$version" >/dev/null &&
    [ "$(git rev-parse "v$version^{commit}")" != "$commit" ]; then
    die "$version is released already (v$version): a build of a later commit is a later version (--version)"
  fi
  # The build number, the UTC minute (202612281530); a second build in one minute waits for the next.
  while :; do
    build=$(date -u +%Y%m%d%H%M)
    id=$version-$build
    out=$builds_dir/$id
    [ -e "$out" ] || break
    sleep 5
  done
  mkdir -p "$out/logs"
  step_logs=$out/logs
  export VERSO_VERSION=$version VERSO_BUILD=$build
  export VERSO_TARGET_ROOT=${VERSO_TARGET_ROOT:-$root/target/release-cache}
  mkdir -p "$VERSO_TARGET_ROOT"
  echo "Building $(git log -1 --format='%h %s' "$commit") as Verso $version (build $build), into $out"
  SECONDS=0
  if [ "$with_mac" = yes ]; then
    apple_plan "$commit" "$version" "$build" "$out"
    base=$(notes_base "$commit")
    for platform in ios tvos; do
      grep -q "^$platform [0-9]" "$out/apple.txt" || continue
      # What to Test since the last stable release, a beta being a step towards it: for the internal group where this
      # build uploads, and for the external groups when it is published to beta.
      what_to_test "$platform" "${base:-$(git rev-list --max-parents=0 "$commit" | tail -n 1)}" \
        "${base:+Verso ${base#v}}" "https://github.com/$repository/releases" "$commit" > "$out/what-to-test-$platform.txt"
      [[ " ${uploads[*]-} " == *" $platform "* ]] || continue
      apple_args+=("--$platform" "--$platform-notes" "mac/build/runs/build-$id/what-to-test-$platform.txt")
    done
    start_step mac mac_part "$work" "$version" "$build" "$out" ${apple_args[@]+"${apple_args[@]}"}
  fi
  if [ "$with_gate" = yes ]; then
    step check "$0" check "$commit"
    step layout "$work/ci/release.sh" layout
  fi
  step linux linux_files "$work" "$version" "$build" "$out"
  wait_steps
  if [ "$with_gate" = yes ]; then
    start_step matrix packaging_matrix "$out"
    [ "$with_mac" = no ] || start_step smoke lab/mac-vm/vm.sh smoke "$out/$(disk_image_of "$version" "$build")"
    wait_steps
  fi
  if [ "$steps_failed" = no ]; then
    step manifest write_manifest "$out" "$commit" "$ref" "$version" "$build" "$gate"
  else
    echo "  not a build: a step failed, so no manifest; its files and logs stay in $out"
  fi
  [ "$to_vm" = no ] || step vm to_vm "$out"
  summarize "the build $id"
}

builds() {
  [ $# -eq 0 ] || usage
  local folder
  for folder in $(find "$builds_dir" -mindepth 2 -maxdepth 2 -name manifest.json -printf '%h\n' 2>/dev/null | sort -V); do
    printf '%-24s %s  gate %-7s %s\n' "$(basename "$folder")" "$(manifest_value "$folder" commit | cut -c1-10)" \
      "$(manifest_value "$folder" gate)" "$( [ -f "$folder/published" ] && tr '\n' ' ' < "$folder/published" || echo 'not published')"
  done
}

# Each file of the build as its manifest says it was made: no file changed since.
held_to_manifest() {
  local out=$1 version=$2 build=$3 file expected actual
  for file in $(release_files "$version" "$build"); do
    [[ $file != *.update ]] || continue
    [ -f "$out/$file" ] || die "the build has no $file"
    expected=$(manifest_value "$out" files "$file" | python3 -I -c 'import json, sys; print(json.loads(sys.stdin.read() or "{}").get("sha256", ""))')
    actual=$(sha256sum "$out/$file" | cut -d' ' -f1)
    [ -n "$expected" ] && [ "$expected" = "$actual" ] || die "$file is not the file the build made ($actual, the manifest $expected)"
  done
  (cd "$out" && sha256sum --check --quiet "$sums") || die "the build's $sums does not match its files"
}

# The disk image signed for Sparkle: an Ed25519 signature over the whole file and the build number, beside it as
# DMG.update (ci/sign-mac-update.sh). The signature is the same each time, so a stable release made from a beta's build
# carries the beta's update file as it was.
sparkle_update() {
  local out=$1 version=$2 build=$3 key dmg fresh
  key=${VERSO_SPARKLE_KEY:-$HOME/.config/verso-release/sparkle-ed25519.pem}
  [ -f "$key" ] || die "no Sparkle key at $key (VERSO_SPARKLE_KEY)"
  dmg=$out/$(disk_image_of "$version" "$build")
  fresh=$TMPDIR/$(basename "$dmg")
  rm -f "$fresh" "$fresh.update"
  ln -s "$dmg" "$fresh"
  ci/sign-mac-update.sh "$fresh" "$key" "$build" >/dev/null
  rm -f "$fresh"
  if [ -f "$dmg.update" ] && ! cmp -s "$dmg.update" "$fresh.update"; then
    rm -f "$fresh.update"
    die "the build's $(basename "$dmg").update differs from the signature made now"
  fi
  mv "$fresh.update" "$dmg.update"
  echo "Signed for Sparkle: $(basename "$dmg").update (build $build)"
}

# A build's beta tag: its version as a pre-release with its build number, v1.4.0-build.202612281530, which sorts
# before v1.4.0 and which ci/version.sh reads as leading to 1.4.0.
beta_tag_of() { echo "v$1-build.$2"; }

# The Mac's notes of a beta: the Mac's changes since the last Mac release before it, beta or stable, so each beta says
# what it brings (ci/release-notes.sh --platform mac).
mac_notes_since() {
  local tag=$1 commit=$2 previous notes
  previous=$(gh release list --repo "$repository" --limit 50 --json tagName,isDraft \
    --jq ".[] | select(.isDraft | not) | select(.tagName != \"$tag\") | .tagName" | while read -r earlier; do
      if gh release view "$earlier" --repo "$repository" --json assets --jq '.assets[].name' | grep -q '\.dmg$'; then
        echo "$earlier"
        break
      fi
    done) || true
  notes=$(ci/release-notes.sh --platform mac "$previous" "$commit")
  printf '%s\n' "${notes:-Since ${previous#v}: nothing on the Mac changed.}"
}

# How each platform installs a build's files, a paragraph each: the Mac's, then Linux's.
mac_install() {
  printf '`%s`, for macOS 15 or later, signed and notarized: open it and drag Verso into Applications.' "$(disk_image_of "$1" "$2")"
}
linux_install() {
  local version=$1 build=$2 runtime tarball bundle appimage rpm deb
  tarball=$(tarball_of "$version" "$build") bundle=$(bundle_of "$version" "$build") appimage=$(appimage_of "$version" "$build")
  rpm=$(rpm_of "$version" "$build") deb=$(deb_of "$version" "$build")
  runtime=$(sed -n "s/^runtime-version: '\(.*\)'$/\1/p" linux/packaging/flatpak/dev.hviid.Verso.yml)
  printf "\`%s\`, which Homebrew installs, needs GNOME 49's libraries or newer, libadwaita 1.8 and GTK 4.18 " "$tarball"
  printf '(Fedora 43 and newer, Ubuntu 25.10 and 26.04 LTS, Debian 14, Arch); on an older system Verso says so as it '
  printf 'starts, and the AppImage and the Flatpak below run there, without Verso Drive. From the tarball, Verso Drive '
  printf 'needs FUSE 3, and its menu in Files nautilus-python.\n\n'
  printf '**Packages:** `%s` for Fedora 43 and newer (`sudo dnf install ./%s`), and `%s` for Ubuntu 26.04 and newer ' \
    "$rpm" "$rpm" "$deb"
  printf 'and Debian 14 (`sudo apt install ./%s`): Verso with Verso Drive and its menu in Files, which your package ' "$deb"
  printf 'manager installs with what it needs, and refuses on an older system. Verso tells of each new version; '
  printf 'Preferences, General, Get Beta Versions also tells of the betas.\n\n'
  printf '**Flatpak (test build):** `%s`, without Verso Drive. Install it with `flatpak install --user %s` (it ' "$bundle" "$bundle"
  printf 'fetches the GNOME %s runtime from Flathub) and run it with `flatpak run dev.hviid.Verso`.\n\n' "$runtime"
  printf '**AppImage:** `%s`, the same Verso without Verso Drive, with the libraries it needs inside it, so it runs ' "$appimage"
  printf 'on systems as old as Ubuntu 24.04: `chmod +x %s && ./%s` (it needs FUSE 3, or `--appimage-extract-and-run`). ' \
    "$appimage" "$appimage"
  printf 'Videos that need an H.264 or H.265 decoder do not play in it. AppImageUpdate takes it to each stable '
  printf 'release with its zsync file.\n\n`%s` holds the checksums of the Linux files. All are for x86_64.' "$sums"
}

# A release's text: for a beta, each platform's way to install it and its changes from the commits (the Mac's since
# the last Mac release, Linux's since the last stable one); for a stable release, the maintainer's notes, then how to
# install it under "Installing" (site/build.py takes the update window's notes from either). The build's number and
# commit end both.
release_text() {
  local channel=$1 tag=$2 version=$3 build=$4 commit=$5 notes=${6:-} base linux_notes
  if [ "$channel" = beta ]; then
    printf '## macOS\n\n%s A beta: `brew install --cask jakobhviid/tap/verso@beta` takes it too, and Verso offers each beta and release after it in Check for Updates… where Settings, General, Get Beta Versions is on.\n\n' \
      "$(mac_install "$version" "$build")"
    mac_notes_since "$tag" "$commit"
    printf '\n## Linux\n\n%s\n\nA beta: `brew install --cask jakobhviid/tap/verso@beta` takes it, and every release after it; `verso` stays at the last stable release.\n\n' \
      "$(linux_install "$version" "$build")"
    base=$(notes_base "$commit")
    linux_notes=$(ci/release-notes.sh --platform linux "$base" "$commit")
    if [ -n "$linux_notes" ]; then printf '### Since %s\n\n%s\n' "${base#v}" "$linux_notes"
    else printf 'Since %s: nothing users see changed.\n' "${base#v}"; fi
  else
    # A title of the notes' own ("# Verso 1.4.0") is the release's title already.
    sed '1{/^# /d}' "$notes" | sed '/./,$!d'
    printf '\n## Installing\n\n### macOS\n\n%s Or `brew install --cask jakobhviid/tap/verso`. Verso offers each release after it in Check for Updates….\n\n' \
      "$(mac_install "$version" "$build")"
    printf '### Linux\n\n%s\n\nWith Homebrew: `brew install jakobhviid/tap/verso`, and `brew upgrade verso`.\n' \
      "$(linux_install "$version" "$build")"
    printf '\n### iPhone, iPad and Apple TV\n\nFrom the App Store once Apple has approved it, and before that in TestFlight.\n'
  fi
  printf '\nVerso %s (build %s), from %s.\n' "$version" "$build" "$(git rev-parse --short "$commit")"
}

# Whether the cask version NEW (VERSION,BUILD) comes after OLD: by the versions, then by the build numbers. A cask's
# version from before builds has none (1.3.1-beta.1), and any build of its release comes after it.
cask_above() {
  local new_version=${1%%,*} new_build=${1#*,} old_version=${2%%,*} old_build=${2#*,}
  [ "$old_build" != "$2" ] || old_build=""
  [ "$new_version" = "$old_version" ] || { above "$new_version" "$old_version"; return; }
  [ -n "$old_build" ] || return 0
  [[ $new_build =~ ^[0-9]+$ && $old_build =~ ^[0-9]+$ ]] && [ "$new_build" -gt "$old_build" ]
}

# Move one cask in the folder TAP to the build on CHANNEL: both parts to `version "VERSION,BUILD"`, its files' URLs
# made from it, with their sha256s (ci/cask.py); says whether it moved.
bump_cask() {
  local folder=$1 file=$2 channel=$3 version=$4 build=$5 linux_sha=$6 mac_sha=$7 current at updated
  current=$(cat "$folder/$file") || die "the tap has no $file"
  at=$(printf '%s\n' "$current" | awk '$0 == "  on_linux do" { inside = 1 } inside && !found && /^    version / { gsub(/[^0-9a-z.,~-]/, "", $2); print $2; found = 1 }')
  updated=$(python3 -I ci/cask.py "$folder/$file" --version "$version" "$build" --channel "$channel" --linux "$linux_sha" \
    --mac "$mac_sha") || die "the tap's $file could not be moved; move it by hand"
  if [ "$current" = "$updated" ]; then
    echo "$file is at $version,$build already."
    return 1
  elif [ -n "$at" ] && [ "$at" != "$version,$build" ] && ! cask_above "$version,$build" "$at"; then
    echo "$file is at $at, after $version,$build: it stays."
    return 1
  fi
  echo "$file, moved:"
  diff -u --label "a/$file" --label "b/$file" <(printf '%s\n' "$current") <(printf '%s\n' "$updated") || true
  printf '%s\n' "$updated" > "$folder/$file"
}

# The casks a publish moves, in a clone of the tap, committed to its main and pushed: a beta the beta channel's alone,
# a stable release both, so the beta channel takes it too. With VERSO_TAP_DIR (a rehearsal, --dry-run alone) that copy
# of the tap is changed in place and nothing is committed; a dry run without it changes a clone and drops it.
bump_casks() {
  local channel=$1 version=$2 build=$3 linux_sha=$4 mac_sha=$5 folder clone="" files=("$beta_cask") file moved=()
  [ "$channel" = beta ] || files=("$cask" "$beta_cask")
  if [ -n "${VERSO_TAP_DIR:-}" ]; then
    folder=$VERSO_TAP_DIR
    echo "VERSO_TAP_DIR is set: the casks in $folder are changed in place, and nothing is committed."
  else
    clone=$(mktemp -d)
    gh repo clone "$tap" "$clone/tap" -- --quiet --depth 1
    folder=$clone/tap
  fi
  for file in "${files[@]}"; do
    if bump_cask "$folder" "$file" "$channel" "$version" "$build" "$linux_sha" "$mac_sha"; then moved+=("$file"); fi
  done
  if [ -n "${VERSO_TAP_DIR:-}" ] || [ ${#moved[@]} -eq 0 ]; then
    [ -z "$clone" ] || rm -rf "$clone"
    return
  fi
  # The tap's README lists every cask; its own script keeps the list (the tap's CI fails a change that leaves it behind).
  [ ! -f "$folder/scripts/gen-readme.py" ] || (cd "$folder" && python3 -I scripts/gen-readme.py >/dev/null)
  for file in "${moved[@]}"; do
    if [ "$dry_run" = yes ]; then
      echo "dry run, would commit $file to the tap's main as \"$(basename "$file" .rb) $version (build $build)\""
      continue
    fi
    git -C "$folder" add "$file" README.md
    git -C "$folder" commit --quiet --message "$(basename "$file" .rb) $version (build $build)"
  done
  change git -C "$folder" push --quiet origin HEAD
  rm -rf "$clone"
}

# Verso's page and its feeds (site/build.py: Sparkle's appcast, latest.json and beta.json) from the published
# releases, pushed to the gh-pages branch, which GitHub Pages serves. A dry run builds them with the release it would
# publish added (its update file read from the build), prints the feed's item for it, and pushes nothing.
publish_pages() {
  local tag=$1 out=$2 version=$3 build=$4 channel=$5 notes=$6 title=$7 site=$TMPDIR/site releases=$TMPDIR/releases.json
  local image
  image=$(disk_image_of "$version" "$build")
  gh api "repos/$repository/releases?per_page=30" > "$releases"
  if [ "$dry_run" = yes ]; then
    python3 -I - "$releases" "$tag" "$out" "$channel" "$notes" "$title" "$repository" $(release_files "$version" "$build") <<'PYTHON'
import json, sys
from datetime import datetime, timezone
from pathlib import Path
releases_file, tag, out, channel, notes, title, repository, *names = sys.argv[1:]
releases = [release for release in json.loads(Path(releases_file).read_text()) if release["tag_name"] != tag]
download = f"https://github.com/{repository}/releases/download/{tag}/"
assets = []
for name in names:
    path = Path(out) / name
    # The update file is read from the build, as it is not on GitHub yet.
    url = path.as_uri() if name.endswith(".update") else download + name
    assets.append({"name": name, "size": path.stat().st_size, "browser_download_url": url})
releases.insert(0, {"tag_name": tag, "name": title, "draft": False, "prerelease": channel == "beta",
                    "published_at": datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
                    "html_url": f"https://github.com/{repository}/releases/tag/{tag}",
                    "body": Path(notes).read_text(), "assets": assets})
Path(releases_file).write_text(json.dumps(releases))
PYTHON
  fi
  python3 -I site/build.py "$releases" "$site"
  echo "Sparkle's feed, the build's item:"
  python3 -I - "$site/appcast.xml" "$tag" "$image" <<'PYTHON'
import re, sys
from pathlib import Path
text = Path(sys.argv[1]).read_text()
items = re.findall(r"    <item>.*?</item>\n", text, re.S)
mine = [item for item in items if f"/{sys.argv[2]}/{sys.argv[3]}" in item]
for item in mine:
    print(re.sub(r"<description><!\[CDATA\[.*?\]\]></description>", "<description>(the update window's notes)</description>", item, flags=re.S), end="")
if not mine:
    sys.exit("the feed has no item for the release")
print(f"({len(items)} item(s) in the feed)")
PYTHON
  echo "The feeds: latest.json $(cat "$site/latest.json"), beta.json $(cat "$site/beta.json")"
  # A beta changes the feeds alone: the page shows what a stable release is, and site/ may hold a page meant for the
  # next one.
  if [ "$channel" = beta ]; then
    push_pages "$site" "The feeds for $tag" appcast.xml latest.json beta.json
  else
    push_pages "$site" "The page for $tag"
  fi
}

# The built page in SITE committed to the gh-pages branch as MESSAGE and pushed (`publish`, `page`); with ONLY, those
# files of it alone, the rest of the branch kept. A dry run shows what would change and pushes nothing.
push_pages() {
  local site=$1 message=$2 pages remote name
  shift 2
  remote=$(git remote get-url origin)
  pages=$(mktemp -d)
  if git ls-remote --exit-code --heads origin gh-pages >/dev/null 2>&1; then
    git clone --quiet --depth 1 --branch gh-pages "$remote" "$pages/site"
  else
    echo "No gh-pages branch on origin yet: this publish makes it, with the whole page."
    git init --quiet --initial-branch gh-pages "$pages/site"
    git -C "$pages/site" remote add origin "$remote"
    set --
  fi
  if [ $# -gt 0 ]; then
    for name in "$@"; do cp "$site/$name" "$pages/site/$name"; done
  else
    find "$pages/site" -mindepth 1 -maxdepth 1 ! -name .git -exec rm -rf {} +
    cp -R "$site/." "$pages/site/"
  fi
  # Served as it is, with no Jekyll in between.
  touch "$pages/site/.nojekyll"
  git -C "$pages/site" add -A
  if git -C "$pages/site" diff --cached --quiet; then
    echo "The page is as it was."
  elif [ "$dry_run" = yes ]; then
    echo "dry run, would commit the page as \"$message\" to gh-pages:"
    git -C "$pages/site" diff --cached --stat | sed 's/^/  /'
    echo "dry run, would run: git push origin gh-pages"
  else
    git -C "$pages/site" commit --quiet --message "$message"
    git -C "$pages/site" push --quiet origin gh-pages
    echo "The page is on gh-pages: $message."
  fi
  rm -rf "$pages"
}

# The page and the feeds built again from the releases as they are on GitHub, and pushed: for a change to site/ that
# should not wait for the next release.
page() {
  [ $# -eq 0 ] || usage
  local site=$TMPDIR/site releases=$TMPDIR/releases.json
  gh api "repos/$repository/releases?per_page=30" > "$releases"
  python3 -I site/build.py "$releases" "$site"
  push_pages "$site" "The page, built again at $(git rev-parse --short HEAD)"
}

# The build's TestFlight builds on CHANNEL, on the Mac through the everyday checkout, copied from here first, as the
# App Store's texts are develop's (ios/appstore.py): beta gives them to TestFlight's external groups with the build's
# What to Test, stable fills in the App Store versions and sends them to App Review with them. A platform the build
# has no TestFlight build for (unchanged since the last stable release) is named and left as it is. Returns failure
# where any platform's step failed, after trying them all.
publish_apple() {
  local out=$1 channel=$2 version=$3 tag=$4 platform number reason failed=no folder=mac/build/runs/publish-${4//./}
  change ci/mac.sh sync >/dev/null
  for platform in ios tvos; do
    number=$(manifest_value "$out" testflight "$platform" build)
    if [ -z "$number" ]; then
      reason=$(manifest_value "$out" testflight "$platform" reason)
      echo "  $platform: no TestFlight build in this build (${reason:-not built}), so nothing to give"
      continue
    fi
    if [ "$channel" = beta ]; then
      echo "  $platform: build $number to TestFlight's external groups"
      if [ -f "$out/what-to-test-$platform.txt" ]; then
        change ci/mac.sh put "$out/what-to-test-$platform.txt" "$folder"
        change appstore_on_mac beta --external --platform "$platform" --build "$number" \
          --what-to-test "$folder/what-to-test-$platform.txt" || failed=yes
      else
        change appstore_on_mac beta --external --platform "$platform" --build "$number" || failed=yes
      fi
    else
      echo "  $platform: version $version with build $number, to App Review"
      change appstore_on_mac push --version "$version" --platform "$platform" || { failed=yes; continue; }
      change appstore_on_mac submit --version "$version" --platform "$platform" --build "$number" || failed=yes
    fi
  done
  [ "$failed" = no ]
}

publish() {
  [ $# -eq 2 ] || usage
  local name=$1 channel=$2 out version build commit tag beta_tag latest title text dmg_sha linux_sha file assets target
  case $channel in beta | stable) ;; *) usage ;; esac
  out=$(build_folder "$name")
  version=$(manifest_value "$out" version)
  build=$(manifest_value "$out" build)
  commit=$(manifest_value "$out" commit)
  signed_in_to_github
  [ -z "${VERSO_TAP_DIR:-}" ] || [ "$dry_run" = yes ] ||
    die "VERSO_TAP_DIR names a copy of the tap, for a rehearsal (--dry-run): unset it to publish"
  [ "$(manifest_value "$out" gate)" = passed ] || die "the build $(basename "$out") did not pass the gate (built with --no-gate)"
  [ -f "$out/$(disk_image_of "$version" "$build")" ] || die "the build $(basename "$out") has no disk image (built with --no-mac)"
  held_to_manifest "$out" "$version" "$build"
  git fetch --quiet --tags origin develop main
  git cat-file -e "$commit^{commit}" 2>/dev/null || die "no commit $commit here"
  if ! git merge-base --is-ancestor "$commit" origin/develop; then
    [ "$dry_run" = yes ] || die "$(git rev-parse --short "$commit") is not on origin/develop: push develop first"
    echo "dry run: $(git rev-parse --short "$commit") is not on origin/develop, where a real publish stops"
  fi
  if git ls-remote --exit-code --tags origin "refs/tags/v$version" >/dev/null 2>&1; then
    die "$version is released already (v$version)"
  fi
  dmg_sha=$(sha256sum "$out/$(disk_image_of "$version" "$build")" | cut -d' ' -f1)
  linux_sha=$(sha256sum "$out/$(tarball_of "$version" "$build")" | cut -d' ' -f1)
  beta_tag=$(beta_tag_of "$version" "$build")
  if [ "$channel" = beta ]; then
    ! git ls-remote --exit-code --tags origin "refs/tags/$beta_tag" >/dev/null 2>&1 ||
      die "the build $(basename "$out") is on beta already, as $beta_tag"
    tag=$beta_tag
    title="Verso $version (build $build)"
    latest=(--prerelease --latest=false)
    echo "Publishing the build $(basename "$out") ($(git log -1 --format='%h %s' "$commit")) to beta, as $tag"
  else
    # The notes the maintainer approved: docs/releases/VERSION.md, here or on origin/develop (they may come after the
    # build's commit), unless --notes names another file.
    if [ -z "$notes_file" ]; then
      notes_file=$TMPDIR/notes-approved-$version.md
      if [ -f "$root/docs/releases/$version.md" ]; then
        cp "$root/docs/releases/$version.md" "$notes_file"
      elif ! git show "origin/develop:docs/releases/$version.md" > "$notes_file" 2>/dev/null; then
        rm -f "$notes_file"
        die "a stable release takes the notes the maintainer approved: docs/releases/$version.md (or --notes FILE)"
      fi
      echo "Its notes: docs/releases/$version.md"
    fi
    [ -f "$notes_file" ] || die "no notes file $notes_file"
    if git ls-remote --exit-code --tags origin "refs/tags/$beta_tag" >/dev/null 2>&1 && published "$beta_tag"; then
      echo "The build was on beta as $beta_tag."
    elif [ "$straight" = yes ]; then
      echo "The build was never on beta: straight to stable, as asked (--straight)."
    else
      die "the build $(basename "$out") was never on beta: publish it there first, or say --straight"
    fi
    # main moves only forward to develop's commits: to the build's, or to develop's head where only what does not ship
    # changed since it.
    target=$commit
    if git merge-base --is-ancestor "$commit" origin/develop &&
      [ -z "$(git diff --name-only "$commit" origin/develop | grep -v -E "$unshipped" || true)" ]; then
      target=$(git rev-parse origin/develop)
    fi
    if git rev-parse --quiet --verify origin/main >/dev/null; then
      git merge-base --is-ancestor origin/main "$target" ||
        die "main has commits $(git rev-parse --short "$target") lacks: it moves only forward to develop's"
    fi
    tag=v$version
    title="Verso $version"
    latest=(--latest)
    echo "Publishing the build $(basename "$out") ($(git log -1 --format='%h %s' "$commit")) to stable, as $tag"
  fi
  sparkle_update "$out" "$version" "$build"
  text=$TMPDIR/notes-$tag.md
  if [ "$channel" = beta ] && [ -n "$notes_file" ]; then
    # A beta's text as given: a dry run's, with a commit subject put in words for the people who use Verso.
    [ -f "$notes_file" ] || die "no notes file $notes_file"
    cp "$notes_file" "$text"
  else
    release_text "$channel" "$tag" "$version" "$build" "$commit" "$notes_file" > "$text"
  fi
  echo
  echo "The release, \"$title\", its notes:"
  echo
  sed 's/^/  | /' "$text"
  echo
  echo "Its files, as the build made them:"
  local files=()
  for file in $(release_files "$version" "$build"); do
    files+=("$out/$file")
    printf '  %s  %s\n' "$(sha256sum "$out/$file" | cut -d' ' -f1)" "$file"
  done
  echo
  change git tag --sign --message "Verso $version (build $build)" "$tag" "$commit"
  change git push origin "refs/tags/$tag"
  # A draft first, its files' sha256s held to the build's, then published.
  change gh release create "$tag" --repo "$repository" --verify-tag --draft --title "$title" --notes-file "$text" \
    "${files[@]}"
  if [ "$dry_run" = no ]; then
    assets=$(gh release view "$tag" --repo "$repository" --json assets --jq '.assets[] | .name + " " + .digest')
    for file in $(release_files "$version" "$build"); do
      grep -q -x "$file sha256:$(sha256sum "$out/$file" | cut -d' ' -f1)" <<<"$assets" ||
        die "$tag's draft has a $file that is not the build's; the draft stays, unpublished"
    done
  fi
  change gh release edit "$tag" --repo "$repository" --draft=false "${latest[@]}"
  [ "$channel" = beta ] || change git push origin "$target:refs/heads/main"
  echo
  bump_casks "$channel" "$version" "$build" "$linux_sha" "$dmg_sha"
  echo
  publish_pages "$tag" "$out" "$version" "$build" "$channel" "$text" "$title"
  echo
  local apple=ok
  publish_apple "$out" "$channel" "$version" "$tag" || apple=failed
  [ "$dry_run" = yes ] || printf '%s %s %s\n' "$channel" "$tag" "$(date -u +%Y-%m-%dT%H:%M:%SZ)" >> "$out/published"
  echo
  echo "$([ "$dry_run" = yes ] && echo 'Dry run: nothing was published. ')The build $(basename "$out") on $channel as $tag."
  [ "$apple" = ok ] || die "a TestFlight or App Store step failed (above); ios/appstore.py on the Mac takes it again"
}

case "${1:-}" in
  "") suggest ;;
  internal) shift; internal "$@" ;;
  build) shift; build "$@" ;;
  publish) shift; publish "$@" ;;
  page) shift; page "$@" ;;
  vm) shift; vm "$@" ;;
  builds) shift; builds "$@" ;;
  check) shift; check "$@" ;;
  layout) shift; layout "$@" ;;
  *) usage ;;
esac
