# Apps Made with the Official Template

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

| Key | What Happens over Such an App |
| --- | --- |
| Esc, Tapped | It goes to the app. |
| Esc, Held for 3 Seconds | It **ends the app** and goes Home. |
| Tab, Held for 3 Seconds | It locks the device. The app is paused and goes on after unlocking. |
| Fn+Tab | It opens the App Switcher. Opening another app ends this one. |
| Alt+F4 | It ends the app: with SIGTERM, and a second later with SIGKILL. |
| Orange Keys for Sound and Light | They change the sound and the light, without a notice on the screen. |
| Fn+J | It saves a screenshot. The backlight blinks. |

**Save the user's work as it changes**, not only at the end. Qubix asks the app to stop with the
signal `SIGTERM`, and stops it for good a second later.

## What It Misses

- It doesn't get the theme, the notices over the screen, typing Pinyin, the help on Fn+H, or a place in
  the tour.
- It doesn't work in the background.
- An app that runs as root can't be paused or ended by Qubix, so it needs its own way to quit.

[Official Apps](../3-changing-qubix-os/3-system/19-official-apps.md#official-apps-on-home) says how Qubix finds and
runs them. For a Qubix app instead, start with [Your First App](02-your-first-app.md).

**Back:** [Making Apps](README.md)
