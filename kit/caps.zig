//! What the apps for a cap share: its power, the pins and the overlay it needs, and the lines of
//! `--check`.
//!
//! A cap has no power until a program turns on the 5 V of the expansion header. An app says what
//! its cap needs as a list of `Item`s. A helper of the app (helper.zig) sets them, waits for the
//! chip to start, and puts back the values it found when the app has gone, also after a crash.
//! Two apps can need the same item: the last one to end puts it back. Which value was found is
//! kept in a file beside a lock, so it also survives a helper that was killed.
//!
//! GPIO26 turns on the chips of some caps. When it goes low while the cap still has 5 V, the display
//! can freeze. So GPIO26 keeps its value for as long as the 5 V stay on, such as for another app or
//! because they were on before. Whoever turns the 5 V off puts it back. On the LoRa cap it is the reset
//! of the radio, which the driver of the chip moves. Linux leaves a pin as its last program had it, so
//! the helper remembers it there too, without setting it.
//!
//! The items are set in their order, so the pin comes before the power:
//!
//!     const need: []const kit.caps.Item = &.{ .header_pins, .{ .pin = .{ .number = "26", .state = "op dh" } }, .power };
//!     fn keepPower(keeper: *kit.helper.Keeper) void { kit.caps.hold(keeper, need); }
//!     ... kit.helper.serve(init, &.{.{ .name = kit.caps.step_name, .run = keepPower }})
//!     power.on(init.io, need);
//!     defer power.off();

const builtin = @import("builtin");
const std = @import("std");
const helpers = @import("helper.zig");
const spi = @import("spi.zig");

pub const step_name = "power";
/// The LED class of Linux also has the switches of the board, as lights that are on or off.
const switches_folder = "/sys/class/leds";
const overlays_folder = "/boot/firmware/overlays";
/// For the converters on a cap and the start of its chips.
const settle_ms = 100;
/// The longest an app waits for its helper, such as for an overlay to load.
const longest_wait_ms = 10_000;

pub const Item = union(enum) {
    /// A switch of the board, such as ext_5v_out, by its name in the LED class.
    switched: struct { name: []const u8, on: bool = true, optional: bool = false },
    /// A pin of the header, and its state as the program pinctrl says it, such as "op dh": an
    /// output that drives high. With an empty state the chip's own driver sets the pin, and it is only put back.
    pin: struct { number: []const u8, state: []const u8 },
    /// A device tree overlay, and the device that is there once it is loaded.
    overlay: struct { name: []const u8, device: []const u8 },

    /// The 5 V of the expansion header.
    pub const power: Item = .{ .switched = .{ .name = "ext_5v_out" } };
    /// Pins 1 and 3 of the header, as GPIO26 and GPIO23, not as a port of the USB hub.
    pub const header_pins: Item = .{ .switched = .{ .name = "ext_usb_gpio_fun", .on = false, .optional = true } };
    /// Pin 1 of the header, GPIO26, which is POWER_EN of the caps that have one.
    pub const enable_pin: Item = .{ .pin = .{ .number = "26", .state = "op dh" } };
    /// The same pin where it is the reset of a chip, for the driver of that chip.
    pub const reset_pin: Item = .{ .pin = .{ .number = enable_pin.pin.number, .state = "" } };

    /// Whether the chips of a cap need it for as long as the cap has 5 V.
    fn followsPower(self: Item) bool {
        return switch (self) {
            .switched => |item| std.mem.eql(u8, item.name, header_pins.switched.name),
            .pin => |item| std.mem.eql(u8, item.number, enable_pin.pin.number),
            .overlay => false,
        };
    }

    fn name(self: Item) []const u8 {
        return switch (self) {
            .switched => |item| item.name,
            .pin => |item| item.number,
            .overlay => |item| item.name,
        };
    }
};

/// Keeps the words of a pin's state that pinctrl also takes: "26: ip    -- | lo // GPIO26" is
/// "ip". For some chips pinctrl doesn't name the drive of an output, as in "26: op -- -- | hi". Its
/// level is that drive.
fn pinState(line: []const u8, buffer: []u8) ![]const u8 {
    const colon = std.mem.indexOfScalar(u8, line, ':') orelse return error.UnknownAnswer;
    const bar = std.mem.indexOfScalarPos(u8, line, colon, '|') orelse return error.UnknownAnswer;
    var length: usize = 0;
    var is_output = false;
    var has_drive = false;
    var words = std.mem.tokenizeScalar(u8, line[colon + 1 .. bar], ' ');
    while (words.next()) |word| {
        is_output = is_output or std.mem.eql(u8, word, "op");
        has_drive = has_drive or std.mem.eql(u8, word, "dh") or std.mem.eql(u8, word, "dl");
        const known = for ([_][]const u8{ "ip", "op", "dh", "dl", "pu", "pd", "pn", "a0", "a1", "a2", "a3", "a4", "a5" }) |one| {
            if (std.mem.eql(u8, word, one)) break true;
        } else false;
        if (!known) continue;
        if (length + 1 + word.len > buffer.len) return error.UnknownAnswer;
        if (length > 0) {
            buffer[length] = ' ';
            length += 1;
        }
        @memcpy(buffer[length..][0..word.len], word);
        length += word.len;
    }
    if (is_output and !has_drive) {
        var levels = std.mem.tokenizeScalar(u8, line[bar + 1 ..], ' ');
        const level = levels.next() orelse return error.UnknownAnswer;
        const drive = if (std.mem.eql(u8, level, "hi")) " dh" else if (std.mem.eql(u8, level, "lo")) " dl" else return error.UnknownAnswer;
        if (length + drive.len > buffer.len) return error.UnknownAnswer;
        @memcpy(buffer[length..][0..drive.len], drive);
        length += drive.len;
    }
    return if (length > 0) buffer[0..length] else error.UnknownAnswer;
}

