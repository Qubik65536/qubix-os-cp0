# C++, Rust and OCaml

This page shows how to write an app in a language other than Zig. The [kit](../glossary.md#making-apps) has the same
parts for screens in each language, with names in the style of that language, such as `handle_key`.
A screen in any of them looks and works the same. An app in Zig can do
[a few more things](#what-each-language-has).

| Language | Build for the Device |
| --- | --- |
| C++ | It works, and makes one file with everything in it. |
| Rust | It works. The app uses the C library of the device, and needs `rustup target add aarch64-unknown-linux-gnu` once. |
| OCaml | **It doesn't work yet.** Apps run in the emulator only. The build needs an OCaml compiler for the device. |

## Where to Look

| To See | What to Open |
| --- | --- |
| State, Keys, a View and a Question | Open the Counter app of `./qubix new` in your language. |
| Text Input, a List, a Form, a Timer | Open the demos `text_entry`, `list`, `form` and `stopwatch`. |
| Colours, Dialogs, the State of the Device | Open the demos `palette`, `dialog` and `device_status`. |

[The Demo Catalogue](09-demo-catalogue.md#copy-from-a-demo) says where the demos are. The binding has every name
with a comment. A **binding** is the file that makes the kit usable from a language:
[qubix.hpp](../../kit/bindings/cpp/qubix.hpp) for C++,
[the crate qubix](../../kit/bindings/rust/src/lib.rs) for Rust and
[qubix.ml](../../kit/bindings/ocaml/qubix.ml) for OCaml.

## The Names Side by Side

|  | Zig | C++ | Rust | OCaml |
| --- | --- | --- | --- | --- |
| Give the First Screen to the Kit | `kit.run` | `QUBIX_APP` | `qubix::app!` | `Qubix.App.mount` |
| An App That Draws Every Pixel | `render` | `QUBIX_RENDER_APP` | `qubix::render_app!` | `App.mount_render` |
| What a View Returns | `kit.Screen` | `qubix::Screen` | `Screen<'f>` | `Screen.t` |
| Stay on the Screen | `.none` | `Action::stay` | `Action::Stay` | `Action.Stay` |
| Keys and Hints | `kit.Bindings` | `qubix::Bindings` | `Bindings` | `Bindings` |
| A Question | `kit.Confirmation` | `qubix::Confirmation` | `Confirmation` | `Confirmation` |
| A Form | `kit.Form` | `qubix::Form` | `Form` | `Form` |
| A Menu of Screens | `kit.MenuApp` | `qubix::MenuApp` | `MenuApp` | `Menu_app` |
| A Tick That Can End the App | `tick` | `tick`, with an Optional `Action` | `tick`, with an `Action` | `~tick`, with the Model and an Action |
| Leaving the Front and Coming Back | `focused` | `focused(bool)` | `Page::focused` | `~focused`, with `Menu_app.focused` for a Menu |
| More Keys for the Help | `b.help` | `help` | `help` | `help` |
| Paths, Clipboard, Local Time | `kit.paths`, `kit.clipboard`, `kit.time` | `config_path`, `state_path`, `write_clipboard`, `read_clipboard`, `local_time` | The Same | The Same |

The sliders, steppers, switches, checkboxes and choices are there too, with their own keys.

## What Each Language Has

The kit calls these functions of your app, and your app returns these actions.
[How an App Works](07-how-an-app-works.md#more-functions-if-you-need-them) explains them.

| Action or Function | Zig | C++, Rust and OCaml |
| --- | --- | --- |
| Stay, Back and Quit | Yes | Yes |
| `open`, Which Runs Another Program | Yes | No |
| `end`, Which Closes an Open Program | Yes | No |
| The Ticks and Their Interval | Yes | Yes |
| `focused`, for the App and the Pages of a Menu | Yes | Yes |
| `start` | Yes | No. Prepare the first state where you make the model. |
| `changed` | Yes | No. The kit draws a frame after each tick and compares it. |
| `levelChanged`, `mediaKey` | Yes | No |
| `statusChanged` | Yes | No. Each frame has the state of the device. |
| `modifiersChanged` | Yes | No. A key says which modifiers came with it. |
| `coveredKey` | Yes | No. Your app gets no presses behind the count of Turn Off. |
| `resumed`, `failed` | Yes | No. They belong to `open`. |

An app that needs one of the missing ones is written in Zig.

## Rust

A screen implements `Page`. `src/lib.rs` gives it to the kit with `qubix::app!(Counter);`. This is
the Counter of the starter:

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
                b.text("Count").color(Role::MUTED),
            ])
            .gap(Space::Medium)
            .center()
            .grow();
        Screen::new("Counter", body)
            .hints(KEYS.group(Command::Less, Command::More, "Count").hints())
            .modal(self.question.as_ref().map(|question| b.question(question)))
    }
}
```

Options are structs that end in `..Default::default()`. Name a new source file in the `mod.rs`
beside it.

When the app ends, the kit drops the screen that you gave it, also when the device asks the app to
end. If your app starts threads or programs, end them in its `Drop`, and wait for the threads.

## C++

A view returns a struct with named fields. Methods return the element, so calls chain:

<!-- from ../../templates/starter/cpp/src/screens/counter.cpp -->
```cpp
qubix::Screen Counter::view(qubix::Builder &b) const {
    return {
        .title = "Counter",
        .body = b.column()
                    .children(b.text(b.format("{}", count.value)).font(qubix::Font::clock), b.text("Count").color(qubix::Role::muted))
                    .gap(qubix::Space::medium)
                    .center()
                    .grow(),
        .hints = keys.hints(),
        .modal = question ? std::optional(b.question(*question)) : std::nullopt,
    };
}
```

The answer of a question that is selected first is the field `default_choice`. Without it the app
doesn't compile. Add a new source file to the lists at the top of `build.zig`. Zig compiles the C++,
so you need no other compiler.

If your app starts threads or programs, end them in a function that you give to `qubix_at_end`. The
kit calls it once when the app ends. [qubix.h](../../kit/include/qubix.h) explains it.

## OCaml

The model is a value that never changes: `update` takes a key and gives the next model and an
action. So a test can keep the model from before a key.

<!-- from ../../templates/starter/ocaml/src/screens/counter.ml -->
```ocaml
let view b model =
  let count = Builder.text b (string_of_int model.count) |> Ui.font Clock in
  let label = Builder.text b "Count" |> Ui.color Muted in
  let body = Ui.column () |> Ui.children [ count; label ] |> Ui.gap Medium |> Ui.center |> Ui.grow in
  Screen.make ~title:"Counter" ~body ~hints:(Bindings.hints keys) ?modal:(Option.map (Builder.dialog b) model.question) ()
