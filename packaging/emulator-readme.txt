Qubix OS in the Emulator
========================

This folder has Qubix OS and its apps for your computer. The emulator shows them
on a CardputerZero in a window. You need no device.

Start "qubix-emulator" in this folder. Keep the other files beside it.

- The programs for macOS need a Mac with Apple silicon.
- macOS may block the programs, because they aren't signed. In a terminal, type
  xattr -dr com.apple.quarantine and the path of this folder.
- If Linux says "Permission denied", type chmod +x qubix-* in this folder.
- Linux has to be Debian 13, Ubuntu 24.04 or newer, on a 64-bit PC. It needs
  Vulkan, which draws the window. If a library is missing, type
  sudo apt install libxkbcommon-x11-0 libvulkan1 mesa-vulkan-drivers

Type on your keyboard, or click the keys of the device. Right-click the device
for more.

YOUR FILES: The apps are normal programs on your computer. Files and Editor work
with your real home folder, and can delete what is in it. To try things, give
them a folder of their own. On macOS and Linux, start the emulator like this, in
a terminal in this folder:

  mkdir -p ~/qubix-try
  QUBIX_HOME=~/qubix-try QUBIX_APPS=~/qubix-try/apps ./qubix-emulator

On Windows, in PowerShell:

  mkdir ~/qubix-try -Force
  $env:QUBIX_HOME="$HOME\qubix-try"; $env:QUBIX_APPS="$HOME\qubix-try\apps"
  ./qubix-emulator

This is no lock. Commands in Terminal, scripts in the language apps and the apps
of others still run as you, with all your files.

The guides are at https://github.com/Qubik65536/qubix-os-cp0.
LICENSES.txt has the licences of everything in this folder.
