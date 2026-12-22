# The screen, the lock and the battery

## Low battery

![Home with an orange 10% at the top right, and a notice: Battery at 10%. Connect the charger](../../pictures/battery-low.png)

**Decided and built (Dec 22, 2026).**

| Decision | Why |
| --- | --- |
| A notice at 10% and again at 5%, for four seconds, over whatever is in front | There is time to finish and to find the charger. It takes no key, so it never gets in the way of typing |
| The number at the top is in the highlight colour from 10% down | It tells also those who missed the notice |
| Neither on the charger | There is nothing to do |
| No sound | The device may be in a meeting or beside a bed |
| Qubix doesn't turn the device off by itself | The gauge can be wrong, and work would be lost while there was charge left. Linux keeps its files whole through a loss of power |

An official app can't show the notice. The number is there when you are Home again. Tested headless; to try on the
device with a battery that runs down.

## The screen timeout

**Decided (Dec 22, 2026) and built.** After the screen timeout of [Settings](../apps/settings.md#design) without a key the
backlight goes off, over every screen and every app, official ones too.

| Decision | Why |
| --- | --- |
| The first key only turns the screen on | You can't see what it would do. The lock screen has always worked so |
| The app in front goes on | Music, a recording or a long command must not stop because nobody types |
| It doesn't lock | Locking stays on held Tab. The timeout saves power |
| Camera keeps the screen on | Its picture is looked at without keys. An installed app asks for it with `keep-screen-on = yes` in `app.conf` |
| Only the backlight goes off, not the panel | It uses the most, and it comes back at once |

Tried on the device on Home, in Files, in Camera and in an official app. When Qubix is stopped while it is dark, the
stock launcher comes back lit. In the emulator nothing goes dark but the lock screen, as there is no backlight.

## Lock screen

| ![The lock screen: time and date, four lines about the device, and a cube beside them](../../pictures/lock.png) | ![The lock screen in the orange theme, while a layer of the cube turns](../../pictures/lock-orange.png) |
| --- | --- |

- Time, day and date, battery, network, cap, and the time since the start.
- Dates are written `Dec 18, 2026` everywhere.
- The cube scrambles and solves itself, in the colours of the theme. Opposite sides have the same
  colour, so three are enough.
- **net** shows the name of the Wi-Fi network, cut with `~` when it is long. On the device
  it comes from Linux. A sample scan (`QUBIX_WIFI_SCAN`, or `iw-scan.txt` under
  `QUBIX_LINUX_ROOT`) goes first: it gives the network marked as associated. Without a name
  that is text it shows `wi-fi`.
- **The screen goes dark** after the screen timeout of [Settings](../apps/settings.md#design) without a
  key: it shows only the background and the cube stops, so the system asks for no frames. On the
  device [the backlight goes off](#the-screen-timeout) too. The first key only wakes the screen; then
  Tab and Enter unlock. Never keeps it lit. Tested headless with a manual clock.
- Tab, then Enter, unlocks. Two keys, so that a pocket can't do it by accident.
