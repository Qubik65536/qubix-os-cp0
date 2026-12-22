# Develop Qubix OS

For people who want to change Qubix OS itself. To write an app, start at [Make apps](../make/README.md) instead.

## The parts

| Part | What it does | Where | Language |
| --- | --- | --- | --- |
| **The system** | Home, Search, the lock screen, the app switcher. It opens and closes the apps | [system](../../system) | Zig |
| **The apps** | each is a program of its own | [apps](../../apps) | Zig, and one demo in Rust |
| **The kit** | the library that draws every screen and reads the keys, for the system and for all apps | [kit](../../kit) | Zig, with bindings for C++, Rust and OCaml |
| **The emulator** | shows the device in a window on your computer | [emulator](../../emulator) | Rust |
| **The package** | installs Qubix OS on the device, beside the stock launcher | [packaging](../../packaging) | sh and systemd |
| **`./qubix`** | makes apps, and sends Qubix OS and apps to the device | [scripts/qubix](../../scripts/qubix) | OCaml |

## How they work together

```text
   you press a key                                      you see a picture
         │                                                      ▲
         ▼                                                      │
┌──────────────────────────────────────────────────────────────────────┐
│  the device: Linux, its keyboard and display                         │
│  or, on your computer: the emulator                                  │
└────────┬──────────────────────────────────────────────────────▲──────┘
         │ key events                                           │ frames
         ▼                                                      │
┌──────────────────┐   opens, pauses, closes    ┌───────────────┴──────┐
│  the system      │ ─────────────────────────► │  the app in front    │
│  Home, lock, ... │                            │  Editor, Music, ...  │
├──────────────────┤                            ├──────────────────────┤
│  the kit         │                            │  the kit             │
└──────────────────┘                            └──────────────────────┘
```

1. The system starts and shows Home. It is made with the same kit as the apps.
2. You open an app. The system starts its program, and the app has the screen.
3. The kit in the app gets the keys, calls the app, and draws a **frame**, one picture of the screen, from what the app returns.
4. You hold Esc. The system takes the screen back, pauses the app, and shows Home.

An app runs unchanged in the emulator and on the device, because the kit gets its keys and shows its frames in both. [The kit](system/kit.md#from-a-key-to-a-frame) follows one key all the way.

## Your first change

1. [Set up your computer](../make/set-up.md) with Zig and Rust, and get the source.
2. In the folder of the repository, build Qubix OS and open it in the emulator. The first time takes some minutes:

   ```sh
   zig build
   cd emulator
   cargo run
   ```

3. Close the emulator. Open [system/search.zig](../../system/search.zig) and look for `nothing has this in its name`. It is there twice: in the view of Search, and further down in a test that draws the same screen another way. Write other words in both.
4. Run `zig build` in the folder of the repository, and then `cargo run` in `emulator` again. Press Space and type `zzz`: there are your words.
5. Run `zig build test` in the folder of the repository. It compares screens with saved pictures, so it now says that `search-nothing` differs, and saves the new one in `zig-out/snapshots`.
6. When you want to keep a change like this, run `zig build snapshots`, and look at the new pictures in `system/snapshots`.

To try it on a device, `./qubix push` sends a [test copy](../make/commands.md#send-a-test-copy), which leaves an installed Qubix OS alone.

Before you commit, read [AGENTS.md](../../AGENTS.md), which has the rules for code and commits. They hold for people too.

## All pages

### Start here

| Page | What it has |
| --- | --- |
| [Build and test](build.md) | every way to build and test, and what was tested where |
| [Principles](principles.md) | how Qubix OS looks and behaves, the themes and their colours |
| [The documents](documents.md) | how these pages are ordered and written |
| [Plan](plan.md) | what comes next, and what is done |

### What the user sees

| Page | What it has |
| --- | --- |
| [Home](system/home.md) | tiles, pages, the menu of a tile, All apps, and how the order is saved |
| [Search](system/search.md) | finding apps, settings and guides by name |
| [Quick Controls](system/quick-controls.md) | the six settings behind D |
| [App switcher](system/app-switcher.md) | the strip of open apps |
| [Keys of the system](system/keys.md) | Esc and Tab, screenshots, help, and every key that works everywhere |
| [External keyboards](system/external-keyboards.md) | keyboards over USB and Bluetooth |
| [The screen, the lock and the battery](system/screen.md) | when the screen goes dark, the lock screen, a low battery |
| [The password](system/password.md) | how an app asks for it, and what runs as root |
| [Sound, light, radios and power](system/sound-light-radios.md) | volume, brightness, Wi-Fi, Bluetooth, and the 5 V for caps |
| [Chinese input](system/chinese-input.md) | Pinyin, and the program that finds the words |
| [First start](system/first-start.md) | the greeting, the keyboard lessons and the tour |
| [OS setup](system/os-setup.md) | the screens for a fresh image, simulated so far |
| [The first start in the browser](system/first-start-in-the-browser.md) | the page that shows both without a device |

### Inside

| Page | What it has |
| --- | --- |
| [The kit](system/kit.md) | keys, frames, the event protocol, the render scale and the font |
| [How apps run](system/running-apps.md) | opening, pausing and closing apps, who gets a key, the clipboard |
| [Components](system/components.md) | the parts of a screen, and the rules for their looks and keys |
| [Templates](system/templates.md) | the starter apps and the catalogue of 72 demos |
| [Emulator](system/emulator.md) | what it imitates, its side panel, and the browser pages |
| [Official apps](system/official-apps.md) | how apps from the catalogue of M5Stack run, and how they are removed |
| [The launcher and the package](system/launcher.md) | which launcher starts, and how Qubix OS gets onto the device |

### The device

| Page | What it has |
| --- | --- |
| [The device](hardware.md) | facts about the hardware, each marked as official, checked or to check |
| [Hardware tests](hardware-tests.md) | tests for a person with the device in the hand, and their results |

### The apps

[The design of the apps](apps/README.md) has what they share. Each has a page with what it does, its decisions and how it works:

| Kind | Pages |
| --- | --- |
| System | [Settings](apps/settings.md) · [Files](apps/files.md) · [Terminal](apps/terminal.md) · [Network, SSH and Tailscale](apps/network.md) |
| Radio and hardware | [Keyboard](apps/keyboard.md) · [GPS](apps/gps.md) · [Messages](apps/messages.md) · [Listener](apps/listener.md) · [NFC](apps/nfc.md) · [Infrared](apps/infrared.md) |
| Media | [Music](apps/music.md) · [Camera](apps/camera.md) · [Recorder](apps/recorder.md) · [Scope](apps/scope.md) · [Tracker](apps/tracker.md) |
| Tools | [Store](apps/store.md) · [Calculator](apps/calculator.md) · [Satellites](apps/satellites.md) · [Aircraft](apps/aircraft.md) · [Radio](apps/radio.md) |
| Code | [Editor](apps/editor.md) · [Python, OCaml, Rust and Go](apps/code.md) |
| Games and demos | [Trace, Bank Shot, Key Lab and the demos](apps/games.md) |

Next: [Build and test](build.md). Back to [all documents](../README.md).
