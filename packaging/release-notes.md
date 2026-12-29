Qubix OS is a home screen with apps for the M5Stack CardputerZero. It is installed beside the stock launcher, and
you choose which one starts.

## Which File Do You Need?

| File | What It Is For |
| --- | --- |
| `qubix-os_…_arm64.deb` | It installs Qubix OS on your CardputerZero. |
| `qubix-emulator-macos.zip`, `-linux.zip` or `-windows.zip` | It shows Qubix OS in a window on your computer. You need no device. The one for macOS needs a Mac with Apple silicon, and the others a 64-bit PC. |
| `qubix-os_…_arm64.deb.sha256` | It has the checksum of the package, for `sha256sum -c` and for `qubix-update --file`, which needs it beside the package. |
| `yaegi-linux-arm64.tar.gz` | It is Go's prompt for the Go app on the device. You need it only for that. |
| `release-manifest.json` | It is for `qubix-update`. You don't need it. |

## Install It on the Device

Copy the `.deb` file to the device, and type this in the folder with the file:

```sh
sudo apt update
sudo apt install ./qubix-os_*_arm64.deb
```

Then open the **Qubix** tile in the stock launcher. The
[install guide](https://github.com/Qubik65536/qubix-os-cp0/blob/main/docs/1-using-qubix-os/1-install.md) explains each step, updates and how to remove
it. The [user guide](https://github.com/Qubik65536/qubix-os-cp0/blob/main/docs/1-using-qubix-os/README.md) explains the apps.

## Update It

If you have Qubix OS already, install the new package in the same way. Your settings and files stay. From then on `sudo qubix-update --install` does it, and `sudo qubix-update --rollback` goes back. The
[update guide](https://github.com/Qubik65536/qubix-os-cp0/blob/main/docs/1-using-qubix-os/8-update-back-up-and-recover.md) has the details, and says how to save your files first. The
[changelog](https://github.com/Qubik65536/qubix-os-cp0/blob/main/CHANGELOG.md) says what is new.

## Known Problems

- An iPhone that has paired for Music doesn't list the keyboard. The
  [guide of Keyboard](https://github.com/Qubik65536/qubix-os-cp0/blob/main/docs/1-using-qubix-os/6-apps/09-keyboard.md) says how to pair Keyboard first, which works. Nobody has tried Music after that yet.
- After each start of the device, Messages only listens until you confirm your region.

## What Nobody Has Tried Yet

- The apps for the caps and for a USB radio receiver ran mostly with simulated hardware. Texts in Public arrived between Messages and new versions of the official chat apps (Dec 24, 2026). Private channels and voice weren't tried between two devices. How strongly Messages sends was calculated for
  the antennas that come with the caps, and not measured. The certificates of the LoRa cap cover other frequencies and less power than its private channels use. In North America and Australia
  these channels send with less power, to keep to an estimate of the limits, so they are for chatting nearby. Nobody has tested the cap near a person at the power of Messages. **L** in Region lets Messages only listen.
- Tank Battle for two was played between a device and a computer over Wi-Fi. Over Bluetooth, a cap or infrared nobody has played it with two devices.
- The five arcade games ran on the device without its screen and sound. No person has played them there yet.
- `qubix-update` installed a test package on one device, went back and forward again. `qubix-backup` has no noted result from a device yet.
- Turn Off shuts the system down, but nobody has checked yet whether it also cuts the power.
- The emulator for Linux started on a simulated PC only. The one for Windows was built and tested automatically, but nobody has opened it.
