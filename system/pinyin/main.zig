//! qubix-pinyin: the words that a Pinyin spelling can be, from librime, for every app of Qubix.
//!
//!     qubix-pinyin                  starts and says ready or missing; the kit does this
//!     qubix-pinyin --check          says what it found, and tries 30 words and sentences
//!     qubix-pinyin --idle 10        ends after 10 seconds without a question, not 3 minutes
//!     qubix-pinyin --stay           stays in the terminal
//!
//! librime takes memory, so one program holds it for all apps, and only while someone types
//! Chinese. What apps say to it is in kit/pinyin_protocol.zig.

const builtin = @import("builtin");
const std = @import("std");
const kit = @import("kit");
const Rime = @import("rime.zig").Rime;
const server = @import("server.zig");

const protocol = kit.pinyin_protocol;

/// Words, phrases and sentences with their right result: kind, letters and text in columns.
const inputs = @embedFile("inputs.tsv");

/// The lines of /proc/self/smaps_rollup that say how much memory the program takes.
fn printMemory(io: std.Io, out: *std.Io.Writer, when: []const u8) !void {
    if (builtin.os.tag != .linux) return;
    var buffer: [4096]u8 = undefined;
    const text = std.Io.Dir.cwd().readFile(io, "/proc/self/smaps_rollup", &buffer) catch return;
    try out.print("{s}:", .{when});
    var lines = std.mem.tokenizeScalar(u8, text, '\n');
    while (lines.next()) |line| for ([_][]const u8{ "Rss:", "Pss:", "Private_Dirty:" }) |name| {
        const rest = std.mem.cutPrefix(u8, line, name) orelse continue;
        try out.print(" {s} {s}", .{ name, std.mem.trim(u8, rest, " ") });
    };
    try out.writeAll("\n");
}

/// Types the inputs letter by letter, and returns how many have the right word first.
fn typeInputs(io: std.Io, rime: *Rime, out: ?*std.Io.Writer) !usize {
    var right: usize = 0;
    var lines = std.mem.tokenizeScalar(u8, inputs, '\n');
    while (lines.next()) |line| {
        var columns = std.mem.splitScalar(u8, line, '\t');
        _ = columns.next();
        const letters = columns.next().?;
        const wanted = columns.next().?;
        var buffer: [protocol.max_line]u8 = undefined;
        var slowest_us: i64 = 0;
        var answer: []const u8 = "";
        for (1..letters.len + 1) |length| {
            const before = std.Io.Clock.awake.now(io).nanoseconds;
            var writer: protocol.AnswerWriter = .init(&buffer, 1);
            rime.words(letters[0..length], &writer);
            answer = std.mem.trimEnd(u8, writer.line(), "\n");
            slowest_us = @max(slowest_us, @as(i64, @intCast(@divTrunc(std.Io.Clock.awake.now(io).nanoseconds - before, std.time.ns_per_us))));
        }
        var words = protocol.Answer.parse(answer).?.words.parts;
        const first = if (words.next() catch null) |part| part.word else "nothing";
        const is_right = std.mem.eql(u8, first, wanted);
        right += @intFromBool(is_right);
        if (out) |writer| try writer.print("{s} {s} {s}, slowest key {d} us\n", .{ if (is_right) "ok   " else "wrong", letters, first, slowest_us });
    }
    return right;
}

fn check(init: std.process.Init) !void {
    const io = init.io;
    var buffer: [1024]u8 = undefined;
    var stdout = std.Io.File.stdout().writer(io, &buffer);
    const out = &stdout.interface;
    defer out.flush() catch {};
    var folder_buffer: [std.Io.Dir.max_path_bytes]u8 = undefined;
    const folder = kit.paths.data(init.environ_map, "rime", &folder_buffer) orelse return error.NoFolder;
    try std.Io.Dir.cwd().createDirPath(io, folder);
    try printMemory(io, out, "before");
    const before = std.Io.Clock.awake.now(io).toMilliseconds();
    var rime = Rime.open(try init.arena.allocator().dupeSentinel(u8, folder, 0)) catch {
        try out.writeAll("Rime is missing. Type: sudo apt install librime1t64 rime-data-luna-pinyin\n");
        return;
    };
    rime.start();
    defer rime.stop();
    if (!rime.isReady()) return error.CannotOpenSchema;
    try out.print("librime {s}, {s}, words in {s}\n", .{ rime.library.version(), rime.library.schema, folder });
    try out.print("ready after {d} ms\n", .{std.Io.Clock.awake.now(io).toMilliseconds() - before});
    try printMemory(io, out, "ready");
    try out.print("{d} of 30 right at once\n", .{try typeInputs(io, &rime, out)});
    try printMemory(io, out, "typed");
}

pub fn main(init: std.process.Init) !void {
    const arguments = try init.minimal.args.toSlice(init.arena.allocator());
    var options: server.Options = .{};
    var index: usize = 1;
    while (index < arguments.len) : (index += 1) {
        const argument = arguments[index];
        if (std.mem.eql(u8, argument, "--check")) return check(init);
        if (std.mem.eql(u8, argument, "--stay")) {
            options.detach = false;
        } else if (std.mem.eql(u8, argument, "--idle") and index + 1 < arguments.len) {
            index += 1;
            options.idle_ms = try std.fmt.parseInt(u31, arguments[index], 10) * @as(i64, std.time.ms_per_s);
        } else {
            std.log.err("usage: qubix-pinyin [--check | --stay | --idle seconds]", .{});
            return error.Usage;
        }
    }
    try server.serve(Rime, init, options);
}

test "librime, where it is installed, finds most of the inputs, and learns a name" {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var buffer: [1024]u8 = undefined;
    const length = try directory.dir.realPathFile(io, ".", buffer[0 .. buffer.len - 1]);
    buffer[length] = 0;
    var rime = Rime.open(buffer[0..length :0]) catch return error.SkipZigTest;
    rime.start();
    defer rime.stop();
    try std.testing.expect(rime.isReady());
    try std.testing.expect(try typeInputs(io, &rime, null) >= 20);

    // A name that no dictionary has, put together from two characters, comes first after it was
    // chosen once.
    const name = "\u{5f20}\u{715c}"; // 张煜
    try std.testing.expect(!std.mem.eql(u8, name, try firstOf(&rime, "zhangyu")));
    rime.learn(.{ .rest = "zhang \u{5f20}\tyu \u{715c}" });
    try std.testing.expectEqualStrings(name, try firstOf(&rime, "zhangyu"));
}

var first_buffer: [protocol.max_line]u8 = undefined;

fn firstOf(rime: *Rime, letters: []const u8) ![]const u8 {
    var writer: protocol.AnswerWriter = .init(&first_buffer, 1);
    rime.words(letters, &writer);
    var words = protocol.Answer.parse(std.mem.trimEnd(u8, writer.line(), "\n")).?.words.parts;
    return (try words.next() orelse return error.TestUnexpectedResult).word;
}

test {
    _ = @import("rime.zig");
}
