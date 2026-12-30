#!/usr/bin/env python3
"""Tests what updates Qubix OS: the version, the release manifest, the APT site, qubix-update, qubix-backup and the package's scripts.

It needs no root, no network and no device, only GnuPG for real signatures. Other programs of the system are stand-ins, and every path of
the device is in a scratch folder.

    python3 scripts/test_updates.py
"""

import errno
import gzip
import hashlib
import http.client
import importlib.util
import io
import json
import os
import re
import shutil
import signal
import stat
import subprocess
import sys
import tarfile
import tempfile
import time
import unittest
import unittest.mock
from datetime import datetime, timezone
from pathlib import Path

# The test of the signatures puts another one in its place.
subprocess_run = subprocess.run

ROOT = Path(__file__).resolve().parent.parent
PACKAGING = ROOT / "packaging"
MIRRORS = ["https://apt.qubik65536.top", "https://apt.ixor.tech", "https://apt.qubik.top"]


def load(name):
    """A script as a module. Their names have hyphens, so import can't find them."""
    spec = importlib.util.spec_from_file_location(name.replace("-", "_"), ROOT / "scripts" / f"{name}.py")
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


release_manifest = load("generate-release-manifest")
apt_site = load("build-apt-site")
check_apt_site = load("check-apt-site")
version = load("version")


def debian_package(number, name="qubix-os", architecture="arm64"):
    """A small package with the form of the real one. Its control.tar isn't compressed either."""
    control = f"Package: {name}\nVersion: {number}\nArchitecture: {architecture}\nInstalled-Size: 64098\nDescription: A home screen\n More of it.\n".encode()
    packed = io.BytesIO()
    with tarfile.open(fileobj=packed, mode="w") as archive:
        member = tarfile.TarInfo("./control")
        member.size = len(control)
        archive.addfile(member, io.BytesIO(control))
    text = b"!<arch>\n"
    for file, data in (("debian-binary", b"2.0\n"), ("control.tar", packed.getvalue()), ("data.tar.xz", b"odd")):
        text += f"{file:<16}{0:<12}{0:<6}{0:<6}{'100644':<8}{len(data):<10}`\n".encode() + data + b"\n" * (len(data) % 2)
    return text


def release_of(number, package, **changes):
    """What GitHub says about a release."""
    name = f"qubix-os_{number}_arm64.deb"
    asset = {
        "name": name, "state": "uploaded", "size": len(package), "digest": "sha256:" + hashlib.sha256(package).hexdigest(),
        "browser_download_url": f"https://github.com/Qubik65536/qubix-os-cp0/releases/download/v{number}/{name}",
    }
    return {"tag_name": f"v{number}", "draft": False, "prerelease": False, "assets": [asset], **changes}


class Version(unittest.TestCase):
    def test_every_copy_follows(self):
        text = "qubix-os_0.1.0_arm64.deb before 0.1.0 releases/download/v0.1.0/x\n"
        self.assertEqual(version.with_version(version.DOWNLOADS, text, "1.2.3"), "qubix-os_1.2.3_arm64.deb before 0.1.0 releases/download/v1.2.3/x\n")
        for path, patterns in version.copies(ROOT):
            text = path.read_text(encoding="utf-8")
            self.assertEqual(version.with_version(patterns, text, version.read_version()), text, path)

    def test_the_lists_of_mirrors_agree(self):
        self.assertEqual(release_manifest.MIRRORS, MIRRORS)
        self.assertIn("mirrors=(" + " ".join(MIRRORS) + ")", (PACKAGING / "qubix-update").read_text(encoding="utf-8"))
        worker = (PACKAGING / "apt/wrangler.jsonc").read_text(encoding="utf-8")
        worker = json.loads(re.sub(r"^\s*//.*$", "", worker, flags=re.MULTILINE))
        self.assertEqual(worker["routes"], [{"pattern": mirror.removeprefix("https://"), "custom_domain": True} for mirror in MIRRORS])
        self.assertIn(f"URIs: {MIRRORS[0]}/apt\n", (PACKAGING / "apt/qubix-os.sources").read_text(encoding="utf-8"))


class Manifest(unittest.TestCase):
    def test_the_same_files_give_the_same_text(self):
        number = version.read_version()
        with tempfile.TemporaryDirectory() as folder:
            package = Path(folder) / f"qubix-os_{number}_arm64.deb"
            package.write_bytes(debian_package(number))
            texts = []
            for output in ("one", "two"):
                subprocess.run([sys.executable, ROOT / "scripts/generate-release-manifest.py", "--output", Path(folder) / output, package], check=True)
                texts.append([path.read_text(encoding="utf-8") for path in sorted((Path(folder) / output).iterdir())])
            self.assertEqual(texts[0], texts[1])
            checksum, manifest = texts[0]
            self.assertEqual(checksum, f"{hashlib.sha256(package.read_bytes()).hexdigest()}  {package.name}\n")
            manifest = json.loads(manifest)
            self.assertEqual(list(manifest), ["schema_version", "version", "channel", "min_upgrade_from", "target_board", "mirrors", "artifacts"])
            self.assertEqual(manifest["artifacts"][0]["path"], f"apt/pool/main/q/qubix-os/{package.name}")
            self.assertEqual(manifest["artifacts"][0]["installed_size"], 64098 * 1024)
            wrong = Path(folder) / "qubix-os_99.0.0_arm64.deb"
            wrong.write_bytes(b"")
            self.assertNotEqual(subprocess.run([sys.executable, ROOT / "scripts/generate-release-manifest.py", "--output", folder, wrong], capture_output=True).returncode, 0)


class Site(unittest.TestCase):
    date = datetime(2026, 12, 28, 9, 5, tzinfo=timezone.utc)

    def found(self, *numbers):
        packages = {number: debian_package(number) for number in numbers}
        releases = [release_of(number, package) for number, package in packages.items()]
        return [(number, asset, packages[number]) for number, asset in apt_site.packages_in(releases)]

    def test_all_versions_are_listed(self):
        site = apt_site.site_of(self.found("0.1.0", "0.10.0", "0.9.0"), self.date)
        packages = site["apt/dists/stable/main/binary-arm64/Packages"].decode()
        self.assertEqual(re.findall("^Version: (.*)$", packages, re.MULTILINE), ["0.10.0", "0.9.0", "0.1.0"])
        self.assertEqual(gzip.decompress(site["apt/dists/stable/main/binary-arm64/Packages.gz"]).decode(), packages)
        self.assertEqual(len(packages.split("\n\n")), 3)
        self.assertIn("\nFilename: pool/main/q/qubix-os/qubix-os_0.1.0_arm64.deb\nSize: ", packages)
        self.assertEqual(json.loads(site["manifest/latest.json"])["version"], "0.10.0")
        release = site["apt/dists/stable/Release"].decode()
        self.assertIn("\nDate: Mon, 28 Dec 2026 09:05:00 UTC\n", release)
        for checksum, size, path in re.findall("^ ([0-9a-f]{64}) ([0-9]+) (.+)$", release, re.MULTILINE):
            data = site["apt/dists/stable/" + path]
            self.assertEqual((hashlib.sha256(data).hexdigest(), str(len(data))), (checksum, size))

    def test_each_package_leads_to_github(self):
        lines = apt_site.site_of(self.found("0.1.0", "0.2.0"), self.date)["_redirects"].decode().splitlines()
        self.assertEqual(lines, [
            f"/apt/pool/main/q/qubix-os/qubix-os_{number}_arm64.deb https://github.com/Qubik65536/qubix-os-cp0/releases/download/v{number}/qubix-os_{number}_arm64.deb 302"
            for number in ("0.2.0", "0.1.0")])

    def test_what_isnt_for_everyone_stays_out(self):
        package = debian_package("0.2.0")
        releases = [release_of("0.2.0", package, draft=True), release_of("0.2.0", package, prerelease=True), release_of("0.2.0", package, assets=[]),
                    release_of("0.2.0", package, tag_name="nightly")]
        self.assertEqual(list(apt_site.packages_in(releases)), [])
        with self.assertRaises(ValueError):
            apt_site.site_of([], self.date)

    def test_a_wrong_package_stops_the_build(self):
        (number, asset, package), = self.found("0.1.0")
        for wrong in [(number, asset, package + b"x"), (number, {**asset, "digest": "sha256:" + "0" * 64}, package),
                      (number, {**asset, "browser_download_url": "https://example.org/x.deb"}, package)]:
            with self.assertRaises(ValueError):
                apt_site.site_of([wrong], self.date)
        for other in (debian_package("0.2.0"), debian_package("0.1.0", name="other"), debian_package("0.1.0", architecture="amd64")):
            with self.assertRaises(ValueError):
                apt_site.stanza_of(other, "0.1.0", "qubix-os_0.1.0_arm64.deb")

    def test_the_key_is_the_one_of_the_package(self):
        key = apt_site.site_of(self.found("0.1.0"), self.date)["key.gpg"]
        self.assertIn(hashlib.sha256(key).hexdigest(), (ROOT / "scripts/qubix/test/test_qubix.ml").read_text(encoding="utf-8"))

    def test_the_manifest_of_a_release_counts(self):
        ours = apt_site.site_of(self.found("0.2.0"), self.date)["manifest/latest.json"]
        given = {**json.loads(ours), "min_upgrade_from": "0.1.5"}
        self.assertEqual(json.loads(apt_site.checked_manifest(release_manifest.text_of(given).encode(), ours))["min_upgrade_from"], "0.1.5")
        with self.assertRaises(ValueError):
            apt_site.checked_manifest(release_manifest.text_of({**given, "artifacts": []}).encode(), ours)
        with self.assertRaises(ValueError):
            apt_site.checked_manifest(json.dumps(given).encode(), ours)
        for wrong in (None, "", "0.2", "0.3.0", 1):
            with self.assertRaises(ValueError):
                apt_site.checked_manifest(release_manifest.text_of({**given, "min_upgrade_from": wrong}).encode(), ours)

    def test_only_the_first_release_may_lack_a_manifest(self):
        for number in ("0.1.0", "0.2.0"):
            release = release_of(number, debian_package(number))
            ours = apt_site.site_of(self.found(number), self.date)["manifest/latest.json"]
            if number == "0.1.0":
                self.assertEqual(apt_site.manifest_to_serve([release], number, ours), ours)
            else:
                with self.assertRaisesRegex(ValueError, "The release of 0.2.0 has no release-manifest.json."):
                    apt_site.manifest_to_serve([release], number, ours)
        given = release_manifest.text_of({**json.loads(ours), "min_upgrade_from": "0.1.5"}).encode()
        release["assets"].append({"name": "release-manifest.json", "state": "uploaded", "browser_download_url": "https://example.org/m"})
        with unittest.mock.patch.object(apt_site, "fetch", lambda *_: given):
            self.assertEqual(apt_site.manifest_to_serve([release], "0.2.0", ours), given)


class SiteCheck(unittest.TestCase):
    def test_an_answer_that_breaks_off_is_asked_for_again(self):
        for error in (http.client.IncompleteRead(b"", 5), http.client.BadStatusLine(""), ConnectionResetError("reset")):
            answers = [error, None, None, None]
            with self.subTest(error=error), unittest.mock.patch.object(check_apt_site, "problem_with", side_effect=answers) as asked, \
                    unittest.mock.patch.object(sys, "argv", ["check-apt-site.py", "--wait", "0"]), unittest.mock.patch.object(sys, "stdout", io.StringIO()) as said:
                with self.assertRaises(SystemExit) as ended:
                    check_apt_site.main()
                self.assertEqual((ended.exception.code, asked.call_count, said.getvalue().count("All is well.")), (0, 4, 3))


class Workflow(unittest.TestCase):
    def test_only_a_fork_may_go_without_the_secrets(self):
        text = (ROOT / ".github/workflows/apt-repo.yml").read_text(encoding="utf-8")
        script = re.search(r"id: secrets\n.*?run: \|\n(.*?)\n      #", text, re.DOTALL)[1]
        secrets = {"APT_GPG_PRIVATE_KEY": "a", "CLOUDFLARE_API_TOKEN": "b", "CLOUDFLARE_ACCOUNT_ID": "c"}
        for repository, given, status, ready in [("Qubik65536/qubix-os-cp0", secrets, 0, "yes"), ("ada/qubix-os-cp0", {}, 0, "no"), ("ada/qubix-os-cp0", secrets, 0, "yes"),
                                                 ("Qubik65536/qubix-os-cp0", {**secrets, "CLOUDFLARE_API_TOKEN": ""}, 1, None)]:
            with tempfile.NamedTemporaryFile("r") as output:
                environment = {"PATH": os.environ["PATH"], "GITHUB_REPOSITORY": repository, "GITHUB_OUTPUT": output.name, **dict.fromkeys(secrets, ""), **given}
                ran = subprocess.run(["bash", "-e", "-c", script], env=environment, capture_output=True, text=True)
                self.assertEqual((ran.returncode, output.read()), (status, f"ready={ready}\n" if ready else ""), ran.stdout + ran.stderr)
        self.assertIn("The secret CLOUDFLARE_API_TOKEN is missing.", ran.stdout)


class Scratch(unittest.TestCase):
    """A folder in place of the device, with stand-ins for its programs in front of the PATH."""

    # A stand-in for dpkg-deb reads this in place of a real package.
    @staticmethod
    def fake_deb(number, name="qubix-os"):
        return f"Package: {name}\nVersion: {number}\nArchitecture: arm64\nInstalled-Size: 64098\n{'-' * 1000}\n".encode()

    def setUp(self):
        scratch = tempfile.TemporaryDirectory()
        self.addCleanup(scratch.cleanup)
        self.at = Path(os.path.realpath(scratch.name))
        for folder in ("bin", "web", "home", "root"):
            (self.at / folder).mkdir()
        self.environment = {"PATH": f"{self.at}/bin:/usr/bin:/bin:/usr/sbin:/sbin", "HOME": f"{self.at}/home", "FAKE": str(self.at)}
        # The Python that runs the tests, as that of macOS is too old.
        (self.at / "bin/python3").symlink_to(sys.executable)

    def stand_in(self, name, text):
        path = self.at / "bin" / name
        path.write_text(f"#!/bin/bash\n{text}\n", encoding="utf-8")
        path.chmod(0o755)

    def run_script(self, *arguments, **options):
        return subprocess.run([str(argument) for argument in arguments], env=self.environment, capture_output=True, text=True, cwd=self.at, **options)


# Runs what it is given as systemd does: in a session of its own, which lives on when whoever asked for it is gone.
SYSTEMD_RUN = """#!{python}
import os, subprocess, sys, time
environment, log, expands, rest = dict(os.environ), None, True, sys.argv[1:]
while rest[0].startswith("--"):
    name, _, value = rest.pop(0).partition("=")
    if name == "--setenv":
        key, _, value = value.partition("=")
        environment[key] = value
    elif (name, value) == ("--expand-environment", "no"):
        expands = False
    elif value.startswith("StandardError=append:"):
        log = value.removeprefix("StandardError=append:")
if expands:
    rest = [os.path.expandvars(one) for one in rest]
unit = os.environ["FAKE"] + "/unit"
if os.path.exists(os.environ["FAKE"] + "/late"):
    time.sleep(2)
if os.path.exists(unit):
    sys.exit("Failed to start transient service unit: Unit qubix-update-apply.service was already loaded.")
open(unit, "w").close()
if os.fork() == 0:
    os.setsid()
    with open(log, "ab") as into:
        status = subprocess.run(rest, env=environment, stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=into).returncode
    os.unlink(unit)
    os._exit(min(abs(status), 255))
sys.exit(os.waitstatus_to_exitcode(os.wait()[1]))
"""


