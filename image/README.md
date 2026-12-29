# The SD Card Image

**This is a plan. Nothing here can be built yet.** It will become an image for the card of a CardputerZero, with Qubix OS as its only launcher. [Updates and Images](../docs/3-changing-qubix-os/3-system/21-updates-and-images.md#track-2-the-image) compares the ways to update it.

## The Folder

Everything that makes the image will be text in this folder, so that the same source gives the same image:

| Path | What It Will Have |
| --- | --- |
| `image/packages.txt` | It will list the Debian packages, with `qubix-os` from our own repository. |
| `image/partitions/` | It will describe the partitions: the first one with `autoboot.txt`, two slots with a boot partition and a system each, and the data. |
| `image/boot/` | It will have `config.txt`, `cmdline.txt` and the overlays for the display, the keyboard and the sound. |
| `image/files/` | It will have files that go into the system as they are, such as `/etc/qubix/fresh-image`, which starts [OS Setup](../docs/3-changing-qubix-os/3-system/12-os-setup.md). |
| `image/slots/` | It will have the service that says whether a start was good, and the writer of the other slot. |
| `image/build.sh` | It will build the image in a container, in the workflow of a release. |

The finished image goes to the release on GitHub, and `release-manifest.json` names it as another artifact. Users move there with a backup from `qubix-backup`.

## Read First

[cm0-boot-probe.sh](../scripts/cm0-boot-probe.sh) shows how a device starts, and changes nothing:

```sh
adb push scripts/cm0-boot-probe.sh /var/tmp/
adb shell sh /var/tmp/cm0-boot-probe.sh > probe.txt
```

It leaves out the serial number, the name and the addresses of the device. Look through the text before you show it to others: `cmdline.txt` can have something of your own in it.

## The Bench Checklist

> [!WARNING]
> **Use a spare microSD card, never the one that you need.** These steps change how the card starts. Turn the device off before you change cards. A card that doesn't start harms nothing else: put the old one back.

**You need** a spare card with a copy of the stock image, a card reader, and the probe of the untouched card. A serial console helps, as the display stays dark until Linux runs.

| # | Step | What Has to Happen | Result |
| --- | --- | --- | --- |
| 1 | Start from the spare card, and run the probe. | It is the same as that of the first card, except for the IDs of the partitions. | |
| 2 | Copy `config.txt` to `tryboot.txt`, add a harmless difference such as `disable_splash=1`, and run `sudo reboot "0 tryboot"`. | The device starts with `tryboot.txt`. The probe shows `tryboot: 1`. | |
| 3 | Restart in the usual way. | It starts with `config.txt` again, and `tryboot` is 0. | |
| 4 | Make a second boot partition with a copy of the first, and an `autoboot.txt` with `boot_partition` and `tryboot_a_b=1`. | `partition` in the probe is the one that `autoboot.txt` names. | |
| 5 | Try the other partition with `sudo reboot "0 tryboot"`, and restart once more. | It starts from the second partition once, and then from the first again. | |
| 6 | Damage the kernel in the second partition, and try it. Turn the power off and on. | The first partition starts. Note whether it came back without your hand. | |
| 7 | Look at `RuntimeWatchdogUSec` in the probe, turn the watchdog on in `/etc/systemd/system.conf` of the spare card, and stop the kernel with `echo c \| sudo tee /proc/sysrq-trigger`. | The device restarts by itself. Note the seconds. | |
| 8 | Do step 5 again, and stop the kernel in the second partition. | The watchdog brings the first partition back. | |
| 9 | Cut the power with the switch while `autoboot.txt` is written, ten times. | The card still starts every time. | |
| 10 | Do step 1 with a card that has GPT instead of MBR. | Note whether it starts at all. | |
| 11 | Only if steps 2 to 8 fail: put U-Boot as the `kernel` into `config.txt`. | U-Boot shows its prompt on the serial console, and starts Linux with display and keyboard. Then compare RAUC and Rugix. | |

Write the results into [The Hardware](../docs/3-changing-qubix-os/5-hardware.md), and then decide between the two ways.
