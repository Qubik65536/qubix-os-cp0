# Plan

One step at a time: agree on it, build it, try it, go on. A step is done when its
tests pass, the documents match, and it has been tried in the emulator or on the
device.

## Now

**2. Search and lock screen,** with the cube.

- Space opens search. Type part of a name, press Enter.
- Hold Tab to lock, hold Esc to go home. Tab, then Enter, unlocks.
- The smaller font for the date.

![Sketch of the search screen](pictures/sketch-search.png)
![Sketch of the lock screen](pictures/sketch-lock.png)

## Next

3. **The `./qubix` command,** and a starter app in Zig, C++, Rust and OCaml. The emulator
   then lets you choose the app in its panel.
4. **On the device.** Install, go back, check the caps and the list in
   [device.md](device.md).
5. **Settings, terminal, files, app switcher.**

## Later

6. **The tools,** one at a time: SSH and network, keyboard mode, GPS, LoRa
   messages, sub-GHz listener, NFC reader.
7. Our own SD card image.

## Done

1. **Emulator and home** (Dec 18, 2026). The kit, the home screen in both themes, and the emulator with
   both skins, the side panel, the keyboard layers and rendering at the resolution of the monitor.
   Tried on macOS only.

## Ideas

Not decided, just kept:

- **Run the build for the device in the emulator:** the arm64 Linux binary in a container or virtual
  machine, with the same framebuffer and events. It would find bugs that the native build hides.
- Voice recorder, sound scope, chip tune tracker, infrared remote.