/// The board's switches, pins and overlays. The tests put a folder and programs of their own.
const Board = struct {
    io: std.Io,
    switches: []const u8 = switches_folder,
    pinctrl: []const u8 = "/usr/bin/pinctrl",
    dtoverlay: []const u8 = "/usr/bin/dtoverlay",

    /// Runs a program to its end and gives what it says.
    fn run(self: Board, argv: []const []const u8, buffer: *[4096]u8) ![]const u8 {
        var allocator: std.heap.FixedBufferAllocator = .init(buffer);
        const result = try std.process.run(allocator.allocator(), self.io, .{
            .argv = argv,
            .stdout_limit = .limited(1024),
            .stderr_limit = .limited(1024),
            .timeout = .{ .duration = .{ .raw = .fromSeconds(5), .clock = .awake } },
        });
        if (!result.term.success()) {
            std.log.info("{s} {s}: {s}", .{ argv[0], argv[argv.len - 1], std.mem.trim(u8, result.stderr, " \n") });
            return error.ProgramFailed;
        }
        return result.stdout;
    }

    fn exists(self: Board, path: []const u8) bool {
        std.Io.Dir.cwd().access(self.io, path, .{}) catch return false;
        return true;
    }

    fn switchPath(self: Board, name: []const u8, buffer: *[512]u8) ![]const u8 {
        return std.fmt.bufPrint(buffer, "{s}/{s}/brightness", .{ self.switches, name });
    }

    fn state(self: Board, item: Item, buffer: *[64]u8) ![]const u8 {
        var path: [512]u8 = undefined;
        switch (item) {
            .switched => |one| {
                const text = try std.Io.Dir.cwd().readFile(self.io, try self.switchPath(one.name, &path), buffer);
                return std.mem.trim(u8, text, " \n");
            },
            .pin => |one| {
                var output: [4096]u8 = undefined;
                return pinState(try self.run(&.{ self.pinctrl, "get", one.number }, &output), buffer);
            },
            .overlay => |one| return if (self.exists(one.device)) "loaded" else "none",
        }
    }

    fn set(self: Board, item: Item, value: []const u8) !void {
        var path: [512]u8 = undefined;
        var output: [4096]u8 = undefined;
        switch (item) {
            .switched => |one| {
                const file = try std.Io.Dir.cwd().openFile(self.io, try self.switchPath(one.name, &path), .{ .mode = .write_only });
                defer file.close(self.io);
                try file.writeStreamingAll(self.io, value);
            },
            .pin => |one| {
                var argv: [8][]const u8 = undefined;
                argv[0..3].* = .{ self.pinctrl, "set", one.number };
                var count: usize = 3;
                var words = std.mem.tokenizeScalar(u8, value, ' ');
                while (words.next()) |word| : (count += 1) {
                    if (count == argv.len) return error.UnknownAnswer;
                    argv[count] = word;
                }
                _ = try self.run(argv[0..count], &output);
            },
            .overlay => |one| {
                const is_loaded = self.exists(one.device);
                if (std.mem.eql(u8, value, "none")) {
                    if (is_loaded) _ = try self.run(&.{ self.dtoverlay, "-r", one.name }, &output);
                    return;
                }
                if (is_loaded) return;
                _ = try self.run(&.{ self.dtoverlay, "-d", overlays_folder, one.name }, &output);
                for (0..40) |_| {
                    if (self.exists(one.device)) return;
                    self.io.sleep(.fromMilliseconds(50), .awake) catch {};
                }
                return error.NoDevice;
            },
        }
    }

    /// The value that an app needs, or null when the driver of its chip sets it.
    fn wanted(item: Item) ?[]const u8 {
        return switch (item) {
            .switched => |one| if (one.on) "1" else "0",
            .pin => |one| if (one.state.len == 0) null else one.state,
            .overlay => "loaded",
        };
    }

    /// Whether this user can't change an item, so that its step has to run as root.
    fn needsRoot(self: Board, need: []const Item) bool {
        for (need) |item| switch (item) {
            .switched => |one| {
                var path: [512]u8 = undefined;
                const brightness = self.switchPath(one.name, &path) catch continue;
                if (self.exists(brightness)) std.Io.Dir.cwd().access(self.io, brightness, .{ .write = true }) catch return true;
            },
            .pin => {},
            .overlay => |one| if (!self.exists(one.device)) return true,
        };
        return false;
    }
};

