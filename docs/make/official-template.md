# Apps made with the official template

An app made with the [official template](https://github.com/CardputerZero/Template) runs in Qubix OS
**without a change**. Install its Debian package, and Home shows it with its picture.

The template is a C++ program with LVGL that draws to the display and reads the keyboard by itself.
Its own README says how to build it. The package has a **desktop entry**, a small text file in
`/usr/share/APPLaunch/applications` with the name, the command and the picture of the app. Qubix OS
reads these files.

**Tried on a CardputerZero on Dec 22, 2026:** the sample app of the template, built unchanged with
its own build files. It showed on Home with its picture, took its keys, waited under the lock
screen, went on after it, and ended with a held Esc.

## Keys

| Key | What happens over such an app |
| --- | --- |
| Esc, tapped | goes to the app |
| Esc, held for 3 seconds | **ends the app** and goes Home |
| Tab, held for 3 seconds | locks. The app is paused and goes on after unlocking |
| Fn+Tab | opens the running apps. Opening another one ends this app |
| orange keys for sound and light | change the sound and the light, without a notice on the screen |
| Fn+J | saves a screenshot. The backlight blinks |

**Save the user's work as it changes**, not only at the end. Qubix asks the app to stop with the
signal `SIGTERM`, and stops it for good a second later.

## What it misses

- the theme, the notices over the screen, typing Pinyin, the help on Fn+H, and a place in the tour
- working in the background
- an app that runs as root can't be paused or ended by Qubix, so it needs its own way to quit

[Official apps](../develop/system/official-apps.md#official-apps-on-home) says how Qubix finds and
runs them. For a Qubix app instead, start with [Your first app](first-app.md). Back to
[Make apps](README.md)
