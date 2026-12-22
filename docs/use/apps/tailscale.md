# Tailscale

![Four devices, three online, with their paths and times](../../pictures/tailscale.png)

Tailscale is a service that connects your own devices privately over the internet. The app shows which of them are online, and
connects to them.

## Keys

| Key | What it does |
| --- | --- |
| **F X** · **Enter** | choose a device · its details |
| **S** | open its command line with SSH, in [Terminal](terminal.md) |
| **T** | your saved networks |
| **P** | in the details: measure how long an answer takes |
| **Esc** | go back |

## How to

### Start with Tailscale

You need an account of Tailscale, and its program on the device. The stock image doesn't have it. Their website says how to
install it on Debian.

1. After installing, type `sudo tailscale up` in [Terminal](terminal.md).
2. Open the address that it shows on another device, and log in.
3. Open the app. Your devices are in the list.

### See how good a connection is

1. Choose a device that is online and press **Enter**.
2. Press **P**. The time in milliseconds joins the chart, which keeps the last six.

In the list, `direct` means that the two devices talk straight to each other. `relay` goes through a server and is slower.

### Change to another network

1. Press **T**, choose a network and press **Enter**.
2. A question comes, and **Switch** is selected already. **Enter** switches, and Esc doesn't. Open connections may break.

## If it doesn't work

| What you see | What to do |
| --- | --- |
| `Tailscale isn't installed.` | Install its program first |
| `Tailscale is off.` | Type `tailscale up` in Terminal |
| `This network needs a login.` | Type `tailscale login` in Terminal |
| `No other devices on this network.` | Install Tailscale on another device of yours |

If Terminal answers that you may not do this, put `sudo` in front.

## Good to know

The list is read again every 15 seconds. **P** and **S** need a device that is online.

## Not yet

It hasn't been tried with a real network on the device.

Next: [Terminal](terminal.md) · Back to [The apps](README.md)
