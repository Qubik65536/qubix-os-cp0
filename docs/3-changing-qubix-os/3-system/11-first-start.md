# First Start

A new user sees this before Home: a greeting, short keyboard lessons, and the offer of a tour of 24 examples.
Source: [walkthrough.zig](../../../system/walkthrough.zig) leads through [greeting.zig](../../../system/greeting.zig),
[lessons.zig](../../../system/lessons.zig), [setup.zig](../../../system/setup.zig) and [tour.zig](../../../system/tour.zig).

| Light the Cube | A Lesson | A Combination |
| --- | --- | --- |
| ![The opening greeting has one letter typed, and its prompt is beside the cube.](../../pictures/walkthrough-greeting.png) | ![The prompt of the first lesson is shown after a wrong key.](../../pictures/walkthrough-lesson.png) | ![The Shift lesson has A in the cursor. Under it are the keys Shift, which is down, and a.](../../pictures/walkthrough-shift.png) |

## What It Does Now

### First Boot and Keyboard Guide

1. **Greeting:** Type `hi` and press Enter. Each right letter lights a part of the cube. Tab skips the greeting. Esc skips the lessons too.
2. **Lessons 1 to 5** teach letters, Shift, Sym, the arrows, Esc and Tab. `0` skips them.
3. **[OS Setup](12-os-setup.md)** runs only on a fresh image. It is a simulation so far, and changes nothing in Linux.
4. **Home offers the tour** once, with **Tour** and **Later**. Esc means later.
5. **Lessons 6 to 12** come next, and then **24 examples** in the real apps.

