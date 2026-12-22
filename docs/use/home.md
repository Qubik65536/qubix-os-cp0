# Home, Search and Quick Controls

## Home

![The home screen: a title bar, six tiles and a bar with key hints](../pictures/home.png)

Home shows your apps as tiles, six to a page. The pages are, in this order: system, radio and
hardware, media, tools, code, games, and demos. Satellites, Aircraft and Radio are on the tools page. The apps you installed come after them, then the
[official apps](apps/official-apps.md) you installed since you have Qubix. The dots or the number at the
bottom right show which page you are on. Moving past the edge of a page turns it. A name too long for its tile
scrolls, so you can read all of it.

| Key | What it does |
| --- | --- |
| **F X Z C** | move; past the edge, turn the page. The pages go round |
| **L M** | the page before, the next page |
| **Enter** | open the tile |
| **1** to **6** | open a tile of this page, counted from the top left |
| **7 8 9 0** | open a favourite from any page: Messages, SSH, Terminal and Files at first |
| **Space** | search |
| **A** | [all apps](#all-apps) |
| **D** | Quick Controls |
| **Tab**, tapped | the menu of the selected tile |

The number at the top right of a tile is its key on this page. A filled number is its favourite
key.

**Arrange Home.** Tap Tab on a tile to open its menu:

- **Move** puts the tile somewhere else: F X Z C move it, Enter drops it, and Esc puts it back.
- **Favourite key** gives the app 7, 8, 9 or 0.
- **Hide** takes the tile off Home. The app stays in [all apps](#all-apps).
- **Remove** uninstalls the app, where that is possible. See [Remove an app](#remove-an-app).
- **Reset Home** brings back the first order and the tiles you hid. Official apps that were there
  before Qubix go off Home again.

### All apps

![Ten apps in two columns with Dice Cup selected, and the mark official beside Camera and Dice Cup](../pictures/all-apps.png)

Press **A** on Home to see every app in order of name, also those that aren't on Home. Apps from the
official catalogue have the mark **official**. The ones in this picture are invented.

| Key | What it does |
| --- | --- |
| **F X Z C** | move |
| **L M** | ten apps up or down |
| **Enter** | open the app; closing it goes back to Home |
| **Tab**, tapped | the menu of the app |
| **Space** | search |
| **D** | Quick Controls |
| **A** or **Esc** | back to Home |

The menu has **Add to Home** or **Hide from Home**, **Favourite key**, and **Remove** for an app that
can be removed. Settings always stays on Home.

### Remove an app

1. Tap Tab on the app, on Home or in all apps, and choose **Remove**. The apps that come with Qubix
   don't have it: hide them instead.
2. Choose **Remove** again in the question. **Keep** is selected at first.
3. An official app needs your password. Type it and press Enter.

| What you remove | What happens |
| --- | --- |
| An app from Qubix's own shelf in the Store, or one of yours | its folder is deleted |
| An official app that you installed later | it is uninstalled, also from the stock launcher; the Store has it |
| An official app that was there before Qubix, or one that the Store doesn't have | the same, but Qubix keeps a copy first |

Esc stops the work until the app is being uninstalled. After that it can't stop.

**Bring an app back.** Apps with a copy stay at the end of all apps, with the mark **removed**. Press
Enter on one and choose **Bring back**. It is in all apps again, not on Home. **Delete the copy** frees
the space, and then the app can't come back from here.

![The menu of the removed app Tide Table: Bring back and Delete the copy](../pictures/removed-app.png)

When Remove is missing in a menu, the app can't be removed on its own: it is part of Qubix, of the
stock launcher, or of the system.

Before the password, Qubix asks `apt` what would go. That takes up to half a minute.

## Search

![Search: a prompt with the letter s, and matching apps](../pictures/search.png)

Press **Space** on Home and type part of a name. Search finds apps and also settings, such as
`volume` or `timeout`. **Fn+F** and **Fn+X** move through the results, **Fn+L** and **Fn+M** by
three. Enter opens the result and Esc goes back Home. An app with the mark `Hidden` isn't on Home: **Tab** puts
it there.

## Quick Controls

![Six controls with brightness selected at 70%](../pictures/quick.png)

Press **D** on Home. F and X choose a control, Z lowers it or turns it off, C raises it or turns
it on. Settings chooses which six controls are here and in which order.

> [!IMPORTANT]
> **They act at once**, here and in Settings. Turning Wi-Fi off, or airplane mode on, ends a connection
> over Wi-Fi. Airplane mode turns Wi-Fi and Bluetooth off; turning one on again ends it.
>
> The orange keys change the levels from anywhere: Fn+A mutes, Fn+S and Fn+D change the volume, Fn+U
> and Fn+I the brightness. In Keyboard the three sound keys go to the connected computer.

## Lock the screen

![The lock screen: time and date, four lines about the device, and a cube beside them](../pictures/lock.png)

Hold **Tab** for 3 seconds, anywhere. To unlock, tap **Tab**, then press **Enter**: two keys, so
that a pocket can't do it. You come back to where you were. The lock screen has no password: it
stops accidental presses, not people.

After the screen timeout in Settings the screen turns off. The first key turns it on, and then Tab and
Enter unlock.

## Switch between apps

![The strip of open apps with Calculator in the centre](../pictures/switcher.png)

Hold Esc to leave an app open and go Home. **Fn+Tab** shows the open apps: Z and C browse, Enter
goes back into one, and **Backspace** closes it. Esc returns to where you were.

Most apps pause while another is in front. Files, Terminal, Keyboard, GPS, Messages, Music, Recorder,
Tracker, Radio, Camera and Aircraft keep running, but Aircraft stops listening. Up to eight apps stay
open; opening one more closes the one you haven't used for the longest time.
