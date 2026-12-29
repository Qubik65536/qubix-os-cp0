#!/usr/bin/env python3
"""Builds the APT repository as a folder of static files, for the Cloudflare Worker of packaging/apt.

It reads the published releases from GitHub and lists the Debian package of each one, so older versions stay available.
The packages themselves stay on GitHub: a rule in _redirects leads there from the path that apt asks for.

    python3 scripts/build-apt-site.py --sign     as the workflow does, with the private key in gpg
    python3 scripts/build-apt-site.py            the same without signatures, to look at the files
"""

import argparse
import base64
import gzip
import hashlib
import importlib.util
import json
import os
import re
import shutil
import subprocess
import sys
import urllib.request
from datetime import datetime, timezone
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
APT = ROOT / "packaging" / "apt"
KEYRING = APT / "qubix-os-archive-keyring.asc"
TAG = re.compile(r"v([0-9]+\.[0-9]+\.[0-9]+)")
# As qubix-update reads one.
NUMBER = re.compile(r"[0-9]{1,6}\.[0-9]{1,6}\.[0-9]{1,6}")
FIRST_VERSION = "0.1.0"
# What Cloudflare takes at most in one _redirects file without patterns.
MAX_REDIRECTS = 2000
MAX_PACKAGE = 200 * 1024 * 1024
HEADERS = """\
/apt/dists/*
  Cache-Control: public, max-age=60, must-revalidate
/manifest/*
  Cache-Control: public, max-age=60, must-revalidate
"""

# The name of that script has hyphens, so import can't find it.
_spec = importlib.util.spec_from_file_location("release_manifest", ROOT / "scripts" / "generate-release-manifest.py")
release_manifest = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(release_manifest)


def numbers(version):
    return tuple(int(part) for part in version.split("."))


def dearmored(text):
    """The binary form of a public key, which apt reads from a .gpg file."""
    lines = [line.strip() for line in text.splitlines()]
    start = lines.index("", lines.index("-----BEGIN PGP PUBLIC KEY BLOCK-----"))
    body = lines[start + 1 : lines.index("-----END PGP PUBLIC KEY BLOCK-----")]
    # The line with = in front is a checksum of the armour.
    return base64.b64decode("".join(line for line in body if not line.startswith("=")), validate=True)


def fetch(url, limit, token=None):
    headers = {"User-Agent": "qubix-os-apt-site", "Accept": "application/vnd.github+json, application/octet-stream"}
    if token:
        headers["Authorization"] = f"Bearer {token}"
    with urllib.request.urlopen(urllib.request.Request(url, headers=headers), timeout=60) as answer:
        data = answer.read(limit + 1)
    if len(data) > limit:
        raise ValueError(f"{url} is larger than {limit} bytes.")
    return data


def fetch_releases(token):
    """All releases, as the API of GitHub describes them."""
    releases = []
    for page in range(1, 100):
        url = f"https://api.github.com/repos/{release_manifest.REPOSITORY}/releases?per_page=100&page={page}"
        found = json.loads(fetch(url, 64 * 1024 * 1024, token))
        releases += found
        if len(found) < 100:
            break
    return releases


def packages_in(releases):
    """The package of each published version, as (version, asset). A draft or a trial version isn't for every device."""
    for release in releases:
        tag = TAG.fullmatch(release["tag_name"])
        if not tag or release["draft"] or release["prerelease"]:
            continue
        name = f"qubix-os_{tag[1]}_arm64.deb"
        for asset in release["assets"]:
            if asset["name"] == name and asset["state"] == "uploaded":
                yield tag[1], asset


def stanza_of(package, version, name):
    """What the index Packages says about one package."""
    control = release_manifest.control_of(package)
    for field, wanted in (("Package", "qubix-os"), ("Version", version), ("Architecture", "arm64")):
        found = release_manifest.field_of(control, field)
        if found != wanted:
            raise ValueError(f"{name} has the {field} {found!r}, and not {wanted!r}.")
    # apt puts this path after the address of the repository, which ends in /apt.
    path = f"{release_manifest.POOL}/{name}".removeprefix("apt/")
    return f"{control}\nFilename: {path}\nSize: {len(package)}\nSHA256: {hashlib.sha256(package).hexdigest()}\n"


def release_file(files, date):
    """The file Release, with the checksum of each index. [files] has their contents by their path."""
    lines = [
        "Origin: Qubix OS",
        "Label: Qubix OS",
        "Suite: stable",
        "Codename: stable",
        f"Date: {date.strftime('%a, %d %b %Y %H:%M:%S UTC')}",
        "Architectures: arm64",
        "Components: main",
        "Description: Qubix OS for the M5Stack CardputerZero",
        "SHA256:",
    ]
    lines += [f" {hashlib.sha256(data).hexdigest()} {len(data)} {path}" for path, data in sorted(files.items())]
    return "\n".join(lines) + "\n"


