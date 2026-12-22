# OS Setup

OS Setup has the screens that set up Linux on a fresh image: place, account, network and clock. They are built, but only simulate so far.
Source: [setup.zig](../../../system/setup.zig), [wifi.zig](../../../system/wifi.zig) and [zones.zig](../../../kit/zones.zig).

> [!IMPORTANT]
> **Nothing changes in Linux yet.** Apply writes the choices to a file and restarts nothing. The screens can be tried in the emulator, or in the [browser](13-first-start-in-the-browser.md). There is no Qubix image yet that would need them.

| Time Zone | Review and Apply |
| --- | --- |
| ![The time zone screen has par typed, and Paris is among the matches.](../../pictures/setup-zone.png) | ![The review has every section done, and shows the question before Apply.](../../pictures/setup-review.png) |

## What It Does Now

It runs after the first five lessons of the [First Start](11-first-start.md), only on a fresh image. F and X move, Z and C change a value, and Enter goes on. In a field, letters type, and Tab or the arrows move. Esc goes back.

1. **Time Zone:** Type a part of a city or region, such as `par` or `america`. Tab moves to the list, which shows each place with its offset from UTC. Enter picks one. `utc` finds UTC.
2. **Device Name:** Use letters and digits, and hyphens inside.
3. **Local Account:** Type a lowercase Linux name other than `root`, and a password twice. Ctrl+P shows it.
4. **Connection:** Choose Wi-Fi, Ethernet or offline, as [below](#the-connection).
5. **Date and Time:** Take them from the network, or type them as `YYYY-MM-DD` and `HH:MM`. Offline you always type them.
6. **Remote Login:** Leave it off, or turn on an SSH server by which another computer can sign in. The [SSH app](../4-apps/04-network-ssh-and-tailscale.md) works without it.
7. **Review:** Enter on a row edits it. The last row applies, after a question. If that fails you can retry or go back to the review.
8. **Finish:** The screen says `Setup complete`, and Enter restarts. After a failed restart Enter tries only the restart again.

A restart in the middle starts setup again. Nothing typed is kept.

### The Connection

| The Networks of a Scan | A Failed Connection |
| --- | --- |
| ![The sample scan lists a secured, an open and an unsupported enterprise network, then Hidden Network.](../../pictures/setup-wifi.png) | ![The connection failed, and the choices are Retry, Change Connection and Continue Offline.](../../pictures/setup-connection-failed.png) |

- **Wi-Fi** lists at most six networks, the strongest first, then **Hidden Network** and **Scan Again**. Enterprise networks, which ask for a user name, are marked as unsupported. A name has 1 to 32 bytes, a password 8 to 63.
- **An empty or failed scan** offers **Scan Again**, **Hidden Network** and **Continue Offline**.
- **Ethernet** is automatic (DHCP), or an IPv4 address with its prefix, such as `192.0.2.10/24`, a gateway and maybe DNS.
- **A failed connection** offers **Retry**, **Change Connection** and **Continue Offline**, with the reason below.

## Decisions

| Choice | Why |
| --- | --- |
| You pick a place, not an offset from UTC. | People know where they are, not their offset. A fixed offset is wrong for half the year wherever clocks change. |
| A wrong confirmation clears only the confirmation. | You don't type the password twice more. |
| Passwords show as stars, and Ctrl+P shows them. | The [Password Prompt](08-password-prompt.md) has the same key. |
| The SSH server is off at first. | Another computer should get in only if you want it. |

## How It Works

- **When It Runs:** An image is fresh when it has the file `/etc/qubix/fresh-image`, under `QUBIX_LINUX_ROOT` when that is set. Afterwards the [state file](11-first-start.md#the-walkthrough-on-the-device) says `os-setup yes`.
- **One interface to Linux**, `Linux` in [setup.zig](../../../system/setup.zig), scans, connects, applies and restarts. Each can fail. Its only version is a simulation, which writes the choices to `os-setup.conf` beside the state file, with `password set` in place of
  the password.
- **Places** come from the time zone database, `zone.tab` in `/usr/share/zoneinfo`, each named after its city, with UTC first. The offset is read from the place's zone file for this moment, so summer time counts. Without the database there are 24 sample
  places with their standard offset.
- **The scan** is a sample: the file that `QUBIX_WIFI_SCAN` names, `iw-scan.txt` under `QUBIX_LINUX_ROOT`, or three built-in networks. The format is that of `iw dev wlan0 scan`.

To try it in the emulator with a sample scan:

```sh
mkdir -p /tmp/fresh/etc/qubix /tmp/fresh/usr
touch /tmp/fresh/etc/qubix/fresh-image
ln -s /usr/share /tmp/fresh/usr/share
cp apps/network/sample/iw-scan.txt /tmp/fresh/
cd emulator
QUBIX_SETUP=/tmp/qubix-setup.conf QUBIX_LINUX_ROOT=/tmp/fresh cargo run
```

## Tested

OS Setup was tested headless with simulated keys, and in the browser page with every failure. It wasn't tested on a device.

## Ideas

- Make the changes in Linux, with the [SD card image](../7-plan.md#later) of Qubix OS. Then check the clock, the account and the network after a restart.

**Next:** [First Start in the Browser](13-first-start-in-the-browser.md) · **Back:** [Changing Qubix OS](../README.md)
