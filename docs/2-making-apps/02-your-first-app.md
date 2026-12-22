# Your First App

This page takes you from nothing to an app of your own that runs in the emulator, and then on the
device. The steps use Zig. C++, Rust and OCaml work the same way, with [other file names](#where-things-are).

## Make It and Run It

1. [Set Up Your Computer](01-set-up-your-computer.md) with Zig, Rust and OCaml, and
   [get the source](01-set-up-your-computer.md#get-the-source).

2. Open a terminal in the folder of the repository, and make an app:

   ```console
   $ ./qubix new zig my-app
   Created /home/ada/qubix-os/apps/my-app, a Counter app.
   Its screen is src/screens/counter.zig. ./qubix run my-app opens it, and ./qubix test my-app runs its tests.
   ```

   For another language, write `cpp`, `rust` or `ocaml` in place of `zig`.

3. Run it:

   ```sh
   ./qubix run my-app
   ```

   This builds your app and Qubix OS, and opens the emulator with your app in front. The first time
   it takes some minutes. Then you see a large 7 with the word `Count` under it.

4. Try the keys. Type on your keyboard, or click the keys of the device in the window:

   | Key | What It Does |
   | --- | --- |
   | **Z** and **C** | They take one away and add one. Hold a key to go on. |
   | **Enter** | It asks whether to set the count to 0. **Enter** again keeps it. **C** and then **Enter** sets it to 0. |
   | **Fn+H** | It shows all keys. Click **fn** on the device, then press H. |
   | **Esc** | It ends the app. Home comes back, and your app has a tile there, after the built-in ones. |

5. Close the emulator with Cmd+Q, or Ctrl+Q on Linux and Windows.

## Change What It Shows

1. Open `apps/my-app/src/screens/counter.zig` in your editor. At the end of `Counter` is `view`,
   which says what is on the screen:

<!-- from ../../templates/starter/zig/src/screens/counter.zig -->
```zig
pub fn view(self: *const Counter, b: kit.Builder) kit.Screen {
    return .{
        .title = "Counter",
        .body = b.column(.{
            b.textf("{d}", .{self.count.value}).font(.clock),
            b.text("Count").color(.muted),
        }).gap(.medium).center().grow(),
        .hints = keys.hints(),
        .modal = if (self.question) |*question| b.dialog(question) else null,
    };
}
```

2. Change `"Count"` in the line with `b.text` to `"Cups of Tea"`, and save the file.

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

You need `adb` and a USB-C data cable: see [What You Need](01-set-up-your-computer.md#what-you-need).

1. **Qubix OS must be on the device.** [Install it](../1-using-qubix-os/1-install.md) if it isn't there yet.
2. Switch ADB on in the Settings of the device, set the side switch to **Slave**, and connect the
   right USB-C port. `adb devices` on your computer then lists the device.
3. Send your app. Do the same after each change:

   ```sh
   ./qubix install --device my-app
   ```

4. On the device, open any other app and leave it with Esc. Home then shows your app after the
   built-in ones.

Apps in OCaml have no build for the device yet. [Install an App](06-qubix-command.md#install-an-app) has the
output of each command and how to take the app off again.

## Where Things Are

| In `apps/my-app` | What It Is |
| --- | --- |
| `src/main.zig` | It opens the first screen. The file is `main.cpp` in C++, `lib.rs` in Rust and `app.ml` in OCaml. |
| `src/screens/` | It has one file for each screen, which says what it shows and what the keys do. The first is `counter.zig`, `.cpp`, `.rs` or `.ml`. |
| `src/model/` | It has the data of the app and its rules, without drawing. The first file is `count.zig`, `.hpp`, `.rs` or `.ml`. |
| `test/` | It has the tests in C++ and OCaml. In Zig and Rust they are in the files of `src/`. |
| `app.conf` | It has the name and the language, and more [about the app](03-screens.md#the-icon-and-appconf). |
| `icon.txt` | It is the icon of the app. |
| `README.md` | It says what the app is, its keys and how to build it. Change it with the app. |
| `AGENTS.md` | It has short rules for AI agents that work on the app. Delete it if you use none. |
| `build.zig`, `build.zig.zon` | They say how to build the app, and where the [kit](../glossary.md#making-apps) is. |

Apps in Rust and OCaml also have the files of cargo and dune, their build tools.

**Why a model apart from the screen?** You can test a rule without pressing keys, and two screens
can share it.

**Where the app can be.** With a path, such as `./qubix new rust ~/code/my-app`, the app goes there.
It still takes the kit from this repository, so don't move either of them.

## Which Way to Choose

There are two ways to write an app with a screen for the CardputerZero, and Qubix OS opens both:

|  | A Qubix App | An App with the [Official Template](https://github.com/CardputerZero/Template) |
| --- | --- | --- |
| Languages | You can use Zig, C++, Rust or OCaml. OCaml works only in the emulator so far. | You use C++. |
| The Library for the Screen | It is the kit of Qubix, with lists, forms, dialogs and charts in the theme of the user. | It is [LVGL](https://lvgl.io), a widely used library for small screens, with a look of your own. |
| On a Computer | The emulator runs it with all keys, or a test runs it without a window. | It has a window of its own. |
| In the Stock Launcher | It doesn't run there, because it isn't made for it. | It runs there. |
| In Qubix OS | Everything in this guide works. | It opens and closes, but [misses some things](13-official-template.md). |

Take the official template when your app should run in the stock launcher too, or when you know
LVGL. Take a Qubix app when it should feel like a part of Qubix OS. A program without a screen of
its own, such as a Python script, needs neither: run it in Terminal or in the Python app.

**Next:** [Screens](03-screens.md) · **Back:** [Making Apps](README.md)