const max_items = 6;

/// The items that a step holds, shared with the other apps through locked files.
const Hold = struct {
    board: Board,
    folder: std.Io.Dir,
    /// Who the files are for, when this runs as root.
    user: ?std.posix.uid_t = null,
    items: [max_items]Item = undefined,
    records: [max_items]std.Io.File = undefined,
    count: usize = 0,

    /// A file in the folder that every app of the user can lock. The user can put anything in
    /// that folder, so a step that runs as root must not follow a link there.
    fn open(self: *Hold, name: []const u8) !std.Io.File {
        const io = self.board.io;
        const handle = try std.posix.openat(self.folder.handle, name, .{ .ACCMODE = .RDWR, .CREAT = true, .NOFOLLOW = true, .CLOEXEC = true }, 0o644);
        const file: std.Io.File = .{ .handle = handle, .flags = .{ .nonblocking = false } };
        if (builtin.os.tag == .linux) if (self.user) |uid| file.setOwner(io, uid, null) catch {};
        return file;
    }

    /// One change at a time over all apps.
    fn enter(self: *Hold) !std.Io.File {
        const gate = try self.open("caps.lock");
        errdefer gate.close(self.board.io);
        try gate.lock(self.board.io, .exclusive);
        return gate;
    }

    /// Sets an item, and remembers the value it had when no other app holds it.
    fn take(self: *Hold, item: Item) !void {
        const io = self.board.io;
        var found_buffer: [64]u8 = undefined;
        // First, so that something the board doesn't have is known before anything changes.
        const found = try self.board.state(item, &found_buffer);
        var name: [80]u8 = undefined;
        const record = try self.open(try std.fmt.bufPrint(&name, "cap-{s}", .{item.name()}));
        errdefer record.close(io);
        if (try record.tryLock(io, .exclusive)) {
            var old: [64]u8 = undefined;
            // A helper that was killed left the value it had found, which still is the one.
            if (try record.readPositionalAll(io, &old, 0) == 0) try record.writePositionalAll(io, found, 0);
            self.items[self.count] = item;
            self.records[self.count] = record;
            self.count += 1;
            errdefer {
                self.count -= 1;
                self.putBack(item, record);
            }
            if (Board.wanted(item)) |value| try self.board.set(item, value);
            try record.downgradeLock(io);
            return;
        }
        try record.lock(io, .shared);
        self.items[self.count] = item;
        self.records[self.count] = record;
        self.count += 1;
        if (Board.wanted(item)) |value| try self.board.set(item, value);
    }

    fn putBack(self: *Hold, item: Item, record: std.Io.File) void {
        const io = self.board.io;
        var buffer: [64]u8 = undefined;
        const length = record.readPositionalAll(io, &buffer, 0) catch 0;
        if (length == 0) return;
        self.board.set(item, buffer[0..length]) catch |err| {
            std.log.info("cap: {s} stays as it is: {t}", .{ item.name(), err });
            return;
        };
        record.setLength(io, 0) catch {};
    }

    /// Whether the cap has its 5 V. A board that can't say so counts as one with power.
    fn hasPower(self: *const Hold) bool {
        var buffer: [64]u8 = undefined;
        const value = self.board.state(.power, &buffer) catch |err| return err != error.FileNotFound;
        return !std.mem.eql(u8, value, "0");
    }

    /// Puts back what had to stay while the cap had 5 V, also when another app had changed it.
    fn putBackFollowers(self: *Hold) void {
        const io = self.board.io;
        if (self.hasPower()) return;
        // The pin first, since the switch takes it off the header.
        for ([_]Item{ .enable_pin, .header_pins }) |item| {
            var name: [80]u8 = undefined;
            const record = self.open(std.fmt.bufPrint(&name, "cap-{s}", .{item.name()}) catch unreachable) catch continue;
            defer record.close(io);
            if (record.tryLock(io, .exclusive) catch false) self.putBack(item, record);
        }
    }

    /// Puts back what no other app needs, the last change first.
    fn release(self: *Hold) void {
        const io = self.board.io;
        const gate = self.enter() catch null;
        defer if (gate) |file| file.close(io);
        while (self.count > 0) {
            self.count -= 1;
            const record = self.records[self.count];
            defer record.close(io);
            record.unlock(io);
            const item = self.items[self.count];
            if (item.followsPower() and self.hasPower()) continue;
            if (record.tryLock(io, .exclusive) catch false) self.putBack(item, record);
        }
        self.putBackFollowers();
    }

    /// Sets every item. After an error nothing is held. `failed` is the item that couldn't be.
    fn takeAll(self: *Hold, need: []const Item, failed: *Item) !void {
        errdefer self.release();
        const gate = try self.enter();
        defer gate.close(self.board.io);
        for (need) |item| self.take(item) catch |err| {
            failed.* = item;
            if (item == .switched and item.switched.optional and err == error.FileNotFound) continue;
            return err;
        };
    }
};

