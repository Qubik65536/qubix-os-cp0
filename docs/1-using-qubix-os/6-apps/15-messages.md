# Messages

| Chat | Radio |
| --- | --- |
| ![Chat shows three received texts and a draft reply.](../../pictures/messages.png) | ![You are talking with 4.0 s left, and bars show how loud it was.](../../pictures/messages-radio.png) |

Messages is for short texts and voice between two devices, without a network or a phone. It uses
[LoRa](../../glossary.md#radio-and-sound), a radio for long distances.

> [!IMPORTANT]
> **It can't send with the cap yet.** It says `Not sent: region unverified`, because the radio rules of each country haven't
> been checked. The steps below are for when it can.

## Keys

| Key | What It Does |
| --- | --- |
| **Enter** | Send the text. |
| **Fn+F** · **Fn+X** | Go to older or newer texts. |
| **Ctrl+Space** | Switch between English and [Chinese](../4-typing.md#chinese). |
| **Tab** | Change between Chat and Radio. |
| **Space**, Held | Talk, in Radio. |
| **Esc** | Go from Radio to Chat, and from there leave Messages. |

## How To

### Connect the Cap

1. Turn the device off.
2. Plug in the LoRa cap with its antenna.
3. Turn the device on and open Messages.

> [!WARNING]
> Never power the LoRa cap without its antenna: it can break.

### Send a Text

1. Type it in Chat.
2. Press **Enter**. The texts of the other person have `Peer` in front, and yours `You`.

### Talk

1. Install the voice program once. Type `sudo apt install codec2` in [Terminal](21-terminal.md).
2. Press **Tab** for Radio.
3. Hold **Space** and speak. The bars show how loud you are.
4. Release Space to listen. A turn lasts 6 seconds at most.

Only one person can talk at a time. While the other one talks, Radio says `Listening`. You hear it about half a second late,
also while you are in Chat or in another app.

## If It Doesn't Work

| What You See | What to Do |
| --- | --- |
| `Not sent: region unverified` | Sending isn't possible yet. |
| `No radio: needs the LoRa cap` | Connect the cap, as above. |
| `Voice needs codec2` | Install it, as above. Texts work without it. |
| `Peer has the channel` or `Channel busy` | Someone else is sending. Wait a moment. |
| `Wait: 8 texts on their way` | Wait until some have arrived. |
| You see `Airtime spent: wait` and a number of minutes. | You have sent as long as the rules allow. Wait. |
| `2 lost` | Two pieces of speech of 0.16 seconds each didn't arrive. Go nearer. |
| You see a message about GPIO22 or GPIO26. | You used NFC before. Restart the device. |

`/usr/lib/qubix/qubix-messages --check` in Terminal says what it finds.

## Good to Know

- **Anyone can listen.** Texts and speech aren't secret: a LoRa radio nearby can receive them.
- **Nothing is kept:** Messages has the last 64 texts until you close it. Speech isn't recorded.
- **Airtime** is how long a device may send. Here it is 36 seconds an hour, the rule in Europe. Radio shows what is left. A
  full turn of speech takes about 1.5 seconds of it.
- **Limits:** A text has up to 120 letters, or 40 Chinese characters.
- **Hardware:** Messages needs a [cap](../../glossary.md#on-the-device), the LoRa cap.

## Not Yet

Messages can't send with the cap yet, as said at the top.

**Next:** [Listener](16-listener.md) · **Back:** [The Apps](README.md)
