# Messages

Messages sends short texts and voice between devices, over the LoRa cap or the CC1101 cap. The public channel works with the official chat apps, and
private ones have a password. [Source](../../../apps/messages) · [How to Use It](../../1-using-qubix-os/6-apps/15-messages.md)

| Chat | Talk | A Text Arrives in Talk |
| --- | --- | --- |
| ![Chat shows three received texts and a draft reply.](../../pictures/messages.png) | ![The user is talking with 28 s left, and ten bars show how loud it was.](../../pictures/messages-radio.png) | ![A new text from the peer stands below the radio status, with the time left.](../../pictures/messages-incoming.png) |

| Public over LoRa | Public over Sub-GHz | Your Name |
| --- | --- | --- |
| ![A text from Ada, one from a peer without a name, and one of the user, marked Sent.](../../pictures/messages-public.png) | ![The same over Sub-GHz, where the text of the user is marked OK, in North America.](../../pictures/messages-sub-ghz.png) | ![A field with the name Grace, and what others see.](../../pictures/messages-name.png) |

| Channels | Add a Channel | Region |
| --- | --- | --- |
| ![Channels lists Public, Friends with a code, Family with a new text, Add a Channel, Your Name and Region.](../../pictures/messages-channels.png) | ![The form has a name and a password that shows as stars.](../../pictures/messages-add-channel.png) | ![Region starts with Not Chosen, and lists North America, Europe and Australia with the limits of the app.](../../pictures/messages-region.png) |

**With real caps only texts in Public were tried:** they arrived between Messages and new versions of the official apps, over LoRa and over Sub-GHz (Dec 24, 2026). Private channels and voice between two devices are still to try. Both drivers were tested with made-up chips. Everything below works with a simulated radio.

## What It Does Now

