# The catalogue

72 small demos of what the kit can do, each in a file of its own to copy from. The catalogue is the
quickest way to find the part you need. (The catalogue of the Store is something else: its list of
apps.)

## Open it

- **In a browser, without building anything:** the [UI kit catalogue](../catalogue.html). On GitHub,
  take **Download raw file** and open the file.
- **As an app of your own,** in your language:

  ```sh
  ./qubix new zig my-catalogue --catalogue    # or cpp, rust, ocaml
  ./qubix run my-catalogue
  ```

| Key | What it does |
| --- | --- |
| F, X, Z, C | move through the categories and lists |
| Enter | opens a list, then a demo |
| Space | searches all demos, also for a name from the kit, such as `ListState` |
| Fn+H | explains the demo, and names its source file. Z and C choose its state there, such as Disabled |
| Esc | goes back |

## Copy from a demo

The demos are in `src/demos/`, one file each, with the same name in every language. Only `list` is
`list_screen.ml` in OCaml, because `list.ml` would hide OCaml's `List`. Read them here:
[Zig](../../templates/zig/src/demos), [C++](../../templates/cpp/src/demos),
[Rust](../../templates/rust/src/demos) and [OCaml](../../templates/ocaml/src/demos).

The guide says what a demo is:

| Kind | What to do with it |
| --- | --- |
| kit component | the kit draws it. Use it as the demo does |
| kit helper | the kit does the work, such as reading keys |
| recipe | the demo builds it from simpler parts. Copy the file |
| simulation | the effect is pretend. It shows only how it would look |

The demos use the [older form of a view](how-an-app-works.md#the-older-form-of-a-view).

## Change it

| File | What it does |
| --- | --- |
| `src/main` | starts the catalogue |
| `src/catalogue` | categories, lists, search and the guide |
| `src/demos` | the index: one line for each demo |
| `src/demos/<name>` | one demo |
| `src/demo` | what a demo gives the catalogue |
| `src/control` | what the demos of components share: states, the result line, hints |
| `src/ui` | keys that move, and the turning of pages |

**A demo** has its own state and three things: a description, `handleKey` and `view`. In Zig,
`Demo.of` makes one from a struct with a `view`. The description has the name, the kind, the search
terms and the text of the guide. An animated demo adds `tickInterval` and `tick`. They run only
while the demo is open and its guide is closed.

**A demo of a component** uses `Control` from `control.zig`: its states along the top, the result of
the last key and the hints. The demo describes only the component. `stateChanged` sets what a state
starts with. When a layer covers the top, as in Notification, `viewStatesBelow` puts the states at
the bottom.

**To remove a demo,** delete its file and its line in `src/demos.zig`. In C++ the build finds the
files in `src/demos` by itself, and the index declares and lists each demo.

The tests check that every guide fits on the screen and that each file has the name of its demo.
`./qubix compare` checks that the catalogues of all four languages
[draw the same](commands.md#compare-apps).
[Catalogue entries](../develop/system/templates.md#catalogue-entries) has the reasons.

Next: [Component reference](components.md). Back to [Make apps](README.md)
