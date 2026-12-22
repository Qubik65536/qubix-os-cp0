# my-app

This app counts up and down. *This is the example that a new app starts with. Say here what yours does.*

| Key | What It Does |
| --- | --- |
| Z and C, or Left and Right | They take one away and add one. Hold a key to repeat. |
| Enter | It asks whether to reset the count. Enter again keeps it. C and then Enter sets it to 0. |
| Esc | It closes the question, or ends the app. |
| Fn+H | It shows the keys of the screen. |

> [!NOTE]
> **This folder needs the Qubix repository.** The app is built with its kit, the library for the
> screen, the theme and the keys, at `../../../kit`. `build.zig.zon`, `qubix/dune` and `test/dune`
> hold that path. The kit can't be downloaded on its own yet, so a copy of this folder alone
> doesn't build. After moving the folder or the repository, correct the path.

## Try It

```sh
cd ../../..    # the Qubix repository
./qubix run apps/my-app     # build the app and open it from Home in the emulator
./qubix test apps/my-app    # run its tests
```

`./qubix` needs OCaml 5 with dune, Zig and Rust.
[What It Needs](../../../docs/2-making-apps/06-qubix-command.md#what-it-needs) says where to get them.

## Desktop Build

You need [Zig](https://ziglang.org/download/) 0.17, and [OCaml](https://ocaml.org/install) 5 with
dune. Zig runs dune and links the program. This is tested on macOS and on Linux, there in a
Debian container, but not on Windows yet. In this folder:

```sh
zig build         # the program: zig-out/bin/my_app
zig build test    # dune test, then a run without a screen
```

The program draws on the screen of the device, so on a computer the emulator opens it. The
emulator needs Rust, and its first build takes a few minutes:

```sh
cd ../../../emulator
cargo run -- ../apps/my-app/zig-out/bin/my_app
```

[Set Up Your Computer](../../../docs/2-making-apps/01-set-up-your-computer.md) has the details for each system.

## CardputerZero Build

There is none yet. It needs an OCaml compiler that runs here and makes programs for 64-bit ARM
Linux. Until then the app runs in the emulator only.

## Where Things Are

```text
src/app.ml                opens the first screen
src/screens/counter.ml    the Counter screen: what is shown, and what the keys do
src/model/count.ml        the count and its rules, without drawing
test/                     the tests: test_count.ml and test_counter.ml
qubix/dune                takes the OCaml binding from the kit
app.conf                  the app's name, language and icon, and more about it if you like
icon.txt                  the icon on Home
build.zig, build.zig.zon  the build, and where the kit is
AGENTS.md                 short rules for AI agents that work on this app
```

## Next Steps

- **Make it yours.** Replace the count in `src/model/` and the screen in `src/screens/`, with
  their tests. Keep drawing out of the model, so that its rules can be tested without a screen.
- **Add a second screen.** Put it in `src/screens/`, where dune finds it. Add its test to
  `test/dune`. To open both screens from a menu, mount a `Menu_app` in `src/app.ml`.
- **Change the icon.** `icon.txt` has 24 lines of 24 characters, where `#` is a pixel and `.` is empty.
- **Save settings.** `Qubix.config_path` gives the path of a file such as `my-app.conf` in the
  folder where Qubix apps keep their settings.

[Making Apps](../../../docs/2-making-apps/README.md) explains these steps, and
[How an App Works](../../../docs/2-making-apps/07-how-an-app-works.md#apps-from-a-template) says what the kit does.

## Licence

None is chosen yet: that is up to you, the author. Until then others may not reuse the code. Add a
`LICENSE` file and name the licence here. The kit in the program is under
[Apache-2.0](../../../LICENSE).
