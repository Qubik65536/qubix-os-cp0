# App Switcher

A strip of the open apps, to go back to one or to close it. Fn+Tab opens it.
Source: [switcher.zig](../../../system/switcher.zig).

| Calculator Between Settings and GPS | GPS, Running in the Background |
| --- | --- |
| ![The strip with Calculator in the centre, second of three, and 12 MB](../../pictures/switcher.png) | ![GPS third of three, with running and 16 MB below](../../pictures/switcher-running.png) |

## What It Does Now

The strip opens on the app that you came from. The selected app is in the centre with its last screen, and a part of its
neighbours is in view. Below it are its name, the file or setting it was opened with, and its memory. An app without a saved
screen shows its icon and name. The title has the position, such as `switcher  2/3`.

| Key | What It Does |
| --- | --- |
| Z, C | The app before or after. The last and the first are neighbours. |
| Enter | Goes back into the app. |
| Backspace (Del) | Closes the app. |
| Esc | Returns to where you were. |

- A closed app quits as at the end of its input, so Editor keeps unsaved work as a draft. One that takes longer than a second is
  ended by force. The next app takes its place in the strip, or the one before when it was the last. After the last app the
  switcher closes to Home.
- An app that works in the background, such as GPS while it records, says **running** beside its memory.
- Up to eight apps stay open. [How apps run](15-how-apps-run.md#apps-in-the-background) says which ones pause, and which one closes for a ninth.

## Tested

Headless, also through the whole system with GPS recording behind Editor
([headless.zig](../../../system/headless.zig)). macOS doesn't say how much memory an app has, so it is missing there.

## Ideas

- An app can't yet say what it is doing, such as "recording". Then the strip would show that instead of **running**.

**Next:** [System Keys](05-system-keys.md) · **Back:** [Changing Qubix OS](../README.md)
