# The ./qubix command

`./qubix` creates apps, runs them in the emulator, and puts Qubix OS and your apps on a
CardputerZero. It is for people who build apps or try Qubix OS from this repository. To learn how
to use the device itself, read [Using Qubix OS](user-guide.md).

**On this page:** [which command do I need?](#which-command-do-i-need) · [what it needs](#what-it-needs) · [every command](#every-command) ·
[try the emulator](#try-qubix-os-in-the-emulator) · [make an app](#make-an-app) ·
[install an app](#install-an-app) · [test](#run-an-apps-tests) ·
[check](#check-an-app-before-you-share-it) · [compare](#compare-apps) ·
[send a test copy](#send-a-test-copy) ·
[make the Debian package](#make-the-debian-package) ·
[check the device from your computer](#check-the-device-from-your-computer) ·
[where files go](#where-files-go) · [environment variables](#environment-variables) ·
[troubleshooting](#troubleshooting)

## Which command do I need?

| I want to | Command | What is on the device then |
| --- | --- | --- |
| **use Qubix OS**, or update it | `./qubix package --install` | Qubix OS. It stays |
| **add an app that I wrote** | `./qubix install --device my-app` | the app, on Home of that Qubix OS |
| **try a change to Qubix OS itself** | `./qubix push`, then `./qubix stop` | a test copy, until you stop it |
| **try things without a device** | `./qubix run my-app` | nothing: this is the emulator on your computer |

If you only write apps, you need the first two and never the test copy. The names, wherever these guides use them:

| Name | Where it is | What it is |
| --- | --- | --- |
| **Qubix OS** | on the device | the one you use. It is installed from the package, stays there and can start with the device |
| **test copy** | on the device, in the folder `~/qubix-dev` | a second Qubix OS that a developer sends over with `./qubix push` to try a change. It has its own apps, settings and files. When it stops, what was open before comes back |
| **emulator** | on your computer | a window that imitates the device. It puts nothing on the device |

Only one of them has the screen at a time. If Qubix OS isn't installed, the test copy is the only one on the device, and your
apps go there.

## What it needs

| For | You need |
| --- | --- |
| every command | OCaml 5 with dune |
| building Qubix OS, and apps in any language | Zig 0.17 |
| the emulator, and apps in Rust | Rust through rustup |
| a Rust app on the device | `rustup target add aarch64-unknown-linux-gnu` |
| the commands for the device | `adb` and a USB-C data cable |

[Building](building.md#what-you-need) has the commands to install them on macOS, Linux and Windows.

Run `./qubix` in the folder of the repository. From another folder, give its path, such as `../qubix`. The first
run compiles the command itself, which takes a few seconds. Dune 3.17, as in Debian 13, also prints two
lines with `Entering directory` and `Leaving directory` each time.

ADB, the Android Debug Bridge, runs commands on the device and copies files to it. The stock image
of the CardputerZero has it. Switch ADB on in the Settings of the device, set the side switch to **Slave**, connect
the right USB-C port, and check that `adb devices` lists it.

## Every command

| Command | What it does | Works on |
| --- | --- | --- |
| `./qubix new <language> <app>` | creates a small app with a test, in `zig`, `cpp`, `rust` or `ocaml` | computer |
| `./qubix new <language> <app> --catalogue` | creates the catalogue of 72 demos instead | computer |
| `./qubix run <app>` | installs the app and opens it from Home in the emulator | computer |
| `./qubix test <app>` | runs the app's tests | computer |
| `./qubix check <app>` | looks through the app before you share it, and packs it for the Store | computer |
| `./qubix install <app>` | builds the app and puts it on Home in the emulator | computer |
| `./qubix install --device <app>` | builds the app and puts it on Home on the device | device |
| `./qubix uninstall <name>` | takes an installed app off Home in the emulator | computer |
| `./qubix uninstall --device <name>` | takes an installed app off Home on the device | device |
| `./qubix apps` | lists the apps installed for the emulator | computer |
| `./qubix apps --device` | lists the apps installed on the device | device |
| `./qubix compare <app> <app>…` | checks that apps draw the same frames after the same keys | computer |
| `./qubix package` | builds Qubix OS as a Debian package to install on the device | computer |
| `./qubix package --install` | the same, and installs it on the device over USB | device |
| `./qubix push` | builds Qubix OS, sends it to the device as a [test copy](#which-command-do-i-need) and opens it | device |
| `./qubix push <app>` | the same, with this app open | device |
| `./qubix stop` | quits Qubix OS on the device; the stock launcher comes back | device |
| `./qubix log` | shows the log of Qubix OS on the device | device |
| `./qubix key <key>…` | presses keys on the device | device |
| `./qubix screenshot [<file>]` | saves the device's screen as a PNG | device |
| `./qubix`, `./qubix help` | lists the commands | computer |

`<app>` is the name of a folder in `apps/`, such as `my-app`, or a path with a slash to a folder
anywhere else, such as `./my-app` or `~/code/my-app`. `<name>` is the name in the app's
`app.conf`, which is also the name on its tile.

A command that fails says why on standard error and ends with exit status 1.

The outputs below are real. The home folders in them are examples: `/home/ada`.

## Try Qubix OS in the emulator

This needs only Zig and Rust. The first build takes a few minutes.
[Desktop builds](building.md#desktop-builds) has more ways to build and run it.

```sh
zig build
cd emulator
cargo run
```

![The emulator with the home screen](pictures/emulator.png)

Type on your keyboard, or click the keys of the device. **fn**, **sym** and the other modifiers
wait for the next key: click **fn**, then **H**, for the help. Right-click the device for the
[side panel](how-it-works.md#the-side-panel). [Using Qubix OS](user-guide.md) explains the screens
and keys.

An app in the emulator is a normal program on your computer. Files, Editor, Terminal and the
others work with your real home folder. To keep them out of it, give them another one:

```sh
mkdir -p /tmp/qubix-home
QUBIX_HOME=/tmp/qubix-home cargo run
```

## Make an app

```console
$ ./qubix new zig my-app
Created /home/ada/qubix-os/apps/my-app, a Counter app.
Its screen is src/screens/counter.zig. Try it: ./qubix run my-app, then ./qubix test my-app
```

Run it:

```sh
./qubix run my-app
```

This builds the app, installs it for the emulator, builds Qubix OS and opens the emulator with your
app in front. After an edit, run the command again.

A name has up to 32 lowercase letters, digits and hyphens, and starts with a letter. An app made
outside `apps/` still takes the kit from this repository, so don't move either of them.

[Making apps](make-apps.md) explains the files of the new app and how to go on from there.

## Install an app

**In the emulator.** `install` does what `run` does without opening the emulator.

```console
$ ./qubix install my-app
Installed my-app in /home/ada/.local/share/qubix/apps/my-app. Home shows it after the built-in pages.
$ ./qubix apps
Installed for the emulator, in /home/ada/.local/share/qubix/apps:
  my-app
$ ./qubix uninstall my-app
Uninstalled my-app.
```

**On the device.** Add `--device`. There must be a Qubix OS on the device already:
[installed](install.md), or a [test copy](#send-a-test-copy). `install --device`
builds and sends only this app, which is much faster than a push. It doesn't stop Qubix or the
app you have open there.

```console
$ ./qubix install --device my-app
Installed my-app on the device. Qubix is running there: open any app and leave it, and Home shows the new one after the built-in pages.
$ ./qubix apps --device
Installed on the device, in /home/ada/qubix-dev/home/.local/share/qubix/apps:
  my-app
$ ./qubix uninstall --device my-app
Uninstalled my-app from the device. A running Home drops it when you open any app and leave it.
```

- **Which one gets the app?** The one that you use at the moment. While a test copy runs, the app goes there. Otherwise it goes
  to the installed Qubix OS. `uninstall --device` and `apps --device` choose the same way, and `apps --device` shows the folder.
- **When Home shows it.** Home reads the installed apps when Qubix starts and each time an app
  leaves the screen. A Home that just sits there doesn't notice a new one: open any app and press
  Esc.
- **A new version.** Install it again. The new files take the place of the old ones only once all
  of them have arrived, so a failed copy keeps the old app. An app that is open keeps running as it
  was: close it in the [app switcher](user-guide.md#switch-between-apps) with Fn+Tab and Backspace,
  then open it again.
- **Languages.** Zig, C++ and Rust apps run on the device. OCaml apps have no build for it yet.
- **Built-in apps** come with `push`, not with `install --device`. After a change to Calculator,
  use `./qubix push calculator`.

## Run an app's tests

```console
$ ./qubix test my-app
All tests passed.
```

This runs the app's unit tests, then starts the app without a screen and presses a few keys.

## Check an app before you share it

```console
$ ./qubix check my-app
correct  app.conf needs these lines, with your own text: version = 1.0.0 | summary = What the app does, in a sentence. | author = Ada | licence = Apache-2.0
correct  the icon is still the one of the example. Draw your own in icon.txt.
correct  README.md still describes the example. Say what your app does, its keys and what it needs.
correct  there is no LICENSE file. Without one nobody may share or change the app.
ok       no key, address or home folder is in the files

Not ready: 4 to correct. The tests and the build come after that.
```

`check` changes nothing in your files. Each line says what it found:

| Word | What it means |
| --- | --- |
| `ok` | this is fine |
| `correct` | the app can't go into the Store like this |
| `look` | something may be private, such as an e-mail address, an address of your network or your home folder. Decide yourself. It doesn't stop the check |

When nothing is left to correct, it runs the app's tests, builds the app for the device and packs it. Then it
lists what only a person can judge, such as whether the app reads well in both themes.

**The package** is in the app's folder, in `zig-out/store`: a small store with this one app. `index` has what the
Store shows, and `packages` the app itself. Try it as the Store would show it:

```sh
cd emulator
QUBIX_STORE=../apps/my-app/zig-out/store cargo run
```

Open the Store and press Tab for `store / qubix`. Installing it there works, but the program in it is for the
device and doesn't start on a computer.

- **More lines for app.conf:** `title` is the name that the Store shows. Without it, `my-app` is `My App`.
- **An update** needs a higher `version`.
- **OCaml apps** can't be packed yet, because they have no build for the device.
- **There is no Qubix server yet**, so the package stays with you. To add the app to a store of your own, copy its block
  from `index` into that store's `index`, and the package beside it.
- **`code`** is the share code that people type in the Store to find the app. `check` makes it from the first eight letters of
  the name. If two apps have the same one, change it in `index`.

## Compare apps

`compare` runs the same keys in two or more apps and compares every frame with the first app's. It
is how the [templates](how-it-works.md#apps-from-a-template) stay the same in all four languages.

```console
$ ./qubix compare templates/starter/zig templates/starter/rust
4 runs, 96 frames: all the same.
```

It works for the catalogues and the Counter starters. `--only Name,Name` picks demos of a
catalogue, and `--fuzz 100` presses random keys in 100 runs instead. When frames differ, it names
the runs and the folder with the pictures.

## Send a test copy

This sends a [test copy](#which-command-do-i-need) and opens it. To keep Qubix OS on the device, [install it](install.md).

```console
$ ./qubix push
A test copy of Qubix OS runs on the device, from ~/qubix-dev. ./qubix log shows its log, ./qubix screenshot takes a picture, ./qubix stop ends it, and the launcher from before comes back.
```

`push` builds Qubix OS and all its apps for the device, copies the files that changed, stops the
stock launcher and starts Qubix in its place. The first build takes several minutes; later ones
only build what changed. Qubix keeps running after you unplug the cable.

Give an app to open it at once: a built-in one, such as `./qubix push calculator`, or your own,
such as `./qubix push my-app`, which is installed on the way. The greeting and the tour's offer
are skipped then.

Go back to the stock launcher:

```console
$ ./qubix stop
Stopped Qubix. The launcher from before comes back.
```

The stock launcher also comes back by itself if Qubix crashes. After a restart of the device it
starts as always, because `push` doesn't change what starts at boot. Run `./qubix push` again to
open Qubix.

### What push changes on the device

- It leaves an installed Qubix OS and its files alone.
- It writes only into the folder `qubix-dev` in the user's home folder.
- It stops the launcher that runs, the stock one or the installed Qubix OS, and starts it again afterwards.
- It never changes the stock launcher's files, the default launcher, system settings or packages.

Apps can do more once you use them: Files deletes what you tell it to, and Terminal runs any
command.

To remove the test copy from the device, stop it and delete its folder. **This also deletes the
recordings, photos and settings that you made in the test copy**, because they are in there too.

```sh
./qubix stop
adb shell rm -r /home/ada/qubix-dev    # with the home folder of your user
```

## Make the Debian package

```console
$ ./qubix package
/home/ada/qubix-os/zig-out/package/qubix-os_0.1.0_arm64.deb, 3 MB.
On the device: sudo apt install ./qubix-os_0.1.0_arm64.deb
Or over USB, all in one: ./qubix package --install
```

`./qubix package --install` makes the package, copies it to the device over USB and installs it there. Use the same command for
an update. This is the way to put Qubix OS on the device so that it stays; `./qubix push` only sends a
[test copy](#which-command-do-i-need).

The package installs beside the stock launcher, and either
one can start with the device. [Installing Qubix OS](install.md) has the steps. The command needs `xz`, and builds without
connecting to a device. `push` still works on a device that has the package: while the test copy runs, the installed Qubix OS is closed,
and it opens again afterwards.

## Check the device from your computer

**The log.** What Qubix and its apps reported: the installed Qubix OS while it runs, or else the last start of the test copy.

```sh
./qubix log
```

**A screenshot.** Without a file name, the picture goes into the temporary folder of your computer,
so that one with private details doesn't land in the repository by accident.

```console
$ ./qubix screenshot home.png
/home/ada/qubix-os/home.png
```

**Keys.** `key` presses keys one after another, as if you pressed them on the device. It prints
nothing when all went well.

```sh
./qubix key space c a l enter    # search for "cal" and open the first result
./qubix key ctrl+c               # keys together
./qubix key esc:3200             # hold Esc for 3.2 seconds, which goes Home
./qubix key fn+h                 # the help of the screen
```

Letters, digits and symbols go by themselves; quote those that your shell reads, such as `'&'`. The other names are
`esc`, `tab`, `enter`, `space`, `backspace`, `up`, `down`, `left`, `right`, `home`, `end`, `pgup`,
`pgdn`, `delete`, `help`, `f1` to `f10`, `ctrl`, `shift`, `alt`, `sym` and `fn`. The keys go to the program on the screen. If that isn't
Qubix, the command refuses, unless you add `--any`.

## Where files go

**On your computer:**

| Folder | What is in it |
| --- | --- |
| `apps/<app>` | the app you created. Git doesn't ignore it: commit it or keep it elsewhere |
| `apps/<app>/zig-out` | its built programs: `bin` for your computer, `device` for the CardputerZero |
| `zig-out/bin`, `zig-out/device/bin` | Qubix OS and its apps, for your computer and for the device |
| `~/.local/share/qubix/apps/<name>` | an app installed for the emulator: `app`, `app.conf` and `icon.txt` |
| the temporary folder | screenshots without a name, and the pictures of a failed `compare` |

**On the device**, for a test copy all in `~/qubix-dev`:

| Path | What it is |
| --- | --- |
| `bin/` | Qubix OS and its built-in apps |
| `home/` | the home folder of the Qubix apps: your documents, recordings, photos and settings |
| `home/.local/share/qubix/apps/<name>` | an installed app |
| `qubix.log` | the log |
| `device.sh` | the script that starts and stops Qubix |
| `stock-unit` | the name of the stock launcher's service, to start it again |
| `setup-done.conf` | written by `push <app>`, to skip the greeting |
| `incoming/` | an app while it is copied |

So where [Using Qubix OS](user-guide.md) says `~/recordings`, a test copy uses
`~/qubix-dev/home/recordings`, and its programs, such as `qubix-gps`, are in `~/qubix-dev/bin`. Commands that you type in Terminal still see the user's own home
folder in `$HOME`.

## Environment variables

| Variable | What it changes |
| --- | --- |
| `QUBIX_APPS` | the folder of installed apps, for `install`, `uninstall`, `apps`, `run` and the emulator |
| `ANDROID_SERIAL` | which device `adb` uses when there are several |
| `QUBIX_HOME` | another home folder for the apps in the emulator |
| `QUBIX_SETUP` | the file that remembers the greeting and the tour. The emulator shows them only when it is set |

`run` and `push` set `QUBIX_OPEN` themselves, to the app that opens first, and `push` sets
`QUBIX_HOME`, `QUBIX_APPS` and `QUBIX_SETUP` on the device.

**Sample hardware.** The emulator has no radio, GPS or NFC reader. These variables give the apps
samples to work with. Paths count from `emulator/`, with `cargo run` and with `./qubix run`.

| App | Try |
| --- | --- |
| GPS | `QUBIX_GPS=../apps/gps/src/walk.nmea` |
| Messages | `QUBIX_LORA_SIM=peer`, and for voice `QUBIX_AUDIO_IN=` with a WAV file of speech. It needs [codec2](how-it-works.md#voice-in-messages) |
| Listener | `QUBIX_RADIO=../apps/listener/src/sample.rec` |
| NFC | `QUBIX_NFC_SIM=../apps/nfc/sample/tags` and `QUBIX_MUSIC=../apps/nfc/sample/music` |
| Infrared | `QUBIX_IR_SIM=../apps/infrared/src/remote.ir` |
| Recorder, Scope | `QUBIX_AUDIO_IN=tone:440` |
| Music | `QUBIX_MUSIC=` and a folder of songs. An empty folder gives invented songs |
| Satellites, Aircraft | nothing: they show invented satellites and aircraft until there is real data |
| Radio | nothing: it plays an invented band, with tones instead of music |
| Network | `QUBIX_LINUX_ROOT=../apps/network/sample` |
| Tailscale | `QUBIX_TAILSCALE_SAMPLE=../apps/tailscale/sample` |
| Store | `QUBIX_STORE=../apps/store/sample/store` |

For example:

```sh
cd emulator
QUBIX_GPS=../apps/gps/src/walk.nmea QUBIX_LORA_SIM=peer cargo run
```

## Troubleshooting

| It says | Do this |
| --- | --- |
| `dune: not found` | Install [OCaml and dune](building.md#what-you-need). If opam has them, run `eval $(opam env)` in this shell. |
| `adb isn't on this computer's PATH.` | Install Android's SDK Platform-Tools, or add their folder to `PATH`. |
| `No device on ADB.` | Set the side switch to **Slave**, connect the right USB-C port with a data cable, switch ADB on in the Settings of the device, and check `adb devices`. |
| `The device is on ADB, but adb calls it offline.` | Unplug the device, plug it in again and check `adb devices`. The same goes for `unauthorized`. |
| `More than one device is on ADB: …` | Unplug the other one, such as a phone, or name the CardputerZero: `ANDROID_SERIAL=<serial> ./qubix push`. |
| `ANDROID_SERIAL names …, which isn't on ADB.` | Correct the variable, or remove it with `unset ANDROID_SERIAL`. |
| `Qubix isn't on the device yet.` | Run `./qubix push` once, or [install the package](install.md). |
| `Qubix isn't running on the device, so the keys would go to the stock launcher.` | Run `./qubix push` first. |
| `… comes with Qubix OS, so Home has it already.` | Use `./qubix push <app>` to send a change to a built-in app. |
| `OCaml apps have no build for the device yet.` | Use the app in the emulator, or write it in another language. |
| `there is no app in …` | Check the name. A folder outside `apps/` needs a slash, such as `./my-app`. |
| `… has no app.conf` | The folder isn't an app. Create one with `./qubix new`. |
| `app.conf: … is not a valid name` | Use up to 32 lowercase letters, digits and hyphens, starting with a letter. |
| `… already exists` | Choose another name for the new app. |
| `zig build device failed` for a Rust app | Read the error above it. If a target is missing, run `rustup target add aarch64-unknown-linux-gnu`. |

**Home doesn't show an installed app.** Open any app and leave it with Esc. If the tile still
isn't there, look for `left out the app in` in `./qubix log`.

**The device shows the stock launcher after a push.** Qubix ended. `./qubix log` says why in its
last lines, and ends with `qubix-system ended with status` and a number.

---

[README](../README.md#documentation) · [Installing](install.md) · [Using Qubix OS](user-guide.md) · [Building](building.md) · [Making apps](make-apps.md) · **The ./qubix command** · [How it works](how-it-works.md) · [Design](design.md) · [Device](device.md)
