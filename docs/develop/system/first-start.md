# First start

What a new user sees before Home: a greeting, short keyboard lessons, and a tour of 24 examples.
Source: [walkthrough.zig](../../../system/walkthrough.zig) leads through [greeting.zig](../../../system/greeting.zig),
[lessons.zig](../../../system/lessons.zig), [setup.zig](../../../system/setup.zig) and [tour.zig](../../../system/tour.zig).

| Light the cube | A lesson | A combination |
| --- | --- | --- |
| ![The opening greeting with one letter typed, its prompt beside the cube](../../pictures/walkthrough-greeting.png) | ![The first lesson's prompt after a wrong key](../../pictures/walkthrough-lesson.png) | ![The Shift lesson: A in the cursor, and under it the keys shift, which is down, and a](../../pictures/walkthrough-shift.png) |

## What it does now

### First boot and keyboard guide

1. **Greeting.** Type `hi` and press Enter. Each right letter lights a part of the cube. Tab skips the greeting. Esc skips the lessons too.
2. **Lessons 1 to 5** teach letters, Shift, Sym, the arrows, Esc and Tab. `0` skips them.
3. **[OS setup](os-setup.md)**, only on a fresh image. It is a simulation so far, and changes nothing in Linux.
4. **Home offers the tour** once: **Tour** or **Later**. Esc means later.
5. **Lessons 6 to 12**, and then **24 examples** in the real apps.

| Start from | After the five lessons |
| --- | --- |
| Fresh image | OS setup. Then Home offers the tour |
| Any other system | Home offers the tour. Account, network, clock, SSH and the [default launcher](launcher.md#switching-the-default-launcher) stay as they are |

**See it again.** In [Search](search.md) type `gui` for **Keyboard guide**, with all twelve lessons, or `tour` for **Launcher tour**. Neither changes Linux.

### Practise the keyboard

The prompt in the middle shows what to type, in letters twice the usual size. Typed letters are bright, the next one is in the cursor, and those to come are dim. A key without a letter shows what it does, such as `Up`. The keys to press are drawn below.
Backspace undoes a step, Enter goes on after a lesson, and Fn+H lists the shortcuts.

| Lesson | Type | It shows |
| --- | --- | --- |
| 1 · Plain letters | `abc` | `abc` |
| 2 · Hold Shift | Shift+A | `A` |
| 3 · Blue symbols | Sym and 1, 2, 3 | `!@#` |
| 4 · Orange functions | Fn and F, X, S, D | up, down, quieter, louder |
| 5 · Esc and Tab | tap and hold each | back, home, tab, lock. Nothing leaves the lesson |
| 6 · Tap Shift | Shift, then `ab` | `Ab` |
| 7 · Lock Shift | Shift twice, then `abc` | `ABC` |
| 8 · Unlock | Shift, then `a` | `a` |
| 9 · Mix the layers | `Hi Qubix!` | `Hi Qubix!` |
| 10 · Move on Home | C, then Space | the tile to the right, then Search |
| 11 · Type in Search | `f`, then Fn+X | a letter, then down |
| 12 · Input language | Ctrl+Space, `nihao`, 1 | [Pinyin](chinese-input.md) and its first candidate |

### Explore the launcher

| Home offers the tour | The guide after an example | An app was left early | A list of apps |
| --- | --- | --- | --- |
| ![The offer over Home with Tour and Later](../../pictures/tour-offer.png) | ![The guide after Turn the page, with the screen of the example](../../pictures/tour-guide.png) | ![The guide after Camera, marked tried](../../pictures/tour-tried.png) | ![Games and demos with trace seen and two apps still to try](../../pictures/tour-list.png) |

Each example runs on the real screen: Home, the lock screen, Search or an app. The hint bar shows the first key. In an app its own hints show, and the app has the keys.

| Topic | Example | The task |
| --- | --- | --- |
| Home | Turn the page | move to the second page of Home |
| | Lock and unlock | lock, then return to the same place |
| | Quick Controls | replace Airplane with EXT power |
| | Settings | set Screen timeout to 5 min |
| Typing | The Qubix prompt | find SSH from Home |
| | One field, two inputs | rename Hello with a Chinese word |
| | Editor | copy a line, look at notes, find `square` |
| | Calculator | plot the function `square(x)` |
| Apps | Find apps in Store | find Field Notes by the code `N42` |
| | Shortcuts and favourites | open apps with 2 on two pages, then with 7 |
| | App switcher | close Settings, then resume GPS |
| | Network tools | open Network, SSH and Tailscale |
| Sharing | Messages and Radio | talk on Radio while Chat stays open |
| | NFC cards | share the note from a tag |
| | Camera | take and review a zoomed photo |
| | Keyboard and mouse | switch from typing to the mouse |
| Sensors | GPS track | keep recording while you use Editor |
| | Audio scope | look for clipping in the waveform |
| | Sub-GHz listener | find recent bursts |
| | Infrared remote | try Sound, then find Back on TV |
| Tools | Linux terminal | compare 40 and 80 columns |
| | Run a script | check the output of a script |
| | Recorder and Tracker | record a note, then open Tracker |
| | Games and demos | open all three games |

### Returning to the guide

When an example is done, the guide opens once, with the result, what you learned and the next example.

| Key in the guide | What it does |
| --- | --- |
| Enter | the next example. For 0.3 seconds after the guide opens it does nothing, so a double press can't skip one |
| Esc | back into the same example, to try more. It doesn't open the guide by itself again |
| Tab | **All topics**, to choose an example |
| Fn+H | **How to**: three steps for this example |

The guide marks an example **done**, or **paused** when you left it early. **Tried** means that you left the app before it reported the result. Tried examples count apart. On Home, in Search and on the lock screen a check mark follows the hints once
the task is done, with **esc guide** beside it. In the network, sound and games examples Esc leads to a list of their apps, and from there to the guide.

### Typing in the tour

Three times you type and light a face of the cube: `hi` at the start, `Q` halfway, after 12 examples, and `Hi Qubix!` at the end. There is no timer. A wrong key leaves the right letters in place, Backspace undoes the last one, and Tab skips the exercise. In the later
two, Esc opens the summary, which leads to Home, All topics or the Keyboard guide.

### Set up a fresh image

[OS setup](os-setup.md) has a page of its own.

## Decisions

| Choice | Why |
| --- | --- |
| Five lessons before setup, seven after | People switch on a new device to use it. Setup needs only letters, Shift, Sym and the arrows, so the device works after about 25 presses. The lessons about Home and Search make sense once Home is on the screen, and the tour runs with the right clock and network |
| No step to choose a language | English and Pinyin are always there. The interface is in English |
| Guides are replayed through Search | Home needs no tile for them |
| A small key is filled while it is down, a modifier too | You see that the device noticed the key, and what is still missing |
| A tapped Shift, Sym or Fn stays filled until the next key. Two taps fill two keys | On the device a tapped modifier waits for the next key |
| The next key shows when the one before comes up | Otherwise a key would change before you saw it light up |
| A wrong key fills nothing, and a line says which one to try | Only the right keys are there to light up |
| The lesson for Pinyin shows its text field instead of the keys | The candidates need the room |
| Only the file `/etc/qubix/fresh-image` makes an image fresh | An existing system never runs OS setup |
| The emulator skips all this unless `QUBIX_SETUP` is set | A computer that runs it isn't a new device |

## How it works

### The walkthrough on the device

**What was seen** is in `setup.conf` beside the settings file, or in the file that `QUBIX_SETUP` names. It has the lines `greeted`, `tour-offered` and `os-setup`, each `yes` or `no`. Without the file the system starts with the greeting. To see it in the emulator:

```sh
cd emulator
QUBIX_SETUP=/tmp/qubix-setup.conf cargo run
```

Delete that file to see the greeting again.

**The prompt** is `ui.prompt` in [prompt.zig](../../../kit/ui/prompt.zig). The lesson keeps what was typed, and the prompt only draws it. Its font, `kit.large`, is apart from `kit.clock`, so only a program with a prompt carries it.

**Esc and Tab** are held back until they come up or are held, and the walkthrough hears which. A hold is practised in the lessons. In the tour holding Tab locks. In the lessons and before setup it doesn't.

**Shift, Sym and Fn** alone send no key event. So the key after them does both steps, if it carries the modifier: `!` from Sym and 1. A `!` typed as Shift+1 on a computer asks for Sym. A small letter also does a Shift step, because it follows the tap that ends the
lock. Fn isn't reported with a key that has its own on the Fn layer, so any key after it does an Fn step.

**An example** hears after each key and tick what the system shows, such as the page of Home, the selected result or the settings, and what happened: which app came to the front and how, and which one left. An example that starts in an app asks the system to open it,
as Home does.

### How an example knows that it is done

The system can't see inside an app. So there are two ways:

- **The system checks 11 examples itself:** those on Home, in Search and with the app switcher, Settings through its file, GPS that is still open after Editor, and the lists.
- **The app reports the other 13.** The system opens it with `QUBIX_EXAMPLE` set to a name. The app reads it with `kit.example.name()`, and calls `kit.example.done()` once it sees the result. That writes `example done` on its standard output, and the kit passes every other line on.

| Example | Name | The app reports it when |
| --- | --- | --- |
| One field, two inputs | `files-rename` | a folder is renamed to a name with a Chinese character |
| Editor | `editor-find` | a line was copied, and Ctrl+F then finds `square` |
| Calculator | `calculator-plot` | the graph of `plot(square(x))` is drawn |
| Find apps in Store | `store-code` | a search for `N42` shows Field Notes |
| Messages and Radio | `messages-radio` | a talk is sent on Radio, and Tab is back in Chat |
| NFC cards | `nfc-share` | Share opens for the note of the tag |
| Camera | `camera-zoom` | a photo taken zoomed in opens in Gallery |
| Keyboard and mouse | `keyboard-mouse` | Modes switches from Type to Mouse |
| Audio scope | `scope-clipping` | a change of view brings Waveform, which marks clipping |
| Sub-GHz listener | `listener-bursts` | a change of view brings Bursts |
| Infrared remote | `infrared-back` | after the Sound remote, the TV page with Back shows |
| Linux terminal | `terminal-columns` | the view switched to 80 columns and back to 40 |
| Run a script | `python-output` | a script has run to its end, not stopped, with its exit status below its output |
| Settings, GPS track | `settings-timeout`, `gps-record` | never: the system checks these |

- An app reports where a key, a tick or the end of a command brings the result, never while it draws. So a state that it opens with doesn't count.
- The names stay the same, so an app can compare them. A second report writes nothing, and one without an example does nothing.
- Programs that the app opens don't get the name. Opened for an example while a copy without it is open, the app starts over.

## Tested

- **Headless** with simulated keys and a clock that the test moves: all of it, with all 24 examples coming back as done.
- **On the device:** the lessons. The tour and OS setup weren't tried there.
- **Still to check** on the device: a fresh image, and a talk without a radio, which leaves its example at tried. See [the list](../hardware.md#to-check).

## Ideas

- Offer the theme and key sounds in the summary of the tour.
- Take over the settings of a preconfigured image.

Next: [OS setup](os-setup.md). Back to [Develop Qubix OS](../README.md).
