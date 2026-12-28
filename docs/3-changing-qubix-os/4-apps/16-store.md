# Store

Store installs, updates and removes apps from two catalogues. [Source](../../../apps/store) · [How to Use It](../../1-using-qubix-os/6-apps/07-store.md)

| Qubix's Catalogue | Updating | The Official Catalogue | Its Categories on G |
| --- | --- | --- | --- |
| ![The catalogue lists Field Notes, Wave Log, Pocket Timer with an update, and Trail Map.](../../pictures/store.png) | ![Pocket Timer is downloading its update, at 40%.](../../pictures/store-details.png) | ![Four sample apps are listed with their sizes, under the tabs All Apps, Installed and Updates.](../../pictures/store-official.png) | ![All Apps comes first, then the categories with their number of apps.](../../pictures/store-official-groups.png) |

The apps in these pictures are invented.

## What It Does Now

|  | Official Catalogue | Qubix's Catalogue |
| --- | --- | --- |
| What Is in It | It has every app of the [official catalogue](https://cardputer.cc/#/apps) of the CardputerZero. | It has Qubix's own apps. **There is no server yet**, so it is only a folder or an address that you name. |
| What an App Is | It is a Debian package of up to 256 MB. | It is an app folder in a tar file of up to 16 MB. |
| How It Is Installed | `apt` installs it as root, and also brings the packages it needs. | It goes into the apps folder of the user, without root. |
| Where Home Finds It | It is in the folder of the stock launcher's applications. | It is in `~/.local/share/qubix/apps`. |

- **Browse** opens on all official apps, the newest first. **G** chooses a category. The Updates tab counts the updates of the catalogue that is shown.
- **Search** looks in both catalogues, by name or by share code, such as `N42`. Each result says where it is from.
- **The list of the official catalogue** stays on the device, so it shows at once. When it is more than an hour old, the Store downloads it again
  in the background, from a second address if need be. If that fails, the old list stays and a notice says how old it is.
- **Before it asks for the password,** the Store looks for free space, downloads the package, and checks its size, its checksum, and that it is
  the package that the catalogue names.
- **What is installed** is read again each time the Store comes to the front, however new the catalogue is. A list that can't be read says so and isn't empty.
- **A damaged app** in the apps folder has the mark `Damaged`. It isn't [complete](../3-system/15-how-apps-run.md#where-installed-apps-are), so Home leaves it out. Enter installs it again if the catalogue has it, and D removes it.
- **An app with a name of Qubix OS,** such as `snake`, has the mark `Name Taken` and can't be installed or updated. Its page says why. A copy from before stays listed, and D removes it. Official apps
  and titles aren't concerned.
- **When Home is full,** with 96 apps from the apps folder, no new app is installed and no damaged one is repaired. Updating and removing still work. The list itself has room for 192.
- A package of Qubix's catalogue with an unsafe path, a link, no program that can run, or an `app.conf` of more than 2,048 bytes is refused.
- On a computer, and in the emulator also on Linux, the Store only shows the official catalogue. It starts neither `sudo` nor `apt`.
- **Another catalogue** than the built-in ones has its address in the title and on the page of each app. A result of the search says `Custom` in place of `Official`.

## Decisions

| Choice | Why |
| --- | --- |
| It has the apps of the official catalogue too (Dec 21, 2026). | All of them can be installed here and opened from Home. They draw in their own style. |
| It opens on the catalogue that was used last, and on the official one the first time. | There is no Qubix server yet. |
| Only `apt` runs as root, with `sudo` (Dec 21, 2026). | The Store itself stays the user's. |
| The [password prompt](../3-system/08-password-prompt.md) opens after the download and its checks. | Esc then drops the download, and nothing has changed. |
| Esc cancels a download, but nothing stops `apt`. It goes on when the Store closes. | Half an install breaks the system. |
| An app from Qubix's catalogue is unpacked beside the apps folder and then moved in. | An install that fails or is cancelled changes nothing. |
| `sudo` and `apt` start only on the device, and the place that starts them checks it again. [`QUBIX_HARDWARE=real`](README.md#samples-for-hardware-that-isnt-there) allows them in the emulator. | Someone who tries the Store on their own computer must not change it. |
| A catalogue and its packages need `https`. Only an address of the computer itself may have `http`. Each redirect is checked too. | The checksum comes from the catalogue. Whoever can change one on the way can change both. |
| The Store shows the address of any catalogue that was named by a setting. | A setting can come from anywhere, and the word official is a promise. |
| The guide says that the checksum only shows a damaged file. | Nobody signs the apps, and the user should know whom they trust. |
| A folder that isn't the app of its name is never moved or deleted. The Store says so before the download. Deleting follows no links. | It is somebody's own work, and there is no way back. |
| Installing, updating and removing touch only what the page or the question showed. If it was installed anew, or a free place isn't free any more, nothing happens and the page shows what is there now. | You agreed to what you saw. |
| Installing and updating never remove another package. `apt` stops instead. | Nobody asked you about that package. |
| The question about an official app names its package, the other apps in it, and the packages that go with it. When that differs at the moment of removing, it asks again. | You should know all that you lose. |
| A damaged app never replaces an old version that waits. That one goes only once a complete app is in place, and comes back when the damaged one is removed. | It may be the last version that works. |
| After an interruption, an old version goes back only to the apps folder that it came from. One of unknown origin stays. | A copy too many does no harm, but a wrong or lost app does. |
| An app that Home wouldn't show isn't installed (Dec 28, 2026): one with a name of Qubix OS, or the 97th. This is checked before the download and again before the move. | The Store said that it was installed, and then it was nowhere to be found. |
| `Name Taken` is shown in place of `Install` or `Update`. | You see it before you try, and Updates doesn't count what can't be updated. |
| Only one Store at a time changes the apps folder. | Otherwise one would clear away the download of the other. |
| **Remove** is selected in the question before an app is removed. | Esc keeps the app. |

**What goes into Qubix's own catalogue** (Dec 22, 2026) is only an app that passes [`./qubix check`](../../2-making-apps/05-share-an-app.md).

| Choice | Why |
| --- | --- |
| The check is a command on the maker's computer, not a form on a web site. | You see at once what to correct, and nothing is sent anywhere. |
| It stops only at what is surely wrong. What may be private is shown, and you decide. | An address can be an example. A check that is often wrong gets ignored. |
| It ends with a package and an index. | The Store reads the same files, so you can open them there before anyone else. |
| It lists what only a person can judge. | Good hints, both themes and safe questions can't be measured. |

## How It Works

The [README of the app](../../../apps/store/README.md) says how it works: the two catalogues, the checks of a download, `apt`, and the variables that name another catalogue.

## Tested

- It was tested **headless**, without a screen, with folders that aren't apps and with links in the apps folder, with a stand-in for `apt` and a local web server, and with the real `apt` in a container with Debian.
- **On the device, on Dec 22, 2026,** these were tested: the password prompt, Esc, a wrong password, installing and removing.
- Updating an official app **hasn't been tried there**. Nor has a package whose removal takes others along, which was tested with stand-ins for `apt` and `dpkg` only.

## Ideas

A server for Qubix's own catalogue isn't there yet.

**Next:** [Calculator](17-calculator.md) · **Back:** [The Design of the Apps](README.md)
