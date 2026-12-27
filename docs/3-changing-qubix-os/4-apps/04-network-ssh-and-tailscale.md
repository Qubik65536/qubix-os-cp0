# Network, SSH and Tailscale

These are three apps, each with its own tile on the first page of [Home](../3-system/01-home-screen.md): [Network](#network), [SSH](#ssh) and
[Tailscale](#tailscale).

## Network

Network shows the addresses of the device and the Wi-Fi channels around it. [Source](../../../apps/network) · [How to Use It](../../1-using-qubix-os/6-apps/18-network.md)

![Network has Wi-Fi selected, and Ethernet carries the default route.](../../pictures/network.png)

**What It Does Now**

- It reads the connections every two seconds. The star marks the **default route**, the connection normally used to reach other networks.
- When the route changes, the star moves and the selection stays.
- A link that goes down loses its address, mask and gateway. Without a default route the details say `No Route`.
- For Wi-Fi the line `Link` has the channel and the signal in dBm.

### Wi-Fi Channels

![The chart shows the networks per channel. Channel 6 is selected, with five networks and the strongest at -52 dBm.](../../pictures/wifi-channels.png)

Enter opens this chart. A bar counts the networks on a channel. That says nothing about how much they send. An empty channel shows a zero
and a dash.

The app scans by itself, with `iw` or `nmcli`.

- A percentage shows as one, such as `87%`, and is never converted to dBm.
- When nothing can scan, a note says why in place of the chart.
- The chart has channels 1 to 13 of 2.4 GHz and 36 to 165 of 5 GHz. This device is [2.4 GHz only](../5-hardware.md), so in place of the 5 GHz
  chart it says `This device has no 5 GHz Wi-Fi.`

| Choice | Why |
| --- | --- |
| After a failed scan, or without a new one for a minute, the bars are dimmed and the line above says how old they are. The line `Link` leaves out the channel. | Old readings look like new ones otherwise. The last ones are still of use, so they stay. |
| Readings that the kernel had kept say `Cached. Some may be missing.` | They can be the connected network alone. |
| A band that no radio here receives has a sentence, not an empty chart. If `iw` doesn't tell the bands, the chart shows. | An empty chart looks like a free band. |
| The guide says that few networks mean neither a free channel nor an allowed one. | A bar counts networks, not traffic. The channels that are allowed depend on the country. |
| In the emulator nothing scans without `QUBIX_HARDWARE=real`. | A scan sends on the radio of that computer. |

The [README of Network](../../../apps/network/README.md) says how it works: the files of Linux that it reads, and the scans.

Network was **tested** headless, without a screen, with simulated files and programs, and in a Linux container with two links on one network
and a tunnel. The connection and the scan were checked on the device on Dec 21, 2026. Scanning with `nmcli`, the bands that `iw phy` lists and a
failed scan **haven't been tried there**.

## SSH

SSH opens a shell on another computer from a list of saved ones. [Source](../../../apps/ssh) · [How to Use It](../../1-using-qubix-os/6-apps/19-ssh.md)

![Workshop and Media are pinned above the alphabetical list, and Media is selected.](../../pictures/ssh.png)

**What It Does Now**

- Pinned computers come first, in the order in which you pinned them, then the others by the alphabet.
- A row shows the user, the computer, and the port if it isn't 22. The title shows the place in the list, such as `2/8`.
- It reads `~/.ssh/config` again when it is back in front, and says when the file can't be read or has more computers than fit.

| Choice | Why |
| --- | --- |
| Enter opens [Terminal](03-terminal.md) with `ssh` and the name. | A session has everything that Terminal has. |
| `ssh` itself asks about a new key and refuses a changed one. The app adds no option that changes this. The guide says how to compare a fingerprint, and to stop when it differs. | Only the user can get the right fingerprint from someone they trust. The list has no free line for a hint, and Terminal opens at once. |
| Pins that can't be read are left alone, and the screen says so. | A save would replace all of them with one. |
| It only connects to others. | Using the app doesn't let anyone in here. |

The [README of SSH](../../../apps/ssh/README.md) says how it works: reading the configuration, the pins and the command for Terminal.

SSH was **tested** headless with a sample file. It **hasn't been tried** with a real server.

SSH **can't yet** follow `Include` lines and `Match` blocks, or add a computer in the app.

## Tailscale

Tailscale shows the devices of a [Tailscale](https://tailscale.com) network, called a **tailnet**. [Source](../../../apps/tailscale) ·
[How to Use It](../../1-using-qubix-os/6-apps/20-tailscale.md)

| Devices | Details | Before Switching |
| --- | --- | --- |
| ![The list shows four devices, three of them online, with their paths and times.](../../pictures/tailscale.png) | ![The device nas went from a relay at 42 ms to a direct path at 9 ms.](../../pictures/tailscale-details.png) | ![Tailscale asks before it switches to lab.example, and Switch is selected.](../../pictures/tailscale-switch.png) |

**What It Does Now**

- The details show the path, direct or over a relay, and the time of the last six checks as bars. A taller bar took longer.
- A device that is offline shows no live values, and P and S say that it is offline.
- The list has room for 128 devices. In a larger tailnet the ones that are online go first.
- The details, the checks and SSH belong to one device, also when its name or address changes. When it is gone, the list comes back and a message says so. While the status can't be read, the details show why, and P and S do nothing.
- A question about switching closes if its network is gone from the list.
- When there are no devices to show, a note says why, such as `Tailscale is off.`

| Choice | Why |
| --- | --- |
| Switching to another tailnet asks. | It can interrupt existing connections. |
| The emulator leaves Tailscale alone, unless [`QUBIX_HARDWARE=real`](README.md#samples-for-hardware-that-isnt-there) allows it. | It would ping your devices and switch the account of your computer, while you think that you try an app. |
| With a sample, S opens no SSH and says why. | The addresses of the sample are made up. On a real computer somebody else may have them. |
| **Switch** is selected in the question, but only a fresh press of Enter answers. | The Enter that chose the network can't switch too. |

The [README of Tailscale](../../../apps/tailscale/README.md) says how it works: the commands that it runs, and what it reads from them.

Tailscale was **tested** headless with samples in the formats of these commands. A real tailnet **hasn't been tried** on the device. Whether
checking and switching need more rights there is [to check](../5-hardware.md).

**Next:** [Keyboard](05-keyboard.md) · **Back:** [The Design of the Apps](README.md)
