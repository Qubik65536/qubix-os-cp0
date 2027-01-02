# Settings

Settings changes what belongs to the device: the screen, sound, radios, networks, power, clock, updates and Quick Controls. [How to Use It](../../docs/1-using-qubix-os/5-settings.md) · [Design](../../docs/3-changing-qubix-os/4-apps/01-settings.md)

## Parts

| File | What It Is For |
| --- | --- |
| [main.zig](src/main.zig) | It starts the app, at one setting if an argument names it. |
| [screen.zig](src/screen.zig) | It has the groups, their rows and the keys. |
| [change.zig](src/change.zig) | It runs a program that changes the system, first as the user, then as root. |
| [wifi.zig](src/wifi.zig) | It lists, joins and forgets networks through NetworkManager. |
| [bluetooth.zig](src/bluetooth.zig) | It pairs and connects devices through BlueZ. |
| [services.zig](src/services.zig) | It has the clock, Ethernet, ADB, the launcher and the power. |
| [updates.zig](src/updates.zig) | It installs updates with `apt`. |
| [facts.zig](src/facts.zig) | It reads the battery, the storage and the facts about the device. |
| [zone_page.zig](src/zone_page.zig), [licences.zig](src/licences.zig) | They show the time zones and the licences. |

## How It Works

`qubix-settings time-zone` opens the group of that setting with the setting selected, as Search does.

There are two kinds of settings:

- **Values of Qubix OS**, such as the theme, are written to the settings file at once. Only what was changed here goes into the newest file, as Home and Music write it too. Settings then shows what the others have saved. A file that can't be read is never written.
- **Values of Linux**, such as a network, belong to other programs. Settings asks these programs what is so, and shows that.

Volume, brightness and the radios go through `DeviceControls` of the kit: `wpctl` of the sound server PipeWire, the file `brightness` of the backlight in `/sys`, and `nmcli`, `rfkill` and `bluetoothctl`. The outputs of 5 volts are files in `/sys/class/leds`.

