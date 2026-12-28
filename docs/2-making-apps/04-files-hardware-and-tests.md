# Files, Hardware and Tests

This page shows how your app saves things and uses the parts of the device, and how you find mistakes.

## Save Settings and Files

Ask the kit where a file goes. Then the app works on the device, in the emulator and in a test:

| What | Zig | C++, Rust, OCaml |
| --- | --- | --- |
| What the User Chose, in `~/.config/qubix` | `kit.paths.config` | `config_path` |
| What No Program Can Make Again, in `~/.local/share/qubix` | `kit.paths.data` | Not There Yet |
| What the App Can Make Again, in `~/.local/state/qubix` | `kit.paths.state` | `state_path` |
| The User's Own Files, Such as `~/recordings` | `kit.paths.home` | The Variable `QUBIX_HOME`, or Else `HOME` |

In Zig these functions need the environment, which `main` gets as `init.environ_map`, and all but
`home` a buffer for the path. They return `null` when there is no home folder. See the `main` of
[SSH](../../apps/ssh/src/main.zig).

**Save each change as it happens.** An app that left the front may never come back, and the battery
may run down.

**Never write into the old file.** A crash in the middle would leave half of it. `kit.paths.replaceFile` writes a new file beside the old one
first, under a random name that nothing else has, and then gives it the real name in one step. So a failure leaves the old file, and no other file in the folder is touched.
A file that only the user can read stays that way, from the first byte of the new one on.
SSH saves its list of known computers this way:

<!-- from ../../apps/ssh/src/pins.zig -->
```zig
pub fn save(io: std.Io, file_path: []const u8, pins: *const Pins) !void {
    var text: [max_file_size]u8 = undefined;
    try kit.paths.replaceFile(io, file_path, pins.format(&text));
}
```

In another language, make the new file so that it fails when the name is taken, with the rights of the old one, and then rename it. The games do this in Rust, in
[replace.rs](../../apps/arcade/src/replace.rs).

**Open only ordinary files,** also for your own settings. A named pipe can be in the place of any file, and opening one waits until another program writes to it. `kit.paths.openFile`,
`kit.paths.readFile` and `kit.paths.readFileAlloc` never wait. They fail with `error.NotAFile` for anything else than an ordinary file, also behind a link.

**The start of a line can be another choice.** A file can be longer than your app reads, and then the last line may be cut: `volume 100` becomes a 10. Read one byte more than you allow, and give the text to
`kit.paths.wholeLines`. It leaves out the line that is cut. When your app has a line of its own in `settings.conf`, `kit.settings.readLines` does both.

**Keep a try away from your own files.** `QUBIX_HOME` replaces the home folder for your app and the others, and `QUBIX_APPS` the folder of installed
apps:

```sh
mkdir -p ~/qubix-try
export QUBIX_HOME=~/qubix-try QUBIX_APPS=~/qubix-try/apps
./qubix run my-app
```

An app that reads `HOME` itself still finds your real files. [Your Real Files](06-qubix-command.md#your-real-files) says what else this doesn't stop.

## Use the Device

| To | What to Use | Example |
| --- | --- | --- |
| Show the Battery, Wi-Fi or Clock | Use `b.status()`. The kit keeps it up to date. | The Demo `device_status` |
| Run a Command, Such as `iw` | Use `kit.Job` for one answer, and `kit.Command` for a command that goes on. Look at them in `tick`, and never wait, or the screen would stand still. | [channels.zig](../../apps/network/src/channels.zig) |
| Record or Play Sound | Use `kit.audio`. | [Recorder](../../apps/recorder/src) |
| Speak to a Chip of a [Cap](../glossary.md#on-the-device) | Use `kit.caps` for its power, and `kit.spi` for its data. | [GPS](../../apps/gps/src/main.zig), [Listener](../../apps/listener/src/cc1101.zig) |
| Change Something That Only the Administrator (Root) May | Use `kit.helper` and `kit.Password`, which asks for the password and never keeps it. | [Asking for the Password](../3-changing-qubix-os/3-system/08-password-prompt.md#asking-for-the-password) |

This is Zig. In C++, Rust and OCaml the kit gives you the status, the paths, SPI, the clipboard and
local time. Commands and sound come from their own libraries. [Helper Reference](11-helper-reference.md) has the
details.

> [!WARNING]
> Before you plug in a cap, read [the hardware page](../3-changing-qubix-os/5-hardware.md#caps): turn the device off first, and never
> power the LoRa cap without its antenna. **Listener hasn't been tried with its cap yet.** The page of each app says what was.

**The emulator uses no hardware,** even on a Linux computer that has some. Ask `kit.hardware.mayUse` before your app opens a
device, changes the system or uses an account of the computer: it says no in the emulator, unless you set `QUBIX_HARDWARE=real`. **It is a question, not a lock:** nothing stops an app
that doesn't ask. A general variable of the system, such as the address of a bus, is no permission either. The microphone of `kit.audio` and SPI in C++, Rust and OCaml ask by themselves. Sound still plays in the emulator, and `QUBIX_AUDIO_OUT=none` makes it silent.

```zig
if (kit.hardware.mayUse(init.environ_map)) try openChip();
```

Let your app read a sample instead, from the file that an
environment variable names, as GPS does with `QUBIX_GPS`. Then you can work without the device, and
your tests can use the same sample. Give the whole path, because the emulator starts in its own
folder:

```sh
MY_APP_SAMPLE=$PWD/apps/my-app/sample.txt ./qubix run my-app
```

[Sample Hardware](06-qubix-command.md#sample-hardware) lists the variables of the built-in apps.

## Test It

`./qubix test my-app` runs your tests. Then it starts the app without a screen and presses a few
keys.

A test presses keys and checks the state. The helper `send` takes a key as the emulator sends it:

<!-- from ../../kit/examples/tools/examples_test.zig -->
```zig
fn send(app: anytype, line: []const u8) !kit.Action {
    const event = try kit.Event.parse(line);
    return app.handleKey(event.key);
}

test "the standalone counter goes back on a fresh Esc, which ends it at the root" {
    var counter: Counter = .{};
    try tap(&counter, "c");
    try expect(counter.parts.count.value == 8);
    try expect(try send(&counter, "key repeat esc") == .none);
    try expect(try send(&counter, "key down esc") == .back);
}
```

## Look Inside

**The log** is what your app writes to its standard error: `std.log.info` in Zig, `std::cerr` in
C++, `eprintln!` in Rust and `prerr_endline` in OCaml. Don't write to the standard output: the kit
uses it.

- **In the emulator,** right-click the device. The
  [side panel](../3-changing-qubix-os/3-system/18-emulator.md#the-side-panel) opens and shows the log under
  **Events**.
- **On the device,** `./qubix log` prints it on your computer. `./qubix screenshot home.png` takes a
  picture, and `./qubix key c c enter` presses keys.
  [Check the Device from Your Computer](06-qubix-command.md#check-the-device-from-your-computer) has more about these.
- `std.log.debug` shows only in a build with `-Doptimize=debug`.

**When the screen looks wrong**, read the log first. The kit says there which part didn't fit. Then
set **Resolution** to **Device** in the side panel, to see the real pixels.

**What the emulator can't tell you:** how fast the app is on the device, how much memory it takes
there, and how its colours look on the real display. The device has 512 MB of memory, of which Linux
and all apps share 352 MB.

**Next:** [Share an App](05-share-an-app.md) · **Back:** [Making Apps](README.md)
