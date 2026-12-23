# Tests of licences.py, for every system that the emulator's download is for. It needs cargo and its libraries.
import pathlib
import tempfile
import unittest

import licences

TARGETS = ["aarch64-apple-darwin", "x86_64-unknown-linux-gnu", "x86_64-pc-windows-msvc"]


class Licences(unittest.TestCase):
    def library(self, folder, **values):
        given = {"name": "pet", "version": "1.0.0", "license": "MIT", "repository": "https://example.org/pet", "license_file": None}
        return {**given, "manifest_path": str(pathlib.Path(folder) / "Cargo.toml"), **values}

    def test_a_missing_text_fails_with_the_name(self):
        with tempfile.TemporaryDirectory() as folder:
            with self.assertRaises(SystemExit) as failure:
                licences.library_parts([self.library(folder)])
            self.assertIn("pet 1.0.0, MIT, https://example.org/pet", str(failure.exception))
            # An empty file is no text either.
            pathlib.Path(folder, "LICENSE").write_text("\n")
            self.assertEqual(licences.texts_of(self.library(folder)), [])
            pathlib.Path(folder, "LICENSE-MIT").write_text("Copyright Ada\n")
            self.assertEqual(licences.texts_of(self.library(folder)), ["Copyright Ada"])

    def test_a_looked_up_text_counts_only_for_its_licence(self):
        with tempfile.TemporaryDirectory() as folder:
            taffy = "https://github.com/DioxusLabs/taffy"
            self.assertIn("Visly", licences.texts_of(self.library(folder, repository=taffy))[0])
            self.assertEqual(licences.texts_of(self.library(folder, repository=taffy, license="GPL-3.0")), [])

    def test_every_library_of_every_system_has_a_text(self):
        used = set()
        for target in TARGETS:
            packages = licences.rust_libraries(target)
            names = {package["name"] for package in packages}
            self.assertIn("gpui", names)
            self.assertEqual("objc2" in names, "apple" in target)
            text = "\n\n".join(licences.library_parts(packages))
            for package in packages:
                self.assertIn(f"{package['name']} {package['version']}, ", text)
            used |= {package["repository"] for package in packages}
        # What no library needs any more should go.
        self.assertEqual(set(licences.LOOKED_UP) - used, set())

    def test_the_parts_of_the_download(self):
        text = "\n".join(licences.own_parts())
        for words in ["Monaspace", "Fusion Pixel Font", "The Android Open Source Project", "Montserrat", "Zig contributors", "The Rust Project"]:
            self.assertIn(words, text)


if __name__ == "__main__":
    unittest.main()
