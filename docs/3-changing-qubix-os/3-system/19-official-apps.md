# Official Apps

Apps from the catalogue of M5Stack show on Home, open, close and can be removed, though they weren't made for Qubix OS.
Source: [desktop.zig](../../../system/desktop.zig) finds them, [child.zig](../../../kit/child.zig) runs them,
[picture.zig](../../../kit/picture.zig) draws their pictures, and [removing.zig](../../../system/removing.zig),
[removal.zig](../../../system/removal.zig) and [repack.zig](../../../system/repack.zig) remove them.
The guide for users is [Official Apps](../../1-using-qubix-os/6-apps/08-official-apps.md). Apps in these pictures are invented.

## What It Does Now

### Official Apps on Home

| Official Apps After Three Installed Ones | One That Failed | In the Menu of a Tile |
| --- | --- | --- |
| ![Dice Cup, Pocket Radio and Star Chart are below three installed apps.](../../pictures/home-official.png) | ![A message over the tiles says Pocket Radio ended with exit 1.](../../pictures/home-official-failed.png) | ![The menu has Pocket Radio with its picture above Move, Favourite Key, Hide and Reset Home.](../../pictures/home-official-menu.png) |

- [All Apps](01-home-screen.md#all-apps) shows every official app that is installed, with the mark `Official`. Home shows those that came after Qubix OS, after the
  installed apps.
- Move, Hide and the favourite keys work as for any app. Search finds them.
- An app may have the name of a built-in one. Both show, and Home keeps their places apart.
- Enter opens the app. It has the screen and the keyboard until it quits. Then Home is back, with its tile selected.
- An app for a terminal opens in [Terminal](../4-apps/03-terminal.md). A shell that is open there stays open beside it.
- When an app can't start, or ends with an error within about 2 seconds, Home says so for 6 seconds, such as `Pocket Radio ended with exit 1.`.
- An app that runs as root starts with `sudo`. The official packages for the caps bring a `sudo` rule for their own program, so nothing asks. One without a
  rule ends at once, with that message.

### Keys over an Official App

| Key | What It Does | Why |
| --- | --- | --- |
| Esc, Held 3 Seconds | End the app and go Home. | There is always a way out, and it is the same in every app. |
| Tab, Held 3 Seconds | Lock the screen. The app is paused, and goes on after unlocking. | A lock that some apps switch off is no lock. |
| Fn+Tab | Open the App Switcher, with the app paused. Opening any other app ends it. | A paused official app would keep the keys that you type elsewhere, and act on all of them when it goes on. |
| Alt+F4 | [End the app](05-system-keys.md#ending-an-app-with-altf4), frozen or not. | It is quicker than holding Esc, and the same as in every other app. |
| Fn+J | Save a picture. The screen blinks. | It needs nothing from the app. |
| Orange Keys for Sound and Light | Change the sound and the light, as everywhere. | |
| All Others, Also Esc Tapped and Fn+H | Send the key to the app. | Its own guide says what they do. |

No notice shows for any of them. An official music app goes silent when you go Home, since it can't let go of the screen and the keys while it plays.

**An app that runs as root** can't be paused or ended by Qubix OS. Holding Tab, Fn+Tab and Alt+F4 do nothing, and the app decides what a held Esc does.

### The Pictures of Official Apps

![The same tiles are in orange, with Dice Cup selected.](../../pictures/home-official-orange.png)

An app shows its own picture, 28 pixels large, in the colours of the theme: on Home, in the menu, in Search and in the App Switcher. Another theme changes it at
once. Without a picture that can be read, the tile has Qubix's icon for the app's category.

### Remove

| The Question | The Work | The End of All Apps |
| --- | --- | --- |
| ![The screen asks: Remove Dice Cup? The package is dice-cup. It goes from the stock launcher too. All Apps keeps a copy. The answers are Keep and Remove.](../../pictures/remove-question.png) | ![A bar is at 45%, with the text Making a Copy.](../../pictures/remove-copying.png) | ![The last app, Tide Table, is muted and has the mark Removed.](../../pictures/all-apps-removed.png) |

**Remove** is in the menu of a tile and in All Apps. It asks first, with **Keep** selected. For an official app the question names the package, and the other
apps that this package has.

| App | What Remove Does |
| --- | --- |
| It is built-in. | It isn't offered. Hide takes it off Home. |
| Qubix OS installed it. It is your own, or from the Store's own shelf. | It deletes the folder of the app, without a password. |
| It is official, and was there before Qubix OS. | It keeps a copy, then removes the package with `apt`, Debian's program for packages. |
| It is official, was installed later, and is in the Store. | It removes the package. |
| It is official, and was installed later from elsewhere. | It keeps a copy too. |
| It is part of the stock launcher, such as ZClaw. | It isn't offered, because removing it would remove that launcher. |

- An open app is ended before it is removed.
- Esc stops the work and leaves everything as it was, until `apt` runs. From then on it can't stop, and the screen says so. Tab still locks.
- An app with a copy stays at the end of All Apps, in the colour for disabled things. Its menu has **Bring Back**, which installs the copy, and
  **Delete the Copy**, which asks first. An app that comes back is in All Apps, not on Home.

## Decisions

| Choice | Why |
| --- | --- |
| Qubix OS keeps the keys that it keeps everywhere, and no other. | The app wasn't made for Qubix OS. It can't show a notice, or put its work away when asked. |
| The picture is drawn in the colours of the theme. | Its own colours don't fit a theme, and the icon of a category is shared by many apps. |
| A copy is made when the Store couldn't bring the app back. | Removing must not lose an app for good. |
| Without a good copy the app isn't removed. | An app with a missing or changed file couldn't come back whole. Only its settings files may differ. |
| Qubix OS refuses when other packages would go too, and names them. | You chose one app. |
| When the app has changed since the question, nothing goes and there is a new question. | You said yes to something else. |
| Settings files of a removed app stay. | `apt` does the same everywhere. |
| Enter on a removed app opens a menu instead of bringing it back. | Installing needs the password and takes a while. |

## How It Works

**Finding Them:** Official apps have **desktop entries**: one small text file for each app in `/usr/share/APPLaunch/applications`, in the format of the
[Desktop Entry Specification](https://specifications.freedesktop.org/desktop-entry-spec/latest/):

```
[Desktop Entry]
Type=Application
Name=Tide Table
Exec=/opt/tide/tide --now
Categories=Education;
Terminal=false
```

- `Exec` is split into the program and its arguments as the specification says. No shell sees it. Codes for files to open, such as `%U`, are left out.
- Entries with `NoDisplay=true` or `Hidden=true` don't show. A broken one is left out, and the log says why.
- `Icon` names the picture: a path from `/usr/share/APPLaunch`, the name of a file in its `share/images`, or an absolute path.
- The system reads the folder at its start. When an app leaves the front it looks at the names, sizes and times of the entries and their pictures, and reads them
  again only when one has changed. So it also notices an entry that was changed in place, which leaves the folder's own time as it was.
- Texts of the list are kept once, however often it is read ([strings.zig](../../../system/strings.zig)). Home and paused apps may still point at an older list, so
  they stay, and the same apps take no more memory at each return.
- In `home.conf` such an app is `official:` and the name of its file, such as `official:tide-table`.
- `QUBIX_DESKTOP_ENTRIES` names another folder. Only Linux reads the usual one.
- The programs start in the folder above the entries. One with `Terminal=true` runs as a command in Terminal.

**Running Them:** An official app is a **foreign** program (`Program.foreign`): it draws and reads the keyboard by itself, and hears of no focus, hold or
level. `frontForeign` in [child.zig](../../../kit/child.zig) has all that the system's keys do to it:

- Holding Esc sends SIGTERM to its process group, and SIGKILL a second later if it is still there.
- Holding Tab, and Fn+Tab, stop the group with SIGSTOP. The system takes the keyboard at that moment, so no key waits in the program's queue. SIGCONT
  continues it, after its last picture is back on the display.
- With another app in front the system can't take the keyboard. So `open` ends a paused foreign program before it opens another one.

An app that opens programs can have `pub fn failed(self: *App, failure: kit.Failure) void`. It runs when a program couldn't start, and when a
foreign one ended with an error within 2 seconds.

**Pictures:** [png.zig](../../../kit/png.zig) reads the file row by row, and [picture.zig](../../../kit/picture.zig) shrinks it to 28 by 28 pixels, each the average of the area it
covers. It keeps one byte of brightness and one of opacity for each: 1568 bytes for an app, and 147 KB for the most, 96 apps. The system has room for two such sets,
as Home still shows the old list while the next is read.

- Only brightness and transparency count. Dark parts get a tone near the colour of the tile, middle ones the `icon` colour and bright ones the `name` colour. On
  a selected tile the tones lead to `text-on-main`. No tone is the tile's own colour, so no part vanishes.
- The brightness is first spread over all tones, without the darkest and the brightest 2 percent. So a dark or a pale picture is as clear as any other.
- The files come from anyone, so the reader checks every length and checksum. It takes 8 or 16 bits a channel, and palettes of 1 to 8 bits, up to
  512 by 512 pixels and 256 KB. It refuses interlaced pictures, and data that is broken or has another length than the picture.

### How Removing Works

A job runs beside the screen. Until `apt` starts, Esc or an error leaves everything as it was.

1. **Look:** When the menu opens, `dpkg-query --search` finds the package that owns the desktop entry. Remove doesn't show when no package or more than one owns it,
   when the system needs the package, or when the package has the program or the service of the stock launcher.
2. **Compare and Simulate:** The job finds the package again. When its name, its version or its other apps aren't what the question said, it stops, and the question comes
   again with what is there now. `apt-get -s remove` says what would go. When that is more than the one package, the job stops and names the others.
3. **Copy:** The job makes a copy if the app was there before Qubix OS or isn't in the Store's list (`~/.local/state/qubix/store/registry.json`). dpkg knows the package's files, fields,
   scripts and checksums. `tar` packs the files with owners, modes and links, `gzip` compresses them, and the job writes the `.deb`. The disk needs twice the
   size of the app, and 16 MB more.
4. **Check the Copy:** `dpkg-deb` reads it back. Name, version and architecture must be right, each file must be in it, and the checksums must match. A
   settings file may differ from its checksum: the copy keeps what you wrote.
5. **Remove:** `apt-get remove` runs as in the [Store](../4-apps/16-store.md), with [your password](08-password-prompt.md) if `sudo` wants it. After the copy and after the
   password the job does step 2 once more, as `apt` has no option that keeps it to one package.

**Bring Back** checks the copy, installs it with `apt-get install --no-remove` and deletes it. `apt` stops when another package would have to go. An app that Qubix OS
installed is a folder in `~/.local/share/qubix/apps`: it is moved out of there and then deleted. When that folder is a link, the job refuses. The question notes the
folder, the `app.conf` and the program, each with its number on the disk, and the size, time and content. The job compares them before and after the move, so
another version that came meanwhile stays, and the question comes again.

**The copies** are in `~/.local/share/qubix/removed`, and only the user can read them:

```
removed/tide-table/copy.deb      the package
removed/tide-table/app.desktop   the desktop entry, up to 32 KB
removed/tide-table/picture       the picture that the entry names, up to 256 KB
removed/tide-table/info          name, version, size and SHA-256 checksum
removed/tide-table/busy          there while apt works on the package
removed/.work/                   logs, and copies that aren't finished
```

A finished copy moves into its place in one step. `apt` has a process group of its own, so it goes on when Qubix OS quits or crashes. The next start clears
`.work`. For a copy that is still marked `busy` it first looks whether `apt` still runs. If so, the copy stays as it is until a later look, after another job or at the next start. Only when `apt` has ended it asks dpkg: when the package is installed the copy goes, and otherwise it stays. An answer from before the end could call a removed package installed, and its only copy would go. A folder that isn't a whole copy is
left out of the list, and the log says why.

**What Runs as Root:** Two programs do, through `sudo -n` and with a list of arguments. No shell sees a name, and a package's name must follow Debian's rules.

| Program | Why | What Limits It |
| --- | --- | --- |
| `apt-get remove` and `apt-get install` | Only root changes packages. | The name comes from dpkg, and the copy is checked right before. |
| `tar` | It runs only when the user can't read a file of the app, such as a rule in `/etc/sudoers.d` with the mode 0440. | It gets the paths of those files alone, from dpkg's list, which only root can write. |

- `tar` writes to a file that the job has opened already. So root opens no path in the user's folders.
- Each folder on the way to such a file must belong to root, and nobody else may write in it. Otherwise a program could put a link there and have root read
  another file. The job looks again after the password. `tar` stores a link as a link.
- The desktop entry gives root nothing: its path only finds the package, and its picture is read as the user.

**What This Doesn't Stop:** The copy is in the user's folder. A program that runs as the user could replace it, checksum and all, before Bring Back installs it as
root. The checks find damage and mistakes, not an attack. The same is true of a package that the Store downloads. Such a program can also use `sudo` itself
while `sudo` remembers the password.

## Tested

- **Headless:** The tests use stand-ins for official apps, dpkg, `apt` and `sudo`, and invented pictures.
- **In a Container:** The jobs and their copies ran for real with Debian 13 on arm64. Looking up a package took about 15 ms there.
- **On the Device:** Music, Piano, Compass, Keyboard Guide and SubG Chat were tested, and the pictures of the 15 official apps of the stock system. The unchanged sample app of the
  official C++ template showed on Home, opened, took its keys, paused under the lock, went on, and ended with a held Esc (Dec 22, 2026).
- **Remove on the Device:** On Dec 22, 2026 an app of the Store was installed, opened and removed. A package that the Store doesn't have was removed with a copy, brought
  back whole, and removed again. No other package changed. `apt` needs about 18 seconds there before the password comes.

## Ideas

- Ask for the password when an official app without a `sudo` rule needs root.

**Next:** [Launcher and Package](20-launcher-and-package.md) · **Back:** [Changing Qubix OS](../README.md)
