# The ./qubix command

`./qubix` makes apps, runs them in the emulator, and puts Qubix OS and your apps on a CardputerZero.
This page has every command, with what it prints. To learn how to use the device itself, read
[Use Qubix OS](../use/README.md).

## Which command do I need?

| I want to | Command | What is on the device then |
| --- | --- | --- |
| **make an app** | `./qubix new zig my-app` | nothing: the app is on your computer |
| **try it without a device** | `./qubix run my-app` | nothing: this is the emulator on your computer |
| **put my app on the device** | `./qubix install --device my-app` | the app, on Home of the Qubix OS there |
| **use Qubix OS**, or update it | `./qubix package --install` | Qubix OS. It stays |
| **try a change to Qubix OS itself** | `./qubix push`, then `./qubix stop` | a test copy, until you stop it |

**A test copy** is a second Qubix OS on the device, in the folder `~/qubix-dev`. It has its own
apps, settings and files, and leaves the installed Qubix OS alone. If you only write apps, you never
need it. Only one of the two has the screen at a time.

## What it needs

| For | You need |
| --- | --- |
| every command | OCaml 5 with dune |
| building Qubix OS, and apps in any language | Zig 0.17 |
| the emulator, and apps in Rust | Rust through rustup |
| a Rust app on the device | `rustup target add aarch64-unknown-linux-gnu` |
| the commands for the device | `adb` and a USB-C data cable |
| `package` | `xz` |

