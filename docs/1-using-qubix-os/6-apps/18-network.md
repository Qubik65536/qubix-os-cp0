# Network

| Connections | Wi-Fi Channels |
| --- | --- |
| ![Wi-Fi is selected, and a star stands at Ethernet.](../../pictures/network.png) | ![The chart shows the networks per channel, with channel 6 selected.](../../pictures/wifi-channels.png) |

Network shows whether the device is connected and which addresses it has. You need the address to reach the device from
another computer.

## Keys

| Key | What It Does |
| --- | --- |
| **F X** | Choose a connection. |
| **Enter** | Open the Wi-Fi channels. |
| **Esc** | Go back. |

| Key in the Channels | What It Does |
| --- | --- |
| **Z C** | Choose a channel. |
| **B** | Change the band: 2.4 or 5 GHz. |

## How To

### Find the Address of the Device

1. Open Network. The number beside **Wi-Fi** or **Ethernet**, such as `192.0.2.42`, is the address.
2. Below the list are the details of the selected one. **Gateway** is the address of your router.

The star marks the connection that your traffic takes.

### Find a Quieter Wi-Fi Channel

1. Press **Enter**. Each bar shows how many networks were found on a channel.
2. Move with **Z** and **C** to see the strongest signal there.
3. Look at the channels beside it too. On 2.4 GHz a network also disturbs up to four channels on each side.
4. Let your router choose a channel by itself, or set one with few and weak networks. That is done on the router, not here.

Few networks don't mean that a channel is free. A few busy networks can disturb more than many quiet ones, and Bluetooth or a microwave oven
doesn't show here. It also doesn't mean that you may use the channel. That depends on your country, so set the country on the router.

### Join a Wi-Fi Network

That is in [Settings](../5-settings.md#join-a-wi-fi-network).

## If It Doesn't Work

| What You See | What to Do |
| --- | --- |
| `Disconnected` | Join a network in Settings, or connect the cable. |
| `No Address` | The router gave none. Wait a moment, or join the network again. |
| `Scan failed. This is 25 s old.` | The chart is from the last scan that worked, and its bars are dimmed. Wait for the next one. Turn Wi-Fi on if it is off. |
| `Cached. Some may be missing.` | Only what the system remembered could be read. Join a network, or wait for the next scan. |
| `This device has no 5 GHz Wi-Fi.` | It can't receive that band. There may be networks all the same. |
| `There are no network interfaces.` | Turn Wi-Fi on in [Quick Controls](../3-home-screen.md#quick-controls). |

## Good to Know

- **5 GHz:** The device has 2.4 GHz Wi-Fi only. Press **B** to go back to that band.
- **A new scan** runs every ten seconds while the chart is open.

**Next:** [SSH](19-ssh.md) · **Back:** [The Apps](README.md)
