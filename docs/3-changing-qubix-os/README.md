# Changing Qubix OS

These pages are for people who want to change Qubix OS itself. To write an app, start at [Making Apps](../2-making-apps/README.md) instead.

## The Parts

| Part | What It Does | Where | Language |
| --- | --- | --- | --- |
| **The System** | It has Home, Search, the lock screen and the App Switcher. It opens and closes the apps. | [system](../../system) | Zig |
| **The Apps** | Each is a program of its own. | [apps](../../apps) | Zig and Rust |
| **The Kit** | It is the library that draws every screen and reads the keys, for the system and for all apps. | [kit](../../kit) | Zig, with Bindings for C++, Rust and OCaml |
| **The Emulator** | It shows the device in a window on your computer. | [emulator](../../emulator) | Rust |
| **The Package** | It installs Qubix OS on the device, beside the stock launcher. | [packaging](../../packaging) | sh and systemd |
| **`./qubix`** | It makes apps, and sends Qubix OS and apps to the device. | [scripts/qubix](../../scripts/qubix) | OCaml |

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

3. Close the emulator. Open [system/search.zig](../../system/search.zig) and look for `Nothing has this in its name.`. It is there twice, in the view of Search, and further down in a test that draws the same screen another way. Write other words in both.
4. Run `zig build` in the folder of the repository, and then `cargo run` in `emulator` again. Press Space and type `zzz`. You see your words.
5. Run `zig build test` in the folder of the repository. It compares screens with saved pictures, so it now says that `search-nothing` differs, and saves the new one in `zig-out/snapshots`.
6. When you want to keep a change like this, run `zig build snapshots`, and look at the new pictures in `system/snapshots`.

