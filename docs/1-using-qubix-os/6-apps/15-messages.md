# Messages

| Chat | Talk | Channels |
| --- | --- | --- |
| ![Chat shows three received texts and a draft reply.](../../pictures/messages.png) | ![You are talking with 4.0 s left, and bars show how loud it was.](../../pictures/messages-radio.png) | ![Channels lists Public, Friends, Family with a new text, Add a Channel, Your Name and Region.](../../pictures/messages-channels.png) |

Messages is for short texts and voice between devices, without a network or a phone. It uses the radio of the cap that you plug in:
[LoRa](../../glossary.md#radio-and-sound) or [Sub-GHz](../../glossary.md#radio-and-sound). Everyone can read **Public**, also with [the official chat app](#write-with-the-official-apps) of the
same cap. A **private channel** with a password is only for those who know it.

> [!NOTE]
> **Sending with a cap is new.** It hasn't been tried between two devices yet, and not with the official apps either.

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
2. Plug in the LoRa cap with its antenna, or the CC1101 cap for Sub-GHz.
3. Turn the device on and open Messages. The title says which radio it uses: `LoRa` or `Sub-GHz`.
4. Press **Esc** for Channels, and open **Region**. Choose where you are now: the rules for radios differ.
5. Look at **Your Name**: others see it in front of your texts, also in Public. It is your user name until you change it, up to 10 letters.
   To send without a name, clear it.

> [!WARNING]
> Never power the LoRa cap without its antenna: it can break.

| | LoRa Cap | CC1101 Cap |
| --- | --- | --- |
| Texts in Public, also with the Official App | Yes | Yes |
| Texts in Private Channels | Yes | Yes |
| Voice | In Private Channels | No |
| You See That a Text Has Arrived | In Private Channels | Yes |

The two can't hear each other, so everyone needs the same kind of cap.

### Write with the Official Apps

![Public shows a text from Ada, one from someone without a name, and yours, marked Sent.](../../pictures/messages-public.png)

Each cap has one official chat app, made by M5Stack. Public works with these two, and with no other app:

| Your Cap | Its Official App | Version | Package | Source Code |
| --- | --- | --- | --- | --- |
| LoRa | **LoRa** | 1.0.3 or Newer | `m5cardputerzero-cap-lora-1262` | [Cap-LoRa-1262](https://github.com/CardputerZero/Cap-LoRa-1262) |
| CC1101 | **SubG Chat** | 1.0.2 or Newer | `m5cardputerzero-cap-cc1101-subg-chat` | [Cap-CC1101-SubG-Chat](https://github.com/CardputerZero/Cap-CC1101-SubG-Chat) |

1. The other person looks up the version that they have. In a terminal on their device, `dpkg -l 'm5cardputerzero-cap-*'` lists it.
2. If it is older, they install a newer one from its makers: [LoRa](https://github.com/CardputerZero/Cap-LoRa-1262/releases) or [SubG Chat](https://github.com/CardputerZero/Cap-CC1101-SubG-Chat/releases).
   Version 1.0.1, which can come with the device, only uses 868.0 MHz, and North America doesn't allow that.
3. They set the app to your place, as in the table below.
4. You open **Public** and write.

| Your Region | In LoRa | In SubG Chat |
| --- | --- | --- |
| North America | Region `US` | 915.000 MHz |
| Europe | Region `EU_868` | 868.000 MHz |
| Australia | Region `ANZ` | 433.920 MHz |

[Where This Comes From](../../../apps/messages/README.md#where-this-comes-from) shows how we know what these apps send.

### Write and Talk in Private

![The form has a name and a password.](../../pictures/messages-add-channel.png)

1. Agree on a name and a password with the others, face to face. Four random words are a good password.
2. Press **Esc** for Channels, and open **Add a Channel**.
3. Type the name, press **Enter**, type the password, and press **Enter** again.
4. Compare the **code** in the list. When all of you have the same four digits, you are in the same channel.
5. Press **Enter** to open it. Its name stands in the title, in Chat and in Talk.

Everyone else can't read your texts or hear you. A device that isn't in your channel shows nothing at all, not even that a text came.
The official apps show nothing either.

### Send a Text

1. Type it in Chat.
2. Press **Enter**. In front of a text stands the name of its writer, or `Peer` without one. Yours have `You`.
3. Look at the mark at its end. `OK` means that someone has received it. `Sent` means that it went out, and that nobody can say who got it: in
   Public over LoRa there are no answers.

### Talk

1. Install the voice program once. Type `sudo apt install codec2` in [Terminal](21-terminal.md).
2. Open a private channel with the LoRa cap, and press **Tab** for Talk.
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
| `This needs a radio cap.` | Connect a cap, as above. |
| Someone with the official app doesn't get your texts. | Compare the version and the region with [the tables above](#write-with-the-official-apps). Go nearer: Public has to send with little power in North America and Australia. |
| `Private channels are paused.` | With the LoRa cap, Messages hears either Public or the private channels. Open a private one to hear those again. |
| `Voice needs a private channel.` | Public is too slow for voice. Open a private channel. |
| `Voice needs the LoRa cap.` | Sub-GHz is too slow for voice. Write a text. |
| `This text is too long here.` | Shorten it to the number that stands over the text field. |
| `Voice needs codec2.` | Install it, as above. Texts work without it. |
| A name with `has the channel.`, or `Channel Busy` | Someone else is sending. Wait a moment. |
| `Wait, 8 texts are going out.` | Wait until some have arrived. |
| You see `Wait`, a number of minutes and `for airtime.` | You have sent as long as the rules allow. Wait. |
| `2 Lost` | Two pieces of speech of 0.16 seconds each didn't arrive. Go nearer. |
| You see a message about GPIO22 or GPIO26. | You used NFC before. Restart the device. |

`/usr/lib/qubix/qubix-messages --check` in Terminal says what it finds.

## Good to Know

- **Public is open.** Any radio nearby can receive its texts. Anyone can also use any name.
- **A private channel is encrypted.** Others only notice that something is sent, and how long it is. It is as safe as its password, and all
  members have the same one. To keep someone out, make a new channel.
- **What it hears:** With the CC1101 cap, all channels receive while Messages runs. With the LoRa cap, all private channels receive while you use one of
  them, and only Public while you use Public. Speech plays only from the channel that is open.
- **Nothing is kept:** Messages has the last 64 texts until you close it. Speech isn't recorded.
- **Airtime** is how long a device may send. North America and Australia have no limit. In Europe it is 360 seconds an hour with the LoRa cap, about
  13 minutes of speech, and 36 seconds with the CC1101 cap, enough for about 200 short texts. Talk shows what is left.
- **Reach:** Public has to send with little power in North America and Australia. Over LoRa it sends slowly instead: a short text
  takes two seconds, and a long one five. Slow signals reach further.
- **The same region:** Devices only hear each other when they have the same region.
- **Limits:** A text has up to 120 letters in a private channel, or 40 Chinese characters. In Public it has 116 with LoRa, and 56 with Sub-GHz, less your
  name. The number over the text field shows it. You can be in 8 private channels.
- **Hardware:** Messages needs a [cap](../../glossary.md#on-the-device): the LoRa cap or the CC1101 cap. Without one you can only look at it.

## Not Yet

Messages can't hear Public and the private channels at the same time with the LoRa cap. It has no voice over Sub-GHz.

**Next:** [Listener](16-listener.md) · **Back:** [The Apps](README.md)
