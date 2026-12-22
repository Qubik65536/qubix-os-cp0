"""Makes the Store's sample: a catalogue with five small packages, and three apps already
installed, one of them older than the catalogue's. It also makes a small registry in the form of
the official catalogue, with dpkg's list of three installed packages. Run it again after changing
the apps below.

    python3 apps/store/scripts/sample.py

The packages are tar archives of an app's folder: app.conf, icon.txt and the program, here a
shell script that prints a message. They are written byte for byte the same each time, so
their checksums only change with their contents. The icons are the kit's own.
"""

import hashlib
import json
import os
import shutil

STORE = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ICONS = os.path.join(STORE, "..", "..", "kit", "assets", "icons")
SAMPLE = os.path.join(STORE, "sample")

# name, title, version, share code, kit icon, summary
APPS = [
    ("field-notes", "Field Notes", "1.0.0", "N42", "files", "Short notes with the time they were taken."),
    ("wave-log", "Wave Log", "1.2.0", "W17", "listener", "Keeps a log of the signal levels it hears."),
    ("pocket-timer", "Pocket Timer", "1.1.0", "P08", "settings", "Countdowns and a lap timer for the pocket."),
    ("trail-map", "Trail Map", "0.9.0", "M23", "gps", "Shows a recorded walk on a plain grid."),
    ("trail-log", "Trail Log", "1.0.3", "T51", "gps", "Lists recorded walks with their length and time."),
]

# The apps installed in sample/apps, and their versions. Pocket Timer has an update.
INSTALLED = {"wave-log": "1.2.0", "pocket-timer": "1.0.0", "trail-log": "1.0.3"}

# The registry's apps, the newest first. They are invented, and their packages don't exist.
# title, version, share code, size in KB, categories, permissions, summary
OFFICIAL_APPS = [
    ("Pocket Dice", "1.2.0", "DICE", 412, ["Games"], [], "Rolls up to six dice, with a history of the last throws."),
    ("Harbor Radio", "0.9.1", "HRBR", 3380, ["Media", "Radio & Comms"], ["network"], "Internet radio with twenty presets and a sleep timer."),
    ("Leaf Reader", "2.1", "LEAF", 1890, ["Creative & Office"], [], "Reads long texts, page by page, and keeps your place."),
    ("Signal Garden", "0.4.2", "SGDN", 760, ["Hardware & IoT"], ["additional_hardware"], "Plots the readings of a sensor on the Grove port."),
    ("Paper Maze", "1.0.3", "MAZE", 640, ["Games"], [], "A new maze each day. Tilt or press keys to walk."),
    ("Disk Broom", "1.5", "BROM", 98, ["System Tools"], [], "Finds the largest folders and old downloads."),
    ("Tide Table", "3.0.1", "TIDE", 220, ["Lifestyle"], ["network"], "High and low water for the next seven days."),
    ("Star Atlas", "1.1.0", "STAR", 11400, ["Education"], ["imu"], "Names the stars in the direction that you point."),
    ("Moss Editor", "0.8", "MOSS", 5210, ["Development", "Creative & Office"], [], "A small editor with colours for eight languages."),
    ("Night Train", "2.0.0", "NGHT", 8300, ["Games"], [], "Lay tracks before the train arrives."),
    ("Key Vault", "1.3.2", "KEYV", 530, ["Security"], [], "Keeps passwords in one encrypted file."),
    ("Tape Loop", "0.7.5", "LOOP", 2750, ["Media"], ["microphone"], "Records four tracks over each other."),
    ("Battery Diary", "1.0", "BATT", 64, ["System Tools"], ["background_service"], "Draws how the charge fell during the day."),
    ("Morse Coach", "1.4", "MORS", 310, ["Education", "Radio & Comms"], [], "Learn Morse code by ear, two letters at a time."),
]
OFFICIAL_DESCRIPTION = "This is an invented app for the pictures and tests of the Store.\r\n\r\nThe real catalogue has a longer text here, which scrolls with F and X, or a page at a time with Fn+L and Fn+M."

# The packages that dpkg lists as installed. Leaf Reader has an update.
OFFICIAL_INSTALLED = {"leaf-reader": "2.0~rc1", "disk-broom": "1.5", "bash": "5.2.15-2"}


def app_files(name, title, version, icon):
    """The files of an app's folder, as (name, bytes, mode)."""
    conf = f"# {title}, a sample app of the Store.\nname = {name}\nversion = {version}\nlanguage = sh\nicon = icon.txt\n"
    program = f"#!/bin/sh\n# {title}: a placeholder from the Store's sample catalogue.\necho \"{title} {version} is a sample app. It has no screen yet.\"\n"
    with open(os.path.join(ICONS, icon + ".txt"), "rb") as source:
        drawing = source.read()
    return [("app.conf", conf.encode(), 0o644), ("icon.txt", drawing, 0o644), ("app", program.encode(), 0o755)]


