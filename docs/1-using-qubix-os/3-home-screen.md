# Home Screen, Search and Quick Controls

This page says how to find, arrange and remove apps, change common settings quickly, lock the screen and switch between open apps.

## Home

![The home screen has a title bar, six tiles and a bar with key hints.](../pictures/home.png)

Home shows each app as a tile, six to a page.

| Key | What It Does |
| --- | --- |
| **F X Z C** | Move between the tiles. Past the edge, the page turns. |
| **L M** | Go to the page before or the next page. |
| **Enter** | Open the tile. |
| **1** to **6** | Open a tile of this page. |
| **7 8 9 0** | Open a favourite from any page. At first these are Messages, SSH, Terminal and Files. |
| **Space** | Open [Search](#search). |
| **A** | Open [All Apps](#all-apps). |
| **D** | Open [Quick Controls](#quick-controls). |
| **P** | [Turn off or restart](#turn-off-or-restart). |
| **Tab**, Tapped | Open the menu of the selected tile. |

The number at the top right of a tile is its key on this page. A filled number is its favourite key.

The dots or the number at the bottom right show which page you are on. After the last page comes the first. At first
there are eight pages, in this order: system, radio and hardware, media, tools, code, games,
[arcade games](6-apps/27-arcade-games.md), and [the last page](#the-last-page). The apps that you install, and the
[official apps](6-apps/08-official-apps.md) that you installed since you have Qubix OS, get pages before the last one. A name too long for its tile scrolls.

**A copy without the apps in Rust has seven pages.** On a computer, Qubix OS for Windows is such a copy, and so is one that was built without Rust.
The page of arcade games is missing there, and the page of games has only Trace, Bank Shot and Key Lab. The [official package](https://github.com/Qubik65536/qubix-os-cp0/releases/latest) for the CardputerZero has all eight.

### The Last Page

![The last page of Home has the tiles Catalogue, Christmas Tree and Firework.](../pictures/home-seasonal.png)

The last page is always the same one. **Catalogue** is there all year. Around New Year two more tiles come by themselves:
**Christmas Tree** from Dec 10 to Jan 5, and **Firework** from Dec 20 to Jan 20. [All Apps](#all-apps) and Search have both all year.
A copy without the apps in Rust has neither, so Catalogue is alone there.

You can hide these three tiles, but not move them, and no other app goes on this page. If the two for New Year don't come on the device, check the date in [Settings](5-settings.md).

### Arrange Home

![The menu of Files has Move, Favourite Key, Hide and Reset Home.](../pictures/home-menu.png)

Select a tile and tap **Tab**. Then choose:

| Entry | What It Does |
| --- | --- |
| **Move** | F X Z C move the tile. Enter drops it, and Esc puts it back. Right of your last tile starts a new page, before [the last page](#the-last-page). |
| **Favourite Key** | Press 7, 8, 9 or 0 to give the app that key. Press the key it has already to take it away. |
| **Hide** | It takes the tile off Home. The app stays in [All Apps](#all-apps). |
| **Remove** | It uninstalls the app, where that is possible: see [Remove an App](#remove-an-app). |
| **Reset Home** | It brings back the first order and the tiles you hid, after a question. Favourite keys stay. Official apps that were there before Qubix OS go off Home again. |

- An app has one favourite key at most. An app with a space in its name, or a name longer than 32 characters, can't have
  one.
- Settings can't be hidden.
- **`The order of Home can't be read.`** Home shows its first order for now, and leaves the file with yours alone. Restart the device. If the line comes again, the file `~/.config/qubix/home.conf` is too long or
  can't be read by your user. Repair it, or delete it to begin with the first order.
- **`The order of Home isn't saved.`** Your change lasts until Qubix OS ends. The disk may be full, or the file can't be read.

### All Apps

![All Apps shows ten apps in two columns. Dice Cup is selected, and Camera and Dice Cup have the mark Official.](../pictures/all-apps.png)

Press **A** on Home to see every app in order of name, also those that aren't on Home. Apps from the official
catalogue have the mark `Official`. The ones in this picture are invented.

| Key | What It Does |
| --- | --- |
| **F X Z C** | Move between the apps. |
| **L M** | Move ten apps up or down. |
| **Enter** | Open the app. When you close it, you are back on Home. |
| **Tab**, Tapped | Open the menu of the app. |
| **Space** · **D** | Open Search or Quick Controls. |
| **A** or **Esc** | Go back to Home. |

The menu has **Add to Home** or **Hide from Home**, **Favourite Key**, and **Remove** for an app that can be removed.

### Remove an App

1. Select the app on Home or in All Apps, tap **Tab** and choose **Remove**.
2. A question names the app. For an official app it also names its package, and other apps that go with it. **Keep** is selected. Press **C** for Remove, then **Enter**.
3. For an official app, wait up to half a minute while Qubix OS checks what would go with it.
4. [Type your password](2-first-steps.md#when-qubix-asks-for-your-password) if it is asked for.

![The question says: Remove Dice Cup? The package is dice-cup. It goes from the stock launcher too. All Apps keeps a copy.](../pictures/remove-question.png)

| What You Remove | What Happens |
| --- | --- |
| An App from Qubix's Own Shelf in the Store, or One of Yours | Its folder is deleted, without a password. |
| An Official App That You Installed Later | It is uninstalled, also from the stock launcher. The Store has it. |
| An Official App That Was There Before Qubix OS, or One That the Store Doesn't Have | The same happens, but Qubix OS keeps a copy first. |

Esc stops the work until the app is being uninstalled. After that it can't stop.

**`It has changed.`** A new version of the app came after you chose Remove. Nothing was removed. The question is about the new version now.

**`The folder of the app was changed.`** The app isn't there any more, or it is damaged. Nothing was removed. Home leaves such an app out.
[Store](6-apps/07-store.md#a-damaged-app) says how to repair or remove it.

**`Store is working on an app.`** Wait until Store has finished, and choose Remove again.

**No Remove in the menu?** Then the app can't be removed on its own: it is part of Qubix OS, of the stock launcher, or
of the system. Hide it instead.

**Bring an app back.** Apps with a copy stay at the end of All Apps, with the mark `Removed`. Press Enter on one and
choose **Bring Back**. It is in All Apps again, not on Home. **Delete the Copy** frees the space, and then the app
can't come back from here.

![The menu of the removed app Tide Table has Bring Back and Delete the Copy.](../pictures/removed-app.png)

## Search

![Search shows a prompt with the letter s, and the apps that match.](../pictures/search.png)

1. Press **Space** on Home or in All Apps.
2. Type part of a name. Search finds apps, and also settings, such as `volume` or `timeout`.
3. Press **Enter** to open the result. Esc goes back.

**Fn+F** and **Fn+X** move through the results, **Fn+L** and **Fn+M** by three. An app with the mark `Hidden` isn't on
Home: **Tab** puts it there. The two apps [for New Year](#the-last-page) have the mark only on their days.

## Quick Controls

![Quick Controls has six controls, with Brightness selected at 70%.](../pictures/quick.png)

1. Press **D** on Home or in All Apps.
2. Press **F** or **X** to choose a control.
3. Press **C** to turn it on or raise it, **Z** to turn it off or lower it.

> [!IMPORTANT]
> **They act at once,** here and in Settings. Turning Wi-Fi off, or Airplane Mode on, ends a connection over Wi-Fi.

- **Airplane** turns Wi-Fi and Bluetooth off. Turning one of them on ends Airplane Mode, and the other stays off.
  Turning Airplane Mode off brings back what was on before.
- **Airplane doesn't stop anything else.** Caps, NFC and infrared can still send. [Messages](6-apps/15-messages.md) goes on behind Home, so
  close it and take its cap off, too, where nothing may send.
- **Volume:** Raising it ends mute.
- **Other controls:** The group [Quick Controls](5-settings.md#quick-controls) in Settings chooses which six are here, and in which
  order.

[Some orange keys](2-first-steps.md#keys-that-work-everywhere) change the volume and the brightness from anywhere.

## Turn Off or Restart

![Power has Turn Off and Restart.](../pictures/power.png)

1. Press **P** on Home or in All Apps.
2. Press **Enter** on **Turn Off**, or on **Restart**. Your apps save and close first.
3. After **Turn Off**, a number counts down from 15. **Wait until the screen is dark and the red light on the left side is off.** Then slide the
   **power switch** off.

The red light on the left side shows that the device reads or writes its memory card. The light for charging is red too, and green when the
battery is full. It stays on while the charger is connected, so don't wait for that one.

While the number counts, the apps behind it get no keys. Holding Esc still goes Home, and holding Tab locks. In Settings a
[question for your password](5-settings.md#restart-or-turn-off) can follow the number, and there you can still change your mind.

![Turning Off has a large 11, a bar, and says to leave the power switch on until the screen is dark and the left red light is off.](../pictures/power-turning-off.png)

When it takes longer, the number counts up:

![Turning Off has a plus sign, a large 12 and a full bar, and says to leave the power switch on until the screen is dark and the left red light is off.](../pictures/power-taking-longer.png)

> [!IMPORTANT]
> **Don't start with the power switch.** It cuts your apps off, and what they haven't saved is lost. The memory card is only
> protected in a hurry. Use the switch alone only when the screen doesn't react any more.

- **To start again,** slide the power switch off, and then on.
- **Editor** keeps unsaved text as a draft. A command that runs in Terminal ends.
- **To change your mind,** press **Esc** in the menu. Once the number counts, it can't be stopped.
- **The number is only an estimate.** The screen usually goes dark before 0. If it doesn't, the number counts up, as `+1` and `+2`. A program or the memory card
  needs longer then, so leave the switch on. Linux itself gives a program up to 90 seconds.
- `Packages are being installed.` means that you should wait. Stopping halfway can break the system.

### When It Doesn't Turn Off

| What You See | What It Means | What to Do |
| --- | --- | --- |
| A sentence takes the place of the number, such as `The device is still on.` | The device works on. | Leave the power switch on. [Troubleshooting](7-troubleshooting.md#clock-updates-and-other-settings) says what the sentence means. Then try again. |
| Settings asks for your password. | It waits for you. | Type it, or press Esc to keep the device on. |
| The number counts up. | A program or the memory card needs longer. | Wait up to three minutes. |
| The screen is dark, and the red light on the left side is on. | The memory card is still in use. | Wait until the light is off. |
| The screen went dark after one of these sentences, and a key turns it on again. | It was only the [screen timeout](2-first-steps.md#when-the-screen-turns-off). The device is still on. | Try again. After `No answer.` wait two minutes first, and write nothing new: it can still turn off. |
| After three minutes the screen is still lit, and no key does anything. | Something hangs. | Slide the power switch off. This is the last resort: what wasn't saved is lost, and the card may have an unfinished file. |

## Lock the Screen

![The Lock Screen shows the time and date, four lines about the device, and a cube beside them.](../pictures/lock.png)

- **Lock:** Hold **Tab** for 3 seconds, anywhere.
- **Unlock:** Tap **Tab**, then press **Enter**. You come back to where you were. If the screen is off, the first key
  only turns it on.

**Cap** is the cap that Messages, Listener or NFC has found since the device started. The device can't notice one by itself, so it says `Not Checked` until you open one of these apps, and `Was Radio + NFC` when that was before the last start.

It takes two keys so that a pocket can't do it. The Lock Screen has no password: it stops accidental presses, not
people.

## Switch Between Apps

![The App Switcher has Calculator in the centre.](../pictures/switcher.png)

Hold Esc to leave an app open and go Home. **Fn+Tab** opens the App Switcher. It shows the open apps, and how much
memory each one takes.

| Key | What It Does |
| --- | --- |
| **Z C** | Choose the app before or the next app. |
| **Enter** | Go into the app. |
| **Backspace** | Close the app. |
| **Esc** | Go back to where you were. |

- **These keep running** while another app is in front: Files, Terminal, Keyboard, GPS, Messages, Music, Camera, Recorder,
  Tracker, Radio and Aircraft. But Aircraft stops listening. The other apps pause. Tank Battle pauses a game for one, but it ends a [game for two](6-apps/26-tank-battle-for-two.md): the other player can't wait for you.
- **Up to eight apps stay open.** Opening one more closes the one you haven't used for the longest time.
- **An official app** that waits in the background closes when you open another app.

### End a Frozen App

When an app doesn't react any more, press **Alt+F4**: hold **Alt** and **Fn**, and press **4**. You are back where you opened it.

1. The app is asked to end first, so one that still works can save.
2. If it doesn't answer within a second, Qubix OS stops it, with all that it started. What it hadn't saved is lost.

- **Keyboard** sends Alt+F4 to the connected computer. To end Keyboard itself, hold Esc, press Fn+Tab, choose it and press Backspace.
- **Official apps for the caps** that run as administrator, such as SubG Chat, can't be ended this way. Restart the device.

**Next:** [Typing](4-typing.md) · **Back:** [Using Qubix OS](README.md)
