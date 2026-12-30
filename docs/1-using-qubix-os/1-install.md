# Install Qubix OS

This page says how to put Qubix OS on your CardputerZero, open it, update it and remove it. It is installed beside the **stock launcher**,
the home screen that the device came with. Either one can start with the device.

> [!IMPORTANT]
> **The newest release is 0.1.2.** A test package of 0.1.0 was installed, used and removed on one CardputerZero on Dec 22, 2026, and the
> device started straight into Qubix OS. One of 0.1.1 was installed over 0.1.0 there on Dec 29, 2026. The [Hardware Tests](../3-changing-qubix-os/6-hardware-tests.md#15-the-installed-package) say
> what is still open. To look at Qubix OS without installing it, use
> [the emulator](../../README.md#try-it-on-your-computer).

## What You Need

- You need a CardputerZero with its stock system, Debian 13 for arm64.
- You need a way to the device from your computer. There are two:
  - **USB, with ADB:** ADB is a program that copies files to the device and runs commands there. It needs a USB-C data cable
    in the right USB-C port, the side switch on **Slave**, and ADB switched on in the Settings of the stock launcher.
    `adb devices` on the computer then lists the device.
  - **Wi-Fi, with SSH:** SSH gives you the command line of the device on your computer.
- You need the package, the file that installs Qubix OS. Download `qubix-os_0.1.2_arm64.deb` from the
  [newest release](https://github.com/Qubik65536/qubix-os-cp0/releases/latest). You can also [build it yourself](#build-the-package-yourself).

## Install

### Over USB

1. Connect the device, as above. It also needs Wi-Fi, as it downloads what Qubix OS needs.
2. In the folder with the package on your computer, type:

   ```sh
   adb shell mkdir -p /var/cache/qubix-updates
   adb push qubix-os_0.1.2_arm64.deb /var/cache/qubix-updates/
   adb shell apt-get update
   adb shell apt-get install -y --reinstall /var/cache/qubix-updates/qubix-os_0.1.2_arm64.deb
   ```

3. Wait for `Setting up qubix-os (0.1.2) ...` and the end of the command.
4. Restart the device once if you use Bluetooth. Wi-Fi reads its new settings only then.

### Over Wi-Fi

Use the name of your user and the address of the device instead of `ada@192.0.2.7`.

1. In the folder with the package on your computer, copy it to the device and install it:

   ```sh
   scp qubix-os_0.1.2_arm64.deb ada@192.0.2.7:
   ssh -t ada@192.0.2.7 "sudo apt update && sudo apt install ./qubix-os_0.1.2_arm64.deb"
   ```

2. Restart the device once if you use Bluetooth.

### On the Device Alone

You can also do it without a computer. In a terminal on the device, type:

```sh
curl -fLO https://github.com/Qubik65536/qubix-os-cp0/releases/download/v0.1.2/qubix-os_0.1.2_arm64.deb &&
sudo apt update &&
sudo apt install ./qubix-os_0.1.2_arm64.deb
```

`&&` runs the next line only if the one before it worked. If `curl` shows an error, nothing is installed: type all lines again.

**The device needs the internet for this.** `apt update` fetches the newest lists of packages. `apt`, the program that installs packages, also installs what Qubix OS needs: Rime, for Chinese input, and
programs that some apps use, such as `rpicam-apps` for Camera. To leave out the programs for apps, add `--no-install-recommends` after `apt install`.

### Build the Package Yourself

[Set Up Your Computer](../2-making-apps/01-set-up-your-computer.md#what-you-need) says what to install. It also needs `xz`. In the folder of the repository, type one of these:

| Command | What It Does |
| --- | --- |
| `./qubix package --install` | It builds the package and installs it over USB in one step. |
| `./qubix package` | It builds the package as `zig-out/package/qubix-os_0.1.2_arm64.deb`, with its checksum in a file beside it. |

**Don't install your own package with `apt`.** Our repository may have a package with the same number and size. `apt` then installs that one instead, also with `--reinstall`.
`./qubix package --install` installs exactly your build.

**Without USB,** use the `qubix-update` of the same source. It compares the checksum and installs exactly your file. The one of the release 0.1.1 still leaves the choice to `apt`. In the folder of the repository, type:

```sh
scp zig-out/package/qubix-os_0.1.2_arm64.deb* packaging/qubix-update ada@192.0.2.7:
ssh -t ada@192.0.2.7 "sudo apt update && sudo ./qubix-update --file ./qubix-os_0.1.2_arm64.deb"
```

## Open It

Choose the **Qubix** tile in the stock launcher. Apps that you opened there close. The first time, a greeting
[teaches you the keys](2-first-steps.md).

If the tile isn't there, restart the device, or type `qubix launcher open qubix` over SSH.

**Back to the stock launcher:** In Qubix OS, open Settings, Launcher, **Stock Launcher**, and choose Open.

The next start of the device still opens the stock launcher, so you can try Qubix OS without deciding anything.

## Choose Which One Starts

![In Settings, Launcher, Start With is set to Qubix.](../pictures/settings-launcher.png)

1. In Qubix OS, open Settings, Launcher.
2. On **Start With**, press **C** for Qubix or **Z** for the stock launcher.

It counts from the next start of the device. These commands do the same, in Terminal, over SSH or with `adb shell`:

| Command | What It Does |
| --- | --- |
| `qubix launcher status` | It says which one runs, and which one starts next time. `Test Copy` is one from a computer, see [Remove](#remove). `Unknown` means that it [can't tell](7-troubleshooting.md#installing-and-starting). |
| `qubix launcher set qubix` | It lets Qubix OS start with the device from now on. |
| `qubix launcher set stock` | It lets the stock launcher start with the device from now on. |
| `qubix launcher set stock --now` | It does the same, and opens the stock launcher at once. |
| `qubix launcher open stock` | It opens the stock launcher once, and leaves the choice as it is. |

```console
$ qubix launcher set qubix
The default is Qubix.
It applies on the next boot.
$ qubix launcher status
Running    Stock
Next Boot  Qubix
```

`--now` and `open` close the apps of the launcher that runs. Save your work first.

## Update

Install the newer package [in the same way](#install). Your apps, settings and files stay. [Update, Back Up and Recover](8-update-back-up-and-recover.md) has shorter ways for
the releases after 0.1.0, and says how to save your files and how to go back to the version before.

- **Over Wi-Fi:** Add `--reinstall` after `apt install` if the version number is still the same, or `apt` keeps the old
  one. The commands for USB have it already. A package that you built yourself needs [another way](#build-the-package-yourself).
- **A running Qubix OS** goes on with the version before, so nothing that you have open is lost. The new one starts with
  the device, or after `systemctl --user restart qubix.service`, which closes your apps.
- **An update of the stock launcher** doesn't take the screen from Qubix OS.

## Remove

1. Type one of these on your computer:

   ```sh
   ssh -t ada@192.0.2.7 sudo apt remove qubix-os    # over Wi-Fi
   adb shell apt-get remove -y qubix-os             # or over USB
   ```

   The stock launcher comes back at once, and starts with the device again. If Qubix OS started with it before and you install it again, it does so again from the next restart on.
   Only 0.1.2 and later remember that when you remove them. If you removed 0.1.1 or 0.1.0, type `qubix launcher set qubix` after you have installed Qubix OS again.
2. Restart the device once, so that Wi-Fi uses its own settings again.

**If it says that a test copy runs,** nothing is removed and nothing has changed. A [test copy](../2-making-apps/06-qubix-command.md#send-a-test-copy) is a second Qubix OS,
which somebody who changes Qubix OS sent from a computer. End it there with `./qubix stop`, or restart the device. Then remove the package.

**If it says that something can't be known, or that Qubix OS couldn't be stopped,** the package is removed all the same. The screen stays as it is until you
restart the device, and then the stock launcher is back.

You can also type `sudo apt remove qubix-os` in Qubix's own Terminal. Qubix OS then stays on the screen until you restart the
device.

**Your files stay:** recordings, photos, notes and songs in [your home folder](2-first-steps.md#where-your-files-are), and
also your settings and installed apps. `sudo apt purge qubix-os` keeps them too. To delete those too, look through the folders first, and then remove `~/.config/qubix`,
`~/.local/share/qubix` and `~/.local/state/qubix`.

## What Changes on the Device

The package with all apps takes about 4.5 MB to download and 75 MB of storage. The programs that `apt` installs with it come on top.

| What It Adds | What It Is For |
| --- | --- |
| `/usr/lib/qubix` | It has Qubix OS and its apps. |
| `/usr/bin/qubix` | This command [chooses the launcher](#choose-which-one-starts), and adds a [larger Chinese dictionary](4-typing.md#a-larger-chinese-dictionary). |
| Rime and Its Dictionary, from Debian | They find [whole Chinese sentences](4-typing.md#whole-sentences). They take 47 MB more. |
| A **Qubix** Tile in the Stock Launcher | It opens Qubix OS. |
| Three User Services, and a Small Addition to That of the Stock Launcher | They make sure that only one launcher uses the screen at a time. |
| A Service and a Script of the System, `qubix-leaving@.service` and `qubix-dark` | They count down the seconds while the device turns off, and make the screen dark when everything is saved. [How to turn off](3-home-screen.md#turn-off-or-restart) says when to use the power switch. The dark screen counts for the stock launcher and for commands too. |
| One File in `/usr/lib/firmware/updates/brcm` | With it, Wi-Fi and Bluetooth take turns on their one antenna. Without it, music from a phone breaks off. It counts from the next restart on. When an update brings new settings for Wi-Fi, this file is made again from them. If you change it yourself, it stays as you left it, also when you only add a note at the top. |
| A Rule in `/usr/share/polkit-1/rules.d/60-qubix.rules` | It lets [some things happen without a password](#what-programs-may-do-without-a-password). |

The releases after 0.1.0 also add these:

| What It Adds | What It Is For |
| --- | --- |
| `/usr/bin/qubix-update` and `/usr/bin/qubix-backup` | They [update Qubix OS](8-update-back-up-and-recover.md#update-with-qubix-update) and [save your files](8-update-back-up-and-recover.md#back-up-your-files). |
| `/etc/apt/sources.list.d/qubix-os.sources`, and Its Key in `/usr/share/keyrings` | With them `apt` finds [new versions of Qubix OS](8-update-back-up-and-recover.md#update-with-apt), and trusts only those that we signed. |
| `/var/cache/qubix-updates` | It has the packages of this version and the one before. They take about 10 MB. |

**It doesn't change** the stock launcher's files, your saved networks, passwords or anything in `/boot`. After the
installation the device looks as before, with one more tile. Bluetooth in the stock launcher should get steadier too, as
the file counts for the whole device. If your image already has a file of that name, it stays as it is.

### What Programs May Do Without a Password

The device asks for a password before most changes to the system. With Qubix OS **every program that you run, not only Qubix OS,** may do these
things without one:

- It may switch Wi-Fi on and off, and connect to networks and leave them.
- It may add, change and remove saved networks, and **read their passwords**.
- It may restart and turn off the device, unless somebody else is logged in too.
- It may end the logo that the device shows at the start.
- It may show the number that counts down while the device turns off.

The rule counts for users in the groups `netdev` and `sudo`, as the first user of the device is. Linux can't limit it to Qubix OS alone. So install only programs that you trust.

**To remove the rule,** give its file another ending, so that Linux doesn't read it. An update of Qubix OS then keeps it so:

```sh
rule=/usr/share/polkit-1/rules.d/60-qubix.rules
sudo dpkg-divert --local --rename --divert $rule.off --add $rule
```

Without the rule, changing networks in Qubix OS and turning the device off may ask for your password or fail, and the logo may stay longer at the start. To have the rule back, type
`sudo dpkg-divert --local --rename --remove $rule`, with the first line in front.

If something goes wrong, look in [Troubleshooting](7-troubleshooting.md#installing-and-starting).

**Next:** [First Steps](2-first-steps.md) · **Back:** [Using Qubix OS](README.md)
