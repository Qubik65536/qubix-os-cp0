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
- A package of Qubix's catalogue with an unsafe path, a link, or no program that can run is refused.
- On a computer the Store only shows the official catalogue and installs nothing from it.

## Decisions

| Choice | Why |
| --- | --- |
| It has the apps of the official catalogue too (Dec 21, 2026). | All of them can be installed here and opened from Home. They draw in their own style. |
| It opens on the catalogue that was used last, and on the official one the first time. | There is no Qubix server yet. |
| Only `apt` runs as root, with `sudo` (Dec 21, 2026). | The Store itself stays the user's. |
| The [password prompt](../3-system/08-password-prompt.md) opens after the download and its checks. | Esc then drops the download, and nothing has changed. |
| Esc cancels a download, but nothing stops `apt`. It goes on when the Store closes. | Half an install breaks the system. |
| An app from Qubix's catalogue is unpacked beside the apps folder and then moved in. | An install that fails or is cancelled changes nothing. |
| **Remove** is selected in the question before an app is removed. | Esc keeps the app. |

**What goes into Qubix's own catalogue** (Dec 22, 2026) is only an app that passes [`./qubix check`](../../2-making-apps/05-share-an-app.md).

| Choice | Why |
| --- | --- |
| The check is a command on the maker's computer, not a form on a web site. | You see at once what to correct, and nothing is sent anywhere. |
| It stops only at what is surely wrong. What may be private is shown, and you decide. | An address can be an example. A check that is often wrong gets ignored. |
| It ends with a package and an index. | The Store reads the same files, so you can open them there before anyone else. |
| It lists what only a person can judge. | Good hints, both themes and safe questions can't be measured. |

## How It Works

| File | What It Does |
| --- | --- |
| [store.zig](../../../apps/store/src/store.zig), [official_screen.zig](../../../apps/store/src/official_screen.zig) | They draw the screens of the two catalogues. |
| [catalogue.zig](../../../apps/store/src/catalogue.zig), [official.zig](../../../apps/store/src/official.zig) | They read the two lists. The first lines of `catalogue.zig` describe Qubix's format. |
| [source.zig](../../../apps/store/src/source.zig), [shelf.zig](../../../apps/store/src/shelf.zig) | They say where the lists come from, and keep the official one. |
| [job.zig](../../../apps/store/src/job.zig), [package.zig](../../../apps/store/src/package.zig), [installed.zig](../../../apps/store/src/installed.zig) | They install an app of Qubix's catalogue. |
| [apt.zig](../../../apps/store/src/apt.zig) | It installs an official app. |

`QUBIX_STORE=apps/store/sample/store` shows a sample catalogue. `QUBIX_STORE_URL`, or a line `store-url` in `settings.conf`, names one on a web server.

## Tested

- It was tested **headless**, without a screen, with a stand-in for `apt` and a local web server, and with the real `apt` in a container with Debian.
- **On the device, on Dec 22, 2026,** these were tested: the password prompt, Esc, a wrong password, installing and removing.
- Updating an official app **hasn't been tried there**.

## Ideas

A server for Qubix's own catalogue isn't there yet.

**Next:** [Calculator](17-calculator.md) · **Back:** [The Design of the Apps](README.md)
