# Settings

| Networks | Bluetooth devices | Battery |
| --- | --- | --- |
| ![The connected network first, then a saved one and the others by signal](../pictures/settings-networks.png) | ![This device's name, whether others see it, and four devices](../pictures/settings-devices.png) | ![Charge, state, time left, voltage, current and temperature](../pictures/settings-battery.png) |

The groups are Display, Sound, Wireless, Wired, Keys, Power, Date and time, Quick Controls, Device and Launcher.

| Keys | |
| --- | --- |
| F X · Enter · Esc | choose · open a group or a row with `>` · go back |
| Z C | change the value; it acts and is saved at once |
| Tab | in Networks and Bluetooth devices: the menu of the selected one |
| 1 to 8 | in Quick Controls: press two numbers to swap them |

You can also press Space on Home and type a setting's name, such as `time zone`.

| To do this | Open | Then |
| --- | --- | --- |
| Change the brightness, the theme or the screen timeout | Display | Z C |
| Join a Wi-Fi network | Wireless, Networks | Enter on it, type its password, Enter |
| Join one that hides its name | Wireless, Networks | Tab, Join a hidden network |
| Leave or forget a network | Wireless, Networks | Tab on it, Disconnect or Forget |
| Pair headphones or a keyboard | Wireless, Bluetooth devices | make it visible, wait until it is listed, Enter |
| Forget a Bluetooth device | Wireless, Bluetooth devices | Tab on it, Forget |
| Give this device another Bluetooth name | Wireless, Bluetooth devices | Enter on This device, type the name, Enter |
| Let another device find this one | Wireless, Bluetooth devices | C on Visible to others, for three minutes |
| Set the clock by hand | Date and time | Z on Set by network, then Enter on Date and time |
| Choose the time zone | Date and time, Time zone | type a city, Enter |
| Use the device from a computer | Wired, ADB | C. Set the side switch to Slave, connect the right USB-C port, and run `adb devices` on the computer |
| Power a cap or the Grove port | Power | C on EXT power or Grove power. Both are off again after a restart |
| See how the battery is | Power, Battery | Enter |
| See the free storage, or the licences | Device | Enter on Storage or Licences |
| Make a held key repeat, or not | Keys | Z C on Key repeat |
| Update the system | Device, Updates | Enter looks, Enter again installs |
| Restart or turn off | Power | Enter on Restart or Turn off, then choose it again in the question. Cancel is selected at first |
| Leave a keyboard to another program | Keys | Z on External keyboards |
| Go back to the stock launcher | Launcher, Stock launcher | Enter, then choose Open |
| Choose which launcher starts with the device | Launcher | Z for the stock one, C for Qubix; only when [installed](install.md) |

- **Your password:** Ethernet, the clock, the time zone, ADB and updates change the system, so they may
  [ask for the password](first-steps.md#when-qubix-asks-for-your-password) of your account.- **Connected through Wi-Fi or ADB?** Turning that off ends your connection. You then need the device's
  own keys to turn it on.
- **Networks with a user name**, as in offices, show `login`. Join them with `nmcli` in Terminal.
- **Updates** can take long. Connect the charger, and don't turn the device off until they have ended;
  you may leave Settings meanwhile.
- **File:** `~/.config/qubix/settings.conf` has the brightness, theme and the like. Networks, devices and
  the clock belong to Linux, so other programs see the same ones.
