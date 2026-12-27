#!/usr/bin/env bash
# Build Verso on the Mac as it is released (ARCHITECTURE.md, "Verso on the Mac", "Signing for release"): the bridge for
# both Mac architectures, the app archived and signed with Developer ID, notarized and stapled, in a disk image that
# is signed, notarized and stapled in turn. On the maintainer's Mac it runs in a Terminal window, where the login
# keychain is open (the mac-dev skill), started by mac/apple.sh.
#
#   mac/release.sh [--unsigned | --not-notarized]
#
# The bridge is built for the Mac first, unless VERSO_BRIDGE_BUILT says it is built already (mac/apple.sh builds it once
# for the disk image and the iPhone's and the Apple TV's uploads).
#
# The version and the build number are VERSO_VERSION and VERSO_BUILD where the release gives them (mac/apple.sh), the
# same as the Linux files', which build-rust.sh hands to Xcode; else ci/version.sh's and none in the name. --unsigned
# builds the same disk image without signing or notarizing it, as CI does on every branch.
# --not-notarized signs it but skips the notary service, to check the signing on the Mac that built it.
#
# Signed, it reads from the environment:
#   TEAM_ID                         the Apple Developer Program team
#   APP_PROFILE, EXTENSION_PROFILE  the names of the app's and Verso Drive's Developer ID provisioning profiles,
#                                   installed, as CI has them (the widget needs none: it shares no Keychain group). Without them, Xcode signs automatically and makes the
#                                   profiles itself, which needs a Mac whose Xcode is signed in to the team.
#   NOTARY_PROFILE                  a notarytool keychain profile (`xcrun notarytool store-credentials`), or
#   NOTARY_KEY, NOTARY_KEY_ID, NOTARY_ISSUER   an App Store Connect API key (.p8 path) and its IDs
#
# The result: mac/build/release/verso-VERSION-BUILD.dmg (verso-VERSION.dmg without VERSO_BUILD)
set -euo pipefail
cd "$(dirname "$0")"

usage() { echo "usage: mac/release.sh [--unsigned | --not-notarized]" >&2; exit 2; }
[ $# -le 1 ] || usage
version=${VERSO_VERSION:-$(../ci/version.sh)}
signed=yes
notarized=yes
case "${1:-}" in
  "") ;;
  --unsigned) signed=no; notarized=no ;;
  --not-notarized) notarized=no ;;
  *) usage ;;
esac

out=build/release
archive="$out/Verso.xcarchive"
app_name="Verso.app"
dmg="$out/verso-$version${VERSO_BUILD:+-$VERSO_BUILD}.dmg"
rm -rf "$out"
mkdir -p "$out"

if [ "$signed" = yes ]; then
  : "${TEAM_ID:?TEAM_ID is the Apple Developer Program team}"
  if [ -n "${APP_PROFILE:-}" ]; then
    : "${EXTENSION_PROFILE:?EXTENSION_PROFILE goes with APP_PROFILE}"
    style=manual
    provisioning=()
  else
    style=automatic
    provisioning=(-allowProvisioningUpdates)
  fi
fi
if [ "$notarized" = yes ]; then
  if [ -n "${NOTARY_KEY:-}" ]; then
    notary=(--key "$NOTARY_KEY" --key-id "${NOTARY_KEY_ID:?}" --issuer "${NOTARY_ISSUER:?}")
  else
    notary=(--keychain-profile "${NOTARY_PROFILE:?NOTARY_PROFILE or NOTARY_KEY is needed to notarize}")
  fi
fi
if [ "$signed" = yes ]; then
  # The certificate by its fingerprint, so a Mac that also holds development certificates signs with the right one.
  identity=$(security find-identity -v -p codesigning | awk -v team="($TEAM_ID)" \
    '/"Developer ID Application: / && index($0, team) { print $2; exit }')
  [ -n "$identity" ] || { echo "no Developer ID Application certificate of team $TEAM_ID in the keychain" >&2; exit 1; }
fi

# Send a file to Apple's notary service and wait; on a refusal, print the service's log, which names each problem.
notarize() {
  local result status submission
  result=$(xcrun notarytool submit "$1" "${notary[@]}" --wait --output-format json)
  status=$(plutil -extract status raw -o - - <<<"$result")
  submission=$(plutil -extract id raw -o - - <<<"$result")
  echo "notarization of $(basename "$1"): $status ($submission)"
  if [ "$status" != Accepted ]; then
    xcrun notarytool log "$submission" "${notary[@]}" >&2 || true
    exit 1
  fi
}

