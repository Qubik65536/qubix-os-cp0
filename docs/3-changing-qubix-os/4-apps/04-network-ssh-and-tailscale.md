# Network, SSH and Tailscale

Three apps, each with its own tile on the first page of [Home Screen](../3-system/01-home-screen.md): [Network](#network), [SSH](#ssh) and
[Tailscale](#tailscale).

## Network

Shows the addresses of the device and the Wi-Fi channels around it. [Source](../../../apps/network) · [how to use it](../../1-using-qubix-os/6-apps/18-network.md)

![Network with Wi-Fi selected and Ethernet carrying the default route](../../pictures/network.png)

**What it does now**

- It reads the connections every two seconds. The star marks the **default route**, the connection normally used to reach other networks.
- When the route changes, the star moves and the selection stays.
- A link that goes down loses its address, mask and gateway. Without a default route the details say `No route`.
- For Wi-Fi the line `Link` has the channel and the signal in dBm.

### Wi-Fi Channels

![Networks per channel with channel 6 selected: five networks, strongest at -52 dBm](../../pictures/wifi-channels.png)

Enter opens this chart. A bar counts the networks on a channel. That says nothing about how much they send. An empty channel shows a zero
and a dash.

The app scans every 10 seconds while the chart is open, and every 30 seconds otherwise. It tries three ways in turn:

| Way | What It Gives |
| --- | --- |
| `iw dev wlan0 scan` | The signal in dBm. It may need root. |
| `nmcli` | Scans for every user, but gives a percentage. |
| `iw dev wlan0 scan dump` | Only what was scanned before. |

- A percentage shows as one, such as `87%`, and is never converted to dBm.
- When nothing can scan, a note says why in place of the chart.
- The chart has channels 1 to 13 of 2.4 GHz and 36 to 165 of 5 GHz. This device is [2.4 GHz only](../5-hardware.md), so its 5 GHz chart stays
  empty.

**Files:** [connections.zig](../../../apps/network/src/connections.zig) reads `/sys/class/net` and `/proc/net`,
[scan.zig](../../../apps/network/src/scan.zig) reads the scans, and [channels.zig](../../../apps/network/src/channels.zig) and
[screen.zig](../../../apps/network/src/screen.zig) are the two screens. `QUBIX_LINUX_ROOT=apps/network/sample` shows simulated files.

**Tested** headless, without a screen, with simulated files and programs, and in a Linux container with two links on one network and a
tunnel. The connection and the scan were checked on the device on Dec 21, 2026. **Not tried there:** scanning with `nmcli`.

## SSH

Opens a shell on another computer from a list of saved ones. [Source](../../../apps/ssh) · [how to use it](../../1-using-qubix-os/6-apps/19-ssh.md)

![Workshop and Media pinned above the alphabetical list, Media selected](../../pictures/ssh.png)

**What it does now**

- Pinned computers come first, in the order in which you pinned them, then the others by the alphabet.
- A row shows the user, the computer, and the port if it isn't 22. The title shows the place in the list, such as `2/8`.
- It reads `~/.ssh/config` again when it is back in front, and says when the file can't be read or has more computers than fit.

| Choice | Why |
| --- | --- |
| Enter opens [Terminal](03-terminal.md) with `ssh` and the name. | A session has everything that Terminal has. |
| It only connects to others. | Using the app doesn't let anyone in here. |

**Files:** [config.zig](../../../apps/ssh/src/config.zig) reads the computers, [pins.zig](../../../apps/ssh/src/pins.zig) the pins, and
[screen.zig](../../../apps/ssh/src/screen.zig) is the list.

**Tested** headless with a sample file. **Not tried:** a real server.

**Not built:** following `Include` lines and `Match` blocks, and adding a computer in the app.

## Tailscale

Shows the devices of a [Tailscale](https://tailscale.com) network, called a **tailnet**. [Source](../../../apps/tailscale) ·
[how to use it](../../1-using-qubix-os/6-apps/20-tailscale.md)

| Devices | Details | Before Switching |
| --- | --- | --- |
| ![Four devices, three online, with their paths and times](../../pictures/tailscale.png) | ![nas went from relay at 42 ms to direct at 9 ms](../../pictures/tailscale-details.png) | ![The question before switching to lab.example, with Switch focused](../../pictures/tailscale-switch.png) |

**What it does now**

- The details show the path, direct or over a relay, and the time of the last six checks as bars. A taller bar took longer.
- A device that is offline shows no live values, and P and S say that it is offline.
- The list has room for 128 devices. In a larger tailnet the ones that are online go first.
- A question about switching closes if its network is gone from the list.
- When there are no devices to show, a note says why, such as `Tailscale is off.`.

| Choice | Why |
| --- | --- |
| Switching to another tailnet asks. | It can interrupt existing connections. |
| **Switch** is selected in the question, but only a fresh press of Enter answers. | The Enter that chose the network can't switch too. |

**Files:** [screen.zig](../../../apps/tailscale/src/screen.zig) runs `tailscale status --json`, `tailscale ping` and `tailscale switch`
in the background. [status.zig](../../../apps/tailscale/src/status.zig), [checks.zig](../../../apps/tailscale/src/checks.zig) and
[profiles.zig](../../../apps/tailscale/src/profiles.zig) read their answers. `QUBIX_TAILSCALE_SAMPLE` names a folder of recorded answers.

**Tested** headless with samples in the formats of these commands. **Not tried:** a real tailnet on the device. Whether checking and
switching need more rights there is [to check](../5-hardware.md).

**Next:** [Keyboard](05-keyboard.md) · **Back:** [The Design of the Apps](README.md)
