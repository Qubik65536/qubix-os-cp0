# Satellites

Satellites says when satellites come over you, and where to look. [Source](../../../apps/satellites) · [How to Use It](../../1-using-qubix-os/6-apps/12-satellites.md)

| By Eye | The Sky | Radio | The Sky in the Orange Theme |
| --- | --- | --- | --- |
| ![Four passes can be seen by eye. Each has its time, directions and highest elevation.](../../pictures/satellites.png) | ![A pass goes from the north-west to the south, and is now 25 degrees high.](../../pictures/satellites-sky.png) | ![A radio satellite is shown with the frequency to tune to now.](../../pictures/satellites-radio.png) | ![The same pass is shown in the orange theme.](../../pictures/satellites-sky-orange.png) |

## What It Does Now

- It works out the passes of the next 24 hours over your place, from orbits that are kept on the device.
- Without orbits it says to press U, and without a place, P.
- In the emulator it shows invented satellites over a public place, marked `Sample data` and `Sample place`.
- Behind other apps it is paused, as it only calculates, and catches up when it comes back.

## Decisions

These are all from Dec 22, 2026.

| Choice | Why |
| --- | --- |
| It opens on **By Eye**. Z and C go on to Radio and All. | Most people want to know when to look up. A list of all has more than a hundred passes a day. |
| **By Eye** has passes in sunlight, with the Sun 6 degrees or more below the horizon, and a top of 30 degrees while you can see it. Only satellites of the list of the brightest count. | One that is low, small or in the shadow of the Earth would send people out for nothing. |
| The space stations need no 30 degrees. | They are bright enough at any height. |
| Radio lists only satellites with a known frequency. | Without one there is nothing to tune to. |
| A pass must climb to 10 degrees. | Below that, houses and trees are in the way. |
| Each row has a small sky with the path in it. | It shows at a glance where the pass goes, high or low. |
| In the sky north is at the top and **east on the right**, as on a map. | Star maps have east on the left, for holding overhead. The radar of [Aircraft](19-aircraft.md) has the same round map, and one direction for both is easier. |
| The app fetches only on Enter, on the page behind U. | You decide when it uses the network. The request names the list and nothing else. |
| There are three lists: brightest, amateur radio and weather. | These are the satellites that one can see or hear. All active ones would be over ten thousand. |
| A list can be fetched every 2 hours, one after another, and a refusal stops for 2 hours. | CelesTrak updates every 2 hours, and blocks addresses that ask more often. |
| It fetches CSV, not the older format of two lines. | The numbers of the old format have five digits, and those ran out in July 2026. Your own files may use both. |
| Data is **old from 7 days on**, and still used. | The error grows to some seconds to a minute by then. An old pass is better than none, if it says so. |
| It says `Clock is behind` when the time is before the data. | The clock may be wrong without a network, and then every pass would be too. |

**The page behind P** is the same in Satellites and Aircraft, and a change counts for both:

| Choice | Why |
| --- | --- |
| The place comes from the last fix of [GPS](06-gps.md), or is typed by hand. | Two readers of one serial port would take each other's sentences. |
| An old fix is fine, and shows its age. | A place that is off by some kilometres changes little. |
| It is a page in the apps, not in Settings. | Only these two need it so far. |

The place never leaves the device, and no log has it.

## How It Works

| File | What It Does |
| --- | --- |
| [sgp4.zig](../../../apps/satellites/src/sgp4.zig) | It calculates where a satellite is at a time, with **SGP4**, the model that published orbits are made for. [deep_space.zig](../../../apps/satellites/src/deep_space.zig) has its part for orbits of 225 minutes and more. |
| [elements.zig](../../../apps/satellites/src/elements.zig) | It reads the **elements**, the numbers that describe an orbit, as CSV or as two lines. |
| [passes.zig](../../../apps/satellites/src/passes.zig) | It finds rise, top and set, whether you can see a pass, and the Doppler shift. |
| [library.zig](../../../apps/satellites/src/library.zig) | It has the satellites in memory, up to 512, each once. |
| [fetch.zig](../../../apps/satellites/src/fetch.zig) | It asks CelesTrak through `curl`, one list after another. |
| [radios.zig](../../../apps/satellites/src/radios.zig) | It has the frequencies. |
| [screen.zig](../../../apps/satellites/src/screen.zig) | It draws the screens. It searches a few satellites on each tick, so the screen never waits. |

A new list takes the place of the old one only when it has elements in it. After a refusal or an answer that isn't elements, a file `refused` holds back the next try for
two hours, also after a restart.

### The User's Place

[kit/place.zig](../../../kit/place.zig) keeps it for all apps. Only the user can read its two files:

| File | What Is in It |
| --- | --- |
| `~/.local/state/qubix/last-fix` | It has the last fix. GPS writes the first one at once, then one a minute while the place changes by 100 m or more, and every 10 minutes at rest. A recording that GPS plays back is never written. |
| `~/.config/qubix/place.conf` | It has a place typed by hand, such as `51.4779 -0.0015` or `51.4779 N, 0.0015 W`, and which of the two counts. |

## Tested

- It was tested **headless**, without a screen. The model matches the cases that were published with it, to within a metre. The search agrees with an independent program for eight real satellites, within
  0.2 seconds and 0.05 degrees. Fetching ran with a stand-in for `curl` that answers, refuses, sends a web page or isn't there.
- **On the device, on Dec 22, 2026,** it fetched 326 satellites from the real server, had their passes a few seconds later, and took 2.5 MB of memory.
- Comparing a pass with the sky **hasn't been tried**.

## Ideas

A map of the world and a notice before a pass aren't planned.

**Next:** [Aircraft](19-aircraft.md) · **Back:** [The Design of the Apps](README.md)
