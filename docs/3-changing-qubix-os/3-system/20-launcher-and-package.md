# Launcher and Package

This page says which program has the screen, Qubix OS or the [stock launcher](../../glossary.md), and how Qubix OS gets onto the device.
Source: [packaging](../../../packaging), [package.ml](../../../scripts/qubix/lib/package.ml) and
[device.ml](../../../scripts/qubix/lib/device.ml).

![The group Launcher in Settings has Start With set to Qubix.](../../pictures/settings-launcher.png)

## What It Does Now

- The Debian package puts Qubix OS beside the stock launcher, which shows it as a tile. [Install Qubix OS](../../1-using-qubix-os/1-install.md)
  is the guide for users.
- The command `qubix` on the device, and the group **Launcher** in Settings, choose which one starts and open the other one.
- `./qubix push` sends a [test copy](../../2-making-apps/06-qubix-command.md#send-a-test-copy) to the device, which needs no installation.

```console
$ qubix launcher status
Running    Stock
Next Boot  Stock
$ qubix launcher set qubix
The default is Qubix.
It applies on the next boot.
```

| Command on the Device | What It Does |
| --- | --- |
| `qubix launcher status` | It says which launcher runs and which one starts next. After many crashes it also tells the reason. |
| `qubix launcher set qubix` or `set stock` | It chooses the one that starts with the device. With `--now` it also opens it. |
| `qubix launcher open qubix` or `open stock` | It opens one now and leaves the choice alone. |

## Decisions

### Switching the Default Launcher

| Choice | Why |
| --- | --- |
| Installing changes neither what runs nor what starts. | You can try Qubix OS and forget it again. |
| The tile opens Qubix OS now and leaves the choice alone. | Opening something isn't deciding on it. |
| A new choice counts from the **next boot**. `--now` also opens it. | Switching closes the apps that are open. |
| Settings has a group Launcher, and no tile. | It is used rarely. Search finds it by name. |
| Opening the stock launcher asks first. Choosing what starts doesn't. | The first closes apps. The second is changed back with one key. |
| After four ends within a minute the stock launcher is back, and is the default again. | A Qubix OS that can't start would leave the device without a screen at every boot. |
| Removing the package gives the screen and the next boot back, and keeps the user's files. | Removing a program must not delete recordings. |
| An update of either launcher leaves the running one alone. | Neither may close apps with unsaved work. |
| Home and All Apps don't show Qubix's own tile. | It would open what is open already. |
| The user may join networks, restart and turn off without a password. | Whoever holds the device could press its power key too. Everything else still asks. |
| Starting straight into Qubix OS ends the maker's logo, and sets the brightness chosen in Qubix OS, or all of it. | The stock launcher does both when it starts. Without it the logo would keep the display, and the light would stay at 75%. |
| The package lets Wi-Fi and Bluetooth take turns on their one antenna, for both launchers. | As the device comes, music from a phone breaks off. It counts from the next restart, and removing the package undoes it. A file that somebody else put there stays. |
| A new version of an app is made complete beside the apps, and then takes the place of the old one. | A full disk or a pulled cable must not cost the version that works. |
| Installing and removing an app touches only a folder whose `app.conf` has its name, and follows no link. | Whatever else is there belongs to the user. |
| A name of a built-in app is refused when an app is made, checked and installed. | Home would open the built-in one, and nobody would see why. |
| Settings shows `One Moment...` until the other launcher is there. | The change takes some seconds, and nobody should press Enter again. |
| The tile's picture is the cube of the Lock Screen, in the colours of the default theme, with nothing behind it. | It is the sign of Qubix OS, and the other pictures there have no background either. |

## How It Works

### The Two Files

Two launchers must never draw at once. Two files decide which one may:

| File | What It Says |
| --- | --- |
| `~/.config/qubix/launcher` | It says `qubix` when Qubix OS starts with the device. It is missing for the stock launcher. |
| `$XDG_RUNTIME_DIR/qubix-launcher` | It exists while Qubix OS has the screen. It is in memory, so a restart forgets it. |

A third one, `~/.config/qubix/launcher-reason`, keeps the sentence that `status` shows after Qubix OS ended too often.

### The Parts of the Package

| Part | What It Does |
| --- | --- |
| [`qubix`](../../../packaging/qubix) | It is the command. As root, over ADB or with `sudo`, it goes on as the user whose session runs. |
| [`rime-ice`](../../../packaging/rime-ice) | It adds and removes the [larger Chinese dictionary](10-chinese-input.md), for `qubix rime-ice`. |
| `qubix-launcher.service` | It runs once before either launcher. If the first file says `qubix`, it makes the second one and sets the brightness of `settings.conf`. |
| `qubix.service` | It is the service of Qubix OS. systemd, which starts the services of Linux, starts it only if the second file exists. It first ends the stock launcher and `fb_load.service`, the [picture at the start](../5-hardware.md#checked-on-a-device). A Qubix OS that ends is started again after a second. When it is stopped, it closes its apps first, and has 10 seconds. |
| `APPLaunch.service.d/50-qubix.conf` | It starts the stock launcher only while the second file is missing. So an update that starts it can't take the screen. |
| `qubix-return.service` | It removes the second file, stops Qubix OS and starts the stock launcher. systemd runs it after four ends within a minute, and `qubix launcher open stock` runs it too. |
| `60-qubix.rules` | It lets a user in the groups `netdev` and `sudo` join networks, restart, turn off, and stop `fb_load.service`, but no other service. |
| `postinst`, `postrm` | They write and delete a copy of the settings of Wi-Fi's firmware in `/usr/lib/firmware/updates/brcm`, with [turns for Bluetooth](../5-hardware.md#checked-on-a-device). It is written only if the given settings have no turns and nobody else put a file there. Its first line says that it is from `qubix-os`. |
| `prerm` | It makes the stock launcher the default again and stops Qubix OS. |

Stopping a launcher ends everything that it started, which may be the command itself. So the change runs as a service of its own.
For the same reason, removing the package from Qubix's own Terminal leaves Qubix OS running until the next start.

### Making the Package

`./qubix package` builds the programs for arm64 Linux without debug information, and packs them with the files of
[packaging](../../../packaging). A Debian package is an `ar` archive of two `tar` archives. [archive.ml](../../../scripts/qubix/lib/archive.ml)
writes them itself, so Debian's tools aren't needed, only `xz`. No file has a time in it: the same source gives the same package.

`./qubix package --install` copies the package to `/tmp` on the device and runs `apt-get install --reinstall` there, as root over
[ADB](../../glossary.md). Without `--reinstall`, `apt` calls a package of the same version "already the newest" and keeps the old programs.

### The Test Copy

`./qubix push` builds Qubix OS for arm64 Linux at render scale 1 into `zig-out/device`. ADB runs as root on the device. A small shell
script, `device.sh`, which is a text in [device.ml](../../../scripts/qubix/lib/device.ml), does the work there:

1. It finds the process that holds the display, `/dev/fb0`. The user of that process is the user Qubix OS runs as, and its service
   is the launcher to come back to: the stock one, or an installed Qubix OS. So no user or service name is written in the repository.
2. The programs go to `~/qubix-dev/bin` with `adb push --sync`, which skips unchanged files.
3. The script stops that service and starts `qubix-system` in a service of its own (`systemd-run`), because the device ends
   everything that ADB started when ADB disconnects. `QUBIX_HOME`, `QUBIX_APPS` and `QUBIX_SETUP` point into `~/qubix-dev`, and
   messages go to `~/qubix-dev/qubix.log`.
4. When `qubix-system` ends, by `./qubix stop`, a crash or a signal, the script turns the light on if it was off, and starts the
   launcher from before.

### Installing One App

`./qubix install --device` first asks the device whether Qubix OS is there and whether the app comes with it, since a build takes
longer than that. It also decides then which Qubix OS gets the app. It copies the app's program, `app.conf` and `icon.txt` to a new folder `~/qubix-dev/incoming.…`, so
two commands at once don't mix their files. Only when all are there does the
script move the folder, so Home never finds half an app. If the test copy started or ended since the first question, it stops and changes nothing:

| Which Qubix OS | The App Goes To |
| --- | --- |
| The Test Copy, While It Runs or When It Is the Only One | `~/qubix-dev/home/.local/share/qubix/apps/<name>` |
| The Installed One | `~/.local/share/qubix/apps/<name>` |

**The Swap.** On the computer and on the device, a version that is there moves to a folder beside the apps first, `.qubix-install`, and the new one then
moves to its place. If the second move fails, the first is taken back. If the command dies in between, the next one that changes an app finds the old
version there and puts it back. A lock lets one command at a time do this. [installed.ml](../../../scripts/qubix/lib/installed.ml) does it on the computer.

Home reads that folder at its start and each time an app leaves the front (`resumed` in [system.zig](../../../system/system.zig)).
Nothing tells a Home in front about a new app. `uninstall --device` and `apps --device` send the script along, so
they don't depend on the version that the last push left there.

### Looking at the Device from the Computer

`./qubix screenshot` reads one frame from `/dev/fb_lcd` and writes a PNG. `./qubix key` writes key events into the keyboard's event
file. Every program that reads the keyboard gets them as key presses, so a check needs nobody at the keys.
[Check the Device from Your Computer](../../2-making-apps/06-qubix-command.md#check-the-device-from-your-computer) shows both.

## Tested

- **On the Device:** The package, both ways of switching and the start straight into Qubix OS were tested on Dec 22, 2026.
  [Test 15](../6-hardware-tests.md#15-the-installed-package) has the steps and results.
- **In a Container:** 38 checks ran with Debian 13 and systemd, with [stand-ins](../../glossary.md) for the stock launcher, `fb_load` and the Wi-Fi settings.
  They cover things such as switching both ways, a restart, updates of both packages, one crash, many crashes, and removing it from
  outside and from inside.

**Next:** [The Design of the Apps](../4-apps/README.md) · **Back:** [Changing Qubix OS](../README.md)