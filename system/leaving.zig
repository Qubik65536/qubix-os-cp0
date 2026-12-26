//! The count on the screen while the device turns off or restarts, as a program of its own. qubix-leaving@.service of the
//! package runs it: it goes on when Linux has ended Qubix OS already, and is among the last programs that Linux ends.
//! See kit/leaving.zig.
//!
//! It draws over whatever is there, and the apps of the kit draw nothing while it has the display. When the request comes to nothing, it is ended too, and then Qubix OS still runs and believes
//! that its own frame is on the display. So the count keeps the last frame of anybody else, and puts it back.
//! That can't be the frame of another count, so only one of them has the display. It holds a lock on it.

const std = @import("std");
const kit = @import("kit");
const Power = @import("power.zig").Power;

/// The argument of the system's program that asks for the count.
pub const flag = kit.leaving.flag;

/// The name of the first program of Linux. When everything else has ended, systemd becomes systemd-shutdown, which ends what is
/// left, such as this program, and closes the card. Linux keeps 15 letters of a name.
const first_program = "/proc/1/comm";
const last_step = "systemd-shutdow";

/// Whether Linux has come to its last step. A service that is only stopped ends while systemd is still itself.
fn isLastStep(io: std.Io, path: []const u8) bool {
    var buffer: [32]u8 = undefined;
    const name = std.Io.Dir.cwd().readFile(io, path, &buffer) catch return false;
    return std.mem.eql(u8, std.mem.trimEnd(u8, name, "\n"), last_step);
}

/// How often to look whether another count has ended, or an app has written its frame.
const other_ms = 20;

// Too large for the stack.
var canvas: kit.Canvas = .{};
var frames: [3][kit.max_frame_size]u8 = undefined;

const Count = struct {
    io: std.Io,
    framebuffer: *const kit.Framebuffer,
    power: Power,
    /// What it has drawn last, and what somebody else had drawn before that. Null before the first.
    own: ?[]u8 = null,
    others: ?[]u8 = null,
    /// Since when it has the display, and for whom it notes that. See cover.zig of the kit.
    from_ms: i64 = 0,
    environment: *const std.process.Environ.Map,

    fn note(self: *const Count) void {
        kit.cover.write(self.io, self.environment, .{ .from_ms = self.from_ms, .until_ms = @intCast(kit.leaving.Request.nowMs(self.io)) });
    }

    /// Keeps what is on the display, if it isn't its own. Returns whether it is its own.
    fn look(self: *Count) !bool {
        const seen = frames[2][0..canvas.frameSize()];
        try self.framebuffer.read(self.io, seen);
        if (self.own) |own| if (std.mem.eql(u8, own, seen)) return true;
        self.others = frames[1][0..seen.len];
        @memcpy(self.others.?, seen);
        return false;
    }

    fn draw(self: *Count) !void {
        const theme = self.power.theme.load();
        kit.ui.draw(&self.power, &canvas, .{ .theme = &theme, .status = .{} });
        // Qubix OS or an app may have drawn a last frame in between.
        _ = try self.look();
        self.own = frames[0][0..canvas.frameSize()];
        canvas.encodeRgb565(self.own.?);
        try self.framebuffer.present(self.io, self.own.?);
        // Each time, for the case that nothing can be written at the end.
        self.note();
    }

    /// Ends the count. Only in the last step of Linux is the card really closing.
    fn finish(self: *Count, is_last_step: bool) !void {
        if (is_last_step) {
            self.power.is_last = true;
            return self.draw();
        }
        // Before the lock goes, so that no app looks for the note too early.
        defer self.note();
        if (try self.look()) try self.framebuffer.present(self.io, self.others orelse return);
    }
};

/// Waits until the number changes, or until Linux ends this program.
fn waitMs(waited_ms: u32) i32 {
    const next = 1000 - waited_ms % 1000;
    return @intCast(next);
}

/// Whether no other count has the display. Linux gives the lock back when its owner ends, however that happens.
fn takeDisplay(io: std.Io, display: std.Io.File) bool {
    // A display without locks is better with two counts than with none.
    return display.tryLock(io, .exclusive) catch true;
}

/// Waits so long, or until Linux ends this program.
fn wait(timeout_ms: i32) !void {
    var polled = [_]std.posix.pollfd{.{ .fd = (kit.stopping.file() orelse return error.NoSignal).handle, .events = std.posix.POLL.IN, .revents = 0 }};
    _ = try std.posix.poll(&polled, timeout_ms);
}

