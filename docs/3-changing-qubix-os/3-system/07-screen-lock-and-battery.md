# Screen, Lock and Battery

This page says when the screen goes dark, how it locks, what Qubix OS says about a low battery, and how the device turns off.
Source: [lock.zig](../../../system/lock.zig), [cube.zig](../../../system/cube.zig), [power.zig](../../../system/power.zig), [stopping.zig](../../../kit/stopping.zig),
[device_controls.zig](../../../kit/device_controls.zig), [low_battery.zig](../../../kit/low_battery.zig) and [app.zig](../../../kit/app.zig).

## What It Does Now

### The Screen Timeout

After the Screen Timeout of [Settings](../4-apps/01-settings.md) without a key, the backlight goes off, over every screen and every app,
official ones too. The first key only turns it on again. When that fails, the keys do nothing, and the system tries again each second. A backlight that couldn't be turned on again, such as one without a brightest value, isn't turned off in the first place. When the system can't see at the start whether there is a light, or whether it is on, the keys work, and it looks again each second, also where Linux has no backlight at all. **Never** keeps it lit. Camera keeps the screen on while it is in front, and
so does your app with `keep-screen-on = yes` in `app.conf`.

### Lock Screen

| Default Theme | Orange Theme |
| --- | --- |
| ![The Lock Screen shows the time and date, four lines about the device, and a cube beside them.](../../pictures/lock.png) | ![The Lock Screen is in the orange theme, and a layer of the cube turns.](../../pictures/lock-orange.png) |

Hold Tab for 3 seconds to lock. Tab and then Enter unlock.

