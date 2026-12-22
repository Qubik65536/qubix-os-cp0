# Keys of the system

## Esc and Tab

**Built.** While an app runs, the system holds back Esc and Tab until it knows whether
they are tapped or held. A tap reaches the app. On the device each app reads the keyboard
itself, so its kit holds them back the same way, and Fn+Tab never reaches it. With a
modifier, such as Shift+Tab, Ctrl+Tab or Fn+Esc, they are other keys: they reach the app
at once and never go Home or lock. Holding Tab locks, with the app paused
behind the lock screen. Holding Esc goes Home and keeps the app paused, so the
[app switcher](app-switcher.md) can resume it, and Backspace there closes it. An app that
works in the background, such as GPS while it records, keeps running instead of pausing
(see [installed apps](../apps/README.md#installed-apps)). [Official apps](official-apps.md#official-apps-on-home) have rules of
their own: holding Esc ends them. Up to eight apps stay open; opening a ninth
ends the one used longest ago. On the device the system takes the keyboard for itself
while no app is in front. Tested headless, and on the device with real presses on
Dec 21, 2026.

They do what the stickers on the device say:

| Key | Tap | Hold |
| --- | --- | --- |
| Esc | back | home |
| Tab | Tab | lock |

On an app's first screen, back leaves the app; its hint says `esc back` there too.

**Decided (Dec 21, 2026): a hold takes 3 seconds and says so.** Up to 0.6 seconds is a tap.
Held longer, a notice over the bottom of the screen names what comes, home or lock, with the
seconds left and a bar that fills. Letting go before the 3 seconds does nothing: no tap, no
hold. The notice shows on Home, in Search and over every app.

![Esc held on Home: a notice says hold to go home, 2 s, with a bar filled halfway](../../pictures/hold.png)

Hold Tab for 3 seconds anywhere in the launcher, including Search and
apps. The [lock screen](screen.md#lock-screen) appears while Tab is still down.
Release Tab, tap it once and press Enter to return to the same place.
You can lock without selecting anything or returning Home.
A modified key must not trigger the plain tap or hold action.

## Screenshots

**Decided (Dec 22, 2026) and built.** **Fn+J** saves what the screen shows, whatever is in front, as
`~/screenshots/screenshot-20261222-141502.png`. A notice says `Saved in screenshots`.

| Decision | Why |
| --- | --- |
| Fn+J | It is the screenshot key of the device's Fn layer |
| The system takes it, not the app | It works in every app and every language, and in official apps |
| No app gets the key, not even Keyboard | One key that always does the same |
| `~/screenshots`, beside `~/photos` | Camera names its folder and its files in the same way |
| Over an official app the backlight blinks | Qubix can't draw a notice over a program that draws by itself |

A second picture within 1.5 seconds shows the notice of the first. Tried on the device on Home, in Files and in
an official app.

## Shortcuts

| Where | Keys | Action |
| --- | --- | --- |
| [Apps](app-switcher.md) | Fn+Tab | Switch apps |
| [App switcher](app-switcher.md) | Backspace (Del) | Close the selected app |
| [Editor](../apps/editor.md#design) | Ctrl+Tab | Next file |
| [Editor](../apps/editor.md#design) | Ctrl+M, then move | Select from the mark to the cursor |
| [Editor](../apps/editor.md#design) | Ctrl+X / Ctrl+C / Ctrl+V | Cut / copy / paste, with the clipboard that all apps share |
| [Files](../apps/files.md#design) | Tab | Show the other keys in the hint bar: N, M, R and D, then Ctrl+C, X and V |
| [Files](../apps/files.md#design) | N / M / R / D | New file / new folder / rename / delete |
| [Files](../apps/files.md#copy-and-move) | Ctrl+C / Ctrl+X / Ctrl+V | Copy / cut / paste a file or a folder |
| [Terminal](../apps/terminal.md#design) | F4 / F5 · F6 | Pan left / right · 40 or 80 columns |
| [Terminal](../apps/terminal.md#design) | Ctrl+F4 / Ctrl+F5 / Ctrl+F6 | Send F4, F5 or F6 to the program |
| [Terminal](../apps/terminal.md#design) | Ctrl+V | Paste from the clipboard that all apps share |
| [Terminal](../apps/terminal.md#design) | Fn+Ctrl+V | Send Ctrl+V to the program |
| [Terminal](../apps/terminal.md#design) | Fn+L / Fn+M (PgUp / PgDn) · Esc | Scroll back / forward · return to the newest line |
| [Terminal](../apps/terminal.md#design) | Alt+PgUp / Alt+PgDn | The same by a whole page, or the wheel when the program asks for the mouse |
| [Keyboard](../apps/keyboard.md#session-modes) | Fn+Space | Choose a mode |
| Type | Fn+Esc / Esc | Send Esc to the computer / return to Devices |
| [Media remote](../README.md) | Q/W/E and A/S/D | Playback and volume |
| [Camera](../apps/camera.md#design) | Z/C, 6 or Enter, 4 | Zoom, shoot, open Gallery |
| [Home](home.md) | Space / tap Tab | Search / open the selected tile’s menu |
| [Home](home.md) | A | [All apps](home.md#all-apps); A there goes back |
| [Search](search.md#settings-in-search) | Fn+F / Fn+X · Fn+L / Fn+M | Move up / down one result or three results |
| [Recorder](../apps/recorder.md#design) | R or Space | Start or save a recording |
| [Music](../apps/music.md#design) | Space, Z/C, Enter, S, V | Pause, skip, open the songs, the sources, change the look |
| [Satellites](../apps/satellites.md#design) | Z/C, Enter, P, U | Change the list, open the sky, the place, the data |
| [Aircraft](../apps/aircraft.md#design) | Z/C, Enter, R, P | Radar or list, one aircraft, the range, the place |
| [Radio](../apps/radio.md#design) | Z/C, F/X, B/N, Space, digits, Enter | Tune, squelch, seek, stop or play, type a frequency, open the stations |
| [Infrared](../apps/infrared.md#design) | Tap Tab / N | Next remote / next page |
| [Launcher and apps](#esc-and-tab) | Hold Tab / Esc for 3 s | Lock / go Home |
| Everywhere | Fn+H | Help for the current screen |
| [Everywhere](sound-light-radios.md#orange-keys-for-sound-and-light) | Fn+A / Fn+S / Fn+D | Mute / quieter / louder |
| [Everywhere](sound-light-radios.md#orange-keys-for-sound-and-light) | Fn+U / Fn+I | Darker / brighter |

Help uses Fn+H because the H key prints **help** in orange, the Fn layer.
It never types, so it works in text fields too. In a browser, F1 stands in.

All of these are built. The [modifiers](../hardware.md#checked-on-a-device) are checked on the device.

## Help on Fn+H

![The help of Home: its keys as badges, with what each does beside them](../../pictures/help.png)

**Built; tested headless, not yet tried on a device.** Fn+H opens the help of the screen in
front, in every app and screen that uses the kit's Ui, also while a text field has the keys. It
covers the content between the bars. Each key is a badge with its action beside it: first the
screen's hints, also those the hint bar has no room for, then after a small gap the keys that
the app adds. A long help scrolls with F/X or the arrows. Esc or Fn+H closes it.

- While it is open every key is its own, and time and background work go on. A key held when it
  opens or closes does nothing in the app until it is pressed again.
- Over a question it lists the keys of the question, as the others wait until it closes.
- Home, All apps, Search and Quick Controls add the keys that work everywhere: Fn+Tab, and Esc and Tab
  held. The lock screen has no help.
- The lessons, the tour and the catalogue's guide have a help of their own on Fn+H.
- A screen that draws its bars itself has a help once it names its keys, as Home and the games
  do. Without them the app gets Fn+H, as the Christmas tree does.
