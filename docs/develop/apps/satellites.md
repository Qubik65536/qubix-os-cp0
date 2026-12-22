# Satellites

## Design

| By eye | The sky | Radio |
| --- | --- | --- |
| ![Four passes to see by eye, with time, directions and highest elevation](../../pictures/satellites.png) | ![A pass from the north-west to the south, now 25 degrees high](../../pictures/satellites-sky.png) | ![A radio satellite with the frequency to tune to now](../../pictures/satellites-radio.png) |

**Built on Dec 22, 2026; tested headless and on the device.** The `satellites` tile opens it. It works
out the passes of the next 24 hours over the user's place from orbits kept on the device. The search was compared
with an independent program, for eight real satellites on low, medium and long orbits: rise, top and set agree within 0.2 seconds
and 0.05 degrees. Fetching was tried with a stand-in for `curl` that answers, refuses, sends a web page
or isn't there. On the device the app fetched 326 satellites from the real server, had their passes a few
seconds later, and took 2.5 MB of memory. No pass has been compared with the sky yet.

| Choice | Why |
| --- | --- |
| It opens on **By eye**; Z/C go on to Radio and All | Most people want to know when to look up. A list of all has more than a hundred passes a day |
| By eye means: in sunlight, the Sun 6 degrees or more below the horizon, and a top of 30 degrees while it can be seen. Only satellites of the list of the brightest count. The space stations need no 30 degrees | A satellite that is low, small or in the shadow of the Earth would send people out for nothing. The stations are bright enough at any height |
| Radio lists only satellites with a known frequency | Without one there is nothing to tune to |
| A pass must climb to 10 degrees | Below that, houses and trees are in the way |
| Each row has a small sky with the path in it | It shows at a glance where the pass goes, high or low |
| In the sky north is at the top and **east on the right**, as on a map | Star maps have east on the left, for holding overhead. The radar of Aircraft uses the same round map, and one direction for both is easier. The letters stand at the rim |
| The app fetches only on Enter, on the page behind U | The user decides when it uses the network. The request names the list and nothing else |
| Three lists: brightest, amateur radio, weather | These are the satellites that one can see or hear. All active ones would be over ten thousand |
| A list can be fetched every 2 hours, one after another, and a refusal stops for 2 hours | CelesTrak updates every 2 hours, and blocks addresses that ask more often |
| CSV instead of two-line elements | The numbers of the old format have five digits, and those ran out in July 2026. Own files may use both |
| Data is **old from 7 days on**, in the highlight colour, and still used | The error grows to some seconds to a minute by then. An old pass is better than none, if it says so |
| `Clock is behind` when the time is before the data | The device's clock may be wrong without a network, and then every pass would be too |

Without elements the app says to press U; without a place, P. In the emulator it shows invented satellites over a
public place, marked `Sample data` and `Sample place`. It is paused behind other apps, as it only
calculates, and catches up when it comes back.

*Not planned:* a map of the world, and a notice before a pass.

### The place

The page behind **P** is the same in Satellites and Aircraft, and a change counts for both. It has two rows:
**GPS**, the last fix that the [GPS](gps.md#design) app kept, with its age, and **By hand**, which takes `51.4779 -0.0015`
or `51.4779 N, 0.0015 W`.

- The apps don't read the receiver themselves, as two readers of one serial port take each other's
  sentences. So GPS keeps its last fix in a file of the user's alone. For satellites a place that is off by some kilometres
  changes little, so an old fix is fine.
- The place never leaves the device, and no log has it.
- It is a page in the apps and not a setting of the system, as only these two need it so far.

## The user's place

Only one program can read a serial port, or each would get a part of the sentences. So GPS writes its fix to
`~/.local/state/qubix/last-fix`, and other apps read that file: the first fix at once, then once a minute while the
place changes by 100 m or more, and every 10 minutes at rest. A file or a recording that GPS plays back is
never written. `~/.config/qubix/place.conf` has a place typed by hand, and which of the two counts.
Only the user can read either file.

## How it works

[Satellites](../../../apps/satellites) works out positions with **SGP4**, the model that published elements are made for;
[deep_space.zig](../../../apps/satellites/src/deep_space.zig) has its part for orbits of 225 minutes and more. It is
tested with the cases that were published with the model, to within a metre.

| File | What it does |
| --- | --- |
| [elements.zig](../../../apps/satellites/src/elements.zig) | reads elements as CSV or as two lines |
| [passes.zig](../../../apps/satellites/src/passes.zig) | finds rise, top and set, whether a pass can be seen by eye, and the Doppler shift |
| [library.zig](../../../apps/satellites/src/library.zig) | the satellites in memory, up to 512, each once |
| [fetch.zig](../../../apps/satellites/src/fetch.zig) | asks CelesTrak through `curl`, one list after another |
| [radios.zig](../../../apps/satellites/src/radios.zig) | the frequencies |

The search does a few satellites on each tick, so the screen never waits. A list that is less than two hours old
isn't fetched again. A new file takes the place of the old one only when it has elements in it. After a refusal or
an answer that isn't elements, a file `refused` holds back the next try for two hours, also after a restart.
With 326 real satellites the app takes 2.5 MB of memory. The search takes 0.3 s on a Mac in a container and a few
seconds on the device.
