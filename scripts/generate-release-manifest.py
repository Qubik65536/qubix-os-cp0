#!/usr/bin/env python3
"""Writes release-manifest.json, which says what a release has, and a checksum file beside each artifact.

The same files always give the same text: there is no time and no path of this computer in it. The release has it as a
download, and the APT site serves it as manifest/latest.json. docs/3-changing-qubix-os/3-system/21-updates-and-images.md
explains each field.

    python3 scripts/generate-release-manifest.py --output . qubix-os_0.1.0_arm64.deb
"""

import argparse
import hashlib
import io
import json
import re
import sys
import tarfile
from pathlib import Path

SCHEMA_VERSION = 1
REPOSITORY = "Qubik65536/qubix-os-cp0"
# In the order in which devices ask them. The first is the primary one.
MIRRORS = ["https://apt.qubik65536.top", "https://apt.ixor.tech", "https://apt.qubik.top"]
TARGET_BOARD = "m5stack-cardputerzero"
# The oldest version that can go straight to this one. Raise it only when a release can't read the files of an older one.
MIN_UPGRADE_FROM = "0.1.0"
POOL = "apt/pool/main/q/qubix-os"
PACKAGE_NAME = re.compile(r"qubix-os_([0-9]+\.[0-9]+\.[0-9]+)_arm64\.deb")


def members_of(archive):
    """The files of an ar archive, which a Debian package is."""
    if not archive.startswith(b"!<arch>\n"):
        raise ValueError("This is no Debian package.")
    at = 8
    while at + 60 <= len(archive):
        header = archive[at : at + 60]
        size = int(header[48:58])
        yield header[:16].decode("ascii").strip().rstrip("/"), archive[at + 60 : at + 60 + size]
        at += 60 + size + size % 2


def control_of(package):
    """The text of the file control, without empty lines at its end."""
    for name, data in members_of(package):
        if name.startswith("control.tar"):
            with tarfile.open(fileobj=io.BytesIO(data)) as archive:
                for member in archive:
                    if member.name.removeprefix("./") == "control":
                        return archive.extractfile(member).read().decode("utf-8").rstrip("\n")
    raise ValueError("The package has no control file.")


def field_of(control, name):
    found = re.search(rf"^{name}: *(.*)$", control, re.MULTILINE)
    return found[1].strip() if found else ""


def package_artifact(name, version, package):
    """The entry of the Debian package. Its path is the same on every mirror, which redirects it to the URL."""
    found = PACKAGE_NAME.fullmatch(name)
    if not found or found[1] != version:
        raise ValueError(f"{name} isn't the package of version {version}.")
    unpacked = field_of(control_of(package), "Installed-Size")
    if not unpacked.isdecimal():
        raise ValueError(f"{name} doesn't say how large it is when it is unpacked.")
    return {
        "kind": "deb",
        "package": "qubix-os",
        "architecture": "arm64",
        "path": f"{POOL}/{name}",
        "url": f"https://github.com/{REPOSITORY}/releases/download/v{version}/{name}",
        "size": len(package),
        # Debian counts it in KiB.
        "installed_size": int(unpacked) * 1024,
        "sha256": hashlib.sha256(package).hexdigest(),
    }


def manifest_of(version, artifacts, channel="stable", min_upgrade_from=MIN_UPGRADE_FROM):
    return {
        "schema_version": SCHEMA_VERSION,
        "version": version,
        "channel": channel,
        "min_upgrade_from": min_upgrade_from,
        "target_board": TARGET_BOARD,
        "mirrors": MIRRORS,
        "artifacts": sorted(artifacts, key=lambda artifact: artifact["path"]),
    }


def text_of(manifest):
    return json.dumps(manifest, indent=2) + "\n"


def main():
    parser = argparse.ArgumentParser(description="Writes release-manifest.json and a .sha256 file for each artifact.")
    parser.add_argument("artifacts", nargs="+", type=Path, help="the Debian package of this version")
    parser.add_argument("--channel", default="stable")
    parser.add_argument("--output", type=Path, default=Path("."), help="the folder for the files")
    options = parser.parse_args()
    version = (Path(__file__).resolve().parent.parent / "VERSION").read_text(encoding="utf-8").strip()
    options.output.mkdir(parents=True, exist_ok=True)
    entries = []
    for path in options.artifacts:
        try:
            entries.append(package_artifact(path.name, version, path.read_bytes()))
        except ValueError as error:
            sys.exit(str(error))
        # As sha256sum writes it, so that sha256sum -c reads it.
        (options.output / f"{path.name}.sha256").write_text(f"{entries[-1]['sha256']}  {path.name}\n", encoding="utf-8")
    (options.output / "release-manifest.json").write_text(text_of(manifest_of(version, entries, options.channel)), encoding="utf-8")


if __name__ == "__main__":
    main()