/// What an item that can't be set means, short enough for a line of the screen.
fn explain(item: Item, err: anyerror, buffer: []u8) []const u8 {
    const words = switch (item) {
        .switched => if (err == error.AccessDenied or err == error.PermissionDenied) "There is no permission for {s}." else "This system has no switch {s}.",
        .pin => "GPIO{s} can't be set.",
        .overlay => "The overlay {s} didn't load.",
    };
    var length: usize = 0;
    const at = std.mem.indexOf(u8, words, "{s}").?;
    for ([_][]const u8{ words[0..at], item.name(), words[at + 3 ..] }) |part| {
        const size = @min(part.len, buffer.len - length);
        @memcpy(buffer[length..][0..size], part[0..size]);
        length += size;
    }
    return buffer[0..length];
}

/// The user that the app belongs to, also when this runs through sudo.
fn userOf(environment: *const std.process.Environ.Map) std.posix.uid_t {
    if (builtin.os.tag != .linux) return 0;
    if (environment.get("SUDO_UID")) |text| if (std.fmt.parseInt(std.posix.uid_t, text, 10)) |uid| return uid else |_| {};
    return std.os.linux.getuid();
}

/// The folder of the records: in memory, gone after a restart as the values are. Without a login
/// session there is none under /run/user. A link in its place isn't followed.
fn openFolder(io: std.Io, places: []const []const u8, owner: ?std.posix.uid_t) !std.Io.Dir {
    const cwd = std.Io.Dir.cwd();
    for (places) |path| {
        cwd.createDir(io, path, .default_dir) catch |err| if (err != error.PathAlreadyExists) continue;
        if (owner) |uid| helpers.giveTo(path, uid) catch {};
        return cwd.openDir(io, path, .{ .follow_symlinks = false }) catch continue;
    }
    return error.NoFolder;
}

/// The step of the helper: holds what the cap needs while the app runs.
pub fn hold(keeper: *helpers.Keeper, need: []const Item) void {
    if (builtin.os.tag != .linux) return keeper.failed("This system can't do that.", .{});
    const io = keeper.io;
    const uid = userOf(keeper.environment);
    const owner = if (std.os.linux.geteuid() == 0) uid else null;
    var buffers: [2][64]u8 = undefined;
    const folder = openFolder(io, &.{
        std.fmt.bufPrint(&buffers[0], "/run/user/{d}/qubix", .{uid}) catch unreachable,
        std.fmt.bufPrint(&buffers[1], "/dev/shm/qubix-{d}", .{uid}) catch unreachable,
    }, owner) catch return keeper.failed("There is no folder for the power's state.", .{});
    var held: Hold = .{ .board = .{ .io = io }, .folder = folder, .user = owner };
    var failed: Item = .power;
    held.takeAll(need, &failed) catch |err| {
        std.log.info("cap: {s}: {t}", .{ failed.name(), err });
        var buffer: [100]u8 = undefined;
        return keeper.failed("{s}", .{explain(failed, err, &buffer)});
    };
    defer held.release();
    if (!keeper.wait(settle_ms)) return;
    keeper.ready("", .{});
    keeper.hold();
}

/// The app's side.
pub const Power = struct {
    helper: helpers.Helper = .{},
    /// Another name for an app that fits two caps: it has a step for each.
    step: []const u8 = step_name,

    /// Starts to set what the cap needs. `given` says that the user has just given the
    /// password. Where there is no cap it does nothing: opening the chip then says so.
    pub fn start(self: *Power, io: std.Io, need: []const Item, given: bool) void {
        if (builtin.os.tag != .linux) return;
        self.helper.start(io, self.step, .{ .root = (Board{ .io = io }).needsRoot(need), .given = given });
    }

    /// Whether the cap is still being set, looked at without waiting.
    pub fn isStarting(self: *Power) bool {
        return self.helper.poll() == .working;
    }

    /// Whether sudo asks for the user's password before it sets the cap.
    pub fn needsPassword(self: *const Power) bool {
        return self.helper.state == .refused;
    }

    /// Sets what the cap needs and waits until its chips have started. It never asks for a
    /// password.
    pub fn on(self: *Power, io: std.Io, need: []const Item) void {
        self.start(io, need, false);
        var waited: u32 = 0;
        while (self.isStarting() and waited < longest_wait_ms) : (waited += 10) {
            io.sleep(.fromMilliseconds(10), .awake) catch return;
        }
    }

    /// Why the cap has no power, for the screen, or null.
    pub fn problem(self: *const Power) ?[]const u8 {
        return switch (self.helper.state) {
            .failed, .refused => self.helper.text(),
            .working => "The cap's power takes too long.",
            else => null,
        };
    }

    pub fn off(self: *Power) void {
        self.helper.end();
    }

    /// Turns the cap off and waits until everything is as it was, so that the step for another cap can start.
    pub fn offAndWait(self: *Power, io: std.Io) void {
        self.off();
        var waited: u32 = 0;
        while (self.helper.isRunning() and waited < longest_wait_ms) : (waited += 10) {
            _ = self.helper.poll();
            io.sleep(.fromMilliseconds(10), .awake) catch return;
        }
    }
};

