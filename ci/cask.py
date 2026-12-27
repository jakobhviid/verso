#!/usr/bin/env python3
"""A Homebrew cask of Verso's moved to a build published on a channel (ci/release.sh publish; ARCHITECTURE.md,
"Verso's releases"): reads the cask, prints it moved. Standard library only. Adapted from Vox Nubis's.

    ci/cask.py CASK --version VERSION BUILD --channel beta|stable --linux SHA256 --mac SHA256

Both parts take `version "VERSION,BUILD"` (1.4.0,202612281530), Homebrew's comma form, and make their URLs from it
(`version.csv`): the release's tag, v1.4.0-build.202612281530 on beta and v1.4.0 on stable, and the files' names, which
carry both (verso-1.4.0-202612281530-x86_64.tar.gz, verso-1.4.0-202612281530.dmg) and are the same on both channels.
`--linux` sets the `on_linux` part's sha256, of the tarball; `--mac` the `on_macos` part's, of the disk image. A
caveat that names a file by its name from before builds names it by where it is.
"""

import argparse
import re
import sys
from pathlib import Path

REPOSITORY = "https://github.com/jakobhviid/verso"

SHA = re.compile(r"^[0-9a-f]{64}$")
VERSION = re.compile(r"^[0-9]+\.[0-9]+\.[0-9]+$")
BUILD = re.compile(r"^[0-9]{12}$")

# The Flatpak named in the Linux part's caveats by the name it had before builds, which no release carries now.
OLD_FLATPAK = ("      on it, Debian 13, Fedora 42) Verso says so when it starts; its Flatpak,",
               "      verso-x86_64.flatpak on the releases page, runs there, without Verso Drive.")
NEW_FLATPAK = ("      on it, Debian 13, Fedora 42) Verso says so when it starts; its Flatpak,",
               "      on the releases page, runs there, without Verso Drive.")


def part(lines, name):
    """The (start, end) line indexes of the part `  on_NAME do` ... `  end`."""
    start = next((index for index, line in enumerate(lines) if line == f"  on_{name} do"), None)
    if start is None:
        sys.exit(f"ci/cask.py: the cask has no on_{name} part; move it by hand")
    end = next(index for index in range(start + 1, len(lines)) if lines[index] == "  end")
    return start, end


def tag_part(channel):
    """The release's tag in a URL, from the cask's version: a beta's carries the build number."""
    return "v#{version.csv.first}-build.#{version.csv.second}" if channel == "beta" else "v#{version.csv.first}"


def moved(lines, name, version, build, sha, url):
    """The lines with the part NAME at VERSION,BUILD, its sha256 SHA and its url URL."""
    start, end = part(lines, name)
    body = []
    for line in lines[start + 1:end]:
        if re.match(r'^    version "[^"]*"$', line):
            line = f'    version "{version},{build}"'
        elif re.match(r'^    sha256 "[0-9a-f]+"$', line):
            line = f'    sha256 "{sha}"'
        elif re.match(r'^    url "[^"]*"$', line):
            line = url
        body.append(line)
    if url not in body or f'    sha256 "{sha}"' not in body or f'    version "{version},{build}"' not in body:
        sys.exit(f"ci/cask.py: the on_{name} part has no version, sha256 or url line to set; move it by hand")
    return lines[:start + 1] + body + lines[end:]


def renamed(lines):
    """The Linux caveat's Flatpak by where it is, not by the name it had before builds."""
    for index in range(len(lines) - 1):
        if (lines[index], lines[index + 1]) == OLD_FLATPAK:
            lines[index:index + 2] = NEW_FLATPAK
    return lines


def main():
    parser = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    parser.add_argument("cask")
    parser.add_argument("--version", nargs=2, metavar=("VERSION", "BUILD"), required=True)
    parser.add_argument("--channel", choices=("beta", "stable"), required=True)
    parser.add_argument("--linux", metavar="SHA256", required=True)
    parser.add_argument("--mac", metavar="SHA256", required=True)
    options = parser.parse_args()
    version, build = options.version
    if not VERSION.match(version) or not BUILD.match(build):
        sys.exit(f"ci/cask.py: {version} {build} is not a version (X.Y.Z) and a build number")
    for sha in (options.linux, options.mac):
        if not SHA.match(sha):
            sys.exit(f"ci/cask.py: {sha} is not a sha256")
    lines = Path(options.cask).read_text().rstrip("\n").split("\n")
    download = f"{REPOSITORY}/releases/download/{tag_part(options.channel)}/"
    lines = moved(lines, "macos", version, build, options.mac,
                  f'    url "{download}verso-#{{version.csv.first}}-#{{version.csv.second}}.dmg"')
    lines = moved(lines, "linux", version, build, options.linux,
                  f'    url "{download}verso-#{{version.csv.first}}-#{{version.csv.second}}-x86_64.tar.gz"')
    sys.stdout.write("\n".join(renamed(lines)) + "\n")


if __name__ == "__main__":
    main()
