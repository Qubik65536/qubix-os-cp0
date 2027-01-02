# Messages

| Chat | Talk | Channels |
| --- | --- | --- |
| ![Chat shows three received texts and a draft reply.](../../pictures/messages.png) | ![You are talking with 28 s left, and bars show how loud it was.](../../pictures/messages-radio.png) | ![Channels lists Public, Friends, Family with a new text, Add a Channel, Your Name and Region.](../../pictures/messages-channels.png) |

Messages is for short texts and voice between devices, without a network or a phone. It uses the radio of the cap that you plug in:
[LoRa](../../glossary.md#radio-and-sound) or [Sub-GHz](../../glossary.md#radio-and-sound). Everyone can read **Public**, also with [the official chat app](#write-with-the-official-apps) of the
same cap. A **private channel** with a password is only for those who know it. The title always says which one you are in: `Open` or `Private`.

> [!NOTE]
> **Sending with a cap is new.** Texts in Public arrived between Messages and new versions of the official apps on Dec 24, 2026, with both caps. With an old version nothing arrives, so [update theirs first](#write-with-the-official-apps). Private channels and voice haven't been tried between two devices yet.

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

Messages needs one of two caps, and finds out itself which one is on:

- the **LoRa Cap**, `Cap-LoRa-1262`, for LoRa, or
- the **CC1101 Cap**, `Cap-CC1101`, for Sub-GHz.

1. Check that Messages is made for the place where you are: the USA and Canada, the countries of the EU, Australia, or New Zealand. **Don't send anywhere else.**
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
| The EU, Australia and New Zealand | Its Own Antenna | The One for 433 MHz |

> [!WARNING]
> Never power the LoRa cap without its antenna: it can break. Use only an antenna that came with the cap. A better one can send more than the law allows.
> The CC1101 cap comes with three. If you don't know which one you have in your hand, don't send.

![Region starts with Not Chosen. North America and Australia have no app limit, and Europe has 360 s an hour.](../../pictures/messages-region.png)

The list goes on below: New Zealand, and `N. America, Amateur` for people [with an amateur radio licence](#with-an-amateur-radio-licence).

`No App Limit` means that Messages doesn't stop you there because of the time that it sends. It still writes that time down, and it counts when you choose Europe within the hour. The other rules of the place still hold.

| | LoRa Cap | CC1101 Cap |
| --- | --- | --- |
| Texts in Public, also with the Official App | Yes | Yes |
| Texts in Private Channels | Yes | Yes |
| Voice | In Every Channel | In Every Channel |
| You See That a Text Has Arrived | In Private Channels | Yes |

The two can't hear each other, so everyone needs the same kind of cap.

### Before It Sends

**After Enter in Region, Messages also sends by itself.** When a text comes in a private channel, it answers that the text has arrived. Over Sub-GHz it does so in Public too. Nobody has to press a key for that.

**Nobody has tested the LoRa cap near a person with what Messages sends.** Its makers had one signal tested, with 8 mW. This is how strong Messages is against that. Talk always sends like a private channel, so the power can change when you go from a text in Public to Talk:

| Where You Are | Texts in Public | Private Channels, and Talk in Every Channel |
| --- | --- | --- |
| North America | A Fiftieth | One and a Half Times |
| North America, with an Amateur Radio Licence | Twenty Times | One and a Half Times |
| Europe and New Zealand | Twenty Times | Twenty Times |
| Australia | Two Thirds | Three Times |

The CC1101 cap sends with less than 9 mW everywhere, and nobody has tested it near a person either. Less than the test isn't a proof that it is safe either: the signal and the frequency are others. So as a precaution:

- Put the device on a table, and stay at least 20 cm away from the antenna with your head and body. This distance isn't tested either, and nobody knows a safe one for your hands.
- Don't touch the antenna, and don't carry the device on your body while it may send.

**Whether you may send with this cap where you are is for you to check.** Messages keeps to the numbers of the rules by a calculation. That is no approval of the cap, and [its certificates](../../../apps/messages/README.md#what-the-certificates-cover) are for other signals.

**In North America and Australia private channels over LoRa send with less power than in Europe and New Zealand.** The rules there limit how strong each narrow part of a signal may be. In North America they also limit what a sender lets out on other frequencies by accident, and there the cap itself is the limit. In open air they reach about a quarter as far in North America, and 40 % as far in Australia, as the cap could with all its power. That is for chatting nearby. How much is allowed was estimated from a test of the cap, and nobody has measured Messages itself. [The details](../../../apps/messages/README.md#the-power-in-3-khz) say which measurement would allow more.

**What keeps a private channel private is its password, not the lower power.** Others can't read it, but they can notice that something is sent.

**If that isn't enough for you, choose L.** Then Messages shows texts and sends nothing, so their writers don't get an `OK` from you. **Enter** in Region changes it back, and **L** works again at any time.

### Choose Where You Talk and Listen

![Audio has Output and Input. System Default is chosen and uses the headphones.](../../pictures/messages-audio.png)

Messages uses the output and the microphone that you [chose in Settings](../5-settings.md#choose-the-output-and-the-microphone). It can also have its own:

1. Press **Esc** for Channels, and open **Audio**, the last row.
2. Change between **Output** and **Input** with **Z** and **C**.
3. Select one and press **Enter**. `System Default` goes back to what Settings has.

It counts for the next turn. Earphones without a microphone only change where you listen: you talk into the device as before.

### Write with the Official Apps

![Public shows a text from Ada, one from someone without a name, and yours, marked Sent.](../../pictures/messages-public.png)

Each cap has one official chat app, made by M5Stack. **It has to be new enough.** Version 1.0.1, which comes with many devices, only knows the frequency 868.0 MHz, which no place that Messages
is made for allows. LoRa 1.0.2 has 19 frequencies, and none of them fits. So the two can't hear each other: nothing arrives, in either direction, and neither app says why. Public works with these versions:

| Your Cap | Its Official App | Compared Versions | Package | Source Code |
| --- | --- | --- | --- | --- |
| LoRa | **LoRa** | 1.0.3 and 1.0.5 | `m5cardputerzero-cap-lora-1262` | [Cap-LoRa-1262](https://github.com/CardputerZero/Cap-LoRa-1262) |
| CC1101 | **SubG Chat** | 1.0.2 and 1.0.3 | `m5cardputerzero-cap-cc1101-subg-chat` | [Cap-CC1101-SubG-Chat](https://github.com/CardputerZero/Cap-CC1101-SubG-Chat) |

1. The other person updates the app. In the stock launcher they open its settings and choose **Update apps**. The device needs a network for this. The makers also have the packages, for [LoRa](https://github.com/CardputerZero/Cap-LoRa-1262/releases) and for [SubG Chat](https://github.com/CardputerZero/Cap-CC1101-SubG-Chat/releases).
2. They look up the version. In a terminal on their device, `dpkg -l 'm5cardputerzero-cap-*'` lists it. With Qubix OS on it, `/usr/lib/qubix/qubix-messages --check` says whether it fits. It also says what to set there, once a region is chosen in Messages on that device.
3. Look at the table below. It has what they choose, and **in two places we advise that they only read.** [Below](#why-they-only-read-in-two-places) you find why, and what you can do about it.
4. **For SubG Chat, they first set the app without a cap,** as [below](#set-subg-chat-without-the-cap).
5. Both of you turn your devices off, screw [the right antenna](#connect-the-cap) on your caps, and plug them in.
6. In LoRa, they choose the region of the table before they write. You choose the same place in **Region**.
7. You open **Public** and write. While it is empty, it shows what the other person needs, and whether they should only read. The setting shows as soon as you have confirmed your region, because it is different in each one.
8. When they use SubG Chat, write only with the letters, digits and marks of an English keyboard. It shows a dot for each byte of anything else, so nobody can read Chinese or `é` there, although you see `OK`.

![An empty Public in North America names the app LoRa 1.0.3 or newer and the region US, and says to only read with it, as its 22 dBm need a licence.](../../pictures/messages-public-empty.png)

| Your Region | In LoRa | In SubG Chat |
| --- | --- | --- |
| North America | Region `US`, and They Only Read | 915.000 MHz and -10 dBm |
| N. America, Amateur | Region `US`, and Their Name Is Their Call Sign | 915.000 MHz and -10 dBm |
| Europe | Region `EU_868` | 433.920 MHz and 5 dBm |
| Australia | Region `ANZ`, and They Only Read | 433.920 MHz and 7 dBm |
| New Zealand | Region `ANZ` | 433.920 MHz and 7 dBm |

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

The second line is the frequency and the third one the power: `915000` and `-10` in North America, `433920` and `5` in Europe, or `433920` and `7` in Australia and New Zealand. **If anything else stands there, they don't
plug the cap in.** We read these steps in the source code of the app, and haven't tried them yet.

#### Why They Only Read in Two Places

It isn't the radio: both apps hear each other everywhere, and when they write, your Messages shows it. **It is the power of the app LoRa.** It always sends with 22 dBm, which is 158 mW, and has no setting for less.

The signal of Public is narrow, so all of that power is in one small part of the band. Each place has its own rule for that:

| Where | What the Rule Says | What Messages Does | The App LoRa |
| --- | --- | --- | --- |
| The USA and Canada | A strong signal has to be wide, at least 500 kHz. A narrower one may only be very weak. | It sends Public with -8 dBm. | It is about a thousand times too strong, unless its user has an amateur radio licence. |
| Australia | No narrow part may be stronger than 25 mW. | It sends Public with 7 dBm. | It is about 15 dB, or thirty times, too strong by our estimate. |
| The EU | 500 mW may be sent in this part of the band, for 6 minutes an hour. | It sends with 22 dBm. | Its power fits. |
| New Zealand | 1 W may be sent. | It sends with 22 dBm. | Its power fits. |

The table compares only the power inside the band. New Zealand also limits what a sender lets out beside the band, and nobody has measured that for the cap. Nobody has measured the app LoRa for us either, and its makers may know more. Whoever sends has to decide.

**What you can do** in the USA, Canada and Australia:

- **Use Messages on both devices.** Both of you can write then, in Public and in private.
- **Use the CC1101 cap.** SubG Chat lets its user choose the power, so both can write everywhere.
- **Get a licence,** in the USA or Canada. The next part says what changes then.

**In Europe the time counts too:** a device may send for 6 minutes in any 60, with everything on it together. The LoRa cap and the CC1101 cap use different bands there, and each band has its own 6 minutes. **No app knows what another one has sent:**

- Messages and Tank Battle count together, for one user of the device.
- The app LoRa counts from version 1.0.3 on, but only for itself, and from zero whenever it opens.
- We found nothing in SubG Chat that counts, and it also sends its answers.

So after 5 minutes in the app LoRa, Messages would still let you send for 6. **When you change to another app or another user with the same cap, add up what both have sent,** also their answers. If you don't know it, send nothing for 61 minutes, also no answers. **L** in Region holds them back.

[Where This Comes From](../../../apps/messages/README.md#where-this-comes-from) shows how we know what these apps send.

### With an Amateur Radio Licence

An amateur radio licence of the USA or Canada allows much more power, for anyone who has passed its exam. Messages has a region for that: `N. America, Amateur`. **Choose it only when you have the licence.** Messages can't check it.

**Check first whether Messages gives your call sign in a way that the rules accept.** It writes your name in plain letters in front of each text in Public, and does nothing else. Nobody has established that this is enough. If you aren't sure, stay in the region North America.

| | The USA | Canada |
| --- | --- | --- |
| When | At the End of a Contact, and at Least Every 10 Minutes during It | At the Beginning, at the End, and at Least Every 30 Minutes |
| How | In Morse code, in English speech, or, when the contact is in data or images, in one of the forms that the rules describe for these. | In English or French. |
| Where It Stands | [97.119](https://www.law.cornell.edu/cfr/text/47/97.119) (b), and [97.309](https://www.law.cornell.edu/cfr/text/47/97.309) for the Codes of Data | [RBR-4](https://ised-isde.canada.ca/site/spectrum-management-telecommunications/en/licences-and-certificates/regulations-reference-rbr/rbr-4-standards-operation-radio-stations-amateur-radio-service), Section 9 |

Neither rule mentions packets of LoRa. If you write to someone in another country, check that too: the USA limits such contacts for some kinds of signal, such as spread spectrum ([97.311](https://www.law.cornell.edu/cfr/text/47/97.311)).

When you have checked all that:

- **Public over LoRa** sends with 22 dBm instead of -8 dBm. In open air that reaches up to thirty times as far, and the official app fits too.
- **Write only to other amateurs in Public.** They need a licence even when they answer with little power. Someone who writes to you with the app LoRa needs one too, also while you only listen. In the region North America two people without a licence can write to each other: that is another rule, with very little power.
- **Your name has to start with your call sign,** such as `W1ABC` or `W1ABC Ada`. It goes out with each text, also with one that waits while you change your name. Without one Messages says `Your name needs a call sign.` It only looks whether the name has the form of a call sign. That gives nobody a licence, and doesn't check whose it is.
- **Messages doesn't remind you** when your call sign is due. It only goes out with a text.
- **Use no more power than the contact needs.** That is a rule in the USA. Messages and the app LoRa have only 22 dBm here, so where less is enough, choose the region North America. Then Public sends with -8 dBm, and both of you use Messages.
- **Private channels, voice and Sub-GHz stay as in North America.** Amateurs may not hide what they say, and private channels are encrypted. So they keep to the rules for everyone.
- Amateurs have to accept others on this band, and may not disturb its first users. Around White Sands in New Mexico and Texas they may not use it.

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
2. Open a channel, and press **Tab** for Talk.
3. In Public, and in every channel with the CC1101 cap, **the others open Talk too.** `Both Open Talk` reminds you.
4. Hold **Space**, wait a moment and speak. The bars show how loud you are. Nothing from before you press Space is sent. To be sure of that, Messages also leaves out about the first tenth of a second after it.
5. Release Space to listen. A turn lasts 30 seconds at most.

| Channel | LoRa Cap | CC1101 Cap |
| --- | --- | --- |
| Public | Everyone nearby with Messages hears you, when they have Talk open in Public. | The Same |
| Private | Members hear you, also while they are in Chat. | Members hear you when they have Talk open. |

**Texts pause in Talk** where the others have to open it too. Speech is too fast for the settings of texts, so the radio changes to others while Talk is open. Go back to Chat for texts.

The official apps have no voice, so they hear nothing. **Speech in Public isn't private.** Everyone with Messages can listen.

Only one person can talk at a time. While the other one talks, Talk says `Listening`, and how strongly you receive them. You hear it about half a second late,
also while you are in another app.

**Volume:** Messages brings every voice to about the same loudness, so a quiet speaker is easy to follow too. Change it with the volume keys. On headphones, over Bluetooth and on a USB sound card it is much quieter than on the
device's own speaker, to protect your ears. That also holds when you connect them in the middle of a turn, and a part of a word can be missing then. Over Bluetooth it usually takes about a second, and nobody has measured it with real headphones yet. **So keep them away from your ears until it is quiet.**

### See How Well You Receive Someone

Beside a text that you receive stands its strength, such as `-97 dBm`. Nearer to zero is stronger. In Talk it stands there while someone speaks.

| Strength | What It Means |
| --- | --- |
| Above -80 dBm | It is strong. |
| -80 to -100 dBm | It is fine for texts, and for speech too. |
| Below -100 dBm | Speech can have gaps. Over LoRa, texts in Public still arrive down to about -135 dBm. |

These are rough values from the datasheets of the radios.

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
| `Choose Your Region to Send` | You haven't said where you are yet. Press **Enter** and choose. Until then Messages only listens, as if you were in North America. Elsewhere you may therefore hear nobody. |
| `Confirm Your Region to Send` | The device was off since you chose the region, you chose to only listen, or your saved settings don't say clearly which region you confirmed. After an update it can ask once more. Press **Enter**. If you are still there, press **Enter** again. Until then Messages only listens. It shows texts but answers nobody, so their writers don't get an `OK` from you. |
| Nobody answers in a private channel. | Compare the codes in Channels. If they differ, leave the channel and add it again. Compare the region too. |
| `No Reply` beside a text | Nobody has answered. Go nearer, or compare the codes. |
| `Fail` beside a text | It wasn't sent. The line above the text field says why for a moment. Write it again. |
| `Radio Stopped: Press Enter`, or `Press Space` | The radio didn't do what it was told, or hasn't answered for a second. Messages sends nothing until it works again. Press the key to set it up again. Your draft stays. |
| `The radio still fails.` | Turn the device off, push the cap on, and start again. |
| `There is no radio.` | No cap answers. Turn the device off, put on the LoRa Cap (`Cap-LoRa-1262`) or the CC1101 Cap (`Cap-CC1101`), and start again. If a cap is on, push it on firmly. When the screen names only one cap, a file such as `.profile` sets `QUBIX_MESSAGES_RADIO`, and Messages uses no other. Remove the line to use either cap. If the screen names `/dev/spidev0.1`, do what it says there instead. |
| `This is the CC1101 Cap.` | A file such as `.profile` sets `QUBIX_MESSAGES_RADIO` to `lora`. Remove the line, or turn the device off and put on the LoRa Cap (`Cap-LoRa-1262`). |
| `This is the LoRa Cap.` | The same, but the line says `sub-ghz`. Remove it, or turn the device off and put on the CC1101 Cap (`Cap-CC1101`). |
| `The antenna is off.` | The LoRa Cap didn't turn its antenna on, so Messages sends nothing. Turn the device off, push the cap on firmly, and start again. If the screen names `/dev/i2c-1` instead, do what it says there. |
| `The cap has no power.` | Turn the device off, push the cap on, and start again. |
| `You may not use the radio.` | Your user may not open the file that the screen names. `ls -l` with its name says for which group it is. Type `sudo usermod -aG`, that group and your user name in Terminal, and restart. |
| `The cap is busy.`, and `Another app uses the cap.` | Only one app can use the radio at a time. Quit the other one in the [App Switcher](../3-home-screen.md#switch-between-apps), such as Listener or NFC, and open Messages again. |
| `Your settings can't be read.`, or `Can't Read Settings: Unsaved` | Messages opened without your channels, your name and your region. They are still in their file, and nothing is saved over them. What you change now is gone when you close Messages. Open it again. If it still says so, type `sudo chown $USER ~/.config/qubix/messages.conf` in Terminal: the file may belong to another user of the device. |
| `Your last word wasn't sent.` | You left the channel, changed the region or closed Talk while the end of your turn was still waiting. It only goes to those whom you spoke to, so Messages threw it away. Go back and say it again. |
| `Region Changed: Not Sent` | The text waited while you chose another region. Write it again. |
| `Airtime can't be saved.` | Messages can't write down how long it has sent, so it sends nothing. Free some space on the device. |
| `Old` beside a text, or `Old Text: Is It a Copy?` | It was written more than 10 minutes ago. Someone may have recorded it and sent it again, or a clock is wrong. |
| `The radio doesn't answer.` | Turn the device off, push the cap on, and start again. If you pressed **L**, Messages only listens all the same. |
| `This needs a radio cap.` | Connect a cap, as above. |
| You see a message about `QUBIX_LORA_REGION`. | A file such as `.profile` sets this variable to a word that Messages doesn't know. Remove the line, or write one of the words that `/usr/lib/qubix/qubix-messages --check` lists. |
| You see a message about `QUBIX_MESSAGES_RADIO`. | A file such as `.profile` sets this variable to a word that Messages doesn't know. Remove the line, or write `lora` or `sub-ghz`. |
| Someone with the official app doesn't get your texts, or you don't get theirs. | Their app is probably too old. [Update it](#write-with-the-official-apps), and compare the region with the table there. Go nearer: Public has to send with little power in North America. |
| `Private channels are paused.`, or `Public texts are paused.` | Here Messages hears [either Public or the private channels](#good-to-know). From now on it hears the kind that you have open. |
| `Texts are paused in Talk.` | With the CC1101 cap, Messages hears either speech or texts. Go back to Chat for texts. |
| `Public waits for your text.`, `Private waits for your text.`, or `Talk waits for your text.` | A text of yours is still going out. Until it is done, the radio can't change. |
| Nobody hears you in Talk. | In Public, and with the CC1101 cap, they have to open Talk too, in the same channel. |
| `Your name needs a call sign.` | You chose `N. America, Amateur`. Put your call sign first in **Your Name**. Without a licence, choose North America in **Region**. |
| `This text is too long here.` | Shorten it to the number that stands over the text field. |
| `Voice needs codec2.` | Install it, as above. Texts work without it. |
| A name with `has the channel.`, or `Channel Busy` | Someone else is sending. Wait a moment. |
| `Wait, 8 texts are going out.` | Wait until some have arrived. |
| You see `Wait`, a number of minutes and `for airtime.` | You have sent as long as the rules allow. Wait. Closing Messages doesn't make it shorter. |
| `2 Lost` | Two pieces of speech of 0.16 seconds each didn't arrive. Go nearer. |
| `The cap is busy.`, and a message about GPIO22 or GPIO26 | You used NFC before. Restart the device. |

`/usr/lib/qubix/qubix-messages --check` in Terminal says what it finds.

## Good to Know

- **Public is open.** Any radio nearby can receive its texts. Anyone can also use any name.
- **A private channel is encrypted.** Others only notice that something is sent, and how long it is. It is as safe as its password, and all
  members have the same one. When you leave a channel, only your device forgets it: the others go on, and whoever knows the password still can read it.
  To keep someone out, make a new channel.
- **What it hears:** With the LoRa cap Messages hears either Public or all of your private channels: the kind that
  you have open. When you change while a text of yours is still going out, it finishes that text first, and a notice says so. Texts of the other kind are lost, and nobody tells you. With the CC1101 cap it hears the texts of all channels at once, but none while Talk is open. Speech
  plays only from the channel that is open, and stops at once when you open another one.
- **What stays on the device:** Your region, your name, the names and keys of your channels, and how long the radio has sent. Only you and an
  administrator can read the file with the keys. Passwords, texts, drafts and speech aren't saved: Messages has the last 64 texts until you close it.
- **Airtime** is how long a device may send. In Europe it is 360 seconds an hour. With the LoRa cap that is about 13 minutes of speech. With the
  CC1101 cap it is about 43 minutes of speech, or 2,000 short texts. Talk shows what is left. It counts on when you close Messages and open it again. It doesn't know [what other apps have sent](#why-they-only-read-in-two-places).
- **The power is calculated, not measured.** It holds for the antenna that comes with the cap. A laboratory tested the LoRa cap, but with other frequencies and much less power than private channels use.
  For the CC1101 cap its maker lists no certificate. [Before It Sends](#before-it-sends) says what that means for you.
- **Reach:** Public has to send with little power in North America. Over LoRa it sends slowly instead: a short text
  takes two seconds, and a long one five. Slow signals reach further, so texts in Public reach further than speech. Over Sub-GHz speech is sixteen times as fast as texts or more, and reaches less far too.
- **The same region:** Devices only hear each other when they have the same region.
- **Limits:** A text has up to 120 letters in a private channel, or 40 Chinese characters. In Public it has 116 with LoRa, whatever your name is. With Sub-GHz it has 56 without a name, and a
  name takes its letters and one more: as Maker you have 50. Letters with an accent, Chinese and emoji count as two to four. The number over the text field shows it. You can be in 8 private channels.
- **Hardware:** Messages needs a [cap](../../glossary.md#on-the-device): the LoRa Cap (`Cap-LoRa-1262`) or the CC1101 Cap (`Cap-CC1101`). Without one you can only look at it.

## Not Yet

Messages can't hear Public and the private channels at the same time with the LoRa cap. In a reply from the official app you see the text, but not which text it answers.

**Next:** [Listener](16-listener.md) · **Back:** [The Apps](README.md)
