# Network

Network shows the network connections of the device with their addresses, and the Wi-Fi channels around it. [How to Use It](../../docs/1-using-qubix-os/6-apps/18-network.md) ·
[Design and Decisions](../../docs/3-changing-qubix-os/4-apps/04-network-ssh-and-tailscale.md#network)

## Parts

| File | What It Is For |
| --- | --- |
| [src/main.zig](src/main.zig) | It reads the environment variables and starts the app. |
| [src/connections.zig](src/connections.zig) | It reads the interfaces, addresses and routes from Linux. |
| [src/scan.zig](src/scan.zig) | It reads the output of `iw` and `nmcli`, and counts networks for each channel. |
| [src/channels.zig](src/channels.zig) | It runs the scans, and draws the chart. |
| [src/screen.zig](src/screen.zig) | It has the list of connections, and decides when to read and to scan. |
| [sample](sample) | It has simulated files of Linux, and a recorded scan. |

## How It Works

### Connections

Every 2 seconds the app reads these files again. An **interface** is Linux's name for a connection, such as `wlan0`.

| Source | What It Gives |
| --- | --- |
| `/sys/class/net/<name>/operstate` and `carrier` | They say whether the link is up. Tunnels stay `unknown`, and count as up with a carrier. |
| `/proc/net/wireless` | It lists the Wi-Fi interfaces with their signal in dBm. |
| `/proc/net/route` | It has the gateways, the netmasks and the default route. With several default routes, the lowest metric wins, for the device and for the gateway of each interface. |
| `/proc/net/fib_trie` | It has the addresses of the device, but not their interfaces. |
| The `ioctl` Calls `SIOCGIFADDR` and `SIOCGIFNETMASK` | They give the address and netmask of one interface. |

On the device the `ioctl` calls decide, because Wi-Fi and Ethernet are often in one network. `fib_trie` serves the simulated files. Only IPv4 is read.

A name that starts with `wl` is Wi-Fi, and one with `eth` or `en` is Ethernet. The interface `lo` is left out.

### Scans

A scan runs in the background every 30 seconds, and every 10 while the chart is open. The app looks at it every 200 ms, so the screen never waits. Each scan tries these commands in order, until one works:

| Command | What It Gives |
| --- | --- |
| `iw dev wlan0 scan` | It gives the signal in dBm. Only root may start it. |
| `nmcli -t -f IN-USE,CHAN,FREQ,SIGNAL device wifi list ifname wlan0` | It works for every user, and gives the signal in percent. |
| `iw dev wlan0 scan dump` | It gives what the kernel kept of an earlier scan. This can be the connected network alone, so the chart says `Cached.` |

These programs end with the app.

With the first scan `iw phy` runs once. It lists the frequencies of the radios and sends nothing. A band whose frequencies are missing or all `disabled` can't be received here.

The name of the first Wi-Fi interface takes the place of `wlan0`.

The channel comes from the frequency: 2,412 MHz is channel 1, and each channel is 5 MHz further. When `iw` gives no frequency, the channel in the beacon counts. A **beacon** is the message by which an
access point announces its network. A percentage from `nmcli` stays one, as it cannot be turned back into dBm.

The chart counts networks on their main channel. It shows the channel of the connected network, until a key moves the selection. The line `Link` of a Wi-Fi connection has this channel too.

### In the Background

The app is paused behind other apps, and neither reads nor scans.

## Settings

| Variable | What It Is For |
| --- | --- |
| `QUBIX_LINUX_ROOT` | It names a folder in place of `/`. The scan is then `iw-scan.txt` in it, and no program runs. |
| `QUBIX_HARDWARE` | `real` lets the app scan in the emulator, and `none` forbids it on the device. Without it only the device scans. |
| `QUBIX_WIFI_SCAN` | It names a file with the output of `iw dev wlan0 scan`, to read instead of a scan. |

The app writes no files.

## Limits

| Limit | Reason |
| --- | --- |
| It keeps 8 connections and 256 networks. | The memory is fixed. |
| The chart has channels 1 to 13, and 36 to 165. | These are the usual ones of 2.4 and 5 GHz. Networks on channel 14 and in 6 GHz are left out. |
| A file of `/proc` is read up to 64 KiB, and a scan up to 256 KiB. | The buffers are fixed. |
| Each command has 15 seconds. | One that hangs is ended, and the next one is tried. |

## When Something Fails

- **No interface is there:** The screen says so.
- **A file is missing:** Its values stay empty, and show as `--`.
- **No command can scan:** The chart gives way to the reason, which is the first line of the error of the last command that ran, or that `iw` and `nmcli` are missing.
- **A signal is no number:** The network counts, and its signal is unknown.
- **A later scan fails:** The chart keeps the last readings, dimmed, and says that the scan failed and how old they are.

## Run and Test

| Command | What It Does |
| --- | --- |
| `./qubix test network` | It runs the tests, and then the app without a screen. |
| `zig build`, then `cd emulator && QUBIX_LINUX_ROOT=../apps/network/sample cargo run -- ../zig-out/bin/qubix-network` | It shows the simulated connections in the emulator. |

The tests write files of Linux into a temporary folder, with links up and down. Small shell scripts stand in for `iw` and `nmcli`: with and without root, missing, and failing. The test of the `ioctl` calls runs only on Linux.
