//! Hears when Linux asks this app to end, such as when the device turns off, so that it ends as it does
//! otherwise: what it runs ends first, and what it holds is saved. Without this the signal ends it at once.
//!
//! The signal may come while the app waits for a key. It writes a byte to a pipe, and the app waits for that too.

const builtin = @import("builtin");
const std = @import("std");

/// Windows has no such signal.
const has_signals = switch (builtin.os.tag) {
    .windows, .freestanding => false,
    else => true,
};

var asked: std.atomic.Value(bool) = .init(false);
var pipe: ?[2]std.Io.File = null;

fn onSignal(_: std.posix.SIG) callconv(.c) void {
    asked.store(true, .release);
    if (pipe) |ends| _ = std.posix.system.write(ends[1].handle, "!", 1);
}

/// Waits for the signal from now on.
pub fn listen() void {
    if (!has_signals or pipe != null) return;
    const ends = std.Io.Threaded.pipe2(.{ .CLOEXEC = true, .NONBLOCK = true }) catch return;
    pipe = .{ .{ .handle = ends[0], .flags = .{ .nonblocking = true } }, .{ .handle = ends[1], .flags = .{ .nonblocking = true } } };
    const action: std.posix.Sigaction = .{ .handler = .{ .handler = onSignal }, .mask = std.posix.sigemptyset(), .flags = 0 };
    std.posix.sigaction(.TERM, &action, null);
}

/// Whether the app was asked to end.
pub fn isAsked() bool {
    return asked.load(.acquire);
}

/// What can be read once the app is asked to end. Null when nobody listens.
pub fn file() ?std.Io.File {
    return if (pipe) |ends| ends[0] else null;
}

/// Undoes what a test did.
pub fn reset() void {
    if (!has_signals) return;
    asked.store(false, .release);
    const ends = pipe orelse return;
    const usual: std.posix.Sigaction = .{ .handler = .{ .handler = std.posix.SIG.DFL }, .mask = std.posix.sigemptyset(), .flags = 0 };
    std.posix.sigaction(.TERM, &usual, null);
    pipe = null;
    for (ends) |end| end.close(std.testing.io);
}

test "the signal is heard, and something can be read then" {
    if (!has_signals) return error.SkipZigTest;
    listen();
    defer reset();
    try std.testing.expect(!isAsked());
    try std.posix.raise(.TERM);
    try std.testing.expect(isAsked());
    var polled = [_]std.posix.pollfd{.{ .fd = file().?.handle, .events = std.posix.POLL.IN, .revents = 0 }};
    try std.testing.expectEqual(1, try std.posix.poll(&polled, 0));
}
