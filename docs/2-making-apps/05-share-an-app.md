# Share an App

This page shows how to check your app, pack it, and give it to others.

## How Others Get It

**Share the source.** Others put your folder on their computer and run `./qubix install` with it.
They need this repository too, because an app is built with the kit in it.

Qubix's own catalogue in the [Store](../3-changing-qubix-os/4-apps/16-store.md#what-it-does-now) will take only apps
that pass `./qubix check`. **It has no server yet**, so nobody can send an app there today.

## Check an App Before You Share It

```console
$ ./qubix check my-app
Correct  app.conf needs the lines version = 1.0.0 | summary = What the app does, in a sentence. | author = Ada | licence = Apache-2.0, with your own text.
Correct  The icon is still the one of the example. Draw your own in icon.txt.
Correct  README.md still describes the example. Say what your app does, its keys and what it needs.
Correct  There is no LICENSE file. Without one nobody may share or change the app.
OK       No key, address or home folder is in the files.

It isn't ready. There are 4 things to correct. The tests and the build come after that.
```

This is what a new app gets. `check` changes nothing in your files. Each line starts with one of
these words:

| Word | What It Means |
| --- | --- |
| `OK` | This is fine. |
| `Correct` | The app can't go into the Store like this. |
| `Look` | Something may be private, such as an e-mail address, an address of your network or your home folder. Decide yourself. It doesn't stop the check. |

1. Correct what it names, and run it again.
2. When nothing is left, it runs the tests, builds the app for the device and packs it.
3. At the end it lists what only you can judge.

**The lines of `app.conf`** have limits: `title`, the name on Home and in the Store, has up to 32 bytes,
`summary` 160 and `version` 24. A version starts with a digit, such as `1.0.0`. Without a `title`,
`my-app` is shown as `My App`, and `gps-notes` as `GPS Notes`. Title and summary are plain text in UTF-8, in any language, without tabs and other control characters.

**The icon** has rows of exactly 24 marks. A space counts as a mark too, so put none before or after a row.

**The licence** has to be in a file with the name `LICENSE`. A file such as `COPYING` or `LICENSE.md` doesn't count, as the package takes the text from `LICENSE`.

## What Only You Can See

- Every key has a hint or shows on Fn+H, and Esc goes back from every screen.
- It reads well in both themes. Change the theme in the side panel of the emulator.
- Long names, an empty list and missing hardware show something sensible.
- A question comes before anything is deleted or sent.
- It keeps its files [where the kit says](04-files-hardware-and-tests.md#save-settings-and-files), and starts without
  them.
- You tried it on the device, or the README says that you didn't.
- `LICENSE` names the code, fonts and pictures of others that you added, with their licences. This includes the libraries of an app in Rust.

## Try the Package

`check` puts the package into `zig-out/store` in the folder of the app. It is a small store with
this one app: `index` has what the Store shows, and `packages` the app itself. The Store takes
packages of up to 16 MB.

The package has `app.conf`, `icon.txt`, the program as `app`, and `LICENSES.txt`. This last file starts with your `LICENSE`. The licences of
what every app holds follow, because their authors ask for it: the kit, its fonts, the Pinyin dictionary, and the libraries of your language.

Look at it as others would see it:

```sh
cd emulator
QUBIX_STORE=../apps/my-app/zig-out/store cargo run
```

Open the Store and press Tab for `Store / Qubix`. You can install the app there, but it doesn't
start on a computer: the program in the package is for the device.

- **For an update,** give the app a higher `version`.
- **For a store of your own,** copy the block of the app from `index` into the `index` of that
  store, and the package beside it.
- **The share code,** `code` in `index`, is what people type in the Store to find the app. `check`
  makes it from the first eight letters and digits of the name. If two apps have the same one,
  change it in `index`.
- **OCaml apps** can't be packed yet, because they have no build for the device.

**Next:** [The ./qubix Command](06-qubix-command.md) · **Back:** [Making Apps](README.md)