| Start From | After the Five Lessons |
| --- | --- |
| Fresh Image | OS Setup runs. Then Home offers the tour. |
| Any Other System | Home offers the tour. Account, network, clock, SSH and the [default launcher](20-launcher-and-package.md#switching-the-default-launcher) stay as they are. |

**See it again.** In [Search](02-search.md) type `gui` for **Keyboard Guide**, with all twelve lessons, or `tour` for **Launcher Tour**. Before each example the tour says what it changes. The keyboard lessons change nothing.

### Practise the Keyboard

The prompt in the middle shows what to type, in letters twice the usual size. Typed letters are bright, the next one is in the cursor, and those to come are dim. A key without a letter shows what it does, such as `Up`. The keys to press are drawn below.
Backspace undoes a step, Enter goes on after a lesson, and Fn+H lists the shortcuts.

| Lesson | Type | It Shows |
| --- | --- | --- |
| 1 · Plain Letters | `abc` | `abc` |
| 2 · Hold Shift | Shift+A | `A` |
| 3 · Blue Symbols | Sym and 1, 2, 3 | `!@#` |
| 4 · Orange Functions | Fn and F, X, S, D | Up, Down, Quieter, Louder |
| 5 · Esc and Tab | Esc and Tab, Tapped and Held | Back, Home, Tab, Lock |
| 6 · Tap Shift | Shift, Then `ab` | `Ab` |
| 7 · Lock Shift | Shift Twice, Then `abc` | `ABC` |
| 8 · Unlock | Shift, Then `a` | `a` |
| 9 · Mix the Layers | `Hi Qubix!` | `Hi Qubix!` |
| 10 · Move on Home | C, Then Space | The Tile to the Right, Then Search |
| 11 · Type in Search | `f`, Then Fn+X | A Letter, Then Down |
| 12 · Input Language | Ctrl+Space, `nihao`, 1 | [Pinyin](10-chinese-input.md) and Its First Candidate |

In lesson 5 these keys don't leave the lesson.

### Explore the Launcher

| Home Offers the Tour | Before an Example | The Guide After It | An App Was Left Early | A List of Apps |
| --- | --- | --- | --- | --- |
| ![The offer is over Home, with Tour and Later.](../../pictures/tour-offer.png) | ![The guide says what the Settings example is about, that it changes the Screen Timeout, and that you can put it back.](../../pictures/tour-before.png) | ![The guide comes after Turn the Page, with the screen of the example.](../../pictures/tour-guide.png) | ![The guide comes after Camera, which is marked Tried.](../../pictures/tour-tried.png) | ![The list of games and demos shows that Trace was seen and two apps are still to try.](../../pictures/tour-list.png) |

**Before each example** the guide shows the task and says in one line what it changes, or that it only uses samples. **Enter** starts it, **C** skips it, and **Tab** opens All Topics.

Each example runs on the real screen: Home, the Lock Screen, Search or an app. The hint bar shows the first key. In an app its own hints show, and the app has the keys.

| Topic | Example | The Task |
| --- | --- | --- |
| Home | Turn the Page | Move to the second page of Home. |
| | Lock and Unlock | Lock, then return to the same place. |
| | Quick Controls | Replace Airplane with EXT Power. |
| | Settings | Set Screen Timeout to 5 min. |
| Typing | The Qubix Prompt | Find SSH from Home. |
| | One Field, Two Inputs | Rename Hello with a Chinese word. |
| | Editor | Copy a line, look at notes, find `square`. |
| | Calculator | Plot the function `x^2`. |
| Apps | Find Apps in Store | Find Field Notes by the code `N42`. |
| | Shortcuts and Favourites | Open apps with 2 on two pages, then with 7. |
| | App Switcher | Close Settings, then resume GPS. |
| | Network Tools | Open Network, SSH and Tailscale. |
| Sharing | Messages by Radio | Talk while your draft stays in Chat. |
| | NFC Cards | Share the note from a tag. |
| | Camera | Take and review a zoomed photo. |
| | Keyboard and Mouse | Switch from typing to the mouse. |
| Sensors | GPS Track | Keep recording while you use Editor. |
| | Audio Scope | Look for clipping in the waveform. |
| | Sub-GHz Listener | Find recent bursts. |
| | Infrared Remote | Try Sound, then find Back on TV. |
| Tools | Linux Terminal | Compare 40 and 80 columns. |
| | Run a Script | Check the output of a script. |
| | Recorder and Tracker | Record a note, then open Tracker. |
| | Games and Demos | Open all three games. |

### What the Tour Changes

| Example | What It Changes |
| --- | --- |
| Quick Controls | It changes the order of the rows. |
| Settings | It changes the screen timeout. |
| All Others | They change nothing. |

After the first two the guide offers **Z Put It Back**, which restores what was there before the example.

**Apps practise during the tour.** They get samples and a home folder of their own, and never use a cap, a radio, USB, Bluetooth, the camera or the microphone. The App Switcher marks them with **Practice**. What you make there, such as a track or a photo, is
deleted when the next example begins. An app of yours that is open stays as it is beside it. Only these run as usual: Settings, Terminal, Network, SSH and Tailscale, which show your own device, and apps that you installed.

| Example | What Stands in |
| --- | --- |
| One Field, Two Inputs, Editor, Run a Script | A home folder with `Hello`, `notes.md` and `python/hello.py` |
| Calculator | An Empty History |
| Find Apps in Store | A list with Field Notes, and one with a single official app. |
| Messages by Radio | A Made-up Contact Who Answers |
| NFC Cards | A Tag with a Note, Which Lies on the Reader |
| Camera | A Drawn Scene |
| Keyboard and Mouse | A Made-up Computer |
| GPS Track, App Switcher, Shortcuts and Favourites | A Recorded Walk |
| Audio Scope, Recorder and Tracker | A Tone Instead of the Microphone |
| Sub-GHz Listener | A Recording with a Few Bursts |
| Infrared Remote | The App's Own Example Remotes |

### Returning to the Guide

When an example is done, the guide opens once, with the result, what you learned and the next example.

| Key in the Guide | What It Does |
| --- | --- |
| Enter | Go on to what the next example is about. For 0.3 seconds after the guide opens it does nothing, so a double press can't skip one. |
| Z | Put the setting of the example back. It shows only when the example has changed one. |
| Esc | Go back into the same example, to try more. It doesn't open the guide by itself again. |
| Tab | Open **All Topics**, to choose an example. |
| Fn+H | Open **How To**, with three steps for this example. |

The guide marks an example `Done`, or `Paused` when you left it early. The mark `Tried` means that you left the app before it reported the result. Tried examples count apart. On Home, in Search and on the Lock Screen a check mark follows the hints once
the task is done, with `Esc Guide` beside it. In the network, sound and games examples Esc leads to a list of their apps, and from there to the guide.

### Typing in the Tour

Three times you type and light a face of the cube: `hi` at the start, `Q` halfway, after 12 examples, and `Hi Qubix!` at the end. There is no timer. A wrong key leaves the right letters in place, Backspace undoes the last one, and Tab skips the exercise. In the later
two, Esc opens the summary, which leads to Home, All Topics or the Keyboard Guide.

### Set Up a Fresh Image

[OS Setup](12-os-setup.md) has a page of its own.

## Decisions

| Choice | Why |
| --- | --- |
| Five lessons come before setup, and seven after. | People switch on a new device to use it. Setup needs only letters, Shift, Sym and the arrows, so the device works after about 25 presses. The lessons about Home and Search make sense once Home is on the screen, and the tour runs with the right clock and network. |
| There is no step to choose a language. | English and Pinyin are always there. The interface is in English. |
| Guides are replayed through Search. | Home needs no tile for them. |
| The guide says before an example what it changes. | Someone who only wants to look must not find their device changed, or a radio sending. |
| The apps of the tour practise with samples. | Every example works without a cap and without a network, and shows the same to everyone. |
| Settings and Quick Controls really change, and can be put back. | These two teach where the real settings are. |
| The samples are in the program of the system. | They are small, about 45 KB, and can't be missing from an installation. |
| A small key is filled while it is down, a modifier too. | You see that the device noticed the key, and what is still missing. |
| A tapped Shift, Sym or Fn stays filled until the next key. Two taps fill two keys. | On the device a tapped modifier waits for the next key. |
| The next key shows when the one before comes up. | Otherwise a key would change before you saw it light up. |
| A wrong key fills nothing, and a line says which one to try. | Only the right keys are there to light up. |
| The lesson for Pinyin shows its text field instead of the keys. | The candidates need the room. |
| Only the file `/etc/qubix/fresh-image` makes an image fresh. | An existing system never runs OS Setup. |
| The emulator skips all this unless `QUBIX_SETUP` is set. | A computer that runs it isn't a new device. |

## How It Works

### The Walkthrough on the Device

**What was seen** is in `setup.conf` beside the settings file, or in the file that `QUBIX_SETUP` names. It has the lines `greeted`, `tour-offered` and `os-setup`, each `yes` or `no`. Without the file the system starts with the greeting. One that can't be read stays as it is, and nothing of the walkthrough shows by itself: only a file that isn't there means a new device. To see it in the emulator:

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

### How an Example Knows That It Is Done

The system can't see inside an app. So there are two ways:

- **The system checks 11 examples itself.** They are those on Home, in Search and with the App Switcher, Settings through its file, GPS that is still open after Editor, and the lists.
- **The app reports the other 13.** The system opens it with `QUBIX_EXAMPLE` set to a name. The app reads it with `kit.example.name()`, and calls `kit.example.done()` once it sees the result. That writes `example done` on its standard output, and the kit passes every other line on.

| Example | Name | The App Reports It When |
| --- | --- | --- |
| One Field, Two Inputs | `files-rename` | A folder is renamed to a name with a Chinese character. |
| Editor | `editor-find` | A line was copied, and Ctrl+F then finds `square`. |
| Calculator | `calculator-plot` | The graph of `plot(x^2)` or of `plot(square(x))` is drawn. |
| Find Apps in Store | `store-code` | A search for `N42` shows Field Notes. |
| Messages by Radio | `messages-radio` | Space was pressed on Talk, and Tab is back in Chat. |
| NFC Cards | `nfc-share` | Share opens for the note of the tag. |
| Camera | `camera-zoom` | A photo taken zoomed in opens in Gallery. |
| Keyboard and Mouse | `keyboard-mouse` | Modes switches from Type to Mouse. |
| Audio Scope | `scope-clipping` | A change of view brings Waveform, which marks clipping. |
| Sub-GHz Listener | `listener-bursts` | A change of view brings Bursts. |
| Infrared Remote | `infrared-back` | After the Sound remote, the TV page with Back shows. |
| Linux Terminal | `terminal-columns` | The view switched to 80 columns and back to 40. |
| Run a Script | `python-output` | A script has run to its end, not stopped, with its exit status below its output. |
| Settings, GPS Track | `settings-timeout`, `gps-record` | The app never reports these. The system checks them. |

- An app reports where a key, a tick or the end of a command brings the result, never while it draws. So a state that it opens with doesn't count.
- The names stay the same, so an app can compare them. A second report writes nothing, and one without an example does nothing.
- Programs that the app opens don't get the name. Opened for an example while a copy without it is open, the app starts over.

### How Apps Practise

[practice.zig](../../../system/practice.zig) writes the samples of [samples](../../../system/samples) into `~/.local/state/qubix/practice`, in a new folder for each example, and names them in variables, such as `QUBIX_GPS`. `QUBIX_HOME` names the home folder there, so an
app finds and keeps its files in it.

- The system opens an app with `Program.practice`, which has these variables. The kit makes a copy of the environment for this one program and adds `QUBIX_HARDWARE=none` last, so `kit.hardware.mayUse` says no. Without an environment to change, the kit doesn't open the app
  at all.
- `Program.lesson` counts the examples. An app that practises ends when an app of another example opens, and with the action `.{ .end = .practice }` when an example is over.
- When a sample can't be written, as on a full disk, its app has nothing to show. It still uses no hardware.

## Tested

- **Headless:** All of it was tested with simulated keys and a clock that the test moves. All 24 examples come back as done. The samples were seen in the real apps on a computer.
- **On the Device:** The lessons were tried. The tour and OS Setup weren't tried there.
- **Still to Check on the Device:** A fresh image is untested there, and so is a talk without a radio, which leaves its example at `Tried`. See [the list](../5-hardware.md#to-check).

## Ideas

- Offer the theme and key sounds in the summary of the tour.
- Take over the settings of a preconfigured image.

**Next:** [OS Setup](12-os-setup.md) · **Back:** [Changing Qubix OS](../README.md)
