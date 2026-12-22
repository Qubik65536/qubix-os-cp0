# Network, SSH and Tailscale

Each has its own tile on the first page of [Home](../system/home.md). [Keyboard and mouse](keyboard.md#design) is on the second.

### Network

![Network with Wi-Fi selected and Ethernet carrying the default route](../../pictures/network.png)

**Built.** The `network` tile opens the IP panel below, read from `/sys/class/net` and
`/proc/net` every two seconds. The connections are a list of the kit with compact rows, so
that two of them and the details below fit; page dots show where a longer list is. The star
follows the default route while the selection stays on its connection. A link that goes
down clears its address, mask and gateway, and without a default route the details say
`No route`. The link row shows the Wi-Fi channel, from the scan of the
[channel chart](#wi-fi-channels), and the signal in dBm.
`QUBIX_LINUX_ROOT=apps/network/sample` shows simulated files in the emulator. Tested
headless with simulated files, with links going down and coming back, and in a Linux container
with two links on one network and a tunnel, where each shows its own address. The connection and the scan were
checked on the device on Dec 21, 2026.

The IP panel in Network shows the CardputerZero's local Wi-Fi and
Ethernet addresses together. Use `F/X` to select a connection. Its network mask,
gateway and link status appear below the list. Wi-Fi also shows the channel and
signal strength. The list scrolls if there are more connections.

| Sketch · Wi-Fi selected | Sketch · Wi-Fi disconnected |
| --- | --- |
| ![Wi-Fi and Ethernet with Wi-Fi details below the list](../../pictures/sketch-network-ip.png) | ![The star moves to Ethernet while Wi-Fi stays selected and its old values clear](../../pictures/sketch-network-link-down.png) |

The sketches mask addresses with `x`. A star marks the default route, the
connection normally used to reach other networks. If the route changes, move
the star and keep the selection. When a link goes down, clear its address,
mask and gateway. If there is no default route, remove the star and show
`No route`.

##### Wi-Fi channels

| 2.4 GHz |
| --- |
| ![Networks per channel with channel 6 selected: five networks, strongest at -52 dBm](../../pictures/wifi-channels.png) |

**Built.** Enter on the IP panel opens the chart. Every 10 s it asks `iw dev <interface> scan`,
which may need root, then `nmcli`, which scans for a normal user, and last `iw … scan dump`,
which only knows what was scanned before. `iw` gives the signal in dBm. `nmcli` gives a
percentage, so the chart then shows `87%` and never converts it. When nothing can scan, a note
says why in place of the chart. `QUBIX_WIFI_SCAN`, or `iw-scan.txt` in the simulated root, is
read instead of scanning. 2.4 GHz shows channels 1 to 13 and 5 GHz 36 to 165. Tested with a
sample scan and with simulated `iw` and `nmcli` commands; the `nmcli` scan is not yet tested on
the device. The stock image has `iw`; the Wi-Fi is
[2.4 GHz only](../hardware.md#official), so the 5 GHz chart stays empty there.

Keep a chart of the band visible above the selected channel's
details. Use `Z/C` to change channel and `B` to switch bands. Each bar counts
networks on that channel. The count and strongest signal update
together below the chart. Show zero and a dash when the channel is empty.
Network counts alone do not measure traffic or interference.

![Sketch of the Wi-Fi channel chart with five simulated networks on channel 6 and a strongest signal of −52 dBm](../../pictures/sketch-network-channels.png)

### SSH

| Saved connections |
| --- |
| ![Workshop and Media pinned above the alphabetical list, Media selected](../../pictures/ssh.png) |

**Built.** The list comes from `~/.ssh/config`: pins first, in the order they were pinned,
then the rest alphabetically. Pins are saved in `~/.config/qubix/ssh-pins`. Enter opens
[Terminal](terminal.md#design) with `ssh <host>`. Each row shows the user, the host and a port other
than 22. The title shows the place in the list, such as `2/8`, and a short message, such as
a pin that couldn't be saved, shows as a notification over the top. The configuration is read
again when SSH is back in front. One that can't be read says so, apart from one that is missing.
The list holds 128 connections and says when there are more. `Include` lines aren't followed
yet. Tested headless with a sample configuration; not yet with a real server.

SSH is an outbound client. It opens a shell on another computer
without enabling incoming SSH access to the CardputerZero.

![Sketch of saved SSH connections with two pinned entries above the alphabetical list](../../pictures/sketch-ssh-saved.png)

Use `F/X` to select a saved connection and Enter to open it. Press `P` to pin
or unpin the selected connection. Show pins first, followed by the remaining
entries in alphabetical order. Keep the same connection selected when it moves,
show it only once and remember pins between launches. While the remote shell
is open, typing `p` sends it to the shell.

### Tailscale

| Devices | Details |
| --- | --- |
| ![Four devices, three online, with their paths and times](../../pictures/tailscale.png) | ![nas went from relay at 42 ms to direct at 9 ms](../../pictures/tailscale-details.png) |

**Built.** The app reads `tailscale status --json`, checks devices with `tailscale ping`,
lists saved networks with `tailscale switch --list` and switches with `tailscale switch`,
all in the background. Enter opens a device's details, where P checks it and the last six
checks stay in the chart. S opens SSH in Terminal. An offline device shows no live readings,
and P and S say that it is offline instead. T lists the saved networks with the active one
marked. The question before a switch is a `kit.Confirmation` with Cancel and Switch;
Switch starts selected, Z/C move and Esc cancels. When the list is read again meanwhile, the
question keeps its network, or closes if that network is gone. While a note stands in for the
devices, only T and Esc act, and without the `tailscale` program only Esc. The list holds 128
devices; in a larger tailnet the ones that are online go first. `QUBIX_TAILSCALE_SAMPLE` shows
a sample tailnet. Tested headless with samples in the commands' formats; not yet against a real
tailnet on the device.

Tailscale opens on the devices in the active Tailscale network, called a *tailnet*.
The [Linux client](https://tailscale.com/docs/features/client/fast-user-switching)
can remember several accounts and uses one tailnet at a time.

| Sketch · Tailscale opens here | Sketch · Saved networks |
| --- | --- |
| ![Devices on the active tailnet, with connection paths and latency](../../pictures/sketch-tailscale-devices.png) | ![Saved networks with the active one marked and a different one selected](../../pictures/sketch-tailscale-networks.png) |

Press Enter for device details or `S` to open an outbound [SSH](#ssh) session to the selected
online device. Press `T` to list saved networks. The active one is marked.

Choosing another network asks for confirmation because switching can interrupt existing
connections. Enter confirms and shows the new network's devices. Esc cancels the switch.
Only a fresh press of Enter answers: the Enter held to choose the network can't switch too.
A held key moves the selection, but opens, answers and leaves only once.

![The question before switching to lab.example, with Switch focused](../../pictures/tailscale-switch.png)

On an online device's details screen, press `P` to check the connection.
Keep the current and previous path and round-trip time above a chart of
the last six checks for that device. Taller bars mean longer times.
Highlight the newest reading on the right. When a device goes offline,
clear its live readings and disable ping and SSH.

![Sketch of device details showing a direct connection at 9 ms after a relayed connection at 42 ms](../../pictures/sketch-tailscale-history.png)
