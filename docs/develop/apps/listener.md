# Listener

## Design

| Levels | Scope | Bursts |
| --- | --- | --- |
| ![Six channels with 433.92 MHz selected](../../pictures/listener.png) | ![433.92 MHz over 30 seconds, with gaps where nothing was sampled](../../pictures/listener-scope.png) | ![The last five bursts with the third selected](../../pictures/listener-bursts.png) |

**Built: the first version**, with a recorded sample (`QUBIX_RADIO`) played in real time.
Enter saves a reading to `~/sub-ghz/`, named by the local time; inside, times are in UTC.
Bursts show their local time. When a reading can't be saved, the line says why, such as
`not saved: ~/sub-ghz is read-only`. The CC1101 driver gives the cap [power](../system/sound-light-radios.md#power-for-a-cap), leads the
antenna through the filter for 433 MHz, tunes and reads the signal strength. It never sends,
and is untested. Without a radio the screen says what is missing: the power, the
device file or another chip than the one expected. A radio that gives nothing for 2 seconds, such as when its cap came
off, shows `The radio doesn't answer.` in Levels and Scope. Tested headless.

Small details: the screens are built from the kit's elements. Levels shows six dense rows,
selected as the kit's rows are, each with its bar drawn by the app. Bursts is a compact
table of five rows with the trigger level and the number of hits below it. Scope is the
kit's chart: a bar per second, 2 pixels apart, with the newest over "now", guide lines at
-40, -70 and -100 dBm, and bars that reach the trigger in the highlight colour. A sample too
weak for the scale still shows as a stub.

Use `Z` for the previous view and `C` for the next in this
receive-only app. The views wrap around, so either other view is one key
away. Use `F/X` to select a channel in **Levels**, tune **Scope** or
browse the log in **Bursts**. Enter saves the selected reading.

| Sketch · Levels | Sketch · Scope | Sketch · Bursts |
| --- | --- | --- |
| ![Six channels with live levels and peak markers](../../pictures/sketch-sub-ghz-levels.png) | ![Signal strength over 30 seconds on the selected channel](../../pictures/sketch-sub-ghz-scope.png) | ![Recent bursts with time, frequency, strength and age](../../pictures/sketch-sub-ghz-bursts.png) |

Levels compares channels with bars and peak markers. Scope follows one frequency.
Bursts keeps a history of signals that crossed a threshold. The sketches
use simulated readings.

Levels and Scope share the selected frequency. For example, select
433.92 MHz in Levels and press `C` to follow it in Scope. Press `C` again
to check the last burst. Keep the log and its selection when switching
views. Leave gaps in the chart where the receiver took no samples.
