#!/usr/bin/env python3
"""The packaging check before a tag (ci/release.sh layout): what the tarball and the packages lay out, against the rpm's
%files and against each other, so a file left out fails in a minute rather than in a tagged build.

    linux/packaging/layout-check.py SPEC EXTENSION_DIR RPM_ROOT DEB_ROOT TARBALL_STAGE

The three trees come from `verso-tarball.sh` with VERSO_LAYOUT_ONLY and `verso-packages.sh --layout`, which lay out
every file with stand-ins for the programs and the Files extension, and build nothing. It checks that every file the
rpm's tree holds is in the spec's %files and that every %files line names one (rpmbuild stops at either), and that the
tarball and the deb hold the same files, each in its own place (TARBALL_PLACES), but for those one of them alone holds
(TARBALL_ONLY, PACKAGES_ONLY). Prints a line a problem, and exits 1 on any.
"""
import fnmatch
import re
import sys
from pathlib import Path

# Where a file of the tarball is in the packages: its folder there, by its folder in the tarball.
TARBALL_PLACES = [
    ("verso", "/usr/bin/verso"),
    ("verso-service", "/usr/bin/verso-service"),
    ("libexec/verso", "/usr/libexec/verso"),
    ("hicolor/", "/usr/share/icons/hicolor/"),
    ("icons/", "/usr/share/verso/icons/"),
    ("share/locale/", "/usr/share/locale/"),
    ("dev.hviid.Verso.desktop", "/usr/share/applications/dev.hviid.Verso.desktop"),
    # The Files extension: in Python for nautilus-python beside the tarball, in C in the packages.
    ("verso-nautilus.py", "{extensions}/libverso-nautilus.so"),
    ("THIRD-PARTY-LICENSES.md", "/usr/share/doc/verso/THIRD-PARTY-LICENSES.md"),
]
# The libraries a desktop may lack, which the tarball carries and the packages ask their system for.
TARBALL_ONLY = ["libexec/lib/*"]
# The packages' own: the update check's channel, the user service, the license.
PACKAGES_ONLY = ["/usr/share/verso/channel", "/usr/lib/systemd/user/verso.service", "/usr/share/doc/verso/copyright"]


def files(root):
    """A tree's files and links, as absolute paths from its root."""
    return {"/" + str(path.relative_to(root)) for path in Path(root).rglob("*") if path.is_file() or path.is_symlink()}


def spec_files(spec, extensions):
    """The %files lines of the spec, its macros expanded, as (line, pattern, whether it is a folder)."""
    macros = {"_bindir": "/usr/bin", "_libexecdir": "/usr/libexec", "_datadir": "/usr/share",
              "_licensedir": "/usr/share/licenses", "name": "verso", "nautilus_extensiondir": extensions}
    lines, inside = [], False
    for line in Path(spec).read_text().splitlines():
        line = line.strip()
        if line.startswith("%files"):
            inside = True
            continue
        if inside and line.startswith("%") and not line.startswith(("%{", "%license", "%doc", "%dir")):
            inside = False
        if not inside or not line or line.startswith("#"):
            continue
        path = re.sub(r"^%(license|doc|dir)\s+", "", line)
        path = re.sub(r"%\{(\w+)\}", lambda match: macros.get(match.group(1), match.group(0)), path)
        lines.append((line, path.rstrip("/"), path.endswith("/")))
    return lines


def matches(pattern, path):
    # rpm's globs, as the shell's: `*` stays within a folder.
    return re.fullmatch(fnmatch.translate(pattern).replace(".*", "[^/]*"), path) is not None


def main(spec, extensions, rpm_root, deb_root, tarball):
    problems = []
    rpm = files(rpm_root)
    entries = spec_files(spec, extensions)
    for path in sorted(rpm):
        if not any(path.startswith(pattern + "/") if folder else matches(pattern, path)
                   for _, pattern, folder in entries):
            problems.append(f"rpm: {path} is laid out, and not in verso.spec's %files")
    for line, pattern, folder in entries:
        if not any(path.startswith(pattern + "/") if folder else matches(pattern, path) for path in rpm):
            problems.append(f"rpm: verso.spec's %files line `{line}` names no file laid out")

    deb = files(deb_root)
    places = [(source, target.format(extensions=extensions)) for source, target in TARBALL_PLACES]
    mapped = set()
    for path in sorted(files(tarball)):
        relative = path[1:]
        if any(fnmatch.fnmatch(relative, pattern) for pattern in TARBALL_ONLY):
            continue
        place = next((target + relative[len(source):] if source.endswith("/") else target
                      for source, target in places
                      if (relative.startswith(source) if source.endswith("/") else relative == source)), None)
        if place is None:
            problems.append(f"tarball: {relative} has no place in the packages (layout-check.py, TARBALL_PLACES)")
        elif place not in deb:
            problems.append(f"deb: lacks {place}, which the tarball has as {relative}")
        else:
            mapped.add(place)
    for path in sorted(deb - mapped - set(PACKAGES_ONLY)):
        problems.append(f"tarball: lacks the deb's {path} (or layout-check.py, PACKAGES_ONLY, should name it)")

    for problem in problems:
        print(problem)
    print(f"{len(rpm)} files in the rpm, {len(deb)} in the deb, {len(files(tarball))} in the tarball: "
          + ("they agree" if not problems else f"{len(problems)} problem{'s' if len(problems) > 1 else ''}"))
    return 1 if problems else 0


if __name__ == "__main__":
    if len(sys.argv) != 6:
        sys.exit(__doc__)
    sys.exit(main(*sys.argv[1:]))
