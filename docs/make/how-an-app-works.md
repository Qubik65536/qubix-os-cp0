# How an app works

An app implements two functions:

```zig
pub fn handleKey(self: *App, event: kit.KeyEvent) kit.Action
pub fn view(self: *const App, b: kit.Builder) kit.Screen
```

The runtime of the kit does the rest. It waits for an event, passes key events to the app, and then asks it
for a new frame. It is event-driven, so an idle app doesn't use the CPU.

`view` says what is on the screen, from the app's state, every frame. It builds elements with
the [`kit.Builder`](../../kit/ui/builder.zig) and returns a `kit.Screen`: the title, one body,
the hints and any layers, such as a question. The runtime clears the canvas with the theme's
plain background, calls `view`, then lays out and paints the screen it returned. Nothing is
kept between frames, and nothing is allocated: the elements of a frame live in a fixed
buffer. An app that shows a theme of its own, as Settings does with one just chosen, calls
`b.useTheme` before it builds anything, since a selected row takes its look from the theme.
`kit.ui.draw` draws a whole frame of an app with `view`, as the runtime does; the snapshots
use it to show an app outside the runtime.

<!-- from ../../kit/ui/tests.zig -->
```zig
const keys = kit.Bindings(enum { open }).init(.{ .open = .press(.enter, "open") });

pub fn view(self: *const App, b: kit.Builder) kit.Screen {
    return .{
        .title = "find",
        .body = b.column(.{
            b.list(&self.rows, &names, .{ .scroll_bar = true }),
            b.text("3 apps").color(.highlight).paddingX(.small),
        }).gap(.screen),
        .hints = keys.hints(),
    };
}
```

A part that several screens show, such as a row of a list, is a function that takes the
builder and returns a `kit.Element`. A whole screen returns a `kit.Screen`, so a parent, such
as a menu that opens the screen, returns it as it is. The
[Counter and Tools examples](../../kit/examples/tools) show both: one counter screen on its
own, and two of them inside a menu, each with its own count.

The older form of `view` takes a `*kit.Ui` and returns nothing: `ui.title`, `ui.hint` and
`ui.add` say the same things one call at a time. The kit draws both forms with the same
layout and painting. Most built-in apps and the demos of the catalogue still use it. **In a new app, return a
screen**, as the starters do in every language. This is the older form in C++, Rust and OCaml,
with `names` and the list's state kept by the app. The comment in each view says how the
program sets it when it starts. The kit's tests build the Zig view and each template's tests
build its own, so the code here keeps compiling:

<!-- from ../../templates/cpp/test/wrapper.cpp -->
```cpp
qubix::ListState rows;
constexpr std::string_view names[] = {"files", "gps", "ssh"};

void view(qubix::Ui &ui) {  // C++: qubix::use_view<view>();
    ui.title("find");
    ui.hint("ent", "open");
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
    ui.title("find");
    ui.hint("ent", "open");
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
  title "find";
  hint "ent" "open";
  list ~scroll_bar:true rows names |> add;
  text "3 apps" |> color Highlight |> padding_x Small |> add
```

