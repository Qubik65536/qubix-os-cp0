//! A Pinyin program for the tests, with a stand-in for librime that knows what QUBIX_STAND_IN asks
//! of it. It starts, locks, answers and ends like the real one.
//!
//!     (nothing)   nihao gives 你好, and what was learned comes first
//!     missing     librime isn't installed
//!     crash       it ends at the letters "crash", each time
//!     once        it ends at the letters "crash" once, and leaves a file named crashed

const std = @import("std");
const kit = @import("kit");
const server = @import("server.zig");

const protocol = kit.pinyin_protocol;

var behaviour: []const u8 = "";

const StandIn = struct {
    folder: [:0]const u8,
    learned: [protocol.max_word]u8 = undefined,
    learned_length: usize = 0,

    pub fn open(folder: [:0]const u8) error{Missing}!StandIn {
        return if (std.mem.eql(u8, behaviour, "missing")) error.Missing else .{ .folder = folder };
    }

    pub fn start(_: *StandIn) void {}

    pub fn isReady(_: *StandIn) bool {
        return true;
    }

    pub fn words(self: *StandIn, letters: []const u8, answer: *protocol.AnswerWriter) void {
        if (std.mem.eql(u8, letters, "crash")) {
            if (std.mem.eql(u8, behaviour, "crash")) std.c._exit(1);
            var buffer: [std.Io.Dir.max_path_bytes]u8 = undefined;
            const path = std.fmt.bufPrintSentinel(&buffer, "{s}/crashed", .{self.folder}, 0) catch unreachable;
            if (std.mem.eql(u8, behaviour, "once") and std.c.open(path, .{ .CREAT = true, .EXCL = true }, @as(std.c.mode_t, 0o600)) >= 0) std.c._exit(1);
        }
        if (self.learned_length > 0) _ = answer.add(letters.len, self.learned[0..self.learned_length]);
        _ = answer.add(letters.len, "\u{4f60}\u{597d}");
        var process: [16]u8 = undefined;
        // Which process answers, for the test that two starts make one.
        _ = answer.add(letters.len, std.fmt.bufPrint(&process, "{d}", .{std.c.getpid()}) catch unreachable);
    }

    pub fn learn(self: *StandIn, parts: protocol.Parts) void {
        var each = parts;
        self.learned_length = 0;
        while (each.next() catch return) |part| {
            @memcpy(self.learned[self.learned_length..][0..part.word.len], part.word);
            self.learned_length += part.word.len;
        }
    }

    pub fn stop(_: *StandIn) void {}
};

pub fn main(init: std.process.Init) !void {
    behaviour = init.environ_map.get("QUBIX_STAND_IN") orelse "";
    const idle = init.environ_map.get("QUBIX_STAND_IN_IDLE") orelse "20000";
    try server.serve(StandIn, init, .{ .idle_ms = try std.fmt.parseInt(u31, idle, 10) });
}
