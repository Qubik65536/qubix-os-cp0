#!/usr/bin/env python3
"""Checks the APT repository on the internet: whether each mirror serves what build-apt-site.py has just built.

A new domain needs some minutes for its certificate, and an old answer can stay in a cache for a minute. So it asks again.

    python3 scripts/check-apt-site.py --site packaging/apt/dist
"""

import argparse
import hashlib
import http.client
import importlib.util
import json
import sys
import time
import urllib.error
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
FILES = ["key.gpg", "manifest/latest.json", "manifest/latest.json.asc", "apt/dists/stable/InRelease", "apt/dists/stable/main/binary-arm64/Packages.gz"]

# The name of that script has hyphens, so import can't find it.
_spec = importlib.util.spec_from_file_location("release_manifest", ROOT / "scripts" / "generate-release-manifest.py")
release_manifest = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(release_manifest)


class NoRedirect(urllib.request.HTTPRedirectHandler):
    """Lets the answer 302 be looked at instead of followed."""

    def redirect_request(self, *_):
        return None


def ask(url, follow=True):
    """The status, the address that it leads to and the contents."""
    opener = urllib.request.build_opener() if follow else urllib.request.build_opener(NoRedirect)
    request = urllib.request.Request(url, headers={"User-Agent": "qubix-os-apt-check"})
    try:
        with opener.open(request, timeout=60) as answer:
            return answer.status, None, answer.read()
    except urllib.error.HTTPError as error:
        return error.code, error.headers.get("Location"), b""


def problem_with(mirror, site):
    """What is wrong with a mirror, or None."""
    for name in FILES:
        status, _, data = ask(f"{mirror}/{name}")
        if status != 200:
            return f"{name} answers {status}."
        if data != (site / name).read_bytes():
            return f"{name} isn't the one that was built."
    for artifact in json.loads((site / "manifest/latest.json").read_text(encoding="utf-8"))["artifacts"]:
        address = f"{mirror}/{artifact['path']}"
        status, target, _ = ask(address, follow=False)
        if (status, target) != (302, artifact["url"]):
            return f"{artifact['path']} answers {status} and leads to {target}."
        status, _, data = ask(address)
        if status != 200 or hashlib.sha256(data).hexdigest() != artifact["sha256"]:
            return f"{artifact['path']} ends with {status}, or with another file."
    return None


def main():
    parser = argparse.ArgumentParser(description="Checks that every mirror serves the site that was built.")
    parser.add_argument("--site", type=Path, default=ROOT / "packaging" / "apt" / "dist")
    parser.add_argument("--attempts", type=int, default=20)
    parser.add_argument("--wait", type=int, default=30, help="the seconds between two attempts")
    options = parser.parse_args()
    failed = False
    for mirror in release_manifest.MIRRORS:
        problem = "It wasn't asked."
        for attempt in range(options.attempts):
            if attempt:
                time.sleep(options.wait)
            try:
                problem = problem_with(mirror, options.site)
            # An answer that breaks off is no OSError.
            except (OSError, http.client.HTTPException) as error:
                problem = str(error) or repr(error)
            if problem is None:
                break
        print(f"{mirror}: {problem or 'All is well.'}")
        failed = failed or problem is not None
    sys.exit(1 if failed else 0)


if __name__ == "__main__":
    main()
