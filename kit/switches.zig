//! The switches of the device: Wi-Fi, Bluetooth, and the 5 V of the port for caps and of the Grove port.
//! DeviceControls carries out the settings with them.
//!
//! What is on is read from /sys at once. Programs switch the radios, and Linux keeps what they did over a
//! restart: nmcli for Wi-Fi, rfkill for Bluetooth. They take a moment, so `set` starts them and
//! `poll` collects them later. The 5 V are files that the user may write. They are off after a restart.

const builtin = @import("builtin");
const std = @import("std");
const Job = @import("command.zig").Job;

const Dir = std.Io.Dir;

/// NetworkManager and BlueZ answer within a second or so.
const command_ms = 8000;

pub const Radio = enum {
    wifi,
    bluetooth,

    /// Its name in /sys/class/rfkill.
    fn kind(self: Radio) []const u8 {
        return switch (self) {
            .wifi => "wlan",
            .bluetooth => "bluetooth",
        };
    }

    fn failure(self: Radio) []const u8 {
        return switch (self) {
            .wifi => "Wi-Fi couldn't be switched.",
            .bluetooth => "Bluetooth couldn't be switched.",
        };
    }
};

pub const Port = enum {
    ext_power,
    grove_power,

    fn folder(self: Port) []const u8 {
        return switch (self) {
            .ext_power => "ext_5v_out",
            .grove_power => "grove_5v_out",
        };
    }
};

fn readWord(io: std.Io, folder: Dir, name: []const u8, buffer: []u8) ![]const u8 {
    return std.mem.trim(u8, try folder.readFile(io, name, buffer), " \n");
}

pub const Switches = struct {
    io: std.Io = undefined,
    /// Where Linux says which radios are blocked. Null where the radios are only stored.
    radios: ?[]const u8 = null,
    /// Where the 5 V are switched, or null where they are only stored.
    ports: ?[]const u8 = null,
    nmcli: []const u8 = "nmcli",
    rfkill: []const u8 = "rfkill",
    bluetoothctl: []const u8 = "bluetoothctl",
    /// What each radio should become, until its program has started.
    due: std.EnumArray(Radio, ?bool) = .initFill(null),
    /// BlueZ still has to power the adapter, after rfkill allowed it.
    power_due: bool = false,
    running: Radio = .wifi,
    job: ?Job = null,
    output: [256]u8 = undefined,
    /// Why the last change of a radio failed, in words for the screen.
    problem: ?[]const u8 = null,

    /// The switches of the device itself.
    pub fn ofDevice(io: std.Io) Switches {
        return .{ .io = io, .radios = "/sys/class/rfkill", .ports = "/sys/class/leds" };
    }

    /// Whether a radio is on, or null when there is none.
    pub fn isOn(self: *const Switches, radio: Radio) ?bool {
        // Windows has no such folder, and the browser no files.
        if (builtin.os.tag == .windows or builtin.os.tag == .freestanding) return null;
        var folder = Dir.cwd().openDir(self.io, self.radios orelse return null, .{ .iterate = true }) catch return null;
        defer folder.close(self.io);
        var found: ?bool = null;
        var entries = folder.iterate();
        while (entries.next(self.io) catch null) |entry| {
            var each = folder.openDir(self.io, entry.name, .{}) catch continue;
            defer each.close(self.io);
            var buffer: [32]u8 = undefined;
            if (!std.mem.eql(u8, readWord(self.io, each, "type", &buffer) catch continue, radio.kind())) continue;
            const is_free = for ([_][]const u8{ "soft", "hard" }) |name| {
                if (!std.mem.eql(u8, readWord(self.io, each, name, &buffer) catch "0", "0")) break false;
            } else true;
            found = is_free and (found orelse true);
        }
        return found;
    }

    /// Whether a port has its 5 V, or null when there is no such port.
    pub fn hasPower(self: *const Switches, port: Port) ?bool {
        var folder = self.openPort(port) catch return null;
        defer folder.close(self.io);
        var buffer: [16]u8 = undefined;
        const value = std.fmt.parseInt(u32, readWord(self.io, folder, "brightness", &buffer) catch return null, 10) catch return null;
        return value != 0;
    }

    fn openPort(self: *const Switches, port: Port) !Dir {
        var ports = try Dir.cwd().openDir(self.io, self.ports orelse return error.FileNotFound, .{});
        defer ports.close(self.io);
        return ports.openDir(self.io, port.folder(), .{});
    }

    pub fn setPower(self: *Switches, port: Port, on: bool) !void {
        if (self.ports == null) return;
        var folder = try self.openPort(port);
        defer folder.close(self.io);
        try folder.writeFile(self.io, .{ .sub_path = "brightness", .data = if (on) "1\n" else "0\n" });
    }

    /// Switches a radio. A change that hasn't started yet is replaced.
    pub fn set(self: *Switches, radio: Radio, on: bool) void {
        if (self.radios == null) return;
        // The one before it can have failed, and the caller hasn't heard of that yet.
        if (!self.isBusy()) self.problem = null;
        self.due.set(radio, on);
        self.advance();
    }

    fn start(self: *Switches, radio: Radio, arguments: []const []const u8) void {
        self.running = radio;
        self.job = .init(self.io, &self.output);
        _ = self.job.?.start(arguments, command_ms);
    }

    fn advance(self: *Switches) void {
        if (self.job != null) return;
        if (self.due.get(.wifi)) |on| {
            self.due.set(.wifi, null);
            return self.start(.wifi, &.{ self.nmcli, "radio", "wifi", if (on) "on" else "off" });
        }
        if (self.due.get(.bluetooth)) |on| {
            self.due.set(.bluetooth, null);
            self.power_due = on;
            return self.start(.bluetooth, &.{ self.rfkill, if (on) "unblock" else "block", "bluetooth" });
        }
        if (self.power_due) {
            self.power_due = false;
            return self.start(.bluetooth, &.{ self.bluetoothctl, "power", "on" });
        }
    }

    pub fn isBusy(self: *const Switches) bool {
        return self.job != null;
    }

    /// Collects a program that has ended and starts the next. True when no more are due, so that what
    /// is on can be read again. Never waits.
    pub fn poll(self: *Switches) bool {
        const job = if (self.job) |*running| running else return false;
        if (!job.finished()) return false;
        if (job.outcome != .exited or job.code != 0) {
            std.log.info("{t} couldn't be switched: {t}, {s}", .{ self.running, job.outcome, job.reason() });
            self.problem = self.running.failure();
        }
        self.job = null;
        self.advance();
        return self.job == null;
    }
};

