//! The battery of this device, among the power supplies that Linux lists.
//!
//! A mouse, a keyboard or a headset with a battery is listed there too, in any order. Everything that shows the charge or acts on
//! it asks here, so that all of it means the same battery.

const std = @import("std");

const Dir = std.Io.Dir;

/// The folder where Linux lists the battery and the charger.
pub const folder = "/sys/class/power_supply";

/// How the driver of this device's gauge names it, as in "bq27220-0".
const gauge_prefix = "bq27";

pub const Reading = struct {
    percent: u8,
    charging: bool,
    /// See DeviceStatus.plugged.
    plugged: bool,
};

/// Reads a small text file of a supply.
fn readText(io: std.Io, supply: Dir, name: []const u8, buffer: []u8) ?[]const u8 {
    const text = supply.readFile(io, name, buffer) catch return null;
    return std.mem.trim(u8, text, " \n");
}

/// The name of the supply that is this device's gauge, or null without one. Every other battery counts as one of another device: not
/// all of those say what they belong to, and an empty mouse must not turn this device off.
pub fn find(io: std.Io, supplies: Dir, name: *[128]u8) ?[]const u8 {
    var entries = supplies.iterate();
    while (entries.next(io) catch null) |entry| {
        if (entry.name.len > name.len or !std.mem.startsWith(u8, entry.name, gauge_prefix)) continue;
        @memcpy(name[0..entry.name.len], entry.name);
        return name[0..entry.name.len];
    }
    return null;
}

/// Reads the battery, or null when it doesn't answer in full: a charge without its state could be that of a device on the charger.
pub fn read(io: std.Io, supplies: Dir) ?Reading {
    var name: [128]u8 = undefined;
    var supply = supplies.openDir(io, find(io, supplies, &name) orelse return null, .{}) catch return null;
    defer supply.close(io);
    var buffer: [32]u8 = undefined;
    // The driver of the gauge has all four files. One that can't be read says as little as one that says no.
    for ([_][2][]const u8{ .{ "type", "Battery" }, .{ "present", "1" } }) |file| {
        if (!std.mem.eql(u8, readText(io, supply, file[0], &buffer) orelse return null, file[1])) return null;
    }
    const percent = std.fmt.parseInt(u8, readText(io, supply, "capacity", &buffer) orelse return null, 10) catch return null;
    if (percent > 100) return null;
    const State = enum { Charging, Discharging, @"Not charging", Full };
    const state = std.meta.stringToEnum(State, readText(io, supply, "status", &buffer) orelse return null) orelse return null;
    // On the charger, a full battery takes no current. The chip then says "Not charging", also at 97% or so, until the level has
    // dropped further.
    return .{ .percent = percent, .charging = state == .Charging, .plugged = state != .Discharging };
}

/// The power supplies of a test, in a folder of its own.
pub const Sample = struct {
    directory: std.testing.TmpDir,

    const io = std.testing.io;

    pub fn init() Sample {
        return .{ .directory = std.testing.tmpDir(.{ .iterate = true }) };
    }

    pub fn deinit(self: *Sample) void {
        self.directory.cleanup();
    }

    /// Writes the files of a supply, as pairs of a name and what it says.
    pub fn put(self: *Sample, name: []const u8, files: []const [2][]const u8) !void {
        try self.directory.dir.createDirPath(io, name);
        var supply = try self.directory.dir.openDir(io, name, .{});
        defer supply.close(io);
        for (files) |file| try supply.writeFile(io, .{ .sub_path = file[0], .data = file[1] });
    }
};

const internal = [_][2][]const u8{ .{ "type", "Battery\n" }, .{ "present", "1\n" }, .{ "capacity", "63\n" }, .{ "status", "Charging\n" } };

test "the battery is found among the power supplies" {
    var sample: Sample = .init();
    defer sample.deinit();
    const dir = sample.directory.dir;
    try sample.put("usb", &.{.{ "type", "USB\n" }});
    try std.testing.expectEqual(null, read(Sample.io, dir));
    try sample.put("bq27220-0", &internal);
    try std.testing.expectEqual(Reading{ .percent = 63, .charging = true, .plugged = true }, read(Sample.io, dir).?);
    for ([_]struct { []const u8, bool }{ .{ "Discharging\n", false }, .{ "Not charging\n", true }, .{ "Full\n", true } }) |case| {
        try sample.put("bq27220-0", &.{.{ "status", case[0] }});
        try std.testing.expectEqual(Reading{ .percent = 63, .charging = false, .plugged = case[1] }, read(Sample.io, dir).?);
    }
}

test "a battery that doesn't answer in full has no reading" {
    const Case = struct { file: []const u8, says: ?[]const u8 };
    for ([_]Case{
        .{ .file = "status", .says = null },        .{ .file = "status", .says = "" },
        .{ .file = "status", .says = "Unknown\n" }, .{ .file = "present", .says = "0\n" },
        .{ .file = "present", .says = null },       .{ .file = "type", .says = null },
        .{ .file = "type", .says = "UPS\n" },       .{ .file = "capacity", .says = null },
        .{ .file = "capacity", .says = "\n" },      .{ .file = "capacity", .says = "-1\n" },
        .{ .file = "capacity", .says = "101\n" },
    }) |case| {
        var sample: Sample = .init();
        defer sample.deinit();
        try sample.put("bq27220-0", &internal);
        if (case.says) |text| try sample.put("bq27220-0", &.{.{ case.file, text }}) else {
            var supply = try sample.directory.dir.openDir(Sample.io, "bq27220-0", .{});
            defer supply.close(Sample.io);
            try supply.deleteFile(Sample.io, case.file);
        }
        // Nor does another battery stand in for it.
        try sample.put("aa-keyboard", &.{ .{ "type", "Battery\n" }, .{ "present", "1\n" }, .{ "capacity", "3\n" }, .{ "status", "Discharging\n" } });
        try std.testing.expectEqual(null, read(Sample.io, sample.directory.dir));
    }
}

test "a file of the gauge that can't be read is no answer" {
    for ([_][]const u8{ "type", "present", "capacity", "status" }) |name| {
        var sample: Sample = .init();
        defer sample.deinit();
        try sample.put("bq27220-0", &internal);
        var supply = try sample.directory.dir.openDir(Sample.io, "bq27220-0", .{});
        defer supply.close(Sample.io);
        try supply.deleteFile(Sample.io, name);
        // A folder of that name can be opened, but not read.
        try supply.createDirPath(Sample.io, name);
        try std.testing.expectEqual(null, read(Sample.io, sample.directory.dir));
    }
}

test "the battery of a keyboard or a mouse is not this device's, whatever it says about itself" {
    // The names in both orders, as Linux promises none.
    for ([_][]const u8{ "aa-keyboard", "zz-keyboard" }) |other| for ([_]?[]const u8{ "Device\n", "Unknown\n", null }) |scope| {
        var sample: Sample = .init();
        defer sample.deinit();
        const dir = sample.directory.dir;
        try sample.put(other, &.{ .{ "type", "Battery\n" }, .{ "present", "1\n" }, .{ "capacity", "3\n" }, .{ "status", "Discharging\n" } });
        if (scope) |text| try sample.put(other, &.{.{ "scope", text }});
        try std.testing.expectEqual(null, read(Sample.io, dir));
        try sample.put("bq27220-0", &internal);
        try std.testing.expectEqual(63, read(Sample.io, dir).?.percent);
    };
}
