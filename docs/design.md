# The design of Qubix OS

What it looks like, how it behaves, and why. Screenshots show the running system or emulator.
Sketches illustrate planned features. Last change: Dec 21, 2026.

**On this page:** [the idea](#the-idea) · [default launcher](#switching-the-default-launcher) ·
[home](#home) · [shortcuts](#shortcuts) · [search](#search) ·
[lock screen](#lock-screen) · [themes](#themes) · [text and icons](#text-and-icons) ·
[apps](#apps) · [the emulator](#the-emulator) · [tools](#tools-in-the-first-version) ·
[additional designs](#additional-designs) · [languages](#which-language-for-what) ·
[open questions](#open-questions)

**Screens** · [Home number keys](#number-keys-on-home) · [Settings in search](#settings-in-search) ·
[App catalogue](#app-templates) ·
[Settings](#settings) · [Quick Controls](#quick-access-to-settings) ·
[Terminal](#terminal) · [Calculator](#calculator) · [Text Editor](#text-editor) ·
[App switcher](#app-switcher) · [Network IP panel](#network) · [SSH](#ssh) · [Tailscale](#tailscale) ·
[Keyboard and mouse](#keyboard-and-mouse) ·
[Infrared remote](#infrared-remote) · [Voice recorder](#voice-recorder) ·
[Audio scope](#audio-scope) · [Chiptune tracker](#chiptune-tracker) ·
[Music](#local-music-and-bluetooth-receiver) ·
[LoRa text and voice](#lora-text-and-voice) · [GPS](#gps-track-logging) ·
[Satellites](#satellites) · [Aircraft](#aircraft) · [Radio](#radio) ·
[Sub-GHz listener](#sub-ghz-listener) · [NFC](#nfc) ·
[Simplified Chinese input](#simplified-chinese-input) · [Python](#python) · [Store](#store) · [Camera](#camera) ·
[Trace](#trace) · [Bank Shot](#bank-shot) · [Key Lab](#key-lab) ·
[First boot and keyboard guide](#first-boot-and-keyboard-guide)

## The idea

**Everything within reach of the keyboard, and nothing on the screen that has no job.**

The look comes from the terminal: one font, square corners, thin lines, a prompt as the title,
and the keys you can press always at the bottom. Every screen has a plain background behind its
content.

Qubix includes its own fonts, icons and settings. It runs on Linux with the
device drivers already installed. A Qubix SD card image is planned.

### Switching the default launcher

![Settings, Launcher, with Start with set to Qubix](pictures/settings-launcher.png)

**Built** (Dec 22, 2026), and [tried on the device](hardware-tests.md#15-the-installed-package), also the start straight
into Qubix OS. The Debian package puts Qubix OS beside the stock launcher as a tile there. [Installing Qubix OS](install.md) explains it for users. `stock` is the launcher that the device came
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

## Home

![The home screen: a title bar, six tiles and a bar with key hints](pictures/home.png)

```
 prompt                              signal   time   battery
 ┌────────────┐ ┌────────────┐ ┌────────────┐
 │ selected   │ │ tile:      │ │            │     six tiles per page,
 │            │ │ icon, name │ │            │     one page per kind
 └────────────┘ └────────────┘ └────────────┘
 ┌────────────┐ ┌────────────┐ ┌────────────┐
 │            │ │            │ │            │
 └────────────┘ └────────────┘ └────────────┘
 what the keys do                            which page ▪ ▪
```

- `F X Z C` move, as printed on the keys. Enter opens, Space searches, and `a` opens
  [All apps](#all-apps).
- The title is the prompt of the device: your user name and its host name, such as
  `ada@cardputer:~$`. Names longer than the 22 characters of a title show without `:~$`, and
  are then cut. The emulator shows `qubix@cp0:~$`.
- The battery shows its charge in percent. On the charger, a lightning bolt takes the place of the
  percent sign: orange while the battery charges, muted when it is full and takes no current.
  A full battery that stays on the charger drops to about 97% before it charges again. That is
  normal, and spares it.
- At the right edge you get to the next page, at the left edge to the one before. After the last page
  comes the first one again, and before the first the last. A held key stops there, so you don't run
  past the end; press again to go on.
- `L` and `M`, which have Page Up and Page Down printed on them, turn a whole page. The selected tile
  keeps its place. In [All apps](#all-apps) they move by ten apps.
- An app can [turn its pages the same way](#pages-that-turn-as-on-home), if its developer asks for it.
- The dots show the page. From seven pages on they don't fit beside the hints, and the bar shows
  a number instead, such as `7/18`.
- Tab opens the [menu of a tile](#the-menu-of-a-tile), which moves and hides it.

**Why tiles?** They are easy to read and to hit with four keys. For speed there is search.

Every tile opens a first version of its app. See [the tools](#tools-in-the-first-version) for
what each does and [which network tools are on the first page](#network-ssh-and-tailscale).

### Pages

**Built on Dec 21, 2026; tested headless and on the device.** The apps that come with
the system have a page for each kind, in this order:

| Page | Apps |
| --- | --- |
| System | settings, files, terminal, network, ssh, tailscale |
| Radio and hardware | keyboard, gps, messages, listener, nfc, infrared |
| Media | music, camera, recorder, scope, tracker |
| Tools | store, calculator, satellites, aircraft, radio |
| Code | editor, python, ocaml, rust, go |
| Games | trace, bank-shot, key-lab |
| Demos | catalogue, christmas-tree |

Media and Tools were one page until Music came. If you had changed the order before, it stays, and
Music joins it on a page with room.

Satellites and Aircraft came to Tools on Dec 22, 2026. Aircraft would fit Radio and hardware, but that page
is full, and no tile should move for a new one. Tools had room for both, and they belong together: they share the
place, the round map and the keys. Aircraft counts as an app that runs in the background only so that it can let go
of the receiver. Radio joined them the same day, for the same reasons: it uses the receiver of Aircraft.

The page of demos shows only the demos that were built with the system.
[Installed apps](#installed-apps) come after these pages, the newest last, and so do
[official apps](#official-apps-on-home) that you install later. This is the order Home starts with, and you can change
all of it.

| The demos | More pages than dots |
| --- | --- |
| ![The page of demos: catalogue and christmas-tree](pictures/home-demos.png) | ![Home with many installed apps: the bar shows the page as a number](pictures/home-many.png) |

### The menu of a tile

**Built on Dec 21, 2026; tested headless and on the device.** Tap Tab on a tile. Holding
Tab still [locks](#esc-and-tab).

| Tab | Move | Favourite key |
| --- | --- | --- |
| ![The menu of files: Move, Favourite key, Hide and Reset Home](pictures/home-menu.png) | ![Files carried to the second page, with a frame around it](pictures/home-move.png) | ![The four favourite keys and what each opens](pictures/home-favourite.png) |

- **Move** carries the tile with `F X Z C`, also over the edge to another page or to a new
  last page. On a full page it changes places with the tile there; on others it goes in between.
  Enter drops it, and Esc puts everything back.
- **Favourite key** gives the app `7`, `8`, `9` or `0` ([number keys](#number-keys-on-home)).
  An app has one favourite key. Press its own key again to take it away.
- **Hide** takes the tile off Home. [Search](#search) still finds the app, with **Hidden** as
  its second line, and Tab there puts it back on Home. Settings and the last tile can't be
  hidden, so there is always a way back.
- **Reset Home** brings back the first order and every hidden app, but not the official apps that
  [were there before Qubix](#all-apps). It asks first, with Keep selected. Favourite keys stay as
  they are.

Home keeps the order in `home.conf` beside the settings file, also through a restart. An app
that the file doesn't name is added at the end, so a broken file never loses an app
([how it works](how-it-works.md#the-order-of-home)).

### All apps

**Built on Dec 22, 2026, with Remove; tested headless and on the device.** Home has
the apps you want there. **All apps** has every app: built-in, installed and official.

| All apps | Tab on an app |
| --- | --- |
| ![Ten apps in two columns with Dice Cup selected, and the mark official beside Camera and Dice Cup](pictures/all-apps.png) | ![The menu of Dice Cup: Add to Home, Favourite key and Remove](pictures/all-apps-menu.png) |

The official apps in these pictures are invented.

- **`a`** on Home opens it, and the bar at the bottom of Home shows the key. `a` or Esc goes back
  to Home, with the same tile selected as before.
- It has two columns, so ten apps fit on the screen. They are in order of name; capital letters
  make no difference. An official app has the mark **official**, because one can have the name of
  a built-in app. A long name is cut and scrolls while it is selected.
- `F X Z C` move. Left and right go on at the end of a row. A bar at the right shows which part of
  the list is in view.
- Enter opens an app, and closing it goes back to Home. Space opens [Search](#search), and Esc there
  comes back to All apps. `d` opens [Quick Controls](#quick-access-to-settings), as on Home.
- Tab opens the menu of an app: **Add to Home** or **Hide from Home**, and **Favourite key**. Settings
  and the last tile stay on Home. **Remove** is there where the app [can be removed](#remove).
- After Hide on Home, a line says that the app is in All apps now, and with which key to get there.
- A held `a` opens the screen once and doesn't go back.

**Which apps start on Home?** The built-in ones, and each app that you install later. The official
apps that were there before Qubix start only in All apps, since several do what a built-in one does.
Home remembers which those were. An older Qubix had them on Home: they go off it once, at the first
start of this version. Reset Home takes them off Home again. An SD card image of Qubix comes
without them, so there everything you install goes on Home.

### Remove

**Built on Dec 22, 2026; tested headless with stand-ins for dpkg, apt and sudo, and its copies in a
Debian container.** On the device (Dec 22, 2026) an app of the Store was installed, opened and removed, and a package
that the Store doesn't have was removed with a copy, brought back whole, and removed again. No other package
changed. Remove is in both menus, on Home and in All apps. It asks first, with Keep selected.

| The question | The work | The end of All apps |
| --- | --- | --- |
| ![Remove Dice Cup? It goes from the stock launcher too. All apps keeps a copy. Keep and Remove](pictures/remove-question.png) | ![A bar at 45% with Making a copy](pictures/remove-copying.png) | ![The last app, Tide Table, is muted and has the mark removed](pictures/all-apps-removed.png) |

| App | What Remove does |
| --- | --- |
| Built-in | not offered: Hide takes it off Home |
| Installed from the Store's own shelf | deletes its folder, without a password |
| Official, there before Qubix | keeps a copy, then removes its package with apt |
| Official, installed later, and in the Store | removes its package with apt; the Store has it |
| Official, installed later from elsewhere | keeps a copy too, since the Store couldn't bring it back |
| Part of the stock launcher, such as ZClaw | not offered: removing it would remove that launcher |

- apt needs root, so Qubix asks for [your password](#the-password-prompt) when `sudo` wants it.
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
- [How it works](how-it-works.md#removing-an-app) has the steps, the files and what runs as root.

**Why a menu for removed apps?** Enter and Tab open the menu of a removed app instead of bringing it
back at once, because installing needs the password and takes a while. It looks like the menu of any
other app.

### Long names

**Built on Dec 21, 2026; tested headless and on the device.** A name too long for its
tile is cut and ends in `~`. Select the tile, and after a second the name scrolls to its end,
waits a second and starts over. The title of a tile's menu does the same. The system asks for
frames only while a name scrolls on the lit screen.

| Selected | Three seconds later |
| --- | --- |
| ![The tile moon-phase~ selected](pictures/home-installed.png) | ![The same tile, showing the end of moon-phase-calendar](pictures/home-scrolled.png) |

### Number keys on Home

**Built.** Press a number to open an app directly from Home. Tested headless.

- **`1` to `6`** follow the visible tiles, left to right across the top row,
  then the bottom row. Each tile shows its position in the top right.
- **`7`, `8`, `9` and `0`** each open a favourite from any Home page, also a hidden one.
  A filled badge beside the position shows the favourite key. Either key
  opens the app when its tile is visible.

For example, `2` opens Files on page one and GPS on page two, and `7` opens Messages from
either. The favourites are messages, ssh, terminal and files until you change them in the
[menu of a tile](#the-menu-of-a-tile). They are kept in the settings file. To try it in the
browser, open **Shortcuts and favourites** (`#pins`) in the [tour](#explore-the-launcher).

`F/X/Z/C` and Enter still work. Press Space to [search](#search). In Search,
numbers type into the query. Apps keep their own number keys.

### Esc and Tab

**Built.** While an app runs, the system holds back Esc and Tab until it knows whether
they are tapped or held. A tap reaches the app. On the device each app reads the keyboard
itself, so its kit holds them back the same way, and Fn+Tab never reaches it. With a
modifier, such as Shift+Tab, Ctrl+Tab or Fn+Esc, they are other keys: they reach the app
at once and never go Home or lock. Holding Tab locks, with the app paused
behind the lock screen. Holding Esc goes Home and keeps the app paused, so the
[app switcher](#app-switcher) can resume it, and Backspace there closes it. An app that
works in the background, such as GPS while it records, keeps running instead of pausing
(see [installed apps](#installed-apps)). [Official apps](#official-apps-on-home) have rules of
their own: holding Esc ends them. Up to eight apps stay open; opening a ninth
ends the one used longest ago. On the device the system takes the keyboard for itself
while no app is in front. Tested headless, and on the device with real presses on
Dec 21, 2026.

They do what the stickers on the device say:

| Key | Tap | Hold |
| --- | --- | --- |
| Esc | back | home |
| Tab | Tab | lock |

On an app's first screen, back leaves the app; its hint says `esc back` there too.

**Decided (Dec 21, 2026): a hold takes 3 seconds and says so.** Up to 0.6 seconds is a tap.
Held longer, a notice over the bottom of the screen names what comes, home or lock, with the
seconds left and a bar that fills. Letting go before the 3 seconds does nothing: no tap, no
hold. The notice shows on Home, in Search and over every app.

![Esc held on Home: a notice says hold to go home, 2 s, with a bar filled halfway](pictures/hold.png)

Hold Tab for 3 seconds anywhere in the launcher, including Search and
apps. The [lock screen](#lock-screen) appears while Tab is still down.
Release Tab, tap it once and press Enter to return to the same place.
You can lock without selecting anything or returning Home.
A modified key must not trigger the plain tap or hold action.

### Orange keys for sound and light

| Orange key | Fn with | What it does |
| --- | --- | --- |
| Mute | A | Turns the sound off, and on again |
| Quieter, louder | S, D | The volume, in steps of 10% |
| Darker, brighter | U, I | The brightness, in steps of 10%, never below 10% |

![Home with a notice over its bottom: Volume 60%, with a bar](pictures/volume.png)

**Decided (Dec 21, 2026) and built; tested headless, not yet on a device.** These keys work
everywhere: on Home, on the lock screen, over every app and in Terminal. A change applies at once,
and a notice over the bottom of the screen shows the new level for 1.5 seconds. Louder also
turns a muted sound on. Held, a key repeats about 10 times a second, unless Key repeat is off in
[Settings](#settings); mute doesn't repeat. The keys are the system's, and no app gets them.

The one exception is the volume keys in [Keyboard](#keyboard-and-mouse): while it is in front, Fn+A, S and D
go to it, for the computer it is connected to, and the CardputerZero's own volume stays as it is. Its
brightness keys still change the CardputerZero. No installed app can ask for this.

### Screenshots

**Decided (Dec 22, 2026) and built.** **Fn+J** saves what the screen shows, whatever is in front, as
`~/screenshots/screenshot-20261222-141502.png`. A notice says `Saved in screenshots`.

| Decision | Why |
| --- | --- |
| Fn+J | It is the screenshot key of the device's Fn layer |
| The system takes it, not the app | It works in every app and every language, and in official apps |
| No app gets the key, not even Keyboard | One key that always does the same |
| `~/screenshots`, beside `~/photos` | Camera names its folder and its files in the same way |
| Over an official app the backlight blinks | Qubix can't draw a notice over a program that draws by itself |

A second picture within 1.5 seconds shows the notice of the first. Tried on the device on Home, in Files and in
an official app.

### Low battery

![Home with an orange 10% at the top right, and a notice: Battery at 10%. Connect the charger](pictures/battery-low.png)

**Decided and built (Dec 22, 2026).**

| Decision | Why |
| --- | --- |
| A notice at 10% and again at 5%, for four seconds, over whatever is in front | There is time to finish and to find the charger. It takes no key, so it never gets in the way of typing |
| The number at the top is in the highlight colour from 10% down | It tells also those who missed the notice |
| Neither on the charger | There is nothing to do |
| No sound | The device may be in a meeting or beside a bed |
| Qubix doesn't turn the device off by itself | The gauge can be wrong, and work would be lost while there was charge left. Linux keeps its files whole through a loss of power |

An official app can't show the notice. The number is there when you are Home again. Tested headless; to try on the
device with a battery that runs down.

### The screen timeout

**Decided (Dec 22, 2026) and built.** After the screen timeout of [Settings](#settings) without a key the
backlight goes off, over every screen and every app, official ones too.

| Decision | Why |
| --- | --- |
| The first key only turns the screen on | You can't see what it would do. The lock screen has always worked so |
| The app in front goes on | Music, a recording or a long command must not stop because nobody types |
| It doesn't lock | Locking stays on held Tab. The timeout saves power |
| Camera keeps the screen on | Its picture is looked at without keys. An installed app asks for it with `keep-screen-on = yes` in `app.conf` |
| Only the backlight goes off, not the panel | It uses the most, and it comes back at once |

Tried on the device on Home, in Files, in Camera and in an official app. When Qubix is stopped while it is dark, the
stock launcher comes back lit. In the emulator nothing goes dark but the lock screen, as there is no backlight.

### Shortcuts

| Where | Keys | Action |
| --- | --- | --- |
| [Apps](#app-switcher) | Fn+Tab | Switch apps |
| [App switcher](#app-switcher) | Backspace (Del) | Close the selected app |
| [Editor](#text-editor) | Ctrl+Tab | Next file |
| [Editor](#text-editor) | Ctrl+M, then move | Select from the mark to the cursor |
| [Editor](#text-editor) | Ctrl+X / Ctrl+C / Ctrl+V | Cut / copy / paste, with the clipboard that all apps share |
| [Files](#files) | Tab | Show the other keys in the hint bar: N, M, R and D, then Ctrl+C, X and V |
| [Files](#files) | N / M / R / D | New file / new folder / rename / delete |
| [Files](#copy-and-move) | Ctrl+C / Ctrl+X / Ctrl+V | Copy / cut / paste a file or a folder |
| [Terminal](#terminal) | F4 / F5 · F6 | Pan left / right · 40 or 80 columns |
| [Terminal](#terminal) | Ctrl+F4 / Ctrl+F5 / Ctrl+F6 | Send F4, F5 or F6 to the program |
| [Terminal](#terminal) | Ctrl+V | Paste from the clipboard that all apps share |
| [Terminal](#terminal) | Fn+Ctrl+V | Send Ctrl+V to the program |
| [Terminal](#terminal) | Fn+L / Fn+M (PgUp / PgDn) · Esc | Scroll back / forward · return to the newest line |
| [Terminal](#terminal) | Alt+PgUp / Alt+PgDn | The same by a whole page, or the wheel when the program asks for the mouse |
| [Keyboard](#session-modes) | Fn+Space | Choose a mode |
| Type | Fn+Esc / Esc | Send Esc to the computer / return to Devices |
| [Media remote](#media-remote) | Q/W/E and A/S/D | Playback and volume |
| [Camera](#camera) | Z/C, 6 or Enter, 4 | Zoom, shoot, open Gallery |
| [Home](#home) | Space / tap Tab | Search / open the selected tile’s menu |
| [Home](#home) | A | [All apps](#all-apps); A there goes back |
| [Search](#settings-in-search) | Fn+F / Fn+X · Fn+L / Fn+M | Move up / down one result or three results |
| [Recorder](#voice-recorder) | R or Space | Start or save a recording |
| [Music](#local-music-and-bluetooth-receiver) | Space, Z/C, Enter, S, V | Pause, skip, open the songs, the sources, change the look |
| [Satellites](#satellites) | Z/C, Enter, P, U | Change the list, open the sky, the place, the data |
| [Aircraft](#aircraft) | Z/C, Enter, R, P | Radar or list, one aircraft, the range, the place |
| [Radio](#radio) | Z/C, F/X, B/N, Space, digits, Enter | Tune, squelch, seek, stop or play, type a frequency, open the stations |
| [Infrared](#infrared-remote) | Tap Tab / N | Next remote / next page |
| [Launcher and apps](#esc-and-tab) | Hold Tab / Esc for 3 s | Lock / go Home |
| Everywhere | Fn+H | Help for the current screen |
| [Everywhere](#orange-keys-for-sound-and-light) | Fn+A / Fn+S / Fn+D | Mute / quieter / louder |
| [Everywhere](#orange-keys-for-sound-and-light) | Fn+U / Fn+I | Darker / brighter |

Help uses Fn+H because the H key prints **help** in orange, the Fn layer.
It never types, so it works in text fields too. In a browser, F1 stands in.

All of these are built. The [modifiers](device.md#checked-on-a-device) are checked on the device.

### Help on Fn+H

![The help of Home: its keys as badges, with what each does beside them](pictures/help.png)

**Built; tested headless, not yet tried on a device.** Fn+H opens the help of the screen in
front, in every app and screen that uses the kit's Ui, also while a text field has the keys. It
covers the content between the bars. Each key is a badge with its action beside it: first the
screen's hints, also those the hint bar has no room for, then after a small gap the keys that
the app adds. A long help scrolls with F/X or the arrows. Esc or Fn+H closes it.

- While it is open every key is its own, and time and background work go on. A key held when it
  opens or closes does nothing in the app until it is pressed again.
- Over a question it lists the keys of the question, as the others wait until it closes.
- Home, All apps, Search and Quick Controls add the keys that work everywhere: Fn+Tab, and Esc and Tab
  held. The lock screen has no help.
- The lessons, the tour and the catalogue's guide have a help of their own on Fn+H.
- A screen that draws its bars itself has a help once it names its keys, as Home and the games
  do. Without them the app gets Fn+H, as the Christmas tree does.

## Search

![The search screen: a prompt with the letter s, and four matching apps](pictures/search.png)

Space opens a prompt. Type part of a name and press Enter. Names that start with your text come
first. Moving needs Fn here, because plain letters are typed.

**Why not search all the time?** The arrows are on letter keys. Plain letters can either move
or type, not both. So home moves, and search types.

### Settings in search

| Settings among the results |
| --- |
| ![Screen timeout selected below settings and ssh, with its value of 2 min](pictures/search-setting.png) |

**Built.** Space finds apps, every row of Settings and Quick Controls. Enter on a setting
opens Settings on its row, and Esc brings back the query, the selection and the new
value. Fn+L and Fn+M move three results. The input language switch is still planned.
Tested headless.

Space will search apps and individual [settings](#settings) together.
Names that start with the query still come first. An app that is [hidden](#the-menu-of-a-tile)
on Home shows **Hidden** instead of App, and Tab puts it back. Use the same
[input language switch](#simplified-chinese-input) as in other text fields.

Three results fit on screen. The second line shows **App** or the setting's
category and current value. You can check a setting without opening it.

![Search with a hidden app: Hidden below its name, and tab show on home in the hints](pictures/search-hidden.png)

| Sketch · Search for `s` | Sketch · Return after changing the timeout |
| --- | --- |
| ![Settings and SSH appear as apps. Screen timeout shows Settings / Display and 2 min.](pictures/sketch-search-before.png) | ![The query is still s and Screen timeout is selected with its updated value of 5 min.](pictures/sketch-search-after.png) |

In this example, press `Fn+X` twice and Enter to open Display with Screen
timeout selected. Tap `C` once to change it from 2 to 5 minutes. Esc returns to
the same query and selected result with the new value.

Use `Fn+F` or `Fn+X` to move up or down one result. `Fn+L` (Page Up) and
`Fn+M` (Page Down) move three results at a time, stopping at the first or last
match. Moving keeps the query intact. Plain letters, including L and M, type
in the search field.

## Lock screen

| ![The lock screen: time and date, four lines about the device, and a cube beside them](pictures/lock.png) | ![The lock screen in the orange theme, while a layer of the cube turns](pictures/lock-orange.png) |
| --- | --- |

- Time, day and date, battery, network, cap, and the time since the start.
- Dates are written `Dec 18, 2026` everywhere.
- The cube scrambles and solves itself, in the colours of the theme. Opposite sides have the same
  colour, so three are enough.
- **net** shows the name of the Wi-Fi network, cut with `~` when it is long. On the device
  it comes from Linux. A sample scan (`QUBIX_WIFI_SCAN`, or `iw-scan.txt` under
  `QUBIX_LINUX_ROOT`) goes first: it gives the network marked as associated. Without a name
  that is text it shows `wi-fi`.
- **The screen goes dark** after the screen timeout of [Settings](#settings) without a
  key: it shows only the background and the cube stops, so the system asks for no frames. On the
  device [the backlight goes off](#the-screen-timeout) too. The first key only wakes the screen; then
  Tab and Enter unlock. Never keeps it lit. Tested headless with a manual clock.
- Tab, then Enter, unlocks. Two keys, so that a pocket can't do it by accident.

## Themes

| Default | Orange |
| --- | --- |
| ![Second page in the default theme](pictures/home-second-page.png) | ![Second page in the orange theme](pictures/home-second-page-orange.png) |
| ![The colours of the default theme and their roles](pictures/colours.png) | ![The colours of the orange theme and their roles](pictures/colours-orange.png) |

A theme is one small file that gives every **colour role** a colour. Code asks for "main" or
"highlight", never for "blue". So a new theme is a new file, with no change to the code.

| Role | Used for | Default | Orange |
| --- | --- | --- | --- |
| main | lines, corners, key badges | `#56728B` | `#FF7E30` |
| text-on-main | text and icons on the main colour | `#FFFFFF` | `#16181A` |
| highlight | prompt, cursor, page dot | `#FF7E30` | `#8CB4D5` |
| background | behind everything | `#081018` | `#101010` |
| tile | tiles and panels | `#182029` | `#181C21` |
| selected-tile | the tile you are on | `#56728B` | `#292C31` |
| icon | icons, small coloured labels | `#7490A9` | `#FF7E30` |
| name | names and titles | `#CFDAE2` | `#E6E8EA` |
| text | other text | `#94A9BA` | `#A6ABB0` |
| wallpaper | the wallpaper, quiet lines | `#2F4252` | `#3A3F44` |
| disabled | text, icons and lines of a disabled control | `#647A8E` | `#70757A` |

A theme also says how the selected tile looks. In the default theme it is filled. In the orange
theme it has a frame and a solid square behind the icon, because a whole tile in bright orange
would drown everything else.

Rules that hold for both:

- **`#56728B` and `#FF7E30` are fixed.** We never lighten, darken or tint them to solve a
  problem; we use less of them. `#56728B` is too dark for small text on a dark background, so
  small blue text has its own, lighter blue.
- **Dark colours are ones the screen can show.** It has only 32 steps of red and blue and 64 of
  green, and dark shades in between turn green.
- **Text on the wallpaper must be easy to read.** Both themes come with the Qubix cube, and it
  shows only where there is room.

**Decided (Dec 22, 2026), not built:** your own themes are files in `~/.config/qubix/themes`, such as `night.theme`, and
Settings lists them after the two that come with Qubix OS. One with a mistake is listed too, and says which line is
wrong. It comes after the first release, as nothing else depends on it.

## Text and icons

The font is Monaspace Krypton Medium with an advance width of 8 pixels, so 40 characters fit on a line.
On the lock screen the clock is twice as large, and the date smaller, with 7 pixels. Glyphs are anti-aliased, which keeps their
shape; [font rendering at this size](how-it-works.md#font-rendering-at-this-size) explains the choice.

We draw the icons ourselves, 24 by 24 pixels each. They are text files in which `#` is a pixel,
so you can change them in any editor.

## Apps

An app is a process that writes frames into a framebuffer and reads input events. The device and the
emulator provide the same two interfaces. [How it works](how-it-works.md#how-an-app-works) shows the
details.

The kit provides the canvas, text, widgets, themes and events. It also tells an app which
[tour example](#first-boot-and-keyboard-guide) it was opened for, and lets it report that example done. It is
written in Zig; C++, Rust and OCaml use it through bindings to its C interface. An app may skip the kit. Command-line programs run in
[Terminal](#terminal).

**Built.** All Qubix text inputs share [English and Pinyin input](#simplified-chinese-input),
through the kit's text field and its language bindings.

Each app is one folder with an `app.conf`, an icon and the source. The commands work for
Zig, C++, Rust and OCaml. OCaml apps have no device build yet. `new` creates a small Counter
app, or with `--catalogue` the catalogue of demos ([App templates](#app-templates)).

```
./qubix new rust pixel-pet     create apps/pixel-pet, a Counter app with a test
./qubix run pixel-pet          install it and open it from Home in the emulator
./qubix install pixel-pet      build it and put it on Home
./qubix uninstall pixel-pet    take it off Home
./qubix test pixel-pet         run its tests
./qubix push pixel-pet         build Qubix OS and the app for the device, send them, open the app
```

`push` reaches the device over ADB, through USB-C. It puts Qubix OS in `~/qubix-dev` on the
device, stops the stock launcher, opens Qubix OS with the app in front and the greeting
skipped, and starts the stock launcher again when Qubix OS quits, also after a crash. Without
an app, it opens Home, with the greeting the first time. Everything Qubix OS writes there
stays in `~/qubix-dev/home`, so deleting `~/qubix-dev` removes every trace. Four more
commands help with checks on the device:

```
./qubix stop                   quit Qubix OS on the device; the stock launcher comes back
./qubix log                    show what Qubix OS wrote to its standard error
./qubix screenshot             save the screen as a PNG in the temporary folder
./qubix key h i enter          press keys on the device: ctrl+c, or esc:3200 to hold Esc
```

**Built on Dec 22, 2026; tested with stand-ins and on the device,** where a new app was installed on the installed Qubix OS,
opened from Search and removed.

| Choice | Why |
| --- | --- |
| `install --device` puts an app on the Qubix OS that you use at the moment: the [test copy](#names) while it runs, or else the installed one | Nobody should have to know in which folder each keeps its apps. Before, an app always went to the test copy, where the installed Qubix OS never looks |
| `package --install` makes the package and installs it over USB, also over the same version | To keep Qubix OS took three commands, and `push`, the only short one, sent a test copy. `apt` alone skips a package of the same version |
| `push <app>` always takes the app along to the test copy | It opens the app there next |
| `log` shows the installed Qubix OS while that runs | The question is what happened on the screen just now |
| Only the user may write to what these commands copy | ADB's shell lets everyone write to new files by default, and these are programs |

### Installed apps

![Home with two installed apps on a page after the built-in ones](pictures/home-installed.png)

**Built.** An installed app appears on Home after the pages of the built-in apps, at the end.
Several new ones come in order of name. [Move](#the-menu-of-a-tile) puts them where you like,
and a removed app leaves its place. Home shows up to 96. An app with the name of a built-in one
isn't shown twice. Its tile shows the app's own icon, and a [long name](#long-names) scrolls
while it is selected. Enter opens the app, and it
gets the screen and the keys. Esc on its first screen quits it, and Home comes back with
its tile selected. Holding Esc from anywhere goes Home and keeps it paused for the
[app switcher](#app-switcher). The app starts with the theme and
the device state of the system.

An app that works in the background has a line `background = yes` in its `app.conf`.
It keeps running when it leaves the front, but draws nothing and gets no keys until it
comes back. Every other app is paused. Of the built-in apps, GPS keeps recording,
Messages keeps receiving, Files finishes a copy, Terminal keeps its jobs running, the recorder keeps recording,
and Music, Radio and the tracker keep playing. Camera finishes saving a photo and frees the camera for other
programs. A Zig app can have `focused` to know when it leaves the
front and comes back ([how it works](how-it-works.md#how-an-app-works)).

`./qubix run` installs the app, starts Qubix OS in the emulator and opens the app at
once, so trying a change takes one command. The emulator shows `… has quit` over the
last frame when a program it runs on its own ends, and a key starts it again. Tested in
the emulator, headless and on the device. Holding Tab locks while an app
runs, and the app waits, paused, behind the lock screen.

Underneath it uses `zig build`, `cargo`, `dune`, and Zig's compiler for C++. Demos and small apps
live in `apps/`; the command also takes a path to a folder anywhere else.

### Official apps on Home

| Official apps after three installed ones | One that failed |
| --- | --- |
| ![Dice Cup, Pocket Radio and Star Chart below three installed apps](pictures/home-official.png) | ![A message over the tiles: Pocket Radio ended: exit 1](pictures/home-official-failed.png) |

The apps in these pictures are invented.

**Built (Dec 21, 2026); tested headless with stand-ins, and on the device** with Music, Piano,
Compass, Keyboard Guide and SubG Chat. [All apps](#all-apps) shows every official app that is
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
- An app for a terminal (`Terminal=true`) opens in [Terminal](#terminal). The shell you have open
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
[Music](#local-music-and-bluetooth-receiver) of Qubix plays on.

No notice shows for any of them. **Why does opening another app end it?** A paused official app
would keep the keys you type elsewhere, and act on all of them when it goes on.

#### The pictures of official apps

| In the menu of a tile | In the orange theme |
| --- | --- |
| ![Pocket Radio with its picture above Move, Favourite key, Hide and Reset Home](pictures/home-official-menu.png) | ![The same tiles in orange, with Dice Cup selected](pictures/home-official-orange.png) |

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

### Sample apps

**Christmas tree** (`apps/christmas-tree`, Rust). A turning tree of about 7,000 glowing
particles around a spiral ribbon, with fairy lights in Christmas colours, sparkles, falling
snow and shooting stars. Every pixel is computed by the app and drawn by the kit as an image.
The scene is artwork, like a photo, so its palettes have colours of their own: **Dusk**, from
#56728B at the ground to #FF7E30 at the top, then Lavender, Gold, Ice, Rose and Mint on a black
sky, and **Theme**, which takes main, highlight and the background from the theme. Enter goes
to the next palette, and 1 to 7 choose one. Z/C spin the tree, Space pauses it, F/X loosen or
tighten the cloud, S changes the snow and L turns the lights off. Each change shows its new
value at the bottom for a moment, such as `Snow Heavy`. Fn+H opens a card with every key and
its value; Esc closes it, and Esc again quits. Text over the scene uses the theme's colour
roles. The palette and the other choices, except a pause, are kept in
`~/.config/qubix/christmas-tree.conf`. Tested headless, and opened on the device on Dec 21, 2026. It comes
with the system, on the page of [demos](#pages), when Rust is there to build it. `./qubix run
christmas-tree` builds and opens it alone.

### App templates

**Built.** `./qubix new <language> <app>` creates a small working app with tests, in Zig,
C++, Rust or OCaml: Counter. Run it with `./qubix run <app>` and test it with
`./qubix test <app>`, without touching a demo index. The entry point only registers the root
with the kit ([Starting an app](#starting-an-app)). The screen has the keys and `view`, and the
model has the count and its limits. Both have tests: in the same file in Zig and Rust, in `test/`
in C++ and OCaml. A developer tests Counter directly, or opens it from another app's menu without
changing it. Tested headless in each language. The four draw the same frames after the same keys,
which `./qubix compare` checks.

Counter opens with a count of 7. Z/C or Left/Right change the count by one within 0 to 65535.
Enter asks whether to reset it, with Keep selected first, and Reset sets it to 0. Esc closes the
question, then leaves the screen, which ends the app at the root. The tests change the count,
and check the limits, the question and Esc.

**Built (decided on Dec 22, 2026): a light structure.** A new app shows where a second screen and
its data go, and brings a guide of its own:

```text
my-app/
  README.md       what it is, its keys, how to build it for a computer and the CardputerZero
  AGENTS.md       short rules for AI agents
  app.conf        name, language, icon; summary, author and licence may be added
  icon.txt
  build.zig, build.zig.zon
  src/main        opens the first screen
  src/screens/    what is shown, and what the keys do
  src/model/      the app's data and rules, without drawing
  test/           where the language keeps its tests apart
```

The kit has the theme, the bars, the keys and the emulator, so an app needs no folders for them.
**Why not one file?** It gets hard to read as the app grows. `./qubix new` writes the app's name and
the way to this repository into both guides. No screen shows the summary, the author or the licence
yet. An app outside this repository can't fetch the kit yet, so tests on GitHub for new apps come
with the first release.

The first edit changes what Counter shows in its `view`, what a key does in its handler, or a rule
in the model, together with its test, and nothing else. The next step opens Counter from a menu:
the entry point registers a menu with a page for each screen, as Tools in the
[examples](../kit/examples/tools) does with two counters that keep their own counts.

`./qubix new <language> <app> --catalogue` creates the interactive catalogue of the
[Qubix kit](../kit/kit.zig) instead: the 34 kit examples and recipes and the 38 components,
each in its own file. Run the app in the emulator, try a demo, then edit its source in the language you
chose. All four draw the same frames, which `./qubix compare` checks. The
[offline browser catalogue](how-it-works.md#browser-catalogue) (`zig build catalogue`) shows the
same demos without building anything. The choice affects new projects only. The C++, Rust and
OCaml apps take their binding from the kit, so a new app has no copy of its own
([Sharing language bindings](#sharing-language-bindings)).

#### Catalogue entries

**Built.** One index describes all 72 demos: each demo's file gives its name, category, kind,
the public names it uses, other search terms, and its use, keys and expected result. It says
which of four kinds it is, and the guide shows the kind above the source path:

- **Kit component**: the kit draws it, and the demo gives it values and keys, as Slider and Tabs.
- **Kit helper**: the kit does the work, such as reading a key or drawing pixels, as Key events
  and Shapes.
- **Recipe**: the demo builds it from simpler parts of the kit, as Command and Tree. To reuse
  it, copy the file.
- **Simulation**: the effect is pretend, as the copy of Clipboard and the insert of Editor.

No entry is a sketch. Search compares names, public names and terms in lowercase, without
underscores, spaces or dashes, so `list_window`, `listWindow` and `list window` find Virtual
list, and a qualified name such as `kit.ListState` also matches by its last part. Names come
first, then a public name that is the query, then the rest. The public names are spelt as in Zig;
the C++, Rust and OCaml bindings use the same names in their own case.

The [browser catalogue](how-it-works.md#browser-catalogue) runs the Zig catalogue app itself
through WebAssembly, so its demos, keys and frames are those of the app. Beside the screen it
shows the entry in front: its kind, its public names with links into the kit, its keys and what
to check, its example in each language, a stable link such as `#slider` and a reset. Buttons send
the device events of the emulator's panel, arrows stand in for Fn with F, X, Z and C, and F1 for
Fn+H. What differs from the device is listed on the page: the clock stays at 14:07 and nothing is
saved. Tested by the page's checks, which open all 72 entries and their guides in both themes.
The [component reference](how-it-works.md#component-reference) gives each component and control
its defaults, who keeps its state, what it answers, its keys and hints, and its limits. The tests
of scripts/qubix check it against the kit, so it can't drift.

Give every shared launcher, OS and bundled app component its own working
demo. Use the same [Zig widgets](../kit/widgets.zig) and inputs as the
original screen. Other languages call them through the kit bindings. Keep
the size, font, colours and spacing. Put instructions outside the widget.

**In place.** *Built; decided Dec 21, 2026.* Title bar, Key hints and Page dots show the
real component at its own place on the screen, with a small `live demo` label that points at
it, and the demo's keys change it while you watch: the signal, battery, charging and clock in
Title bar, the hints of Home, Search and an app in Key hints, and the number of pages in Page
dots. The guide (Fn+H) carries the instructions, so the screen doesn't. Other entries show
their component on a screen of their own.

| Sketch · Icons | Sketch · Tiles | Sketch · List |
| --- | --- | --- |
| ![Settings icon centred at its original size](pictures/sketch-catalogue-icon.png) | ![Full Home grid with Settings selected](pictures/home.png) | ![Scrolled Search list with SSH selected](pictures/sketch-catalogue-list.png) |

**Centred.** Show one icon at its original size in the middle of the
screen. Use `Z/C` to browse icons and Tab to see one in its app placeholder.

**Full screen.** Tiles shows the complete Home grid. Use `F/X/Z/C` to move
between tiles and across pages. List shows the full Search screen. Type
to filter and use Fn with the up and down arrows to scroll. In either demo,
Enter opens a placeholder and Esc restores the selection. Keep instructions
in the guide so the demo uses the entire display.

| Sketch · Six categories per page | Sketch · Search across categories |
| --- | --- |
| ![Catalogue with Input selected](pictures/sketch-catalogue.png) | ![A search for motion finds the Motion demo](pictures/sketch-catalogue-search.png) |

Use `F/X/Z/C` to select a category. The kit and the proposed components
are two pages that turn as on [Home](#home): `C` past the right edge
opens the components, `Z` comes back, and page dots show where you are.
Tab has no job here. Each category has its own icon. Example lists show
names only, because an icon in Qubix stands for an app. Enter opens a list. Use `F/X` to move
and Enter to try a demo. From the grid or a list, press Space to search all
categories. Type a name such as `motion` or a kit function such as `drawTile`.
Use Fn with the arrows while typing. Esc returns to the same selection and
keeps the search text. Esc again closes search.

**Built.** These screens are built with the [Ui](#layout-and-components) in all four
languages, and the browser catalogue draws them with the same Zig functions. Search is
the kit's text field, so `Ctrl+Space` types Pinyin there as in [Search](#search), and the
title shows the input language, such as `find EN`. As on Home, a held Space opens search
once and types nothing until it is released. A category's list fills the screen with five
rows, and search shows four under its field, with the hints `ent open`, `fn+f/x move` and
`esc back`. The guide shows when to use the demo, its keys and what to check, a small gap
apart, then the kind of demo and the source path at the bottom in the highlight colour. Tested
headless in each language and compared pixel by pixel with `./qubix compare`; not yet on the
device.

| Sketch · Parts counter | Sketch · Palette |
| --- | --- |
| ![Parts counter with Washers selected and seven parts in total](pictures/sketch-catalogue-counter.png) | ![Four colour roles in the active theme](pictures/sketch-catalogue-palette.png) |

#### Catalogue coverage

The catalogue has 72 entries. The 34 kit examples and recipes below
share an index with the [38 components](#component-reference).
Coverage follows the public kit as it grows.
Each example should give the reader a key to try, a visible result to check
and a source module to edit. Recipes combine simpler examples into small apps.

| Category | Examples | Try it |
| --- | --- | --- |
| [Widgets](../kit/widgets.zig) | Title bar, key hints, page dots, tiles, list, empty state | Change page and check the active dot. Empty a list and clear the filter. |
| [Input](../kit/event.zig) | Text entry, key events, modifiers, hold key | Type `fxzc` as text. Switch input with `Ctrl+Space` and enter `A你好B`. Compare a tap with a hold and inspect modifier flags. |
| [Drawing](../kit/canvas.zig) | Shapes, blending, clipping, RGB565, hit test, frame size | Move a shape past an edge. Double the render scale and check that the frame uses four times as many bytes. |
| [Style](../kit/theme.zig) | Palette, [icons](../kit/icon.zig), [fonts](../kit/font.zig), [wallpaper](../kit/wallpaper.zig), alignment, theme files | Switch themes, browse every colour role and compare missing and duplicate roles. |
| [Runtime](../kit/app.zig) | Motion, [date math](../kit/date.zig), battery, caps, device status, app lifecycle | Pause an animation. Change simulated status and check that the next frame reflects the event. |
| [Recipes](#apps) | Parts counter, stopwatch, arithmetic, search, form, event log | Cancel a reset. Reject an invalid quantity without losing the last valid value. |

For each public feature, identify the demo that exercises it. A single demo
can cover several functions. Image draws its covers as pictures computed by the app
(`Canvas.image`), and Icons shows the format of an app's `icon.txt`. Running another
program in front (`.open`) is for Qubix OS itself, so the catalogue has no demo of it. For example, Shapes should exercise fills, outlines,
corners and polygons. Keep controls, results and error cases consistent across
the four languages. Use the [emulator panel](how-it-works.md#the-side-panel)
for device events so the examples work without hardware.

#### Component reference

**Built.** Each control demo shows its states along the top, the control in the middle and the
result of the last key under it. Notification shows its states at the bottom instead, so that its
banner, which takes the top of the content, covers nothing. Its guide, `Fn+H`, picks the state with `Z/C` and shows the use
case, keys, expected result, kind and source path in the language of the app. The demo keeps
every key but Esc, as an app would: `F/X` move through menus, lists and tables, `Z/C` across,
and letters type into a field, where Fn with the arrows moves. Fn+H never types. Leaving the
guide returns to the same state and value.

For example, press `C` to raise the slider from 70% to 80%. In its guide, `C` picks Fine; back
in the demo the same key adds one point. In Disabled it does nothing and says so. The Zig guide
points to `src/demos/slider.zig` in the generated project. Tested headless in each language,
with `./qubix compare` picking a state in every guide; not yet on the device.

**The controls.** They use the Qubix keyboard and theme, and draw with the kit's components;
the kind of each says whether the kit or the demo does the work.

| Category | Examples | Try it |
| --- | --- | --- |
| Actions | Button, checkbox, switch, clipboard, rating, toolbar | Press Enter twice while a save runs. Check that only one starts. |
| Fields | Slider, number input, radio, select, time field, colour picker, date picker | Choose one unit. Cancel a selection. Cross midnight. |
| Navigation | Tabs, menu, accordion, command, steps, scroll view | Expand a section. Type a command that doesn't exist, then delete it. |
| Feedback | Alert, progress, spinner, notification, badge, skeleton, message | Dismiss a notice. Compare loading, empty and loaded rows. |
| Views | Dialog, sheet, popover, image, editor, split view | Move focus inside a dialog. Cancel and check where focus returns. |
| Data | Table, tree, chart, virtual list, diff, description list | Jump to row 1,000 and page back, with only the rows in view made. |

Keep one entry and one example module per control. Index alternative names
and behaviours as search terms. `Choices` finds Radio, `Toggle` finds the
pressed state of Button, and `Confirmation` and `Focus trap` find Dialog. A focus trap keeps keyboard
focus inside an open dialog. Keep separate demos when the behaviour differs.
A checkbox marks an item for inclusion. A switch changes a setting immediately.

#### Layout and components

**Built.** The kit's [Ui](../kit/ui/ui.zig) builds a screen from elements: rows,
columns, text, icons and components. An app says what is on the screen in `view`,
and the kit lays it out and paints it. All 72 demos of the catalogue use it, in Zig,
C++, Rust and OCaml, and `./qubix compare` finds the same pixels in all four. So do the
catalogue's own screens and every built-in app except the three games, which draw every
pixel themselves.

Its components are lists (whole, as a window of a long list, or dense), list rows with
a coloured value or an icon read at run time, tabs with counts, buttons, checkboxes,
radio buttons, switches, sliders, progress bars, badges, key badges, spinners, text
fields, tiles, label and value pairs, description lists, empty states, menus, selects,
steps, ratings, skeletons, alerts, accordions, tables, charts and split views. A chart
leaves a gap where a sample is missing, and can light the values that reach a threshold,
such as a trigger level. Its bars stand 8, 4 or 2 pixels apart, unlit ones can have another
colour role, and up to four quiet dotted lines carry a short label at their left. The layers are dialogs, sheets, popovers and notifications. The [C interface](../kit/include/qubix.h)
has all of it, with the measures below, and the C++, Rust and OCaml templates wrap it
in their own style.

| Placed by hand | Built from the rules |
| --- | --- |
| ![Checkbox demo with its parts placed by hand](pictures/layout-checkbox-before.png) | ![The same demo built from the rules below](pictures/layout-checkbox-after.png) |

These rules make every screen line up with Home and Search, and keep the code of a
screen free of numbers.

- **Line box.** Each line of text is a box: the capitals with 2 pixels above them and
  2 below the baseline. In the system font it is 13 pixels high, in the small font 12
  and in the clock font 23. The baseline is always at the same place in the box, so
  centring the box centres the text, in a list row, a bar or a button alike. Wrapped
  lines are one box apart.
- **Spacing scale.** Gaps and padding are one of four steps: *tiny* 2 pixels, between
  a frame and what it holds; *small* 4, the side margin and small parts that belong
  together; *medium* 8, from the edge of a box to its text and between the lines of a
  group; *large* 12, between groups and inside dialogs. Home, Search and the widgets
  already use these distances. A drawing of an app's own may use other numbers.
- **Standard screen.** The title bar at the top, the hint bar at the bottom, the
  content between them. The content box is 312 by 130 pixels at x 4, y 22: 4 pixels
  from the sides, 3 below the title bar's line and 1 above the hint bar's line, as the
  bar's badges keep. Its parts stack 3 pixels apart, like the tiles of Home. Calculator
  fills it exactly: four rows of history, a gap and its prompt of 23 pixels.
- **Full width lines up.** Content that fills the width, such as a list, a table or a
  progress bar, lines up with what is above it, such as the state tabs of a control: it
  gets no inset of its own. A narrower control sits in the middle.
- **Rows and heights.** A list row is 26 pixels, two line boxes. A compact control,
  such as a tab, a part of a segmented control or a dialog's button, is 18, as high as
  the title bar. A dense row is 16, for a short fixed list that must show every item,
  such as the eight Quick Controls. A text field is 23 and a tile 102 by 62. Equal parts share the width
  with 3 pixels between them, so three line up with the columns of Home. A list
  scrolls so that the selection is on its last row, as on Home; it can also scroll only
  as far as it must. Apps take these numbers from the kit, such as `kit.ui.row_height`
  in Zig and `QUBIX_ROW_HEIGHT` in the C header, and never copy them.
- **Selection and focus.** The selected row or tab looks like the selected tile:
  filled in a theme that fills, framed in one that frames. The chosen part of a
  segmented control and the focused button of a dialog are filled with the main
  colour. One look for each meaning, so it is learnt once. A box of an app's own, such
  as a row with a bar in it or a tile of buttons, takes the same look from the kit
  (`selectable` for a row, `selectableTile` for a tile), and a part with a colour of its
  own, such as an icon, turns to the text-on-main colour on a filled selection.
- **Cut, never overlap.** A title has a fixed share of the bar, 22 cells, so a clear
  space stays before the device status. A longer one ends in `~`, as a name on a tile
  does. A path keeps its end after `...`, so a deep folder shows its last name, and a
  suffix such as the input language stays whole. A list label too long for its row ends
  in `...`, and its value stays whole. One fitting rule serves titles, tiles, labels and
  the names in apps: characters stay whole, a Chinese one takes two cells, and the mark of
  a cut shrinks to the room, so nothing reaches into its neighbour.
- **Disabled and busy.** A disabled control is drawn in the disabled role and keeps
  its place: dimmer than text, but at least 3 to 1 against a tile and the background.
  A theme without the role uses its text colour. A key it ignores says why on the result line,
  such as `Disabled: no change`. Work in progress shows a spinner or a progress bar,
  and a key that would start it again does nothing. The state is always on the
  screen.
- **Layers belong to the kit.** An app names its title, hints, page dots, dialog and
  notification; the kit draws them in their places and on top. A text field's
  candidates, and its hints while a word is spelled, take over by themselves. No app
  places a bar or a dialog by hand, so every screen agrees.
- **Behaviour apart from looks.** `ListState`, `TabsState` and the controls take the
  keys and say what happened. Components only draw what the state says, in the colour
  roles of the theme.
- **Keyboard first.** F/X/Z/C or the arrows, Enter and Esc move through lists and
  tabs. Where a text field has the letters, only the arrows move.

#### Starting an app

**Built.** Zig apps give their root to `kit.run`. Each C++, Rust and OCaml
binding registers one root at the app's entry point. The binding keeps that
state between calls and connects input, drawing and optional timers to the
existing C interface. An app with no timer needs no timer code. Back or Quit
at the root ends the app. Tested headless in each language's tests.

| Language | Standalone Counter | Tools with Counter inside |
| --- | --- | --- |
| Zig | `try kit.run(init, &counter);` | `try kit.run(init, &tools);` |
| C++ | `QUBIX_APP(Counter)` | `QUBIX_APP(Tools)` |
| Rust | `qubix::app!(Counter);` | `qubix::app!(Tools);` |
| OCaml | `Qubix.App.mount ~init:Counter.init ~update:Counter.update ~view:Counter.view ()` | the same with `Tools` |

A root that draws its own frames, as the catalogue does, registers with
`QUBIX_RENDER_APP`, `qubix::render_app!` or `Qubix.App.mount_render`.

For example, a standalone app registers Counter. If Tools opens Counter,
only Tools registers with the kit. Tools holds the counter, forwards input
and decides which work continues when the user leaves that screen.

#### Sharing language bindings

**Built.** Each C++, Rust and OCaml app is built with the binding from the
same kit as its C header and runtime, the kit that its `build.zig.zon`
names. New apps have one kit dependency and no copy of the binding. The
executable carries what it needs to run. Changing the kit and rebuilding
picks up the matching binding.

The C interface has a revision number, `QUBIX_INTERFACE`, now 4. An app's
`build.zig` names the revision it was written for. A build for another
revision, or one that names none, as an app with copied bindings does,
stops before linking and says which revisions and what to do. Older apps
with copied bindings can keep their matching kit until migrated. A build
changes none of the app's files. Revision 3 lets a tick end the app and tells the
root when the app leaves the front and comes back, in every language. Revision 4
gives charts a gap, a colour for unlit bars and guide lines. Tested with
the Christmas tree as it was, a new app in each language, and a revision that
doesn't match.

#### What a view returns

**Built.** A screen's `view` takes a `kit.Builder` and
returns a `kit.Screen` for the current frame. The result shows the title,
body, key hints and any layers together. The builder constructs elements.
The kit lays out and paints the returned screen. Search, Settings and the
[Counter and Tools examples](../kit/examples/tools) use it, and Search and
Settings draw the same pixels as before. Tested headless.

For example, a counter row returns an element. Counter puts that element
in its screen's body. An app that opens Counter can return the whole screen
unchanged. The app keeps the count between frames.

Existing views that use `ui.add` and return `void` can migrate gradually.
Both forms use the same layout and drawing code during the transition.
In C++, Rust and OCaml a view returns the binding's `Screen` in the same
way, and the binding gives it to the kit. The templates' catalogues still
draw their own frames.

Use the standard body spacing once. A screen can opt into edge-to-edge
layout. The builder exposes the current theme and status for reading. It
copies temporary text into the frame. Borrowing stable data is explicit.
Build a fresh element at each use. Reuse the state and the function that
creates the element. Every place that takes children takes one element,
an optional one, or a tuple, array or slice of them. A mistake, such as an
element from an earlier frame or one given a second parent, leaves that
part out and is reported once in a build with safety checks.

#### Input and layers

**Built: one owner for each press.** The runtime gives an app a key's repeats and its
release only after its press. So the Enter that opened an app, or a key held while another
program was in front, acts there only when it is pressed again. Leaving the front forgets
every key. A screen change inside an app hands the held keys over with `kit.HeldKeys`:
their repeats and release are dropped, and the screen that had them can end what they
started. A fresh press always counts, even when a release was lost. Lists, tabs and the app
switcher move while a key repeats, and open, close or go back only on a fresh press. They
leave keys with Ctrl or Alt to the app. Tested headless.

**Built in Zig: layers in order.** The body is painted first, then sheets,
popovers and open menus, then a dialog, then a notification, which waits
while a dialog is open. A dialog stands alone between the bars: the body
behind it is cleared to the background, since rows cut off around it only
clutter it and its question names what it asks about. The title bar and
the dialog's hints stay. A select opens its menu in a layer of its own,
under the field or over it where there is more room, scrolled to the
selected choice, so nothing later on the screen covers it. A clip cuts an
element's own drawing too, and a text field in a clipped pane is cut with
it while the candidates of a word show past the pane. Under a dialog, a
field shows no cursor or candidates. Tested headless, pixels included.

**The rules**, built as above. Follow each press until release or cancellation.
After system shortcuts, give the top active layer and its focused control
first use of the event. The input method handles composition keys and
releases before screen shortcuts. Re-evaluate focus after each event.
Cancel held gestures on focus loss. A key held across a screen change
cannot activate a second control.

Use a fresh press to open, accept, cancel, toggle or start work. Movement,
editing and continuous adjustments may repeat. A modal blocks the screen
behind it and restores the previous focus when closed. Notifications take
no keys. Keep the field within its clip. Its candidates can appear above
it while that field owns focus.

#### Keyboard hints

**Built.** The kit generates the hints on a screen from
the active key bindings by default. Search and the Counter and Tools
examples use them. Tested headless. A binding pairs a key with its action
and label. Changing the key updates the hint in the same place.

For example, Enter shows `start` when Stopwatch is paused and `pause` while
it is running. When a dialog takes input, its hints replace the screen's
until it closes. An app can override the presentation, for example to
combine two directions into `f/x select`. An override leaves the keys and
their actions unchanged. Search shows Page Up and Page Down as one
`fn+l/m page` hint in this way. Hints written by hand still work.

#### Default keys for controls

**Built.** Interactive controls supply their standard keys, repeat
behaviour and hints: `kit.SliderState`, `kit.StepperState`,
`kit.SwitchState`, `kit.CheckboxState`, `kit.ChoiceState`, text fields,
and lists and tabs. The screen or form forwards input to the focused
control. An app can override its bindings. A binding change updates both
the key and its hint. A label override changes only the hint. Tested
headless.

For example, a slider handles Z/C and the left and right arrows, and both
repeat while held. It applies its step and stays within its limits. It
reports `.changed` only when the value moves, `.used` at a limit and
`.ignored` for keys such as Esc or Ctrl+C, which the screen handles. The
app decides when to apply or save the value. A switch or a checkbox turns
over once for each press of Enter. A disabled control takes its keys,
changes nothing and offers no hint; the screen says why. Counter and
Inventory adjust their counts with a stepper.

#### Pages that turn as on Home

**Built on Dec 22, 2026; tested headless in Zig, C++, Rust and OCaml.** An app with pages can turn them
as [Home](#home) does: with `L` and `M`, with Fn+L and Fn+M (Page Up and Page Down), and round. The
developer turns it on, with `pages` in the state of tabs. The demo Page dots shows it, and
[Making apps](make-apps.md#pages) how to use it.

| Decision | Why |
| --- | --- |
| An option of `TabsState`, no new component | Pages and tabs are the same: one of a few is chosen. The state already goes round, has `wrap` to stop that, and gives hints |
| One option, `pages`, for the letters and for the held key | They belong together on Home. Two options would allow half of it, and each app would feel different |
| Off by default | `L` and `M` may have another job in an app. Nothing changes for apps that don't ask |
| A held key stops at the first and the last page, `Z` and `C` too. A new press goes round | So does Home. Nobody runs past the end. Tabs without `pages` still go round while a key is held |
| A second option, `typing`, as lists have it | Beside a text field the letters type. Then only the arrows, Page Up and Page Down turn, and the hints say `fn+l/m` |
| The hint `l/m page` comes after `z/c switch` | Both work, and Fn+H lists both, also when the bar has no room for one |
| The C interface got a function, `qubix_tabs_key_with`, and stays at revision 4 | New fields would change the layout of `qubix_tabs_state`. Then every app in C++, Rust and OCaml would need another revision for an option that it may not use |
| Home and All apps take the keys from the same function, `kit.pageForward` | `L` and `M` have one definition. How Home moves its selected tile stays its own |
| The app switcher stays as it is | It has no pages. `Z` and `C` go round there, also while held |

#### Focus in forms

**Built.** `kit.Form` declares its fields once, each a label and a
control, and keeps track of focus. With Volume and Brightness sliders, F/X
moves focus and Z/C adjusts only the focused slider. Focus stops at the
first and last field, and Tab goes round. The highlight and key hints
follow the same focus. If X and C arrive before the next redraw, C adjusts
Brightness immediately after X moves focus there. Two instances of a form
keep their own values and focus. Tested headless with the Preferences and
Contact examples.

The screen passes events to the form and handles any keys the form leaves
unused. The focused control gets every event first, releases too. In text
fields, plain letters still type and the arrows move focus. While a word
is spelled in Pinyin every key is the word's, so Esc drops the word and
only the next Esc is the screen's. Focus that moves drops a word half
spelled. Only the focused field shows its cursor and candidates. A field
the screen rejects gets focus and a frame in the highlight colour, and
the screen says why below the form. Custom screens, such as Inventory,
manage focus and route events themselves.

#### Reporting changes

**Built.** Controls report changes by returning typed events. A
form updates the value and returns the identity of the field that changed.
For example, a change to Brightness returns `.{ .changed = .brightness }`.
The screen reads the new value and decides what to apply or save. Moving
focus or pressing C at the maximum produces no value change. The screen
still returns a `kit.Action` to its parent. Tested headless.

#### Confirmation outcomes

**Built.** `kit.Confirmation` handles selection, activation and
cancellation. It returns `.pending` while the question is open,
`.cancelled` when the user cancels and `.confirmed` when the user
confirms. Each answer keeps its meaning if the buttons change places.
While open it takes every key, so nothing reaches the screen behind it. A
key held from before it opened, such as the Enter that opened it, gives
nothing until it is pressed again. Tested headless.

Each caller must name the initially selected answer. In Zig, the required
`default_choice` field takes `.cancel` or `.confirm`. Omitting it is a
compile error. The choice stays with the answer when the labels or their
order change. Esc gives the cancel answer, unless the caller names the
other one in `escape`; a held Esc from before the question still gives
nothing. The hints are `z/c move`, `ent choose` and Esc with the answer
it gives, such as `esc keep`.

For example, Counter keeps the question open while the user moves between
Keep and Reset. Counter sets `.default_choice = .cancel`, so Keep starts
selected. Keep or Esc closes the question without changing the count or
leaving Counter. Reset closes it and Counter sets the count to zero. The
screen owns that action. Existing apps keep their current initial selection
and key behaviour unless changed in a separate design decision. OS setup
uses it with Apply selected first. Files, Infrared, Tailscale, NFC, Store
and Recorder use it too, each with its earlier starting answer.

#### The password prompt

| It asks | Ctrl+P shows it | After a wrong password |
| --- | --- | --- |
| ![Installing Pocket Dice needs your password: account sample, a field with eight dots](pictures/store-password.png) | ![The same field with sample-1 in it, and the hint ctrl+p hide](pictures/store-password-shown.png) | ![An empty field, and under it: Wrong password. 2 tries left.](pictures/store-password-wrong.png) |

**Decided (Dec 21, 2026): a proper prompt, and no permanent sudo rule.** `sudo` runs a program as
root, the user who may change anything. No app runs as root as a whole. Only single steps do: `apt-get` in
the Store, the USB port of Keyboard and the overlay of NFC.

**Built.** `kit.Password` is one sheet for all of them, [Remove](#remove) and [Settings](#settings) too. The app first tries the step without a
question, as some systems need none and `sudo` remembers a password for some minutes. Only when
that is refused does the sheet open.

- It says what is about to happen, such as `Keyboard over USB needs your password`, and the
  account. The field shows a dot for each character. When there are more than fit, a number says
  how many more.
- **Ctrl+P shows the text, and hides it again** (decided by the owner on Dec 22, 2026; the key by the
  agent). On small keys a wrong letter is easy to type and hard to find among dots. It is a Ctrl key
  because every plain key types, Tab goes to the next field in a form, and Ctrl+S saves elsewhere.
  Each prompt starts with dots. OS setup has the same key for its passwords.
- The app switcher keeps no picture of an app whose prompt holds a password.
- Enter goes on and Esc cancels; then nothing has changed. The sheet has every key while it is
  open, and a key held from before gives nothing. The input method is off in it.
- The screen stays alive while `sudo` checks, which takes about two seconds for a wrong password.
- `Wrong password. 2 tries left.` lets the user type again. The third wrong one is the last: `Too
  many wrong passwords.` `This user may not use sudo.` and `This system has no sudo.` say that no
  password would help.
- When the app leaves the front, what was typed is gone and the sheet says `Type it again.`
- [What happens to the password](how-it-works.md#asking-for-the-password): it goes to `sudo` only, and is
  never kept.
- The emulator and other systems never ask.

Tested headless with a script in place of `sudo`, and with the real `sudo` and `apt` of Debian
trixie in a container: a step of a helper, an install and a removal. On the device: a wrong password,
cancelling, the right one for a look for updates, an installation and two removals, Ctrl+P, and an app switcher
without a picture of the prompt.

#### Navigation within an app

**Built.** Screens and apps return the same `kit.Action`.
`.back` leaves one screen. A parent handles it by returning to the
previous screen. At the root it exits the app. An explicit `.quit` exits the
whole app from any screen. A dialog can take Esc to close itself and return
`.none`, keeping the screen open. Settings goes back with Esc, and Tools in
the examples returns to its menu. Tested headless.

The app decides which work continues when a screen closes. For example,
Stopwatch can pause on Back while an app keeps recording a GPS track.
The app schedules any work that must continue and releases its resources.
The existing rules for [switching apps](#app-switcher) still apply.

**Built for a fixed menu.** A screen can run on its own or open from
a menu without changing the screen module. `kit.MenuApp` is a standard menu
built on `kit.Navigation`, and an app with a home of its own uses
`kit.Navigation` directly. Apps can still handle navigation themselves.
Tools in the examples is one declaration. Tested headless.

A menu opens one of a fixed set of screens. Back returns to the same menu
selection. Each entry keeps its own state, even when two entries use the
same screen type. Only the open screen gets keys, frames and time, so the
menu asks for no ticks. A key held across the change of screen gives the
new one nothing until it is pressed again.

Use the existing event loop, renderer and C callbacks. Keep deeper
history and background work in the app. If a helper would require
replacing those foundations, keep explicit routing for that case.

#### Layout and control refinements

**Decided.** Keep the current spacing and theme conventions.
Use the same available area for list drawing, scrolling and page movement.
Reserve room for fixed controls, hints and page dots before filling the rest.
Fit text by display cells and keep clipped content inside its bounds.
Open menus towards the available space and scroll long menus.

**Built in Zig: rows that fit.** A screen asks how many rows fit with
`kit.ui.rowsThatFit(kit.ui.roomLeft(&.{kit.ui.field_height}), row_height)`:
the room the content box leaves under a field, a screen gap away, in whole
rows. The list's `ListState.rows` takes the answer in one place, so
drawing, scrolling and paging agree before the screen is drawn. A part that
takes the rest of the room grows, and a fixed part below it, such as
Calculator's prompt, stays one gap above the hint bar. Parts one under the
other that need more height than their box are reported in a development
build. Calculator keeps its prompt in place with none to five lines of
history, and Search fits three results of 34 pixels under its query.
Tested headless.

**Built in Zig: dense content.** A scroll bar's thumb keeps at least 6
pixels and reaches both ends of its track, so 4 rows of 1,000 still show
where they are. A chart narrows the gap between bars until each keeps a
pixel; with more samples than columns, each column shows the lowest and
highest of its samples, a column of missing samples stays empty, and the
threshold is checked against every sample. A gap of 2 pixels fits 30 bars
without narrowing. The labels of guide lines have a column of their own, so
no bar covers one. A table keeps at least six
cells for its first column, ends a long name in `...`, and leaves out the
last columns that don't fit its width, so columns go in order of
importance. Tested headless with 1, 35, 36 and 128 samples, and tables of
312, 160, 100 and 40 pixels.

Add a disabled foreground role. For older themes, fall back to the readable
text colour for the current surface. Keep the disabled cue and reason.
Show focus and selection separately when both matter. Use the same
control state for drawing, keys, hints and feedback.

Keep storage bounded. Report the affected component and limit during
development and in headless checks. If a question cannot be drawn, cancel
it safely. A hidden question cannot accept a key.

**Built in Zig: states that read.** The disabled role replaces the
wallpaper colour for disabled text, icons and lines. A read-only field
shows its text without a cursor, its corners in the disabled colour. A
question can show an answer that can't be given: it keeps its place in the
disabled colour, framed rather than filled when selected, and Enter on it
keeps the question open with no `ent` hint. The C interface and the other
languages have the role too. Tested headless in both
themes, and it reads clearly on the device's display.

**Built in Zig: shared behaviour.** What several apps did each in their
own way is in the kit, with a test for each part. `kit.fit` cuts text to
a number of cells, keeping its start or its end and a suffix, for titles
and the names in Files, Editor, SSH, Store, Tailscale and the lock screen;
those that cut bytes could split a Chinese character before. A list's
state moves by a page, stops at the ends, starts again at the top when a
query changes and stays in view when the list gets shorter: Store's lists
and searches and Calculator's tools use it.

**Built in Zig: limits that say so.** Each fixed buffer of the kit, from
the elements of a frame to the keys followed at once, writes one line in
the log of a development build when it is full: which limit, its size, what
to do and on which screen. The frame draws what fits. A dialog always keeps
a layer of its own. A hint bar without room for every hint keeps the last,
usually Esc, leaves room for the page dots and says so. Tested headless just
below, at and above each limit.

## The emulator

![The gray skin with the orange theme, and the side panel in the same colours](pictures/panel-orange.png)

It looks like the device alone, with no window frame, because that is the best way to judge how
something will feel. Everything else is in a side panel that you open when you need it: skin, theme,
zoom, resolution, the simulated state of the device, the events, the latency and screenshots.

- The panel looks like the system: the same font, the same brackets, and the colours of the theme that is
  selected.
- The skins are vector graphics, so they are sharp at any zoom. The gray case is opaque.
  The translucent black case shows a faint circuit board around the display and between the keys.
- Stickers, key legends and the Fn and Sym layers match the real device, with the Qubix cube in place
  of the maker's logo.
- It is made for macOS and Linux first, and for Windows too.
- The panel lists Qubix OS and every app in `apps/` that has been built. Choosing one restarts
  the emulator with it and keeps the simulated device state.
- Recorded files for GPS and radio come later.

[What is emulated](how-it-works.md#what-is-emulated) explains how it works inside.

## Tools in the first version

Each tool has a first version; its section says what works and what is still planned. The
[design review](plan.md#design-review) tracks other candidates. The sketches show the design
from before. The list follows the
[core apps in step 6](plan.md#6-core-apps), then the
[network and hardware tools in step 7](plan.md#7-network-and-hardware-tools).

| Tool | What it does | Needs |
| --- | --- | --- |
| [Settings](#settings) | browse categories and choose the six [Quick Controls](#quick-access-to-settings) | |
| [Terminal](#terminal) | open the local interactive Linux shell | |
| [Calculator](#calculator) | scientific calculations, graphs, programmer tools and unit conversions | |
| [Files](#files) | browse, copy and move files, and open them in Editor | |
| [Text Editor](#text-editor) | edit several files, with syntax highlighting and crash recovery | |
| [App switcher](#app-switcher) | browse saved screens and resume an open app | |
| [Network](#network) | local connection details, addresses and nearby Wi-Fi channels | |
| [SSH](#ssh) | open a terminal session on another computer from a saved connection | |
| [Tailscale](#tailscale) | browse devices on the active network and switch between saved networks | Tailscale client |
| [Keyboard and mouse](#keyboard-and-mouse) | type and move the pointer on another computer | USB data cable or Bluetooth LE |
| [GPS](#gps-track-logging) | position, satellites, speed, and a saved track | [LoRa cap](device.md#caps) |
| [Satellites](#satellites) | the next passes, a live sky, what can be seen by eye, frequencies | a network, only to fetch orbits |
| [Aircraft](#aircraft) | aircraft nearby on a radar and in a list | USB receiver with an RTL2832U, `rtl-sdr` |
| [Radio](#radio) | FM broadcast, narrow FM and AM, with a spectrum | the same receiver and package |
| [LoRa messages](#lora-text-and-voice) | short texts and push-to-talk voice between two devices | [LoRa cap](device.md#caps) |
| [Sub-GHz listener](#sub-ghz-listener) | compare channels, follow a signal and save readings | [CC1101 cap](device.md#caps) |
| [NFC](#nfc) | read tags, share content and play local albums with music cards | [CC1101 cap](device.md#caps) |

The Sub-GHz listener receives only. NFC sharing uses the cap's separate
[NFC chip](device.md#caps).

### Settings

| Groups | Wireless | Networks |
| --- | --- | --- |
| ![Settings with its groups and a summary of each](pictures/settings.png) | ![Wireless with Networks selected and a line that says what it does](pictures/settings-wireless.png) | ![Networks with the connected one first, then a saved one and the others by signal](pictures/settings-networks.png) |

| Bluetooth devices | Power | Updates |
| --- | --- | --- |
| ![This device's name, whether others see it, and four devices](pictures/settings-devices.png) | ![Battery, EXT and Grove power, Restart and Turn off](pictures/settings-power.png) | ![Seven updates by name](pictures/settings-updates.png) |

**Built.** The `settings` tile opens ten groups. Each has a summary on the right, so the list answers
most questions without opening one.

| Group | What it has |
| --- | --- |
| Display | brightness, screen timeout, theme |
| Sound | volume, mute |
| Wireless | Wi-Fi, networks, Bluetooth, Bluetooth devices, airplane mode |
| Wired | Ethernet, ADB |
| Keys | key repeat, external keyboards |
| Power | battery, EXT power, Grove power, restart, turn off |
| Date and time | set by network, date and time, time zone |
| Quick Controls | the order of the eight controls |
| Device | about, storage, updates, licences |
| Launcher | [which one starts](#switching-the-default-launcher), opening the stock one |

`F/X` move and `Z/C` change a value in place, as before. A row with `>` opens a page with Enter, and Esc
comes back to the row. Under the rows, a setting with up to five choices shows them as a segmented
control, brightness and volume show a slider, and a row that opens something says what it is for.
Quick Controls shows all eight in dense rows, with a line under the six that Home shows, in the same
order as [Home's panel](#quick-access-to-settings). Pressing two row numbers swaps them.

**Networks** lists the connected network first, then the saved ones in range, the others by signal, and
the saved ones that are away. Enter joins, and asks for a password only when it is needed. Tab has the
rest: disconnect, forget, join a hidden network, look again. A new network that can't be joined is taken
away again, so a typing mistake leaves nothing behind. A network with a user name and a password for
each person, as in offices, needs `nmcli` in Terminal.

**Bluetooth devices** has this device's name, whether others can see it, and the devices. It looks for
new ones while it is open. Enter pairs and connects; if there is a code, both screens show it and you
compare them. Others see this device for three minutes at most, only while this page is open, and pairing
from their side needs your yes. Devices that send no name aren't listed: nobody could tell them apart.

**The clock** follows the network or is set by hand. The date and time open only when the network
doesn't set them. **Updates** looks for newer versions of Debian's packages, lists them, and installs
them after a question. An update goes on when you leave Settings.

| Decision (Dec 22, 2026) | Why |
| --- | --- |
| Nine groups in a list that scrolls, instead of a second level of menus | You go one level deep, as before, and each summary stays on the list |
| Radio is now called Wireless | The networks and devices belong there too, and Wired is its opposite |
| Tab opens the menu of a network or device | It is the key for the menu of a tile on Home |
| Networks and devices look for new ones by themselves | There is no extra key to learn |
| The password of a network shows while you type it | You type it once on small keys, and it is often on a label beside you |
| Restart, Turn off, Forget and turning ADB off ask first, and the answer that changes nothing is selected | They can't be undone from where you are |
| Wi-Fi off doesn't ask | It is one key in Quick Controls, and one key turns it on again |
| Settings has no way to rename the device or change the user | A name that `/etc/hosts` doesn't have makes every `sudo` wait and complain. OS setup will do it once, at the start |
| Battery calibration isn't there | It takes a whole day of charging, and a mistake makes the gauge worse |

**What acts on the device.** All switches do, at once. Settings and Quick Controls show what the device
has, not what was stored: at the start Qubix reads the levels, the radios and the power of the caps and
changes none. A level between two steps, such as 34%, shows as the nearest one and stays until you change
it. Airplane mode turns both radios off; turning one of them on ends it, and the other stays off.
What only the administrator may change asks for your password, see
[the password prompt](#the-password-prompt). A change that can't be saved says why, such as `Not saved: the
disk is full`.

On the device the kit repeats a held key after 400 ms, 30 times a second, while Key repeat is on; Esc, Tab
and the modifiers never repeat. Theme offers the two themes that come with Qubix; [your own
themes](#themes) from a folder are still planned.

Tested headless, with stand-ins for `nmcli`, BlueZ, `apt` and `sudo`. On the device (Dec 22, 2026) every
page was opened, and the networks, the battery, the storage, the time zones and the state of ADB were read.
**Not tried there yet:** joining and forgetting a network, turning a radio, the 5 V outputs or ADB off,
setting the clock, installing updates, and restarting. The look for updates worked, with the password. The [hardware tests](hardware-tests.md) have steps for them.

### External keyboards

**Built.** A keyboard that is plugged in over USB or connected over Bluetooth types in every app, official ones
included, beside the built-in one. The [user guide](user-guide.md#a-keyboard-over-usb-or-bluetooth) has its keys.

| Decision (Dec 22, 2026) | Why |
| --- | --- |
| It works as soon as it is there, and Settings, Keys has a switch | Someone who plugs in a keyboard expects it to type. The switch is for those who use it with a desktop on an HDMI screen |
| Its keys become those of the built-in keyboard | Apps need to know one keyboard only. Holding Esc, the lock and the switcher work in official apps too |
| The logo key is Fn | It is the key that no app uses, and it sits where Fn does. All of Fn's keys work with it |
| Letters stay letters: F, X, Z and C move, as on the device, and the arrows do too | A screen's hints stay true, whichever keyboard you use |
| The number pad always types digits | The arrows are beside it, so Num Lock would only be one more thing to get wrong |
| Qubix takes the keyboard for itself while it is on | Otherwise each key would also reach the console behind Qubix, where a login may wait |
| The US layout first | It is the layout of the built-in keyboard. Others need a table each and a choice in Settings |

Tested headless, and on the device (Dec 22, 2026) with a keyboard that Linux simulates: every symbol in Terminal,
Caps Lock and its light, the logo key, a key held while the keyboard goes away, the switch in Settings, and an official app.
**Not tried yet:** a real keyboard over USB or Bluetooth. The [hardware tests](hardware-tests.md#13-external-keyboards) have steps.

### Quick access to settings

| Quick Controls |
| --- |
| ![Six controls with brightness selected at 70%](pictures/quick.png) |

**Built.** D on Home opens the six Quick Controls in the saved order. Z/C change a value in
place and save it. As in [Settings](#settings), all of them act on the device at once. The
[orange keys](#orange-keys-for-sound-and-light) change the same three without the panel. Tested
headless.

[Home](#home) will offer two shortcuts to [Settings](#settings).

- Press `D` to open quick controls for frequent changes.
- Press Space to [search settings alongside apps](#settings-in-search). Selecting a setting opens its page directly.

![Sketch of the six default quick controls with brightness selected](pictures/sketch-quick.png)

Quick controls will show six rows at once. Press `F` or `X` to move up or down.
Press `Z` to turn a switch off or lower a value. Press `C` to turn it on or raise the value.
Esc returns to Home.

The default order is Wi-Fi, Bluetooth, airplane mode, mute, brightness and volume.
The two spare controls are EXT power and Grove power, the 5 V outputs for caps and for the Grove
port. Switching them still needs [hardware checks](device.md#to-check).

#### Customising Quick Controls

**Built** in [Settings](#settings). In Settings, all eight controls appear in one numbered list.
The first six rows appear in the Home `D` panel. A line separates them
from the two spares.

![The eight controls with Airplane picked for a swap](pictures/settings-order.png)

| Sketch · Pick Airplane | Sketch · Swap with EXT power |
| --- | --- |
| ![Eight controls with Airplane selected in row 3](pictures/sketch-quick-order.png) | ![Airplane marked Picked and EXT power highlighted in spare row 7](pictures/sketch-quick-swap.png) |

Press two row numbers to swap their controls. You can also move with `F/X`
and press Enter on each row. The first row stays marked **Picked** until
you choose the second or press Esc to cancel.

To try this in the [tour sketch](#explore-the-launcher), press `D` on Home
to inspect the six controls. Press Esc to return Home. Press Space, type
`quick` and press Enter to open all eight rows in Settings. Press `3`
to mark Airplane **Picked**, then `7` to move EXT power into the panel
and Airplane to the spares. Press `4` then `5` to exchange Mute and
Brightness. Swapping rows leaves every setting's value unchanged.

### Terminal

| 40 columns | Columns 26 to 65 of 80 | Pinyin |
| --- | --- | --- |
| ![Two-line prompts: qubix@cp0 and ~/term as blocks above each $, stty size, a failed cat with a status block of 1, and a pipeline being typed](pictures/terminal.png) | ![The panned mix.txt table with the pan bar below](pictures/terminal-wide.png) | ![echo 你好 with shijie being spelled and six candidates below it](pictures/terminal-pinyin.png) |

**Built: the first version.** The `terminal` tile runs `$SHELL` (else `/bin/sh`) on a
pseudoterminal in the home folder, with `TERM=xterm`. F6 switches between 40 columns with
wrapping and 80 columns, and F4 and F5 pan by five columns; the program is told the new
size. Ctrl+F4, Ctrl+F5 and Ctrl+F6 send those keys to the program instead. The other keys, a
tap of Esc and Ctrl+letters go to the program. Terminal keeps running in the background, so
jobs go on while another app is in front. The screen handles the escape sequences that
shells, `less`, `top` and `vi` use, and maps their colours to theme roles, as below. PgUp
and PgDn look back through 500 lines, as below. Shift+Tab goes to the program as back tab.
When `SHELL` names a program that can't run, `/bin/sh` runs with a prompt of its own and a
line above it says so. Terminal quits when the shell ends. Tested headless on macOS and
Linux, with the device build in an arm64 Linux container, and with bash on the device. While
a program asks for mouse reports, Alt+PgUp and Alt+PgDn turn its mouse wheel, as below. Tests
drive such programs through the pseudoterminal.

| Looking back |
| --- |
| ![A list of files that has left the screen, titled back 7/8, with hints for Fn+L and M and for Esc](pictures/terminal-scroll.png) |

**Built (Dec 21, 2026): looking back.** Once a line has left the screen, the hint bar names
`fn+l scroll`. PgUp and PgDn, which are Fn+L and Fn+M on the device, then move the view by a
page less one row. The title says how far back it is, as in `back 7/120`: 7 lines of the 120
kept. New output doesn't move the view. Esc returns to the newest line and does only that; a
key for the shell returns too, and is typed. A finished command's output scrolls the same
way before a key closes it. On the alternate screen, where `vi` and `less` run, both keys
are the program's, and the hint bar names only F6. A pager that stays on the main screen, as
`git log` starts `less`, doesn't get them: there Space and B turn its pages. Lines go into
the scrollback at 40 and 80 columns and after F6. `clear` empties it, as in xterm, and
Ctrl+L keeps it. Tested headless, with bash and `less` on macOS, and on the device on Dec 21, 2026, with `less` and `top` too.

**Decided (Dec 20, 2026): Alt+PgUp and Alt+PgDn are the wheel.** The device has no mouse.
When a program asks for mouse reports (modes 1000, 1002 or 1003), such as `less` or `vi`
with the mouse on, Alt+PgUp sends a wheel turn up and Alt+PgDn one down, at the cursor's
cell. The report is in the SGR form when the program asks for it (mode 1006), else in
xterm's first form. When the program stops asking, the keys look back through the
scrollback again, a whole page at a time.

**Built (Dec 21, 2026): paste.** Ctrl+V pastes the text of the clipboard that all apps share,
such as a line copied in [Editor](#text-editor). Each line end goes to the program as Enter does
(CR), so a pasted line runs in the shell, and control characters other than tabs are left out.
A program that asks for bracketed paste (mode 2004), as bash and `vi` do, gets the text between
`ESC[200~` and `ESC[201~` instead, with its line ends unchanged: it knows then that the text
wasn't typed, and bash waits for Enter before it runs any of it. An `ESC[201~` inside the text is
taken out, so a paste can't end early and run as typed commands. A program that reads slowly
gets a long paste in parts, without a pause in the app, and the next keys go after it. Ctrl+C
drops what it hasn't taken yet. While a
long one waits, another that doesn't fit is refused: `the last paste isn't done yet`. An empty
clipboard, or one that can't be read, says so in a notification until the next key. Fn+Ctrl+V
sends Ctrl+V itself to the program.

A program copies to the clipboard with the escape sequence OSC 52, also one on another computer
over [SSH](#ssh), up to the clipboard's 256 KiB. It can never read the clipboard: a request for
its text gets no answer. Tested headless on macOS and in an arm64 Linux container with programs
that ask for both kinds of paste and one that reads all 256 KiB late; not yet on the device.

**Built: Chinese.** Wide characters, such as Chinese, take two cells and draw with the
Chinese font. Emoji take two cells as well, as programs count them, and show as `?`.
Ctrl+Space switches the [input method](#simplified-chinese-input) between `EN` and `CN`, and
the title shows which, after the columns: `~/term 40 CN`. A word being spelled shows
underlined at the cursor with six candidates; the program sees none of it until a candidate
is chosen, and then gets the text as UTF-8. Esc drops the word first; the next Esc goes to
the program. Fn+Ctrl+Space sends Ctrl+Space itself to the program. A word half spelled is
dropped when Terminal leaves the front. The title has the kit's `title_room` of 22 cells:
the kit cuts a long title and keeps the columns and the language whole after it. A folder
keeps its end, so `~/projects/qubix/apps/terminal` shows as `...apps/terminal 40 EN`; a
program's own title, such as `vim notes.md`, keeps its start and ends in `~`. The bell is a
line in the highlight colour under the title bar. [SSH](#ssh) sessions run in Terminal, so
they get the same. Tested headless with a shell that reads `A你好B` typed this way.

**Decided (Dec 21, 2026): a prompt of two lines, in blocks.** It replaces the short prompt
of the same day, the folder's name and `$`, which left room for the command but dropped the
facts. Line 1 is a strip of filled blocks, each with a space on each side and no cell
between them: `user@host` on the main colour, the folder with `~` for home on the darker
block, then, only when they apply, a Python virtual environment's name, the number of
background jobs, and the last command's exit status when it is not 0, on the highlight
colour. Line 2 is `$ ` in the highlight colour, `#` for root, and the command, which so has
the whole width. There is no git branch. When line 1 is wider than the columns, `user@host`
goes first, then the folder keeps its end after `...`, from the last whole folder name that
fits, as in `~/.../qubix`; this is worked out at each prompt from `COLUMNS`, so it follows
F6. Every shell that Terminal starts looks the same: bash, the Fish profile, and starship
when it is installed.

**Built (Dec 21, 2026): the prompt of two lines.** Bash reads an rc file of Terminal's own,
`~/.local/state/qubix/terminal/bashrc` (`kit.paths.state`), written at each start from
[qubix.bash](../apps/terminal/src/qubix.bash): it runs the user's `~/.bashrc` when there is
one, then sets a `PROMPT_COMMAND` that builds `PS1` for the width, after the user's own
`PROMPT_COMMAND`, which it keeps and which still sees the last status. The text of the
blocks sits in variables that `PS1` names, so a folder's name is never read as prompt code.
The [Fish profile](#optional-fish-profile) draws the same blocks. zsh gets the prompt in
`PS1` in the environment, where its start files, such as macOS's `/etc/zshrc`, may set
another: from `PS1` alone zsh can't drop a block or see a virtual environment, so its line 1
is cut at the start when it is too wide, which drops `user@host` first and keeps the
folder's end. Other POSIX shells show the whole folder on the darker block above `$`. The
user's files are never changed. A title of the form `user@host: path` or `user@host:path`,
as shells set it, shows as the path alone, so it reads `~/projects 40 EN`; other titles stay
as the program sets them, and a command that Terminal runs for another app keeps its own
title. Tested headless on macOS with bash 3.2 and a `~/.bashrc` that sets a long prompt, a
failing command, a narrow folder, a virtual environment and a background job, and with fish
4.9 and starship 1.27. On the device, bash showed the strip, a cut folder and a failure's
block on Dec 21, 2026; zsh and starship did too.

**Built: starship.** Beside the rc file Terminal writes a preset for
[starship](https://starship.rs/), `~/.local/state/qubix/terminal/starship.toml`, from
[starship.toml](../apps/terminal/src/starship.toml). When `starship` is in `PATH`, after the
user's `~/.bashrc` for bash, Terminal's bash and Fish profile point `STARSHIP_CONFIG` at it
and start starship, which then draws the same two lines and colours. Ten common
languages, such as C, Rust, Node.js, OCaml and Zig, get blocks of their own on the
virtual environment's colour, with ASCII symbols, since the font draws ASCII; starship's
other modules follow in its own style. starship cuts the folder by its number of names, not
by the width, and keeps `user@host`.

**Built: background colours and the seam.** Background colours follow the text colours'
roles: red, yellow and magenta, and their bright forms, the highlight colour; green and cyan
the icon colour; blue the main colour; bright black the wallpaper colour; white the name
colour. Black stays the screen's own. Default text on them stays readable: text-on-main on
main, the name colour on the wallpaper colour, and the background colour on the others, each
at a contrast of at least 4.5 in both themes. Text in another colour with the role of its
background, such as yellow on red, gets the same colour as default text. Where two different
background colours meet, the last pixel of the left cell stays the screen's own, so coloured
blocks side by side, as in the prompt, read as separate blocks without a cell between them.
This helps every program's coloured runs.

Terminal opens the current user's configured interactive shell on the
CardputerZero. Use installed Linux commands, scripts, pipes, redirection and job
control with the user's normal permissions. [SSH](#ssh) opens a remote session.

| Sketch · Local shell at 40 columns | Sketch · Columns 26 to 65 of an 80-column report |
| --- | --- |
| ![Shell prompt with a pipeline that counts two lines](pictures/sketch-terminal.png) | ![Panned view of the track names and levels in mix.txt](pictures/sketch-terminal-wide.png) |

Start at 40 columns with long lines wrapping. Press F6 (Fn + 6) to switch to 80
columns at the same font size. Use F4 and F5 to pan left and right. The title
shows the visible columns. F6 returns to 40 columns without restarting the shell.

Connect the shell through a pseudoterminal (PTY), the Linux interface that lets
interactive programs use Terminal like a physical terminal. Report width changes
to the running program. Panning only moves the view. Pass letters, arrow keys,
Tab, a tap of Esc and control keys through to the shell or foreground program
unless [text input](#simplified-chinese-input) consumes them. Keep a way
to send reserved shortcuts, including `Ctrl+Space`, to the program.
Programs must also be able to receive the function keys used for the view.

#### Optional Fish profile

| Fish |
| --- |
| ![A failed cat, then a dimmed suggestion for git log](pictures/terminal-fish.png) |

**Built.** A line `profile fish` in `~/.config/qubix/terminal.conf` starts fish with a
Qubix configuration of its own; the user's fish configuration and login shell stay
untouched. Its prompt has the two lines of [Terminal's prompt](#terminal), with the same
blocks, colours and cutting; with starship installed, starship draws them from Terminal's
preset. Without fish, Terminal says so once and starts the usual shell. Tested with fish
4.9 on macOS.

Terminal will use the user's configured shell by default. Choose the Qubix
profile to start an interactive [Fish](https://fishshell.com/docs/current/interactive.html)
session. Keep the profile local to Terminal. Leave the login shell and the
user's existing shell configuration untouched.

A failed command shows its status in a block on the prompt's first line, and `$ ` leaves 38
of 40 columns for input. Use the active theme for syntax highlighting
and dim the suggested continuation. Press Right to accept a suggestion or
Tab for completions. Enter runs the command.

### Calculator

| History | Searchable tools | Graph |
| --- | --- | --- |
| ![A defined function, a bitwise and, a data size conversion and an error, with a plot typed at the prompt](pictures/calculator.png) | ![The search field and the first five tools with their examples](pictures/calculator-tools.png) | ![The square function traced at x = 2, y = 4](pictures/calculator-graph.png) |

**Built.** The `calculator` tile on the page of tools opens it. Expressions,
functions, variables, your own functions, degrees and radians, the editable history, the
searchable tools, complex numbers, graphs, programming and units all work as described
below. The screens use the kit's layout: the prompt and the tools' search are the kit's
text field, so Ctrl+Space switches them to Pinyin as in every other field. Tested headless:
unit tests of the parser, the units table, complex arithmetic, bits and the graph's cursor
after tracing, panning and zooming, and screen tests in both themes. Opened on the device on
Dec 21, 2026.

Type an expression and press Enter. Continue with the result or recall an earlier calculation
from the history, edit it and run it again. Store values in variables and define functions
to reuse a formula. For example, define `square(x) = x^2` and enter `square(12)` to get `144`.

Press Tab at the prompt to search tools by name or example. Type `plot`, then press
Enter to insert `plot(square(x))`. Edit the expression or press Enter again to run it.
Esc closes the list and keeps the draft. Typed expressions and ones inserted from
the list share one history.

- **Scientific.** Use powers, roots, logarithms, trigonometry and mathematical constants.
  Choose degrees or radians for angles.
- **Complex numbers.** Use `i` or `j` for the imaginary unit. Work in rectangular form
  (real and imaginary parts) or polar form (magnitude and angle).
- **Graphs.** Plot a real-valued function, including one you defined. Use the keyboard to pan,
  zoom, set the visible range and move a cursor along the curve to read its coordinates.
- **Programming.** Convert integers between binary, octal, decimal and hexadecimal.
  Use bitwise operations and shifts to work with individual bits.
- **Units.** Convert physical quantities and data sizes. Support engineering prefixes such as
  kilo and mega, and distinguish decimal and binary units such as MB and MiB.

#### How Calculator writes things

These details follow from the design and the sketches. A result can always be typed again.

- **History.** Four rows of the kit's list, each with the line on the left and its result
  on the right, such as `32768 KiB` or `defined square`. A mistake is named in the
  highlight colour, such as `? units don't match`. A long line ends in `...` before its
  result. The title shows both modes and the input language, as `calc rad real EN`, so a
  result is never a surprise. The graph's title shows the angle unit too.
- **Tools.** Tab opens a search field over five compact rows. The search ignores case and
  matches names and examples. Fn+F and Fn+X choose, because letters type. Enter puts the
  example into the prompt at the cursor; Tab or Esc closes the list. The empty search lists
  one tool of each kind first.
- **Numbers.** Ten digits. In degrees `sin(180)` is 0 and `tan(90)` says `? division by zero`.
  A number too large to hold says `? too large`.
- **Complex numbers.** `3 + 4i`, `2j` and `4i^2` (which is -4). A result is written `3 + 4i`;
  a part ten digits smaller than the other shows as 0, so `e^(i*pi)` is `-1`. `polar(3+4i)`
  writes `5 ang 53.13010235`, and `r ang a` enters that form, with the angle in the current
  unit. `abs`, `arg`, `re`, `im` and `conj` take a number apart. Complex results come only
  from a number written with i or j, or in the complex mode. `real`, the mode at start,
  keeps a mistake in a real formula visible: `sqrt(-4)` has no real result, while
  `sqrt(-4 + 0i)` is `2i`. `cplx` tries such an input again as complex: `sqrt(-4)` is
  `2i`, `ln(-1)` is `3.141592654i` and `asin(2)` is `1.570796327 + 1.316957897i`. Like
  `deg` and `rad`, the mode lasts until Calculator quits. A value with units stays real.
- **Graphs.** `plot(f(x))` draws x from -5 to 5 and fits y to the curve, with a tenth more
  above and below. `plot(f(x), -2, 2)` sets the x range and `plot(f(x), -2, 2, 0, 4)` both.
  Z and C move the cursor a fifth of a grid square, so x stays round; past an edge the
  view follows. A steep curve is joined, and the parts beside an asymptote, as of `tan(x)`, or
  a jump aren't. F and X zoom in and out by two around the cursor. Fn with Z, C, F and X
  pans a quarter of the view. The line above shows the function and the cursor's `x` and
  `y`, or `no real y`. Grid lines are 1, 2 or 5 times a power of ten apart.
- **Programming.** `0xFF`, `0b1010` and `0o17` are whole numbers; `hex(144)`, `bin(10)` and
  `oct(64)` write one in that base. `&`, `|`, `xor`, `~`, `<<` and `>>` bind as in C, so
  `1 << 2 + 1` is 8. Bits work on whole numbers below 2^53, which are exact and show every
  digit; a negative
  result keeps its sign, as `hex(-1)` is `-0x1`. A width of 1 to 53 bits writes a number
  as a program stores it, in two's complement and with every digit: `hex(-1, 32)` is
  `0xFFFFFFFF` and `bin(5, 8)` is `0b00000101`. A width takes -128 to 255 in 8 bits and
  says `? doesn't fit the width` beyond. It stops at 53 bits so the result can be typed
  again.
- **Units.** A unit follows a number or a bracket: `5 km`, `9.81 m/s^2`, `(1 + 2) m`. `to`
  converts: `5 km to mi`. Without it a result is in base units (`m kg s A K mol B`) or the
  named unit that matches (`N J W Pa Hz C V ohm`). The prefixes are `P T G M k c m u n p`,
  with `u` for micro. Data has `bit` and `B`, with `kB` and `MB` in thousands and `KiB` and
  `MiB` in 1024s. Also `in ft yd mi`, `t lb oz`, `min h d`, `L`, `eV Wh cal`, `bar atm
  psi`. `degC` and `degF` start from their own zero, so they only convert: `20 degC to
  degF` is `68 degF`, and `20 degC + 5 degC` is refused.

### Files

![The sample home folder: two folders, then two files with their sizes](pictures/files.png)

**Built: the first version, on the kit's [layout](#layout-and-components).** The `files`
tile opens the home folder (`QUBIX_HOME`, else `HOME`), shown as `~/`. Folders come first,
then files, each in alphabetical order, with sizes on the right. F/X move, Z/C move a page
and Enter opens a folder or opens a file in [Editor](#text-editor). Esc goes up with the
folder you came from selected, and quits in the home folder. `.` shows hidden entries. Each
folder keeps its selection while you browse, and the folder is read again when Editor quits,
so a saved file shows its new size, and when Files is back in front. A held key moves, but opens,
goes up and shows hidden entries only once, and the key that opened a form types nothing in it.
Tab shows a second set of keys: n makes a file, m a
folder, r renames and d deletes after asking. The name field is the kit's text field, so
Ctrl+Space types names in [Pinyin](#simplified-chinese-input), such as `A你好B`. Nothing
outside the home folder can be deleted. Tested headless with `apps/files/sample` and
temporary folders, in both themes, and through the system as the emulator runs it. Making,
opening and renaming were tried on the device on Dec 21, 2026. Copying and moving are built
too, [as below](#copy-and-move), and haven't been tried there.

| Rename | Delete |
| --- | --- |
| ![Renaming notes.md to ideas.md, with EN in the title](pictures/files-rename.png) | ![The question before deleting notes.md, with Delete focused](pictures/files-delete.png) |

The details of the screens:

- The title is the whole folder, with home as `~`. The title bar cuts a long one at its
  start, so the folder's own name shows: `~/projects/qubix/apps/files/src/` shows as
  `...bix/apps/files/src/`. A form shows the folder or the name whole beside `In` or
  `Current name`, and ends a long one in `...`.
- The list has compact rows, seven at a time, as many as the content box holds. A name too
  long for its row ends in `~`, and a folder keeps its `/`. An entry that can't be read says
  `no access` where a file's size goes. A folder with more than 2048 entries lists that many and
  says so, such as `Only 2048 of 2050 entries fit here`.
- Why a key did nothing, such as `Editor isn't installed`, shows as a notification over the
  top of the list until the next key. In a form, why a name can't be used shows under the
  field, and the form stays open.
- Delete asks with `kit.Confirmation` over the list. Delete starts selected, so d and Enter
  delete; Z/C move to Keep, and Esc always keeps the entry. A held d answers nothing. For a
  link the question says that only the link goes, and that what it points to stays.
- The title of a form shows the input language, such as `files / rename EN`. The field keeps
  its language from one form to the next.

#### Copy and move

| The name is taken | A copy that takes a while |
| --- | --- |
| ![This name is taken: notes.md in ~/projects/, with Keep both, as notes 2.md selected above Replace and Don't paste](pictures/files-paste.png) | ![Copying photos to ~/projects/: a bar, 41 M of 118 M, 12 of 30 files and folders](pictures/files-copying.png) |

**Built (Dec 22, 2026).** Ctrl+C or Ctrl+X takes the selected file or
folder, and Ctrl+V pastes it into the folder in view. After Ctrl+C the entry can be pasted again
elsewhere; after Ctrl+X it moves once. Nothing changes before Ctrl+V. For example, select
`notes.md`, press Ctrl+X, open `projects` and press Ctrl+V.

Decided, each with its reason:

- **The keys are those of Editor.** X and C alone already browse. Tab goes through three sets of
  hints: browse, change, copy. Once an entry is taken, the first set shows `^v paste` or `^v move`,
  the next step.
- **One entry at a time**, as Rename and Delete have it. Choosing several is planned.
- **Files keeps what it took to itself.** The clipboard that all apps share holds text, and a
  Ctrl+C here doesn't replace a text that Editor copied.
- **A taken name asks.** Keep both starts selected, since it loses nothing. Replace says when a
  whole folder would go: it replaces the folder and doesn't mix the two. It isn't offered for the
  entry itself or for a folder that has the entry inside, as that would delete both.
- **A name shows only when the copy is whole.** Until then it has a hidden name in the same
  folder. An entry that is replaced stays until that moment, and the original of a move until the
  disk has the copy. So a full disk, a missing right, a cancel or a crash loses nothing.
- **A link is copied as a link**, as Delete treats it. A link that names its target from its own
  folder may point to nothing in another one.
- **Nothing leaves the home folder.** Through a link that leads out of it, an entry can be copied
  in, which changes nothing there, but not cut, and nothing can be pasted there.
- **A paste has the screen to itself** after 0.3 seconds, with a bar and `esc cancel`. Browsing
  meanwhile could rename or delete what is being copied. It goes on while another app is in front,
  so Files now works in the background. Closing Files cancels it.
- **What isn't a file, a folder or a link**, such as a pipe, stops the paste and is named.

Tested headless: on macOS, and on Debian 13 in a container as a normal user, with a second file
system of 8 MB for a move across file systems and for a disk that fills up. On the device a file of 300 MB was
copied while Calculator was in front, cancelled halfway, and moved beside one of the same name. A USB stick
hasn't been tried there.

### Text Editor

| View | Edit | Find | Pinyin |
| --- | --- | --- | --- |
| ![main.zig in View with line 5 selected](pictures/editor.png) | ![The same line in Edit with the cursor after the semicolon](pictures/editor-edit.png) | ![Find square with the third of three matches selected](pictures/editor-find.png) | ![nihao spelled after the semicolon, with six candidates above the line](pictures/editor-pinyin.png) |

**Built: the first version, on the kit's [layout](#layout-and-components).** The `editor` tile on the page of code opens
`notes.md` in the home folder; Files opens any file. Each file on the command line gets a
tab, and Ctrl+Tab switches between them. View and Edit work as described below. Ctrl+S
saves atomically and keeps the original if the save fails. A read-only file isn't replaced:
the save says `no permission`. Files with CRLF line ends keep them, and one with both kinds
keeps each, with a box for the CR. Ctrl+Z and Ctrl+Y undo and redo,
Ctrl+F finds, ignoring case unless the query has a capital, and Ctrl+G jumps to a line. Zig,
C, C++, Rust, OCaml, Python, shell, Markdown, JSON, TOML and YAML are highlighted. Esc in
View warns once about unsaved changes. Files over 256 KiB and binary files are refused.
Ctrl+H in Find replaces one match or, with Ctrl+A, all of them. Ctrl+M sets a mark for a
selection, and Ctrl+X, Ctrl+C and Ctrl+V cut, copy and paste, with the clipboard that all apps
share, as below. The bracket at the cursor and
its partner are highlighted. Unsaved documents are kept as drafts in
`~/.local/state/qubix/editor`, and after a crash Editor offers to recover them; a save that
fails because the disk is full keeps both the file and the draft. Closing Editor in the
[app switcher](#app-switcher) keeps the drafts too: a draft is written three seconds after
the last change, and at once when Editor leaves the front. Line numbers show on the left,
and a new line starts with the indentation of the line before, also after a blank line;
after `{`, `(`, `[` or `:` it goes one level deeper, and a closing bracket moves its line
back. Ctrl+Space switches Edit, Find and Replace between English and
[Pinyin](#simplified-chinese-input), so `A你好B` goes into the document as UTF-8. A Chinese
character takes two columns and moves as one; a character the font doesn't have shows as a
box. Tested headless in both themes, and through the system as the emulator runs it; not
yet on the device.

The tile says **editor**. Files open in **View**.
The title and key hints show the current mode.

| Sketch · View | Sketch · Edit | Sketch · Find |
| --- | --- | --- |
| ![View mode with F X Z C for movement and Enter to edit](pictures/sketch-editor-view.png) | ![Edit mode with a modified Zig file and a second tab for notes](pictures/sketch-editor.png) | ![Find with the second occurrence of square highlighted](pictures/sketch-find.png) |

- In View, `F/X` moves up and down and `Z/C` moves left and right. Press
  Enter to edit at the cursor. Esc goes back.
- In Edit, letters type text. Hold Fn with the same four keys to move.
  Esc returns to View and keeps unsaved changes. If a [Pinyin
  composition](#simplified-chinese-input) is active, Esc cancels it first.
- Open documents from Files. `Ctrl+Tab` switches documents and preserves each
  cursor position and draft. Tab indents in Edit. `Ctrl+S` saves and `Ctrl+F` finds text.
- Select, cut, copy and paste. Undo and redo changes. Find and replace text in the current file.
- Show line numbers, jump to a line, indent automatically and highlight matching brackets.
- Indent automatically. Enter keeps the indentation of the line above. It adds one level,
  the width of a Tab, when the line before the cursor ends in `{`, `(`, `[` or `:`. Spaces
  at the end don't count. Typing `}`, `)` or `]` on a line with only spaces before the cursor
  moves the line back one level, never past column 0, then types the bracket. One undo takes
  back the bracket and its change of indentation. A word spelled in Pinyin never indents:
  its Enter only keeps the letters.
- For example, in a Zig file type `fn main() {` and Enter: the cursor is at column 4. Type
  `return;` and Enter: still column 4. Type `}`: the line is `}` at column 0. In Python,
  Enter after `if x:` indents the next line too.
- Highlight syntax, starting with Zig, C, C++, Rust, OCaml, Python, shell scripts, Markdown,
  JSON, TOML and YAML.
- Warn before discarding edits. Keep the original file intact if a save fails. Recover unsaved
  edits after a crash.

Folder-wide search, a project browser and a view that compares file versions are outside
the first release.

The details of the screens:

- The tabs are the kit's tabs for documents: up to three, around the current one, with page
  dots when more are open. A name too long for its tab ends in `~`, and `*` marks unsaved
  changes.
- The text is Editor's own drawing, in rows of 16 pixels: six in View and Edit, five with
  the field of Find or Go to line, and three in Replace, which shows the query above the
  replacement. The count of matches, or `of 7` for the lines, stands beside the field.
- Messages, the warning about unsaved changes and the question about a draft show as a
  notification over the tabs, and the hint bar shows the keys that answer.
- What Editor cuts or copies goes on the clipboard that all apps share, so it pastes in
  [Terminal](#terminal) too. Without a selection it is the whole line, and pasted in Editor that
  goes above the cursor's line. Text that another app copied goes in at the cursor: its line ends
  become the file's, and control characters other than tabs are left out. What the clipboard
  refuses, such as text that isn't UTF-8, says `copied here only` with the reason, and still
  pastes in Editor.
- In Edit, the word being spelled is underlined at the cursor and the rest of the line moves
  right to make room; the candidates show beside it, above the line when there is no room
  below. Esc cancels the word first, and while a word is spelled no shortcut acts.
- Edit, Find and Replace each keep their own input language, shown in the title, such as
  `editor / edit CN`. Go to line takes digits only and stays in English.

### App switcher

| Calculator between Settings and GPS | GPS, running in the background |
| --- | --- |
| ![The strip with Calculator in the centre, second of three, and 12 MB](pictures/switcher.png) | ![GPS third of three, recording, with running and 16 MB below](pictures/switcher-running.png) |

**Built.** Fn+Tab opens a strip of the open apps with each one's last screen, its name, the
file or setting it was opened with, and its memory use on Linux. Z/C browse and wrap,
Enter resumes and Esc returns. Backspace, the Del key, closes the selected app: it quits
as when it reaches the end of its input, so Editor keeps its unsaved work as a draft, and
it is killed if it takes longer than a second. The next app takes its place in the strip,
or the one before when it was last, and closing the last app leaves the switcher for Home.
An app that works in the background, such as GPS while it records, is marked
**running** next to its memory, and its screen is the last one it showed. Apps can't report
a task such as "recording" yet. Tested headless, also through the system with GPS behind
Editor; memory isn't shown on macOS.

Use the switcher to return to an app you already opened.
For example, start a GPS recording and open Editor while GPS records in
the background. There is no list of favourites to set up.

Hold Fn and tap Tab to open the switcher. Release both keys.
Try it in the [tour](how-it-works.md#browser-catalogue) using the
**Fn+Tab** button if the computer intercepts the keys.

The strip opens on the current app. Press `Z` or `C` to move through a
horizontal strip of saved screens. The last and first apps are neighbours.
Show the selected screen in the centre with part of each neighbour visible.
The title shows its position and the number of open apps. Below the
preview, show the app name, current task and memory use.

| Sketch · Editor with unsaved changes | Sketch · GPS selected |
| --- | --- |
| ![Editor selected first of six with main.zig modified and 18 MB shown](pictures/sketch-switch-editor.png) | ![GPS selected fifth of six with recording status and 16 MB shown](pictures/sketch-switch-gps.png) |

Enter resumes the selected app. Esc returns to the app you came from.
From Editor press `Z` once to wrap to Settings, then again to reach GPS.
Enter resumes GPS. To cancel instead, press Esc before confirming.
You return to the same cursor and unsaved draft in Editor.
To close an app you no longer need, select it and press Backspace (Del). From Editor,
`Z` then Backspace closes Settings, and GPS takes its place.

Use each app's last saved screen as its preview.
The memory readings in these sketches are examples.

### Network, SSH and Tailscale

Each has its own tile on the first page of [Home](#home). [Keyboard and mouse](#keyboard-and-mouse) is on the second.

#### Network

![Network with Wi-Fi selected and Ethernet carrying the default route](pictures/network.png)

**Built.** The `network` tile opens the IP panel below, read from `/sys/class/net` and
`/proc/net` every two seconds. The connections are a list of the kit with compact rows, so
that two of them and the details below fit; page dots show where a longer list is. The star
follows the default route while the selection stays on its connection. A link that goes
down clears its address, mask and gateway, and without a default route the details say
`No route`. The link row shows the Wi-Fi channel, from the scan of the
[channel chart](#wi-fi-channels), and the signal in dBm.
`QUBIX_LINUX_ROOT=apps/network/sample` shows simulated files in the emulator. Tested
headless with simulated files, with links going down and coming back, and in a Linux container
with two links on one network and a tunnel, where each shows its own address. The connection and the scan were
checked on the device on Dec 21, 2026.

The IP panel in Network shows the CardputerZero's local Wi-Fi and
Ethernet addresses together. Use `F/X` to select a connection. Its network mask,
gateway and link status appear below the list. Wi-Fi also shows the channel and
signal strength. The list scrolls if there are more connections.

| Sketch · Wi-Fi selected | Sketch · Wi-Fi disconnected |
| --- | --- |
| ![Wi-Fi and Ethernet with Wi-Fi details below the list](pictures/sketch-network-ip.png) | ![The star moves to Ethernet while Wi-Fi stays selected and its old values clear](pictures/sketch-network-link-down.png) |

The sketches mask addresses with `x`. A star marks the default route, the
connection normally used to reach other networks. If the route changes, move
the star and keep the selection. When a link goes down, clear its address,
mask and gateway. If there is no default route, remove the star and show
`No route`.

##### Wi-Fi channels

| 2.4 GHz |
| --- |
| ![Networks per channel with channel 6 selected: five networks, strongest at -52 dBm](pictures/wifi-channels.png) |

**Built.** Enter on the IP panel opens the chart. Every 10 s it asks `iw dev <interface> scan`,
which may need root, then `nmcli`, which scans for a normal user, and last `iw … scan dump`,
which only knows what was scanned before. `iw` gives the signal in dBm. `nmcli` gives a
percentage, so the chart then shows `87%` and never converts it. When nothing can scan, a note
says why in place of the chart. `QUBIX_WIFI_SCAN`, or `iw-scan.txt` in the simulated root, is
read instead of scanning. 2.4 GHz shows channels 1 to 13 and 5 GHz 36 to 165. Tested with a
sample scan and with simulated `iw` and `nmcli` commands; the `nmcli` scan is not yet tested on
the device. The stock image has `iw`; the Wi-Fi is
[2.4 GHz only](device.md#official), so the 5 GHz chart stays empty there.

Keep a chart of the band visible above the selected channel's
details. Use `Z/C` to change channel and `B` to switch bands. Each bar counts
networks on that channel. The count and strongest signal update
together below the chart. Show zero and a dash when the channel is empty.
Network counts alone do not measure traffic or interference.

![Sketch of the Wi-Fi channel chart with five simulated networks on channel 6 and a strongest signal of −52 dBm](pictures/sketch-network-channels.png)

#### SSH

| Saved connections |
| --- |
| ![Workshop and Media pinned above the alphabetical list, Media selected](pictures/ssh.png) |

**Built.** The list comes from `~/.ssh/config`: pins first, in the order they were pinned,
then the rest alphabetically. Pins are saved in `~/.config/qubix/ssh-pins`. Enter opens
[Terminal](#terminal) with `ssh <host>`. Each row shows the user, the host and a port other
than 22. The title shows the place in the list, such as `2/8`, and a short message, such as
a pin that couldn't be saved, shows as a notification over the top. The configuration is read
again when SSH is back in front. One that can't be read says so, apart from one that is missing.
The list holds 128 connections and says when there are more. `Include` lines aren't followed
yet. Tested headless with a sample configuration; not yet with a real server.

SSH is an outbound client. It opens a shell on another computer
without enabling incoming SSH access to the CardputerZero.

![Sketch of saved SSH connections with two pinned entries above the alphabetical list](pictures/sketch-ssh-saved.png)

Use `F/X` to select a saved connection and Enter to open it. Press `P` to pin
or unpin the selected connection. Show pins first, followed by the remaining
entries in alphabetical order. Keep the same connection selected when it moves,
show it only once and remember pins between launches. While the remote shell
is open, typing `p` sends it to the shell.

#### Tailscale

| Devices | Details |
| --- | --- |
| ![Four devices, three online, with their paths and times](pictures/tailscale.png) | ![nas went from relay at 42 ms to direct at 9 ms](pictures/tailscale-details.png) |

**Built.** The app reads `tailscale status --json`, checks devices with `tailscale ping`,
lists saved networks with `tailscale switch --list` and switches with `tailscale switch`,
all in the background. Enter opens a device's details, where P checks it and the last six
checks stay in the chart. S opens SSH in Terminal. An offline device shows no live readings,
and P and S say that it is offline instead. T lists the saved networks with the active one
marked. The question before a switch is a `kit.Confirmation` with Cancel and Switch;
Switch starts selected, Z/C move and Esc cancels. When the list is read again meanwhile, the
question keeps its network, or closes if that network is gone. While a note stands in for the
devices, only T and Esc act, and without the `tailscale` program only Esc. The list holds 128
devices; in a larger tailnet the ones that are online go first. `QUBIX_TAILSCALE_SAMPLE` shows
a sample tailnet. Tested headless with samples in the commands' formats; not yet against a real
tailnet on the device.

Tailscale opens on the devices in the active Tailscale network, called a *tailnet*.
The [Linux client](https://tailscale.com/docs/features/client/fast-user-switching)
can remember several accounts and uses one tailnet at a time.

| Sketch · Tailscale opens here | Sketch · Saved networks |
| --- | --- |
| ![Devices on the active tailnet, with connection paths and latency](pictures/sketch-tailscale-devices.png) | ![Saved networks with the active one marked and a different one selected](pictures/sketch-tailscale-networks.png) |

Press Enter for device details or `S` to open an outbound [SSH](#ssh) session to the selected
online device. Press `T` to list saved networks. The active one is marked.

Choosing another network asks for confirmation because switching can interrupt existing
connections. Enter confirms and shows the new network's devices. Esc cancels the switch.
Only a fresh press of Enter answers: the Enter held to choose the network can't switch too.
A held key moves the selection, but opens, answers and leaves only once.

![The question before switching to lab.example, with Switch focused](pictures/tailscale-switch.png)

On an online device's details screen, press `P` to check the connection.
Keep the current and previous path and round-trip time above a chart of
the last six checks for that device. Taller bars mean longer times.
Highlight the newest reading on the right. When a device goes offline,
clear its live readings and disable ping and SSH.

![Sketch of device details showing a direct connection at 9 ms after a relayed connection at 42 ms](pictures/sketch-tailscale-history.png)

### Keyboard and mouse

| Devices | Slides |
| --- | --- |
| ![USB cable, Bluetooth LE and a saved laptop](pictures/keyboard.png) | ![Countdown with two minutes left of a ten-minute talk](pictures/keyboard-slides.png) |

**Built: USB and [Bluetooth LE](#bluetooth-le), on the kit's layout.** Neither has worked on the device
yet: USB failed in a first try, and Bluetooth LE hasn't been tried there. Devices lists the USB cable,
Bluetooth LE pairing and the saved computers, which reconnect from the list; S sets a computer's system,
which changes only the label of the system key, and D forgets a computer. USB shows the warning about the hub and
Ethernet while it waits for the cable. All five modes, the Modes list, macros
and the macro form work against a simulated computer that records every report. The tests
run each mode over USB and over Bluetooth LE, and check that every report reaches the
computer of the session. The macro form uses the kit's text field, so Ctrl+Space spells
Pinyin in Name and Text, and no key typed in the form reaches the computer. The USB gadget,
the kernel's side of a USB device, is written but no session has worked on the device yet. In a
first try, started by hand as root, a computer took the keyboard and the mouse, but only after
the cable was plugged in again, and the way back failed. Both are changed since then and still
to try. It is set up when a
USB session starts and taken away when the session ends, or when the app does, also after a
crash. Only that step runs as root, through `sudo`, and when `sudo` wants a password the
[password prompt](#the-password-prompt) asks for it over the USB screen. A
session starts once the computer has kept the gadget for three seconds, as ADB starts over
shortly after a computer takes it. The device has room for
one gadget, and ADB has it: the keyboard and the mouse join ADB's gadget and leave it as it was,
so USB drops for a moment at the start and at the end, and the screen says so. When USB can't
work, the list says why, such as `Password needed`, `No USB device port` or
`USB port in use`. Macros are saved in
`~/.config/qubix/keyboard-macros.txt`. In Type, Shift goes to the computer with every key,
such as Shift+Enter, Shift+Tab or Ctrl+Shift+K, and a key typed with Shift in the Shortcut
field turns Shift on. Tested headless.

Small details:

- The screens are built from the kit's elements: Devices is a list, Macros has segmented
  tabs and a compact list, and the key diagrams of Mouse, Media and the Shortcut field
  are key boxes. The media symbols are drawn by the app.
- A macro's text is typed as a US keyboard would. A character such as 你 has no key there,
  so it is skipped; the progress and the final "Typed 9 characters" count characters,
  not bytes.
- A name or a text is cut between whole characters when it is too long.
- A key with Fn is never typed into a field of the form.
- The form's title names the active field's input language, such as `macros / text EN`.
- Shift with a key of the device goes as Shift with that key: Shift+1 sends Shift+1, which
  a US layout types as `!`. The status line shows a capital or a symbol alone, such as
  `Sent A`, and other keys with their Shift, such as `Sent Shift+Enter`.
- In the Shortcut field, `1` to `5` do the same with Shift or without.
- A key that the keyboard repeats while held never acts again here: the computer repeats a
  held key by itself. A repeat of a key pressed before the screen opened sends nothing.
- A key held through a change of screen or mode sends nothing, not even its release. A fresh
  press always goes out, even when the release of the last one never came.

Use the CardputerZero as another computer's keyboard and mouse.
Choose a USB cable or Bluetooth Low Energy (LE) from one list.
Only one destination receives input at a time.

| Sketch · Choose a destination | Sketch · Connect by USB |
| --- | --- |
| ![USB cable and Bluetooth LE in one list](pictures/sketch-keyboard-devices.png) | ![USB setup with a warning about the hub and Ethernet](pictures/sketch-keyboard-usb.png) |

| Connect by USB | Type |
| --- | --- |
| ![Waiting for a data cable, with the warning that the hub and Ethernet turn off](pictures/keyboard-usb.png) | ![Type on the laptop over Bluetooth LE, with Fn+Space and Fn+Esc](pictures/keyboard-type.png) |

- **USB** uses a data cable in the right USB-C port. Show the
  [effect on the USB hub and Ethernet](device.md#official) before asking
  the user to set the switch to Slave, and that USB, with ADB, reconnects. Unplugging the cable leaves the
  switch in place. Set it back to Host to restore the hub.
- [**Bluetooth LE**](#bluetooth-le) lets you pair a computer or reconnect to a saved one.
  Leave the switch in Host mode to keep the hub available.

End the session before changing destinations. Release held keys and mouse
buttons on exit. On connection loss, clear the input state and return to
the list. Never send pending input to a new destination.

#### Bluetooth LE

**Built on Dec 22, 2026.** Tested against BlueZ 5.82, Linux's Bluetooth service, as a normal user, with
simulated radios on both sides. It hasn't been tried on the device or with a real computer or phone.

| Pair | A computer asks |
| --- | --- |
| ![Add a Bluetooth device on the computer or the phone: Qubix](pictures/keyboard-pairing.png) | ![Let Laptop use this as its keyboard? It must show 482 913 too. No is selected](pictures/keyboard-question.png) |

The computer sees a keyboard, a mouse and media keys in one, with the battery level. It is the standard
service for that, HID over GATT, so the computer needs no driver.

**Pairing.** Open Bluetooth LE. The device is visible for up to three minutes, under the name that it shows. On the
computer or phone, add a Bluetooth device and choose that name. Here the question comes up, and the
session starts after **Allow**.

**Reconnecting.** Enter on a saved computer waits for it, also for three minutes. The computer connects by itself, or when
you choose this device in its Bluetooth settings.

What we chose, and why:

| Choice | Reason |
| --- | --- |
| A new computer needs **Allow** here. **No** is selected first, and the question takes no key for the first 0.6 seconds | A key that was meant for the screen before must not let a stranger in |
| The question shows a code when the computer can show one | Two equal codes mean that nobody is in between |
| A refused computer is forgotten in BlueZ, and can't ask again in this wait | It leaves no trace, and it can't ask until you give in |
| A computer that has paired before, such as for Music, is asked about too. A no keeps its pairing | It was let in to play sound, not to be typed on |
| For pairing, this device's name has `Keyboard` after it. Music keeps the name alone | A phone may list both. After pairing it may read the name from BlueZ, which has only one for both, and changing that would rename Music too |
| Music goes on beside Keyboard, from the same phone or another. Esc in Keyboard doesn't disconnect a device that sends sound | Typing on a laptop with music from a phone is an ordinary evening. BlueZ can only end both connections of a phone at once |
| The pairing screen says that Music and Keyboard pair separately | A phone sends music over Bluetooth Classic and takes keys over Bluetooth LE, and it may keep a pairing for each. An iPhone asked twice, and nothing said why |
| A saved computer that comes while you pair another is turned away without a question | It has a line of its own in the list |
| Only the chosen computer can read the keys or get them. The service exists only during a wait or a session | Nothing can listen, and nothing is typed on the wrong computer |
| Nothing of the service can be read or changed without encryption | The standard asks for it, and the keys may be a password |
| Reconnecting is quiet: the device is in no list, gives no name, and nobody can pair | Only the saved computer has to find it |
| Leaving the front ends a wait: `Stopped when you left`. A session stays, with every key released | Nobody would see who asks. A look at another app shouldn't cost the connection |
| Keyboard goes on running behind other apps | A paused program can't release a key |
| Ending a session sends the releases first, then disconnects a computer that came for the keyboard. One that was connected before stays | No key stays down, and music from that computer goes on |
| **D** forgets a computer, after a question | Without it a computer whose own pairing is gone could never pair again. The question says that Music needs a new pairing too, as BlueZ keeps one for both |
| The app never turns Bluetooth on or off, and doesn't change whether others can see the device outside of a wait | The radio is the user's |

**When it can't work** the list says why:

| Notice | What it means |
| --- | --- |
| `Bluetooth is off` | Turn it on. The app doesn't do that |
| `Bluetooth is blocked` | Airplane mode, or a switch that blocks the radio |
| `No Bluetooth here`, `No Bluetooth LE here` | There is no adapter, or it can't be a keyboard |
| `No Bluetooth service` | BlueZ isn't running |
| `Bluetooth isn't allowed` | This user may not use BlueZ. On Debian every user may |
| `Pair it again` | This device no longer has the pairing |
| `No computer connected` | Three minutes have passed |

It needs no root and no password.

#### Session modes

![The Modes list with Slides selected](pictures/keyboard-modes.png)

Press **Fn+Space** in any of the five modes to open the list.
The same controls work over USB and Bluetooth LE. Switching modes keeps
the same computer connected.

| Sketch · Type | Sketch · All five modes |
| --- | --- |
| ![Type shows Fn+Space for Modes and Fn+Esc for the computer](pictures/sketch-keyboard-type.png) | ![Five modes with 1 to 5 to select and Esc to cancel](pictures/sketch-keyboard-modes.png) |

- In Type, press `Fn+Esc` to send Escape to the computer. Tap Esc to
  return to Devices. Tap Tab to send Tab. Wait for release so that
  [holding Esc or Tab](#esc-and-tab) goes Home or locks without a tap.
- Keep `Fn+Tab` and `Fn+Space` local. Pass `Alt+Tab` and `Ctrl+Esc`
  through to the computer in Type.
- In the list, press `1` to `5` to open a mode in the order shown below,
  or select with `F/X` and press Enter. Esc returns to the previous mode.
  Keep these navigation keys local.

| Mode | What it does |
| --- | --- |
| Type | Send keystrokes and shortcuts to the computer. |
| [Mouse](#mouse-controls) | Move the pointer, click, drag and scroll. |
| [Media](#media-remote) | Control playback and volume on the computer. |
| [Slides](#slides) | Control a presentation with a key guide, elapsed time or a countdown. |
| [Macros](#macros) | Choose saved text or a keyboard shortcut, then explicitly send it. |

For example, send `Welcome` from Macros, advance a slide in Slides and
pause the soundtrack in Media. The receiving computer interprets the
keystrokes it gets in Type.

##### Mouse controls

![Mouse with C held: the guide and the drag strip](pictures/keyboard-mouse.png)

Press `Fn+Space` then `2` to open Mouse.

| Sketch · Ready | Sketch · Moving right during a one-handed drag |
| --- | --- |
| ![Mouse controls with both ways to drag](pictures/sketch-mouse-ready.png) | ![C highlighted with a reminder to press D to drop](pictures/sketch-mouse-drag.png) |

| Key | Action on the connected computer |
| --- | --- |
| `F/X`, `Z/C` | Move up or down, left or right. |
| Space or Enter | Tap to left-click. Hold while moving and release to drop. |
| `D` | Press once to hold the left button down. Move, then press again to drop. |
| Backspace, `P` | Right-click, middle-click. |
| `R/V` | Scroll up or down. |

While dragging, show how to drop. Only the method that started the
drag can finish it. Pressing `D` while holding Space has no effect, and
tapping Space or Enter during a `D` drag leaves the button down. Ignore
repeated `D` events until the key comes up.

Release the button when opening Modes, losing focus or leaving the
session. Clear both drag methods on connection loss. After reconnecting,
the first click must work without resuming the old drag.

##### Media remote

![Media after E, D and Q, with Play/pause highlighted](pictures/keyboard-media.png)

Press `Fn+Space` then `3` to control the connected computer's
media player. Use the six keys with orange media symbols **without Fn**.
The screen follows the [printed rows](device.md#keyboard)
from left to right.

| Sketch · Ready | Sketch · After pressing Q |
| --- | --- |
| ![Media controls arranged as Q W E above A S D](pictures/sketch-media-ready.png) | ![Q highlighted with confirmation that Play/pause was sent](pictures/sketch-media-pause.png) |

| Row | Left | Centre | Right |
| --- | --- | --- | --- |
| Playback | `Q` Play or pause | `W` Previous track | `E` Next track |
| Volume | `A` Mute or unmute | `S` Quieter | `D` Louder |

For example, press `E`, `D`, then `Q` to skip a track, raise the volume
and toggle playback. Only the volume keys `S` and `D` repeat when held.
Highlight the last command sent. The computer determines the playback
state and volume step. Audio stays on the computer. See [local music
and Bluetooth reception](#local-music-and-bluetooth-receiver) for listening
on the CardputerZero.

##### Slides

The [Slides picture](#keyboard-and-mouse) above shows the countdown.
Press `Fn+Space` then `4` to open Slides. Tap **V** to cycle
from Controls only to Elapsed time, then Countdown and back to Controls
only. The strip above the key hints names the next view. Holding `V`
advances just once. All three views keep the same slide controls.

| Sketch · Controls only | Sketch · Elapsed time |
| --- | --- |
| ![Previous, next and blank controls with V for Elapsed](pictures/sketch-slides-keys.png) | ![Eight minutes elapsed with V for Countdown](pictures/sketch-slides-elapsed.png) |
| **Sketch · Countdown** | **Sketch · Countdown after the deadline** |
| ![Two minutes left with V for Controls](pictures/sketch-slides-left.png) | ![One minute of overtime with V for Controls](pictures/sketch-slides-over.png) |

- **Controls only** gives the key guide the most space. Press `Z` or
  Backspace to go back, `C`, Space or Enter to advance, and `B` to blank
  or restore the presentation.
- **Elapsed time** counts up from zero. Use `T` to start, pause or resume
  and `R` to reset the timer.
- **Countdown** uses the same timer. Adjust the talk length in minutes
  with `F/X`. At the deadline show **Time up**, then count overtime.
  The presentation continues until the speaker changes it.

The timer runs locally. Switching views preserves the time, duration and
running or paused state. For example, eight minutes into a ten-minute
talk, Elapsed shows `08:00` and Countdown shows `02:00`. Neither changing
views nor using the timer sends a key to the computer.

##### Macros

![The Text tab with Welcome selected](pictures/keyboard-macros.png)

Press `Fn+Space` then `5` to open Macros. Shortcuts and saved text
each have a tab.

| Sketch · Z opens Shortcuts | Sketch · C opens Text |
| --- | --- |
| ![Shortcuts with Start show selected and F5 in the preview](pictures/sketch-keyboard-macros.png) | ![Text with Welcome selected and its contents below the list](pictures/sketch-macro-text.png) |

Press `F/X` to move within a tab. Each tab remembers its selected item.
Preview the selected shortcut or text below the list. Browsing sends
nothing. Press Enter to send the selection once. For example, with the
selections shown above, press `C` then Enter to type `Welcome`. Once
typing finishes, press `Z` then Enter to send `F5`.

Show progress while typing. Esc stops the remaining text. Opening Modes,
ending the session or losing the connection also stops the send. Never
resume it on reconnect.

###### Editing macros

| Text | Shortcut |
| --- | --- |
| ![Break, with Back at 4 being typed in Text](pictures/keyboard-form.png) | ![Cut, with Ctrl and Shift on and Ctrl+Shift+K below](pictures/keyboard-shortcut.png) |

Use one form to create or edit a macro. Show **Name** above **Text** or
**Shortcut**, depending on the tab. Tab moves between the two fields.
Highlight the active field and keep the other value visible.

| Sketch · Editing the name | Sketch · Editing the text |
| --- | --- |
| ![Name focused with Break above Back at 3](pictures/sketch-macro-name.png) | ![Text focused after changing Back at 3 to Back at 4](pictures/sketch-macro-value.png) |

Use [Ctrl+Space](#simplified-chinese-input) in both the name and saved
text. While composing Pinyin, Esc cancels the spelling first. Otherwise
Esc discards the draft. Require a name and a nonempty text or shortcut.

Press `Ctrl+S` in either field to save locally. For example, change
`Back at 3` to `Back at 4` and save. Only an explicit send from the
[Macros list](#macros) types the new phrase on the connected computer.

**Shortcut** stores the exact key combination. In this field, press
`1` for Ctrl, `2` for Shift, `3` for Alt or `4` for the system key
(Super, Win or Cmd). Press a number again to turn that modifier off.
Type a letter to choose the main key, or use `5` to cycle through
special keys such as F5, Tab and Esc. Preview the combination below
the modifiers before saving.

![Sketch of the Shortcut field with Ctrl and Shift selected and Ctrl+Shift+K in the preview](pictures/sketch-macro-keys.png)

For example, with no modifiers selected, press `1`, `2`, then `K` to
build `Ctrl+Shift+K`. Press `Ctrl+S` to save the form. Switching computers
keeps the same keys. A saved `Ctrl+S` still sends `Ctrl+S` on a Mac.
Only the label for the system key changes with the computer profile.

## Additional designs

The [design review](plan.md#design-review) tracks which designs are agreed and which
are still proposals. None has been tested on the device.

### Infrared remote

| TV, page one | Renaming Mute |
| --- | --- |
| ![Six buttons with Mute selected and empty, ready to learn](pictures/infrared.png) | ![The label Mute in a text field above the remote's name, TV](pictures/infrared-rename.png) |
| **TV, page two** | **Mute learned** |
| ![Back selected on the second page, ready to send](pictures/infrared-more.png) | ![An NEC command captured for Mute, which Enter saves](pictures/infrared-learn.png) |

**Built: the first version.** Each remote has up to four pages of six buttons. Tab switches
remotes, N turns the page, and F X Z C move, turning the page at its edge as on Home. NEC
codes and raw timings are learned with L and sent with Enter; a held button sends repeat
codes. R renames the selected button and its remote: two
text fields with [Pinyin input](#simplified-chinese-input), the button's label first.
Fn+F/X move between them, Enter saves both and Esc keeps the old names. A label is one word
of up to 11 bytes, because the file keeps it as one; a space is refused with a reason on the
screen. A remote's name has up to 12 bytes and can't be empty. Remotes are saved in
`~/.config/qubix/infrared.conf`. The device uses the Linux LIRC devices of the receiver and
transmitter; in the emulator `QUBIX_IR_SIM` plays recorded timings and `QUBIX_IR_SENT`
records what is sent. Tested headless, renaming in English and Pinyin too; the LIRC path is
untested. Without a transmitter or receiver the line under the buttons says so at once. On the
device, Enter or L then shows the command that loads the missing driver, such as
`sudo dtoverlay gpio-ir-tx gpio_pin=12`, or that there is no permission.
Leaving the app ends the repeat codes of a button still held. A first start has the TV and
Sound examples. M opens the
[edit menu](#editing-remotes), which adds and deletes remotes and pages and clears a button,
up to six remotes; tested headless, with the file saved and read back.

The buttons are tiles, three to a row as on Home, with the label and below it what the button
holds. They are built from the kit's elements, and the kit marks the selected one as it marks a
tile of Home. The line under them says what happened and shows the page, such as `1 / 2`. An empty
button sends nothing, so its hint bar shows `r name` in place of `ent send`; R works on every
button. The hint bar has room for four keys, so `m edit` and `tab next` stay and `n page` is left
out: the line shows the page, Z/C turn it at the edge, and the [help](#help-on-fnh) has it. Keys that the keyboard repeats while held do nothing outside the name fields: a held
Enter sends the protocol's own repeat codes, a held Tab switches once, and Enter held after
saving a learned command doesn't send it.

Each remote has its own pages of six buttons in the same grid as [Home](#home).
Rename buttons to suit the appliance. Keep frequent actions on the first page and
use more pages for the rest.

| Sketch · TV controls | Sketch · More buttons on the same remote |
| --- | --- |
| ![First page with Mute selected and ready to learn](pictures/sketch-ir.png) | ![Second page with a saved Back command selected](pictures/sketch-ir-more.png) |

Move with `F X Z C`. Tap Tab to switch remotes. Press `N` for the next page
on the same remote. Holding Tab for 3 seconds [locks the device](#esc-and-tab)
and leaves the remote selected.
Enter sends the selected command. An empty button sends nothing.

To teach Mute, select it, press `L` and press Mute on the original remote.
Enter saves the captured command. Esc cancels and keeps any previous command.
Learning and sending still need [hardware checks](device.md#to-check).

#### Editing remotes

**Decided (Dec 20, 2026), built.** `M` opens a menu for the selected button, its remote and
the page: New remote, New page, Clear button, Delete page and Delete remote. Each change is
saved to `infrared.conf` at once. Tested headless with simulated files.

| Edit menu | Before deleting a page |
| --- | --- |
| ![The menu over Mute on the TV, page 1 of 2, with New page focused](pictures/infrared-edit.png) | ![The question before page 2 of the TV is deleted, with Cancel focused](pictures/infrared-delete.png) |

For example, to add a Fan remote, press `M` and Enter on New remote, type `Fan` and press
Enter. Tap Tab back to the TV, then `M`, `X` and Enter add a third page and show it. To empty
Mute, select it, press `M`, then `X` twice and Enter on Clear button; its label stays.

- The menu opens on its first item. `F/X` move, Enter picks, Esc goes back to the buttons.
- New remote adds an empty remote of one page, named by its place, such as `Remote 3`, and
  opens its name at once, empty, so typing names it. Esc there keeps `Remote 3`.
- New page adds an empty page after the last and shows it.
- Clear button removes the learned command and keeps the label. It asks nothing, since the
  command can be learned again.
- Delete page and Delete remote ask first, with `kit.Confirmation`. Cancel starts selected,
  so a quick Enter deletes nothing; `Z/C` move to Delete. Cancel and Esc go back to the menu.
  After a deletion the next page or remote shows in its place, or the one before it when it
  was the last.
- What can't be done says why on the line under the buttons: `6 remotes at most`,
  `4 pages at most`, `Nothing to clear`, `A remote keeps one page` and
  `One remote always stays`. Without a file, a change says `not saved`, such as
  `Page added, not saved`.
- The file keeps one `button -` line for an empty page, so a page added in the app is still
  there after a restart.

### Voice recorder

| Recording | Timed Notes |
| --- | --- |
| ![A new recording at 0:07 with its waveform](pictures/recorder.png) | ![The packing list with Bring the spare battery selected at 0:03](pictures/timed-notes.png) |

**Built: the first version.** Recordings are 16 kHz WAV files in `~/recordings`, named by
the local time they started and written whole before they appear, and a take cut short by a
crash is recovered. The first 100 ms are left out: the microphone starts with a loud click.
A take that ends by itself, because the card is full, the microphone stopped or 30 minutes
are over, is saved and says why. A take without any sound data leaves no recording. The list
shows the newest 200. Playing hands the player the samples as it needs them, so a long
recording starts at once. Timed Notes uses `whisper-cli` when it and a speech model are
installed and never downloads anything; without them the recording still plays, and the
screen says which one is missing. On the device the microphone is read with `parec` and
played with `pacat`, or `arecord` and `aplay` without them; in the emulator `QUBIX_AUDIO_IN`
gives a WAV file or a tone. It keeps recording in the background while another app is in
front. B lists the recordings, Z/C seek by five seconds and T starts the transcript again,
after looking for the program and the model anew. Esc during a take asks
with `kit.Confirmation` while it goes on recording: Keep starts selected, so Enter keeps
recording, and Esc again or Discard drops the take, because the question names Discard as
the answer Esc gives (`esc discard`). Until it is answered, R and Space save
nothing. Short messages, such as `Saved.`, show as a notification for
three seconds. While a transcript is made, a spinner turns beside the time it has taken.
Tested headless with tones and a stand-in for the speech program; no speech has been
transcribed yet.

Timed Notes lets you replay a sentence by selecting it in the transcript.
Press `R` or Space to start a recording. Press either key again to save.
Holding the key counts as one press, and each new press counts, even if the last release
never arrived. Esc asks before discarding a take.
The recorder saves the audio first, then automatically transcribes it on the device.

| Sketch · Recording | Sketch · Timed Notes |
| --- | --- |
| ![Waveform and elapsed time while recording a note](pictures/sketch-recorder.png) | ![Packing list with the sentence about the spare battery selected at 0:03](pictures/sketch-timed-notes.png) |

Press `F` or `X` to select a line and Enter to play from its timestamp. Enter pauses
playback. In the example, selecting the second line skips straight to “Bring the spare
battery.” Press `B` to browse saved recordings.

If transcription is cancelled, fails or needs a missing speech model, keep the audio
playable. Seek with `Z` and `C` and press `T` to retry transcription. The speech model
and supported languages remain open pending [device tests](device.md#to-check).

### Audio scope

| Tuner | Waveform | Spectrum |
| --- | --- | --- |
| ![446 Hz read as A4, 23 cents sharp](pictures/scope.png) | ![A clipped 440 Hz tone with flat peaks](pictures/scope-wave.png) | ![The spectrum of 446 Hz with its harmonics](pictures/scope-spectrum.png) |

**Built: the first version.** The tuner finds the pitch with the YIN method, from the lowest
note of a piano to the highest, A0 to C8; outside that range it says `No steady pitch`. The waveform
triggers on a rising edge and shows clipping, and the spectrum comes from an FFT with a Hann
window and a one-second peak hold. Space freezes all three views on the same samples, and
F/X move the gate, the noise threshold, in steps of 6 dB. Below it the frequency and the
note show `--`, and the tuner says `Below the gate`. The line of readings ends with the state,
`LIVE`, `HOLD` or `CLIP`, as the title bar keeps the device status; the spectrum shows the gate
as a dashed line and its level under the plot. The three plots are the app's own drawing,
as the kit's chart has no logarithmic frequency scale, grid or peak hold. Tested headless
with 440 Hz, 446 Hz, silence and a clipped tone.

Three full-screen views share the same microphone input. Press `Z` or `C`
to change views. Space freezes the current samples so you can inspect the same instant
in each view. Press Space again to resume.

| Sketch · Tuner | Sketch · Waveform | Sketch · Spectrum |
| --- | --- | --- |
| ![A tone 24 cents above A4](pictures/sketch-scope-tuner.png) | ![A clipped signal with flat peaks](pictures/sketch-scope-wave.png) | ![A 446 Hz peak and its harmonics](pictures/sketch-scope-spectrum.png) |

- **Tuner** shows the nearest note to the strongest frequency. A cent is one hundredth
  of a semitone. With several tones, the strongest one may be a harmonic.
- **Waveform** shows how the signal changes over time. Flat peaks can indicate clipping.
- **Spectrum** shows the level in each frequency band and briefly holds recent peaks.

Press `F` or `X` to raise or lower the noise threshold. Hide the note and frequency
below it. The level is in dBFS, decibels relative to the digital maximum.
Check the readings with [known signals on the device](device.md#to-check).

### Chiptune tracker

| Playing |
| --- |
| ![The sample pattern playing at step 05](pictures/tracker.png) |

**Built: the first version.** Four parts by 16 steps, saved in `~/tracker/p01.txt` after
each edit. The sound is made by the app: band-limited square waves, a triangle and a noise
drum, mixed so it never clips. On the device it plays through `pacat`; on macOS through
`afplay`. `tracker --export song.wav` writes the loop to a file. It keeps playing in the
background while another app is in front. `+` and `-` change a note by a semitone, or a drum
hit to the next or previous sound: kick, snare, hat and tom. The title names the pattern and
its tempo, `tracker / p01 120 bpm`, beside the device status. A file that can't be read
whole is left as it is, and `--export` then writes nothing. Tested by measuring the
exported sound; nobody has listened to it on the device yet.

Edit a repeating pattern on one screen. Each row is a musical part.
The 16 columns are steps in time, read from left to right in groups of four.
A filled cell plays a note or drum hit. The line below the grid shows the selected
step, part, pitch and sound.

![Sketch of the four-part step grid with E5 selected on the first step of the lead](pictures/sketch-tracker.png)

Use `F/X` to change parts and `Z/C` to move between steps. Enter adds or removes
a note. Press `+` or `-` to change the pitch by a semitone or choose a different
drum sound. Space starts or stops the loop. For example, raise the first note
three semitones from E5 to G5, then add a drum hit on step 06.

### LoRa text and voice

| Chat | Radio | Incoming text in Radio |
| --- | --- | --- |
| ![Three received texts and a draft reply](pictures/messages.png) | ![Talking with four seconds left and the airtime left](pictures/messages-radio.png) | ![A new text from the peer below the radio status, with the time left](pictures/messages-incoming.png) |

**Built: the first version**, with a simulated radio. `QUBIX_LORA_SIM=peer` adds a peer that
texts and talks, and a folder lets two copies of the app chat. `QUBIX_LORA_FAULTS` adds
loss, late packets and a busy channel. Texts are acknowledged and retried, each appears
once, and airtime counts against the hourly limit of the region (`QUBIX_LORA_REGION`,
eu868 by default). Messages keeps receiving in the background while another app is in
front. Without `QUBIX_LORA_SIM`, Messages uses the LoRa cap and gives it [power](how-it-works.md#power-for-a-cap).
The cap's driver only listens and is untested. [Voice](#voice) is built, over the simulated
radio only. The draft is the kit's text field, so Ctrl+Space writes Pinyin, and
Tab switches between Chat and Radio without losing it. The incoming banner is built. A turn
ends on release, at the talk limit, on Tab and when the app leaves the front. After the talk
limit, Space must come up before it starts another. Settings too
slow for live speech, where a voice frame takes longer on air than the 160 ms it carries,
refuse to talk and say why, such as `SF9 125 kHz is too slow for voice`; Radio's status
reads `Text only: too slow for voice`, and texts still go. Tested headless.

**Choosing the settings (decided Dec 20, 2026).** `QUBIX_LORA_SETTINGS` chooses the
spreading factor, 5 to 12, and the bandwidth in kHz, 125, 250 or 500, such as `sf9-125`.
The default is `sf7-250`, the first row of the table below. Another value is ignored, with
a line in the log, and the default is used. A test checks that `sf9-125` refuses to talk and
that the default talks.

**Airtime limits.** Airtime sent in a minute counts until that whole minute is an hour old, so
no hour holds more than the region allows; the wait shown can be 61 minutes. `us915` also
limits each packet to 400 ms: a longer text stays a draft with `Too long at SF9 125 kHz`.

Small details:

- Chat shows the last five lines of the conversation. Long texts wrap by character cells.
- Above the draft, `24/120 B` counts the bytes of the draft against the 120 bytes of a
  text. A Chinese character takes three. A letter or a chosen word that doesn't fit is
  refused with "A text holds 120 bytes".
- While a word is spelled, Enter, Esc and Tab belong to the spelling: they neither send,
  quit nor switch.
- The title shows the draft's input language, such as `messages / chat EN`.
- In Radio the banner takes the place of the readings below the status box, so the
  status stays whole. A thin bar under it shows the time left.

Both views use the [LoRa cap](device.md#caps).

| Sketch · Chat | Sketch · Radio | Sketch · Incoming text in Radio |
| --- | --- | --- |
| ![Chat with a draft reply](pictures/sketch-lora-chat.png) | ![Talking with four seconds left and a saved draft](pictures/sketch-lora-radio.png) | ![A temporary text banner below the radio status with a time indicator](pictures/sketch-lora-text.png) |

- **Chat** keeps the conversation. Space inserts a space. Enter sends the message
  or queues it while the channel is busy. Text can still work on links too slow for voice.
- **Radio** shows who has the channel and the remaining talk time. Hold Space to talk
  and release to listen. Only one person speaks at a time.
- **Incoming text** appears briefly in Radio with the sender and a preview. A newer
  text replaces the banner and restarts its timer. Keep every message in Chat.
  The banner leaves the radio status visible and never takes keyboard focus or
  interrupts push-to-talk. Tab opens Chat immediately.

The sketch uses five seconds for the banner and six seconds per voice turn.
Both timings are examples.

#### Voice

| Talking | Listening | Without the codec |
| --- | --- | --- |
| ![Talking with 4.0 s left, and ten bars that show how loud it was](pictures/messages-radio.png) | ![Listening to the peer, 2 packets lost, and the loudness of the turn so far](pictures/messages-listening.png) | ![Voice needs codec2, with sudo apt install codec2 beside Voice](pictures/messages-no-codec.png) |

**Built (Dec 22, 2026), with the simulated radio.** Hold Space in
Radio, speak and release. The other device plays the turn about half a second behind. It follows
the [format below](#voice-format). Nothing goes out over a real radio: the cap's driver refuses to
send, as before.

For example, with `QUBIX_LORA_SIM=peer`, hold Space and say a sentence. After a moment the
simulated peer says it back, so you hear what the codec and the radio do to your voice.

Decided, each with its reason:

- **Codec 2 from Debian's package `codec2`**, through its programs `c2enc` and `c2dec`, as Music
  uses `ffmpeg`. It is made for speech at this rate, and Debian 13 has it for arm64: 0.5 MB, with
  a library of 16.5 MB. Its licence is LGPL-2.1. Qubix starts the programs and holds none of the
  code. A codec of our own at 1,300 bit/s would take months to become as easy to understand, and
  nobody could compare the two here. Decoding and encoding a minute of speech took under 0.1 s
  each on a laptop, with 2 MB of memory; the device isn't measured.
- **Without the package** Radio says `Voice needs codec2` and shows the command that installs it.
  Texts work as before. A missing microphone is named in the same place.
- **The microphone runs while Radio is in front**, since it needs about 0.3 s to start and begins
  with a click. What it hears before Space goes down is dropped at once. It stops when you leave
  Radio or the app, and doesn't start at all where nothing could be sent, as with the cap today.
- **Whoever sends first has the channel**, which is once the first packet is spoken, after 0.2 s. Two people who press Space within that time talk over each other, as on any two-way
  radio.
- **A packet that finds the channel busy waits until the next one is ready**, 160 ms. Later it
  would come too late, so it is dropped. The box then says `1 lost`.
- **The end is said clearly.** On release silence fills the last packet, which carries a mark.
  If the mark is lost, a turn ends after 0.6 s without a packet.
- **A gap keeps its length.** The last sound fades out over 160 ms, then it is silent. A late packet
  is dropped. If the other side stalled and everything is late from then on, the rest moves back
  rather than being lost.
- **A turn sounds wherever Messages runs**, also in Chat and behind another app, like a two-way
  radio on a desk. It isn't kept anywhere. Pressing Space silences it.
- **Texts wait while someone talks**, since a text takes most of the pause between two packets.
- **The bars show how loud the turn is**, 200 ms each, as the sketch has them. The time left stays
  in words. A row of bars at the bottom means that the microphone hears nothing.
- **Speech is public.** Anyone with a LoRa radio can listen, as the format has no encryption.

Not built: a volume of its own, and choosing the microphone.

Tested headless, with loss, late packets and a busy channel. The real codec ran in a Debian 13
container on arm64, where the whole app also recorded from and played to a stand-in for the sound
card. The played sound had no gaps. On the device the same was measured: a turn of the peer without a gap, and one
from the microphone that came back. Nobody has listened to speech there yet.

#### Voice format

Codec 2 at 1,300 bit/s carries narrowband speech. Capture mono audio at 8 kHz. Pack four 40 ms frames of 52 bits
each into 26 bytes. Allow eight more bytes for packet type, session, sequence and flags.
These 34 bytes exclude any future authentication overhead. Assume speech is public.

The session changes with each turn. The sequence starts at 0 and counts every packet of the turn,
also one that never went out, so that the listener knows how long a gap is. Flag 1 marks the last
packet, flag 2 one without speech. A packet with another flag is ignored: a later version may
mean something else by it.

| Simulation setting | Airtime per 160 ms of speech | Share of channel while talking |
| --- | --- | --- |
| SF7, 250 kHz | 38.5 ms | 24% |
| SF7, 125 kHz | 77.1 ms | 48% |
| SF9, 125 kHz | 246.8 ms | 154% — too slow for live speech |

SF is the spreading factor. A higher value takes more time per symbol. Estimates use
the SX126x airtime calculation
with an eight-symbol preamble, explicit header, payload checksum and coding rate 4/5.
They exclude channel access, turnaround and any control packets. These are simulation
examples. No transmit frequency, power or region is selected.

Start playback with one packet of extra buffering. Use sequence numbers to detect gaps,
fade to silence for missing speech and discard late packets. Retrying old speech adds delay.
Stop on release, timeout or lost focus. Block transmission until a regional profile is
verified. Check remaining airtime before each packet. If live voice cannot fit, explain
why and keep text subject to the same limits.

### GPS track logging

![GPS recording a walk: the trail on the left, motion readings on the right](pictures/gps.png)

**Built: the first version.** The `gps` tile opens it. It powers the receiver and reads its
NMEA sentences from `/dev/serial0` at 115200 baud, the receiver's speed. `QUBIX_GPS` names
another serial port, or a file to play back a second at a time,
such as the recorded walk in `apps/gps/src/walk.nmea`. The three pages, the trail, the
statistics and the gap rules below are built and tested with that walk. GPS keeps recording
in the background: hold Esc, use another app, and come back with the
[app switcher](#app-switcher). A test runs exactly that through the system, with Editor in
front. On GPS's own screen, Esc while recording stops and saves it and shows the
notification; the next Esc quits. Not yet tried with the cap. The screen is built from the
kit's elements; the trail is the app's own drawing. A recording that stops, by Enter or Esc, is
saved as described below; a test saves the walk and reads the file back.

On a serial port, GPS only listens: it turns the port's echo off and writes nothing. A port
that `QUBIX_GPS` names keeps the speed the system has set. Only a sentence with a correct checksum counts, so one cut short
changes nothing. Satellites in view are the sum of every system, such as GPS and BeiDou. After
5 seconds without a sentence, GPS shows `NO DATA`, and what the receiver last said ends as
with a lost fix. A receiver that has said nothing since the start gets `The GPS says nothing.`
and what to check.

**Saving a track (decided Dec 20, 2026).** When recording stops, the track is saved as a
[GPX 1.1](https://www.topografix.com/GPX/1/1/) file in `~/tracks`, named by the local time
the recording started, such as `track-20261219-120000.gpx`. Map and fitness programs read
GPX. Each stretch with a fix is a `trkseg`, so a gap stays a gap, and each point has its
latitude, longitude, altitude and UTC time, from the receiver's date and time. A
notification says `Saved track-20261219-120000.gpx` or, in plain words, why it wasn't saved,
such as `Track not saved: ~/tracks is read-only`. A file that fails part way is removed. A
recording with no point isn't saved. A track keeps at most 4096 points: when they fill up, it
keeps every second one, and from then on every second new fix, the step doubling each time, so
a long track keeps its whole shape. The last fix is always kept, and the distance counts every
fix. A track ended by the system, rather than by Enter or Esc, is lost.

Open on **Motion**. Press Enter to start or stop recording. Use
`Z` and `C` to cycle through three pages of six readings on the right.
Only the readings and page title change. Keep the trail and distance on
the left. Above them, show the recording state, elapsed time, GPS fix and
satellites used out of those in view.

| Sketch · Motion | Sketch · Position | Sketch · Trip |
| --- | --- | --- |
| ![Current speed, altitude, course, average speed, peak speed and elevation gain](pictures/sketch-gps-track.png) | ![Latitude, longitude, altitude, course, HDOP and UTC time](pictures/sketch-gps-position.png) | ![Average and peak speed, elevation gain and loss, recorded points and gaps](pictures/sketch-gps-trip.png) |

Motion shows the direction of travel as a course in degrees. Position includes
[HDOP](https://help.fieldsystems.trimble.com/sps/help-status-position.htm),
which describes how satellite geometry affects horizontal precision. Lower
is better. Calculate trip statistics from the recorded points.

If the fix is lost, clear the live readings and count one gap. Resume the
trail at the next valid point. Exclude the gap from distance, average speed
and changes in elevation. Elapsed time keeps running.

### Satellites

| By eye | The sky | Radio |
| --- | --- | --- |
| ![Four passes to see by eye, with time, directions and highest elevation](pictures/satellites.png) | ![A pass from the north-west to the south, now 25 degrees high](pictures/satellites-sky.png) | ![A radio satellite with the frequency to tune to now](pictures/satellites-radio.png) |

**Built on Dec 22, 2026; tested headless and on the device.** The `satellites` tile opens it. It works
out the passes of the next 24 hours over the user's place from orbits kept on the device. The search was compared
with an independent program, for eight real satellites on low, medium and long orbits: rise, top and set agree within 0.2 seconds
and 0.05 degrees. Fetching was tried with a stand-in for `curl` that answers, refuses, sends a web page
or isn't there. On the device the app fetched 326 satellites from the real server, had their passes a few
seconds later, and took 2.5 MB of memory. No pass has been compared with the sky yet.

| Choice | Why |
| --- | --- |
| It opens on **By eye**; Z/C go on to Radio and All | Most people want to know when to look up. A list of all has more than a hundred passes a day |
| By eye means: in sunlight, the Sun 6 degrees or more below the horizon, and a top of 30 degrees while it can be seen. Only satellites of the list of the brightest count. The space stations need no 30 degrees | A satellite that is low, small or in the shadow of the Earth would send people out for nothing. The stations are bright enough at any height |
| Radio lists only satellites with a known frequency | Without one there is nothing to tune to |
| A pass must climb to 10 degrees | Below that, houses and trees are in the way |
| Each row has a small sky with the path in it | It shows at a glance where the pass goes, high or low |
| In the sky north is at the top and **east on the right**, as on a map | Star maps have east on the left, for holding overhead. The radar of Aircraft uses the same round map, and one direction for both is easier. The letters stand at the rim |
| The app fetches only on Enter, on the page behind U | The user decides when it uses the network. The request names the list and nothing else |
| Three lists: brightest, amateur radio, weather | These are the satellites that one can see or hear. All active ones would be over ten thousand |
| A list can be fetched every 2 hours, one after another, and a refusal stops for 2 hours | CelesTrak updates every 2 hours, and blocks addresses that ask more often |
| CSV instead of two-line elements | The numbers of the old format have five digits, and those ran out in July 2026. Own files may use both |
| Data is **old from 7 days on**, in the highlight colour, and still used | The error grows to some seconds to a minute by then. An old pass is better than none, if it says so |
| `Clock is behind` when the time is before the data | The device's clock may be wrong without a network, and then every pass would be too |

Without elements the app says to press U; without a place, P. In the emulator it shows invented satellites over a
public place, marked `Sample data` and `Sample place`. It is paused behind other apps, as it only
calculates, and catches up when it comes back.

*Not planned:* a map of the world, and a notice before a pass.

#### The place

The page behind **P** is the same in Satellites and Aircraft, and a change counts for both. It has two rows:
**GPS**, the last fix that the [GPS](#gps-track-logging) app kept, with its age, and **By hand**, which takes `51.4779 -0.0015`
or `51.4779 N, 0.0015 W`.

- The apps don't read the receiver themselves, as two readers of one serial port take each other's
  sentences. So GPS keeps its last fix in a file of the user's alone. For satellites a place that is off by some kilometres
  changes little, so an old fix is fine.
- The place never leaves the device, and no log has it.
- It is a page in the apps and not a setting of the system, as only these two need it so far.

### Aircraft

| Radar | List | Details |
| --- | --- | --- |
| ![Nine aircraft around the place in the middle, one selected](pictures/aircraft.png) | ![Call sign, altitude, speed, distance and age of five aircraft](pictures/aircraft-list.png) | ![Altitude, speed, track, distance and direction of SAMPLE02](pictures/aircraft-details.png) |

| Orange, the radar | Orange, a sky of Satellites |
| --- | --- |
| ![The same radar in the orange theme](pictures/aircraft-orange.png) | ![The same pass in the orange theme](pictures/satellites-sky-orange.png) |

**Built on Dec 22, 2026; tested headless, not yet with a real receiver.** On the device it says that `rtl-sdr` is
missing, and how to install it. The `aircraft` tile
opens it. It shows aircraft that send **ADS-B**: their address, call sign, altitude, place and speed on 1090
MHz, for everyone to hear. The decoder is Qubix's own, tested with published example messages. An independent
decoder reads the sample flights the same way. In a container with Debian 13 for arm64, the real `rtl_adsb` without a
receiver leads to `No USB receiver.`, and a stand-in that sends 500 messages a second works, also when it
is unplugged and comes back.

| Choice | Why |
| --- | --- |
| `rtl_adsb` from Debian's package `rtl-sdr` runs the receiver | It is the smallest that Debian 13 has for arm64, under 1 MB. `readsb` is there too, but is a whole decoder with a server. Other software for the same receiver can share the package |
| It has no network source | It shows what this antenna hears, and works anywhere |
| Only messages with a right checksum count, and none is repaired | A repaired message can be a wrong one, and would draw an aircraft that isn't there. Each sends several times a second anyway |
| Altitude is the one of the barometer | It is what all aircraft share. Published sources disagree about the unit of the rarer altitude by GPS, so messages with that one give a place without altitude |
| Rings and distances in km, metres and km/h; details also in feet and knots | One unit fits a row. Aviation's units are a key press away |
| R changes the range from 25 to 400 km, 100 at the start | Five steps cover a window and a hill. F/X stay for choosing, as in every list |
| The selection stays with the aircraft, not with the row | The list sorts itself by distance while it is read |
| An aircraft goes after 60 seconds without a message; its age shows from the first second | A gap behind a house is normal. A minute at 900 km/h is 15 km |
| Without a place the list works, and the radar asks for one | Call signs and altitudes need no middle |
| Behind another app it stops the receiver | It needs power and much of the processor, and another app may want it. It starts again with the app in front |

When something is wrong the screen says what and what to do: the package isn't installed, no receiver, no permission,
another program uses it, or it was unplugged. The app tries again every 5 seconds, so plugging it in is enough. The
part that does this, `kit.rtl_sdr`, is shared with [Radio](#radio). When Radio had the receiver, Aircraft says
`radio lets go of the receiver.` and starts about a second later.

*Not planned:* sending anything, other people's data, and a history of flights.

### Radio

| FM broadcast | Narrow FM, the narrow view | Stations |
| --- | --- | --- |
| ![98.500 MHz over a spectrum and a waterfall with three stations](pictures/radio.png) | ![145.500 MHz with the line of the squelch, and a second weaker station](pictures/radio-narrow.png) | ![Three saved stations, then the bands](pictures/radio-stations.png) |

| Orange |
| --- |
| ![The same FM station in the orange theme](pictures/radio-orange.png) |

**Built on Dec 22, 2026; tested headless and in a container, not yet with a real receiver or on the device.** The
`radio` tile opens it. It is a **software-defined radio** (SDR): the USB receiver sends raw samples of a piece of
the band, and Qubix makes the sound and the picture from them. It never sends. The stations in the pictures are
invented, and pass the whole chain. [How it works](how-it-works.md#radio) has the chain and what was measured.

The **waterfall** shows the last seconds, the newest at the top, brighter where it is stronger. The
**squelch** silences the sound while the station is weaker than a limit.

| Choice | Why |
| --- | --- |
| `rtl_tcp` from Debian's package `rtl-sdr` runs the receiver | It is in the package that Aircraft needs. `rtl_fm` gives only sound, so no spectrum. `rtl_sdr` gives raw samples, but has to start again for every new frequency. `rtl_tcp` tunes while it runs, over a connection inside the device |
| Qubix demodulates, from the same samples as the picture | One stream feeds both. It takes an estimated 25 to 40 % of one of the four cores |
| The receiver is tuned 240 kHz below the station | Such receivers show a false signal at their own middle. This keeps it out of the sound |
| Sound in mono | The device has one speaker. Stereo needs a stronger signal and more work |
| The station is always in the middle, and the waterfall moves with it | The eye stays in one place, and earlier signals stay at their frequency |
| Colours of the waterfall are mixed from the theme | It fits both themes, and every later one |
| W switches between 720 and 160 kHz | The wide view shows neighbours of FM broadcast, the narrow one those of narrow FM |
| Z/C tune by a step, and hold to go on. S changes the step | Left and right are how a dial moves. Each mode keeps its own step: 100 kHz for FM, 12.5 for narrow FM, 25 for AM |
| F/X change the squelch by 3 dB, up is stricter | It is the gate that Scope has on these keys. The dashed line in the spectrum shows it. 0 is off, as FM starts. The other modes start at 9 dB above the noise |
| The volume is the system's | Fn+S and Fn+D work everywhere. A second volume would be one more thing to look for |
| B and N seek down and up | N is next, and B is beside it. It stays in the band and goes around it. Any key ends it, and Esc only that |
| A digit starts to type a frequency | Nothing else needs digits here. In MHz, or in kHz when it is over 1766. A frequency in a known band brings the band's mode |
| Enter opens the stations | Enter opens what there is, as the songs in Music. N saves, R renames, D asks and deletes |
| Four bands come after the saved stations: FM broadcast, airband, 2 m amateur, 433 MHz | They are the same nearly everywhere. Real stations differ in each town, so none are listed |
| Stations are in `~/.config/qubix/radio.conf` | One line each, to read and to edit. With a mistake in it the file is left alone, the screen names the line, and changes last until the app quits |
| It plays on behind other apps, and Space stops it | A radio is for listening while you do something else. Space also frees the receiver and the processor |
| **When two apps want the receiver, the one that came to the front last has it** | What you look at should work. Radio falls silent when Aircraft opens, and goes on by itself when Aircraft leaves the front. Both say so |
| High notes are lowered with 50 µs, or 75 µs in the Americas and South Korea | Stations raise them so by region, called **emphasis**. The time zone says where you are, so there is nothing to set |
| The receiver sets its gain itself | It is right for most antennas. A strong transmitter nearby may need a setting later |

Without the package, a receiver or the permission it shows the same messages as Aircraft, and tries again every 5
seconds.

*Not there yet:* a gain set by hand, stereo, station names sent by the station (RDS), single sideband, recording and
scanning a list. *Not planned:* sending.

### Sub-GHz listener

| Levels | Scope | Bursts |
| --- | --- | --- |
| ![Six channels with 433.92 MHz selected](pictures/listener.png) | ![433.92 MHz over 30 seconds, with gaps where nothing was sampled](pictures/listener-scope.png) | ![The last five bursts with the third selected](pictures/listener-bursts.png) |

**Built: the first version**, with a recorded sample (`QUBIX_RADIO`) played in real time.
Enter saves a reading to `~/sub-ghz/`, named by the local time; inside, times are in UTC.
Bursts show their local time. When a reading can't be saved, the line says why, such as
`not saved: ~/sub-ghz is read-only`. The CC1101 driver gives the cap [power](how-it-works.md#power-for-a-cap), leads the
antenna through the filter for 433 MHz, tunes and reads the signal strength. It never sends,
and is untested. Without a radio the screen says what is missing: the power, the
device file or another chip than the one expected. A radio that gives nothing for 2 seconds, such as when its cap came
off, shows `The radio doesn't answer.` in Levels and Scope. Tested headless.

Small details: the screens are built from the kit's elements. Levels shows six dense rows,
selected as the kit's rows are, each with its bar drawn by the app. Bursts is a compact
table of five rows with the trigger level and the number of hits below it. Scope is the
kit's chart: a bar per second, 2 pixels apart, with the newest over "now", guide lines at
-40, -70 and -100 dBm, and bars that reach the trigger in the highlight colour. A sample too
weak for the scale still shows as a stub.

Use `Z` for the previous view and `C` for the next in this
receive-only app. The views wrap around, so either other view is one key
away. Use `F/X` to select a channel in **Levels**, tune **Scope** or
browse the log in **Bursts**. Enter saves the selected reading.

| Sketch · Levels | Sketch · Scope | Sketch · Bursts |
| --- | --- | --- |
| ![Six channels with live levels and peak markers](pictures/sketch-sub-ghz-levels.png) | ![Signal strength over 30 seconds on the selected channel](pictures/sketch-sub-ghz-scope.png) | ![Recent bursts with time, frequency, strength and age](pictures/sketch-sub-ghz-bursts.png) |

Levels compares channels with bars and peak markers. Scope follows one frequency.
Bursts keeps a history of signals that crossed a threshold. The sketches
use simulated readings.

Levels and Scope share the selected frequency. For example, select
433.92 MHz in Levels and press `C` to follow it in Scope. Press `C` again
to check the last burst. Keep the log and its selection when switching
views. Leave gaps in the chart where the receiver took no samples.

### NFC

| Read | Share | Note |
| --- | --- | --- |
| ![A calendar event: Open workshop at 18:00 for 90 minutes](pictures/nfc.png) | ![Write a tag or share by tap](pictures/nfc-share.png) | ![The note Doors open at 6, 15 of 252 bytes](pictures/nfc-note.png) |
| **Web link** | **Contact card** | **Map pin** |
| ![Workshop guide at example.org, path /events/open-day](pictures/nfc-link.png) | ![Workshop team of the Maker club, as Host](pictures/nfc-contact.png) | ![A map pin at the demo coordinates](pictures/nfc-pin.png) |

**Built: the first version**, with simulated tags (`QUBIX_NFC_SIM`; `t` taps the next one).
It reads notes, links, contact cards, map pins and calendar events. Writing checks the
tag, asks to confirm and reads it back; sharing by tap ends after one read, 30 seconds or
Esc. Music cards map a tag to an album in the library's `cards.txt`; without a library every
tag reads as what it holds, a test checks it. The driver of the cap's chip finds, reads and
writes tags of type 2, such as NTAG213; it is tested with a stand-in for the chip and a tag,
not with a cap. Sharing by tap needs card emulation, which isn't built for the cap: Enter says
`Tap isn't built for this cap yet`. The chip gets [power](how-it-works.md#power-for-a-cap) and
an overlay for its SPI device, which root loads: when `sudo` wants a password for it, the
[password prompt](#the-password-prompt) opens with the app.
The screens are built from the kit's elements: the share methods are a list and writing
shows a progress bar. N on Read writes a plain-text note in the kit's text field, with Pinyin
through Ctrl+Space. N's hint shows on Read, except beside a link, whose Enter, S, Tab and Esc
fill the bar; N still works there. Enter takes it to Share and Esc drops it; Esc in Share returns to the note.
Without a reader, Enter in Share says "No NFC reader: needs the CC1101 cap". Only a fresh
press of Enter confirms a write, never a held one.
An empty note isn't shared: Enter says "Type a note first" where the label was. A note holds
252 bytes, so that it fits one short NDEF text record; a key past that changes nothing and
says "A note holds 252 bytes". The note's language is `zh` when it has a Chinese character,
else `en`. A web link shows its whole destination, host and path, and a long value continues on the
lines below. Enter opens it after asking, as below. A message too large for the blank tag says so, and Enter
shares it by tap instead. Links, contacts, map pins and events are still shared only after
reading them.
Tested headless, with "Doors open at 6" written to a blank tag and read back, and 你好 shared
by tap.

Read ordinary tags, share a message or use a music card.
Reading and sharing work independently of the music library.

| Sketch · Read | Sketch · Share | Sketch · Music card |
| --- | --- | --- |
| ![Tag type, sample ID and the note Doors open at 6](pictures/sketch-nfc-read.png) | ![Choose to write the note to a tag or share it by tap](pictures/sketch-nfc-share.png) | ![Night Shift album preview waiting for Enter to play](pictures/sketch-nfc-music.png) |

**Read.** Tap a tag to see its type, ID and readable content. For example,
the tag above holds “Doors open at 6” in NFC Data Exchange Format (NDEF),
a standard format for messages on tags. Reading leaves the tag unchanged.

**Share.** Preview a message or press `S` to share the content just read.
The tag ID stays on the device. Use `F/X` to choose a method and Enter
to continue. Esc cancels.

- **Write a tag.** Check for a blank, writable tag with enough space.
  Confirm before writing, then read back the message to verify it.
  A used or read-only tag stays unchanged.
- **Share by tap.** Start [card emulation](device.md#caps) to present the
  message to a compatible reader. Stop after one complete read, after
  30 seconds or on cancellation, whichever comes first.

**Content.** Read and share plain text, web links, contact cards, map pins
and calendar events. Both sharing methods keep the record's format. For
example, a workshop invitation reaches the reader as a calendar event
with its date, time zone and duration.

| Sketch · Web link | Sketch · Contact card |
| --- | --- |
| ![Workshop guide with a sample link path](pictures/sketch-nfc-link.png) | ![Contact card with a name, group and role](pictures/sketch-nfc-contact.png) |
| **Sketch · Map pin** | **Sketch · Calendar event** |
| ![Map pin with simulated coordinates](pictures/sketch-nfc-pin.png) | ![Open workshop invitation with start time and duration](pictures/sketch-nfc-event.png) |

- Display the full destination of a web link before opening it. The sketch
  shows a fictional path. Reading a tag never opens a link automatically.
- **Opening a link (decided Dec 20, 2026).** Only an `http://` or `https://` address
  opens, with the scheme in any case. Any other URI, such as `tel:` or `file:`, is shown
  but never handed on, and Enter does nothing. So is an address with a space or a control
  character, which no valid address has. Enter on a web link asks with `kit.Confirmation`
  and the whole address: `Open https://example.org/events/open-day in the browser?`. Cancel
  starts selected, so a stray Enter opens nothing, and a held Enter answers nothing. Open runs `xdg-open` with the address, which hands
  it to the browser; `QUBIX_OPENER` names another program, as the tests do. A notification
  says `Opening in the browser`, then `Opened in the browser`, `No browser: xdg-open is
  missing` or `No browser could open it`. A browser that doesn't answer in 10 seconds is
  stopped, with `The browser didn't answer`. An address longer than 150 bytes isn't
  opened, as the dialog couldn't show it whole: Enter says `Address too long: not opened`.
  An address has no spaces, so it wraps where the line ends; one of 150 bytes takes five
  lines. Built and tested headless with stand-in programs; no browser has been tried on the
  device.

  ![The question before a link opens, with its whole address](pictures/nfc-open.png)
  ![The question with an address of 150 bytes over five lines](pictures/nfc-open-long.png)
- Preview the fields of a [vCard](https://www.rfc-editor.org/rfc/rfc6350)
  before sharing a contact.
- Check the latitude and longitude of a [map pin](https://www.rfc-editor.org/rfc/rfc5870)
  and show the exact coordinates before sharing.
- Preview the start time, time zone and duration of an
  [iCalendar event](https://www.rfc-editor.org/rfc/rfc5545).

Use Tab to inspect the source tag. Check the encoded message size against
the writable space on the destination tag. If it will not fit, offer a
larger tag or a temporary tap. The receiving app must understand the
NDEF record format.

**Music cards.** Link a card to an album in the [local music library](#local-music-and-bluetooth-receiver).
Tapping the card previews the album and track count. Enter starts playback.
Keep the current music playing while previewing another card. If the linked
album is missing, say so and leave playback alone. Press `S` to share
the title as text. The audio and the card-to-album link stay on the device.

### Simplified Chinese input

| Search |
| --- |
| ![find EN with the query s](pictures/search.png) |

**Built in the kit, Home search and every app that takes text.** Ctrl+Space switches between `EN` and `CN`. Letters
spell a word or a sentence, up to six candidates appear beside the cursor, 1 to 6 or Space choose, Fn+Z/C turn
pages, Enter keeps the letters and Esc cancels first. A word can cover the start of a
longer spelling, and the rest stays open. An apostrophe ends a syllable, as in `xi'an`. Chinese
text draws with a 12-pixel font. The dictionary and the font are
listed in the [README](../README.md#licence). [Terminal](#terminal), and so SSH, and the
[language apps'](#python) prompts use it too, and so do Editor, Files' forms, Calculator,
Messages, Keyboard's macro form, Infrared's names, the Store, the catalogue's search and
first-time setup. Tested headless.

**Decided and built: the words come from Rime.** Rime (librime) is a library for Chinese input.
It makes whole sentences and learns the user's words, all on the device. Thirty words, phrases
and sentences were typed into each, and the right result came first:

| Dictionary | Right of 30 | Resident memory |
| --- | --- | --- |
| the small one of the kit | 7 | part of each app |
| **Rime with Debian's Luna Pinyin** | 25 | 14 MB at the start, 25 MB after typing |
| Rime with the rime-ice data | 26 | 50 MB at the start, up to 100 MB after typing |

Debian's data is the default: it is one result behind, takes a quarter of the memory and comes
with `apt`. Rime-ice is an addition that the [user prepares](user-guide.md#typing). Measured in a
Debian 13 container on an arm64 computer; still to measure on the device.

- One program, `qubix-pinyin`, holds Rime for all apps. It starts when a field switches to `CN`
  and ends after three minutes without a letter of Chinese input, so its memory is only taken
  while someone types Chinese.
- Without Rime, and while its program starts, hangs or fails, the small dictionary goes on. The
  user is told once what to install.
- Rime learns from the words that are chosen, in a folder of the user. A password field has no
  input method, so nothing of a password is shown, sent or learned.

| A sentence | Without Rime, once |
| --- | --- |
| ![A spelling of 55 letters in Editor. The sentence has the first two rows of the popup and five shorter candidates share the third](pictures/editor-sentence.png) | ![The notice with the apt command over Editor](pictures/pinyin-notice.png) |

A page whose candidates are too wide for two rows of three gives the first a line of its own, or
two, and puts the others one after the other below it. Such a page can hold fewer than six. A
candidate is never cut. A spelling has up to 64 letters; where the line is too narrow for it,
its end shows.

Press **Ctrl+Space** in any Qubix text input to switch directly
between English (`EN`) and offline Simplified Chinese Pinyin (`CN`). Show
the active input language while editing. Keep the cursor, selection and
existing text in place. The interface language stays the same.

| Sketch · English in Files | Sketch · After switching and inserting 世界 |
| --- | --- |
| ![Renaming a folder with the EN indicator and Ctrl+Space hint](pictures/sketch-input-en.png) | ![The same field in CN with the name Hello 世界](pictures/sketch-input-cn.png) |

Use one input method across the launcher, bundled apps and app kit. This
includes Search, Settings, file names, Editor and its Find and Replace
fields, Messages, NFC, forms and dialogs. In [Terminal](#terminal) and
[SSH](#ssh), send committed UTF-8 text to the session. Preserve each
field's validation rules and byte limits.

Only the focused input handles the shortcut. Consume the key press and
its repeats once, without inserting a space or activating an app command.
Outside text entry, keep the usual navigation and shortcuts. Discard
unfinished spelling on focus loss so it cannot enter a different field.

| Sketch · Candidates below the cursor | Sketch · Candidates above the last line |
| --- | --- |
| ![Six numbered choices beside the underlined spelling shijie](pictures/sketch-pinyin.png) | ![The popup moves above the cursor on the last line](pictures/sketch-pinyin-bottom.png) |

Underline the spelling at the cursor. Show up to six numbered candidates
in two rows of three. Keep the popup inside the screen and above the key
hints. If there is too little room below the line, place it above. Keep
the document in place.

Press `1` through `6` to insert a candidate or Space for the first on the
current page. Use `Fn+Z` and `Fn+C` to change pages. Backspace edits the
spelling. Enter keeps the Latin spelling without submitting the field.
Esc cancels it before leaving Edit. If `Ctrl+Space` is pressed mid-word,
keep the spelling and show how to finish or cancel it before switching.
App shortcuts must leave typed letters alone.

For example, type `A`, press `Ctrl+Space`, type `nihao`, choose `1 你好`,
press `Ctrl+Space` again and type `B`. The result is `A你好B`.
The sketches use a sample dictionary and a host font.

Send committed text separately from key presses. Decode UTF-8 and measure visible
characters instead of bytes. Try a fallback font with Chinese glyphs two cells wide.
Test editing `A你好B`, wrapping and message byte limits. Do not save or suggest passwords.

### Python

| Python | Rust |
| --- | --- |
| ![convert.py, the interactive prompt and New script](pictures/python.png) | ![A cargo project and hello.rs above New program](pictures/rust.png) |

**Built: the first version, for Python, OCaml, Rust and Go.** One app has four tiles,
`python`, `ocaml`, `rust` and `go`, each with its own folder: `~/python`, `~/ocaml`,
`~/rust` and `~/golang`. Go's is not `~/go`, because Go's own tools keep their modules and
programs there. Enter runs a file on the output screen below with `python3`, `ocaml`,
`rustc` or `go build` and then the program (`cargo run` for a Rust project). T runs it in
Terminal instead, E opens it in Editor, and New opens Editor on a free name. For Python, OCaml and Go, **Interactive prompt** opens a Qubix
REPL screen, as in the sketch below, over the real interpreter: `python3`, `ocaml`
(entries end in `;;`) or `yaegi -i`. Up recalls, Ctrl+C interrupts, and Esc or Ctrl+D on an
empty line leaves. Ctrl+Space switches the entry between English and
[Pinyin](#simplified-chinese-input), and the title shows which. Rust runs files but has no
REPL: the REPLs available for Rust need more memory than the device has
([device](device.md#to-check)), so its list shows its files and then New program. The tools
come from the system; a missing one is named in a sheet over the list, with how to get it.
Tested on macOS and Linux and in an arm64 Linux container.

**Built: the output screen** (decided Dec 20, 2026), as in the sketch below. The file runs
on the app's own pseudoterminal, from the home folder, so the screen shows
`$ python3 python/convert.py`, then what the program prints, and errors with a bar beside
them. A line typed while it runs goes to the program, such as an answer to `input()`; it
follows the question on the same line, as on a terminal. Ctrl+C stops the program, Ctrl+D
ends its input, and Esc on an empty line stops it and returns to the list. When it has
ended, the last row says `Exited with status 0`, and the hints are Esc for the scripts, E
to edit, F5 to run again and T to run the same command in Terminal, for a program that
draws a full screen. T on the list does the same. Errors are told apart by how they start:
Python's traceback, rustc's `error:` or `error[E0425]:` up to the next blank line, a Rust
panic, the OCaml compiler's `File "..."` place followed by its `Error`, an uncaught OCaml
exception, and yaegi's errors. A line that a program prints, such as `errors: 0` or
`Line 3`, stays ordinary output. The test of a run uses a stand-in for `python3` on a real
pseudoterminal. On macOS, a file in each language also ran with the real tools, by hand.
On the device, Python's prompt, `input()` and Ctrl+C were checked on Dec 21, 2026. The other
languages say there which program is missing.
The interactive prompts of `python3`, `ocaml` and `yaegi` have live tests, which run
where the interpreter is installed. The one for `python3` also passes in an arm64 Linux
container.

**Built: New without a file** (decided Dec 20, 2026). New opens Editor on the first free
name, such as `untitled-1.py`, and writes nothing. The file exists, and is listed and
selected, once Editor saves it.

| Output | A failing run |
| --- | --- |
| ![convert.py printed 69.8 and exited with status 0](pictures/python-output.png) | ![A NameError traceback, marked as an error, and exit status 1](pictures/python-output-failed.png) |

**Built: Go.** Files are built with Go's own `go build`, from Debian's `golang-go`. On the
device the first run of a small program takes about 6 seconds and the next ones less than one;
through the interpreter it took 19 or more, and that needs `go` too. The prompt runs
in [yaegi](https://github.com/traefik/yaegi), a Go interpreter
written in Go: one static program of about 65 MB, which uses about 70 MB of memory at the
prompt. The `yaegi` package of Linux distributions is the older version 0, so Qubix builds
version 2 for the device and attaches it to its releases; the sheet for a missing `yaegi`
says so. Its types are checked before an
entry runs. yaegi can't stop a running entry: Ctrl+C ends the whole session, the hint says
`^c end` while an entry runs, and the screen says how to start a new one. Tested with yaegi
2.0.2 on Linux, x86-64.

| Python REPL | Go REPL |
| --- | --- |
| ![21 * 9 / 5 + 32 gives 69.8, with the next entry being edited](pictures/python-prompt.png) | ![21.0 * 9 / 5 + 32 gives 69.8 in yaegi](pictures/go-prompt.png) |

The Python tile opens recent scripts, **Interactive prompt** and
**New script**. Move with `F/X`. Selecting a script leaves it idle until you
press Enter to run it or `E` to open it in [Editor](#text-editor).

| Sketch · Python tile | Sketch · Run a recent script |
| --- | --- |
| ![Python with convert.py selected above Interactive prompt and New script](pictures/sketch-python-scripts.png) | ![Output from convert.py showing 69.8 and exit status 0](pictures/sketch-python-output.png) |

Enter runs the selected file on the output screen, which shows the output and the exit
status. Esc returns to the script list. T, on the list or once the run has ended, runs the
same command in [Terminal](#terminal).
**New script** starts a Python document in Editor. Save with `Ctrl+S`
so the file is available from the recent list.

| Sketch · Interactive prompt | Sketch · Edit the saved script |
| --- | --- |
| ![Python prompt with a conversion from 21 degrees Celsius and a second expression ready to run](pictures/sketch-python-prompt.png) | ![Editor showing convert.py with an unsaved change from 21 to 25 on line 2](pictures/sketch-python-editor.png) |

**Interactive prompt** opens `python3`.
Type an expression and press Enter. Use `Fn+F` to recall a command.
For example, `21 * 9 / 5 + 32` gives `69.8`. Change `21` to `25` and
run it again for `77.0`.

### Store

| Qubix's catalogue | Updating |
| --- | --- |
| ![Field Notes, Wave Log, Pocket Timer with an update, and Trail Map](pictures/store.png) | ![Pocket Timer downloading its update at 40%](pictures/store-details.png) |

| The official catalogue | Its categories on G |
| --- | --- |
| ![Four sample apps with their sizes, under the tabs All apps, Installed and Updates](pictures/store-official.png) | ![All apps, then the categories with their number of apps](pictures/store-official-groups.png) |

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

**What goes on Qubix's own shelf** (Dec 22, 2026): only an app that passes [`./qubix check`](qubix.md#check-an-app-before-you-share-it).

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
stays the user's. The [password prompt](#the-password-prompt) opens over the details when `sudo`
wants a password, after the download and its checks. Esc drops the download, and nothing has
changed.

**Built (Dec 21, 2026).** The catalogue with its categories, search and details, and installing, updating and
removing with `apt`. All but updating was tried on the device. Tested headless with a stand-in
for `apt` and a local web server, and with the real `apt` in a Debian container. The apps open from
[Home](#official-apps-on-home).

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
- [Home shows](#official-apps-on-home) every installed app that has a desktop entry in the stock
  launcher's applications folder. A new app is there when you
  leave the Store.
- Qubix keeps [its own keys](#official-apps-on-home) while one has the screen.

In both catalogues the Store opens on **Browse**. Press `Z/C` to change tabs,
`F/X` to move through apps and Enter to open details. Four apps fit on
screen. Each row shows whether you can install the app, already have it
or can update it.

| Sketch · Browse | Sketch · Installed |
| --- | --- |
| ![Browse lists four apps. Pocket Timer has an update.](pictures/sketch-store-browse.png) | ![Installed lists Wave Log, Pocket Timer and Trail Log.](pictures/sketch-store-installed.png) |

**Installed** shows the apps you have. **Updates** lists only apps with
a newer version available. Its tab shows the count even while you browse.
In this example, press `C` twice from Browse and Enter to see the update
for Pocket Timer. After a successful update, refresh all three lists and
the count. Cancelling leaves them unchanged.

| Sketch · Updates | Sketch · Search by share code |
| --- | --- |
| ![Updates shows one available update for Pocket Timer.](pictures/sketch-store-updates.png) | ![Searching for the example code N42 finds Field Notes.](pictures/sketch-store-find.png) |

Press Space from any tab to search by app name or share code, a short
identifier for an app. Enter opens the selected result. Esc returns
to the previous list. The apps and codes shown here are examples.

### Camera

| Camera at 2× | Gallery |
| --- | --- |
| ![The zoom scale at 2x beside a lighthouse scene, the shutter and the latest photo](pictures/camera.png) | ![The third of three photos](pictures/gallery.png) |

**Built: the first version.** Z/C zoom from 1× to 3×, Fn+F/X/Z/C pan when zoomed, Enter or 6
saves the zoomed part of the full frame as a PNG in `~/photos`, named by the local time, and
4 opens Gallery. A held key takes one photo. The screen goes on while a photo is saved, which
takes the device a few seconds: the shutter stays lit, and Enter takes the next photo once it
is done. The count and thumbnail change only after a successful save; when it fails, a
notification says why. On the device the built-in camera is read with `rpicam-vid` and
`rpicam-still`, turned by 180 degrees (`--rotation 180`), as the picture is upside down
without it. Both read the whole sensor (`--mode 1640:1232:10:P`), so the viewfinder frames
what the photo keeps. The screen says `Starting the camera.` until the first frame is
there. Out of the front the app lets go of the camera, for other programs, and starts it
again when it is back. A USB webcam is read through V4L2 (YUYV only); in the emulator `QUBIX_CAMERA` gives a drawn test scene or a PNG. The camera
screen fills the display without the bars; Gallery has them, with the photo from edge to
edge between them. Fn+H lists the keys of the camera screen. Gallery opens on the newest; Z goes to older photos and C to newer ones,
wrapping at the ends. Esc returns to the same zoom and framing. Tested headless, with
stand-ins for the camera programs. On the device, checked on Dec 21, 2026: the picture is upright,
a photo shows what the viewfinder framed at 1× and zoomed, one press takes one photo, and
the sensor is free while the app is out of the front. A webcam is untested.

At 1×, fit the entire photo on the screen. Keep its proportions
and use the side margins for controls. Leave the image clear from edge to
edge. The framing you see is what you save.

| Sketch · Full frame at 1× | Sketch · Zoomed to 2× |
| --- | --- |
| ![A lighthouse, birds and a boat between the zoom scale and shutter controls](pictures/sketch-camera-full.png) | ![Close view of the lighthouse with the zoom marker at 2×](pictures/sketch-camera-zoom.png) |

**Aperture** keeps the controls in two narrow strips. A marker on the left
scale follows the zoom level. On the right, the aperture icon flashes when
you take a photo. After a successful save, the count increases and the
thumbnail above `4` shows the latest shot. A failed save leaves both unchanged.

The sketches use an illustrated 4∶3 scene and example zoom levels.

Press `C` to zoom in and `Z` to zoom out. Enter or `6` takes a photo.
Press `4` to open Gallery. Use `Z/C` there to browse the shots.
Esc returns to the same framing.

### Games and demos

| Trace | Bank Shot | Key Lab |
| --- | --- | --- |
| ![The trace two moves from the first contact](pictures/trace.png) | ![The first beam bounced into a receiver, one of two](pictures/bank-shot.png) | ![QUBIX typed, X lit with ASCII 88](pictures/key-lab.png) |

**Built.** Trace, Bank Shot and Key Lab each open as a standalone app, on the page of
games. Tested headless.
The [developer catalogue](#app-templates) is on the page after it.

#### Trace

![Sketch of a circuit board with an orange trace, three contacts and chips blocking the path](pictures/sketch-trace.png)

Connect all three contacts. Press `F/X/Z/C` to extend the trace one cell
at a time. Avoid the chips, the edge and your own path. Space undoes
one move and Enter resets the board. On this board, three presses of
`C` reach the first contact.

#### Bank Shot

![Sketch of a rover facing a mirror with two ring-shaped receivers](pictures/sketch-bank-shot.png)

Light both receivers by bouncing a beam off mirrors. Turn the rover
with `Z/C`, drive forward or backward with `F/X` and fire with Space.
Each mirror turns the beam through a right angle. The title counts
distinct receivers hit. Enter resets the arena.

#### Key Lab

![Sketch of Key Lab showing QUBIX in the history, the X key highlighted and its ASCII value of 88](pictures/sketch-key-lab.png)

Type a letter or digit to light its key. The panel shows the
displayed character's ASCII code as a number and as eight bits.
For example, `X` is 88, or `01011000` in binary.

Space replays the last eight presses on the diagram. Esc stops playback
and clears the history. Only keys typed in Key Lab appear in the demo.

### First boot and keyboard guide

**Full walkthrough.** First launch starts with a greeting and five keyboard
lessons, which teach the keys that setup needs. A fresh image then
configures Linux and restarts. On the first arrival, Home offers the
launcher tour. It begins with the other seven lessons. Esc declines it.
Replaying the tour leaves Linux alone.

**English and Simplified Chinese Pinyin are always available.** There is
no language selection step. Teach [Ctrl+Space](#simplified-chinese-input)
in a working field. Keep text and focus in place when switching. The
interface language stays the same. Theme and key sounds are optional
launcher preferences.

*Interactive sketches.* Run `zig build catalogue` and open
`zig-out/setup.html`, or download the [offline demo](walkthrough.html).
The [preview](how-it-works.md#first-time-setup) simulates the tour and
system setup.

**Built on the device's screen.** The system runs the greeting, the twelve
lessons, Home's offer and the tour natively, with the kit's Ui. All 24 examples
open on the real screen: Home, the lock screen, Search, or the built-in app that
the system opens as Home does. The summary's preferences row is planned. OS setup
on a fresh image has its screens and checks, but applying only writes a summary
and changes nothing in Linux yet; it waits for the device. Tested headless with
simulated keys and a manual clock; the lessons also on the device. See
[how it works](how-it-works.md#the-walkthrough-on-the-device).

**The lesson screen.** *Built.* The greeting and every lesson centre a prompt
between corner marks: `$ ` and what the lesson types, in letters twice the size
of the system font. Typed letters are bright, the next one sits in the block
cursor, and those still to come are dim, as a shell suggests what comes next. A
key without a letter shows what it does, such as `Up` for Fn+F. The keys to
press follow under the prompt as small keys, those of a combination such as
Shift+A joined by `+`, while the cursor shows the result, `A`. The task and the
step sit at the bottom. The greeting puts the prompt left of the
cube. A line too long for the screen scrolls with the cursor.

| How the small keys light up | Why |
| --- | --- |
| A key is filled while it is down, a modifier too, before its letter comes | You see that the device noticed the key, and what is still missing |
| A tapped Shift, Sym or Fn stays filled until the next key. Two taps fill two keys, as for locking Shift | On the device a tapped modifier waits for the next key |
| The next key shows when the one before comes up | Otherwise a key would change before you saw it light up |
| A wrong key fills nothing, and the line under the keys says which one to try | Only the right keys are there to light up |
| After a lesson the key is Enter | It is the next key to press |
| The lesson for Pinyin shows its text field there instead | The candidates need the room |

The system can't see inside an app, because the app reads the keys itself. So
the system marks an example **done** itself only when it sees the result: a page
of Home, the lock screen, a search, Screen timeout in the settings file after
Settings, the number keys, apps closed and resumed in the switcher, GPS still
open after Editor, or every app of a list visited. That is 11 examples. In the
other 13 the result stays inside the app, such as a zoomed photo in Camera, and
only the app can see it. The system opens the app of an example with
`QUBIX_EXAMPLE` set to the example's name, and the app reports the example done
through the kit once it sees the result. Leaving the app then brings the guide
back as **done**. Without the report it comes back as **tried**. Tried examples
count apart in the progress, and All topics marks them **Tried**.

*Built; tested headless, not yet tried on a device.* All 24 examples can come
back as done. An example stays tried when the app is left before its result
shows, or when the result can't happen, such as a talk without a radio. Only the
keys of the user count, not what the app shows when it opens. The names are
stable, so an app can compare them. Settings and GPS get a name too, but the
system checks their examples itself.

| Example | Name | The app reports it done when |
| --- | --- | --- |
| One field, two inputs | `files-rename` | a folder is renamed to a name with a Chinese character |
| Editor | `editor-find` | a line was copied, and Ctrl+F then finds `square` |
| Calculator | `calculator-plot` | the graph of `plot(square(x))` is drawn |
| Find apps in Store | `store-code` | a search for the share code `N42` shows Field Notes |
| Messages and Radio | `messages-radio` | a talk is sent on Radio, and Tab is back in Chat |
| NFC cards | `nfc-share` | Share opens for the note of the tag |
| Camera | `camera-zoom` | a photo taken zoomed in opens in Gallery |
| Keyboard and mouse | `keyboard-mouse` | Modes switches from Type to Mouse |
| Audio scope | `scope-clipping` | a change of view brings Waveform, which marks clipping |
| Sub-GHz listener | `listener-bursts` | a change of view brings Bursts, the recent bursts |
| Infrared remote | `infrared-back` | after the Sound remote, the TV page with Back shows |
| Linux terminal | `terminal-columns` | the view switched to 80 columns and back to 40 |
| Run a script | `python-output` | a script has run to its end in the app, not stopped, with its exit status below its output |
| Settings | `settings-timeout` | (checked by the system) |
| GPS track | `gps-record` | (checked by the system) |

| Light the cube | A lesson | A combination |
| --- | --- | --- |
| ![The opening greeting with one letter typed, its prompt beside the cube](pictures/walkthrough-greeting.png) | ![The first lesson's prompt after a wrong key](pictures/walkthrough-lesson.png) | ![The Shift lesson: A in the cursor, and under it the keys shift, which is down, and a](pictures/walkthrough-shift.png) |

| The guide after an example | Done, back on Home | Tried in Camera | A list of apps |
| --- | --- | --- | --- |
| ![The guide after Turn the page, with the screen of the example](pictures/tour-guide.png) | ![Home with a check mark and done after the hint for Esc guide](pictures/tour-done.png) | ![The guide after Camera, marked tried](pictures/tour-tried.png) | ![Games and demos with trace seen and two apps still to try](pictures/tour-list.png) |

Details on the device, where the sketches are silent:

- **Replay.** Search on Home finds **Launcher tour** and **Keyboard guide**.
  Search stays behind a replayed guide, with its query.
- **Esc and Tab act on release** in the greeting, lessons and guide screens, so a
  hold can be practised. Holding Tab locks in the tour, but not in practice or
  before setup.
- **The offer** is a dialog over Home with **Tour** and **Later**. Enter takes
  the focused answer, Z/C move it and Esc means later.
- **Shift, Sym and Fn steps** are done by the key after them, since a modifier
  alone sends no key. That key arrives with its layer applied and says which
  modifier it carries: `A` with Shift, `!` with Sym. A `!` typed as Shift+1 on a
  computer asks for Sym, and a capital without Shift asks for Shift. A small
  letter does a Shift step, as the tap that ends Shift lock leaves it without
  Shift. Fn isn't reported with a key whose Fn layer gives another key, such as
  Fn+F, which arrives as up, so the arrow does the Fn step.
- **The guide** has no room for Fn+H in its hint bar, so it names it beside the
  next example. While an example runs on Home, the lock screen or Search, the
  hint bar shows its first key and **esc guide**. Once it is done, a check mark
  follows them, with **done** when it fits before the page dots.
- **In an app** the app's own hints show, and the app takes the keys. Fn+H shows the
  app's [help](#help-on-fnh). How to opens from the guide card, Home or a list.
  Quitting the app returns to the guide, or to the list in the network, sound and
  games examples.
- **The cube** of the typing breaks is the lock screen's cube at rest, smaller.
- **A fresh image** is one whose maker left the file `/etc/qubix/fresh-image`.
  Nothing else counts, so an existing system never runs OS setup.
- **OS setup on the device** lists the places of the time zone database
  (`zone.tab` in `/usr/share/zoneinfo`), each named after its city, with UTC
  first and the current offset read from its zone file. Without a database it
  falls back to the 24 sample places with their standard offset. Passwords show
  as stars, or as text after Ctrl+P, and stay in English. A wrong confirmation clears only the
  confirmation. A restart in the middle of setup starts it again; nothing typed
  is kept.
- **Wi-Fi in setup** lists the networks of a scan, strongest first, at most six,
  then **Hidden network** and **Scan again**. Enterprise networks show as
  unsupported. An empty or failed scan offers **Scan again**, **Hidden network**
  and **Continue offline**. The scan is a sample so far: the file that
  `QUBIX_WIFI_SCAN` names, `iw-scan.txt` under `QUBIX_LINUX_ROOT`, or three
  built-in networks.
- **A failed connection** offers **Retry**, **Change connection** and
  **Continue offline**, with the reason below. **A failed restart** keeps the
  finish screen and Enter tries only the restart again.
- **Scanning, connecting, applying and restarting** all go through one interface
  to Linux. Only its simulation exists: it connects to nothing, writes the
  choices to a file and restarts nothing.

| OS setup: time zone | Review and apply | Home offers the tour |
| --- | --- | --- |
| ![Time zone with par typed and Paris among the matches](pictures/setup-zone.png) | ![Review with every section done and the question before apply](pictures/setup-review.png) | ![The offer over Home with Tour and Later](pictures/tour-offer.png) |

| Wi-Fi networks of the scan | A failed connection |
| --- | --- |
| ![The sample scan: a secured, an open and an unsupported enterprise network, then Hidden network](pictures/setup-wifi.png) | ![Connection failed with Retry, Change connection and Continue offline](pictures/setup-connection-failed.png) |

| Start from | First launch | After the five lessons or Skip |
| --- | --- | --- |
| Fresh image | Greeting and five lessons | [Configure Linux](#set-up-a-fresh-image), review, apply and restart. Home offers the tour |
| Preconfigured image | Greeting and five lessons | Home offers the tour. Keep the existing account, network, clock and SSH settings |
| Existing installation | Greeting and five lessons | Home offers the tour. Preserve the Linux configuration and [default launcher](#switching-the-default-launcher) |
| Replay from Search on Home | Reopen the tour (`tour`) or the keyboard guide (`gui`) | Return to Home without running system setup again |

Importing settings from a preconfigured image still needs testing.

#### Walkthrough order

The greeting leads to the first five [keyboard lessons](#practise-the-keyboard):
letters, Shift, Sym, the arrows, and Esc and Tab. Finishing them or
pressing `0` continues to [OS setup](#set-up-a-fresh-image) on a fresh
image and to Home otherwise. On the first arrival, Home offers the tour
with **Enter tour** and **Esc later**. The tour starts with the remaining
seven lessons, then **Turn the page**. **All topics** lets you revisit an
example. The summary offers the full keyboard guide, preferences and Home.

**Why this order?** People switch on a new device to use it. Setup needs
only letters, Shift, Sym and the arrows, so the device works after about
25 key presses. The Home and Search lessons make sense once Home is on
screen, and the tour runs with the right clock and network.

#### Returning to the guide

Finishing an exercise opens the guide once. It shows the result, what you
learned and the next example. For example, pressing `C` three times on Home
reaches page two. The recap shows the selected Keyboard tile and explains how
to cross the page boundary with `Z`.

There is no countdown. Enter starts the next exercise, as it moves on in
the greeting, lessons and setup. Esc resumes the same attempt and Tab
opens all topics. For 0.3 seconds after the guide opens, the keyboard
ignores Enter, so a double press cannot skip an example. After resuming, you can keep exploring
without another automatic interruption. Returning early shows **paused**.
Skipping leaves that exercise incomplete.

#### Typing in the tour

**Light the cube.** Each typing break lights one face of the Qubix cube.
Correct letters fill in the face as you type. Each character of the final
greeting lights one square. Use the keyboard or the buttons beneath the screen.

1. **Opening.** Type `hi` and press Enter to start the first five lessons.
2. **Halfway.** After the network tools, hold Shift and press Q. The
   on-screen Shift button also works as a one-shot modifier.
3. **Finale.** After Games, type `Hi Qubix!`. Use Shift for the capitals,
   Space between the words and Sym then 1 for the exclamation mark.
   Enter opens the summary.

There is no timer. A wrong key leaves correct letters in place. Backspace
undoes the last input. Tab skips the exercise. In the opening, Esc skips
the greeting and lessons and goes to setup or Home. In the later breaks,
Esc opens the summary. Skipping the greeting still opens the five lessons. Use the three jump buttons in the
browser to practise the greetings without repeating the tour.

#### Explore the launcher

The preview groups 24 examples into six topics. It shows the [Home](#home) layout, status bar, page dots, key hints,
tile selection and [themes](#themes) in use. Teach the required actions
on the device before asking for them. The example must work with the
browser sidebar hidden and without opening help.

Each exercise opens on the app with its selection and current values visible.
Show what the first key will do in the hint bar. The user can act immediately.
Reserve the full page of instructions for review.

**Full-size app.** Keep text at its usual size and use the
existing hint bar for the action and its effect. In [Settings](#settings)
Display starts highlighted. Press Enter to see Screen timeout at **2 min**.
Tap `C` once to set it to **5 min**. Press Esc to check the Display summary.

When resuming a completed exercise, leave space between the last key hint and the check mark.
Add **done** only when it fits. Keep the Home page dots visible. In
[Messages and Radio](#lora-text-and-voice), the check mark alone leaves room for
all three actions, including **Esc guide**.

The [walkthrough sketch](how-it-works.md#browser-catalogue) shows the task above the
simulated screen. After success it names the next example. **Try again**
keeps completed exercises in the progress count.

In [Quick Controls](#customising-quick-controls), replace Airplane with EXT power.
After `D`, follow the hints through Esc, Space, `quick`, Enter, `3` and `7`.
If you try a number in the six-row panel, the hint explains how to get
back to Home for Search.

Follow the hint bar for the next action and the way back. Esc cancels
an unfinished spelling, closes Search or returns from an app before it
opens the [tour guide](#returning-to-the-guide). On Home, one Esc opens it.
Replay the [keyboard guide](#practise-the-keyboard) from Search or the tour summary.
**Guides are replayed through Search.** On Home, press Space, type `gui` and press
Enter for **Keyboard guide**, or type `tour` for **Launcher tour**. Home has no tile
for them, and Fn+H on Home shows its keys.

**How to** shows three steps for each example, including where to start,
what needs setting up and which keys to use. Open it from the browser
or press `Fn+H` during an exercise or on the guide card. Esc closes the
instructions and keeps your place. Fn+H also works in a text field, where
`?` types as usual.
Use the keys shown in the exercise. Keep project names, sources and
unresolved design questions out of the instructions. In the network,
audio and games examples, Esc opens a list for that exercise. Select
another app with `F/X` and Enter. From the list, Esc opens the guide.

**Keys follow the screen.** On Home, `C` moves right, including across
page boundaries. In Search it types `c`. On an adjustable row, `Z/C`
changes that row's value. To compare colours, open **Theme and key sounds**
and select **Theme**. Esc cancels the change. In any launcher example or guide card,
[hold Tab to lock](#esc-and-tab). A short tap keeps its local action.
During [keyboard practice](#practise-the-keyboard), holds are simulated.

| Topic | Examples | Try it |
| --- | --- | --- |
| Home | [Navigation](#home), [Lock](#lock-screen), [Quick Controls](#quick-access-to-settings), [Settings](#settings) | Lock during a search and unlock to resume typing. Press D, then Esc to return Home. Press Space, type `quick` and press Enter. Press 3 for Airplane, then 7 for EXT power. |
| Typing | [Search](#search), [bilingual input](#simplified-chinese-input), [Editor](#text-editor), [Calculator](#calculator) | Press Space to get the `~$` prompt. Press Fn+M, then Fn+L. Type `ssh`. In [Files](#files), Tab shows N, M, R and D; R renames. In Editor, press Enter, Ctrl+M, Fn+X and Ctrl+C to copy a selection, then Ctrl+Tab twice and Ctrl+F. Plot a curve in Calculator. |
| Apps | [Store](#store), [number shortcuts](#number-keys-on-home), [app switcher](#app-switcher), [network tools](#network-ssh-and-tailscale) | Try 2 on each page. Tap Tab on GPS, press X and Enter for Favourite key, then 7, and try it from page one. In Editor press Fn+Tab, Z and Backspace to close Settings, then Enter to resume GPS. |
| Sharing | [Messages](#lora-text-and-voice), [NFC](#nfc), [Camera](#camera), [keyboard and mouse](#keyboard-and-mouse) | Press Tab in Messages. Hold Space and release to see the incoming text. In Camera try C, 6, 4, Esc and Z. In Keyboard, press Enter for USB, Fn+Esc to send Escape, Fn+Space for Modes and 2 for Mouse. |
| Sensors | [GPS](#gps-track-logging), [Audio scope](#audio-scope), [Sub-GHz listener](#sub-ghz-listener), [infrared remote](#infrared-remote) | Use C to compare readings, waveform and spectrum, or recent radio activity. In GPS, hold Esc, press Space, E and Enter for Editor, then Fn+Tab, Z and Enter: GPS kept recording. In Infrared, tap Tab for Sound and again for TV. Press N for page two. |
| Tools | [Terminal](#terminal), [Python](#python), [Recorder](#voice-recorder) and [Tracker](#chiptune-tracker), [games and demos](#games-and-demos) | Compare terminal widths and inspect script output. Press Space to record and R to save. Read Timed Notes, try a step pattern and explore the three standalone apps. |

**Try both inputs.** The rename example starts in [Files](#files). Tab
shows N, M, R and D, and R renames the selected folder, Hello. Add a space,
press Ctrl+Space, type `shijie`, then choose `1` for 世界. Switch back
with Ctrl+Space and add `!`. The sketch uses a small sample dictionary and a host font. The
same switch works in the Search and Store demos and editable setup
fields. A Linux username still has to pass validation.

**Find an app.** In Store, press C twice to see Installed and Updates.
Press Space and type `N42` to find Field Notes. The sample search and
app previews work offline. No apps are installed.

#### Set up a fresh image

The sketches use [Settings](#settings) rows,
the kit's title and hint bars, and the [Qubix themes](#themes).
Use `F/X` to move, `Z/C` to change a value and Enter to advance. In a field,
letters type. Use Tab or the arrow buttons to move. Esc goes back.

1. **Time zone.** Type part of a city or region, such as `par` or
   `america`. Matches start with the typed text. Tab moves to the list,
   which shows each place's local time and UTC offset. Enter picks one.
   The choice is a zone of the Linux time zone database, such as
   `Europe/Paris`, so summer time changes by itself. Review shows the
   place and its current offset. Continue needs a pick. `utc` finds UTC.
   The sketch lists 24 sample places.

   **Why a place?** People know where they are, not their offset. A fixed
   offset is wrong for half the year wherever clocks change.
2. **Device name.** Choose **Use sample** or type a fictional name using
   letters, digits and internal hyphens.
3. **Local account.** Enter a lowercase Linux username. Press Enter on
   Password and Confirm to supply matching samples. Try **Password mismatch**
   to correct the confirmation without starting over.
4. **Connection.** Choose a secured or open Wi-Fi network, rescan, or enter
   a hidden network name and select its security. Enterprise networks are
   marked unsupported in the sketch. For Ethernet, choose automatic
   addressing (DHCP) or supply a sample IPv4 address with prefix, gateway
   and optional DNS. A failed connection offers retry, change or offline.
5. **Date and time.** Use network time when connected. Offline setup and a
   failed sync let you enter the date as `YYYY-MM-DD` and 24-hour time as
   `HH:MM`. The preview checks calendar dates.
6. **Remote login.** Leave the SSH server off unless you want another
   computer to sign in to the CardputerZero. The [SSH app](#ssh) connects
   in the other direction and works independently of this choice.
7. **Review and apply.** Check only the six system sections. Open a row
   to correct it. Choose the last row and press Enter to confirm. Retry
   a failed apply or return to review. A failed restart retries only
   the restart.
8. **Home.** Replay the launcher tour or keyboard guide. On hardware,
   check the clock, the account and [Network](#network) after restarting.
   These checks are still pending.

Use fictional values. The preview simulates credentials, network changes
and restart. **Reopen** simulates an interruption in the same tab.
During OS setup it clears credential flags and resumes the first
unfinished section. **Reset** restarts the current example or returns to the opening greeting.
Jump links and failure buttons belong to the browser preview.

#### Practise the keyboard

Practise each sequence on the keyboard or use the highlighted key below the
display. The prompt on the screen shows what the sequence types, with the next
key in the cursor and a combination's keys under it. Backspace undoes a step. Enter advances after a correct sequence.
Press `Fn+H` to browse shortcuts and Esc to return to the same step. Select a
lesson in the sidebar to repeat it. Press `0` to skip the remaining lessons.
When replaying the guide, finishing or skipping returns to the previous screen.

Lessons 1–5 come before setup. Lessons 6–12 open the launcher tour.
Replaying the guide runs all twelve.

| Exercises | Try it | Expected result |
| --- | --- | --- |
| 1–2 · Letters and Shift | Type `abc`, then hold Shift for `A` | `abc`, `A` |
| 3–4 · Symbols and functions | Tap Sym before each of `1 2 3`. Try Fn with `F X S D` | `!@#`, up, down, quieter, louder |
| 5 · [Esc and Tab](#esc-and-tab) | Tap and hold each key in turn | Back, Home, Tab and Lock stay inside practice |
| 6–8 · Shift modes | Tap once before `ab`, tap twice before `abc`, then unlock and type `a` | `Ab`, `ABC`, `a` |
| 9 · Mix the layers | Type `Hi Qubix!` with Shift and Sym | `Hi Qubix!` |
| 10–11 · Home and Search | Press `C`, Space, then type `f` and press Fn with `X` | Move right, open Search, type a letter and move down through results |
| 12 · [Pinyin](#simplified-chinese-input) | Press Ctrl+Space, type `nihao` and select `1` | Commit the sample candidate 你好 |

Use the on-screen keys for combinations the computer reserves. The keyboard exercise
simulates modifier states and one Pinyin candidate. Real keyboard indicators,
input methods and account setup still need [device tests](device.md#to-check).

### Local music and Bluetooth receiver

**Built on Dec 22, 2026.** Playing songs, all three looks and one song following another without a gap were
tried on the device, and so was becoming visible; receiving from another device wasn't yet. **Music** plays
the songs on the device, and it plays what another device sends over Bluetooth: a laptop, a phone, a tablet or another computer. The app calls these
two its **sources**.

**The player** opens first. It shows the cover, the title, the artist, the time and the volume. It has three
looks, and `V` changes from one to the next and names it. Music keeps the look for the next time.
All songs and covers in these pictures are invented.

| Cassette | Record | Minimal |
| --- | --- | --- |
| ![Night Bus on the label of a cassette, with its cover beside it](pictures/music-cassette.png) | ![The cover as a sleeve with a record half out of it](pictures/music-record.png) | ![The cover on the left, and the title in large letters beside it](pictures/music-minimal.png) |
| **In orange** | **No cover** | **From another device** |
| ![The cassette in the orange theme, with the same colours in the cover](pictures/music-cassette-orange.png) | ![A note on a tile in the place of the cover](pictures/music-no-cover.png) | ![Glass Garden from Sample Laptop on the record](pictures/music-remote-record.png) |

| Look | What it shows |
| --- | --- |
| Cassette | The title is on the label of a tape. Its reels turn, and the tape winds from one to the other as the song plays. The cover is beside it. |
| Record | The cover is a sleeve with a record half out of it. The record turns and the arm moves inwards. |
| Minimal | The cover fills the left side. Beside it are the title in large letters, the artist and a thin line for the time. The volume shows only while you change it. |

| Key | In the player |
| --- | --- |
| Space | pause and go on |
| Z and C | the song before and the next one |
| F and X | volume |
| Enter | the songs |
| S | the sources |
| V | the look |

Z in the first three seconds goes to the song before, and later to the start of this one. The songs
play in the order of the list, one after the other without a gap, and stop at its end.

Nothing moves while the music is paused, and nothing is drawn while the app isn't in front.
The music goes on when you go Home, and the [app switcher](#app-switcher) shows that it plays.

**The songs** are a list with a small cover, title, artist and length for each. They come from the Music
folder of the user and the folders in it, sorted by artist, album and track. The folder is
`~/Music`, or the one that the desktop has set. The files are MP3, FLAC, Ogg, Opus, M4A and WAV.
Music reads up to 5000 songs in up to 2000 folders, 10 deep. It says when there are more. It skips
links that lead out of the folder. A file that can't be played is named and skipped, and after ten of
those in a row Music stops.

![The list of songs with small covers in their own colours, and Night Bus selected](pictures/music-songs.png)

Playing needs `ffmpeg`, which the stock device has. Without it Music says what to install.

**Covers** always keep their own colours and their whole picture (decided on Dec 22, 2026). Music only makes
them smaller, and never recolours, dots or cuts them. One that isn't square gets empty space beside it. The
cover comes from the music file, or from a picture in the same folder. Over Bluetooth many devices send
only the title and the artist. A song without a cover shows a plain placeholder in the colours of the theme,
which doesn't pretend to be a cover.

**The sources** are Songs here and Bluetooth.

| Visible to others | A new device asks |
| --- | --- |
| ![Bluetooth, visible for 2:58, and the name to choose on the other device](pictures/music-visible.png) | ![Let Sample Laptop play music here? It must show the code 482 913 too](pictures/music-question.png) |

- Enter on Bluetooth makes the device visible to others for 3 minutes, and only then. It says how
  to connect: open Bluetooth on the other device and choose this one's name.
- Bluetooth is as before once a device has connected, when you press Enter again, when you go Home,
  when you quit, and at the next start if Music crashed.
- A new device can play only after you allow it. Both screens show the same code. No answer for 55
  seconds means no. The bond with a device that you refuse is removed, and it can't ask again
  until you make this one visible again.
- An allowed device may send music and take the keys for pause and skip, and nothing else. Music
  doesn't mark it as trusted, as that would open every service to it.
- A song that plays here pauses when the other device starts. The keys for pause and skip then
  act on the other device.
- Unplugging the headphones pauses the song, and mutes a stream from another device, so the
  speaker never starts by surprise. Space goes on.
- Music never turns a radio on or off. When Bluetooth is off, blocked or not there, it says so.

Tested with invented songs and a stand-in for Bluetooth, and in a container of Debian 13 with ffmpeg,
PipeWire, a real D-Bus and a stand-in for BlueZ, Linux's Bluetooth service. **To try on the device:**
the sound, a real laptop and phone, the unplugged headphones, and how much of the processor it takes
([hardware tests](hardware-tests.md#8-music)).

The [Bluetooth A2DP sink role](https://pipewire.pages.freedesktop.org/wireplumber/daemon/configuration/bluetooth.html)
does the receiving. *Planned:* [NFC music cards](#nfc) start their album here. Until then the card says so: Music
may play in the background already, so the system has to hand it the album.

### CC1101 cap ideas

Of the six extras reviewed for the [cap](device.md#caps), only music cards
are in the plan, as part of [NFC](#nfc). Keep the other ideas here for
future consideration.

| Idea | Example | What needs checking |
| --- | --- | --- |
| Sensor log | Chart temperature from your own outdoor sensor | Support one compatible sensor protocol first |
| Channel activity | Compare the fraction of time each channel is busy | Calibrate the noise threshold and show gaps between samples |
| Signal meter | Find your own beacon with a peak marker and optional audio cue | Signal strength varies with reflections and antenna direction |
| Range diary | Compare reception at named checkpoints during a walk | Use manual labels since the GPS cap uses the same connector |
| NFC inventory | Tap a tagged parts box to open its local list | Handle unreadable tags and duplicate identifiers |

## The guides

**Decided on Dec 22, 2026,** after a review of every guide against the source, once as a new owner of the device and once as a
maker.

| Choice | Why |
| --- | --- |
| [Using Qubix OS](user-guide.md) starts with a table "I want to" and the few words that a newcomer can't know, such as cap and side switch | People open a guide with a question, not to read it from the start |
| Each app there has its keys, its files, what it needs and what doesn't work yet | These are the questions that the screen can't answer |
| What was tried on a real device is said in the place where it matters | A reader must be able to tell what to rely on |
| One switch and one port have one name everywhere: the side switch, on Host or Slave, and the right USB-C port | Three names for one switch made ADB look broken |
| The guides give the paths of the installed Qubix OS first, then those of a test copy | Most people will install it |

### Names

**Decided on Dec 22, 2026,** because "installed one" and "pushed one" didn't say that both are on the device. Guides, screens and
messages use these names and no others:

| Name | Where it is | What it is |
| --- | --- | --- |
| **Qubix OS** | on the device | the one you use. It is installed from the package, stays there and can start with the device |
| **test copy** | on the device, in the folder `~/qubix-dev` | a second Qubix OS that a developer sends over with `./qubix push` to try a change. It has its own apps, settings and files. When it stops, what was open before comes back |
| **emulator** | on your computer | a window that imitates the device. It puts nothing on the device |
| **stock launcher** | on the device | the home screen that the device came with |
| **your app** | in a folder on your computer, until you install it | an app that somebody makes with `./qubix new` |
| **side switch**, on **Host** or **Slave** | on the case | chooses whether the device uses USB devices, or a computer uses the device |

- The user guide doesn't mention the test copy at all: who only uses the device never meets it. [The ./qubix
  command](qubix.md#which-command-do-i-need) starts with a table of what you want to do and the command for it.
- "Installed Qubix OS" is only for a sentence that also speaks of the test copy.
- A name says where the thing is or what it is for, not by which command it came there.
- A new name goes into this table first, and is explained where a guide uses it first.

## Which language for what

| Part | Language |
| --- | --- |
| The system and its tools | Zig |
| The emulator | Rust |
| Scripts | OCaml; if that can't work, Python; if that can't work, sh |

## Open questions

- **Is the anti-aliased text sharp enough on the real display?** If not, we compare it with a pixel font.
- **How far should the emulation go?** Today the app runs natively. The emulator could also run the real
  Linux binary of the device.
- **The colour for warnings.** It must differ from orange.

---

[README](../README.md#documentation) · [Building](building.md) · [Making apps](make-apps.md) · **Design** · [Plan](plan.md) · [How it works](how-it-works.md) · [Device](device.md)
