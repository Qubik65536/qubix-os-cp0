# Your first app

This guide takes you from nothing to an app of your own on a CardputerZero. You should be able to
program a little, in Zig, C++, Rust or OCaml. You don't have to know Qubix OS, and you need no
device to start: the emulator shows the same screen and the same keys.

## Which way to choose

There are two ways to write an app with a screen for the CardputerZero, and Qubix OS opens both:

| | A Qubix app | An app with the [official template](https://github.com/CardputerZero/Template) |
| --- | --- | --- |
| Languages | Zig, C++, Rust, OCaml (emulator only so far) | C++ |
| The screen is made with | the kit of Qubix: lists, forms, dialogs, charts, in the theme of the user | [LVGL](https://lvgl.io), a widely used library for small screens, with a look of your own |
| Try it on a computer | the emulator, with all keys, or without a window in a test | a window of its own |
| Runs in the stock launcher | not made for it | yes |
| In Qubix OS | everything below | opens and closes, but [misses some things](official-template.md) |

Take the official template when your app should run in the stock launcher too, or when you know
LVGL. Take a Qubix app when it should feel like a part of Qubix OS. A program without a screen of
its own, such as a Python script, needs neither: run it in Terminal or in the Python app.

## Your first app

Install Zig, Rust and OCaml, and [get the source](set-up.md#get-the-source).
[Building](set-up.md#what-you-need) has the commands. Then, in the folder of the repository:

```sh
./qubix new zig my-app     # or cpp, rust, ocaml
./qubix run my-app
```

`new` makes a small app in `apps/my-app`: Counter. `run` builds it, puts it on Home and opens it in
the emulator. The first time this takes some minutes. Z and C change the number, Enter asks to reset
it, and Esc goes back to Home. **Fn+H** shows all keys: in the emulator, click **fn** on the device and then press H.

**Change one thing.** Open `src/screens/counter.zig` in your editor. In `view`, change the text
`"count"` to `"cups of tea"`, save, and run `./qubix run my-app` again. The label is new. In the other languages the file is
`counter.cpp`, `counter.rs` or `counter.ml`.

**Test it.** An app comes with tests:

```console
$ ./qubix test my-app
All tests passed.
```

Now change a rule. In `src/model/count.zig`, `more` adds 1 to the count and `less` takes 1 away: make both 5.
`./qubix test my-app` fails and names three tests, in the model and in the screen: `expected 8, found 12`. Write 12 in
place of 8 there, and all pass again. The model is `count.hpp`, `count.rs` or `count.ml` in the other languages.

**Put it on the device.** Switch ADB on in the Settings of the device, set the side switch to **Slave** and connect the right
USB-C port. `adb devices` then lists the device.

```sh
./qubix push                      # only if Qubix OS isn't installed there: sends a test copy
./qubix install --device my-app   # sends the app; again after each change
```

Home shows a new app when you open any other app and leave it. If you use a
[test copy](commands.md#which-command-do-i-need), `./qubix stop` ends it and brings the stock launcher back. With
[Qubix OS installed](../use/install.md) you need none. Apps in OCaml have no build for the device yet.
[The ./qubix command](commands.md) shows each command with its output.

## Where things are

| In `apps/my-app` | What it is |
| --- | --- |
| `README.md` | what the app is, its keys and how to build it. Change it with the app |
| `AGENTS.md` | short rules for AI agents that work on the app. Delete it if you use none |
| `app.conf` | the name, the language and the icon. The Store also needs a `version`, a `summary`, an `author` and a `licence` |
| `icon.txt` | the icon |
| `build.zig`, `build.zig.zon` | how to build it, and where the kit is |
| `src/main.zig` | opens the first screen. It is `main.cpp` in C++, `lib.rs` in Rust and `app.ml` in OCaml |
| `src/screens/` | one file for each screen, such as `counter.zig`: what it shows, and what the keys do |
| `src/model/` | the data of the app and its rules, without drawing, such as `count.zig` |
| `test/` | the tests in C++ and OCaml. In Zig and Rust they are in the files of `src/` |

Apps in Rust and OCaml also have the files of cargo and dune. **Why a model apart from the screen?**
You can test a rule without pressing keys, and two screens can share it.

A name has up to 32 lowercase letters, digits and hyphens, starts with a letter and doesn't end with a hyphen. With a path,
such as `./qubix new rust ~/code/my-app`, the app goes there. It still takes the kit from this
repository, so don't move either of them.
