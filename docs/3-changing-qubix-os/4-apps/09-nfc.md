# NFC

NFC reads tags, makes and edits messages, and shares them. [Source](../../../apps/nfc) · [How to Use It](../../1-using-qubix-os/6-apps/17-nfc.md)

| Read | Share | A New Text |
| --- | --- | --- |
| ![The tag has a calendar event, Open workshop at 18:00 for 90 minutes.](../../pictures/nfc.png) | ![Share offers to write a tag or to share by tap.](../../pictures/nfc-share.png) | ![The text says Doors open at 6, and takes 22 of 868 bytes.](../../pictures/nfc-note.png) |
| **Web Link** | **Contact Card** | **Map Pin** |
| ![The link Workshop guide leads to example.org, with the path /events/open-day.](../../pictures/nfc-link.png) | ![The contact card is for Workshop team of the Maker club, as Host.](../../pictures/nfc-contact.png) | ![A map pin stands at the demo coordinates.](../../pictures/nfc-pin.png) |

**Reading was tried with the cap. The rest was tested with simulated tags and a simulated phone only,** and is still to try with real ones.

## What It Does Now

- **Read** shows the content of a tag: plain text, a web link, a contact ([vCard](https://www.rfc-editor.org/rfc/rfc6350)), a place
  ([geo URI](https://www.rfc-editor.org/rfc/rfc5870)) or a calendar event ([iCalendar](https://www.rfc-editor.org/rfc/rfc5545)). Tab shows the
  type, the ID and the size of the tag. Reading changes nothing. Of a card that it can't read, NFC shows the kind and the ID. A tag with several **records** says which one shows, and Z and C go through them. The last line offers New, Edit, and Write or Share.
- **New** makes a Text, a Web Link, a Contact, a Place, an Event or a Custom Record of any type and bytes. It needs no tag and no cap.
- **Edit** opens the record that shows in the same form. The other records stay, and so do the parts of the record that the form doesn't show.
- **Share** passes on the record that shows, the whole tag with all its records, or what was typed. **Write a Tag** writes it and reads it back. What is on a tag is replaced only after a question.
  A read-only tag, one that is too small and one with reserved memory among its data stay as they are.
- **Share by Tap** makes the device a tag that a phone reads, called **card emulation**. It ends after one read, 30 seconds or Esc, and says if it can't be sure that the phone has everything.
- The ID of a tag is shown, but never written or shared.
- **A music card** is a tag that NFC can read, such as an NTAG213, and that `cards.txt` in `~/Music` links to an album. The screen shows the album and says how to play it: `Play It in Music`.
  S shares its title as text.

## Decisions

| Choice | Why |
| --- | --- |
| A tag is written only after a fresh press of Enter. | A held key must not write. |
| A tag is blank when its data area holds only the blocks of its maker, an empty message and zeros. | An empty message alone doesn't say that nobody uses the tag. Another app may keep its data behind it. |
| Of several records, Share takes the one that shows. C takes the whole tag, and the top then names every kind of record with its count, on up to three lines. | You see what you pass on. A hidden record could say something that you wouldn't share. |
| The whole tag is copied byte for byte. | Some apps read records only together. |
| When the folder of sample tags has none, Read and Write say why, and T is left out. | T did nothing then, and nobody could tell a wrong path from a missing file. A real tag can't help either. New and Share by Tap need no sample tag, so they stay, and Write still takes one that comes later. |
| A sample tag that is named but not there yet takes the last one away, and it comes only when its file is whole. A part of a tag is never written to. | The last tag went on lying there, and could be shared in place of the one that was asked for. |
| The keys for New, Edit, and Write or Share stand in the content of Read, also before a tag was read. | They were easy to miss among the hints, and S did nothing without a tag. Now it opens New then. |
| A tag that isn't blank asks before it is overwritten. The question says what is on it and that it can't be brought back, and **Cancel** is selected. | Refusing makes most tags useless. A short summary lets you notice the wrong tag. |
| The answer counts for one tag and for what was shown. Right before the first page NFC reads the tag again, and asks anew if a single byte is different. | A tag can be swapped between the question and the answer. |
| A tag that already holds the same message isn't written. | It saves a write, and says that you are done. |
| Write looks at once at a tag that is already there. | After an edit the tag still lies on the cap. |
| What an unfinished write of NFC left on a tag is covered without that question, but only if every byte is as that write can have left it. | It is a part of the same message, and Enter tries again. Any other byte could be from somebody else. |
| When a write is cut off, NFC says whether nothing has changed, the message is empty, or it isn't known. | The first page empties the message. If its answer is lost, neither of the first two would be sure. |
| After a write and after Esc, NFC reads the tag and compares every byte before it says `verified` or `unchanged`. | A tag can confirm a page and still keep something else. |
| A card that can't be read shows its kind and its ID. This also holds for FeliCa cards, which use another radio technology. | `This tag can't be read.` alone didn't tell a wrong card from one that was held badly, and a FeliCa card showed nothing at all. |
| A tag of NFC-A comes before a FeliCa card, which gets every second look. | Only the first kind can have a message that NFC reads. A phone may answer as both. |
| When several tags answer at once, NFC reads none, and asks for a single one. FeliCa cards count for themselves. | It could pick one, but nobody would know which one it reads or writes. |
| A chip that lost its settings is started again without a question. | The power of a cap can fail for a moment. NFC then waited for a tag that it could never find. |
| A tag with lock bytes or reserved bytes inside its data area is read, but not written. The same goes for a control block that makes no sense. | A wrong byte there can lock a tag for good. The common NTAG tags have these bytes behind the data area. |
| After a write to the tag that shows, Read shows what is on it now. A write to another tag, or one that failed, changes nothing in Read. | Read is about the tag that you read last. After a failed write NFC doesn't know the new content for certain. |
| A message has up to 868 bytes. | That is the room of an NTAG216, the largest tag that NFC writes. The form counts the bytes of the whole message. |
| All kinds are made in one kind of form, and Edit opens the same one. | You learn it once. |
| Enter in the form opens Share. It never writes by itself. | What is shared is always shown first. |
| A record without a form of its own, or a damaged one, opens as a Custom Record with its bytes. | Everything on a tag can be edited, and nothing is guessed. |
| A field that you don't change keeps its part of the record byte for byte. The form counts the parts that it doesn't show, and they stay. | Nothing may get lost silently. |
| A new name in a contact also replaces the parts of the name. The new length of an event replaces its end. | Otherwise the two would contradict each other. |
| An edit is a copy beside what was read. The top line says `Edited`, and Info still tells about the tag. With several records, Read and Share say it only for a record that differs from the tag. | You always know what is on the tag and what isn't. |
| While something is edited, another tag isn't read. Esc asks before it drops typed work, with **Keep** selected, unless it was shared. | A tag that comes near must not throw away your work. |
| Each record of an edited tag remembers by itself whether its change was shared. | You can share one of two edits, and the other one would be lost without a question. The question names the record, as another one may be on the screen. |
| Of several titles of a link, the form shows the first one that NFC can read, and changes only that. It refuses a second title in the same language. | Each title is for another language, and a reader picks one by it. |
| A phone number that the card keeps as a URI has to stay one, such as `tel:+10000000000`. | Another reader would not understand it otherwise. |
| NFC refuses to change a group whose name has a semicolon in it. | In the form it looks like the one between two units, so the name would be split. |
| A new event proposes the date of your time zone. The seconds of an event stay until you change its time. | In the evening the date in UTC can be tomorrow's. The form shows no seconds. |
| The length of an event shows its seconds, and the form reads them. A length that you don't change is never checked. | An event of 30 seconds showed `0 min`, and the form then refused it when only the title had changed. |
| A line break is typed as `\n`, and any other byte as `\x00`. | Enter already means Share, and a payload can hold any byte. |
| The language of a new text is `zh` when it has a Chinese character, else `en`. An edited one keeps its language unless its script changes. | A text record names its language. |
| Share by Tap acts as a read-only NFC Forum Type 4 Tag. | Phones read it without an app, and the chip answers the first calls by itself. It can't do that for the memory of a Type 2 Tag. |
| Its ID is random, 4 bytes long and starts with `08`. | The standard keeps that for random IDs. The device must not pass for a tag that you read. |
| It ends after one complete read. A phone that leaves too soon can try again until the time is up. | Nobody else should read it unnoticed. |
| It says `Read once.` only when the phone went on after the end. If the phone left right then, NFC says `The phone may have it. Check there.`, and an edit counts as not shared. | The last answer can be lost on its way, and the chip only knows that it was sent. |
| The link between a card and an album stays on the device. | The tag needs no content of its own, so a blank one will do. |
| The field of the reader is on only while you see NFC. It goes off before another app has the screen, and at the end. | Linux pauses NFC behind other apps, and the chip would keep its field on: it takes power, and phones notice it. |
| A write whose last page or check gets no answer is `The result is unknown.`. The same tag, held again, is read and settles it. | The last page makes the message count. The tag may have taken it although its answer was lost, so neither written nor empty would be true. |
| A write stops when you leave. Its pages aren't put back. | The system waits only a moment. The message of the tag is still empty, so nothing half written can be read. |
| When you come back, the tag that is still there shows as you left it. If another reader is near, NFC says so and tries again by itself. | Leaving for a moment must not lose your place. |

| Each Record | The Whole Tag | Other Data |
| --- | --- | --- |
| ![The second of three records is a link to example.org.](../../pictures/nfc-records.png) | ![Share takes the whole tag with all 3 records, two texts and a link, and Z takes only one.](../../pictures/nfc-share-all.png) | ![NFC asks before it overwrites a tag with other data, and Cancel is selected.](../../pictures/nfc-other-data.png) |

| Nothing Read Yet | New | A Custom Record |
| --- | --- | --- |
| ![Read says to hold a tag near the cap, and N makes a new message.](../../pictures/nfc-nothing.png) | ![New offers Text, Web Link, Contact, Place, Event and Custom Record.](../../pictures/nfc-new.png) | ![A custom record has the type example.org:thing and the text hello.](../../pictures/nfc-custom.png) |
| **Edit** | **Edited** | **Overwrite** |
| ![The form for an event has its title, date and time filled in.](../../pictures/nfc-edit.png) | ![The top line says that the text was edited and not shared.](../../pictures/nfc-edited.png) | ![NFC says what the tag has and asks before it overwrites it, and Cancel is selected.](../../pictures/nfc-overwrite.png) |

**Opening a link** (Dec 20, 2026):

| Choice | Why |
| --- | --- |
| A link never opens by itself. Enter asks, with the whole address, and **Cancel** is selected. | You see where it leads, and a stray Enter opens nothing. |
| An address with a space or a control character doesn't open. | No valid address has one. |
| An address longer than 150 bytes doesn't open: `The address is too long to open.`. | The question couldn't show it whole. |

Only `http://` and `https://` open. Others, such as `tel:` and `file:`, only show. A browser that doesn't answer in 10 seconds is stopped.

![NFC asks before a link opens, and shows its whole address.](../../pictures/nfc-open.png)
![The question shows an address of 150 bytes over five lines.](../../pictures/nfc-open-long.png)

## How It Works

[The README of the program](../../../apps/nfc/README.md) explains the source files, the chip, the memory of a tag, the formats, writing, Share by Tap and the simulated tags.

## Tested

- **With the cap:** Only reading a tag was tried.
- **With simulated tags:** Each kind was made, written, read back and edited, also one record among three. Tags with a message and with other data were overwritten. In the tests a tag was swapped or changed after the question, a key was held, and a
  write was cut off at the first page, in the middle, at the end and while Esc put the pages back. A made-up tag had reserved bytes among its data.
- **With a stand-in for the chip and a simulated phone:** Cards of other kinds, a FeliCa card and two tags at once were held to it, the chip lost its settings, and the cap came off and back. The phone read messages of up to 868 bytes, also when blocks were lost or repeated, when it left too soon or right after the end, and when the chip failed.
- **Not tried yet:** writing a real tag, Share by Tap with a real phone, and a browser on the device. The [Hardware Tests](../6-hardware-tests.md#4-nfc) have the steps. A real FeliCa card and two real tags at once weren't tried either.

## Ideas

These things aren't built:

- NFC can't start the album of a music card, and says `NFC can't start an album yet.`.
- NFC makes messages of one record. It can edit one record among several, but not add or remove one.
- NFC can't lock a tag against writing.

**Next:** [Infrared](10-infrared.md) · **Back:** [The Design of the Apps](README.md)