```

The functions take the element last, so they chain with `|>`, and options are optional arguments,
such as `~scroll_bar:true`. Only `src/app.ml` gives the screen to the kit:

<!-- from ../../templates/starter/ocaml/src/app.ml -->
```ocaml
let () = Qubix.App.mount ~init:Counter.init ~update:Counter.update ~view:Counter.view ()
```

## The Older Form of a View

The demos of the catalogue use an older form, where a view returns nothing and adds its parts to a
`Ui`. **In a new app, return a screen**, as the starters do. This is the older form of
[the small screen](07-how-an-app-works.md#what-the-kit-calls) with a list. The comment in each says how
the program sets the view when it starts:

<!-- from ../../templates/cpp/test/wrapper.cpp -->
```cpp
qubix::ListState rows;
constexpr std::string_view names[] = {"files", "gps", "ssh"};

void view(qubix::Ui &ui) {  // C++: qubix::use_view<view>();
    ui.title("Find");
    ui.hint("Ent", "Open");
    ui.add(ui.list(rows, names, {.scroll_bar = true}),
           ui.text("3 apps").color(qubix::Role::highlight).padding_x(qubix::Space::small));
}
```

<!-- from ../../kit/bindings/rust/src/lib.rs -->
```rust
static ROWS: ListState = ListState::new();
static NAMES: [&str; 3] = ["files", "gps", "ssh"];

fn view(ui: &mut Ui) {
    // Rust: qubix::use_view(view);
    ui.title("Find");
    ui.hint("Ent", "Open");
    ui.add([
        ui.list(&ROWS, &NAMES, ListOptions { scroll_bar: true, ..ListOptions::default() }),
        ui.text("3 apps").color(Role::Highlight).padding_x(Space::Small),
    ]);
}
```

<!-- from ../../templates/ocaml/test/test_catalogue.ml -->
```ocaml
let rows = Qubix.List_state.make ()
let names = [| "files"; "gps"; "ssh" |]

let view () = (* OCaml: Qubix.Ui.use_view view *)
  let open Qubix.Ui in
  title "Find";
  hint "Ent" "Open";
  list ~scroll_bar:true rows names |> add;
  text "3 apps" |> color Highlight |> padding_x Small |> add
