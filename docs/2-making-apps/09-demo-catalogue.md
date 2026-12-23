# The Demo Catalogue

The catalogue has 72 small demos of what the kit can do, each in a file of its own to copy from. It is
the quickest way to find the part you need. (The catalogue of the Store is something else: its list of
apps.)

## Open It

- **In a browser, without building anything:** open the [UI kit catalogue](../catalogue.html). On GitHub,
  take **Download raw file** and open the file. While the frame of the screen is orange, your keys go to it. Shift+Tab leaves it for
  the buttons above, Shift+F6 for the search below, and a click or Tab goes back.
- **As an app of your own:** make it in your language, and run it:

  ```sh
  ./qubix new zig my-catalogue --catalogue    # or cpp, rust, ocaml
  ./qubix run my-catalogue
  ```

| Key | What It Does |
| --- | --- |
| F, X, Z, C | They move through the categories and lists. |
| Enter | It opens a list, then a demo. |
| Space | It searches all demos, also for a name from the kit, such as `ListState`. |
| Fn+H | It explains the demo, and names its source file. Z and C choose its state there, such as Disabled. |
| Esc | It goes back. |

## Copy from a Demo

The demos are in `src/demos/`, one file each, with the same name in every language. Only `list` is
`list_screen.ml` in OCaml, because `list.ml` would hide OCaml's `List`. Read them here:
[Zig](../../templates/zig/src/demos), [C++](../../templates/cpp/src/demos),
[Rust](../../templates/rust/src/demos) and [OCaml](../../templates/ocaml/src/demos).

The guide says what a demo is:

| Kind | What to Do with It |
| --- | --- |
| Kit Component | The kit draws it. Use it as the demo does. |
| Kit Helper | The kit does the work, such as reading keys. |
| Recipe | The demo builds it from simpler parts. Copy the file. |
| Simulation | The effect is pretend. It shows only how it would look. |

The demos use the [older form of a view](07-how-an-app-works.md#the-older-form-of-a-view).

## Change It

| File | What It Does |
| --- | --- |
| `src/main` | It starts the catalogue. |
| `src/catalogue` | It has the categories, the lists, the search and the guide. |
| `src/demos` | It is the index, with one line for each demo. |
| `src/demos/<name>` | It is one demo. |
| `src/demo` | It says what a demo gives the catalogue. |
| `src/control` | It has what the demos of components share: states, the result line and hints. |
| `src/ui` | It has the keys that move, and the turning of pages. |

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
[draw the same](06-qubix-command.md#compare-apps).
[Catalogue Entries](../3-changing-qubix-os/3-system/17-app-templates.md#catalogue-entries) has the reasons.

**Next:** [Component Reference](10-component-reference.md) · **Back:** [Making Apps](README.md)
