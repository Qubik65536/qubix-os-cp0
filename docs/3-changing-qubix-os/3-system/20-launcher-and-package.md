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
| `qubix launcher status` | It says which launcher runs and which one starts next. `Running    Test Copy` stands for a [test copy](#the-test-copy), and `Unknown` means that [nobody can tell](#when-nobody-can-tell-what-runs). After many crashes it also tells the reason. |
| `qubix launcher set qubix` or `set stock` | It chooses the one that starts with the device. With `--now` it also opens it. |
| `qubix launcher open qubix` or `open stock` | It opens one now and leaves the choice alone. While a [test copy](#the-test-copy) has the screen, or [nobody can tell](#when-nobody-can-tell-what-runs), it refuses. |

With a word too many, the command shows its usage and changes nothing.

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
| Giving the screen back comes before saving the default and the reason. | A full or damaged card must not leave the screen empty. |
| Removing the package gives the screen and the next boot back, and keeps the user's files. | Removing a program must not delete recordings. |
| Installing it again brings the choice of Qubix OS back, from the next start on, also for a user who has logged out. A package that was purged forgets it. | Removing had made the stock launcher the default, so Qubix OS stayed away after the restart, and nothing said why. |
| A removal that stops halfway brings Qubix OS and the choice back. | A package that is still installed must not leave the screen empty. |
| Removing starts the stock launcher for one user at most: the one whose Qubix OS had the display. | There is one display for all users, and two launchers must never draw at once. |
| While a [test copy](#the-test-copy) runs, the package can't be removed, and nothing changes. It can be updated. | The stock launcher would draw over the test copy, and the launcher from before would be gone when the test copy ends. |
| The package depends on `procps`, the package with `pgrep` and `pkill`. | Without them nobody can tell whether a test copy has the screen. Every image of Raspberry Pi OS has it. |
| When nobody can tell whether a test copy runs, no launcher opens and `./qubix` changes nothing. The package can be removed all the same. | A guess could put two launchers on the screen. A refused removal would be refused for ever where `pgrep` can't be repaired. |
| An update of either launcher leaves the running one alone. | Neither may close apps with unsaved work. |
| Home and All Apps don't show Qubix's own tile. | It would open what is open already. |
| The user may join networks, restart and turn off without a password. | Whoever holds the device could press its power key too. [What the rule allows](#what-the-rule-allows) says what this costs. |
| The command works for the user whose program has the screen, or else for the only one with a session. If two could be meant, it refuses. | A guess would change the launcher, or put an app, in the home folder of somebody else. |
| Starting straight into Qubix OS ends the maker's logo, and sets the brightness chosen in Qubix OS, or all of it. | The stock launcher does both when it starts. Without it the logo would keep the display, and the light would stay at 75%. |
| The package lets Wi-Fi and Bluetooth take turns on their one antenna, for both launchers. | As the device comes, music from a phone breaks off. It counts from the next restart, and removing the package undoes it. A file that somebody else put there stays, and so does ours if someone changed it. |
| Our copy of Wi-Fi's settings follows the maker's. | Linux reads the copy instead of the maker's file. Without this, an update of the firmware would never reach Wi-Fi. |
| A new version of an app is made complete beside the apps, and then takes the place of the old one. | A full disk or a pulled cable must not cost the version that works. |
| Installing and removing an app touches only a folder whose `app.conf` has its name, and follows no link. | Whatever else is there belongs to the user. |
| Remove on Home deletes only the folder that was there when it asked, with the same name in `app.conf` and with its program. It looks before it moves the folder aside and again before it deletes it. | While the question is open, another folder can take that place. One that did goes back, and Home says `The folder of the app was changed.` |
| Store and Remove on Home take turns, with a lock on `.qubix-store`, the folder for unfinished work. Home waits a second, and then says `Store is working on an app.` | Both move apps aside there and delete what is left over. |
| A name that Qubix OS uses itself is refused when an app is made, checked and installed, also by the Store. Home leaves out an older app with one, also when a build has no program for the name. | Which app a name opens must not depend on the build. |
| An app that Home would have no place for isn't installed, neither by `./qubix` nor by the Store. | Home shows 96. One more would push another app off it, and nobody would see which. |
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
| [`qubix`](../../../packaging/qubix) | It is the command. As root, over ADB or with `sudo`, it goes on as the user [whose session is meant](#whose-session-is-meant). |
| [`rime-ice`](../../../packaging/rime-ice) | It adds and removes the [larger Chinese dictionary](10-chinese-input.md), for `qubix rime-ice`. |
| `qubix-launcher.service` | It runs once before either launcher. If the first file says `qubix`, it makes the second one, sets the pin of the display's light low with `light-pin`, and sets the brightness of `settings.conf`. It finds and reads that file as [settings.zig](../../../kit/settings.zig) does, also when `XDG_CONFIG_HOME` moves it for the user's services, or when it is longer than [8 KB](../4-apps/README.md#rules-for-all-apps). Without a valid one it is 100%. A light that doesn't say its brightest value stays as it is, and the launcher starts all the same. The stock launcher does the last two itself. |
| [`light-pin`](../../../packaging/light-pin) | It sets the level that the [pin of the light](../5-hardware.md#checked-on-a-device) rests at, with `gpioset` of Debian's `gpiod`. Low is dark at a brightness of 0, and high is lit. The user's group `gpio` may do this. Without that chip it does nothing. When the chips can't be listed or the pin can't be set, it says so in the log, and the launcher starts all the same. |
| `qubix.service` | It is the service of Qubix OS. systemd, which starts the services of Linux, starts it only if the second file exists. It first ends the stock launcher and `fb_load.service`, the [picture at the start](../5-hardware.md#checked-on-a-device). Qubix OS starts only when systemd says that the stock launcher has ended or isn't there. Otherwise the start fails, and after four tries the stock launcher keeps the screen and is the default again. A device without the stock launcher starts all the same. A Qubix OS that ends is started again after a second. When it is stopped, it closes its apps first, and has 10 seconds. |
| `APPLaunch.service.d/50-qubix.conf` | It starts the stock launcher only while the second file is missing. So an update that starts it can't take the screen. |
| `qubix-return.service` | It stops Qubix OS, removes the second file and starts the stock launcher. systemd runs it after four ends within a minute, and `qubix launcher open stock` runs it too. Only then does it save the default and the reason. What fails is in its log. The second file stays, and the stock launcher doesn't start, until systemd says that Qubix OS has ended, as only one may draw. |
| [`qubix-leaving@.service`](../../../packaging/qubix-leaving@.service) | It counts down the seconds while the device [turns off or restarts](07-screen-lock-and-battery.md#from-turn-off-to-no-power), as `qubix-system --leaving`. It is a service of the system, as those of the user end first. |
| [`dark-when-off`](../../../packaging/dark-when-off) | As `/usr/lib/systemd/system-shutdown/qubix-dark` it makes the display black and turns its light off once the card is closed. For a restart it keeps the light on. It is the last step before the device is off. |
| `60-qubix.rules` | It lets a user in the groups `netdev` and `sudo` do [a few things without a password](#what-the-rule-allows). |
| `postinst`, `postrm` | They write and delete a copy of the settings of Wi-Fi's firmware in `/usr/lib/firmware/updates/brcm`, with [turns for Bluetooth](../5-hardware.md#checked-on-a-device). It is written only if the given settings have no turns and nobody else put a file there. Its first line says that it is from `qubix-os`, and the second has a checksum of the rest. The file is ours only if both lines are in their places and the checksum is right. An older version wrote no checksum, and its file counts as ours too. Any other file with our name in it was changed by someone and stays: with a note above or between the two lines, or with a damaged checksum. Both scripts have the same function for this, `whose`. |
| [`qubix-update`](../../../packaging/qubix-update), [`qubix-backup`](../../../packaging/qubix-backup) | They [update Qubix OS](21-updates-and-images.md#qubix-update) and [save the user's files](21-updates-and-images.md#qubix-backup). |
| [`qubix-os.sources`](../../../packaging/apt/qubix-os.sources) and the Key | They tell `apt` where [our repository](21-updates-and-images.md#the-site) is. |
| `preinst`, `postinst`, `postrm` | They also look after the file of the repository and the folder for updates. [The Scripts of the Package](21-updates-and-images.md#the-scripts-of-the-package) says when. |
| `triggers` | It asks dpkg to run `postinst` again after a package changed something in `/usr/lib/firmware`. This is a *file trigger*. Only the copy of the settings is written again then. |
| `prerm` | It makes the stock launcher the default again, for every user who is logged in, and stops Qubix OS. While a test copy of any user runs, or its script, it refuses before it changes anything, and dpkg keeps the package. It looks for the processes, not for a file, so nothing that a crash left can block a removal. When [nobody can tell](#when-nobody-can-tell-what-runs), it goes on, but stops no launcher. Before an update it does nothing, and neither when another package only makes dpkg configure this one again later. |
| The Two Notes of `prerm` | They tell `postinst` and `postrm` [what a removal has changed](#when-a-removal-stops). |

When a start of Qubix OS is refused, `qubix launcher open qubix` deletes the second file again if it has made it. `prerm`, `postinst` and `postrm` leave all
sessions alone when dpkg works on a system in another folder (`DPKG_ROOT`), as for an image.

Stopping a launcher ends everything that it started, which may be the command itself. So the change runs as a service of its own.
For the same reason, removing the package from Qubix's own Terminal leaves Qubix OS running until the next start. `prerm` finds this out from its own
*control group*, the group in which Linux keeps the processes of a service. When it can't read that, it leaves Qubix OS running too.

### When a Removal Stops

dpkg runs `prerm` first, and can still stop after it. So `prerm` writes down what it changes:

| Note | What It Says | Who Uses It |
| --- | --- | --- |
| `/var/cache/qubix-updates/launcher-<ID of the user>` | This user had chosen Qubix OS. It is on the card before the choice changes, and without it the choice stays. | `postinst` makes the choice again when the removal stops or the package comes back, whether or not the user is logged in. It deletes the note only when the choice is on the card, or when the account is gone. So the note counts once, and a second try of the same removal keeps it. |
| `/run/qubix-os-stopped` | It has the users whose Qubix OS was stopped, and first the one that had the display. It is in memory. | When the removal stops, `postinst` opens Qubix OS again, unless the stock launcher runs by now. After the removal, `postrm` starts the stock launcher for the first of them, if no launcher of any user runs. |

`postinst` calls `qubix launcher restore` for the choice, which needs no service of the user. After an installation it doesn't make the second file, which
would say that Qubix OS has the screen now.

All three scripts look at a session in the same way, with the same function: its folder in `/run/user` has a number of 1000 or more, an account and a bus,
through which its services answer. A launcher counts as ended only when systemd says `inactive` or `failed`. A failed question is no answer, so the second
file stays and nothing starts.

### When Nobody Can Tell What Runs

`pgrep` looks for the processes of a test copy. It ends with 0 when it finds one and with 1 when it finds none. With 2 or 3 it failed, and the shell gives 126 or 127
when it can't be run or is missing. Those are no answer, so they never count as "none":

| Who Asks | What Happens Without an Answer |
| --- | --- |
| `./qubix push`, `stop`, `log`, and the commands for apps on the device | The script looks for `pgrep` and `pkill` before anything else, also where only the stock launcher is. It says that it can't be known what runs, and nothing is built, sent, started or ended. If the answers stop later, the command stops there. |
| `./qubix key` | It sends no keys, unless `--any` is there. |
| `./qubix package --install` | It doesn't ask, as it starts and stops nothing. `apt` installs `procps` with the package. |
| `qubix launcher status` | It says `Unknown` if no service of a launcher runs either, and why. |
| `qubix launcher open` and `set … --now` | They open nothing. `set` still saves the choice. |
| `prerm` | It makes the stock launcher the default, and leaves whatever has the screen alone until the restart. It does the same when it can't tell whether it runs in Qubix's own Terminal. |
| `postrm` | It starts no launcher, and says that a restart helps if the screen is empty. |

### Whose Session Is Meant

Over ADB and with `sudo` a command runs as root, but the launcher belongs to a user. `qubix` on the device and `./qubix` find that user in the same
way, with the same two functions, `display_programs` and `session_users`:

1. It is the user of the program that draws on the display, `/dev/fb0` or `/dev/fb_lcd`. Services, with a user ID below 1000, don't count.
2. If nobody draws, it is the only user with a folder in `/run/user`.
3. If two users could be meant, the command names them and stops.

### What the Rule Allows

[`60-qubix.rules`](../../../packaging/60-qubix.rules) is a rule of *polkit*, the part of Linux that decides who may do what only the administrator may.
It answers yes for a user who is in the groups `netdev` and `sudo`, as the user of the stock system is:

| What It Allows | Why Qubix OS Needs It |
| --- | --- |
| Switch Wi-Fi on and off, look for networks, and connect or disconnect any connection | Network and Settings do this. |
| Add, change and remove saved networks for all users. This includes **reading their passwords**. | Joining a network saves it. NetworkManager has one permission for all of this. |
| Restart and turn off the device, unless another user is logged in | Settings and Home do this. |
| Stop `fb_load.service` | Its picture would keep the display at the start. |
| Start and stop `qubix-leaving@.service`, and no other service | It counts the seconds until the device is off. Its name must say `off` or `restart`, a theme and a number. |

**Every program of that user may do these things without a password,** not only Qubix OS: polkit sees the user, and not which of their programs asks.
Three narrower rules were looked at and don't work:

- *Only a user who sits at the device.* polkit has `subject.active` and `subject.local` for this. They are true for a program in a login session at a
  seat. Qubix OS is a service of the user, outside of any session, so it would be refused.
- *Only the service of Qubix OS.* `subject.system_unit` is there only for services of the system, not for those of a user.
- *Only some networks.* NetworkManager gives polkit no details of a request, and neither does the part of systemd that restarts the device.

To remove the rule, see [Install Qubix OS](../../1-using-qubix-os/1-install.md#what-programs-may-do-without-a-password).

### Making the Package

`./qubix package` builds the programs for arm64 Linux without debug information, and packs them with the files of
[packaging](../../../packaging). A Debian package is an `ar` archive of two `tar` archives. [archive.ml](../../../scripts/qubix/lib/archive.ml)
writes them itself, so Debian's tools aren't needed, only `xz`. No file has a time in it: building
the same source again in the same folder, with the same versions of Zig, Rust and `xz`, gives the same package. In another folder the apps in Rust can differ
a little, as Cargo makes names from the place of the source, and these decide the order of the code. The programs have no debug information, and no path
of the computer that built them: the build shortens those that Rust writes for its messages, also when the path of the checkout has a space. Your own flags for
Rust stay. There are two cases in which the paths stay too, both from a file of settings for Cargo, such as `~/.cargo/config.toml`:

- It has `rustflags` for one target. Cargo then ignores those for all targets, and the build can't see what is in the file.
- It has `rustflags` as one text rather than a list, and the path of the checkout has a space.

`./qubix package` looks for the path of the checkout in each program, and names those that have it. The package is made all the same.

`./qubix package` also writes the checksum of the package into a file beside it, `….deb.sha256`, which `qubix-update --file` asks for.

`./qubix package --install` copies the package to a new folder in `/var/tmp` on the device and installs it there, as root over
[ADB](../../glossary.md). `apt` only says what else the package needs and installs that, and `dpkg` unpacks exactly this file, as in [qubix-update](21-updates-and-images.md#qubix-update). From the repository `apt` would take another build with the same version and size in its place.
First it finishes what an installation from before left half done. A settings file of another package that the user changed stays as it is, as nobody can answer the question about it over ADB.

### The Test Copy

`./qubix push` builds Qubix OS for arm64 Linux at render scale 1 into `zig-out/device`. ADB runs as root on the device. A small shell
script, `device.sh`, which is a text in [device.ml](../../../scripts/qubix/lib/device.ml), does the work there:

1. It finds [whose session is meant](#whose-session-is-meant). This is the user Qubix OS runs as, and the service of the program that
   has the display is the launcher to come back to: the stock one, or an installed Qubix OS. So no user or service name is written in the repository.
2. A test copy that runs already ends once everything is built, and its launcher comes back. The script waits up to 20 seconds for both. If the test copy goes on,
   nothing is sent, and its files stay as they were. Otherwise it could open programs of two builds.
3. The programs go to `~/qubix-dev/bin` with `adb push --sync`, which skips unchanged files. Then the built-in apps that this build doesn't have are deleted there,
   and an app of your own that `push` names is installed. If something fails here, no test copy runs, and the launcher from before has the screen.
4. The script goes on in a service of its own (`systemd-run`), because the device ends everything that ADB started when ADB disconnects. A lock lets
   only one do this. It stops the launcher, and looks whether the screen is free: whether the service has ended, and no other program of the user has `/dev/fb0` open.
   A service that isn't there is no error. If the screen isn't free after 5 seconds, it starts nothing.
5. Then it starts `qubix-system`. `QUBIX_HOME`, `QUBIX_APPS` and `QUBIX_SETUP` point into `~/qubix-dev`, and
   messages go to `~/qubix-dev/qubix.log`.
6. `push` waits until `qubix-system` has the display open, and still has it a second later. If this doesn't happen within about 30 seconds, it ends the
   test copy and shows the last lines of its log.
7. When `qubix-system` ends, by `./qubix stop`, a crash or a signal, the script turns the light on if it was off, and starts the
   launcher from before. If systemd refuses that, as after many starts in a minute, the script resets the count and tries once more. `stop` waits for all of
   this, and starts the launcher itself if the script was killed.

### One Device for the Whole Command

A command asks `adb devices` once, and then gives the serial number to every call of `adb` with `-s`, also to those that clean up. A build takes minutes,
in which someone may connect another device. When a call fails and the serial number isn't in `adb devices` any more, the command says so and stops.
Two devices that give the same serial number can't be told apart in this way.

### Installing One App

`./qubix install --device` first asks the device whether Qubix OS is there, whether the app comes with it and whether Home is full, since a build takes
longer than that. It also decides then which Qubix OS gets the app. It copies the app's program, `app.conf` and `icon.txt` to a new folder `~/qubix-dev/incoming.…`, so
two commands at once don't mix their files. Only when all are there does the
script move the folder, so Home never finds half an app. If the test copy started or ended since the first question, it stops and changes nothing:

| Which Qubix OS | The App Goes To |
| --- | --- |
| The Test Copy, While It Runs or When It Is the Only One | `~/qubix-dev/home/.local/share/qubix/apps/<name>` |
| The Installed One | `~/.local/share/qubix/apps/<name>` |

**The Swap.** On the computer and on the device, a version that is there moves to a folder beside the apps first, `.qubix-install`, and the new one then
moves to its place. If the second move fails, the first is taken back. If the command dies in between, the next one finds the old
version there and puts it back if its place is empty. If the [complete](15-how-apps-run.md#where-installed-apps-are) app is there, the old version goes. If a damaged one or
something else is there, it waits, and the command says so. A new version is checked in the same way before the old one moves. A lock lets one command at a time do this. [installed.ml](../../../scripts/qubix/lib/installed.ml) does it on the computer.
There, `QUBIX_APPS` can name several apps folders side by side, which share this one. So the file `for-<name>` has the name of the folder that an old version is
from, and only a command for that folder touches it. An old version without this file is from an older command. It stays, and the command names it.

Home reads that folder at its start and each time an app leaves the front (`resumed` in [system.zig](../../../system/system.zig)).
Nothing tells a Home in front about a new app. `uninstall --device` and `apps --device` send the script along, so
they don't depend on the version that the last push left there.

### Looking at the Device from the Computer

`./qubix screenshot` reads one frame from `/dev/fb_lcd` and writes a PNG. `./qubix key` writes key events into the keyboard's event
file. Every program that reads the keyboard gets them as key presses, so a check needs nobody at the keys.
[Check the Device from Your Computer](../../2-making-apps/06-qubix-command.md#check-the-device-from-your-computer) shows both.

`./qubix mirror` starts one Python program on the device, as an argument of `adb exec-out`, so no file of it is ever there. It asks `/dev/fb0` for its format
and the length of a row, says them in one line, and then sends each frame that has changed. [mirror.ml](../../../scripts/qubix/lib/mirror.ml) refuses a format
that it doesn't know, takes the padding off the rows and gives the pictures to `ffplay` and `ffmpeg`.

- When the picture stands still, one frame still comes each second. So the device finds out that nobody reads any more, and ends its program. It also ends when
  a frame can't go out for 5 seconds, because ADB may not notice a pulled cable by itself.
- `ffplay` is told of four times as many pictures a second as there are, so it shows each at once, and nothing piles up while its window opens.
- `ffmpeg` notes when each picture comes, so a still screen lasts as long in the video as it did.
- `ffmpeg` writes into a new file beside the one that was asked for, and reports how many pictures are in the video. A file without one is deleted. Otherwise it
  gets its name with a hard link, which never replaces a file. Where the file system has none, an empty file that must be new takes the name first.

## Tested

- **Automatically:** `dune test` runs the scripts of the package and of the device in a scratch folder, with stand-ins for the programs of the
  system. It covers whose session is meant, the start and end of a test copy with launchers and programs that don't end or don't start, a push whose transfer breaks, removing and updating the package beside a test copy, removals that stop halfway, with two users, without room for a note and with services that don't answer, all of this with `pgrep` and `pkill` missing or failing, another device that comes during a build, who gets the screen when something can't be saved, stopped or started, updates of the firmware with changed and unchanged copies, and apps whose installation fails or stops at
  each step.
- **On the Device:** The package, both ways of switching and the start straight into Qubix OS were tested on Dec 22, 2026.
  [Test 15](../6-hardware-tests.md#15-the-installed-package) has the steps and results.
- **In a Container:** 38 checks ran with Debian 13 and systemd, with [stand-ins](../../glossary.md) for the stock launcher, `fb_load` and the Wi-Fi settings.
  They cover things such as switching both ways, a restart, updates of both packages, one crash, many crashes, and removing it from
  outside and from inside. The scripts of the package also ran there with dpkg, without systemd: removing, updating and deconfiguring it beside a program with the path
  of a test copy. On Dec 30, 2026 they ran with dpkg and systemd, two users and a stand-in for Qubix OS: removing from outside and from its Terminal,
  removals that stop, a user who has logged out, a home folder that can't be written, and services that don't answer.

**Next:** [Updates and Images](21-updates-and-images.md) · **Back:** [Changing Qubix OS](../README.md)
