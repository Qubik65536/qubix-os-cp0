# Official apps

## Remove

**Built on Dec 22, 2026; tested headless with stand-ins for dpkg, apt and sudo, and its copies in a
Debian container.** On the device (Dec 22, 2026) an app of the Store was installed, opened and removed, and a package
that the Store doesn't have was removed with a copy, brought back whole, and removed again. No other package
changed. Remove is in both menus, on Home and in All apps. It asks first, with Keep selected.

| The question | The work | The end of All apps |
| --- | --- | --- |
| ![Remove Dice Cup? It goes from the stock launcher too. All apps keeps a copy. Keep and Remove](../../pictures/remove-question.png) | ![A bar at 45% with Making a copy](../../pictures/remove-copying.png) | ![The last app, Tide Table, is muted and has the mark removed](../../pictures/all-apps-removed.png) |

| App | What Remove does |
| --- | --- |
| Built-in | not offered: Hide takes it off Home |
| Installed from the Store's own shelf | deletes its folder, without a password |
| Official, there before Qubix | keeps a copy, then removes its package with apt |
| Official, installed later, and in the Store | removes its package with apt; the Store has it |
| Official, installed later from elsewhere | keeps a copy too, since the Store couldn't bring it back |
| Part of the stock launcher, such as ZClaw | not offered: removing it would remove that launcher |

