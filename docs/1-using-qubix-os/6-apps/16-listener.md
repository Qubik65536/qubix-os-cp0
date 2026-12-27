# Listener

![Listener shows six channels, with 433.92 MHz selected.](../../pictures/listener.png)

Listener shows how strong the radio signals around 433 MHz are. Remote controls, doorbells and weather sensors often send
there. It only receives.

## Keys

| Key | What It Does |
| --- | --- |
| **Z C** | Change the view: Levels, Scope or Bursts. |
| **F X** | Choose a channel, or in Bursts a signal. |
| **Enter** | Save a reading. |
| **Esc** | Leave Listener. |

## How To

### See Whether Something Is Sending

1. Turn the device off. Screw the 433 MHz antenna to the CC1101 Cap (`Cap-CC1101`), put the cap on, and turn the device on.
2. Open Listener. **Levels** shows six channels. A longer bar is a stronger signal. The mark is the strongest
   signal of the last 10 seconds.
3. Let something harmless of your own send beside the device, such as a wireless doorbell or a weather sensor for 433 MHz. The bar of its channel
   jumps. Leave the remotes of garages, gates and cars alone: they open something, and may stop working when they are pressed too often out of reach.
4. Press **C** for **Scope**, which shows the last 30 seconds of the channel.
5. Press **C** again for **Bursts**, a list of the short signals with their time, channel and strength.

### Save a Reading

Press **Enter**. The file is in `~/sub-ghz`.

## If It Doesn't Work

| What You See | What to Do |
| --- | --- |
| `The CC1101 Cap isn't there.` | Turn the device off, put the cap on firmly, and start again. |
| `This isn't the CC1101 Cap.` | Another cap is on the device. Turn the device off, and put on the CC1101 Cap (`Cap-CC1101`). The small line says what its chip answered. |
| `The cap has no power.` or `The cap can't be reached.` | The line below says why, and what to do. |
| `The radio doesn't answer.` | Turn the device off, push the cap on firmly, and open Listener again. |
| `The cap is in use.` | Only one app at a time can use the radio. Quit Messages in the [App Switcher](../3-home-screen.md#switch-between-apps), then open Listener again. |
| `There are no bursts yet.` | No signal has been strong enough since you opened it. |
| Scope has empty places. | Nothing was measured there, such as while another app was in front. |

`/usr/lib/qubix/qubix-listener --check` in Terminal says what it finds.

## Good to Know

- **Strength** is in dBm. The numbers are below zero: −50 is strong, and −95 is nearly nothing.
- **Hardware:** Listener needs a [cap](../../glossary.md#on-the-device), the CC1101 Cap (`Cap-CC1101`). The name on the screen is `Sub-GHz`: radio below 1 GHz.
- **It doesn't read** what the signals say.

## Not Yet

It hasn't been tried with the cap.

**Next:** [NFC](17-nfc.md) · **Back:** [The Apps](README.md)
