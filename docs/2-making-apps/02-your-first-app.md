# Your First App

From nothing to an app of your own that runs in the emulator, and then on the device. The steps use
Zig. C++, Rust and OCaml work the same way, with [other file names](#where-things-are).

## Make It and Run It

1. [Set Up Your Computer](01-set-up-your-computer.md) with Zig, Rust and OCaml, and
   [get the source](01-set-up-your-computer.md#get-the-source).

2. Open a terminal in the folder of the repository, and make an app:

   ```console
   $ ./qubix new zig my-app
   Created /home/ada/qubix-os/apps/my-app, a Counter app.
   Its screen is src/screens/counter.zig. Try it: ./qubix run my-app, then ./qubix test my-app
   ```

   For another language, write `cpp`, `rust` or `ocaml` in place of `zig`.

3. Run it:

   ```sh
   ./qubix run my-app
   ```

   This builds your app and Qubix OS, and opens the emulator with your app in front. The first time
   it takes some minutes. Then you see a large 7 with the word `count` under it.

4. Try the keys. Type on your keyboard, or click the keys of the device in the window:

   | Key | What it does |
   | --- | --- |
   | **Z** and **C** | one less, one more. Hold to go on |
   | **Enter** | asks whether to set the count to 0. **Enter** again keeps it, **C** then **Enter** sets it to 0 |
   | **Fn+H** | shows all keys: click **fn** on the device, then press H |
   | **Esc** | ends the app. Home comes back, and your app has a tile there, after the built-in ones |

5. Close the emulator with Cmd+Q, or Ctrl+Q on Linux and Windows.

## Change What It Shows

1. Open `apps/my-app/src/screens/counter.zig` in your editor. At the end of `Counter` is `view`,
   which says what is on the screen:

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

2. Change `"count"` in the line with `b.text` to `"cups of tea"`, and save the file.

3. Run `./qubix run my-app` again. The words under the number are new.

Try more: another `.title`, or `.color(.highlight)` in place of `.color(.muted)`.

## Change a Rule, and Test It

An app comes with tests, small functions that check it. Run them:

```console
$ ./qubix test my-app
All tests passed.
```

Now count in fives:

1. Open `src/model/count.zig`. `more` and `less` say how far one key goes:

<!-- from ../../templates/starter/zig/src/model/count.zig -->
```zig
/// One more, up to 65535, the most that a u16 holds.
pub fn more(self: *Count) void {
    self.value +|= 1;
}
```

2. Change the 1 to a 5 in both functions. `+|=` adds and stops at the largest number that fits,
   `-|=` takes away and stops at 0.

3. Run `./qubix test my-app`. Three tests fail and say `expected 8, found 12`: one in `count.zig`
   and two in `counter.zig`. They still expect steps of 1. This is one of them:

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

4. Write 12 in place of 8 in these three tests, and run them again. All pass.

A test tells you at once when a change breaks something else, without pressing a key.

## Put It on the Device

You need `adb` and a USB-C data cable: see [What you need](01-set-up-your-computer.md#what-you-need).

1. **Qubix OS must be on the device.** [Install it](../1-using-qubix-os/1-install.md) if it isn't there yet.
2. Switch ADB on in the Settings of the device, set the side switch to **Slave**, and connect the
   right USB-C port. `adb devices` on your computer then lists the device.
3. Send your app. Do the same after each change:

   ```sh
   ./qubix install --device my-app
   ```

4. On the device, open any other app and leave it with Esc. Home then shows your app after the
   built-in ones.

Apps in OCaml have no build for the device yet. [Install an app](06-qubix-command.md#install-an-app) has the
output of each command and how to take the app off again.

## Where Things Are

| In `apps/my-app` | What It Is |
| --- | --- |
| `src/main.zig` | Opens the first screen. It is `main.cpp` in C++, `lib.rs` in Rust and `app.ml` in OCaml. |
| `src/screens/` | One file for each screen: what it shows, and what the keys do. `counter.zig`, `.cpp`, `.rs` or `.ml`. |
| `src/model/` | The data of the app and its rules, without drawing. `count.zig`, `.hpp`, `.rs` or `.ml`. |
| `test/` | The tests in C++ and OCaml. In Zig and Rust they are in the files of `src/`. |
| `app.conf` | The name and the language, and more [about the app](03-screens.md#the-icon-and-appconf). |
| `icon.txt` | The Icon |
| `README.md` | What the app is, its keys and how to build it. Change it with the app. |
| `AGENTS.md` | Short rules for AI agents that work on the app. Delete it if you use none. |
| `build.zig`, `build.zig.zon` | How to build it, and where the [kit](../glossary.md#making-apps) is. |

Apps in Rust and OCaml also have the files of cargo and dune, their build tools.

**Why a model apart from the screen?** You can test a rule without pressing keys, and two screens
can share it.

**Where the app can be.** With a path, such as `./qubix new rust ~/code/my-app`, the app goes there.
It still takes the kit from this repository, so don't move either of them.

## Which Way to Choose

There are two ways to write an app with a screen for the CardputerZero, and Qubix OS opens both:

|  | A Qubix App | An App with the [Official Template](https://github.com/CardputerZero/Template) |
| --- | --- | --- |
| Languages | Zig, C++, Rust, OCaml (emulator only so far). | C++ |
| The screen is made with. | The kit of Qubix: lists, forms, dialogs and charts, in the theme of the user. | [LVGL](https://lvgl.io), a widely used library for small screens, with a look of your own. |
| Try it on a computer. | The emulator with all keys, or a test without a window. | A window of its own. |
| Runs in the stock launcher. | No, it isn't made for it. | Yes |
| In Qubix OS. | Everything in this guide. | Opens and closes, but [misses some things](13-official-template.md). |

Take the official template when your app should run in the stock launcher too, or when you know
LVGL. Take a Qubix app when it should feel like a part of Qubix OS. A program without a screen of
its own, such as a Python script, needs neither: run it in Terminal or in the Python app.

**Next:** [Screens](03-screens.md) · **Back:** [Making Apps](README.md)
