#!/usr/bin/env python3
"""Keeps the version in one place, the file VERSION.

Zig reads versions only from its own manifests, and the guides name the downloads, so these have copies.

    python3 scripts/version.py          checks that every copy says what VERSION says
    python3 scripts/version.py --sync   writes the version of VERSION into every copy
"""

import argparse
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
NUMBER = r"[0-9]+\.[0-9]+\.[0-9]+"

# Settings shows the version of the kit, and build.zig stops when these two differ.
MANIFESTS = ["build.zig.zon", "kit/build.zig.zon"]
# Only the names and links of downloads are copies. Sentences about a version, such as "before 0.1.0", stay as they are.
GUIDES = ["README.md", "docs/1-using-qubix-os", "docs/2-making-apps"]
MANIFEST_VERSION = re.compile(rf'^(    \.version = "){NUMBER}(",)$', re.MULTILINE)
DOWNLOADS = [
    re.compile(rf"(qubix-os_){NUMBER}(_arm64\.deb)"),
    re.compile(rf"(releases/download/v){NUMBER}(/)"),
]


def read_version(root=ROOT):
    """The version of Qubix OS, such as 0.1.0."""
    version = (root / "VERSION").read_text(encoding="utf-8").strip()
    if not re.fullmatch(NUMBER, version):
        sys.exit("VERSION has to have three numbers with points between them, such as 0.1.0.")
    return version


def with_version(patterns, text, version):
    for pattern in patterns:
        text = pattern.sub(rf"\g<1>{version}\g<2>", text)
    return text


def copies(root):
    """Each file with a copy of the version, and the patterns that find it there."""
    for name in MANIFESTS:
        path = root / name
        if len(MANIFEST_VERSION.findall(path.read_text(encoding="utf-8"))) != 1:
            sys.exit(f"{name} has no line with its version, or more than one.")
        yield path, [MANIFEST_VERSION]
    for name in GUIDES:
        path = root / name
        for page in [path] if path.is_file() else sorted(path.rglob("*.md")):
            yield page, DOWNLOADS


def main():
    parser = argparse.ArgumentParser(description="Checks or writes the copies of the version in VERSION.")
    parser.add_argument("--sync", action="store_true", help="write the version into every copy")
    options = parser.parse_args()
    version = read_version()
    differing = []
    for path, patterns in copies(ROOT):
        text = path.read_text(encoding="utf-8")
        wanted = with_version(patterns, text, version)
        if text != wanted:
            differing.append(str(path.relative_to(ROOT)))
            if options.sync:
                path.write_text(wanted, encoding="utf-8")
    if options.sync:
        print("\n".join(f"{name} has the version {version} now." for name in differing) or f"Every copy already said {version}.")
        return
    problems = [f"{name} doesn't say {version}. Run python3 scripts/version.py --sync." for name in differing]
    if not re.search(rf"^## {re.escape(version)}\b", (ROOT / "CHANGELOG.md").read_text(encoding="utf-8"), re.MULTILINE):
        problems.append(f"CHANGELOG.md has no heading for {version}.")
    if problems:
        sys.exit("\n".join(problems))
    print(f"Every copy says {version}.")


if __name__ == "__main__":
    main()
