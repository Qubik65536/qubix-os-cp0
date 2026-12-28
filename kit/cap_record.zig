//! Which cap an app has found, for the lock screen and for apps that ask.
//!
//! A cap can't be seen from outside: its connector has no pin that says that something is plugged in, and its chips answer only
//! with power. Nobody should put 5 V on a cap that they don't know just to look, so the system never does. An app that uses a cap
//! gives it power anyway and reads what its chip says. It writes the answer down here.
//!
//!     boot 2f1c7a3e-...    the start of the system in which it was found
//!     cap cc1101           or lora, or none when an app has looked for both
//!
//! A cap may only be changed while the device is off, so the answer holds until the next start. After it the cap is
//! probably still there, but nobody knows.

const builtin = @import("builtin");
const std = @import("std");
const events = @import("event.zig");
const hardware = @import("hardware.zig");
const paths = @import("paths.zig");

pub const Cap = events.Cap;
const Map = std.process.Environ.Map;

pub const Seen = struct {
    cap: Cap,
    /// It was found since the device started.
    is_now: bool,
};

const boot_length = 36;
const max_size = 256;

/// Where the record is. There is one cap for the installed Qubix OS and a test copy, so it is in the user's real home.
fn pathOf(environment: *const Map, buffer: []u8) ?[]const u8 {
    const home = environment.get("HOME") orelse return null;
    if (home.len == 0) return null;
    return std.fmt.bufPrint(buffer, "{s}/.local/state/qubix/cap", .{home}) catch null;
}

fn readBoot(io: std.Io) ?[boot_length]u8 {
    var buffer: [64]u8 = undefined;
    const text = std.Io.Dir.cwd().readFile(io, "/proc/sys/kernel/random/boot_id", &buffer) catch return null;
    return if (text.len < boot_length) null else text[0..boot_length].*;
}

fn parse(text: []const u8, boot: []const u8) ?Seen {
    var is_now = false;
    var cap: ?Cap = null;
    var lines = std.mem.tokenizeScalar(u8, text, '\n');
    while (lines.next()) |line| {
        if (std.mem.cutPrefix(u8, line, "boot ")) |value| is_now = std.mem.eql(u8, value, boot);
        if (std.mem.cutPrefix(u8, line, "cap ")) |value| cap = std.meta.stringToEnum(Cap, value);
    }
    return .{ .cap = cap orelse return null, .is_now = is_now };
}

fn readAt(io: std.Io, path: []const u8, boot: []const u8) ?Seen {
    var buffer: [max_size]u8 = undefined;
    return parse(paths.readFile(io, .cwd(), path, &buffer) catch return null, boot);
}

fn noteAt(io: std.Io, path: []const u8, boot: []const u8, cap: Cap) !void {
    // An app that opens often would write to the card each time.
    if (readAt(io, path, boot)) |seen| if (seen.is_now and seen.cap == cap) return;
    var buffer: [max_size]u8 = undefined;
    try paths.replaceFile(io, path, try std.fmt.bufPrint(&buffer, "boot {s}\ncap {t}\n", .{ boot, cap }));
}

/// The cap that was found last, or null when no app has looked yet.
pub fn read(io: std.Io, environment: *const Map) ?Seen {
    var buffer: [std.fs.max_path_bytes]u8 = undefined;
    const boot = readBoot(io) orelse return null;
    return readAt(io, pathOf(environment, &buffer) orelse return null, &boot);
}

/// Writes down what an app has found. Only a chip that has answered counts, and .none only after a look for every cap. An
/// emulator and a practice have no cap.
pub fn note(io: std.Io, environment: *const Map, cap: Cap) void {
    if (!hardware.mayUse(environment)) return;
    var buffer: [std.fs.max_path_bytes]u8 = undefined;
    const boot = readBoot(io) orelse return;
    noteAt(io, pathOf(environment, &buffer) orelse return, &boot, cap) catch |err| std.log.info("the cap isn't written down: {t}", .{err});
}

test "what an app found counts until the next start, and is known as the last one after it" {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var folder: [std.fs.max_path_bytes]u8 = undefined;
    const root = folder[0..try directory.dir.realPathFile(io, ".", &folder)];
    var environment: Map = .init(std.testing.allocator);
    defer environment.deinit();
    var buffer: [std.fs.max_path_bytes]u8 = undefined;
    try std.testing.expectEqual(null, pathOf(&environment, &buffer));
    try environment.put("HOME", root);
    // A test copy has the same cap.
    try environment.put("QUBIX_HOME", "/elsewhere");
    const path = pathOf(&environment, &buffer).?;
    const today: [boot_length]u8 = @splat('a');
    const tomorrow: [boot_length]u8 = @splat('b');
    try std.testing.expectEqual(null, readAt(io, path, &today));
    try noteAt(io, path, &today, .cc1101);
    try std.testing.expectEqual(Seen{ .cap = .cc1101, .is_now = true }, readAt(io, path, &today).?);
    try std.testing.expectEqual(Seen{ .cap = .cc1101, .is_now = false }, readAt(io, path, &tomorrow).?);
    try noteAt(io, path, &tomorrow, .none);
    try std.testing.expectEqual(Seen{ .cap = .none, .is_now = true }, readAt(io, path, &tomorrow).?);
    // A pipe in its place holds nothing up, and the next cap that is found takes its place.
    if (builtin.os.tag != .windows) {
        try std.Io.Dir.cwd().deleteFile(io, path);
        var pipes: paths.TestPipes = try .make(io, &.{path});
        const seen = readAt(io, path, &today);
        const noted = noteAt(io, path, &today, .cc1101);
        try pipes.expectNoWait();
        try std.testing.expectEqual(null, seen);
        try noted;
        try std.testing.expectEqual(Seen{ .cap = .cc1101, .is_now = true }, readAt(io, path, &today).?);
    }
    // A cap of a later version, or a damaged file, is no cap that we know.
    for ([_][]const u8{ "", "cap", "cap keyboard\n", "boot x\n" }) |text| try std.testing.expectEqual(null, parse(text, &today));
}

test "an emulator writes nothing down" {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var folder: [std.fs.max_path_bytes]u8 = undefined;
    var environment: Map = .init(std.testing.allocator);
    defer environment.deinit();
    try environment.put("HOME", folder[0..try directory.dir.realPathFile(io, ".", &folder)]);
    try environment.put("QUBIX_HARDWARE", "none");
    note(io, &environment, .lora);
    try std.testing.expectEqual(null, read(io, &environment));
    try std.testing.expectError(error.FileNotFound, directory.dir.access(io, ".local", .{}));
}
