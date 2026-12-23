# Collects the licences of everything in the emulator's download into one text, for the release workflow. It fails when
# the text of a library is missing. Python, because the machines that build the downloads have it, and OCaml is missing there.
import json
import pathlib
import subprocess
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
TEXTS = ROOT / "packaging" / "licences"
# Who needs a part of parts.txt: the download has the system, the Christmas tree in Rust, and the emulator.
NEEDS = {"kit", "rust", "christmas-tree", "emulator"}
NAMES = ("LICENSE", "LICENCE", "COPYING", "COPYRIGHT", "NOTICE", "UNLICENSE")
# Some libraries are published without the text of their licence. A person looked these up where their source is: the
# repository, the licence that was chosen, and the file in packaging/licences. A new version with another licence fails.
LOOKED_UP = {
    "https://github.com/AccessKit/accesskit": ("MIT", "accesskit.txt"),
    "https://github.com/madsmtm/objc2": ("MIT", "objc2.txt"),
    "https://github.com/longbridge/gpui-kit": ("Apache-2.0", "gpui-kit.txt"),
    "https://github.com/harfbuzz/harfrust": ("MIT", "harfrust.txt"),
    "https://github.com/nical/lyon": ("MIT", "lyon.txt"),
    "https://github.com/reem/rust-mac.git": ("Apache-2.0", "rust-mac.txt"),
    "https://github.com/servo/pathfinder": ("MIT", "pathfinder.txt"),
    "https://github.com/aclysma/profiling": ("MIT", "profiling.txt"),
    "https://github.com/longbridge/rust-i18n": ("MIT", "rust-i18n.txt"),
    "https://gitlab.redox-os.org/redox-os/seahash": ("MIT", "seahash.txt"),
    "https://github.com/gfx-rs/rspirv": ("Apache-2.0", "rspirv.txt"),
    "https://github.com/nical/rust_debug": ("MIT", "rust_debug.txt"),
    "https://github.com/DioxusLabs/taffy": ("MIT", "taffy.txt"),
    "https://github.com/Riey/xim-rs": ("MIT", "xim-rs.txt"),
}


def read(path):
    return path.read_text(encoding="utf-8", errors="replace").strip()


def run(*command):
    return subprocess.run(command, cwd=ROOT / "emulator", check=True, stdout=subprocess.PIPE, encoding="utf-8").stdout


def own_parts():
    """The parts of parts.txt that are in the download, each with its text."""
    parts = []
    for line in read(TEXTS / "parts.txt").splitlines():
        if not line.startswith("#"):
            needed_by, title, path = (part.strip() for part in line.split("|"))
            if NEEDS & set(needed_by.split()):
                parts.append(f"=== {title} ===\n\n{read(ROOT / path)}")
    return parts


def host():
    return next(line.split()[1] for line in run("rustc", "-vV").splitlines() if line.startswith("host:"))


def rust_libraries(target):
    """The libraries that are linked into the emulator for this kind of computer. Those that only run during the build,
    and those of the tests, aren't in the download."""
    known = json.loads(run("cargo", "metadata", "--format-version", "1", "--locked", "--filter-platform", target))["packages"]
    tree = run("cargo", "tree", "--locked", "--edges", "normal,no-proc-macro", "--target", target, "--prefix", "none", "--format", "{p}")
    linked = {tuple(line.split()[:2]) for line in tree.splitlines() if line}
    return [package for package in known if package["source"] and (package["name"], "v" + package["version"]) in linked]


def texts_of(package):
    """The texts of a library's licence: its own files, or else the one that was looked up. Empty when there is none."""
    folder = pathlib.Path(package["manifest_path"]).parent
    files = {path for path in folder.iterdir() if path.is_file() and path.name.upper().startswith(NAMES)}
    if package.get("license_file"):
        files.add(folder / package["license_file"])
    texts = [text for text in map(read, sorted(files)) if text]
    if texts:
        return texts
    licence, name = LOOKED_UP.get(package["repository"], (None, None))
    words = (package["license"] or "").replace("/", " ").replace("(", " ").replace(")", " ").split()
    return [read(TEXTS / name)] if licence in words else []


def library_parts(packages):
    # Many libraries share a text, so each text comes once, below the names of all that have it.
    shared, missing = {}, []
    for package in packages:
        title = f"{package['name']} {package['version']}, {package['license'] or 'see its text'}, {package['repository'] or 'crates.io'}"
        texts = texts_of(package)
        if not texts:
            missing.append(title)
        for text in texts:
            shared.setdefault(text, []).append(title)
    if missing:
        sys.exit(
            "These libraries are in the emulator, but the text of their licence is missing:\n  "
            + "\n  ".join(sorted(missing))
            + "\nLook it up in their repository, put it into packaging/licences and add it to LOOKED_UP in scripts/licences.py."
        )
    return ["=== Rust Libraries ===\n\n" + "\n".join(sorted(set(titles))) + "\n\n" + text for text, titles in shared.items()]


def collect(target):
    return "\n\n\n".join(own_parts() + library_parts(rust_libraries(target))) + "\n"


if __name__ == "__main__":
    pathlib.Path(sys.argv[1]).write_text(collect(sys.argv[2] if len(sys.argv) > 2 else host()), encoding="utf-8")
