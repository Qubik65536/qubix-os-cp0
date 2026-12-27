# Satellites

| Next Passes | The Sky |
| --- | --- |
| ![The list has four passes to see by eye, with time, directions and highest elevation.](../../pictures/satellites.png) | ![A pass goes from the north-west to the south, and is now 25 degrees high.](../../pictures/satellites-sky.png) |

Satellites says when a satellite flies over you in the next 24 hours, and where to look. One such flight is called a
**pass**. The satellites in the pictures are invented.

## Keys

| Key | What It Does |
| --- | --- |
| **Z C** | Change the list: By Eye, Downlinks or All. |
| **F X** · **Enter** | Choose a pass, or open its sky. |
| **P** | Set your place. |
| **U** | See when the data was fetched and how old it is, and fetch it. |
| **Esc** | Go back. |

| Key in the Sky | What It Does |
| --- | --- |
| **Z C** | Show the pass before or the next one. |
| **F X** | Show another frequency, if the satellite has more than one. |

## How To

### Set Your Place

Do this once. [Aircraft](13-aircraft.md) uses the same place. It stays on the device.

1. Press **P**.
2. Choose **GPS** for the last position of the [GPS](11-gps.md) app, or **By Hand**. Press **Enter**.
3. By hand, type two numbers, such as `51.4779 -0.0015`: first the latitude, then the longitude. North and east are positive.
   Map programs show these numbers. Press **Enter**.

### Fetch the Data

1. Connect to [Wi-Fi](../5-settings.md#join-a-wi-fi-network).
2. Press **U**, then **Enter**. Satellites fetches three lists from celestrak.org: the brightest satellites, amateur radio and
   weather.
3. Press **Esc**. The passes are there after some seconds.

After that it works without a network. Fetch again when the top right says `Old Data`, from 7 days on.

**Two ages:** `Since Fetch` is the time since you fetched a list. `Orbit Age` is the time since the orbits in it were measured, which is
some hours or days more. The second one says how good the times are. One satellite can be older than the rest of its list. So the sky of a
pass shows the age of its own orbit at **Data**, and the list marks a pass with `Old Data`.

### See a Satellite

1. Choose the list **By Eye**. It has only the passes that you can see without binoculars: your sky is dark, and the
   satellite is in sunlight and climbs high enough.
2. Choose a pass and press **Enter**. A round map of the sky opens. The middle is straight above you, north is at the top, and
   east is on the right.
3. Be outside before the time beside **Eye**. The bright part of the line is where you can see it.
4. During the pass a dot shows where it is. **Now** says how high and in which direction to look. 0 degrees is the horizon,
   and 90 is straight up.

Clouds and street lights are up to you.

### Listen for a Satellite

> [!IMPORTANT]
> **First look up the rules of the country where you are.** They say what you may receive, and what you may pass on.

1. Choose the list **Downlinks**. It has the satellites with a known **downlink**, a frequency that they send on. Choose a pass and press **Enter**.
2. Before the pass, **At Rise** and **At Set** are the frequencies that are expected then.
3. During the pass, **Tune** is the frequency to set on your receiver now. It changes, because a satellite that comes closer
   sounds higher: the **Doppler shift**.

**You may hear nothing.** The app calculates, and doesn't listen. Satellites are switched off, change their frequency or break. The page behind
**U** shows when the frequencies were checked. **Enter** there fetches orbits, but no frequencies. For the space station, see
[the current status](https://www.ariss.org/current-status-of-iss-stations.html), and for others [the reports of radio amateurs](https://status.amsat.org/).

## If It Doesn't Work

| What You See | What to Do |
| --- | --- |
| `There are no satellites yet.` | Fetch the data, as above. |
| `Where are you?` | Set your place, as above. |
| `The clock isn't set.` or `Clock Is Behind` | Connect to Wi-Fi, or [set the clock](../5-settings.md#set-the-clock). |
| `There is nothing to see in 24 hours.` | No satellite meets the rules of this list. Look into the list **All**. |
| You hear nothing during a pass. | The satellite may not send now. See [Listen for a Satellite](#listen-for-a-satellite). |
| `These are the newest.` | You can fetch every 2 hours. The website asks for that. |
| You see that only a part of a file is read. | The file is over 256 KiB, such as your own `own.txt`. Make it shorter. |
| `curl isn't installed.` | Type `sudo apt install curl` in [Terminal](21-terminal.md). |

## Good to Know

- **How good the times are:** Orbits change. After days the times are off by seconds, after weeks by minutes.
- **By Eye** lists passes that climb to 30 degrees or more. The space stations are bright, so they are listed lower too. An
  eye marks these passes in every list.
- **Privacy:** The request to celestrak.org says nothing about you or your place.
- **Files:** Your place is in `~/.config/qubix/place.conf`. The data is in `~/.local/share/qubix/satellites`.
- **Your own satellites:** Put their orbits into `own.txt` in the folder of the data, as CSV or as two-line elements. Put
  frequencies into `radios.txt` there, such as `25544 145.800 Voice`: catalogue number, MHz and a word.
  A line with an impossible date or number is left out, and the others stay.

**Next:** [Aircraft](13-aircraft.md) · **Back:** [The Apps](README.md)
