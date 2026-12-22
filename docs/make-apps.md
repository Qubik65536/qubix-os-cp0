# Making apps

This guide takes you from nothing to an app of your own on a CardputerZero. You should be able to
program a little, in Zig, C++, Rust or OCaml. You don't have to know Qubix OS, and you need no
device to start: the emulator shows the same screen and the same keys.

**On this page:** [which way to choose](#which-way-to-choose) · [your first app](#your-first-app) ·
[where things are](#where-things-are) · [the parts of an app](#the-parts-of-an-app) ·
[other languages](#the-same-in-c-rust-and-ocaml) · [data and the device](#data-and-the-device) ·
[test and look inside](#test-and-look-inside) · [before you share an app](#before-you-share-an-app)
· [apps made with the official template](#apps-made-with-the-official-template)

## Which way to choose

There are two ways to write an app with a screen for the CardputerZero, and Qubix OS opens both:

| | A Qubix app | An app with the [official template](https://github.com/CardputerZero/Template) |
| --- | --- | --- |
| Languages | Zig, C++, Rust, OCaml (emulator only so far) | C++ |
| The screen is made with | the kit of Qubix: lists, forms, dialogs, charts, in the theme of the user | [LVGL](https://lvgl.io), a widely used library for small screens, with a look of your own |
| Try it on a computer | the emulator, with all keys, or without a window in a test | a window of its own |
| Runs in the stock launcher | not made for it | yes |
| In Qubix OS | everything below | opens and closes, but [misses some things](#apps-made-with-the-official-template) |

Take the official template when your app should run in the stock launcher too, or when you know
LVGL. Take a Qubix app when it should feel like a part of Qubix OS. A program without a screen of
its own, such as a Python script, needs neither: run it in Terminal or in the Python app.

## Your first app

Install Zig, Rust and OCaml, and [get the source](building.md#get-the-source).
[Building](building.md#what-you-need) has the commands. Then, in the folder of the repository:

```sh
./qubix new zig my-app     # or cpp, rust, ocaml
./qubix run my-app
```

`new` makes a small app in `apps/my-app`: Counter. `run` builds it, puts it on Home and opens it in
the emulator. The first time this takes some minutes. Z and C change the number, Enter asks to reset
it, and Esc goes back to Home. **Fn+H** shows all keys: in the emulator, click **fn** on the device and then press H.

**Change one thing.** Open `src/screens/counter.zig` in your editor. In `view`, change the text
`"count"` to `"cups of tea"`, save, and run `./qubix run my-app` again. The label is new. In the other languages the file is
`counter.cpp`, `counter.rs` or `counter.ml`.

**Test it.** An app comes with tests:

```console
$ ./qubix test my-app
All tests passed.
```

Now change a rule. In `src/model/count.zig`, `more` adds 1 to the count and `less` takes 1 away: make both 5.
`./qubix test my-app` fails and names three tests, in the model and in the screen: `expected 8, found 12`. Write 12 in
place of 8 there, and all pass again. The model is `count.hpp`, `count.rs` or `count.ml` in the other languages.

**Put it on the device.** Switch ADB on in the Settings of the device, set the side switch to **Slave** and connect the right
USB-C port. `adb devices` then lists the device.

```sh
./qubix push                      # only if Qubix OS isn't installed there: sends a test copy
./qubix install --device my-app   # sends the app; again after each change
```

Home shows a new app when you open any other app and leave it. If you use a
[test copy](qubix.md#three-places-for-qubix-os), `./qubix stop` ends it and brings the stock launcher back. With
[Qubix OS installed](install.md) you need none. Apps in OCaml have no build for the device yet.
[The ./qubix command](qubix.md) shows each command with its output.

## Where things are

| In `apps/my-app` | What it is |
| --- | --- |
| `README.md` | what the app is, its keys and how to build it. Change it with the app |
| `AGENTS.md` | short rules for AI agents that work on the app. Delete it if you use none |
| `app.conf` | the name, the language and the icon. The Store also needs a `version`, a `summary`, an `author` and a `licence` |
| `icon.txt` | the icon |
| `build.zig`, `build.zig.zon` | how to build it, and where the kit is |
| `src/main.zig` | opens the first screen. It is `main.cpp` in C++, `lib.rs` in Rust and `app.ml` in OCaml |
| `src/screens/` | one file for each screen, such as `counter.zig`: what it shows, and what the keys do |
| `src/model/` | the data of the app and its rules, without drawing, such as `count.zig` |
| `test/` | the tests in C++ and OCaml. In Zig and Rust they are in the files of `src/` |

Apps in Rust and OCaml also have the files of cargo and dune. **Why a model apart from the screen?**
You can test a rule without pressing keys, and two screens can share it.

A name has up to 32 lowercase letters, digits and hyphens, starts with a letter and doesn't end with a hyphen. With a path,
such as `./qubix new rust ~/code/my-app`, the app goes there. It still takes the kit from this
repository, so don't move either of them.

## The parts of an app

The code here is Zig, taken from the examples of the kit, which are built and tested with it.
[The same in C++, Rust and OCaml](#the-same-in-c-rust-and-ocaml) says where to look for your
language.

### State, keys and the view

An app is a value that holds its **state**, and a few functions that the kit calls:

- `handleKey` gets each key, changes the state and answers what to do next: `.none` to stay, or
  `.back` to leave the screen. On the first screen, `.back` ends the app.
- `view` says what the screen shows for the current state. The kit calls it for every new frame, so
  you never draw over old parts.

This is a whole screen, a stopwatch:

<!-- from ../kit/examples/tools/screens/stopwatch.zig -->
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
[app.zig](../kit/app.zig) says more about each.

The entry file gives the first screen to the kit:

<!-- from ../kit/examples/tools/counter_main.zig -->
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
any later one. The [roles](design.md#themes) are few; the demo Palette shows them.

To see what there is, make the catalogue: 72 small demos, each in a file of its own to copy from.

```sh
./qubix new zig my-catalogue --catalogue
./qubix run my-catalogue
```

Or open it in a browser without building anything: [UI kit catalogue](catalogue.html), with
**Download raw file** on GitHub. The [component reference](how-it-works.md#component-reference) has
the limits and defaults of every part.

### Text input and lists

A `kit.TextField` keeps the typed text, and a `kit.ListState` which row is selected. Give each key
to the field first. What it doesn't use goes to the list. This is the search of
[Invite](../kit/examples/invite/invite.zig):

<!-- from ../kit/examples/invite/invite.zig -->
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

<!-- from ../kit/examples/invite/invite.zig -->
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

<!-- from ../templates/zig/src/demos/page_dots.zig -->
```zig
pages: kit.TabsState = .{ .pages = true },
count: usize = 3,

pub fn handleKey(self: *PageDots, event: kit.KeyEvent) Reply {
    if (self.pages.handleKey(event, self.count) != null) return .stay;
```

A demo answers `.stay`. A screen of an app answers `.none`. The same in C++, Rust and OCaml:

<!-- from ../templates/cpp/src/demos/page_dots.cpp -->
```cpp
qubix::TabsState pages{.pages = true};
uint32_t count = 3;

Reply handle_key(const qubix::Key &key) {
    if (pages.handle_key(key, count)) return Reply::stay;
```

<!-- from ../templates/rust/src/demos/page_dots.rs -->
```rust
    PageDots { pages: TabsState { pages: true, ..TabsState::new() }, count: 3 }

fn handle_key(&mut self, key: &Key) -> Reply {
    if self.pages.handle_key(key, self.count).is_some() {
        return Reply::Stay;
    }
```

<!-- from ../templates/ocaml/src/demos/page_dots.ml -->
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

<!-- from ../kit/examples/invite/invite.zig -->
```zig
pub const Draft = kit.Form(.{
    .note = kit.field("Note", kit.TextField.init(30)),
    .guests = kit.field("Guests", kit.TextField.init(2)),
});
```

A field can also be a slider, a stepper, a switch, a checkbox or a choice. `b.form` draws the rows.
[Controls, forms, questions and menus](how-it-works.md#controls-forms-questions-and-menus) shows the handling of keys,
and a question before something is lost.

### A second screen

Add a file beside the first in `src/screens/`, and name it in the `test` block of `src/main.zig`, so
that its tests run. The simplest way to open several screens is a menu, which keeps the state of
each:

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

Give `App` to the kit in the entry file in place of the first screen. The screens don't change: Esc,
which ended the app before, now goes back to the menu.

### The icon and app.conf

`icon.txt` is a picture made of text: 24 lines of 24 characters, where `#` is a pixel and `.` is empty. Edit it in
any editor. `app.conf` has a line for each fact. This one is of GPS:

<!-- from ../apps/gps/app.conf -->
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

## The same in C++, Rust and OCaml

The kit has the same parts in each language, with names in the style of that language, such as
`handle_key`. In OCaml, `update` takes a key and gives the next state.

| To see | Look at |
| --- | --- |
| state, keys, a view and a question | the Counter app of `./qubix new` in your language |
| text input, a list, a form, a timer | the demos `text_entry`, `list`, `form` and `stopwatch` |
| colours, dialogs, the device status | the demos `palette`, `dialog` and `device_status` |

The demos are in [templates/cpp/src/demos](../templates/cpp/src/demos),
[templates/rust/src/demos](../templates/rust/src/demos),
[templates/ocaml/src/demos](../templates/ocaml/src/demos) and
[templates/zig/src/demos](../templates/zig/src/demos). Each has the same name in every language,
except `list`, which is `list_screen.ml` in OCaml.
[Apps in C++, Rust and OCaml](how-it-works.md#apps-in-c-rust-and-ocaml) compares the names and shows
code of each. In C++, add a new source file to the lists at the top of `build.zig`. In Rust, name it
in the `mod.rs` beside it.

## Data and the device

### Save settings and files

Ask the kit where a file goes. Then the app works on the device, in the emulator and in a test:

| What | Zig | C++, Rust, OCaml |
| --- | --- | --- |
| what the user chose, in `~/.config/qubix` | `kit.paths.config` | `config_path` |
| what no program can make again, in `~/.local/share/qubix` | `kit.paths.data` | not there yet |
| what the app can rebuild, in `~/.local/state/qubix` | `kit.paths.state` | `state_path` |
| the user's own files, such as `~/recordings` | `kit.paths.home` | `QUBIX_HOME`, or else `HOME` |

**`QUBIX_HOME`** replaces the home folder. In a test copy it is
`~/qubix-dev/home`. On your computer it keeps a try away from your own files:

```sh
mkdir -p /tmp/qubix-home
QUBIX_HOME=/tmp/qubix-home ./qubix run my-app
```

In Zig these functions need the environment, which `main` gets as `init.environ_map`, and a buffer for the path. They
return `null` when there is no home folder. See the `main` of [SSH](../apps/ssh/src/main.zig).

Write a new file first and then give it the real name, so that a failure never leaves half a file.
SSH saves its pinned computers this way:

<!-- from ../apps/ssh/src/pins.zig -->
```zig
pub fn save(io: std.Io, file_path: []const u8, pins: *const Pins) !void {
    const cwd = std.Io.Dir.cwd();
    try kit.paths.makeParent(io, file_path);
    var temporary_buffer: [1024]u8 = undefined;
    const temporary = try std.fmt.bufPrint(&temporary_buffer, "{s}.new", .{file_path});
    var text: [max_file_size]u8 = undefined;
    cwd.writeFile(io, .{ .sub_path = temporary, .data = pins.format(&text) }) catch |err| {
        cwd.deleteFile(io, temporary) catch {};
        return err;
    };
    try cwd.rename(temporary, cwd, file_path, io);
}
```

An app in Rust that does the same is the Christmas tree, in
[settings.rs](../apps/christmas-tree/src/settings.rs).

### Use the device

| To | Use | Example |
| --- | --- | --- |
| show the battery, Wi-Fi or clock | `b.status()`. The kit keeps it up to date | the demo `device_status` |
| run a command, such as `iw` | `kit.Job` for one answer, `kit.Command` for one that goes on. Look at them in `tick`, and never wait: the screen would stand still | [channels.zig](../apps/network/src/channels.zig) |
| record or play sound | `kit.audio` | [Recorder](../apps/recorder/src) |
| speak to a chip of a cap | `kit.caps` for its power, `kit.spi` for its data | [GPS](../apps/gps/src/main.zig), [Listener](../apps/listener/src/cc1101.zig) |
| change something that only root may | `kit.helper` and `kit.Password`, which asks for the password and never keeps it | [Asking for the password](how-it-works.md#asking-for-the-password) |

These are for Zig. C++, Rust and OCaml have the status, the paths, SPI, the clipboard and local time
from the kit, and run commands with their own libraries.
[Helpers for apps](how-it-works.md#helpers-for-apps) has the details. **GPS,
Listener and the other apps for caps haven't been tried with their hardware yet.** Before you plug
in a cap, read [The device](device.md#caps): turn the device off first, and never power the LoRa cap
without its antenna.

**The emulator has no hardware.** Let your app read a sample instead, chosen by an environment
variable, as GPS does with `QUBIX_GPS`. Then you can work without the device, and your tests can use
the same sample. Set it in front of the command, with the whole path, as the emulator starts in its own folder:
`MY_APP_SAMPLE=$PWD/apps/my-app/sample.txt ./qubix run my-app`. [Sample hardware](qubix.md#environment-variables) lists those of the built-in apps.

## Test and look inside

**Tests** press keys and check the state. The helper `send` takes a line as the emulator sends it:

<!-- from ../kit/examples/tools/examples_test.zig -->
```zig
fn send(app: anytype, line: []const u8) !kit.Action {
    const event = try kit.Event.parse(line);
    return app.handleKey(event.key);
}

test "the standalone counter goes back on a fresh Esc, which ends it at the root" {
    var counter: Counter = .{};
    try tap(&counter, "c");
    try expect(counter.parts.count.value == 8);
    try expect(try send(&counter, "key repeat esc") == .none);
    try expect(try send(&counter, "key down esc") == .back);
}
```

`./qubix test my-app` runs them, and then starts the app without a screen and presses a few keys.

**The log.** What your app writes to its standard error is its log: `std.log.info` in Zig,
`std::cerr`, `eprintln!` or `prerr_endline`. Don't write to the standard output: the kit uses it.
The emulator shows the log in its [side panel](how-it-works.md#the-side-panel), under **events**.
Right-click the device there to open the panel. `std.log.debug` shows only in a build with `-Doptimize=debug`. For the device:

```sh
./qubix log                    # what Qubix and its apps wrote
./qubix screenshot home.png    # a picture of the screen
./qubix key c c enter          # presses keys, as if you did
```

**When the screen looks wrong**, read the log first. In the side panel, set **resolution** to
**device** to see the real pixels.

**What the emulator can't tell you:** how fast the app is on the device, how much memory it takes
there, and how its colours look on the real display. The device has 512 MB of memory, of which Linux and all
apps share 352 MB.

## Before you share an app

`./qubix check my-app` looks at what a program can see: the lines of `app.conf`, the icon, the README and the
licence, whether something private is in the files, the tests and the build for the device. It says what to correct, and
[packs the app](qubix.md#check-an-app-before-you-share-it) for the Store. The rest is for you to look at:

- Every key has a hint or shows on Fn+H, and Esc goes back from every screen.
- It reads well in both themes. Change the theme in the side panel.
- Long names, an empty list and missing hardware show something sensible.
- A question comes before anything is deleted or sent.
- It keeps its files where the kit says, and starts without them.
- You tried it on the device, or the README says that you didn't.
- The code, fonts and pictures of others are there with their licence.

**How others get it.** Share the source, and they run `./qubix install` with the folder. An app is
built with the kit in this repository, so they need this repository too. Qubix's own shelf in the
[Store](design.md#store) takes only apps that pass `./qubix check`. It has no server yet.

## Apps made with the official template

The [official template](https://github.com/CardputerZero/Template) is a C++ program with LVGL that
draws to the display and reads the keyboard by itself. Its own README says how to build it. Such an
app comes as a Debian package. The package has a **desktop entry**, a small text file with the name,
the command and the picture of the app, in `/usr/share/APPLaunch/applications`. Qubix OS reads these
files, so **the app needs no change**. Install its package, and Home shows it with its picture.

**Tried on Dec 22, 2026:** the sample app of the template, built unchanged with its own build files,
on a CardputerZero. It showed on Home with its picture, took its keys, waited under the lock screen,
went on after it and ended with a held Esc.

Qubix keeps some keys while such an app is open:

| Key | Over an app made with the official template |
| --- | --- |
| Esc, tapped | goes to the app |
| Esc, held for 3 seconds | **ends the app** and goes Home |
| Tab, held for 3 seconds | locks. The app is paused and goes on after unlocking |
| Fn+Tab | opens the running apps. Opening another one ends this app |
| orange keys for sound and light | change the sound and the light |

So save the user's work as it changes, not only at the end. Qubix asks the app to stop with the
signal `SIGTERM`, and stops it for good a second later.

It doesn't get what the kit does for a Qubix app: the theme, the notices over the screen, typing
Pinyin, the help on Fn+H, and a place in the tour. It can't work in the background either. An app
that runs as root is different: Qubix can't pause or end it, so it needs a way to quit. The
[design](design.md#official-apps-on-home) has the rest.

---

[README](../README.md#documentation) · [Installing](install.md) · [Using Qubix OS](user-guide.md) · [Building](building.md) · **Making apps** · [The ./qubix command](qubix.md) · [How it works](how-it-works.md) · [Design](design.md) · [Device](device.md)
