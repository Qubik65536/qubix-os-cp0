# First start

## First boot and keyboard guide

**Full walkthrough.** First launch starts with a greeting and five keyboard
lessons, which teach the keys that setup needs. A fresh image then
configures Linux and restarts. On the first arrival, Home offers the
launcher tour. It begins with the other seven lessons. Esc declines it.
Replaying the tour leaves Linux alone.

**English and Simplified Chinese Pinyin are always available.** There is
no language selection step. Teach [Ctrl+Space](chinese-input.md#simplified-chinese-input)
in a working field. Keep text and focus in place when switching. The
interface language stays the same. Theme and key sounds are optional
launcher preferences.

*Interactive sketches.* Run `zig build catalogue` and open
`zig-out/setup.html`, or download the [offline demo](../../walkthrough.html).
The [preview](#first-time-setup) simulates the tour and
system setup.

**Built on the device's screen.** The system runs the greeting, the twelve
lessons, Home's offer and the tour natively, with the kit's Ui. All 24 examples
open on the real screen: Home, the lock screen, Search, or the built-in app that
the system opens as Home does. The summary's preferences row is planned. OS setup
on a fresh image has its screens and checks, but applying only writes a summary
and changes nothing in Linux yet; it waits for the device. Tested headless with
simulated keys and a manual clock; the lessons also on the device. See
[how it works](#the-walkthrough-on-the-device).

**The lesson screen.** *Built.* The greeting and every lesson centre a prompt
between corner marks: `$ ` and what the lesson types, in letters twice the size
of the system font. Typed letters are bright, the next one sits in the block
cursor, and those still to come are dim, as a shell suggests what comes next. A
key without a letter shows what it does, such as `Up` for Fn+F. The keys to
press follow under the prompt as small keys, those of a combination such as
Shift+A joined by `+`, while the cursor shows the result, `A`. The task and the
step sit at the bottom. The greeting puts the prompt left of the
cube. A line too long for the screen scrolls with the cursor.

| How the small keys light up | Why |
| --- | --- |
| A key is filled while it is down, a modifier too, before its letter comes | You see that the device noticed the key, and what is still missing |
| A tapped Shift, Sym or Fn stays filled until the next key. Two taps fill two keys, as for locking Shift | On the device a tapped modifier waits for the next key |
| The next key shows when the one before comes up | Otherwise a key would change before you saw it light up |
| A wrong key fills nothing, and the line under the keys says which one to try | Only the right keys are there to light up |
| After a lesson the key is Enter | It is the next key to press |
| The lesson for Pinyin shows its text field there instead | The candidates need the room |

The system can't see inside an app, because the app reads the keys itself. So
the system marks an example **done** itself only when it sees the result: a page
of Home, the lock screen, a search, Screen timeout in the settings file after
Settings, the number keys, apps closed and resumed in the switcher, GPS still
open after Editor, or every app of a list visited. That is 11 examples. In the
other 13 the result stays inside the app, such as a zoomed photo in Camera, and
only the app can see it. The system opens the app of an example with
`QUBIX_EXAMPLE` set to the example's name, and the app reports the example done
through the kit once it sees the result. Leaving the app then brings the guide
back as **done**. Without the report it comes back as **tried**. Tried examples
count apart in the progress, and All topics marks them **Tried**.

*Built; tested headless, not yet tried on a device.* All 24 examples can come
back as done. An example stays tried when the app is left before its result
shows, or when the result can't happen, such as a talk without a radio. Only the
keys of the user count, not what the app shows when it opens. The names are
stable, so an app can compare them. Settings and GPS get a name too, but the
system checks their examples itself.

| Example | Name | The app reports it done when |
| --- | --- | --- |
| One field, two inputs | `files-rename` | a folder is renamed to a name with a Chinese character |
| Editor | `editor-find` | a line was copied, and Ctrl+F then finds `square` |
| Calculator | `calculator-plot` | the graph of `plot(square(x))` is drawn |
| Find apps in Store | `store-code` | a search for the share code `N42` shows Field Notes |
| Messages and Radio | `messages-radio` | a talk is sent on Radio, and Tab is back in Chat |
| NFC cards | `nfc-share` | Share opens for the note of the tag |
| Camera | `camera-zoom` | a photo taken zoomed in opens in Gallery |
| Keyboard and mouse | `keyboard-mouse` | Modes switches from Type to Mouse |
| Audio scope | `scope-clipping` | a change of view brings Waveform, which marks clipping |
| Sub-GHz listener | `listener-bursts` | a change of view brings Bursts, the recent bursts |
| Infrared remote | `infrared-back` | after the Sound remote, the TV page with Back shows |
| Linux terminal | `terminal-columns` | the view switched to 80 columns and back to 40 |
| Run a script | `python-output` | a script has run to its end in the app, not stopped, with its exit status below its output |
| Settings | `settings-timeout` | (checked by the system) |
| GPS track | `gps-record` | (checked by the system) |

| Light the cube | A lesson | A combination |
| --- | --- | --- |
| ![The opening greeting with one letter typed, its prompt beside the cube](../../pictures/walkthrough-greeting.png) | ![The first lesson's prompt after a wrong key](../../pictures/walkthrough-lesson.png) | ![The Shift lesson: A in the cursor, and under it the keys shift, which is down, and a](../../pictures/walkthrough-shift.png) |

| The guide after an example | Done, back on Home | Tried in Camera | A list of apps |
| --- | --- | --- | --- |
| ![The guide after Turn the page, with the screen of the example](../../pictures/tour-guide.png) | ![Home with a check mark and done after the hint for Esc guide](../../pictures/tour-done.png) | ![The guide after Camera, marked tried](../../pictures/tour-tried.png) | ![Games and demos with trace seen and two apps still to try](../../pictures/tour-list.png) |

Details on the device, where the sketches are silent:

- **Replay.** Search on Home finds **Launcher tour** and **Keyboard guide**.
  Search stays behind a replayed guide, with its query.
- **Esc and Tab act on release** in the greeting, lessons and guide screens, so a
  hold can be practised. Holding Tab locks in the tour, but not in practice or
  before setup.
- **The offer** is a dialog over Home with **Tour** and **Later**. Enter takes
  the focused answer, Z/C move it and Esc means later.
- **Shift, Sym and Fn steps** are done by the key after them, since a modifier
  alone sends no key. That key arrives with its layer applied and says which
  modifier it carries: `A` with Shift, `!` with Sym. A `!` typed as Shift+1 on a
  computer asks for Sym, and a capital without Shift asks for Shift. A small
  letter does a Shift step, as the tap that ends Shift lock leaves it without
  Shift. Fn isn't reported with a key whose Fn layer gives another key, such as
  Fn+F, which arrives as up, so the arrow does the Fn step.
- **The guide** has no room for Fn+H in its hint bar, so it names it beside the
  next example. While an example runs on Home, the lock screen or Search, the
  hint bar shows its first key and **esc guide**. Once it is done, a check mark
  follows them, with **done** when it fits before the page dots.
- **In an app** the app's own hints show, and the app takes the keys. Fn+H shows the
  app's [help](keys.md#help-on-fnh). How to opens from the guide card, Home or a list.
  Quitting the app returns to the guide, or to the list in the network, sound and
  games examples.
- **The cube** of the typing breaks is the lock screen's cube at rest, smaller.
- **A fresh image** is one whose maker left the file `/etc/qubix/fresh-image`.
  Nothing else counts, so an existing system never runs OS setup.
- **OS setup on the device** lists the places of the time zone database
  (`zone.tab` in `/usr/share/zoneinfo`), each named after its city, with UTC
  first and the current offset read from its zone file. Without a database it
  falls back to the 24 sample places with their standard offset. Passwords show
  as stars, or as text after Ctrl+P, and stay in English. A wrong confirmation clears only the
  confirmation. A restart in the middle of setup starts it again; nothing typed
  is kept.
- **Wi-Fi in setup** lists the networks of a scan, strongest first, at most six,
  then **Hidden network** and **Scan again**. Enterprise networks show as
  unsupported. An empty or failed scan offers **Scan again**, **Hidden network**
  and **Continue offline**. The scan is a sample so far: the file that
  `QUBIX_WIFI_SCAN` names, `iw-scan.txt` under `QUBIX_LINUX_ROOT`, or three
  built-in networks.
- **A failed connection** offers **Retry**, **Change connection** and
  **Continue offline**, with the reason below. **A failed restart** keeps the
  finish screen and Enter tries only the restart again.
- **Scanning, connecting, applying and restarting** all go through one interface
  to Linux. Only its simulation exists: it connects to nothing, writes the
  choices to a file and restarts nothing.

| OS setup: time zone | Review and apply | Home offers the tour |
| --- | --- | --- |
| ![Time zone with par typed and Paris among the matches](../../pictures/setup-zone.png) | ![Review with every section done and the question before apply](../../pictures/setup-review.png) | ![The offer over Home with Tour and Later](../../pictures/tour-offer.png) |

| Wi-Fi networks of the scan | A failed connection |
| --- | --- |
| ![The sample scan: a secured, an open and an unsupported enterprise network, then Hidden network](../../pictures/setup-wifi.png) | ![Connection failed with Retry, Change connection and Continue offline](../../pictures/setup-connection-failed.png) |

| Start from | First launch | After the five lessons or Skip |
| --- | --- | --- |
| Fresh image | Greeting and five lessons | [Configure Linux](#set-up-a-fresh-image), review, apply and restart. Home offers the tour |
| Preconfigured image | Greeting and five lessons | Home offers the tour. Keep the existing account, network, clock and SSH settings |
| Existing installation | Greeting and five lessons | Home offers the tour. Preserve the Linux configuration and [default launcher](launcher.md#switching-the-default-launcher) |
| Replay from Search on Home | Reopen the tour (`tour`) or the keyboard guide (`gui`) | Return to Home without running system setup again |

Importing settings from a preconfigured image still needs testing.

### Walkthrough order

The greeting leads to the first five [keyboard lessons](#practise-the-keyboard):
letters, Shift, Sym, the arrows, and Esc and Tab. Finishing them or
pressing `0` continues to [OS setup](#set-up-a-fresh-image) on a fresh
image and to Home otherwise. On the first arrival, Home offers the tour
with **Enter tour** and **Esc later**. The tour starts with the remaining
seven lessons, then **Turn the page**. **All topics** lets you revisit an
example. The summary offers the full keyboard guide, preferences and Home.

**Why this order?** People switch on a new device to use it. Setup needs
only letters, Shift, Sym and the arrows, so the device works after about
25 key presses. The Home and Search lessons make sense once Home is on
screen, and the tour runs with the right clock and network.

### Returning to the guide

Finishing an exercise opens the guide once. It shows the result, what you
learned and the next example. For example, pressing `C` three times on Home
reaches page two. The recap shows the selected Keyboard tile and explains how
to cross the page boundary with `Z`.

There is no countdown. Enter starts the next exercise, as it moves on in
the greeting, lessons and setup. Esc resumes the same attempt and Tab
opens all topics. For 0.3 seconds after the guide opens, the keyboard
ignores Enter, so a double press cannot skip an example. After resuming, you can keep exploring
without another automatic interruption. Returning early shows **paused**.
Skipping leaves that exercise incomplete.

### Typing in the tour

**Light the cube.** Each typing break lights one face of the Qubix cube.
Correct letters fill in the face as you type. Each character of the final
greeting lights one square. Use the keyboard or the buttons beneath the screen.

1. **Opening.** Type `hi` and press Enter to start the first five lessons.
2. **Halfway.** After the network tools, hold Shift and press Q. The
   on-screen Shift button also works as a one-shot modifier.
3. **Finale.** After Games, type `Hi Qubix!`. Use Shift for the capitals,
   Space between the words and Sym then 1 for the exclamation mark.
   Enter opens the summary.

There is no timer. A wrong key leaves correct letters in place. Backspace
undoes the last input. Tab skips the exercise. In the opening, Esc skips
the greeting and lessons and goes to setup or Home. In the later breaks,
Esc opens the summary. Skipping the greeting still opens the five lessons. Use the three jump buttons in the
browser to practise the greetings without repeating the tour.

### Explore the launcher

The preview groups 24 examples into six topics. It shows the [Home](home.md) layout, status bar, page dots, key hints,
tile selection and [themes](../principles.md#themes) in use. Teach the required actions
on the device before asking for them. The example must work with the
browser sidebar hidden and without opening help.

Each exercise opens on the app with its selection and current values visible.
Show what the first key will do in the hint bar. The user can act immediately.
Reserve the full page of instructions for review.

**Full-size app.** Keep text at its usual size and use the
existing hint bar for the action and its effect. In [Settings](../apps/settings.md#design)
Display starts highlighted. Press Enter to see Screen timeout at **2 min**.
Tap `C` once to set it to **5 min**. Press Esc to check the Display summary.

When resuming a completed exercise, leave space between the last key hint and the check mark.
Add **done** only when it fits. Keep the Home page dots visible. In
[Messages and Radio](../apps/messages.md#design), the check mark alone leaves room for
all three actions, including **Esc guide**.

The [walkthrough sketch](emulator.md#browser-catalogue) shows the task above the
simulated screen. After success it names the next example. **Try again**
keeps completed exercises in the progress count.

In [Quick Controls](quick-controls.md#customising-quick-controls), replace Airplane with EXT power.
After `D`, follow the hints through Esc, Space, `quick`, Enter, `3` and `7`.
If you try a number in the six-row panel, the hint explains how to get
back to Home for Search.

Follow the hint bar for the next action and the way back. Esc cancels
an unfinished spelling, closes Search or returns from an app before it
opens the [tour guide](#returning-to-the-guide). On Home, one Esc opens it.
Replay the [keyboard guide](#practise-the-keyboard) from Search or the tour summary.
**Guides are replayed through Search.** On Home, press Space, type `gui` and press
Enter for **Keyboard guide**, or type `tour` for **Launcher tour**. Home has no tile
for them, and Fn+H on Home shows its keys.

**How to** shows three steps for each example, including where to start,
what needs setting up and which keys to use. Open it from the browser
or press `Fn+H` during an exercise or on the guide card. Esc closes the
instructions and keeps your place. Fn+H also works in a text field, where
`?` types as usual.
Use the keys shown in the exercise. Keep project names, sources and
unresolved design questions out of the instructions. In the network,
audio and games examples, Esc opens a list for that exercise. Select
another app with `F/X` and Enter. From the list, Esc opens the guide.

**Keys follow the screen.** On Home, `C` moves right, including across
page boundaries. In Search it types `c`. On an adjustable row, `Z/C`
changes that row's value. To compare colours, open **Theme and key sounds**
and select **Theme**. Esc cancels the change. In any launcher example or guide card,
[hold Tab to lock](keys.md#esc-and-tab). A short tap keeps its local action.
During [keyboard practice](#practise-the-keyboard), holds are simulated.

| Topic | Examples | Try it |
| --- | --- | --- |
| Home | [Navigation](home.md), [Lock](screen.md#lock-screen), [Quick Controls](quick-controls.md#quick-access-to-settings), [Settings](../apps/settings.md#design) | Lock during a search and unlock to resume typing. Press D, then Esc to return Home. Press Space, type `quick` and press Enter. Press 3 for Airplane, then 7 for EXT power. |
| Typing | [Search](search.md), [bilingual input](chinese-input.md#simplified-chinese-input), [Editor](../apps/editor.md#design), [Calculator](../apps/calculator.md#design) | Press Space to get the `~$` prompt. Press Fn+M, then Fn+L. Type `ssh`. In [Files](../apps/files.md#design), Tab shows N, M, R and D; R renames. In Editor, press Enter, Ctrl+M, Fn+X and Ctrl+C to copy a selection, then Ctrl+Tab twice and Ctrl+F. Plot a curve in Calculator. |
| Apps | [Store](../apps/store.md#design), [number shortcuts](home.md#number-keys-on-home), [app switcher](app-switcher.md), [network tools](../apps/network.md) | Try 2 on each page. Tap Tab on GPS, press X and Enter for Favourite key, then 7, and try it from page one. In Editor press Fn+Tab, Z and Backspace to close Settings, then Enter to resume GPS. |
| Sharing | [Messages](../apps/messages.md#design), [NFC](../apps/nfc.md#design), [Camera](../apps/camera.md#design), [keyboard and mouse](../apps/keyboard.md#design) | Press Tab in Messages. Hold Space and release to see the incoming text. In Camera try C, 6, 4, Esc and Z. In Keyboard, press Enter for USB, Fn+Esc to send Escape, Fn+Space for Modes and 2 for Mouse. |
| Sensors | [GPS](../apps/gps.md#design), [Audio scope](../apps/scope.md#design), [Sub-GHz listener](../apps/listener.md#design), [infrared remote](../apps/infrared.md#design) | Use C to compare readings, waveform and spectrum, or recent radio activity. In GPS, hold Esc, press Space, E and Enter for Editor, then Fn+Tab, Z and Enter: GPS kept recording. In Infrared, tap Tab for Sound and again for TV. Press N for page two. |
| Tools | [Terminal](../apps/terminal.md#design), [Python](../apps/code.md#design), [Recorder](../apps/recorder.md#design) and [Tracker](../apps/tracker.md#design), [games and demos](../apps/games.md) | Compare terminal widths and inspect script output. Press Space to record and R to save. Read Timed Notes, try a step pattern and explore the three standalone apps. |

**Try both inputs.** The rename example starts in [Files](../apps/files.md#design). Tab
shows N, M, R and D, and R renames the selected folder, Hello. Add a space,
press Ctrl+Space, type `shijie`, then choose `1` for 世界. Switch back
with Ctrl+Space and add `!`. The sketch uses a small sample dictionary and a host font. The
same switch works in the Search and Store demos and editable setup
fields. A Linux username still has to pass validation.

**Find an app.** In Store, press C twice to see Installed and Updates.
Press Space and type `N42` to find Field Notes. The sample search and
app previews work offline. No apps are installed.

### Set up a fresh image

The sketches use [Settings](../apps/settings.md#design) rows,
the kit's title and hint bars, and the [Qubix themes](../principles.md#themes).
Use `F/X` to move, `Z/C` to change a value and Enter to advance. In a field,
letters type. Use Tab or the arrow buttons to move. Esc goes back.

1. **Time zone.** Type part of a city or region, such as `par` or
   `america`. Matches start with the typed text. Tab moves to the list,
   which shows each place's local time and UTC offset. Enter picks one.
   The choice is a zone of the Linux time zone database, such as
   `Europe/Paris`, so summer time changes by itself. Review shows the
   place and its current offset. Continue needs a pick. `utc` finds UTC.
   The sketch lists 24 sample places.

   **Why a place?** People know where they are, not their offset. A fixed
   offset is wrong for half the year wherever clocks change.
2. **Device name.** Choose **Use sample** or type a fictional name using
   letters, digits and internal hyphens.
3. **Local account.** Enter a lowercase Linux username. Press Enter on
   Password and Confirm to supply matching samples. Try **Password mismatch**
   to correct the confirmation without starting over.
4. **Connection.** Choose a secured or open Wi-Fi network, rescan, or enter
   a hidden network name and select its security. Enterprise networks are
   marked unsupported in the sketch. For Ethernet, choose automatic
   addressing (DHCP) or supply a sample IPv4 address with prefix, gateway
   and optional DNS. A failed connection offers retry, change or offline.
5. **Date and time.** Use network time when connected. Offline setup and a
   failed sync let you enter the date as `YYYY-MM-DD` and 24-hour time as
   `HH:MM`. The preview checks calendar dates.
6. **Remote login.** Leave the SSH server off unless you want another
   computer to sign in to the CardputerZero. The [SSH app](../apps/network.md#ssh) connects
   in the other direction and works independently of this choice.
7. **Review and apply.** Check only the six system sections. Open a row
   to correct it. Choose the last row and press Enter to confirm. Retry
   a failed apply or return to review. A failed restart retries only
   the restart.
8. **Home.** Replay the launcher tour or keyboard guide. On hardware,
   check the clock, the account and [Network](../apps/network.md#network) after restarting.
   These checks are still pending.

Use fictional values. The preview simulates credentials, network changes
and restart. **Reopen** simulates an interruption in the same tab.
During OS setup it clears credential flags and resumes the first
unfinished section. **Reset** restarts the current example or returns to the opening greeting.
Jump links and failure buttons belong to the browser preview.

### Practise the keyboard

Practise each sequence on the keyboard or use the highlighted key below the
display. The prompt on the screen shows what the sequence types, with the next
key in the cursor and a combination's keys under it. Backspace undoes a step. Enter advances after a correct sequence.
Press `Fn+H` to browse shortcuts and Esc to return to the same step. Select a
lesson in the sidebar to repeat it. Press `0` to skip the remaining lessons.
When replaying the guide, finishing or skipping returns to the previous screen.

Lessons 1–5 come before setup. Lessons 6–12 open the launcher tour.
Replaying the guide runs all twelve.

| Exercises | Try it | Expected result |
| --- | --- | --- |
| 1–2 · Letters and Shift | Type `abc`, then hold Shift for `A` | `abc`, `A` |
| 3–4 · Symbols and functions | Tap Sym before each of `1 2 3`. Try Fn with `F X S D` | `!@#`, up, down, quieter, louder |
| 5 · [Esc and Tab](keys.md#esc-and-tab) | Tap and hold each key in turn | Back, Home, Tab and Lock stay inside practice |
| 6–8 · Shift modes | Tap once before `ab`, tap twice before `abc`, then unlock and type `a` | `Ab`, `ABC`, `a` |
| 9 · Mix the layers | Type `Hi Qubix!` with Shift and Sym | `Hi Qubix!` |
| 10–11 · Home and Search | Press `C`, Space, then type `f` and press Fn with `X` | Move right, open Search, type a letter and move down through results |
| 12 · [Pinyin](chinese-input.md#simplified-chinese-input) | Press Ctrl+Space, type `nihao` and select `1` | Commit the sample candidate 你好 |

Use the on-screen keys for combinations the computer reserves. The keyboard exercise
simulates modifier states and one Pinyin candidate. Real keyboard indicators,
input methods and account setup still need [device tests](../hardware.md#to-check).

## The walkthrough on the device

The system shows the [walkthrough](#first-boot-and-keyboard-guide) itself, before
Home: [walkthrough.zig](../../../system/walkthrough.zig) leads from the greeting
([greeting.zig](../../../system/greeting.zig)) through the [lessons](../../../system/lessons.zig) to
Home's offer and the [tour](../../../system/tour.zig). Each screen has a `view`, which the system
draws with `kit.ui.draw`. The greeting and the lessons show what to type with the kit's
prompt, `ui.prompt` in [prompt.zig](../../../kit/ui/prompt.zig): the lesson keeps what was typed,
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

[OS setup](../../../system/setup.zig) runs after the five lessons on a fresh image: one with
`/etc/qubix/fresh-image`, under `QUBIX_LINUX_ROOT` when that is set. Its screens check what
is typed. What changes Linux goes through one interface, `Linux`: scan for Wi-Fi, connect,
apply and restart. Each can fail, and setup offers to try again. The only one so far is a
simulation: it reads a sample scan ([wifi.zig](../../../system/wifi.zig) reads the format of
`iw dev wlan0 scan`), connects to nothing, writes the choices to `os-setup.conf` beside the
state file, without the password, and restarts nothing. Then the state file says
`os-setup yes`, and Home offers the tour.

The places of the time zone step come from the time zone database
([zones.zig](../../../kit/zones.zig)): `zone.tab` in `/usr/share/zoneinfo`, under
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
doesn't count. See [design](#first-boot-and-keyboard-guide) for what each app should see.

## First-time setup

The [full walkthrough](#walkthrough-order) begins with
[Light the cube](../../../catalogue/typing.js). Type `hi` and press Enter for the
first five [keyboard lessons](#practise-the-keyboard). Complete them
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

Exercises [start at full size](#explore-the-launcher). In `#settings`, Display is selected. Press
Enter to open Display. Tap C once to change Screen timeout from 2 min to
5 min. Z and C step through 30 s, 1 min, 2 min and 5 min. Press Esc to see
the updated summary. Reopen Display to check that the value stayed set.
These changes last only for the exercise.

In `#quick`, press D, then Esc to
leave the six controls, then Space on Home. Type `quick` and press Enter
to open the eight-row list. Press `3` for Airplane, then `7` for EXT power.
Esc after `3` cancels the selection.

The [guide](#returning-to-the-guide) returns once when you complete
each exercise. Enter starts the next one. Esc resumes the exercise with the
selection and any input intact. You can continue exploring without another
interruption. Tab opens all topics. Enter pressed within 0.3 seconds of
the guide opening is ignored, so a double press stays on the guide.

Try [locking](keys.md#esc-and-tab) immediately in `#style`, midway
through Search or in any app example. Focus the screen and hold Tab
for 0.6 seconds. Release it, tap Tab once and press Enter. The preview
uses the launcher's lock screen and keeps the current exercise underneath.
A short Tab still performs the app action. The keyboard guide simulates these actions
inside the final lesson.

Use `#look` for theme settings, `#pins` for
[number shortcuts](home.md#number-keys-on-home), `#switch` for the
[app switcher](app-switcher.md), `#quick` for Quick Controls, `#search` for the prompt,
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

Both pages use the [renderer](../../../catalogue/render.js). The
[tour](../../../catalogue/tour.js) runs Home, Search and Lock through Zig.
Each live example replays its own keys through the launcher so that drawing
another preview leaves its selection intact. The browser simulates number
shortcuts, the switcher and Quick Controls. In grouped examples Esc
opens a practice list. Use F/X and Enter to choose another app.
Browser code handles the sample Pinyin dictionary and the guided examples
using the same app sketches as the design document. The
[setup simulation](../../../catalogue/setup.js) keeps OS configuration separate
from the tour and skips it on an existing system. State lasts only in the
open page. No Linux settings or network connections change.