/// Why a device file can't be opened, and what to do. `missing` says what to do without it.
pub fn deviceProblem(io: std.Io, path: []const u8, missing: []const u8, buffer: []u8) []const u8 {
    const cwd = std.Io.Dir.cwd();
    const text = if (cwd.access(io, path, .{})) blk: {
        cwd.access(io, path, .{ .read = true, .write = true }) catch
            break :blk std.fmt.bufPrint(buffer, "There is no permission for {s}. See its group with ls -l and add yours with sudo usermod.", .{path});
        var terminated: [256]u8 = undefined;
        if (spi.isInUse(std.fmt.bufPrintSentinel(&terminated, "{s}", .{path}, 0) catch "")) return in_use;
        break :blk std.fmt.bufPrint(buffer, "{s} is there but doesn't open.", .{path});
    } else |_| std.fmt.bufPrint(buffer, "{s} is missing. {s}", .{ path, missing });
    return text catch "The device file doesn't open.";
}

/// Another app has the chip of the cap. Two of them would change each other's settings.
pub const in_use = "Another app uses the cap. Quit it in the App Switcher, then open this one again.";

/// What to do without the SPI device of the header.
pub const spi_missing = "Put dtparam=spi=on in /boot/firmware/config.txt and restart.";

/// What there is to say about the power of a cap, or null when nobody has asked for it yet.
fn describePower(power: *const Power, can_switch: bool) ?[]const u8 {
    if (!can_switch) return "not on this system";
    if (power.helper.state == .idle) return null;
    return power.problem() orelse "on";
}

/// The lines of `--check`: a name and what was found.
pub const Check = struct {
    io: std.Io,
    out: std.Io.File,

    pub fn isAsked(process: std.process.Init) !bool {
        const arguments = try process.minimal.args.toSlice(process.arena.allocator());
        return arguments.len == 2 and std.mem.eql(u8, arguments[1], "--check");
    }

    pub fn init(io: std.Io) Check {
        return .{ .io = io, .out = .stdout() };
    }

    pub fn line(self: Check, name: []const u8, comptime format: []const u8, arguments: anytype) void {
        var buffer: [300]u8 = undefined;
        const text = std.fmt.bufPrint(&buffer, "{s: <12}" ++ format ++ "\n", .{name} ++ arguments) catch return;
        self.out.writeStreamingAll(self.io, text) catch {};
    }

    /// Whether a device file is there and this user may use it.
    pub fn node(self: Check, name: []const u8, path: []const u8) void {
        const cwd = std.Io.Dir.cwd();
        cwd.access(self.io, path, .{}) catch return self.line(name, "{s} is missing", .{path});
        cwd.access(self.io, path, .{ .read = true, .write = true }) catch return self.line(name, "{s}: no permission", .{path});
        self.line(name, "{s} is there, may be used", .{path});
    }

    /// Whether the cap got its power. Without a word when nobody asked for it, such as because another app has the cap: the
    /// next line says why.
    pub fn powered(self: Check, power: *const Power) void {
        if (describePower(power, builtin.os.tag == .linux)) |words| self.line("power", "{s}", .{words});
    }
};

