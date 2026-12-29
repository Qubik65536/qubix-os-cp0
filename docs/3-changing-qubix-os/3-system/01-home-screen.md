# Home Screen

Home is the first screen. It shows your apps as tiles, on pages. All Apps, behind `a`, lists every app.
Source: [home.zig](../../../system/home.zig), [layout.zig](../../../system/layout.zig), [all.zig](../../../system/all.zig),
[apps.zig](../../../system/apps.zig) and [season.zig](../../../system/season.zig).

![Home has a title bar, six tiles and a bar with key hints.](../../pictures/home.png)

## What It Does Now

| Key | What It Does |
| --- | --- |
| F, X, Z, C | Move to another tile. Past the right or left edge the page turns. |
| L, M | Go to the page before or the next page. The selected tile keeps its place. |
| Enter | Open the app. |
| 1 to 6 | Open a tile of this page. |
| 7, 8, 9, 0 | Open a [favourite](#number-keys-on-home). |
| Space | Open [Search](02-search.md). |
| A | Open [All Apps](#all-apps). |
| D | Open [Quick Controls](03-quick-controls.md). |
| Tab, Tapped | Open [the menu of the tile](#the-menu-of-a-tile). |

- **The title** is the prompt of the device: the user and the host name, such as `ada@cardputer:~$`. A longer one than 22 characters shows without `:~$`, and is then cut.
  The emulator shows `qubix@cp0:~$`.
- **The battery** shows its charge in percent. On the charger a lightning bolt takes the place of the percent sign: orange while the battery charges, muted when it is full
  and takes no current. A full battery that stays on the charger drops to about 97% before it charges again. That is normal, and spares it.
- **The dots** show the page. From seven pages on they don't fit beside the hints, and a number shows instead, such as `7/18`.

### Pages

Six tiles fit on a page. The pages go round: after the last comes the first. A held key stops at the end, and a new press goes on.

| Page | Apps |
| --- | --- |
| System | Settings, Files, Terminal, Network, SSH, Tailscale |
| Radio and Hardware | Keyboard, GPS, Messages, Listener, NFC, Infrared |
| Media | Music, Camera, Recorder, Scope, Tracker |
| Tools | Store, Calculator, Satellites, Aircraft, Radio |
| Code | Editor, Python, OCaml, Rust, Go |
| Games | Trace, Bank Shot, Key Lab, Snake, Tank Battle, Road Fighter |
| Arcade Games | Starwave, Brickfall, Apex, Gridlock, Overclock |

The last three games and the arcade games are there only if they were built. Then come the apps that you installed, and the [official apps](19-official-apps.md#official-apps-on-home) that you installed later. An app that Home finds for the first time comes after those that it
knows. When it finds several at once, as at the first start, they come in order of name, as nothing says which came first. This is the first order, and you can change all of it. [The last page](#the-last-page) comes after all of these.

| The Games | The Arcade Games | More Pages Than Dots |
| --- | --- | --- |
| ![The page of games has the tiles Trace, Bank Shot, Key Lab, Snake, Tank Battle and Road Fighter.](../../pictures/home-games.png) | ![The page of arcade games has the tiles Starwave, Brickfall, Apex, Gridlock and Overclock.](../../pictures/home-arcade.png) | ![Home has many installed apps, and the bar shows the page as a number.](../../pictures/home-many.png) |

### The Last Page

| Most of the Year | Around New Year |
| --- | --- |
| ![The last page of Home has only the tile Catalogue.](../../pictures/home-last.png) | ![The last page of Home has the tiles Catalogue, Christmas Tree and Firework.](../../pictures/home-seasonal.png) |

The last page of Home is always the same one, and only these three apps can be on it. Like all optional apps, each is there only if it was built.

| App | First Day | Last Day |
| --- | --- | --- |
| Catalogue | Always | Always |
| Christmas Tree | Dec 10 | Jan 5 |
| Firework | Dec 20 | Jan 20 |

- **No other app goes there.** A new app goes to the page before it, or to a new page before it when that one is full. A tile that you move stops there too.
- **The menu of these tiles** has no Move. Hide works, and lasts until **Add to Home** in All Apps or Tab in Search, which bring the tile back to this page. For a seasonal app both offer that only in its season, as no tile would come at another time.
- **The page is gone** only while all of its apps are hidden or out of season.
- **The tiles change at midnight,** also while Home is open. An open menu isn't touched until it closes. When the selected tile goes, the nearest one is selected.
- **All Apps and Search** have the two seasonal apps all year, and open them.
- **A device that doesn't know the date** shows no seasonal app: its clock starts on Jan 1, 1970.
- **`QUBIX_SEASONAL_DATE=2026-12-26`** gives another date for this page, for tests and to look at it at any time. A date that no calendar has, such as `2026-02-30`, counts as none.

### The Menu of a Tile

| Tab | Move | Favourite Key |
| --- | --- | --- |
| ![The menu of Files has Move, Favourite Key, Hide and Reset Home.](../../pictures/home-menu.png) | ![Files is carried to the second page, with a frame around it.](../../pictures/home-move.png) | ![A list shows the four favourite keys and what each opens.](../../pictures/home-favourite.png) |

- **Move** carries the tile with F, X, Z and C, also to another page or to a new one before the last. On a full page it changes places with the tile there. On others it goes in
  between. Enter drops it, and Esc puts everything back.
- **Favourite Key** gives the app 7, 8, 9 or 0. An app has one. Press its own key again to take it away.
- **Hide** takes the tile off Home, and a line says that the app is in All Apps. [Search](02-search.md) still finds it.
- **Remove** is there for an app that [can be removed](19-official-apps.md#remove).
- **Reset Home** brings back the first order and every hidden app, but not the official apps that were there before Qubix OS. It asks first, with Keep selected.
  Favourite keys stay as they are.

### All Apps

| All Apps | Tab on an App |
| --- | --- |
| ![Ten apps are in two columns. Dice Cup is selected, and the mark Official is beside Camera and Dice Cup.](../../pictures/all-apps.png) | ![The menu of Dice Cup has Add to Home, Favourite Key and Remove.](../../pictures/all-apps-menu.png) |

All Apps lists every app in order of name: built-in, installed and official. The official ones in these pictures are invented. Ten fit on the screen, in two columns.

| Key | What It Does |
| --- | --- |
| F, X, Z, C | Move to another app. Left and right go on at the end of a row. |
| L, M | Move ten apps up or down. |
| Enter | Open the app. Closing it goes back to Home. |
| Tab, Tapped | Open its menu. It has **Add to Home** or **Hide from Home**, **Favourite Key**, and **Remove** where it is possible. |
| Space, D | Open Search or Quick Controls. Esc there comes back here. |
| A, Esc | Go back to Home, with the same tile selected as before. |

### Names

Tiles, lists and titles show the title of an app: the `title` of its `app.conf`, or else one made from its name, such as Bank Shot for `bank-shot`. An official app keeps the
name that its maker gave. The name stays what the app is known by, as in `home.conf` and the favourites.

A name too long for its tile is cut and ends in `~`. A second after you select the tile, the name scrolls to its end, waits a second and starts over. The title of a menu does
the same.

| Selected | Three Seconds Later |
| --- | --- |
| ![The tile Moon Phase~ is selected.](../../pictures/home-installed.png) | ![The same tile shows the end of Moon Phase Calendar.](../../pictures/home-scrolled.png) |

### Number Keys on Home

- **1 to 6** open the tiles in view, from left to right, the top row first. Each tile shows its number at the top right.
- **7, 8, 9 and 0** open a favourite from every page, also a hidden app. They are Messages, SSH, Terminal and Files, until you change them. A filled badge beside the number
  shows the favourite key.

For example, `2` opens Files on page one and GPS on page two, and `7` opens Messages from both.

## Decisions

| Choice | Why |
| --- | --- |
| Home shows tiles. | They are easy to read and to hit with four keys. For speed there is Search. |
| Home has the apps you want there, and All Apps has every app. | |
| Official apps that were there before Qubix OS start only in All Apps. | Several do what a built-in one does. |
| Settings and the last tile can't be hidden. | There is always a way back. |
| A held key stops at the last page. | You don't run past the end. |
| No tile moves for a new app. | You know where your tiles are. Satellites, Aircraft and Radio are on Tools because Radio and Hardware is full. |
| Catalogue and the seasonal apps share the last page, and nothing can be moved onto it or away from it. | You always find them in the same place, and no tile of yours moves when a season begins or ends. |
| Catalogue comes first there. | It is there all year, so it keeps its place and its number when the others come. |
| Christmas Tree and Firework have a tile only on their days. | Nobody looks for them in June. Who does finds them in All Apps. |
| Satellites, Aircraft and Radio are together. | Satellites and Aircraft share the place, the round map and the keys, and Radio uses the receiver of Aircraft. |
| All Apps has two columns. | Ten apps fit. |
| All Apps has the mark `Official`. | An official app can have the name of a built-in one. |

## How It Works

### How the Order Is Saved

[layout.zig](../../../system/layout.zig) keeps which app is on which page. It saves the order in `home.conf` beside the settings file:

```
# The order of Home: a line for each page, one for the hidden apps, and one for the
# official apps that were there before Qubix.
page settings, files, terminal, network, ssh, tailscale
page gps, messages, pixel-pet
hidden scope, official:camera
before official:camera
```

- **The file only orders apps.** The system first lists the apps there are, then puts them where the file says. One without a place is added at the end, and a built-in one on
  the page of its kind when that has room. Unknown names and broken lines are passed over. So a damaged file costs the order and never an app.
- **It is written** when the order changes or an app is new, under a temporary name that is then renamed. Without the file, Home starts with the order in
  [apps.zig](../../../system/apps.zig). There is room for 32 pages.
- **A file that can't be read** is never replaced, and nor is one longer than any that Home writes. Home says `The order of Home can't be read.` and shows the first order. You can change it, but it lasts only until
  Qubix OS ends: each change says `The order of Home isn't saved.` The same line comes when the disk is full. Then the next change saves all of them.
- **The last page** isn't in the file. Only a hidden app of it is, in the line `hidden`. So the file is the same in every season, and an older Qubix OS can read it. In a file of an older version, Catalogue can be on
  another page. That place is passed over, all other apps keep theirs, and the next save leaves it out.
- **The line `before`** names the official apps that were there before Qubix OS. A missing line means that nobody looked yet: then the system takes all official apps that it finds as
  there before, takes them off Home and writes the line, also when it names none. So this happens once. The line can name only official apps, so a broken one never hides another.
- **To go back to the first order**, choose Reset Home, or delete the file while the system isn't running. Without the file, all official apps there are now count as from before.

Favourite keys are in the settings file.

### Drawing

- Home gets a tapped Tab when it is let go, as a hold locks. While a tile is carried, Home works on the same layout and keeps the one before, which Esc brings back.
- All Apps draws from the same list of apps, whatever `home.conf` says. It sorts them by name each time, where capital letters make no difference, and keeps no order of its own. Its
  menu is Home's, opened for an app of the list.
- Both hint bars have narrower gaps than others (`BarSpacing.tight` in [widgets.zig](../../../kit/widgets.zig)), so that Home's four hints and the page dots fit.
- The system asks for frames only while a name scrolls on the lit screen.

An app of yours can [turn its pages the same way](16-components.md#pages-that-turn-as-on-home).

## Tested

Pages, the menu, All Apps with Remove, and long names were tested headless and on the device (Dec 21 and 22, 2026). Number keys were tested headless, and so was the last page: a day without a season, the first and last
days of each season, New Year, a date that changes while Home is open, a hidden tile, new apps that need a page more, and orders from before there was such a page.

**Next:** [Search](02-search.md) · **Back:** [Changing Qubix OS](../README.md)
