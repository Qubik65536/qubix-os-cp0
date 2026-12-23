# System Keys

These keys work the same everywhere: Esc and Tab, the orange keys, and those for screenshots and help.
Source: [child.zig](../../../kit/child.zig), [linux.zig](../../../kit/linux.zig), [screenshot.zig](../../../kit/screenshot.zig) and
[help.zig](../../../kit/ui/help.zig).

## What It Does Now

### Shortcuts

| Key | What It Does | Where |
| --- | --- | --- |
| Esc, Tapped | Go back. On an app's first screen it leaves the app. | Everywhere |
| Esc, Held 3 Seconds | Go [Home](01-home-screen.md). The app stays open. | Everywhere |
| Tab, Tapped | Do what the app says. On Home it opens the menu of a tile. | Everywhere |
| Tab, Held 3 Seconds | [Lock the screen](07-screen-lock-and-battery.md#lock-screen). | Everywhere |
| Fn+Tab | Open the [App Switcher](04-app-switcher.md). | Everywhere |
| Alt+F4, Typed as Alt+Fn+4 | [End the app](#ending-an-app-with-altf4) in front, also when it has frozen. | Everywhere but in Keyboard |
| Fn+H | Show [help](#help-on-fnh) for the current screen. | Screens of the Kit |
| Fn+J | Save a [screenshot](#screenshots). | Everywhere |
| Fn+A, Fn+S, Fn+D | [Mute the sound, or make it quieter or louder](09-sound-light-and-radios.md#orange-keys-for-sound-and-light). | Everywhere |
| Fn+U, Fn+I | [Make the screen darker or brighter](09-sound-light-and-radios.md#orange-keys-for-sound-and-light). | Everywhere |
| Ctrl+Space | Change between English and [Pinyin](10-chinese-input.md). | Text Fields |
| Ctrl+P | Show a [password](08-password-prompt.md) while you type it. | Password Fields |

[Home Screen](01-home-screen.md), [Search](02-search.md) and [Quick Controls](03-quick-controls.md) have keys of their own. The keys of each app are on
[its page](../../1-using-qubix-os/6-apps/README.md). [Typing](../../1-using-qubix-os/4-typing.md) explains Fn, Sym and Shift.

### Esc and Tab

They do what the stickers on the device say. A press of up to 0.6 seconds is a tap. When the key is held longer, a notice over the bottom of the screen names
what comes, home or lock, with the seconds left and a bar that fills. After 3 seconds the key acts, while it is still down.
Letting go before that does nothing. It counts neither as a tap nor as a hold.

![Esc is held on Home. A notice says Hold to Go Home, 2 s, with a bar filled halfway.](../../pictures/hold.png)

- You can lock from everywhere, also from Search and over an app. After unlocking you are in the same place.
- With another key, such as Shift+Tab, Ctrl+Tab or Fn+Esc, they are other keys. Those reach the app at once and never go Home or lock.
- [Official Apps](19-official-apps.md) have rules of their own: holding Esc ends them.

### Ending an App with Alt+F4

The app in front is asked to end: the end of its input tells an app of the kit, and SIGTERM an official one. Editor then keeps its draft, as when it is closed in the App Switcher.
After a second it is killed, with all that runs in its process group. This works on a frozen app because the system reads the keyboard too.

| Choice | Why |
| --- | --- |
| It asks first, and kills after a second. | One key is enough for a healthy app and a frozen one, and a healthy one loses nothing. |
| There is no question before it. | An app that has frozen covers the screen, and three keys at once are rarely an accident. |
| Everything that the app started ends too. | A frozen app often waits for a program that it runs. |
| Keyboard sends it to the computer. | It closes a window there. Alt+Tab goes to the computer as well. |
| An app that runs as root stays. | Qubix OS runs as the user, and Linux doesn't let it end such an app. |

### Screenshots

**Fn+J** saves what the screen shows, whatever is in front, as `~/screenshots/screenshot-20261222-141502.png`. A notice says
`Saved in screenshots.` or `The screenshot wasn't saved.` A second picture within 1.5 seconds shows the notice of the first.

### Help on Fn+H

![The help of Home shows its keys as badges, with what each does beside them.](../../pictures/help.png)

Every screen that uses the kit's Ui has a help, also while a text field has the keys. It covers the content between the bars. First come
the screen's hints, also those that the hint bar has no room for, and after a small gap the keys that the app adds. A long help
scrolls with F, X or the arrows. Esc or Fn+H closes it.

- While it is open every key belongs to it, and time and background work go on.
- Over a question it lists the keys of the question.
- Home, All Apps, Search and Quick Controls add the keys that work everywhere. The Lock Screen has no help.
- The lessons, the tour and the guide of the catalogue have a help of their own on Fn+H.

## Decisions

| Choice | Why |
| --- | --- |
| Help is Fn+H. | The H key has **help** printed in orange, the Fn layer. It never types, so it works in text fields too. In a browser F1 stands in. |
| Screenshots are Fn+J. | It is the screenshot key of the device's Fn layer. |
| The system takes the screenshot, not the app. | It works in every app and every language, and in official apps. |
| No app gets Fn+J, not even Keyboard. | The key always does the same. |
| Shift and a number type `!@#$%^&*()`. | Everyone knows it from a full keyboard, and it did nothing before. The driver sends only the number, so the kit adds the symbol. In official apps, which read the keyboard themselves, it stays a number (asked for by the owner). |
| Pictures go to `~/screenshots`, beside `~/photos`. | Camera names its folder and its files in the same way. |
| Over an official app the backlight blinks instead of a notice. | Qubix OS can't draw over a program that draws by itself. |

## How It Works

**Esc and Tab:** While an app runs, the system holds both back until it knows whether they are tapped or held. A tap reaches the
app as a press and a release. When it is held longer, the key is the system's, and the app gets nothing of it. On the device each app reads
the keyboard itself, so its kit holds them back in the same way, and Fn+Tab never reaches the app. The time comes from Linux's key
events, so a slow frame can't make a tap look held. [How Apps Run](15-how-apps-run.md#keys-on-the-device) has the rest.

**Screenshots:** The system reads the display, as it does for the pictures of the App Switcher, and
[screenshot.zig](../../../kit/screenshot.zig) writes the PNG. Then the app gets the event `screenshot`, and its kit draws the notice.

**Help:** The runtime gives every key and every frame to the help first. Each frame of the Ui leaves its hints there, so the help
can list them without a word from the app. An app adds keys that have no hint while it builds the screen:

```zig
b.help(&.{ .{ .key = "Ctrl+S", .action = "Save" }, .{ .key = "Ctrl+Z", .action = "Undo" } });
b.ownHelp(); // this screen shows a guide of its own on Fn+H
```

- The app is drawn first, and the help over it. So it is always the help of the current screen, in its theme.
- When the help opens, the app gets the releases of the keys that are down. Until it closes the app gets ticks and no keys, and a
  key that is still down then does nothing in the app until it is pressed again.
- A screen that draws its bars itself calls `kit.help.offer(context, &hints, &others)` in `render`, as Home and the games do. If it
  doesn't, it gets Fn+H itself, as the Christmas Tree does.
- `kit.help.open()` in `handleKey` opens the help with another key.

## Tested

- **Esc and Tab** were tested headless, and on the device with real presses on Dec 21, 2026.
- **Screenshots** were tested on the device, on Home, in Files and in an official app.
- **Fn, Sym, Shift and Ctrl** were [checked on the device](../5-hardware.md#checked-on-a-device).
- **Help** was tested headless. It wasn't tried on the device yet.
- **The orange keys** are covered in [Sound, Light, Radios and Power](09-sound-light-and-radios.md#tested).

**Next:** [External Keyboards](06-external-keyboards.md) · **Back:** [Changing Qubix OS](../README.md)