- apt needs root, so Qubix asks for [your password](password.md#the-password-prompt) when `sudo` wants it.
- The app goes from the stock launcher too. The question says so.
- The Store doesn't have the official apps of the stock system, so Qubix first makes a package
  again from the installed files. Without a good copy it doesn't remove the app. So an app with
  a missing or changed file stays; only its settings files may differ.
- apt keeps the settings files of a removed app, and the copy has them too.
- An app with a copy stays at the end of All apps, in the colour for disabled things. Its menu has
  **Bring back**, which installs the copy, and **Delete the copy**, which asks first.
- Qubix refuses when apt would remove other packages along with the app, and names them.
- An open app is ended before it is removed.
- Qubix looks up the package when the menu opens. Remove appears as soon as dpkg has answered, and the
  selection stays on the entry it is on.
- Esc stops the work and leaves everything as it was, until apt runs. From then on it can't stop, and
  the screen says so. Tab still locks. When it is done, a line on the screen before says so.
- An app that you bring back is in All apps, not on Home, as it was at the start.
- [How it works](#how-removing-works) has the steps, the files and what runs as root.

**Why a menu for removed apps?** Enter and Tab open the menu of a removed app instead of bringing it
back at once, because installing needs the password and takes a while. It looks like the menu of any
other app.

## Official apps on Home

| Official apps after three installed ones | One that failed |
| --- | --- |
| ![Dice Cup, Pocket Radio and Star Chart below three installed apps](../../pictures/home-official.png) | ![A message over the tiles: Pocket Radio ended: exit 1](../../pictures/home-official-failed.png) |

The apps in these pictures are invented.

**Built (Dec 21, 2026); tested headless with stand-ins, and on the device** with Music, Piano,
Compass, Keyboard Guide and SubG Chat. [All apps](home.md#all-apps) shows every official app that is
installed, and Home those that came after Qubix. The system finds them by their **desktop entries**:
small text files, one for each app, with its name and its command.

- On Home they come after the installed apps, in order of name. Move, Hide and the favourite keys work as
  for any app, and Search finds them, with **Official app** as the second line.
- An app may have the name of a built-in one. Both show, and Home keeps their places apart. In All
  apps the official one has the mark **official**.
- The tile shows the app's own picture in the colours of the theme, as
  [described below](#the-pictures-of-official-apps).
- Enter opens the app. It gets the screen and the keyboard until it quits. Then Home draws again,
  with its tile selected.
- An app for a terminal (`Terminal=true`) opens in [Terminal](../apps/terminal.md#design). The shell you have open
  there stays open beside it.
- When an app ends with an error within about 2 seconds, or can't start, Home says so, such as
  `Pocket Radio ended: exit 1`. The message goes after 6 seconds or with the next key.
- An app that runs as root starts with `sudo`. The official packages for the caps bring a `sudo` rule
  for their own program, so nothing asks. One without a rule ends at once, with that message.
  *Asking for the password is not built.* Qubix can't pause or end an app that runs as root: Tab
  and Fn+Tab do nothing, and the app itself decides what a held Esc does.

An official app isn't made for Qubix. It can't show a notice or put its work away when Qubix asks.
**Decided (Dec 22, 2026): Qubix keeps the keys that it keeps everywhere, and no other.**

| Key | Over an official app | Why |
| --- | --- | --- |
| Esc, held for 3 seconds | ends the app and goes Home | There is always a way out, and it is the same in every app |
| Tab, held for 3 seconds | locks; the app is paused and goes on after unlocking | A lock that some apps switch off is no lock |
| Fn+Tab | opens the switcher, with the app paused; opening any other app ends it | See below |
| Fn+J | saves a picture; the screen blinks | It needs nothing from the app |
| Orange keys for sound and light | act as everywhere | |
| All others, also Esc tapped and Fn+H | go to the app | Its own guide says what they do |

An official music app therefore goes silent when you go Home. It can't let go of the screen and the keys while it plays.
[Music](../apps/music.md#design) of Qubix plays on.

No notice shows for any of them. **Why does opening another app end it?** A paused official app
would keep the keys you type elsewhere, and act on all of them when it goes on.

### The pictures of official apps

| In the menu of a tile | In the orange theme |
| --- | --- |
| ![Pocket Radio with its picture above Move, Favourite key, Hide and Reset Home](../../pictures/home-official-menu.png) | ![The same tiles in orange, with Dice Cup selected](../../pictures/home-official-orange.png) |

**Decided (Dec 22, 2026): an official app shows its own picture, in the colours of the theme.** The
other choices were Qubix's icon for the app's category, which many apps share, and the picture in
its own colours, which don't fit a theme.

**Built (Dec 22, 2026); tested headless with invented pictures, and on the device** on
Home and in the menu of a tile, with the 15 official apps of the stock system.

- The picture is 28 pixels large. It shows on Home, in the menu of the tile, in Search and in the
  switcher.
- Only its brightness and its transparency count. Dark parts get a tone near the colour of the
  tile, middle ones the `icon` colour and bright ones the `name` colour. On a selected tile that is
  filled, the tones lead to `text-on-main`. No tone is the tile's own colour, so no part vanishes.
- The brightness is first spread over all the tones, so a dark or a pale picture is as clear as any
  other. A picture of one colour looks like one of Qubix's icons.
- Another theme changes the pictures at once.
- Without a picture that can be read, the tile has Qubix's icon for the app's category.

## How it works

[desktop.zig](../../../system/desktop.zig) reads the desktop entries of the
[official apps](#official-apps-on-home). They are the `.desktop` files in
`/usr/share/APPLaunch/applications`, in the format of the
[Desktop Entry Specification](https://specifications.freedesktop.org/desktop-entry-spec/latest/):

```
[Desktop Entry]
Type=Application
Name=Tide Table
Exec=/opt/tide/tide --now
Categories=Education;
Terminal=false
```

- `Exec` is split into the program and its arguments as the specification says. No shell sees it.
  Codes for files to open, such as `%U`, are left out.
- Entries with `NoDisplay=true` or `Hidden=true` don't show. A broken one is left out, and the log
  says why.
- The system reads the folder at its start. When an app leaves the front it looks at the folder's
  modification time, and reads the entries again only when that has changed.
- `Icon` names the app's picture: a path from `/usr/share/APPLaunch`, the name of a file in its
  `share/images`, or an absolute path.
- In `home.conf` such an app is `official:` and the name of its file, such as
  `official:tide-table`. An installed app can't have a name that starts with `official:`.

`QUBIX_DESKTOP_ENTRIES` names another folder. Only Linux reads the usual one. The programs start in
the folder above the entries. An app with `Terminal=true` runs as a command in Terminal.

**Pictures.** The picture is a PNG file, read together with the entries.
[png.zig](../../../kit/png.zig) reads it row by row, and [picture.zig](../../../kit/picture.zig) shrinks it to
28 by 28 pixels, each the average of the area it covers. It keeps one byte of brightness and one of
opacity for each pixel: 1568 bytes for an app, and 147 KB for 96 of them. The system has room for
two such sets, as Home still shows the old list while the next is read. The colours come from the
theme while drawing (`Tones`). The brightness is spread over the whole range first, without the
darkest and the brightest 2 percent.

The files come from anyone, so the reader checks every length and checksum. It takes 8 or 16
bits a channel, and palettes of 1 to 8 bits, up to 512 by 512 pixels and 256 KB. It refuses interlaced
pictures, and data that is broken or longer or shorter than the picture. Then the tile has the icon
for the app's categories, and the log says why. Built, tested with pictures made in the tests, and
tried on the device with the official apps there.

The kit runs the others as **foreign** programs (`Program.foreign`,
[child.zig](../../../kit/child.zig)). Such a program draws and reads the keyboard by itself. It gets no
pipe, so it hears of no focus, hold or level. `frontForeign` has all that the system's keys do to it:

- Holding Esc sends SIGTERM to its process group, and SIGKILL a second later if it is still there.
- Holding Tab, and Fn+Tab, stop the group with SIGSTOP. The system takes the keyboard at that
  moment, so no key waits in the program's queue. SIGCONT continues it, after its last picture is
  back on the display.
- With another app in front the system can't take the keyboard, and keys would wait. So `open` ends
  a paused foreign program before it opens another one.
- A program that runs as root can't be paused or ended by the system. It keeps the front until it
  quits.

An app that opens programs can have `pub fn failed(self: *App, failure: kit.Failure) void`. It runs
when a program couldn't start, and when a foreign one ended with an error within 2 seconds. Home shows
its message there.

Built, tested with shell scripts as stand-ins, and tried on the device: the official apps of the
stock system, and the unchanged sample app of the official C++ template. That one showed on Home with
its picture, opened, took its keys, paused under the lock, went on, and ended with a held Esc
(Dec 22, 2026).

## How removing works

**Built. Tested with stand-ins for `sudo`, apt and dpkg, and the jobs also for real in a container with
Debian 13 on arm64. On the device it was tried up to the password, which comes after about 18 seconds:
`apt` is slow there.** What the user sees is in the
[design](#remove). [removing.zig](../../../system/removing.zig) has the screens over Home and All
apps, [removal.zig](../../../system/removal.zig) the jobs, and [repack.zig](../../../system/repack.zig) makes the
copy of an official app.

A job runs beside the screen in these steps. Until apt starts, Esc or an error leaves
everything as it was.

1. **Look.** `dpkg-query --search` finds the package that owns the app's desktop entry. There
   is no Remove when no package or more than one owns it, when the system needs the package, or when the
   package has the program or the service of the stock launcher. It happens when the menu opens, and took
   about 15 ms in the container.
2. **Simulate.** `apt-get -s remove` says what would go. When that is more than the one package,
   the job stops and names the others.
3. **Copy**, unless the app came after Qubix and the Store has it. That is looked up when the menu opens, in
   the list that the Store keeps at `~/.local/state/qubix/store/registry.json`. dpkg knows the package's files, fields,
   scripts and checksums. `tar` packs the files with owners, modes and links, `gzip` compresses
   them, and the job writes the `.deb`. The disk needs twice the size of the app, and 16 MB more.
4. **Check the copy.** `dpkg-deb` reads it back. Its name, version and architecture must be
   right, each file must be in it, and the checksums must match. A settings file of the package may
   differ from its checksum: the copy keeps what you wrote. When a file of the app is missing or
   was changed, the job stops and nothing is removed.
5. **Remove.** `apt-get remove` runs as in the [Store](../../../apps/store). Settings files stay, as
   always with apt.

**Bring back** checks the copy, installs it with `apt-get install` and deletes it. An app that
Qubix installed is a folder in `~/.local/share/qubix/apps`. It is moved out of there and then
deleted. When that folder is a link, the job refuses.

**The copies** are in `~/.local/share/qubix/removed`, and only the user can read them:

```
removed/tide-table/copy.deb      the package
removed/tide-table/app.desktop   the desktop entry, up to 32 KB
removed/tide-table/picture       the picture that the entry names, up to 256 KB
removed/tide-table/info          name, version, size and SHA-256 checksum
removed/tide-table/busy          there while apt works on the package
removed/.work/                   logs, and copies that aren't finished
```

A finished copy moves into its place in one step. apt has a process group of its own, so it goes on
when Qubix quits or crashes. The next start clears `.work`. For a copy that is still marked
`busy` it looks at what dpkg says: when the package is installed the copy goes, and otherwise it stays.
A folder that isn't a whole copy is left out of the list, and the log says why.

**What runs as root.** Two programs, through `sudo -n` and with a list of arguments. No shell
sees a name, and a package's name must follow Debian's rules before it is used.

| Program | Why | What limits it |
| --- | --- | --- |
| `apt-get remove` and `apt-get install` | only root changes packages | the name comes from dpkg, and the copy is checked right before |
| `tar`, only when the user can't read a file of the app | such as a rule in `/etc/sudoers.d`, with the mode 0440 | it gets the paths of those files alone, from dpkg's list, which only root can write |

- Everything else runs as the user: dpkg-query, the simulation, packing the other files, and writing and checking
  the `.deb`.
- `tar` writes to a file that the job has opened already. So root opens no path in the user's
  folders and needs no temporary folder.
- Each folder on the way to such a file must belong to root, and nobody else may write in it.
  Otherwise a program could put a link there and have root read another file. The job looks at them again after
  the password. `tar` stores a link as a link and doesn't follow it.
- The desktop entry gives root nothing: its path only finds the package, and its picture is read as the user.

**What this doesn't stop.** The copy is in the user's folder. A program that runs as the user could
replace it, checksum and all, before Bring back installs it as root. The checks find damage and
mistakes, not an attack. The same is true of a package that the Store downloads. Such a
program can also use `sudo` itself while `sudo` remembers the password.
