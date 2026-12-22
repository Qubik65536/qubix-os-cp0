# Sound, light, radios and power

## Orange keys for sound and light

| Orange key | Fn with | What it does |
| --- | --- | --- |
| Mute | A | Turns the sound off, and on again |
| Quieter, louder | S, D | The volume, in steps of 10% |
| Darker, brighter | U, I | The brightness, in steps of 10%, never below 10% |

![Home with a notice over its bottom: Volume 60%, with a bar](../../pictures/volume.png)

**Decided (Dec 21, 2026) and built; tested headless, not yet on a device.** These keys work
everywhere: on Home, on the lock screen, over every app and in Terminal. A change applies at once,
and a notice over the bottom of the screen shows the new level for 1.5 seconds. Louder also
turns a muted sound on. Held, a key repeats about 10 times a second, unless Key repeat is off in
[Settings](../apps/settings.md#design); mute doesn't repeat. The keys are the system's, and no app gets them.

The one exception is the volume keys in [Keyboard](../apps/keyboard.md#design): while it is in front, Fn+A, S and D
go to it, for the computer it is connected to, and the CardputerZero's own volume stays as it is. Its
brightness keys still change the CardputerZero. No installed app can ask for this.

## Radios and power

[switches.zig](../../../kit/switches.zig) switches them for Quick Controls and Settings: Wi-Fi with `nmcli radio
wifi`, Bluetooth with `rfkill` and then `bluetoothctl power on`, and the 5 V outputs with `brightness` in
`/sys/class/leds/ext_5v_out` and `grove_5v_out`. Whether they are on is read from `/sys` alone, which starts
no program.

## Volume and brightness

[device_controls.zig](../../../kit/device_controls.zig) reads and changes them, for the system and for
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
[apps.zig](../../../system/apps.zig) has `takes_volume`, and the system then opens it with
`QUBIX_VOLUME_KEYS=app`.

**The screen timeout** is there too. The system notes when a key was last used, also while an app is in
front, and looks once a second whether the time in `settings.conf` has passed. Then it writes 0 to the
backlight. Meanwhile it has the keyboard for itself, so on Linux too the first key reaches no app. It
gives the keyboard back when that key comes up. A program opened with `keeps_screen_on` starts the
time over. When Qubix ends it leaves the backlight on; stopped by `./qubix stop`, the script does that.

**Screenshots.** On Fn+J the system reads the display, the same way it gets the pictures for the app
switcher, and [screenshot.zig](../../../kit/screenshot.zig) writes the PNG. Then the app gets a
`screenshot` line for the notice.

| Variable | What it gives |
| --- | --- |
| `QUBIX_WPCTL` | a program in place of `wpctl`, which gets the same arguments |
| `QUBIX_BACKLIGHT` | a folder in place of the backlight, with `brightness` and `max_brightness` |

Both also work in the emulator, and the tests use such stand-ins.

## Power for a cap

A cap has no power until a program turns on the 5 V of its connector. `kit.caps`
([caps.zig](../../../kit/caps.zig)) does that for GPS, Messages, Listener and NFC, from a list of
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
transmits. The [hardware tests](../hardware-tests.md) use it.

**Keyboard's gadget** ([gadget.zig](../../../apps/keyboard/src/gadget.zig)) shares the only USB device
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
[pinyin.zig](../../../kit/pinyin.zig), is in every app and answers at once. The better words come from
librime, a library for Chinese input, in a program of its own,
[`qubix-pinyin`](../../../system/pinyin/main.zig), so that its memory is taken once and only while
someone types Chinese.

```text
app: input_method.zig ── pinyin_client.zig ══ pinyin.sock ══ server.zig ── rime.zig ── librime.so.1
      draws, takes keys    asks, never waits    lines of text    one for all apps
```

- **The protocol** is lines of text on a Unix socket, `pinyin.sock` in `$XDG_RUNTIME_DIR/qubix`,
  which only the user can open. The app sends `spell 7<tab>nihao`, and the answer is
  `words 7<tab>5 你好<tab>2 你`: the number of the question, then each word with the letters it uses.
  `learn<tab>zhang 张<tab>yu 煜` says what the user chose. See
  [pinyin_protocol.zig](../../../kit/pinyin_protocol.zig).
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

The tests run the program with a [stand-in](../../../system/pinyin/stand_in.zig) for librime that crashes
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
`background = yes` in its `app.conf` or `.background` in [apps.zig](../../../system/apps.zig),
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
([external_keyboards.zig](../../../system/external_keyboards.zig)), turns each key into the code that the built-in
keyboard sends for it, and writes that into the built-in keyboard's event file. Linux passes it on to whoever reads
that file. The built-in keyboard has a code for each symbol, so Shift+1 becomes the code of `!`, with Shift lifted
while it goes down. Repeats are left out, since the kit makes them.
The task sleeps in `poll` until a key comes, a device is added (inotify on `/dev/input`) or the
settings file changes. It takes devices on the USB or Bluetooth bus that have every letter, Enter and Space, and the
media keys that belong to one. It takes each for itself (`EVIOCGRAB`). When a keyboard goes away, its keys that are
down are let go. In the emulator the task doesn't run.

Each press has one owner. The runtime passes an app a key's repeats and its release only
after it passed the press ([held_keys.zig](../../../kit/held_keys.zig)), so the Enter that opened an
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
([help.zig](../../../kit/ui/help.zig)). Each frame of the Ui leaves its hints there, so Fn+H can list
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
program, called `app`. [installed.zig](../../../system/installed.zig) reads up to 96 of them, together with
the [official apps](official-apps.md#how-it-works), when the system starts and after an app quits.

`context` contains the theme and the device status. An app never uses a literal colour. It uses a
[colour role](../principles.md#themes) such as `theme.main` or `theme.highlight`, and the theme file defines the colour. A new theme is
therefore a new text file, like [default.theme](../../../kit/assets/themes/default.theme).
