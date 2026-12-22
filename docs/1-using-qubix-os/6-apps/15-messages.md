# Messages

| Chat | Talk | Channels |
| --- | --- | --- |
| ![Chat shows three received texts and a draft reply.](../../pictures/messages.png) | ![You are talking with 4.0 s left, and bars show how loud it was.](../../pictures/messages-radio.png) | ![Channels lists Public, Friends, Family with a new text, Add a Channel and Region.](../../pictures/messages-channels.png) |

Messages is for short texts and voice between devices, without a network or a phone. It uses
[LoRa](../../glossary.md#radio-and-sound), a radio for long distances. A private channel with a password is only for those who know it.

> [!NOTE]
> **Sending with the cap is new.** It hasn't been tried between two devices yet.

## Keys

| Key | What It Does |
| --- | --- |
| **Enter** | Send the text. In Channels, open the channel. |
| **Fn+F** · **Fn+X** | Go to older or newer texts. |
| **Ctrl+Space** | Switch between English and [Chinese](../4-typing.md#chinese). |
| **Tab** | Change between Chat and Talk. |
| **Space**, Held | Talk, in Talk. |
| **Backspace** | Leave a channel, in Channels. |
| **Esc** | Go from Talk to Chat, then to Channels, and from there leave Messages. |

## How To

### Connect the Cap

1. Turn the device off.
2. Plug in the LoRa cap with its antenna.
3. Turn the device on and open Messages.
4. Press **Esc** for Channels, and open **Region**. Choose where you are now: the rules for radios differ.

> [!WARNING]
> Never power the LoRa cap without its antenna: it can break.

### Talk in Private

![The form has a name and a password.](../../pictures/messages-add-channel.png)

1. Agree on a name and a password with the others, face to face. Four random words are a good password.
2. Press **Esc** for Channels, and open **Add a Channel**.
3. Type the name, press **Enter**, type the password, and press **Enter** again.
4. Compare the **code** in the list. When all of you have the same four digits, you are in the same channel.
5. Press **Enter** to open it. Its name stands in the title, in Chat and in Talk.

Everyone else can't read your texts or hear you. **Public** is open to anyone.

A device that isn't in your channel shows nothing at all, not even that a text came. The LoRa page of the stock launcher
uses another frequency and other settings, so it receives nothing from Messages, and Messages nothing from it.

### Send a Text

1. Type it in Chat.
2. Press **Enter**. The texts of the other person have `Peer` in front, and yours `You`.

### Talk

1. Install the voice program once. Type `sudo apt install codec2` in [Terminal](21-terminal.md).
2. Press **Tab** for Talk.
3. Hold **Space** and speak. The bars show how loud you are.
4. Release Space to listen. A turn lasts 6 seconds at most.

Only one person can talk at a time. While the other one talks, Talk says `Listening`. You hear it about half a second late,
also while you are in Chat or in another app.

## If It Doesn't Work

| What You See | What to Do |
| --- | --- |
| Messages asks for a region. | Choose where you are now. Nothing is sent before that. |
| Nobody answers in a private channel. | Compare the codes in Channels. If they differ, leave the channel and add it again. Compare the region too. |
| `Fail` beside a text | Nobody has received it. Go nearer, or compare the codes. |
| `Old` beside a text, or `Old Text: Is It a Copy?` | It was written more than 10 minutes ago. Someone may have recorded it and sent it again, or a clock is wrong. |
| `The radio doesn't answer.` | Turn the device off, push the cap on, and start again. |
| `This needs the LoRa cap.` | Connect the cap, as above. |
| `Voice needs codec2.` | Install it, as above. Texts work without it. |
| `Peer has the channel.` or `Channel Busy` | Someone else is sending. Wait a moment. |
| `Wait, 8 texts are going out.` | Wait until some have arrived. |
| You see `Wait`, a number of minutes and `for airtime.` | You have sent as long as the rules allow. Wait. |
| `2 Lost` | Two pieces of speech of 0.16 seconds each didn't arrive. Go nearer. |
| You see a message about GPIO22 or GPIO26. | You used NFC before. Restart the device. |

`/usr/lib/qubix/qubix-messages --check` in Terminal says what it finds.

## Good to Know

- **Public is open.** Any LoRa radio nearby can receive its texts and speech.
- **A private channel is encrypted.** Others only notice that something is sent, and how long it is. It is as safe as its password, and all
  members have the same one. To keep someone out, make a new channel.
- **All channels receive** while Messages runs. Speech plays only from the one that is open.
- **Nothing is kept:** Messages has the last 64 texts until you close it. Speech isn't recorded.
- **Airtime** is how long a device may send. North America and Australia have no limit. Europe allows 360 seconds an hour, about
  15 minutes of speech, and Talk shows what is left.
- **LoRa only:** Every title starts with `LoRa`. A device with the CC1101 cap uses other signals, called Sub-GHz, and can't hear you.
- **The same region:** Devices only hear each other when they have the same region.
- **Limits:** A text has up to 120 letters, or 40 Chinese characters. You can be in 8 private channels.
- **Hardware:** Messages needs a [cap](../../glossary.md#on-the-device), the LoRa cap.

## Not Yet

Messages doesn't show who in a channel wrote a text: everyone is `Peer`.

**Next:** [Listener](16-listener.md) · **Back:** [The Apps](README.md)