def octal(value, width):
    return (b"%0*o" % (width - 1, value)) + b"\0"


def tar_header(name, size, mode):
    """A ustar header with no owner and time 0, so the archive never changes by itself."""
    header = bytearray(512)
    header[0 : len(name)] = name.encode()
    header[100:108] = octal(mode, 8)
    header[108:116] = octal(0, 8)
    header[116:124] = octal(0, 8)
    header[124:136] = octal(size, 12)
    header[136:148] = octal(0, 12)
    header[148:156] = b" " * 8
    header[156:157] = b"0"
    header[257:263] = b"ustar\0"
    header[263:265] = b"00"
    header[148:156] = b"%06o\0 " % sum(header)
    return bytes(header)


def tar(files):
    """Each file's header and contents in 512-byte blocks, then two empty blocks."""
    out = bytearray()
    for name, data, mode in files:
        out += tar_header(name, len(data), mode)
        out += data + b"\0" * (-len(data) % 512)
    return bytes(out + b"\0" * 1024)


def icon_rows(drawing):
    """24 rows of 6 hexadecimal digits; bit 23 of a row is its left pixel."""
    rows = []
    for line in drawing.decode().split():
        rows.append("%06x" % int("".join("1" if mark == "#" else "0" for mark in line), 2))
    assert len(rows) == 24
    return " ".join(rows)


def write_store():
    folder = os.path.join(SAMPLE, "store")
    shutil.rmtree(folder, ignore_errors=True)
    os.makedirs(os.path.join(folder, "packages"))
    index = ["qubix-store 1", "# The Store's sample catalogue, made by scripts/sample.py. The apps are examples."]
    for name, title, version, code, icon, summary in APPS:
        files = app_files(name, title, version, icon)
        archive = tar(files)
        package = f"packages/{name}-{version}.tar"
        with open(os.path.join(folder, package), "wb") as out:
            out.write(archive)
        index += [
            "",
            f"app {name}",
            f"title = {title}",
            f"version = {version}",
            f"summary = {summary}",
            f"size = {len(archive)}",
            f"code = {code}",
            f"package = {package}",
            f"sha256 = {hashlib.sha256(archive).hexdigest()}",
            f"icon = {icon_rows(files[1][1])}",
        ]
    with open(os.path.join(folder, "index"), "w") as out:
        out.write("\n".join(index) + "\n")


def write_installed():
    folder = os.path.join(SAMPLE, "apps")
    shutil.rmtree(folder, ignore_errors=True)
    for name, title, _, _, icon, _ in APPS:
        if name not in INSTALLED:
            continue
        os.makedirs(os.path.join(folder, name))
        for file, data, mode in app_files(name, title, INSTALLED[name], icon):
            path = os.path.join(folder, name, file)
            with open(path, "wb") as out:
                out.write(data)
            os.chmod(path, mode)


def write_official():
    folder = os.path.join(SAMPLE, "official")
    shutil.rmtree(folder, ignore_errors=True)
    apps = []
    for index, (title, version, code, size, categories, needs, summary) in enumerate(OFFICIAL_APPS):
        package = title.lower().replace(" ", "-")
        date = f"2026-12-{20 - index:02}T09:00:00+00:00"
        apps.append({
            "share_code": code,
            "title": title,
            "summary": summary,
            "description": OFFICIAL_DESCRIPTION,
            "version": version,
            "categories": categories,
            "permissions": {need: True for need in needs},
            "published_at": date,
            "updated_at": date,
            "download": {
                "type": "deb",
                "package": package,
                "url": f"https://example.org/{package}_{version}_arm64.deb",
                "size": size * 1024,
                "sha256": hashlib.sha256(package.encode()).hexdigest(),
            },
        })
    # As a root folder, for QUBIX_LINUX_ROOT.
    os.makedirs(os.path.join(folder, "var", "lib", "dpkg"))
    with open(os.path.join(folder, "registry.json"), "w") as out:
        out.write(json.dumps({"apps": apps}, indent=1) + "\n")
    with open(os.path.join(folder, "var", "lib", "dpkg", "status"), "w") as out:
        for package, version in OFFICIAL_INSTALLED.items():
            out.write(f"Package: {package}\nStatus: install ok installed\nArchitecture: arm64\nVersion: {version}\n\n")


def main():
    write_store()
    write_installed()
    write_official()


if __name__ == "__main__":
    main()