- **The radio** is that of the cap that is plugged in. Every title names it: `LoRa` or `Sub-GHz`. Without a cap it says `Messages`, and Chat says what to put on. It tells a cap that is missing from one that is busy, has no power, may not be used by this user, or isn't the one that was asked for. In an emulator no
  real radio is used, unless [`QUBIX_HARDWARE`](README.md#samples-for-hardware-that-isnt-there) allows it.
- **The title** also says `Open` or `Private`, in Chat and in Talk. The name of the channel stands in front of the draft, and in Talk in the first row.
- **Chat** shows the last five lines of the conversation. `24/120 B` counts the bytes of the text that you write. A Chinese character takes three.
- **A text** is acknowledged, except in Public over LoRa. Without an answer it is sent again, up to four times in all, and it shows only once on the other side. Up to 8 texts wait
  while the channel is busy. Its mark goes from `Wait` over `Sending` and `Sent` to `OK` or `No Reply`. `Fail` means that it was never sent, and `Cut Off` that the region changed or the radio stopped while it went out.
- **A radio that fails** for a second stops everything that sends, and the screen offers to set it up again. One look at the chip that fails is tried again without a word.
- **The antenna of the LoRa Cap** has to be on before the radio opens. If its switch is there and doesn't turn on, Chat says so and nothing is sent. The older cap has no switch and works without one.
- **A text that arrives** has its signal strength beside it, such as `-97 dBm`. Talk shows that of the speech while it plays.
- **Talk** shows who talks, the time left, and the airtime left. A text that arrives there shows for 5 seconds, with a bar for the time. A newer one
  replaces it. All stay in Chat.
- **A turn** ends on release, after 30 seconds, on Tab, and when the app leaves the front. After the limit, Space must come up before the next one. What still waits for a clear channel then goes only to those whom the turn was for.
- It goes on receiving behind other apps.
- **The draft** stays when you change between Chat and Talk, and each channel has its own. It takes Pinyin; while you spell a word, Enter, Esc and Tab belong
  to the word.
- **Channels:** Public is open to anyone, also with an official app. A private channel has a name and a password, and only who has both can read it,
  hear it or send in it. Speech plays only in the channel in use, and a text of another one is counted in the list.
- **Your Name** stands in front of your texts for everyone else. It is optional. In Public the line above the draft shows it: `You Write as Grace`.
- **Voice** works in every channel and over both radios. In Public, and in all channels over Sub-GHz, both sides have to open Talk, and texts pause there meanwhile. Talk says `Ready / Both Open Talk` then. The official apps have no voice.
- **Region** decides the frequency, the power and the airtime. The app allows 360 seconds in any hour for Europe. It has no
  such limit elsewhere, but it records the airtime there too, and that counts after a change to Europe. The first text or turn asks for the region, and Enter alone chooses none.
- **The region `N. America, Amateur`** is for people with an amateur radio licence. Public over LoRa has the power of the official app there, and Messages sends no text in it without a call sign at the start of the name. Whether that is an allowed way to give a call sign isn't known, so the guide has people check it before they choose the region.
- **After a start of the device, and after L in Region,** it only listens until the user presses Enter there. Chat says `Confirm Your Region to Send`, and Channels `Europe, Not Confirmed`.
- **Public without texts** names the official app of the cap, the version that it needs and what to choose there. It also says whether they may write with it or should only read, or that SubG Chat has to be set before its cap is on.

| Listening | Without the Codec |
| --- | --- |
| ![Talk plays the peer. It shows 2 lost packets and the loudness of the turn so far.](../../pictures/messages-listening.png) | ![Voice needs codec2, and sudo apt install codec2 stands beside Voice.](../../pictures/messages-no-codec.png) |

## Who Receives What

**LoRa is a way of sending, not a frequency.** It is like FM: two FM radios only hear the same station when they are tuned to the same number. The law of
each country decides which frequencies are free, for example 902 to 928 MHz in North America and 863 to 870 MHz in Europe. A LoRa receiver must also
have the same width, spreading factor and sync word as the sender, or it hears only noise.

**The official apps** are the two chat apps that M5Stack made for the caps. No other app is meant by the name on this page:

| Cap | Tile in the Stock Launcher | Source Code | Works with Public from |
| --- | --- | --- | --- |
| LoRa | **LoRa** | [Cap-LoRa-1262](https://github.com/CardputerZero/Cap-LoRa-1262) | 1.0.3 |
| CC1101 | **SubG Chat** | [Cap-CC1101-SubG-Chat](https://github.com/CardputerZero/Cap-CC1101-SubG-Chat) | 1.0.2 |

The stock launcher once had a LoRa page of its own. It has been off since version 0.6.90, and its tile **LoRa** opens the app above.

Compared were LoRa 1.0.3 and 1.0.5, and SubG Chat 1.0.2 and 1.0.3. Whether a newer version still fits isn't known.

So Public uses exactly what these apps use, and private channels have settings of their own:

| North America | Texts in Public over LoRa | Private and All Speech over LoRa | Texts over Sub-GHz | Speech over Sub-GHz |
| --- | --- | --- | --- | --- |
| Frequency | 912.5 MHz | 915.0 MHz | 915.0 MHz | 915.0 MHz |
| Signal | 125 kHz, SF12 | 500 kHz, SF8 | 2,400 bit/s | 100 kbit/s |
| Sync Word, a Mark at the Start of Each Packet | 0x34 | 0x12 | 0x12AD | 0x12AD |
| A Text of 20 Letters Takes | 1.7 s | 0.05 s | 0.15 s, and 0.3 s in a Private Channel | |
| 0.16 s of Speech Take | | 0.06 s | | 0.01 s |

A private **channel** is only a name and a password. There is no server and no list of members: whoever types the same two gets the same key. A device
with Messages tries its own keys on each packet. If none fits, it drops the packet and shows nothing, not even that there was one.

| Who Listens, with the Same Kind of Cap | A Text in Public | A Text in a Private Channel |
| --- | --- | --- |
| Messages, in the Channel | It shows the text. | It shows the text. |
| Messages, not in the Channel | It shows the text. | It shows nothing. |
| The Official App, Set to the Same Region or Frequency | It shows the text and the name. | It shows nothing. |
| The Official App in Version 1.0.1, and the Old LoRa Page of the Stock Launcher | They show nothing, and Messages shows nothing of theirs. They only know 868.0 MHz. | They show nothing. |

**In the channel** means that the device has its key. Over LoRa the radio must also be set to that kind of channel at the moment: the kind that is open, or
that of a text which is still going out.

LoRa needs version 1.0.3 for its regions, and SubG Chat 1.0.2 for its list of frequencies.

**How we know this:** Everything about the official apps was read in their source code, and their code was run against ours.
[Where This Comes From](../../../apps/messages/README.md#where-this-comes-from) names the file and the lines for each fact, and says what nobody has tried yet.
The private channels are our own design, and no other app has them.

## Decisions

**Public and the two radios** (Dec 22, 2026). The owner asked that Public works with the official apps, and that Sub-GHz has both kinds of channel:

| Choice | Why |
| --- | --- |
| Texts in Public have the format of the official apps. | Those apps can't change for us. Their LoRa settings need more than 2 s to send 0.16 s of speech, so speech has settings of its own. |
| Private channels over LoRa keep their fast settings. | They carry live speech, and official apps hear nothing at all of them. |
| Over LoRa the radio hears either Public or the private channels: those of the channel in use. A notice says what is paused. | The chip can only have one set of settings. Looking at both in turn would lose the start of speech. |
| A text on its way keeps the radio until it is done, also when the user has changed the channel. | It would never get its answer otherwise. Until then a notice says `Public waits for your text.`, and only afterwards what is paused. |
| Over Sub-GHz the texts of all channels have the same settings. | All of them are then heard at once. |
| A private packet over Sub-GHz begins like a text with the number zero. | The official app drops it as damaged. Any other start would show as a text of strange letters. |
| One app has both radios and finds the cap by itself. | You can only plug in one cap. The keys and channels are the same. |
| Texts in Public over LoRa end with `Sent`, not `OK`. | The official app doesn't answer, so `OK` would be a guess. |
| Your name is that of the user on the device until you change it. It also goes into private channels. | Others see at once who writes, and there is nothing to set up. The owner chose this. |
| A cleared name stays cleared. | Without a name nobody in Public learns who you are. |
| In North America Public sends its texts with -8 dBm over LoRa, and -7.9 dBm over Sub-GHz. | A signal narrower than 500 kHz may not be stronger there, with the antenna of the cap and a margin of 3 dB. [The README](../../../apps/messages/README.md#regions) has the calculation. |

**Voice everywhere, and as much power as the rules allow** (Dec 26, 2026). The owner asked for everything that the hardware can do within the law:

| Choice | Why |
| --- | --- |
| Speech in Public has the fast settings of private channels, and a key that everyone has. | The official apps have no voice that it could fit to. With the packets of private channels nothing new can go wrong, and everyone with Messages can listen. |
| Both sides open Talk for it. Until then the radio stays with the texts. | The chip has one set of settings at a time. A radio that looked for speech by itself would miss texts, also those of the official apps. |
| Over Sub-GHz speech is faster: 100 kbit/s in North America, 38.4 kbit/s elsewhere. | The slow signal of the texts can't carry it. In North America only a signal at least 500 kHz wide may be strong, and this one is. |
| A turn lasts up to 30 seconds. It was 6. | A few sentences fit. A limit has to stay, as a stuck key would hold the channel. In Europe the airtime counts as well. |
| Public in Australia sends with 7 dBm. It was -2 dBm. | LoRa is a digital modulation, and the licence allows it 1 W, with 25 mW in any 3 kHz. We had counted it as "any other" transmitter. The app LoRa is still too strong there with its 22 dBm. |
| New Zealand has a region, with 22 dBm for everything over LoRa. | Its licence is in a public register. Inside the band it limits only the whole power. It also has limits for what falls beside the band, and [nobody has measured that](../../../apps/messages/README.md#what-nobody-has-measured), neither for Public nor for private channels. |
| People with an amateur radio licence have a region of their own in North America. It needs a call sign at the start of the name, and changes only Public over LoRa. | They may use the power of the official app, so both can write. Amateurs may not hide what they say, so private channels keep to the rules for everyone. Messages can't check a licence, so the list says `Only with an amateur radio licence.` An empty Public names the conditions for the other person, after Enter and after **L**: they need the licence and the call sign in both cases. |
| Private channels in North America stay at 11 dBm. | With more, the harmonics of the cap would be too strong. [The README](../../../apps/messages/README.md#why-not-more-in-north-america) has the numbers, and what would allow more. |
| An empty Public says why the other person should only read. | "They should only read" gave no reason. It now names the 22 dBm of the app, and what allows it. The guide says what else they can do. |
| The receiver uses its high gain. | It hears weaker signals for little power. |
| Each text shows how strongly it came in. | The official apps show it too. It tells whether to go nearer. |
| A reply of the official app shows without the text that it answers. | Its packet has only a number that Messages doesn't keep. The text itself arrives. |

**What the device knows, and what it may do** (Dec 23, 2026):

| Choice | Why |
| --- | --- |
| Each channel has its own draft, in memory only. A draft never moves by itself. | A text for friends could otherwise be sent in Public with one Enter. |
| The title says `Open` or `Private` and never cuts it. The name of the channel moved from the title to the front of the draft. | A name can be anything, also `Public`. The title has 22 characters, which isn't enough for the radio, the kind of channel, the name and the input language. In front of the draft no notice hides the name. |
| No new private channel can be called Public. An older one shows as `Public (Private)` and keeps its key. | The name would say the opposite of what it is, and nobody should lose a channel. |
| The marks are `Wait`, `Sending`, `Sent`, `OK`, `No Reply`, `Cut Off` and `Fail`. | Each says what the device knows. `Sent` only comes when the chip says that it has sent. Without an answer a text may still have arrived, so that isn't a failure. The same holds for one that a change of the region cut off, also when the radio failed at that change: `Fail` would invite the user to send it twice. For the same reason the app itself doesn't repeat it in Public over LoRa. |
| After a failed setup, a failed transmission or a failed signal reading, the radio stops. Only the whole setup, from the reset on, starts it again, when the user presses a key. | Nobody knows which frequency and power it has. A signal that can't be read isn't a free channel. |
| A radio that doesn't answer any more stops after a second in which every look at the chip failed. Until then the channel counts as busy. | It looked like a quiet channel before, or like one that is never free, and the key that sets it up again stayed hidden. One look that fails is no reason to stop. |
| A cap that has lost its power for a moment counts as failed too. | Its chip has forgotten the frequency and the power that belong to the region. |
| An antenna switch that is there and can't be read back as on stops the start. A cap without that switch works. | The radio would send without an antenna, also its answers. The older cap has none, and nothing answers there. |
| A text that waits belongs to the region where it was written. After a change of the region it fails. | It would go out by another place's rules, or never reach the one it was for. |
| Over Sub-GHz in Europe everything is on 433.92 MHz. | Public has to work in both directions with the official app. Its other frequency, 868.000 MHz, is where two bands meet, and a channel has to lie completely inside one (EN 300 220-2, clause 4.2.3), so there Messages could only listen. At 433.92 MHz the EU allows 10 mW for a tenth of the time. The chip sends with less than the 10 dBm of before, but the signal loses 6 dB less on the way, and the hour has ten times the room. |
| Messages doesn't use 868.0 MHz for the first versions of the official apps. | No region allows it. Listening alone would work one way, which looks like a fault. An empty Public says which version and which setting the other side needs, and `--check` looks at the version on this device. |
| The advice to only read with the official app stands on the screen, not just in the guide. | Whoever helps a friend to set up the official app reads the screen first. Without it, the screen would lead them to send with 22 dBm where we think that is too much. |
| `--check` and an empty Public name no setting as long as no region is chosen or confirmed. They still name the app and its version, and Chat says `Choose Your Region to Send`. | A setting for the wrong region would send people to a frequency that they may not use, and SubG Chat answers there by itself. The radio always listens somewhere, but that isn't what the user has said. |
| A text keeps the name that it was written with. | The name was checked for a call sign at that moment. A text can wait for minutes, and would otherwise go out with whatever stands in Your Name by then. |
| The end of a turn belongs to the channel and the region where Space went down. If one of them changes, or the radio leaves the settings for speech, it is thrown away at once, and `Your last word wasn't sent.` says so. | It waits up to 0.4 s for a clear channel. In that time a few quick keys lead to another channel, and people there would hear what wasn't for them. It doesn't go out either when the user comes back, as nobody could tell. |
| When the settings can't be read, the app starts without them, says so, and saves nothing until the next start. | They are still there, with the keys of the channels. A new name would otherwise replace them all. Reading them again later in the same run would mix two sets of settings. |
| After **L** an empty Public names the setting of the place where it listens, and says that you answer nobody. | The user has just chosen that place. "Both of you can write" would be wrong. |
| `--check` with an unknown word in `QUBIX_LORA_REGION` touches no cap. | The word is a mistake, and it was meant to change something. The app does the same. |
| A word in `QUBIX_MESSAGES_RADIO` that isn't a radio stops the app from using any. | It was taken as if nothing had been asked for. Whoever writes it wants one radio, and the other one could be switched on. |
| The used airtime is kept across restarts, for each radio. It counts before a transmission starts. A damaged record counts as a full hour, and everything that Messages doesn't write itself is damage. | Otherwise closing the app would start the hour again. An error may only lead to less sending. |
| The record uses the clock that runs since the system started. What was sent before a restart counts as sent at its start. | Nobody can set that clock back. |
| When the record can't be written, the app sends nothing in a region with a limit. | The next start couldn't know what was used. |
| With a region of the environment a real radio only listens until the user confirms it on the screen. An unknown one sends nothing. A simulation has settings of its own. | A variable can stay in a start file and travel along, and nobody can tell it from one that was just typed. |
| A region that was chosen while there is no radio is only a preference. | The user confirms where a radio sends, and there was none. |
| Another app can send short packets through Messages, which it starts with `--relay` (Dec 26, 2026). They are texts of a private channel, with a pace of their own. [Tank Battle](24-tank-battle-for-two.md#the-airtime) is the only one so far. | One program knows the radio chips and the rules. So a game can't send in a region that nobody has confirmed, nor more than the hour allows, and both count into the same record. |
| Only a new press of Enter sends a text. A held one does nothing. | The Enter that opened a channel or confirmed the region could send a draft otherwise. |
| Region says that Enter lets it send **and answer**. **L** only listens instead, also for someone who has never sent. | An answer goes out without a key, so someone who only wants to read has to know it. Before, the only way to read without answering was to restart the device. |
| **L** counts at once, whatever fails: texts that wait are given up, and the permission also leaves a settings file that can't be written anew. If even that fails, the notice says to press L next time. | What the user forbids can't depend on the radio or on the disk. A failed change of the region with Enter keeps the texts, because there the user wants to send. |
| When a new region can't be saved, the one of before leaves the settings file too. If even that fails, the notice says that the old region returns. | Messages would send in the old region when it opens again, and the user has just said that they aren't there. A mark in a second file could prevent the last case, but it only happens when the user may not write their own settings, and it would be one more place that gives or takes the permission. |
| Private channels over LoRa send with 11 dBm in North America and 14 dBm in Australia. In Europe and New Zealand they have 22 dBm. | The owner decided to send weaker where the rules need it, and as strongly as we can defend everywhere. [The sum](../../../apps/messages/README.md#the-power-in-3-khz) is an estimate from a laboratory's report. In open air they reach about a quarter and 40 % as far. That is enough to chat nearby, and the frequencies and settings stay. |
| Each region has its own power, the most that fits its rules with a margin of 3 dB. A test fails if one more step would fit too. The margin is our choice: the datasheets give typical tolerances and no maximum. | A strict region must not weaken the others. |
| After Enter over LoRa a notice says `Stay away from the antenna.` It names no distance. | Nobody has tested the cap near a person at this power. Who skips the guide sees it at the moment when it begins to matter. The guide has the details. |
| After each start of the device the user confirms the region, before a text, a turn or an acknowledgement goes out. The list opens with the region of last time selected. | A device that was off may be in another country, and an acknowledgement goes out without a key. One more Enter a day is little. The cost: until then a friend gets no `OK`, though the text arrived. |
| The permission to send names its region. [When the settings file is unclear about either](../../../apps/messages/README.md#regions), Messages only listens. | Another region that gets into the file must not inherit the permission. To ask once too often costs two keys, and to send in the wrong region may be against the law. |
| The airtime is written into the user's own home, not into that of a test copy. | Both use the same radio. With two records, changing between them would double the hour. Another user of the device has a record of their own: a file that all may write would need rights and a cleaner for a case that a personal device hardly has. The official apps keep no record that Messages could read. The guide says to add these up. |
| The tests with an official app let it send only where its values fit our calculation, and SubG Chat is set without its cap first. | The app LoRa sends with 22 dBm everywhere, and SubG Chat answers by itself with the settings of last time. The concern doesn't go away because the other device sends. |
| Only one app can have the cap, and the lock comes before its power and its reset. | [One app at a time](../3-system/09-sound-light-and-radios.md#one-app-at-a-time) has the reasons. |
| The list of regions starts with `Not Chosen`, and Enter there chooses nothing. | A quick Enter chose North America before, wherever the user was. |
| A region without a limit says `No App Limit`. | "No limit" sounded as if everything was allowed. The app only counts time. |

**Channels and regions** (Dec 22, 2026):

| Choice | Why |
| --- | --- |
| Messages opens in the channel used last. Esc goes from Talk to Chat, from there to the channels, and then out. | Chat programs on a phone work like this. Chat still opens at once, and no new key has to be learned. |
| To make a channel and to join it is the same form: a name and a password. | Without a server nobody can say whether a channel exists. |
| Each private channel shows a code of four digits. | A wrong password can't be noticed over the air. Two people compare the code. |
| Every private channel has a password, of 8 characters at least. | A channel that only hides would look private. |
| The key is kept, not the password. | A lost device then doesn't show a password that is used elsewhere too. |
| **Every title starts with the radio,** such as `LoRa / Private` and `LoRa Talk / Private` (asked for by the owner). | LoRa and Sub-GHz devices can't hear each other, so you must see which one you use. |
| The page for speech is called Talk. | Radio is another app. |
| The title says who can read the channel, and its name stands beside what you write. | You see who can read a text before you send it. |
| Old packets are marked and not refused. | A device without a network may have a wrong clock, and a lost text would be worse. |
| Leaving a channel asks first and forgets its texts and its draft. The question says that only this device forgets the channel. | Only the password brings it back. The others still have it. |
| The region is asked for when it is first needed. | Whoever only looks isn't stopped, and nothing is sent by a rule that doesn't apply. |
| The region decides the settings of the radio, and there is no page for them. | Two devices must have the same ones, and only some are legal. |
| In North America the channel is 500 kHz wide, with SF8. | Only a wide channel may be strong there. SF8 gets back the reach that the width costs. |
| In Europe it is 869.525 MHz with 125 kHz and SF6. | This band allows 360 s an hour instead of 36 s. A width of 250 kHz would fill it to its edge. |

**Texts and airtime:**

| Choice | Why |
| --- | --- |
| A text that arrives in Talk never takes the keys, and leaves the status visible. | It must not interrupt someone who talks. |
| Talk waits until a text of yours is out. | The radio can't change before that. |
| Airtime counts by the minute, until the whole minute is an hour old. | No hour then holds more than the region allows. The wait can be 61 minutes. |

**Voice** (Dec 22, 2026):

| Choice | Why |
| --- | --- |
| Voice uses Codec 2 at 1,300 bit/s, through the programs `c2enc` and `c2dec` of Debian's package `codec2`. | It is made for speech at this rate, and Debian 13 has it for arm64: 0.5 MB, with a library of 16.5 MB. Qubix only starts the programs and holds none of their code, which has the licence LGPL-2.1. A codec of our own would take months. |
| Without the package, Talk shows the command that installs it. A missing microphone is named in the same place. | Texts work without both. |
| The microphone runs while Talk is in front. What it hears before Space goes down is dropped at once. Before a region is chosen, it doesn't start. | It needs about 0.3 s to start, and begins with a click. |
| After Space goes down, the first 0.12 s of sound are dropped too. | Sound arrives late: the recorder brings it in pieces of 50 ms, and PipeWire can hold one more piece. Without the pause, up to 0.1 s from before Space would be sent. The user loses 0.12 s of speech at most. This is a calculation, and wasn't measured on the device. |
| When Space comes up, what has arrived by then is still sent, but no more than one piece of 50 ms. | The end of a word isn't lost in the app. More than one piece waits only when the device was busy, and could be from after the release. |
| A turn without any new sound sends nothing and costs no airtime. | There is nothing to hear. |
| Whoever sends first has the channel, which is after 0.2 s of speech. | Two people who press Space within that time talk over each other, as on any two-way radio. |
| A packet that finds the channel busy waits for 160 ms and is then dropped: `1 Lost`. | Later it would come too late. |
| On release, silence fills the last packet, which carries a mark. If the mark is lost, the turn ends after 0.6 s. | The end is clear to both. |
| A turn that was only silent for longer goes on with its next packet. | Without the mark nobody knows that it has ended, and a long turn would stay silent to its end. |
| Speech stops at once when its channel isn't in use any more. Back in the channel it goes on. | In Public nothing private may sound, not even the rest that waits for the player. |
| A gap keeps its length: the last sound fades out, then it is silent. If everything is late from then on, the rest moves back. | Nothing is lost only because the other side stalled. |
| A turn sounds wherever Messages runs, also behind another app, and isn't kept. Space silences it. | It is like a two-way radio on a desk. |
| Texts wait while someone talks. | A text takes most of the pause between two packets. |
| The receiver makes speech louder, not the sender (Dec 23, 2026). | On the speaker it was too quiet. The receiver knows whether it plays on a speaker or in an ear, and voices from older versions get louder too. |
| Speech is only as loud as for the speaker when nothing speaks against it. An unknown output counts as headphones, and so does a USB sound card. | Too quiet is a nuisance. Too loud in an ear does harm. PipeWire is asked again every half a second, as headphones can connect in the middle of a turn. |
| When the sound leaves the speaker and something still waits for the player, the player starts again without it. | It was made for the speaker, and a player that has fallen behind would bring it to headphones a second or two later. A part of a word is lost, also when only the answer was late. When nothing waits, the player goes on, because a new start would only add a gap. |
| That it is the speaker counts for 0.9 s from the question on. Without a new answer the turn gets quiet. | A busy PipeWire could leave headphones loud for more than two seconds. A usual answer takes about 0.14 s, so on the speaker this rarely happens. |
| Headphones get about 10 dB less, and so does an output that isn't known. | Too loud in an ear does harm. |
| The loudness in the mixer of the device stays as it is. | It belongs to every app, and louder settings there would also make Music louder. |
| Messages can have an output and a microphone of its own, in the row **Audio** of Channels. (Jan 1, 2027) | Chat and Talk have no free key: one is for typing, and Talk has only Space, Tab and Esc. Region and Your Name are in the same list. |
| A new choice counts from the next turn on. | A turn that changes its output in the middle would lose a part of a word. |
| The leveler follows the output that Messages names, and not the one of the system. | With headphones as the system's output and the speaker for Messages, the voice would be too quiet, and the other way round too loud in an ear. When that output goes away, the one of the system counts. |
| The bars show how loud the turn is, 200 ms each. | A row of low bars means that the microphone hears nothing. |

## How It Works

[The README of the program](../../../apps/messages/README.md) explains the packets, the codec, the encryption, the regions and the driver.

## Tested

- It was tested **headless**, without a screen, with loss, late packets and a busy channel. Most tests have a stand-in for the codec; one uses the real programs where they are
  installed.
- **In a container** with Debian 13 for arm64, with the real codec and a stand-in for the sound card. The sound had no gaps. A minute of speech took under 0.1 s to encode, and
  as long to decode, on a laptop, with 2 MB of memory.
- **On the device**, with the simulated radio, a turn of the peer played without a gap, and one from the microphone came back.
- **Private channels** were tested between two simulated devices, with the right password, a wrong one and none. Packets were changed bit by bit, and sent again.
- **The CC1101** was tested with a made-up chip: long packets in parts, slow and damaged packets, and one that fails for a moment.
- **Failures** were tested with made-up chips that fail at each step of the setup, at the signal reading, at the start and at the end of a transmission, and at each command while they receive. Others are gone, or were reset, while they listen, in the middle of a packet and after one. The antenna switch was tested with a made-up chip too.
- **The rules** of each region are written down with their source, and every plan is checked against them: power, density, width, time and the edges of the band.
  These are calculations with the antenna of the cap. Nothing was measured.
- **The official formats** were compared with the code of the official apps, as above. Texts in Public arrived between them and Messages with real caps, over LoRa and over Sub-GHz (Dec 24, 2026).
- **Speech in Public and over Sub-GHz** was tested between two simulated devices in every region, and with a made-up CC1101 that is looked at every 20 ms.
- **A real LoRa cap** took the settings and gave them back, changed between Public and private in 23 ms, and sent one packet of 67 bytes. Nobody received it (Dec 26, 2026).
- Listening to speech on the device, and private channels and speech between two devices **haven't been tried**. The [Hardware Tests](../6-hardware-tests.md) have the steps.

- **The page Audio** (Jan 1, 2027) was tested headless, in both themes, with invented devices. A turn that comes in after a choice names that output to the player and to the leveler. Nobody has tried it with headphones: see [Hardware Tests](../6-hardware-tests.md#23-outputs-and-microphones).

## Ideas

Hearing Public and private channels over LoRa in turn, sending a position, and a volume of its own aren't built.

**Next:** [Listener](08-listener.md) · **Back:** [The Design of the Apps](README.md)
