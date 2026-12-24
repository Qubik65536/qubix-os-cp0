//! Where the sound of the device comes out: from its speaker, or at someone's ears. An app that makes sound louder has to
//! know, as what is right for the small speaker is far too loud in headphones.
//!
//! `pactl get-default-sink` names the output that PipeWire uses, and the plug of the headphones is a switch of an input device.
//! Nothing here changes a setting. Whatever isn't sure is unknown, and an app takes that like headphones.

const builtin = @import("builtin");
const std = @import("std");
const Command = @import("command.zig").Command;
const Dir = std.Io.Dir;

pub const Place = enum {
    unknown,
    speaker,
    /// Headphones with a cable or over Bluetooth, which may also be a speaker.
    ears,
};

/// How often to look whether headphones were plugged in or pulled out.
const jack_ms = 500;
/// pactl answers within 100 ms on the device.
const answer_ms = 2000;

const Sink = enum {
    unknown,
    /// The device's own sound chip, with the speaker and the plug.
    own,
    bluetooth,

    fn parse(name: []const u8) Sink {
        if (std.mem.startsWith(u8, name, "bluez_output.")) return .bluetooth;
        const is_own = std.mem.startsWith(u8, name, "alsa_output.") and std.mem.indexOf(u8, name, "hdmi") == null;
        return if (is_own) .own else .unknown;
    }
};

/// The input device of the plug, such as event4, by the name that Linux gives it: "ES8389-Audio Headphones".
fn findJack(io: std.Io, classes: []const u8, buffer: *[32]u8) ?[]const u8 {
    var directory = Dir.cwd().openDir(io, classes, .{ .iterate = true }) catch return null;
    defer directory.close(io);
    var entries = directory.iterate();
    while (entries.next(io) catch null) |entry| {
        if (!std.mem.startsWith(u8, entry.name, "event") or entry.name.len > buffer.len) continue;
        var path: [64]u8 = undefined;
        var name: [80]u8 = undefined;
        const text = directory.readFile(io, std.fmt.bufPrint(&path, "{s}/device/name", .{entry.name}) catch continue, &name) catch continue;
        if (!std.mem.endsWith(u8, std.mem.trimEnd(u8, text, "\n"), " Headphones")) continue;
        @memcpy(buffer[0..entry.name.len], entry.name);
        return buffer[0..entry.name.len];
    }
    return null;
}

/// Whether headphones are in the plug. Null when that can't be read.
fn hasHeadphones(io: std.Io) ?bool {
    if (builtin.os.tag != .linux) return null;
    var buffer: [32]u8 = undefined;
    const name = findJack(io, "/sys/class/input", &buffer) orelse return null;
    var path: [48]u8 = undefined;
    const file = Dir.cwd().openFile(io, std.fmt.bufPrint(&path, "/dev/input/{s}", .{name}) catch return null, .{}) catch return null;
    defer file.close(io);
    const linux = std.os.linux;
    // EVIOCGSW and SW_HEADPHONE_INSERT of input.h: the state of the switches, and which one it is.
    var switches: [8]u8 = @splat(0);
    const request = linux.IOCTL.IOR('E', 0x1B, [8]u8);
    if (linux.errno(linux.ioctl(file.handle, request, @intFromPtr(&switches))) != .SUCCESS) return null;
    return switches[0] & (1 << 2) != 0;
}

