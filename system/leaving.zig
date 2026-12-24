//! The count on the screen while the device turns off or restarts, as a program of its own. qubix-leaving@.service of the
//! package runs it: it goes on when Linux has ended Qubix OS already, and is among the last programs that Linux ends.
//! See kit/leaving.zig.

const std = @import("std");
const kit = @import("kit");
const Power = @import("power.zig").Power;

/// The argument of the system's program that asks for the count. What it is about comes after it.
pub const flag = "--leaving";

// Too large for the stack.
var canvas: kit.Canvas = .{};
var frame: [kit.max_frame_size]u8 = undefined;

fn draw(io: std.Io, framebuffer: *const kit.Framebuffer, power: *const Power) !void {
    const theme = power.theme.load();
    kit.ui.draw(power, &canvas, .{ .theme = &theme, .status = .{} });
    const size = canvas.frameSize();
    canvas.encodeRgb565(frame[0..size]);
    try framebuffer.present(io, frame[0..size]);
}

/// Waits until the number changes, or until Linux ends this program.
fn waitMs(waited_ms: u32) i32 {
    const next = 1000 - waited_ms % 1000;
    return @intCast(next);
}

/// Shows the count until Linux ends this program, which is the last step before it closes the card. When the device stays on
/// all the same, the screen goes back to whoever draws next.
pub fn run(init: std.process.Init, text: []const u8) !void {
    const io = init.io;
    const request = kit.leaving.Request.parse(text) orelse return error.UnknownRequest;
    kit.stopping.listen();
    const framebuffer: kit.Framebuffer = try .open(io, init.environ_map);
    defer framebuffer.file.close(io);
    var power: Power = .{ .io = io, .program = null, .stage = .leaving, .choice = request.choice, .theme = request.theme };
    while (!kit.stopping.isAsked()) {
        power.waited_ms = request.waitedMs(kit.leaving.Request.nowMs(io));
        if (power.waited_ms >= kit.leaving.patience_ms) return;
        // Qubix OS or an app may have drawn a last frame in between.
        try draw(io, &framebuffer, &power);
        var polled = [_]std.posix.pollfd{.{ .fd = (kit.stopping.file() orelse return).handle, .events = std.posix.POLL.IN, .revents = 0 }};
        _ = try std.posix.poll(&polled, waitMs(power.waited_ms));
    }
    power.is_last = true;
    try draw(io, &framebuffer, &power);
}

test "the count is drawn when the number changes" {
    try std.testing.expectEqual(1000, waitMs(0));
    try std.testing.expectEqual(1, waitMs(1999));
    try std.testing.expectEqual(1000, waitMs(15_000));
}
