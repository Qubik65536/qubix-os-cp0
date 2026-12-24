# Messages

| Chat | Talk | Channels |
| --- | --- | --- |
| ![Chat shows three received texts and a draft reply.](../../pictures/messages.png) | ![You are talking with 4.0 s left, and bars show how loud it was.](../../pictures/messages-radio.png) | ![Channels lists Public, Friends, Family with a new text, Add a Channel, Your Name and Region.](../../pictures/messages-channels.png) |

Messages is for short texts and voice between devices, without a network or a phone. It uses the radio of the cap that you plug in:
[LoRa](../../glossary.md#radio-and-sound) or [Sub-GHz](../../glossary.md#radio-and-sound). Everyone can read **Public**, also with [the official chat app](#write-with-the-official-apps) of the
same cap. A **private channel** with a password is only for those who know it. The title always says which one you are in: `Open` or `Private`.

> [!NOTE]
> **Sending with a cap is new.** Texts between Messages and an old version of the official apps don't arrive. [Update theirs first](#write-with-the-official-apps). With a new version it hasn't been tried over the air yet.

## Keys

| Key | What It Does |
| --- | --- |
| **Enter** | Send the text. In Channels, open the channel. |
| **Fn+F** · **Fn+X** | Go to older or newer texts. |
| **Ctrl+Space** | Switch between English and [Chinese](../4-typing.md#chinese). |
| **Tab** | Change between Chat and Talk. |
| **Space**, Held | Talk, in Talk. |
| **Backspace** | Leave a channel, in Channels. |
| **L** | Only listen, in Region. |
| **Esc** | Go from Talk to Chat, then to Channels, and from there leave Messages. |

## How To

### Connect the Cap

1. Check that Messages is made for the place where you are: the USA and Canada, the countries of the EU, or Australia. **Don't send anywhere else.**
2. Turn the device off.
3. Screw the right antenna on the cap, as in the table below, and plug the cap in.
4. Turn the device on and open Messages. The title says which radio it uses: `LoRa` or `Sub-GHz`.
5. Read [Before It Sends](#before-it-sends). Then press **Esc** for Channels, open **Region**, and select where you are now. Nothing has been sent up to here.
   - **Enter** lets Messages send there.
   - **L** only listens. You can read, and nothing goes out.

   After the device was off, Messages only listens and asks once more, because you may be somewhere else.
6. Look at **Your Name**: others see it in front of your texts, also in Public. It is your user name until you change it, up to 10 letters.
   To send without a name, clear it. In Public, `You Write as` over the text field shows it.

| Where You Are | LoRa Cap | CC1101 Cap |
| --- | --- | --- |
| The USA and Canada | Its Own Antenna | The One for 868 MHz, Which Is Also for 915 MHz |
| The EU and Australia | Its Own Antenna | The One for 433 MHz |

> [!WARNING]
> Never power the LoRa cap without its antenna: it can break. Use only an antenna that came with the cap. A better one can send more than the law allows.
> The CC1101 cap comes with three. If you don't know which one you have in your hand, don't send.

![Region starts with Not Chosen. North America and Australia have no app limit, and Europe has 360 s an hour.](../../pictures/messages-region.png)

`No App Limit` means that Messages doesn't stop you there because of the time that it sends. It still writes that time down, and it counts when you choose Europe within the hour. The other rules of the place still hold.

| | LoRa Cap | CC1101 Cap |
| --- | --- | --- |
| Texts in Public, also with the Official App | Yes | Yes |
| Texts in Private Channels | Yes | Yes |
| Voice | In Private Channels | No |
| You See That a Text Has Arrived | In Private Channels | Yes |

The two can't hear each other, so everyone needs the same kind of cap.

### Before It Sends

**After Enter in Region, Messages also sends by itself.** When a text comes in a private channel, it answers that the text has arrived. Over Sub-GHz it does so in Public too. Nobody has to press a key for that.

**Nobody has tested the LoRa cap near a person at the power that Messages uses.** That holds for private channels, and in Europe for Public too. Its makers had it tested with less: Messages uses about one and a half times that power in North America, three times in Australia, and twenty times in Europe. So as a precaution:

- Put the device on a table, and stay at least 20 cm away from the antenna with your head and body. This distance isn't tested either, and nobody knows a safe one for your hands.
- Don't touch the antenna, and don't carry the device on your body while it may send.

**In North America and Australia private channels over LoRa send with less power than in Europe,** because the rules there limit how strong each narrow part of a signal may be. In open air they reach about a quarter as far in North America, and 40 % as far in Australia, as the cap could with all its power. That is for chatting nearby. How much is allowed was estimated from a test of the cap, and nobody has measured Messages itself. [The details](../../../apps/messages/README.md#the-power-in-3-khz) say which measurement would allow more.

**What keeps a private channel private is its password, not the lower power.** Others can't read it, but they can notice that something is sent.

**If that isn't enough for you, choose L.** Then Messages shows texts and sends nothing, so their writers don't get an `OK` from you. **Enter** in Region changes it back, and **L** works again at any time.

### Write with the Official Apps

![Public shows a text from Ada, one from someone without a name, and yours, marked Sent.](../../pictures/messages-public.png)

Each cap has one official chat app, made by M5Stack. **It has to be new enough.** Version 1.0.1, which comes with many devices, only knows the frequency 868.0 MHz, which no place that Messages
is made for allows. LoRa 1.0.2 has 19 frequencies, and none of them fits. So the two can't hear each other: nothing arrives, in either direction, and neither app says why. Public is made to work with these versions. They were compared by their code, and not tried over the air yet:

| Your Cap | Its Official App | Compared Versions | Package | Source Code |
| --- | --- | --- | --- | --- |
| LoRa | **LoRa** | 1.0.3 and 1.0.5 | `m5cardputerzero-cap-lora-1262` | [Cap-LoRa-1262](https://github.com/CardputerZero/Cap-LoRa-1262) |
| CC1101 | **SubG Chat** | 1.0.2 and 1.0.3 | `m5cardputerzero-cap-cc1101-subg-chat` | [Cap-CC1101-SubG-Chat](https://github.com/CardputerZero/Cap-CC1101-SubG-Chat) |

1. The other person updates the app. In the stock launcher they open its settings and choose **Update apps**. The device needs a network for this. The makers also have the packages, for [LoRa](https://github.com/CardputerZero/Cap-LoRa-1262/releases) and for [SubG Chat](https://github.com/CardputerZero/Cap-CC1101-SubG-Chat/releases).
2. They look up the version. In a terminal on their device, `dpkg -l 'm5cardputerzero-cap-*'` lists it. With Qubix OS on it, `/usr/lib/qubix/qubix-messages --check` says whether it fits. It also says what to set there, once a region is chosen in Messages on that device.
3. Look at the table below. It has what they choose, and **in some places we advise that they only read.**
4. **For SubG Chat, they first set the app without a cap,** as [below](#set-subg-chat-without-the-cap).
5. Both of you turn your devices off, screw [the right antenna](#connect-the-cap) on your caps, and plug them in.
6. In LoRa, they choose the region of the table before they write. You choose the same place in **Region**.
7. You open **Public** and write. While it is empty, it shows what the other person needs, and whether they should only read. The setting shows as soon as you have confirmed your region, because it is different in each one.

![An empty Public in North America names the app LoRa 1.0.3 or newer and the region US, and says that they should only read.](../../pictures/messages-public-empty.png)

| Your Region | In LoRa | In SubG Chat |
| --- | --- | --- |
| North America | Region `US`, and They Only Read | 915.000 MHz and -10 dBm |
| Europe | Region `EU_868` | 433.920 MHz and 5 dBm |
| Australia | Region `ANZ`, and They Only Read | 433.920 MHz and 7 dBm |

#### Set SubG Chat without the Cap

SubG Chat listens as soon as it opens, with the frequency and the power of last time, and answers every text by itself. So it could send with the wrong settings before
anyone can change them. The app LoRa only sends what someone writes.

1. They turn their device off, take the cap off, and turn it on again.
2. They open SubG Chat and press **Enter** at the notice. Without a cap it can't send. It says that the radio has a problem, and that is right here.
3. They choose the frequency and the power of the table, and save them. If the app doesn't ask, **S** in Info opens the settings.
4. In a terminal on their device they check what was saved:

```sh
cat ~/.config/M5CardputerZero-Cap-CC1101-SubG-Chat/radio
```

The second line is the frequency and the third one the power: `915000` and `-10` in North America, `433920` and `5` in Europe, or `433920` and `7` in Australia. **If anything else stands there, they don't
plug the cap in.** We read these steps in the source code of the app, and haven't tried them yet.

#### Why They Only Read in Some Places

The radios hear each other in both directions, so your Messages shows it when they write. But Messages lowers its power where the rules ask for it, and the app LoRa sends with 22 dBm in all three regions. As we read the rules, that is
far too strong for its narrow signal in North America, and may be in Australia. Nobody has measured it, and its makers may know more. Whoever sends has to decide.
With the CC1101 cap both can write everywhere, as SubG Chat lets them choose the power.

**In Europe the time counts too:** each device may send for 6 minutes in an hour. Messages and the app LoRa from 1.0.3 on count it by themselves. We found nothing in SubG Chat that does, and it also sends its answers. So
write only now and then there.

[Where This Comes From](../../../apps/messages/README.md#where-this-comes-from) shows how we know what these apps send.

### Write and Talk in Private

![The form has a name and a password.](../../pictures/messages-add-channel.png)

1. Agree on a name and a password with the others, face to face. Four random words are a good password.
2. Press **Esc** for Channels, and open **Add a Channel**.
3. Type the name, press **Enter**, type the password, and press **Enter** again.
4. Compare the **code** in the list. When all of you have the same four digits, you are in the same channel.
5. Press **Enter** to open it. The title says `Private`, and the name of the channel stands in front of your text.

No private channel can be called Public. One that you made before that rule shows as `Public (Private)`.

Everyone else can't read your texts or hear you. A device that isn't in your channel shows nothing at all, not even that a text came.
The official apps show nothing either.

### Send a Text

1. Type it in Chat.
2. Press **Enter**. In front of a text stands the name of its writer, or `Peer` without one. Yours have `You`.
3. Look at the mark at its end:

| Mark | What It Means |
| --- | --- |
| `Wait` | It waits until the channel is free. |
| `Sending` | It is going out now. |
| `Sent` | The radio has sent it. In Public over LoRa it stays like this, because nobody answers there. |
| `OK` | Someone has received it. |
| `No Reply` | It went out up to four times, and nobody answered. Someone may have received it all the same. |
| `Cut Off` | You changed the region while it went out, or the radio stopped. Someone may have received it, so ask before you write it again. |
| `Fail` | It wasn't sent. |

Each channel keeps its own draft. What you wrote for one never moves to another one. Drafts are gone when you close Messages.

### Talk

1. Install the voice program once. Type `sudo apt install codec2` in [Terminal](21-terminal.md).
2. Open a private channel with the LoRa cap, and press **Tab** for Talk.
3. Hold **Space** and speak. The bars show how loud you are.
4. Release Space to listen. A turn lasts 6 seconds at most.

Only one person can talk at a time. While the other one talks, Talk says `Listening`. You hear it about half a second late,
also while you are in Chat or in another app.

**Volume:** Messages brings every voice to about the same loudness, so a quiet speaker is easy to follow too. Change it with the volume keys. On headphones, over Bluetooth and on a USB sound card it is much quieter than on the
device's own speaker, to protect your ears. That also holds when you connect them in the middle of a turn, and a part of a word can be missing then. Over Bluetooth it usually takes about a second, and nobody has measured it with real headphones yet. **So keep them away from your ears until it is quiet.**

## If It Doesn't Work

| What You See | What to Do |
| --- | --- |
| Messages asks for a region. | Choose where you are now. Nothing is sent before that. |
| `Messages only listens now.` | You pressed **L** in Region. It shows texts and sends nothing. |
| `Only Listens: Region Unsaved` | The same, but your settings can't be saved. It also only listens when you open it again. Free some space on the device. |
| `Not Saved: Press L Next Time` | It only listens now, but your settings can't be changed at all. **When you open Messages again, it may answer by itself.** Press **L** again then, or restart the device. |
| `Stay away from the antenna.` | You have just let the LoRa cap send. See [Before It Sends](#before-it-sends). |
| `Not Saved: Avoid the Antenna` | The same, and your region can't be saved. It counts until you close Messages, which then asks again. Free some space on the device. |
| `Region Unsaved: Asks Again` | Your region can't be saved. It counts until you close Messages, which then asks again. Free some space on the device. |
| `Unsaved: Old Region Returns` | Your new region counts now, but your settings can't be changed at all. You had confirmed the old one since the device started. **So when you open Messages again, it sends in the region that you had before.** Choose the right one again then, or restart the device before you open it. With the LoRa cap, also stay away from the antenna. |
| `Choose Your Region to Send` | You haven't said where you are yet. Press **Enter** and choose. Until then Messages only listens, as if you were in North America. In Europe and Australia you may therefore hear nobody. |
| `Confirm Your Region to Send` | The device was off since you chose the region, or you chose to only listen. Press **Enter**. If you are still there, press **Enter** again. Until then Messages only listens. It shows texts but answers nobody, so their writers don't get an `OK` from you. |
| Nobody answers in a private channel. | Compare the codes in Channels. If they differ, leave the channel and add it again. Compare the region too. |
| `No Reply` beside a text | Nobody has answered. Go nearer, or compare the codes. |
| `Fail` beside a text | It wasn't sent. The line above the text field says why for a moment. Write it again. |
| `Radio Stopped: Press Enter`, or `Press Space` | The radio didn't do what it was told. Messages sends nothing until it works again. Press the key to set it up again. Your draft stays. |
| `The radio still fails.` | Turn the device off, push the cap on, and start again. |
| `Another app uses the cap.` | Only one app can use the radio at a time. Quit the other one in the [App Switcher](../3-home-screen.md#switch-between-apps), such as Listener or NFC, and open Messages again. |
| `Region Changed: Not Sent` | The text waited while you chose another region. Write it again. |
| `Airtime can't be saved.` | Messages can't write down how long it has sent, so it sends nothing. Free some space on the device. |
| `Old` beside a text, or `Old Text: Is It a Copy?` | It was written more than 10 minutes ago. Someone may have recorded it and sent it again, or a clock is wrong. |
| `The radio doesn't answer.` | Turn the device off, push the cap on, and start again. If you pressed **L**, Messages only listens all the same. |
| `This needs a radio cap.` | Connect a cap, as above. |
| You see a message about `QUBIX_MESSAGES_RADIO`. | A file such as `.profile` sets this variable to a word that Messages doesn't know. Remove the line, or write `lora` or `sub-ghz`. |
| Someone with the official app doesn't get your texts, or you don't get theirs. | Their app is probably too old. [Update it](#write-with-the-official-apps), and compare the region with the table there. Go nearer: Public has to send with little power in North America and Australia. |
| `Private channels are paused.`, or `Public is paused.` | Here Messages hears [either Public or the private channels](#good-to-know). From now on it hears the kind that you have open. |
| `Public waits for your text.`, or `Private waits for your text.` | A text of yours is still going out in the other kind of channel. Until it is done, Messages hears that kind. |
| `Voice needs a private channel.` | Public is too slow for voice. Open a private channel. |
| `Voice needs the LoRa cap.` | Sub-GHz is too slow for voice. Write a text. |
| `This text is too long here.` | Shorten it to the number that stands over the text field. |
| `Voice needs codec2.` | Install it, as above. Texts work without it. |
| A name with `has the channel.`, or `Channel Busy` | Someone else is sending. Wait a moment. |
| `Wait, 8 texts are going out.` | Wait until some have arrived. |
| You see `Wait`, a number of minutes and `for airtime.` | You have sent as long as the rules allow. Wait. Closing Messages doesn't make it shorter. |
| `2 Lost` | Two pieces of speech of 0.16 seconds each didn't arrive. Go nearer. |
| You see a message about GPIO22 or GPIO26. | You used NFC before. Restart the device. |

`/usr/lib/qubix/qubix-messages --check` in Terminal says what it finds.

## Good to Know

- **Public is open.** Any radio nearby can receive its texts. Anyone can also use any name.
- **A private channel is encrypted.** Others only notice that something is sent, and how long it is. It is as safe as its password, and all
  members have the same one. When you leave a channel, only your device forgets it: the others go on, and whoever knows the password still can read it.
  To keep someone out, make a new channel.
- **What it hears:** With the LoRa cap Messages hears either Public or all of your private channels: the kind that
  you have open. When you change while a text of yours is still going out, it finishes that text first, and a notice says so. Texts of the other kind are lost, and nobody tells you. With the CC1101 cap it hears all channels at once. Speech
  plays only from the channel that is open.
- **What stays on the device:** Your region, your name, the names and keys of your channels, and how long the radio has sent. Only you and an
  administrator can read the file with the keys. Passwords, texts, drafts and speech aren't saved: Messages has the last 64 texts until you close it.
- **Airtime** is how long a device may send. In Europe it is 360 seconds an hour. With the LoRa cap that is about 13 minutes of speech, and with the
  CC1101 cap about 2,000 short texts. Talk shows what is left. It counts on when you close Messages and open it again.
- **The power is calculated, not measured.** It holds for the antenna that comes with the cap. A laboratory tested the LoRa cap, but with other frequencies and much less power than private channels use.
  For the CC1101 cap its maker lists no certificate. [Before It Sends](#before-it-sends) says what that means for you.
- **Reach:** Public has to send with little power in North America and Australia. Over LoRa it sends slowly instead: a short text
  takes two seconds, and a long one five. Slow signals reach further.
- **The same region:** Devices only hear each other when they have the same region.
- **Limits:** A text has up to 120 letters in a private channel, or 40 Chinese characters. In Public it has 116 with LoRa, whatever your name is. With Sub-GHz it has 56 without a name, and a
  name takes its letters and one more: as Maker you have 50. Letters with an accent, Chinese and emoji count as two to four. The number over the text field shows it. You can be in 8 private channels.
- **Hardware:** Messages needs a [cap](../../glossary.md#on-the-device): the LoRa cap or the CC1101 cap. Without one you can only look at it.

## Not Yet

Messages can't hear Public and the private channels at the same time with the LoRa cap, or in Europe. It has no voice over Sub-GHz.

**Next:** [Listener](16-listener.md) · **Back:** [The Apps](README.md)
