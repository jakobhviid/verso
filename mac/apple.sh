#!/usr/bin/env bash
# The Apple builds of a release, on the maintainer's Mac (the release skill). Signing reaches the login keychain only in
# the maintainer's session, so this runs in a Terminal window there, started from the workstation by `ci/mac.sh run`
# through a command file made from mac/apple.command.in; ci/mac.sh reads its output back over SSH. Each step's output
# goes to a log of its own in the run's folder, and the run ends in a summary: a line a step, ok, failed or skipped,
# with a failed step's error lines quoted.
#
#   mac/apple.sh RUN [--check] [--dev-app] [--dmg | --dmg-not-notarized] [--ios [--ios-notes FILE]]
#                    [--tvos [--tvos-notes FILE]] [--version X.Y.Z] [--build NUMBER]
#
#   RUN                  the run's name: its logs go into mac/build/runs/RUN
#   --check              the Mac app's offline checks (mac/Verso/check.py), with the bridge they link
#   --dev-app            Verso Dev, built signed, installed as /Applications/Verso Dev.app and started
#                        (mac/Verso/dev-app.sh)
#   --dmg                the disk image, signed with Developer ID and notarized (mac/release.sh, which runs check.py
#                        first); the summary names it and its app's build number in a line `dmg PATH BUILD`
#   --dmg-not-notarized  the same, signed but not notarized, for the test VM
#   --ios, --tvos        the iPhone's and the iPad's build, the Apple TV's, uploaded to App Store Connect
#                        (ios/release.sh)
#   --ios-notes FILE, --tvos-notes FILE
#                        then the uploaded build's What to Test, the text in FILE, for TestFlight's internal group,
#                        once App Store Connect lists the build (ios/appstore.py beta)
#   --version, --build   the version and the build number the disk image and the uploads are built as (ci/release.sh
#                        build gives its own, which its Linux files carry too); else ci/version.sh's version, and one
#                        number for the run, its UTC time to the minute, which the disk image and the uploads share
#
# A failed step skips the steps after it. The bridge is built once, release, for every platform the disk image and the
# uploads need (mac/build-rust.sh), before them; Verso Dev builds its own, debug, before that.
#
# Reads from the environment, else from the git-ignored mac/.env.local (KEY=value lines): ASC_KEY_ID and ASC_ISSUER_ID,
# the App Store Connect API key's IDs, whose AuthKey_<ASC_KEY_ID>.p8 is in ~/.appstoreconnect/private_keys/; it
# notarizes and uploads. The team is mac/Config/Local.xcconfig's DEVELOPMENT_TEAM. macOS's bash is 3.2: no
# associative arrays here, and no empty array expanded bare.
set -uo pipefail
cd "$(dirname "$0")/.." || exit 1

