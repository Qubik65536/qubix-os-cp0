# Plan

One step at a time: agree on it, build it, try it, go on. A step is done when its
tests pass, the documents match, and it has been tried in the emulator or on the
device.

[Now](#now) · [Next](#next) · [Later](#later) · [Done](#done) ·
[Design review](#design-review) · [Ideas](#ideas)

## Now

> [!IMPORTANT]
> Qubix OS first ran on a CardputerZero on Dec 21, 2026: `./qubix push` opens it there.
> The apps are still tested with the emulator and simulated Linux files. Track
> [hardware checks](device.md#to-check).

### Where things stand (Dec 20, 2026)

Read this first when picking up the work.

**Built.** Every Home tile opens a first version of its app, all tested headless with
simulated hardware: Settings, Files, Terminal, Network with Wi-Fi channels, SSH, Keyboard
and mouse, GPS, Messages, the Sub-GHz listener, NFC, Calculator, Editor, Tailscale, Python,
OCaml, Rust, Go, Infrared, Store, Recorder, Scope, Tracker, Camera, Trace, Bank Shot and
Key Lab. Home has Quick Controls, settings in Search, number keys, the app switcher, Tab
lock over apps and apps that keep running in the background. The kit has Pinyin input, a
[layout of elements and components](design.md#layout-and-components) with selectable rows
and tiles, cut titles and list labels, and charts with gaps and a threshold. Key events
carry Shift, Sym and repeats. The kit's helpers for commands, paths, local time, audio, WAV
and SPI replace the apps' own copies. Every built-in app except the three games, and the
catalogue's own screens in all four languages, use the layout, and every text input takes
Pinyin. Keyboard sends Shift with other keys, Editor indents blocks, and NFC writes a plain
note. Calculator has its whole design: tools, complex numbers with a `real` and a `cplx`
mode shown in the title, graphs, bases with an optional width, and units. First launch
greets, teaches the keys and offers the tour; all 24 tour examples run, 11 of them marked
done by the system. OS setup scans Wi-Fi, handles a failed connection or restart and
lists time zones, but only simulates its apply. The lock screen shows the Wi-Fi name and
goes dark after the screen timeout. Infrared has its edit menu on M, GPS saves each track as
GPX, NFC opens a link after a dialog, `QUBIX_LORA_SETTINGS` sets Messages' radio, Terminal
sends wheel events, and Python, OCaml, Rust and Go show a run on their own output screen,
where New opens Editor without writing a file. The kit and the C interface let an app
report its tour example done, and the system counts it, but no app reports one yet.
`./qubix push` builds Qubix for the device, sends it over ADB and opens it in place of the
stock launcher, which comes back when Qubix quits; `stop`, `log`, `screenshot` and `key`
help with checks there. Tried on a CardputerZero on Dec 21, 2026. Every screen has a plain
background (decided Dec 21, 2026). The welcome screen and the keyboard lessons centre their
content as one block between the title and hint bars: the lesson's name, a large prompt in
corner marks where typed letters are plain, the next one waits in the block cursor and the
rest show dimly, then one sentence and the step; a combination shows its result in the cursor
and its keys as small marked keys.

**Decided (Dec 20, 2026): Go as the third REPL language**, through `yaegi` v2, an
interpreter of Go that checks types before it runs. Its prompt uses about 69 MB. It is one
static binary, built off the device by the release workflow and attached to each release
with its licences. Rust's REPLs need more memory than the device has, so Rust only runs
files. Ctrl+C ends yaegi instead of stopping the entry, so the screen says the session ended.

**Decided (Dec 20, 2026): an app reports a tour example done.** The system starts an app
for an example with `QUBIX_EXAMPLE` set to the example's name. When the app sees the result,
such as a zoomed photo in Camera, it tells the kit, which writes `example done` on its
standard output, where the system already reads `sync`. The C interface gets the same call.
Without it, the guide still comes back as tried.

**Decided (Dec 20, 2026), not built yet:** a clipboard shared by Editor and Terminal,
where Ctrl+V pastes (bracketed when the program asks) and Fn+Ctrl+V sends Ctrl+V; Fn+H opens
a help layer drawn by the kit. The kit's chart gets a bar gap, labelled guide lines and a
colour for unlit bars, and its title cut can keep a suffix or the end, so Files shows a deep
folder's last name again.

**Decided (Dec 21, 2026), not built yet:** the [Store](design.md#store) offers every app
of the official CardputerZero catalogue as well as Qubix's own, and a tap of Tab switches
between the two. Official apps install with `apt` and open from Home, where Qubix hands
them the screen and keyboard. Still open: more settings (time zone, device name, SSH
server, key sounds) and the folder for themes.

**Next.** Work on several of these at once, in parallel where the work splits by folder,
and keep going: the apps matter most.
1. Use the new kit pieces in the apps: `ui.selectable` in the listener, `ui.selectedRole`
   in Recorder, `ui.selectableTile` in Infrared, the list row in Calculator's history, the
   title cut in Files and Terminal, and Shift and Sym in the keyboard lessons.
2. Make the apps of the 13 tried examples report them done with the kit's new call, then
   build the other decisions above.
3. Grow every app towards its full design, as each section of [design.md](design.md) says.
   Build what the design already decides, test it with simulated hardware, and update the
   Built paragraph. Where the design is silent, propose it as a design round.
4. Before step 8: the [hardware checks](device.md#to-check), the release workflow (no
   version tag has been pushed yet) and the device's memory with the language tools.

**Checks before each commit.** The list in [AGENTS.md](../AGENTS.md), plus
`./qubix compare templates/zig templates/cpp templates/rust templates/ocaml` (it must say
all the same) and its `--fuzz 100`, `zig build catalogue` with the browser checks of
`catalogue.html?test` and `setup.html?test`, the root build for x86_64-windows,
x86_64-linux and aarch64-linux, and in `emulator/` `cargo clippy --target
x86_64-pc-windows-gnu --all-targets -- -D warnings`, which needs the MinGW compiler.
CI runs the builds and tests on macOS, Linux and Windows, but not the compare or the
browser checks.

### 6. Core apps

Build them in the emulator first, with simulated Linux files, as far as they go without a
device. The checks that need hardware wait for [step 8](#8-on-the-device). Start with the
simplest app of each kind and grow it.

**Progress (Dec 19, 2026).** First versions, each opened from its Home tile:
[Calculator](design.md#calculator) with expressions, functions, variables, your own
functions, angles and an editable history, [Network](design.md#network) with each
connection, its netmask, gateway and signal, and the default route, and
[GPS](design.md#gps-track-logging) with the trail, three pages of readings and the trip
statistics. Both are tested with simulated files: Linux's network files and a recorded walk.

**Progress (Dec 20, 2026).** First versions of [Settings](design.md#settings), with its six
groups saved to a settings file and Quick Controls swapped by number, [Files](design.md#files),
which opens files in [Editor](design.md#text-editor), and [Terminal](design.md#terminal),
with a real shell at 40 or 80 columns. A theme changed in Settings applies when it quits,
and Files shows a file's new size when Editor quits. Tested headless through the system.


**Progress (Dec 20, 2026, later).** Home has [Quick Controls](design.md#quick-access-to-settings),
[settings in search](design.md#settings-in-search) and [number keys](design.md#number-keys-on-home).
Holding Tab locks over a running app, and the [app switcher](design.md#app-switcher) resumes
paused apps. Step 7's apps have first versions with simulated hardware:
[Wi-Fi channels](design.md#wi-fi-channels), [SSH](design.md#ssh), [Tailscale](design.md#tailscale),
[Keyboard and mouse](design.md#keyboard-and-mouse), [Messages](design.md#lora-text-and-voice),
the [listener](design.md#sub-ghz-listener) and [NFC](design.md#nfc). So do
[Python, OCaml and Rust](design.md#python) and the three [games](design.md#games-and-demos).


**Progress (Dec 20, 2026, wave 2).** [Pinyin input](design.md#simplified-chinese-input) in the
kit and Home search, the [voice recorder](design.md#voice-recorder), the
[audio scope](design.md#audio-scope), the [chiptune tracker](design.md#chiptune-tracker),
[Infrared](design.md#infrared-remote), the [Store](design.md#store) and
[Camera](design.md#camera), each with simulated hardware. Editor gained replace,
selection, cut/copy/paste, brackets and crash recovery; Files creates, renames and
deletes; Terminal has the [Fish profile](design.md#optional-fish-profile).
The language apps open a REPL screen of their own for Python and OCaml; Rust runs files
only, because its REPLs need more memory than the device has. Holding Esc or Fn+Tab keeps
apps open for the [app switcher](design.md#app-switcher), where Backspace closes one, and
GPS, Messages, Terminal, the recorder and the tracker keep working in the background.
Next: the kit's layout and components, a typed language to replace Rust's REPL, Pinyin
in every app, and native first-time setup.

**Progress (Dec 20, 2026, background apps).** [Apps that work in the background](design.md#installed-apps)
keep running out of the front: GPS, Messages, Terminal, the recorder and the tracker, and any
installed app with `background = yes`. The kit tells an app `focus off` and `focus on`, and
draws nothing and passes no keys while it is away. Backspace in the
[app switcher](design.md#app-switcher) closes an app. The keys chosen for Files, Editor and
Terminal are in the [shortcuts](design.md#shortcuts), and the tour teaches them. Tested
headless, including GPS recording behind Editor through the system; not on the device.

Build Settings, Terminal, Calculator, Files, Text Editor and the [app switcher](design.md#app-switcher).

- Test [Home number keys](design.md#number-keys-on-home) on full and partial
  pages. Check that `1` to `6` follow visible tiles and `7`, `8`, `9` and `0`
  keep their favourites across pages. Try both keys on a favourite tile.
  Verify that empty positions open nothing and that Search and apps receive digits.
- Open [Settings](design.md#settings) from its tile. Change the screen timeout in
  Display, press Esc and verify the category summary updates. Reopen Display and
  check that the timeout row stays selected.
- Add [settings to Home search](design.md#settings-in-search). Test three
  two-line results, prefix ordering across apps and settings, scrolling to
  a fourth match and an empty result. Test Fn+L and Fn+M with a short list
  and at both ends of a long list. Open Screen timeout directly, change
  it and press Esc. Check the query, selection and updated value.
- Add [Quick Controls](design.md#quick-access-to-settings) to Home.
  Test the default and custom orders, moving with `F/X` and changing
  values in place with `Z/C`.
- Test [swapping controls](design.md#customising-quick-controls) by number
  and with `F/X` and Enter. Swap two active rows, swap in a spare and cancel
  a pending swap. Check that Home shows six distinct controls in order and
  that adding EXT power while it is off leaves it off.
- Open [Terminal](design.md#terminal) with a real local Linux shell. Check that
  `printf 'one\ntwo\n' | wc -l` prints 2. Test completion, Ctrl+C, job control and a
  full-screen editor. Check `stty size` at 40 and 80 columns. Pan with F4/F5 and
  verify F6 preserves the working directory and running jobs.
- Try the [optional Fish profile](design.md#optional-fish-profile) in both themes.
  Check long folder names, the failure marker, Right to accept a suggestion and
  Tab for completion. Switch back and verify the original shell and its settings
  are unchanged.
- Test [Calculator](design.md#calculator) with variables, complex numbers, angles in degrees
  and radians, bit shifts and unit conversions. Check that Tab finds tools, Enter inserts
  an editable example and Esc preserves a draft. Compare the history for typed and
  inserted expressions. Plot a user-defined function and check the cursor coordinates
  after panning and zooming.
- Open files in [Editor](design.md#text-editor) from Files. Check that `X`
  moves down in View. Press Enter and check that `x` types and `Fn+X`
  moves down. Press Esc to return to View without losing the edit.
  Verify that Tab indents and Ctrl+Tab preserves each document's cursor and draft. Test saving
  when the disk is full and recovering edits after a crash.
- Test [Ctrl+Space](design.md#simplified-chinese-input) in every text entry
  path, including Search, Settings, file names, Editor, Find and Replace,
  Terminal and the kit's input demo in all four languages. Enter `A你好B`
  and verify the exact UTF-8 text, cursor position and selection. Test
  held keys, cancellation, field changes and switching during composition.
  Check that switching cannot submit, insert a space or trigger app actions.
  Check all six candidate positions, page changes, an incomplete final page
  and popup placement near the bottom and right edges. Return across a
  blank line and verify that the next word goes in the original column.
- Try the [app switcher](design.md#app-switcher) with one, two, six and
  eight apps. Open with Fn+Tab. Check both ends of the strip and the selected app's preview,
  task and memory. Resume with Enter. Cancel with Esc and verify that
  Editor still has its unsaved draft and cursor position.
- Close apps in the switcher with Backspace: the first, the last and the one you came from.
  Check that the next app takes the place, that Esc then stays on Home, and that closing the
  last app returns Home. Close Editor with an unsaved change older than three seconds and
  check that it offers the draft next time.
- Start a GPS recording, hold Esc and use Editor for a minute. Check that the switcher marks
  GPS **running** and that its time has moved on when it is back. Repeat with a Terminal job,
  a recorder take and a playing tracker loop. On the device, check that an app in the
  background never draws over the app in front and never acts on its keys.

## Next

### 7. Network and hardware tools

- Give [Network, SSH and Tailscale](design.md#network-ssh-and-tailscale) separate Home tiles.
- Test the [IP panel](design.md#network) with simulated Wi-Fi and Ethernet.
  Select each with `F/X` and check the details below the list. Disconnect the
  selected connection. Check that its old values clear, the selection stays
  put and the star follows the default route. Disconnect both and check for
  `No route`. Reconnect and verify the new values.
- Compare [Wi-Fi channels](design.md#wi-fi-channels) 6 and 11 in the
  simulator. Use `Z/C` to move and `B` to change bands. Check that the chart,
  count and strongest signal agree. An empty channel clears the signal.
- Test [outbound SSH](design.md#ssh) with simulated data. Pin and unpin a
  connection, check selection and ordering, then reopen the app. Verify each
  entry appears once and `p` reaches the remote shell during a session.
- Check that [Tailscale](design.md#tailscale) opens on the active network's devices.
  Check `S` on online and offline devices. Press `T` and test cancelling and confirming a switch.
  Press `P` in device details. Check a change from relay to direct and
  verify that the chart keeps the last six checks separately for each device.
- Try [Keyboard and mouse](design.md#keyboard-and-mouse) with simulated USB
  and Bluetooth LE connections. Check the USB warning, cancel pairing and
  reconnect to a saved computer. Switch destinations and drop a connection
  mid-drag. Verify that only the selected computer receives input and no
  held key or queued event carries over. Repeat the [hardware checks](device.md#to-check)
  when a device is available.
- Try all five [session modes](design.md#session-modes) on both connections.
  Type `fxzc`, click a target in Mouse, advance a slide and pause music.
  Check that selecting a macro sends nothing until confirmed. Edit a saved
  phrase with [Ctrl+Space](design.md#simplified-chinese-input), send a
  shortcut and interrupt a long text. Check for stray keys after changing
  modes, cancelling or disconnecting.
- Open Modes with `Fn+Space`. Try numbers, `F/X` and Enter. Esc cancels.
  Check that the computer receives no part of the menu shortcut or navigation.
  In Type, send `Fn+Esc` and check for one Escape. Check that a tap of Esc
  returns to Devices. Test `Alt+Tab` and `Ctrl+Esc` on the connected computer.
  Verify that [holding Esc or Tab](design.md#esc-and-tab) for 0.6 seconds
  goes Home or locks without sending a tap.
- In [Mouse](design.md#mouse-controls), click a file, drag it into a
  folder and scroll down. Repeat with Space, Enter and the `D` toggle.
  Try each method during another drag and hold `D` through key repeat.
  Check right and middle clicks and both scroll directions. Interrupt a
  drag with Modes, focus loss and disconnection. Verify that the first
  click after returning works and the button comes up.
- Open [Media](design.md#media-remote) with `Fn+Space` then `3`.
  Test both rows without Fn over simulated USB and Bluetooth LE.
  Press `E`, `D`, `Q` and check the order of commands. Hold each key and
  check that only quieter and louder repeat. Verify that opening Modes
  stops repeats and that the CardputerZero's own volume stays unchanged.
- In [Slides](design.md#slides), advance, go back, blank and restore the
  presentation in all three views. Tap `V` through Controls, Elapsed and
  Countdown and back to Controls. Verify the next-view hint at each step,
  including overtime. Hold `V` through key repeat and check that the view
  changes once. Try the cycle while running, paused and blanked.
  Check that eight minutes elapsed leaves two minutes in a ten-minute
  talk. Cross zero and check for one minute of overtime at eleven minutes.
  Verify that adjusting the duration, changing views and resetting the
  timer leave the presentation untouched.
- Open [Macros](design.md#macros) with `Fn+Space` then `5`. Select different
  rows in Shortcuts and Text. Alternate `Z` and `C` and verify that each
  tab keeps its own selection and preview. Check that browsing sends
  nothing and holding Enter sends once. Send Welcome, then Start show.
  Stop a longer phrase with Esc, Modes or a lost connection. Check that
  reconnecting never sends the rest.
- In the [macro form](design.md#editing-macros), create and edit both
  kinds of action. Check that Tab preserves each field and Ctrl+S works
  from either field. Try an empty name and empty text. Use Ctrl+Space
  in the name and text, cancel composition, then discard a draft.
  Verify that the original survives cancellation and no editing or
  saving keystroke reaches the connected computer.
- In the [Shortcut field](design.md#editing-macros), toggle each modifier
  on and off. Build `Ctrl+Shift+K`, save and reopen it. Try F5, Tab and Esc
  as the main key. Switch between simulated Linux, Windows and macOS
  profiles. Check that stored keys stay fixed and that Ctrl never turns
  into Cmd. Test saving a literal `Ctrl+S` and sending it from the list.
- Continue with [GPS](design.md#gps-track-logging), [LoRa text and voice](design.md#lora-text-and-voice),
  the [Sub-GHz listener](design.md#sub-ghz-listener) and [NFC](design.md#nfc).
  Simulate loss, late packets, a busy channel and an exhausted airtime
  budget before any tests on two devices.
- In the listener, select a channel with `F/X` and press `C` to follow it in
  Scope. Tune a different channel and press `Z` to check the selection in
  Levels. Press `Z` again to open Bursts. Select an older burst, switch away
  and back, then check that Enter saves the same reading.
- In [NFC](design.md#nfc), read a note, web link, contact card, map pin
  and calendar event without a music library. Share each by both methods.
  Read back each record and compare its type and fields, including the
  event time zone. Check that the source tag ID stays local.
  Check write confirmation and verification, a used, read-only or undersized
  tag, and removal during writing. Check that a temporary share ends after
  one complete read, after 30 seconds or on cancellation.
  Simulate an unreadable tag and a linked music card. Check that a second
  tap or a missing album leaves playback unchanged.
  Test playback with the [local player](design.md#local-music-and-bluetooth-receiver)
  once available.
- Repeat the [shared input checks](design.md#simplified-chinese-input) in
  Messages, NFC and SSH. Check byte limits, a draft that survives switching
  languages, and forwarding a reserved shortcut to a terminal program.
- Check that Tab preserves a Chat draft. Send two texts to Radio in quick succession.
  Verify the latest preview expires without interrupting speech and both texts stay in Chat.

## Later

### 8. On the device

*Waits for a CardputerZero.* Everything before it is built and tested in the emulator.

Install the Debian package alongside the existing launcher.

- After installing, Qubix OS is a tile in the existing launcher. Nothing else changes.
- Test [switching the default launcher](design.md#switching-the-default-launcher)
  in both directions. One command changes the next boot while the current
  session stays open. Verify the running and saved launchers before and after
  rebooting. Check changing back before reboot and repeating the same command.
- With `--now`, check that the new default takes over the display and keyboard
  immediately and still starts after reboot. Both launchers stay installed.
  The original launcher files stay untouched.
- Removing the package brings the existing launcher back by itself. So does a Qubix OS that
  keeps crashing when it starts.
- Check the [caps](device.md#caps) and finish the [hardware checks](device.md#to-check).

### 9. SD card image

Build our own SD card image from the [Debian package](#8-on-the-device).
Include the time zone database so [setup](design.md#set-up-a-fresh-image)
can search places offline.
Test [first boot](design.md#first-boot-and-keyboard-guide) on a fresh
image, then with an existing configuration. Check offline setup, retries
after interruption and the first restart. Verify that system setup runs
only when needed.

## Done

1. **Emulator and home** (Dec 18, 2026). The kit, the home screen in both themes, and the emulator with
   both skins, the side panel, the keyboard layers and rendering at the resolution of the monitor.
   Tried on macOS only.
2. **The Linux connection** (Dec 18, 2026). The kit writes into the framebuffer of Linux, reads its key
   events, and gets battery, Wi-Fi and time from it. The emulator also supports the framebuffer and key pipe
   interface. Tested with simulated files and a compatible app. Device tests are pending.
3. **Automatic builds** (Dec 18, 2026). Every change is built and tested on macOS, Linux and Windows.
   Nobody has used the emulator on Linux or Windows yet.
4. **Search and lock screen** (Dec 18, 2026). Space searches, holding Tab locks, holding Esc goes home.
5. **The `./qubix` command** (Dec 19, 2026). `./qubix new`, `install`, `run`, `test` and
   `compare` for Zig, C++, Rust and OCaml. The demo catalogue has the same 72 demos in all four
   languages, and `./qubix compare` checks that they draw the same frames: 13,128 frames from
   scripted walks and 27,000 from 300 random walks. Installed apps open from Home, and
   `./qubix run` opens one at once. The emulator lists built apps in its panel and shows when
   a program has quit. The first sample app is the Christmas tree. A release workflow builds
   ready-made downloads; none is published yet. Tested in the emulator and headless. OCaml
   apps have no device build.

## Design review

**[UI kit review](../ui-kit-review.md) (Dec 21, 2026). Design complete.
Implementation pending.** The [implementation sequence](../ui-kit-review.md#implementation-sequence-and-acceptance-checks)
groups all findings A1–F2 and their checks. Track each group separately.
Recheck each finding against the current tree. Keep the original examples
as a comparison while the new contracts are introduced.

1. Reproduce held-key, release and focus failures. Fix dispatch, Calculator
   and the affected catalogue demos first. Exercise the real input method.
2. Establish the screen, control, storage and navigation contracts below.
   Migrate Search, Counter, Tools and a two-field form as examples.
3. Apply the [layout and control refinements](design.md#layout-and-control-refinements).
   Check narrow content, layers, both themes and storage limits. Share control
   behaviour across apps, with a direct test for each extracted operation.
4. [Share the bindings](design.md#sharing-language-bindings) and use the
   registration helpers. Check one older app, one fresh app per language
   and one deliberately mismatched interface. Preserve standalone builds.
5. Deliver Counter as the default starter and keep all 72 demos with
   `--catalogue`. Complete the [catalogue entries](design.md#catalogue-entries),
   browser comparisons and individual demo corrections. Finish migration
   and update the reference, guides and test coverage with each change.

Keep the existing `Now` work separate. For the UI kit, start with the
[press and release cases](../ui-kit-review.md#b1-define-who-owns-each-press-repeat-and-release).
Record the checks run, outstanding device checks and the next group here.

**Checklist.** One line per finding: `[ ]` open, `[x]` done. A done line says what changed
and how it is checked, and what is left to check on the device.

- Group 1, input
  - [x] B1. Who owns each press, repeat and release. A press's repeats and release go only to
    who saw it go down (`kit.HeldKeys`, `KeyEvent.phase()`); a transition hands held keys
    over; a fresh press always counts. Tests fail without each fix. On the device (Dec 21,
    injected keys): holding Esc over Terminal goes Home, Fn+Tab opens the switcher once, and
    an Enter held on a tile opens it once without reaching the shell. Real keys: the Sym and
    Fn flags in the Modifiers demo are right. Found on the device and fixed (Dec 21): an app
    acted on a held Esc before the system took it, and the system also passed each tapped Esc
    or Tab to the app over its pipe, so a tap counted twice. Now a plain Esc or Tab is held
    back until it is known to be a tap; a hold is the system's alone. Checked with written
    key events; still to check with your own presses.
    Tailscale, Recorder and Keyboard follow the same rule: a fresh press always counts, and
    a held key acts once.
  - [x] B2. One focus and text input contract (the input parts). Releases reach the text
    field; two Ctrl+Space taps restore English in Calculator; fields in Text entry, Form,
    List and Search get every key first.
  - [x] E3. The lessons affected by input: a held Enter into a demo, Help over Hold key,
    Ctrl+C in Slider, Checkbox toggling once, Modifiers and Key events showing every flag.
- Group 2, screen and control contracts
  - [x] A1. A screen's view returns `kit.Screen`: `view(self, b: kit.Builder) kit.Screen` with
    title, body, hints, layers and status; old `view(ui)` still runs on the same renderer.
    Search and Settings migrated with identical pixels (800 random frames for Search);
    Counter, Inventory, Stopwatch and Tools in `kit/examples/tools`. Same on the device.
  - [x] A2. Composition predictable: every child slot takes one element, an optional one or a
    list; borders and overflow compose; text alignment apart from child placement.
  - [x] A3. Lifetimes visible: builder text is copied into the frame (`b.format`,
    `b.borrowText`); misuse is recorded and logged once. Frame storage: Settings 137 B and
    36 elements per frame, of 8 KiB and 256.
  - [x] A5. Navigation shared by custom and standard menus: `kit.Navigation` and `kit.MenuApp`;
    Tools is one declaration; each entry keeps its state, only the open screen gets keys and
    time, `.quit` passes through. Tested: two Counters stay independent.
  - [x] B2. Form focus and typed change events: `kit.Form` gives keys to the focused field
    first and names the field that changed, such as `.{ .changed = .brightness }`. Tested with
    Volume and Brightness, and Contact (validation, a question, English and Pinyin).
  - [x] B3. Controls (slider, stepper, switch, checkbox, choice) take their own keys, give their
    own hints and answer changed, used or ignored; lists and tabs use bindings.
  - [x] B4. `kit.Confirmation` names the answer, needs an explicit starting answer and owns
    every key while open. Counter and OS setup use it (a held Enter no longer applies setup).
    Files, Infrared, Tailscale, NFC, Store and Recorder ask with it too, each keeping its
    starting answer. `escape` says which answer Esc gives; Recorder uses it for "Esc again
    discards", so the question handles every key itself.
  - [x] Hints generated from active bindings: `kit.Bindings` with `match`, `hints`, `remap`,
    `relabel` and `group`; a dialog's hints replace the screen's and come back; `.back`
    joins `kit.Action`.
- Group 3, layout, limits and shared controls
  - [x] C1. Predictable space: `kit.ui.roomLeft` and `rowsThatFit`; a development build reports
    overflow. Calculator's prompt (3 px over) and Search (1 px) fixed; tests with zero to five
    history entries. On the device, Calculator's prompt stays inside its body.
  - [x] C2. Narrow, long and dense content: `kit.fit` cuts by cells and keeps characters whole
    (six apps had their own, four cut bytes); dense charts group samples; long values end in
    `...` inside their row.
  - [x] C3. Layers paint in a fixed order; a select's menu is a layer; the screen behind a dialog
    is cleared; the full hint bar keeps its last hint and logs what it left out.
  - [x] C4. A `disabled` colour role (at least 3:1 on a tile in both themes), read-only fields, an
    answer that can't be given. Still to check: its legibility on the device's display.
  - [x] C5. `kit.limits` writes one log line per limit reached (which, its size, what to do, which
    screen), tested below, at and above each limit.
  - [x] D2. `kit.fit` (8 places) and `ListState.moveBy`, `reset` and `clamp` (Store, Calculator);
    semantic row queries (`listedRows`, `findRow`) replace a test that walked past a spacer.
- Group 4, bindings
  - [x] F1. Each binding owns startup and registers one root: `QUBIX_APP` (C++), `qubix::app!`
    (Rust), `Qubix.App.mount` (OCaml), `kit.run` (Zig), with screens, bindings, controls,
    forms, questions and navigation. Tested: a Counter root in each keeps its state and ends
    at the root; the four catalogues stay identical. On the device: Christmas tree on the
    shared Rust binding (Dec 21). Revision 3: a tick can end the app, the root hears when it
    leaves the front, and lists step through `qubix_list_move_by`, in every language.
  - [x] F2. The bindings ship with the kit (`kit/bindings`); `QUBIX_INTERFACE 2` and the app's
    `.interface` must agree, or the build stops before linking and names both revisions.
    Checked: Christmas tree as it was fails with that message, fresh apps in each language
    build, a wrong revision stops. Still to check: key passing on real Windows.
- Group 5, starter and catalogue
  - [x] A4. `./qubix new <language> <app>` makes a small Counter app with a test in all four
    languages (`templates/starter`): an entry point that registers the root and a separate
    screen module; `--catalogue` makes the 72-demo catalogue. A dune test keeps the samples in
    how-it-works equal to their files.
  - [x] D1. Each of the 72 entries says its kind (kit component, kit helper, recipe or
    simulation) and the public names it uses; search finds those names in any spelling.
  - [x] E1. Each entry shows its kind, its source and kit names, its keys and what to check, in
    the guide and in the browser.
  - [x] E2. The browser page runs the Zig catalogue app itself: the same demos, keys and frames,
    with each entry's details beside it; its checks pass (146 routes through 72 entries).
  - [x] In place (decided Dec 21): Title bar, Key hints and Page dots keep the built form, the
    real component at its place with a `live demo` label; the design text says so.
  - [x] E3. The lesson corrections: control demos pick their states in the guide, F/X for choices
    down the screen, Command's real query, Button's one timed save, Virtual list and Scroll
    view paging, Dialog's focus, Accordion's hint, clock-font characters, simulations labelled.
- From the owner
  - [x] T1. Terminal leaves too little room for the command at 40 columns. The first answer, a
    short prompt, lost information. Decided instead (Dec 21): a two-line prompt, a strip of
    filled blocks (user@host, the folder, a venv, jobs, a failure's status) above `$ ` and
    the command, in bash, the Fish profile and starship; blocks touch with a 1-pixel seam.
    Live tests on macOS (bash, fish, starship); on the device (Dec 21), the strip, the
    folder keeping its end with user@host dropped first, and the failure block.
  - [x] T2. The title gets a fixed share of 22 cells; a long title keeps a suffix whole or a
    path's end (decision B6), so Terminal keeps "40 EN" and Files a deep folder's last name.
    NFC's read screen beside a link leaves out `n note` so its hints fit (N still works).
- End-to-end checks
  - [x] Create, run, change and test a fresh Counter app: in each language, `./qubix new`, build,
    test, a headless run, a change of label and step, test again; frames equal across the four.
  - [x] Two independent Counter screens in Tools, with navigation: open one, change it, back, open
    the other, back to the first: its count kept. A starter turned into a two-counter menu by
    changing only its entry point.
  - [x] A searchable form in two languages, with validation and a confirmation: Invite, made with
    `./qubix new zig` and `./qubix new rust`: a guest search with a count and an empty state, a
    note in English or Pinyin, a value rejected then accepted, a question whose cancel keeps the
    focus and the draft. Same frames in both; the Zig one is in `kit/examples/invite`.

**[Screen results](design.md#what-a-view-returns) (Dec 21, 2026).
Decided, not yet built.** A screen's `view` takes a `kit.Builder` and
returns a `kit.Screen` with its title, body, hints and optional layers.
Keep existing views working during migration. Compare the same screen
before and after conversion, run it alone and inside a menu, and check
that reusing a row leaves the enclosing title and hints intact.

**[Keyboard hints](design.md#keyboard-hints) (Dec 21, 2026).
Decided, not yet built.** Generate hints from active key bindings by default.
Allow manual presentation overrides. Verify that remapping a key updates its
hint, that the Stopwatch label follows its running state and that closing a
dialog restores the underlying hints. Check that a compact label keeps the
same keys working.

**[Default keys for controls](design.md#default-keys-for-controls) (Dec 21, 2026).
Decided, not yet built.** Give each interactive control standard bindings,
repeat behaviour and hints. Let screens override the bindings and keep
application effects such as saving settings in the app. Check a focused
slider with Z/C, a held key, Ctrl+C and Esc. Verify that hitting a limit
causes no extra save and that remapping a direction updates the hint.

**[Focus in forms](design.md#focus-in-forms) (Dec 21, 2026).
Decided, not yet built.** Provide a form helper that tracks focus, routes
events and supplies matching hints. Keep explicit focus available to custom
screens. Check X followed by C before a redraw, two independent forms and
a text field that needs the same letters for typing.

**[Reporting changes](design.md#reporting-changes) (Dec 21, 2026).
Decided, not yet built.** Return typed events from controls and identify
the changed field in a form. Check that a Brightness adjustment reports
Brightness exactly once, that its new value is available immediately and
that Volume is untouched. Moving focus and hitting a limit must produce
no change event.

**[Confirmation outcomes](design.md#confirmation-outcomes) (Dec 21, 2026).
Decided, not yet built.** Provide a confirmation helper that interprets
keys and returns `.pending`, `.cancelled` or `.confirmed`. Each caller must
name the initially selected answer. Check that omitting it fails to compile.
Test Cancel and Confirm as the initial choice with both button orders.
Check that moving between answers keeps the question open, cancelling
leaves the screen in place and confirming runs the action once. Preserve
each existing app's initial choice during migration.

**[App navigation](design.md#navigation-within-an-app) (Dec 21, 2026).
Decided, not yet built.** Add `.back` to the shared `kit.Action`. A parent
handles Back locally. Back at the root and Quit anywhere exit the app.
The app explicitly manages any work that continues after leaving a screen.
Update exhaustive switches over `kit.Action` and document the change for
existing apps. Check dialog cancellation, Back and Quit separately.

Limit the navigation helper and standard menu to a fixed set of entries.
Try two independent instances of the same screen and one screen with a
timer. Use the existing renderer and C interface. Retain manual routing
for more complex apps.

**[App starters](design.md#app-templates) (Dec 21, 2026).
Decided, not yet built.** Make a small working app and a test the default
for `./qubix new <language> <app>`. Keep the full catalogue available with
`--catalogue`. For Zig, C++, Rust and OCaml, generate both projects in
fresh folders. Test and run each with `./qubix`. Check that the small app
works without the demo files and that all 72 catalogue entries still
match across languages. Update the command help, guides and any scripts
that rely on the old default.

Use Counter in each small starter. Keep the entry point separate from the screen.
Use Zig's `src/main.zig` for startup and put state, input, `view` and a
test in the screen file. Follow the equivalent layout in each language.
Check that the test can exercise the screen without launching the app.
Open the same screen from a parent without editing the screen module or
registering a second app.

**[App startup](design.md#starting-an-app) (Dec 21, 2026).
Decided, not yet built.** Have the C++, Rust and OCaml bindings register
the root and supply the callbacks for the current C interface. Keep
`kit.run` in Zig. Check that the small app needs no handwritten C callbacks
or timer stubs. Run Counter alone and inside Tools. Verify one registration,
state across redraws, Back at each level and Quit. Check that only the
app requests and stops ticks for Stopwatch. Compare with the existing
examples before migrating the catalogue.

**[Shared bindings](design.md#sharing-language-bindings) (Dec 21, 2026).
Decided, not yet built.** Resolve C++, Rust and OCaml bindings from the
selected kit. Check the C interface revision and the layout of data passed
across it. Offer an explicit migration for copied bindings. Test a custom
project path, an offline build, a clean checkout and an upgrade with local
edits. Verify that running an existing executable needs no binding install.

**First-time setup design complete.** The [offline walkthrough](walkthrough.html)
uses [Light the cube](design.md#typing-in-the-tour) for all three typing
breaks. The greeting leads to [five keyboard lessons](design.md#practise-the-keyboard),
then [OS setup](design.md#set-up-a-fresh-image) on a fresh image. Home then
offers the tour: seven more lessons and the [24 launcher examples](design.md#explore-the-launcher).
Each successful exercise [returns to the guide](design.md#returning-to-the-guide)
once. Enter continues, Esc resumes and Tab opens all topics.

**UX review (Dec 19, 2026) done.** Five lessons, then setup, then the tour;
Enter for the next example; Fn+H for help; time zone by place; catalogue
pages that turn as on Home; and catalogue and tour topics with their own icons.

The next implementation step is [the app commands and templates](#now).
The [UI Kit catalogue](catalogue.html) and the walkthrough are the two
[offline demos](how-it-works.md#browser-catalogue). Native setup is still planned.
Topics 24–32 remain for later design sessions. Some already have partial decisions.

Check [launcher controls](design.md#explore-the-launcher) in both themes
with `setup.html?test` when revising the tour.
Only a fresh, unconfigured [SD card image](#9-sd-card-image) needs Linux
setup afterwards. [Installing on an existing system](#8-on-the-device) keeps the existing configuration.
Follow the [design round](../AGENTS.md#design-round).

The list gives the discussion order.
The build sequence stays under [Now](#now), [Next](#next) and [Later](#later).
Keep prior decisions unless we explicitly revisit them. A topic here can still be skipped.

1. [Infrared remote](design.md#infrared-remote) — six buttons per page. Tap Tab to switch remotes and N to change pages.
2. [Voice recorder](design.md#voice-recorder) — R or Space starts and saves. Timed Notes transcribes locally and plays by sentence.
3. [Audio scope](design.md#audio-scope) — tuner, waveform and spectrum with a shared freeze control.
4. [Chiptune tracker](design.md#chiptune-tracker) — four parts and 16 steps on one screen.
5. [Calculator](design.md#calculator) — one history with searchable tools and editable examples.
6. [LoRa messages and push-to-talk](design.md#lora-text-and-voice) — Chat and Radio with a brief incoming text banner.
7. [Terminal](design.md#terminal) — local Linux shell, 40 or 80 columns and an
   [optional Fish profile](design.md#optional-fish-profile).
   [Settings](design.md#settings) — categories with summaries and in-place changes.
   [Network IP panel](design.md#network) — connection list with details below and a star for the default route.
8. [App templates](design.md#app-templates) — a full interactive catalogue in all four languages,
   with six categories per page and Space to search across them. Each
   [component](design.md#component-reference) has a live demo, states and
   a guide. Mark shared widgets in place, centre icons and use the full
   display for Tiles and List.
9. [Network and outbound SSH](design.md#network-ssh-and-tailscale) — [SSH](design.md#ssh)
   lists pins first, then other saved connections alphabetically.
   [Wi-Fi channels](design.md#wi-fi-channels) keeps the selected channel's
   readings below the chart.
10. [Tailscale](design.md#tailscale) — open on the active network's devices.
    Enter shows the current and previous results and a six-check chart.
11. [GPS track logging](design.md#gps-track-logging) — trail and distance on
    the left. `Z` and `C` cycle through Motion, Position and Trip on the right.
12. [Sub-GHz listener](design.md#sub-ghz-listener) — `Z/C` switches between
    Levels, Scope and Bursts. `F/X` selects a channel or burst.
    [NFC](design.md#nfc) recognises music cards. Read and share text,
    web links, contact cards, map pins and calendar events. Write to a
    blank tag or present a temporary card.
    The [other cap ideas](design.md#cc1101-cap-ideas) are deferred.
13. [Editor](design.md#text-editor) opens in View. Enter starts editing and
    Esc returns to View. Ctrl+Tab switches files. Tab indents in Edit.
    `Ctrl+Space` toggles English and [Pinyin](design.md#simplified-chinese-input)
    in every text input. Six numbered candidates appear beside the cursor.
14. [App switcher](design.md#app-switcher) — `Z/C` browses a horizontal
    preview strip with the selected app's task and memory below. Enter
    resumes the selection and Esc returns to the original app. Use Fn+Tab to open it.
    Backspace closes the selected app. Apps that work in the background show **running**.
15. [Keyboard and mouse](design.md#keyboard-and-mouse) — choose USB or
    Bluetooth LE from one list. Use one destination at a time. Both offer
    five [modes](design.md#session-modes) — Type, Mouse, Media, Slides and Macros.
    `Fn+Space` opens the list. In Type, Fn+Esc sends Escape and Esc returns to Devices.
    In [Mouse](design.md#mouse-controls), hold Space or Enter to drag,
    or tap `D` to start and finish a one-handed drag.
    [Media](design.md#media-remote) uses the printed `Q/W/E` and `A/S/D`
    keys without Fn.
    In [Slides](design.md#slides), `V` cycles through Controls only,
    Elapsed time and Countdown with overtime.
    [Macros](design.md#macros) keeps separate selections in Shortcuts
    (`Z`) and Text (`C`). Enter sends and Esc stops typing.
    The [editor](design.md#editing-macros) shows the name and action
    together. Tab changes fields and Ctrl+S saves locally.
    Shortcuts store exact keys across computers.
16. [Quick Controls](design.md#customising-quick-controls) swaps any two of eight rows.
    [Home search](design.md#settings-in-search) shows three two-line results
    with the category and current value for each setting. Fn+F/X moves one
    result and Fn+L/M moves three. Stop at either end and keep the query.
17. [Switching the default launcher](design.md#switching-the-default-launcher)
    takes effect on the next boot in either direction. Add `--now` to switch immediately.
18. [Home number keys](design.md#number-keys-on-home) open visible tiles
    with `1` to `6` and four fixed favourites with `7` to `0`.
    [Space search](design.md#search) keeps plain letters and digits as input.
19. [Python](design.md#python) opens recent scripts, an interactive prompt
    and New script. Enter runs a selected script and `E` opens it in Editor.
    Test creating and saving a script, reopening it, editing without running,
    seeing output and errors, and recalling a command at the prompt.
20. [Store](design.md#store) opens on Browse with Installed and Updates tabs.
    Space searches by name or share code. Test switching tabs, cancelling
    an update, applying the last update and checking the count. Search
    from each tab and return to the same list. Check an empty result.
21. [Camera](design.md#camera) shows the entire frame at 1×. The Aperture
    layout puts the zoom scale on the left and the shutter, count and
    latest shot on the right. Z/C zooms, Enter or 6 takes a photo and 4
    opens Gallery. Test the moving marker and shutter flash.
    Verify that the count and thumbnail change only on a successful save.
    Compare each edge of an asymmetric scene with the saved image. Return
    from the gallery without losing the framing.
22. [Games and demos](design.md#games-and-demos) includes three standalone apps.
    In [Trace](design.md#trace), check blocked moves, undo across a contact
    and completion. In [Bank Shot](design.md#bank-shot), check reflections,
    repeat hits and reset. In [Key Lab](design.md#key-lab), enter ten keys,
    replay the last eight, interrupt playback and clear the history.
23. [Launcher tour, keyboard guide and first boot](design.md#first-boot-and-keyboard-guide).
    Type `hi` to light the first cube face. Press Enter to begin the
    [five essential lessons](design.md#practise-the-keyboard). Test completing
    and skipping them on all three installation types. A fresh image
    continues to OS setup. Every path reaches Home, which offers the tour
    once. Check Enter and Esc on the offer, and that the tour starts with
    the other seven lessons. Try Ctrl+Space in the same field, the [24 examples](design.md#explore-the-launcher),
    the remaining two typing breaks and offline OS setup.
    Each example should explain how to open the feature, any setup
    needed and what to try. Show the full-size app, selection and first action
    together. Keep completion marks clear of key hints and page dots. Follow
    the on-device hints through all 24 examples. Verify that [holding Tab](design.md#esc-and-tab)
    locks from each one and unlocking restores the same step.
    Check that closing **How to** keeps your place. After the first success,
    resume with Esc and verify the recap stays closed until you request it.
    Check that skipping the welcome still configures a fresh image, and that
    replaying it never changes Linux or the default launcher.
24. Software-defined radio (SDR)
25. Aircraft tracking (ADS-B)
26. Satellite passes
27. Additional file manager features
28. [Camera](design.md#camera) and USB webcam input.
29. [Local music and Bluetooth receiver](design.md#local-music-and-bluetooth-receiver).
30. Mouse and HDMI desktop.
31. Key help and screenshots.
32. App menu. Tap Tab on a tile for its menu. Keep the hold for Lock.
    Include [Home favourites](design.md#number-keys-on-home).

## Ideas

Not decided, just kept:

- **Run the build for the device in the emulator:** the arm64 Linux binary in a container or virtual
  machine, with the same framebuffer and events. It would find bugs that the native build hides.

---

[README](../README.md#documentation) · [Design](design.md) · **Plan** · [How it works](how-it-works.md) · [Device](device.md)
