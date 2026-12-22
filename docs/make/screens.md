# Screens

## The parts of an app

The code here is Zig, taken from the examples of the kit, which are built and tested with it.
[The same in C++, Rust and OCaml](languages.md#the-same-in-c-rust-and-ocaml) says where to look for your
language.

### State, keys and the view

An app is a value that holds its **state**, and a few functions that the kit calls:

- `handleKey` gets each key, changes the state and answers what to do next: `.none` to stay, or
  `.back` to leave the screen. On the first screen, `.back` ends the app.
- `view` says what the screen shows for the current state. The kit calls it for every new frame, so
  you never draw over old parts.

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
            .toggle = .press(.enter, if (self.running) "pause" else "start"),
            .back = .press(.esc, "back"),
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
            .title = "stopwatch",
            .body = b.textf("{d} ms", .{self.elapsed_ms}),
            .hints = self.keys().hints(),
        };
    }
};
```

- **Keys and hints.** `kit.Bindings` names a key and its hint together. So the bar at the bottom
  always shows the keys that work, and **Fn+H** lists them. `.press` acts once, `.repeatable` again
  while the key is held.
- **Letters for arrows.** The device has no separate arrow keys: they are Fn with F, X, Z and C. In
  `kit.Bindings`, `.up`, `.down`, `.left` and `.right` also take these letters alone.
- **Time.** `tickInterval` asks for a call of `tick` every so many milliseconds. `null` asks for
  none, and the app sleeps, which saves the battery.

**More functions, if you need them.** The kit calls each one that your app has:

| Function | When |
| --- | --- |
| `focused(self, on: bool)` | the app has left the front, or is back. End here what a held key started |
| `changed(self) bool` | after each tick. `false` skips the new frame and saves the battery |
| `start(self) kit.Action` | once, before the first event |
| `levelChanged(self, level: kit.Level)` | an orange key has set the volume or the brightness |
| `modifiersChanged(self, modifiers: kit.Modifiers)` | Ctrl, Alt, Shift, Sym or Fn went down or came up |

This is for Zig. C++, Rust and OCaml have `focused` of these. The comment at the top of
[app.zig](../../kit/app.zig) says more about each.

The entry file gives the first screen to the kit:

<!-- from ../../kit/examples/tools/counter_main.zig -->
```zig
pub fn main(init: std.process.Init) !void {
    var counter: Counter = .{};
    try kit.run(init, &counter);
}
```

**The keys that Qubix keeps:** Esc held for 3 seconds goes Home, Tab held for 3 seconds locks,
Fn+Tab opens the running apps, Fn+J saves a screenshot, and the orange keys set the sound and the light.
Tapped, Esc and Tab reach your app. The key that turns the screen on after the screen timeout doesn't.
Keyboards connected over USB or Bluetooth work too, and your app does nothing for it. Only a simulated one has been
tried on the device.

### The look

`b.text`, `b.row`, `b.column` and the components of the kit make the parts of a screen. The kit
draws the title, the battery and the hints, and leaves 130 of the 170 pixels of height to you.

**Never write a colour as a number.** Use a role of the theme, such as `.color(.highlight)` for what
needs attention or `.color(.muted)` for what is less important. Then the app fits both themes and
any later one. The [roles](../develop/principles.md#themes) are few; the demo Palette shows them.

To see what there is, make the catalogue: 72 small demos, each in a file of its own to copy from.

```sh
./qubix new zig my-catalogue --catalogue
./qubix run my-catalogue
```

Or open it in a browser without building anything: [UI kit catalogue](../catalogue.html), with
**Download raw file** on GitHub. The [component reference](components.md) has
the limits and defaults of every part.

### Text input and lists

A `kit.TextField` keeps the typed text, and a `kit.ListState` which row is selected. Give each key
to the field first. What it doesn't use goes to the list. This is the search of
[Invite](../../kit/examples/invite/invite.zig):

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

Its view shows both, and an empty state when nothing matches:

<!-- from ../../kit/examples/invite/invite.zig -->
```zig
fn findView(self: *const Invite, b: kit.Builder) kit.Screen {
    var buffer: [guests.len][]const u8 = undefined;
    const found = matching(self.query.text(), &buffer);
    return .{
        .title = b.format("find {s}", .{self.query.language().label()}),
        .focus = &self.query,
        .body = b.column(.{
            b.input(&self.query, "~$"),
            b.textf("{d} of {d} guests, {d} invited", .{ found.len, guests.len, self.sent }).paddingX(.small),
            if (found.len == 0)
                b.emptyState("No guest matches.", .{ .detail = "Backspace widens the search." })
            else
                b.list(&self.found, found, .{}),
        }).gap(.screen),
        .hints = self.found.hints(found.len),
    };
}
```

`.focus` says which field has the letters. Every field of the kit can also type Chinese, with
Ctrl+Space, and your app does nothing for it.

### Pages

Home turns its pages with L and M and goes round: after the last page comes the first. Your app can do
the same. Keep the page in a `kit.TabsState`, the state of tabs, and set `pages`. It is off unless you
turn it on. The demo Page dots, in the catalogue, does it in each language.

<!-- from ../../templates/zig/src/demos/page_dots.zig -->
```zig
pages: kit.TabsState = .{ .pages = true },
count: usize = 3,

