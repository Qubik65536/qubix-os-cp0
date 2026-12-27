# How an App Works

This page says when the kit calls your app, what your app can ask for, and what is in a new app. It is
for looking things up. To learn how to write screens, start with [Screens](03-screens.md).

## What the Kit Calls

An app has two functions:

```zig
pub fn handleKey(self: *App, event: kit.KeyEvent) kit.Action
pub fn view(self: *const App, b: kit.Builder) kit.Screen
```

The kit does the rest. It waits for an event, such as a key, gives it to `handleKey`, and asks
`view` for a new **frame**, one picture of the screen. Between events nothing runs, so an app that
waits doesn't use the processor.

`view` says what is on the screen for the state of the app, each time from the start. It builds
[elements](08-layout.md) with the [`kit.Builder`](../../kit/ui/builder.zig) and returns a `kit.Screen`:

<!-- from ../../kit/ui/tests.zig -->
```zig
const keys = kit.Bindings(enum { open }).init(.{ .open = .press(.enter, "Open") });

pub fn view(self: *const App, b: kit.Builder) kit.Screen {
    return .{
        .title = "Find",
        .body = b.column(.{
            b.list(&self.rows, &names, .{ .scroll_bar = true }),
            b.text("3 apps").color(.highlight).paddingX(.small),
        }).gap(.screen),
        .hints = keys.hints(),
    };
}
```

