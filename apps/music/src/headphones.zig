//! Tells whether headphones are plugged in, so that the music can stop when they are pulled out
//! rather than go on from the speaker.
//!
//! Linux makes an input device for a headphone jack, with one switch: SW_HEADPHONE_INSERT. Its
//! events come without asking, and its state can be read at the start. The kernel gives each
//! device a list of its switches, so the right one is found without a name. That this device has
//! one is assumed from its list of input devices, and still to be checked with headphones.
//!
//! QUBIX_HEADPHONES names a file in its place, for tests and the emulator: "1" means plugged in.

const builtin = @import("builtin");
const std = @import("std");
const kit = @import("kit");

const Dir = std.Io.Dir;

/// From linux/input-event-codes.h.
const ev_sw = 5;
const sw_headphone_insert = 2;
const input_folder = "/dev/input";
/// How often to look for a jack that isn't there, as when it is plugged in with its sound card.
const search_ms = 10_000;

/// EVIOCGBIT(EV_SW, 4) and EVIOCGSW(4): the switches that a device has, and their state.
const ask_switches = 0x80044500 | (0x20 + ev_sw);
const ask_state = 0x80044500 | 0x1b;

/// Asks an input device for 32 bits. Null when it doesn't answer.
fn ask(file: std.Io.File, request: u32) ?u32 {
    if (builtin.os.tag != .linux) return null;
    const linux = std.os.linux;
    var bits: u32 = 0;
    if (linux.errno(linux.ioctl(file.handle, request, @intFromPtr(&bits))) != .SUCCESS) return null;
    return bits;
}

fn hasHeadphones(bits: u32) bool {
    return bits >> sw_headphone_insert & 1 == 1;
}

pub const Headphones = struct {
    io: std.Io,
    stand_in: ?[]const u8 = null,
    /// Only the device itself has a jack that counts. A computer has its own way.
    is_device: bool = false,
    jack: ?std.Io.File = null,
    search_left_ms: u32 = 0,
    /// Null while nothing is known.
    is_plugged: ?bool = null,

    pub fn init(io: std.Io, environment: *const std.process.Environ.Map) Headphones {
        return .{
            .io = io,
            .stand_in = environment.get("QUBIX_HEADPHONES"),
            .is_device = builtin.os.tag == .linux and kit.hardware.mayUse(environment),
        };
    }

    fn openJack(self: *Headphones) void {
        var folder = Dir.cwd().openDir(self.io, input_folder, .{ .iterate = true }) catch return;
        defer folder.close(self.io);
        var entries = folder.iterate();
        while (entries.next(self.io) catch null) |entry| {
            if (!std.mem.startsWith(u8, entry.name, "event")) continue;
            const file = folder.openFile(self.io, entry.name, .{}) catch continue;
            if (hasHeadphones(ask(file, ask_switches) orelse 0)) {
                self.jack = file;
                return;
            }
            file.close(self.io);
        }
    }

    fn read(self: *Headphones, elapsed_ms: u32) ?bool {
        if (self.stand_in) |path| {
            var buffer: [8]u8 = undefined;
            const text = kit.paths.readFile(self.io, .cwd(), path, &buffer) catch return null;
            return std.mem.startsWith(u8, text, "1");
        }
        if (!self.is_device) return null;
        if (self.jack == null) {
            self.search_left_ms -|= elapsed_ms;
            if (self.search_left_ms > 0) return null;
            self.search_left_ms = search_ms;
            self.openJack();
        }
        const jack = self.jack orelse return null;
        // The state itself, so that no event has to be read.
        return hasHeadphones(ask(jack, ask_state) orelse {
            jack.close(self.io);
            self.jack = null;
            return null;
        });
    }

    /// True when the headphones were pulled out since the last call.
    pub fn work(self: *Headphones, elapsed_ms: u32) bool {
        const before = self.is_plugged;
        self.is_plugged = self.read(elapsed_ms) orelse return false;
        return before == true and self.is_plugged == false;
    }

    pub fn close(self: *Headphones) void {
        if (self.jack) |jack| jack.close(self.io);
        self.jack = null;
    }
};

test "pulling the headphones out is told once" {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var buffer: [128]u8 = undefined;
    var headphones: Headphones = .{ .io = io, .stand_in = try std.fmt.bufPrint(&buffer, ".zig-cache/tmp/{s}/jack", .{directory.sub_path}) };
    defer headphones.close();
    // No jack, then nothing in it, then headphones, and out again.
    try std.testing.expect(!headphones.work(500));
    for ([_][]const u8{ "0\n", "1\n", "1\n", "0\n", "0\n", "1\n" }, [_]bool{ false, false, false, true, false, false }) |text, is_out| {
        try directory.dir.writeFile(io, .{ .sub_path = "jack", .data = text });
        try std.testing.expectEqual(is_out, headphones.work(500));
    }
}

test "the bit of the headphones" {
    try std.testing.expect(hasHeadphones(0b100) and hasHeadphones(0b10100));
    try std.testing.expect(!hasHeadphones(0b10000) and !hasHeadphones(0));
    // The numbers of the kernel for 4 bytes: _IOC(_IOC_READ, 'E', 0x25, 4) and (…, 0x1b, 4).
    try std.testing.expectEqual(0x80044525, ask_switches);
    try std.testing.expectEqual(0x8004451b, ask_state);
}