[Set up your computer](set-up.md#what-you-need) has the commands to install them.

Run `./qubix` in the folder of the repository. From another folder, give its path, such as
`../qubix`. The first run builds the command itself, which takes a few seconds. Dune 3.17, as in
Debian 13, also prints two lines with `Entering directory` and `Leaving directory` each time.

**To connect the device,** switch ADB on in its Settings, set the side switch to **Slave**, connect
the right USB-C port, and check that `adb devices` lists it.

## Every command

| Command | What it does | Works on |
| --- | --- | --- |
| `./qubix new <language> <app>` | makes a small app with tests, in `zig`, `cpp`, `rust` or `ocaml` | computer |
| `./qubix new <language> <app> --catalogue` | makes [the catalogue](catalogue.md) of 72 demos instead | computer |
| `./qubix run <app>` | installs the app and opens it in the emulator | computer |
| `./qubix test <app>` | runs the app's tests | computer |
| `./qubix check <app>` | looks through the app [before you share it](share.md#check-an-app-before-you-share-it), and packs it for the Store | computer |
| `./qubix install <app>` | builds the app and puts it on Home in the emulator | computer |
| `./qubix install --device <app>` | builds the app and puts it on Home on the device | device |
| `./qubix uninstall <name>` | takes an installed app off Home in the emulator | computer |
| `./qubix uninstall --device <name>` | takes an installed app off Home on the device | device |
| `./qubix apps` | lists the apps installed for the emulator | computer |
| `./qubix apps --device` | lists the apps installed on the device | device |
| `./qubix compare <app> <app>…` | checks that apps draw the same frames after the same keys | computer |
| `./qubix package` | builds Qubix OS as a Debian package | computer |
| `./qubix package --install` | the same, and installs it on the device over USB | device |
| `./qubix push` | builds Qubix OS, sends it to the device as a [test copy](#which-command-do-i-need) and opens it | device |
| `./qubix push <app>` | the same, with this app open | device |
| `./qubix stop` | ends the test copy. The launcher from before comes back | device |
| `./qubix log` | shows the log of Qubix OS on the device | device |
| `./qubix key <key>…` | presses keys on the device | device |
| `./qubix screenshot [<file>]` | saves the device's screen as a PNG | device |
| `./qubix`, `./qubix help` | lists the commands | computer |

- **`<app>`** is the name of a folder in `apps/`, such as `my-app`, or a path with a slash to a
  folder anywhere else, such as `./my-app` or `~/code/my-app`.
- **`<name>`** is the name in the app's `app.conf`, which is also the name on its tile.
- A command that fails says why and ends with exit status 1.

In the outputs below, `/home/ada` stands for a home folder.

## Make an app

```console
$ ./qubix new zig my-app
Created /home/ada/qubix-os/apps/my-app, a Counter app.
Its screen is src/screens/counter.zig. Try it: ./qubix run my-app, then ./qubix test my-app
```

`new` never changes a folder that is there already. [Your first app](first-app.md) shows how to go
on.

## Run an app

```sh
./qubix run my-app
```

This builds the app, installs it for the emulator, builds Qubix OS and opens the emulator with your
app in front. After a change to your app, run it again.

## Try Qubix OS in the emulator

This opens Qubix OS without an app of yours. It needs only Zig and Rust. The first build takes a few
minutes.

```sh
zig build
cd emulator
cargo run
```

![The emulator with the home screen](../pictures/emulator.png)

**Type** on your keyboard, or click the keys of the device. **fn**, **sym** and the other modifiers
wait for the next key: click **fn**, then press H, for the help. Right-click the device for the
[side panel](../develop/system/emulator.md#the-side-panel).
[Desktop builds](../develop/build.md#desktop-builds) has more ways to build and run it.

**Your real files.** An app in the emulator is a normal program on your computer. Files, Editor,
Terminal and the others work with your real home folder. To keep them out of it, give them another
one:

```sh
mkdir -p /tmp/qubix-home
QUBIX_HOME=/tmp/qubix-home cargo run
```

## Install an app

**In the emulator,** `install` does what `run` does without opening the emulator.

```console
$ ./qubix install my-app
Installed my-app in /home/ada/.local/share/qubix/apps/my-app. Home shows it after the built-in pages.
$ ./qubix apps
Installed for the emulator, in /home/ada/.local/share/qubix/apps:
  my-app
$ ./qubix uninstall my-app
Uninstalled my-app.
```

**On the device,** add `--device`. Qubix OS must be there already: see
[Installing Qubix OS](../use/install.md). This sends only your app, and stops neither Qubix OS nor
the app that you have open there.

```console
$ ./qubix install --device my-app
Installed my-app on the device. Qubix is running there: open any app and leave it, and Home shows the new one after the built-in pages.
$ ./qubix apps --device
Installed on the device, in /home/ada/.local/share/qubix/apps:
  my-app
$ ./qubix uninstall --device my-app
Uninstalled my-app from the device. A running Home drops it when you open any app and leave it.
```

- **When Home shows it.** Home reads the installed apps when Qubix OS starts and each time an app
  leaves the screen. So open any app and press Esc.
- **A new version.** Install it again. The new files take the place of the old ones only when all of
  them have arrived. An app that is open keeps running as it was: close it in the
  [app switcher](../use/home.md#switch-between-apps) with Fn+Tab and Backspace, then open it again.
- **With a test copy.** While one runs, the app goes there. Otherwise it goes to the installed Qubix
  OS, or to the test copy if there is no other. `uninstall` and `apps` choose the same way, and
  `apps --device` shows the folder.
- **Languages.** Zig, C++ and Rust apps run on the device. OCaml apps have no build for it yet.
- **Built-in apps** come with Qubix OS. To try a change to Calculator, use
  `./qubix push calculator`.

## Run an app's tests

```console
$ ./qubix test my-app
All tests passed.
```

This runs the app's tests, then starts the app without a screen and presses a few keys.

## Compare apps

`compare` runs the same keys in two or more apps and compares every frame with the first app's. So
the starters and the catalogues stay the same in all four languages.

```console
$ ./qubix compare templates/starter/zig templates/starter/rust
4 runs, 96 frames: all the same.
```

It works for the catalogues and for the Counter starters, in both themes, at the size of the device
and four times as large.

| Option | What it does |
| --- | --- |
| `--only Name,Name` | only these demos of a catalogue |
| `--fuzz 100` | random keys in 100 runs instead |

When frames differ, it names the runs and the folder with the pictures.

## Put Qubix OS on the device

```sh
./qubix package --install
```

This makes the Debian package, copies it to the device over USB and installs it there. Use the same
command for an update. Qubix OS stays there beside the stock launcher.
[Installing Qubix OS](../use/install.md) has the steps on the device.

Without `--install` you get only the file, and need no device:

```console
$ ./qubix package
/home/ada/qubix-os/zig-out/package/qubix-os_0.1.0_arm64.deb, 3 MB.
On the device: sudo apt install ./qubix-os_0.1.0_arm64.deb
Or over USB, all in one: ./qubix package --install
```

## Send a test copy

This is for a change to Qubix OS itself.

```console
$ ./qubix push
A test copy of Qubix OS runs on the device, from ~/qubix-dev. ./qubix log shows its log, ./qubix screenshot takes a picture, ./qubix stop ends it, and the launcher from before comes back.
$ ./qubix stop
Stopped Qubix. The launcher from before comes back.
```

`push` builds Qubix OS and all its apps for the device, copies the files that changed, stops the
launcher that runs, and starts the test copy in its place. The first build takes several minutes.
The test copy keeps running after you unplug the cable.

**With an app open.** `./qubix push calculator` opens a built-in app at once. `./qubix push my-app`
installs your own in the test copy and opens it. The greeting and the offer of the tour are left out
then.

**The launcher from before** is the stock one, or your installed Qubix OS. It also comes back when
the test copy crashes, and after a restart of the device.

**What `push` changes on the device:**

- It writes only into the folder `qubix-dev` in the user's home folder.
- It leaves an installed Qubix OS and its files alone, and also the files of the stock launcher, the
  default launcher, the settings of the system and its packages.
- Apps can do more once you use them: Files deletes what you tell it to, and Terminal runs any
  command.

**To take your files along,** such as recordings from the test copy, copy them into your own home folder first. A file that is
there already stays as it is:

```sh
adb shell "su - ada -c 'cp -an ~/qubix-dev/home/. ~/'"    # with the name of your user
```

**To remove the test copy,** stop it and delete its folder. **This also deletes the recordings,
photos and settings that you made in the test copy.**

```sh
./qubix stop
adb shell rm -r /home/ada/qubix-dev    # with the home folder of your user
```

## Check the device from your computer

**The log.** `./qubix log` prints what Qubix OS and its apps reported: the last 200 lines of the
installed Qubix OS while it runs, or else the last start of the test copy.

**A screenshot.** Without a file name the picture goes into the temporary folder of your computer,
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

- Letters, digits and symbols go by themselves. Quote those that your shell reads, such as `'&'`.
- The other names are `esc`, `tab`, `enter`, `space`, `backspace`, `up`, `down`, `left`, `right`,
  `home`, `end`, `pgup`, `pgdn`, `delete`, `help`, `f1` to `f10`, `ctrl`, `shift`, `alt`, `sym` and
  `fn`.
- The keys go to the program on the screen. When Qubix OS doesn't run, the command refuses, unless
  you add `--any`.

## Where files go

**On your computer:**

| Folder | What is in it |
| --- | --- |
| `apps/<app>` | the app that you made. Git doesn't ignore it: commit it or keep it elsewhere |
| `apps/<app>/zig-out` | its programs: `bin` for your computer, `device` for the CardputerZero |
| `zig-out/bin`, `zig-out/device/bin` | Qubix OS and its apps, for your computer and for the device |
| `~/.local/share/qubix/apps/<name>` | an app installed for the emulator: `app`, `app.conf` and `icon.txt` |
| the temporary folder | screenshots without a name, and the pictures of a failed `compare` |

**On the device,** an installed app is in `~/.local/share/qubix/apps/<name>`, as on your computer.

**A test copy** has everything in `~/qubix-dev`:

| Path | What it is |
| --- | --- |
| `bin/` | Qubix OS and its built-in apps |
| `home/` | the home folder of its apps: documents, recordings, photos and settings. So `~/recordings` is `~/qubix-dev/home/recordings` there |
| `home/.local/share/qubix/apps/<name>` | an installed app |
| `qubix.log` | the log |
| `device.sh` | the script that starts and stops it |
| `stock-unit` | the name of the launcher from before, to start it again |
| `setup-done.conf` | written by `push <app>`, to skip the greeting |
| `incoming/` | an app while it is copied |

Commands that you type in Terminal still see the user's own home folder in `$HOME`.

## Environment variables

| Variable | What it changes |
| --- | --- |
| `QUBIX_APPS` | the folder of installed apps, for `install`, `uninstall`, `apps`, `run` and the emulator |
| `ANDROID_SERIAL` | which device `adb` uses when there are several |
| `QUBIX_HOME` | another home folder for the apps in the emulator |
| `QUBIX_SETUP` | the file that remembers the greeting and the tour. The emulator shows them only when it is set |

`run` and `push` set `QUBIX_OPEN` themselves, to the app that opens first. `push` also sets
`QUBIX_HOME`, `QUBIX_APPS` and `QUBIX_SETUP` on the device.

### Sample hardware

The emulator has no radio, GPS or NFC reader. These variables give the apps samples to work with.
Paths count from `emulator/`, with `cargo run` and with `./qubix run`.

| App | Try |
| --- | --- |
| GPS | `QUBIX_GPS=../apps/gps/src/walk.nmea` |
| Messages | `QUBIX_LORA_SIM=peer`, and for voice `QUBIX_AUDIO_IN=` with a WAV file of speech. It needs [codec2](../develop/apps/messages.md#how-voice-works) |
| Listener | `QUBIX_RADIO=../apps/listener/src/sample.rec` |
| NFC | `QUBIX_NFC_SIM=../apps/nfc/sample/tags` and `QUBIX_MUSIC=../apps/nfc/sample/music` |
| Infrared | `QUBIX_IR_SIM=../apps/infrared/src/remote.ir` |
| Recorder, Scope | `QUBIX_AUDIO_IN=tone:440`, a WAV file, or `silence` |
| Camera | `QUBIX_CAMERA=scene`, or the path of a PNG picture |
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
| `dune: not found` | Install [OCaml and dune](set-up.md#what-you-need). If opam has them, run `eval $(opam env)` in this shell. |
| `adb isn't on this computer's PATH.` | Install Android's SDK Platform-Tools, or add their folder to `PATH`. |
| `No device on ADB.` | Set the side switch to **Slave**, connect the right USB-C port with a data cable, switch ADB on in the Settings of the device, and check `adb devices`. |
| `The device is on ADB, but adb calls it offline.` | Unplug the device, plug it in again and check `adb devices`. The same goes for `unauthorized`. |
| `More than one device is on ADB: …` | Unplug the other one, such as a phone, or name the CardputerZero: `ANDROID_SERIAL=<serial> ./qubix push`. |
| `ANDROID_SERIAL names …, which isn't on ADB.` | Correct the variable, or remove it with `unset ANDROID_SERIAL`. |
| `Qubix isn't on the device yet.` | [Install Qubix OS](#put-qubix-os-on-the-device), or send a test copy with `./qubix push`. |
| `Qubix isn't running on the device, so the keys would go to the stock launcher.` | Open Qubix OS on the device, or send a test copy with `./qubix push`. |
| `Qubix isn't running.` after `stop` | No test copy runs. `stop` doesn't end an installed Qubix OS. |
| `… comes with Qubix OS, so Home has it already.` | Use `./qubix push <app>` to try a change to a built-in app. |
| `OCaml apps have no build for the device yet.` | Use the app in the emulator, or write it in another language. |
| `there is no app in …` | Check the name. A folder outside `apps/` needs a slash, such as `./my-app`. |
| `… has no app.conf` | The folder isn't an app. Make one with `./qubix new`. |
| `… is not a valid name` | Use up to 32 lowercase letters, digits and hyphens. Start with a letter, and don't end with a hyphen. With `app.conf:` in front, correct the name in that file. |
| `… already exists` | Choose another name for the new app. |
| `unknown language: …` | Write `zig`, `cpp`, `rust` or `ocaml`. |
| `zig build device failed` for a Rust app | Read the error above it. If a target is missing, run `rustup target add aarch64-unknown-linux-gnu`. |

**Home doesn't show an installed app.** Open any app and leave it with Esc. If the tile still isn't
there, look for `left out the app in` in `./qubix log`.

**The device shows the stock launcher after a push.** The test copy has ended. `./qubix log` says
why in its last lines, and ends with `qubix-system ended with status` and a number.

The source of the command is in [scripts/qubix](../../scripts/qubix). Back to [Make apps](README.md)
