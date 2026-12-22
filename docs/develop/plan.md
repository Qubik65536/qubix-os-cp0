# Plan

One step at a time: agree on it, build it, try it, go on. A step is done when its
tests pass, the documents match, and it has been tried in the emulator or on the
device.

[Now](#now) · [Next](#next) · [Later](#later) · [Done](#done) ·
[Design review](#design-review) · [Ideas](#ideas)

## Now

> [!IMPORTANT]
> Qubix OS first ran on a CardputerZero on Dec 21, 2026: `./qubix push` opens it there.
> The apps for the caps have only been tested with simulated hardware. Track
> [hardware checks](hardware.md#to-check) and do the [hardware tests](hardware-tests.md).

**Try music from a phone again, then make the first release.** The [Debian package](../use/install.md) puts Qubix OS beside the
stock launcher, and [either can start with the device](system/launcher.md#switching-the-default-launcher). On Dec 22, 2026 it was
[tried on the device](hardware-tests.md#15-the-installed-package), and the owner restarted straight into Qubix OS. An iPhone
lost the connection when it played music, because Wi-Fi left Bluetooth no time. The package now changes that; to try it, install
it and restart. The first release needs the owner's yes.

Built on Dec 22, 2026 and tried on the device: [All apps](system/home.md#all-apps) and Remove,
[Music](apps/music.md#design), [Settings](apps/settings.md#design),
[screenshots](system/keys.md#screenshots) with Fn+J, the [screen timeout](system/screen.md#the-screen-timeout) in every app, Ctrl+P
to see a typed password, copying and moving in [Files](apps/files.md#design), voice in
[Messages](apps/messages.md#design) over the simulated radio, and [Satellites](apps/satellites.md#design).
[External keyboards](system/external-keyboards.md) work there with one that Linux simulates.

**Still to try, by the owner** with the [hardware tests](hardware-tests.md):

| What | Why it waits |
| --- | --- |
| The switches of Settings for Wi-Fi, Bluetooth, airplane mode, ADB and 5 V | They can cut the connection to the device |
| Keyboard over USB, and Bluetooth LE with a computer. An iPhone works | They need a second device |
| Music from another device, alone and together with Keyboard | The antenna settings are on the device since the restart of Dec 22, 2026 |
| Songs from the Music folder, on the speaker and with headphones | They need the owner's ears and some songs |
| A real USB or Bluetooth keyboard | It isn't at hand |
| [Radio](apps/radio.md#design) and [Aircraft](apps/aircraft.md#design) | They need a USB receiver |
| Listener, NFC, Infrared, GPS and Messages | They need the caps |
| The [warning of a low battery](system/screen.md#low-battery) | It needs a battery that runs down |

### Where things stand (Dec 21, 2026)

Read this first when picking up the work.

**Built.** Every Home tile opens a first version of its app, all tested headless with
simulated hardware. The apps that need no cap have been tried on the device. The apps are Settings, Files, Terminal, Network with Wi-Fi channels, SSH, Keyboard
and mouse, GPS, Messages, the Sub-GHz listener, NFC, Calculator, Editor, Tailscale, Python,
OCaml, Rust, Go, Infrared, Store, Recorder, Scope, Tracker, Camera, Trace, Bank Shot and
Key Lab. Home has Quick Controls, settings in Search, number keys, the app switcher, Tab
lock over apps and apps that keep running in the background. The kit has Pinyin input, a
[layout of elements and components](system/components.md#layout-and-components) with selectable rows
and tiles, cut titles and list labels, and charts that show missing samples and a threshold.
A view returns a `kit.Screen`, and controls, forms, questions, menus and key hints work the
same way in Zig, C++, Rust and OCaml. The whole [UI kit review](#design-review) is built. Key events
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
report its tour example done; the 13 apps with one do, and the system marks the other 11.
Fn+H opens a help with all keys of the screen, in Home and in every app. Editor and Terminal
share a clipboard, also with programs that copy over SSH. Charts can have gaps between their
bars, labelled guide lines and a colour for unlit bars.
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

**Decided (Dec 21, 2026), partly built:** the [Store](apps/store.md#design) offers every app
of the official CardputerZero catalogue as well as Qubix's own. Browsing them, the way to
install them with `apt`, and opening them from Home are built. An install and a removal with the password
worked on the device on Dec 22, 2026.

**Decided and built (Dec 21, 2026):**

- **Root through a password prompt.** Installing in the Store, Keyboard over USB and NFC's overlay
  need root, and `sudo` on the stock system asks for a password. Qubix asks for it on the screen,
  gives it to `sudo` and never keeps it. Qubix adds no `sudo` rule: one for `apt-get` would give
  every program of the user full root. Tried on the device: the prompt, a wrong password and
  cancelling, and the right password for an install and a removal. Still to try there: Keyboard over USB.
- **Pinyin through [Rime](https://rime.im/).** One small program holds it for all apps. It starts
  when a field switches to Chinese and ends after 3 minutes without typing, and its memory is free
  again. Without Rime, as in the browser, the small built-in dictionary stays. On the device it
  finds 25 of 30 test sentences at once, answers a key within 60 ms and takes up to 24 MB.

**Not connected yet.** Settings and Quick Controls change the volume, mute and the backlight at once,
tried on the device on Dec 21, 2026. Settings also switches the radios and the 5 V outputs, which wasn't tried there. OS setup simulates its apply. There
is no published release. The [Debian package](../use/install.md) and switching the default launcher have been tried on the device.
Bluetooth LE in Keyboard is built and [to try on the device](hardware-tests.md#over-bluetooth). Messages sends
over a simulated radio only.

**Not checked:** keys on real Windows, and OCaml apps on the device (they have no device
build).

**Checks before each commit.** The list in [AGENTS.md](../../AGENTS.md), plus
`./qubix compare templates/zig templates/cpp templates/rust templates/ocaml` (it must say
all the same) and its `--fuzz 100`, `zig build catalogue` with the browser checks of
`catalogue.html?test` and `setup.html?test`, the root build for x86_64-windows,
x86_64-linux and aarch64-linux, and in `emulator/` `cargo clippy --target
x86_64-pc-windows-gnu --all-targets -- -D warnings`, which needs the MinGW compiler.
CI runs the builds and tests on macOS, Linux and Windows, but not the compare or the
browser checks.

### 6. Core apps

They were built in the emulator with simulated Linux files. The device checks are part of
[Now](#now).

**Progress (Dec 19, 2026).** First versions, each opened from its Home tile:
[Calculator](apps/calculator.md#design) with expressions, functions, variables, your own
functions, angles and an editable history, [Network](apps/network.md#network) with each
connection, its netmask, gateway and signal, and the default route, and
[GPS](apps/gps.md#design) with the trail, three pages of readings and the trip
statistics. Both are tested with simulated files: Linux's network files and a recorded walk.

**Progress (Dec 20, 2026).** First versions of [Settings](apps/settings.md#design), with its six
groups saved to a settings file and Quick Controls swapped by number, [Files](apps/files.md#design),
which opens files in [Editor](apps/editor.md#design), and [Terminal](apps/terminal.md#design),
with a real shell at 40 or 80 columns. A theme changed in Settings applies when it quits,
and Files shows a file's new size when Editor quits. Tested headless through the system.


**Progress (Dec 20, 2026, later).** Home has [Quick Controls](system/quick-controls.md#quick-access-to-settings),
[settings in search](system/search.md#settings-in-search) and [number keys](system/home.md#number-keys-on-home).
Holding Tab locks over a running app, and the [app switcher](system/app-switcher.md) resumes
paused apps. Step 7's apps have first versions with simulated hardware:
[Wi-Fi channels](apps/network.md#wi-fi-channels), [SSH](apps/network.md#ssh), [Tailscale](apps/network.md#tailscale),
[Keyboard and mouse](apps/keyboard.md#design), [Messages](apps/messages.md#design),
the [listener](apps/listener.md#design) and [NFC](apps/nfc.md#design). So do
[Python, OCaml and Rust](apps/code.md#design) and the three [games](apps/games.md).


**Progress (Dec 20, 2026, wave 2).** [Pinyin input](system/chinese-input.md#simplified-chinese-input) in the
kit and Home search, the [voice recorder](apps/recorder.md#design), the
[audio scope](apps/scope.md#design), the [chiptune tracker](apps/tracker.md#design),
[Infrared](apps/infrared.md#design), the [Store](apps/store.md#design) and
[Camera](apps/camera.md#design), each with simulated hardware. Editor gained replace,
selection, cut/copy/paste, brackets and crash recovery; Files creates, renames and
deletes; Terminal has the [Fish profile](apps/terminal.md#optional-fish-profile).
The language apps open a REPL screen of their own for Python and OCaml; Rust runs files
only, because its REPLs need more memory than the device has. Holding Esc or Fn+Tab keeps
apps open for the [app switcher](system/app-switcher.md), where Backspace closes one, and
GPS, Messages, Terminal, the recorder and the tracker keep working in the background.

**Progress (Dec 20, 2026, background apps).** [Apps that work in the background](apps/README.md#installed-apps)
keep running out of the front: GPS, Messages, Terminal, the recorder and the tracker, and any
installed app with `background = yes`. The kit tells an app `focus off` and `focus on`, and
draws nothing and passes no keys while it is away. Backspace in the
[app switcher](system/app-switcher.md) closes an app. The keys chosen for Files, Editor and
Terminal are in the [shortcuts](system/keys.md#shortcuts), and the tour teaches them. Tested
headless, including GPS recording behind Editor through the system; not on the device.

Built: Settings, Terminal, Calculator, Files, Text Editor and the [app switcher](system/app-switcher.md).
What to try in each:

- Test [Home number keys](system/home.md#number-keys-on-home) on full and partial
  pages. Check that `1` to `6` follow visible tiles and `7`, `8`, `9` and `0`
  keep their favourites across pages. Try both keys on a favourite tile.
  Verify that empty positions open nothing and that Search and apps receive digits.
- Open [Settings](apps/settings.md#design) from its tile. Change the screen timeout in
  Display, press Esc and verify the category summary updates. Reopen Display and
  check that the timeout row stays selected.
- Add [settings to Home search](system/search.md#settings-in-search). Test three
  two-line results, prefix ordering across apps and settings, scrolling to
  a fourth match and an empty result. Test Fn+L and Fn+M with a short list
  and at both ends of a long list. Open Screen timeout directly, change
  it and press Esc. Check the query, selection and updated value.
- Add [Quick Controls](system/quick-controls.md#quick-access-to-settings) to Home.
  Test the default and custom orders, moving with `F/X` and changing
  values in place with `Z/C`.
- Test [swapping controls](system/quick-controls.md#customising-quick-controls) by number
  and with `F/X` and Enter. Swap two active rows, swap in a spare and cancel
  a pending swap. Check that Home shows six distinct controls in order and
  that adding EXT power while it is off leaves it off.
- Open [Terminal](apps/terminal.md#design) with a real local Linux shell. Check that
  `printf 'one\ntwo\n' | wc -l` prints 2. Test completion, Ctrl+C, job control and a
  full-screen editor. Check `stty size` at 40 and 80 columns. Pan with F4/F5 and
  verify F6 preserves the working directory and running jobs.
- Try the [optional Fish profile](apps/terminal.md#optional-fish-profile) in both themes.
  Check long folder names, the failure marker, Right to accept a suggestion and
  Tab for completion. Switch back and verify the original shell and its settings
  are unchanged.
- Test [Calculator](apps/calculator.md#design) with variables, complex numbers, angles in degrees
  and radians, bit shifts and unit conversions. Check that Tab finds tools, Enter inserts
  an editable example and Esc preserves a draft. Compare the history for typed and
  inserted expressions. Plot a user-defined function and check the cursor coordinates
  after panning and zooming.
- Open files in [Editor](apps/editor.md#design) from Files. Check that `X`
  moves down in View. Press Enter and check that `x` types and `Fn+X`
  moves down. Press Esc to return to View without losing the edit.
  Verify that Tab indents and Ctrl+Tab preserves each document's cursor and draft. Test saving
  when the disk is full and recovering edits after a crash.
- Test [Ctrl+Space](system/chinese-input.md#simplified-chinese-input) in every text entry
  path, including Search, Settings, file names, Editor, Find and Replace,
  Terminal and the kit's input demo in all four languages. Enter `A你好B`
  and verify the exact UTF-8 text, cursor position and selection. Test
  held keys, cancellation, field changes and switching during composition.
  Check that switching cannot submit, insert a space or trigger app actions.
  Check all six candidate positions, page changes, an incomplete final page
  and popup placement near the bottom and right edges. Return across a
  blank line and verify that the next word goes in the original column.
- Try the [app switcher](system/app-switcher.md) with one, two, six and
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

### 7. Network and hardware tools

First versions of all of them are built, with simulated hardware.
[Network, SSH and Tailscale](apps/network.md) have separate Home tiles.
What to try in each:

- Test the [IP panel](apps/network.md#network) with simulated Wi-Fi and Ethernet.
  Select each with `F/X` and check the details below the list. Disconnect the
  selected connection. Check that its old values clear, the selection stays
  put and the star follows the default route. Disconnect both and check for
  `No route`. Reconnect and verify the new values.
- Compare [Wi-Fi channels](apps/network.md#wi-fi-channels) 6 and 11 in the
  simulator. Use `Z/C` to move and `B` to change bands. Check that the chart,
  count and strongest signal agree. An empty channel clears the signal.
- Test [outbound SSH](apps/network.md#ssh) with simulated data. Pin and unpin a
  connection, check selection and ordering, then reopen the app. Verify each
  entry appears once and `p` reaches the remote shell during a session.
- Check that [Tailscale](apps/network.md#tailscale) opens on the active network's devices.
  Check `S` on online and offline devices. Press `T` and test cancelling and confirming a switch.
  Press `P` in device details. Check a change from relay to direct and
  verify that the chart keeps the last six checks separately for each device.
- Try [Keyboard and mouse](apps/keyboard.md#design) with simulated USB
  and Bluetooth LE connections. Check the USB warning, cancel pairing and
  reconnect to a saved computer. Switch destinations and drop a connection
  mid-drag. Verify that only the selected computer receives input and no
  held key or queued event carries over. Repeat the [hardware checks](hardware.md#to-check)
  on the device.
- Try all five [session modes](apps/keyboard.md#session-modes) on both connections.
  Type `fxzc`, click a target in Mouse, advance a slide and pause music.
  Check that selecting a macro sends nothing until confirmed. Edit a saved
  phrase with [Ctrl+Space](system/chinese-input.md#simplified-chinese-input), send a
  shortcut and interrupt a long text. Check for stray keys after changing
  modes, cancelling or disconnecting.
- Open Modes with `Fn+Space`. Try numbers, `F/X` and Enter. Esc cancels.
  Check that the computer receives no part of the menu shortcut or navigation.
  In Type, send `Fn+Esc` and check for one Escape. Check that a tap of Esc
  returns to Devices. Test `Alt+Tab` and `Ctrl+Esc` on the connected computer.
  Verify that [holding Esc or Tab](system/keys.md#esc-and-tab) for 0.6 seconds
  goes Home or locks without sending a tap.
- In [Mouse](apps/keyboard.md#mouse-controls), click a file, drag it into a
  folder and scroll down. Repeat with Space, Enter and the `D` toggle.
  Try each method during another drag and hold `D` through key repeat.
  Check right and middle clicks and both scroll directions. Interrupt a
  drag with Modes, focus loss and disconnection. Verify that the first
  click after returning works and the button comes up.
- Open [Media](apps/keyboard.md#media-remote) with `Fn+Space` then `3`.
  Test both rows without Fn over simulated USB and Bluetooth LE.
  Press `E`, `D`, `Q` and check the order of commands. Hold each key and
  check that only quieter and louder repeat. Verify that opening Modes
  stops repeats and that the CardputerZero's own volume stays unchanged.
- In [Slides](apps/keyboard.md#slides), advance, go back, blank and restore the
  presentation in all three views. Tap `V` through Controls, Elapsed and
  Countdown and back to Controls. Verify the next-view hint at each step,
  including overtime. Hold `V` through key repeat and check that the view
  changes once. Try the cycle while running, paused and blanked.
  Check that eight minutes elapsed leaves two minutes in a ten-minute
  talk. Cross zero and check for one minute of overtime at eleven minutes.
  Verify that adjusting the duration, changing views and resetting the
  timer leave the presentation untouched.
- Open [Macros](apps/keyboard.md#macros) with `Fn+Space` then `5`. Select different
  rows in Shortcuts and Text. Alternate `Z` and `C` and verify that each
  tab keeps its own selection and preview. Check that browsing sends
  nothing and holding Enter sends once. Send Welcome, then Start show.
  Stop a longer phrase with Esc, Modes or a lost connection. Check that
  reconnecting never sends the rest.
- In the [macro form](apps/keyboard.md#macros), create and edit both
  kinds of action. Check that Tab preserves each field and Ctrl+S works
  from either field. Try an empty name and empty text. Use Ctrl+Space
  in the name and text, cancel composition, then discard a draft.
  Verify that the original survives cancellation and no editing or
  saving keystroke reaches the connected computer.
- In the [Shortcut field](README.md), toggle each modifier
  on and off. Build `Ctrl+Shift+K`, save and reopen it. Try F5, Tab and Esc
  as the main key. Switch between simulated Linux, Windows and macOS
  profiles. Check that stored keys stay fixed and that Ctrl never turns
  into Cmd. Test saving a literal `Ctrl+S` and sending it from the list.
- Continue with [GPS](apps/gps.md#design), [LoRa text and voice](apps/messages.md#design),
  the [Sub-GHz listener](apps/listener.md#design) and [NFC](apps/nfc.md#design).
  Simulate loss, late packets, a busy channel and an exhausted airtime
  budget before any tests on two devices.
- In the listener, select a channel with `F/X` and press `C` to follow it in
  Scope. Tune a different channel and press `Z` to check the selection in
  Levels. Press `Z` again to open Bursts. Select an older burst, switch away
  and back, then check that Enter saves the same reading.
- In [NFC](apps/nfc.md#design), read a note, web link, contact card, map pin
  and calendar event without a music library. Share each by both methods.
  Read back each record and compare its type and fields, including the
  event time zone. Check that the source tag ID stays local.
  Check write confirmation and verification, a used, read-only or undersized
  tag, and removal during writing. Check that a temporary share ends after
  one complete read, after 30 seconds or on cancellation.
  Simulate an unreadable tag and a linked music card. Check that a second
  tap or a missing album leaves playback unchanged.
  Test playback with the [local player](apps/music.md#design)
  once available.
- Repeat the [shared input checks](system/chinese-input.md#simplified-chinese-input) in
  Messages, NFC and SSH. Check byte limits, a draft that survives switching
  languages, and forwarding a reserved shortcut to a terminal program.
- Check that Tab preserves a Chat draft. Send two texts to Radio in quick succession.
  Verify the latest preview expires without interrupting speech and both texts stay in Chat.

## Next

In this order:

1. **Try the [Debian package](../use/install.md) on the device**, as [above](#now).
2. **Try [Radio](apps/radio.md#design) and [Aircraft](apps/aircraft.md#design) with a USB receiver.** Both are built, and so are
   [Satellites](apps/satellites.md#design) (Dec 22, 2026); the
   [hardware tests](hardware-tests.md#11-satellites) of all three are still to do.
3. **Let a [music card](apps/nfc.md#design) of NFC start its album in Music.** The system has to hand an album to an app that may play already.
4. **What the first release still needs**: the other [hardware tests](hardware-tests.md), and the owner's yes to a version
   tag. Your own [themes](principles.md#themes) come after it.

The owner set this order on Dec 22, 2026, and left the design of these screens to the agent. They keep
the keys and patterns that Qubix has, and each choice is recorded in the [design](README.md) with its
reason. Risky changes to the device and version tags still need the owner's yes.

[`./qubix check`](../make/share.md#check-an-app-before-you-share-it) looks through an app before it goes on Qubix's own shelf in
the Store (built on Dec 22, 2026). Nothing is published to the official Store.

## Later

### 8. On the device

*Built, and tried on the device.* There, [install the Debian package](../use/install.md) beside the stock launcher.

- After installing, Qubix OS is a tile in the existing launcher. Nothing else changes.
- Test [switching the default launcher](system/launcher.md#switching-the-default-launcher)
  in both directions. One command changes the next boot while the current
  session stays open. Verify the running and saved launchers before and after
  rebooting. Check changing back before reboot and repeating the same command.
- With `--now`, check that the new default takes over the display and keyboard
  immediately and still starts after reboot. Both launchers stay installed.
  The original launcher files stay untouched.
- Removing the package brings the existing launcher back by itself. So does a Qubix OS that
  keeps crashing when it starts.
- The package brings a rule that lets the user manage Wi-Fi networks, as the stock launcher's
  newer packages do.
- An update of the stock launcher's package turns its service on and starts it. Check that it
  doesn't draw over Qubix OS, or take back the next boot.
- An update of Qubix OS from its own Store restarts it. Run `apt` outside its service, so that the
  restart doesn't stop the update halfway.
- Check the [caps](hardware.md#caps) and finish the [hardware checks](hardware.md#to-check).

### 9. SD card image

Build our own SD card image from the [Debian package](#8-on-the-device).
Include the time zone database so [setup](system/first-start.md#set-up-a-fresh-image)
can search places offline.
Test [first boot](system/first-start.md#first-boot-and-keyboard-guide) on a fresh
image, then with an existing configuration. Check offline setup, retries
after interruption and the first restart. Verify that system setup runs
only when needed.

## Done

1. **Emulator and home** (Dec 18, 2026). The kit, the home screen in both themes, and the emulator with
   both skins, the side panel, the keyboard layers and rendering at the resolution of the monitor.
   Tried on macOS only.
2. **The Linux connection** (Dec 18, 2026). The kit writes into the framebuffer of Linux, reads its key
   events, and gets battery, Wi-Fi and time from it. The emulator also supports the framebuffer and key pipe
   interface. Tested with simulated files and a compatible app. The framebuffer and the keys were
   checked on the device on Dec 21, 2026.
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
6. **The UI kit review** (Dec 21, 2026). Every finding, listed in the
   [checklist](#design-review), with `kit.Screen`, forms, controls, questions, menus, key hints from
   bindings, the shared language bindings and the Counter starters. Tested headless in all four
   languages; the disabled colour and the modifiers also on the device.
7. **Debugging on the device** (Dec 21, 2026). `./qubix push`, `stop`, `log`, `screenshot` and
   `key` work over ADB. The stock launcher comes back when Qubix quits.
8. **All apps and Remove** (Dec 22, 2026). `a` on Home lists every app, official ones with their own picture.
   Pages of Home go round, and `L` and `M` turn them. Remove asks, keeps a copy and can bring the app back. On the
   device: the list, the menus and Remove up to the password. An app can [turn its pages the same
   way](system/components.md#pages-that-turn-as-on-home), in all four languages; that is tested headless only.
9. **Music** (Dec 22, 2026). Local songs with covers in three looks, and a receiver for Bluetooth. On the
   device: MP3, FLAC and WAV, and no gap between songs.
10. **Guides for makers** (Dec 22, 2026). [Building](../make/set-up.md) and [Making apps](../make/README.md), and new apps
   with a light structure and guides of their own.
11. **The rest of Settings** (Dec 22, 2026). Networks, Bluetooth devices, Ethernet, ADB, battery, clock, time
   zone, storage, updates, licences, restart and turn off. The radios and the 5 V outputs really switch. On the
   device: every page opened and read, nothing switched yet.

## Design review

**[UI kit review](../../ui-kit-review.md) (Dec 21, 2026). Built.** The review describes the
kit as it was before; the checklist says what changed for each finding A1–F2 and how it is
checked. The contracts are in the [design](system/components.md#layout-and-components), from
[Starting an app](system/components.md#starting-an-app) to
[Layout and control refinements](system/components.md#layout-and-control-refinements).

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
    key events and with real presses (Dec 21).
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
    answer that can't be given. Its colour reads clearly on the device's display (Dec 21).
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
  - [x] F2. The bindings ship with the kit (`kit/bindings`); `QUBIX_INTERFACE`, now 4, and the app's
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

**First-time setup.** Built natively; applying OS setup is only simulated. The [offline walkthrough](../walkthrough.html)
uses [Light the cube](system/first-start.md#typing-in-the-tour) for all three typing
breaks. The greeting leads to [five keyboard lessons](system/first-start.md#practise-the-keyboard),
then [OS setup](system/first-start.md#set-up-a-fresh-image) on a fresh image. Home then
offers the tour: seven more lessons and the [24 launcher examples](system/first-start.md#explore-the-launcher).
Each successful exercise [returns to the guide](system/first-start.md#returning-to-the-guide)
once. Enter continues, Esc resumes and Tab opens all topics.

**UX review (Dec 19, 2026) done.** Five lessons, then setup, then the tour;
Enter for the next example; Fn+H for help; time zone by place; catalogue
pages that turn as on Home; and catalogue and tour topics with their own icons.

The [UI Kit catalogue](../catalogue.html) and the walkthrough are the two
[offline demos](system/emulator.md#browser-catalogue).
Topics 1–23 have a first version. Topics 24–32 remain for later design sessions. Some already have partial decisions.

Check [launcher controls](system/first-start.md#explore-the-launcher) in both themes
with `setup.html?test` when revising the tour.
Only a fresh, unconfigured [SD card image](#9-sd-card-image) needs Linux
setup afterwards. [Installing on an existing system](#8-on-the-device) keeps the existing configuration.
Follow the [design round](../../AGENTS.md#design-round).

The list gives the discussion order.
The build sequence stays under [Now](#now), [Next](#next) and [Later](#later).
Keep prior decisions unless we explicitly revisit them. A topic here can still be skipped.

1. [Infrared remote](apps/infrared.md#design) — six buttons per page. Tap Tab to switch remotes and N to change pages.
2. [Voice recorder](apps/recorder.md#design) — R or Space starts and saves. Timed Notes transcribes locally and plays by sentence.
3. [Audio scope](apps/scope.md#design) — tuner, waveform and spectrum with a shared freeze control.
4. [Chiptune tracker](apps/tracker.md#design) — four parts and 16 steps on one screen.
5. [Calculator](apps/calculator.md#design) — one history with searchable tools and editable examples.
6. [LoRa messages and push-to-talk](apps/messages.md#design) — Chat and Radio with a brief incoming text banner.
7. [Terminal](apps/terminal.md#design) — local Linux shell, 40 or 80 columns and an
   [optional Fish profile](apps/terminal.md#optional-fish-profile).
   [Settings](apps/settings.md#design) — categories with summaries and in-place changes.
   [Network IP panel](apps/network.md#network) — connection list with details below and a star for the default route.
8. [App templates](system/templates.md#app-templates) — a full interactive catalogue in all four languages,
   with six categories per page and Space to search across them. Each
   [component](system/components.md#component-reference) has a live demo, states and
   a guide. Mark shared widgets in place, centre icons and use the full
   display for Tiles and List.
9. [Network and outbound SSH](apps/network.md) — [SSH](apps/network.md#ssh)
   lists pins first, then other saved connections alphabetically.
   [Wi-Fi channels](apps/network.md#wi-fi-channels) keeps the selected channel's
   readings below the chart.
10. [Tailscale](apps/network.md#tailscale) — open on the active network's devices.
    Enter shows the current and previous results and a six-check chart.
11. [GPS track logging](apps/gps.md#design) — trail and distance on
    the left. `Z` and `C` cycle through Motion, Position and Trip on the right.
12. [Sub-GHz listener](apps/listener.md#design) — `Z/C` switches between
    Levels, Scope and Bursts. `F/X` selects a channel or burst.
    [NFC](apps/nfc.md#design) recognises music cards. Read and share text,
    web links, contact cards, map pins and calendar events. Write to a
    blank tag or present a temporary card.
    The [other cap ideas](#cc1101-cap-ideas) are deferred.
13. [Editor](apps/editor.md#design) opens in View. Enter starts editing and
    Esc returns to View. Ctrl+Tab switches files. Tab indents in Edit.
    `Ctrl+Space` toggles English and [Pinyin](system/chinese-input.md#simplified-chinese-input)
    in every text input. Six numbered candidates appear beside the cursor.
14. [App switcher](system/app-switcher.md) — `Z/C` browses a horizontal
    preview strip with the selected app's task and memory below. Enter
    resumes the selection and Esc returns to the original app. Use Fn+Tab to open it.
    Backspace closes the selected app. Apps that work in the background show **running**.
15. [Keyboard and mouse](apps/keyboard.md#design) — choose USB or
    Bluetooth LE from one list. Use one destination at a time. Both offer
    five [modes](apps/keyboard.md#session-modes) — Type, Mouse, Media, Slides and Macros.
    `Fn+Space` opens the list. In Type, Fn+Esc sends Escape and Esc returns to Devices.
    In [Mouse](apps/keyboard.md#mouse-controls), hold Space or Enter to drag,
    or tap `D` to start and finish a one-handed drag.
    [Media](apps/keyboard.md#media-remote) uses the printed `Q/W/E` and `A/S/D`
    keys without Fn.
    In [Slides](apps/keyboard.md#slides), `V` cycles through Controls only,
    Elapsed time and Countdown with overtime.
    [Macros](apps/keyboard.md#macros) keeps separate selections in Shortcuts
    (`Z`) and Text (`C`). Enter sends and Esc stops typing.
    The [editor](apps/keyboard.md#editing-macros) shows the name and action
    together. Tab changes fields and Ctrl+S saves locally.
    Shortcuts store exact keys across computers.
16. [Quick Controls](system/quick-controls.md#customising-quick-controls) swaps any two of eight rows.
    [Home search](system/search.md#settings-in-search) shows three two-line results
    with the category and current value for each setting. Fn+F/X moves one
    result and Fn+L/M moves three. Stop at either end and keep the query.
17. [Switching the default launcher](system/launcher.md#switching-the-default-launcher)
    takes effect on the next boot in either direction. Add `--now` to switch immediately.
18. [Home number keys](system/home.md#number-keys-on-home) open visible tiles
    with `1` to `6` and four fixed favourites with `7` to `0`.
    [Space search](system/search.md) keeps plain letters and digits as input.
19. [Python](apps/code.md#design) opens recent scripts, an interactive prompt
    and New script. Enter runs a selected script and `E` opens it in Editor.
    Test creating and saving a script, reopening it, editing without running,
    seeing output and errors, and recalling a command at the prompt.
20. [Store](apps/store.md#design) opens on Browse with Installed and Updates tabs.
    Space searches by name or share code. Test switching tabs, cancelling
    an update, applying the last update and checking the count. Search
    from each tab and return to the same list. Check an empty result.
21. [Camera](apps/camera.md#design) shows the entire frame at 1×. The Aperture
    layout puts the zoom scale on the left and the shutter, count and
    latest shot on the right. Z/C zooms, Enter or 6 takes a photo and 4
    opens Gallery. Test the moving marker and shutter flash.
    Verify that the count and thumbnail change only on a successful save.
    Compare each edge of an asymmetric scene with the saved image. Return
    from the gallery without losing the framing.
22. [Games and demos](apps/games.md) includes three standalone apps.
    In [Trace](apps/games.md#trace), check blocked moves, undo across a contact
    and completion. In [Bank Shot](apps/games.md#bank-shot), check reflections,
    repeat hits and reset. In [Key Lab](apps/games.md#key-lab), enter ten keys,
    replay the last eight, interrupt playback and clear the history.
23. [Launcher tour, keyboard guide and first boot](system/first-start.md#first-boot-and-keyboard-guide).
    Type `hi` to light the first cube face. Press Enter to begin the
    [five essential lessons](system/first-start.md#practise-the-keyboard). Test completing
    and skipping them on all three installation types. A fresh image
    continues to OS setup. Every path reaches Home, which offers the tour
    once. Check Enter and Esc on the offer, and that the tour starts with
    the other seven lessons. Try Ctrl+Space in the same field, the [24 examples](system/first-start.md#explore-the-launcher),
    the remaining two typing breaks and offline OS setup.
    Each example should explain how to open the feature, any setup
    needed and what to try. Show the full-size app, selection and first action
    together. Keep completion marks clear of key hints and page dots. Follow
    the on-device hints through all 24 examples. Verify that [holding Tab](system/keys.md#esc-and-tab)
    locks from each one and unlocking restores the same step.
    Check that closing **How to** keeps your place. After the first success,
    resume with Esc and verify the recap stays closed until you request it.
    Check that skipping the welcome still configures a fresh image, and that
    replaying it never changes Linux or the default launcher.
24. [Radio](apps/radio.md#design), a software-defined radio (SDR)
25. [Aircraft](apps/aircraft.md#design) (ADS-B)
26. [Satellites](apps/satellites.md#design)
27. Additional file manager features
28. More for [Camera](apps/camera.md#design). USB webcams are not needed (decided Dec 22, 2026).
29. [Local music and Bluetooth receiver](apps/music.md#design).
30. Mouse and HDMI desktop.
31. Key help and screenshots.
32. App menu. Tap Tab on a tile for its menu. Keep the hold for Lock.
    Include [Home favourites](system/home.md#number-keys-on-home).

## Ideas

Not decided, just kept:

- **Run the build for the device in the emulator:** the arm64 Linux binary in a container or virtual
  machine, with the same framebuffer and events. It would find bugs that the native build hides.

## CC1101 cap ideas

Of the six extras reviewed for the [cap](hardware.md#caps), only music cards
are in the plan, as part of [NFC](apps/nfc.md#design). Keep the other ideas here for
future consideration.

| Idea | Example | What needs checking |
| --- | --- | --- |
| Sensor log | Chart temperature from your own outdoor sensor | Support one compatible sensor protocol first |
| Channel activity | Compare the fraction of time each channel is busy | Calibrate the noise threshold and show gaps between samples |
| Signal meter | Find your own beacon with a peak marker and optional audio cue | Signal strength varies with reflections and antenna direction |
| Range diary | Compare reception at named checkpoints during a walk | Use manual labels since the GPS cap uses the same connector |
| NFC inventory | Tap a tagged parts box to open its local list | Handle unreadable tags and duplicate identifiers |

## Open questions

- **Is the anti-aliased text sharp enough on the real display?** If not, we compare it with a pixel font.
- **How far should the emulation go?** Today the app runs natively. The emulator could also run the real
  Linux binary of the device.
- **The colour for warnings.** It must differ from orange.