def site_of(found, date):
    """Every file of the site by its path, without signatures. [found] has (version, asset, package) for each release."""
    if not found:
        raise ValueError("No published release has a package, so there is nothing to serve.")
    found = sorted(found, key=lambda one: numbers(one[0]), reverse=True)
    stanzas, redirects, entries = [], [], {}
    for version, asset, package in found:
        sha256 = hashlib.sha256(package).hexdigest()
        if len(package) != asset["size"] or asset.get("digest") not in (None, f"sha256:{sha256}"):
            raise ValueError(f"{asset['name']} isn't what GitHub says about it.")
        entry = release_manifest.package_artifact(asset["name"], version, package)
        if asset["browser_download_url"] != entry["url"]:
            raise ValueError(f"{asset['name']} has the unexpected address {asset['browser_download_url']}.")
        entries[version] = entry
        stanzas.append(stanza_of(package, version, asset["name"]))
        redirects.append(f"/{entry['path']} {entry['url']} 302\n")
    if len(redirects) > MAX_REDIRECTS:
        raise ValueError(f"Cloudflare takes {MAX_REDIRECTS} redirects, and these are {len(redirects)}.")
    index = "\n".join(stanzas).encode("utf-8")
    indexes = {"main/binary-arm64/Packages": index, "main/binary-arm64/Packages.gz": gzip.compress(index, mtime=0)}
    newest = found[0][0]
    site = {f"apt/dists/stable/{path}": data for path, data in indexes.items()}
    site["apt/dists/stable/Release"] = release_file(indexes, date).encode("utf-8")
    site["manifest/latest.json"] = release_manifest.text_of(release_manifest.manifest_of(newest, [entries[newest]])).encode("utf-8")
    site["key.gpg"] = dearmored(KEYRING.read_text(encoding="ascii"))
    # The same bytes as in the package, so that dpkg asks nothing when somebody has put this file there by hand before.
    site["qubix-os.sources"] = (APT / "qubix-os.sources").read_bytes()
    site["_headers"] = HEADERS.encode("utf-8")
    site["_redirects"] = "".join(redirects).encode("utf-8")
    return site


def released_manifest(releases, version):
    """The manifest that a release brought along, or None."""
    for release in releases:
        if release["tag_name"] == f"v{version}" and not release["draft"]:
            for asset in release["assets"]:
                if asset["name"] == "release-manifest.json" and asset["state"] == "uploaded":
                    return fetch(asset["browser_download_url"], 1024 * 1024)
    return None


def checked_manifest(given, generated):
    """The manifest of the release, if it names the same artifacts. It knows best from which versions one can update."""
    ours, theirs = json.loads(generated), json.loads(given)
    for field in ("schema_version", "version", "channel", "target_board", "artifacts"):
        if ours[field] != theirs.get(field):
            raise ValueError(f"The manifest of {ours['version']} says something else about {field} than its package.")
    minimum = theirs.get("min_upgrade_from")
    if not isinstance(minimum, str) or not NUMBER.fullmatch(minimum) or numbers(minimum) > numbers(ours["version"]):
        raise ValueError(f"The manifest of {ours['version']} has the min_upgrade_from {minimum!r}, which is no version that can update to it.")
    # The shell of qubix-update drops line feeds at the end and adds one again, and the signature is about every byte.
    if not given.endswith(b"}\n"):
        raise ValueError(f"The manifest of {ours['version']} doesn't end with one line feed.")
    return given


def manifest_to_serve(releases, version, generated):
    """The manifest for the site. Only 0.1.0 is from before there were any, and for it the generated one is right. For any other release a
    made-up one could let devices update that must not go straight to it."""
    given = released_manifest(releases, version)
    if given is None:
        if version != FIRST_VERSION:
            raise ValueError(f"The release of {version} has no release-manifest.json.")
        return generated
    return checked_manifest(given, generated)


def sign(site):
    """Signs Release in both ways that apt knows, and the manifest for qubix-update. Then it checks them with the key that devices have."""
    folder = site / "apt" / "dists" / "stable"
    release, manifest = folder / "Release", site / "manifest" / "latest.json"
    gpg = ["gpg", "--batch", "--yes", "--pinentry-mode", "loopback", "--passphrase", "", "--digest-algo", "SHA512", "--armor"]
    subprocess.run([*gpg, "--detach-sign", "--output", str(folder / "Release.gpg"), str(release)], check=True)
    subprocess.run([*gpg, "--clearsign", "--output", str(folder / "InRelease"), str(release)], check=True)
    subprocess.run([*gpg, "--detach-sign", "--output", f"{manifest}.asc", str(manifest)], check=True)
    # Another key in the secret than in the package would lock out every device.
    keyring = str(site / "key.gpg")
    subprocess.run(["gpgv", "--keyring", keyring, str(folder / "InRelease")], check=True)
    subprocess.run(["gpgv", "--keyring", keyring, str(folder / "Release.gpg"), str(release)], check=True)
    subprocess.run(["gpgv", "--keyring", keyring, f"{manifest}.asc", str(manifest)], check=True)


def main():
    parser = argparse.ArgumentParser(description="Builds the APT repository from the releases on GitHub.")
    parser.add_argument("--output", type=Path, default=APT / "dist", help="the folder for the site, which is made anew")
    parser.add_argument("--sign", action="store_true", help="sign it with the private key that gpg has")
    options = parser.parse_args()
    token = os.environ.get("GITHUB_TOKEN")
    try:
        releases = fetch_releases(token)
        # A download needs no token, and it must not go to the server that GitHub leads to.
        found = [(version, asset, fetch(asset["browser_download_url"], MAX_PACKAGE)) for version, asset in packages_in(releases)]
        site = site_of(found, datetime.now(timezone.utc))
        newest = max((version for version, _, _ in found), key=numbers)
        site["manifest/latest.json"] = manifest_to_serve(releases, newest, site["manifest/latest.json"])
    except (OSError, ValueError) as error:
        sys.exit(f"The site couldn't be built: {error}")
    if options.output.exists():
        shutil.rmtree(options.output)
    for path, data in site.items():
        (options.output / path).parent.mkdir(parents=True, exist_ok=True)
        (options.output / path).write_bytes(data)
    if options.sign:
        sign(options.output)
    print(f"The site has {len(found)} versions. The newest is {newest}.")


if __name__ == "__main__":
    main()