/// A board of files and scripts. The script pinctrl keeps a pin's state in a file, and
/// dtoverlay makes and removes the device.
const FakeBoard = struct {
    directory: std.testing.TmpDir,
    paths: [3][1024]u8 = undefined,
    device: [1024]u8 = undefined,

    fn init(self: *FakeBoard) !Board {
        const io = std.testing.io;
        self.directory = std.testing.tmpDir(.{});
        const dir = self.directory.dir;
        for ([_][]const u8{ "leds/ext_5v_out", "leds/ext_usb_gpio_fun" }) |name| try dir.createDirPath(io, name);
        try dir.writeFile(io, .{ .sub_path = "leds/ext_5v_out/brightness", .data = "0\n" });
        try dir.writeFile(io, .{ .sub_path = "leds/ext_usb_gpio_fun/brightness", .data = "1\n" });
        try dir.writeFile(io, .{ .sub_path = "pin", .data = "ip -- | lo // GPIO26 = input" });
        const executable: std.Io.Dir.CreateFileOptions = .{ .permissions = .fromMode(0o755) };
        try dir.writeFile(io, .{ .sub_path = "pinctrl", .flags = executable, .data =
            \\#!/bin/sh
            \\cd "$(dirname "$0")"
            \\if [ "$1" = get ]; then echo "$2: $(cat pin)"; exit; fi
            \\shift 2; echo "$* | hi // set" > pin
            \\
        });
        try dir.writeFile(io, .{ .sub_path = "dtoverlay", .flags = executable, .data =
            \\#!/bin/sh
            \\cd "$(dirname "$0")"
            \\[ -e refuse ] && { echo no >&2; exit 1; }
            \\if [ "$1" = -r ]; then rm device; else touch device; fi
            \\
        });
        var here: [900]u8 = undefined;
        const path = here[0..try dir.realPathFile(io, ".", &here)];
        _ = try std.fmt.bufPrintSentinel(&self.device, "{s}/device", .{path}, 0);
        return .{
            .io = io,
            .switches = try std.fmt.bufPrint(&self.paths[0], "{s}/leds", .{path}),
            .pinctrl = try std.fmt.bufPrint(&self.paths[1], "{s}/pinctrl", .{path}),
            .dtoverlay = try std.fmt.bufPrint(&self.paths[2], "{s}/dtoverlay", .{path}),
        };
    }

    fn need(self: *FakeBoard) [4]Item {
        return .{
            .header_pins,
            .{ .pin = .{ .number = "26", .state = "op dh" } },
            .power,
            .{ .overlay = .{ .name = "nfc", .device = std.mem.sliceTo(&self.device, 0) } },
        };
    }

    fn expect(self: *FakeBoard, name: []const u8, start: []const u8) !void {
        var buffer: [64]u8 = undefined;
        const text = try self.directory.dir.readFile(std.testing.io, name, &buffer);
        try std.testing.expectStringStartsWith(text, start);
    }

    /// What the driver of the LoRa cap does with the reset pin, as pinctrl says it after that.
    fn driveReset(self: *FakeBoard) !void {
        try self.directory.dir.writeFile(std.testing.io, .{ .sub_path = "pin", .data = "op -- -- | hi // GPIO26 = output" });
    }

    /// As the board was before.
    fn expectUntouched(self: *FakeBoard) !void {
        try self.expect("leds/ext_5v_out/brightness", "0");
        try self.expect("leds/ext_usb_gpio_fun/brightness", "1");
        try self.expect("pin", "ip");
        try std.testing.expectError(error.FileNotFound, self.directory.dir.access(std.testing.io, "device", .{}));
    }

    fn expectOn(self: *FakeBoard) !void {
        try self.expect("leds/ext_5v_out/brightness", "1");
        try self.expect("leds/ext_usb_gpio_fun/brightness", "0");
        try self.expect("pin", "op dh");
        try self.directory.dir.access(std.testing.io, "device", .{});
    }
};

test "a pin's state is read without what can't be set" {
    var buffer: [64]u8 = undefined;
    try std.testing.expectEqualStrings("ip", try pinState("26: ip    -- | lo // GPIO26 = input", &buffer));
    try std.testing.expectEqualStrings("a5 pn", try pinState("14: a5    pn | hi // GPIO14 = TXD1", &buffer));
    try std.testing.expectEqualStrings("op dh pd", try pinState("26: op dh pd | hi // GPIO26 = output", &buffer));
    // The drive of an output is its level, where pinctrl doesn't name it.
    try std.testing.expectEqualStrings("op dh", try pinState("26: op -- -- | hi // GPIO26 = output", &buffer));
    try std.testing.expectEqualStrings("op dl", try pinState("26: op -- -- | lo // GPIO26 = output", &buffer));
    try std.testing.expectError(error.UnknownAnswer, pinState("26: op -- -- | -- // GPIO26 = output", &buffer));
    try std.testing.expectError(error.UnknownAnswer, pinState("no such pin", &buffer));
}

test "a cap gets what it needs, and the last app to end puts it back" {
    if (!helpers.supported) return error.SkipZigTest;
    var fake: FakeBoard = undefined;
    const board = try fake.init();
    defer fake.directory.cleanup();
    const need = fake.need();
    var failed: Item = undefined;
    var first: Hold = .{ .board = board, .folder = fake.directory.dir };
    var second: Hold = .{ .board = board, .folder = fake.directory.dir };
    try first.takeAll(&need, &failed);
    try fake.expectOn();
    try second.takeAll(need[0..3], &failed);
    first.release();
    try fake.expect("leds/ext_5v_out/brightness", "1");
    try fake.expect("pin", "op dh");
    second.release();
    try fake.expectUntouched();
    // And again, from the start.
    try first.takeAll(&need, &failed);
    try fake.expectOn();
    first.release();
    try fake.expectUntouched();
}

