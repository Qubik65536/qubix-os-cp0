# Listener

![Six channels with 433.92 MHz selected](../../pictures/listener.png)

Listener shows how strong the radio signals around 433 MHz are. Remote controls, doorbells and weather sensors often send
there. It only receives.

## Keys

| Key | What it does |
| --- | --- |
| **Z C** | change the view: Levels, Scope, Bursts |
| **F X** | choose a channel, or in Bursts a signal |
| **Enter** | save a reading |
| **Esc** | leave Listener |

## How to

### See whether something is sending

1. Turn the device off, plug in the CC1101 cap, and turn the device on.
2. Open Listener. **Levels** shows six channels. A longer bar is a stronger signal. The mark is the strongest
   signal of the last 10 seconds.
3. Press the button of a remote control beside the device. The bar of its channel jumps.
4. Press **C** for **Scope**, which shows the last 30 seconds of the channel.
5. Press **C** again for **Bursts**, a list of the short signals with their time, channel and strength.

### Save a reading

Press **Enter**. The file is in `~/sub-ghz`.

## If it doesn't work

| What you see | What to do |
| --- | --- |
| `No radio.` | Turn the device off, plug in the CC1101 cap, and start again |
| `The radio doesn't answer.` | See whether the cap sits firmly, then open Listener again |
| `No bursts yet.` | No signal has been strong enough since you opened it |

`/usr/lib/qubix/qubix-listener --check` in Terminal says what it finds.

## Good to know

- **Strength** is in dBm. The numbers are below zero: −50 is strong, and −95 is nearly nothing.
- **Needs** a [cap](../../words.md#on-the-device), the CC1101 cap. The name on the screen is `sub-ghz`: radio below 1 GHz.
- **It doesn't read** what the signals say.

## Not yet

It hasn't been tried with the cap.

Next: [NFC](nfc.md) · Back to [The apps](README.md)
