# Store

## Design

| Qubix's catalogue | Updating |
| --- | --- |
| ![Field Notes, Wave Log, Pocket Timer with an update, and Trail Map](../../pictures/store.png) | ![Pocket Timer downloading its update at 40%](../../pictures/store-details.png) |

| The official catalogue | Its categories on G |
| --- | --- |
| ![Four sample apps with their sizes, under the tabs All apps, Installed and Updates](../../pictures/store-official.png) | ![All apps, then the categories with their number of apps](../../pictures/store-official-groups.png) |

The apps in these pictures are invented.

**Built: the first version.** A catalogue lists apps with their version, size, share code
and SHA-256 checksum, and each package is a tar of an app folder. The Store checks the
size and checksum, unpacks beside the apps folder and moves the app in, so a failed or
cancelled install changes nothing. It refuses a package with an unsafe path, a link or no
program that can run. Home shows a new app as soon as the Store quits.
Browse, Installed and Updates are tabs, with the count of updates as a badge on its tab, over
four list rows that show each app's icon and status. Search has a text field with Pinyin
input, as on Home, and finds apps by name or share code. The details show the app's icon,
version, summary, size and share code, and a progress bar while a job runs. `kit.Confirmation`
asks before an app is removed: Remove starts selected, `Z/C` move between Keep and Remove,
and Esc keeps the app.
`QUBIX_STORE` names a local catalogue, such as `apps/store/sample/store`; a web address
can go in `QUBIX_STORE_URL` or a `store-url` line of the settings file. There is no Qubix
server yet. Tested headless and with a local web server.

**What goes on Qubix's own shelf** (Dec 22, 2026): only an app that passes [`./qubix check`](../../make/share.md#check-an-app-before-you-share-it).

| Decision | Why |
| --- | --- |
| A command on the maker's computer, not a form on a web site | Whoever makes the app sees at once what to correct, and nothing is sent anywhere |
| It stops only at what is surely wrong. What may be private is shown, and the maker decides | An address can be an example. A check that is often wrong gets ignored |
| It ends with a package and an index | The same files that the Store reads, so the maker can open them in the Store before anyone else |
| It lists what only a person can judge | Good hints, both themes and safe questions can't be measured |
| Nothing goes to the official Store | The owner decided that. Installing official apps from it stays |

**Decided (Dec 21, 2026): the official catalogue too.** Every app in the
[official CardputerZero catalogue](https://cardputer.cc/#/apps) can be installed from the
Store and opened from Home, and the Qubix catalogue adds Qubix's own apps on top. Apps from
the Qubix catalogue follow this design; the others draw in their own style.

**Decided (Dec 21, 2026): Browse opens on all apps, the newest first, and G chooses a category.**

**Decided (Dec 21, 2026): only the `apt` step runs as root, with `sudo`.** The Store itself
stays the user's. The [password prompt](../system/password.md#the-password-prompt) opens over the details when `sudo`
wants a password, after the download and its checks. Esc drops the download, and nothing has
changed.

**Built (Dec 21, 2026).** The catalogue with its categories, search and details, and installing, updating and
removing with `apt`. All but updating was tried on the device. Tested headless with a stand-in
for `apt` and a local web server, and with the real `apt` in a Debian container. The apps open from
[Home](../system/official-apps.md#official-apps-on-home).

- The title says which catalogue is shown, `store / official` or `store / qubix`, and a
  tap of Tab switches between them. Browse, Installed and Updates show the apps of that
  catalogue, and the Updates tab counts its own updates. The help on Fn+H lists `tab source`.
- The Store opens on the catalogue used last, and on `official` the first time, while
  there is no Qubix server.
- The first tab has the name of the category, and shows each app's icon, name and size. The
  icon is the one of its category. G lists the categories, All apps first and then those with
  the most apps; Enter chooses one, and G or Esc closes the list. Installed and Updates show
  every category.
- Space searches both catalogues, by name or share code, such as `DOOM` or `N42`. Each
  result says which catalogue it is from.
- The details show the version, size and share code, and a text to scroll: the categories, the
  summary, what the app asks for, such as the camera, and the description.
- The list is kept on the device, so it shows at once. When it is more than an hour old, the
  Store downloads it again in the background, from the mirror if need be. If that fails, the
  old list stays and a notice says how old it is.
- An official app is a Debian package of at most 256 MB. The Store checks that there is room for
  it, its size and checksum against the catalogue, and that it is the package the catalogue names.
  Then it installs it with `apt`, which brings the packages it depends on. Updating and removing
  go through `apt` too. What is installed comes from dpkg's own list.
- Esc cancels a download. Once `apt` runs nothing stops it, because half an install breaks the
  system: the details say so, and it goes on while the Store is out of the front or closed.
- On a computer the Store only shows the official catalogue.
- [Home shows](../system/official-apps.md#official-apps-on-home) every installed app that has a desktop entry in the stock
  launcher's applications folder. A new app is there when you
  leave the Store.
- Qubix keeps [its own keys](../system/official-apps.md#official-apps-on-home) while one has the screen.

In both catalogues the Store opens on **Browse**. Press `Z/C` to change tabs,
`F/X` to move through apps and Enter to open details. Four apps fit on
screen. Each row shows whether you can install the app, already have it
or can update it.

| Sketch · Browse | Sketch · Installed |
| --- | --- |
| ![Browse lists four apps. Pocket Timer has an update.](../../pictures/sketch-store-browse.png) | ![Installed lists Wave Log, Pocket Timer and Trail Log.](../../pictures/sketch-store-installed.png) |

**Installed** shows the apps you have. **Updates** lists only apps with
a newer version available. Its tab shows the count even while you browse.
In this example, press `C` twice from Browse and Enter to see the update
for Pocket Timer. After a successful update, refresh all three lists and
the count. Cancelling leaves them unchanged.

| Sketch · Updates | Sketch · Search by share code |
| --- | --- |
| ![Updates shows one available update for Pocket Timer.](../../pictures/sketch-store-updates.png) | ![Searching for the example code N42 finds Field Notes.](../../pictures/sketch-store-find.png) |

Press Space from any tab to search by app name or share code, a short
identifier for an app. Enter opens the selected result. Esc returns
to the previous list. The apps and codes shown here are examples.