pub fn handleKey(self: *PageDots, event: kit.KeyEvent) Reply {
    if (self.pages.handleKey(event, self.count) != null) return .stay;
```

A demo answers `.stay`. A screen of an app answers `.none`. The same in C++, Rust and OCaml:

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

| Key | What it does |
| --- | --- |
| L and M, Fn+L and Fn+M (Page Up and Page Down) | the page before, the next page |
| Z and C, or their arrows | the same, as in any tabs |
| one of them, held | turns on, and stops at the first or the last page. Press again to go round |

- **`wrap` off** makes the pages stop at both ends.
- **Beside a text field** L and M must type. Give each key to the field first, as in the search above, and set
  `typing` while the field has the focus. Then only the arrows, Page Up and Page Down turn.
- **Show the page and the keys.** Give the number of pages and the current one to the screen, and it
  shows the dots: `.pages = .{ .count = 3, .current = self.pages.selected }` in Zig. For the hints
  `z/c switch` and `l/m page`, Zig has `pages.hints(count)`. In the other languages write `l/m page`
  yourself.

### Forms

A `kit.Form` holds several fields. It moves between them, and tells you which one changed. From the
same app:

<!-- from ../../kit/examples/invite/invite.zig -->
```zig
pub const Draft = kit.Form(.{
    .note = kit.field("Note", kit.TextField.init(30)),
    .guests = kit.field("Guests", kit.TextField.init(2)),
});
```

A field can also be a slider, a stepper, a switch, a checkbox or a choice. `b.form` draws the rows.
[Controls, forms, questions and menus](how-an-app-works.md#controls-forms-questions-and-menus) shows the handling of keys,
and a question before something is lost.

### A second screen

Add a file beside the first in `src/screens/`, and name it in the `test` block of `src/main.zig`, so
that its tests run. The simplest way to open several screens is a menu, which keeps the state of
each:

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

Give `App` to the kit in the entry file in place of the first screen. The screens don't change: Esc,
which ended the app before, now goes back to the menu.

### The icon and app.conf

`icon.txt` is a picture made of text: 24 lines of 24 characters, where `#` is a pixel and `.` is empty. Edit it in
any editor. `app.conf` has a line for each fact. This one is of GPS:

<!-- from ../../apps/gps/app.conf -->
```
# GPS, a built-in app of Qubix OS.
name = gps
language = zig
icon = icon.txt
# It keeps running when it leaves the front.
background = yes
```

**`background = yes`** lets the app work on while the user is elsewhere, as a recorder must. It gets
its ticks but draws nothing and gets no keys. Every other app is paused when it leaves the front.

**Save each change as it happens.** A paused app does nothing more, and the battery may run down before it comes back. When
the user closes your app in the app switcher, `kit.run` returns and you have a second to finish.

**`keep-screen-on = yes`** is for an app that is looked at without keys, such as a camera or a clock: the
screen timeout waits while it is in front. It uses the battery, so leave it out otherwise.