/// A device in a temporary folder, with scripts in place of the programs that switch its radios.
const Sample = struct {
    directory: std.testing.TmpDir,
    folder_buffer: [std.fs.max_path_bytes]u8 = undefined,
    paths: [5][std.fs.max_path_bytes]u8 = undefined,

    const io = std.testing.io;

    fn put(self: *Sample, name: []const u8, data: []const u8) !void {
        try self.directory.dir.writeFile(io, .{ .sub_path = name, .data = data, .flags = .{ .permissions = .executable_file } });
    }

    fn open(self: *Sample) !Switches {
        const folder = self.folder_buffer[0..try self.directory.dir.realPathFile(io, ".", &self.folder_buffer)];
        for ([_][]const u8{ "radios/rfkill0", "radios/rfkill1", "ports/ext_5v_out" }) |name| try self.directory.dir.createDirPath(io, name);
        for ([_][]const u8{ "0", "1" }, [_][]const u8{ "bluetooth\n", "wlan\n" }) |number, kind| {
            var buffer: [32]u8 = undefined;
            for ([_][]const u8{ "type", "soft", "hard" }, [_][]const u8{ kind, "0\n", "0\n" }) |name, data|
                try self.put(try std.fmt.bufPrint(&buffer, "radios/rfkill{s}/{s}", .{ number, name }), data);
        }
        try self.put("ports/ext_5v_out/brightness", "255\n");
        const start = "#!/bin/sh\ncd \"$(dirname \"$0\")\"\necho \"$(basename \"$0\") $*\" >> asked\n";
        try self.put("nmcli", start ++ "[ -e broken ] && exit 4\n[ $3 = on ] && echo 0 > radios/rfkill1/soft || echo 1 > radios/rfkill1/soft\n");
        try self.put("rfkill", start ++ "[ $1 = unblock ] && echo 0 > radios/rfkill0/soft || echo 1 > radios/rfkill0/soft\n");
        try self.put("bluetoothctl", start);
        var texts: [5][]const u8 = undefined;
        for (&texts, &self.paths, [_][]const u8{ "radios", "ports", "nmcli", "rfkill", "bluetoothctl" }) |*text, *buffer, name|
            text.* = try std.fmt.bufPrint(buffer, "{s}/{s}", .{ folder, name });
        return .{ .io = io, .radios = texts[0], .ports = texts[1], .nmcli = texts[2], .rfkill = texts[3], .bluetoothctl = texts[4] };
    }

    fn expectAsked(self: *Sample, text: []const u8) !void {
        var buffer: [512]u8 = undefined;
        try std.testing.expectEqualStrings(text, self.directory.dir.readFile(io, "asked", &buffer) catch "");
        self.directory.dir.deleteFile(io, "asked") catch {};
    }
};

