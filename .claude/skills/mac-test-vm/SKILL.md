---
name: mac-test-vm
description: Use to check that a Mac build of Verso runs as intended - installed, started, clicked through, screenshotted - on one of the two throwaway macOS test VMs, where agents may do anything (sudo, settings, screen capture, synthetic input, reboots). Nothing is built there: builds come from the maintainer's Mac (the mac-dev skill) or a release's disk image, and are copied over. Covers reaching them, the locks shared with Vox Nubis's agents and picking a free VM, what is set up, getting a build onto one (Verso Dev's profiles included), driving and looking at it, and its traps.
---

# The macOS test VMs

Two macOS 27 virtual machines on the maintainer's Apple hardware (Apple's license allows macOS VMs only there, so
none run on Erebus), kept for agents to **run and check** Verso's Mac app on. They are clones of one image, throwaway
and holding nothing personal: anything on them may be changed, installed, removed or rebooted, the screen captured
and input made. They are off much of the time. Vox Nubis's agents use the same two.

**They never build.** No Apple ID and no Xcode are on them, on purpose. Builds are made on the maintainer's Mac (the
`mac-dev` skill), or are a release's disk image, and are copied to a VM to be run.

## Reaching them

| VM | Computer name | From the workstation | `vm.sh` | Lock | In the team's devices |
|---|---|---|---|---|---|
| 1 | `verso-mac-vm1` | `ssh verso-mac-vm` or `ssh verso-mac-vm1` | `MAC_VM=1` (the default) | `/tmp/vox-mac-lock` | "Verso test VM 1" |
| 2 | `verso-mac-vm2` | `ssh verso-mac-vm2` | `MAC_VM=2` | `/tmp/vox-mac-lock-2` | "Verso test VM 2" |

Both have the account `developer` and take the same key (`~/.ssh/id_ed25519_verso_mac_vm`, in the workstation's
`~/.ssh/config`). Their addresses and the account's password are in the git-ignored `lab/mac-vm/.env.local`
(`MAC_VM_HOST`, `MAC_VM_2_HOST`, `MAC_VM_PASSWORD`; the repository is public, so they are never written into it), and
in the private stacks repository's `hosts/network/ip-allocation.md`, which reserves their static addresses. A machine
without the key logs in with the password once and adds its own key to `~/.ssh/authorized_keys` there.

If SSH times out, the VM is off: use the other, or ask the maintainer to start it. It needs nothing at its screen
after starting. Homebrew's tools are on the PATH in a login shell, so commands that use them go through
`zsh -lc "..."`; `lab/mac-vm/vm.sh sh` does that.

## One agent on each VM, across Verso and Vox Nubis

Each VM has one screen and one session, so one agent uses it at a time, whichever project it works for. The two
projects share a lock for each VM, on the workstation: a directory, `/tmp/vox-mac-lock` for VM 1 and
`/tmp/vox-mac-lock-2` for VM 2, made with `mkdir` (which is atomic, so of two agents trying at once one gets it),
holding a file `owner` with one line, the holder's name. Only the holder removes it. Vox Nubis's pool
(`lab/pool.sh lease mac` in its repository) takes the same locks.

```sh
V=lab/mac-vm/vm.sh
$V locks                                   # each VM's lock: who holds it, or free
n=$($V lease verso-<task>)                 # a free VM's lock taken, its number printed
MAC_VM=$n $V status                        # MAC_VM=$n before every command on it
MAC_VM=$n $V release verso-<task>          # when done, after `quit` or `reset`
```

**Picking a free VM:** `lease HOLDER` tries VM 1, then VM 2, passing over one whose lock is taken and one that does
not answer over SSH, takes the first free one's lock and prints its number; with `MAC_VM` set it tries that VM
alone, and with `--wait MINUTES` it tries again every 30 s for that long while none is free. A holder that holds a
lock already gets its number again. Name yourself so another agent can tell who you are (`verso-` and your task).
**Never break a lock:** one taken is someone's check under way, of Verso or Vox Nubis; wait for it, or use the other
VM. A lock whose holder is surely gone (its session ended) is the maintainer's to clear. `vm.sh` does not check the
lock on each command, so lease first, every time. `smoke` leases a VM itself (below).

Start with `MAC_VM=$n $V status`, which shows the lock and the Verso apps installed and running; if one runs that you
did not start, another agent may be checking: stop and ask.

