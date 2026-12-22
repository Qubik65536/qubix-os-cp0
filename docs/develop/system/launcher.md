# The launcher and the package

## Switching the default launcher

![Settings, Launcher, with Start with set to Qubix](../../pictures/settings-launcher.png)

**Built** (Dec 22, 2026), and [tried on the device](../hardware-tests.md#15-the-installed-package), also the start straight
into Qubix OS. The Debian package puts Qubix OS beside the stock launcher as a tile there. [Installing Qubix OS](../../use/install.md) explains it for users. `stock` is the launcher that the device came
with.

```console
$ qubix launcher set qubix
Default is Qubix.
Applies on next boot.
$ qubix launcher status
Running    Stock
Next boot  Qubix
```

| Decision | Why |
| --- | --- |
| Installing changes neither what runs nor what starts | You can try Qubix OS and forget it again |
| The tile opens Qubix OS now and leaves the choice alone | Opening something isn't deciding on it |
| A new choice counts from the **next boot**. `--now` also opens it | Switching closes the apps that are open |
| Settings has a group Launcher with both: which one starts, and opening the stock one | It is used rarely, so it needs no tile. Search finds it by name |
| Opening the stock launcher asks first, choosing what starts doesn't | The first closes apps. The second is changed back with one key |
| After four ends within a minute the stock launcher is back and is the default again | Otherwise a Qubix OS that can't start would leave a device without a screen, at every boot. `status` tells the reason |
| Removing the package gives the screen and the next boot back, and keeps the user's files | Removing a program must not delete recordings |
| An update of either launcher leaves the running one alone | Neither may close apps with unsaved work |
| Home and All apps don't show Qubix's own tile | It would open what is open already |
| The user may join networks, restart and turn off without a password | Whoever holds the device could press its power key too. Everything else still asks |
| Starting straight into Qubix OS ends the maker's logo and sets the brightness that was chosen in Qubix OS, or all of it | The stock launcher does both when it starts. Without it the logo would keep the display, and the light would stay at 75% |
| The tile's picture is the cube of the lock screen, with stickers in the colours of the default theme and nothing behind it | It is the sign of Qubix OS. The other pictures there are coloured and have no background either |
| The package lets Wi-Fi and Bluetooth take turns on their one antenna, for both launchers | As the device comes, music from a phone breaks off. It is one file, it counts from the next restart on, and removing the package deletes it. A file that the maker puts there stays |
| "One moment..." stays until the other launcher is there | The change takes some seconds, and nobody should press Enter again |

## On the device

[The ./qubix command](../../make/commands.md#send-a-test-copy) shows how to use Qubix OS on a device.
This part explains how it gets there.

`./qubix push` ([device.ml](../../../scripts/qubix/lib/device.ml)) builds the root for arm64 Linux at
render scale 1 into `zig-out/device`, and reaches the device over ADB, which runs as root
there. A small shell script, `device.sh`, does the work on the device:

1. It finds the process that holds the display, `/dev/fb0`. That process's user is the user
   Qubix runs as, and its systemd user service is the stock launcher. No user or service name
   is written in the repository.
2. `push` copies the programs to `~/qubix-dev/bin` with `adb push --sync`, which skips
   unchanged files. An app of one's own is built with its `zig build device` step and
   installed, as below.
3. `start` saves the service's name, stops it, and starts `qubix-system` as that user in a
   session of its own, so it keeps running when ADB disconnects. `QUBIX_HOME`,
   `QUBIX_APPS` and `QUBIX_SETUP` point into `~/qubix-dev`, and standard error goes to
   `~/qubix-dev/qubix.log`.
4. When `qubix-system` ends, by `./qubix stop`, a crash or a signal, a trap in the script
   starts the stock launcher again.

**Installing one app.** `./qubix install --device` first asks the device whether Qubix is there
and whether the app is a built-in one, since a build takes longer than that. It then builds the
app and copies its program, `app.conf` and `icon.txt` to `~/qubix-dev/incoming`. When all of them
are there, the script gives them to the user and moves the folder to
the apps of the [test copy](../../make/commands.md#which-command-do-i-need) while that runs or when it is the only Qubix OS there, in
`~/qubix-dev/home/.local/share/qubix/apps/<name>`, or else to those of the installed one, in `~/.local/share/qubix/apps/<name>`. So Home never finds half an app. Home reads that
folder at its start and each time an app leaves the front
([system.zig](../../../system/system.zig), `resumed`); nothing tells a Home in front about a new app.
`uninstall --device` and `apps --device` run commands of the same script, which goes to the device
on standard input, so they don't depend on the version that the last push left there.

`./qubix screenshot` reads one frame from `/dev/fb_lcd` and writes it as a PNG. `./qubix key`
writes Linux input events into the keyboard's event file. Every program that reads the
keyboard gets them as key presses, so a check on the device can run without anyone at the
keys.

## The Debian package

`./qubix package` ([package.ml](../../../scripts/qubix/lib/package.ml)) builds the programs for arm64 Linux without debug
information and puts them into a package together with the files of [packaging](../../../packaging). A Debian package is an `ar`
archive of two `tar` archives, and [archive.ml](../../../scripts/qubix/lib/archive.ml) writes both, so no Debian tools are needed.
The files have no time in them: the same source gives the same package.

`./qubix package --install` (`install_package` in [device.ml](../../../scripts/qubix/lib/device.ml)) copies the package to `/tmp` on the
device and runs `apt-get install --reinstall` there, as root over ADB. Without `--reinstall`, `apt` says that a package of the same version is
"already the newest" and keeps the old programs.

Two launchers must never draw at once. Two files decide which one may:

| File | What it says |
| --- | --- |
| `~/.config/qubix/launcher` | `qubix` when Qubix OS starts with the device. Missing for the stock launcher |
| `$XDG_RUNTIME_DIR/qubix-launcher` | exists while Qubix OS has the screen. It is in memory, so a restart forgets it |

| Part | What it does |
| --- | --- |
| `qubix-launcher.service` | runs once before either launcher. If the first file says `qubix`, it makes the second one and sets the brightness of `settings.conf` |
| `qubix.service` | Qubix OS. systemd starts it only if the second file exists. It ends the stock launcher first, and `fb_load.service`, the [picture at the start](../hardware.md#checked-on-a-device) |
| `60-qubix.rules` | lets the user join networks, restart, turn off, and stop `fb_load.service`, but no other service |
| `APPLaunch.service.d/50-qubix.conf` | adds a condition to the service of the stock launcher: only without that file. So an update that starts it can't take the screen |
| `qubix-return.service` | removes the file, stops Qubix OS and starts the stock launcher. systemd runs it when Qubix OS ended four times within a minute, and `qubix launcher open stock` runs it too |
| `postinst` | writes a copy of the settings of Wi-Fi's firmware to `/usr/lib/firmware/updates/brcm`, with [turns for Bluetooth](../hardware.md#checked-on-a-device), if the ones given have none and nobody else put a file there. `postrm` deletes it. Its first line says that it is Qubix's |
| [`qubix`](../../../packaging/qubix) | the command. As root, over ADB or with `sudo`, it goes on as the user whose session runs |

The switch runs as a service of its own because stopping a launcher ends everything that it started, which may be the
command itself. For the same reason, removing the package from Qubix's own Terminal leaves Qubix OS running until the next start.

**Tested** in a container with Debian 13 and systemd, with stand-ins for the stock launcher, `fb_load` and the Wi-Fi settings: 38 checks, such as switching
both ways, a restart, updates of both packages, one crash, many crashes, and removing it from outside and from inside.
