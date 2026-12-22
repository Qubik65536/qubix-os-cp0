# Screen, Lock and Battery

This page says when the screen goes dark, how it locks, and what Qubix OS says about a low battery.
Source: [lock.zig](../../../system/lock.zig), [cube.zig](../../../system/cube.zig),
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
| **Net** | It shows the name of the Wi-Fi network, cut with `~` when it is long. It says `wi-fi` when there is no name that is text, or `off`. |
| **Cap** | It says `none`, `lora + gps` or `radio + nfc`. |
| **Up** | It shows the time since the start. |

The cube scrambles and solves itself, in the colours of the theme. After the Screen Timeout the screen shows only its background, the
cube stops, and the system asks for no more frames.

### Low Battery

![Home has an orange 10% at the top right, and a notice says: Battery at 10%. Connect the charger.](../../pictures/battery-low.png)

At 10%, and again at 5%, a notice shows for four seconds over whatever is in front. From 10% down the number at the top is in the
highlight colour. On the charger there is neither. An official app can't show the notice, but the number is there when you are Home
again.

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

## How It Works

**The Timeout:** The system notes when a key was last used, also while an app is in front, and looks once a second whether the time in
`settings.conf` has passed. Then it writes 0 to the backlight and takes the keyboard for itself, so that the first key reaches no app.
It gives the keyboard back when that key comes up. While an app with `keep-screen-on` is in front, the time starts over. When Qubix OS
ends it leaves the backlight on. When `./qubix stop` ends the test copy, the script does that.

**The network name** comes from Linux. A sample scan goes first (`QUBIX_WIFI_SCAN`, or `iw-scan.txt` under `QUBIX_LINUX_ROOT`):
it gives the network that it marks as associated.

## Tested

- **The timeout** was tested on the device, on Home, in Files, in Camera and in an official app. When Qubix OS is stopped while it is dark, the
  stock launcher comes back lit. In the emulator only the Lock Screen goes dark, as there is no backlight.
- **The dark Lock Screen** was tested headless, with a clock that the test moves.
- **Low battery** was tested headless. It is still to try on the device, with a battery that runs down.

**Next:** [Password Prompt](08-password-prompt.md) · **Back:** [Changing Qubix OS](../README.md)
