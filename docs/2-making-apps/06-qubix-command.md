# The ./qubix Command

`./qubix` makes apps, runs them in the emulator, and puts Qubix OS and your apps on a CardputerZero.
This page has every command, with what it prints. To learn how to use the device itself, read
[Using Qubix OS](../1-using-qubix-os/README.md).

## Which Command Do I Need?

| I Want To | Command | What Is on the Device Then |
| --- | --- | --- |
| **Make an App** | `./qubix new zig my-app` | Nothing is there. The app is on your computer. |
| **Try It Without a Device** | `./qubix run my-app` | Nothing is there. This is the emulator on your computer. |
| **Put My App on the Device** | `./qubix install --device my-app` | The app is there, on Home of Qubix OS. |
| **Use Qubix OS**, or Update It | `./qubix package --install` | Qubix OS is there, and stays. |
| **Try a Change to Qubix OS Itself** | `./qubix push`, then `./qubix stop` | A test copy is there until you stop it. |

**A test copy** is a second Qubix OS on the device, in the folder `~/qubix-dev`. It has its own
apps, settings and files, and leaves the installed Qubix OS alone. Only [two facts about the radio and the cap](#where-files-go) are shared. If you only write apps, you never
need it. Only one of the two has the screen at a time.

## What It Needs

| For | You Need |
| --- | --- |
| Every Command | OCaml 5 with Dune |
| Building Qubix OS, and Apps in Any Language | Zig 0.17 |
| The Emulator, and Apps in Rust | Rust, Through rustup |
| A Rust App on the Device | `rustup target add aarch64-unknown-linux-gnu` |
| The Commands for the Device | `adb` and a USB-C Data Cable |
| `package` | `xz` |
| `mirror` | `ffplay` for the Window, `ffmpeg` for a Recording |

[Set Up Your Computer](01-set-up-your-computer.md#what-you-need) has the commands to install them, and
[The Live Screen](#the-live-screen) those for `ffplay` and `ffmpeg`.

Run `./qubix` in the folder of the repository. From another folder, give its path, such as
`../qubix`. The first run builds the command itself, which takes a few seconds. Dune 3.17, as in
Debian 13, also prints two lines with `Entering directory` and `Leaving directory` each time.

**To connect the device,** switch ADB on in its Settings, set the side switch to **Slave**, connect
the right USB-C port, and check that `adb devices` lists it.

## Every Command

| Command | What It Does | Works On |
| --- | --- | --- |
| `./qubix new <language> <app>` | It makes a small app with tests, in `zig`, `cpp`, `rust` or `ocaml`. | Computer |
| `./qubix new <language> <app> --catalogue` | It makes [The Demo Catalogue](09-demo-catalogue.md) of 72 demos instead. | Computer |
| `./qubix run <app>` | It installs the app and opens it in the emulator. | Computer |
| `./qubix test <app>` | It runs the app's tests. | Computer |
| `./qubix check <app>` | It looks through the app [before you share it](05-share-an-app.md#check-an-app-before-you-share-it), and packs it for the Store. | Computer |
| `./qubix install <app>` | It builds the app and puts it on Home in the emulator. | Computer |
| `./qubix install --device <app>` | It builds the app and puts it on Home on the device. | Device |
| `./qubix uninstall <name>` | It takes an installed app off Home in the emulator. | Computer |
| `./qubix uninstall --device <name>` | It takes an installed app off Home on the device. | Device |
| `./qubix apps` | It lists the apps installed for the emulator. | Computer |
| `./qubix apps --device` | It lists the apps installed on the device. | Device |
| `./qubix compare <app> <app>…` | It checks that apps draw the same frames after the same keys. | Computer |
| `./qubix package` | It builds Qubix OS as a Debian package. | Computer |
| `./qubix package --install` | It does the same, and installs the package on the device over USB. | Device |
| `./qubix push` | It builds Qubix OS, sends it to the device as a [test copy](#which-command-do-i-need) and opens it. | Device |
| `./qubix push <app>` | It does the same, with this app open. | Device |
| `./qubix stop` | It ends the test copy. The launcher from before comes back. | Device |
| `./qubix log` | It shows the log of Qubix OS on the device. | Device |
| `./qubix key <key>…` | It presses keys on the device. | Device |
| `./qubix screenshot [<file>]` | It saves the device's screen as a PNG. | Device |
| `./qubix mirror` | It shows the device's screen live in a window. | Device |
| `./qubix mirror --record <file.mp4>` | It does the same, and records it as a video. | Device |
| `./qubix`, `./qubix help` | It lists the commands. | Computer |

- **`<app>`** is the name of a folder in `apps/`, such as `my-app`, or a path with a slash to a
  folder anywhere else, such as `./my-app` or `~/code/my-app`. `push` also takes the name of any built-in app. A few of those have no folder of
  their name in `apps/`: `catalogue`, `go`, `ocaml` and `rust`.
- **`<name>`** is the name in the app's `app.conf`. Its tile shows the `title`, or the name in capitals: `my-app` is `My App`.
- A command that fails says why and ends with exit status 1. A word that a command doesn't know, or one too many, stops it before it does
  anything.
- `--help` behind any command lists the commands.

In the outputs below, `/home/ada` stands for a home folder.

## Make an App

```console
$ ./qubix new zig my-app
Created /home/ada/qubix-os/apps/my-app, a Counter app.
Its screen is src/screens/counter.zig. ./qubix run my-app opens it, and ./qubix test my-app runs its tests.
```

`new` never changes a folder that is there already. It also refuses a name that Qubix OS uses itself, such as `files`: Home wouldn't show the
app.

The program of the app has an underscore for each hyphen, as `my_app`. If its name is a word of the Zig language, such as `test`, the program
is `test_app`. The app keeps its name.

[Your First App](02-your-first-app.md) shows how to go
on.

## Run an App

```sh
./qubix run my-app
```

This builds the app, installs it for the emulator, builds Qubix OS and opens the emulator with your
app in front. After a change to your app, run it again.

The first time, it also builds the emulator, which takes a few minutes. Then the emulator opens in
**its own window**. Type there, not in the terminal. Close the window to end it.

## Try Qubix OS in the Emulator

This opens Qubix OS without an app of yours. It needs only Zig and Rust. The first build takes a few
minutes. The first two lines [keep your real files out of it](#your-real-files).

```sh
mkdir -p ~/qubix-try
export QUBIX_HOME=~/qubix-try QUBIX_APPS=~/qubix-try/apps
zig build
cd emulator
cargo run
```

![The emulator shows Home.](../pictures/emulator.png)

**Type** on your keyboard, or click the keys of the device. **fn**, **sym** and the other modifiers
wait for the next key: click **fn**, then press H, for the help. Right-click the device for the
[side panel](../3-changing-qubix-os/3-system/18-emulator.md#the-side-panel).
[Desktop Builds](../3-changing-qubix-os/1-build-and-test.md#desktop-builds) has more ways to build and run it.

### Your Real Files

An app in the emulator is a normal program on your computer. Files, Editor, Terminal and the others work with **your real home folder**, and
what you delete there is gone. To try things, give them a folder of their own first. For `./qubix run` too:

```sh
mkdir -p ~/qubix-try
export QUBIX_HOME=~/qubix-try QUBIX_APPS=~/qubix-try/apps
```

Everything that you start in this terminal window then uses it, with `cargo run` and with `./qubix run`. Files, settings and installed apps are
in `~/qubix-try`. A new window works with your real files again.

**This keeps the apps in order, but it locks nothing.** Commands in Terminal, scripts that you run in the language apps, and the apps of others
still run as you. They see your real home folder in `$HOME`, and may change all that you may change.

## Install an App

**In the emulator,** `install` does what `run` does without opening the emulator.

```console
$ ./qubix install my-app
Installed my-app in /home/ada/.local/share/qubix/apps/my-app. Home shows it after the built-in pages.
$ ./qubix apps
These apps are installed for the emulator, in /home/ada/.local/share/qubix/apps:
  my-app
$ ./qubix uninstall my-app
Uninstalled my-app.
```

**What it never touches.** `install` and `uninstall` change a folder only if its `app.conf` has the name of the app. If another folder or a
file is there, they say so and change nothing. If the app's folder is a link to a folder elsewhere, only the link goes, and never what it leads
to. Home shows no app behind a link.

**A damaged app.** Home leaves out an app that it can't start: its program is missing, is empty or may not be run, or its `app.conf` is longer than 2,048 bytes.
`apps` doesn't list it either, but says that it is damaged and why. Install it again to repair it, or uninstall it. If a version from before an interrupted
install still waits, it stays until the new one is complete, and `uninstall` brings it back.

**A full Home.** Home shows up to 96 installed apps. `install` and `run` then refuse another one, before the build. A new version of an app that is there
still goes in, and `uninstall` always works. A damaged app doesn't count, and neither does one with a name of Qubix OS.

**On the device,** add `--device`. Qubix OS must be there already: see
[Install Qubix OS](../1-using-qubix-os/1-install.md). This sends only your app, and stops neither Qubix OS nor
the app that you have open there.

```console
$ ./qubix install --device my-app
Installed my-app on the device, in the installed Qubix OS. It is running: open any app and leave it, and Home shows the new one after the built-in pages.
$ ./qubix apps --device
These apps are installed on the device, in the installed Qubix OS, in /home/ada/.local/share/qubix/apps:
  my-app
$ ./qubix uninstall --device my-app
Uninstalled my-app from the device, from the installed Qubix OS. A running Home drops it when you open any app and leave it.
```

- **When Home shows it.** Home reads the installed apps when Qubix OS starts and each time an app
  leaves the screen. So open any app and press Esc.
- **A new version.** Install it again. The new files take the place of the old ones only when all of
  them have arrived. If that fails, the version from before is still there. If it is interrupted, by a pulled cable for example, the next command brings
  the version from before back and says so. An app that is open keeps running as it was: close it in the
  [App Switcher](../1-using-qubix-os/3-home-screen.md#switch-between-apps) with Fn+Tab and Backspace, then open it again.
- **With a test copy.** While one runs, the app goes there. Otherwise it goes to the installed Qubix
  OS, or to the test copy if there is no other. `uninstall` and `apps` choose the same way. Each one
  says which it was. If that changes during a build, the command stops and sends nothing.
- **Languages.** Zig, C++ and Rust apps run on the device. OCaml apps have no build for it yet.
- **Built-in apps** come with Qubix OS, so `install` refuses them, also if the Qubix OS on the device was built without them. To try a change to
  Calculator, use `./qubix run calculator` or `./qubix push calculator`.
- **Another device.** A command stays with the device that it found at its start, also after a long build. If you unplug that one, the command stops
  and says so. It never goes on with another device: run it again for that one.
- **Several users.** The device's user is the one whose program has the screen. If nobody has it, it is the only one with a session. If two could be
  meant, the command stops and says so.

## Run an App's Tests

```console
$ ./qubix test my-app
All tests passed.
```

This runs the app's tests, then starts the app without a screen and presses a few keys.

## Compare Apps

`compare` runs the same keys in two or more apps and compares every frame with the first app's. So
the starters and the catalogues stay the same in all four languages.

```console
$ ./qubix compare templates/starter/zig templates/starter/rust
The 96 frames of 4 runs are all the same.
```

It works for the catalogues and for the Counter starters, in both themes, at the size of the device
and four times as large. The apps may come in any order. They must be of one kind, all catalogues or all starters. The first one is what the others are
compared with.

| Option | What It Does |
| --- | --- |
| `--only Name,Name` | It compares only these demos of a catalogue. |
| `--fuzz 100` | It presses random keys in 100 runs instead, or in any number from 1 to 10000. It doesn't go with `--only`. |

**Every app has to draw.** One that answers without a whole picture, or that ends before its first one, is an error with its name, also when all
the others do the same. Apps that end at the same key, as after Esc, are the same.

When frames differ, it names the runs and the folder with the pictures. Only you can open this folder. When all are the same, nothing stays. An app
that takes more than 10 seconds for an answer is ended, and the command says so.

## Put Qubix OS on the Device

```sh
./qubix package --install
```

This makes the Debian package, copies it to the device over USB and installs it there. Use the same
command for an update. Qubix OS stays there beside the stock launcher.
[Install Qubix OS](../1-using-qubix-os/1-install.md) has the steps on the device.

Without `--install` you get only the file, and need no device:

```console
$ ./qubix package
/home/ada/qubix-os/zig-out/package/qubix-os_0.1.2_arm64.deb has 4 MB.
Over USB, ./qubix package --install builds and installs it in one go.
Without USB, copy it, its .sha256 file and packaging/qubix-update to the device, and type there: sudo ./qubix-update --file ./qubix-os_0.1.2_arm64.deb
```

The file with the checksum lies beside the package, `….deb.sha256`. Don't install your own package with `apt`, as that may take the one of our repository instead. [Build the Package Yourself](../1-using-qubix-os/1-install.md#build-the-package-yourself) has the commands for Wi-Fi.

This package has all apps. On a computer without Rust for the device, the ten apps in Rust are left out and the package is smaller.

## Send a Test Copy

This is for a change to Qubix OS itself.

```console
$ ./qubix push
A test copy of Qubix OS runs on the device, from ~/qubix-dev. ./qubix log shows its log, ./qubix screenshot takes a picture, ./qubix stop ends it, and the launcher from before comes back.
$ ./qubix stop
Stopped Qubix. The launcher from before comes back.
```

`push` builds Qubix OS and all its apps for the device, ends a test copy that runs already, copies the files that changed, stops the
launcher that runs, and starts the test copy in its place. A built-in app that this build has left out, as those in Rust on a computer without
Rust, also goes from the test copy. The first build takes several minutes.
The test copy keeps running after you unplug the cable.

If the test copy from before doesn't end within 20 seconds, `push` sends nothing, and its files stay as they were. If the copying fails, as with a pulled cable, no test copy
runs and the launcher from before has the screen. Run `push` again.

`push` says that the test copy runs only when it has the screen. If it ends right after its start, or takes longer than about 30 seconds, the command shows the last lines
of its log, and the launcher from before comes back. If another program keeps the screen, the test copy doesn't start. `stop` too waits
until the test copy has ended.

**With an app open.** `./qubix push calculator` opens a built-in app at once, and so does its folder, `./qubix push apps/calculator`. If this
build has left the app out, nothing is sent, and a test copy that runs goes on. `./qubix push my-app`
installs your own in the test copy and opens it. The greeting and the offer of the tour are left out
then.

**The launcher from before** is the stock one, or your installed Qubix OS. It also comes back when
the test copy crashes, and after a restart of the device.

**The installed Qubix OS** can be updated while a test copy runs, but not [removed](../1-using-qubix-os/1-install.md#remove). Run `./qubix stop` first.
`qubix launcher status` on the device says `Test Copy` meanwhile.

**What `push` changes on the device:**

- It writes only into the folder `qubix-dev` in the user's home folder.
- It leaves an installed Qubix OS and its files alone, and also the files of the stock launcher, the
  default launcher, the settings of the system and its packages.
- Apps can do more once you use them: Files deletes what you tell it to, Terminal runs any
  command. Messages writes its [airtime](#where-files-go) outside of this folder, and Messages, Listener and NFC [the cap that they find](#where-files-go).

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

## Check the Device from Your Computer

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

### The Live Screen

`mirror` shows the screen of the device in a window on your computer, as it changes. It works over Qubix OS, the stock launcher and any app. The keys
of your computer don't go to the device: use its own, or `./qubix key` in another terminal.

```console
$ ./qubix mirror --record home.mp4
The screen of the device opens in a window. It is recorded to /home/ada/qubix-os/home.mp4. Close it or press Ctrl+C to end.
The mirror has ended. Saved /home/ada/qubix-os/home.mp4.
```

| Option | What It Does |
| --- | --- |
| `--record home.mp4` | It also records a video, without sound. The name ends in `.mp4`. A file that is there already is never replaced or deleted. |
| `--scale 4` | It sets the size of the window and of the video: each pixel of the device becomes a sharp square of this many pixels, from 1 to 8. Without it you get 3, which is 960 x 510. |
| `--fps 15` | It sets how often the device looks for a new picture, from 1 to 60 times a second. Without it you get 30. |

> [!IMPORTANT]
> **A recording has all that is on the screen**, also a password that you make visible, messages and the names of networks. Look at the video
> before you share it.

**It needs FFmpeg,** a set of programs for video. `ffplay` shows the window, and `ffmpeg` makes the recording:

```sh
brew install ffmpeg        # macOS
sudo apt install ffmpeg    # Debian and Ubuntu
```

A recording works without `ffplay` too, and there is no window then. End it with Ctrl+C.

While it records, the video is in a file such as `recording-3f2a1b.mp4` in the same folder. At the end it gets the name that you chose, and the
command says `Saved` if there is a picture in it. If something else took that name meanwhile, or `ffmpeg` failed, the command says so and names the file, which stays as it is.

**To end it,** close the window, press Q in it, or press Ctrl+C in the terminal. A window that you pause with P ends after a few seconds too. When you pull the cable, it ends too, and what was recorded until then
is saved. It changes nothing on the device: a small program there only reads the screen, is never stored as a file, and ends within a few seconds.

## Where Files Go

**On your computer:**

| Folder | What Is in It |
| --- | --- |
| `apps/<app>` | It has the app that you made. Git doesn't ignore it: commit it or keep it elsewhere. |
| `apps/<app>/zig-out` | It has the programs of the app: `bin` for your computer, `device` for the CardputerZero. |
| `zig-out/bin`, `zig-out/device/bin` | They have Qubix OS and its apps, for your computer and for the device. |
| `~/.local/share/qubix/apps/<name>` | It has an app installed for the emulator: `app`, `app.conf` and `icon.txt`. |
| `~/.local/share/qubix/.qubix-install` | It has an app while `install` puts it in place, and the version from before, with the name of its apps folder. |
| The Temporary Folder | It has screenshots without a name, and the pictures of a failed `compare`. |
| The Folder Where You Type `./qubix mirror` | It has the video of `--record`, unless its name has another folder. Until the end it is called `recording-….mp4`. |

**On the device,** an installed app is in `~/.local/share/qubix/apps/<name>`, as on your computer.

**A test copy** has everything in `~/qubix-dev`:

| Path | What It Is |
| --- | --- |
| `bin/` | It has Qubix OS and its built-in apps. |
| `home/` | It is the home folder of the apps, with documents, recordings, photos and settings. So `~/recordings` is `~/qubix-dev/home/recordings` there. |
| `home/.local/share/qubix/apps/<name>` | It has an installed app. |
| `qubix.log` | It is the log. |
| `device.sh` | It is the script that starts and stops the test copy. |
| `stock-unit` | It has the name of the launcher from before, to start it again. |
| `setup-done.conf` | `push <app>` writes it, to skip the greeting. |
| `incoming.…/` | It has an app while it is copied. One that was left by a pulled cable goes after an hour. |

**Two things are shared with the installed Qubix OS,** because there is one radio and one cap for both. The first is how long Messages has sent in the last hour, in `~/.local/state/qubix/messages-airtime-lora` and `messages-airtime-sub-ghz`. The law
limits the radio and not the program, so both count together. These two files stay when you remove the test copy. If you delete them, the count of the hour is lost: wait an hour before you send again.

The second is the cap that an app has found last, for the lock screen, in `~/.local/state/qubix/cap`. The file has two lines: the ID that Linux gives to this start of the device, and `lora`, `cc1101` or `none`. Messages, Listener and NFC write it
when a chip answers, also with `--check`. It stays when you remove the test copy, and also when you remove Qubix OS. You can delete it at any time: the lock screen then says `Not Checked` until an app looks again.

Commands that you type in Terminal still see the user's own home folder in `$HOME`.

## Environment Variables

| Variable | What It Changes |
| --- | --- |
| `QUBIX_APPS` | It names the folder of installed apps, for `install`, `uninstall`, `apps`, `run` and the emulator. Empty is the same as not set. Then it is `.local/share/qubix/apps` in the home folder: `HOME`, or else `USERPROFILE` on Windows. That has to be a whole path. |
| `ANDROID_SERIAL` | It says which device a command uses when there are several, by its name in `adb devices`. |
| `QUBIX_HOME` | It gives the apps in the emulator another home folder. |
| `QUBIX_SETUP` | It names the file that remembers the greeting and the tour. The emulator shows them only when it is set. |

**A relative path** in `QUBIX_APPS` or `QUBIX_HOME` counts from the folder where you type `./qubix`. With `cargo run` it counts from `emulator/`, so give the whole path when you use both.

`run` and `push` set `QUBIX_OPEN` themselves, to the app that opens first. `push` also sets
`QUBIX_HOME`, `QUBIX_APPS` and `QUBIX_SETUP` on the device.

### Sample Hardware

The emulator has no radio, GPS or NFC reader. These variables give the apps samples to work with.
Their paths count from `emulator/`, with `cargo run` and with `./qubix run`.

| App | What to Set |
| --- | --- |
| GPS | Set `QUBIX_GPS=../apps/gps/src/walk.nmea`. |
| Messages | Set `QUBIX_LORA_SIM=peer`. The peer talks aloud, unless you set `QUBIX_AUDIO_OUT=none`. For voice, also set `QUBIX_AUDIO_IN=` with a WAV file of speech. Voice needs [Codec2](../../apps/messages/README.md#voice). |
| Listener | Set `QUBIX_RADIO=../apps/listener/src/sample.rec`. |
| NFC | Set `QUBIX_NFC_SIM=../apps/nfc/sample/tags` and `QUBIX_MUSIC=../apps/nfc/sample/music`. |
| Infrared | Set `QUBIX_IR_SIM=../apps/infrared/src/remote.ir`. |
| Home, with Christmas Tree and Firework on the Last Page | Set `QUBIX_SEASONAL_DATE=2026-12-26`. The year in their greetings follows it too. The clock stays as it is. |
| Recorder, Scope | Set `QUBIX_AUDIO_IN=tone:440`, or give a WAV file or `silence` instead of the tone. On Linux, `QUBIX_HARDWARE=real` gives them the microphone of the computer. |
| Camera | Set `QUBIX_CAMERA=scene`, or give the path of a PNG picture instead of `scene`. |
| Music | Set `QUBIX_MUSIC=` with a folder of songs. An empty folder gives invented songs. The other device is an invented one. With `QUBIX_HARDWARE=real` on Linux, Music uses the Bluetooth **of your computer**, and others can see it and pair with it. |
| Satellites, Aircraft | Set nothing. They show invented satellites and aircraft until there is real data. |
| Radio | Set nothing. It plays an invented band, with tones instead of music. |
| Network | Set `QUBIX_LINUX_ROOT=../apps/network/sample`. |
| Tailscale | Set `QUBIX_TAILSCALE_SAMPLE=../apps/tailscale/sample`. S opens no SSH then. With `QUBIX_HARDWARE=real` instead, it uses the Tailscale **of your computer**, and a switch changes the account there. |
| Store | Set `QUBIX_STORE=../apps/store/sample/store`. |

For example:

```sh
cd emulator
QUBIX_GPS=../apps/gps/src/walk.nmea QUBIX_LORA_SIM=peer cargo run
```

## Troubleshooting

| It Says | Do This |
| --- | --- |
| `dune: not found` | Install [OCaml and dune](01-set-up-your-computer.md#what-you-need). If opam has them, run `eval $(opam env)` in this shell. |
| `adb isn't on this computer's PATH.` | Install Android's SDK Platform-Tools, or add their folder to `PATH`. |
| `There is no device on ADB.` | Set the side switch to **Slave**, connect the right USB-C port with a data cable, switch ADB on in the Settings of the device, and check `adb devices`. |
| `The device is on ADB, but adb calls it offline.` | Unplug the device, plug it in again and check `adb devices`. The same goes for `unauthorized`. |
| `More than one device is on ADB: …` | Unplug the other one, such as a phone, or name the CardputerZero: `ANDROID_SERIAL=<serial> ./qubix push`. |
| `The device … isn't on ADB any more, …` | Its cable was pulled, or it restarts. Check `adb devices`, and run the command again. If you connected another device meanwhile, it got nothing. |
| `ffplay isn't on this computer's PATH, …` | [Install FFmpeg](#the-live-screen). The same goes for `ffmpeg`. |
| `The screen of the device has a layout that ./qubix mirror doesn't know: …` | The driver of the display gives its pixels in another way than that of the CardputerZero. Check that `ANDROID_SERIAL` names the right device. |
| `The device can't send its screen: …` | Read what comes after it. The device needs `python3`, which its system has, and ADB a user who may read `/dev/fb0`. |
| `The device sends nothing any more.` | The cable was pulled, or the device is off or restarts. Check `adb devices`, and run the command again. |
| `Nothing was recorded: …` | The mirror ended before a picture was in the video. Let it run a little longer. |
| `The recording isn't in …, as …` | The message names the file with the video, and says why it isn't at its place. Rename it yourself. If `ffmpeg` didn't finish it, it may not play. |
| `ANDROID_SERIAL names …, which isn't on ADB.` | Correct the variable, or remove it with `unset ANDROID_SERIAL`. |
| `Qubix isn't on the device yet.` | [Install Qubix OS](#put-qubix-os-on-the-device), or send a test copy with `./qubix push`. |
| `Qubix isn't running on the device, so the keys would go to the stock launcher.` | Open Qubix OS on the device, or send a test copy with `./qubix push`. |
| `It can't be known whether Qubix OS runs on the device, …` | A program that looks for it, `pgrep` or `pkill`, is missing on the device or fails. Type `adb shell apt-get install -y procps`, and run the command again. `./qubix package --install` brings it too. |
| `More than one user has a session on the device, …` | Log the others out on the device, and run the command again. |
| `… isn't the app …` | Something else is at the place of the app, and it stays. Look at it, move it away or delete it yourself, and run the command again. |
| `The last change of … was interrupted. The version from before is back.` | Nothing is lost. Install the app again for the new one. |
| `… and the version from before waits in …` | Nothing is lost here either, but the command can't tell where that version belongs, or something else is at its place. Do what the message says. |
| `… wasn't installed, as …` | An older version of the app still waits, and another one would have no place beside it. Do what the message says, and install the app again. |
| `Home is full, so … wasn't installed.` | Home has [96 installed apps](#install-an-app). Uninstall one that you don't need, and run the command again. |
| `app.conf has … bytes` | Make [the file](03-screens.md#the-icon-and-appconf) shorter. A long comment can go into `README.md`. |
| `The test copy didn't start. …` | Read the lines of its log that follow. The launcher from before is back, unless the message says otherwise. |
| `Another program keeps the screen: …` | End the program with that name on the device, or restart the device. Two programs would draw over each other. |
| `The test copy still runs after 20 seconds and keeps the screen.` | It may be waiting for an app. Press a key on the device and try again. If it doesn't answer, restart the device. The same goes for `The test copy from before still runs …`, and then nothing was sent. |
| `The test copy has ended, but the launcher from before, …, didn't come back.` | Restart the device. |
| `Qubix isn't running.` | After `stop` it means that no test copy runs. `stop` doesn't end an installed Qubix OS. |
| `… comes with Qubix OS, so it isn't installed on its own.` | Use `./qubix push <app>` to try a change to a built-in app. |
| `OCaml apps have no build for the device yet.` | Use the app in the emulator, or write it in another language. |
| `There is no app in ….` | Check the name. A folder outside `apps/` needs a slash, such as `./my-app`. |
| `… has no app.conf.` | The folder isn't an app. Make one with `./qubix new`. |
| `… isn't a regular file.` | Something else, such as a pipe, has the name `app.conf`. Move it away, and write the file again. |
| `There is no folder for installed apps, …` | `HOME` is empty, not set, or no whole path. Set it to your home folder, or name another folder with `QUBIX_APPS`. Nothing has changed. |
| `… isn't a valid name.` | Use up to 32 lowercase letters, digits and hyphens. Start with a letter, and don't end with a hyphen. With `app.conf:` in front, correct the name in that file. |
| `Qubix OS uses the name … itself` | Choose another name for the app. With `app.conf:` in front, change the name in that file. |
| `… already exists.` | Choose another name for the new app. |
| `The language "…" is unknown.` | Write `zig`, `cpp`, `rust` or `ocaml`. |
| `failed to parse 'tmp/….o.d'` | Zig 0.17 can't build C++ or OCaml apps when there is a quotation mark in the path of the repository. Rename that folder, make the app again, or correct the path in its `build.zig.zon`. |
| `zig build device failed` | Read the error above it. If a target is missing for a Rust app, run `rustup target add aarch64-unknown-linux-gnu`. |

**Home doesn't show an installed app.** Open any app and leave it with Esc. If the tile still isn't
there, see [where the app went](#install-an-app): a test copy and the installed Qubix OS each have their own apps. Then look
for `left out the app in` in `./qubix log`.

**The device shows the stock launcher after a push.** The test copy has ended. `./qubix log` says
why in its last lines, and ends with `qubix-system ended with status` and a number.

The source of the command is in [scripts/qubix](../../scripts/qubix).

**Next:** [How an App Works](07-how-an-app-works.md) · **Back:** [Making Apps](README.md)