pub const Route = struct {
    io: std.Io,
    /// False in an emulator, which has another speaker.
    may_look: bool = false,
    sink: Sink = .unknown,
    has_headphones: ?bool = null,
    asking: ?Command = null,
    asked_ms: u32 = 0,
    jack_age_ms: u32 = 0,
    name: [128]u8 = undefined,
    length: usize = 0,

    pub fn place(self: *const Route) Place {
        return switch (self.sink) {
            .unknown => .unknown,
            .bluetooth => .ears,
            .own => if (self.has_headphones) |plugged| (if (plugged) .ears else .speaker) else .unknown,
        };
    }

    /// Looks again, as before something plays. The answer comes over the next ticks, and until then the place is unknown.
    pub fn look(self: *Route) void {
        self.close();
        if (!self.may_look) return;
        self.has_headphones = hasHeadphones(self.io);
        self.jack_age_ms = 0;
        self.asking = Command.start(self.io, &.{ "pactl", "get-default-sink" }, .{}) catch null;
    }

    /// Takes what pactl has said so far.
    fn listen(self: *Route, elapsed_ms: u32) void {
        const command = if (self.asking) |*running| running else return;
        self.asked_ms +|= elapsed_ms;
        while (true) {
            const count = command.read(self.name[self.length..]) catch {
                const code = command.wait();
                self.asking = null;
                if (code == 0) self.sink = .parse(std.mem.trimEnd(u8, self.name[0..self.length], "\n"));
                return;
            };
            self.length += count;
            if (count == 0) break;
        }
        if (self.asked_ms >= answer_ms or self.length == self.name.len) self.close();
    }

    pub fn tick(self: *Route, elapsed_ms: u32) void {
        self.listen(elapsed_ms);
        if (self.sink != .own) return;
        self.jack_age_ms +|= elapsed_ms;
        if (self.jack_age_ms < jack_ms) return;
        self.jack_age_ms = 0;
        self.has_headphones = hasHeadphones(self.io);
    }

    /// Forgets the place.
    pub fn close(self: *Route) void {
        if (self.asking) |*command| command.stop();
        self.* = .{ .io = self.io, .may_look = self.may_look };
    }
};

test "only the device's own output without headphones is the speaker" {
    try std.testing.expectEqual(Sink.own, Sink.parse("alsa_output.platform-sound.stereo-fallback"));
    try std.testing.expectEqual(Sink.unknown, Sink.parse("alsa_output.platform-3f902000.hdmi.hdmi-stereo"));
    try std.testing.expectEqual(Sink.bluetooth, Sink.parse("bluez_output.02_00_00_00_00_01.1"));
    try std.testing.expectEqual(Sink.unknown, Sink.parse(""));
    var route: Route = .{ .io = std.testing.io };
    try std.testing.expectEqual(Place.unknown, route.place());
    route.sink = .own;
    try std.testing.expectEqual(Place.unknown, route.place());
    route.has_headphones = false;
    try std.testing.expectEqual(Place.speaker, route.place());
    route.has_headphones = true;
    try std.testing.expectEqual(Place.ears, route.place());
    route = .{ .io = std.testing.io, .sink = .bluetooth };
    try std.testing.expectEqual(Place.ears, route.place());
    // Nothing is asked where it isn't allowed, and nothing old counts.
    route.look();
    try std.testing.expect(route.asking == null and route.place() == .unknown);
}

test "the plug is found by its name" {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var path_buffer: [std.fs.max_path_bytes]u8 = undefined;
    const path = path_buffer[0..try directory.dir.realPathFile(io, ".", &path_buffer)];
    var buffer: [32]u8 = undefined;
    for ([_][2][]const u8{ .{ "event1", "vc4-hdmi HDMI Jack\n" }, .{ "event3", "tca8418c\n" }, .{ "mice", "ES8389-Audio Headphones\n" } }) |device| {
        var name: [40]u8 = undefined;
        const folder = try std.fmt.bufPrint(&name, "{s}/device", .{device[0]});
        try directory.dir.createDirPath(io, folder);
        var file: [48]u8 = undefined;
        try directory.dir.writeFile(io, .{ .sub_path = try std.fmt.bufPrint(&file, "{s}/name", .{folder}), .data = device[1] });
    }
    try std.testing.expectEqual(null, findJack(io, path, &buffer));
    try directory.dir.writeFile(io, .{ .sub_path = "event3/device/name", .data = "ES8389-Audio Headphones\n" });
    try std.testing.expectEqualStrings("event3", findJack(io, path, &buffer).?);
    try std.testing.expectEqual(null, findJack(io, "/no/such/folder", &buffer));
}

test "the answer of a program is read to its end" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    for ([_]struct { []const u8, Sink }{ .{ "echo alsa_output.platform-sound.stereo-fallback", .own }, .{ "echo alsa_output.own; exit 1", .unknown }, .{ "exec sleep 9", .unknown } }) |case| {
        var route: Route = .{ .io = io, .asking = try .start(io, &.{ "sh", "-c", case[0] }, .{}) };
        for (0..400) |_| {
            if (route.asking == null) break;
            route.tick(20);
            io.sleep(.fromMilliseconds(2), .awake) catch {};
        }
        try std.testing.expect(route.asking == null);
        try std.testing.expectEqual(case[1], route.sink);
    }
}
