# Rules for AI Agents

my-app is an app for Qubix OS on the M5Stack CardputerZero, in C++. It uses the kit of the Qubix
repository, at `../../..`. [README.md](README.md) says what the app does and how to build it.

## Where Code Goes

- `src/screens/` has what is shown, and what the keys do. Each screen has a pair of files.
- `src/model/` has the app's data and rules. It has no drawing, no keys and no `qubix.hpp`.
- `src/main.cpp` only opens the first screen.
- `test/` has tests for each model and each screen. `test/main.cpp` calls them.
- `build.zig` lists the C++ files. Add each new one there.

## Check Each Change

```sh
zig fmt --check build.zig
zig build test    # or, in the Qubix repository: ./qubix test apps/my-app
```

## Rules

- The screen has 320 x 170 pixels and the device only a keyboard. Keep texts short, and check that
  they fit.
- Use the colour roles of the theme, such as `qubix::Role::muted`. Never use a literal colour.
- Take keys through `qubix::Bindings`, as Counter does. It skips releases, and repeats of a held
  key except where a binding asks for them. The same bindings make the hints, so both stay true.
- When a key changes, change the table in README.md too.
- Never commit passwords, keys, tokens or private addresses.

## Guides

- [Making Apps](../../../docs/2-making-apps/README.md) has the steps from this folder to a finished app.
- [How an App Works](../../../docs/2-making-apps/07-how-an-app-works.md) explains the kit, its components and the app interface.
- [Demos](../../../templates/cpp/src/demos) has one small file for each component of the kit.
