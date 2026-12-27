# Screens

This page shows how to build the screens of an app, one idea at a time: keys, looks, lists, text,
values, questions, forms, pages, and a second screen. Follow [Your First App](02-your-first-app.md) before this.

The code is Zig, copied from the examples of the [kit](../glossary.md#making-apps), which are built and
tested. [C++, Rust and OCaml](12-cpp-rust-and-ocaml.md) have the same parts with names in their own style.

## Reading the Zig Here

| You See | It Means |
| --- | --- |
| `const`, `var` | They give a name to a value. With `const` the value stays, and with `var` it may change. |
| `.none`, `.back` | Each is one of a fixed set of choices. |
| `.{ .title = "Find" }` | It is a value with named fields. Zig knows its type from the place where it stands. |
| `?u32` | It is a number, or `null` for nothing. |
| `a orelse b` | It is `a`, or `b` when `a` is `null`. |
| `if (a) \|x\| …` | When `a` isn't `null`, its value is called `x`. |
| `!void`, `try` | A function with `!` can fail, and `try` calls one and passes the failure on. |
| `self: *App`, `self: *const App` | They are the app's own data, to change or only to read. |

## State, Keys and the View

An app keeps its **state**, the data that says how things are now. It has two functions that the kit
calls:

- `handleKey` gets each key, changes the state and answers what to do next: `.none` to stay, or
  `.back` to leave the screen. On the first screen, `.back` ends the app.
- `view` says what the screen shows for this state. The kit calls it for every new frame, so you
  never clean up old parts.

This is a whole screen, a stopwatch:

<!-- from ../../kit/examples/tools/screens/stopwatch.zig -->
```zig
pub const Stopwatch = struct {
    elapsed_ms: u64 = 0,
    running: bool = false,

    const Keys = kit.Bindings(enum { toggle, back });

    /// Enter starts or pauses, and its hint says which.
    fn keys(self: *const Stopwatch) Keys {
        return .init(.{
            .toggle = .press(.enter, if (self.running) "Pause" else "Start"),
            .back = .press(.esc, "Back"),
        });
    }

    pub fn handleKey(self: *Stopwatch, event: kit.KeyEvent) kit.Action {
        switch (self.keys().match(event) orelse return .none) {
            .toggle => self.running = !self.running,
            .back => {
                self.running = false;
                return .back;
            },
        }
        return .none;
    }

    pub fn tickInterval(self: *const Stopwatch) ?u32 {
        return if (self.running) 100 else null;
    }

    pub fn tick(self: *Stopwatch, elapsed_ms: u32) void {
        if (self.running) self.elapsed_ms +|= elapsed_ms;
    }

    pub fn view(self: *const Stopwatch, b: kit.Builder) kit.Screen {
        return .{
            .title = "Stopwatch",
            .body = b.textf("{d} ms", .{self.elapsed_ms}),
            .hints = self.keys().hints(),
        };
    }
};
```

- **Keys and hints belong together.** `kit.Bindings` pairs each key with its hint. So the bar at the
  bottom always shows the keys that work, and **Fn+H** lists them. `.press` acts once, `.repeatable`
  again and again while the key is held.
- **Letters are arrows.** The device has no separate arrow keys: they are Fn with F, X, Z and C. In
  `kit.Bindings`, `.up`, `.down`, `.left` and `.right` also take these letters alone.
- **Time.** `tickInterval` asks for a call of `tick` every so many milliseconds. `null` asks for
  none, and the app sleeps, which saves the battery.
- **More keys than the bar has room for?** In `view`,
  `b.help(&.{.{ .key = "Ctrl+S", .action = "Save" }})` adds them to Fn+H. The hints are in it
  already.

The entry file, `src/main.zig`, gives the first screen to the kit:

<!-- from ../../kit/examples/tools/counter_main.zig -->
```zig
pub fn main(init: std.process.Init) !void {
    var counter: Counter = .{};
    try kit.run(init, &counter);
}
```

**Qubix keeps some keys.** Esc held for 3 seconds goes Home, Tab held for 3 seconds locks, Fn+Tab
opens the App Switcher, Alt+F4 ends the app, Fn+J saves a screenshot, and the orange keys set the sound and the light.
Tapped, Esc and Tab reach your app. The key that turns the screen on again after the Screen Timeout
doesn't. While the device counts down to turn off or restart, your app
[gets no presses](07-how-an-app-works.md#keys-behind-the-count), as nobody sees it.

**Other keyboards** over USB or Bluetooth type in your app too, and it does nothing for it. On the
device, only a simulated one has been tried.

## The Look

`b.text`, `b.row`, `b.column` and the components of the kit make the parts of a screen. The kit
draws the title, the battery and the hints, and leaves 130 of the 170 pixels of height to you.
[Layout](08-layout.md) says how parts share the room.

**Never write a colour as a number.** Use a role of the theme, such as `.color(.highlight)` for what
needs attention or `.color(.muted)` for what is less important. Then the app fits both themes and
any later one. There are few [roles](../3-changing-qubix-os/2-design-principles.md#themes). The demo Palette shows them.

**To see what there is**, open [The Demo Catalogue](09-demo-catalogue.md): 72 small demos, each in a file of its
own to copy from. The [Component Reference](10-component-reference.md) has the limits and defaults of every
part.

## Text and a List

A `kit.TextField` keeps the typed text (`initPassword` makes one that shows stars until Ctrl+P), and a `kit.ListState` which row is selected. **Give each key
to the field first.** What it doesn't use goes to the list. This is the search of
[Invite](../../kit/examples/invite/invite.zig), an example that finds a guest while you type:

<!-- from ../../kit/examples/invite/invite.zig -->
```zig
fn findKey(self: *Invite, event: kit.KeyEvent) kit.Action {
    switch (self.query.handleKey(event)) {
        .changed => {
            self.found.reset();
            return .none;
        },
        .used => return .none,
        .ignored => {},
    }
    var buffer: [guests.len][]const u8 = undefined;
    const found = matching(self.query.text(), &buffer);
    switch (self.found.handleKey(event, found.len) orelse return .none) {
        .select => {},
        .confirm => |row| self.open(found[row]),
        .cancel => return .back,
    }
    return .none;
}
```

Its view shows both, and a sentence when nothing matches:

<!-- from ../../kit/examples/invite/invite.zig -->
```zig
fn findView(self: *const Invite, b: kit.Builder) kit.Screen {
    var buffer: [guests.len][]const u8 = undefined;
    const found = matching(self.query.text(), &buffer);
    return .{
        .title = b.format("Find {s}", .{self.query.language().label()}),
        .focus = &self.query,
        .body = b.column(.{
            b.input(&self.query, "~$"),
            b.textf("{d} of {d} Guests, {d} Invited", .{ found.len, guests.len, self.sent }).paddingX(.small),
            if (found.len == 0)
                b.emptyState("No guest matches.", .{ .detail = "Backspace widens the search." })
            else
                b.list(&self.found, found, .{}),
        }).gap(.screen),
        .hints = self.found.hints(found.len),
    };
}
```

`.focus` says which field has the letters. Every field can also type Chinese, with Ctrl+Space, and
your app does nothing for it.

## A Value That Changes

A **control** keeps a value together with its keys:

| Control | Keys |
| --- | --- |
| `kit.SliderState`, `kit.StepperState` | Z and C move a number between two limits. |
| `kit.SwitchState`, `kit.CheckboxState` | Enter turns it on and off. |
| `kit.ChoiceState` | Z and C choose one of a few options. |

`handleKey` of a control answers `.changed` when the value has changed, `.used` when it took the key
and nothing changed, such as at a limit, and `.ignored` when the key is for your screen, such as
Esc. A text field answers the same way. `hints()` gives the hints of its keys.

## A Question

Ask before something is lost. A `kit.Confirmation` is a question with two answers, and you name the
one that is selected first. While it is open it takes every key. This is a counter with a stepper
and such a question:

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

The view draws it with `.modal = if (self.question) |*question| b.dialog(question) else null`. Its
hints replace those of the screen while it is open.

## A Form

A `kit.Form` holds several fields. Each has a label and a control or a text field:

<!-- from ../../kit/examples/invite/invite.zig -->
```zig
pub const Draft = kit.Form(.{
    .note = kit.field("Note", kit.TextField.init(30)),
    .guests = kit.field("Guests", kit.TextField.init(2)),
});
```

The form gives each key to the selected field first. F and X, or the arrows where letters type, go
to another field, and so does Tab. It tells you which field has changed:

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

- `b.form(&self.controls)` draws a row for each field, and `self.controls.hints()` gives the hints.
- Give `self.controls.textFocus()` to the screen as `.focus` when the form has text fields.
- `reject(.guests)` marks a field as wrong and goes to it.

## Pages

Home turns its pages with L and M, and after the last page comes the first. Your app can do the
same: keep the page in a `kit.TabsState` and set `pages`. This is the demo Page Dots in Zig, C++,
Rust and OCaml. A demo answers `.stay` where a screen of an app answers `.none`.

<!-- from ../../templates/zig/src/demos/page_dots.zig -->
```zig
pages: kit.TabsState = .{ .pages = true },
count: usize = 3,

pub fn handleKey(self: *PageDots, event: kit.KeyEvent) Reply {
    if (self.pages.handleKey(event, self.count) != null) return .stay;
```

<!-- from ../../templates/cpp/src/demos/page_dots.cpp -->
```cpp
qubix::TabsState pages{.pages = true};
uint32_t count = 3;

Reply handle_key(const qubix::Key &key) {
    if (pages.handle_key(key, count)) return Reply::stay;
```

<!-- from ../../templates/rust/src/demos/page_dots.rs -->
```rust
    PageDots { pages: TabsState { pages: true, ..TabsState::new() }, count: 3 }

fn handle_key(&mut self, key: &Key) -> Reply {
    if self.pages.handle_key(key, self.count).is_some() {
        return Reply::Stay;
    }
```

<!-- from ../../templates/ocaml/src/demos/page_dots.ml -->
```ocaml
let shown = Qubix.Tabs_state.make ~pages:true ()

let handle_key (key : Qubix.key) : Demo.reply =
  match Qubix.Tabs_state.handle_key shown key !count with
  | Some _ -> Stay
```

`selected` is the page to show. These keys turn it:

| Key | What It Does |
| --- | --- |
| L and M, or Fn+L and Fn+M (Page Up and Page Down) | They go to the page before, and to the next page. |
| Z and C, or Their Arrows | They do the same, as in any tabs. |
| One of Them, Held | It goes on, and stops at the first or the last page. Press again to go round. |

- **Show the page.** In Zig, `.pages = .{ .count = 3, .current = self.pages.selected }` in the
  screen draws the dots.
- **Show the keys.** `pages.hints(count)` gives `Z/C Switch` and `L/M Page` in Zig. In the other
  languages write `L/M Page` yourself.
- **`wrap` off** makes the pages stop at both ends.
- **Beside a text field** L and M must type. Give each key to the field first, and set `typing`
  while the field has the letters. Then only the arrows, Page Up and Page Down turn.

## A Second Screen

1. Add a file beside the first one in `src/screens/`.
2. Name it in the `test` block of `src/main.zig`, so that its tests run.
3. Open both from a menu, which keeps the state of each:

<!-- from ../../kit/examples/tools/app.zig -->
```zig
pub const App = kit.MenuApp("Tools", .{
    .counter = kit.page("Counter", Counter),
    .second_counter = kit.page("Counter 2", Counter),
    .inventory = kit.page("Inventory", Inventory),
    .stopwatch = kit.page("Stopwatch", Stopwatch),
    .preferences = kit.page("Preferences", Preferences),
    .contact = kit.page("Contact", Contact),
});
```

4. In `src/main.zig`, give `App` to the kit in place of the first screen.

The screens stay as they are. Esc, which ended the app before, now goes back to the menu, on the
same row. The menu shows its rows with Enter to open and Esc to quit. An app with a home of its own
can use `kit.Navigation` instead: `open(.counter)` opens a screen, and `handleKey` gives `null` when
the key is for your home.

[Tools](../../kit/examples/tools) is this app, with all its screens and tests.

## The Icon and app.conf

**`icon.txt`** is a picture made of text: 24 lines of 24 characters, where `#` is a pixel and `.` is
empty. Edit it in any editor.

**`app.conf`** has a line for each fact. This one is of GPS:

<!-- from ../../apps/gps/app.conf -->
```
# GPS, a built-in app of Qubix OS.
name = gps
language = zig
icon = icon.txt
# It keeps running when it leaves the front.
background = yes
```

| Line | What It Does |
| --- | --- |
| `name`, `language` | They must be there. The name is the one on the tile. It has up to 32 lowercase letters, digits and hyphens. It starts with a letter and doesn't end with a hyphen. |
| `icon` | It names the file with the icon. |
| `background = yes` | The app works on while the user is elsewhere, as a recorder must. Without it, the app is [paused](07-how-an-app-works.md#in-front-and-in-the-background). |
| `keep-screen-on = yes` | The Screen Timeout waits while the app is in front, as for a camera or a clock. It uses the battery. |
| `version`, `summary`, `author`, `licence`, `title` | [The Store](05-share-an-app.md) uses them. |

A line that starts with `#` is a comment. **The file has 2,048 bytes at most,** with its comments. Home leaves out an app with a
longer one, and `./qubix` refuses it.

**Next:** [Files, Hardware and Tests](04-files-hardware-and-tests.md) · **Back:** [Making Apps](README.md)
