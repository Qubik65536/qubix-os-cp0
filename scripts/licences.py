# Collects the licences of everything in the emulator's download into one text, for the release workflow.
# Python, because the machines that build the downloads have it, and OCaml is missing there.
import json
import pathlib
import subprocess
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
# The program's own licence, and those of the fonts, words and icons inside it.
OWN = [
    "LICENSE",
    "kit/assets/fonts/LICENSE.txt",
    "kit/assets/fonts/LICENSE-fusion-pixel.txt",
    "kit/assets/pinyin/LICENSE.txt",
    "emulator/assets/fonts/LICENSE.txt",
    "emulator/assets/LICENSE-labels.txt",
    "apps/christmas-tree/LICENSE",
]
NAMES = ("LICENSE", "LICENCE", "COPYING", "COPYRIGHT", "NOTICE", "UNLICENSE")


def read(path):
    return path.read_text(encoding="utf-8", errors="replace").strip()


def rust_libraries():
    """The libraries of the emulator on this system, as cargo knows them."""
    version = subprocess.run(["rustc", "-vV"], cwd=ROOT / "emulator", check=True, capture_output=True, encoding="utf-8").stdout
    host = next(line.split()[1] for line in version.splitlines() if line.startswith("host:"))
    command = ["cargo", "metadata", "--format-version", "1", "--locked", "--filter-platform", host]
    text = subprocess.run(command, cwd=ROOT / "emulator", check=True, stdout=subprocess.PIPE, encoding="utf-8").stdout
    return [package for package in json.loads(text)["packages"] if package["source"]]


def collect():
    parts = [f"=== {path} ===\n\n{read(ROOT / path)}" for path in OWN]
    # Many libraries share a text, so each text comes once, below the names of all that have it.
    shared = {}
    for package in rust_libraries():
        title = f"{package['name']} {package['version']}, {package['license'] or 'see its text'}, {package['repository'] or 'crates.io'}"
        folder = pathlib.Path(package["manifest_path"]).parent
        files = sorted(path for path in folder.iterdir() if path.is_file() and path.name.upper().startswith(NAMES))
        for text in [read(path) for path in files] or ["The library comes without a text of its licence."]:
            shared.setdefault(text, []).append(title)
    parts += ["=== Rust Libraries ===\n\n" + "\n".join(sorted(set(titles))) + "\n\n" + text for text, titles in shared.items()]
    return "\n\n\n".join(parts) + "\n"


if __name__ == "__main__":
    pathlib.Path(sys.argv[1]).write_text(collect(), encoding="utf-8")
