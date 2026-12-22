# Changing Qubix OS

For people who want to change Qubix OS itself. To write an app, start at [Making Apps](../2-making-apps/README.md) instead.

## The Parts

| Part | What It Does | Where | Language |
| --- | --- | --- | --- |
| **The system** | Home, Search, the lock screen, the app switcher. It opens and closes the apps. | [system](../../system) | Zig |
| **The apps** | Each is a program of its own. | [apps](../../apps) | Zig, and one demo in Rust. |
| **The kit** | The library that draws every screen and reads the keys, for the system and for all apps. | [kit](../../kit) | Zig, with bindings for C++, Rust and OCaml. |
| **The emulator** | Shows the device in a window on your computer. | [emulator](../../emulator) | Rust |
| **The package** | Installs Qubix OS on the device, beside the stock launcher. | [packaging](../../packaging) | Sh and systemd. |
| **`./qubix`** | Makes apps, and sends Qubix OS and apps to the device. | [scripts/qubix](../../scripts/qubix) | OCaml |

## How They Work Together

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

An app runs unchanged in the emulator and on the device, because the kit gets its keys and shows its frames in both. [The kit](3-system/14-kit.md#from-a-key-to-a-frame) follows one key all the way.

## Your First Change

1. [Set Up Your Computer](../2-making-apps/01-set-up-your-computer.md) with Zig and Rust, and get the source.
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

To try it on a device, `./qubix push` sends a [test copy](../2-making-apps/06-qubix-command.md#send-a-test-copy), which leaves an installed Qubix OS alone.

Before you commit, read [AGENTS.md](../../AGENTS.md), which has the rules for code and commits. They hold for people too.

## All Pages

### Start Here

| Page | What It Has |
| --- | --- |
| [Build and Test](1-build-and-test.md) | Every way to build and test, and what was tested where. |
| [Design Principles](2-design-principles.md) | How Qubix OS looks and behaves, the themes and their colours. |
| [Writing Documents](8-writing-documents.md) | How these pages are ordered and written. |
| [Plan](7-plan.md) | What comes next, and what is done. |

### What the User Sees

| Page | What It Has |
| --- | --- |
| [Home Screen](3-system/01-home-screen.md) | Tiles, pages, the menu of a tile, All apps, and how the order is saved. |
| [Search](3-system/02-search.md) | Finding apps, settings and guides by name. |
| [Quick Controls](3-system/03-quick-controls.md) | The six settings behind D. |
| [App Switcher](3-system/04-app-switcher.md) | The strip of open apps. |
| [System Keys](3-system/05-system-keys.md) | Esc and Tab, screenshots, help, and every key that works everywhere. |
| [External Keyboards](3-system/06-external-keyboards.md) | Keyboards over USB and Bluetooth. |
| [Screen, Lock and Battery](3-system/07-screen-lock-and-battery.md) | When the screen goes dark, the lock screen, a low battery. |
| [Password Prompt](3-system/08-password-prompt.md) | How an app asks for it, and what runs as root. |
| [Sound, Light, Radios and Power](3-system/09-sound-light-and-radios.md) | Volume, brightness, Wi-Fi, Bluetooth, and the 5 V for caps. |
| [Chinese Input](3-system/10-chinese-input.md) | Pinyin, and the program that finds the words. |
| [First Start](3-system/11-first-start.md) | The greeting, the keyboard lessons and the tour. |
| [OS Setup](3-system/12-os-setup.md) | The screens for a fresh image, simulated so far. |
| [First Start in the Browser](3-system/13-first-start-in-the-browser.md) | The page that shows both without a device. |

### Inside

| Page | What It Has |
| --- | --- |
| [The Kit](3-system/14-kit.md) | Keys, frames, the event protocol, the render scale and the font. |
| [How Apps Run](3-system/15-how-apps-run.md) | Opening, pausing and closing apps, who gets a key, the clipboard. |
| [Components](3-system/16-components.md) | The parts of a screen, and the rules for their looks and keys. |
| [App Templates](3-system/17-app-templates.md) | The starter apps and the catalogue of 72 demos. |
| [Emulator](3-system/18-emulator.md) | What it imitates, its side panel, and the browser pages. |
| [Official Apps](3-system/19-official-apps.md) | How apps from the catalogue of M5Stack run, and how they are removed. |
| [Launcher and Package](3-system/20-launcher-and-package.md) | Which launcher starts, and how Qubix OS gets onto the device. |

### The Device

| Page | What It Has |
| --- | --- |
| [The Hardware](5-hardware.md) | Facts about the hardware, each marked as official, checked or to check. |
| [Hardware Tests](6-hardware-tests.md) | Tests for a person with the device in the hand, and their results. |

### The Apps

[The Design of the Apps](4-apps/README.md) has what they share. Each has a page with what it does, its decisions and how it works:

| Kind | Pages |
| --- | --- |
| System | [Settings](4-apps/01-settings.md) · [Files](4-apps/02-files.md) · [Terminal](4-apps/03-terminal.md) · [Network, SSH and Tailscale](4-apps/04-network-ssh-and-tailscale.md) |
| Radio and Hardware | [Keyboard](4-apps/05-keyboard.md) · [GPS](4-apps/06-gps.md) · [Messages](4-apps/07-messages.md) · [Listener](4-apps/08-listener.md) · [NFC](4-apps/09-nfc.md) · [Infrared](4-apps/10-infrared.md) |
| Media | [Music](4-apps/11-music.md) · [Camera](4-apps/12-camera.md) · [Recorder](4-apps/13-recorder.md) · [Scope](4-apps/14-scope.md) · [Tracker](4-apps/15-tracker.md) |
| Tools | [Store](4-apps/16-store.md) · [Calculator](4-apps/17-calculator.md) · [Satellites](4-apps/18-satellites.md) · [Aircraft](4-apps/19-aircraft.md) · [Radio](4-apps/20-radio.md) |
| Code | [Editor](4-apps/21-editor.md) · [Python, OCaml, Rust and Go](4-apps/22-programming-languages.md) |
| Games and Demos | [Trace, Bank Shot, Key Lab and the demos](4-apps/23-games.md) |

**Next:** [Build and Test](1-build-and-test.md) · **Back:** [Documents](../README.md)