/// Shows the count until Linux ends this program, which is the last step before it closes the card. When the device stays on
/// all the same, the display goes back to what was there.
pub fn run(init: std.process.Init, text: []const u8) !void {
    const io = init.io;
    const request = kit.leaving.Request.parse(text) orelse return error.UnknownRequest;
    kit.stopping.listen();
    const framebuffer: kit.Framebuffer = try .open(io, init.environ_map);
    defer framebuffer.file.close(io);
    var count: Count = .{
        .io = io,
        .framebuffer = &framebuffer,
        .environment = init.environ_map,
        .power = .{ .io = io, .program = null, .stage = .leaving, .choice = request.choice, .theme = request.theme },
    };
    // The count of a request before this one can still be ending. It puts the frame of Qubix OS back first.
    while (!takeDisplay(io, framebuffer.file)) {
        try wait(other_ms);
        if (kit.stopping.isAsked() or request.waitedMs(kit.leaving.Request.nowMs(io)) >= kit.leaving.patience_ms) return;
    }
    count.from_ms = @intCast(kit.leaving.Request.nowMs(io));
    while (!kit.stopping.isAsked()) {
        count.power.waited_ms = request.waitedMs(kit.leaving.Request.nowMs(io));
        if (count.power.waited_ms >= kit.leaving.patience_ms) return count.finish(false);
        try count.draw();
        try wait(waitMs(count.power.waited_ms));
    }
    try count.finish(isLastStep(io, first_program));
}

test "the count is drawn when the number changes" {
    try std.testing.expectEqual(1000, waitMs(0));
    try std.testing.expectEqual(1, waitMs(1999));
    try std.testing.expectEqual(1000, waitMs(15_000));
}

test "only one count has the display, and the next one gets it when that has ended" {
    if (@import("builtin").os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    try directory.dir.writeFile(io, .{ .sub_path = "display", .data = "" });
    // Each count opens the display for itself.
    const first = try directory.dir.openFile(io, "display", .{ .mode = .read_write });
    const second = try directory.dir.openFile(io, "display", .{ .mode = .read_write });
    defer second.close(io);
    try std.testing.expect(takeDisplay(io, first));
    try std.testing.expect(!takeDisplay(io, second));
    first.close(io);
    try std.testing.expect(takeDisplay(io, second));
}

test "a count that is taken back leaves the display to the others, and only the last step says that the card is closing" {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    for ([_]struct { []const u8, bool }{ .{ "systemd\n", false }, .{ "systemd-shutdow\n", true }, .{ "init\n", false } }) |case| {
        try directory.dir.writeFile(io, .{ .sub_path = "comm", .data = case[0] });
        var buffer: [std.fs.max_path_bytes]u8 = undefined;
        try std.testing.expectEqual(case[1], isLastStep(io, buffer[0..try directory.dir.realPathFile(io, "comm", &buffer)]));
    }
    try std.testing.expect(!isLastStep(io, "/no/such/file"));

    var path_buffer: [std.fs.max_path_bytes]u8 = undefined;
    var environment: std.process.Environ.Map = .init(std.testing.allocator);
    defer environment.deinit();
    var folder_buffer: [std.fs.max_path_bytes]u8 = undefined;
    try environment.put("CARDPUTER_FB", try std.fmt.bufPrint(&path_buffer, "{s}/display", .{folder_buffer[0..try directory.dir.realPath(io, &folder_buffer)]}));
    const Shown = struct {
        var frame: [kit.max_frame_size]u8 = undefined;
    };
    // A display with rows as long as the picture, and one with more room in each.
    for ([_]usize{ kit.width * 2, kit.width * 2 + 32 }) |stride| for (std.enums.values(kit.leaving.Choice)) |choice| {
        const file = try directory.dir.createFile(io, "display", .{ .read = true });
        defer file.close(io);
        const framebuffer: kit.Framebuffer = .{ .file = file, .stride = stride };
        const shown = Shown.frame[0..canvas.frameSize()];
        const expectShown = struct {
            fn run(display: *const kit.Framebuffer, value: u8) !void {
                const seen = Shown.frame[0..canvas.frameSize()];
                try display.read(std.testing.io, seen);
                try std.testing.expect(std.mem.allEqual(u8, seen, value));
            }
        }.run;
        const start: Count = .{ .io = io, .framebuffer = &framebuffer, .environment = &environment, .from_ms = 7, .power = .{ .io = io, .program = null, .stage = .leaving, .choice = choice } };
        // Nobody draws in between.
        var count = start;
        @memset(shown, 1);
        try framebuffer.present(io, shown);
        for (0..3) |second| {
            count.power.waited_ms = @intCast(second * 1000);
            try count.draw();
        }
        const before_ms: i64 = @intCast(kit.leaving.Request.nowMs(io));
        try count.finish(false);
        try expectShown(&framebuffer, 1);
        // The apps under it learn until when it had the display.
        try std.testing.expect(!kit.cover.has(io, &environment, 6) and kit.cover.has(io, &environment, 7) and kit.cover.has(io, &environment, before_ms));
        // Qubix OS says why it failed, and the count covers it once more before it ends.
        count = start;
        try count.draw();
        @memset(shown, 2);
        try framebuffer.present(io, shown);
        count.power.waited_ms = 1000;
        try count.draw();
        try count.finish(false);
        try expectShown(&framebuffer, 2);
        // Or it says it after the last number.
        count = start;
        try count.draw();
        @memset(shown, 3);
        try framebuffer.present(io, shown);
        try count.finish(false);
        try expectShown(&framebuffer, 3);
        // The device really goes off.
        count = start;
        try count.draw();
        try count.finish(true);
        try std.testing.expect(count.power.is_last);
        try framebuffer.read(io, shown);
        try std.testing.expectEqualSlices(u8, count.own.?, shown);
    };
}