The body goes into the content box of the [standard screen](../develop/system/components.md#layout-and-components),
with its margins once; `.layout = .edge_to_edge` gives it the whole room between the bars
instead. `b.row(...)` and `b.column(...)` take their children as one element, an optional
one, or a tuple, array or slice of them, in order, and leave out the absent ones; so do
`.child` and `ui.add`. `b.text(...)` and `b.icon(...)` make other elements, and methods
such as `.gap(.small)`, `.padding(.medium)`, `.grow()`, `.center()` and `.color(.highlight)`
style them; each returns the element, so calls chain. `.center()` and `.alignment` place an
element's children; `.textAlign(.center)` places a text element's own text. The last of
`.wrap()` and `.ellipsis()` wins, and a border's width and colour can come in either order.
Distances come from the spacing scale (`.tiny`, `.small`, `.medium`, `.large`, and `.screen`,
the 3 pixels between the parts of the standard screen), and `.px(n)` gives any other.
Components, such as `b.list`, `b.tabs`, `b.checkbox` and `b.progress`, are made of the same
elements; their options are named, such as `.density = .dense` for a list and
`.check = .mixed` for a checkbox. The title, hints, page dots, `.modal` and `.notification`
are drawn by the kit, on top. A drawing of the app's own goes into `b.paint`, which calls it
with the place that layout gave it.

What lasts how long is fixed. The app owns its state from frame to frame. An element lasts
one frame, so a part is built afresh where it is used. `b.text` and the components copy their
text into the frame, so text printed into a local buffer is safe; `b.format` gives frame text
for a title or a list item, and `b.borrowText` takes text that stays put without a copy.
Children are attached during the call. Descriptors such as list items, and the data of a
drawing, are taken by value; what they point to, such as a bitmap, a text field or a list
state, must stay put until the frame is painted. A frame has 256 elements and 8 KiB for text
and drawing data. Search uses about 140 bytes and 20 elements, Settings 140 bytes and 36
elements, and the screens of Tools at most 110 bytes and 29 elements. A mistake in building a frame, such as an element from an earlier frame, one given
a second parent or a sheet beside an element that isn't shown, leaves that part out; a build
with safety checks says once in its log which mistake it was, and tests read it as
`ui.problem`.

### Layout

**How layout shares room.** A row or a column first gives each child the size of its
content plus padding, or its fixed or percentage size, with the gaps between them; a spacer
counts as a child, so it brings a gap on each side. Across its direction a child is
stretched unless the parent aligns it, and `.fillWidth()` or `.fillHeight()` take the whole
room inside the parent. Along it, growing children (`.grow()`, or a fill along the
direction) share what is left, but one whose content needs more keeps its content's size
unless it ends in dots or clips. When parts side by side need more than the room, the last
text that ends in dots and doesn't grow gives way, so a value too wide for its row ends in
`...` inside it. `.center()` and `.alignment` place an element's children; `.at(corner, x,
y)` takes the element itself out of the flow and places it in a corner of its parent.

**Room and rows.** The content box is `kit.ui.body_height`, 130 pixels high.
`kit.ui.roomLeft(&.{kit.ui.field_height})` is the height left under a field and its gap, and
`kit.ui.rowsThatFit(room, kit.ui.row_height)` the whole rows in it, for a list's
`ListState.rows`, so that its keys page by the rows that show before anything is drawn. A
part that should take the rest of the room grows, as Calculator's history does above its
prompt. A column whose parts need more height than it has is reported in a development
build, as `ui.problem == .overflow` in tests. Tests check what a list shows with
`ui.listedRows(&buffer)` or `ui.findRow("Volume")`: each row's label, value, selection and
place, whatever elements make it.

The kit's buffers have fixed sizes, and `kit.limits` names each: the 256 elements and 8 KiB
of a frame, 8 hints, the room of the hint bar, 16 more keys in the help, 6 layers (one kept for
a dialog, so a question is never crowded out), 8 text fields a frame and the 8 keys `kit.HeldKeys` follows. When one
is reached, the kit draws what fits and a build with safety checks writes one line in its
log, once a limit, such as `kit: 256 elements in a frame are used up; build only the rows in
view, such as with listWindow (in calc rad real EN)`: the limit, its size, what to do and the
screen. Tests read the limits reached with `kit.limits.take()`. A hint bar without room for
every hint keeps the last, usually Esc, and as many from the start as fit; it leaves room
for the page dots. Elements are pointers that carry their frame's number, so an element from
an earlier frame is found and reported without handles.

### Keys and their hints

A screen's `kit.Bindings` pair each action with its key and the
hint that names it. `keys.match(event)` gives the action a key event stands for, and
`keys.hints()` the hints, so the bar can't name a key that does something else. A
`.press` acts once for each press, so a held Enter opens one thing; a `.repeatable` key,
such as a direction, acts again while it is held. Neither acts with Ctrl, Alt, Shift, Sym or
Fn, which are left to the app's shortcuts. `.up`, `.down`, `.left` and `.right` are F, X, Z
and C or their arrows; where the letters type, `.{ .named = .up }` is the arrow alone.
`.remap(.reset, .space)` moves an action to another key, and its hint follows;
`.relabel(.reset, "zero")` changes only the hint, and `.group(.up, .down, "select")` shows
two keys in one hint, `f/x select`. A `.modal`, such as a question, brings its own hints,
which replace the screen's until it closes. While a text field spells a word, its hints
replace them too. `kit.Hints.of` takes hints written by hand.

### Controls, forms, questions and menus

A control keeps its value with its keys: a
`kit.SliderState` or `kit.StepperState` moves by a step between two limits with Z and C,
a `kit.SwitchState` or `kit.CheckboxState` turns over with Enter, and a
`kit.ChoiceState` chooses one of a few options with Z and C. Each answers a key as a text
field does: `.changed` when the value moved, `.used` when it took the key and nothing
changed, such as at a limit, and `.ignored` for a key that is the screen's, such as Esc or
Ctrl+C. Its `hints()` come from the same bindings, which `.keys` can remap or relabel.
Lists and tabs give their hints the same way. A `kit.Confirmation` is a question with two
answers. Each caller names the answer that starts selected, so a reader sees what Enter does,
and the question says which answer was given by name. While open it takes every key.
Counter, from the [examples](../../kit/examples/tools), with a stepper in its row and a reset
question:

<!-- from ../../kit/examples/tools/screens/counter.zig -->
```zig
pub fn handleKey(self: *Counter, event: kit.KeyEvent) kit.Action {
    if (self.question) |*question| {
        switch (question.handleKey(event)) {
            .pending => return .none,
            .cancelled => {},
            .confirmed => self.parts.count.value = 0,
        }
        // The Esc that closes the question can't also leave the counter.
        self.question = null;
        return .none;
    }
    switch (self.parts.count.handleKey(event)) {
        .changed, .used => return .none,
        .ignored => {},
    }
    switch (self.keys.match(event) orelse return .none) {
        .reset => self.question = .init(.{
            .message = "Reset the count?",
            .confirm_label = "Reset",
            .cancel_label = "Keep",
            // Keep is selected first, so a second Enter keeps the count.
            .default_choice = .cancel,
        }),
        .back => return .back,
    }
    return .none;
}
```

Its view gives `.modal = if (self.question) |*question| b.dialog(question) else null`,
whose hints replace the screen's while it is open.

A `kit.Form` declares its fields once, each a label and a control. It gives each key to
the focused control first, then moves the focus with F/X, or with the arrows where a text
field has the letters, and with Tab. A change names its field, and the screen decides what to
do with the value. `b.form(&self.controls)` draws a row for each field, and
`self.controls.hints()` gives the focused one's hints. A text field that has the focus is
`self.controls.textFocus()`, which the screen gives as its `.focus`. `reject(.city)` marks
a field wrong and moves the focus there. From Preferences:

<!-- from ../../kit/examples/tools/screens/preferences.zig -->
```zig
pub const Controls = kit.Form(.{
    .volume = kit.field("Volume", kit.SliderState.init(.{ .min = 0, .max = 100, .step = 10, .value = 70 })),
    .brightness = kit.field("Brightness", kit.SliderState.init(.{ .min = 0, .max = 100, .step = 5, .value = 40 })),
});

