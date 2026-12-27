#!/usr/bin/env bash
# Run and check a Mac build of Verso on a macOS test VM (the mac-test-vm skill): put a build on it, start it, look
# at it and drive it, from Linux. There are two, shared with Vox Nubis's agents through a lock each: MAC_VM=1 (the
# default) or MAC_VM=2 picks one, and `lease` takes a free one's lock first. Coordinates are those of `shot`'s
# pictures, which are the screen's points halved, and `ui` prints elements' centres in the same ones, so a point read
# off either is what `click` takes.
#
#   lab/mac-vm/vm.sh lease HOLDER [--wait MIN]    take a free VM's lock (only MAC_VM's, if set), skipping one that does
#                                                 not answer, and print its number; --wait: try for MIN minutes
#   lab/mac-vm/vm.sh release HOLDER               give MAC_VM's lock back, if HOLDER holds it
#   lab/mac-vm/vm.sh locks                        each VM's lock: who holds it, or free
#   lab/mac-vm/vm.sh status                       reachable, its lock, which Verso apps are installed and running
#   lab/mac-vm/vm.sh install-release [TAG]        a release's disk image into /Applications (default: the latest)
#   lab/mac-vm/vm.sh install-mac [APP]            an app from the maintainer's Mac (default /Applications/Verso Dev.app;
#                                                 one of `mac/Verso/dev-app.sh --build-only` is in Developer/Private/
#                                                 verso/mac/Verso/build/DevData/Build/Products/Debug/Verso Dev.app)
#   lab/mac-vm/vm.sh install FILE                 a local .app, .zip of one, or .dmg
#   lab/mac-vm/vm.sh start [APP] [-- ARGS...]     open it in the session (default Verso; a name or a path)
#   lab/mac-vm/vm.sh quit [APP]                   quit it, by signal
#   lab/mac-vm/vm.sh reset                        quit every Verso app, delete them and all they keep, the account too
#   lab/mac-vm/vm.sh smoke DMG                    a release's disk image checked, on a VM it leases (waiting up to
#                                                 SMOKE_WAIT minutes, default 30, for one): reset, Gatekeeper's verdict
#                                                 on it as downloaded, installed, Gatekeeper's verdict on the app, started, signed
#                                                 in to Immich's demo (its Try the Demo button), or where the demo refuses
#                                                 the sign-in it publishes to the lab server (SMOKE_LAB, default
#                                                 ind-immich-srv, through a tunnel to the VM, typed as a person does), the
#                                                 welcome gone through, Settings opened through Verso's MCP server; a line
#                                                 a step, and one screenshot's path
#   lab/mac-vm/vm.sh shot [NAME]                  a screenshot into $VM_SHOTS (default ~/.cache/verso-vmshot, and
#                                                 ~/.cache/verso-vmshot-2 for the second VM); prints its path
#   lab/mac-vm/vm.sh window [APP] [NAME]          the same, of the app's front window alone
#   lab/mac-vm/vm.sh ui [APP]                     the app's accessibility tree: role "label" @x,y
#   lab/mac-vm/vm.sh press LABEL [APP]            press the first element whose label contains LABEL
#   lab/mac-vm/vm.sh mcp TOOL [JSON] [APP]        call a tool of Verso's MCP server (`mcp tools` lists them); a picture
#                                                 it answers is fetched into $VM_SHOTS and its path printed
#   lab/mac-vm/vm.sh click X Y | dclick X Y | rclick X Y | move X Y | drag X1 Y1 X2 Y2
#   lab/mac-vm/vm.sh scroll X Y [STEPS]           scroll at a point, STEPS of 30 pixels (default 10; negative: up)
#   lab/mac-vm/vm.sh type TEXT                    type it into whatever has focus
#   lab/mac-vm/vm.sh key KEY...                   press keys: return, tab, esc, space, delete, arrow-down, ...
#   lab/mac-vm/vm.sh combo MODS KEY               a shortcut: `combo cmd ,`, `combo cmd,shift n`
#   lab/mac-vm/vm.sh log [MINUTES] [PREDICATE]    the unified log (default: 5 minutes of Verso's subsystems, info level)
#   lab/mac-vm/vm.sh sh COMMAND...                anything else, in a login shell there
#
# Env, from the git-ignored lab/mac-vm/.env.local: MAC_VM_HOST (user@address of the first VM), MAC_VM_2_HOST (the
# second's), MAC_VM_KEY. MAC_HOST (user@address) and MAC_SSH_OPTIONS reach the maintainer's Mac for install-mac, from
# there or else from ci/.env.local.
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=/dev/null
[ -f "$here/.env.local" ] && . "$here/.env.local"
# shellcheck source=/dev/null
[ -n "${MAC_HOST:-}" ] || { [ -f "$here/../../ci/.env.local" ] && . "$here/../../ci/.env.local"; } || true
# vm_host N: the address of test VM N.
vm_host() {
  case $1 in
    1) printf '%s' "${MAC_VM_HOST:?MAC_VM_HOST is not set: see lab/mac-vm/.env.local and the mac-test-vm skill}" ;;
    2) printf '%s' "${MAC_VM_2_HOST:?MAC_VM_2_HOST is not set: see lab/mac-vm/.env.local and the mac-test-vm skill}" ;;
  esac
}
# lock_dir N: test VM N's lock, shared with Vox Nubis's agents: a directory made with mkdir, which is atomic, holding a
# file `owner` that names the holder; only the holder removes it.
lock_dir() { if [ "$1" = 1 ]; then echo /tmp/vox-mac-lock; else echo "/tmp/vox-mac-lock-$1"; fi; }
vm=${MAC_VM:-1}
case $vm in
  1 | 2) ;;
  *) echo "MAC_VM is 1 or 2, not $vm" >&2; exit 2 ;;