| In `kit.Screen` | What It Is |
| --- | --- |
| `title` | It is the text of the title bar, which has the state of the device on its right. |
| `body` | It is the one element between the bars. |
| `hints` | They fill the bar at the bottom. |
| `focus` | It is the text field that has the letters. |
| `pages` | They are the dots at the right of the hints. |
| `modal` | It is a question over the screen. It takes the keys while it is open. |
| `sheet`, `popover`, `notification` | They are other layers over the body. |
| `layout`, `title_fit` | They set [the room of the body](08-layout.md#how-much-fits), and how a long title is cut. |

The kit draws all this in the [theme](../3-changing-qubix-os/2-design-principles.md#themes) that the user chose. To show
a frame in another theme, as Settings does with one just chosen, call `b.useTheme` before you build
anything.

**Parts and whole screens.** A part that several screens show, such as a row, is a function that
takes the builder and returns a `kit.Element`. A screen returns a `kit.Screen`, so a menu that
opened it can return it as it is. The [Counter and Tools examples](../../kit/examples/tools) show
both: one counter on its own, and two in a menu, each with its own count.

## Keys and Their Hints

A `kit.Bindings` pairs each action with a key and a hint. `keys.match(event)` gives the action of a
key, and `keys.hints()` the hints, so the bar can't name a key that does something else.

| Part | What It Does |
| --- | --- |
| `.press(.enter, "Open")` | It acts once for each press, so a held Enter opens one thing. |
| `.repeatable(.right, "+")` | It acts again while the key is held. |
| `.up`, `.down`, `.left`, `.right` | They are F, X, Z and C, or their arrows. |
| `.{ .named = .up }` | It is the arrow alone, for a screen where letters type. |
| An Empty Hint, `""` | The key works, and no hint names it. |
| `.remap(.reset, .space)` | It moves an action to another key, and its hint with it. |
| `.relabel(.reset, "Zero")` | It changes only the hint. |
| `.group(.up, .down, "Select")` | It shows two keys in one hint, `F/X Select`. |
| `kit.Hints.of` | It takes hints that you write by hand. |

No binding acts together with Ctrl, Alt, Shift, Sym or Fn: test these keys in `handleKey` yourself.
An open question brings its own hints, and so does a text field while it spells a word. They replace
those of the screen.

**A key belongs to the screen where it was pressed.** Your app gets the repeats and the release of a
key only after its press. So the Enter that opened your app does nothing in it.

**Opening a page over another closes that one first,** also when it is the same page again. The page that was open gets the release of each key
that it holds, once, and keeps its state. The page that opens gets nothing of a key that is down until it is pressed again. This holds for
`kit.MenuApp` and `kit.Navigation`, in every language.

**Lists and tabs** only draw. Their keys go to a `kit.ListState` or `kit.TabsState` in your app.
`handleKey` moves the selection and says what happened, such as `.confirm` for Enter on a row.
`list.moveBy(rows, count)` moves a page, `list.reset()` goes back to the first row, and
`list.clamp(count)` keeps the selection on a list that got shorter. The
[Component Reference](10-component-reference.md) has every state with its answers.

**Help.** Fn+H lists the hints and the keys from `b.help`. A screen that shows a guide of its own
calls `b.ownHelp()` and gets the key.

## Actions

`handleKey` returns what to do next:

| Action | What Happens |
| --- | --- |
| `.none` | The app stays. |
| `.back` | The app leaves the screen. A menu shows its list again, and on the first screen the app ends. |
| `.quit` | The whole app ends from any screen, so a parent passes it on. |
| `.{ .open = .{ .path = program } }` | Another program runs in front until it quits. `.argument` gives it a file, as Files does for Editor. `.background = true` lets it work on behind others. |
| `.{ .end = .{ .program = id } }` | An open program closes, as in the App Switcher with Backspace. This is only for an app that keeps programs open, as Qubix OS does. |

## Time

An app that needs time, for an animation or a clock, has two more functions:

```zig
pub fn tickInterval(self: *const App) ?u32      // milliseconds until the next tick, or null for none
pub fn tick(self: *App, elapsed_ms: u32) void   // the time since the last tick
```

The interval counts from tick to tick, and drawing isn't added to it: with 33 you get a tick every 33 ms, as
long as the tick and the frame together take less. A tick may come late, when the app was busy. Then it covers
all the time that has passed: ticks never queue up. All keys that wait go before the next tick, in their order,
and one frame shows them. So an app whose ticks take too long still hears Esc.

After a tick the kit builds a frame, and shows it if it differs from the last one. `tick` may also
return a `kit.Action`, such as `.quit` when the work is done. Return `null` from `tickInterval` when
nothing moves.

## More Functions, If You Need Them

The kit calls each one that your app has:

| Function | When |
| --- | --- |
| `start(self) kit.Action` | The kit calls it once, before the first event. |
| `focused(self, on: bool)` | The app has left the front, or is back. It leaves the front too when its input ends. End here what a held key started. In a `kit.MenuApp` the open page hears it, and first gets the release of each key that it holds. |
| `changed(self) bool` | The kit calls it after each tick. `false` skips the new frame and saves work, as in Music while a song is paused. |
| `levelChanged(self, level: kit.Level)` | An orange key has set the volume or the brightness. |
| `mediaKey(self, key: kit.Media)` | An orange key for the music, `.play`, `.next` or `.previous`, was pressed while your app works in the background. In front the same keys come to `handleKey`. |
| `coveredKey(self, event: kit.KeyEvent) ?kit.Action` | A key was pressed while the count of Turn Off or Restart covers your app. See [below](#keys-behind-the-count). |
| `statusChanged(self, status: kit.widgets.DeviceStatus)` | The state of the device has changed, before the next key and the next frame. The kit also calls it once at the start, when the values can still be the first ones, such as 100% without a charger. The real ones follow as changes. When several values change at once, each can come with a call of its own, and the last call has them all. `plugged` comes before `charging` and goes after it, so on the device no call has a battery that is charging without a charger. A frame has the state anyway, so you need it only for keys, such as when rows come and go with the charger. A menu doesn't pass it on to its screens. |
| `modifiersChanged(self, modifiers: kit.Modifiers)` | Ctrl, Alt, Shift, Sym or Fn went down or came up. A menu doesn't pass it on to its screens. |
| `resumed(self, environment: *kit.Environment)` | A program that the app opened has quit or was paused. Files reads its folder again then. |
| `failed(self, failure: kit.Failure)` | A program that the app opened couldn't start, or ended with an error at once. |

These are the names in Zig. C++, Rust and OCaml have the ticks and `focused`, and
[a table](12-cpp-rust-and-ocaml.md#what-each-language-has) says what else. The comment at the top of
[app.zig](../../kit/app.zig) says more about each.

### Keys Behind the Count

When the device turns off or restarts, a number counts down over your app. Nobody sees what a key does there, so your app gets no presses.
Its frames wait too, and the last one shows when the count has gone.
Without `coveredKey` you have nothing to do. With it, in Zig, your app can still take a key, as Settings does with Esc:

| Key | Where It Goes |
| --- | --- |
| Pressed Behind the Count | It goes to `coveredKey`. Return `null` if you don't use it, and your app gets nothing more of it. Any action, also `.none`, takes it. |
| The Repeats and the Release of a Key That You Took | They go to `coveredKey` too, also after the count. |
| Down Before the Count | `handleKey` still gets its release. Its repeats stop until the count has gone. |

## In Front and in the Background

One app has the screen. The user leaves it by holding Esc or Tab, or with Fn+Tab.

- **Most apps are paused** then. They do nothing until they are back in front.
- **With `background = yes`** in [app.conf](03-screens.md#the-icon-and-appconf) the app works on. It
  gets its ticks, but it draws nothing and gets no keys.
- **Up to eight apps stay open.** Opening one more ends the one that was used longest ago.
- **When the battery is empty** the device turns off by itself. Your app is asked to quit first, as after Turn Off. Before that the kit
  shows a reminder and a countdown over your app, and there is nothing to do for you. While one of them shows, the charge at the top right is
  the device's own, also over a title bar that you draw yourself.
- **When the user closes your app** in the App Switcher, `kit.run` returns, and you have a second to
  finish.

**On Windows** nothing is paused or kept open. One program runs at a time, and holding Esc ends it: it
gets the end of its input, as when it is closed in the App Switcher. So try the App Switcher, Fn+Tab
and work in the background on macOS, Linux or the device.

So [save each change as it happens](04-files-hardware-and-tests.md#save-settings-and-files). How the kit runs programs is
in [child.zig](../../kit/child.zig).

**The same app runs everywhere.** In the emulator the events come through Qubix OS. On the device
your app reads the keyboard itself. [The Kit](../3-changing-qubix-os/3-system/14-kit.md#the-two-hosts) has the
details, and you don't notice the difference.

### The Charge of the Battery

The title bar of the kit shows the charge. To show or use it yourself, read the status in this order:

| Field | What It Says |
| --- | --- |
| `battery_unknown` | The battery doesn't answer. Show `--%` or `Unknown`, and decide nothing by `battery`: that is an old number then, or 100 when none has come yet. |
| `battery` | The charge in percent, while `battery_unknown` is false. |
| `charging` | The battery takes current. A full one doesn't, also on the charger. |
| `plugged` | The device is on the charger, also while `charging` is true. |

The demos **Battery** and **Device Status** in the Catalogue show it in all four languages. `battery unknown` [in the emulator](../3-changing-qubix-os/3-system/18-emulator.md#exact-charges) tries it.
An app that also reads the gauge itself shows the charge and the charger from the status all the same, or it can contradict the title bar for some seconds.

## Every Pixel Yourself

An app that draws everything itself, such as a game, has `render` in place of `view`:

```zig
pub fn render(self: *const App, canvas: *kit.Canvas, context: kit.Context) void
```

`context` has the theme and the state of the device. To draw only a part of a screen yourself, use
[`b.paint`](08-layout.md#draw-something-yourself).

## The Older Form of a View

Most built-in apps and the demos of the catalogue have a `view` that takes a `*kit.Ui` and returns
nothing. `ui.title`, `ui.hint` and `ui.add` say the same things, one call at a time, and the kit
draws both forms alike. **In a new app, return a screen.** To take code from a demo, write `b.` for
`ui.` and put the parts into the screen that you return. A few options
[have another name](10-component-reference.md#component-reference) there.
[The older form of a view in C++, Rust and OCaml](12-cpp-rust-and-ocaml.md#the-older-form-of-a-view) has an example.

## Apps from a Template

`./qubix new <language> <app>` copies a **starter**, the small Counter app, from
[templates/starter](../../templates/starter). It writes the name of your app into the files, and the
way to the kit in this repository. [Your First App](02-your-first-app.md) goes through it, and
[Where Things Are](02-your-first-app.md#where-things-are) names its files. It has three parts to edit:

| Language | Opens the First Screen | The Screen | The Model | The Tests |
| --- | --- | --- | --- | --- |
| Zig | `src/main.zig` | `src/screens/counter.zig` | `src/model/count.zig` | `test` Blocks in Both Files |
| C++ | `src/main.cpp` | `src/screens/counter.hpp` and `.cpp` | `src/model/count.hpp` | `test/counter.cpp` and `test/count.cpp` |
| Rust | `src/lib.rs` | `src/screens/counter.rs` | `src/model/count.rs` | `tests` Modules in Both Files |
| OCaml | `src/app.ml` | `src/screens/counter.ml` | `src/model/count.ml` | `test/test_counter.ml` and `test/test_count.ml` |

**When you add a file,** name it: in Zig in the `test` block of `src/main.zig`, so that its tests
run; in C++ in the lists at the top of `build.zig`; in Rust in the `mod.rs` of its folder. In OCaml
each folder is a dune library, and a new file is in it at once.

The count starts at 7 and stays between 0 and 65535. The model draws nothing and doesn't use the
kit, so its tests need no screen. The four starters draw the same frames after the same keys.
[`./qubix compare`](06-qubix-command.md#compare-apps) checks it.

With `--catalogue`, `./qubix new` copies [The Demo Catalogue](09-demo-catalogue.md) of 72 demos instead.

**Examples to read**, built and tested with the kit:

| Example | What It Shows |
| --- | --- |
| [Tools](../../kit/examples/tools) | It has a menu with two counters, an inventory, a stopwatch and two forms. |
| [Invite](../../kit/examples/invite) | It has a search, then a form that is checked, and a question before sending. It began as a Zig starter. |

`zig build examples` in `kit/` builds them. Then, in `emulator/`,
`cargo run -- ../kit/zig-out/bin/tools` opens one.

[App Templates](../3-changing-qubix-os/3-system/17-app-templates.md) says why they are built this way.

**Next:** [Layout](08-layout.md) · **Back:** [Making Apps](README.md)
