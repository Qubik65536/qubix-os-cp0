# Tailscale

Tailscale shows the devices of a Tailscale network, measures the connection to them, opens SSH, and switches between saved networks.
[How to Use It](../../docs/1-using-qubix-os/6-apps/20-tailscale.md) · [Design and Decisions](../../docs/3-changing-qubix-os/4-apps/04-network-ssh-and-tailscale.md#tailscale)

## Parts

| File | What It Is For |
| --- | --- |
| [src/main.zig](src/main.zig) | It chooses between the real program and recorded answers. |
| [src/screen.zig](src/screen.zig) | It has the queue of commands, the keys and all screens. |
| [src/status.zig](src/status.zig) | It reads the list of devices. |
| [src/checks.zig](src/checks.zig) | It reads the answers to pings, and keeps the last six of a device. |
| [src/profiles.zig](src/profiles.zig) | It reads the list of saved networks. |
| [sample](sample) | It has recorded answers with invented devices. |

## How It Works

The app has no code for the protocol of Tailscale. It runs the program `tailscale`, which talks to the service on the device, and reads what it prints. A network of Tailscale is called a **tailnet**.

| Command | When It Runs | Time Limit |
| --- | --- | --- |
| `tailscale status --json` | At the Start, Every 15 Seconds, and After Terminal | 10 s |
| `tailscale ping --c 1 <address>` | Once for Each Online Device, and with P | 10 s |
| `tailscale switch --list` | With T | 10 s |
| `tailscale switch <id>` | After the Question | 20 s |

Requests wait in a queue, and one command runs at a time. The app looks every 100 ms whether it has ended, so the screen never waits. A request that waits already is not added again.

### Devices

From the JSON the app reads the state of the service, the name of the tailnet, and for each other device its name, addresses, and whether it is online. The name is the first part of the DNS name. An IPv4
address is preferred. The state decides what the screen says when there is no list, such as `Tailscale is off.`

Until a device is checked, its path comes from the status. It is direct when `CurAddr` has an address, and a relay when only `Relay` is set. A new list keeps the selection and the checks, which it finds again by the `ID` that Tailscale gives each device, or by its key when there is none. A name can go to another device. A device that
goes offline loses its checks.

### Checks

An answer looks like `pong from nas (100.64.0.3) via DERP(fra) in 42ms`. **DERP** is a relay server of Tailscale, for devices that cannot reach each other directly. Any other route is direct. Output without such a line counts
as no answer. The tallest bar of the chart is the slowest answer, but at least 20 ms.

### Switching

The list of saved networks has columns for the ID, the tailnet and the account, with a star after the active account. After a switch the app forgets all devices, reads the status again and checks each online device once.

When the app closes, it ends the command that runs. Only a switch that was confirmed goes on alone.

### SSH

S opens `qubix-terminal`, which lies in the same folder, with the command `ssh <address>`. It names no user, so `ssh` takes the local name or its own configuration.

### In the Background

The app is paused behind other apps.

## Settings

**In the emulator** the app asks nothing and says `The emulator doesn't use Tailscale.` It would talk to the Tailscale of your computer, and a switch would change the account there.
`QUBIX_HARDWARE=real` allows exactly that.

`QUBIX_TAILSCALE_SAMPLE` names a folder with recorded answers, and no program runs then. S says `SSH doesn't open for a sample.`, because someone else may have such an address in your network:

| File | What It Has |
| --- | --- |
| `switch.txt` | It has the output of `tailscale switch --list`. |
| `status/<id>.json` | It has the status for each saved network. |
| `ping/<address>.txt` | It has one answer in each line. Each check takes the next line, and starts over after the last. |

The app writes no files.

## Limits

The memory is fixed, so each of these has a limit:

| What | Limit |
| --- | --- |
| Devices | 128, Online Ones First |
| Saved Networks | 8 |
| Waiting Requests | 40 |
| Output of a Command | 512 KiB |

Checks that start by themselves leave four places free, so in a tailnet with more than 37 online devices the others are not checked by themselves. P does it, and may use one of these places. When that is taken too, a message says `Other checks still run. Try later.`

## When Something Fails

- **`tailscale` is missing:** `Tailscale isn't installed.`
- **The status cannot be read:** The screen shows the first line of the error. The next status is asked for after 15 seconds. Details that are open give way to the error meanwhile, and P and S do nothing.
- **The device of the details is gone:** The list comes back with a message, and the next key only takes the message away, so that it acts on no other device.
- **A switch fails:** The list of networks comes back, with the reason in a message.
- **A device does not answer:** It shows `No Reply`, and two dashes in the chart.

## Run and Test

| Command | What It Does |
| --- | --- |
| `./qubix test tailscale` | It runs the tests, and then the app without a screen. |
| `zig build`, then `cd emulator && QUBIX_TAILSCALE_SAMPLE=../apps/tailscale/sample cargo run -- ../zig-out/bin/qubix-tailscale` | It shows the recorded answers in the emulator. |

The tests use the recorded answers, and texts in the format of each command. No test talks to a real tailnet.
