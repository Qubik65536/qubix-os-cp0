# Satellites

| Next passes | The sky |
| --- | --- |
| ![Four passes to see by eye, with time, directions and highest elevation](../../pictures/satellites.png) | ![A pass from the north-west to the south, now 25 degrees high](../../pictures/satellites-sky.png) |

Satellites says when a satellite flies over you in the next 24 hours, and where to look. One such flight is called a
**pass**. The satellites in the pictures are invented.

## Keys

| Key | What it does |
| --- | --- |
| **Z C** | change the list: by eye, radio, all |
| **F X** · **Enter** | choose a pass · open its sky |
| **P** | your place |
| **U** | the data: how old it is, and fetch it |
| **Esc** | go back |

| Key in the sky | What it does |
| --- | --- |
| **Z C** | the pass before · the next one |
| **F X** | another frequency, if the satellite has more than one |

## How to

### Set your place

Do this once. [Aircraft](aircraft.md) uses the same place. It stays on the device.

1. Press **P**.
2. Choose **GPS** for the last position of the [GPS](gps.md) app, or **By hand**. Press **Enter**.
3. By hand, type two numbers, such as `51.4779 -0.0015`: first the latitude, then the longitude. North and east are positive.
   Map programs show these numbers. Press **Enter**.

### Fetch the data

1. Connect to [Wi-Fi](../settings.md#join-a-wi-fi-network).
2. Press **U**, then **Enter**. Satellites fetches three lists from celestrak.org: the brightest satellites, amateur radio and
   weather.
3. Press **Esc**. The passes are there after some seconds.

After that it works without a network. Fetch again when the top right says `Old data`, from 7 days on.

### See a satellite

1. Choose the list **by eye**. It has only the passes that you can see without binoculars: your sky is dark, and the
   satellite is in sunlight and climbs high enough.
2. Choose a pass and press **Enter**. A round map of the sky opens. The middle is straight above you, north is at the top, and
   east is on the right.
3. Be outside before the time beside **Eye**. The bright part of the line is where you can see it.
4. During the pass a dot shows where it is. **Now** says how high and in which direction to look. 0 degrees is the horizon,
   and 90 is straight up.

Clouds and street lights are up to you.

### Hear a satellite

Choose the list **radio**. It has the satellites whose frequency is known. In the sky, **Tune** is the frequency to set on
your receiver now. It changes during the pass, because a satellite that comes closer sounds higher: the **Doppler shift**.

## If it doesn't work

| What you see | What to do |
| --- | --- |
| `No satellites yet.` | Fetch the data, as above |
| `Where are you?` | Set your place, as above |
| `The clock isn't set.` or `Clock is behind` | Connect to Wi-Fi, or [set the clock](../settings.md#set-the-clock) |
| `Nothing to see in 24 hours.` | No satellite meets the rules of this list. Look into the list **all** |
| `The newest there are.` | You can fetch every 2 hours. The website asks for that |
| `curl isn't installed.` | Type `sudo apt install curl` in [Terminal](terminal.md) |

## Good to know

- **How good the times are:** orbits change. After days the times are off by seconds, after weeks by minutes.
- **By eye** lists passes that climb to 30 degrees or more. The space stations are bright, so they are listed lower too. An
  eye marks these passes in every list.
- **Privacy:** the request to celestrak.org says nothing about you or your place.
- **Files:** your place is in `~/.config/qubix/place.conf`. The data is in `~/.local/share/qubix/satellites`.
- **Your own satellites:** put their orbits into `own.txt` in the folder of the data, as CSV or as two-line elements. Put
  frequencies into `radios.txt` there, such as `25544 145.800 voice`: catalogue number, MHz and a word.

Next: [Aircraft](aircraft.md) · Back to [The apps](README.md)
