# How Qubix OS works

Qubix OS has three parts:

| Part | What it does | Language |
| --- | --- | --- |
| **The kit** | the library that apps are built with: canvas, text, widgets, themes, events | Zig |
| **The apps** | the home screen is one; each app is a process of its own | Zig, and one in Rust |
| **The emulator** | shows the device on your desktop and runs an app in it | Rust |

[Building](building.md) says how to build each part, and [Making apps](make-apps.md) how to write an app.

**For an app of your own:** [apps from a template](#apps-from-a-template) · [layout](#layout) ·
[keys and their hints](#keys-and-their-hints) · [controls, forms, questions and menus](#controls-forms-questions-and-menus) ·
[helpers for apps](#helpers-for-apps) · [the component reference](#component-reference) ·
[C++, Rust and OCaml](#apps-in-c-rust-and-ocaml) · [asking for the password](#asking-for-the-password)

**On this page:** [what is emulated](#what-is-emulated) · [the two hosts](#the-two-hosts) ·
[from a key to a frame](#from-a-key-to-a-frame) ·
[the framebuffer](#the-framebuffer) · [the event protocol](#the-event-protocol) ·
[the render scale](#the-render-scale) · [font rendering](#font-rendering-at-this-size) ·
[how an app works](#how-an-app-works) · [the side panel](#the-side-panel) ·
[browser catalogue](#browser-catalogue) · [on the device](#on-the-device) · [tests](#tests)

## What is emulated

![The emulator with the home screen](pictures/emulator.png)

The black skin illustrates the circuit board under the case. The green and red lights near Esc
are part of the drawing and stay the same when the device state changes.

**The emulator replaces the hardware at the point where an app meets it.** It doesn't imitate the chips.

On the device, an app never talks to a chip. The chips are driven by Linux, and Linux gives programs two
simple interfaces: a **framebuffer** to write frames into, and **input events** to read. The emulator
provides its own version of these two. An app that uses the kit can't tell the difference.

| Hardware | On the device | In the emulator |
| --- | --- | --- |
| Display | the ST7789v3 shows the framebuffer of Linux | a file with the same size and pixel format, shown in a window |
| Keyboard | the TCA8418 reports keys to Linux | clicks on the skin and keys of your keyboard, sent as events |
| Fn and Sym | layers of the keyboard | the same layers, from a table made after the printed legends |
| Battery | the BQ27220 measures it | a value that you set in the side panel |
| Wi-Fi | the radio reports the signal strength | a value that you set |
| Caps | chips on the cap connector | only the name of the cap. Simulated radio, GPS and NFC data comes from [variables](#the-programs-of-the-built-in-apps) |
| Processor and memory | four Cortex-A53 cores, 512 MB | **not emulated**: the app is compiled for your computer and runs natively |
| Linux and its drivers | a full Linux system | **not emulated** |

The kit can already use the Linux side, see [the two hosts](#the-two-hosts). We have tested that only with
simulated files. See the [remaining hardware checks](device.md#to-check).

This is the approach of most mobile simulators. It shows you whether an app looks right and behaves right.
It **can't** show you:

- whether it is fast enough on the device, or uses too much memory;
- how colours and text look on the real display;
- bugs that only exist in the build for the device, or in its drivers.

To find more of these, the emulator would have to run the real Linux binary of the device.
[The plan](plan.md#ideas) has that as an idea.

## The two hosts

The **host** is what gives an app its events and shows its frames. The kit knows two, and picks one when an
app starts:

| | Our emulator | Linux |
| --- | --- | --- |
| Used when | `QUBIX_FRAMEBUFFER` is set | it isn't set |
| Frames go into | the file of that name | `/dev/fb_lcd`, the display of the device |
| Keys come from | lines of text on standard input | the event file of the keyboard, in the binary format of Linux |
| Battery, Wi-Fi, time | events | files of Linux, read every 5 seconds |
| Render scale | 1 to 4 | 1 |

The code of the app is the same for both. [host.zig](../kit/host.zig) makes the choice,
[linux.zig](../kit/linux.zig) talks to Linux, and [keyboard.zig](../kit/keyboard.zig) translates its key
codes.

**Compatible framebuffer apps.** On macOS and Linux, the emulator sets
`CARDPUTER_FB` to the framebuffer path and `CARDPUTER_INPUT` to the pipe
that carries key events. The kit can also read these variables when another
program starts a Qubix app. This interface always uses the device resolution.

## From a key to a frame

![The emulator sends key events to the app on standard input. The app renders a frame into the framebuffer file, and the emulator displays it.](pictures/how-it-works.svg)

Say you click **fn** and then **F** on the device skin.

1. The emulator finds the key under the pointer.
2. Fn is a sticky modifier: it applies to the next key only. On the Fn layer, F is "up".
3. The emulator writes `key down up` to the standard input of the app. When you release the mouse
   button, it writes `key up up`.
4. The app handles the event and moves the selection.
5. It renders a new frame and writes it into the framebuffer file.
6. The emulator polls that file about 60 times a second and finds the new frame.
7. It enlarges the frame to the pixels of your monitor.
8. It displays the frame on the skin.

## The framebuffer

A framebuffer is memory that holds one frame: the colour of every pixel on the display. On the device,
Linux provides it as a device file. In the emulator it is a regular file, and the environment variable
`QUBIX_FRAMEBUFFER` has its path.

The format is **RGB565**, as on the device: 16 bits per pixel, little-endian, with 5 bits for red, 6 for
green and 5 for blue. A frame at the resolution of the device has 320 x 170 x 2 = 108,800 bytes.

## The event protocol

Events are lines of text on standard input. The protocol is text because it works the same on macOS,
Linux and Windows, it shows up readable in a log, and you can type it.

| Event | Meaning |
| --- | --- |
| `key down enter`, `key up enter` | a key is pressed and released |
| `key down ctrl+c`, `key down ctrl+shift+tab` | a key with modifiers, in the order `ctrl+`, `alt+`, `shift+`, `sym+`, `fn+` |
| `key down shift+a` | Shift with a letter: the app gets `A`, with Shift set, so a text field types the capital |
| `key down sym+!` | a key typed with Sym: the app gets the character of the Sym layer, with Sym set |
| `key repeat enter` | a held key that the keyboard sends again: a press with `repeat` set |
| `battery 82`, `charging on`, `plugged on` | the battery, whether it takes current, and whether the device is on the charger |
| `wifi 3` | signal strength, 0 to 4; 0 is off |
| `clock 14:07`, `date 2026-12-18` | the time and the date, sent every minute |
| `uptime 192` | minutes since the start of the device |
| `cap lora` | the cap that is plugged in |
| `theme orange` | the theme |
| `scale 2` | the [render scale](#the-render-scale) |
| `tick 100` | 100 ms have passed |
| `focus off`, `focus on` | the app has left the front, or is back in front. Out of the front it draws nothing and gets no keys, but its ticks go on |
| `hold esc 900`, `hold tab 900`, `hold off` | Esc or Tab has been held for 900 ms, longer than a tap: the kit draws a notice over the app until the key acts at 3 s or comes up |
| `modifiers shift sym`, `modifiers none` | the modifier keys that are down now, for a screen that shows them, such as the keyboard lessons. An app that wants them has `pub fn modifiersChanged(self: *App, modifiers: kit.Modifiers) void`, in Zig only. Fn is the field `function`. Out of the front it isn't called, so set your copy to `.{}` in `focused`. A `kit.MenuApp` doesn't pass it on to its pages |
| `screenshot saved`, `screenshot failed` | Fn+J has saved what the screen shows, or couldn't: the kit says so over the app for 1.5 s |
| `level volume 60`, `level muted 60`, `level brightness 60` | an orange key has set the volume or the brightness: the kit shows it over the app for 1.5 s |
| `sync` | the app writes `sync 16` or `sync none` to standard output once its frame shows every event before it, with the tick interval it asks for |

With `QUBIX_CLOCK=manual` time passes only with `tick` events. Tests use this and `sync`
to get the same frames every time.

An app writes two lines on its standard output: the answer to `sync`, and `example done`
when it reports its [tour example](#the-walkthrough-on-the-device) done.

[event.zig](../kit/event.zig) is the reference. This opens the first tile without the emulator:

```sh
zig build
touch frame.rgb565
printf 'battery 82\nkey down enter\n' | QUBIX_FRAMEBUFFER=frame.rgb565 zig-out/bin/qubix-system
```

`frame.rgb565` then contains the last frame.

## The render scale

| ![Part of the home screen with smooth text](pictures/resolution-monitor.png) | ![The same part with visible pixels](pictures/resolution-device.png) |
| --- | --- |
| **monitor:** rendered at the resolution of your monitor | **device:** the 320 x 170 pixels of the real display, enlarged |

Apps use **logical pixels**: the display always has 320 x 170 of them. The render scale says how many
real pixels one logical pixel covers in each direction. On the device it is 1.

The emulator asks for a larger scale, so that text is rendered at the resolution of your monitor
instead of being enlarged afterwards. At scale 2 a frame has 640 x 340 pixels, and the emulator
recognises the scale by the size of the file.

You choose between the two in the [side panel](#the-side-panel), under **resolution**. **device** sets the scale back to 1
and enlarges the frame instead. This shows
every pixel that the device has. Use it to check a layout before you trust it.

In both modes the emulator enlarges by whole numbers only. Any other factor would blur the frame, which
is why the zoom levels depend on the pixel density of the monitor.

## Font rendering at this size

A font stores glyphs as outlines. To display one, the outline is *rasterised*: each pixel gets a value
for how much of it the outline covers. At 8 x 14 pixels per glyph, strokes are 1.4 pixels wide and rarely
match the pixel grid.

![The letter a as an outline, anti-aliased, and hinted to one bit](pictures/letters.png)

- **Anti-aliasing** keeps the partial coverage as intermediate colours. The shape is right. Enlarged, the
  edges look blurry.
- **Hinting** moves the outline onto the pixel grid. With one bit per pixel the result is sharp, but the
  glyphs are distorted.

We use anti-aliasing, blended in linear light so that thin strokes keep their weight. A pixel of the device
is only about 0.13 mm wide, so the soft edges should be hard to see there. We still have to check that on
the real display.

[font.py](../scripts/font.py) rasterises the font once for every scale, so the kit needs no font library
at run time.

## How an app works

An app implements two functions:

```zig
pub fn handleKey(self: *App, event: kit.KeyEvent) kit.Action
pub fn view(self: *const App, b: kit.Builder) kit.Screen
```

The runtime of the kit does the rest. It waits for an event, passes key events to the app, and then asks it
for a new frame. It is event-driven, so an idle app doesn't use the CPU.

`view` says what is on the screen, from the app's state, every frame. It builds elements with
the [`kit.Builder`](../kit/ui/builder.zig) and returns a `kit.Screen`: the title, one body,
the hints and any layers, such as a question. The runtime clears the canvas with the theme's
plain background, calls `view`, then lays out and paints the screen it returned. Nothing is
kept between frames, and nothing is allocated: the elements of a frame live in a fixed
buffer. An app that shows a theme of its own, as Settings does with one just chosen, calls
`b.useTheme` before it builds anything, since a selected row takes its look from the theme.
`kit.ui.draw` draws a whole frame of an app with `view`, as the runtime does; the snapshots
use it to show an app outside the runtime.

<!-- from ../kit/ui/tests.zig -->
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
[Counter and Tools examples](../kit/examples/tools) show both: one counter screen on its
own, and two of them inside a menu, each with its own count.

The older form of `view` takes a `*kit.Ui` and returns nothing: `ui.title`, `ui.hint` and
`ui.add` say the same things one call at a time. The kit draws both forms with the same
layout and painting. Most built-in apps and the demos of the catalogue still use it. **In a new app, return a
screen**, as the starters do in every language. This is the older form in C++, Rust and OCaml,
with `names` and the list's state kept by the app. The comment in each view says how the
program sets it when it starts. The kit's tests build the Zig view and each template's tests
build its own, so the code here keeps compiling:

<!-- from ../templates/cpp/test/wrapper.cpp -->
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

<!-- from ../kit/bindings/rust/src/lib.rs -->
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

<!-- from ../templates/ocaml/test/test_catalogue.ml -->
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

The body goes into the content box of the [standard screen](design.md#layout-and-components),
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
Counter, from the [examples](../kit/examples/tools), with a stepper in its row and a reset
question:

<!-- from ../kit/examples/tools/screens/counter.zig -->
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

<!-- from ../kit/examples/tools/screens/preferences.zig -->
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

<!-- from ../kit/examples/tools/app.zig -->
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
[turn as on Home](design.md#pages-that-turn-as-on-home), with L and M too.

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

The cube on the [lock screen](design.md#lock-screen) asks for 25 ticks a second while it turns, and for none while it rests.

### Actions

`handleKey` returns what to do next. Screens return the same actions as apps:

| Action | What happens |
| --- | --- |
| `.none` | the app stays |
| `.back` | leaves the screen. A menu shows its list again, and at the root the app ends |
| `.quit` | ends the whole app from any screen, so a parent passes it on |
| `.{ .open = .{ .path = program } }` | runs another program in front until it quits. `.argument` gives it a file, as Files does for Editor. `.background = true` lets it keep running when it leaves the front |
| `.{ .end = id }` | closes an open program, as the app switcher does with Backspace |

[child.zig](../kit/child.zig) runs the programs. In the emulator the events still
come to the system first: it keeps the device state, passes each line on to the app, and
sends the app that state when it starts. On Linux both read the keyboard, and the system
only watches for Esc, Tab, Fn+Tab and the
[orange keys for sound and light](#volume-and-brightness). Holding Esc for 3 s goes Home and pauses the app
(see apps in the background below); a kit app that is ended quits at the end of its input. An app that
wants to know when it leaves the front and comes back has `pub fn focused(self: *App, on: bool)
void`. An app that wants to act before the first event has
`start`; Qubix OS uses it to open the app that `QUBIX_OPEN` names. An app that opens
programs can have `resumed`, which runs each time one of them has quit: Files reads the
folder again, so a file saved in Editor shows its new size, and the system applies a theme
changed in Settings.

[Settings](../apps/settings) keeps its values in a text file of `key value` lines:
`QUBIX_SETTINGS`, or else `settings.conf` in the configuration folder that
[paths.zig](../kit/paths.zig) finds: `~/.config/qubix`, or `$XDG_CONFIG_HOME/qubix` when set,
or the one in `QUBIX_HOME` when that is set.
[settings.zig](../kit/settings.zig) reads and writes it, so the system and every app read
the same values. A save writes a new file and renames it over the old one, so a failed
save never leaves half a file. On the device every app starts with the saved theme; in the
emulator its panel chooses the theme, and a theme changed in Settings applies when Settings
quits. The levels, the radios and the power of the caps reach the hardware, as the next sections say.

What isn't in that file belongs to Linux, and each part of Settings asks the program that keeps it:

| Part | Goes through | File |
| --- | --- | --- |
| Networks | `nmcli` | [wifi.zig](../apps/settings/src/wifi.zig) |
| Bluetooth devices | BlueZ, over [D-Bus](../kit/dbus.zig) | [bluetooth.zig](../apps/settings/src/bluetooth.zig) |
| Ethernet, ADB, clock, restart | `nmcli`, `systemctl`, `timedatectl` | [services.zig](../apps/settings/src/services.zig) |
| Battery, storage, about | `/sys`, `/proc` and `fstatfs` | [facts.zig](../apps/settings/src/facts.zig) |
| Updates | `apt-get` | [updates.zig](../apps/settings/src/updates.zig) |

[change.zig](../apps/settings/src/change.zig) runs each change: first as the user, then, when that is
refused, as root with `sudo -n`, and only when that wants a password it opens the
[prompt](design.md#the-password-prompt). So nothing asks where the system already allows it. The password
of a network goes to `nmcli` on its standard input, never as an argument, which every user could read.

An update runs outside Settings, as an install of the [Store](../apps/store) does. It writes to
`~/.local/state/qubix/settings/updates.log` and holds that file's lock until it ends, so Settings can tell
later that it still runs.

In the emulator and in the tests all of this is invented, so nothing changes your computer.

### Radios and power

[switches.zig](../kit/switches.zig) switches them for Quick Controls and Settings: Wi-Fi with `nmcli radio
wifi`, Bluetooth with `rfkill` and then `bluetoothctl power on`, and the 5 V outputs with `brightness` in
`/sys/class/leds/ext_5v_out` and `grove_5v_out`. Whether they are on is read from `/sys` alone, which starts
no program.

### Volume and brightness

[device_controls.zig](../kit/device_controls.zig) reads and changes them, for the system and for
Settings. The brightness is a number in the backlight's folder in `/sys`. The volume goes through
PipeWire's `wpctl`, which takes a moment, so the screen never waits for it: the kit starts it and
looks 20 times a second whether it has ended. When changes come faster than that, as with a held
key, only the last one is still sent. Only what changed is written, so a volume of 34% stays 34%
while you change the brightness.

The stock launcher turns the backlight off to sleep. Newer versions also switch the panel off and
keep the processor at its lowest speed. Stopped at that moment, it leaves the device like that. So
Qubix OS wakes the display when it starts: it switches the panel on, gives a backlight at 0 the
brightness of `settings.conf`, and sets the processor's governor `powersave` back to `ondemand`
where it may.

At the start, and each time an app leaves the front, the system reads what the device has and
shows that, not what `settings.conf` says. PipeWire may start after Qubix OS, so a volume that
can't be read is asked for again every 2 seconds, for half a minute. Where `wpctl` or the
backlight is missing, the values are only stored. So they are in the emulator, which must not
change your computer.

The system handles the orange keys, also while an app is in front. The app gets a `level` line
instead, and its kit draws the notice, so apps in every language show it. On Linux an app reads
the keyboard itself, so its kit drops these keys. An app that shows a level, as Settings does,
has `pub fn levelChanged(self: *App, level: kit.Level) void`.

One app gets the volume keys: Keyboard, for the computer it controls. Its entry in
[apps.zig](../system/apps.zig) has `takes_volume`, and the system then opens it with
`QUBIX_VOLUME_KEYS=app`.

**The screen timeout** is there too. The system notes when a key was last used, also while an app is in
front, and looks once a second whether the time in `settings.conf` has passed. Then it writes 0 to the
backlight. Meanwhile it has the keyboard for itself, so on Linux too the first key reaches no app. It
gives the keyboard back when that key comes up. A program opened with `keeps_screen_on` starts the
time over. When Qubix ends it leaves the backlight on; stopped by `./qubix stop`, the script does that.

**Screenshots.** On Fn+J the system reads the display, the same way it gets the pictures for the app
switcher, and [screenshot.zig](../kit/screenshot.zig) writes the PNG. Then the app gets a
`screenshot` line for the notice.

| Variable | What it gives |
| --- | --- |
| `QUBIX_WPCTL` | a program in place of `wpctl`, which gets the same arguments |
| `QUBIX_BACKLIGHT` | a folder in place of the backlight, with `brightness` and `max_brightness` |

Both also work in the emulator, and the tests use such stand-ins.

### The order of Home

[layout.zig](../system/layout.zig) keeps which app is on which page. It saves the order in
`home.conf` beside the settings file, with a line for each page, one for the hidden apps and one for
the official apps that were there before Qubix:

```
# The order of Home: a line for each page, one for the hidden apps, and one for the
# official apps that were there before Qubix.
page settings, files, terminal, network, ssh, tailscale
page gps, messages, pixel-pet
hidden scope, official:camera
before official:camera
```

The file only orders apps. The system first lists the apps there are, then puts them where the
file says. An app without a place is added at the end; a built-in app goes to the page of its
kind when that still has room. Unknown names and broken lines are passed over, so a damaged file
costs the order and never an app. The system writes the file when the order changes or an app
is new, under a temporary name that it renames, as with the settings. Without the file, Home
starts with the order in [apps.zig](../system/apps.zig).

The line `before` is there also when it names no app. A file without it comes from an older version,
or there is no file yet. Then the system takes all official apps that it finds as there before
Qubix, takes them off Home and writes the line at once. So this happens only once: an official app
that comes later goes on Home, as any new app does. An app from before that you add to Home is on
a `page` line and stays there. **Reset Home** hides it again. The line can name only official apps,
so a broken one never hides another.

To go back to the first order, choose **Reset Home** in the menu of a tile, or delete the file while
the system isn't running. Without the file, all official apps there are now count as from before.

[home.zig](../system/home.zig) draws the tiles and has the menu that Tab opens. Home gets the
tap when Tab is let go, as a hold locks. While a tile is carried it works on the same layout
and keeps the one before, which Esc brings back.

[all.zig](../system/all.zig) draws [All apps](design.md#all-apps) from the same list of apps, so it has
every app whatever `home.conf` says. It sorts them by name each time it draws and keeps no order of
its own. The menu there is Home's, opened for an app of the list instead of the selected tile. The
hint bar of both screens has narrower gaps than the others (`BarSpacing.tight` in
[widgets.zig](../kit/widgets.zig)), so that Home's four hints and the page dots fit. From seven pages
on the dots don't fit, and Home shows a number, such as `3/7`.

### Official apps

[desktop.zig](../system/desktop.zig) reads the desktop entries of the
[official apps](design.md#official-apps-on-home). They are the `.desktop` files in
`/usr/share/APPLaunch/applications`, in the format of the
[Desktop Entry Specification](https://specifications.freedesktop.org/desktop-entry-spec/latest/):

```
[Desktop Entry]
Type=Application
Name=Tide Table
Exec=/opt/tide/tide --now
Categories=Education;
Terminal=false
```

- `Exec` is split into the program and its arguments as the specification says. No shell sees it.
  Codes for files to open, such as `%U`, are left out.
- Entries with `NoDisplay=true` or `Hidden=true` don't show. A broken one is left out, and the log
  says why.
- The system reads the folder at its start. When an app leaves the front it looks at the folder's
  modification time, and reads the entries again only when that has changed.
- `Icon` names the app's picture: a path from `/usr/share/APPLaunch`, the name of a file in its
  `share/images`, or an absolute path.
- In `home.conf` such an app is `official:` and the name of its file, such as
  `official:tide-table`. An installed app can't have a name that starts with `official:`.

`QUBIX_DESKTOP_ENTRIES` names another folder. Only Linux reads the usual one. The programs start in
the folder above the entries. An app with `Terminal=true` runs as a command in Terminal.

**Pictures.** The picture is a PNG file, read together with the entries.
[png.zig](../kit/png.zig) reads it row by row, and [picture.zig](../kit/picture.zig) shrinks it to
28 by 28 pixels, each the average of the area it covers. It keeps one byte of brightness and one of
opacity for each pixel: 1568 bytes for an app, and 147 KB for 96 of them. The system has room for
two such sets, as Home still shows the old list while the next is read. The colours come from the
theme while drawing (`Tones`). The brightness is spread over the whole range first, without the
darkest and the brightest 2 percent.

The files come from anyone, so the reader checks every length and checksum. It takes 8 or 16
bits a channel, and palettes of 1 to 8 bits, up to 512 by 512 pixels and 256 KB. It refuses interlaced
pictures, and data that is broken or longer or shorter than the picture. Then the tile has the icon
for the app's categories, and the log says why. Built, tested with pictures made in the tests, and
tried on the device with the official apps there.

The kit runs the others as **foreign** programs (`Program.foreign`,
[child.zig](../kit/child.zig)). Such a program draws and reads the keyboard by itself. It gets no
pipe, so it hears of no focus, hold or level. `frontForeign` has all that the system's keys do to it:

- Holding Esc sends SIGTERM to its process group, and SIGKILL a second later if it is still there.
- Holding Tab, and Fn+Tab, stop the group with SIGSTOP. The system takes the keyboard at that
  moment, so no key waits in the program's queue. SIGCONT continues it, after its last picture is
  back on the display.
- With another app in front the system can't take the keyboard, and keys would wait. So `open` ends
  a paused foreign program before it opens another one.
- A program that runs as root can't be paused or ended by the system. It keeps the front until it
  quits.

An app that opens programs can have `pub fn failed(self: *App, failure: kit.Failure) void`. It runs
when a program couldn't start, and when a foreign one ended with an error within 2 seconds. Home shows
its message there.

Built, tested with shell scripts as stand-ins, and tried on the device: the official apps of the
stock system, and the unchanged sample app of the official C++ template. That one showed on Home with
its picture, opened, took its keys, paused under the lock, went on, and ended with a held Esc
(Dec 22, 2026).

### Removing an app

**Built. Tested with stand-ins for `sudo`, apt and dpkg, and the jobs also for real in a container with
Debian 13 on arm64. On the device it was tried up to the password, which comes after about 18 seconds:
`apt` is slow there.** What the user sees is in the
[design](design.md#remove). [removing.zig](../system/removing.zig) has the screens over Home and All
apps, [removal.zig](../system/removal.zig) the jobs, and [repack.zig](../system/repack.zig) makes the
copy of an official app.

A job runs beside the screen in these steps. Until apt starts, Esc or an error leaves
everything as it was.

1. **Look.** `dpkg-query --search` finds the package that owns the app's desktop entry. There
   is no Remove when no package or more than one owns it, when the system needs the package, or when the
   package has the program or the service of the stock launcher. It happens when the menu opens, and took
   about 15 ms in the container.
2. **Simulate.** `apt-get -s remove` says what would go. When that is more than the one package,
   the job stops and names the others.
3. **Copy**, unless the app came after Qubix and the Store has it. That is looked up when the menu opens, in
   the list that the Store keeps at `~/.local/state/qubix/store/registry.json`. dpkg knows the package's files, fields,
   scripts and checksums. `tar` packs the files with owners, modes and links, `gzip` compresses
   them, and the job writes the `.deb`. The disk needs twice the size of the app, and 16 MB more.
4. **Check the copy.** `dpkg-deb` reads it back. Its name, version and architecture must be
   right, each file must be in it, and the checksums must match. A settings file of the package may
   differ from its checksum: the copy keeps what you wrote. When a file of the app is missing or
   was changed, the job stops and nothing is removed.
5. **Remove.** `apt-get remove` runs as in the [Store](../apps/store). Settings files stay, as
   always with apt.

**Bring back** checks the copy, installs it with `apt-get install` and deletes it. An app that
Qubix installed is a folder in `~/.local/share/qubix/apps`. It is moved out of there and then
deleted. When that folder is a link, the job refuses.

**The copies** are in `~/.local/share/qubix/removed`, and only the user can read them:

```
removed/tide-table/copy.deb      the package
removed/tide-table/app.desktop   the desktop entry, up to 32 KB
removed/tide-table/picture       the picture that the entry names, up to 256 KB
removed/tide-table/info          name, version, size and SHA-256 checksum
removed/tide-table/busy          there while apt works on the package
removed/.work/                   logs, and copies that aren't finished
```

A finished copy moves into its place in one step. apt has a process group of its own, so it goes on
when Qubix quits or crashes. The next start clears `.work`. For a copy that is still marked
`busy` it looks at what dpkg says: when the package is installed the copy goes, and otherwise it stays.
A folder that isn't a whole copy is left out of the list, and the log says why.

**What runs as root.** Two programs, through `sudo -n` and with a list of arguments. No shell
sees a name, and a package's name must follow Debian's rules before it is used.

| Program | Why | What limits it |
| --- | --- | --- |
| `apt-get remove` and `apt-get install` | only root changes packages | the name comes from dpkg, and the copy is checked right before |
| `tar`, only when the user can't read a file of the app | such as a rule in `/etc/sudoers.d`, with the mode 0440 | it gets the paths of those files alone, from dpkg's list, which only root can write |

- Everything else runs as the user: dpkg-query, the simulation, packing the other files, and writing and checking
  the `.deb`.
- `tar` writes to a file that the job has opened already. So root opens no path in the user's
  folders and needs no temporary folder.
- Each folder on the way to such a file must belong to root, and nobody else may write in it.
  Otherwise a program could put a link there and have root read another file. The job looks at them again after
  the password. `tar` stores a link as a link and doesn't follow it.
- The desktop entry gives root nothing: its path only finds the package, and its picture is read as the user.

**What this doesn't stop.** The copy is in the user's folder. A program that runs as the user could
replace it, checksum and all, before Bring back installs it as root. The checks find damage and
mistakes, not an attack. The same is true of a package that the Store downloads. Such a
program can also use `sudo` itself while `sudo` remembers the password.

### The programs of the built-in apps

The apps that come with the system live in `apps/<name>`, such as
[Calculator](../apps/calculator), and build on their own there. The root build also makes
each one as `qubix-<name>` beside `qubix-system`, which runs it from its Home tile in the
same way. A built-in tile without its program still shows a placeholder.

The demos come along the same way: `qubix-catalogue` is the app in `templates/zig`, and
`qubix-christmas-tree` is built by cargo. Home shows a demo only when its program is there, so
a build without Rust leaves the tree out and says so. For the device Rust needs its library
once: `rustup target add aarch64-unknown-linux-gnu`. A release for Windows has no tree. Without the
demo's program, an app of the same name that you installed shows with the installed apps.

Apps that read Linux
files, such as [Network](../apps/network), take `QUBIX_LINUX_ROOT`: a folder that stands in for
`/`, so the emulator can show simulated files such as `apps/network/sample`. [GPS](../apps/gps)
reads the cap's receiver, or with `QUBIX_GPS` another serial port, or a file of NMEA sentences
that it plays back a second at a time. The apps for hardware the emulator doesn't have use samples, chosen by variables:

| Variable | App | What it gives |
| --- | --- | --- |
| `QUBIX_WIFI_SCAN` | Network | a file in the format of `iw dev wlan0 scan` |
| `QUBIX_TAILSCALE_SAMPLE` | Tailscale | a folder of `tailscale` outputs, such as `apps/tailscale/sample` |
| `QUBIX_LORA_SIM` | Messages | `peer` for a peer in the app that texts, talks and says back what you say, or a folder that two copies share |
| `QUBIX_LORA_FAULTS`, `QUBIX_LORA_REGION` | Messages | loss, late packets and a busy channel, such as `loss=20,late=500,busy=10`; the region |
| `QUBIX_NFC_SIM` | NFC | a folder of tag images, such as `apps/nfc/sample/tags`; `t` taps |
| `QUBIX_RADIO` | Listener | a recording of signal strengths, such as `apps/listener/src/sample.rec` |
| `QUBIX_SSH_PINS` | SSH | the file of pinned hosts |
| `QUBIX_LANGUAGE` | Python, OCaml, Rust, Go | the language, which otherwise comes from the program's name |
| `QUBIX_IR_SIM`, `QUBIX_IR_SENT` | Infrared | recorded timings to learn from; a file that records what is sent |
| `QUBIX_AUDIO_IN` | Recorder, Scope, Messages | a WAV file, `tone:440`, `tone:440:clip`, `tone:220:bursts` or `silence` |
| `QUBIX_AUDIO_OUT` | Music, Recorder, Tracker, Messages, Radio | the player to use, `pacat`, `aplay`, `play` or `afplay`, or `none`/`off` for silence |
| `QUBIX_WHISPER`, `QUBIX_WHISPER_MODEL` | Recorder | the speech-to-text program and its model |
| `QUBIX_MUSIC` | Music, NFC | another Music folder |
| `QUBIX_HEADPHONES` | Music | a file that says `1` while headphones are plugged in, and `0` when not |
| `QUBIX_WPCTL` | Music | the program that mutes another device, instead of `wpctl` |
| `DBUS_SYSTEM_BUS_ADDRESS` | Music | a D-Bus to look for BlueZ on, instead of the invented device |
| `QUBIX_ELEMENTS` | Satellites | a file of elements to use instead of the fetched ones, or `sample` for invented satellites |
| `QUBIX_CURL` | Satellites | the program to fetch with, instead of `curl` |
| `QUBIX_ADSB` | Aircraft | a file of messages in the format of `rtl_adsb`, or `sample` for invented aircraft |
| `QUBIX_RTL_ADSB` | Aircraft | the program that runs the receiver, instead of `rtl_adsb` |
| `QUBIX_SDR` | Radio | `sample` for an invented band, which the emulator shows by itself |
| `QUBIX_RTL_TCP` | Radio | the program that runs the receiver, instead of `rtl_tcp` |
| `QUBIX_CAMERA` | Camera | `scene` for a drawn test scene, a PNG file, `rpicam` or `/dev/videoN` |
| `QUBIX_STORE`, `QUBIX_STORE_URL` | Store | a catalogue folder such as `apps/store/sample/store`, or its web address |
| `QUBIX_STORE_OFFICIAL` | Store | another official catalogue: a file such as `apps/store/sample/official/registry.json`, or a web address |

The settings file keeps lines it doesn't know, such as `store-url` or `speech-model`, when
Settings saves it, so apps can keep their own settings there.

### Helpers for apps

What several apps need is in the kit once, tested there:

| In the kit | What it does |
| --- | --- |
| `kit.Command`, `kit.Job` ([command.zig](../kit/command.zig)) | Runs a program beside the app. A `Command` is read and written a little on each tick, never waiting, and `stop` ends it, as arecord or rpicam-vid need. `room` says whether a write would wait, for a player that takes sound at its own pace. A `Job` runs a command to its end within a time limit and keeps its output, as `iw dev wlan0 scan` needs; `finished` says once that it has ended, and how. |
| `kit.paths` ([paths.zig](../kit/paths.zig)) | Where an app keeps its files: `config("infrared.conf")` in `~/.config/qubix`, `state("editor")` in `~/.local/state/qubix`, `data` in `~/.local/share/qubix`, `music()` for the user's Music folder, and `home()`. `XDG_CONFIG_HOME` and `XDG_STATE_HOME` move them; `QUBIX_HOME` replaces the home folder for both, so a try with sample files never touches the real one. |
| `kit.time` ([time.zig](../kit/time.zig)) | Local time. A `Zone` comes from `TZ` or `/etc/localtime`: a list of changes, and the POSIX rule for the years after it, such as `CET-1CEST,M3.5.0,M10.5.0/3`. `zone.local(seconds)` gives a `DateTime`, for file names and dates. The clock of the status bar uses it too. |
| `kit.audio`, `kit.wav` ([audio.zig](../kit/audio.zig), [wav.zig](../kit/wav.zig)) | Sound through the system's programs. `audio.Input` reads the microphone through PipeWire's parec, or else arecord, or what `QUBIX_AUDIO_IN` names; `audio.Output` streams samples, mono or stereo, to pacat, or else aplay, or sox's play, writes clips for afplay, or plays a WAV file, as `QUBIX_AUDIO_OUT` chooses. `wav` reads and writes 16-bit PCM files. |
| `kit.dbus` ([dbus.zig](../kit/dbus.zig)) | A client for D-Bus, over which Linux's services such as Bluetooth take calls. It also answers calls to objects of the app: `answerFrom` gives their properties, and `replyWithFile` passes an open file. See how [Music](#music) and [Keyboard](#keyboard-over-bluetooth-le) use it. |
| `kit.png`, `kit.picture` ([png.zig](../kit/png.zig), [picture.zig](../kit/picture.zig)) | `png.Reader` reads a PNG file row by row, as pixels with their opacity, up to the size the app gives it room for. Camera, Music and the system use it. `picture` shrinks one to 28 by 28 pixels and draws it [in the colours of the theme](#official-apps). |
| `kit.clipboard` ([clipboard.zig](../kit/clipboard.zig)) | The text that apps copy and paste, shared by all: `write(io, environment, text)` and `read(io, environment, &buffer)`. |
| `kit.helper` ([helper.zig](../kit/helper.zig)) | A second run of the app's own program, for a change of the system that must be put back, [as root if it needs it](#a-step-that-needs-root). |
| `kit.Password` ([password.zig](../kit/password.zig)) | The sheet that asks for the user's password when `sudo` wants it for such a step, [and what happens to it](#asking-for-the-password). |
| `kit.apt`, `kit.debian` ([apt.zig](../kit/apt.zig), [debian.zig](../kit/debian.zig)) | Runs `apt-get` as root in a process group of its own, reads its progress, and says in plain words why it failed. `debian` compares versions and reads dpkg's list of installed packages. The Store uses both, and so does [removing an app](#removing-an-app). |
| `kit.place` ([place.zig](../kit/place.zig)) | Where the user is: the last fix that GPS kept, or a place typed by hand, with the screen that sets it. See [below](#the-users-place). |
| `kit.geo` ([geo.zig](../kit/geo.zig)) | The maths of places on the Earth: distance, bearing, the direction and height at which something is seen, and reading a place from text. |
| `kit.dial` ([dial.zig](../kit/dial.zig)) | A round map with rings and compass letters, with smooth lines, for a sky or a radar. |
| `kit.rtl_sdr` ([rtl_sdr.zig](../kit/rtl_sdr.zig)) | Runs a program that uses a USB receiver with an RTL2832U, starts it again after a fault, and says in plain words what is missing. With `share`, apps [hand the receiver over](#radio). |
| `kit.spi` ([spi.zig](../kit/spi.zig)) | SPI through Linux's spidev, for the caps' radios and readers. |
| `kit.example` ([example.zig](../kit/example.zig)) | The [tour example](#the-walkthrough-on-the-device) the app was opened for: `name()` gives it, such as `camera-zoom`, or null, and `done()` reports it done. |

None of them allocates or starts a thread; a `Zone` and the buffers are the app's. Apps in
C++, Rust and OCaml get local time, the paths of files, the clipboard, SPI and the tour example
through the C interface (see below). Their own standard libraries run programs and write files, so
commands, sound and WAV stay in Zig until an app in another language needs them. When an app quits, the system
reads the installed apps again, so an app that the Store installed appears on Home at once.

#### Copying in Files

[paste.zig](../apps/files/src/paste.zig) copies or moves one entry in a task beside the screen. The app looks at
its progress on each tick; the numbers are atomic values, so nothing waits for anything.

| Step | What happens |
| --- | --- |
| Look | Before the question: is the name taken, and would a folder go into itself? Real paths are compared, past any link |
| Rename | A move first tries a rename that refuses to replace. That is all inside one file system, whatever the size |
| Count | Otherwise the bytes and entries are added up, for the bar. A pipe or a device stops it here |
| Copy | Into `.qubix-paste-` and a random number in the target folder, 128 KB at a time. After each piece it looks whether Esc was pressed |
| Finish | `syncfs` waits until the disk has it. Then a rename gives it its name, and only now does a replaced entry go |
| Delete | Only for a move, after the new name is on the disk too. If the original can't go, both stay and the screen says so |

An error or Esc deletes the hidden copy. After a power cut or a kill it stays, and the next paste into that folder
deletes it. A folder that is replaced is called `.qubix-replaced-` and a number for the moment between two renames.
If the power goes just then it keeps that name, and no paste deletes it.

Permissions and the time of the last change are copied, the owner isn't. Two names of one file (hard links)
become two files. Folders more than 100 deep are refused.

The tests make the trouble themselves. One more needs a small second file system and is skipped without it:

```sh
cd apps/files
zig test -target aarch64-linux src/paste.zig --test-no-exec -femit-bin=paste-test
docker run --rm --tmpfs /mnt/qubix-small:size=8m,mode=777 --tmpfs /work:mode=777 \
    --user 1000 -w /work -v "$PWD:/app:ro" debian:trixie /app/paste-test
```

#### Voice in Messages

Speech passes these parts. Each has a file in [apps/messages/src](../apps/messages/src).

| Part | What it does |
| --- | --- |
| `Sound` in `voice.zig` | The microphone, 8,000 samples a second, through `kit.audio`. Samples are used while Space is down, else dropped |
| `Talker` in `voice.zig` | Hands the samples to `c2enc 1300` and puts four of its frames into a packet of 160 ms. One packet waits for a clear channel; the next one takes its place |
| `codec.zig` | Runs `c2enc` and `c2dec` beside the app, and packs 4 frames of 52 bits into 26 bytes |
| `link.zig`, `frame.zig` | Adds 8 bytes, checks the airtime left and sends. Texts wait while someone talks |
| `Listener` in `voice.zig` | Plays the packets of a turn by a clock, through `c2dec` and the player |
| `screen.zig` | Decides who may talk and for how long |

The listener's clock starts with the first packet it hears. It gives the player 220 ms of silence
at once, and packet 0 is due after 160 ms, packet 1 after 320 ms, and so on. So a packet may come 160 ms later than
the first one did, and there are always 60 ms of sound left when the next ones are written.

| What happens | What you hear |
| --- | --- |
| A packet is missing when it is due | The last 40 ms again, fading out, then silence |
| It comes later | Nothing: its time has passed |
| Two or more are missing and then a newer one comes late | The turn goes on from there, a little later |
| Nothing comes for 0.6 s | The turn ends |
| The player has fallen behind, as when the speaker wakes slowly | The rest is still played, for up to 2 s more |

The tests put a stand-in in place of the codec, whose frames only keep the loudness, so every machine can check what
arrives. One test uses the real programs where `codec2` is installed and is skipped elsewhere. On macOS,
`brew install codec2` has them. To try it all on a computer:

```sh
cd emulator
QUBIX_LORA_SIM=peer QUBIX_AUDIO_IN=speech.wav cargo run
```

`speech.wav` stands in for the microphone, which only Linux gives. `QUBIX_LORA_FAULTS=loss=20,late=100,busy=10`
adds trouble.

#### Music

[Music](../apps/music) starts one `ffmpeg` for each song. It writes samples to a pipe, and
[playback.zig](../apps/music/src/playback.zig) moves them on to `pacat` on each tick. It reads about a second
ahead. The next song gets its `ffmpeg` 15 seconds before the end of this one, as a start can take seconds on
the device, so there is no gap. A pause ends the player at once and keeps the last samples, so going on starts
from what was really heard. ffmpeg may open only files and only the formats of music.

**The list.** [tags.zig](../apps/music/src/tags.zig) reads title, artist, album, track, length and the
place of the cover itself, as `ffprobe` would take too long for each song; that only gets the files whose
length it can't tell. Tags come from anyone, so every length is checked. The list is kept in
`~/.local/state/qubix/music/songs`, and later starts read only files with a new size or date. In a container
on a Mac 5000 songs took about a second the first time.

**Covers.** A PNG up to 1200 pixels a side is read in the app, and everything else by `ffmpeg`, one at a
time, within 20 seconds. [cover.zig](../apps/music/src/cover.zig) scales by averaging and never changes a colour.
48 small covers stay in memory.

**Bluetooth.** WirePlumber already plays what another device sends. Music only asks BlueZ, Linux's Bluetooth
service, over **D-Bus**, the socket on which such services take calls. `kit.dbus.Bus` connects, signs in as the
user, sends calls and gives answers and signals on a later tick; it never waits. It also takes calls: BlueZ asks the
object `/qubix/music/agent` whether a new device may pair.

| Step | What Music does |
| --- | --- |
| Enter on Bluetooth | writes the values of Discoverable, Pairable and their time limits to `~/.local/state/qubix/music/bluetooth`, then sets both for 180 seconds. BlueZ ends them itself if Music doesn't |
| A device asks | shows its name and code; the answer goes back to BlueZ |
| A service is asked for | allows the audio and remote control services only |
| Connected, stopped, left or quit | puts the four values back and deletes the file. A file that is there at the start means a crash, and is put back first |

The title, the time and the keys use BlueZ's `MediaPlayer1`. Its volume isn't touched.
[stream_mute.zig](../apps/music/src/stream_mute.zig) mutes only the stream whose name has `bluez_input`, with
`wpctl set-mute`.

**Headphones.** [headphones.zig](../apps/music/src/headphones.zig) asks the input devices for the switch
`SW_HEADPHONE_INSERT` on each tick. That the jack of the device has it is an assumption, to be checked there. Without
one, nothing pauses.

In the emulator there is no Bluetooth: Enter in the sources lets an invented laptop ask after three seconds. With an
empty Music folder the emulator has eight invented songs with tunes and covers made by the app. Songs of your
own play there if `ffmpeg` is installed.

#### The user's place

Only one program can read a serial port, or each would get a part of the sentences. So GPS writes its fix to
`~/.local/state/qubix/last-fix`, and other apps read that file: the first fix at once, then once a minute while the
place changes by 100 m or more, and every 10 minutes at rest. A file or a recording that GPS plays back is
never written. `~/.config/qubix/place.conf` has a place typed by hand, and which of the two counts.
Only the user can read either file.

#### Satellites

[Satellites](../apps/satellites) works out positions with **SGP4**, the model that published elements are made for;
[deep_space.zig](../apps/satellites/src/deep_space.zig) has its part for orbits of 225 minutes and more. It is
tested with the cases that were published with the model, to within a metre.

| File | What it does |
| --- | --- |
| [elements.zig](../apps/satellites/src/elements.zig) | reads elements as CSV or as two lines |
| [passes.zig](../apps/satellites/src/passes.zig) | finds rise, top and set, whether a pass can be seen by eye, and the Doppler shift |
| [library.zig](../apps/satellites/src/library.zig) | the satellites in memory, up to 512, each once |
| [fetch.zig](../apps/satellites/src/fetch.zig) | asks CelesTrak through `curl`, one list after another |
| [radios.zig](../apps/satellites/src/radios.zig) | the frequencies |

The search does a few satellites on each tick, so the screen never waits. A list that is less than two hours old
isn't fetched again. A new file takes the place of the old one only when it has elements in it. After a refusal or
an answer that isn't elements, a file `refused` holds back the next try for two hours, also after a restart.
With 326 real satellites the app takes 2.5 MB of memory. The search takes 0.3 s on a Mac in a container and a few
seconds on the device.

#### Aircraft

`rtl_adsb` turns the signal into lines such as `*8D4840D6202CC371C32CE0576098;`, some hundred a second
where many fly, and [Aircraft](../apps/aircraft) does the rest:

| File | What it does |
| --- | --- |
| [mode_s.zig](../apps/aircraft/src/mode_s.zig) | checks the CRC and reads one message: call sign, altitude, place, speed |
| [cpr.zig](../apps/aircraft/src/cpr.zig) | turns the short places of the messages, **CPR**, into latitude and longitude |
| [traffic.zig](../apps/aircraft/src/traffic.zig) | keeps up to 128 aircraft with their trails |
| [samples.zig](../apps/aircraft/src/samples.zig) | flies nine invented aircraft and writes their messages, so that samples pass the whole decoder |

A CPR place says only where in a zone an aircraft is. Two messages of the two kinds together give the zone (*global*),
and later one is enough, near the last place (*local*). On the ground the zones are smaller, and the user's place
chooses between them. A place that would need more than any aircraft's speed is dropped.
With 500 messages a second the app takes 1.8 MB of memory and under 1 % of a Mac's processor.

#### Keyboard over Bluetooth LE

[bluetooth.zig](../apps/keyboard/src/bluetooth.zig) makes the device a keyboard with BlueZ, over D-Bus and as the
user. **GATT** is how Bluetooth LE offers values that another device can read or subscribe to, in groups
called services. A keyboard is the HID service, `0x1812`.

| Step | What happens on D-Bus |
| --- | --- |
| Enter on Bluetooth LE | asks who owns `org.bluez`, and reads everything that BlueZ knows |
| Only for a new computer | keeps Pairable and its time limit in `~/.local/state/qubix/keyboard/bluetooth`, registers an agent at `/qubix/keyboard_agent`, which BlueZ asks about pairing, and sets Pairable for 180 seconds |
| The service | `RegisterApplication`: BlueZ asks for the objects under `/qubix/keyboard`, with the HID service, the battery if there is one, and the device information if BlueZ has none |
| Being found | `RegisterAdvertisement`. For a new computer it is discoverable and has the name with `Keyboard` after it, cut to the 29 bytes that fit; for a saved one neither |
| Music at the same time | the agent lets a device that had paired before use the services for sound. At the end a device with a `MediaTransport1` stays connected |
| A computer reads or subscribes | BlueZ passes each call on with the computer's path. Only the chosen one gets an answer; one that nobody has decided about yet waits up to 24 seconds for the user |
| A computer subscribes to a report | `AcquireNotify`: the app makes a pair of sockets and gives BlueZ one end. Each kind of report has its own |
| The session | starts once the computer wants the keyboard, the mouse and the media keys, or 1.5 seconds after it wants the keyboard. The advertisement and the agent go, and Pairable is put back |
| The end | releases, a wait of up to 0.3 seconds until BlueZ has read them, and then everything is taken back |

**One socket for one computer.** BlueZ can also send a value to every computer that has subscribed. The
app refuses that way, with the error after which BlueZ doesn't try it. So another computer that is
connected can't hear the keys.

**No key stays down.** Each socket starts with an empty report, so nothing stays from an earlier session. Losing the
front, a change of the mode and the end release everything first. If the app crashes, BlueZ takes the service away, and what
the computer then does with a key that was down is still to check with real ones.

**What real BlueZ showed.** It changes Pairable by itself when an agent comes and goes, and answers `Busy` to the
app's own change meanwhile, so the app tries again after 0.1 seconds. A connection ends the advertisement on the
air: when a computer comes that isn't the right one, the app registers it again. When a saved
computer encrypts just as BlueZ takes the connection, BlueZ can drop it after four seconds; the computer
then comes again, and the wait goes on.

**After a crash** BlueZ ends pairing itself after the 180 seconds. The next start finds the state file and
puts both values back.

Tested with a stand-in for BlueZ, and once by hand with the real one: Debian's kernel 6.12 and BlueZ 5.82
in a virtual machine, with simulated radios and a scripted laptop and phone. It covered pairing with a code
and without, a refusal, reconnecting, two computers at once, forgetting, a crash of the app, and a BlueZ that was killed in a session. That test
isn't part of the repository. In the emulator an invented laptop asks after a second.

#### Radio

`rtl_tcp` sends 1.44 million samples a second over a connection inside the device. Each is a pair of bytes, I and Q,
which together say how strong the signal is and at which angle. [Radio](../apps/radio) takes them 5 ms at a time:

| Step | Rate | What happens |
| --- | --- | --- |
| Receive ([tuner.zig](../apps/radio/src/tuner.zig)) | 1.44 MHz | starts `rtl_tcp`, tunes it 240 kHz below the station, and drops 200 ms after each change, which are still of the frequency before |
| Channel ([dsp.zig](../apps/radio/src/dsp.zig)) | 240 kHz | a filter moves the station to the middle and keeps every sixth sample. NFM and AM get a second, narrower one, to 48 kHz |
| Demodulate (dsp.zig) | 240 or 48 kHz | FM: how fast the angle turns. AM: how long the pair is |
| Sound (dsp.zig) | 48 kHz | a low-pass filter; for FM broadcast also the lowering of high notes |
| Squelch ([chain.zig](../apps/radio/src/chain.zig)) | 10 a second | compares the channel with the noise beside it |
| Play ([speaker.zig](../apps/radio/src/speaker.zig)) | 48 kHz | 200 ms wait for the player. A sample in 240 more or less keeps it so, as the clocks of receiver and speaker differ |
| Spectrum ([spectrum.zig](../apps/radio/src/spectrum.zig)) | 10 rows a second | the mean of 20 Fourier transforms of 1024 samples, in decibels above the noise |
| Seek ([seek.zig](../apps/radio/src/seek.zig)) | | looks for peaks in the spectrum, about a megahertz at a time |

[samples.zig](../apps/radio/src/samples.zig) makes the invented band: stations with tones, weaker ones beside them,
and noise. The tests send it through this chain and measure the tone in the sound: 40 dB above everything else for
FM, 30 dB for NFM and AM, and 25 dB for a weak FM station beside a strong one.

**Handing over the receiver.** An app that wants it writes its name to `~/.local/state/qubix/usb-receiver`. The one that
has it looks there four times a second, ends its program and shows `taken`. The new one waits 1.2 seconds before it
starts. When it lets go it deletes the file, and the other goes on. `rtl_tcp` takes the first signal to end
only as the end of its connection, so it is asked every 100 ms, and killed after 700. The app starts it through
`setpriv`, with which Linux ends it even when the app is killed.

**Measured** with a stand-in for `rtl_tcp` in a container with Debian 13 for arm64 on a Mac: 2.5 MB of memory, 3.6 % of
a core in front, 2 % behind another app and nothing when stopped. That is 190 million instructions for a second of signal
in front, and 105 million behind. **Estimated** from that for the device: 25 to 40 % of one core in front, and 15 to 25 % behind,
without what `rtl_tcp` and the USB port need.

#### A step that needs root

An app runs as the user, and so do the files it writes. What only root may change is done by a
**helper**: the app's own program, started a second time through `sudo -n`, which never asks for
a password. Keyboard uses one for the USB gadget:

| In the app | In the helper |
| --- | --- |
| `helper.start(io, "usb", .{ .root = true })` runs `sudo -n -- <its own path> --helper usb` | `kit.helper.serve`, the first line of `main`, runs the step of that name and refuses any other word |
| `helper.poll()` reads the answer on each tick, without waiting | `keeper.ready("3f980000.usb 0 1")` or `keeper.failed("USB port in use")` |
| `helper.end()` closes the pipe between them | `keeper.wait` returns false, and the step puts back what it changed |

The pipe also closes when the app crashes or is killed, so the way back doesn't depend on the
app. The helper has a process group of its own, so it isn't paused with an app that leaves the
front. When `sudo` wants a password the state is `refused`, nothing has changed, and the app
[asks](#asking-for-the-password).

A step can name a function that puts things right, `.recover`. The helper then runs the step in
a process of its own and waits for it. When that crashes or is killed, the helper runs
`recover`, which works from what it finds. If the helper itself is killed, the step still ends
with the app, and the next one to start looks for leftovers first.

#### Asking for the password

An app tries its step with `sudo -n` first. When that is refused, `kit.Password` asks, and
runs `sudo -S -p '' -v`: `-S` reads the password from the standard input, and `-v` only checks it and
runs nothing. Then the app runs its step with `sudo -n` again, which now works, because `sudo`
remembers the password for 15 minutes. So neither the helper nor `apt` ever gets the password, and
the helper's standard input stays what it was: the sign that the app lives.

```zig
password: kit.Password = .{},

// The step was refused.
self.password.open(io, .{}, "Installing {s} needs your password", .{title});

// In handleKey, before everything else: the prompt has every key.
if (self.password.isOpen()) {
    if (self.password.handleKey(event) == .cancelled) self.say(self.password.reason());
    return .none;
}
// In tick: sudo took the password. Run the step again, with .given = true.
if (self.password.tick(ms) == .allowed) self.start(true);
// In view, over the body and with its own hints.
if (self.password.isOpen()) self.password.show(ui, body);
```

The app also calls `leave` when it leaves the front and `close` when it ends. With `given`, a
second refusal is a failure, `sudo refused the step`, and doesn't ask again for ever.

**Where the password is.** In one buffer of the app, from the first key until Enter, Esc, or the
app leaving the front or ending; then the buffer is overwritten. `sudo` gets it through a pipe. It is
never an argument, which every user can read in the list of processes, nor in the environment, a file,
the log or the clipboard. A frame has it only after Ctrl+P. While the buffer holds text, Linux writes no
core dump of the app, a file with the memory of a program that crashed. Linux then also hides
`/proc/<pid>/environ` from the user's other programs. By that the system knows such an app, and keeps no
picture of it for the app switcher.

**What sudo remembers.** Tried with `sudo` 1.9.16 of Debian trixie. For a program without a
terminal, `sudo` ties its memory to the parent process that started it: here the app. So a second
step of the same app doesn't ask, and another app does. For a program with a terminal the memory
counts for the whole session of that terminal, so also for another app in it. **The device is
different:** its stock system sets `timestamp_type=global`. There the memory counts for the user,
so for 15 minutes every program of yours can run `sudo` without the password. `sudo -k` in
Terminal ends that at once. A system whose
`sudo` remembers nothing (`timestamp_timeout=0`) refuses the step also after the right password,
and the app says so.

> [!IMPORTANT]
> **With `./qubix push`, the program that `sudo` starts lies in your own folder.** The apps are in
> `~/qubix-dev/bin`, where every program that runs as you can replace them. Such a program could
> put its own in place of Keyboard, and the password would give root to that one. A
> program that runs as you could also imitate the prompt. The [Debian package](install.md) puts the apps into
> `/usr/lib/qubix`, where only root can write. That closes the first way.

#### Power for a cap

A cap has no power until a program turns on the 5 V of its connector. `kit.caps`
([caps.zig](../kit/caps.zig)) does that for GPS, Messages, Listener and NFC, from a list of
what each cap needs: the 5 V, pins that must be high, and for NFC an overlay, a piece of the
device tree that makes an SPI device.

```zig
var power: kit.caps.Power = .{};
power.on(io, need); // waits until the cap's chips have started
defer power.off(); // also after a crash: a helper does it
if (power.problem()) |why| ...
```

A helper holds the values while the app runs and puts back what it found. Two apps can need
the same 5 V: each holds a lock, and the last one to end puts it back. The value found is in a
file beside the lock, so it survives a helper that was killed, and the next app that uses the
cap puts it back at its end. The helper runs as the user, who may write these values, and as root only
when an overlay is missing. Nothing else is switched. In the emulator and on other systems it
does nothing.

**The self-check.** Six apps take `--check`: `qubix-gps`, `qubix-messages`, `qubix-listener`,
`qubix-nfc`, `qubix-infrared` and `qubix-keyboard`. It prints one line for each thing it finds,
such as the device file, the power, the chip's ID and the first data, and ends. It never
transmits. The [hardware tests](hardware-tests.md) use it.

**Keyboard's gadget** ([gadget.zig](../apps/keyboard/src/gadget.zig)) shares the only USB device
controller with ADB. The step makes its two functions in ADB's gadget, then unbinds it, links
them and binds it again. The way back does the same without them. It works from what is there,
not from what was done, so it also ends a change that failed half way, and a helper that was
killed itself is put right by the next one. Tested with a stand-in for the kernel's files that
fails at every step in turn, and with the real helper as root on plain files in a Linux
container, ended by its pipe, by a signal and by a kill.

A computer may miss a gadget that goes and comes back at once, as in the first try on the
device. So the gadget stays unbound for half a second. When a computer had it before and hasn't
taken it back after ten seconds, the step unplugs it once more through the controller's
`soft_connect`, and after that only writes to the log. The device's own service starts ADB's
daemon over soon after a computer has taken the gadget, which unbinds it for a moment: the step
leaves that alone for three seconds before it binds the gadget itself. All of this is still to
try on the device.

**Chinese input** has two sources of words. The kit's small dictionary,
[pinyin.zig](../kit/pinyin.zig), is in every app and answers at once. The better words come from
librime, a library for Chinese input, in a program of its own,
[`qubix-pinyin`](../system/pinyin/main.zig), so that its memory is taken once and only while
someone types Chinese.

```text
app: input_method.zig ── pinyin_client.zig ══ pinyin.sock ══ server.zig ── rime.zig ── librime.so.1
      draws, takes keys    asks, never waits    lines of text    one for all apps
```

- **The protocol** is lines of text on a Unix socket, `pinyin.sock` in `$XDG_RUNTIME_DIR/qubix`,
  which only the user can open. The app sends `spell 7<tab>nihao`, and the answer is
  `words 7<tab>5 你好<tab>2 你`: the number of the question, then each word with the letters it uses.
  `learn<tab>zhang 张<tab>yu 煜` says what the user chose. See
  [pinyin_protocol.zig](../kit/pinyin_protocol.zig).
- **The app never waits for its screen.** A question holds the whole spelling, so any program can
  answer it. The runtime draws the small dictionary's words, looks for the answer every 10 ms and
  draws again. While an answer is on its way a frame waits up to 25 ms, so that the words don't
  flash, and the next key up to 100 ms, so that a quick `1` chooses what the answer shows. After a
  slow answer nothing waits until one is quick again. A page that the user has turned doesn't change.
- **One program.** The client starts `qubix-pinyin` when a field switches to `CN` and nobody
  listens. The program goes on in a process of its own and takes a lock on a file beside the
  socket, so of two that start at once the second finds the first and ends. It ends after three
  minutes without a question, and the next letter starts it again.
- **When it fails**, the small dictionary goes on. After a crash the client starts it again and
  asks for the same spelling. After the third crash, after nonsense, or after five seconds without
  an answer it leaves the program alone for 30 seconds. The program ends itself when librime takes
  ten seconds for one question.
- **librime** is opened with `dlopen`, so Qubix builds without it. That needs the system's C
  library, so `qubix-pinyin` is the one Zig program for the device that is linked to glibc. It
  uses data that is prepared already, as in Debian's package, and never prepares any: that takes
  many times the memory. On macOS it looks for librime from Homebrew and Squirrel, and shows no notice.
  Windows and the browser have the small dictionary only.
- **Passwords.** A `TextField` from `initSecret` has its input method off, so no letter of it
  reaches the client. Terminal can't know that a program asks for a password: stay in `EN` there.

The tests run the program with a [stand-in](../system/pinyin/stand_in.zig) for librime that crashes
or is missing on demand; one more test uses librime where it is installed.
The system tells the apps it opens where the program is, in `QUBIX_PINYIN`. With
`QUBIX_CLOCK=manual` the client stays off, so tests see the same words everywhere.

**The clipboard** is one file, `clipboard` in `$XDG_RUNTIME_DIR/qubix`, which only the user can
read and which is gone after a restart. Without `XDG_RUNTIME_DIR` it is in `kit.paths.state`,
and stays there. `QUBIX_HOME` moves it there too, so a test or a try never touches the real one.
It is written whole and renamed into place, with mode 0600. It holds UTF-8 text of at most
256 KiB, the size of Editor's documents; anything else is refused, never cut, and the last text
stays. In the browser build it does nothing. Editor and Terminal use it.

The system puts `~/.local/bin` in front of `PATH` for the programs it opens, so that a program
which the user puts there, such as `yaegi`, is found. A program on a pseudoterminal, in
Terminal or a language app, starts with its signals as usual, so Ctrl+C stops it however
Qubix was started.

The language apps open their REPL on a pseudoterminal with echo off, and set prompts of their
own where the interpreter allows, so the screen knows when an entry has finished. Python,
OCaml and Go have a REPL; Rust has none, so its list has no prompt row. yaegi, Go's
interpreter, can't change its prompts, `> ` and `. `: the screen takes one as a prompt only
when the output stops right after it, at the start of a line. Its errors are single lines
that start with `eval:`, `vm eval:`, `panic:` or `runtime error:`. Ctrl+C ends yaegi, so the
screen notes that the session has ended rather than waiting for the prompt. The entry line
takes text from the kit's input method as Terminal does, and the transcript keeps wide
characters as UTF-8, wrapped by cells.

Terminal runs the shell, or the command it is given: one argument is run with `/bin/sh -c`,
several are run as a program and its arguments. A command's screen stays with its exit
status until a key. SSH and Tailscale open Terminal this way, and so do the language apps
on T. Enter in a language app runs the same command line on the app's own pseudoterminal
instead, with `sh -c`, and its output screen shows the exit status. The kit's
input method has every key first, so a word spelled in Pinyin reaches the program only as
the UTF-8 text of the chosen candidate; Fn+Ctrl+Space sends Ctrl+Space, a NUL byte. The
grid keeps a wide character in two cells, the second one empty, and draws it from the
first.

**Apps in the background.** In the emulator the system sees every event before the app in
front. It holds back Esc and Tab until it knows whether they are tapped or held. Holding
Esc or Tab, or Fn+Tab for the app switcher, takes the app out of the front: the system
sends it `focus off` and keeps a copy of its last screen from the framebuffer as the
preview. Most apps are then paused with SIGSTOP. An app that works in the background,
`background = yes` in its `app.conf` or `.background` in [apps.zig](../system/apps.zig),
keeps running. The kit's runtime draws nothing for it and drops its keys while it is out of
the front, and passes on its ticks, so GPS keeps recording. In the emulator the system
passes it the ticks and the device state, but never keys. Resuming sends SIGCONT to a paused
app, then the device state and `focus on`, which makes a kit app draw again. Backspace in
the switcher closes the input of the selected app, which ends a kit app as at the end of
its input; one that takes longer than a second is killed.

On Linux every app reads the keyboard itself. The system takes the keyboard (EVIOCGRAB)
while no app is in front, so the keys of Home or the switcher don't wait in an app's queue,
and puts the saved screen back on resuming. While another app is in front, an app in the
background still reads its keys, and its runtime drops them. Its standard input is a pipe
that carries only the focus, holds and levels. The system sets `QUBIX_CONTROL` to its own
process ID, and an app reads that pipe only when the system is its parent, so a program that
a shell in Terminal runs leaves its input alone. When an app comes back to the front it
drops the keys that arrived while it was away. The system times Esc and Tab on the same
keyboard, so the kit of an app that the system opened holds a plain Esc or Tab back, as the
system does in the emulator. It reaches the app as a press and a release when it comes up
within the hold time, 0.6 s as the system's, measured with the times Linux gives the key
events, so a slow frame can't make a tap look held. Held longer, it is the system's: the app
gets no press, no repeat and no release of it. Fn+Tab never reaches the app. With any
modifier, Shift and Sym too, Esc and Tab are other keys, such as Shift+Tab or Fn+Esc: they
reach the app at once, and the system never takes them. Key events carry `fn` for keys the Fn layer
doesn't change, such as `key down fn+tab`, and Shift for every key, such as Shift+Enter; a
letter typed with Shift is still its capital. They carry Sym for a key typed with it, such
as the `!` of Sym and 1, so the keyboard lessons can tell it from a `!` typed another way.
The device sends the Sym characters with codes of their own, so the kit reports Sym for
those codes even when a tapped Sym is no longer down, and for any key while Sym is held. The
emulator sends `sym+` with the character of the layer. Linux sends a held key again with value 2:
it arrives as a press with `repeat` set, under the name it went down with, so an app that
sends keys on, such as Keyboard, can tell a held key from a new press. The keyboard of the
device sends no repeats, so the kit makes them: 400 ms after the last key went down, then
every 33 ms until it comes up or another key goes down. Esc, Tab and the modifiers never
repeat. A keyboard that sends value 2 itself gets no repeats made. With Key repeat off in
Settings nothing repeats; an app reads that setting when it starts, when it comes back to
the front and when a program it opened, such as Settings, leaves the front. The emulator sends
`key repeat` when the key of the computer repeats, and the clicked keys of the skin never
repeat.

**External keyboards.** Each app reads the event file of the built-in keyboard by itself, and official apps
know no other. So the system reads the keyboards over USB and Bluetooth in a task beside the screen
([external_keyboards.zig](../system/external_keyboards.zig)), turns each key into the code that the built-in
keyboard sends for it, and writes that into the built-in keyboard's event file. Linux passes it on to whoever reads
that file. The built-in keyboard has a code for each symbol, so Shift+1 becomes the code of `!`, with Shift lifted
while it goes down. Repeats are left out, since the kit makes them.
The task sleeps in `poll` until a key comes, a device is added (inotify on `/dev/input`) or the
settings file changes. It takes devices on the USB or Bluetooth bus that have every letter, Enter and Space, and the
media keys that belong to one. It takes each for itself (`EVIOCGRAB`). When a keyboard goes away, its keys that are
down are let go. In the emulator the task doesn't run.

Each press has one owner. The runtime passes an app a key's repeats and its release only
after it passed the press ([held_keys.zig](../kit/held_keys.zig)), so the Enter that opened an
app, or a key held while a program it opened was in front, reaches the app again only as a
new press. Leaving or coming back to the front forgets every key. Inside an app, a change of
screen hands the keys that are down over with `kit.HeldKeys`: their repeats and their release
are dropped, and the screen that had them can get their releases at once to end what they
started, as a demo under the catalogue's help does. A fresh press always goes through, so a
release that never came can't swallow the next press. Lists, tabs and the app switcher move
while a key repeats, but open, close or go back only on a fresh press, and leave keys with
Ctrl or Alt to the app's shortcuts. A text field that loses focus (`leave`) drops its
unfinished word and the key its input method was holding.

**Help on Fn+H.** The runtime gives every key and every frame to the kit's help first
([help.zig](../kit/ui/help.zig)). Each frame of the Ui leaves its hints there, so Fn+H can list
them for any screen without a word from the app. An app adds the keys that have no hint while it
builds the screen, and says when a screen handles Fn+H, the key `.help`, itself:

```zig
b.help(&.{ .{ .key = "ctrl+s", .action = "save" }, .{ .key = "ctrl+z", .action = "undo" } });
b.ownHelp(); // this screen shows a guide of its own on Fn+H
```

The help draws the app first, so what shows is always the current screen's, in the theme it was
drawn in. When it opens, the app gets the releases of the keys that are down, and when it
closes, the keys still down stay with the help, as in any change of screen. Meanwhile the app
gets its ticks and no keys. A screen without the Ui calls `kit.help.offer(context, &hints,
&others)` in `render`, as Home and the games do; if it doesn't, it gets Fn+H itself. `kit.help.open()` in
`handleKey` opens the help with another key, as the Key hints demo does with Enter.

Installed apps live in `QUBIX_APPS`, or else `~/.local/share/qubix/apps`, the same place on
the device and on a computer. Each has its own folder with `app.conf`, `icon.txt` and the
program, called `app`. [installed.zig](../system/installed.zig) reads up to 96 of them, together with
the [official apps](#official-apps), when the system starts and after an app quits.

`context` contains the theme and the device status. An app never uses a literal colour. It uses a
[colour role](design.md#themes) such as `theme.main` or `theme.highlight`, and the theme file defines the colour. A new theme is
therefore a new text file, like [default.theme](../kit/assets/themes/default.theme).

### Component reference

Each public component of the kit, with its defaults, who keeps its state, what it answers, its
keys and hints, and its limits. Each piece of code in a row is copied from a file the row links
to, and `dune test` in [scripts/qubix](../scripts/qubix) checks that it still is there, and that
every component of the Ui and every control state has a row. The C++, Rust and OCaml bindings have
the same parts under the same names in their own case, such as `move_by` and `List_state`.

**States.** The app keeps each one in its own state, passes it the keys and decides what a
change does, such as saving a setting. Each takes only the keys it has bindings for and gives
the rest back, so Esc and Ctrl+C stay the screen's. Its hints come from the same bindings, so a
remap moves the hint too.

| State | Defaults | Answers | Keys and hints | Limits |
| --- | --- | --- | --- | --- |
| [`ListState`](../kit/ui/keys.zig) | `selected: usize = 0`, `rows: usize = 0` (every row shows), `scroll: Scroll = .last_row`, `wrap: bool = false`, `typing: bool = false` | `select: usize`, `confirm: usize` or `cancel`, or null when nothing changed; `moveBy` moves by a page and stops at the ends | `.group(.up, .down, "select")`, `.open = .press(.enter, "open")`, `.back = .press(.esc, "back")`: f/x select, ent open, esc back. F/X repeat; with `typing` only the arrows move. No hint to move or open in an empty list | Its own none. Through the [C interface](../kit/include/qubix.h) a list takes `QUBIX_MAX_LIST_ITEMS = 512` rows at once: build a long one with `qubix_ui_list_window` |
| [`TabsState`](../kit/ui/keys.zig) | `selected: usize = 0`, `wrap: bool = true`, `vertical: bool = false`, `disabled: bool = false`, `pages: bool = false`, `typing: bool = false` | `select: usize`, or `disabled` for a key that would have moved it | `.group(.previous, .next, "switch")`: z/c switch, or F/X when `vertical`. With `pages` also `.group(.previous, .next, "page")`: l/m page, with or without Fn, and a held key stops at the ends. With `typing` only the arrows, Page Up and Page Down move. No hint while disabled or with fewer than two | `QUBIX_MAX_LABELS = 32` labels through the [C interface](../kit/include/qubix.h) |
| [`SliderState`, `StepperState`](../kit/ui/controls.zig) | `min: i32 = 0`, `max: i32 = 100`, `step: i32 = 1`, `disabled: bool = false`; `init` starts a value outside the limits at the nearest one | `.changed`, `.used` at a limit or while disabled, `.ignored` | `.less = .repeatable(.left, "-")`, `.more = .repeatable(.right, "+")`: z -, c +, both repeat. No hint while disabled | A value of `i32`; a step saturates |
| [`SwitchState`, `CheckboxState`](../kit/ui/controls.zig) | `value: bool = false`, `disabled: bool = false` | `.changed`, `.used` while disabled, `.ignored` | `.toggle = .press(.enter, "toggle")`: ent toggle, once for each press. No hint while disabled | None |
| [`ChoiceState`](../kit/ui/controls.zig) | `value: usize = 0`, `wrap: bool = true`, `disabled: bool = false`; the labels must last as long as the state | `.changed`, `.used`, `.ignored` | `.group(.previous, .next, "choose")`: z/c choose. No hint while disabled or with fewer than two | None |
| [`TextField`](../kit/text_field.zig) | `limit: usize = capacity`, `wrap: bool = false`, English input | `pub const Outcome = enum { ignored, used, changed };` | Characters and Space type, Backspace and Delete remove, Fn+Z and Fn+C move, Ctrl+Space switches to Pinyin and back, unless the field is from `initSecret`, for a password. Its hints replace the screen's while a word is spelled | `pub const capacity = 256;` bytes, and `pub const max_fields = 8;` fields drawn in a frame ([paint.zig](../kit/ui/paint.zig)) |
| [`Confirmation`](../kit/ui/confirmation.zig) | `default_choice: Choice,` with no default: each caller names it; `order: Order = .cancel_first`, `escape: Choice = .cancel`, `confirm_disabled: bool = false` | `pub const Outcome = enum { pending, cancelled, confirmed };`. The app keeps it while it is open, and it takes every key | `.group(.previous, .next, "move")`, `.choose = .press(.enter, "choose")`, `.escape = .press(.esc, "")`: z/c move, ent choose, and esc with the escape answer, such as esc keep. Only a key pressed while it is open counts | Esc's hint keeps `escape_hint: [16]u8 = undefined` bytes of the answer |
| [`Form`](../kit/ui/form.zig) | The first field has the focus; each field starts as declared | `pub const Event = union(enum) { ignored, used, changed: Name };`. The form keeps the controls; the screen decides when to apply a change | `.group(.previous, .next, "field")`, `.tab = .press(.tab, "")`: f/x field, then the focused control's hints. Only the arrows move while a text field has the letters | Fields are declared at compile time: `"a form needs a field"` |
| [`Navigation`, `MenuApp`](../kit/ui/navigation.zig) | `current: ?Id = null`: the home, or the menu, has the screen; `screens: Screens = .{}`, one state for each page | `handleKey` gives what is left of the open page's action, or null for the home's key. Back closes the page, from a key or a tick | MenuApp: `.relabel(.back, "quit")` on the list's keys: f/x select, ent open, esc quit. A closed page gets no time | Pages are declared at compile time |
| [`Bindings`](../kit/ui/bindings.zig) | `repeats: bool = false`: a `.press` acts once for each press, a `.repeatable` also while held | `match` gives the action of the first binding a key acts on, or null | `remap` moves a key and its hint, `relabel` and `group` change only the hint | `pub const max_hints = 8;` hints |
| [`HeldKeys`](../kit/held_keys.zig) | Follows no key | `filter` gives a key, or null for one pressed before; `handOver` gives the releases of the keys still down | None of its own | `pub const capacity = 8;` keys at once; the oldest goes |

**Components.** They only draw: the app keeps what they show, such as a list state or a
bool, and they take no keys. Past a limit the rest is left out, and the log of a development
build says which limit and where.

| Component | Defaults | What it shows | Limits |
| --- | --- | --- | --- |
| [Every component](../kit/ui/ui.zig) | Laid out by the kit, in the theme's roles | What its arguments say | `pub const max_elements = 256;` elements and `pub const max_bytes = 8192;` bytes of text in a frame |
| [`ui.list`, `ui.listWindow`, `ui.listRow`](../kit/ui/components.zig) | `scroll_bar: bool = false`, `compact: bool = false`, `dense: bool = false`, `disabled: bool = false`; a row's `value: ?[]const u8 = null`, `icon: ?icons.Icon = null` | A `ListState`'s rows in view; `listWindow` takes only those rows and the number of all | Rows through the C interface, as `ListState` |
| [`ui.tabs`](../kit/ui/components.zig) | `style: TabStyle = .plain` | A `TabsState`'s choice; counts beside the labels | Labels, as `TabsState` |
| [`ui.menu`](../kit/ui/menu.zig) | None | Actions as compact rows, a `TabsState`'s focus selected, muted when `state.disabled` | Labels, as `TabsState` |
| [`ui.select`](../kit/ui/select.zig) | `open: ?*const keys.TabsState = null, disabled: bool = false` | The saved choice; while open, a menu in a layer of its own | Labels, as `TabsState` |
| [`ui.button`](../kit/ui/components.zig) | `primary: bool = false, disabled: bool = false` | A label | None |
| [`ui.checkbox`](../kit/ui/components.zig) | `checked: bool = false, mixed: bool = false, disabled: bool = false` | A checkbox state's value, or mixed | None |
| [`ui.radio`](../kit/ui/components.zig) | `chosen: bool = false, disabled: bool = false` | One choice; a vertical `TabsState` keeps which | None |
| [`ui.toggleSwitch`](../kit/ui/components.zig) | `label: []const u8 = "", disabled: bool = false` | A switch state's value | None |
| [`ui.slider`](../kit/ui/components.zig) | `disabled: bool = false` | A percentage, `@min(percent, 100)`, such as a slider state's | None |
| [`ui.progress`](../kit/ui/components.zig) | `caption: []const u8 = "", muted: bool = false` | A percentage of known work | None |
| [`ui.spinner`](../kit/ui/components.zig) | None | Running or still, at an angle the app turns on its ticks | None |
| [`ui.badge`](../kit/ui/components.zig) | `dot: bool = false, disabled: bool = false` | A count; nothing at 0 | `"99+"` above 99 |
| [`ui.keyBadge`](../kit/ui/components.zig) | None | A key as the hint bar shows it | None |
| [`ui.emptyState`](../kit/ui/components.zig) | `detail: []const u8 = ""` | What an empty list says | None |
| [`ui.input`](../kit/ui/components.zig) | None | A `TextField`; `ui.focus = field;` gives it the candidates and a word's hints | Fields, as `TextField` |
| [`ui.scrollBar`](../kit/ui/components.zig) | None | The part of a long list in view, and nothing when every row shows | A thumb of `@min(height, @max(6, @divTrunc(height * visible, total)))` pixels |
| [`ui.tile`](../kit/ui/components.zig) | None | An icon and a name, as on Home; `.size(102, 62)` | None |
| [`Marquee`](../kit/marquee.zig) | `elapsed_ms: u32 = 0` | `offset(hidden)`, how far a line that is too long has moved, and `tickInterval(hidden)`, null when it fits | Rests 1 s at each end, 30 pixels a second between; `restart` it for another line |
| [`ui.pair`, `ui.descriptionList`](../kit/ui/components.zig) | `label_width: ?i32 = null, selected: bool = false`; a list's `selected: ?usize = null` | Labels and values in two columns | Pairs, as labels through the C interface |
| [`ui.selectable`, `ui.selectableTile`, `ui.selectedRole`](../kit/ui/components.zig) | None | The selected look on a box of the app's own, filled or framed as the theme says | None |
| [`ui.accordion`](../kit/ui/accordion.zig) | `selected: bool = false, disabled: bool = false` | A header, and the body when open | None |
| [`ui.alert`](../kit/ui/alert.zig) | `failed: bool = false` | A title and a message until the app dismisses it | None |
| [`ui.chart`](../kit/ui/chart.zig) | `cursor: ?usize = null`, `threshold: ?i32 = null`, `style: ChartStyle = .bars`, `gap: Space = .medium`, `guides: []const Guide = &.{}`, `unlit: Role = .main`, `disabled: bool = false` | Values between `low` and `high`; a missing sample leaves a gap. With `.gap = .tiny` 30 or more bars fit. A guide is a quiet dotted line at a value with a short label at its left. `unlit` colours the values that neither the cursor nor the threshold lights | `pub const max_values = 128;` values, `pub const max_guides = 4;` guides |
| [`ui.table`](../kit/ui/table.zig) | `selected: ?usize = null`, `compact: bool = false`, `disabled: bool = false` | Rows of cells under column titles; columns that don't fit are left out from the end | `pub const max_columns = 16;` columns, and `QUBIX_MAX_TABLE_ROWS = 64` rows through the [C interface](../kit/include/qubix.h) |
| [`ui.rating`](../kit/ui/rating.zig) | `disabled: bool = false` | How many of the most stars are lit | None |
| [`ui.steps`](../kit/ui/steps.zig) | `failed: ?usize = null, disabled: bool = false` | The steps done, the current one and those to come | Names, as labels through the C interface |
| [`ui.skeleton`](../kit/ui/skeleton.zig) | None | A bar as wide as a number of characters, while text loads | None |
| [`ui.splitView`](../kit/ui/split_view.zig) | `share: u8 = 50`, `stacked: bool = false`, `disabled: bool = false` | Two panes that share the room | None |
| [`ui.prompt`](../kit/ui/prompt.zig) | `cursor: usize = 0` | A shell line: what was typed and what comes next | ASCII, one cell a byte |
| [`b.stepper`, `b.choice`](../kit/ui/builder.zig) | None | A `StepperState`'s number between marks, or a `ChoiceState` as a segmented control | None |

**Layers.** The app names them and the kit places and paints them, in this order: sheets,
popovers and open menus, then a dialog, then a notification. A dialog always keeps its room.

| Layer | Where | Keys | Limits |
| --- | --- | --- | --- |
| [`ui.dialog`, `ui.confirmation`](../kit/ui/ui.zig) | In the middle, alone between the bars | Those of its `Confirmation` or `TabsState`, whose hints replace the screen's | A layer of its own, always kept |
| [`ui.notification`](../kit/ui/ui.zig) | Along the top of the content, a compact control high; it waits while a dialog is open | None: the focus stays where it was | One line, cut with ... |
| [`ui.sheet`, `ui.popover`, `ui.menuLayer`](../kit/ui/ui.zig) | Over the bottom of an element, beside it, or under or over a field where there is more room | Those of the screen's state | `const max_overlays = 6;` layers in a frame, one kept for a dialog |

### The walkthrough on the device

The system shows the [walkthrough](design.md#first-boot-and-keyboard-guide) itself, before
Home: [walkthrough.zig](../system/walkthrough.zig) leads from the greeting
([greeting.zig](../system/greeting.zig)) through the [lessons](../system/lessons.zig) to
Home's offer and the [tour](../system/tour.zig). Each screen has a `view`, which the system
draws with `kit.ui.draw`. The greeting and the lessons show what to type with the kit's
prompt, `ui.prompt` in [prompt.zig](../kit/ui/prompt.zig): the lesson keeps what was typed,
and the prompt only draws it. It uses `kit.large`, the clock's size with every printable
ASCII character. That font is apart from `kit.clock`, so only a program that shows a prompt
carries it.

A state file remembers what was seen: `setup.conf` beside the settings file, or the file
that `QUBIX_SETUP` names. It holds `key value` lines: `greeted`, `tour-offered` and
`os-setup`, each `yes` or `no`.
Without the file the system starts with the greeting. In the emulator the walkthrough runs
only when `QUBIX_SETUP` is set, so a computer that runs it isn't taken for a new device:

```sh
cd emulator
QUBIX_SETUP=/tmp/qubix-setup.conf cargo run
```

Delete that file to see the greeting again.

[OS setup](../system/setup.zig) runs after the five lessons on a fresh image: one with
`/etc/qubix/fresh-image`, under `QUBIX_LINUX_ROOT` when that is set. Its screens check what
is typed. What changes Linux goes through one interface, `Linux`: scan for Wi-Fi, connect,
apply and restart. Each can fail, and setup offers to try again. The only one so far is a
simulation: it reads a sample scan ([wifi.zig](../system/wifi.zig) reads the format of
`iw dev wlan0 scan`), connects to nothing, writes the choices to `os-setup.conf` beside the
state file, without the password, and restarts nothing. Then the state file says
`os-setup yes`, and Home offers the tour.

The places of the time zone step come from the time zone database
([zones.zig](../kit/zones.zig)): `zone.tab` in `/usr/share/zoneinfo`, under
`QUBIX_LINUX_ROOT` when that is set. A place's offset is read from its zone file with the
kit's `kit.time`, at the current moment, so summer time counts. Without the database, setup
lists 24 sample places. To try it with a sample scan:

```sh
mkdir -p /tmp/fresh/etc/qubix /tmp/fresh/usr
touch /tmp/fresh/etc/qubix/fresh-image
ln -s /usr/share /tmp/fresh/usr/share
cp apps/network/sample/iw-scan.txt /tmp/fresh/
cd emulator
QUBIX_SETUP=/tmp/qubix-setup.conf QUBIX_LINUX_ROOT=/tmp/fresh cargo run
```

The lock screen takes the name of the Wi-Fi network from the same sample scan, or from Linux
on the device, and goes dark
after the screen timeout of the settings: it draws only the background and asks for no ticks.

While a walkthrough screen is in front, the system holds Esc and Tab back until they are
released or held, and tells the walkthrough which: a tap acts as Esc or Tab, a hold is
practised in the lessons. A modifier alone sends no key event, so a lesson step such as Sym
is done by the key after it, when that key carries Sym: the `!` of Sym and 1 does both steps,
and a `!` typed as Shift+1 on a computer asks for Sym. A Shift step needs a key with Shift,
or a small letter, which is what follows the tap that ends Shift lock. Fn isn't reported with
a key that has its own on the Fn layer, so any key after it does an Fn step.

An example of the tour runs on the system's own screens or in a built-in app. After each key
and tick, the system tells the tour what it shows (the page of Home, the lock screen, the
selected search result, the settings it read back) and what happened: an app came to the
front and how (tile, number key, favourite, Search, switcher), an app left it and why, or
the switcher closed one. An example that starts in an app asks the system to open it, the
same way Home does. When the task is done the tour opens its guide; when an app quits
without a result the system can see, the guide comes back as tried. The guide shows a small
copy of the screen, taken from the canvas just before. Search finds **Launcher tour** and
**Keyboard guide** to replay them.

Only the app sees some results, such as a zoomed photo in Camera. While an example that
starts in an app runs, the system opens that app with `QUBIX_EXAMPLE` set to the example's
name. The app reads it with `kit.example.name()` and, once it sees the result, calls
`kit.example.done()`, which writes `example done` on its standard output. The kit reads the
output of a program opened for an example through a pipe: it keeps that line, passes every
other line on to the system's own output, where the emulator reads the answers to `sync`, and
tells the system, through `exampleDone`, when the program leaves the front. When the app quits,
the guide comes back as done instead of tried. A second report writes nothing, and one without
an example does nothing. The program gets the name alone: the kit takes it out of the
environment of the programs that the app opens in turn. Opening the app for the same example
brings it back; opened for it while a copy without the example is open, it starts over. The
names are `files-rename`, `editor-find`, `calculator-plot`, `store-code`, `messages-radio`,
`nfc-share`, `camera-zoom`, `keyboard-mouse`, `scope-clipping`, `listener-bursts`,
`infrared-back`, `terminal-columns` and `python-output`, and `settings-timeout` and
`gps-record`, whose examples the system checks itself. An app reports where the key, the tick
or the end of a command brings the result, never while it draws, so a state it opens with
doesn't count. See [design](design.md#first-boot-and-keyboard-guide) for what each app should see.

## Apps from a template

[The ./qubix command](qubix.md) shows how to use each command. This part explains what a new app
is made of.

`./qubix` is a small shell launcher. It runs the [command](../scripts/qubix/bin/main.ml),
written in OCaml and built by dune on first use. Its work lives in [lib](../scripts/qubix/lib):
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
lines `version`, `summary`, `author` and `licence` as comments. [`./qubix check`](qubix.md#check-an-app-before-you-share-it)
wants them filled in ([shelf.ml](../scripts/qubix/lib/shelf.ml)). Home reads only the first 2,048 bytes of the file.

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
[`./qubix compare`](qubix.md#compare-apps) checks.
In Zig the entry point is:

<!-- from ../templates/starter/zig/src/main.zig -->
```zig
pub fn main(init: std.process.Init) !void {
    var counter: Counter = .{};
    try kit.run(init, &counter);
}
```

**The first edit.** All that Counter shows is in its `view`, and all that a key does is in
`handleKey`, next to its tests:

<!-- from ../templates/starter/zig/src/screens/counter.zig -->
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

<!-- from ../templates/starter/zig/src/screens/counter.zig -->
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

<!-- from ../templates/starter/zig/src/model/count.zig -->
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
count kept. Counter and its tests stay as they are. [Tools](../kit/examples/tools) is the tested
example, with an inventory, a stopwatch and two forms besides: `zig build test` in `kit/` runs
"two counters in Tools keep their own counts", and `zig build examples` there, then
`cargo run -- ../kit/zig-out/bin/tools` in `emulator/`, opens it. In C++, Rust and OCaml the menu
is `qubix::MenuApp`, `MenuApp` and `Menu_app` ([below](#apps-in-c-rust-and-ocaml)).

**Next: a search and a form.** [Invite](../kit/examples/invite) began as a Zig starter: its screen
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

### Apps in C++, Rust and OCaml

The kit stays the main program. [c_app.zig](../kit/c_app.zig) runs the event loop and
calls six functions that the app provides: `qubix_app_start`, `_handle_key`,
`_render`, `_tick_interval`, `_tick` and `_focused`. A key or a tick that returns true ends
the app, and `_focused` says when the app leaves the front and comes back, as `focused` does for
a Zig app. While it renders, the app draws with the
`qubix_` functions of [qubix.h](../kit/include/qubix.h): shapes, text, icons and the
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
file, `qubix_clipboard_write` and `_read` the [clipboard](#how-an-app-works), which the bindings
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

The bindings ship with the kit, in [kit/bindings](../kit/bindings): an app takes each from the
kit that its `build.zig.zon` names and keeps no copy. Each wraps the C interface in the style of
its language, and copies no number of the kit:

- **C++** ([qubix.hpp](../kit/bindings/cpp/qubix.hpp)), through the kit's include path: a
  `qubix::Ui` is one frame, which ends when it goes out of scope. Elements are values whose
  methods return the element, so calls chain, and options are structs with designated
  initializers, such as `{.scroll_bar = true}`. The measures are constants made from the
  header's.
- **Rust** (the `qubix` crate in [kit/bindings/rust](../kit/bindings/rust)), a path
  dependency in the app's `Cargo.toml`: `Ui::frame` builds a frame with a closure. Options
  are structs that end in `..Default::default()`. Its build script reads the header's numbers,
  so the constants come from there. `zig build` passes the kit that `build.zig.zon` names in
  `QUBIX_KIT`, and the build stops when `Cargo.toml` takes the crate from another kit. The
  tests take the kit's stand-ins with the crate's `stand-ins` feature.
- **OCaml** ([qubix.ml](../kit/bindings/ocaml/qubix.ml)), the `qubix` library: builders take
  the element last, so they chain with `|>`, and options are optional arguments, such as
  `~scroll_bar:true`. dune copies the module from the kit into `_build`, as the app's
  `qubix/dune` says, and Zig compiles the C stubs in
  [qubix_stubs.c](../kit/bindings/ocaml/qubix_stubs.c), which give the measures.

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

<!-- from ../templates/starter/rust/src/screens/counter.rs -->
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

<!-- from ../templates/starter/cpp/src/screens/counter.cpp -->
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

<!-- from ../templates/starter/ocaml/src/screens/counter.ml -->
```ocaml
let view b model =
  let count = Builder.text b (string_of_int model.count) |> Ui.font Clock in
  let label = Builder.text b "count" |> Ui.color Muted in
  let body = Ui.column () |> Ui.children [ count; label ] |> Ui.gap Medium |> Ui.center |> Ui.grow in
  Screen.make ~title:"counter" ~body ~hints:(Bindings.hints keys) ?modal:(Option.map (Builder.dialog b) model.question) ()
```

Only the entry point, `src/app.ml`, mounts the root:

<!-- from ../templates/starter/ocaml/src/app.ml -->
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
`.interface = 4` in `b.dependency("kit", ...)`, and [c_app.zig](../kit/c_app.zig) stops a build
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
`..ChartOptions::default()`. Fn+H now opens the kit's [help](#how-an-app-works). An app that
handles it on a screen of the Ui calls `qubix_ui_own_help` there to keep it. In OCaml, `Qubix.Ui` has a `help`
function, so rename a `help` of the app's own that is used under `open Qubix.Ui`.

`zig build` builds every template. Zig compiles C++ itself. For Rust it runs cargo,
which builds the app as a static library. For OCaml it runs dune, which builds the
program and the OCaml runtime into one object, and compiles the C stubs that connect
OCaml to the kit. `zig build test` runs the language's own tests and the binding's, with the
kit's stand-ins in place of the kit, then a smoke test: the app starts without a screen, gets
keys on its standard input and must quit cleanly.

Apps that compute every pixel themselves, such as the [Christmas tree](../apps/christmas-tree),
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
demos build their screens with the [Ui](design.md#layout-and-components) in all four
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

## The side panel

![The side panel next to the device](pictures/panel.png)

Right-click the device to open it, or press Cmd and `.` (Ctrl and `.` on Linux and Windows). `cargo run -- --panel` starts
with it open.

| Part | What it shows |
| --- | --- |
| **app** | Qubix OS and every built app in `apps/`; choosing one restarts the emulator with it |
| **appearance** | the skin, the theme, the zoom and the resolution |
| **device state** | the simulated battery, Wi-Fi and cap; every change is sent to the app as an event |
| **events** | what was sent to the app, and what the app wrote into its log |
| **frame** | the size of the last frame in pixels |
| **latency** | the time from an event until the emulator has the new frame, with the last 40 as a graph |

A frame that comes more than half a second after the last event doesn't count, because it belongs to an
animation. The latency includes up to 16 ms of waiting, because the emulator looks for a new frame about 60 times a
second. It is measured on your computer and says nothing about the speed of the device.

The panel reads its colours from the theme files of the kit, so it always matches the theme on the display.

## Browser catalogue

Download the raw HTML files to run the demos offline, or run `zig build catalogue`
with Python 3 available as `python3`. No server is needed.

| Offline demo | Build output | What to try |
| --- | --- | --- |
| [First-time setup](walkthrough.html) | `zig-out/setup.html` | Type `hi`, press Enter and follow the highlighted keys in the keyboard guide. |
| [UI Kit catalogue](catalogue.html) | `zig-out/catalogue.html` | Open `#command` and type `op`. Press F1 for its guide, where `Z/C` picks Disabled, and F1 again. |

To refresh the saved demos after a change, copy the two build outputs to
`docs/walkthrough.html` and `docs/catalogue.html` respectively.

The build compiles the [launcher](../system/system.zig), the
[kit](../kit/kit.zig) and the Zig template's [catalogue](../templates/zig/src/catalogue.zig)
to WebAssembly. The [adapter](../catalogue/bridge.zig) runs the catalogue app itself: the page
sends it key events, ticks while it asks for them and device events, and draws its frames, so
every demo is the one the app runs. The adapter also gives the page the index of demos: each
entry's kind, public names, keys, expected result and its source in Zig, C++, Rust and OCaml,
where OCaml's List is `list_screen.ml`. The [panel](../catalogue/components.js) beside the screen
shows the entry in front with links to the kit and to the example in the chosen language, a
stable link such as `#slider` and a reset; the list below searches with the catalogue's own
search. The [bundler](../catalogue/bundle.py) includes the code, font, licence and themes in the
HTML file.

### First-time setup

The [full walkthrough](design.md#walkthrough-order) begins with
[Light the cube](../catalogue/typing.js). Type `hi` and press Enter for the
first five [keyboard lessons](design.md#practise-the-keyboard). Complete them
or press `0`. On a fresh image, OS setup follows. **Fill sample and review**
jumps to the review. After the simulated restart, Home offers the tour.
Press Enter for the other seven lessons, then press `C` three times on Home
for the first recap. Esc on the offer keeps Home and closes it.

Each typing break lights another face of the cube. Use `#opening`, `#middle`
or `#finale` to jump to a break. The keyboard guide is also available from
the tour summary and Home.

Open `#messages` for Messages and Radio. Tap Tab, hold Space, then
release it to see a new text. The recap opens automatically. Press Esc
to resume and check the mark beside **Esc guide**. Tap Tab to return to the draft. **Try again** resets the exercise and
keeps your progress. **Next example** continues the tour.

Exercises [start at full size](design.md#explore-the-launcher). In `#settings`, Display is selected. Press
Enter to open Display. Tap C once to change Screen timeout from 2 min to
5 min. Z and C step through 30 s, 1 min, 2 min and 5 min. Press Esc to see
the updated summary. Reopen Display to check that the value stayed set.
These changes last only for the exercise.

In `#quick`, press D, then Esc to
leave the six controls, then Space on Home. Type `quick` and press Enter
to open the eight-row list. Press `3` for Airplane, then `7` for EXT power.
Esc after `3` cancels the selection.

The [guide](design.md#returning-to-the-guide) returns once when you complete
each exercise. Enter starts the next one. Esc resumes the exercise with the
selection and any input intact. You can continue exploring without another
interruption. Tab opens all topics. Enter pressed within 0.3 seconds of
the guide opening is ignored, so a double press stays on the guide.

Try [locking](design.md#esc-and-tab) immediately in `#style`, midway
through Search or in any app example. Focus the screen and hold Tab
for 0.6 seconds. Release it, tap Tab once and press Enter. The preview
uses the launcher's lock screen and keeps the current exercise underneath.
A short Tab still performs the app action. The keyboard guide simulates these actions
inside the final lesson.

Use `#look` for theme settings, `#pins` for
[number shortcuts](design.md#number-keys-on-home), `#switch` for the
[app switcher](design.md#app-switcher), `#quick` for Quick Controls, `#search` for the prompt,
`#input` for bilingual typing, `#pinyin` for the open
candidate list, `#store` for Store or `#guide` for keyboard practice.

Three shortcuts to try in the browser sketches

- In `#search`, press Space, then Fn+M and Fn+L. Page Down and Page Up work
  too. The browser sends three single steps to the launcher. The native
  launcher still moves one row at a time.
- In `#sound`, press Space to start and R to save, or use the same key twice.
  The example shows a sample recording. It never opens the microphone.
- In `#ir`, tap Tab for Sound and again for TV. Press N for the next page.
  Hold Tab to lock without switching remotes.

To review the steps, choose **How to** or press `Fn+H` (F1 in a browser) during practice or on the guide card.
The same three instructions appear beside the screen. Esc returns to
the exact step you left. In `#pins`, select Messages, tap Tab and press
7 to assign it. Try 7 on the other page.

Use the on-screen buttons if the browser reserves a shortcut.

- In `#switch`, press Fn+Tab, Z twice and Enter to resume GPS.
- In `#editor`, press Enter, Ctrl+Tab twice and Ctrl+F to find `square`.
- In `#keyboard`, press Enter to connect. Fn+Esc sends Escape to the
  simulated laptop. Fn+Space opens Modes. Press 2 for Mouse.
- In `#camera`, press C to zoom, 6 to take a sample photo and 4 to
  open it. Esc restores the viewfinder. Z zooms out.

Both pages use the [renderer](../catalogue/render.js). The
[tour](../catalogue/tour.js) runs Home, Search and Lock through Zig.
Each live example replays its own keys through the launcher so that drawing
another preview leaves its selection intact. The browser simulates number
shortcuts, the switcher and Quick Controls. In grouped examples Esc
opens a practice list. Use F/X and Enter to choose another app.
Browser code handles the sample Pinyin dictionary and the guided examples
using the same app sketches as the design document. The
[setup simulation](../catalogue/setup.js) keeps OS configuration separate
from the tour and skips it on an existing system. State lasts only in the
open page. No Linux settings or network connections change.

## On the device

[The ./qubix command](qubix.md#open-qubix-os-on-the-device) shows how to use Qubix OS on a device.
This part explains how it gets there.

`./qubix push` ([device.ml](../scripts/qubix/lib/device.ml)) builds the root for arm64 Linux at
render scale 1 into `zig-out/device`, and reaches the device over ADB, which runs as root
there. A small shell script, `device.sh`, does the work on the device:

1. It finds the process that holds the display, `/dev/fb0`. That process's user is the user
   Qubix runs as, and its systemd user service is the stock launcher. No user or service name
   is written in the repository.
2. `push` copies the programs to `~/qubix-dev/bin` with `adb push --sync`, which skips
   unchanged files. An app of one's own is built with its `zig build device` step and
   installed, as below.
3. `start` saves the service's name, stops it, and starts `qubix-system` as that user in a
   session of its own, so it keeps running when ADB disconnects. `QUBIX_HOME`,
   `QUBIX_APPS` and `QUBIX_SETUP` point into `~/qubix-dev`, and standard error goes to
   `~/qubix-dev/qubix.log`.
4. When `qubix-system` ends, by `./qubix stop`, a crash or a signal, a trap in the script
   starts the stock launcher again.

**Installing one app.** `./qubix install --device` first asks the device whether Qubix is there
and whether the app is a built-in one, since a build takes longer than that. It then builds the
app and copies its program, `app.conf` and `icon.txt` to `~/qubix-dev/incoming`. When all of them
are there, the script gives them to the user and moves the folder to
the apps of the [test copy](qubix.md#three-places-for-qubix-os) while that runs or when it is the only Qubix OS there, in
`~/qubix-dev/home/.local/share/qubix/apps/<name>`, or else to those of the installed one, in `~/.local/share/qubix/apps/<name>`. So Home never finds half an app. Home reads that
folder at its start and each time an app leaves the front
([system.zig](../system/system.zig), `resumed`); nothing tells a Home in front about a new app.
`uninstall --device` and `apps --device` run commands of the same script, which goes to the device
on standard input, so they don't depend on the version that the last push left there.

`./qubix screenshot` reads one frame from `/dev/fb_lcd` and writes it as a PNG. `./qubix key`
writes Linux input events into the keyboard's event file. Every program that reads the
keyboard gets them as key presses, so a check on the device can run without anyone at the
keys.

### The Debian package

`./qubix package` ([package.ml](../scripts/qubix/lib/package.ml)) builds the programs for arm64 Linux without debug
information and puts them into a package together with the files of [packaging](../packaging). A Debian package is an `ar`
archive of two `tar` archives, and [archive.ml](../scripts/qubix/lib/archive.ml) writes both, so no Debian tools are needed.
The files have no time in them: the same source gives the same package.

`./qubix package --install` (`install_package` in [device.ml](../scripts/qubix/lib/device.ml)) copies the package to `/tmp` on the
device and runs `apt-get install --reinstall` there, as root over ADB. Without `--reinstall`, `apt` says that a package of the same version is
"already the newest" and keeps the old programs.

Two launchers must never draw at once. Two files decide which one may:

| File | What it says |
| --- | --- |
| `~/.config/qubix/launcher` | `qubix` when Qubix OS starts with the device. Missing for the stock launcher |
| `$XDG_RUNTIME_DIR/qubix-launcher` | exists while Qubix OS has the screen. It is in memory, so a restart forgets it |

| Part | What it does |
| --- | --- |
| `qubix-launcher.service` | runs once before either launcher. If the first file says `qubix`, it makes the second one and sets the brightness of `settings.conf` |
| `qubix.service` | Qubix OS. systemd starts it only if the second file exists. It ends the stock launcher first, and `fb_load.service`, the [picture at the start](device.md#checked-on-a-device) |
| `60-qubix.rules` | lets the user join networks, restart, turn off, and stop `fb_load.service`, but no other service |
| `APPLaunch.service.d/50-qubix.conf` | adds a condition to the service of the stock launcher: only without that file. So an update that starts it can't take the screen |
| `qubix-return.service` | removes the file, stops Qubix OS and starts the stock launcher. systemd runs it when Qubix OS ended four times within a minute, and `qubix launcher open stock` runs it too |
| `postinst` | writes a copy of the settings of Wi-Fi's firmware to `/usr/lib/firmware/updates/brcm`, with [turns for Bluetooth](device.md#checked-on-a-device), if the ones given have none and nobody else put a file there. `postrm` deletes it. Its first line says that it is Qubix's |
| [`qubix`](../packaging/qubix) | the command. As root, over ADB or with `sudo`, it goes on as the user whose session runs |

The switch runs as a service of its own because stopping a launcher ends everything that it started, which may be the
command itself. For the same reason, removing the package from Qubix's own Terminal leaves Qubix OS running until the next start.

**Tested** in a container with Debian 13 and systemd, with stand-ins for the stock launcher, `fb_load` and the Wi-Fi settings: 38 checks, such as switching
both ways, a restart, updates of both packages, one crash, many crashes, and removing it from outside and from inside.

## Tests

- **Unit tests** cover the kit, the home screen, the keyboard layers and the protocol.
- **Snapshot tests** render each built screen and compare it pixel by pixel with a saved image.
  The [planned tool sketches](design.md#tools-in-the-first-version) are outside these tests.
- **Integration tests** start the real system as a child process, send it events and check the frames, through
  both app interfaces. [headless.zig](../system/headless.zig) runs the system with GPS and Editor beside it: GPS
  records a walk for 15 seconds, 10 of them behind Editor, and must end on the same frame as a GPS that stayed in
  front. Then Editor is closed in the switcher and must leave its draft. Last, a script that stands in for an
  official app draws over the display, and holding Esc must end it and bring Home back.
- **Tests of `./qubix`**, `dune test` in `scripts/qubix`, make a new app in each language and check
  that the samples and names in this document match the code. For the device commands they put
  stand-ins for `adb` and `zig` first on the `PATH` and run the real device script on a temporary
  folder. They never reach a real device.
- **Window tests** click keys and panel controls in a headless window.
- **Template comparison**: `./qubix compare` runs every demo of two or more templates with the
  same events and checks that their frames are the same: the four catalogues in
  `templates/<language>`, and the four starters in `templates/starter/<language>`, each also
  with `--fuzz 100`.
- **Browser checks** run when you append `?test` to the catalogue URL
  before any `#` fragment. The result appears at the top of the page
  and in the tab title. They check the index of all 72 entries and their sources, search by
  public names in any spelling, open every entry and its guide in both themes, reach demos with
  the device's keys, and check a reset, a state picked in a guide, ticks, a device event and the
  live launcher. Open `setup.html?test` for the
  [setup checks](../catalogue/setup-checks.js). These cover three starting systems,
  all three cube faces, completing and skipping the keyboard guide,
  automatic recaps for all 24 examples, pausing and resuming, bilingual input,
  validation and failure recovery. A separate pass reads the highlighted
  action, sends browser key events or uses the on-screen control, and
  checks the visible instructions for stray design notes. It tries the
  switcher, closing an app in it, GPS recording behind Editor, the Files keys,
  selecting in Editor, file switching, remote Escape and the camera controls.
  For all 24 exercises, the checks compare the
  visible app area before the first key with the full-size app. In both themes they check the space between the last key hint
  and the completion mark. They exercise all four screen timeouts, Quick Controls,
  a misplaced number and cancelling a swap without opening help.
  The checks also compare the preview pixel by
  pixel with direct launcher input in both themes, including page turns,
  typing, locking and returning to the same query or app. A timed press
  in Messages checks that locking leaves Chat open and a tap opens Radio.

See [Build and test](../README.md#build-and-test) for the commands.

---

[README](../README.md#documentation) · [Using Qubix OS](user-guide.md) · [Building](building.md) · [Making apps](make-apps.md) · [The ./qubix command](qubix.md) · [Design](design.md) · [Plan](plan.md) · **How it works** · [Device](device.md)