test "the pin of a cap stays high for as long as the cap has 5 V" {
    if (!helpers.supported) return error.SkipZigTest;
    var fake: FakeBoard = undefined;
    const board = try fake.init();
    defer fake.directory.cleanup();
    const need = fake.need();
    var failed: Item = undefined;
    // Another app needs only the 5 V, such as GPS. It ends last, and puts back the pin too.
    var radio: Hold = .{ .board = board, .folder = fake.directory.dir };
    var gps: Hold = .{ .board = board, .folder = fake.directory.dir };
    try radio.takeAll(&need, &failed);
    try gps.takeAll(&.{.power}, &failed);
    radio.release();
    try fake.expect("leds/ext_5v_out/brightness", "1");
    try fake.expect("leds/ext_usb_gpio_fun/brightness", "0");
    try fake.expect("pin", "op dh");
    gps.release();
    try fake.expectUntouched();
    // The 5 V were on before, such as from Quick Controls, and stay on.
    try fake.directory.dir.writeFile(board.io, .{ .sub_path = "leds/ext_5v_out/brightness", .data = "255\n" });
    for (0..2) |_| {
        try radio.takeAll(&need, &failed);
        radio.release();
        try fake.expect("leds/ext_5v_out/brightness", "255");
        try fake.expect("pin", "op dh");
    }
    // They were turned off meanwhile. The next app finds that, and leaves everything as it was at first.
    try fake.directory.dir.writeFile(board.io, .{ .sub_path = "leds/ext_5v_out/brightness", .data = "0\n" });
    try gps.takeAll(&.{.power}, &failed);
    gps.release();
    try fake.expectUntouched();
}

test "the reset pin of the LoRa cap gets its direction back once the cap has no power" {
    if (!helpers.supported) return error.SkipZigTest;
    var fake: FakeBoard = undefined;
    const board = try fake.init();
    defer fake.directory.cleanup();
    const io = board.io;
    const lora = [_]Item{ .header_pins, .reset_pin, .power };
    var failed: Item = undefined;
    for ([_][2][]const u8{ .{ "ip -- | lo // GPIO26 = input", "ip" }, .{ "op -- -- | lo // GPIO26 = output", "op dl" }, .{ "op -- -- | hi // GPIO26 = output", "op dh" } }) |case| {
        errdefer std.debug.print("before: {s}\n", .{case[0]});
        for ([_]enum { alone, before_gps, after_gps, unopened, killed }{ .alone, .before_gps, .after_gps, .unopened, .killed }) |way| {
            errdefer std.debug.print("way: {t}\n", .{way});
            try fake.directory.dir.writeFile(io, .{ .sub_path = "pin", .data = case[0] });
            var radio: Hold = .{ .board = board, .folder = fake.directory.dir };
            var gps: Hold = .{ .board = board, .folder = fake.directory.dir };
            if (way == .after_gps) try gps.takeAll(&.{.power}, &failed);
            try radio.takeAll(&lora, &failed);
            // The helper leaves the pin to the driver, which may not come as far as that.
            try fake.expect("pin", case[0]);
            if (way == .before_gps) try gps.takeAll(&.{.power}, &failed);
            if (way != .unopened) try fake.driveReset();
            if (way == .killed) {
                for (radio.records[0..radio.count]) |record| record.close(io);
                radio.count = 0;
                try radio.takeAll(&lora, &failed);
            }
            radio.release();
            if (way == .before_gps or way == .after_gps) {
                // It stays while the cap has power, and the last app puts it back.
                try fake.expect("leds/ext_5v_out/brightness", "1");
                try fake.expect("pin", "op -- -- | hi");
                gps.release();
            }
            try fake.expect("leds/ext_5v_out/brightness", "0");
            try fake.expect("leds/ext_usb_gpio_fun/brightness", "1");
            try fake.expect("pin", case[1]);
        }
    }
    // The 5 V were on before and stay on. Then nothing moves the pin.
    try fake.directory.dir.writeFile(io, .{ .sub_path = "leds/ext_5v_out/brightness", .data = "255\n" });
    var radio: Hold = .{ .board = board, .folder = fake.directory.dir };
    try radio.takeAll(&lora, &failed);
    try fake.driveReset();
    radio.release();
    try fake.expect("pin", "op -- -- | hi");
}

test "the look for a CC1101 before the LoRa chip leaves no trace in the reset pin" {
    if (!helpers.supported) return error.SkipZigTest;
    var fake: FakeBoard = undefined;
    const board = try fake.init();
    defer fake.directory.cleanup();
    var failed: Item = undefined;
    for ([_][]const Item{ &.{ .header_pins, .enable_pin, .power }, &.{ .header_pins, .reset_pin, .power } }) |need| {
        var held: Hold = .{ .board = board, .folder = fake.directory.dir };
        try held.takeAll(need, &failed);
        try fake.driveReset();
        held.release();
        try fake.expectUntouched();
    }
}