```

## Limits

- **Text from a view** comes from `b.format`, so it lasts as long as the frame. Rust formats up to
  128 bytes at a time, C++ 1,024.
- **Drawings of your own** in a frame can have 1,024 bytes of data in Rust and 256 bytes in C++. In
  OCaml there can be 256 drawings. One that doesn't fit is an empty box.
- **A list** takes 512 rows at once. For a longer one use the list window, which takes only the rows
  in view and their number.
- The log says when a limit is reached, in a build with checks. The limits of
  [a frame](08-layout.md#limits) count too.
- **Only Zig** gets commands, sound, WAV files, D-Bus, places and the power of the caps from the kit.
  Use the libraries of your language, or write the app in Zig.
- The kit calls your app on one thread, one call at a time. Your app must not call these functions
  itself.

## How It Is Connected

The kit is the main program. [c_app.zig](../../kit/c_app.zig) runs the loop and calls six functions
of the app, from `qubix_app_start` to `qubix_app_focused`. The app draws with the `qubix_`
functions. [qubix.h](../../kit/include/qubix.h) declares and explains all of them, with every limit,
key, icon and measure. The bindings wrap this **C interface**, and you need it only for another
language. The tests of the kit check that a screen drawn through it has the same pixels as one in
Zig.

An app keeps no copy of a binding. It takes the one of the kit that `build.zig.zon` names:

|  | How |
| --- | --- |
| C++ | The include path in `build.zig` leads to it. |
| Rust | The crate is a path in `Cargo.toml`. The build stops when it is from another kit than `build.zig.zon` names. |
| OCaml | Dune copies the module from the kit, as `qubix/dune` says. |

For an app in Rust, `linkRustLibrary` of the kit runs cargo and links the result. Your settings for cargo count, such as `RUSTFLAGS` and those of a profile. Only the
folder of the output is always `target`, so that a program never gets the code of an earlier build. A message about a panic names a file of the kit from the folder
above it, such as `kit/bindings/rust/src/lib.rs`. For an app in OCaml the folder is always `_build`. An app from before Dec 27, 2026 runs cargo by itself: copy `build.zig` from the
[starter](../../templates/starter/rust/build.zig), and put in what you changed.

`zig build` calls cargo or dune. `zig build test` runs the tests of your language with
**stand-ins**, small programs in place of the kit, and then starts the app without a screen and
presses keys. The stand-ins type plain letters and Space, but no Pinyin.

An app that computes every pixel, such as the [Christmas tree](../../apps/christmas-tree), gives a
buffer of colours to `qubix_image` (`Canvas.image` in Zig): one red, green and blue value for each
of the 320 by 170 pixels. The games in Rust do it with a crate of their own,
[apps/arcade](../../apps/arcade), which also has held keys, sounds and a file for best scores. It is a
part of Qubix OS and not of the kit, so it can change at any time: copy from it what you need.

## When the Build Names a Revision

The C interface has a number, its **revision**, now 5. It goes up when an older app could misread
the kit. Your `build.zig` says for which one the app was written: `.interface = 5` in
`b.dependency("kit", ...)`. With another number, or none, the build stops with a message and changes
nothing in your files. So build an app, its binding and the kit together, from the same repository.

To move an app to revision 5, write `.interface = 5` and make these changes:

| From | What to Change |
| --- | --- |
| 4 | An app that only reads the status builds without another change. If it shows or uses the charge, let it [look at `battery_unknown` first](07-how-an-app-works.md#the-charge-of-the-battery), or it shows a wrong charge while the battery doesn't answer. In Rust and OCaml, a `Status` that you write in full, as in a test, needs `battery_unknown`: `false` for a sample. |
| 3 | Make the change for 4 too. In Rust, end a `ChartOptions` that lists every field with `..ChartOptions::default()`. An app that handles Fn+H itself calls `own_help` in its view (`qubix_ui_own_help` in C). In OCaml, rename a `help` of your own that is used under `open Qubix.Ui`. |
| 2 | Make the changes for 4 and 3 too. In Rust, `tick` returns an `Action`, which is `Action::Stay` to go on. In OCaml, `~tick` gives the model and an action, as `update` does. In C++ nothing changes. |
| 1, or No Number | Make the changes for 4, 3 and 2 too. Delete the copy of the binding, such as `src/qubix.rs`, and `build.rs` in Rust. Take the binding from the kit as the [starters](../../templates/starter) do, in `Cargo.toml`, `qubix/dune` and `test/dune`, or `build.zig`. Give the first screen to the kit with the helper of the binding, not with functions of your own. `qubix_theme` has a new colour, `disabled`, after `wallpaper`. |

Or leave the app as it is, and point its `build.zig.zon` at the kit it was made with.

**Next:** [Apps Made with the Official Template](13-official-template.md) · **Back:** [Making Apps](README.md)
