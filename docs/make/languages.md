# C++, Rust and OCaml

## The same in C++, Rust and OCaml

The kit has the same parts in each language, with names in the style of that language, such as
`handle_key`. In OCaml, `update` takes a key and gives the next state.

| To see | Look at |
| --- | --- |
| state, keys, a view and a question | the Counter app of `./qubix new` in your language |
| text input, a list, a form, a timer | the demos `text_entry`, `list`, `form` and `stopwatch` |
| colours, dialogs, the device status | the demos `palette`, `dialog` and `device_status` |

The demos are in [templates/cpp/src/demos](../../templates/cpp/src/demos),
[templates/rust/src/demos](../../templates/rust/src/demos),
[templates/ocaml/src/demos](../../templates/ocaml/src/demos) and
[templates/zig/src/demos](../../templates/zig/src/demos). Each has the same name in every language,
except `list`, which is `list_screen.ml` in OCaml.
[Apps in C++, Rust and OCaml](#apps-in-c-rust-and-ocaml) compares the names and shows
code of each. In C++, add a new source file to the lists at the top of `build.zig`. In Rust, name it
in the `mod.rs` beside it.

## Apps in C++, Rust and OCaml

The kit stays the main program. [c_app.zig](../../kit/c_app.zig) runs the event loop and
calls six functions that the app provides: `qubix_app_start`, `_handle_key`,
`_render`, `_tick_interval`, `_tick` and `_focused`. A key or a tick that returns true ends
the app, and `_focused` says when the app leaves the front and comes back, as `focused` does for
a Zig app. While it renders, the app draws with the
`qubix_` functions of [qubix.h](../../kit/include/qubix.h): shapes, text, icons and the
launcher's widgets, and also blending, built-in and parsed themes and dates.

The Ui is there too. An element is a number that holds until the frame ends;
`qubix_ui_row`, `qubix_ui_text` and the components make one, the `qubix_element_`
functions style and nest it and return it, and `qubix_ui_add` puts it on the screen. Text
is copied, so a string of the app may change once the call returns. An app that calls
`qubix_use_view` in `qubix_app_start` gets its view called for each frame, as a Zig app
with `view` does; within `render`, `qubix_ui_begin` and `qubix_ui_end` open and close a
frame of the Ui over what is drawn. The view gets the frame's context: its theme, device
status, render scale and frame size. `qubix_ui_status` keeps all of a status that a view
changes. A list may be longer than the kit holds: `qubix_ui_list_window` takes only the
rows in view and the number of all of them, and `qubix_ui_list_window_with` also takes each
row's value colour and bitmap, as Zig's `ListItem` has them. Its options make the rows
compact or dense. `qubix_list_key`, `qubix_list_clamp`, `qubix_list_move_by` and `qubix_tabs_key` are the states
of lists and tabs. `qubix_tabs_key_with` also takes whether the tabs are pages and whether a text
field has the letters. The bindings keep both in their state of tabs, as Zig does. `qubix_element_selectable` and `_selectable_tile` give a box the
selected look, `qubix_ui_selected_role` the role of a part inside it, and
`qubix_ui_chart_with` takes a chart's options with a threshold, a gap, a colour for unlit bars and
guide lines; `QUBIX_CHART_MISSING` is a missing sample. `qubix_ui_help` adds keys to the help
that Fn+H opens, `qubix_ui_own_help` keeps Fn+H for the screen and `qubix_help_open` opens the
help with another key. The bindings call them `help`, `own_help` and `open_help`.

A `qubix_key` has the fields of a Zig key: `named` or `character`, `down`, and `ctrl`,
`alt`, `shift`, `function`, `repeat` and `sym`. A field added at the end does not keep an older
app working: the key is passed by value, and a larger struct can be passed another way, as
on Windows x64, where a key of 8 bytes goes in a register and one of 12 bytes by reference.
So an app, its language binding and the kit it runs with must come from the same kit and
be built together. `qubix_local_time` gives the date and time of a moment in
the device's time zone, `qubix_config_path` and `qubix_state_path` where an app keeps a
file, `qubix_clipboard_write` and `_read` the [clipboard](how-an-app-works.md), which the bindings
call `write_clipboard` and `read_clipboard`, and `qubix_spi_open`, `_transfer` and `_close` an SPI device by number.
`qubix_example_name` gives the tour example the app was opened for, or `NULL`, and
`qubix_example_done` reports it done; the templates wrap them as `example_name` and
`example_done`. These are
there because the languages lack them or reach them only through a library: Rust's standard
library has no local time, and Rust and OCaml can't make spidev's ioctl calls without one.
One tested place serves all three. They take buffers from the app and keep nothing on the
heap.

The header names the kit's limits, such as `QUBIX_MAX_ELEMENTS`, and its measures: the
screen, the content area between the bars, and the heights of rows, compact controls, dense
rows and text fields, the gap between the parts of a screen, such as `QUBIX_ROW_HEIGHT`, and
the cells of a title, `QUBIX_TITLE_ROOM`.
`qubix_line_height` gives the line box of a font and `qubix_rect_contains` whether a point
is in a rectangle. Kit tests check that the header lists every key, icon, value, limit and
measure of the Ui with the number the kit gives it, that it declares every exported function
and no other, and that a screen built through the C functions has the pixels of the same
screen built in Zig.

The bindings ship with the kit, in [kit/bindings](../../kit/bindings): an app takes each from the
kit that its `build.zig.zon` names and keeps no copy. Each wraps the C interface in the style of
its language, and copies no number of the kit:

- **C++** ([qubix.hpp](../../kit/bindings/cpp/qubix.hpp)), through the kit's include path: a
  `qubix::Ui` is one frame, which ends when it goes out of scope. Elements are values whose
  methods return the element, so calls chain, and options are structs with designated
  initializers, such as `{.scroll_bar = true}`. The measures are constants made from the
  header's.
- **Rust** (the `qubix` crate in [kit/bindings/rust](../../kit/bindings/rust)), a path
  dependency in the app's `Cargo.toml`: `Ui::frame` builds a frame with a closure. Options
  are structs that end in `..Default::default()`. Its build script reads the header's numbers,
  so the constants come from there. `zig build` passes the kit that `build.zig.zon` names in
  `QUBIX_KIT`, and the build stops when `Cargo.toml` takes the crate from another kit. The
  tests take the kit's stand-ins with the crate's `stand-ins` feature.
- **OCaml** ([qubix.ml](../../kit/bindings/ocaml/qubix.ml)), the `qubix` library: builders take
  the element last, so they chain with `|>`, and options are optional arguments, such as
  `~scroll_bar:true`. dune copies the module from the kit into `_build`, as the app's
  `qubix/dune` says, and Zig compiles the C stubs in
  [qubix_stubs.c](../../kit/bindings/ocaml/qubix_stubs.c), which give the measures.

Above the C interface each binding has what a Zig app has in the kit: the action a key asks
for (stay, back or quit; Zig calls stay `.none`), key bindings whose hints follow a remap, the
screen a view returns, sliders, steppers, switches, checkboxes and choices that take their own
keys, a form that keeps the focus and names the field that changed, a question that starts on
the answer its caller names, and screens that open from a menu, each with its own state.

| | Zig | C++ | Rust | OCaml |
| --- | --- | --- | --- | --- |
| Register the root | `kit.run` | `QUBIX_APP` | `qubix::app!` | `Qubix.App.mount` |
| A root that draws itself | `render` | `QUBIX_RENDER_APP` | `qubix::render_app!` | `App.mount_render` |
| What a view returns | `kit.Screen` | `qubix::Screen` | `Screen<'f>` | `Screen.t` |
| Bindings and hints | `kit.Bindings` | `qubix::Bindings` | `Bindings` | `Bindings` |
| A question | `kit.Confirmation` | `qubix::Confirmation` | `Confirmation` | `Confirmation` |
| A form | `kit.Form` | `qubix::Form` | `Form` | `Form` |
| A menu of screens | `kit.MenuApp` | `qubix::MenuApp` | `MenuApp` | `Menu_app` |
| A tick that returns an action | `tick` | `tick` may return an `Action` | `tick` returns an `Action` | `~tick` gives the model and an action |
| Leaving the front and coming back | `focused` | `focused(bool)` | `Page::focused` | `~focused` |
| Device build | yes | yes | yes, against glibc | not yet |

The model of an OCaml screen is a value: `update` gives the next model and an action, so a test
can keep the model from before a key. Rust and C++ screens change their own state. Counter in
the Rust starter, which `src/lib.rs` registers with `qubix::app!(Counter);`:

<!-- from ../../templates/starter/rust/src/screens/counter.rs -->
```rust
impl Page for Counter {
    fn handle_key(&mut self, key: &Key) -> Action {
        if let Some(question) = &mut self.question {
            match question.handle_key(key) {
                Outcome::Pending => return Action::Stay,
                Outcome::Confirmed => self.count.reset(),
                Outcome::Cancelled => {}
            }
            // The Esc that closes the question can't also leave the counter.
            self.question = None;
            return Action::Stay;
        }
        match KEYS.match_key(key) {
            Some(Command::Less) => self.count.less(),
            Some(Command::More) => self.count.more(),
            // Keep starts selected, so a second Enter keeps the count.
            Some(Command::Reset) => {
                self.question = Some(Confirmation::new("Reset the count to 0?", "Keep", "Reset", Choice::Cancel))
            }
            Some(Command::Back) => return Action::Back,
            None => {}
        }
        Action::Stay
    }

    fn view<'f>(&self, b: &Builder<'f>) -> Screen<'f> {
        let body = b
            .column()
            .children([
                b.text(b.format(format_args!("{}", self.count.value))).font(Font::Clock),
                b.text("count").color(Role::MUTED),
            ])
            .gap(Space::Medium)
            .center()
            .grow();
        Screen::new("counter", body)
            .hints(KEYS.group(Command::Less, Command::More, "count").hints())
            .modal(self.question.as_ref().map(|question| b.question(question)))
    }
}
```

The C++ view is a struct with designated initializers. The question's starting answer is a
field of its options, `default_choice`, that doesn't compile when it is left out:

<!-- from ../../templates/starter/cpp/src/screens/counter.cpp -->
```cpp
qubix::Screen Counter::view(qubix::Builder &b) const {
    return {
        .title = "counter",
        .body = b.column()
                    .children(b.text(b.format("{}", count.value)).font(qubix::Font::clock), b.text("count").color(qubix::Role::muted))
                    .gap(qubix::Space::medium)
                    .center()
                    .grow(),
        .hints = keys.hints(),
        .modal = question ? std::optional(b.question(*question)) : std::nullopt,
    };
}
```

In OCaml, `Counter.update` and `Counter.view` are ordinary functions:

<!-- from ../../templates/starter/ocaml/src/screens/counter.ml -->
```ocaml
let view b model =
  let count = Builder.text b (string_of_int model.count) |> Ui.font Clock in
  let label = Builder.text b "count" |> Ui.color Muted in
  let body = Ui.column () |> Ui.children [ count; label ] |> Ui.gap Medium |> Ui.center |> Ui.grow in
  Screen.make ~title:"counter" ~body ~hints:(Bindings.hints keys) ?modal:(Option.map (Builder.dialog b) model.question) ()
```

Only the entry point, `src/app.ml`, mounts the root:

<!-- from ../../templates/starter/ocaml/src/app.ml -->
```ocaml
let () = Qubix.App.mount ~init:Counter.init ~update:Counter.update ~view:Counter.view ()
```

The binding keeps the root between calls. The kit calls it on one thread, one call at a time,
and a root must not call back into those calls. Text made in a view comes from `b.format`, so
it lasts as long as the frame. A binding's own room is limited, and says so in the log of a
development build when it is full: Rust formats 128 bytes at a time and keeps 1,024 bytes of
drawings a frame, C++ formats 1,024 bytes and keeps 256 bytes of drawings, and OCaml keeps 256
drawings. A drawing that doesn't fit is an empty box.

**The revision of the interface.** `QUBIX_INTERFACE` in the header is the revision of the C
interface, now 4. It goes up when an app built against the older one could misread the kit: a
struct passed by value or one the kit writes changes its layout, a callback its signature or an
enum its numbers. The app's `build.zig` names the revision it was written for, as
`.interface = 4` in `b.dependency("kit", ...)`, and [c_app.zig](../../kit/c_app.zig) stops a build
for another revision, or one that names none, with a message that says what to do, before
anything links. Each binding checks the header's revision when it is built, and the kit's tests
compare the header's structs, sizes, offsets and callbacks with c_app.zig's for this computer,
64-bit Windows and 64-bit ARM Linux, as on the device.

An app made before revision 2 has its own copy of a binding, such as `src/qubix.rs`, and its
build names no revision. Keep it on the kit it was made with, by pointing `build.zig.zon` there,
or migrate it: delete the copy (and `build.rs` in Rust), take the binding from the kit as the
templates do (`Cargo.toml` in Rust, `qubix/dune` and `test/dune` in OCaml, the include path
and stand-ins in `build.zig` in C++), register the root with the binding's helper instead of the
five functions, and pass `.interface = 4`. Revision 2 also gave `qubix_theme` a `disabled` colour after
`wallpaper`. The build never changes the app's files.

Revision 3 let `qubix_app_tick` end the app and added `qubix_app_focused`. To move an app from
revision 2, pass `.interface = 4`. In C++ nothing else changes: a `tick` that returns nothing
still works. In Rust, `tick` of a `Page` or `Render` returns an `Action`, `Action::Stay` to go
on. In OCaml, `~tick` gives the model and an action, as `update` does. Through `Navigation` and
`MenuApp`, Back from a tick closes the open screen, as Back from a key does.

Revision 4 gave `qubix_chart_options` a gap, a colour for unlit bars and guide lines, after
`threshold`. To move an app from revision 3, pass `.interface = 4`. A chart that names none of
them draws as before. In Rust, end a `ChartOptions` that lists every field with
`..ChartOptions::default()`. Fn+H now opens the kit's [help](how-an-app-works.md). An app that
handles it on a screen of the Ui calls `qubix_ui_own_help` there to keep it. In OCaml, `Qubix.Ui` has a `help`
function, so rename a `help` of the app's own that is used under `open Qubix.Ui`.

`zig build` builds every template. Zig compiles C++ itself. For Rust it runs cargo,
which builds the app as a static library. For OCaml it runs dune, which builds the
program and the OCaml runtime into one object, and compiles the C stubs that connect
OCaml to the kit. `zig build test` runs the language's own tests and the binding's, with the
kit's stand-ins in place of the kit, then a smoke test: the app starts without a screen, gets
keys on its standard input and must quit cleanly.

Apps that compute every pixel themselves, such as the [Christmas tree](../../apps/christmas-tree),
draw a buffer of RGB values with `qubix_image` (`Canvas.image` in Zig): one value for
each logical pixel, scaled up by the kit like everything else.

`zig build device` makes static binaries for Zig and C++. Rust links against the
device's glibc. OCaml has no device build yet: it needs an OCaml cross compiler.

A demo is a module with its own state and three things: a description for the list and its
guide, `handleKey` and `view`. A demo written as a struct with `view` becomes one with
`Demo.of`, which keeps its state and titles the screen with its name. The description gives
the demo's kind and the public names it uses, which search finds in any spelling. The
components also use `control.zig`: their states, such as Normal, Fine and Disabled, are picked
in the guide with Z/C, and `stateChanged` sets what a state starts with, so the demo keeps F/X
and the letters for itself. Its `Control` is the frame of a control written with `view`: the
states along the top, the result line and the hints, so the demo describes only its control. A
control whose layer covers the top of the content, as the banner of Notification does, takes
`viewStatesBelow`, which keeps the layer's room clear and puts the states at the bottom. An animated demo adds `tickInterval` and `tick`. The
catalogue asks for ticks only while a demo is open and its guide is closed, so a closed or
paused demo costs nothing. Delete a demo's file and its line in `src/demos.zig`, and the app
still builds. Tests check that every guide fits on the screen, by laying it out, and that
each file is named after its demo.

The catalogue's own screens are built with the Ui too, in one frame with the open demo: the
grid of categories with its page dots, a category's list, search and the guide. Lists keep
their selection in a `ListState`. Search is the kit's text field, as in Home search: it gets
every key first, releases too, so Ctrl+Space switches to Pinyin there, and the keys it
ignores, such as Fn with F and X, move through what it found. In C++, Rust and OCaml the
unit tests' stand-ins type plain letters and Space into a field, up to its limit, and have
no Pinyin, so the Zig tests cover Pinyin in search.

Every language shows the same catalogue, pixel for pixel. Text on the screen names no
function of one language; the names are in the source and in the search terms.
`./qubix compare templates/zig templates/cpp` builds both, runs every demo with the same
keys, ticks and device state in both themes at 1× and opens each at 4×, and reports the
first frame that differs, with pictures. Only the source path in a guide may differ. All 72
demos build their screens with the [Ui](../develop/system/components.md#layout-and-components) in all four
languages, and compare finds every frame the same. `--fuzz 100` runs 100 random walks through
the catalogue instead, which finds inputs that no planned run tries. Given starters, such as
`./qubix compare templates/starter/zig templates/starter/cpp templates/starter/rust
templates/starter/ocaml`, compare runs Counter's keys instead: counting both ways, a held key,
the reset question with both answers, time and the device state, in both themes at 1× and
4×, and `--fuzz 100` sends random keys to Counter. The four starters draw the same 288 frames.

`./qubix new` copies the starter, or with `--catalogue` the catalogue, into `apps/<name>`, or
any folder given as a path. It renames the Zig package, makes a new fingerprint from the name as
Zig requires, and points `build.zig.zon`, and Rust's `Cargo.toml` and OCaml's dune files, at
the kit. In a starter it also fills in `README.md` and `AGENTS.md`. `zig build device` makes a static binary for the device: Zig needs no libc, so it runs
on any image.
