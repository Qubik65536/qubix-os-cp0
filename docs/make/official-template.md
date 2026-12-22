# Apps made with the official template

The [official template](https://github.com/CardputerZero/Template) is a C++ program with LVGL that
draws to the display and reads the keyboard by itself. Its own README says how to build it. Such an
app comes as a Debian package. The package has a **desktop entry**, a small text file with the name,
the command and the picture of the app, in `/usr/share/APPLaunch/applications`. Qubix OS reads these
files, so **the app needs no change**. Install its package, and Home shows it with its picture.

**Tried on Dec 22, 2026:** the sample app of the template, built unchanged with its own build files,
on a CardputerZero. It showed on Home with its picture, took its keys, waited under the lock screen,
went on after it and ended with a held Esc.

Qubix keeps some keys while such an app is open:

| Key | Over an app made with the official template |
| --- | --- |
| Esc, tapped | goes to the app |
| Esc, held for 3 seconds | **ends the app** and goes Home |
| Tab, held for 3 seconds | locks. The app is paused and goes on after unlocking |
| Fn+Tab | opens the running apps. Opening another one ends this app |
| orange keys for sound and light | change the sound and the light |

So save the user's work as it changes, not only at the end. Qubix asks the app to stop with the
signal `SIGTERM`, and stops it for good a second later.

It doesn't get what the kit does for a Qubix app: the theme, the notices over the screen, typing
Pinyin, the help on Fn+H, and a place in the tour. It can't work in the background either. An app
that runs as root is different: Qubix can't pause or end it, so it needs a way to quit. The
[design](../develop/system/official-apps.md#official-apps-on-home) has the rest.
