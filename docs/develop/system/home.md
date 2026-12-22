# Home

![The home screen: a title bar, six tiles and a bar with key hints](../../pictures/home.png)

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
- An app can [turn its pages the same way](components.md#pages-that-turn-as-on-home), if its developer asks for it.
- The dots show the page. From seven pages on they don't fit beside the hints, and the bar shows
  a number instead, such as `7/18`.
- Tab opens the [menu of a tile](#the-menu-of-a-tile), which moves and hides it.

**Why tiles?** They are easy to read and to hit with four keys. For speed there is search.

Every tile opens a first version of its app. See [the tools](../apps/README.md#tools-in-the-first-version) for
what each does and [which network tools are on the first page](../apps/network.md).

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
[Installed apps](../apps/README.md#installed-apps) come after these pages, the newest last, and so do
[official apps](official-apps.md#official-apps-on-home) that you install later. This is the order Home starts with, and you can change
all of it.

| The demos | More pages than dots |
| --- | --- |
| ![The page of demos: catalogue and christmas-tree](../../pictures/home-demos.png) | ![Home with many installed apps: the bar shows the page as a number](../../pictures/home-many.png) |

### The menu of a tile

**Built on Dec 21, 2026; tested headless and on the device.** Tap Tab on a tile. Holding
Tab still [locks](keys.md#esc-and-tab).

| Tab | Move | Favourite key |
| --- | --- | --- |
| ![The menu of files: Move, Favourite key, Hide and Reset Home](../../pictures/home-menu.png) | ![Files carried to the second page, with a frame around it](../../pictures/home-move.png) | ![The four favourite keys and what each opens](../../pictures/home-favourite.png) |

- **Move** carries the tile with `F X Z C`, also over the edge to another page or to a new
  last page. On a full page it changes places with the tile there; on others it goes in between.
  Enter drops it, and Esc puts everything back.
- **Favourite key** gives the app `7`, `8`, `9` or `0` ([number keys](#number-keys-on-home)).
  An app has one favourite key. Press its own key again to take it away.
- **Hide** takes the tile off Home. [Search](search.md) still finds the app, with **Hidden** as
  its second line, and Tab there puts it back on Home. Settings and the last tile can't be
  hidden, so there is always a way back.
- **Reset Home** brings back the first order and every hidden app, but not the official apps that
  [were there before Qubix](#all-apps). It asks first, with Keep selected. Favourite keys stay as
  they are.

Home keeps the order in `home.conf` beside the settings file, also through a restart. An app
that the file doesn't name is added at the end, so a broken file never loses an app
([how it works](#how-the-order-is-saved)).

### All apps

**Built on Dec 22, 2026, with Remove; tested headless and on the device.** Home has
the apps you want there. **All apps** has every app: built-in, installed and official.

| All apps | Tab on an app |
| --- | --- |
| ![Ten apps in two columns with Dice Cup selected, and the mark official beside Camera and Dice Cup](../../pictures/all-apps.png) | ![The menu of Dice Cup: Add to Home, Favourite key and Remove](../../pictures/all-apps-menu.png) |

The official apps in these pictures are invented.

- **`a`** on Home opens it, and the bar at the bottom of Home shows the key. `a` or Esc goes back
  to Home, with the same tile selected as before.
- It has two columns, so ten apps fit on the screen. They are in order of name; capital letters
  make no difference. An official app has the mark **official**, because one can have the name of
  a built-in app. A long name is cut and scrolls while it is selected.
- `F X Z C` move. Left and right go on at the end of a row. A bar at the right shows which part of
  the list is in view.
- Enter opens an app, and closing it goes back to Home. Space opens [Search](search.md), and Esc there
  comes back to All apps. `d` opens [Quick Controls](quick-controls.md#quick-access-to-settings), as on Home.
- Tab opens the menu of an app: **Add to Home** or **Hide from Home**, and **Favourite key**. Settings
  and the last tile stay on Home. **Remove** is there where the app [can be removed](official-apps.md#remove).
- After Hide on Home, a line says that the app is in All apps now, and with which key to get there.
- A held `a` opens the screen once and doesn't go back.

**Which apps start on Home?** The built-in ones, and each app that you install later. The official
apps that were there before Qubix start only in All apps, since several do what a built-in one does.
Home remembers which those were. An older Qubix had them on Home: they go off it once, at the first
start of this version. Reset Home takes them off Home again. An SD card image of Qubix comes
without them, so there everything you install goes on Home.

### Long names

**Built on Dec 21, 2026; tested headless and on the device.** A name too long for its
tile is cut and ends in `~`. Select the tile, and after a second the name scrolls to its end,
waits a second and starts over. The title of a tile's menu does the same. The system asks for
frames only while a name scrolls on the lit screen.

| Selected | Three seconds later |
| --- | --- |
| ![The tile moon-phase~ selected](../../pictures/home-installed.png) | ![The same tile, showing the end of moon-phase-calendar](../../pictures/home-scrolled.png) |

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
browser, open **Shortcuts and favourites** (`#pins`) in the [tour](first-start.md#explore-the-launcher).

`F/X/Z/C` and Enter still work. Press Space to [search](search.md). In Search,
numbers type into the query. Apps keep their own number keys.

## How the order is saved

[layout.zig](../../../system/layout.zig) keeps which app is on which page. It saves the order in
`home.conf` beside the settings file, with a line for each page, one for the hidden apps and one for
the official apps that were there before Qubix:

```
# The order of Home: a line for each page, one for the hidden apps, and one for the
# official apps that were there before Qubix.
page settings, files, terminal, network, ssh, tailscale
page gps, messages, pixel-pet
hidden scope, official:camera
before official:camera
```

The file only orders apps. The system first lists the apps there are, then puts them where the
file says. An app without a place is added at the end; a built-in app goes to the page of its
kind when that still has room. Unknown names and broken lines are passed over, so a damaged file
costs the order and never an app. The system writes the file when the order changes or an app
is new, under a temporary name that it renames, as with the settings. Without the file, Home
starts with the order in [apps.zig](../../../system/apps.zig).

The line `before` is there also when it names no app. A file without it comes from an older version,
or there is no file yet. Then the system takes all official apps that it finds as there before
Qubix, takes them off Home and writes the line at once. So this happens only once: an official app
that comes later goes on Home, as any new app does. An app from before that you add to Home is on
a `page` line and stays there. **Reset Home** hides it again. The line can name only official apps,
so a broken one never hides another.

To go back to the first order, choose **Reset Home** in the menu of a tile, or delete the file while
the system isn't running. Without the file, all official apps there are now count as from before.

[home.zig](../../../system/home.zig) draws the tiles and has the menu that Tab opens. Home gets the
tap when Tab is let go, as a hold locks. While a tile is carried it works on the same layout
and keeps the one before, which Esc brings back.

[all.zig](../../../system/all.zig) draws [All apps](#all-apps) from the same list of apps, so it has
every app whatever `home.conf` says. It sorts them by name each time it draws and keeps no order of
its own. The menu there is Home's, opened for an app of the list instead of the selected tile. The
hint bar of both screens has narrower gaps than the others (`BarSpacing.tight` in
[widgets.zig](../../../kit/widgets.zig)), so that Home's four hints and the page dots fit. From seven pages
on the dots don't fit, and Home shows a number, such as `3/7`.