test "the check says nothing about a power that nobody asked for" {
    var power: Power = .{};
    try std.testing.expectEqual(null, describePower(&power, true));
    try std.testing.expectEqualStrings("not on this system", describePower(&power, false).?);
    power.helper.state = .ready;
    try std.testing.expectEqualStrings("on", describePower(&power, true).?);
    power.helper.state = .working;
    try std.testing.expectEqualStrings("The cap's power takes too long.", describePower(&power, true).?);
}

test "the value found is kept when a helper was killed" {
    if (!helpers.supported) return error.SkipZigTest;
    var fake: FakeBoard = undefined;
    const board = try fake.init();
    defer fake.directory.cleanup();
    const need = fake.need();
    var failed: Item = undefined;
    var killed: Hold = .{ .board = board, .folder = fake.directory.dir };
    try killed.takeAll(&need, &failed);
    for (killed.records[0..killed.count]) |record| record.close(board.io);
    var next: Hold = .{ .board = board, .folder = fake.directory.dir };
    try next.takeAll(&need, &failed);
    next.release();
    try fake.expectUntouched();
}

test "the records go to the first folder that can be there" {
    if (!helpers.supported) return error.SkipZigTest;
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var here: [900]u8 = undefined;
    const path = here[0..try directory.dir.realPathFile(io, ".", &here)];
    var buffers: [3][1000]u8 = undefined;
    var places: [3][]const u8 = undefined;
    // No session, a link that someone put there, and one that works.
    for (&places, &buffers, [_][]const u8{ "no/session", "link", "shm" }) |*place, *buffer, name| place.* = try std.fmt.bufPrint(buffer, "{s}/{s}", .{ path, name });
    try directory.dir.symLink(io, ".", "link", .{});
    for (0..2) |_| {
        const folder = try openFolder(io, &places, null);
        defer folder.close(io);
        try folder.writeFile(io, .{ .sub_path = "found", .data = "" });
    }
    try directory.dir.access(io, "shm/found", .{});
    try std.testing.expectError(error.FileNotFound, directory.dir.access(io, "no", .{}));
    try std.testing.expectError(error.NoFolder, openFolder(io, places[0..2], null));
}

test "a link in the user's folder isn't followed" {
    if (!helpers.supported) return error.SkipZigTest;
    const io = std.testing.io;
    var fake: FakeBoard = undefined;
    const board = try fake.init();
    defer fake.directory.cleanup();
    try fake.directory.dir.symLink(io, "elsewhere", "caps.lock", .{});
    var held: Hold = .{ .board = board, .folder = fake.directory.dir };
    try std.testing.expectError(error.SymLinkLoop, held.open("caps.lock"));
    try std.testing.expectError(error.FileNotFound, fake.directory.dir.access(io, "elsewhere", .{}));
}

test "an item that can't be set is named, and the others are put back" {
    if (!helpers.supported) return error.SkipZigTest;
    var fake: FakeBoard = undefined;
    const board = try fake.init();
    defer fake.directory.cleanup();
    const need = fake.need();
    var failed: Item = undefined;
    var held: Hold = .{ .board = board, .folder = fake.directory.dir };
    try fake.directory.dir.writeFile(board.io, .{ .sub_path = "refuse", .data = "" });
    try std.testing.expectError(error.ProgramFailed, held.takeAll(&need, &failed));
    var buffer: [100]u8 = undefined;
    try std.testing.expectEqualStrings("The overlay nfc didn't load.", explain(failed, error.ProgramFailed, &buffer));
    try fake.expectUntouched();
    // A system without the 5 V switch, and one without the optional one.
    try std.testing.expectError(error.FileNotFound, held.takeAll(&.{.{ .switched = .{ .name = "gone" } }}, &failed));
    try std.testing.expectEqualStrings("This system has no switch gone.", explain(failed, error.FileNotFound, &buffer));
    try held.takeAll(&.{ .{ .switched = .{ .name = "gone", .optional = true } }, .power }, &failed);
    try fake.expect("leds/ext_5v_out/brightness", "1");
    held.release();
    try fake.expect("leds/ext_5v_out/brightness", "0");
}

test "only what this user can't change needs root" {
    if (!helpers.supported) return error.SkipZigTest;
    var fake: FakeBoard = undefined;
    const board = try fake.init();
    defer fake.directory.cleanup();
    const need = fake.need();
    try std.testing.expect(!board.needsRoot(need[0..3]));
    try std.testing.expect(board.needsRoot(&need));
    try fake.directory.dir.writeFile(board.io, .{ .sub_path = "device", .data = "" });
    try std.testing.expect(!board.needsRoot(&need));
}