esac
host=$(vm_host "$vm")
key=${MAC_VM_KEY:-~/.ssh/id_ed25519_verso_mac_vm}
key=${key/#\~/$HOME}
if [ "$vm" = 1 ]; then shots=${VM_SHOTS:-$HOME/.cache/verso-vmshot}; else shots=${VM_SHOTS:-$HOME/.cache/verso-vmshot-$vm}; fi
# One connection, kept for ten minutes, so each step costs a round trip and not a handshake.
ssh_options=(-i "$key" -o IdentitiesOnly=yes -o BatchMode=yes -o ConnectTimeout=10 -o ServerAliveInterval=30
  -o ControlMaster=auto -o "ControlPath=$HOME/.ssh/cm-verso-vm-%C" -o ControlPersist=10m)

# remote COMMAND: run it in a login zsh on the VM (Homebrew's tools on the PATH).
remote() { ssh "${ssh_options[@]}" "$host" "zsh -lc $(printf '%q' "$1")" </dev/null; }
# quote WORD...: each word quoted for the remote shell.
quote() { printf '%q ' "$@"; }
# app_path NAME_OR_PATH: an app's path on the VM.
app_path() {
  case $1 in
    /*) printf '%s' "$1" ;;
    *.app) printf '/Applications/%s' "$1" ;;
    *) printf '/Applications/%s.app' "$1" ;;
  esac
}
# input ACTION...: cliclick's actions, then a short wait; a cliclick that exits at once loses its last events (a
# Return typed so never arrives).
input() { remote "cliclick $* w:300"; }
# limited SECONDS COMMAND: a remote command line that is stopped after SECONDS (macOS has no timeout(1)).
limited() { printf "perl -e 'alarm shift; exec @ARGV' %s %s" "$1" "$2"; }
# points X Y: a picture's coordinates as the screen's points.
points() { printf '%d,%d' $(( $1 * 2 )) $(( $2 * 2 )); }
# picture REMOTE_PNG NAME: shrink it to the screen's points halved, fetch it, print where it is.
picture() {
  mkdir -p "$shots"
  local name=${2:-$(date +%H%M%S)}
  remote "width=\$(osascript -l JavaScript -e 'ObjC.import(\"AppKit\"); \$.NSScreen.mainScreen.frame.size.width');
    sips --resampleWidth \$(( width / 2 )) -s format jpeg $1 --out /tmp/verso-shot.jpg >/dev/null && rm $1"
  scp -q "${ssh_options[@]}" "$host:/tmp/verso-shot.jpg" "$shots/$name.jpg"
  printf '%s\n' "$shots/$name.jpg"
}
# install_bundle REMOTE_PATH: put a .app, a .zip of one or a .dmg already on the VM into /Applications.
install_bundle() {
  remote "set -e; file=$(quote "$1"); cd /tmp
    case \$file in
      *.dmg) mount=\$(hdiutil attach -nobrowse -readonly \"\$file\" 2>/dev/null | awk -F'\t' '/Volumes/{print \$NF}')
             for app in \"\$mount\"/*.app; do rm -rf \"/Applications/\${app:t}\"; ditto \"\$app\" \"/Applications/\${app:t}\"; echo \"/Applications/\${app:t}\"; done
             hdiutil detach -quiet \"\$mount\" ;;
      *.zip) rm -rf /tmp/verso-unzip; mkdir /tmp/verso-unzip; ditto -x -k \"\$file\" /tmp/verso-unzip
             for app in /tmp/verso-unzip/*.app; do rm -rf \"/Applications/\${app:t}\"; mv \"\$app\" /Applications/; echo \"/Applications/\${app:t}\"; done
             rm -rf /tmp/verso-unzip ;;
      *.app) rm -rf \"/Applications/\${file:t}\"; mv \"\$file\" /Applications/; echo \"/Applications/\${file:t}\" ;;
    esac
    rm -rf \"\$file\""
}

# holder_of N: who holds test VM N's lock, empty when it is free.
holder_of() { [ -d "$(lock_dir "$1")" ] && { cat "$(lock_dir "$1")/owner" 2>/dev/null || echo "(no owner yet)"; }; }
# lease HOLDER [MINUTES]: take a free VM's lock (MAC_VM's alone, if set), one that answers, and print its number;
# tried every 30 s for MINUTES (default 0) while none is free. A lock taken already is never broken.
lease() {
  local holder=${1:?lease HOLDER [--wait MINUTES]} deadline=$((SECONDS + ${2:-0} * 60)) number candidates=(1 2)
  [ -z "${MAC_VM:-}" ] || candidates=("$MAC_VM")
  while :; do
    for number in "${candidates[@]}"; do
      [ "$(holder_of "$number")" != "$holder" ] || { echo "$number"; return 0; }
      [ -d "$(lock_dir "$number")" ] && continue
      MAC_VM=$number "$0" sh true >/dev/null 2>&1 || { echo "vm.sh: VM $number does not answer, skipped" >&2; continue; }
      mkdir "$(lock_dir "$number")" 2>/dev/null || continue
      echo "$holder" >"$(lock_dir "$number")/owner"
      echo "$number"
      return 0
    done
    [ "$SECONDS" -lt "$deadline" ] || break
    sleep 30
  done
  echo "vm.sh: no test VM is free:" >&2
  for number in "${candidates[@]}"; do
    echo "  VM $number $(holder_of "$number" | sed 's/^/held by /' | grep . || echo 'does not answer')" >&2
  done
  return 1
}
# release HOLDER: remove MAC_VM's lock, if HOLDER holds it.
release() {
  local holder=${1:?release HOLDER}
  if [ "$(holder_of "$vm")" = "$holder" ]; then rm -r "$(lock_dir "$vm")"; echo "VM $vm released"
  else echo "vm.sh: VM $vm is not held by $holder (held by: $(holder_of "$vm" | grep . || echo nobody))" >&2; return 1; fi
}

command=${1:-status}
shift || true
case $command in
  lease)
    holder=${1:?lease HOLDER [--wait MINUTES]}
    minutes=0; [ "${2:-}" = --wait ] && minutes=${3:?--wait MINUTES}
    lease "$holder" "$minutes" ;;
  release) release "${1:-}" ;;
  locks)
    for number in 1 2; do
      printf 'VM %s (%s): %s\n' "$number" "$(lock_dir "$number")" "$(holder_of "$number" | sed 's/^/held by /' | grep . || echo free)"
    done ;;
  status)
    echo "VM $vm, lock $(holder_of "$vm" | sed 's/^/held by /' | grep . || echo free)"
    remote 'echo "$(scutil --get ComputerName), macOS $(sw_vers -productVersion), up $(uptime | sed "s/.*up \([^,]*\),.*/\1/")"
      apps=(/Applications/Verso*.app(N)); if (( $#apps )); then print -l $apps; else echo "no Verso app installed"; fi
      pgrep -fl "Verso[^/]*\.app/Contents/MacOS" || echo "none running"' ;;
  install-release)
    tag=${1:-$(gh release view --repo jakobhviid/verso --json tagName -q .tagName)}
    # The release's disk image, by its name there (verso-VERSION-BUILD.dmg; verso-VERSION.dmg before builds).
    dmg=$(gh release view "$tag" --repo jakobhviid/verso --json assets -q '.assets[].name | select(endswith(".dmg"))' | head -n 1)
    [ -n "$dmg" ] || { echo "lab/mac-vm/vm.sh: $tag has no disk image" >&2; exit 1; }
    remote "curl -fsSL -o /tmp/verso.dmg https://github.com/jakobhviid/verso/releases/download/$tag/$dmg"
    install_bundle /tmp/verso.dmg ;;
  install-mac)
    : "${MAC_HOST:?MAC_HOST (user@address of the Mac that builds) is not set}"
    app=${1:-/Applications/Verso Dev.app}
    # A name of its own on the Mac, so two copies at once, to the two VMs, do not meet.
    copy=/tmp/verso-copy-$$-$RANDOM.zip
    # shellcheck disable=SC2086 # word splitting of MAC_SSH_OPTIONS is wanted
    ssh ${MAC_SSH_OPTIONS:-} -o BatchMode=yes "$MAC_HOST" "ditto -c -k --keepParent $(quote "$app") $copy" </dev/null
    mkdir -p "$HOME/.cache"
    tmp=$(mktemp -d "$HOME/.cache/verso-vm-copy.XXXXXX")
    # shellcheck disable=SC2086
    scp -q ${MAC_SSH_OPTIONS:-} "$MAC_HOST:$copy" "$tmp/verso-copy.zip"
    # shellcheck disable=SC2086
    ssh ${MAC_SSH_OPTIONS:-} -o BatchMode=yes "$MAC_HOST" "rm -f $copy" </dev/null
    scp -q "${ssh_options[@]}" "$tmp/verso-copy.zip" "$host:/tmp/verso-copy.zip"
    rm -rf "$tmp"
    install_bundle /tmp/verso-copy.zip ;;
  install)
    file=${1:?install FILE: a .app, a .zip of one, or a .dmg}
    if [ -d "$file" ]; then
      mkdir -p "$HOME/.cache"
      tmp=$(mktemp -d "$HOME/.cache/verso-vm-copy.XXXXXX")
      (cd "$(dirname "$file")" && zip -qry "$tmp/verso-copy.zip" "$(basename "$file")")
      scp -q "${ssh_options[@]}" "$tmp/verso-copy.zip" "$host:/tmp/verso-copy.zip"
      rm -rf "$tmp"
      install_bundle /tmp/verso-copy.zip
    else
      scp -q "${ssh_options[@]}" "$file" "$host:/tmp/$(basename "$file")"
      install_bundle "/tmp/$(basename "$file")"
    fi ;;
  start)
    app=Verso
    if [ $# -gt 0 ] && [ "$1" != -- ]; then app=$1; shift; fi
    [ "${1:-}" = -- ] && shift
    path=$(app_path "$app")
    remote "pkill -f $(quote "$path/Contents/MacOS") && sleep 1; open -n $(quote "$path") ${*:+--args $(quote "$@")}" ;;
  quit)
    remote "pkill -f $(quote "$(app_path "${1:-Verso}")/Contents/") || true" ;;
  reset)
    remote 'pkill -f "Verso[^/]*\.app/Contents/" ; sleep 1
      for app in /Applications/Verso*.app(N); do /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -u "$app"; rm -rf "$app"; done
      rm -rf ~/Library/Containers/dev.hviid.Verso*(N) ~/Library/Group\ Containers/*dev.hviid.Verso*(N) \
        ~/Library/Preferences/dev.hviid.Verso*(N) ~/Library/Caches/dev.hviid.Verso*(N) \
        ~/Library/Application\ Scripts/*dev.hviid.Verso*(N) ~/Library/CloudStorage/Verso*(N)
      # The account stays in the data-protection keychain, which `security` cannot reach: the VM keeps nothing else
      # there, so its whole file goes, and secd starts again with an empty one.
      rm -f ~/Library/Keychains/*-*-*-*-*/keychain-2.db*(N); killall secd 2>/dev/null
      killall fileproviderd 2>/dev/null; echo reset' ;;
  smoke)
    dmg=${1:?smoke DMG, a disk image of a release}
    [ -f "$dmg" ] || { echo "no $dmg" >&2; exit 1; }
    started=$SECONDS
    # A VM of its own for the check: a free one's lock taken, waited for while both are held, and given back at the end
    # (kept, if VM_HOLDER held it already). The steps that call this script again run on the same VM.
    holder=${VM_HOLDER:-verso-smoke-$$}
    held_before=no; [ -n "${MAC_VM:-}" ] && [ "$(holder_of "$MAC_VM")" = "$holder" ] && held_before=yes
    vm=$(lease "$holder" "${SMOKE_WAIT:-30}") || exit 1
    export MAC_VM=$vm
    host=$(vm_host "$vm")
    lab_forward=; lab_opened=no
    # shellcheck disable=SC2329 # called by the trap
    smoke_end() {
      [ -z "$lab_forward" ] || kill "$lab_forward" 2>/dev/null
      [ "$lab_opened" = no ] ||
        IMMICH_INSTANCE=$lab_instance SHOWCASE_PORT=$lab_port "$here/../immich-server/tunnel.sh" close >/dev/null 2>&1
      [ "$held_before" = yes ] || release "$holder" >/dev/null
    }
    trap smoke_end EXIT
    # say ok|failed WHAT [DETAIL]: a step's line; a failed step ends the smoke test with a screenshot.
    say() {
      printf '  %-7s %s\n' "$1" "$2"
      [ -z "${3:-}" ] || printf '%s\n' "$3" | sed 's/^/          > /'
      if [ "$1" = failed ]; then
        echo "  screenshot: $("$0" shot smoke-failed 2>/dev/null || echo none)"
        echo "The smoke test failed after $((SECONDS - started)) s"
        exit 1
      fi
    }
    # until_state PATTERN SECONDS: Verso's MCP server's get_state, until it matches PATTERN; each call given 20 s, as
    # one made while the app is still starting can wait for ever.
    until_state() {
      local deadline=$((SECONDS + $2)) state
      while :; do
        state=$(remote "pkill -f 'Verso.app/Contents/MacOS/Verso --mcp'
          $(limited 20 "python3 -I /tmp/verso-mcp.py /Applications/Verso.app get_state")" 2>/dev/null || true)
        grep -Eq "$1" <<<"$state" && return 0
        [ "$SECONDS" -lt "$deadline" ] || return 1
        sleep 3
      done
    }
    # lab_sign_in: the lab server (SMOKE_LAB, default ind-immich-srv) reached through a tunnel to the VM's loopback
    # (lab/immich-server/tunnel.sh here, ssh -R there), and its admin signed in by typing, as a person does; the
    # tunnels it opened close as the smoke test ends.
    lab_instance=${SMOKE_LAB:-ind-immich-srv}
    lab_port=${SMOKE_LAB_PORT:-2283}
    lab_sign_in() {
      local tunnel=$here/../immich-server/tunnel.sh env_file=$here/../immich-server/.env.local opened=no deadline
      [ "$lab_instance" = ind-immich-srv ] || env_file=$here/../immich-server/.env.$lab_instance.local
      [ -f "$env_file" ] || say failed "the lab server: no $env_file (the lab-immich-server skill)"
      if ! IMMICH_INSTANCE=$lab_instance SHOWCASE_PORT=$lab_port "$tunnel" status | grep -q '^here: open'; then
        IMMICH_INSTANCE=$lab_instance SHOWCASE_PORT=$lab_port "$tunnel" open >/dev/null 2>&1 ||
          say failed "the lab server: no tunnel to $lab_instance"
        opened=yes
      fi
      # A connection of its own, not the kept one, so the forward ends with it.
      ssh -i "$key" -o IdentitiesOnly=yes -o BatchMode=yes -o ControlPath=none -o ExitOnForwardFailure=yes -N \
        -R "127.0.0.1:$lab_port:127.0.0.1:$lab_port" "$host" </dev/null >/dev/null 2>&1 &
      lab_forward=$!
      lab_opened=$opened
      deadline=$((SECONDS + 30))
      until remote "curl -fsS --max-time 5 http://127.0.0.1:$lab_port/api/server/ping" 2>/dev/null | grep -q pong; do
        [ "$SECONDS" -lt "$deadline" ] || say failed "the lab server: the VM gets no answer through its 127.0.0.1:$lab_port"
        sleep 2
      done
      # The server's address in the first field, replacing what it holds; then the account on the next page, typed
      # from a file of cliclick's commands sent over SSH's input, never on a command line.
      input "kd:cmd" "t:a" "ku:cmd"
      "$0" type "http://127.0.0.1:$lab_port" && input "kp:return"
      sleep 4
      bash -c 'set -a; . "$1"; printf "t:%s\nkp:tab\nt:%s\nkp:return\nw:300\n" "$IMMICH_ADMIN_EMAIL" "$IMMICH_ADMIN_PASSWORD"' \
        _ "$env_file" | ssh "${ssh_options[@]}" "$host" \
        'umask 077; cat > /tmp/verso-smoke-input; zsh -lc "cliclick -f /tmp/verso-smoke-input"; rm -f /tmp/verso-smoke-input'
      until_state '"signedIn" : true' 90 || say failed "signed in to the lab server: not after 90 s"
    }
    echo "Smoke test of $(basename "$dmg") on test VM $vm:"
    "$0" reset >/dev/null || say failed "reset"
    # A question about an app from the internet that an earlier run left open goes too.
    remote 'killall -9 CoreServicesUIAgent 2>/dev/null; true'
    scp -q "${ssh_options[@]}" "$here/mcp.py" "$host:/tmp/verso-mcp.py"
    scp -q "${ssh_options[@]}" "$dmg" "$host:/tmp/verso-smoke.dmg"
    # Marked as a browser marks a download, so Gatekeeper judges it as a person's copy.
    verdict=$(remote 'xattr -w com.apple.quarantine "0081;$(printf %x $(date +%s));Safari;" /tmp/verso-smoke.dmg
      spctl --assess --type open --context context:primary-signature -vv /tmp/verso-smoke.dmg 2>&1' || true)
    if grep -q 'accepted' <<<"$verdict" && grep -q 'source=Notarized Developer ID' <<<"$verdict"; then
      say ok "Gatekeeper takes the disk image: notarized Developer ID"
    else
      say failed "Gatekeeper on the disk image" "$verdict"
    fi
    installed=$(install_bundle /tmp/verso-smoke.dmg | tail -n 1)
    [ "$installed" = /Applications/Verso.app ] || say failed "installed" "$installed"
    say ok "installed in /Applications/Verso.app, $(remote "defaults read /Applications/Verso.app/Contents/Info CFBundleShortVersionString") ($(remote "defaults read /Applications/Verso.app/Contents/Info CFBundleVersion"))"
    verdict=$(remote 'spctl --assess --type execute -vv /Applications/Verso.app 2>&1' || true)
    if grep -q 'accepted' <<<"$verdict" && grep -q 'source=Notarized Developer ID' <<<"$verdict"; then
      say ok "Gatekeeper takes the app: notarized Developer ID"
    else
      say failed "Gatekeeper on the app" "$verdict"
    fi
    # The first start's question about an app from the internet answered, as a person does with Open; a quarantined
    # app would start translocated, behind that question.
    remote 'xattr -dr com.apple.quarantine /Applications/Verso.app'
    # Its MCP server on for this run alone (Settings, AI), which tells what it shows and opens Settings.
    remote "open -n /Applications/Verso.app --args -ai.mcp YES"
    sleep 5
    until_state '"kind" : "main"' 90 || say failed "started: no window in 90 s"
    say ok "started"
    # Immich's demo, through Try the Demo, where it takes the sign-in it publishes; where it does not, which is Immich's
    # to answer and says nothing of the build, the lab server, signed in to as a person does, so the release's check
    # does not hang on another's server.
    if curl -fsS --max-time 20 -H 'Content-Type: application/json' -d '{"email":"demo@immich.app","password":"demo"}' \
      https://demo.immich.app/api/auth/login >/dev/null 2>&1; then
      # Try the Demo carries no label for accessibility: it is the button after the text that offers the demo.
      button=$("$0" ui Verso 2>/dev/null | awk '/public demo/ { after = 1; next } after && /Button/ { print; exit }' |
        sed -n 's/.*@\([0-9]*\),\([0-9]*\)$/\1 \2/p')
      [ -n "$button" ] || say failed "signed in: no Try the Demo button in the sign-in window"
      # shellcheck disable=SC2086 # x and y
      "$0" click $button
      until_state '"signedIn" : true' 90 || say failed "signed in to Immich's demo: not after 90 s"
      say ok "signed in to Immich's demo"
    else
      say warning "Immich's demo refuses the sign-in it publishes: Try the Demo not checked, the lab server instead"
      lab_sign_in
      say ok "signed in to the lab server ($lab_instance)"
    fi
    # The welcome, a window of its own: its first page's first look chosen, then Continue (the default button) until
    # it is gone.
    if until_state '"kind" : "other"' 20; then
      read -r x y width height < <(remote "osascript -l JavaScript -e 'ObjC.import(\"CoreGraphics\");
        var all = ObjC.deepUnwrap(ObjC.castRefToObject(\$.CGWindowListCopyWindowInfo(1 | 16, 0)))
          .filter(w => w.kCGWindowOwnerName === \"Verso\" && w.kCGWindowLayer === 0)
          .sort((a, b) => a.kCGWindowBounds.Width - b.kCGWindowBounds.Width);
        var b = all[0].kCGWindowBounds; [b.X, b.Y, b.Width, b.Height].join(\" \")'")
      input "c:$((x + width * 285 / 1000)),$((y + height * 42 / 100))"
      for _ in 1 2 3 4 5 6; do
        input "kp:return"
        until_state '"kind" : "other"' 0 || break
      done
      until_state '"kind" : "other"' 0 && say failed "the welcome: still open after six presses of Continue"
      say ok "the welcome gone through"
    else
      say ok "no welcome showed"
    fi
    "$0" mcp open_settings '{"page":"general"}' >/dev/null 2>&1 || true
    until_state '"kind" : "settings"' 20 || say failed "Settings: not open after 20 s"
    say ok "Settings open"
    echo "  screenshot: $("$0" shot smoke)"
    echo "The smoke test passed in $((SECONDS - started)) s" ;;
  shot)
    remote 'screencapture -x /tmp/verso-shot.png'
    picture /tmp/verso-shot.png "${1:-}" ;;
  window)
    app=${1:-Verso}
    scp -q "${ssh_options[@]}" "$here/ui.js" "$host:/tmp/verso-ui.js"
    remote "id=\$(osascript -l JavaScript /tmp/verso-ui.js window $(quote "$app"))
      [ \"\$id\" != 0 ] || { echo $(quote "no window of $app on screen") >&2; exit 1; }
      screencapture -x -o -l \$id /tmp/verso-shot.png"
    picture /tmp/verso-shot.png "${2:-}" ;;
  ui)
    scp -q "${ssh_options[@]}" "$here/ui.js" "$host:/tmp/verso-ui.js"
    # The walk takes about 30 s, and minutes with a sheet open: give up after 90.
    remote "$(limited 90 "osascript -l JavaScript /tmp/verso-ui.js dump $(quote "${1:-Verso}")")" ;;
  press)
    scp -q "${ssh_options[@]}" "$here/ui.js" "$host:/tmp/verso-ui.js"
    result=$(remote "$(limited 90 "osascript -l JavaScript /tmp/verso-ui.js press $(quote "${2:-Verso}" "${1:?press LABEL [APP]}")")")
    printf '%s\n' "$result"
    # An element without AXPress is clicked at its centre.
    if [[ $result == click\ * ]]; then read -r _ x y <<<"$result"; input "c:$(points "$x" "$y")"; fi ;;
  mcp)
    tool=${1:?mcp TOOL [JSON] [APP]}
    scp -q "${ssh_options[@]}" "$here/mcp.py" "$host:/tmp/verso-mcp.py"
    output=$(remote "rm -f /tmp/verso-mcp-*.png(N); $(limited 120 "") python3 -I /tmp/verso-mcp.py $(quote "$(app_path "${3:-Verso}")" "$tool" "${2:-{\}}")")
    while IFS= read -r line; do
      if [[ $line == image\ /tmp/* ]]; then
        remote "sips -s format jpeg $(quote "${line#image }") --out /tmp/verso-shot.jpg >/dev/null"
        mkdir -p "$shots"; name="mcp-$(date +%H%M%S)"
        scp -q "${ssh_options[@]}" "$host:/tmp/verso-shot.jpg" "$shots/$name.jpg"
        printf '%s\n' "$shots/$name.jpg"
      else
        printf '%s\n' "$line"
      fi
    done <<<"$output" ;;
  scroll)
    steps=${3:-10}
    direction=-30; [ "$steps" -lt 0 ] && { direction=30; steps=$(( -steps )); }
    input "m:$(points "$1" "$2")"
    remote "osascript -l JavaScript -e 'ObjC.import(\"CoreGraphics\"); for (var i = 0; i < $steps; i++) { \$.CGEventPost(0, \$.CGEventCreateScrollWheelEvent(null, 0, 1, $direction)); delay(0.03); }'" ;;
  click) input "c:$(points "$1" "$2")" ;;
  dclick) input "dc:$(points "$1" "$2")" ;;
  rclick) input "rc:$(points "$1" "$2")" ;;
  move) input "m:$(points "$1" "$2")" ;;
  drag) input "dd:$(points "$1" "$2") w:100 m:$(points "$3" "$4") w:100 du:$(points "$3" "$4")" ;;
  type) input "$(quote "t:$*")" ;;
  key) input "$(for name in "$@"; do quote "kp:$name"; done)" ;;
  combo)
    mods=${1:?combo MODS KEY}; key_name=${2:?combo MODS KEY}
    if [ ${#key_name} -eq 1 ]; then press=$(quote "t:$key_name"); else press=$(quote "kp:$key_name"); fi
    input "kd:$mods $press ku:$mods" ;;
  log)
    minutes=${1:-5}
    predicate=${2:-subsystem BEGINSWITH \"dev.hviid.Verso\"}
    remote "/usr/bin/log show --last ${minutes}m --info --style compact --predicate $(quote "$predicate")" ;;
  sh) remote "$*" ;;
  *) sed -n '2,/^set -euo/p' "$0" | sed '$d; s/^# \{0,1\}//'; exit 2 ;;
esac
