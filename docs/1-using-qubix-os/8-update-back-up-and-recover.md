# Update, Back Up and Recover

This page says how to get a newer Qubix OS, how to save your files, and what to do when an update goes wrong.

> [!IMPORTANT]
> **`qubix-update`, `qubix-backup` and the APT repository come with 0.1.1.** If you have 0.1.0, make the first update [by hand](#update-from-010). On Dec 29, 2026, `qubix-update` installed
> a test package of 0.1.1 on one device, went back to 0.1.0 and forward again. The [Hardware Tests](../3-changing-qubix-os/6-hardware-tests.md#22-updates-and-backups) say what is still open.

**On this page:** [Update from 0.1.0](#update-from-010) · [Update with qubix-update](#update-with-qubix-update) · [Update with apt](#update-with-apt) ·
[Back Up Your Files](#back-up-your-files) · [Recover](#recover) · [Planned](#planned)

An update keeps your settings, scores, apps and files. It closes nothing: Qubix OS goes on with the version before, and the new one starts with the device.

## Update from 0.1.0

**You need** the internet, about
350 MB of free storage and a charger. In Terminal or over SSH, type this:

```sh
version=$(curl -fsSL https://api.github.com/repos/Qubik65536/qubix-os-cp0/releases/latest | sed -n 's/.*"tag_name": *"v\([0-9.]*\)".*/\1/p')
echo "The newest version is $version."
sudo mkdir -p /var/cache/qubix-updates
cd /var/cache/qubix-updates
df -h /
sudo curl -fLO "https://github.com/Qubik65536/qubix-os-cp0/releases/download/v$version/qubix-os_${version}_arm64.deb" &&
sudo curl -fLO "https://github.com/Qubik65536/qubix-os-cp0/releases/download/v$version/qubix-os_${version}_arm64.deb.sha256" &&
sha256sum -c "qubix-os_${version}_arm64.deb.sha256" &&
sudo apt update &&
sudo apt install "./qubix-os_${version}_arm64.deb"
```

- `df` shows the free storage under `Avail`.
- `sha256sum` says `OK` when the download is complete. Each release from 0.1.1 on has the file with the checksum. For 0.1.0 itself see [below](#go-back-to-010-by-hand).
- `&&` runs the next line only if the one before it worked.

**Don't put the package into `/tmp`.** On this device that folder is in the memory, which is small and also needed by the installation. `/var/cache/qubix-updates` is on the card.

Restart the device when it suits you. From then on you have the tools below.

## Update with qubix-update

`qubix-update` finds the newest version, checks it and installs it. It also keeps the version before, if it can. [What Rollback Installs](#what-rollback-installs) says which one that is.

```console
$ qubix-update --check
Installed  0.1.2
Newest     0.1.2
Rollback   0.1.1
Qubix OS is up to date.
```

| Command | What It Does |
| --- | --- |
| `qubix-update --check` | It says whether there is a newer version, and changes nothing. |
| `sudo qubix-update --install` | It downloads the newest version, compares its checksum and installs it. |
| `sudo qubix-update --file <path>` | It installs a package that is already on the device. The file with the checksum, `<path>.sha256`, has to be beside it. |
| `qubix-update --last-result` | It says how the last installation ended. |
| `sudo qubix-update --rollback` | It installs an earlier version that is kept on the device. A second time it goes forward again only [if the newer one is kept too](#what-rollback-installs). |
| `qubix-update --restore-launcher` | It gives Qubix OS the screen and the next start back. See [Recover](#recover). |

- **It asks three servers in turn:** `apt.qubik65536.top`, and its official mirrors `apt.ixor.tech` and `apt.qubik.top`. When none answers, it asks GitHub. It believes a mirror only what has our signature.
- **It stops before it changes anything** when the download is damaged, or when less than 256 MB would stay free.
- **You may close Terminal when it says so,** after a second or two. The download and the installation go on by themselves. Later, `qubix-update --last-result` says how it ended. Don't turn the device off.
- **A version that doesn't work** is never the one to go back to, however often you try to install it.
- **It never installs an older version by itself.** For that there are `--rollback` and `--file`.

### What Rollback Installs

`qubix-update --check` names the version after `Rollback`. This depends on how you made the last update:

| Last Update | First Rollback | Second Rollback |
| --- | --- | --- |
| `sudo qubix-update --install` | It installs the version from before, if its package is kept. | It goes forward again. |
| `sudo apt upgrade` | It installs the package that `qubix-update` installed last. If there is none, it stops and changes nothing. | It goes back further or stops, as `qubix-update` doesn't have the package from `apt`. |

**To get the newest version again,** type `sudo qubix-update --install`. If you are back at 0.1.0, which has no `qubix-update`, follow [Update from 0.1.0](#update-from-010).

**An update from 0.1.1** is done by the `qubix-update` of 0.1.1. If it didn't install your 0.1.1 itself, it first fetches the released package of 0.1.1 from GitHub:

| What Happens | What Rollback Installs Afterwards |
| --- | --- |
| It gets the package, and your 0.1.1 is the released one. | It installs the released 0.1.1. |
| It says that the package `couldn't be found` or `couldn't be downloaded`, or that your 0.1.1 `isn't the released one`. | It installs the package that `qubix-update` installed last. That can be a test build, also one with the number 0.1.1. |
| It says the same, and `qubix-update` has never installed anything. | There is nothing to go back to, and `--check` says `None`. |

**Two packages can have the same number,** and only the checksum tells them apart. After the update, look at the list of kept packages:

```console
$ cat /var/cache/qubix-updates/kept
current 5b1f… 0.1.2
previous 0dde841cd2c938764ebd192dedd02ebb5dc33afbac548413b185fe6e0a888f4e 0.1.1
```

- Right after `sudo qubix-update --install`, `--rollback` installs the package after `previous`. Right after `sudo apt upgrade` to a newer version, it installs the one after `current`.
- **When a line begins with `pending`,** the list wasn't finished after the last installation, and `previous` can name the wrong package. Type `qubix-update --check` then. The version after `Rollback` is the one that `--rollback` installs.
- The checksum in this example is that of the released 0.1.1. Each [release](https://github.com/Qubik65536/qubix-os-cp0/releases) from 0.1.1 on has its own in the `.sha256` file.
- If it is another one and you want the released version, download that and [install it with `--file`](#recover).

## Update with apt

`apt` can update Qubix OS together with everything else. The package sets this up by itself, so after the update from 0.1.0 these two are enough:

```sh
sudo apt update
sudo apt upgrade
```

**To set it up by hand,** also before Qubix OS is installed, fetch the key and the file with the address:

```sh
sudo curl -fsSL -o /usr/share/keyrings/qubix-os-archive-keyring.gpg https://apt.qubik65536.top/key.gpg &&
sudo curl -fsSL -o /etc/apt/sources.list.d/qubix-os.sources https://apt.qubik65536.top/qubix-os.sources &&
sudo apt update &&
sudo apt install qubix-os
```

The key signs the list of packages. Its fingerprint is `AC6F 8B8F 8963 6C36 D362 8E41 3C23 91BF BDFA F5CB`.

**To use a mirror,** write `https://apt.ixor.tech/apt` or `https://apt.qubik.top/apt` after `URIs:` in `/etc/apt/sources.list.d/qubix-os.sources`. **To stop looking for updates there,** add the line
`Enabled: no` to that file. An update of Qubix OS keeps your changes.

## Back Up Your Files

`qubix-backup` puts what you made with Qubix OS into one file. It needs no `sudo`.

1. Close your apps, or at least save your work.
2. Type `qubix-backup --export`. It says where the file is, such as `~/qubix-backup-20261228-120000.tar.gz`.
3. Copy the file to a computer, with the name of your user and the address of your device:

   ```sh
   scp 'ada@192.0.2.7:qubix-backup-*.tar.gz' .
   ```

| In the Backup | Not in the Backup |
| --- | --- |
| Settings, and the Order of Home | Saved Wi-Fi Networks and Paired Bluetooth Devices |
| Scores and Levels of Games | Programs from `apt` and Official Apps |
| Apps That You Installed from the Store or a Computer | Settings of Linux, Such as the Time Zone |
| Notes, Tracks, Readings of Listener, and the Loop of Tracker | What the Compilers Made from Your Programs |
| Your Programs in Python, OCaml, Rust and Go | Links, Which It Names at the End |
| Music, Photos, Recordings and Screenshots, with `--include-media` | Other Files in Your Home Folder |

**Keep the file to yourself.** It has your notes, and the passwords of your channels in Messages.

**Keep it out of the folders that it saves,** such as `~/python`. `qubix-backup` refuses that, as the backup would have itself in it. Your home folder is fine.

**One backup has up to 20,000 files and folders.** If it says that there are more, leave out `--include-media`, or move folders away that aren't from Qubix OS.

**To bring the files back,** on the same device or another one:

1. Type `qubix-backup --verify <file>`. It says whether the file is complete, and changes nothing.
2. Go to the stock launcher, over ADB or SSH: `qubix launcher open stock`. While Qubix OS runs, its apps would save over the restored files.
3. Type `qubix-backup --restore <file>` there. Files that it replaces go into a folder `qubix-replaced-…` in your home folder. Files that the backup doesn't have stay.
   If a link is where a file of the backup belongs, it stops and changes nothing, as the file behind the link belongs to something else.
   You may stop it with Ctrl+C: then all files go back.
4. Type `qubix launcher open qubix`.

Over ADB you are root, so add `--user ada` with the name of your user to `qubix-backup`. Restore only your own backups: they can have apps in them.

## Recover

| What Happened | What to Do |
| --- | --- |
| The new version is worse than the one before. | Type `sudo qubix-update --rollback`, and restart the device. |
| You went back, and want the newest version again. | Type `sudo qubix-update --install`. From 0.1.0, follow [Update from 0.1.0](#update-from-010). |
| There is no package to go back to. | Download an older one and its `.sha256` file from the [releases](https://github.com/Qubik65536/qubix-os-cp0/releases) into one folder, and type `sudo qubix-update --file <path>`. For 0.1.0 see [below](#go-back-to-010-by-hand). |
| `apt update` complains about a missing key after you went back to 0.1.0. | That version has no key for the repository. Type the last line of [Go Back to 0.1.0 by Hand](#go-back-to-010-by-hand). |
| Terminal was closed during an update. | Type `qubix-update --last-result`. If an installation still runs, it says so. |
| The power went during an update, or `dpkg was interrupted`. | Type `sudo dpkg --configure -a`, and then `sudo apt --fix-broken install`. If Qubix OS still doesn't start, type `sudo qubix-update --rollback`. |
| After an update of the stock launcher, that one has the screen. | Type `qubix-update --restore-launcher`. It changes nothing if all is well, so you can always try it. |
| The screen is empty or frozen. | Type `qubix launcher set stock --now` over ADB or SSH. If that doesn't help, restart the device. |
| `Only 120 MiB are free on /` | Delete something first. Settings, Device, Storage shows how full the card is. `sudo apt clean` deletes packages that are installed already. |
| `Another qubix-update is working.` | Wait until it has ended. An installation goes on when you close Terminal. |
| `Neither the mirrors nor GitHub answered.` | Check the network, and try again. |
| `… is missing or has no checksum` | `--file` needs the package and its `.sha256` file in the same folder. Download both. |
| `Version … is only half installed or damaged` | Type `sudo qubix-update --install`. If it says that the servers have no newer one, type `sudo qubix-update --rollback`. |
| `Another program changed Qubix OS meanwhile` | `apt` or Settings installed something during the download, perhaps the same version once more. Type `qubix-update --check` to see which one is there. |
| `Your files grew while the backup was written` | Something was recorded or copied meanwhile. Stop that, and type `qubix-backup --export` again. |
| `The backup is in …, but nobody knows whether it would survive a power cut now` | The card had a problem at the very end. Type `sync`, and then `qubix-backup --verify <file>`. Copy the backup to a computer. |
| The power went while a backup was made. | There is no backup yet, only a hidden file. Type `rm ~/.qubix-backup-*`, or use the folder that you chose. Then type `qubix-backup --export` again. |
| `The installed … isn't the released one` | Somebody built the installed version. The update goes on, but `--rollback` can't bring that build back. Keep its package if you need it. |
| `… was changed while it was read` | Something wrote into the backup while it was restored, such as a copy that wasn't finished. Nothing was restored. Wait for it, and try again. |
| `Version … needs at least …` | Your version is too old to go straight to the newest one. Install the version that it names first, with `--file`. |
| `… files couldn't go back` | Restoring a backup stopped halfway. The files from before are in the folder `qubix-replaced-…` that it names. Don't delete it, and copy them back by hand. |
| `apt couldn't install …, and … is still there` | Your version still works, so don't go back. The end of `/var/cache/qubix-updates/last-install.log` says why, such as a package that Qubix OS needs and `apt` can't install. Put that right, such as with `sudo apt update` or `sudo apt --fix-broken install`, and try the update again. |
| `apt couldn't install …`, without `is still there` | The new version may be there only in part. The whole story is in `/var/cache/qubix-updates/last-install.log`. Type `sudo qubix-update --rollback`. After going back to 0.1.0 there is no `qubix-update`, so the message has the command for `apt` that you type instead. |
| `The card didn't confirm what was written` | The card is full or has a fault. Nothing was installed. Look at Settings, Device, Storage, and save your files. Then try again. |
| `The card didn't confirm which packages are kept` | The new version is installed all the same. Look at Settings, Device, Storage, as the card is full or has a fault. `qubix-update --check` says what you can go back to. |
| `… is damaged, so nobody knows what the packages in … are for` | Nothing was changed. Type `sudo rm /var/cache/qubix-updates/kept` to go on. The version from before can't come back with `--rollback` then, so copy its package from the folder `packages` first if you want it. |
| `Another program is changing Qubix OS` | `apt` is at work. Wait until it has ended, and type `qubix-update --check` again. |

### Go Back to 0.1.0 by Hand

The release 0.1.0 has no `.sha256` file, so its checksum is here. You only need this when `sudo qubix-update --rollback` can't help. In Terminal or over SSH, type:

```sh
old=0.1.0
sudo mkdir -p /var/cache/qubix-updates
cd /var/cache/qubix-updates
sudo curl -fLO "https://github.com/Qubik65536/qubix-os-cp0/releases/download/v$old/qubix-os_${old}_arm64.deb" &&
echo "7bb05b27902f220c0c00e8ccc1ceb313c60054fd9583ae8d40a4ecf116385465  qubix-os_${old}_arm64.deb" | sha256sum -c &&
sudo apt install --reinstall --allow-downgrades "./qubix-os_${old}_arm64.deb" &&
sudo mv /etc/apt/sources.list.d/qubix-os.sources /etc/apt/sources.list.d/qubix-os.sources.dpkg-removed
```

`sha256sum` has to say `OK`. The last line puts the address of our repository aside, as 0.1.0 has no key for it. The next update brings it back. If it says that there is no such file, all is well too.

### Remove It

To remove Qubix OS, see [Install Qubix OS](1-install.md#remove). `sudo apt purge qubix-os` also deletes `/var/cache/qubix-updates` and the address of the repository. Your files stay both times.

## Planned

**None of this is there yet:**

- **A page for updates of Qubix OS in Settings,** under Device, Updates. It will show the newest version, install it and go back. That page lists the packages of `apt` today. Once the repository is set up, `qubix-os` should be among them, which nobody has tried.
- **An SD card image with Qubix OS on it,** which updates itself as a whole and goes back by itself when a new version doesn't start. A backup from `qubix-backup` will move your files there.

**Back:** [Using Qubix OS](README.md)
