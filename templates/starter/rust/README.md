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
> screen, the theme and the keys, at `../../../kit`. `build.zig.zon` and `Cargo.toml` hold that
> path. The kit can't be downloaded on its own yet, so a copy of this folder alone doesn't build.
> After moving the folder or the repository, correct the path.

## Try It

```sh
cd ../../..    # the Qubix repository
./qubix run apps/my-app     # build the app and open it from Home in the emulator
./qubix test apps/my-app    # run its tests
```

`./qubix` needs OCaml 5 with dune, Zig and Rust.
[What It Needs](../../../docs/2-making-apps/06-qubix-command.md#what-it-needs) says where to get them.

## Desktop Build

You need [Zig](https://ziglang.org/download/) 0.17, and Rust through [rustup](https://rustup.rs).
Zig runs cargo and links the program. This is tested on macOS and Linux, and not yet on Windows.
In this folder:

```sh
zig build         # the program: zig-out/bin/my_app
zig build test    # cargo test, then a run without a screen
```

The program draws on the screen of the device, so on a computer the emulator opens it. The
emulator needs Rust, and its first build takes a few minutes:

```sh
cd ../../../emulator
cargo run -- ../apps/my-app/zig-out/bin/my_app
```

[Set Up Your Computer](../../../docs/2-making-apps/01-set-up-your-computer.md) has the details for each system.

## CardputerZero Build

Rust needs its target for 64-bit ARM Linux. The first line installs it, once.

```sh
rustup target add aarch64-unknown-linux-gnu
zig build device    # a program for the CardputerZero: zig-out/device/my_app
```

To put the app on Home on the device, switch ADB on there, set its side switch to **Slave** and connect
the right USB-C port. Qubix OS must be there first: installed, or as a test copy from `./qubix push`. Then,
in the Qubix repository:

```sh
./qubix install --device apps/my-app
```

[Install an App](../../../docs/2-making-apps/06-qubix-command.md#install-an-app) shows what it prints and how to take the
app off again.

## Where Things Are

```text
src/lib.rs                opens the first screen
src/screens/counter.rs    the Counter screen: what is shown, what the keys do, and its tests
src/model/count.rs        the count and its rules, without drawing, and its tests
src/*/mod.rs              the list of the files in each folder
app.conf                  the app's name, language and icon, and more about it if you like
icon.txt                  the icon on Home
build.zig, build.zig.zon  the build, and where the kit is
Cargo.toml                the Rust part of the build, and where the kit's Rust binding is
AGENTS.md                 short rules for AI agents that work on this app
```

## Next Steps

- **Make it yours.** Replace the count in `src/model/` and the screen in `src/screens/`, with
  their tests. Keep drawing out of the model, so that its rules can be tested without a screen.
- **Add a second screen.** Put it in `src/screens/` and add a line for it to `src/screens/mod.rs`.
  To open both screens from a menu, register a `qubix::MenuApp` in `src/lib.rs`.
- **Change the icon.** `icon.txt` has 24 lines of 24 characters, where `#` is a pixel and `.` is empty.
- **Save settings.** `qubix::config_path` gives the path of a file such as `my-app.conf` in the
  folder where Qubix apps keep their settings.

[Making Apps](../../../docs/2-making-apps/README.md) explains these steps, and
[How an App Works](../../../docs/2-making-apps/07-how-an-app-works.md#apps-from-a-template) says what the kit does.

## Licence

None is chosen yet: that is up to you, the author. Until then others may not reuse the code. Add a
`LICENSE` file and name the licence here. The kit in the program is under
[Apache-2.0](../../../LICENSE).