Output and Input are the page `AudioPage` of the kit. It asks `pactl` for the devices, and sets the default with `pactl` and `wpctl` and the microphone with `amixer`: see [Sound](../../docs/3-changing-qubix-os/3-system/09-sound-light-and-radios.md#how-a-choice-is-carried-out).

### A Change to the System

No program is waited for: `kit.Job` starts it, and the app looks every 100 ms whether it has ended. `change.zig` goes through these steps:

1. It runs the program as the user, with `env LC_ALL=C.UTF-8`, so that the messages are in English.
2. If the message says that it is not allowed, it runs the program again with `sudo -n`, which never asks.
3. If `sudo` wants a password, the prompt of the kit opens. Then step 2 repeats.

### Networks

| Task | Command |
| --- | --- |
| Known Networks | `nmcli -t -f UUID,TYPE,ACTIVE connection show`, then `connection show uuid …` for their names and their protection |
| Networks in Range | `nmcli … device wifi list --rescan no`, then with `--rescan yes` |
| Joining a New One | `nmcli connection add type wifi …`, then `nmcli --wait 40 connection up uuid … passwd-file /dev/stdin` |
| Leaving, Forgetting | `nmcli connection down uuid …`, `nmcli connection delete uuid …` |

A network is known by its name and its protection together, as anybody can give an open network the name of yours. Two with one name are two rows, which show their protection, and only the one with the protection of the saved network counts as saved. A saved network with WPA2 also stands for one with WPA3 alone, as long as no network with WPA2 and that name is in range, because NetworkManager joins both. When the selected network goes, its row stays as `Away`, so that Enter never joins another one in its place.

The password goes to the standard input of `nmcli`, never into its arguments, which other programs can read. A new network starts without connecting by itself. That is switched on after it has worked once. When joining fails or is cancelled, only the network that this try added is deleted, by its id. One that was saved before stays, with its password. The app remembers which of the two it is when joining starts, as the list on the screen is read again meanwhile. The security can be none, WPA with a password (`wpa-psk`, `sae`) or `owe`. WEP and logins with a user name (802.1X) are refused with a message.

### Bluetooth

BlueZ, the Bluetooth service of Linux, is reached over **D-Bus**, the socket on which services take calls. The page registers an **agent**, which is the object that BlueZ asks when a code must be compared or typed. While the page is open it searches. Pairing is `Pair`, then `Trusted`, then `Connect`. Forget All Devices calls `RemoveDevice` for each paired device, and BlueZ deletes its files in `/var/lib/bluetooth`. A forgotten device also loses its line in Keyboard's `~/.config/qubix/keyboard.conf`, which Keyboard reads when it opens or comes to the front. When the page closes, the search, the visibility and the agent end.

### The Other Services

`services.zig` reads `timedatectl show`, `nmcli … device`, `systemctl show` for the two services of ADB, and the line `Next Boot` of `qubix launcher status`. It changes them with `timedatectl`, `nmcli device`, `systemctl` and `qubix launcher`.

`timedatectl` and `systemctl` get the option `--no-ask-password`. When a change needs a password, Linux then refuses at once, and Settings asks for it with its own prompt and runs the command again as root. Without the option, **polkit**, the service that decides who may change the system, asks with a dialog of the desktop that runs hidden behind Qubix OS. Nobody sees that one, and after 25 seconds the change failed with `Method call timed out`. That was the error of **Set by Network** up to 0.1.3.

### Updates

1. `apt-get update` runs as root and fetches the lists. With `APT::Update::Error-Mode=any` it fails when it can't fetch one of them. Otherwise it would report success
   and go on with the old ones.
2. `apt-get -s upgrade` runs as the user. It only simulates, and each line `Inst <name>` is an update. The line `N not upgraded.` says how many packages are held back, and the ones below `kept back` have their names. The page counts and names them, and never holds or releases one.
3. After a question, `apt-get upgrade` or `apt-get install --only-upgrade <name>` runs as root, with `--no-remove`. So `apt` stops when another package would have to go.

`apt` writes to a log file and holds a **lock** on it, a mark that the kernel removes when the program ends. It runs in a process group of its own, so it goes on when Settings closes. At the next visit the lock shows that it still runs. A change of the system by `change.zig` goes on too. Programs that only read end with the app. In the emulator neither `sudo` nor `apt` ever starts, unless `QUBIX_HARDWARE` is `real`.

## Files and Settings

| Path or Variable | What It Is |
| --- | --- |
| `~/.config/qubix/settings.conf` | It has the values of Qubix OS, one `key value` in each line. Unknown lines stay. `QUBIX_SETTINGS` names another file. |
| `~/.local/state/qubix/settings/updates.log` | It is the output of `apt`. |
| `/sys/class/power_supply`, `/proc`, `/etc` | They have the battery and the facts, which are read every 3 seconds. |
| `QUBIX_WPCTL`, `QUBIX_BACKLIGHT` | They name stand-ins for `wpctl` and the folder of the backlight. |

## Limits

| What | Limit |
| --- | --- |
| Networks in Range, Known Networks | 48, 40 |
| Bluetooth Devices | 48 |
| Updates in the List | 200, and the Title Says How Many There Are |
| Password of a Network | 8 to 64 Characters |
| Reading Networks, Scanning, Joining | 10, 20 and 45 Seconds |
| Pairing, Connecting | 65 and 30 Seconds, Because a Person Must Answer |
| Being Visible | 180 Seconds |
| Other Changes | 20 or 40 Seconds |

## When Something Fails

- A program that is missing, fails or takes too long ends the change, and the page says why.
- Three wrong passwords or Esc end a change that needs root.
- When the saved networks can't be read, Networks says so and keeps the ones it knew. Otherwise each would look new, and ask for its password again.
- When some lists of packages can't be fetched, Updates still shows what the old ones have, says that they are old, and offers another try. It never says then that everything is up to date.
- Without BlueZ the page of the devices says so. When the connection to D-Bus is lost, it is tried again every 5 seconds.
- A level or an output that the device refuses says so, such as `EXT Power couldn't be changed.`, and the row and the file keep the last value that is known.
- When the settings file can't be read, a line says so and nothing is saved. The next change after its repair is.
- A value that cannot be saved says why, such as `The disk is full, so it isn't saved.`.

## Run and Test

From the folder of the repository:

```sh
zig build
cd emulator
QUBIX_HOME=/tmp/qubix-home cargo run -- ../zig-out/bin/qubix-settings
```

In the emulator the networks, devices, updates and facts are invented, only the charge and the charger are those of the emulator, and the radios, the clock and the packages of your computer stay as they are.
`QUBIX_HARDWARE=real` gives the pages your Linux computer instead, except for the battery, and Turn Off and Restart never act on it.
What you choose is real, though: it is saved in `settings.conf`, such as the theme and the volume. `QUBIX_HOME` names a folder for it, so that a
try stays apart from your own settings.

```sh
./qubix test settings
```

The unit tests use stand-ins: shell scripts for `nmcli`, `sudo` and `apt-get`, a D-Bus with an invented BlueZ inside the test, and a folder in the form of `/sys`. Then the built app starts without a screen in a temporary folder, with its own settings file and keys on its standard input.
