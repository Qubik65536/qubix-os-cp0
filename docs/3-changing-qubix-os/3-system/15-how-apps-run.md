# How Apps Run

This page says how the system opens, pauses and closes apps, who gets a key, and what apps share.
Source: [child.zig](../../../kit/child.zig), [linux.zig](../../../kit/linux.zig), [held_keys.zig](../../../kit/held_keys.zig),
[clipboard.zig](../../../kit/clipboard.zig) and [apps.zig](../../../system/apps.zig).

## What It Does Now

- Each app is a program of its own. The system starts it and gives it the screen.
- **Up to eight apps stay open.** Opening a ninth ends the one that you used longest ago, but only once the ninth has started. Nothing ends
  for an app that can't start.
- **Most apps pause** when they leave the front. An app that works in the background keeps running.
- **[Official apps](19-official-apps.md)** read keys and draw by themselves, and end when you go Home.
- **All apps share one clipboard** for text.

### Apps in the Background

These keep running behind another app: Files, Terminal, Keyboard, GPS, Messages, Music, Camera, Recorder, Tracker, Aircraft, Radio and Tank Battle.
Aircraft does so only to let go of its receiver. Tank Battle does so only to end a [game for two](../4-apps/24-tank-battle-for-two.md) and let go of its connection. It pauses a game for one. Your app does so with `background = yes` in its `app.conf`.

## Decisions

| Choice | Why |
| --- | --- |
| Esc and Tab are held back in the app's kit too. | On the device each app reads the keyboard itself, and must not act on a key that the system takes. |
| A key belongs to whoever got its press. | The Enter that opens an app must not also press a button in it. |
| The system never waits for an app that reads nothing. | One app that hangs would else stop the system, and couldn't be left or closed. |
| An app ends for another one only after that one has started. | A script can have the right to run and still fail, such as one whose interpreter is missing. You would be left with neither app. |
| Without a thread that waits for its end, an app doesn't open. | The system would have to wait for it itself, and couldn't take it out of the front. |

## How It Works

### Leaving and Coming Back

1. You hold Esc or Tab, or press Fn+Tab. The system sends the app `focus off` and keeps a copy of its last screen for the
   [App Switcher](04-app-switcher.md).
2. Most apps are then stopped with the signal `SIGSTOP`. An app that works in the background goes on: its runtime draws nothing, drops its keys
   and passes on its ticks, so GPS keeps recording.
3. When you come back, a paused app gets `SIGCONT`. Then come the state of the device and `focus on`, which makes an app of the kit draw again.