fn settle(switches: *Switches) !void {
    for (0..2000) |_| {
        if (!switches.isBusy() or switches.poll()) return;
        switches.io.sleep(.fromMilliseconds(2), .awake) catch {};
    }
    return error.StillBusy;
}

test "the radios are read from Linux and switched one after the other" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    var sample: Sample = .{ .directory = std.testing.tmpDir(.{}) };
    defer sample.directory.cleanup();
    var switches = try sample.open();
    try std.testing.expectEqual(true, switches.isOn(.wifi).?);
    try std.testing.expectEqual(true, switches.isOn(.bluetooth).?);
    switches.set(.wifi, false);
    switches.set(.bluetooth, false);
    // Changed again before it started: only the last one counts.
    switches.set(.bluetooth, true);
    switches.set(.bluetooth, false);
    try settle(&switches);
    try sample.expectAsked("nmcli radio wifi off\nrfkill block bluetooth\n");
    try std.testing.expectEqual(false, switches.isOn(.wifi).?);
    try std.testing.expectEqual(false, switches.isOn(.bluetooth).?);
    // BlueZ powers the adapter once Linux allows it.
    switches.set(.bluetooth, true);
    try settle(&switches);
    try sample.expectAsked("rfkill unblock bluetooth\nbluetoothctl power on\n");
    try std.testing.expectEqual(true, switches.isOn(.bluetooth).?);
    // A switch on the case, or none at all.
    try sample.put("radios/rfkill0/hard", "1\n");
    try std.testing.expectEqual(false, switches.isOn(.bluetooth).?);
    try sample.put("radios/rfkill0/type", "gps\n");
    try std.testing.expectEqual(null, switches.isOn(.bluetooth));
}

test "a refused change is told in words" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    var sample: Sample = .{ .directory = std.testing.tmpDir(.{}) };
    defer sample.directory.cleanup();
    var switches = try sample.open();
    try sample.put("broken", "");
    switches.set(.wifi, false);
    try settle(&switches);
    try std.testing.expectEqualStrings("Wi-Fi couldn't be switched.", switches.problem.?);
    try std.testing.expectEqual(true, switches.isOn(.wifi).?);
    // The next change starts without it.
    try sample.directory.dir.deleteFile(std.testing.io, "broken");
    switches.set(.wifi, false);
    try std.testing.expectEqual(null, switches.problem);
    try settle(&switches);
    try std.testing.expectEqual(false, switches.isOn(.wifi).?);
}

test "the 5 V of a port are a file" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    var sample: Sample = .{ .directory = std.testing.tmpDir(.{}) };
    defer sample.directory.cleanup();
    var switches = try sample.open();
    try std.testing.expectEqual(true, switches.hasPower(.ext_power).?);
    try switches.setPower(.ext_power, false);
    try std.testing.expectEqual(false, switches.hasPower(.ext_power).?);
    // Not on every device.
    try std.testing.expectEqual(null, switches.hasPower(.grove_power));
    try std.testing.expectError(error.FileNotFound, switches.setPower(.grove_power, true));
    // Where nothing can be switched, a change does nothing.
    var stored: Switches = .{};
    try stored.setPower(.ext_power, true);
    stored.set(.wifi, false);
    try std.testing.expect(!stored.isBusy());
}