To try it on a device, `./qubix push` sends a [test copy](../2-making-apps/06-qubix-command.md#send-a-test-copy), which leaves an installed Qubix OS alone.

Before you commit, read [AGENTS.md](../../AGENTS.md), which has the rules for code and commits. They hold for people too.

## All Pages

### Start Here

| Page | What It Has |
| --- | --- |
| [Build and Test](1-build-and-test.md) | It has every way to build and test, and says what was tested where. |
| [Design Principles](2-design-principles.md) | It says how Qubix OS looks and behaves, and has the themes and their colours. |
| [Writing Documents](8-writing-documents.md) | It says how these pages are ordered and written. |
| [Plan](7-plan.md) | It says what comes next, and what is done. |
| [Release Checklist](9-release-checklist.md) | It has the steps for publishing a version. |

### What the User Sees

| Page | What It Has |
| --- | --- |
| [Home Screen](3-system/01-home-screen.md) | It is about tiles, pages, the menu of a tile, All Apps, and how the order is saved. |
| [Search](3-system/02-search.md) | It is about finding apps, settings and guides by name. |
| [Quick Controls](3-system/03-quick-controls.md) | It is about the six settings behind D. |
| [App Switcher](3-system/04-app-switcher.md) | It is about the strip of open apps. |
| [System Keys](3-system/05-system-keys.md) | It has Esc and Tab, screenshots, help, and every key that works everywhere. |
| [External Keyboards](3-system/06-external-keyboards.md) | It is about keyboards over USB and Bluetooth. |
| [Screen, Lock and Battery](3-system/07-screen-lock-and-battery.md) | It says when the screen goes dark, and covers the lock screen and a low battery. |
| [Password Prompt](3-system/08-password-prompt.md) | It says how an app asks for the password, and what runs as root. |
| [Sound, Light, Radios and Power](3-system/09-sound-light-and-radios.md) | It is about volume, brightness, Wi-Fi, Bluetooth, and the 5 V for caps. |
| [Chinese Input](3-system/10-chinese-input.md) | It is about Pinyin, and the program that finds the words. |
| [First Start](3-system/11-first-start.md) | It has the greeting, the keyboard lessons and the tour. |
| [OS Setup](3-system/12-os-setup.md) | It has the screens for a fresh image, which are simulated so far. |
| [First Start in the Browser](3-system/13-first-start-in-the-browser.md) | It is about the page that shows both without a device. |

### Inside

| Page | What It Has |
| --- | --- |
| [The Kit](3-system/14-kit.md) | It is about keys, frames, the event protocol, the render scale and the font. |
| [How Apps Run](3-system/15-how-apps-run.md) | It is about opening, pausing and closing apps, who gets a key, and the clipboard. |
| [Components](3-system/16-components.md) | It has the parts of a screen, and the rules for their looks and keys. |
| [App Templates](3-system/17-app-templates.md) | It has the starter apps and the catalogue of 72 demos. |
| [Emulator](3-system/18-emulator.md) | It says what the emulator imitates, and has its side panel and the browser pages. |
| [Official Apps](3-system/19-official-apps.md) | It says how apps from the catalogue of M5Stack run, and how they are removed. |
| [Launcher and Package](3-system/20-launcher-and-package.md) | It says which launcher starts, and how Qubix OS gets onto the device. |
| [Updates and Images](3-system/21-updates-and-images.md) | It is about the APT repository, updates, backups, and the plan of an SD card image. |

### The Device

| Page | What It Has |
| --- | --- |
| [The Hardware](5-hardware.md) | It has facts about the hardware, each marked as official, checked or to check. |
| [Hardware Tests](6-hardware-tests.md) | It has tests for a person with the device in the hand, and their results. |

### The Apps

[The Design of the Apps](4-apps/README.md) has what they share. Each has a page with what it does, its decisions and what was tested. A `README.md` beside the code
of each app, such as [that of Messages](../../apps/messages/README.md), explains how the program works:

| Kind | Pages |
| --- | --- |
| System | [Settings](4-apps/01-settings.md) · [Files](4-apps/02-files.md) · [Terminal](4-apps/03-terminal.md) · [Network, SSH and Tailscale](4-apps/04-network-ssh-and-tailscale.md) |
| Radio and Hardware | [Keyboard](4-apps/05-keyboard.md) · [GPS](4-apps/06-gps.md) · [Messages](4-apps/07-messages.md) · [Listener](4-apps/08-listener.md) · [NFC](4-apps/09-nfc.md) · [Infrared](4-apps/10-infrared.md) |
| Media | [Music](4-apps/11-music.md) · [Camera](4-apps/12-camera.md) · [Recorder](4-apps/13-recorder.md) · [Scope](4-apps/14-scope.md) · [Tracker](4-apps/15-tracker.md) |
| Tools | [Store](4-apps/16-store.md) · [Calculator](4-apps/17-calculator.md) · [Satellites](4-apps/18-satellites.md) · [Aircraft](4-apps/19-aircraft.md) · [Radio](4-apps/20-radio.md) |
| Code | [Editor](4-apps/21-editor.md) · [Python, OCaml, Rust and Go](4-apps/22-programming-languages.md) |
| Games and Demos | [The Games and the Demos](4-apps/23-games.md) · [Tank Battle for Two](4-apps/24-tank-battle-for-two.md) |

## All Decisions

Each page has a table with its choices and their reasons. A few rows say that the owner asked for something, but most don't say who decided. These links lead to the tables:

| Area | Decisions |
| --- | --- |
| Screens and Keys | [Home](3-system/01-home-screen.md#decisions) · [Search](3-system/02-search.md#decisions) · [System Keys](3-system/05-system-keys.md#decisions) · [External Keyboards](3-system/06-external-keyboards.md#decisions) · [Lock and Battery](3-system/07-screen-lock-and-battery.md#decisions) · [Password Prompt](3-system/08-password-prompt.md#decisions) · [Sound and Radios](3-system/09-sound-light-and-radios.md#decisions) · [Chinese Input](3-system/10-chinese-input.md#decisions) |
| The First Start | [Lessons and Tour](3-system/11-first-start.md#decisions) · [OS Setup](3-system/12-os-setup.md#decisions) · [In the Browser](3-system/13-first-start-in-the-browser.md#decisions) |
| Inside | [Kit](3-system/14-kit.md#decisions) · [How Apps Run](3-system/15-how-apps-run.md#decisions) · [Components](3-system/16-components.md#decisions) · [Templates](3-system/17-app-templates.md#decisions) · [Emulator](3-system/18-emulator.md#decisions) · [Official Apps](3-system/19-official-apps.md#decisions) · [Launcher and Package](3-system/20-launcher-and-package.md#decisions) · [Updates and Images](3-system/21-updates-and-images.md#decisions) |
| System Apps | [Settings](4-apps/01-settings.md#decisions) · [Files](4-apps/02-files.md#decisions) · [Terminal](4-apps/03-terminal.md#decisions) |
| Hardware Apps | [Keyboard](4-apps/05-keyboard.md#decisions) · [GPS](4-apps/06-gps.md#decisions) · [Messages](4-apps/07-messages.md#decisions) · [Listener](4-apps/08-listener.md#decisions) · [NFC](4-apps/09-nfc.md#decisions) · [Infrared](4-apps/10-infrared.md#decisions) |
| Media Apps | [Music](4-apps/11-music.md#decisions) · [Camera](4-apps/12-camera.md#decisions) · [Recorder](4-apps/13-recorder.md#decisions) · [Scope](4-apps/14-scope.md#decisions) · [Tracker](4-apps/15-tracker.md#decisions) |
| Tools and Code | [Store](4-apps/16-store.md#decisions) · [Calculator](4-apps/17-calculator.md#decisions) · [Satellites](4-apps/18-satellites.md#decisions) · [Aircraft](4-apps/19-aircraft.md#decisions) · [Radio](4-apps/20-radio.md#decisions) · [Editor](4-apps/21-editor.md#decisions) · [Programming Languages](4-apps/22-programming-languages.md#decisions) |
| Documents | [Writing Documents](8-writing-documents.md#decisions) |

**Next:** [Build and Test](1-build-and-test.md) · **Back:** [Documents](../README.md)
