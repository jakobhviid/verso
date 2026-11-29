---
name: mac-test-vm
description: Use to check that a Mac build of Verso runs as intended - installed, started, clicked through, screenshotted - on the throwaway macOS test VM, where agents may do anything (sudo, settings, screen capture, synthetic input, reboots). Nothing is built there: builds come from the maintainer's Mac (the mac-dev skill) or a release's disk image, and are copied over. Covers reaching it, what is set up, getting a build onto it, driving and looking at it, and its traps.
---

# The macOS test VM

A macOS 27 virtual machine on the maintainer's Apple hardware (Apple's license allows macOS VMs only there, so none
run on Erebus), kept for agents to **run and check** Verso's Mac app on. It is throwaway and holds nothing
personal: anything on it may be changed, installed, removed or rebooted, the screen captured and input made. It is
off most of the time.

**It never builds.** No Apple ID and no Xcode are on it, on purpose. Builds are made on the maintainer's Mac (the
`mac-dev` skill), or are a release's disk image, and are copied to the VM to be run.

## Reaching it

The address, the account and its password are in the git-ignored `lab/mac-vm/.env.local` (`MAC_VM_HOST`,
`MAC_VM_PASSWORD`; the repository is public, so they are never written into it), and in the private stacks
repository's `hosts/network/ip-allocation.md`, which reserves its static address. The workstation reaches it as
`ssh verso-mac-vm` (its `~/.ssh/config`, with a key of its own, `~/.ssh/id_ed25519_verso_mac_vm`). A machine without
the key logs in with the password once and adds its own key to `~/.ssh/authorized_keys` there.

If SSH times out, the VM is off: ask the maintainer to start it. It needs nothing at its screen after starting.
Homebrew's tools are on the PATH in a login shell, so commands that use them go through `zsh -lc "..."`.

## What is set up

- **Passwordless sudo** for `developer` (`/etc/sudoers.d/developer`).
- **A desktop session without anyone there:** FileVault is off and the account logs in by itself
  (`/etc/kcpassword`), so after a reboot the session runs and `open` from SSH starts apps in it.
- **Never sleeps or locks:** `pmset` sleep, display sleep and Power Nap off, the screen saver and screen lock off,
  and it restarts after a power failure. The login keychain is set never to lock by itself.
- **Screen Recording for SSH:** `sshd-keygen-wrapper`, the program that starts SSH sessions, is allowed in Privacy &
  Security, so `screencapture` works from SSH.
- **Developer mode** (`DevToolsSecurity -enable`), so `sample` and `lldb` attach without asking.
- **Remote Login and Screen Sharing** on (port 5900, with the account's password).
- **A static address** set in the guest (`networksetup -setmanual`), and the name `verso-mac-vm`.
- **Tools:** the Command Line Tools (`swift` for `lab/mac/*.swift`, `python3`, `git`), Homebrew, `cliclick`
  (synthetic clicks and keys), `jq`, `rsync`.

## Getting a build onto it

- **A release:** its disk image, straight from GitHub on the VM. It is signed with Developer ID and notarized, so it
  runs on any Mac:

  ```sh
  ssh verso-mac-vm 'cd /tmp && curl -fsSL -o verso.dmg https://github.com/jakobhviid/verso/releases/download/<tag>/verso-<version>.dmg \
    && mnt=$(hdiutil attach -nobrowse -readonly verso.dmg | awk -F"\t" "/Volumes/{print \$NF}") \
    && rm -rf /Applications/Verso.app && ditto "$mnt/Verso.app" /Applications/Verso.app \
    && hdiutil detach -quiet "$mnt" && rm verso.dmg'
  ```

- **A build from the maintainer's Mac:** copied through the workstation, which reaches both (`scp -3` copies from
  one remote to the other; `ditto -c -k --keepParent` keeps the bundle's signature and links whole):

  ```sh
  ssh "$MAC_HOST" 'ditto -c -k --keepParent "/Applications/Verso Dev.app" /tmp/verso-dev.zip'
  scp -3 "$MAC_HOST:/tmp/verso-dev.zip" verso-mac-vm:/tmp/
  ssh verso-mac-vm 'rm -rf "/Applications/Verso Dev.app" && ditto -x -k /tmp/verso-dev.zip /Applications && rm /tmp/verso-dev.zip'
  ```

  A copy made with `scp` or `ditto` carries no quarantine, so Gatekeeper does not stop it. A development build
  (Verso Dev) is signed for the Macs in its provisioning profile, though: if it is killed at launch, the VM's
  Provisioning UDID (`system_profiler SPHardwareDataType | grep "Provisioning UDID"`) has to be registered in the
  maintainer's developer account, and the next build provisions it. A build made with `mac/release.sh`, signed with
  Developer ID, runs without that.

## Driving and looking

- **Start and quit** as on the laptop (the `mac-dev` skill, "Run and drive"): `open` from SSH starts the app in the
  VM's session, Verso Dev's launch arguments sign it in and out, and `pkill -f "<App>.app/Contents/MacOS"` quits it.
- **Screenshots:** `screencapture -x /tmp/s.png`, made smaller on the VM before copying (a full screen is about 20
  MB): `sips -Z 1400 -s format jpeg /tmp/s.png --out /tmp/s.jpg`, then `scp verso-mac-vm:/tmp/s.jpg <dir>`, and read
  the picture. `screencapture -l <window id>` takes one window, and `xcrun swift lab/mac/windows.swift Verso` lists
  the window ids.
- **Clicks and keys:** `cliclick` (`c:<x>,<y>` clicks, `t:<text>` types, `kp:return` presses a key, `w:<ms>` waits),
  through `zsh -lc`. Its coordinates are the screen's points, half a full screenshot's pixels on a Retina display.
- **`osascript`** may be used here (the laptop's rule against it does not apply).
- **The log, File Provider's state and the traps** are the `mac-dev` skill's ("Look", "Traps").
- **The lab server:** through a tunnel as the `mac-dev` skill shows, with `verso-mac-vm` as the host; Immich's demo
  (`https://demo.immich.app`) needs none.

**Leave it clean:** sign the app out after a check, quit it, and delete what was installed for it, so the next
check starts from a fresh Mac. A check that needs one from scratch removes the app's containers too
(`~/Library/Containers/<bundle id>`, `~/Library/Group Containers/<group>`).

## Traps

- **Accessibility for SSH:** clicks and keys from `cliclick` (and `osascript`'s System Events) do nothing until
  `sshd-keygen-wrapper` (`/usr/libexec/sshd-keygen-wrapper`) is allowed in Privacy & Security, Accessibility;
  `cliclick` warns "Accessibility privileges not enabled". The maintainer adds it once, at the VM's screen or through
  Screen Sharing.
- **The workstation's `/tmp` may be full** (a quota shared with other sessions): copy screenshots elsewhere, such as
  `~/.cache/verso-vmshot/`, and delete them once read.

## Record

As in the `mac-dev` skill: a check that settles a claim changes the doc where the claim lives, and the run goes in
the commit message. A new setup step or trap of the VM goes here.
