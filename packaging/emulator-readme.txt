Qubix OS in the Emulator
========================

This folder has Qubix OS and its apps for your computer. The emulator shows them
on a CardputerZero in a window. You need no device.

Start "qubix-emulator" in this folder. Keep the other files beside it.

- macOS may block the programs, because they aren't signed. In a terminal, type
  xattr -dr com.apple.quarantine and the path of this folder.
- If Linux says "Permission denied", type chmod +x qubix-* in this folder.
- Linux has to be Debian 13, Ubuntu 24.04 or newer, on a 64-bit PC. It needs
  Vulkan, which draws the window. If a library is missing, type
  sudo apt install libxkbcommon-x11-0 libvulkan1 mesa-vulkan-drivers

Type on your keyboard, or click the keys of the device. Right-click the device
for more.

The apps use your real home folder. To keep them out of it, set QUBIX_HOME to
the path of another folder before you start the emulator.

The guides are at https://github.com/Qubik65536/qubix-os-cp0.
LICENSES.txt has the licences of everything in this folder.
