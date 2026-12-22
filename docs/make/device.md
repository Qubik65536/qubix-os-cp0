# Files, hardware and tests

## Data and the device

### Save settings and files

Ask the kit where a file goes. Then the app works on the device, in the emulator and in a test:

| What | Zig | C++, Rust, OCaml |
| --- | --- | --- |
| what the user chose, in `~/.config/qubix` | `kit.paths.config` | `config_path` |
| what no program can make again, in `~/.local/share/qubix` | `kit.paths.data` | not there yet |
| what the app can rebuild, in `~/.local/state/qubix` | `kit.paths.state` | `state_path` |
| the user's own files, such as `~/recordings` | `kit.paths.home` | `QUBIX_HOME`, or else `HOME` |

**`QUBIX_HOME`** replaces the home folder. In a test copy it is
`~/qubix-dev/home`. On your computer it keeps a try away from your own files:

```sh
mkdir -p /tmp/qubix-home
QUBIX_HOME=/tmp/qubix-home ./qubix run my-app
```

In Zig these functions need the environment, which `main` gets as `init.environ_map`, and a buffer for the path. They
return `null` when there is no home folder. See the `main` of [SSH](../../apps/ssh/src/main.zig).

Write a new file first and then give it the real name, so that a failure never leaves half a file.
SSH saves its pinned computers this way:

<!-- from ../../apps/ssh/src/pins.zig -->
```zig
pub fn save(io: std.Io, file_path: []const u8, pins: *const Pins) !void {
    const cwd = std.Io.Dir.cwd();
    try kit.paths.makeParent(io, file_path);
    var temporary_buffer: [1024]u8 = undefined;
    const temporary = try std.fmt.bufPrint(&temporary_buffer, "{s}.new", .{file_path});
    var text: [max_file_size]u8 = undefined;
    cwd.writeFile(io, .{ .sub_path = temporary, .data = pins.format(&text) }) catch |err| {
        cwd.deleteFile(io, temporary) catch {};
        return err;
    };
    try cwd.rename(temporary, cwd, file_path, io);
}
```

An app in Rust that does the same is the Christmas tree, in
[settings.rs](../../apps/christmas-tree/src/settings.rs).

### Use the device

| To | Use | Example |
| --- | --- | --- |
| show the battery, Wi-Fi or clock | `b.status()`. The kit keeps it up to date | the demo `device_status` |
| run a command, such as `iw` | `kit.Job` for one answer, `kit.Command` for one that goes on. Look at them in `tick`, and never wait: the screen would stand still | [channels.zig](../../apps/network/src/channels.zig) |
| record or play sound | `kit.audio` | [Recorder](../../apps/recorder/src) |
| speak to a chip of a cap | `kit.caps` for its power, `kit.spi` for its data | [GPS](../../apps/gps/src/main.zig), [Listener](../../apps/listener/src/cc1101.zig) |
| change something that only root may | `kit.helper` and `kit.Password`, which asks for the password and never keeps it | [Asking for the password](../develop/system/password.md#asking-for-the-password) |

These are for Zig. C++, Rust and OCaml have the status, the paths, SPI, the clipboard and local time
from the kit, and run commands with their own libraries.
[Helpers for apps](helpers.md) has the details. **GPS,
Listener and the other apps for caps haven't been tried with their hardware yet.** Before you plug
in a cap, read [The device](../develop/hardware.md#caps): turn the device off first, and never power the LoRa cap
without its antenna.

**The emulator has no hardware.** Let your app read a sample instead, chosen by an environment
variable, as GPS does with `QUBIX_GPS`. Then you can work without the device, and your tests can use
the same sample. Set it in front of the command, with the whole path, as the emulator starts in its own folder:
`MY_APP_SAMPLE=$PWD/apps/my-app/sample.txt ./qubix run my-app`. [Sample hardware](commands.md#environment-variables) lists those of the built-in apps.

## Test and look inside

**Tests** press keys and check the state. The helper `send` takes a line as the emulator sends it:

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

`./qubix test my-app` runs them, and then starts the app without a screen and presses a few keys.

**The log.** What your app writes to its standard error is its log: `std.log.info` in Zig,
`std::cerr`, `eprintln!` or `prerr_endline`. Don't write to the standard output: the kit uses it.
The emulator shows the log in its [side panel](../develop/system/emulator.md#the-side-panel), under **events**.
Right-click the device there to open the panel. `std.log.debug` shows only in a build with `-Doptimize=debug`. For the device:

```sh
./qubix log                    # what Qubix and its apps wrote
./qubix screenshot home.png    # a picture of the screen
./qubix key c c enter          # presses keys, as if you did
```

**When the screen looks wrong**, read the log first. In the side panel, set **resolution** to
**device** to see the real pixels.

**What the emulator can't tell you:** how fast the app is on the device, how much memory it takes
there, and how its colours look on the real display. The device has 512 MB of memory, of which Linux and all
apps share 352 MB.
