# Share an app

## Before you share an app

`./qubix check my-app` looks at what a program can see: the lines of `app.conf`, the icon, the README and the
licence, whether something private is in the files, the tests and the build for the device. It says what to correct, and
[packs the app](#check-an-app-before-you-share-it) for the Store. The rest is for you to look at:

- Every key has a hint or shows on Fn+H, and Esc goes back from every screen.
- It reads well in both themes. Change the theme in the side panel.
- Long names, an empty list and missing hardware show something sensible.
- A question comes before anything is deleted or sent.
- It keeps its files where the kit says, and starts without them.
- You tried it on the device, or the README says that you didn't.
- The code, fonts and pictures of others are there with their licence.

**How others get it.** Share the source, and they run `./qubix install` with the folder. An app is
built with the kit in this repository, so they need this repository too. Qubix's own shelf in the
[Store](../develop/apps/store.md#design) takes only apps that pass `./qubix check`. It has no server yet.

## Check an app before you share it

```console
$ ./qubix check my-app
correct  app.conf needs these lines, with your own text: version = 1.0.0 | summary = What the app does, in a sentence. | author = Ada | licence = Apache-2.0
correct  the icon is still the one of the example. Draw your own in icon.txt.
correct  README.md still describes the example. Say what your app does, its keys and what it needs.
correct  there is no LICENSE file. Without one nobody may share or change the app.
ok       no key, address or home folder is in the files

Not ready: 4 to correct. The tests and the build come after that.
```

`check` changes nothing in your files. Each line says what it found:

| Word | What it means |
| --- | --- |
| `ok` | this is fine |
| `correct` | the app can't go into the Store like this |
| `look` | something may be private, such as an e-mail address, an address of your network or your home folder. Decide yourself. It doesn't stop the check |

When nothing is left to correct, it runs the app's tests, builds the app for the device and packs it. Then it
lists what only a person can judge, such as whether the app reads well in both themes.

**The package** is in the app's folder, in `zig-out/store`: a small store with this one app. `index` has what the
Store shows, and `packages` the app itself. Try it as the Store would show it:

```sh
cd emulator
QUBIX_STORE=../apps/my-app/zig-out/store cargo run
```

Open the Store and press Tab for `store / qubix`. Installing it there works, but the program in it is for the
device and doesn't start on a computer.

- **More lines for app.conf:** `title` is the name that the Store shows. Without it, `my-app` is `My App`.
- **An update** needs a higher `version`.
- **OCaml apps** can't be packed yet, because they have no build for the device.
- **There is no Qubix server yet**, so the package stays with you. To add the app to a store of your own, copy its block
  from `index` into that store's `index`, and the package beside it.
- **`code`** is the share code that people type in the Store to find the app. `check` makes it from the first eight letters of
  the name. If two apps have the same one, change it in `index`.
