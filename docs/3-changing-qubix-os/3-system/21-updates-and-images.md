# Updates and Images

This page says how a newer Qubix OS gets onto a device: as a Debian package today, and as a whole SD card image later. Source: [packaging](../../../packaging),
[scripts](../../../scripts) and [the workflows](../../../.github/workflows).

| Track | What It Updates | State |
| --- | --- | --- |
| **1. The Package** | It updates Qubix OS on the stock system, beside the stock launcher. | It is built, and comes with 0.1.1. |
| **2. The Image** | It updates a whole system with Qubix OS on an SD card. | It is planned. Nothing of it runs yet. |

The work comes in three waves:

| Wave | What It Brings | State |
| --- | --- | --- |
| **1** | The APT repository, `qubix-update`, `qubix-backup`, and the test of the upgrade | They are built, and partly tried on a device. |
| **2** | A page for updates of Qubix OS in Settings | It is planned. |
| **3** | The SD card image | It is planned, and needs [checks on the hardware](#hardware-verification-required) first. |

[Update, Back Up and Recover](../../1-using-qubix-os/8-update-back-up-and-recover.md) is the guide for users, and the [Release Checklist](../9-release-checklist.md) is for whoever publishes.

## Decisions

| Choice | Why |
| --- | --- |
| The version is in one file, [VERSION](../../../VERSION). | Settings, the package, the tag and the guides could differ before. Zig reads versions only from its manifests, so [version.py](../../../scripts/version.py) writes the copies, and the build stops when one differs. |
| Cloudflare serves the small signed files, and GitHub the packages. | The files of a release are there already, and Cloudflare takes at most 25 MiB for one file. An image will be larger than that. |
| A rule in `_redirects` for each package answers with 302 and its exact address. | `apt` follows it from HTTPS to HTTPS. A pattern could lead to a file that doesn't exist. |
| No branch of the repository has built files. | They would grow with every release. The site is made anew from the releases each time. |
| Three domains lead to one Worker. | A blocked or expired domain doesn't cut devices off. They are no protection against a failure of Cloudflare, so `qubix-update` asks GitHub at the end. |
| Every published version stays in the repository. | One can go back with `apt install qubix-os=<version>`. |
| A trial version (*prerelease*) stays out. | The channel `stable` goes to every device. |
| Downloads are in `/var/cache/qubix-updates`, never in `/tmp`. | `/tmp` is a `tmpfs` of 177 MiB in the memory of the device. |
| 256 MiB stay free, beside the downloads and what the new version and the packages that it needs take when they are unpacked. | Unpacking needs the old and the new version side by side, and a full card breaks more than the update. |
| The file of the repository is a *conffile*, a settings file that dpkg looks after. | An update keeps what an administrator changed. |
| Removing the package puts that file aside. | The key goes with the package. Without it every `apt update` would fail. |
| The whole update runs in a service of its own, and its result stays in a file. | Typed in Qubix's own Terminal, it would end with Terminal, halfway through a download or before it has tidied up. |
| Only a version that dpkg has configured, and whose files are right, becomes the one to go back to. | A second try with a broken version would otherwise replace the package that works. |
| Our key signs the manifest too. | A mirror hands out both the checksum and the package, so its word alone proves nothing. |
| `--install` never installs an older version. | An old manifest of ours is signed too. Going back needs `--rollback` or `--file`. Only for these `apt` gets `--allow-downgrades`, and for all others `dpkg` gets `--refuse-downgrade`. |
| `apt` installs only what else a package needs, and `dpkg` the package itself. | `apt` takes two builds with the same version and size for the same package. It would install the one from the repository, and not the file that was checked. |
| What is written reaches the card before anything depends on it. | After a power cut a file could otherwise have its new name, but not its contents. When the card doesn't confirm it before `dpkg` unpacks the package, Qubix OS isn't changed. Only the last list, `kept`, is written after that. If that one fails, the new version stays installed, no package is deleted, and the next run [settles](#after-a-run-that-was-cut-off) what they are for. |
| Each run has a folder of its own for its log and its answer. | Another installation can begin as soon as the first one ends, and would otherwise replace the answer before somebody has read it. |
| `--file` needs a file with the checksum. | A copy that was cut off shouldn't get as far as `apt`. |
| Without the secrets the deployment fails here, and is skipped only in a fork. | A release that no device hears of has to be seen. |
| `qubix-backup` refuses to restore while Qubix OS runs. | Open apps save when they close, over the restored files. |
| A backup leaves out the [airtime](../../2-making-apps/06-qubix-command.md#where-files-go) of Messages. | An old one would let Messages send more than the rules of the region allow. |

## Track 1: The Package

```text
 tag v…  ──► release.yml ──► GitHub release: package, .sha256, release-manifest.json
                 │                      ▲
                 ▼                      │ 302
            apt-repo.yml ──► Cloudflare Worker: key, signed index, manifest, redirects
                                        ▲
                     apt ───────────────┤
                     qubix-update ──────┘   (and GitHub, when no mirror answers)
```

### The Site

[build-apt-site.py](../../../scripts/build-apt-site.py) reads every published release `v*` with a package, and writes `packaging/apt/dist`. [wrangler.jsonc](../../../packaging/apt/wrangler.jsonc) says how the Worker serves it:

| Path | What It Is |
| --- | --- |
| `/key.gpg` | It is the public key, the same as in the package. |
| `/qubix-os.sources` | It is the file for `/etc/apt/sources.list.d`, the same as in the package. |
| `/manifest/latest.json`, `latest.json.asc` | They are the [manifest](#the-manifest) of the newest release, and its signature. |
| `/apt/dists/stable/…` | It has the index of `apt`: `InRelease`, `Release`, `Release.gpg`, `Packages` and `Packages.gz`. They may stay in a cache for a minute. |
| `/apt/pool/main/q/qubix-os/…` | It leads to the package on GitHub. |

The site is signed with a key that is a secret of the repository. The script then checks the signature with the public key of the package, so a wrong key stops the release and not the devices.
After the deployment [check-apt-site.py](../../../scripts/check-apt-site.py) compares all three domains with what was built, and follows the redirect to the end. When an answer is wrong or breaks off, it asks again. A fork without the secrets skips all of this with a notice. In this repository a missing secret is an error.

The site takes `release-manifest.json` from the newest release as it is. If that is missing, or if its `min_upgrade_from` is no version up to its own, the deployment fails. Only for 0.1.0, which has none, the script writes it itself.

GitHub starts no workflow for a release that another workflow has published. So `release.yml` calls `apt-repo.yml` itself.

### The Manifest

[generate-release-manifest.py](../../../scripts/generate-release-manifest.py) writes `release-manifest.json`. The same package always gives the same text.

| Field | What It Says |
| --- | --- |
| `schema_version` | It is the version of this format, 1. |
| `version`, `channel` | They are such as `0.1.0` and `stable`. |
| `min_upgrade_from` | It is the oldest version that can go straight to this one. |
| `target_board` | It is `m5stack-cardputerzero`. |
| `mirrors` | They are the addresses of the mirrors, the primary one first. |
| `artifacts` | Each has a `kind`, the `path` on every mirror, the `url` on GitHub, the `size` in bytes, the `installed_size` in bytes when it is unpacked, and the `sha256`. A package also has `package` and `architecture`. |

Both tracks share this file. An image will be another artifact with the kind `image` and a path such as `images/v<version>/…`.

**Rules for the format.** They hold for the manifest, for the output of `--json` and for backups:

- A new field or a new `kind` doesn't change `schema_version`. Readers skip what they don't know.
- Removing a field or giving it another meaning raises it. A reader that gets a higher number stops, says that it is too old, and changes nothing.
- A new version still reads the backups of every older one.

**What protects a download.** Both ways begin with the key in the package:

- `apt` checks the signature of the index, which has the checksum of the package.
- `qubix-update` checks the signature of the manifest with `gpgv`, and then the checksum of the package, wherever that comes from. An answer without our signature counts as none, and the next mirror is asked.
- When no mirror answers, `qubix-update` reads `release-manifest.json` from the release on GitHub, over HTTPS and without a signature. The releases and the secret with the key are there, so a signature would add nothing. The rules of the manifest, such as `min_upgrade_from`, hold there too. Only 0.1.0 has no manifest. For it the checksum of GitHub counts.

Whoever controls a mirror could still show an old manifest of ours, and so hide a new version. It can't make a device install anything else.

### qubix-update

[qubix-update](../../../packaging/qubix-update) keeps packages in `/var/cache/qubix-updates/packages`. Each has its checksum as its name. The file `kept` beside that folder says what they are for:

| Line | What It Names |
| --- | --- |
| `current` | It is the package that was installed last and works. |
| `previous` | It is the one that worked before. |
| `working` | It is the installed one from before `pending`, when `apt` had put it over `current`. The line is only there until an update has ended well. |
| `pending` | It is the one that is being installed, for an update and for a rollback. |
| `mark` | It says which list of files dpkg had for the package before that began. When the same package is tried again, the first `mark` stays. |

1. It takes a lock, which stays until `apt` has ended, and [settles](#after-a-run-that-was-cut-off) what a run left behind that was cut off. An unfinished download goes first, as it may have filled the card.
2. It asks for the newest version, looks again at what is installed, and checks that there is room for everything.
3. If Qubix OS was installed in another way, it fetches the package of the installed version from GitHub as `current`, so that `--rollback` has something to go back to. Somebody may have built the installed one with the number of a release. Then the two differ, and the one from GitHub isn't kept, as it never ran on this device. If `kept` already has a `current`, the package waits as `working`, so that `previous` isn't lost when the update fails.
4. It downloads the new package, and looks at the free space and at the installed version again. If another program has installed one meanwhile, also another build with the same version, it stops with `changed`. Otherwise it compares the stored package with its checksum once more, and writes it down as `pending`.
   Then `apt` says what else the package needs and installs that, if there is room for all of it. When that fails, also only in a program that `apt` starts afterwards, nothing more is installed. **`dpkg` unpacks exactly the stored file,** while `qubix-update` holds the lock that `apt` and `dpkg` share. It waits two minutes for that lock, and then looks at the free space once more.
5. **Only when dpkg has configured exactly this package and finds its files right,** that one becomes `current`, and the one before becomes `previous`. After a failure both stay as they were, and `--rollback` installs `working` if there is one. When the package is `current` already, both stay too. At the end every package is deleted that `kept` doesn't name, also after a failure.

**The line `working` protects only updates that `qubix-update` from 0.1.2 on does itself.** An update from 0.1.1 to 0.1.2 runs with the tool of 0.1.1, which can't be repaired any more. When `apt` had put the release over a build of your own, that tool does this:

| What Happens | `current` | `previous` |
| --- | --- | --- |
| It gets the released 0.1.1, and the update works. | The New Version | The Released 0.1.1 |
| It can't get the released 0.1.1, and the update works. | The New Version | Your Own Build |
| It gets the released 0.1.1, but not the new version. | The Released 0.1.1 | Your Own Build |

In the third case the package that was `previous`, such as 0.1.0, is deleted although nothing was installed. `--rollback` then goes from one 0.1.1 to the other. These cases were tried in a container with the published 0.1.1 (Dec 30, 2026).
[What Rollback Installs](../../1-using-qubix-os/8-update-back-up-and-recover.md#what-rollback-installs) tells users how to see which package they have.

**`--rollback` installs `current`** when anything else is installed than that, when only half of it is, or when its files are damaged. An intact `working` comes before it, see [below](#after-a-run-that-was-cut-off). Otherwise it installs `previous`, and then the two change places. So a second `--rollback` goes forward again only when `kept` names both versions. After an update with `apt` it doesn't have the new one: the first `--rollback` installs `current`, and the second one the older `previous`. When `current` is missing and `previous` is what is installed, there is nothing to go back to.
There is one exception. `apt` may put another build with the same number in the place of `current`, such as the release over a build of your own. When that one is whole, `--rollback` installs `previous`, if that is intact and has another number. "Back to 0.1.2" would be no way back from 0.1.2. The build that `apt` installed isn't kept. So going forward again after that brings your own build back, and the release comes with `--file` or `sudo apt install --reinstall qubix-os`.

#### After a Run That Was Cut Off

The power may go at any moment. `kept` is always replaced whole, so it never says half of something. If it is damaged all the same, the tool stops with `damaged_record` and leaves every package. That is so when it is empty, has a line that the tool doesn't write, has one twice, or has a `pending` without its `mark`. When it has a `pending` package, one function decides from what is installed:

| What Is There | What Happens |
| --- | --- |
| dpkg still has the list of files from `mark`. | It never got to the pending package, which is dropped. |
| The pending package is installed, and its files are right. | It becomes `current`, as if the run had ended. |
| Another package is installed, and its files are right. | `apt` or `dpkg` has installed it since, so nothing is left of the pending one that dpkg could finish. It is dropped. |
| Anything else is there, such as half of it. | Nobody knows whether it works. It stays `pending` until another one is installed. `--rollback` installs `working` if its package is intact, and else `current`. The two can be different builds of the same version. |

- **`--check` uses the same function,** and only doesn't write the result down. So `rollback_version` is always what `--rollback` then installs. It looks after the servers have answered, and again when `apt` has changed something meanwhile.
- **`dpkg` needs its own lists.** Without its list of files or of checksums, `dpkg --verify` compares nothing and finds no fault. So a version whose lists are missing or empty counts as damaged.
- **Two builds can have the same version.** So a package counts as installed only when its list `md5sums` and its scripts are those that dpkg has. If two builds differ in none of these, `mark` still says whether dpkg unpacked the second one.
- **A file that can't be read** counts as damaged for root. `--check` without `sudo` passes over it, as a user may not read every file.
- **Only its own files are deleted:** These are the folders `staging.…` and `run.…` that only root may open, `kept.new`, `last-result.json.new`, and what is in `packages`. Anything else in the folder stays, such as a package that you put there for `--file`.
- **It takes a moment:** `--check` lets dpkg read all files of the package. On the device the whole command took 4 to 5 seconds, with the questions over the network (Dec 30, 2026).

**A version that is only half installed, or has damaged files,** is repaired by `--install` with the same version or a newer one. When the servers only have an older one, it stops with `incomplete`. `--check` says so too, and changes nothing.

All of this runs in the service `qubix-update-apply`, which the command starts and waits for. Each run has its own folder `run.…` with its log and its answer, and the command that waits prints that answer. Whoever has the lock also gives them their lasting names, `last-install.log` and `last-result.json`. `--last-result` prints the last answer, also for a program that was closed meanwhile.
The command says that Terminal may be closed only when the service has begun. A folder `run.…` that nobody deleted goes after a day.
An update never waits for the user: `dpkg` keeps changed settings files.

With `--json` the answer is one object on the standard output, and notes for people go to the error output. **This is the interface for Wave 2.** Settings will call it as `DebAptBackend`, and the image will get a backend with the same answers.

| Field | What It Says |
| --- | --- |
| `schema_version`, `backend` | They are 1 and `DebAptBackend`. |
| `action`, `ok` | They are `check`, `install`, `file`, `rollback` or `restore-launcher`, and whether it worked. `--last-result` answers with those of the last installation. |
| `installed_version`, `latest_version`, `rollback_version` | Each is a version, or `null`. |
| `installation_complete` | It is `false` when the installed version is only half installed or has damaged files, and `null` when there is none. |
| `update_available` | It is only set by `check`. |
| `source` | It is the server that answered. |
| `artifact` | It has the `url`, `size` and `sha256` of the newest package, or it is `null`. |
| `changed`, `restart_required` | They say whether dpkg has something else than before, also after a failure, and whether the old programs still run. |
| `message` | It is a sentence for the user. |
| `error` | It is `null`, or has a `code` and the `message`. |

| Code | When |
| --- | --- |
| `usage` | The arguments are wrong. The status is 2, and for every other error 1. |
| `not_root`, `no_session` | It has to run as root, or as the user whose screen is meant. |
| `busy`, `low_space` | Another one is working, `apt` changes things again and again while it looks, or less than 256 MiB would stay free. Qubix OS hasn't changed, but `apt` may have installed what the new version needs. |
| `not_saved` | The card didn't confirm what was written. Nothing has changed. |
| `damaged_record` | The file `kept` is damaged. Nothing has changed, and all packages stay. |
| `network`, `download`, `no_checksum`, `bad_package` | Nobody answered, the checksum was wrong or missing, or it is no package for this device or doesn't say how much space it takes. Nothing has changed. |
| `newer_format`, `too_old` | The manifest needs a newer tool, or the installed version is older than `min_upgrade_from`. `--check` says both too. |
| `incomplete` | The installed version is only half installed or damaged, and the servers only have an older one. Nothing has changed. |
| `changed` | Another program installed another version or build during the download. This one changed nothing. |
| `apt_failed` | The installation failed. `last-install.log` says why. If the message says that the installed version `is still there`, that one works, and one solves the problem and tries again. Otherwise `--rollback` helps. If the version that is there now has no `qubix-update`, the message has the command for `apt`. |
| `no_rollback`, `launcher_failed` | There is no whole package to go back to, or the screen couldn't be given back. |
| `no_result` | Only `--last-result` says this: nothing was installed yet, or the last time was cut off. |
| `internal` | Something happened that nobody expected. |

### qubix-backup

[qubix-backup](../../../packaging/qubix-backup) writes a `.tar.gz` file with the files under `files/`, and `backup-manifest.json` as the last entry. It has `schema_version`, `qubix_version`, `created_at`, `includes_media`, `skipped`, and in `entries` the `path`, `size` and `sha256` of each file.

`entries` has the files in the order of the archive, so a reader can compare them without keeping a list of its own. A backup has at most 20,000 files and folders, and its manifest 8 MiB. What is skipped counts for both. With almost that many files the program took up to 53 MiB of memory for a backup and 74 MiB to restore it
(on macOS, Dec 28, 2026), and the device has about 140 MiB free.

**What a compiler made stays out:** the folder `target` beside a `Cargo.toml` in `~/rust`, `_build` beside a `dune-project` or `dune-workspace` in `~/ocaml`, and `__pycache__` in `~/python`. Anywhere else these names are the user's own.

**With `--json`** every answer has the same fields, also for wrong arguments. Then the code is `usage`, and the status 2.

**A backup can't be in a folder that it saves,** such as `~/python`. It would have half of itself in it, and restoring would replace it with that.

The paths name no home folder. They begin with `config/`, `data/`, `state/` or `home/`, and each installation puts them where [paths.zig](../../../kit/paths.zig) looks. Installed apps are under `data/apps/`, and `QUBIX_APPS` moves them, as in the kit. So the same file moves a user from the package to the image.

`--restore` reads the whole archive before it changes anything. It refuses links, unknown places and paths that lead elsewhere, and also a link in the home folder where a file belongs. A folder such as `Music` may be a link.
It looks twice whether Qubix OS runs, before it reads and right before it replaces files. When `pgrep` can't tell, it stops. When a file can't be written halfway through, or the connection breaks, all others go back.

- **The Same File Twice:** The archive is read once to check it and once to unpack it, and stays open in between. If somebody writes into it meanwhile, the two readings differ, and it stops with `changed` before it replaces anything.
- **The Whole File:** It also reads the end of the `gzip` file, which has a checksum and the length of everything. So one missing byte is found.
- **Signals:** Ctrl+C, a closed terminal and `kill` only leave a note. The program looks at it between two files, so a file and the note about where it went always belong together. Nothing stops it while files go back.
- **When Files Can't Go Back:** The error is `not_undone`, and the folder `qubix-replaced-…` stays with the files from before. Its name is in `replaced_folder`.
- **Free Space:** It counts whole blocks and new folders, on each file system that gets files. What it replaces on a USB stick also needs room in the home folder. 256 MiB stay free on each. It looks again when everything is unpacked, before it replaces anything.
  A backup asks for room for all files, as if none could be made smaller, and for 4 MiB more. If the files grow by more than that while it writes, it stops with `changed`. Before the backup gets its name, 256 MiB still have to be free.
- **The Name of a Backup:** It is written as `.qubix-backup-…` and read once more. Then `renameat2` gives it its name, with `RENAME_NOREPLACE`. So there is never half a backup under that name, and no file of another program is replaced or deleted. When the card can't confirm the new name, the error is `unconfirmed`: the backup is there, but may not survive a power cut. Where the file system doesn't know that, a hard link does the same. After a power cut the hidden file stays.
- **Rights:** A file with the right contents is still replaced when its owner may do less than in the backup, such as start an app, or when others may read or change more.

### The Scripts of the Package

No script starts or stops a launcher for an update, so there are never two owners of the display. In home folders they change only [the choice of the launcher](20-launcher-and-package.md#the-two-files): removing the package deletes `launcher` and `launcher-reason` in `~/.config/qubix`, and installing it again brings the choice back, but not the reason.

| When | What Happens |
| --- | --- |
| Installing | `preinst` brings back the file of the repository that a removal has put aside. `postinst` makes `/var/cache/qubix-updates`, and Qubix OS the default again for whoever had chosen it before a removal. |
| Updating | The same, and nothing else changes. Qubix OS goes on with the old programs. |
| Going Back to 0.1.0 | `postrm` puts the file of the repository aside, as that version has no key for it. It does so before anything can fail, as nobody is left to do it later. |
| Unpacking Fails | dpkg brings the old files back, and the version from before is still there. `postrm` puts the file of the repository aside only if the key is missing. |
| Configuring Fails | **The new files stay, and the package is half configured.** dpkg doesn't go back by itself. `sudo dpkg --configure -a` tries it again, `sudo qubix-update --install` does with a newer version too, and `sudo qubix-update --rollback` installs the version from before. |
| Removing | `prerm` notes who had chosen Qubix OS for the next start, and stops it. `postrm` starts the stock launcher for the user who had the display. `postrm` puts the file of the repository aside. The packages for a rollback stay. |
| Removing Stops Halfway | `postinst` brings the choice and the screen back, see [When a Removal Stops](20-launcher-and-package.md#when-a-removal-stops). |
| Purging | `postrm` also deletes that file and `/var/cache/qubix-updates`. |

[Launcher and Package](20-launcher-and-package.md#the-parts-of-the-package) has the other parts.

## Track 2: The Image

**This is a plan.** The [folder image](../../../image/README.md) has only its outline. The facts about this board are in [The Hardware](../5-hardware.md#checked-on-a-device).

The Compute Module 0 has no bootloader in an EEPROM, as newer boards do. Its chip reads `bootcode.bin` from the first FAT partition of the card, and then come `start.elf`, `config.txt`, `cmdline.txt`, the kernel and the `initramfs`.
An image has to update all of this without ever leaving the card unable to start. So it has two **slots**, A and B, each with a boot partition and a system. One runs, the other gets the update, and a data partition keeps the user's files.

| | `autoboot.txt` and `tryboot` | U-Boot with RAUC or Rugix |
| --- | --- | --- |
| **What It Is** | The firmware itself chooses the boot partition. `reboot "0 tryboot"` tries the other slot once. | A second bootloader comes after the firmware, counts the tries and chooses the slot. |
| **Who Decides That a Start Was Good** | A service of ours writes `autoboot.txt` after a good start. | The update tool marks the slot as good, and U-Boot counts down otherwise. |
| **When the New System Hangs** | The next reset starts the old slot again. Something has to cause it, such as the watchdog. | The same is true, and U-Boot can also give up after some tries. |
| **What Is Added to the Start** | Nothing. | U-Boot has to know this board, its device tree and its display. |
| **The Firmware Files** | Those in the slot are updated with it. `bootcode.bin` and `autoboot.txt` in the first partition are shared. | All firmware files are shared by both slots, so updating them is a risk of its own. |
| **Signed Updates** | We need a tool for them. Rugix also knows `tryboot`. | RAUC and Rugix bring them. |
| **What Speaks against It** | [Raspberry Pi documents it](https://www.raspberrypi.com/documentation/computers/config_txt.html#autoboot-txt), but nobody has tried it on this module. | There is more to build and more that can fail before Linux. |

**We try `tryboot` first,** as it adds nothing to the start. U-Boot is the way if a [check](#hardware-verification-required) fails. The choice is open until then.

### Hardware Verification Required

Nobody has checked these on a CM0. [cm0-boot-probe.sh](../../../scripts/cm0-boot-probe.sh) reads what can be read without a change. The rest needs a **spare card**, and [the bench checklist](../../../image/README.md#the-bench-checklist) has the steps.

| Question | Why It Matters |
| --- | --- |
| What do `config.txt` and `cmdline.txt` of the stock image say? | The image needs the same display, keyboard and sound. |
| Does the firmware read `autoboot.txt` and `tryboot_a_b`? | The first way depends on it. |
| Does the flag of `tryboot` survive a restart, and is it gone after the next one? | Otherwise a bad slot would be tried for ever, or never. |
| Is a watchdog there, and does it reset the board? | A system that hangs has to come back by itself. |
| What does the device do when the power goes during each step? | Its power switch cuts the power hard. |
| Does the chip start from a card with GPT, or only with MBR? | MBR has four primary partitions, and two slots need more. |
| How long does the start take with each way? | The display stays dark until the driver runs. |

## Tested

- **In a Scratch Folder:** [test_updates.py](../../../scripts/test_updates.py) runs both tools, the scripts of the package, the manifest and the site with stand-ins for the system. It covers mirrors that are gone or forge an answer, with real signatures by keys of its own, wrong checksums, a full card, a version that can't be configured, the power going before, during and after `apt` and between any two steps of an update and a rollback, a build of our own with the number of a release, a file that can't be read, `qubix-update` stopped while `apt` goes on and another one starts, two builds with the same version that differ in their files, in a script or in nothing that shows, a card that confirms nothing, a damaged file `kept`, lists of `dpkg` that are gone, a package that changes after it was checked, `apt` at work during `--check`, a signal after each file of a restore, a backup that changes while it is read, files that grow while they are saved, another program that takes the name of a backup, the power going before it has one, two file systems, Terminal closed during a download and during the installation, backups with many files, and damaged and crafted ones. It ran on macOS and in a container of Debian 13 (Dec 30, 2026).
- **Against GitHub:** The site was built from the real release 0.1.0, without a deployment (Dec 28, 2026).
- **In Automatic Builds:** The [build workflow](../../../.github/workflows/build.yml) upgrades the released 0.1.0 to the new package in a container of Debian 13 on arm64, with [test-upgrade.sh](../../../scripts/test-upgrade.sh). It compares each file of the user before and after, goes back to the released package and forward again, and recovers from a version that can't be configured. While the new package still had the number 0.1.0, the test packed the same files with a higher one. That passed on Dec 29, 2026. Since Dec 30, 2026 it also installs a build while a repository offers another one with the same version and size, and goes back to a 0.1.0 that can't be configured. That passed in such a container on a computer, and not yet in an automatic build.
- **On the Device:** A test package of 0.1.1 was installed over 0.1.0 with `qubix-update`, went back and forward again, and was removed and installed anew (Dec 29, 2026). The update from the published 0.1.2 to 0.1.3 worked, with `qubix-update --install` and in Settings, without going back afterwards (Dec 30, 2026). [Test 22](../6-hardware-tests.md#22-updates-and-backups) has the steps, and most still have no written result. A container has no systemd, so only the device shows whether the installation goes on when Terminal is closed, and whether the launcher comes back.

**Next:** [The Design of the Apps](../4-apps/README.md) · **Back:** [Changing Qubix OS](../README.md)
