# Satellites

Satellites calculates when satellites pass over the user's place, where to look, and which frequency to tune to.
[How to Use It](../../docs/1-using-qubix-os/6-apps/12-satellites.md) · [Its Design](../../docs/3-changing-qubix-os/4-apps/18-satellites.md)

## Parts

| File | What It Does |
| --- | --- |
| [main.zig](src/main.zig) | It loads the files and the settings. |
| [screen.zig](src/screen.zig) | It has the lists and the sky, and spreads the search over the ticks. |
| [library.zig](src/library.zig) | It has the satellites in memory, each once. |
| [elements.zig](src/elements.zig) | It reads orbits, as CSV or as two lines. |
| [fetch.zig](src/fetch.zig) | It fetches orbits with `curl`. |
| [sgp4.zig](src/sgp4.zig), [deep_space.zig](src/deep_space.zig) | They calculate where a satellite is at a time. |
| [passes.zig](src/passes.zig) | It finds passes, and what can be seen of them. |
| [radios.zig](src/radios.zig), [radios.txt](src/radios.txt) | They have the frequencies. |
| [samples.zig](src/samples.zig), [vectors.txt](src/vectors.txt) | They have invented satellites, and published results for the tests. |

## How It Works

```text
celestrak.org -> curl -> visual.csv … -> elements -> SGP4 -> passes -> screen
                                          place, clock ------^
```

### Orbits

The **elements** of a satellite are the numbers that describe its orbit at one moment, the **epoch**. The app reads them as CSV, with the names of the CCSDS standard for
orbit data such as `MEAN_MOTION`, or as **two-line elements**, the older format, whose checksums it checks. A damaged line is left out, and so is one with an impossible date or number, or two lines of different satellites. The others stay. If a satellite is in several
files, the newest elements count.

**SGP4** is the model for which these numbers are published. It gives position and speed at any time. For orbits of 225 min and more it adds the pull of the Sun and the Moon,
in `deep_space.zig`. The app uses the constants WGS 72, as the publishers do.

### Fetching

The app uses the network only after Enter on the page behind U. It asks for one list after another: brightest, amateur radio and weather.

```sh
curl -q --fail --silent --show-error --proto =https --max-time 30 --max-filesize 262144 \
  --output download.part 'https://celestrak.org/NORAD/elements/gp.php?GROUP=visual&FORMAT=csv'
```

`curl` runs beside the app, which looks every 100 ms whether it has ended. `download.part` takes the place of the old list only if it has elements in it. The server renews its data every
two hours, so the app does not ask for a younger list. After an error from the server or an answer that is not elements, the empty file `refused` stops all lists for two hours, also after
a restart.

### Finding Passes

A pass is the time from rise to set. The search looks at the next 24 hours, and goes on every 10 min.

1. For each satellite it calculates the elevation at a time, and skips the time in which it cannot come over the horizon. The shortest step is 15 s.
2. It narrows down rise, top and set to 0.2 s, and drops passes whose top is below 10 degrees.
3. It checks whether the satellite can be seen: the Sun is 6 degrees or more below the horizon at the place, and the satellite is outside the shadow of the Earth, which counts as a cylinder.

Each tick of 40 ms calculates for at most about 30 ms, so the screen goes on reacting. In a pass the sky is drawn again every 500 ms.

**The Frequency:** A satellite that comes nearer is received higher than it sends. This is the **Doppler shift**: the frequency times the speed towards the place, divided by the
speed of light. While the satellite is up the app shows the frequency to tune to now, and before that those expected at rise and at set.

**The List of Frequencies:** [radios.txt](src/radios.txt) names its public sources and the day on which it was compared with them. After a new check, change that date there and in
[radios.zig](src/radios.zig). A test keeps the two the same.

## Files and Settings

| In `~/.local/share/qubix/satellites` | What Is in It |
| --- | --- |
| `visual.csv`, `amateur.csv`, `weather.csv` | They are the fetched lists. |
| `own.txt` | It has your own satellites, in either format. |
| `radios.txt` | It has your own frequencies, one a line: number, MHz and use. They come before the built-in ones. |
| `refused` | Its time says when the server last refused. |

The place comes from the last fix of GPS or is typed, as [The User's Place](../../docs/3-changing-qubix-os/4-apps/18-satellites.md#the-users-place) says.

| Variable | What It Does |
| --- | --- |
| `QUBIX_ELEMENTS` | It names one file of elements, or `sample` for invented satellites. |
| `QUBIX_CURL` | It names a program in place of `curl`. |

## Limits

| What | Limit | Why |
| --- | --- | --- |
| Satellites | 512 | The three lists have fewer, and the search stays short. |
| Passes | 2,048 | They have a fixed place in memory. |
| A File | 256 KiB | That is about 1,500 satellites. Of a longer one the app reads the lines that fit, and says so. |
| Frequencies | 128, and 8 Shown for a Satellite | They have a fixed place in memory. |

## When Something Fails

- Without elements or a place the screen says to press U or P. A failed download says why, and the old list stays.
- Elements that are 7 days old are still used, with `Old Data:` in front, as the error grows with time. That is the middle age of the oldest list. A pass shows the age of its own
  satellite.
- A satellite whose elements are more than ten years away has no passes, as SGP4 says nothing about such a time.
- `Clock Is Behind` means that the time is more than 2 days before the data, and `The clock isn't set.` that it is before 2026.
- Behind other apps the app is paused. When it comes back, it calculates what it missed.

## Run and Test

```sh
./qubix run satellites     # The emulator, with invented satellites when there are no files.
./qubix test satellites    # The tests, and a run without a screen.
```

The tests compare the model with the published results in `vectors.txt`, and the search with a slow one in small steps. Fetching runs a script in place of `curl` that answers, refuses, or
sends a web page. No test uses the network.