| On It | What It Says |
| --- | --- |
| Time and Date | They show the time, and a date such as `Dec 18, 2026`. Dates look like this everywhere. |
| **Bat** | It shows the charge of the battery. |
| **Net** | It shows the name of the Wi-Fi network, cut with `~` when it is long. It says `Wi-Fi` when there is no name that is text, or `Off`. |
| **Cap** | It says `LoRa + GPS` or `Radio + NFC` when an app has found that cap since the device started. See [The Cap](#the-cap). |
| **Up** | It shows the time since the start. |

The cube scrambles and solves itself, in the colours of the theme. After the Screen Timeout the screen shows only its background, the
cube stops, and the system asks for no more frames.

### The Cap

| It Says | What It Means |
| --- | --- |
| `LoRa + GPS`, `Radio + NFC` | Messages, Listener or NFC has found the cap since the device started. |
| `Was LoRa + GPS`, `Was Radio + NFC` | It was found before the last start. It is probably still there. |
| `Not Checked` | No app has looked for a cap yet. |
| `None` | Messages has looked for both caps since the start, and no chip answered. |

**Nothing tells the device that a cap is there.** The connector has no pin for it, and the caps have no memory with a name. A chip on a cap answers only when the cap has 5 V, and for one of them another pin has to be
high too. So whoever wants to know has to power a cap that may be anything. An app does that when you open it, and writes down what it has found
([cap_record.zig](../../../kit/cap_record.zig)). The lock screen reads this file when it opens, and once a second while it is lit. The name and whether it is from this start always come from the same look. Apps get the cap of this start in their status,
which is read every 5 seconds.

### Low Battery

| Reminder | Warning | Count |
| --- | --- | --- |
| ![Low Battery says that 15% is left and to connect the charger, over Home. Enter closes it.](../../pictures/battery-low.png) | ![At 4%, Connect the charger stands in place of the title of Home.](../../pictures/battery-warning.png) | ![At 3%, the title bar of Home says that the device is off in 12 seconds, and to connect the charger. The charge is beside it.](../../pictures/battery-count.png) |

| Charge | What Happens |
| --- | --- |
| 20% to 6% | The **reminder** comes once and takes the keys until Enter closes it. It comes again after the charger, or after 5%. |
| 5% | Nothing shows but the number at the top. |
| 4% | The **warning** stays in place of the title. It takes no key. |
| 3% or Less | The **count** goes from 15 seconds to 0 in the title bar, and then the device turns off as with [Turn Off](#turning-off-and-restarting). It takes no key, so you can still save something. |

On the charger none of them shows, and the charger stops the count. So does a charge above 3%. From 20% down the number at the top is in the highlight colour. Beside a reminder, a warning or a count the kit draws
that number itself: an app can have a title bar with a charge that it made up, as the demo Title Bar does, and a full battery beside the count would look like a charger that was found.

- **The warning and the charge beside it are of the same moment.** The system reads the battery, and sends the charge, the charger and the warning to the app in front in one write. When each read the battery itself, up to 5 seconds apart, an app could show a warning beside another charge or beside the bolt. An app that opens another one passes all of it on. Behind another app it reads the battery itself again.
- **Settings, Power, Battery says the same as the top of the screen.** The charge and the charger come from the system there too, and the page reads the gauge for the rest: every 3 seconds, and at once when the system says something new. When only one of the two knows yet that the charger has come or gone, the current and the time left show `...`, usually for less than 5 seconds. The gauge gives the rest in a file of its own. When that one fails while the charge still comes, the page keeps its last answer for one look and then hides those rows, because an old time left beside a new charge would look like a new one.
- **Only this device's own battery counts.** Linux lists that of a mouse or a keyboard too, and not each of those says so. The system takes only the gauge of the device, by its name, `bq27220-0`
  ([battery.zig](../../../kit/battery.zig)). Another gauge never stands in for it, also when it is gone at the end of a count. A gauge with the scope `Device` belongs to something that is connected. Beside one that doesn't say so, or whose scope can't be read, the battery is unknown. The number at the top, the end of the count, Settings and Keyboard all ask it.
- **At the end of the count** the system asks the battery once more. It turns nothing off when the charger has come, or when the battery doesn't answer in full: what it is, whether it is there, its charge and
  its state. A file that can't be read is no answer. The next count then waits 12 seconds, for a newer charge.
- **While Turn Off or Restart is on its way,** from the menu or from Settings, the count starts over. That also holds when the service that counts on starts late or never: the system looks for [the request itself](#from-turn-off-to-no-power). Linux can refuse that request, or the user takes it back at the password, and the battery is empty all the same.
- **A battery that is silent twice in a row,** which is after 10 seconds at most, is unknown. `--%` stands at the top, and a count or a warning goes away. The reminder stays as it was, with the last charge that was known.
- **The keys that wait when the reminder goes** do nothing, however many they are, and nor does one that is still held. That holds until what was behind is on the display again, so a second Enter does nothing either. On Linux the Enter that closes it reaches the system and the app in two ways, and must not choose what was behind.
- **Holding Esc or Tab** works under the reminder, over an app and on the system's own screens, also when the key went down first. It goes Home or locks, and a tap does nothing. Fn+Tab, Alt+F4 and the orange keys work too, as they belong to the system. After Fn+Tab the reminder is over the switcher. While Power or Remove asks something, Fn+Tab does nothing, as without the reminder.
- **While Power asks Linux,** its number covers the screen, and no key reaches what is behind it. That also holds when the service that counts on couldn't start, or hasn't yet, and the system draws the number itself. Holding Esc and Tab works. A key that was pressed on the number does nothing later either, when Qubix OS was busy and reads it after Linux has refused. Keys count again as soon as the reason is on the screen.
- **The count lights a dark screen,** and shows over the Lock Screen too. The reminder waits until you unlock.
- **An official app** can't show any of them. The reminder waits for Home. The count pauses the app and shows over Home, and the app is still open when the charger has come.
- **Without Qubix OS around it,** as when the stock launcher starts one, an app of Qubix OS shows none. Only the system knows what was said already.
- **If Linux refuses to turn off,** Power says why, over Quick Controls, the switcher and [Remove](19-official-apps.md#how-removing-works) too, and the warning stays. A question of Remove is there again after that, with the safe answer selected, and a password that was half typed has to be typed again. The end of a removal is told when the reason is closed. A help that is open closes for it, and the notice that [Rime is missing](10-chinese-input.md) waits until you close it, as that is told only once. A reason of Linux's with more than 120 bytes ends in `...`, and what to do stays below it, also when the reason needs seven lines, the most that it can. That is 120 plain letters or 40 Chinese ones. It is cut after a word, or inside one that is very long, but never inside a character. On the Lock Screen the reason waits until you unlock. An app that the lock covered comes back when you close it. During the [walkthrough](11-first-start.md#the-walkthrough-on-the-device) the reason comes first, and the lesson goes on where it was. The system asks once. It asks again after the charger or a better charge.

### Turning Off and Restarting

| The Menu | After Turn Off |
| --- | --- |
| ![Power has Turn Off and Restart, and says to do this before the power switch.](../../pictures/power.png) | ![Turning Off has a large 11 and a bar, and says to leave the power switch on until the screen is dark and the left red light is off.](../../pictures/power-turning-off.png) |

**P** on Home and in All Apps opens it. Settings has the same two under Power. Open apps save and quit first, then Linux stops, writes everything to
the memory card and unmounts it. While `apt` or `dpkg` installs packages, a question comes first, and **Wait** is selected.

## Decisions

| Choice | Why |
| --- | --- |
| The first key only turns the screen on. | You can't see what it would do. |
| The app in front goes on while the screen is dark. | Music, a recording or a long command must not stop because nobody types. |
| The timeout doesn't lock. | Locking stays on held Tab. The timeout saves power. |
| Camera keeps the screen on. | Its picture is looked at without keys. |
| Only the backlight goes off, not the panel. | It uses the most, and it comes back at once. |
| The cap comes from the last app that found it, and the system never looks itself. | To look, it would have to put 5 V on something that it doesn't know, at each start or each lock, and take the bus from an app. A maker's own cap may not like that. |
| `Was Radio + NFC` and `Not Checked` are said apart from `None`. | A cap is changed while the device is off. After a start nobody knows, and `None` beside a cap that is plugged in looks like a fault. |
| Two keys unlock. | A pocket can't press them by accident. There is no password: the lock stops presses, not people. |
| Opposite sides of the cube have the same colour. | You never see both, so three colours of the theme are enough. |
| The charges and the 15 seconds are those of the stock launcher. | The owner chose them (Dec 24, 2026). The device then behaves the same with both launchers. |
| Qubix OS turns an empty device off by itself. | Turn Off lets the apps save and closes the card. An empty battery cuts the power without either. |
| No key stops the count. | There is nothing to gain: the power would go soon anyway. |
| The charger, a charge above 3%, or a battery that doesn't answer stops it. | Nothing turns off on a guess. A silent battery isn't a better one: the next low charge that is read starts a new count, with all its seconds. |
| The battery is asked once more at the end of the count. | What the system knows is up to 5 seconds old. The charger may have come. |
| The reminder takes the keys. | It comes once, and nobody can miss it. |
| The count is in the title bar, over the title and the clock. | The app still has the keys, so all that they act on has to stay visible: a question of Settings, the menu of Power or the text to save. A box in the middle is easier to notice, but Enter behind it could choose Restart unseen. To hold such questions back instead would need every app to help, and would delay a wanted answer. |
| The warning at 4% takes the place of the title, and doesn't blink. | It stays for minutes. The app, the clock and the charge have to stay readable, and each new frame costs power. |
| No question about packages comes before it. | Nobody may be there to answer, and the power goes in any case. |
| None of them makes a sound. | The device may be in a meeting or beside a bed. |
| Turn Off and Restart are behind P on Home, and also in Settings. | They are needed each day, and Settings is four keys away. P is the first letter of Power, as A is of All Apps. |
| The menu asks nothing more, but Settings does. | P and Enter are two presses on purpose. In Settings the row stands among switches that one changes quickly. |
| The apps are asked to quit before Linux stops. | Linux would end them all at once with a signal, and Editor could lose the last seconds. |
| All of them together have 5 seconds. | They save at the same time. One that hangs must not keep the device on. |
| The seconds count down from 15, with a bar. | A sentence that stands still looks like a device that hangs. A stop took about 5 seconds, and the rest is for a slow card. |
| No number says that the power may go. Only the dark screen and the red light of the card do. | The count can't see the card. Linux waits up to 90 seconds for a service that doesn't end, and power that is cut then can damage files. |
| After the 15 seconds the number counts up. | It says that the device takes longer than usual, and that it still works on it. |
| The screen timeout waits while the device turns off. | It makes the screen dark too, which would look like the sign. |
| When the count has gone and the device is still on, the screen stays lit for at least 14 seconds, whatever the timeout, also on the Lock Screen. | A message behind the count, such as why Linux refused, has to be seen. Dark right after it would look like the sign. |
| A Turn Off or Restart that wasn't sent before Settings left the front is dropped, and Settings says so. | You have seen what became of it, and open Settings for something else. Asking again costs one Enter. |
| A new Turn Off or Restart waits until the last one and its count have ended. | Two counts on one screen would each take the other for Qubix OS. Linux is slow in that moment too, so a second request wouldn't be faster. |
| The count goes on when Qubix OS has ended. | Linux ends Qubix OS among the first. Without a program of its own the number would stand still after a second or two. |
| The screen goes dark when the card is closed. | It is a sign that needs no counting. The red light goes off a moment later, so the text on the screen and the guides name both. |
| It turns black, and its light goes off. | Should the light stay on after all, a number on it would look like a device that hangs. |
| After Restart the light stays on until the device starts again. | Only Turn Off may look like the sign for the power switch. |
| `The card is closing.` shows only in the last step of Linux. A count that is taken back leaves the screen as it was. | Every end of the count said it before, also after a refusal. On a device that still runs, the screen timeout would then have made it dark. |
| Nothing takes Turn Off back once Linux has agreed. | Linux has no way to stop it halfway, with half of its services gone. Esc leaves the menu before. |
| The emulator turns nothing off, also with `QUBIX_HARDWARE=real`. | It must not turn your computer off. That variable is for its microphone or its radio, and an empty battery there is a simulated one. |


## How It Works

**The Timeout:** The system notes when a key was last used, also while an app is in front, and wakes up when the time in
`settings.conf` has passed. In the last 15 seconds of it the system looks once a second, for a Turn Off or Restart that is on its way. Then it writes 0 to the backlight and takes the keyboard for itself, so that the first key reaches no app.
It gives the keyboard back when that key comes up. While an app with `keep-screen-on` is in front, the time starts over. When Qubix OS
ends it leaves the backlight on. When `./qubix stop` ends the test copy, the script does that.

**The network name** comes from Linux. A sample scan goes first (`QUBIX_WIFI_SCAN`, or `iw-scan.txt` under `QUBIX_LINUX_ROOT`):
it gives the network that it marks as associated.

### From Turn Off to No Power

1. The menu, or Settings, starts `qubix-leaving@.service` and then runs `systemctl poweroff` or `systemctl reboot`. The [package's rule](20-launcher-and-package.md#the-parts-of-the-package)
   allows these without a password. [leaving.zig](../../../kit/leaving.zig) has the command. When Linux refuses, the service ends again. The same holds when Linux doesn't answer
   within 10 seconds: the request is taken back, and the count ends. Without that it would go on over a screen that works.
   The command has its own clock for that and its own group of processes, so it also ends in time while Settings is [paused](15-how-apps-run.md#apps-in-the-background) behind another app or the Lock Screen. Settings says why when you come back.
   A process of its own ends the count, because a systemd that is slow with the request can be slow with that too, and the screen must not stand still for it. If Linux has agreed after all, the count stays.
   **While the count has the display, no app gets the press of a key,** or it would change what nobody sees, such as Grove Power. The [kit's main loop](../../../kit/app.zig)
   looks for the count's lock at each press. An app that was busy meanwhile looks too late. So each count also notes from when until when it had the display, in `/run/qubix-covered`, and a key from those times does nothing ([cover.zig](../../../kit/cover.zig)). An app that comes back to the front meanwhile, as after unlocking, draws when the count has gone, and the switcher gets no picture of the count. Holding Esc or Tab, the Lock Screen and the orange keys work on, and an app can keep a key with [`coveredKey`](../../2-making-apps/07-how-an-app-works.md#keys-behind-the-count). Whoever takes a press gets its release. When the service never starts, the keys of an app work as always, and [those of Home don't](#low-battery).
   In Settings a user without that rule types a password. The count of the refused try can stay on the display a little longer, so the prompt opens when that has ended.
   From that refusal until then only Esc does something, and cancels. Before it, Esc does nothing, as Linux may still agree, and the count looks the same both times.
   So the user's guide only promises the Esc at the prompt. After the password a new count starts, with a service of its own.
   Home and Settings say `No answer. It may still turn off.`, or `restart`, as nobody knows whether the request arrived.
   For two minutes after that, the longest that a device needs which agreed, Settings says on both rows to keep the switch on and to wait, and its question says it too. After a refusal it doesn't.
   **When Linux has agreed and the device is still on** after two minutes, Home and Settings say `The device is still on.`, and to save your work and try again. Until then Settings shows `One Moment...` and opens no question. While a count still has the display, it waits for that too.
   The count can still be on the display then. When it ends, it puts back what Qubix OS or an app has drawn there, because those draw only what has changed.
   **While the count has the display, no app draws.** Otherwise the two would take turns on it, as Settings changes its page and Home comes to the front when Settings ends.
   The kit [asks for the display](../../../kit/host.zig) for each frame. A frame that is refused waits, and comes within 0.1 seconds after the count has gone. An official app doesn't ask, so the count covers it once a second.
   Only one count has the display: it holds a lock on it, and another one waits for that. While one runs, or a request is on its way, Home and Settings start no other and say `Wait. The last try is still ending.`
   **Whether a request is on its way** says its command, which Linux lists among what runs. It is there before the count, and also without it. When Linux refuses, or gives no answer, it ends. When Linux has agreed, a copy of it stays.
   So Home knows of a request of Settings too, and nothing is left behind if one of them crashes. Two minutes after the request it doesn't count any more, so that an empty battery is looked after again.
   **What you chose before Settings was paused isn't sent after it.** The pause can come at any moment, also right after your Enter, when an empty battery or a key takes Settings from the front. Opening its tile an hour later must not restart the device.
   So the system counts the pauses ([front.zig](../../../kit/front.zig)). Settings reads the number when it starts and when it hears that it is in front again, and gives the command the number from the moment of the choice. The command compares the two before it does anything else.
   The count is in a file of the kernel's memory (`memfd_create`), which has no folder, and `QUBIX_FRONT` tells the apps where it is. So neither a full disk nor a folder that can't be written keeps a pause from counting. A command that can't read the number asks Linux nothing. When there is no count at all, Settings says `Not possible now. Use Power on Home.` The line below names the command for Terminal, as Linux may refuse Home too. Power names it as well when Home itself knows that the count can't be used. It can't always know: a count that Home reads and Settings doesn't still gets `Settings can do it too, under Power.`, and Settings then names Terminal.
   When they differ, it asks Linux nothing, and Settings says `Nothing was sent. Choose it again.` The system pauses first, then counts, and only then looks for a request. So it either finds the command, or the command finds the new number, and the two never ask Linux at once.
   This also holds for the second try as root, after Linux has refused the user, and when Settings is closed while it is paused. The Enter that gives the password is a new choice, and belongs to the moment when you press it. A password that sudo was still checking when Settings left the front therefore sends nothing, and one that you give after coming back does. A request that Linux already has goes on.
   The screen timeout waits while a request is on its way or the count runs, whoever started it, and starts over then. Qubix OS looks for them in the last 15 seconds of the timeout, so whatever comes after one can be seen for 14 seconds or more.
   The Lock Screen has no clock of its own on the device: it empties itself when the backlight goes off.
2. systemd, which starts and stops the services of Linux, sends Qubix OS the signal `SIGTERM`. `KillMode=mixed` in
   [qubix.service](../../../packaging/qubix.service) keeps the signal from the apps.
3. [stopping.zig](../../../kit/stopping.zig) turns the signal into the end of the main loop. Every open app gets `focus off` and the end of its input, all at once, and
   quits as it always does. An official app gets `SIGTERM`. After 5 seconds the rest is killed.
4. systemd stops the other services. The leaving service goes on, as it has no `Conflicts=shutdown.target`: it draws the same screen once a second.
   Its name has the choice, the theme and the time of the request, so the number doesn't jump.
5. When only it is left, systemd becomes `systemd-shutdown` and ends it too. The count sees this in the name of the first process. Only then it draws `The card is closing.` without a number, because nobody counts any more, and ends. systemd writes everything to the card and unmounts it.
6. systemd runs `qubix-dark` in `/usr/lib/systemd/system-shutdown`. For Turn Off it fills the display with black, sets the [pin of the light](../5-hardware.md#checked-on-a-device) low, and then the backlight to 0. For Restart it sets that pin high, so the screen stays lit. Then the kernel stops its drivers, and turns off or starts again.

After that the red light for the memory card goes off too, so the screen and the user's guide say to [wait for both](../../1-using-qubix-os/3-home-screen.md#turn-off-or-restart).

Steps 2 to 4 are the same for `sudo poweroff` in Terminal and for a command over ADB or SSH, but nothing counts then. The screen goes dark all the same.

**When it takes long:** The service gives up after 120 seconds, and so does Qubix OS if it still runs. Then Linux has stopped something that hangs, or it never will.

**The test copy** has neither the service nor `qubix-dark`, unless the package is installed too. Its number stops when Linux ends it.

**Why the step 6 sets the pin:** A backlight of 0 stops the dimming, and so do the kernel's drivers at the end. Then the pin of the light has the level that it rests at.
The device starts with a high one, which is lit. The stock launcher sets it low at each start. When Qubix OS started with the device in its place, nobody did, so the screen stayed lit after Turn Off.
Now Qubix OS [sets it low at the start](20-launcher-and-package.md#the-parts-of-the-package) too, so the screen timeout also turns the light off.

**The power switch** alone is an emergency stop. The device's [driver for it](../5-hardware.md#checked-on-a-device) only writes what waits, makes the card read-only and cuts
the power. No app is asked.

## Tested

- **The timeout** was tested on the device, on Home, in Files, in Camera and in an official app, by the brightness that Linux reports. Since the light's pin is set at the start, the pin itself is low then too (Dec 24, 2026). When Qubix OS is stopped while it is dark, the
  stock launcher comes back lit. In the emulator only the Lock Screen goes dark, as there is no backlight.
- **The dark Lock Screen** was tested headless, with a clock that the test moves, and with counts that end before and after the timeout.
- **The cap** has tests for the record and for every text. It is still to try with a real one: see the [Hardware Tests](../6-hardware-tests.md#19-the-cap-on-the-lock-screen).
- **Which battery counts** has tests with a keyboard's battery listed before and after the gauge, and with a gauge that says `Unknown`, isn't there or gives no charge. On the device, the real gauge gave the charge and the bolt at the top (Dec 25, 2026).
- **The Enter that closes the reminder** ran on the device with Settings, a file as the display and a pipe as the keyboard: with the system's line first, with the Enter first and with a held Enter, no row of Settings opened. Nor did one with up to 50 other keys waiting before the Enter, in 64 tries. The real keyboard gives its times on the clock that this needs (Dec 25, 2026).
  So did a second Enter, up to three counts in a row while the app was busy, and unlocking before and during a count, as a user without rights (Dec 25, 2026).
- **A backlight that doesn't turn on or has no brightest value, a request that is refused behind the Lock Screen or the walkthrough, and long queues of keys** have tests with stand-ins. Two gauges ran in a container
  with a stand-in for `systemctl`: with one of another device at 3%, nothing was asked of Linux. Nor was anything asked when another gauge took the place of the own one 2 seconds before the end of the count (Dec 25, 2026).
- **The notice about Rime** waited for the reason and came back after it, and **the charge beside a warning** was the device's over the demo Title Bar, in both themes: on the device, with files as the display. **A long reason and a request without an answer** ran in a container, with a stand-in for `systemctl` (Dec 25, 2026).
- **The keys under the count and the reminder** ran on the device with files as the display and the light: a question of Settings with its selected answer stayed visible under the count, holding Esc or Tab under the reminder went Home or locked from Home, Search and Settings, and a tap did nothing (Dec 25, 2026).
- **Low battery** has tests for each charge, for the charger at every moment, and for a kit app and an official app in front, with stand-ins for the apps and the battery. It is still to try on the device, with a
  battery that runs down: see the [Hardware Tests](../6-hardware-tests.md#16-the-battery-warning).

- **Turning off:** The menu, the question about packages and the end of several apps at once have tests with stand-ins. Three restarts of the device ended with every file system unmounted, as
  its log shows. On the device, the service was stopped while Editor had unsaved text: it took 0.35 s, and the whole text was there as a draft (Dec 22, 2026).
- **The keys behind the count** ran in the same container, with files in place of the two 5 V ports: with a refused, a slow and an accepted request, behind the Lock Screen
  and on Home, no port changed. Without a count, and after it, the ports switched (Dec 24, 2026).
- **The password before turning off** ran with stand-ins for `systemctl` and sudo in a container, with one file as the display of Qubix OS and the count: with a slow end of
  the first count, with Esc, and with 125 seconds at the prompt (Dec 24, 2026). It is still to try with a second user on a device.
- **The count and the dark screen** ran with systemd in a container with Debian 13, with the package, a file as the display and a service that takes 4 seconds to
  stop. The number went on through these seconds, the last text came, and then the light was 0. After Restart it stayed on. A user without root could start
  this service, and no other (Dec 23, 2026). A count that was stopped put back the frame from before, for both choices, and only a real end of
  the container showed `The card is closing.` (Dec 24, 2026). On a device, Restart worked. Turn Off left the screen lit before the pin of the light was set. The step of `qubix-dark` was run by hand since, without turning off: for Turn Off the picture was black and the pin low, and for Restart the picture stayed and the pin was high. Then the owner tried it: after Turn Off the screen was dark, from Settings without a cable and from Home with one, and after Restart it stayed lit (Dec 24, 2026). The rest is in the [Hardware Tests](../6-hardware-tests.md#17-turn-off-and-restart).
- **Turn Off and Restart from Settings** ran in a container, with every change of the display recorded for 6 seconds, while the battery changed and Qubix OS was asked to end. Before the fix the display changed 10 times,
  three of them to a frame of Settings or Home. Now it changes 7 times, once for each number, as from Home. After a refusal Settings was back within 0.02 seconds. On a device it doesn't flicker any more (Dec 24, 2026).

**Next:** [Password Prompt](08-password-prompt.md) · **Back:** [Changing Qubix OS](../README.md)
