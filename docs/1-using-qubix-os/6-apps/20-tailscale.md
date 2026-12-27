# Tailscale

![The list has four devices, three of them online, with their paths and times.](../../pictures/tailscale.png)

Tailscale is a service that connects your own devices privately over the internet. The app shows which of them are online, and
connects to them.

## Keys

| Key | What It Does |
| --- | --- |
| **F X** · **Enter** | Choose a device, or open its details. |
| **S** | Open its command line with SSH, in [Terminal](21-terminal.md). |
| **T** | Open your saved networks. |
| **P** | Measure how long an answer takes, in the details. |
| **Esc** | Go back. |

## How To

### Start with Tailscale

You need an account of Tailscale, and its program on the device. The stock image doesn't have it. Their website says how to
install it on Debian.

1. After installing, type `sudo tailscale up` in [Terminal](21-terminal.md).
2. Open the address that it shows on another device, and log in.
3. Open the app. Your devices are in the list.

### See How Good a Connection Is

1. Choose a device that is online and press **Enter**.
2. Press **P**. The time in milliseconds joins the chart, which keeps the last six.

In the list, `Direct` means that the two devices talk straight to each other. `Relay` goes through a server and is slower.

### Change to Another Network

1. Press **T**, choose a network and press **Enter**.
2. A question comes, and **Switch** is selected already. **Enter** switches, and Esc doesn't. Open connections may break.

## If It Doesn't Work

| What You See | What to Do |
| --- | --- |
| `Tailscale isn't installed.` | Install its program first. |
| `Tailscale is off.` | Type `tailscale up` in Terminal. |
| `This network needs a login.` | Type `tailscale login` in Terminal. |
| `nas isn't here anymore.` | The device whose details were open has gone. Choose another one. The next key only closes the message. |
| `Other checks still run. Try later.` | Many devices are being checked. Wait a moment, then press **P** again. |
| `This network has no other devices.` | Install Tailscale on another device of yours. |

If Terminal answers that you may not do this, put `sudo` in front.

## Good to Know

The list is read again every 15 seconds. **P** and **S** need a device that is online.

## Not Yet

It hasn't been tried with a real network on the device.

**Next:** [Terminal](21-terminal.md) · **Back:** [The Apps](README.md)
