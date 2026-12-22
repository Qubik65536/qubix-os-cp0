# When something goes wrong

## After installing

| What happens | Do this |
| --- | --- |
| Qubix OS crashes | It starts again by itself. After four times within a minute the stock launcher comes back and becomes the one that starts. `qubix launcher status` says when that was |
| The screen stays empty or frozen | `qubix launcher set stock --now` over ADB or SSH. If that doesn't help, restart the device |
| You want to know why it crashed | `journalctl --user -u qubix.service -e`, as your user |
| Music from a phone breaks off, or Wi-Fi got worse after the installation | Restart the device once. To go without the changed Wi-Fi settings, delete the file in `/usr/lib/firmware/updates/brcm` with `sudo` and restart. The next update of Qubix OS brings it back |
| `qubix: nobody is logged in on this device.` | The command ran as root before your user's session began. Wait until the device has started |
| `qubix: there is no stock launcher on this device.` | Its package, `applaunch`, isn't installed. Qubix OS is the only launcher then |
| `E: Unable to locate package` | `apt` needs a path to the file, such as `./qubix-os_0.1.0_arm64.deb` |
| Settings shows `None here` beside Start with | This is a [test copy](../make/commands.md#which-command-do-i-need), and the package isn't installed |