pub fn handleKey(self: *Preferences, event: kit.KeyEvent) kit.Action {
    switch (self.controls.handleKey(event)) {
        .changed => |field| {
            switch (field) {
                .volume => self.pending_volume = self.controls.value(.volume),
                .brightness => self.pending_brightness = self.controls.value(.brightness),
            }
            return .none;
        },
        .used => return .none,
        .ignored => {},
    }
    if (keys.match(event) != null) return .back;
    return .none;
}
```

A menu of screens is one declaration. `kit.MenuApp` keeps one state for each entry, gives
keys, frames and time to the open one only, and returns to the same row on its Back. Any
other action, such as `.quit`, goes on to the runtime. An app with a home of its own keeps a
`kit.Navigation` of the same entries, opens one with `open(.counter)` and handles a key
itself when `handleKey` returns null. Work that goes on after a screen closes stays with the
app. Tools:

<!-- from ../../kit/examples/tools/app.zig -->
```zig
pub const App = kit.MenuApp("tools", .{
    .counter = kit.page("counter", Counter),
    .second_counter = kit.page("counter 2", Counter),
    .inventory = kit.page("inventory", Inventory),
    .stopwatch = kit.page("stopwatch", Stopwatch),
    .preferences = kit.page("preferences", Preferences),
    .contact = kit.page("contact", Contact),
});
```

These come from the files of the examples as they are, and the kit's tests build and run them.

A box of the app's own can look selected as the kit's do: `b.selectable(box, selected)` gives
it the look of a selected list row, filled or framed as the theme says, and
`b.selectableTile` that of a tile of Home. Text and icons inside follow; a part with a colour
of its own takes `b.selectedRole(selected, .icon)`, which is text-on-main on a filled
selection. The kit cuts what would overlap: the title bar ends a title longer than
`kit.ui.title_room` cells in `~`, and a list row with a value ends a long label in `...`
and keeps the value whole. A screen's `title_fit` (`ui.titleWith` in the older form) keeps
the end of a path, `.{ .keep = .end }`, or a suffix that stays whole, such as Terminal's
`" 40 EN"`. Apps fit their own names with `kit.fit(text, cells, .{}, &buffer)`, the same
rule: whole characters, two cells for a Chinese one, and a marker that shrinks to the room. `b.chart` leaves a gap for a value of
`kit.ui.missing_sample`, and with `.threshold` draws the values that reach it in the highlight
colour, as the listener's trigger needs.

Components only draw. The keys of a list or of tabs go to a `kit.ListState` or
`kit.TabsState` in the app's state, whose `handleKey` moves the selection and says what
happened, such as `.confirm` for Enter on a row. `list.moveBy(rows, count)` moves a page and
stops at the ends, `list.reset()` goes back to the first row when a search's query changes,
and `list.clamp(count)` keeps the selection on a list that got shorter and in view. Store's
lists and Calculator's tools use them. Tabs with `.pages = true` are pages that
[turn as on Home](../develop/system/components.md#pages-that-turn-as-on-home), with L and M too.

An app that draws every pixel itself, such as a game, has `render` instead of `view`:

```zig
pub fn render(self: *const App, canvas: *kit.Canvas, context: kit.Context) void
```

An app that needs time, for an animation or to notice a key that is held, has two more functions:

```zig
pub fn tickInterval(self: *const App) ?u32      // milliseconds until the next tick, or none
pub fn tick(self: *App, elapsed_ms: u32) void   // the time since the last tick
```

After a tick the runtime builds a frame and shows it if it differs from the last one. An app whose ticks
often change nothing can save that work with `pub fn changed(self: *App) bool`: false after a tick
skips the frame. Music does so while a song is paused.

The cube on the [lock screen](../develop/system/screen.md#lock-screen) asks for 25 ticks a second while it turns, and for none while it rests.

### Actions

`handleKey` returns what to do next. Screens return the same actions as apps:

| Action | What happens |
| --- | --- |
| `.none` | the app stays |
| `.back` | leaves the screen. A menu shows its list again, and at the root the app ends |
| `.quit` | ends the whole app from any screen, so a parent passes it on |
| `.{ .open = .{ .path = program } }` | runs another program in front until it quits. `.argument` gives it a file, as Files does for Editor. `.background = true` lets it keep running when it leaves the front |
| `.{ .end = id }` | closes an open program, as the app switcher does with Backspace |

[child.zig](../../kit/child.zig) runs the programs. In the emulator the events still
come to the system first: it keeps the device state, passes each line on to the app, and
sends the app that state when it starts. On Linux both read the keyboard, and the system
only watches for Esc, Tab, Fn+Tab and the
[orange keys for sound and light](../develop/system/sound-light-radios.md#volume-and-brightness). Holding Esc for 3 s goes Home and pauses the app
(see apps in the background below); a kit app that is ended quits at the end of its input. An app that
wants to know when it leaves the front and comes back has `pub fn focused(self: *App, on: bool)
void`. An app that wants to act before the first event has
`start`; Qubix OS uses it to open the app that `QUBIX_OPEN` names. An app that opens
programs can have `resumed`, which runs each time one of them has quit: Files reads the
folder again, so a file saved in Editor shows its new size, and the system applies a theme
changed in Settings.

[Settings](../../apps/settings) keeps its values in a text file of `key value` lines:
`QUBIX_SETTINGS`, or else `settings.conf` in the configuration folder that
[paths.zig](../../kit/paths.zig) finds: `~/.config/qubix`, or `$XDG_CONFIG_HOME/qubix` when set,
or the one in `QUBIX_HOME` when that is set.
[settings.zig](../../kit/settings.zig) reads and writes it, so the system and every app read
the same values. A save writes a new file and renames it over the old one, so a failed
save never leaves half a file. On the device every app starts with the saved theme; in the
emulator its panel chooses the theme, and a theme changed in Settings applies when Settings
quits. The levels, the radios and the power of the caps reach the hardware, as the next sections say.

What isn't in that file belongs to Linux, and each part of Settings asks the program that keeps it:

| Part | Goes through | File |
| --- | --- | --- |
| Networks | `nmcli` | [wifi.zig](../../apps/settings/src/wifi.zig) |
| Bluetooth devices | BlueZ, over [D-Bus](../../kit/dbus.zig) | [bluetooth.zig](../../apps/settings/src/bluetooth.zig) |
| Ethernet, ADB, clock, restart | `nmcli`, `systemctl`, `timedatectl` | [services.zig](../../apps/settings/src/services.zig) |
| Battery, storage, about | `/sys`, `/proc` and `fstatfs` | [facts.zig](../../apps/settings/src/facts.zig) |
| Updates | `apt-get` | [updates.zig](../../apps/settings/src/updates.zig) |

[change.zig](../../apps/settings/src/change.zig) runs each change: first as the user, then, when that is
refused, as root with `sudo -n`, and only when that wants a password it opens the
[prompt](../develop/system/password.md#the-password-prompt). So nothing asks where the system already allows it. The password
of a network goes to `nmcli` on its standard input, never as an argument, which every user could read.

An update runs outside Settings, as an install of the [Store](../../apps/store) does. It writes to
`~/.local/state/qubix/settings/updates.log` and holds that file's lock until it ends, so Settings can tell
later that it still runs.

In the emulator and in the tests all of this is invented, so nothing changes your computer.

## Apps from a template

[The ./qubix command](commands.md) shows how to use each command. This part explains what a new app
is made of.

`./qubix` is a small shell launcher. It runs the [command](../../scripts/qubix/bin/main.ml),
written in OCaml and built by dune on first use. Its work lives in [lib](../../scripts/qubix/lib):
app names and `app.conf`, copying a template, the changes a Zig manifest needs, and the device
over ADB.

**Built: the Counter starter.** `./qubix new <language> <app>` makes a small working app with
tests, in Zig, C++, Rust or OCaml. It has three parts to edit. The entry point registers the root
with the kit. The **screen**, Counter, says what is shown and what the keys do. The **model** is
the count and its rules: it draws nothing and doesn't import the kit, so its tests need no screen.
Tested: each starter's `zig build test`, and `dune test` in scripts/qubix, which makes both kinds
of app in each language.

| Language | The root | The screen | The model | The tests |
| --- | --- | --- | --- | --- |
| Zig | `src/main.zig` | `src/screens/counter.zig` | `src/model/count.zig` | `test` blocks in both files |
| C++ | `src/main.cpp` | `src/screens/counter.hpp` and `.cpp` | `src/model/count.hpp` | `test/counter.cpp` and `test/count.cpp` |
| Rust | `src/lib.rs` | `src/screens/counter.rs` | `src/model/count.rs` | the `tests` modules in both files |
| OCaml | `src/app.ml` | `src/screens/counter.ml` | `src/model/count.ml` | `test/test_counter.ml` and `test/test_count.ml` |

In Zig, `src/main.zig` names the files whose tests run. In C++, `build.zig` lists the files, and
`src` is on the include path. In Rust, the `mod.rs` of each folder names its files. In OCaml, each
folder is a dune library, and the one of the model leaves out `qubix`.

A new app also has guides of its own. `README.md` says what the app does, how to build it for a
computer and for the CardputerZero, and where things are; `AGENTS.md` has short rules for AI
agents. `./qubix new` fills in the app's name, its place in the commands, and the way to this
repository in the links, for an app in `apps/` and for one elsewhere. `app.conf` also has the
lines `version`, `summary`, `author` and `licence` as comments. [`./qubix check`](share.md#check-an-app-before-you-share-it)
wants them filled in ([shelf.ml](../../scripts/qubix/lib/shelf.ml)). Home reads only the first 2,048 bytes of the file.

```sh
./qubix new zig counter    # apps/counter
./qubix run counter        # opens it from Home in the emulator
./qubix test counter       # its tests, then a run without a screen
```

Counter opens at 7. Z and C, or Left and Right, change it by one, from 0 to 65535, and repeat
while held. Enter asks "Reset the count to 0?" with Keep selected, so a second Enter keeps the
count, and C then Enter resets it. Esc closes the question, then goes back, which ends the app
at the root. The hints, `z/c count`, `ent reset` and `esc back`, come from the bindings that
handle the keys. The four starters draw the same frames after the same keys, which
[`./qubix compare`](commands.md#compare-apps) checks.
In Zig the entry point is:

<!-- from ../../templates/starter/zig/src/main.zig -->
```zig
pub fn main(init: std.process.Init) !void {
    var counter: Counter = .{};
    try kit.run(init, &counter);
}
```

**The first edit.** All that Counter shows is in its `view`, and all that a key does is in
`handleKey`, next to its tests:

<!-- from ../../templates/starter/zig/src/screens/counter.zig -->
```zig
pub fn view(self: *const Counter, b: kit.Builder) kit.Screen {
    return .{
        .title = "counter",
        .body = b.column(.{
            b.textf("{d}", .{self.count.value}).font(.clock),
            b.text("count").color(.muted),
        }).gap(.medium).center().grow(),
        .hints = keys.hints(),
        .modal = if (self.question) |*question| b.dialog(question) else null,
    };
}
```

<!-- from ../../templates/starter/zig/src/screens/counter.zig -->
```zig
test "C adds one and Z takes one away" {
    var counter: Counter = .{};
    _ = try press(&counter, "c");
    try std.testing.expectEqual(8, counter.count.value);
    _ = try press(&counter, "z");
    try std.testing.expectEqual(7, counter.count.value);
}
```

How far one step goes, and where the count ends, is up to the model:

<!-- from ../../templates/starter/zig/src/model/count.zig -->
```zig
/// One more, up to 65535, the most that a u16 holds.
pub fn more(self: *Count) void {
    self.value +|= 1;
}
```

To call the number "parts", change `"count"` in `view` and run the app. To count in fives,
change the 1 in `self.value +|= 1` and `self.value -|= 1` to 5 in the model, and what the tests of
both files expect, such as 12 after C, then run `./qubix test counter`. Neither touches the entry
point, the build or the kit.

**Next: Counter in a menu.** Only the entry point changes. Its root becomes a menu with a page
for each screen, `const Tools = kit.MenuApp("tools", .{ .counter = kit.page("counter", Counter),
.second_counter = kit.page("counter 2", Counter) });`, and `main` runs `var tools: Tools = .{};`.
Each page keeps a Counter of its own: Esc in one returns to the menu, on the same row, with its
count kept. Counter and its tests stay as they are. [Tools](../../kit/examples/tools) is the tested
example, with an inventory, a stopwatch and two forms besides: `zig build test` in `kit/` runs
"two counters in Tools keep their own counts", and `zig build examples` there, then
`cargo run -- ../kit/zig-out/bin/tools` in `emulator/`, opens it. In C++, Rust and OCaml the menu
is `qubix::MenuApp`, `MenuApp` and `Menu_app` ([below](languages.md#apps-in-c-rust-and-ocaml)).

**Next: a search and a form.** [Invite](../../kit/examples/invite) began as a Zig starter: its screen
replaces Counter and its entry point registers it instead. Typing finds a guest, with a count of
matches and an empty state; Enter opens a form with a note in English or Pinyin (`Ctrl+Space`) and
the number of guests, made with `kit.Form`. Enter checks both: a wrong number is marked and gets
the focus, and a right one asks with `kit.Confirmation`, whose Edit returns to the same field with
the draft kept. Its tests, in `invite.zig`, try each step; `zig build test` in `kit/` runs them and
`zig build examples` builds `invite`. The same screen in Rust drew the same frames.

**Built: the catalogue.** `./qubix new <language> <app> --catalogue` makes the catalogue of the
kit instead, the same 72 demos in each language. The catalogues stay in `templates/<language>`,
where the browser catalogue, `./qubix compare` and the automatic builds take them, and the
starters are in `templates/starter`. Both kinds take the kit and its bindings from the kit that
`build.zig.zon` names, and their build files differ only in their sources and the keys of the
smoke test.

```
qubix                     the launcher: runs scripts/qubix
packaging/                what the Debian package has beside the programs
scripts/qubix/            the command, in OCaml (bin, lib, test)
kit/                      the kit, a Zig package that apps depend on
kit/ui/                   the Ui: elements, layout, components, list and tab states
kit/include/qubix.h       the kit's C interface, for C++, Rust and OCaml
kit/bindings/             the C++, Rust and OCaml bindings, their stand-ins and tests
kit/c_app.zig             the main program of an app in those languages
kit/examples/tools/       Counter and Tools, a menu of screens, with their tests
kit/examples/invite/      Invite, a search and a checked form, with its tests
templates/starter/zig/    what ./qubix new zig copies: the Counter starter
  README.md, AGENTS.md    the app's own guide, and rules for AI agents
  app.conf, icon.txt      the name, language and icon of the app
  build.zig, .zon         zig build, zig build test, zig build device
  src/main.zig            registers Counter as the root
  src/screens/counter.zig the screen: its keys, view and tests
  src/model/count.zig     the count, its rules and their tests
templates/starter/cpp/, rust/, ocaml/   the same Counter in each language
templates/zig/            what ./qubix new zig --catalogue copies
  src/main.zig            starts the catalogue
  src/catalogue.zig       categories, lists, search and the guide, built with the Ui
  src/demo.zig            what a demo gives the catalogue
  src/demos.zig           the index: one line per demo
  src/demos/<name>.zig    one demo each
  src/ui.zig              movement keys and page turning
  src/control.zig         what the components share: states, result, hints
templates/cpp/, rust/, ocaml/   the same catalogue in each language
apps/                     apps made with ./qubix new
```

The other catalogues keep the same parts under the same names: `catalogue`, `demo`,
`demos` (the index), `ui`, `control` and `src/demos/`. In C++ the build compiles every
file in `src/demos` on its own, and the index declares and lists each demo. In OCaml the List demo is
`list_screen.ml`, because `list.ml` would hide OCaml's `List` module.
