# Home, Search and Quick Controls

How to find, arrange and remove apps, change common settings quickly, lock the screen and switch between open apps.

## Home

![The home screen: a title bar, six tiles and a bar with key hints](../pictures/home.png)

Home shows each app as a tile, six to a page.

| Key | What it does |
| --- | --- |
| **F X Z C** | move. Past the edge, the page turns |
| **L M** | the page before, the next page |
| **Enter** | open the tile |
| **1** to **6** | open a tile of this page |
| **7 8 9 0** | open a favourite from any page: Messages, SSH, Terminal and Files at first |
| **Space** | [Search](#search) |
| **A** | [All apps](#all-apps) |
| **D** | [Quick Controls](#quick-controls) |
| **Tab**, tapped | the menu of the selected tile |

The number at the top right of a tile is its key on this page. A filled number is its favourite key.

The dots or the number at the bottom right show which page you are on. After the last page comes the first. The pages
are, in this order: system, radio and hardware, media, tools, code, games, and demos. Then come the apps that you
installed, and the [official apps](apps/official-apps.md) that you installed since you have Qubix OS. A name too long
for its tile scrolls.

### Arrange Home

![The menu of Files: Move, Favourite key, Hide and Reset Home](../pictures/home-menu.png)

Select a tile and tap **Tab**. Then choose:

| Entry | What it does |
| --- | --- |
| **Move** | F X Z C move the tile. Enter drops it, and Esc puts it back. Right of the last page starts a new page |
| **Favourite key** | press 7, 8, 9 or 0 to give the app that key. Press the key it has already to take it away |
| **Hide** | takes the tile off Home. The app stays in [All apps](#all-apps) |
| **Remove** | uninstalls the app, where that is possible: see [Remove an app](#remove-an-app) |
| **Reset Home** | brings back the first order and the tiles you hid, after a question. Favourite keys stay. Official apps that were there before Qubix OS go off Home again |

- An app has one favourite key at most. An app with a space in its name, or a name longer than 32 characters, can't have
  one.
- Settings can't be hidden.

### All apps

![Ten apps in two columns with Dice Cup selected, and the mark official beside Camera and Dice Cup](../pictures/all-apps.png)

Press **A** on Home to see every app in order of name, also those that aren't on Home. Apps from the official
catalogue have the mark **official**. The ones in this picture are invented.

| Key | What it does |
| --- | --- |
| **F X Z C** | move |
| **L M** | ten apps up or down |
| **Enter** | open the app. Closing it goes back to Home |
| **Tab**, tapped | the menu of the app |
| **Space** · **D** | Search · Quick Controls |
| **A** or **Esc** | back to Home |

The menu has **Add to Home** or **Hide from Home**, **Favourite key**, and **Remove** for an app that can be removed.

### Remove an app

1. Select the app on Home or in All apps, tap **Tab** and choose **Remove**.
2. A question names the app and says what else goes. **Keep** is selected. Press **C** for Remove, then **Enter**.
3. For an official app, wait up to half a minute while Qubix OS checks what would go with it.
4. [Type your password](first-steps.md#when-qubix-asks-for-your-password) if it is asked for.

![Remove Dice Cup? It goes from the stock launcher too. All apps keeps a copy.](../pictures/remove-question.png)

| What you remove | What happens |
| --- | --- |
| an app from Qubix's own shelf in the Store, or one of yours | its folder is deleted, without a password |
| an official app that you installed later | it is uninstalled, also from the stock launcher. The Store has it |
| an official app that was there before Qubix OS, or one that the Store doesn't have | the same, but Qubix OS keeps a copy first |

Esc stops the work until the app is being uninstalled. After that it can't stop.

**No Remove in the menu?** Then the app can't be removed on its own: it is part of Qubix OS, of the stock launcher, or
of the system. Hide it instead.

**Bring an app back.** Apps with a copy stay at the end of All apps, with the mark **removed**. Press Enter on one and
choose **Bring back**. It is in All apps again, not on Home. **Delete the copy** frees the space, and then the app
can't come back from here.

![The menu of the removed app Tide Table: Bring back and Delete the copy](../pictures/removed-app.png)

## Search

![Search: a prompt with the letter s, and matching apps](../pictures/search.png)

1. Press **Space** on Home or in All apps.
2. Type part of a name. Search finds apps, and also settings, such as `volume` or `timeout`.
3. Press **Enter** to open the result. Esc goes back.

**Fn+F** and **Fn+X** move through the results, **Fn+L** and **Fn+M** by three. An app with the mark `Hidden` isn't on
Home: **Tab** puts it there.

## Quick Controls

![Six controls with brightness selected at 70%](../pictures/quick.png)

1. Press **D** on Home or in All apps.
2. Press **F** or **X** to choose a control.
3. Press **C** to turn it on or raise it, **Z** to turn it off or lower it.

> [!IMPORTANT]
> **They act at once,** here and in Settings. Turning Wi-Fi off, or airplane mode on, ends a connection over Wi-Fi.

- **Airplane** turns Wi-Fi and Bluetooth off. Turning one of them on ends airplane mode, and the other stays off.
  Turning airplane mode off brings back what was on before.
- **Volume:** raising it ends mute.
- **Other controls:** Settings, [Quick Controls](settings.md#quick-controls) chooses which six are here, and in which
  order.

[Some orange keys](first-steps.md#keys-that-work-everywhere) change the volume and the brightness from anywhere.

## Lock the screen

![The lock screen: time and date, four lines about the device, and a cube beside them](../pictures/lock.png)

- **Lock:** hold **Tab** for 3 seconds, anywhere.
- **Unlock:** tap **Tab**, then press **Enter**. You come back to where you were. If the screen is off, the first key
  only turns it on.

It takes two keys so that a pocket can't do it. The lock screen has no password: it stops accidental presses, not
people.

## Switch between apps

![The app switcher with Calculator in the centre](../pictures/switcher.png)

Hold Esc to leave an app open and go Home. **Fn+Tab** opens the app switcher. It shows the open apps, and how much
memory each one takes.

| Key | What it does |
| --- | --- |
| **Z C** | the app before, the next app |
| **Enter** | go into the app |
| **Backspace**, shown as `del` | close the app |
| **Esc** | back to where you were |

- **These keep running** while another app is in front: Files, Terminal, Keyboard, GPS, Messages, Music, Camera, Recorder,
  Tracker, Radio and Aircraft. But Aircraft stops listening. The other apps pause.
- **Up to eight apps stay open.** Opening one more closes the one you haven't used for the longest time.
- **An official app** that waits in the background closes when you open another app.

Next: [Typing](typing.md) · Back to [Use Qubix OS](README.md)