[ -n "${VERSO_BRIDGE_BUILT:-}" ] || ./build-rust.sh release
(cd Verso && xcodegen --quiet)
# The app's offline checks first, as a release is checked on the machines it is built on (ci/release.sh check has
# Linux's side): about a minute.
(cd Verso && python3 check.py)

# The archive is universal: the Release configuration builds both architectures, and the bridge has both.
settings=()
if [ "$signed" = no ]; then
  settings+=(CODE_SIGNING_ALLOWED=NO)
elif [ "$style" = manual ]; then
  settings+=(DEVELOPMENT_TEAM="$TEAM_ID" CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY="Developer ID Application"
    APP_PROFILE="$APP_PROFILE" EXTENSION_PROFILE="$EXTENSION_PROFILE" OTHER_CODE_SIGN_FLAGS=--timestamp)
else
  # Signed for development here; the export below signs it again with Developer ID.
  settings+=(DEVELOPMENT_TEAM="$TEAM_ID")
fi
# ${array[@]+...}: macOS's bash 3.2 calls an empty array unbound under `set -u`.
xcodebuild archive -quiet -project Verso/Verso.xcodeproj -scheme Verso -configuration Release \
  -destination 'generic/platform=macOS' -archivePath "$archive" ${provisioning[@]+"${provisioning[@]}"} "${settings[@]}"

if [ "$signed" = yes ]; then
  # Export signs the app and Verso Drive again for distribution, each with its own Developer ID profile: the Keychain
  # group they share is an entitlement only a profile grants (TN3125). The widget is signed with the certificate alone.
  if [ "$style" = manual ]; then
    profiles="<key>provisioningProfiles</key><dict>
    <key>dev.hviid.Verso</key><string>$APP_PROFILE</string>
    <key>dev.hviid.Verso.Drive</key><string>$EXTENSION_PROFILE</string></dict>"
  else
    profiles=""
  fi
  cat >"$out/export.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>method</key><string>developer-id</string>
  <key>signingStyle</key><string>$style</string>
  <key>teamID</key><string>$TEAM_ID</string>
  <key>signingCertificate</key><string>Developer ID Application</string>
  $profiles
</dict>
</plist>
EOF
  xcodebuild -exportArchive -quiet -archivePath "$archive" -exportPath "$out/export" \
    -exportOptionsPlist "$out/export.plist" ${provisioning[@]+"${provisioning[@]}"}
  app="$out/export/$app_name"
  codesign --verify --deep --strict "$app"
  if [ "$notarized" = yes ]; then
    # The app is notarized and stapled first, so a copy taken out of the disk image passes Gatekeeper offline too.
    ditto -c -k --keepParent "$app" "$out/app.zip"
    notarize "$out/app.zip"
    xcrun stapler staple -q "$app"
  fi
else
  app="$archive/Products/Applications/$app_name"
fi

# Every language build-rust.sh made from po/ is in Verso Drive, whose Finder actions are named from it, and every
# language offered is in the app, its widget and Verso Drive (ARCHITECTURE.md, "Translations").
drive="$app/Contents/PlugIns/VersoDrive.appex"
for table in build/Localization/Drive/*.lproj; do
  language=$(basename "$table")
  [ -f "$drive/Contents/Resources/$language/Localizable.strings" ] || { echo "Verso Drive lacks $language/Localizable.strings" >&2; exit 1; }
done
for table in build/Localization/App/*.lproj; do
  language=$(basename "$table")
  for bundle in "$app" "$drive" "$app/Contents/PlugIns/VersoWidget.appex"; do
    [ -f "$bundle/Contents/Resources/$language/Verso.strings" ] || { echo "$(basename "$bundle") lacks $language/Verso.strings" >&2; exit 1; }
  done
done

# The disk image: the app beside a link to Applications, to drag it onto.
stage="$out/disk"
mkdir -p "$stage"
ditto "$app" "$stage/$app_name"
ln -s /Applications "$stage/Applications"
hdiutil create -quiet -volname "Verso" -srcfolder "$stage" -fs HFS+ -format UDZO -ov "$dmg"

if [ "$signed" = yes ]; then
  codesign --sign "$identity" --timestamp "$dmg"
fi
if [ "$notarized" = yes ]; then
  notarize "$dmg"
  xcrun stapler staple -q "$dmg"
  # What Gatekeeper decides on a downloaded copy: both must say "Notarized Developer ID".
  spctl --assess --type open --context context:primary-signature --verbose=2 "$dmg"
  spctl --assess --type execute --verbose=2 "$app"
fi
if [ "$notarized" = yes ]; then state="signed and notarized"; elif [ "$signed" = yes ]; then state="signed, not notarized"
else state=unsigned; fi
echo "built $dmg ($state)"
