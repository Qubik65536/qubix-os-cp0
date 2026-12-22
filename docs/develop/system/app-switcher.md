# App switcher

| Calculator between Settings and GPS | GPS, running in the background |
| --- | --- |
| ![The strip with Calculator in the centre, second of three, and 12 MB](../../pictures/switcher.png) | ![GPS third of three, recording, with running and 16 MB below](../../pictures/switcher-running.png) |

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
Try it in the [tour](emulator.md#browser-catalogue) using the
**Fn+Tab** button if the computer intercepts the keys.

The strip opens on the current app. Press `Z` or `C` to move through a
horizontal strip of saved screens. The last and first apps are neighbours.
Show the selected screen in the centre with part of each neighbour visible.
The title shows its position and the number of open apps. Below the
preview, show the app name, current task and memory use.

| Sketch · Editor with unsaved changes | Sketch · GPS selected |
| --- | --- |
| ![Editor selected first of six with main.zig modified and 18 MB shown](../../pictures/sketch-switch-editor.png) | ![GPS selected fifth of six with recording status and 16 MB shown](../../pictures/sketch-switch-gps.png) |

Enter resumes the selected app. Esc returns to the app you came from.
From Editor press `Z` once to wrap to Settings, then again to reach GPS.
Enter resumes GPS. To cancel instead, press Esc before confirming.
You return to the same cursor and unsaved draft in Editor.
To close an app you no longer need, select it and press Backspace (Del). From Editor,
`Z` then Backspace closes Settings, and GPS takes its place.

Use each app's last saved screen as its preview.
The memory readings in these sketches are examples.