usage() {
  echo "usage: mac/apple.sh RUN [--check] [--dev-app] [--dmg | --dmg-not-notarized] [--ios [--ios-notes FILE]]" \
    "[--tvos [--tvos-notes FILE]] [--version X.Y.Z] [--build NUMBER]" >&2
  exit 2
}
[ $# -ge 1 ] || usage
run=$1
shift
case $run in -* | */* | "") usage ;; esac
check=no dev_app=no dmg=no ios=no tvos=no ios_notes="" tvos_notes=""
while [ $# -gt 0 ]; do
  case $1 in
    --check) check=yes ;;
    --dev-app) dev_app=yes ;;
    --dmg) dmg=notarized ;;
    --dmg-not-notarized) dmg=signed ;;
    --ios) ios=yes ;;
    --tvos) tvos=yes ;;
    --ios-notes) ios_notes=${2:?--ios-notes FILE}; shift ;;
    --tvos-notes) tvos_notes=${2:?--tvos-notes FILE}; shift ;;
    --version) export VERSO_VERSION=${2:?--version X.Y.Z}; shift ;;
    --build) export VERSO_BUILD=${2:?--build NUMBER}; shift ;;
    *) usage ;;
  esac
  shift
done

folder=mac/build/runs/$run
mkdir -p "$folder"
# One version and build number for the release builds of the run: the disk image and the uploads are the same build.
# Verso Dev, before them, takes none, so its core is not built again each minute.
if [ "$dmg" != no ] || [ "$ios" = yes ] || [ "$tvos" = yes ]; then
  export VERSO_VERSION=${VERSO_VERSION:-$(ci/version.sh)}
  export VERSO_BUILD=${VERSO_BUILD:-$(date -u +%Y%m%d%H%M)}
fi
export DEVELOPER_DIR=${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}
if [ -f mac/.env.local ]; then
  set -a
  # shellcheck source=/dev/null
  . mac/.env.local
  set +a
fi
TEAM_ID=$(sed -n 's/^DEVELOPMENT_TEAM *= *//p' mac/Config/Local.xcconfig 2>/dev/null | tr -d ' ')
export TEAM_ID
key=$HOME/.appstoreconnect/private_keys/AuthKey_${ASC_KEY_ID:-none}.p8

results=()
failed=no
SECONDS=0

took() { printf '%dm %02ds' $(($1 / 60)) $(($1 % 60)); }

# The lines of a log that say why a step failed: the compilers', xcodebuild's, Python's and the scripts' own.
why() {
  grep -E 'error:|error[[:space:]]|\*\* [A-Z ]+ FAILED \*\*|FAILED|Traceback|fatal|[Nn]o such file|not found|denied|Error' "$1" |
    grep -v -E '^[[:space:]]*$' | tail -n 8
}

# step NAME COMMAND...: run it with its output in the run's NAME.log, once every step before it passed.
step() {
  local name=$1 log="$folder/$1.log" start=$SECONDS status=0
  shift
  if [ "$failed" = yes ]; then
    results+=("skipped  $name")
    echo "== $name: skipped, as a step before it failed"
    return 1
  fi
  echo "== $name: started at $(date +%H:%M:%S), its log $log"
  "$@" > "$log" 2>&1 || status=$?
  if [ "$status" -eq 0 ]; then
    results+=("ok       $name ($(took $((SECONDS - start))))  $log")
    echo "== $name: ok ($(took $((SECONDS - start))))"
  else
    failed=yes
    results+=("failed   $name ($(took $((SECONDS - start))), exit $status)  $log")
    echo "== $name: failed, exit $status ($(took $((SECONDS - start))))"
  fi
  return "$status"
}

need_key() {
  [ -n "${ASC_KEY_ID:-}" ] && [ -n "${ASC_ISSUER_ID:-}" ] ||
    { echo "ASC_KEY_ID and ASC_ISSUER_ID are not set: put them in mac/.env.local" >&2; return 1; }
  [ -f "$key" ] || { echo "no $key" >&2; return 1; }
}

bridge() {
  local platforms=()
  [ "$ios" = yes ] && platforms+=(--ios)
  [ "$tvos" = yes ] && platforms+=(--tvos)
  mac/build-rust.sh release ${platforms[@]+"${platforms[@]}"}
}

disk_image() {
  need_key || return 1
  local option=()
  [ "$dmg" = signed ] && option=(--not-notarized)
  # The Developer ID profiles go to this build alone: as environment, xcodebuild would take them as build settings
  # of the iPhone's build too.
  env VERSO_BRIDGE_BUILT=1 APP_PROFILE="Verso Provisioning Profile" EXTENSION_PROFILE="Verso Drive Provisioning Profile" \
    NOTARY_KEY="$key" NOTARY_KEY_ID="$ASC_KEY_ID" NOTARY_ISSUER="$ASC_ISSUER_ID" mac/release.sh ${option[@]+"${option[@]}"}
}

upload() {
  need_key || return 1
  VERSO_BRIDGE_BUILT=1 ios/release.sh "$@"
}

# testflight PLATFORM NOTES: the build just uploaded, for the internal group, with its What to Test.
testflight() {
  need_key || return 1
  local build
  build=$(sed -n 's/^CURRENT_PROJECT_VERSION = //p' mac/build/Version.xcconfig)
  python3 ios/appstore.py beta --platform "$1" --build "$build" --what-to-test "$2"
}

echo "mac/apple.sh $run: $(git log -1 --format='%h %s' 2>/dev/null), Verso ${VERSO_VERSION:-$(ci/version.sh 2>/dev/null)}${VERSO_BUILD:+ (build $VERSO_BUILD)}"
[ -n "$TEAM_ID" ] || { echo "no DEVELOPMENT_TEAM in mac/Config/Local.xcconfig"; failed=yes; results+=("failed   the team: no DEVELOPMENT_TEAM in mac/Config/Local.xcconfig"); }
# The checks link the bridge: built first, as Verso Dev's is (debug, with the iPhone's slices where this Mac builds
# them), so Verso Dev's own build of it after finds it built.
mac_checks() {
  local slices=()
  ! grep -q '^aarch64-apple-ios-sim$' <<<"$(rustup target list --installed 2>/dev/null)" || slices=(--ios)
  mac/build-rust.sh debug ${slices[@]+"${slices[@]}"} || return 1
  (cd mac/Verso && python3 check.py)
}

[ "$check" = no ] || step check mac_checks
[ "$dev_app" = no ] || step dev-app env -u VERSO_VERSION -u VERSO_BUILD mac/Verso/dev-app.sh
if [ "$dmg" != no ] || [ "$ios" = yes ] || [ "$tvos" = yes ]; then
  step bridge bridge
fi
dmg_line=""
if [ "$dmg" != no ] && step dmg disk_image; then
  build=$(/usr/libexec/PlistBuddy -c 'Print CFBundleVersion' mac/build/release/export/Verso.app/Contents/Info.plist)
  dmg_line="dmg mac/build/release/verso-$VERSO_VERSION-$VERSO_BUILD.dmg $build"
fi
[ "$ios" = no ] || step ios upload
[ "$tvos" = no ] || step tvos upload --tvos
# After both uploads, so App Store Connect has had the time of the second to list the first.
[ "$ios" = no ] || [ -z "$ios_notes" ] || step ios-testflight testflight ios "$ios_notes"
[ "$tvos" = no ] || [ -z "$tvos_notes" ] || step tvos-testflight testflight tvos "$tvos_notes"

echo
echo "Summary of $run, $(took $SECONDS):"
for line in ${results[@]+"${results[@]}"}; do
  echo "  $line"
  case $line in
    failed*)
      log=${line##* }
      [ -f "$log" ] && why "$log" | sed 's/^/      > /'
      ;;
  esac
done
[ -z "$dmg_line" ] || echo "$dmg_line"
[ "$failed" = no ]