Closing an app closes its input, which ends an app of the kit. One that takes longer than a second is killed. When Qubix OS itself ends, all apps are
asked at once and have 5 seconds together: see [From Turn Off to No Power](07-screen-lock-and-battery.md#from-turn-off-to-no-power).

In the emulator the system passes ticks and the state of the device to an app in the background, but never keys.

### An App That Takes the Place of Another

A ninth app takes the place of the one used longest ago. The same app with another file, an official app that waits, and an app of an earlier
example of the [tour](11-first-start.md) also end when another app opens.

1. The system starts the new app. If Linux refuses, Home says `X can't start.` and every other app stays as it was.
2. The new app is stopped with `SIGSTOP` as soon as its start has worked. Then it has only begun to load, so it hasn't drawn or read anything, and
   takes hardly any memory.
3. The apps that end are asked all at once, and have a second together.
4. The new app gets `SIGCONT`, and then the keys. So nine apps are there for about a second at most, and only one has the screen and the keys.

### An App That Reads Nothing

The system writes to an app only when the pipe has room. Other lines wait in the system, up to 128 for each app, and follow in their order when the app
reads again. Repeats of a key become one, and so do ticks, with their time added up. When many lines wait, a newer state takes the place of the older one,
and a new press is dropped together with its release. The release of an earlier press, the focus and the end of the input always come. So you can still
leave such an app, and close it in the App Switcher, which ends it by force after a second.

### Keys on the Device

In the emulator the system sees every key before the app in front. On Linux every app reads the keyboard itself, so the system and the kit share
the work:

- **No App in Front:** The system takes the keyboard for itself (`EVIOCGRAB`), so the keys of Home or the App Switcher don't wait in an app's
  queue. When an app comes back to the front, it drops the keys that came while it was away, and asks Linux which modifiers are down (`EVIOCGKEY`).
  Otherwise Fn of Fn+Tab would stay down for it, as the system alone hears it come up.
- **An app in the background** still reads the keys, and its runtime drops them. Its standard input carries only the focus, holds, levels and the warnings of the battery.
- **`QUBIX_CONTROL`** has the process ID of the system. An app reads its standard input only when the system is its parent, so a program that a shell
  in Terminal starts leaves its input alone.
- **`QUBIX_FRONT`** says where the count of the pauses is. Only Settings reads it, so that [an old Turn Off or Restart](07-screen-lock-and-battery.md#from-turn-off-to-no-power) isn't sent. An app that has `QUBIX_CONTROL` takes the count as missing when this one is empty or not there. An app with neither runs on its own, and nobody pauses it.
- **No app opens without the two.** Home makes the environment of its apps when the first one opens. If there is no memory for it, Home says
  `Settings can't start.`, with the name of the app, and the next try makes it again. An app without them would be paused and brought back, and never hear of it.
- **Esc and Tab** are timed by the system and by the kit of the app, on the same keyboard and with the same limit.
  [System Keys](05-system-keys.md#esc-and-tab) says what they do.

### The Keys for the Music

Fn+Q, W and E are ordinary keys for the app in front. An app that plays in the background gets them too, as the event `media` with
`play`, `previous` or `next`. The kit then calls [`mediaKey`](../../2-making-apps/07-how-an-app-works.md#more-functions-if-you-need-them) of that app.

- **Who Sends It:** The system does, over the standard input of each app in the background. On Linux it reads the keyboard beside the app in front.
- **How Often:** Each press sends it once, also when the key is held.
- **Keyboard** in front keeps them, as it does the volume keys: `takes_volume` in [apps.zig](../../../system/apps.zig).
- **A key that wakes the screen** does nothing else.

### What a Key Event Carries

- **Fn** is reported, also for keys that the Fn layer doesn't change, such as `fn+tab`.
- **Shift** is reported for every key, as in Shift+Enter. A letter typed with Shift is its capital.
- **Sym** is reported for a key typed with it, so the keyboard lessons can tell the `!` of Sym and 1 from another. The device has codes of their own for these
  characters, so the kit reports Sym also when a tapped Sym is no longer down.
- **Repeat:** The keyboard of the device sends no repeats, so the kit makes them: 400 ms after the last key went down, then every 33 ms, until it
  comes up or another key goes down. Esc, Tab and the modifiers never repeat. A keyboard that sends repeats itself gets none made. With Key
  repeat off in Settings nothing repeats. An app reads that setting at its start and when it comes back to the front. In the emulator a key
  repeats when that of the computer does, and a clicked key never does.

### One Owner for Each Press

The runtime passes on a key's repeats and its release only to the app that got the press. Leaving the front or coming back
forgets every key.

One key has several names, such as F, and Up with Fn. When Fn or Sym changes while a key is down, its release may come under another name than its
press. The kit gives the release the name of the press as soon as it arrives, before the system looks for its own keys. So A that comes up as Mute
still ends A. On Linux it knows the key by its code, and elsewhere by the layers in [keyboard.zig](../../../kit/keyboard.zig).

A key that was down before the app came to the front stays apart. An arrow that was held in the App Switcher doesn't end F in Editor when it comes up.

Inside an app, a change of screen hands the keys that are down over with `kit.HeldKeys`: their repeats and their release are dropped. The
screen that had them can get their releases at once, to end what they started. A fresh press always goes through, so a release that never came
can't swallow the next one.

Lists, tabs and the App Switcher move while a key repeats. They open, close or go back only on a fresh press, and leave keys with Ctrl or Alt to the
app. A text field that loses focus drops its unfinished word.

### Where Installed Apps Are

They live in `QUBIX_APPS`, or when that is empty or not set in `~/.local/share/qubix/apps`, on the device and on a computer. The home folder is `HOME`, or else
`USERPROFILE` on Windows, and only a whole path counts. Without one, Home and the emulator show no installed app, and `./qubix` says so and ends. Each app has a folder with `app.conf`, `icon.txt` and the
program, called `app`. Home shows only a **complete** app: the `app.conf` has the name of the folder and up to 2,048 bytes, and the program is a file that isn't
empty and may be run. A link in the place of the folder, the `app.conf` or the program doesn't count. The Store and `./qubix` ask the same, so a damaged app never takes the
place of one that works. A pipe in the place of a file is never opened, as that would wait for ever. [installed.zig](../../../system/installed.zig) reads up to 96 of them, together with the
[official apps](19-official-apps.md#how-it-works), when the system starts and after an app quits. The official ones get the places that are left.

The Store and `./qubix` install no app that would be one too many. They count the complete apps, without those that have a name of Qubix OS. Those
are the names of all built-in apps, also of the optional ones that a build can leave out, and `system` and `pinyin`. Home never shows an installed app with one, so it takes no
place. Official apps don't count there, as Home would leave out one of them. The Store and the script for the device have a copy of the names and of the number, and
`dune test` compares them with [apps.zig](../../../system/apps.zig).

### The Clipboard

It is one file, `clipboard` in `$XDG_RUNTIME_DIR/qubix`, which only the user can read and which is gone after a restart. Without that variable, or with
`QUBIX_HOME`, it is among the kit's state files and stays there. So a test never touches the real one.

It holds UTF-8 text of at most 256 KiB, as large as a document of Editor. Anything else is refused, never cut, and the last text stays. It is written
whole and renamed into place. In the browser it does nothing. Editor and Terminal use it.

### Programs in a Terminal

- The system puts `~/.local/bin` in front of `PATH` for the programs it opens. So a program that you put there, such as `yaegi`, is found.
- **Terminal** runs the shell, or the command it is given: one argument with `/bin/sh -c`, several as a program and its arguments. The screen of a
  command stays with its exit status until a key. SSH, Tailscale and T in a language app open Terminal this way.
- A program on a pseudoterminal, the interface that lets a program believe it has a terminal, starts with its signals as usual. So Ctrl+C stops it,
  however Qubix OS was started.
- The kit's input method has every key first. A word in Pinyin reaches the program only as the text that you chose. Fn+Ctrl+Space sends Ctrl+Space, a NUL
  byte. Terminal keeps a wide character in two cells, the second one empty.
- **The prompts of Python, OCaml and Go** run with echo off, and set prompts of their own where the interpreter allows, so the screen knows when an
  entry has finished. `yaegi`, the interpreter of Go, can't change its prompts `> ` and `. `: the screen takes one as a prompt only when the
  output stops right after it, at the start of a line. Its errors start with `eval:`, `vm eval:`, `panic:` or `runtime error:`. Ctrl+C ends it, so the
  screen says that the session has ended.

## Tested

- **Headless:** The tests also run through the whole system, with GPS recording behind Editor.
- **On the Device:** Pausing, coming back, and held Esc and Tab were tested with written key events and with real presses (Dec 21, 2026). The
  [pages of the apps](../4-apps/README.md) say what was tried with each.

**Next:** [Components](16-components.md) · **Back:** [Changing Qubix OS](../README.md)