class Update(Scratch):
    @classmethod
    def setUpClass(cls):
        """A key of our own in place of the real one, and one of somebody else. The agent of gpg wants a short path."""
        folder = tempfile.TemporaryDirectory(dir="/tmp")
        cls.addClassCleanup(folder.cleanup)
        cls.keys = Path(folder.name)
        cls.addClassCleanup(subprocess.run, ["gpgconf", "--homedir", folder.name, "--kill", "all"], capture_output=True)
        for name in ("ours", "other"):
            cls.gpg("--quick-gen-key", name, "ed25519", "sign", "1d")
        cls.keyring = cls.gpg("--export", "ours")

    @classmethod
    def gpg(cls, *arguments, data=None):
        return subprocess.run(["gpg", "--homedir", str(cls.keys), "--batch", "--pinentry-mode", "loopback", "--passphrase", "", *arguments], input=data, capture_output=True, check=True).stdout

    def setUp(self):
        super().setUp()
        self.cache = self.at / "cache"
        script = (PACKAGING / "qubix-update").read_text(encoding="utf-8")
        for path, stand_in in [("/var/cache/qubix-updates", self.cache), ("/usr/share/keyrings/", f"{self.at}/keyrings/"), ("/etc/apt/sources.list.d/", f"{self.at}/sources/"),
                               ("/run/systemd/system", f"{self.at}/systemd"), ("/var/lib/dpkg/info/qubix-os.list", self.at / "list"), ("/var/lib/dpkg/info/qubix-os.md5sums", self.at / "md5sums"),
                               ("/var/lib/dpkg/lock-frontend", self.at / "dpkg-lock"), ("/usr/bin/qubix-update", f"{self.at}/bin/qubix-update"), ("/usr/lib/systemd/user", f"{self.at}/units")]:
            self.assertIn(path, script)
            script = script.replace(path, str(stand_in))
        self.stand_in("qubix-update", "")
        (self.at / "bin/qubix-update").write_text(script, encoding="utf-8")
        (self.at / "keyrings").mkdir()
        (self.at / "sources").mkdir()
        (self.at / "keyrings/qubix-os-archive-keyring.gpg").write_bytes(self.keyring)
        for program in ("gpgv",):
            (self.at / "bin" / program).symlink_to(shutil.which(program))
        self.stand_in("id", 'echo "$(cat "$FAKE/uid")"')
        # The lock is a real one. macOS has the operation, but no program for it.
        flock = shutil.which("flock") or f"{sys.executable} -I -S -c 'import fcntl, sys; fcntl.flock(int(sys.argv[2]), fcntl.LOCK_EX | fcntl.LOCK_NB)' 2>/dev/null"
        self.stand_in("flock", f'[ ! -e "$FAKE/locked" ] && {flock} "$@"')
        # Without the file "free" nobody can tell.
        self.stand_in("df", 'free=$(cat "$FAKE/free" 2>/dev/null) || exit 1; echo Head; echo "disk 1 1 $free 1% /"')
        # The file "unsaved" has a pattern for the paths that the card doesn't confirm. The files "then-…" are what happens at some moment, once.
        self.stand_in("moment", 'if [ -e "$FAKE/then-$1" ]; then /bin/mv "$FAKE/then-$1" "$FAKE/now"; . "$FAKE/now"; fi')
        self.stand_in("sync", """for path; do if [ -e "$FAKE/unsaved" ] && grep -qE "$(cat "$FAKE/unsaved")" <<<"$path"; then echo "sync: error" >&2; exit 1; fi; done
printf '%s\\n' "$@" >>"$FAKE/synced\"""")
        if sys.platform == "darwin":
            # The sha256sum of macOS has no --check.
            self.stand_in("sha256sum", 'exec shasum -a 256 "$@"')
            self.stand_in("stat", 'exec /usr/bin/stat -f "%i:%m:%z" "$3"')
        self.stand_in("pgrep", '[ -e "$FAKE/runs" ]')
        self.stand_in("systemctl", 'case "$*" in *APPLaunch.service) [ -e "$FAKE/stock" ] ;; *is-active*qubix-update-apply.service) [ -e "$FAKE/unit" ] ;; *is-active*) exit 3 ;; esac')
        (self.at / "bin/systemd-run").write_text(SYSTEMD_RUN.replace("{python}", sys.executable), encoding="utf-8")
        (self.at / "bin/systemd-run").chmod(0o755)
        # The file "build" has the package that is installed. The line "postinst: " in it stands for that script, and the rest for its list
        # of checksums. Lines with "hidden: " are what nobody can tell from outside.
        show = 'case $part in md5sums) grep -v "^postinst: \\|^hidden: " "$file" ;; *) sed -n "s/^$part: //p" "$file" ;; esac'
        self.stand_in("dpkg-query", f'if [ "$1" = --control-show ]; then file="$FAKE/build" part=$3; {show}; exit; fi; printf "%s %s" "$(cat "$FAKE/state")" "$(cat "$FAKE/installed")"')
        self.stand_in("dpkg-deb", f'if [ "$1" = -I ]; then file=$2 part=$3; {show}; else sed -n "s/^$3: //p" "$2"; fi')
        # "die" says when the power goes, "refuse" that apt changes nothing, "configure" that a version can't be configured, "wait" that it takes
        # until that file is gone, and "race" what somebody else installed right before dpkg got its lock.
        self.stand_in("dpkg", '''case " $* " in
" --verify "*) moment verify; if [ ! -e "$FAKE/verify-only" ] || grep -q "$(cat "$FAKE/verify-only")" "$FAKE/build"; then cat "$FAKE/verify" 2>/dev/null; fi; exit 0 ;;
" --compare-versions "*)
  [ "$2" != "$4" ] || exit 1
  first=$(printf '%s\\n' "$2" "$4" | sort -t. -k1,1n -k2,2n -k3,3n | head -n 1)
  case $3 in lt) [ "$first" = "$2" ] ;; gt) [ "$first" = "$4" ] ;; esac
  exit ;;
*" --install "*) ;;
*" --configure "*) moment configure; exit 0 ;;
*) exit 0 ;;
esac
echo "$*" >>"$FAKE/dpkg"
[ "$DPKG_FRONTEND_LOCKED" = 1 ] || echo "dpkg didn't have the lock." >>"$FAKE/leak"
if (: >&9) 2>/dev/null; then echo "The lock got as far as dpkg." >>"$FAKE/leak"; fi
when=$(cat "$FAKE/die" 2>/dev/null)
# The parent is the program with the lock of dpkg, then come the shell that waits for both, and qubix-update.
power_goes() { local shell; shell=$(ps -o ppid= -p $PPID); kill -9 $(ps -o ppid= -p $shell) $shell $PPID; }
for file; do :; done
if [ "$when" = before ]; then power_goes; exit 1; fi
# Not for ever, as a test that fails has to end too.
for _ in $(seq 400); do [ -e "$FAKE/wait" ] || break; sleep 0.05; done
number=$(sed -n "s/^Version: //p" "$file")
# Somebody else was faster, and installed another version.
if [ -e "$FAKE/race" ]; then cat "$FAKE/race" >"$FAKE/installed"; fi
case " $* " in *" --refuse-downgrade "*) if dpkg --compare-versions "$number" lt "$(cat "$FAKE/installed")"; then echo "dpkg: will not downgrade"; exit 0; fi ;; esac
echo "$number" >"$FAKE/installed"
cat "$file" >"$FAKE/build"
if [ -e "$FAKE/other" ]; then cat "$FAKE/other" >"$FAKE/build"; fi
echo x >"$FAKE/list.new"; /bin/mv "$FAKE/list.new" "$FAKE/list"; echo x >"$FAKE/md5sums"
moment unpacked
echo half-configured >"$FAKE/state"
if [ "$when" = during ]; then power_goes; exit 1; fi
if [ "$(cat "$FAKE/configure" 2>/dev/null)" = "$number" ]; then echo "dpkg: error: postinst"; exit 1; fi
echo installed >"$FAKE/state"
if [ "$when" = after ]; then power_goes; fi
exit 0''')
        # As the real one, it would take the package "indexed" of a repository in place of a file with the same version. The file "needs" names
        # what else the package needs.
        self.stand_in("apt-get", '''echo "$*" >>"$FAKE/apt"
if (: >&9) 2>/dev/null; then echo "The lock got as far as apt." >>"$FAKE/leak"; fi
if [ -e "$FAKE/refuse" ]; then echo "E: held"; exit 100; fi
for file; do :; done
case " $* " in
*" --simulate "*)
  number=$(sed -n "s/^Version: //p" "$file")
  case " $* " in *" --allow-downgrades "*) ;; *) if dpkg --compare-versions "$number" lt "$(cat "$FAKE/installed")"; then echo "E: Packages were downgraded"; exit 100; fi ;; esac
  for one in $(cat "$FAKE/needs" 2>/dev/null); do echo "Inst $one (1.0 Debian:13/stable [arm64])"; done
  echo "Inst qubix-os [0] ($number local-deb [arm64])" ;;
*" $(cat "$FAKE/needs" 2>/dev/null) ") if [ ! -e "$FAKE/offline" ]; then rm -f "$FAKE/needs"; moment needed; fi; if [ -e "$FAKE/hook" ]; then echo "E: hook"; exit 100; fi ;;
*) if [ -e "$FAKE/indexed" ]; then cat "$FAKE/indexed" >"$FAKE/build"; fi ;;
esac''')
        # Each of them has 1000 KiB, and 2000 unpacked. The description looks like a field.
        self.stand_in("apt-cache", """shift; echo "$*" >>"$FAKE/shown"
for one; do printf 'Package: %s\\nInstalled-Size: 2000\\nDescription: One\\n Size: 7\\n' "${one%%=*}"; [ -e "$FAKE/sizeless" ] || echo "Size: 1024000"; echo; done""")
        # An address is a file in the folder web, without its https://.
        self.stand_in("curl", '''for url; do :; done
echo "$url" >>"$FAKE/asked"
output=/dev/stdout
while [ $# -gt 0 ]; do if [ "$1" = --output ]; then output=$2; fi; shift; done
[ -f "$FAKE/web/${url#https://}" ] || exit 22
case $url in *.deb) while [ -e "$FAKE/slow" ]; do sleep 0.05; done; if [ -e "$FAKE/meanwhile" ]; then cat "$FAKE/meanwhile" >"$FAKE/installed"; fi ;; esac
cat "$FAKE/web/${url#https://}" >"$output"
case $url in *.deb) moment package ;; *.json) moment manifest ;; esac''')
        self.put("uid", "0")
        self.put("free", "1000000")
        self.put("installed", "0.1.0")
        self.put("state", "installed")

    def put(self, path, data):
        if path == "installed":
            self.put("build", self.fake_deb(data))
            self.put("md5sums", "x")
            self.put("list.new", "x")
            os.replace(self.at / "list.new", self.at / "list")
        path = self.at / path
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(data if isinstance(data, bytes) else data.encode())

    def put_file(self, path, data):
        """A package on the device, with its checksum beside it."""
        self.put(path, data)
        self.put(f"{path}.sha256", f"{hashlib.sha256(data).hexdigest()}  {Path(path).name}\n")
        return self.at / path

    def sign(self, index, manifest, key="ours"):
        """Puts a manifest and its signature on a mirror."""
        text = manifest if isinstance(manifest, str) else release_manifest.text_of(manifest)
        place = f"web/{MIRRORS[index].removeprefix('https://')}/manifest/latest.json"
        self.put(place, text)
        self.put(place + ".asc", self.gpg("--armor", "--local-user", key, "--detach-sign", data=text.encode()))

    def manifest(self, number, minimum="0.1.0"):
        deb = self.fake_deb(number)
        name = f"qubix-os_{number}_arm64.deb"
        entry = {**release_manifest.package_artifact(name, number, debian_package(number)), "size": len(deb), "sha256": hashlib.sha256(deb).hexdigest()}
        return release_manifest.manifest_of(number, [entry], min_upgrade_from=minimum)

    def publish(self, number, mirrors=(0, 1, 2), minimum="0.1.0"):
        deb = self.fake_deb(number)
        release = release_of(number, deb)
        manifest = self.manifest(number, minimum)
        for index in mirrors:
            self.sign(index, manifest)
        downloads = f"web/github.com/Qubik65536/qubix-os-cp0/releases/download/v{number}"
        self.put(f"{downloads}/{release['assets'][0]['name']}", deb)
        # The first release was before there were manifests.
        if number != "0.1.0":
            self.put(f"{downloads}/release-manifest.json", release_manifest.text_of(manifest))
        for name in (f"tags/v{number}", "latest"):
            self.put(f"web/api.github.com/repos/Qubik65536/qubix-os-cp0/releases/{name}", json.dumps(release))

    def checked(self, stdout, status):
        said = json.loads(stdout)
        self.assertEqual(said["ok"], status == 0)
        self.assertEqual(list(said), ["schema_version", "backend", "action", "ok", "installed_version", "installation_complete", "latest_version", "update_available", "source", "artifact",
                                      "rollback_version", "changed", "restart_required", "message", "error"])
        return said

    def update(self, *arguments, status=0):
        # A run that was cut off leaves its own folder for a day, as somebody may still read it. Its unfinished work stays until the next one
        # has the lock.
        others = {*self.cache.glob("run.*"), *self.cache.glob("staging.*")}
        ran = self.run_script(self.at / "bin/qubix-update", *arguments, "--json")
        self.assertEqual(ran.returncode, status, ran.stdout + ran.stderr)
        # These two change nothing, and another run may have unfinished work there.
        if arguments[:1] not in [("--check",), ("--last-result",)] and not (self.at / "unit").exists():
            self.assertEqual([path.name for path in set(self.cache.glob("*")) - others if re.match("staging|run|swap|.*(new|old)$", path.name)], [])
        return self.checked(ran.stdout, status)

    def installed(self):
        return (self.at / "installed").read_text(encoding="utf-8").strip()

    def packages(self):
        """The package that each line of the file "kept" names. Nothing else may be stored."""
        lines = [line.split() for line in (self.cache / "kept").read_text(encoding="utf-8").splitlines() if line]
        found = {line[0]: (self.cache / f"packages/{line[1]}.deb").read_bytes() for line in lines if line[0] != "mark"}
        self.assertEqual({path.name for path in (self.cache / "packages").glob("*")}, {f"{line[1]}.deb" for line in lines if line[0] != "mark"})
        return found

    def slots(self):
        """The version of each kept package."""
        return {name: re.search(b"^Version: (.*)$", data, re.MULTILINE)[1].decode() for name, data in self.packages().items()}

    def keep(self, *mark, **packages):
        """Puts packages there as if they had been installed before, by their use."""
        shutil.rmtree(self.cache, ignore_errors=True)
        self.put("cache/kept", "".join(f"{name} {hashlib.sha256(deb).hexdigest()} 0\n" for name, deb in packages.items()) + "".join(f"mark {one}\n" for one in mark) or "\n")
        for deb in packages.values():
            self.put(f"cache/packages/{hashlib.sha256(deb).hexdigest()}.deb", deb)

    def mark(self):
        found = (self.at / "list").stat()
        return f"{found.st_ino}:{int(found.st_mtime)}:{found.st_size}"

    def test_check(self):
        self.put("uid", "1000")
        self.publish("0.2.0")
        said = self.update("--check")
        self.assertEqual((said["installed_version"], said["latest_version"], said["update_available"], said["source"], said["changed"]), ("0.1.0", "0.2.0", True, MIRRORS[0], False))
        self.assertFalse(self.cache.exists())
        self.put("installed", "0.10.0")
        self.assertFalse(self.update("--check")["update_available"])

    def test_the_mirrors_are_asked_in_their_order(self):
        self.publish("0.2.0", mirrors=(2,))
        self.assertEqual(self.update("--check")["source"], MIRRORS[2])
        asked = [address for address in (self.at / "asked").read_text(encoding="utf-8").split() if address.endswith(".json")]
        self.assertEqual(asked, [f"{mirror}/manifest/latest.json" for mirror in MIRRORS])

    def test_a_mirror_only_passes_on_what_we_signed(self):
        self.publish("0.2.0", mirrors=(2,))
        address = f"web/{MIRRORS[0].removeprefix('https://')}/manifest/latest.json"
        forged = self.manifest("0.9.0")
        # Without a signature, with one by somebody else, and with ours for another text.
        self.put(address, release_manifest.text_of(forged))
        self.assertEqual(self.update("--check")["latest_version"], "0.2.0")
        self.sign(0, forged, key="other")
        self.assertEqual(self.update("--check")["latest_version"], "0.2.0")
        self.sign(0, self.manifest("0.2.0"))
        self.put(address, release_manifest.text_of(forged))
        said = self.update("--check")
        self.assertEqual((said["latest_version"], said["source"]), ("0.2.0", MIRRORS[2]))
        # No package of a mirror is taken by the word of that mirror, also when GitHub can't be reached.
        self.put(f"web/{MIRRORS[0].removeprefix('https://')}/apt/pool/main/q/qubix-os/qubix-os_0.2.0_arm64.deb", self.fake_deb("0.9.0"))
        (self.at / "web/github.com/Qubik65536/qubix-os-cp0/releases/download/v0.2.0/qubix-os_0.2.0_arm64.deb").unlink()
        self.assertEqual(self.update("--install", status=1)["error"]["code"], "download")

    def test_the_real_site_has_what_is_needed(self):
        """build-apt-site.py signs the manifest in the way that qubix-update checks it."""
        package = debian_package("0.2.0")
        site = apt_site.site_of([("0.2.0", release_of("0.2.0", package)["assets"][0], package)], Site.date)
        site["key.gpg"] = self.keyring
        for path, data in site.items():
            self.put(f"web/apt.qubik65536.top/{path}", data)
        before = os.environ.get("GNUPGHOME")
        os.environ["GNUPGHOME"] = str(self.keys)
        try:
            with open(os.devnull, "w") as nowhere, unittest.mock.patch.object(apt_site.subprocess, "run", lambda *a, **k: subprocess_run(*a, **k, stdout=nowhere, stderr=nowhere)):
                apt_site.sign(self.at / "web/apt.qubik65536.top")
        finally:
            os.environ.pop("GNUPGHOME") if before is None else os.environ.update(GNUPGHOME=before)
        self.assertEqual(self.update("--check")["source"], MIRRORS[0])

    def test_github_answers_when_no_mirror_does(self):
        self.publish("0.1.0", mirrors=())
        self.assertEqual(self.update("--check")["latest_version"], "0.1.0")
        self.publish("0.2.0", mirrors=())
        said = self.update("--check")
        self.assertEqual((said["source"], said["latest_version"]), ("https://github.com", "0.2.0"))

    def test_github_goes_around_no_rule(self):
        self.publish("0.3.0", mirrors=(), minimum="0.2.0")
        self.assertEqual(self.update("--install", status=1)["error"]["code"], "too_old")
        address = "web/github.com/Qubik65536/qubix-os-cp0/releases/download/v0.3.0/release-manifest.json"
        self.put(address, json.dumps({**self.manifest("0.3.0"), "schema_version": 2}))
        self.assertEqual(self.update("--check", status=1)["error"]["code"], "newer_format")
        # A manifest of another version, and none at all.
        self.put(address, release_manifest.text_of(self.manifest("0.2.0")))
        self.assertEqual(self.update("--check", status=1)["error"]["code"], "network")
        (self.at / address).unlink()
        self.assertEqual(self.update("--check", status=1)["error"]["code"], "network")
        self.assertFalse((self.at / "apt").exists())

    def test_nobody_answers(self):
        self.assertEqual(self.update("--check", status=1)["error"]["code"], "network")

    def test_a_signed_manifest_is_read_with_care(self):
        self.publish("0.2.0", mirrors=())
        manifest = self.manifest("0.2.0")
        manifest["artifacts"][0]["url"] = "https://example.org/qubix-os_0.2.0_arm64.deb"
        self.sign(0, manifest)
        self.assertEqual(self.update("--check")["source"], "https://github.com")
        self.sign(0, {**manifest, "schema_version": 2})
        self.assertEqual(self.update("--check", status=1)["error"]["code"], "newer_format")

    def test_install_and_go_back(self):
        self.publish("0.1.0")
        self.publish("0.2.0")
        self.put("runs", "")
        said = self.update("--install")
        self.assertEqual((said["installed_version"], said["rollback_version"], said["changed"], said["restart_required"]), ("0.2.0", "0.1.0", True, True))
        self.assertIn(f"{self.cache}/packages/{hashlib.sha256(self.fake_deb('0.2.0')).hexdigest()}.deb", (self.at / "dpkg").read_text(encoding="utf-8"))
        self.publish("0.3.0")
        self.assertEqual(self.update("--install")["rollback_version"], "0.2.0")
        self.assertFalse(self.update("--install")["changed"])
        said = self.update("--rollback")
        self.assertEqual((self.installed(), said["rollback_version"]), ("0.2.0", "0.3.0"))
        self.assertEqual(self.update("--rollback")["installed_version"], "0.3.0")

    def test_a_download_with_another_checksum(self):
        self.publish("0.2.0")
        self.put("web/github.com/Qubik65536/qubix-os-cp0/releases/download/v0.2.0/qubix-os_0.2.0_arm64.deb", self.fake_deb("0.9.9"))
        self.assertEqual(self.update("--install", status=1)["error"]["code"], "download")
        self.assertFalse((self.at / "apt").exists())

    def test_what_stops_an_update(self):
        self.publish("0.2.0")
        # Beside the 256 MiB there has to be room for the download and for what is unpacked.
        self.put("free", str(256 * 1024 + 64098 + 1))
        self.assertEqual(self.update("--install", status=1)["error"]["code"], "low_space")
        self.put("free", str(256 * 1024 + 64098 + 2))
        self.put("locked", "")
        self.assertEqual(self.update("--install", status=1)["error"]["code"], "busy")
        (self.at / "locked").unlink()
        self.put("uid", "1000")
        self.assertEqual(self.update("--install", status=1)["error"]["code"], "not_root")
        self.put("uid", "0")
        self.publish("0.2.0", minimum="0.1.5")
        self.assertEqual(self.update("--install", status=1)["error"]["code"], "too_old")
        self.assertEqual(self.update("--rollback", status=1)["error"]["code"], "no_rollback")
        self.assertFalse((self.at / "apt").exists())

    def test_the_package_for_a_rollback_needs_room_too(self):
        self.publish("0.1.0")
        self.publish("0.2.0")
        self.put("free", str(256 * 1024 + 64098 + 2))
        self.assertEqual(self.update("--install", status=1)["error"]["code"], "low_space")
        self.assertFalse((self.at / "apt").exists())
        self.put("free", str(256 * 1024 + 64098 + 3))
        self.assertTrue(self.update("--install")["changed"])

    def test_the_card_gets_full_meanwhile(self):
        self.publish("0.1.0")
        self.publish("0.2.0")
        self.stand_in("df", 'echo Head; echo x >>"$FAKE/looks"; free=1000000; if [ "$(wc -l <"$FAKE/looks")" -gt 4 ]; then free=300000; fi; echo "disk 1 1 $free 1% /"')
        self.assertEqual(self.update("--install", status=1)["error"]["code"], "low_space")
        self.assertFalse((self.at / "apt").exists())
        # The download that isn't installed doesn't stay either.
        self.assertEqual(self.slots(), {"current": "0.1.0"})

    def test_apt_changes_nothing(self):
        self.publish("0.1.0")
        self.publish("0.2.0")
        self.put("refuse", "")
        said = self.update("--install", status=1)
        self.assertEqual((said["error"]["code"], said["changed"], said["installed_version"]), ("apt_failed", False, "0.1.0"))
        self.assertIn("0.1.0 is still there", said["message"])
        self.assertIn("E: held", (self.cache / "last-install.log").read_text(encoding="utf-8"))
        self.assertFalse((self.at / "dpkg").exists())
        self.assertEqual(self.slots(), {"current": "0.1.0"})
        (self.at / "refuse").unlink()
        self.assertEqual(self.update("--install")["rollback_version"], "0.1.0")

    def test_a_version_that_cant_be_configured(self):
        self.publish("0.1.0")
        self.publish("0.2.0")
        self.update("--install")
        self.publish("0.3.0")
        self.put("configure", "0.3.0")
        # However often somebody tries, the version that worked stays the one to go back to.
        for _ in range(3):
            said = self.update("--install", status=1)
            self.assertEqual((said["error"]["code"], said["installed_version"], said["rollback_version"]), ("apt_failed", "0.3.0", "0.2.0"))
        self.assertEqual((self.slots()["current"], self.slots()["previous"]), ("0.2.0", "0.1.0"))
        self.assertEqual(self.update("--check")["rollback_version"], "0.2.0")
        said = self.update("--rollback")
        self.assertEqual((said["installed_version"], self.installed()), ("0.2.0", "0.2.0"))
        self.assertEqual(self.slots(), {"current": "0.2.0", "previous": "0.1.0"})
        # A later one that works is installed over the broken one.
        self.update("--install", status=1)
        self.publish("0.4.0")
        self.assertEqual(self.update("--install")["rollback_version"], "0.2.0")

    def test_files_that_differ_from_the_package(self):
        self.publish("0.1.0")
        self.publish("0.2.0")
        self.put("verify", "??5?????? c /etc/apt/sources.list.d/qubix-os.sources\n")
        self.assertTrue(self.update("--install")["changed"])
        self.publish("0.3.0")
        self.put("verify", "??5??????   /usr/lib/qubix/qubix-system\n")
        said = self.update("--install", status=1)
        self.assertEqual((said["error"]["code"], said["rollback_version"]), ("apt_failed", "0.2.0"))
        self.assertEqual(self.slots()["current"], "0.2.0")

    def test_the_power_goes(self):
        self.publish("0.1.0")
        self.publish("0.2.0")
        self.update("--install")
        self.publish("0.3.0")
        for when, installed, back in [("before", "0.2.0", "0.1.0"), ("during", "0.3.0", "0.2.0"), ("after", "0.3.0", "0.2.0")]:
            with self.subTest(when=when):
                self.put("die", when)
                self.run_script(self.at / "bin/qubix-update", "--install", "--json")
                (self.at / "die").unlink()
                self.assertEqual(self.update("--last-result", status=1)["error"]["code"], "no_result")
                said = self.update("--check")
                self.assertEqual((said["installed_version"], said["rollback_version"]), (installed, back))
                self.update("--rollback")
                self.assertEqual(self.installed(), back)
                # And back to where this began.
                self.put("installed", "0.2.0")
                self.put("state", "installed")
                self.keep(current=self.fake_deb("0.2.0"), previous=self.fake_deb("0.1.0"))

    def test_the_power_goes_between_two_steps(self):
        """After every single mv of an update and of a rollback. Both packages stay, and one can go back and forward."""
        self.publish("0.1.0")
        self.publish("0.2.0")
        self.stand_in("mv", '/bin/mv "$@"; echo x >>"$FAKE/moves"; if [ "$(cat "$FAKE/last" 2>/dev/null)" = "$(wc -l <"$FAKE/moves" | tr -d " ")" ]; then kill -9 $PPID; fi')
        for action, start, end in [("--rollback", "0.2.0", "0.1.0"), ("--install", "0.1.0", "0.2.0")]:
            ended, last = None, 0
            while ended != 0:
                last += 1
                with self.subTest(action=action, last=last):
                    self.put("installed", start)
                    self.keep(current=self.fake_deb(start), **({"previous": self.fake_deb(end)} if action == "--rollback" else {}))
                    self.put("moves", "")
                    self.put("last", str(last))
                    ended = self.run_script(self.at / "bin/qubix-update", action, "--json").returncode
                    (self.at / "last").unlink()
                    at = self.installed()
                    other = {start: end, end: start}[at]
                    self.assertEqual(self.update("--check")["rollback_version"], other if action == "--rollback" or at == end else None)
                    if action == "--rollback" or at == end:
                        said = self.update("--rollback")
                        self.assertEqual((said["installed_version"], said["rollback_version"], sorted(self.slots().values())), (other, at, ["0.1.0", "0.2.0"]))
                    else:
                        self.assertEqual(self.update("--install")["rollback_version"], start)
            self.assertGreater(last, 4)

    def test_the_power_goes_with_two_builds_of_one_version(self):
        """After every single mv, and right before and after apt. --check says at once what --rollback then does, for builds that differ in
        their files, only in a script, or in nothing that one can see."""
        self.stand_in("mv", '/bin/mv "$@"; echo x >>"$FAKE/moves"; if [ "$(cat "$FAKE/last" 2>/dev/null)" = "$(wc -l <"$FAKE/moves" | tr -d " ")" ]; then kill -9 $PPID; fi')
        old = self.fake_deb("0.1.0")
        first = self.fake_deb("0.2.0") + b"postinst: one\n"
        for change in (b"other files\npostinst: one\n", b"postinst: two\n", b"postinst: one\nhidden: two\n"):
            second = self.fake_deb("0.2.0") + change
            new = self.put_file("new.deb", second)
            for action, previous in [(("--file", new), old), (("--rollback",), second)]:
                ended, last, seen = None, -2, []
                while ended != 0:
                    last += 1
                    with self.subTest(change=change, action=action, last=last):
                        self.put("installed", "0.2.0")
                        self.put("build", first)
                        self.keep(current=first, previous=previous)
                        self.put("moves", "")
                        self.put(*(("last", str(last)) if last > 0 else ("die", "after" if last == 0 else "before")))
                        ended = self.run_script(self.at / "bin/qubix-update", *action, "--json").returncode
                        for name in ("last", "die"):
                            (self.at / name).unlink(missing_ok=True)
                        build = (self.at / "build").read_bytes()
                        seen.append(build)
                        back = first if build == second else previous
                        said = self.update("--check", status=1)
                        self.assertEqual(said["rollback_version"], "0.1.0" if back == old else "0.2.0")
                        self.update("--rollback")
                        self.assertEqual((self.at / "build").read_bytes(), back)
                        # The one that was left is there too, so nothing is lost.
                        self.assertIn(build, self.packages().values())
                        self.assertLessEqual({"current"}, set(self.packages()))
                        self.assertEqual(self.packages()["current"], back)
                self.assertEqual((seen[:2], ended), ([first, second], 0))
                self.assertGreater(last, 3)

    def test_a_pending_package_that_nobody_knows(self):
        """Something was unpacked, but not what is pending. It stays until another one is installed whole."""
        first, second = self.fake_deb("0.2.0"), self.fake_deb("0.2.0") + b"second\n"
        self.put("installed", "0.2.0")
        self.keep("1:1:1", current=first, pending=second)
        self.put("build", self.fake_deb("0.2.0") + b"third\n")
        self.publish("0.2.0")
        self.put("state", "unpacked")
        self.assertEqual(self.update("--check")["rollback_version"], "0.2.0")
        # This one has the lock and tidies up, but installs nothing, as the file has no checksum.
        self.put("odd.deb", "odd")
        self.assertEqual(self.update("--file", self.at / "odd.deb", status=1)["rollback_version"], "0.2.0")
        self.assertEqual(self.packages(), {"current": first, "pending": second})
        # dpkg finishes it later, and then it counts.
        self.put("build", second)
        self.put("state", "half-configured")
        self.assertEqual(self.update("--check")["rollback_version"], "0.2.0")
        self.put("state", "installed")
        self.update("--install")
        self.assertEqual(self.packages(), {"current": second, "previous": first})
        # dpkg never got to it.
        self.keep(self.mark(), current=second, previous=self.fake_deb("0.1.0"), pending=first)
        self.assertEqual(self.update("--check")["rollback_version"], "0.1.0")
        self.update("--install")
        self.assertEqual(self.packages(), {"current": second, "previous": self.fake_deb("0.1.0")})
        self.assertEqual(len(list((self.cache / "packages").iterdir())), 2)

    def test_apt_replaces_a_build_of_our_own(self):
        """A build of ours with the number of the next release was installed, or only tried, and then apt installed the release itself."""
        own, release, older = self.fake_deb("0.2.0") + b"our own\n", self.fake_deb("0.2.0"), self.fake_deb("0.1.0")
        self.publish("0.2.0")
        for kept, left, back in [
            # The number that is installed is no way back, so the version before it is.
            (dict(current=own, previous=older), dict(current=own, previous=older), "0.1.0"),
            # Our own one was tried and never worked. It doesn't stay pending for ever.
            (dict(current=older, pending=own), dict(current=older), "0.1.0"),
            (dict(current=own, previous=older, pending=own + b"second\n"), dict(current=own, previous=older), "0.1.0"),
            # There is nothing else to go back to, and then the build of our own is better than nothing.
            (dict(current=own), dict(current=own), "0.2.0"),
            (dict(current=own, previous=own + b"second\n"), dict(current=own, previous=own + b"second\n"), "0.2.0"),
            (dict(pending=own), {}, None),
        ]:
            with self.subTest(kept=kept.keys(), back=back):
                self.put("installed", "0.2.0")
                self.put("build", release)
                self.keep(*(["1:1:1"] if "pending" in kept else []), **kept)
                self.assertEqual(self.update("--check")["rollback_version"], back)
                self.assertFalse(self.update("--install")["changed"])
                self.assertEqual(self.packages(), left)
                if back:
                    said = self.update("--rollback")
                    self.assertEqual((said["installed_version"], self.packages()["current"]), (back, older if back == "0.1.0" else own))
        # A damaged one is no reason to go further back than to what worked last.
        self.put("installed", "0.2.0")
        self.put("build", release)
        self.put("verify", "??5??????   /usr/lib/qubix/qubix-system\n")
        self.keep(current=own, previous=older)
        self.assertEqual(self.update("--check")["rollback_version"], "0.2.0")

    def test_what_an_older_run_left_is_put_right(self):
        """As on a real device: the same build of ours was installed again and that run was cut off, then apt installed the release. Its mark is
        old, two runs and a folder for a download are left, and there is no last result."""
        own, release, older = self.fake_deb("0.2.0") + b"our own\n", self.fake_deb("0.2.0"), self.fake_deb("0.1.0")
        self.publish("0.2.0")
        self.put("installed", "0.2.0")
        self.put("build", release)
        self.keep("1:1:1", current=own, previous=older, pending=own)
        for name, files in (("run.abcdef", ("log", "problem", "started", "result.json")), ("run.ghijkl", ("log", "problem", "started")), ("staging.abcdef", ())):
            (self.cache / name).mkdir(mode=0o700)
            for file in files:
                self.put(f"cache/{name}/{file}", "x")
            os.utime(self.cache / name, (time.time() - 90000,) * 2)
        os.link(self.cache / "run.ghijkl/log", self.cache / "last-install.log")
        before = {path: path.read_bytes() for path in self.cache.rglob("*") if path.is_file()}
        self.assertEqual(self.update("--last-result", status=1)["error"]["code"], "no_result")
        self.assertEqual(self.update("--check")["rollback_version"], "0.1.0")
        # Whoever only looks changes nothing.
        self.assertEqual({path: path.read_bytes() for path in self.cache.rglob("*") if path.is_file()}, before)
        self.assertTrue((self.cache / "staging.abcdef").exists())
        said = self.update("--install")
        self.assertEqual((said["changed"], said["rollback_version"]), (False, "0.1.0"))
        self.assertEqual(self.packages(), {"current": own, "previous": older})
        self.assertEqual({path.name for path in self.cache.iterdir()}, {".lock", "kept", "last-install.log", "last-result.json", "packages"})
        self.assertNotIn("mark", (self.cache / "kept").read_text(encoding="utf-8"))
        self.assertEqual(self.update("--last-result")["rollback_version"], "0.1.0")
        self.assertEqual(self.update("--rollback")["installed_version"], "0.1.0")

    def test_a_damaged_build_of_the_same_version(self):
        first, second = self.fake_deb("0.2.0"), self.fake_deb("0.2.0") + b"second\n"
        self.put("verify", "??5??????   /usr/lib/qubix/qubix-system\n")
        self.put("verify-only", "second")
        for others in ({}, {"previous": self.fake_deb("0.1.0")}):
            self.put("installed", "0.2.0")
            self.keep(current=first, **others)
            for _ in range(2):
                said = self.update("--file", self.put_file("new.deb", second), status=1)
                self.assertEqual((said["error"]["code"], said["rollback_version"]), ("apt_failed", "0.2.0"))
            self.publish("0.2.0")
            self.assertEqual(self.update("--check")["rollback_version"], "0.2.0")
            self.assertEqual(self.update("--rollback")["installed_version"], "0.2.0")
            self.assertEqual(((self.at / "build").read_bytes(), self.packages()), (first, {"current": first, **others}))

    def test_a_user_may_not_read_every_file(self):
        self.publish("0.2.0")
        self.put("installed", "0.2.0")
        self.keep(current=self.fake_deb("0.2.0"), previous=self.fake_deb("0.1.0"))
        self.put("uid", "1000")
        self.put("verify", "?????????   /usr/lib/qubix/only-for-root\n")
        self.assertEqual(self.update("--check")["rollback_version"], "0.1.0")
        self.put("verify", "missing     /usr/lib/qubix/qubix-system\n")
        self.assertEqual(self.update("--check")["rollback_version"], "0.2.0")
        # Root reads every file, so this is a card with a fault.
        self.put("uid", "0")
        self.put("verify", "?????????   /usr/lib/qubix/qubix-system\n")
        self.assertEqual(self.update("--check")["rollback_version"], "0.2.0")
        self.publish("0.3.0")
        said = self.update("--install", status=1)
        self.assertEqual((said["error"]["code"], said["rollback_version"]), ("apt_failed", "0.2.0"))
        self.assertEqual(self.slots()["current"], "0.2.0")
        # It isn't up to date like this, and trying again doesn't hide that.
        said = self.update("--check")
        self.assertEqual((said["installation_complete"], said["update_available"]), (False, False))
        self.assertIn("half installed or damaged", said["message"])
        self.put("verify", "????????? c /etc/apt/sources.list.d/qubix-os.sources\n")
        self.assertEqual(self.update("--install", status=1)["error"]["code"], "apt_failed")
        # Documentation may be left out. The package that was pending is found to be right then.
        self.put("verify", "missing     /usr/share/doc/qubix-os/copyright\n")
        self.assertEqual(self.update("--install")["rollback_version"], "0.2.0")
        self.assertEqual(self.slots(), {"current": "0.3.0", "previous": "0.2.0"})

    def test_damaged_files_are_repaired(self):
        self.publish("0.2.0")
        self.put("installed", "0.2.0")
        self.keep(current=self.fake_deb("0.2.0"))
        # Only the build that is there now is damaged, until apt installs it again.
        self.put("build", self.fake_deb("0.2.0") + b"hidden: damaged\n")
        self.put("verify", "??5??????   /usr/lib/qubix/qubix-system\n")
        self.put("verify-only", "damaged")
        self.assertFalse(self.update("--check")["installation_complete"])
        said = self.update("--install")
        self.assertEqual((said["changed"], said["installation_complete"]), (True, True))
        self.assertEqual((self.at / "build").read_bytes(), self.fake_deb("0.2.0"))
        self.assertEqual(self.slots(), {"current": "0.2.0"})
        self.assertFalse(self.update("--install")["changed"])

    def test_it_is_stopped_while_apt_goes_on(self):
        """Then apt still needs its package, and nobody knows yet how it ends."""
        for end in (signal.SIGTERM, signal.SIGKILL):
            with self.subTest(end=end):
                shutil.rmtree(self.cache, ignore_errors=True)
                (self.at / "dpkg").unlink(missing_ok=True)
                self.put("installed", "0.1.0")
                self.stop_while_apt_goes_on(end)

    def stop_while_apt_goes_on(self, end):
        self.publish("0.1.0")
        self.publish("0.2.0")
        self.put("wait", "")
        running = subprocess.Popen([self.at / "bin/qubix-update", "--install", "--json"], env=self.environment, cwd=self.at, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
        try:
            self.wait_for((self.at / "dpkg").exists)
            running.send_signal(end)
            said = running.communicate(timeout=20)[0]
            if end == signal.SIGTERM:
                said = json.loads(said)
                self.assertEqual((said["error"]["code"], said["changed"], said["installed_version"]), ("internal", False, "0.1.0"))
            self.assertEqual(self.slots(), {"current": "0.1.0", "pending": "0.2.0"})
            # Nobody else may begin, and delete it.
            for action in ("--install", "--rollback"):
                self.assertEqual(self.update(action, status=1)["error"]["code"], "busy")
            self.assertEqual(self.slots(), {"current": "0.1.0", "pending": "0.2.0"})
            self.assertEqual(len((self.at / "dpkg").read_text(encoding="utf-8").splitlines()), 1)
        finally:
            (self.at / "wait").unlink()
        self.wait_for(lambda: (self.at / "state").read_text(encoding="utf-8") == "installed\n" and self.installed() == "0.2.0")
        self.wait_for(lambda: self.run_script(self.at / "bin/qubix-update", "--install", "--json").returncode == 0)
        self.assertFalse((self.at / "leak").exists())
        self.assertEqual(self.slots(), {"current": "0.2.0", "previous": "0.1.0"})

    def test_a_build_of_our_own_with_the_number_of_a_release(self):
        """./qubix package --install does this. The release with that number never ran here."""
        self.publish("0.1.0")
        self.publish("0.2.0")
        for own in (self.fake_deb("0.1.0") + b"other files\n", self.fake_deb("0.1.0") + b"postinst: other\n"):
            for others in ({}, {"current": self.fake_deb("0.0.9")}):
                with self.subTest(own=own[-10:], others=others.keys()):
                    self.put("installed", "0.1.0")
                    self.put("build", own)
                    self.keep(**others)
                    said = self.update("--install")
                    self.assertEqual((said["installed_version"], said["rollback_version"]), ("0.2.0", "0.0.9" if others else None))
                    self.assertEqual(self.packages(), {"current": self.fake_deb("0.2.0"), **({"previous": self.fake_deb("0.0.9")} if others else {})})
        ran = self.run_script(self.at / "bin/qubix-update", "--file", self.put_file("own.deb", self.fake_deb("0.1.0") + b"other files\n"))
        self.assertEqual(ran.returncode, 0, ran.stderr)
        # Its own package is known, so that one can be gone back to.
        self.assertEqual(self.update("--install")["rollback_version"], "0.1.0")
        self.update("--rollback")
        self.assertEqual((self.at / "build").read_bytes(), self.fake_deb("0.1.0") + b"other files\n")

    def test_a_release_in_place_of_our_own_build(self):
        """Our own build of 0.2.0 was installed with qubix-update, and then apt replaced it with the release."""
        own, release = self.fake_deb("0.2.0") + b"other files\n", self.fake_deb("0.2.0")
        self.publish("0.2.0")
        self.publish("0.3.0")
        self.put("installed", "0.2.0")
        self.keep(current=own, previous=self.fake_deb("0.1.0"))
        self.assertEqual(self.update("--install")["rollback_version"], "0.2.0")
        self.assertEqual(self.packages(), {"current": self.fake_deb("0.3.0"), "previous": release})
        self.update("--rollback")
        self.assertEqual((self.at / "build").read_bytes(), release)
        # When neither is the installed one, what was kept stays.
        self.put("installed", "0.2.0")
        self.put("build", self.fake_deb("0.2.0") + b"a third one\n")
        self.keep(current=own, previous=self.fake_deb("0.1.0"))
        self.update("--install")
        self.assertEqual(self.packages(), {"current": self.fake_deb("0.3.0"), "previous": own})

    # What a program does that installs the package in the file "theirs" meanwhile.
    THEIRS = 'cat "$FAKE/theirs" >"$FAKE/build"; sed -n "s/^Version: //p" "$FAKE/theirs" >"$FAKE/installed"; echo theirs >"$FAKE/list.new"; /bin/mv "$FAKE/list.new" "$FAKE/list"'

    def test_the_very_file_is_installed(self):
        """The repository has another build with the same version and size, and apt would take that one."""
        own, older = self.fake_deb("0.2.0") + b"our own\n", self.fake_deb("0.1.0")
        self.put("indexed", self.fake_deb("0.2.0") + b"release\n")
        self.keep(current=older)
        self.assertEqual(self.update("--file", self.put_file("own.deb", own))["rollback_version"], "0.1.0")
        self.assertEqual((self.at / "build").read_bytes(), own)
        self.update("--rollback")
        self.assertEqual(self.update("--rollback")["installed_version"], "0.2.0")
        self.assertEqual(((self.at / "build").read_bytes(), self.packages()), (own, {"current": own, "previous": older}))
        self.assertFalse((self.at / "leak").exists())

    def test_what_else_a_package_needs(self):
        self.publish("0.1.0")
        self.publish("0.2.0")
        self.put("needs", "hello librime")
        self.put("offline", "")
        said = self.update("--install", status=1)
        self.assertEqual((said["error"]["code"], said["changed"], said["installed_version"]), ("apt_failed", False, "0.1.0"))
        self.assertIn("still missing: hello librime", (self.cache / "last-install.log").read_text(encoding="utf-8"))
        self.assertFalse((self.at / "dpkg").exists())
        (self.at / "offline").unlink()
        # They are there, but a program that apt starts afterwards has failed.
        self.put("hook", "")
        (self.at / "apt").unlink()
        said = self.update("--install", status=1)
        self.assertEqual((said["error"]["code"], said["changed"], said["installed_version"]), ("apt_failed", False, "0.1.0"))
        self.assertIn("E: hook", (self.cache / "last-install.log").read_text(encoding="utf-8"))
        self.assertFalse((self.at / "dpkg").exists())
        self.assertEqual((self.at / "apt").read_text(encoding="utf-8").count("--simulate"), 1)
        (self.at / "hook").unlink()
        self.put("needs", "hello librime")
        self.assertEqual(self.update("--install")["installed_version"], "0.2.0")
        self.assertRegex((self.at / "apt").read_text(encoding="utf-8"), "--mark-auto .* hello librime\n")
        self.assertIn("hello=1.0 librime=1.0\n", (self.at / "shown").read_text(encoding="utf-8"))
        self.assertFalse((self.at / "leak").exists())

    def test_what_else_a_package_needs_takes_room(self):
        """apt fills the card too, and right before dpkg unpacks the package 256 MiB still have to stay free beside it."""
        self.publish("0.2.0")
        self.keep(current=self.fake_deb("0.1.0"))
        room = 256 * 1024 + 64098
        for free, then, asked in [(room + 6001, None, 0), (room + 6002, f"echo {room - 1}", 1), (room + 6002, "rm", 1)]:
            with self.subTest(free=free, then=then):
                (self.at / "apt").unlink(missing_ok=True)
                self.put("needs", "hello librime")
                self.put("free", str(free))
                if then:
                    self.put("then-needed", f'{then} >"$FAKE/free"' if then != "rm" else 'rm "$FAKE/free"')
                said = self.update("--install", status=1)
                self.assertEqual((said["error"]["code"], said["changed"], said["installed_version"]), ("low_space", False, "0.1.0"))
                self.assertEqual((self.at / "apt").read_text(encoding="utf-8").count("--mark-auto"), asked)
                self.assertFalse((self.at / "dpkg").exists())
                self.assertEqual(self.slots(), {"current": "0.1.0"})
        # Without the sizes nobody knows whether they fit.
        self.put("free", str(room + 6002))
        self.put("needs", "hello librime")
        self.put("sizeless", "")
        self.assertEqual(self.update("--install", status=1)["error"]["code"], "apt_failed")
        (self.at / "sizeless").unlink()
        self.put("then-needed", f'echo {room} >"$FAKE/free"')
        self.assertEqual(self.update("--install")["installed_version"], "0.2.0")

    def test_a_package_says_what_it_takes(self):
        self.keep(current=self.fake_deb("0.1.0"))
        for size in ("", "0", "064098", "many", "64098000"):
            with self.subTest(size=size):
                deb = self.fake_deb("0.2.0").replace(b"64098", size.encode())
                self.assertEqual(self.update("--file", self.put_file("new.deb", deb), status=1)["error"]["code"], "bad_package")
                # The same for one that a server has, and for one that is kept.
                with unittest.mock.patch.object(self, "fake_deb", lambda _: deb):
                    self.publish("0.2.0")
                self.assertEqual(self.update("--install", status=1)["error"]["code"], "bad_package")
                self.keep(current=self.fake_deb("0.1.0"), previous=deb)
                self.assertEqual(self.update("--rollback", status=1)["error"]["code"], "bad_package")
                self.keep(current=self.fake_deb("0.1.0"))
        self.assertFalse((self.at / "dpkg").exists())

    def test_nobody_knows_how_much_is_free(self):
        self.publish("0.2.0")
        (self.at / "free").unlink()
        said = self.update("--install", status=1)
        self.assertEqual((said["error"]["code"], said["message"]), ("low_space", "It can't be read how much space is free on /."))

    def test_a_second_try_finishes_the_first(self):
        """dpkg can configure the package now, and then apt fails. It works all the same, so it is there to go back to."""
        self.publish("0.2.0")
        self.keep(current=self.fake_deb("0.1.0"))
        self.put("configure", "0.2.0")
        self.update("--install", status=1)
        self.assertEqual(self.slots(), {"current": "0.1.0", "pending": "0.2.0"})
        self.put("then-configure", 'echo installed >"$FAKE/state"')
        self.put("refuse", "")
        said = self.update("--install", status=1)
        self.assertEqual((said["error"]["code"], said["installation_complete"], said["rollback_version"]), ("apt_failed", True, "0.1.0"))
        self.assertEqual(self.slots(), {"current": "0.2.0", "previous": "0.1.0"})
        for name in ("refuse", "configure"):
            (self.at / name).unlink()
        self.assertEqual(self.update("--rollback")["installed_version"], "0.1.0")
        self.assertEqual(self.update("--rollback")["installed_version"], "0.2.0")

    def test_what_belongs_to_somebody_else_stays(self):
        self.keep(current=self.fake_deb("0.1.0"))
        file = self.put_file("cache/staging.local.deb", self.fake_deb("0.2.0"))
        others = ["mine.new", "staging.backup/x", "staging.longer/x", "run.txt", "run.abcdef"]
        for name in others:
            self.put(f"cache/{name}", "mine")
        for name in ("run.txt", "run.abcdef"):
            os.utime(self.cache / name, (0, 0))
        for name in ("kept.new", "last-result.json.new"):
            self.put(f"cache/{name}", "ours")
        ran = self.run_script(self.at / "bin/qubix-update", "--file", file, "--json")
        self.assertEqual(ran.returncode, 0, ran.stdout + ran.stderr)
        self.assertEqual([name for name in [*others, "staging.local.deb", "staging.local.deb.sha256"] if not (self.cache / name).exists()], [])
        self.assertEqual([name for name in ("kept.new", "last-result.json.new") if (self.cache / name).exists()], [])

    def test_a_download_that_was_cut_off(self):
        """The next one with the lock deletes it. Whoever waited for that run may still read its folder for a day."""
        self.publish("0.2.0")
        self.keep(current=self.fake_deb("0.1.0"))
        self.put("slow", "")
        running = subprocess.Popen([self.at / "bin/qubix-update", "--install", "--json"], env=self.environment, cwd=self.at, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True)
        self.wait_for(lambda: (self.at / "asked").exists() and ".deb" in (self.at / "asked").read_text(encoding="utf-8"))
        os.killpg(running.pid, signal.SIGKILL)
        running.wait()
        (self.at / "slow").unlink()
        (staging,), (run,) = self.cache.glob("staging.*"), self.cache.glob("run.*")
        (staging / "new.deb").write_bytes(b"half of it")
        # Without the lock it stays, as it may be of a run that works.
        self.put("locked", "")
        self.assertEqual(self.update("--rollback", status=1)["error"]["code"], "busy")
        self.assertTrue(staging.exists())
        (self.at / "locked").unlink()
        # The download fills the card, so nothing can be written before it is gone. Without a list that counts no package is deleted.
        self.put("cache/packages/other.deb", "other")
        self.put("unsaved", "/kept[.]new$")
        self.assertEqual(self.update("--rollback", status=1)["error"]["code"], "not_saved")
        (self.at / "unsaved").unlink()
        self.assertEqual((staging.exists(), run.exists(), (self.cache / "packages/other.deb").exists()), (False, True, True))
        os.utime(run, (time.time() - 90000,) * 2)
        self.update("--rollback", status=1)
        self.assertEqual((run.exists(), (self.cache / "packages/other.deb").exists()), (False, False))

    def test_a_full_card_has_no_room_for_a_run(self):
        """Not for its folder, or not for its log. Then the download that was cut off goes first, and nothing stays when that doesn't help."""
        self.publish("0.2.0")
        full = '[ ! -e "$FAKE/full" ] && ! ls -d "$FAKE"/cache/staging.* >/dev/null 2>&1'
        folder = f'case $2 in */run.*) {full} || exit 1 ;; esac; exec /usr/bin/mktemp "$@"'
        log = f'made=$(/usr/bin/mktemp "$@") || exit; case $2 in */run.*) {full} || chmod 500 "$made" ;; esac; echo "$made"'
        for script in (folder, log) if os.getuid() else (folder,):
            for service in (False, True):
                with self.subTest(script=script, service=service):
                    self.put("installed", "0.1.0")
                    self.keep(current=self.fake_deb("0.1.0"))
                    if service:
                        (self.at / "systemd").mkdir(exist_ok=True)
                    self.stand_in("mktemp", script)
                    self.put("full", "")
                    self.assertEqual(self.update("--install", status=1)["error"]["code"], "not_saved")
                    self.assertEqual(list(self.cache.glob("run.*")), [])
                    (self.at / "full").unlink()
                    self.put("cache/staging.abcdef/new.deb", "half of it")
                    (self.cache / "staging.abcdef").chmod(0o700)
                    self.assertEqual(self.update("--install")["installed_version"], "0.2.0")
            shutil.rmtree(self.at / "systemd")

    def test_the_older_package_stays_until_the_new_one_works(self):
        """apt put the release in the place of our own build, and then the update fails."""
        own, release, older = self.fake_deb("0.2.0") + b"our own\n", self.fake_deb("0.2.0"), self.fake_deb("0.1.0")
        self.publish("0.2.0")
        self.publish("0.3.0")
        self.put("installed", "0.2.0")
        self.keep(current=own, previous=older)
        download = "web/github.com/Qubik65536/qubix-os-cp0/releases/download/v0.3.0/qubix-os_0.3.0_arm64.deb"
        self.put(download, "damaged")
        said = self.update("--install", status=1)
        self.assertEqual((said["error"]["code"], said["rollback_version"], self.packages()), ("download", "0.1.0", {"current": own, "previous": older}))
        # Now it is unpacked and can't be configured. What ran before is the way back, and then all is as it was.
        self.put(download, self.fake_deb("0.3.0"))
        self.put("configure", "0.3.0")
        for _ in range(2):
            self.assertEqual(self.update("--install", status=1)["rollback_version"], "0.2.0")
            self.assertEqual(self.packages(), {"current": own, "previous": older, "working": release, "pending": self.fake_deb("0.3.0")})
        self.assertEqual(self.update("--check")["rollback_version"], "0.2.0")
        self.assertEqual(self.update("--rollback")["rollback_version"], "0.1.0")
        self.assertEqual(((self.at / "build").read_bytes(), self.packages()), (release, {"current": own, "previous": older}))
        # Or a later one works.
        self.update("--install", status=1)
        self.publish("0.4.0")
        self.assertEqual(self.update("--install")["rollback_version"], "0.2.0")
        self.assertEqual(self.packages(), {"current": self.fake_deb("0.4.0"), "previous": release})

    def test_the_card_confirms_nothing(self):
        self.publish("0.2.0")
        self.publish("0.3.0")
        self.put("installed", "0.2.0")
        for unsaved in ("/kept[.]new$", "/cache$", "/packages$", "/staging[.].*/new[.]deb$"):
            with self.subTest(unsaved=unsaved):
                kept = {"current": self.fake_deb("0.2.0"), "previous": self.fake_deb("0.1.0")}
                self.keep(**kept)
                self.put("cache/packages/other.deb", "other")
                self.put("unsaved", unsaved)
                said = self.update("--install", status=1)
                (self.at / "unsaved").unlink()
                self.assertEqual((said["error"]["code"], said["changed"], said["rollback_version"]), ("not_saved", False, "0.1.0"))
                self.assertFalse((self.at / "dpkg").exists())
                # Without a list that counts nothing is deleted.
                self.assertEqual((self.cache / "packages/other.deb").exists(), unsaved in ("/kept[.]new$", "/cache$"))
                self.assertEqual(self.update("--check")["rollback_version"], "0.1.0")
                self.assertEqual(self.update("--file", self.at / "nothing.deb", status=1)["error"]["code"], "bad_package")
        # First the text, and then its name.
        self.put("synced", "")
        self.update("--install")
        synced = (self.at / "synced").read_text(encoding="utf-8").split()
        first = synced.index(f"{self.cache}/kept.new")
        self.assertEqual(synced[first + 1], str(self.cache))
        # Only the last list isn't confirmed. The version is installed, all packages stay, and the next run knows what they are.
        self.put("then-unpacked", 'echo "/kept[.]new$" >"$FAKE/unsaved"')
        said = self.update("--rollback")
        (self.at / "unsaved").unlink()
        self.assertEqual((said["ok"], self.installed()), (True, "0.2.0"))
        self.assertEqual(self.slots(), {"current": "0.3.0", "previous": "0.2.0", "pending": "0.2.0"})
        self.assertEqual(self.update("--rollback")["rollback_version"], "0.2.0")

    def test_dpkg_has_lost_its_lists(self):
        """Then dpkg --verify finds nothing wrong, as it compares nothing."""
        for name in ("list", "md5sums"):
            for lose in (lambda path: path.unlink(), lambda path: path.write_bytes(b"")):
                self.publish("0.3.0")
                self.put("installed", "0.3.0")
                self.keep("1:1:1", current=self.fake_deb("0.2.0"), pending=self.fake_deb("0.3.0"))
                lose(self.at / name)
                said = self.update("--check")
                self.assertEqual((said["installation_complete"], said["rollback_version"]), (False, "0.2.0"))
                self.assertTrue(self.update("--install")["installation_complete"])
                self.assertEqual(self.slots(), {"current": "0.3.0", "previous": "0.2.0"})

    def test_a_damaged_list_of_packages(self):
        current, previous = self.fake_deb("0.2.0"), self.fake_deb("0.1.0")
        self.publish("0.2.0")
        self.put("installed", "0.2.0")
        self.keep(current=current, previous=previous)
        kept = self.cache / "kept"
        # Only the line feed at its end is missing.
        kept.write_bytes(kept.read_bytes().rstrip(b"\n"))
        self.assertEqual(self.update("--check")["rollback_version"], "0.1.0")
        self.update("--install")
        self.assertEqual(self.packages(), {"current": current, "previous": previous})
        whole = kept.read_text(encoding="utf-8")
        pending = f"pending {'0' * 64} 0.3.0\n"
        for text in (whole + pending, f"{whole}{pending}mark", f"{whole}mark 1:1:1\n", whole[:20], "", "\0" * len(whole), whole.replace("previous", "prev"), whole + whole.splitlines()[1] + "\n",
                     f"{whole}{pending}{pending}mark 1:1:1\n", f"{whole}{pending}mark 1:1:1\nmark 1:1:1\n", f"{whole}{pending}mark 1:1\n", f"{whole}{pending}mark 1:1:1 x\n",
                     f" {whole}", whole.replace("\n", " x\n"), f"{whole}\0\n", f"{whole}status 1\n"):
            with self.subTest(text=text):
                kept.write_text(text, encoding="utf-8")
                for action in ("--check", "--install", "--rollback"):
                    self.assertEqual(self.update(action, status=1)["error"]["code"], "damaged_record")
                self.assertEqual((kept.read_text(encoding="utf-8"), len(list((self.cache / "packages").iterdir()))), (text, 2))

    def test_the_package_changes_after_it_was_checked(self):
        self.publish("0.2.0")
        self.keep(current=self.fake_deb("0.1.0"))
        self.stand_in("sync", 'case $1 in */new.deb) echo x >>"$1" ;; esac')
        said = self.update("--install", status=1)
        self.assertEqual((said["error"]["code"], said["changed"]), ("download", False))
        self.assertFalse((self.at / "dpkg").exists())
        self.assertEqual(self.slots(), {"current": "0.1.0"})

    def test_another_build_of_the_same_version_meanwhile(self):
        own, older = self.fake_deb("0.2.0") + b"our own\n", self.fake_deb("0.1.0")
        self.publish("0.3.0")
        self.put("installed", "0.2.0")
        self.put("build", own)
        self.keep(current=own, previous=older)
        self.put("theirs", self.fake_deb("0.2.0"))
        self.put("then-package", self.THEIRS)
        said = self.update("--install", status=1)
        self.assertEqual((said["error"]["code"], said["rollback_version"]), ("changed", "0.1.0"))
        self.assertFalse((self.at / "dpkg").exists())
        self.assertEqual(self.packages(), {"current": own, "previous": older})

    def test_check_looks_again_after_the_network(self):
        self.publish("0.3.0")
        self.put("theirs", self.fake_deb("0.3.0"))
        # During the question, and while dpkg reads the files.
        for moment in ("manifest", "verify"):
            with self.subTest(moment=moment):
                self.put("installed", "0.2.0")
                self.keep(current=self.fake_deb("0.2.0"), previous=self.fake_deb("0.1.0"))
                self.put(f"then-{moment}", self.THEIRS)
                said = self.update("--check")
                self.assertEqual((said["installed_version"], said["update_available"], said["rollback_version"]), ("0.3.0", False, "0.2.0"))
                self.assertEqual(self.update("--rollback")["installed_version"], "0.2.0")

    def test_install_looks_again_after_the_network(self):
        """Somebody goes back to an older version while the servers are asked, so the newest one isn't installed any more."""
        self.publish("0.3.0")
        self.put("installed", "0.3.0")
        self.keep(current=self.fake_deb("0.3.0"), previous=self.fake_deb("0.2.0"))
        self.put("theirs", self.fake_deb("0.2.0"))
        self.put("then-manifest", self.THEIRS)
        said = self.update("--install")
        self.assertEqual((said["installed_version"], said["changed"], said["rollback_version"]), ("0.3.0", True, "0.2.0"))
        # The other way round nothing is left to do, and the version to go back to is right too.
        self.put("installed", "0.2.0")
        self.keep(current=self.fake_deb("0.2.0"), previous=self.fake_deb("0.1.0"))
        self.put("theirs", self.fake_deb("0.3.0"))
        self.put("then-manifest", self.THEIRS)
        said = self.update("--install")
        self.assertEqual((said["installed_version"], said["changed"], said["rollback_version"]), ("0.3.0", False, "0.2.0"))

    def test_the_previous_one_is_what_is_installed(self):
        self.publish("0.2.0")
        self.put("installed", "0.2.0")
        self.keep(previous=self.fake_deb("0.2.0"))
        self.assertIsNone(self.update("--check")["rollback_version"])
        said = self.update("--rollback", status=1)
        self.assertEqual((said["error"]["code"], said["message"]), ("no_rollback", "There is no package from before the last update. Install one with --file."))
        self.assertFalse((self.at / "dpkg").exists())
        # A damaged one is repaired with it.
        self.put("verify", "??5??????   /usr/lib/qubix/qubix-system\n")
        self.assertEqual(self.update("--check")["rollback_version"], "0.2.0")

    def test_what_a_failure_has_changed(self):
        self.publish("0.1.0")
        self.publish("0.2.0")
        self.put("runs", "")
        same = self.put_file("same.deb", self.fake_deb("0.1.0"))
        for file, data, action, changed in [("refuse", "", ("--install",), False), ("configure", "0.2.0", ("--install",), True), ("other", self.fake_deb("0.2.0") + b"x\n", ("--install",), True),
                                            ("refuse", "", ("--file", same), False), ("other", self.fake_deb("0.1.0") + b"x\n", ("--file", same), True)]:
            with self.subTest(file=file, action=action):
                self.put("installed", "0.1.0")
                self.put("state", "installed")
                self.keep(current=self.fake_deb("0.1.0"))
                self.put(file, data)
                said = self.update(*action, status=1)
                (self.at / file).unlink()
                self.assertEqual((said["error"]["code"], said["changed"], said["restart_required"], said["rollback_version"]), ("apt_failed", changed, changed, "0.1.0" if changed else None))
                self.assertEqual("is still there" in said["message"], not changed)
                self.assertEqual(self.update("--last-result", status=1), said)

    def test_apt_installs_something_else(self):
        """With the right number, and all its files are right."""
        self.publish("0.1.0")
        self.publish("0.2.0")
        self.put("other", self.fake_deb("0.2.0") + b"from another place\n")
        said = self.update("--install", status=1)
        self.assertEqual((said["error"]["code"], said["rollback_version"]), ("apt_failed", "0.1.0"))
        self.assertEqual(self.slots()["current"], "0.1.0")

    def test_another_program_installs_meanwhile(self):
        self.publish("0.2.0")
        self.put("meanwhile", "0.3.0")
        said = self.update("--install", status=1)
        self.assertEqual((said["error"]["code"], said["installed_version"], self.installed()), ("changed", "0.3.0", "0.3.0"))
        self.assertFalse((self.at / "apt").exists())
        self.assertEqual(self.slots(), {})
        (self.at / "meanwhile").unlink()
        # It is even later, and only apt sees it.
        self.put("installed", "0.1.0")
        self.put("race", "0.3.0")
        said = self.update("--install", status=1)
        self.assertEqual((said["error"]["code"], said["installed_version"], self.installed()), ("apt_failed", "0.3.0", "0.3.0"))
        self.assertIn("0.3.0 is still there", said["message"])
        self.assertNotIn("--allow-downgrades", (self.at / "apt").read_text(encoding="utf-8"))
        self.assertIn("--refuse-downgrade", (self.at / "dpkg").read_text(encoding="utf-8"))
        (self.at / "race").unlink()
        self.update("--file", self.put_file("old.deb", self.fake_deb("0.1.0")))
        self.assertIn("--allow-downgrades", (self.at / "apt").read_text(encoding="utf-8"))

    def test_an_error_in_the_service_arrives(self):
        (self.at / "systemd").mkdir()
        self.assertEqual(self.update("--install", status=1)["error"]["code"], "network")
        self.sign(0, {**self.manifest("0.2.0"), "schema_version": 2})
        self.assertEqual(self.update("--install", status=1)["error"]["code"], "newer_format")
        self.assertEqual(self.update("--last-result", status=1)["error"]["code"], "newer_format")
        self.publish("0.2.0", mirrors=())
        self.sign(0, "nonsense")
        self.assertEqual(self.update("--install")["installed_version"], "0.2.0")

    def test_no_local_variable_hides_one_of_the_answer(self):
        """A local variable of bash is also seen by every function that is called from there, such as fail and report."""
        script = (PACKAGING / "qubix-update").read_text(encoding="utf-8")
        functions = dict(re.findall(r"^(\w+)\(\) \{\n(.*?)^\}", script, re.MULTILINE | re.DOTALL))
        used = set(re.findall(r"\$\{?(\w+)", "".join(functions[name] for name in ("report", "result_json", "finish", "settle", "become_current", "arrive", "look", "is_healthy")))) - {"before", "round", "said", "ok", "rollback", "complete", "status"}
        self.assertLessEqual({"answer_file", "newest", "installed", "code", "is_owner", "back", "pending", "health"}, used)
        for name, body in functions.items():
            for line in re.findall(r"\blocal (.*)", body):
                self.assertEqual({one.split("=")[0] for one in re.sub(r'"[^"]*"|\$\(.*\)', "", line).split()} & used, set(), name)

    def test_the_answer_is_about_the_newest_version(self):
        """Also when it fails while the package of the installed version is looked at."""
        self.publish("0.1.0")
        self.publish("0.2.0")
        self.put("free", str(256 * 1024 + 64098 + 2))
        said = self.update("--install", status=1)
        self.assertEqual((said["error"]["code"], said["latest_version"], said["artifact"]["url"].split("/")[-1]), ("low_space", "0.2.0", "qubix-os_0.2.0_arm64.deb"))

    def test_an_installation_without_a_service_keeps_its_result(self):
        self.publish("0.1.0")
        self.publish("0.2.0")
        ran = self.run_script(self.at / "bin/qubix-update", "--install")
        self.assertEqual((ran.returncode, ran.stdout), (0, "Qubix OS 0.2.0 is installed.\n"), ran.stderr)
        said = self.update("--last-result")
        self.assertEqual((said["action"], said["installed_version"]), ("install", "0.2.0"))
        (self.at / "cache/last-result.json").unlink()
        for package in (self.cache / "packages").iterdir():
            package.write_bytes(b"damaged")
        self.assertEqual(self.run_script(self.at / "bin/qubix-update", "--rollback").returncode, 1)
        self.assertEqual(self.update("--last-result", status=1)["error"]["code"], "no_rollback")

    def test_the_same_package_again(self):
        self.publish("0.1.0")
        self.publish("0.2.0")
        self.update("--install")
        same = self.put_file("same.deb", self.fake_deb("0.2.0"))
        for _ in range(2):
            self.assertEqual(self.update("--file", same)["rollback_version"], "0.1.0")
            self.assertEqual(self.slots(), {"current": "0.2.0", "previous": "0.1.0"})
        # Another build with the same number is another package.
        self.update("--file", self.put_file("other.deb", self.fake_deb("0.2.0") + b"another build\n"))
        self.assertEqual(self.slots(), {"current": "0.2.0", "previous": "0.2.0"})
        self.assertEqual(self.packages()["previous"], self.fake_deb("0.2.0"))

    def test_an_old_manifest_makes_nothing_older(self):
        self.publish("0.1.0")
        self.put("installed", "0.2.0")
        self.assertFalse(self.update("--install")["changed"])
        self.assertTrue(self.update("--check")["installation_complete"])
        self.put("state", "half-configured")
        said = self.update("--check")
        self.assertEqual((said["installation_complete"], said["update_available"]), (False, False))
        self.assertIn("0.2.0 is only half installed", said["message"])
        self.assertEqual(self.update("--install", status=1)["error"]["code"], "incomplete")
        self.assertFalse((self.at / "apt").exists())
        # The same version repairs it, a newer one does too, and an older one only when somebody names it.
        self.publish("0.2.0")
        self.assertIn("--install to install it again", self.update("--check")["message"])
        self.assertTrue(self.update("--install")["installation_complete"])
        self.put("state", "half-configured")
        self.publish("0.3.0")
        self.assertEqual(self.update("--install")["installed_version"], "0.3.0")
        self.put("state", "half-configured")
        self.assertEqual(self.update("--file", self.put_file("old.deb", self.fake_deb("0.1.0")))["installed_version"], "0.1.0")

    def test_check_knows_the_oldest_version(self):
        self.publish("0.3.0", minimum="0.2.0")
        said = self.update("--check", status=1)
        self.assertEqual((said["error"]["code"], said["latest_version"], said["update_available"]), ("too_old", "0.3.0", False))
        self.put("installed", "0.2.0")
        self.assertTrue(self.update("--check")["update_available"])

    def start(self, *arguments):
        """qubix-update as in Terminal, in a group of programs that all end when it is closed."""
        (self.at / "systemd").mkdir(exist_ok=True)
        return subprocess.Popen([self.at / "bin/qubix-update", *arguments], env=self.environment, cwd=self.at, start_new_session=True, stdout=subprocess.PIPE, stderr=subprocess.PIPE)

    def wait_for(self, is_so):
        for _ in range(400):
            if is_so():
                return
            time.sleep(0.05)
        self.fail("It didn't happen within 20 seconds.")

    def test_terminal_is_closed(self):
        self.publish("0.1.0")
        self.publish("0.2.0")
        asked, apt, unit = self.at / "asked", self.at / "dpkg", self.at / "unit"
        moments = {
            "slow": lambda: asked.exists() and ".deb" in asked.read_text(encoding="utf-8"),
            "wait": lambda: apt.exists(),
        }
        # bash runs its last steps after a hangup, and none after a kill.
        for file, has_come, end in [(file, has_come, end) for file, has_come in moments.items() for end in (signal.SIGHUP, signal.SIGKILL)]:
            with self.subTest(moment=file, end=end):
                self.put(file, "")
                for one in (asked, apt):
                    one.unlink(missing_ok=True)
                program = self.start("--install")
                self.wait_for(has_come)
                self.assertEqual(self.update("--last-result", status=1)["error"]["code"], "busy")
                self.assertEqual(self.update("--install", status=1)["error"]["code"], "busy")
                os.killpg(program.pid, end)
                program.communicate()
                (self.at / file).unlink()
                self.wait_for(lambda: not unit.exists())
                said = self.update("--last-result")
                self.assertEqual((said["action"], said["installed_version"], said["rollback_version"]), ("install", "0.2.0", "0.1.0"))
                self.assertEqual(self.slots(), {"current": "0.2.0", "previous": "0.1.0"})
                self.assertEqual(self.update("--rollback")["installed_version"], "0.1.0")

    def test_the_service_gives_its_answer(self):
        (self.at / "systemd").mkdir()
        self.publish("0.1.0")
        self.publish("0.2.0")
        self.assertEqual(self.update("--install")["installed_version"], "0.2.0")
        self.put_file("my files/new.deb", self.fake_deb("0.3.0"))
        ran = self.run_script(self.at / "bin/qubix-update", "--file", "my files/new.deb")
        self.assertEqual((ran.returncode, ran.stdout), (0, "Qubix OS 0.3.0 is installed.\n"), ran.stderr)
        self.assertIn("Installing 0.3.0.", ran.stderr)
        self.put("my files/new.deb.sha256", "")
        ran = self.run_script(self.at / "bin/qubix-update", "--file", "my files/new.deb")
        self.assertEqual((ran.returncode, ran.stdout, ran.stderr.count("has no checksum")), (1, "", 1))

    def test_no_word_before_the_service_runs(self):
        (self.at / "systemd").mkdir()
        self.publish("0.1.0")
        self.publish("0.2.0")
        self.put("late", "")
        self.put("wait", "")
        program = self.start("--install")
        os.set_blocking(program.stderr.fileno(), False)
        time.sleep(1)
        self.assertFalse(program.stderr.read())
        self.wait_for(lambda: (self.at / "dpkg").exists())
        self.assertIn(b"You may close this now", program.stderr.read())
        (self.at / "wait").unlink()
        os.set_blocking(program.stderr.fileno(), True)
        self.assertEqual((program.communicate()[0], program.returncode), (b"Qubix OS 0.2.0 is installed.\n", 0))
        # The service doesn't start at all.
        self.stand_in("systemd-run", 'echo "Failed to connect to bus." >&2; exit 1')
        ran = self.run_script(self.at / "bin/qubix-update", "--rollback")
        self.assertEqual((ran.returncode, ran.stdout), (1, ""))
        self.assertNotIn("You may close", ran.stderr)
        self.assertIn("Failed to connect to bus.", ran.stderr)
        self.assertEqual(list(self.cache.glob("run.*")), [])

    def test_each_run_has_its_own_answer(self):
        """A second installation begins as soon as the first one has ended, and before that one's answer is read."""
        (self.at / "systemd").mkdir()
        self.publish("0.1.0")
        self.publish("0.2.0")
        run = (self.at / "bin/systemd-run").read_text(encoding="utf-8")
        (self.at / "bin/systemd-really").write_text(run, encoding="utf-8")
        (self.at / "bin/systemd-really").chmod(0o755)
        self.stand_in("systemd-run", """systemd-really "$@"; status=$?
if [ ! -e "$FAKE/second" ]; then touch "$FAKE/second"; "$FAKE/bin/qubix-update" --rollback --json >"$FAKE/second"; fi
exit $status""")
        self.assertEqual(self.update("--install")["action"], "install")
        second = (self.at / "second").read_text(encoding="utf-8")
        self.assertEqual(json.loads(second)["action"], "rollback")
        self.assertEqual(self.run_script(self.at / "bin/qubix-update", "--last-result", "--json").stdout, second)

    def test_who_has_no_lock_changes_no_result(self):
        self.publish("0.1.0")
        self.publish("0.2.0")
        self.update("--install")
        kept = [(self.cache / name).read_bytes() for name in ("last-result.json", "last-install.log")]
        self.put("locked", "")
        self.assertEqual(self.update("--rollback", status=1)["error"]["code"], "busy")
        self.assertEqual([(self.cache / name).read_bytes() for name in ("last-result.json", "last-install.log")], kept)

    def test_names_that_a_shell_or_systemd_would_change(self):
        (self.at / "systemd").mkdir()
        self.environment["HOME2"] = "elsewhere"
        for number, name in enumerate(["$HOME2 ${HOME2} $$ %h.deb", "-r.deb", "--install"], start=2):
            self.put_file(name, self.fake_deb(f"0.{number}.0"))
            self.assertEqual(self.update("--file", name)["installed_version"], f"0.{number}.0")

    def test_a_damaged_copy_isnt_installed(self):
        self.publish("0.1.0")
        self.publish("0.2.0")
        self.update("--install")
        self.put(f"cache/packages/{hashlib.sha256(self.fake_deb('0.1.0')).hexdigest()}.deb", self.fake_deb("0.1.0") + b"x")
        self.assertEqual(self.update("--rollback", status=1)["error"]["code"], "no_rollback")
        self.assertEqual(self.installed(), "0.2.0")

    def test_a_file(self):
        new = self.put_file("my files/new.deb", self.fake_deb("0.2.0"))
        self.assertEqual(self.update("--file", new)["installed_version"], "0.2.0")
        for text, code in [("0" * 64 + "  new.deb\n", "download"), ("", "no_checksum"), ("nothing\n", "no_checksum"), (None, "no_checksum")]:
            if text is None:
                (self.at / "my files/new.deb.sha256").unlink()
            else:
                self.put("my files/new.deb.sha256", text)
            self.assertEqual(self.update("--file", new, status=1)["error"]["code"], code)
        self.assertEqual(self.update("--file", self.put_file("other.deb", self.fake_deb("1.0.0", name="other")), status=1)["error"]["code"], "bad_package")
        self.assertEqual(self.update("--file", self.at / "nothing.deb", status=1)["error"]["code"], "bad_package")
        with open(self.at / "large.deb", "wb") as large:
            large.truncate(200 * 1024 * 1024 + 1)
        self.assertEqual(self.update("--file", self.at / "large.deb", status=1)["error"]["code"], "bad_package")

    def test_going_back_to_a_version_without_a_key(self):
        self.publish("0.1.0")
        self.publish("0.2.0")
        self.update("--install")
        self.put("sources/qubix-os.sources", "Types: deb\n")
        (self.at / "keyrings/qubix-os-archive-keyring.gpg").unlink()
        self.update("--rollback")
        self.assertEqual([path.name for path in (self.at / "sources").iterdir()], ["qubix-os.sources.dpkg-removed"])

    def test_going_back_to_a_version_without_a_key_fails(self):
        """dpkg has unpacked 0.1.0, which has neither the key nor qubix-update, and can't configure it."""
        self.publish("0.1.0")
        self.publish("0.2.0")
        self.update("--install")
        self.put("sources/qubix-os.sources", "Types: deb\n")
        self.put("then-unpacked", 'rm "$FAKE/keyrings/qubix-os-archive-keyring.gpg" "$FAKE/bin/qubix-update"')
        self.put("configure", "0.1.0")
        said = self.update("--rollback", status=1)
        path = self.cache / f"packages/{hashlib.sha256(self.fake_deb('0.2.0')).hexdigest()}.deb"
        self.assertTrue(path.exists())
        self.assertIn(f"type sudo apt install --reinstall --allow-downgrades {path} for", said["message"])
        self.assertNotIn("sudo qubix-update", said["message"])
        self.assertEqual([one.name for one in (self.at / "sources").iterdir()], ["qubix-os.sources.dpkg-removed"])

    def test_wrong_arguments(self):
        for arguments in [("--check", "--install"), ("--file",), ("--other",), ()]:
            self.assertEqual(self.update(*arguments, status=2)["error"]["code"], "usage")
        self.assertIn("--restore-launcher", self.run_script(self.at / "bin/qubix-update", "--help").stdout)
        plain = self.run_script(self.at / "bin/qubix-update", "--check")
        self.assertEqual((plain.returncode, plain.stdout), (1, ""))

    def test_the_launcher_comes_back(self):
        self.put("uid", "1000")
        self.put("units/APPLaunch.service.d/50-qubix.conf", "")
        self.put("units/qubix.service", "")
        self.put("screen", "Stock")
        self.stand_in("qubix", '''case "$*" in
"launcher status") printf 'Running    %s\\nNext Boot  %s\\n' "$(cat "$FAKE/screen")" "$(cat "$FAKE/screen")" ;;
"launcher set qubix --now") if [ -e "$FAKE/copy" ]; then echo "qubix: A test copy has the screen." >&2; exit 1; fi; echo Qubix >"$FAKE/screen"; rm -f "$FAKE/stock" ;;
esac''')
        self.put("stock", "")
        self.put("copy", "")
        self.assertEqual(self.update("--restore-launcher", status=1)["error"], {"code": "launcher_failed", "message": "A test copy has the screen."})
        (self.at / "copy").unlink()
        self.assertTrue(self.update("--restore-launcher")["changed"])
        self.assertFalse(self.update("--restore-launcher")["changed"])


class Backup(Scratch):
    files = {
        ".config/qubix/home.conf": "page files\nhidden gps\n", ".config/qubix/settings.conf": "theme orange\n", ".config/qubix/snake.conf": "best 420\n",
        ".local/share/qubix/apps/my pet/app": "program", ".local/state/qubix/editor/draft ü": "text", "notes.md": "notes", "rust/counter/src/main.rs": "fn main() {}", "rust/counter/Cargo.toml": "[package]",
    }
    left_out = {".local/state/qubix/messages-airtime-lora": "1", ".local/state/qubix/clipboard": "secret", "rust/counter/target/counter": "built", "other.txt": "mine"}
    media = {"photos/one.jpg": "picture", "Music/a song.mp3": "song"}

    def setUp(self):
        super().setUp()
        self.home = self.at / "home"
        self.script = PACKAGING / "qubix-backup"
        self.stand_in("id", "echo 1000")
        self.stand_in("pgrep", 'echo x >>"$FAKE/looks"; [ -e "$FAKE/runs" ]')
        self.stand_in("dpkg-query", "printf 0.1.0")
        for path, text in {**self.files, **self.left_out, **self.media}.items():
            self.put(path, text)
        (self.home / ".local/share/qubix/apps/my pet/app").chmod(0o755)
        (self.home / ".config/qubix/link").symlink_to("/etc/passwd")

    def put(self, path, text):
        (self.home / path).parent.mkdir(parents=True, exist_ok=True)
        (self.home / path).write_text(text, encoding="utf-8")

    def backup(self, *arguments, status=0):
        ran = self.run_script(self.script, *arguments, "--json")
        self.assertEqual(ran.returncode, status, ran.stdout + ran.stderr)
        self.assertEqual([path.name for path in self.home.glob(".qubix-*")], [])
        return json.loads(ran.stdout)

    def there(self, home):
        return {str(path.relative_to(home)): path.read_text(encoding="utf-8") for path in home.rglob("*") if path.is_file() and not path.is_symlink()}

    def move_in(self):
        """Another user with an empty home folder."""
        home = self.at / "other home"
        home.mkdir()
        self.environment["HOME"] = str(home)
        return home

    def test_there_and_back(self):
        said = self.backup("--export", self.at / "saved.tar.gz")
        self.assertEqual((said["entries"], said["skipped"], said["qubix_version"]), (len(self.files), ["config/link"], "0.1.0"))
        self.assertEqual((self.at / "saved.tar.gz").stat().st_mode & 0o777, 0o600)
        with tarfile.open(self.at / "saved.tar.gz") as archive:
            manifest = json.loads(archive.extractfile("backup-manifest.json").read())
            self.assertEqual({(member.uid, member.uname) for member in archive}, {(0, "")})
        self.assertEqual((manifest["schema_version"], manifest["qubix_version"], set(manifest["entries"][0])), (1, "0.1.0", {"path", "size", "sha256"}))
        self.assertRegex(manifest["created_at"], r"^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\dZ$")
        self.assertTrue(self.backup("--verify", self.at / "saved.tar.gz")["ok"])
        home = self.move_in()
        self.assertIsNone(self.backup("--restore", self.at / "saved.tar.gz")["replaced_folder"])
        self.assertEqual(self.there(home), self.files)
        self.assertEqual((home / ".local/share/qubix/apps/my pet/app").stat().st_mode & 0o777, 0o755)

    def test_media_and_moved_folders(self):
        self.backup("--export", self.at / "saved.tar.gz", "--include-media")
        home = self.move_in()
        self.environment["XDG_CONFIG_HOME"] = str(home / "settings")
        (home / "settings").mkdir()
        (home / "settings/user-dirs.dirs").write_text('XDG_MUSIC_DIR="$HOME/Musik"\n', encoding="utf-8")
        self.backup("--restore", self.at / "saved.tar.gz")
        there = self.there(home)
        self.assertEqual((there["Musik/a song.mp3"], there["photos/one.jpg"], there["settings/qubix/home.conf"]), ("song", "picture", self.files[".config/qubix/home.conf"]))

    def test_what_is_replaced_is_kept(self):
        self.backup("--export", self.at / "saved.tar.gz")
        self.put(".config/qubix/home.conf", "page newer\n")
        self.put(".config/qubix/newer.conf", "stays")
        replaced = Path(self.backup("--restore", self.at / "saved.tar.gz")["replaced_folder"])
        self.assertEqual(self.there(replaced), {"config/home.conf": "page newer\n"})
        self.assertEqual((self.home / ".config/qubix/home.conf").read_text(encoding="utf-8"), self.files[".config/qubix/home.conf"])
        self.assertTrue((self.home / ".config/qubix/newer.conf").exists())

    def test_nothing_changes_when_something_is_wrong(self):
        self.backup("--export", self.at / "saved.tar.gz")
        self.put("notes.md", "newer")
        before = self.there(self.home)
        whole = (self.at / "saved.tar.gz").read_bytes()
        (self.at / "cut.tar.gz").write_bytes(whole[: len(whole) // 2])
        (self.at / "damaged.tar.gz").write_bytes(whole[:200] + bytes([whole[200] ^ 255]) + whole[201:])
        (self.at / "text.tar.gz").write_text("no backup", encoding="utf-8")
        for name in ("cut", "damaged", "text"):
            for action in ("--verify", "--restore"):
                self.assertEqual(self.backup(action, self.at / f"{name}.tar.gz", status=1)["error"]["code"], "bad_backup")
        (self.at / "runs").write_text("", encoding="utf-8")
        self.assertEqual(self.backup("--restore", self.at / "saved.tar.gz", status=1)["error"]["code"], "running")
        self.assertEqual(self.there(self.home), before)

    def crafted(self, members, **changes):
        """A backup that this program wouldn't write. [members] are (TarInfo, contents)."""
        entries = [{"path": member.name.removeprefix("files/"), "size": len(data), "sha256": hashlib.sha256(data).hexdigest()} for member, data in members]
        text = json.dumps({"schema_version": 1, "qubix_version": "0.1.0", "entries": entries, **changes}).encode()
        path = self.at / "crafted.tar.gz"
        with tarfile.open(path, "w:gz") as archive:
            for member, data in [*members, (tarfile.TarInfo("backup-manifest.json"), text)]:
                member.size = len(data)
                archive.addfile(member, io.BytesIO(data))
        return path

    def test_a_backup_cant_write_elsewhere(self):
        for name in ("files/config/../../../x", "files/other/x", "/etc/x", "files/home/.bashrc", "files/config", "files/home/notes.md/x", "files/home/photos", "files/config//x"):
            self.assertEqual(self.backup("--restore", self.crafted([(tarfile.TarInfo(name), b"x")]), status=1)["error"]["code"], "bad_backup", name)
        link = tarfile.TarInfo("files/config/x")
        link.type, link.linkname = tarfile.SYMTYPE, "/etc/passwd"
        self.assertEqual(self.backup("--restore", self.crafted([(link, b"")]), status=1)["error"]["code"], "bad_backup")
        (self.home / ".config/qubix/away").symlink_to(self.at)
        self.assertEqual(self.backup("--restore", self.crafted([(tarfile.TarInfo("files/config/away/x"), b"x")]), status=1)["error"]["code"], "in_the_way")
        self.assertFalse((self.at / "x").exists())

    def test_a_single_file_that_is_a_link(self):
        backup = self.crafted([(tarfile.TarInfo("files/home/notes.md"), b"from the backup")])
        for target in ("files of somebody else.txt", "missing.txt"):
            (self.home / "notes.md").unlink()
            (self.home / "notes.md").symlink_to(self.at / target)
            if target.startswith("files"):
                (self.at / target).write_text("mine", encoding="utf-8")
            self.assertEqual(self.backup("--restore", backup, status=1)["error"]["code"], "in_the_way")
            self.assertTrue((self.home / "notes.md").is_symlink())
        self.assertEqual((self.at / "files of somebody else.txt").read_text(encoding="utf-8"), "mine")
        self.assertFalse((self.at / "missing.txt").exists())
        self.assertIn("home/notes.md", self.backup("--export", self.at / "saved.tar.gz")["skipped"])
        (self.home / ".config/qubix/linked.conf").symlink_to(self.at / "files of somebody else.txt")
        self.assertEqual(self.backup("--restore", self.crafted([(tarfile.TarInfo("files/config/linked.conf"), b"x")]), status=1)["error"]["code"], "in_the_way")

    def program(self):
        """The part in Python as a module, to try one function of it."""
        text = self.script.read_text(encoding="utf-8").split("<<'PYTHON'\n")[1].split("\nPYTHON")[0]
        module = {}
        exec(compile(text.removesuffix("main()"), str(self.script), "exec"), module)
        return module

    def test_moving_to_another_file_system(self):
        program = self.program()
        source, folder = self.at / "source", self.at / "stick"
        folder.mkdir()
        others = {"target.qubix-new": "mine", ".qubix-restore-": "mine too"}
        for name, text in others.items():
            (folder / name).write_text(text, encoding="utf-8")
        replace = os.replace

        def replace_here(old, new):
            if Path(old).parent != Path(new).parent:
                raise OSError(errno.EXDEV, "Invalid cross-device link")
            replace(old, new)

        def nothing_fits(*_):
            raise OSError(errno.ENOSPC, "No space left on device")

        with unittest.mock.patch("os.replace", replace_here):
            source.write_text("new", encoding="utf-8")
            with unittest.mock.patch("shutil.copyfileobj", nothing_fits), self.assertRaises(OSError):
                program["move"](str(source), str(folder / "target"))
            self.assertEqual((source.read_text(encoding="utf-8"), self.there(folder)), ("new", others))
            program["move"](str(source), str(folder / "target"))
        self.assertEqual((source.exists(), self.there(folder)), (False, {**others, "target": "new"}))
        # Any other error isn't a reason to copy.
        source.write_text("newer", encoding="utf-8")
        with unittest.mock.patch("os.replace", side_effect=PermissionError(errno.EACCES, "Permission denied")), self.assertRaises(PermissionError):
            program["move"](str(source), str(folder / "target"))
        self.assertEqual((folder / "target").read_text(encoding="utf-8"), "new")

    def test_another_backup_takes_its_place(self):
        """While it is read the second time. The one that was checked is restored, whatever its name leads to by then."""
        saved = self.at / "saved.tar.gz"
        self.backup("--export", saved)
        self.put("notes.md", "newer")
        other = self.crafted([(tarfile.TarInfo("files/home/notes.md"), b"other"), (tarfile.TarInfo("files/config/other.conf"), b"other")]).read_bytes()
        whole = saved.read_bytes()
        rights = self.at / "rights.tar.gz"
        with tarfile.open(saved) as old, tarfile.open(rights, "w:gz") as new:
            for member in old:
                contents = old.extractfile(member)
                member.mode |= 0o111
                new.addfile(member, contents)

        def start(change):
            """Restores, and calls [change] between the two readings."""
            program = self.program()
            program["check_stopped"], read, times = lambda: None, program["read_archive"], []

            def read_and_change(*arguments):
                times.append(1)
                if len(times) == 2:
                    change()
                return read(*arguments)

            program["read_archive"] = read_and_change
            with unittest.mock.patch.dict(os.environ, self.environment, clear=True):
                try:
                    return program["restore"](str(saved))
                except program["Refused"] as error:
                    return error

        before = self.there(self.home)
        for changed in (other, rights.read_bytes(), whole[: len(whole) // 2], b""):
            saved.write_bytes(whole)
            # Into the same file.
            error = start(lambda: saved.write_bytes(changed))
            self.assertEqual((error.code, self.there(self.home)), ("changed", before))
            self.assertEqual([path.name for path in self.home.glob("*qubix-re*")], [])
        saved.write_bytes(whole)
        (self.at / "other").write_bytes(other)
        start(lambda: os.replace(self.at / "other", saved))
        self.assertEqual((self.home / "notes.md").read_text(encoding="utf-8"), "notes")
        self.assertFalse((self.home / ".config/qubix/other.conf").exists())

    def test_the_card_gets_full_while_it_unpacks(self):
        self.backup("--export", self.at / "saved.tar.gz")
        self.put("notes.md", "newer")
        before, program = self.there(self.home), self.program()
        program["check_stopped"] = lambda: None
        reserve = 256 * 1024 * 1024
        usage = lambda _: unittest.mock.Mock(free=reserve + 100 if list(self.home.glob(".qubix-restore-*")) else 2 * reserve)
        with unittest.mock.patch("shutil.disk_usage", usage), unittest.mock.patch.dict(os.environ, self.environment, clear=True), self.assertRaises(program["Refused"]) as raised:
            program["restore"](str(self.at / "saved.tar.gz"))
        self.assertEqual(raised.exception.code, "low_space")
        self.assertEqual((self.there(self.home), list(self.home.glob("*qubix-re*"))), (before, []))

    def test_the_end_of_the_file_is_missing(self):
        saved = self.at / "saved.tar.gz"
        self.backup("--export", saved)
        whole = saved.read_bytes()
        for wrong in (whole[:-1], whole[:-8], whole[:-8] + bytes([whole[-8] ^ 1]) + whole[-7:], whole + b"more", gzip.compress(gzip.decompress(whole) + b"more"), gzip.compress(gzip.decompress(whole) + bytes(2 * 1024 * 1024))):
            saved.write_bytes(wrong)
            for action in ("--verify", "--restore"):
                self.assertEqual(self.backup(action, saved, status=1)["error"]["code"], "bad_backup")
        saved.write_bytes(gzip.compress(gzip.decompress(whole)))
        self.assertTrue(self.backup("--verify", saved)["ok"])

    def test_only_what_a_compiler_made_is_left_out(self):
        built = ["rust/counter/target/debug/counter", "ocaml/game/_build/default/x", "ocaml/_build/log", "python/__pycache__/a.pyc", "python/deep/__pycache__/b.pyc"]
        kept = ["Music/target/song.mp3", "photos/_build/one.jpg", "tracks/target/walk.gpx", "tracks/__pycache__", "golang/target/main.go", "rust/target/notes.txt", "rust/counter/src/target/mod.rs",
                "ocaml/words/_build/list.txt", "python/target/one.py", "python/_build", "rust/hello/target", "rust/counter/__pycache__/x"]
        for path in ["rust/counter/Cargo.toml", "rust/hello/Cargo.toml", "ocaml/game/dune-project", "ocaml/dune-workspace", *built, *kept]:
            self.put(path, path)
        self.backup("--export", self.at / "saved.tar.gz", "--include-media")
        home = self.move_in()
        self.backup("--restore", self.at / "saved.tar.gz")
        there = self.there(home)
        self.assertEqual([path for path in kept if there.get(path) != path], [])
        self.assertEqual([path for path in built if path in there], [])

    def test_interrupted_at_every_step(self):
        """A signal comes right after each move, and also while the files go back. Nothing is lost, and nothing stays half done."""
        self.backup("--export", self.at / "saved.tar.gz")
        self.put("notes.md", "newer")
        self.put(".config/qubix/home.conf", "newer")
        (self.home / ".config/qubix/snake.conf").unlink()
        before, replace, last, ended = self.there(self.home), os.replace, 0, False
        self.addCleanup(lambda handlers: [signal.signal(name, handler) for name, handler in handlers.items()],
                        {name: signal.getsignal(name) for name in (signal.SIGINT, signal.SIGHUP, signal.SIGTERM)})
        while not ended:
            last += 1
            with self.subTest(last=last):
                program, moves = self.program(), []
                program["check_stopped"] = program["may_stop"]
                for name in (signal.SIGINT, signal.SIGHUP, signal.SIGTERM):
                    signal.signal(name, program["ask_to_stop"])

                def replace_and_signal(old, new):
                    replace(old, new)
                    moves.append(new)
                    if len(moves) >= last:
                        os.kill(os.getpid(), signal.SIGHUP)

                with unittest.mock.patch("os.replace", replace_and_signal), unittest.mock.patch.dict(os.environ, self.environment, clear=True):
                    try:
                        program["restore"](str(self.at / "saved.tar.gz"))
                        ended = True
                    except KeyboardInterrupt:
                        self.assertEqual(self.there(self.home), before)
        # Two files have two moves each, and one has one. What comes after the fourth finds only the end of the last file, which isn't stopped.
        self.assertEqual(last, 4)
        self.assertEqual({name: text for name, text in self.there(self.home).items() if name in self.files}, self.files)

    def test_a_file_that_cant_go_back(self):
        self.backup("--export", self.at / "saved.tar.gz")
        self.put("notes.md", "newer")
        program, replace = self.program(), os.replace
        program["check_stopped"] = lambda: None

        def only_away(old, new):
            if "qubix-replaced-" not in str(new):
                raise OSError(errno.EIO, "Input/output error", str(new))
            replace(old, new)

        with unittest.mock.patch("os.replace", only_away), unittest.mock.patch.dict(os.environ, self.environment, clear=True), self.assertRaises(program["Refused"]) as raised:
            program["restore"](str(self.at / "saved.tar.gz"))
        self.assertEqual(raised.exception.code, "not_undone")
        self.assertIn(raised.exception.replaced, str(raised.exception))
        self.assertEqual(self.there(Path(raised.exception.replaced)), {"home/notes.md": "newer"})

    def test_a_backup_never_has_itself_in_it(self):
        (self.home / "python/deep").mkdir(parents=True)
        (self.at / "linked").symlink_to(self.home / "python/deep")
        (self.home / "notes.md").unlink()
        places = [self.home / "python/saved.tar.gz", self.home / "python/deep/saved.tar.gz", self.at / "linked/saved.tar.gz", self.home / ".config/qubix/saved.tar.gz", self.home / "notes.md"]
        before = self.there(self.home)
        for place in places:
            self.assertEqual(self.backup("--export", place, status=1)["error"]["code"], "bad_path", place)
        self.assertEqual(self.there(self.home), before)
        # A folder that isn't saved this time is fine, and the way back changes nothing.
        self.assertEqual(self.backup("--export", self.home / "photos/saved.tar.gz", "--include-media", status=1)["error"]["code"], "bad_path")
        for place in (self.home / "photos/saved.tar.gz", self.home / "saved.tar.gz"):
            self.backup("--export", place)
            whole = place.read_bytes()
            self.assertIsNone(self.backup("--restore", place)["replaced_folder"])
            self.assertEqual(place.read_bytes(), whole)

    def test_files_that_grow_while_they_are_saved(self):
        """What the second walk finds may be only a little more than what there was room for."""
        saved, large = self.at / "saved.tar.gz", self.home / "recordings/talk.wav"
        large.parent.mkdir()
        for size, code in [(1024, None), (5 * 1024 * 1024, "changed")]:
            for grows in (False, True):
                with self.subTest(size=size, grows=grows):
                    large.unlink(missing_ok=True)
                    if grows:
                        large.write_bytes(b"x")
                    program, asked = self.program(), []

                    def grow(folder, needed):
                        asked.append(needed)
                        if len(asked) == 1:
                            large.write_bytes(os.urandom(size))

                    program["check_space"], found = grow, None
                    with unittest.mock.patch.dict(os.environ, self.environment, clear=True):
                        try:
                            program["export"](str(saved), True, "0.1.0")
                        except program["Refused"] as error:
                            found = error.code
                    self.assertEqual((found, saved.exists()), (code, code is None))
                    if code is None:
                        # What was asked for was enough, and the reserve was looked at again.
                        self.assertLess(saved.stat().st_size, asked[0])
                        self.assertEqual(asked[1:], [0])
                    saved.unlink(missing_ok=True)
                    self.assertEqual([path.name for path in self.at.glob(".qubix-*")], [])

    def test_the_card_gets_full_while_it_saves(self):
        reserve, saved = 256 * 1024 * 1024, self.at / "saved.tar.gz"
        program = self.program()
        usage = lambda _: unittest.mock.Mock(free=reserve - 1 if list(self.at.glob(".qubix-backup-*")) else 2 * reserve)
        with unittest.mock.patch("shutil.disk_usage", usage), unittest.mock.patch.dict(os.environ, self.environment, clear=True), self.assertRaises(program["Refused"]) as raised:
            program["export"](str(saved), False, "0.1.0")
        self.assertEqual((raised.exception.code, saved.exists(), list(self.at.glob(".qubix-*"))), ("low_space", False, []))

    def test_files_that_cant_be_made_smaller(self):
        """Many random files with long names, for which tar writes the most."""
        folder = self.home / "tracks" / ("ü" * 100) / ("ü" * 100)
        folder.mkdir(parents=True)
        for number in range(300):
            (folder / f"{'ü' * 100}{number}").write_bytes(os.urandom(3000))
        program, asked = self.program(), []
        program["check_space"] = lambda folder, needed: asked.append(needed)
        with unittest.mock.patch.dict(os.environ, self.environment, clear=True):
            program["export"](str(self.at / "saved.tar.gz"), False, "0.1.0")
        self.assertLess((self.at / "saved.tar.gz").stat().st_size, asked[0] - program["GROWTH"] - 2 * program["MAX_MANIFEST"])

    def test_room_on_every_file_system(self):
        """The folder of music is on a stick with large blocks, as far as the program knows."""
        self.backup("--export", self.at / "saved.tar.gz", "--include-media")
        self.put("Music/a song.mp3", "x" * 5000)
        self.put("notes.md", "newer")
        program, asked = self.program(), []
        program["check_stopped"] = lambda: None
        program["device_of"] = lambda folder: 2 if "Music" in str(folder) else 1
        program["check_space"] = lambda folder, needed: asked.append((Path(folder).name, needed))
        statvfs, replace = os.statvfs, os.replace

        def replace_here(old, new):
            if ("Music" in str(Path(old).relative_to(self.home).parts[0])) != ("Music" in str(Path(new).relative_to(self.home).parts[0])):
                raise OSError(errno.EXDEV, "Invalid cross-device link")
            replace(old, new)

        def blocks(folder):
            return unittest.mock.Mock(f_frsize=65536) if "Music" in str(folder) else statvfs(folder)

        with unittest.mock.patch("os.replace", replace_here), unittest.mock.patch("os.statvfs", blocks), unittest.mock.patch.dict(os.environ, self.environment, clear=True):
            _, _, replaced = program["restore"](str(self.at / "saved.tar.gz"))
        self.assertEqual(self.there(Path(replaced)), {"home/Music/a song.mp3": "x" * 5000, "home/notes.md": "newer"})
        self.assertEqual((self.home / "Music/a song.mp3").read_text(encoding="utf-8"), "song")
        record, needed = 1024, dict(asked[:2])
        # At home: both new files, a new folder for each beside the target and beside the old file, and the old song of two blocks. On the
        # stick: one block, and one for the folder.
        self.assertEqual(needed["Music"], 65536 * 2 + record)
        self.assertEqual(needed["home"], 4096 * (1 + 2 + 1 + 2 + 2) + 5 * record)
        # Before anything is replaced the new files are there already, and the rest still counts.
        self.assertEqual(dict(asked[2:]), {"Music": needed["Music"], "home": 4096 * (2 + 2 + 2) + 3 * record})

    def test_many_small_files_take_whole_blocks(self):
        folder = self.home / "tracks"
        folder.mkdir()
        for number in range(1000):
            (folder / f"{number}.gpx").write_bytes(b"x")
        self.backup("--export", self.at / "saved.tar.gz")
        self.move_in()
        program, asked = self.program(), []
        program["check_stopped"] = lambda: None
        program["check_space"] = lambda folder, needed: asked.append(needed)
        with unittest.mock.patch.dict(os.environ, self.environment, clear=True):
            program["restore"](str(self.at / "saved.tar.gz"))
        self.assertGreater(asked[0], 1000 * 4096)

    def test_an_app_that_may_not_be_started(self):
        app = self.home / ".local/share/qubix/apps/my pet/app"
        self.backup("--export", self.at / "saved.tar.gz")
        for wrong, right in [(0o644, 0o755), (0o000, 0o755), (0o777, 0o755)]:
            app.chmod(wrong)
            self.assertTrue(self.backup("--restore", self.at / "saved.tar.gz")["replaced_folder"])
            self.assertEqual((app.stat().st_mode & 0o777, app.read_text(encoding="utf-8")), (right, "program"))
        self.assertIsNone(self.backup("--restore", self.at / "saved.tar.gz")["replaced_folder"])

    def test_nobody_knows_whether_qubix_runs(self):
        self.backup("--export", self.at / "saved.tar.gz")
        self.put("notes.md", "newer")
        for text in ("exit 2", "exit 3", "exit 127"):
            self.stand_in("pgrep", text)
            self.assertEqual(self.backup("--restore", self.at / "saved.tar.gz", status=1)["error"]["code"], "unknown")
        # It is opened while the backup is read.
        self.stand_in("pgrep", 'echo x >>"$FAKE/looks"; [ "$(wc -l <"$FAKE/looks")" -gt 1 ]')
        (self.at / "looks").unlink(missing_ok=True)
        self.assertEqual(self.backup("--restore", self.at / "saved.tar.gz", status=1)["error"]["code"], "running")
        self.assertEqual((self.home / "notes.md").read_text(encoding="utf-8"), "newer")
        self.assertEqual(list(self.home.glob("qubix-replaced-*")), [])

    def test_the_apps_are_where_the_kit_looks(self):
        """As installedApps in kit/paths.zig: neither QUBIX_HOME nor XDG_DATA_HOME moves them, and QUBIX_APPS does."""
        app = ".local/share/qubix/apps/my pet/app"
        for number, moved in enumerate([{}, {"XDG_DATA_HOME": "data"}, {"QUBIX_HOME": "try"}, {"QUBIX_APPS": "apps"}, {"QUBIX_APPS": "apps", "XDG_DATA_HOME": "data"}]):
            with self.subTest(moved=moved):
                self.environment = {name: value for name, value in self.environment.items() if name not in ("XDG_DATA_HOME", "QUBIX_HOME", "QUBIX_APPS")}
                self.environment["HOME"] = str(self.home)
                saved, away, home = self.at / f"{number}.tar.gz", self.at / f"away {number}", self.at / f"new home {number}"
                home.mkdir()
                self.environment.update({name: str(away / folder) for name, folder in moved.items()})
                expected = "program"
                if "QUBIX_APPS" in moved:
                    expected = "another program"
                    (away / "apps/my pet").mkdir(parents=True)
                    (away / "apps/my pet/app").write_text(expected, encoding="utf-8")
                self.backup("--export", saved)
                with tarfile.open(saved) as archive:
                    self.assertEqual(archive.extractfile("files/data/apps/my pet/app").read().decode(), expected)
                for name in moved:
                    del self.environment[name]
                self.environment["HOME"] = str(home)
                self.backup("--restore", saved)
                self.assertEqual((home / app).read_text(encoding="utf-8"), expected)

    def memory_of(self, *arguments, status=0):
        """The most memory in MiB that the program had at once."""
        measure = ("import resource, subprocess, sys; ran = subprocess.run(sys.argv[1:], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL); "
                   "print(ran.returncode, resource.getrusage(resource.RUSAGE_CHILDREN).ru_maxrss)")
        found, most = map(int, self.run_script(sys.executable, "-c", measure, self.script, *arguments).stdout.split())
        self.assertEqual(found, status)
        return most / (1048576 if sys.platform == "darwin" else 1024)

    def test_many_small_files_fit_in_the_memory(self):
        """The device has about 140 MiB free when nothing is open."""
        folder = self.home / "tracks/many"
        folder.mkdir(parents=True)
        long_name = "a track with quite a long name " * 4
        for number in range(19900):
            (folder / f"{long_name}{number}.gpx").write_bytes(b"x")
        least = self.memory_of("--help")
        saved = self.at / "saved.tar.gz"
        self.assertLess(self.memory_of("--export", saved) - least, 70)
        self.assertLess(self.memory_of("--verify", saved) - least, 70)
        for file in folder.iterdir():
            file.write_bytes(b"y")
        self.assertLess(self.memory_of("--restore", saved) - least, 80)
        for number in range(200):
            (folder / f"{number}.gpx").write_bytes(b"x")
        self.assertEqual(self.backup("--export", self.at / "more.tar.gz", status=1)["error"]["code"], "too_many")
        self.assertFalse((self.at / "more.tar.gz").exists())

    def test_long_paths_that_are_left_out(self):
        """Links aren't saved, but the backup names them. Their paths have to fit in the memory and in the manifest too."""
        deep = self.home / "tracks" / "/".join(["a folder with a long name " * 9] * 3)
        deep.mkdir(parents=True)
        for number in range(12000):
            (deep / f"{number}").symlink_to("/etc/passwd")
        least = self.memory_of("--help")
        saved = self.at / "saved.tar.gz"
        self.assertLess(self.memory_of("--export", saved, status=1) - least, 70)
        self.assertEqual(self.backup("--export", saved, status=1)["error"]["code"], "too_many")
        self.assertFalse(saved.exists())
        for number in range(4000, 12000):
            (deep / f"{number}").unlink()
        self.assertEqual(len(self.backup("--export", saved)["skipped"]), 4001)
        # Folders count too, also when nothing is in them.
        for number in range(20001):
            (self.home / f"python/{number}").mkdir(parents=True)
        self.assertEqual(self.backup("--export", self.at / "more.tar.gz", status=1)["error"]["code"], "too_many")

    def test_a_backup_that_wants_all_memory(self):
        """Nothing in an archive is believed about its size before it is read."""
        path = self.at / "crafted.tar.gz"
        header = tarfile.TarInfo("files/config/x")
        header.type, header.size = tarfile.XHDTYPE, 300 * 1024 * 1024
        large = tarfile.TarInfo("backup-manifest.json")
        large.size = 300 * 1024 * 1024
        least = self.memory_of("--help")
        for member in (header, large):
            with gzip.open(path, "wb", compresslevel=1) as file:
                file.write(member.tobuf())
                for _ in range(300):
                    file.write(bytes(1024 * 1024))
            self.assertLess(self.memory_of("--verify", path, status=1) - least, 40)
        many = [(tarfile.TarInfo(f"files/config/{number}"), b"") for number in range(20001)]
        self.assertEqual(self.backup("--verify", self.crafted(many), status=1)["error"]["code"], "bad_backup")

    def test_a_closed_terminal_leaves_nothing_half_done(self):
        self.backup("--export", self.at / "saved.tar.gz")
        self.put("notes.md", "newer")
        self.put(".config/qubix/home.conf", "newer")
        before = self.there(self.home)
        self.stand_in("pgrep", 'echo x >>"$FAKE/looks"; if [ "$(wc -l <"$FAKE/looks")" -gt 1 ]; then kill -HUP $PPID; sleep 1; fi; exit 1')
        (self.at / "looks").unlink(missing_ok=True)
        self.assertEqual(self.backup("--restore", self.at / "saved.tar.gz", status=1)["error"]["code"], "stopped")
        self.assertEqual(self.there(self.home), before)

    def test_a_newer_backup(self):
        self.assertEqual(self.backup("--restore", self.crafted([], schema_version=2), status=1)["error"]["code"], "newer_format")

    def test_an_old_airtime_isnt_restored(self):
        self.backup("--restore", self.crafted([(tarfile.TarInfo("files/state/messages-airtime-lora"), b"0")]))
        self.assertEqual((self.home / ".local/state/qubix/messages-airtime-lora").read_text(encoding="utf-8"), "1")

    def test_another_program_takes_the_name(self):
        """After the backup is complete, and right before it gets its name. Neither a file nor a link is replaced or deleted."""
        saved = self.at / "saved.tar.gz"
        for make in (lambda: saved.write_text("mine", encoding="utf-8"), lambda: saved.symlink_to(self.at / "nowhere")):
            program = self.program()
            read = program["read_archive"]

            def read_and_make(*arguments):
                self.assertFalse(saved.exists())
                make()
                return read(*arguments)

            program["read_archive"] = read_and_make
            with unittest.mock.patch.dict(os.environ, self.environment, clear=True), self.assertRaises(program["Refused"]) as raised:
                program["export"](str(saved), False, "0.1.0")
            self.assertEqual((raised.exception.code, list(self.at.glob(".qubix-*"))), ("exists", []))
            self.assertEqual("nowhere" in os.readlink(saved) if saved.is_symlink() else saved.read_text(encoding="utf-8") == "mine", True)
            saved.unlink()

    def test_a_file_system_without_that_operation(self):
        """renameat2 answers with an error, or isn't there at all, and then a second name does it."""
        import ctypes

        saved, source = self.at / "saved", self.at / "source"
        program = self.program()
        publish, refused = program["publish"], program["Refused"]
        for number in (errno.EINVAL, None):
            library = unittest.mock.Mock(spec=["renameat2"] if number else [])
            if number:
                library.renameat2.return_value = -1
            with unittest.mock.patch.object(ctypes, "CDLL", lambda *_, **__: library), unittest.mock.patch.object(ctypes, "get_errno", lambda: number):
                source.write_text("new", encoding="utf-8")
                publish(str(source), str(saved))
                self.assertEqual((saved.read_text(encoding="utf-8"), source.exists()), ("new", False))
                source.write_text("newer", encoding="utf-8")
                with self.assertRaises(refused):
                    publish(str(source), str(saved))
                self.assertEqual((saved.read_text(encoding="utf-8"), source.read_text(encoding="utf-8")), ("new", "newer"))
                saved.unlink()

    def test_the_name_of_a_backup_isnt_confirmed(self):
        """The folder can't be written to the card. The backup is there all the same, and nobody may hear that nothing has changed."""
        saved, program, sync = self.at / "saved.tar.gz", self.program(), os.fsync

        def fail_for_folders(handle):
            if stat.S_ISDIR(os.fstat(handle).st_mode):
                raise OSError(errno.EIO, os.strerror(errno.EIO))
            sync(handle)

        with unittest.mock.patch.object(os, "fsync", fail_for_folders), unittest.mock.patch.dict(os.environ, self.environment, clear=True), self.assertRaises(program["Refused"]) as raised:
            program["export"](str(saved), False, "0.1.0")
        self.assertEqual(raised.exception.code, "unconfirmed")
        self.assertIn(f"The backup is in {os.path.realpath(saved)}", str(raised.exception))
        self.assertTrue(self.backup("--verify", saved)["ok"])
        self.assertEqual(list(self.at.glob(".qubix-*")), [])

    def test_the_power_goes_before_a_backup_has_its_name(self):
        saved, program = self.at / "saved.tar.gz", self.program()
        program["check_space"] = lambda _, needed: needed or os.kill(os.getpid(), signal.SIGKILL)
        child = os.fork()
        if child == 0:
            try:
                os.environ.clear()
                os.environ.update(self.environment)
                program["export"](str(saved), False, "0.1.0")
            finally:
                os._exit(1)
        self.assertEqual(os.waitstatus_to_exitcode(os.waitpid(child, 0)[1]), -signal.SIGKILL)
        self.assertFalse(saved.exists())
        # What it left behind is in nobody's way.
        self.backup("--export", saved)
        self.assertTrue(self.backup("--verify", saved)["ok"])

    def test_no_file_is_replaced(self):
        (self.at / "saved.tar.gz").write_text("mine", encoding="utf-8")
        self.assertEqual(self.backup("--export", self.at / "saved.tar.gz", status=1)["error"]["code"], "exists")
        self.assertEqual((self.at / "saved.tar.gz").read_text(encoding="utf-8"), "mine")

    def test_wrong_arguments(self):
        for arguments in [("--restore",), ("--export", "--verify", "x"), ("--other",), ("--verify", "x", "--include-media"), ()]:
            ran = self.run_script(self.script, *arguments)
            self.assertEqual((ran.returncode, ran.stdout), (2, ""), arguments)
        fields = list(self.backup("--export", self.at / "saved.tar.gz"))
        wrong = [("--restore",), ("--export", "--verify", "x"), ("--other",), ("--verify", "x", "--include-media"), (), ("--export", "--user"), ("--export", "--user", "ada")]
        for arguments in wrong:
            for order in [("--json", *arguments), (*arguments, "--json")] if arguments[-1:] != ("--user",) else [("--json", *arguments)]:
                ran = self.run_script(self.script, *order)
                self.assertEqual((ran.returncode, ran.stderr), (2, ""), order)
                said = json.loads(ran.stdout)
                self.assertEqual((list(said), said["ok"], said["error"]["code"]), (fields, False, "usage"), order)
        # As root, without a user and with one that isn't there.
        self.stand_in("id", "echo 0")
        self.stand_in("getent", "exit 2")
        for arguments in [("--export",), ("--export", "--user", 'nobody "here"')]:
            self.assertEqual(json.loads(self.run_script(self.script, *arguments, "--json").stdout)["error"]["code"], "usage")


class Maintainer(Scratch):
    """The scripts of the package, for a system in another folder."""

    def setUp(self):
        super().setUp()
        self.root = self.at / "root"
        self.environment["DPKG_ROOT"] = str(self.root)
        self.source = self.root / "etc/apt/sources.list.d/qubix-os.sources"
        self.aside = self.source.with_name("qubix-os.sources.dpkg-removed")
        self.key = self.root / "usr/share/keyrings/qubix-os-archive-keyring.gpg"
        self.updates = self.root / "var/cache/qubix-updates"
        for path in (self.source, self.key):
            path.parent.mkdir(parents=True)
            path.write_text("mine", encoding="utf-8")

    def script(self, name, *arguments):
        ran = self.run_script("sh", PACKAGING / name, *arguments)
        self.assertEqual((ran.returncode, ran.stdout, ran.stderr), (0, "", ""), (name, arguments))

    def test_an_update_leaves_the_repository_alone(self):
        for name, *arguments in [("prerm", "upgrade", "0.2.0"), ("preinst", "upgrade", "0.1.0"), ("postrm", "upgrade", "0.2.0"), ("postinst", "configure", "0.1.0"),
                                 ("postrm", "abort-upgrade", "0.1.0"), ("postinst", "abort-upgrade", "0.2.0"), ("prerm", "failed-upgrade", "0.1.0")]:
            self.script(name, *arguments)
            self.assertEqual((self.source.read_text(encoding="utf-8"), self.aside.exists()), ("mine", False))
        self.assertEqual(self.updates.stat().st_mode & 0o777, 0o755)
        # Only 0.1.0 has no key, and the key of the version that goes is still there at this moment.
        self.script("postrm", "upgrade", "0.1.0")
        self.assertEqual((self.source.exists(), self.aside.read_text(encoding="utf-8"), self.key.exists()), (False, "mine", True))
        self.script("preinst", "upgrade", "0.1.0")
        self.assertEqual((self.source.read_text(encoding="utf-8"), self.aside.exists()), ("mine", False))

    def test_removing_and_coming_back(self):
        self.script("postinst", "configure", "")
        (self.updates / "packages").mkdir()
        for name in ("kept", "packages/one.deb"):
            (self.updates / name).write_text("mine", encoding="utf-8")
        there = lambda: [(self.updates / name).read_text(encoding="utf-8") for name in ("kept", "packages/one.deb")]
        self.script("prerm", "remove")
        self.key.unlink()
        self.script("postrm", "remove")
        self.assertEqual((self.source.exists(), self.aside.exists(), there()), (False, True, ["mine", "mine"]))
        self.script("preinst", "install", "0.1.0")
        self.assertEqual((self.source.read_text(encoding="utf-8"), self.aside.exists()), ("mine", False))
        # The unpacking fails, and the key doesn't come.
        self.script("postrm", "abort-install", "0.1.0")
        self.assertEqual((self.source.exists(), self.aside.exists()), (False, True))
        # Who had chosen Qubix OS is no longer of use after a purge.
        (self.updates / "launcher-1000").touch()
        self.script("postrm", "purge")
        self.assertEqual((self.aside.exists(), self.updates.exists()), (False, False))


if __name__ == "__main__":
    unittest.main()
