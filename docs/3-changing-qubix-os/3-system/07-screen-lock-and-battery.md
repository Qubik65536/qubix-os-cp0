# Screen, Lock and Battery

This page says when the screen goes dark, how it locks, what Qubix OS says about a low battery, and how the device turns off.
Source: [lock.zig](../../../system/lock.zig), [cube.zig](../../../system/cube.zig), [power.zig](../../../system/power.zig), [stopping.zig](../../../kit/stopping.zig),
[device_controls.zig](../../../kit/device_controls.zig) and [app.zig](../../../kit/app.zig).

## What It Does Now

### The Screen Timeout

After the Screen Timeout of [Settings](../4-apps/01-settings.md) without a key, the backlight goes off, over every screen and every app,
official ones too. The first key only turns it on again. **Never** keeps it lit. Camera keeps the screen on while it is in front, and
so does your app with `keep-screen-on = yes` in `app.conf`.

### Lock Screen

| Default Theme | Orange Theme |
| --- | --- |
| ![The Lock Screen shows the time and date, four lines about the device, and a cube beside them.](../../pictures/lock.png) | ![The Lock Screen is in the orange theme, and a layer of the cube turns.](../../pictures/lock-orange.png) |

Hold Tab for 3 seconds to lock. Tab and then Enter unlock.

| On It | What It Says |
| --- | --- |
| Time and Date | They show the time, and a date such as `Dec 18, 2026`. Dates look like this everywhere. |
| **Bat** | It shows the charge of the battery. |
| **Net** | It shows the name of the Wi-Fi network, cut with `~` when it is long. It says `Wi-Fi` when there is no name that is text, or `Off`. |
| **Cap** | It says `None`, `LoRa + GPS` or `Radio + NFC`. |
| **Up** | It shows the time since the start. |

The cube scrambles and solves itself, in the colours of the theme. After the Screen Timeout the screen shows only its background, the
cube stops, and the system asks for no more frames.

### Low Battery

![Home has an orange 10% at the top right, and a notice says: Connect the charger: 10% is left.](../../pictures/battery-low.png)

At 10%, and again at 5%, a notice shows for four seconds over whatever is in front. From 10% down the number at the top is in the
highlight colour. On the charger there is neither. An official app can't show the notice, but the number is there when you are Home
again.

### Turning Off and Restarting

| The Menu | After Turn Off |
| --- | --- |
| ![Power has Turn Off and Restart, and says to do this before the power switch.](../../pictures/power.png) | ![Turning Off says that apps save and close, and to wait 15 seconds before the power switch.](../../pictures/power-turning-off.png) |

**P** on Home and in All Apps opens it. Settings has the same two under Power. Open apps save and quit first, then Linux stops, writes everything to
the memory card and unmounts it. While `apt` or `dpkg` installs packages, a question comes first, and **Wait** is selected.

## Decisions

| Choice | Why |
| --- | --- |
| The first key only turns the screen on. | You can't see what it would do. |
| The app in front goes on while the screen is dark. | Music, a recording or a long command must not stop because nobody types. |
| The timeout doesn't lock. | Locking stays on held Tab. The timeout saves power. |
| Camera keeps the screen on. | Its picture is looked at without keys. |
| Only the backlight goes off, not the panel. | It uses the most, and it comes back at once. |
| Two keys unlock. | A pocket can't press them by accident. There is no password: the lock stops presses, not people. |
| Opposite sides of the cube have the same colour. | You never see both, so three colours of the theme are enough. |
| The battery notice comes at 10% and takes no key. | There is time to finish and to find the charger, and it never gets in the way of typing. |
| The number stays in the highlight colour. | It tells also those who missed the notice. |
| The notice makes no sound. | The device may be in a meeting or beside a bed. |
| Qubix OS doesn't turn the device off by itself. | The gauge can be wrong, and work would be lost while there was charge left. Linux keeps its files whole through a loss of power. |
| Turn Off and Restart are behind P on Home, and also in Settings. | They are needed each day, and Settings is four keys away. P is the first letter of Power, as A is of All Apps. |
| The menu asks nothing more, but Settings does. | P and Enter are two presses on purpose. In Settings the row stands among switches that one changes quickly. |
| The apps are asked to quit before Linux stops. | Linux would end them all at once with a signal, and Editor could lose the last seconds. |
| All of them together have 5 seconds. | They save at the same time. One that hangs must not keep the device on. |
| The screen says to wait 15 seconds. | Nobody has measured yet when the power is off, and whether the screen shows it. A stop took under 5 seconds. |
| Without the program for it, as in the emulator, nothing is turned off. | It must not turn your computer off. |


## How It Works

**The Timeout:** The system notes when a key was last used, also while an app is in front, and looks once a second whether the time in
`settings.conf` has passed. Then it writes 0 to the backlight and takes the keyboard for itself, so that the first key reaches no app.
It gives the keyboard back when that key comes up. While an app with `keep-screen-on` is in front, the time starts over. When Qubix OS
ends it leaves the backlight on. When `./qubix stop` ends the test copy, the script does that.

**The network name** comes from Linux. A sample scan goes first (`QUBIX_WIFI_SCAN`, or `iw-scan.txt` under `QUBIX_LINUX_ROOT`):
it gives the network that it marks as associated.

### From Turn Off to No Power

1. The menu runs `systemctl poweroff` or `systemctl reboot`. The [package's rule](20-launcher-and-package.md#the-parts-of-the-package) allows both without a password.
2. systemd, which starts and stops the services of Linux, sends Qubix OS the signal `SIGTERM`. `KillMode=mixed` in
   [qubix.service](../../../packaging/qubix.service) keeps the signal from the apps.
3. [stopping.zig](../../../kit/stopping.zig) turns the signal into the end of the main loop. Every open app gets `focus off` and the end of its input, all at once, and
   quits as it always does. An official app gets `SIGTERM`. After 5 seconds the rest is killed.
4. systemd stops the other services, writes everything to the card, unmounts it, and lets the hardware turn off.

Steps 2 to 4 are the same for `sudo poweroff` in Terminal, for a command over ADB or SSH, and for the change to the stock launcher.

**The power switch** alone is an emergency stop. The device's [driver for it](../5-hardware.md#checked-on-a-device) only writes what waits, makes the card read-only and cuts
the power. No app is asked.

## Tested

- **The timeout** was tested on the device, on Home, in Files, in Camera and in an official app. When Qubix OS is stopped while it is dark, the
  stock launcher comes back lit. In the emulator only the Lock Screen goes dark, as there is no backlight.
- **The dark Lock Screen** was tested headless, with a clock that the test moves.
- **Low battery** was tested headless. It is still to try on the device, with a battery that runs down.

- **Turning off:** The menu, the question about packages and the end of several apps at once have tests with stand-ins. Three restarts of the device ended with every file system unmounted, as
  its log shows. On the device, the service was stopped while Editor had unsaved text: it took 0.35 s, and the whole text was there as a draft (Dec 22, 2026).
  Turn Off is still to try: see the [Hardware Tests](../6-hardware-tests.md#17-turn-off-and-restart).

**Next:** [Password Prompt](08-password-prompt.md) · **Back:** [Changing Qubix OS](../README.md)