## What is set up

- **Passwordless sudo** for `developer` (`/etc/sudoers.d/developer`).
- **A desktop session without anyone there:** FileVault is off and the account logs in by itself
  (`/etc/kcpassword`), so after a reboot the session runs and `open` from SSH starts apps in it.
- **Never sleeps or locks:** `pmset` sleep, display sleep and Power Nap off, the screen saver and screen lock off,
  and it restarts after a power failure. The login keychain is set never to lock by itself.
- **SSH may see and drive the screen:** `sshd-keygen-wrapper`, the program that starts SSH sessions, is allowed
  Screen & System Audio Recording, Accessibility and Full Disk Access in Privacy & Security, and to control System
  Events (Automation). So `screencapture`, `cliclick` and System Events' accessibility tree work from SSH.
- **Developer mode** (`DevToolsSecurity -enable`), so `sample` and `lldb` attach without asking.
- **Remote Login and Screen Sharing** on (port 5900, with the account's password).
- **A static address** set in the guest (`networksetup -setmanual`), and the computer names `verso-mac-vm1` and
  `verso-mac-vm2`.
- **VM 2 is a UTM clone of VM 1:** the same account, key and the permissions above, with a MAC address of its own. A
  clone starts with the first's static address: start it while the first is off, set its own with `sudo
  networksetup -setmanual Ethernet <address> 255.255.255.0 <gateway>` and its name with `sudo scutil --set
  ComputerName verso-mac-vm2` (and `LocalHostName`, `HostName`), then start the first again. A clone has a
  Provisioning UDID of its own, which must be registered with the team before Verso Dev starts there (below).
- **Tools:** the Command Line Tools (`python3`, `git`, `swift`), Homebrew, `cliclick`, `jq`, `rsync`.

## The helper: `lab/mac-vm/vm.sh`

Everything below goes through it from Linux; `lab/mac-vm/vm.sh help` lists its commands. It reads
`lab/mac-vm/.env.local`, works on the VM `MAC_VM` names (1 by default), and keeps one SSH connection to each open for
ten minutes, so each step is quick. The examples leave out `MAC_VM=$n`, which goes before each of them. Pictures of
VM 2 go to `~/.cache/verso-vmshot-2/`, so two agents' pictures never meet.

**One set of coordinates:** `shot` makes pictures at half the screen's points (the screen is 2385 by 1550 points at
2x, so a picture is 1192 pixels wide), `ui` prints elements' centres in the same coordinates, and `click` and its
kin take them. A point read off a picture or the tree is what `click` takes. `window`'s pictures show one window
for looking at, in their own coordinates: click from `shot` or `ui`.

```sh
V=lab/mac-vm/vm.sh
$V status                                  # reachable, its lock, Verso apps installed and running
$V reset                                   # quit and delete every Verso app and everything it keeps, the account too
$V install-release [v0.80.0]               # a release's disk image (default: the latest)
$V install-mac ["/Applications/Verso Dev.app"]   # an app from the Mac that builds (MAC_HOST, MAC_SSH_OPTIONS)
$V install-mac "Developer/Private/verso/mac/Verso/build/DevData/Build/Products/Debug/Verso Dev.app"   # a --build-only one
$V install target/Verso.dmg                # a local .dmg, .zip of an app, or .app
$V smoke target/dist/v1.2.0-beta.7/verso-1.2.0-beta.7.dmg   # a release's disk image checked end to end (below)
$V start [Verso | "Verso Dev"] [-- -signInServer ... -signInAPIKey ...]   # quits a running one first
$V shot [name]                             # prints the picture's path (~/.cache/verso-vmshot/<name>.jpg); read it
$V ui                                      # role "label" @x,y for each element of Verso's windows (about 30 s)
$V press "My Albums"                       # AXPress on a control whose label contains it; other elements are clicked
$V click 596 440; $V dclick X Y; $V rclick X Y; $V drag X1 Y1 X2 Y2
$V scroll 600 450 8                        # 8 steps of 30 pixels down at that point (negative: up)
$V mcp get_state                           # a tool of Verso's MCP server, with JSON arguments: mcp navigate '{"page":"albums"}'
$V type demo@immich.app; $V key tab return; $V combo cmd ,; $V combo cmd,shift n
$V log 5                                   # 5 minutes of Verso's log, info level
$V sh 'any command'                        # in a login shell there
```

A check from scratch, the way a new user meets the app (verified with 0.80.0 and Immich's demo):

```sh
$V reset && $V install-release && $V start && sleep 5
$V type https://demo.immich.app && $V key return && sleep 3
$V type demo@immich.app && $V key tab && $V type demo && $V key return && sleep 6
$V press Albums && $V shot albums
```

## Verso's MCP server

A build with Verso for AI agents (SPEC.md, "Verso for AI agents"; releases after 0.80.0) is easier to drive and
picture through its own MCP server than through the accessibility tree: it names pages, photos and albums by id and
draws its windows itself. It is off by default: start the app with `$V start Verso -- -ai.mcp YES` for one run, or
switch it on in Settings, AI. Then `$V mcp tools` lists the tools, and `$V mcp TOOL '{json}'` calls one through
`lab/mac-vm/mcp.py`, a small stdio client copied to the VM, which starts the app's binary with `--mcp`. A picture a
tool answers (`screenshot`) is fetched into `~/.cache/verso-vmshot/` and its path printed. Verified with a 0.81.0 test
build: `navigate`, `get_state` and `screenshot`. What the tools cannot do (a pinch, a scroll, a dialog), input does.

## Getting a build onto it

- **A release:** `install-release`, from GitHub on the VM. A release is signed with Developer ID and notarized, so it
  runs on any Mac.
- **A build from the Mac that builds:** `install-mac` copies it through Linux with `ditto`, which keeps the bundle's
  signature and links whole. A copy carries no quarantine, so Gatekeeper does not stop it.
- **Verso Dev, a Debug build, runs there:** built signed on the laptop without installing or starting it there
  (`echo --build-only > mac/Verso/build/dev-app.args; open -g -a Terminal mac/Verso/dev-app.command`, the `mac-dev`
  skill), copied with `install-mac "Developer/Private/verso/mac/Verso/build/DevData/Build/Products/Debug/Verso
  Dev.app"` (or `install-mac` alone, for the laptop's `/Applications/Verso Dev.app`), and `start "Verso Dev" --
  <launch arguments>` signs it in as on the laptop. Both VMs are registered among the team's devices ("Verso test VM
  1" and "Verso test VM 2", each by its Provisioning UDID from `system_profiler SPHardwareDataType`), and Verso Dev's
  own development profiles list both: "Mac Team Provisioning Profile: dev.hviid.Verso.Dev" and "...Dev.Drive",
  Xcode-managed (the widget carries none). `security cms -D -i "<app>/Contents/embedded.provisionprofile"` (and
  `Contents/PlugIns/VersoDrive.appex/Contents/embedded.provisionprofile`) shows whether a build lists a VM's UDID.
- **A Developer ID build of the checkout:** `ci/mac.sh sync && ci/mac.sh run test -- --dmg-not-notarized` (the
  `release` skill) signs a disk image on the laptop with Developer ID without the notary service; `ci/mac.sh get
  mac/build/release/verso-<version>.dmg target/` copies it back, and `$V install <dmg>` installs it, and it runs.
- **The smoke test** (`$V smoke <dmg>`, which `ci/release.sh beta` and `stable` run): a VM leased (as `VM_HOLDER`,
  else `verso-smoke-<pid>`; while both are held it waits up to `SMOKE_WAIT` minutes, 30 by default) and released at
  the end, so `MAC_VM` needs no setting; reset; the image marked as a browser marks a download and judged by
  Gatekeeper (`spctl`, "Notarized Developer ID"), installed, the app judged; the quarantine taken off the app, as a person's Open does; started with `-ai.mcp YES`; Try the Demo pressed (it has
  no label for accessibility, so it is found as the button after the demo's text), or, where Immich's demo refuses
  the sign-in it publishes, the lab server's address and admin typed into the sign-in window, the server reached
  through `tunnel.sh` on Linux and an `ssh -R` to the VM's loopback (`SMOKE_LAB`, `SMOKE_LAB_PORT`; a warning line
  says the demo was passed over); the welcome's first look chosen
  and Continue pressed until it is gone; Settings opened with the MCP server's `open_settings`; a screenshot. A line a
  step; a failed one ends it with a screenshot. A disk image signed but not notarized fails Gatekeeper's step.
- **The lab server:** the VM is on the LAN, so a LAN-mode server answers it directly; a NAT-mode one is forwarded to
  its loopback as the `mac-dev` skill shows for the laptop, with `MAC_HOST` and `MAC_SSH_OPTIONS` naming the VM.
  Immich's demo (`https://demo.immich.app`) needs neither.

**Leave it clean:** `reset` after a check, so the next one starts from a fresh Mac, then `release` its lock.

## Traps

- **A Mac registered after Verso Dev's profiles were made is left out of them,** and Verso Dev is killed there at
  launch ("Launchd job spawn failed", POSIX 163), as Xcode keeps using its cached profiles. To refresh them, on the
  laptop: move the cached ones out of `~/Library/Developer/Xcode/UserData/Provisioning Profiles` into the checkout's
  git-ignored `mac/build/` (find them with `security cms -D -i <file>` and its `Name`: "Mac Team Provisioning Profile:
  dev.hviid.Verso.Dev" and "...Dev.Drive"), and build `--build-only` as above: `dev-app.sh` passes the App Store
  Connect API key to `xcodebuild -allowProvisioningUpdates`, which makes new ones listing every registered Mac. **The
  wildcard** "Mac Team Provisioning Profile: *" is cached too, for other projects: with Verso Dev's own moved aside,
  Xcode signs with it rather than make new ones, and it may leave the new Mac out as well; move it aside for that
  build, then put it back. Check both embedded profiles list every VM before copying the build over.
- **`cliclick` loses its last events when it exits at once:** a Return typed alone never arrived. `vm.sh` ends each
  input with a short wait (`w:300`); a `cliclick` called by hand needs one too.
- **SwiftUI's prominent buttons have no label System Events can read** (theirs is in `AXAttributedDescription`):
  `ui` lists them as `Button "(no label)"` with their centre, to be clicked by coordinates, and `press` cannot find
  them by name. Verso's MCP server, in a build that has it, names more.
- **The account outlives the app's folders:** Verso keeps it in the data-protection keychain (`keychain-2.db`),
  which `security` cannot reach, so deleting the containers leaves the app signed in. `reset` deletes that keychain
  file, which holds nothing else on the VM, and restarts `secd`.
- **`ui` and `press` walk the whole tree,** about 30 s, and minutes with a sheet open: `vm.sh` gives up after 90 s.
  With a sheet up, click by coordinates from a `shot`, or use the MCP server.
- **A motion's frames:** a capture in the same command as the key that starts the motion catches it mid-way:
  `$V sh 'cliclick kd:cmd t:= ku:cmd; screencapture -x /tmp/verso-shot.png'` caught the grid's zoom crossfade at the
  first try (copy the picture with `scp` from there).
- **A modifier can stay held:** after a key name `cliclick` does not know (`escape` for `esc`, say), typing opened
  the emoji picker and Dictation's prompt, and `cmd a` typed letters. `$V sh 'cliclick ku:cmd ku:ctrl ku:alt ku:shift
  ku:fn'` releases them all.
- **Recording the screen:** `screencapture -v` waits for ever over SSH. ffmpeg (`brew install ffmpeg`) records it,
  at the screen's pixels (twice its points): `ffmpeg -f avfoundation -capture_cursor 0 -framerate 60 -i "0:none" -t 6
  -vf "crop=W:H:X:Y,scale=..." out.mp4`, started in the background just before the action, catches a motion frame by
  frame.
- **Esc does not close the viewer;** `mcp close_photo` does, by the same path as Back.
- **A permission prompt on the VM's screen waits for an answer,** and the command that raised it waits with it
  (System Events timed out after two minutes, "AppleEvent timed out"). `shot` shows it, and `click` on its button
  answers it: a synthetic click on Allow was taken.
- **`screencapture` may stop working after days up:** "could not create image from display", with the permission
  still granted and `system_profiler SPDisplaysDataType` listing no display (seen after two and a half days, macOS
  27.2.1). `sudo shutdown -r now` brings it back; meanwhile Verso's MCP `screenshot` still draws its windows, but
  leaves out what macOS draws over them (the bars' scroll edge effect).
- **The workstation's `/tmp` may be full** (a quota shared with other sessions): `vm.sh` keeps its pictures in
  `~/.cache/verso-vmshot/`. Delete them once read.

## Record

As in the `mac-dev` skill: a check that settles a claim changes the doc where the claim lives, and the run goes in
the commit message. A new setup step or trap of the VM goes here.
