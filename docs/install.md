# Installing Qubix OS

This guide is for people who want Qubix OS on their CardputerZero to stay. It installs beside the stock launcher,
the home screen that the device came with. Either one can start with the device, and removing Qubix OS brings
everything back.

> [!IMPORTANT]
> **This is a test package.** It was installed, used and removed on one CardputerZero on Dec 22, 2026, and the
> device started straight into Qubix OS. The [test results](hardware-tests.md#15-the-installed-package) say what is still open. To look at
> Qubix OS without installing it, use [the emulator](../README.md#try-it-on-your-computer) or
> [`./qubix push`](qubix.md#open-qubix-os-on-the-device).

**On this page:** [what changes](#what-changes-on-the-device) · [what you need](#what-you-need) ·
[install](#install) · [open it](#open-it) · [which one starts](#choose-which-one-starts) ·
[update](#update) · [remove](#remove) · [your files](#your-files) · [troubleshooting](#troubleshooting)

## What changes on the device

The package takes 3 MB to download and 55 MB of storage.

| It adds | For |
| --- | --- |
| `/usr/lib/qubix` | Qubix OS and its apps |
| `/usr/bin/qubix` | the command that [chooses the launcher](#choose-which-one-starts) |
| a **Qubix** tile in the stock launcher | opening Qubix OS |
| three user services, and a small addition to that of the stock launcher | only one launcher uses the screen at a time |
| one file in `/usr/lib/firmware/updates/brcm` | Wi-Fi and Bluetooth take turns on their one antenna. Without it, music from a phone breaks off. It counts from the next restart on |
| a rule for Wi-Fi, restarting, turning off and the logo at the start | Settings does the first three without a password, and Qubix OS ends the logo when it is ready |

**It doesn't change** the stock launcher's files, your saved networks, passwords or anything in `/boot`. After the
installation the device looks as before, with one more tile. Bluetooth in the stock launcher should get steadier too, as the file counts for the whole
device.
If your image already has a file of that name, it stays as it is.

## What you need

- A CardputerZero with its stock system, Debian 13 for arm64.
- A computer with this repository. **There is no release to download yet,** so you build the package yourself.
  [Building](building.md#what-you-need) says what to install for that. It also needs `xz`.
- A way to the device, one of these:
  - **ADB:** a USB-C data cable in the right USB-C port, the side switch on **Slave**, and ADB switched on in the stock
    Settings. `adb devices` on the computer lists the device then.
  - **SSH** over Wi-Fi.

## Install

**Over USB,** in the folder of the repository on your computer:

```sh
./qubix package --install
```

This builds the package, copies it to the device and installs it. The first build takes some minutes.

> [!NOTE]
> `./qubix push` is something else: it sends a [test copy](qubix.md#three-places-for-qubix-os), which developers use to try
> a change. A test copy doesn't start with the device and has no tile in the stock launcher.

**Over SSH**, with your user and the address of the device:

```sh
./qubix package    # writes zig-out/package/qubix-os_0.1.0_arm64.deb
scp zig-out/package/qubix-os_0.1.0_arm64.deb ada@192.0.2.7:
ssh -t ada@192.0.2.7 sudo apt install ./qubix-os_0.1.0_arm64.deb
```

`apt` also offers programs that some apps use, such as `python3` for Python. Those that are missing are
installed too, so the device needs the internet for it. To leave them out, add `--no-install-recommends` to `apt install`.

**Restart the device once** after the first installation if you use Bluetooth. Wi-Fi reads its settings only then.

## Open it

Choose the **Qubix** tile in the stock launcher. Apps that you opened there close. If the tile isn't there, restart the
device, or run `qubix launcher open qubix` over SSH.

The next start of the device still opens the stock launcher, so you can try Qubix OS without deciding anything.
[Using Qubix OS](user-guide.md) explains the rest.

**Back to the stock launcher:** Settings, Launcher, **Stock launcher**.

## Choose which one starts

![Settings, Launcher: Start with is set to Qubix](pictures/settings-launcher.png)

In Qubix OS: Settings, Launcher, **Start with**. Press Z for the stock launcher or C for Qubix. It counts from the next
start of the device.

The same as a command, in Terminal, over SSH or with `adb shell`:

| Command | What it does |
| --- | --- |
| `qubix launcher status` | says which one runs, and which one starts next time |
| `qubix launcher set qubix` | Qubix OS starts with the device from now on |
| `qubix launcher set stock` | the stock launcher does |
| `qubix launcher set stock --now` | the same, and opens it at once |
| `qubix launcher open stock` | opens it once, and leaves the choice as it is |

```console
$ qubix launcher set qubix
Default is Qubix.
Applies on next boot.
$ qubix launcher status
Running    Stock
Next boot  Qubix
```

`--now` and `open` close the apps of the launcher that runs. Save your work first.

## Update

Install the newer package in the same way. Your apps, settings and files stay. Over SSH, add `--reinstall` to `apt install` if
the version number is still the same, or `apt` keeps the old one; `./qubix package --install` does that by itself. A running Qubix OS goes on with the version before, so nothing that you have open
is lost. The new one starts with the device, or after `systemctl --user restart qubix.service`, which closes your apps.

An update of the stock launcher doesn't take the screen from Qubix OS.

## Remove

```sh
sudo apt remove qubix-os          # over SSH
adb shell apt-get remove -y qubix-os    # or over USB
```

The stock launcher comes back at once and starts with the device again. Typed in Qubix's own Terminal, the command
removes the package, and Qubix OS stays on the screen until you restart the device. Restart once in any case, so that
Wi-Fi uses its own settings again.

**Your files stay**, see below. To delete them too, look through these folders first and then remove
`~/.config/qubix`, `~/.local/share/qubix` and `~/.local/state/qubix`.

## Your files

Recordings, photos, notes and songs are in the folders of your home folder that
[Using Qubix OS](user-guide.md#where-your-files-are) lists. Settings are in `~/.config/qubix`, and installed apps in
`~/.local/share/qubix/apps`.

**If you develop on the device:** a [test copy](qubix.md#three-places-for-qubix-os), which `./qubix push` sends, keeps its files
apart in `~/qubix-dev/home`. To take them along, copy them once as your user, before you open Qubix OS:

```sh
cp -an ~/qubix-dev/home/. ~/    # never replaces a file that is there already
```

You can go on using a test copy beside Qubix OS. When it stops, the launcher from before comes back.

## Troubleshooting

| What happens | Do this |
| --- | --- |
| Qubix OS crashes | It starts again by itself. After four times within a minute the stock launcher comes back and becomes the one that starts. `qubix launcher status` says when that was |
| The screen stays empty or frozen | `qubix launcher set stock --now` over ADB or SSH. If that doesn't help, restart the device |
| You want to know why it crashed | `journalctl --user -u qubix.service -e`, as your user |
| Music from a phone breaks off, or Wi-Fi got worse after the installation | Restart the device once. To go without the changed Wi-Fi settings, delete the file in `/usr/lib/firmware/updates/brcm` with `sudo` and restart. The next update of Qubix OS brings it back |
| `qubix: nobody is logged in on this device.` | The command ran as root before your user's session began. Wait until the device has started |
| `qubix: there is no stock launcher on this device.` | Its package, `applaunch`, isn't installed. Qubix OS is the only launcher then |
| `E: Unable to locate package` | `apt` needs a path to the file, such as `./qubix-os_0.1.0_arm64.deb` |
| Settings shows `None here` beside Start with | This is a [test copy](qubix.md#three-places-for-qubix-os), and the package isn't installed |

---

[README](../README.md#documentation) · **Installing** · [Using Qubix OS](user-guide.md) · [Building](building.md) · [Making apps](make-apps.md) · [The ./qubix command](qubix.md) · [Hardware tests](hardware-tests.md) · [Device](device.md)
