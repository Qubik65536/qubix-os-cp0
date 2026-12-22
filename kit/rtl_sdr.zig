//! Runs a program that receives with a USB receiver of the RTL2832U kind, such as rtl_adsb from the
//! Debian package rtl-sdr, and reads what it writes without waiting. It tells apart why there is
//! nothing to hear: no program, no receiver, no permission, or another program that has it. After
//! any of those it tries again by itself, so plugging the receiver in is enough.
//!
//!     var receiver: kit.rtl_sdr.Receiver = .init(io, &.{ "rtl_adsb", "-S" });
//!     receiver.start();
//!     on each tick: receiver.tick(elapsed_ms); const count = receiver.read(&buffer);
//!
//! A receiver has one user at a time, so an app stops it when it leaves the front.

const builtin = @import("builtin");
const std = @import("std");
const Command = @import("command.zig").Command;

/// How long after a problem it tries again.
const retry_ms = 5000;
/// A program that runs this long without an error has the receiver.
const settled_ms = 2000;
/// The last errors that are kept, to tell what went wrong.
const max_errors = 1024;

pub const Problem = enum {
    /// The program isn't installed.
    missing,
    no_receiver,
    no_permission,
    /// Another program or a driver of the kernel has it.
    busy,
    /// It worked, and then the program ended, as when the receiver was pulled out.
    lost,
    failed,

    /// One line for the screen.
    pub fn message(self: Problem) []const u8 {
        return switch (self) {
            .missing => "rtl-sdr isn't installed.",
            .no_receiver => "No USB receiver.",
            .no_permission => "The receiver may not be used.",
            .busy => "The receiver is in use.",
            .lost => "The receiver is gone.",
            .failed => "The receiver doesn't start.",
        };
    }

    /// What to do.
    pub fn advice(self: Problem) []const u8 {
        return switch (self) {
            .missing => "In Terminal: sudo apt install rtl-sdr. It takes under 1 MB.",
            .no_receiver => "Plug one with an RTL2832U into the USB-A port, and set the switch on the side to Host. It starts by itself.",
            .no_permission => "In Terminal: sudo usermod -aG plugdev $USER. Then restart the device.",
            .busy => "Close the other program that uses it. If there is none, unplug the receiver and plug it in again.",
            .lost => "Is it still plugged in? It starts again by itself.",
            .failed => "Run rtl_test in Terminal to see why. It is tried again every few seconds.",
        };
    }
};

/// What librtlsdr says about a receiver that it can't use. -3 is libusb's error for access, and -6
/// the one for busy.
fn problemIn(errors: []const u8) ?Problem {
    const signs = [_]struct { []const u8, Problem }{
        .{ "No supported devices", .no_receiver },
        .{ "No matching devices", .no_receiver },
        .{ "usb_open error -3", .no_permission },
        .{ "fix the device permissions", .no_permission },
        .{ "usb_claim_interface error -6", .busy },
        .{ "device is claimed", .busy },
    };
    for (signs) |sign| if (std.mem.indexOf(u8, errors, sign[0]) != null) return sign[1];
    return null;
}

pub const Receiver = struct {
    io: std.Io,
    /// The program and its arguments, which must outlive this.
    argv: []const []const u8,
    command: ?Command = null,
    problem: ?Problem = null,
    is_wanted: bool = false,
    has_data: bool = false,
    running_ms: u32 = 0,
    retry_left_ms: u32 = 0,
    errors: [max_errors]u8 = undefined,
    errors_length: usize = 0,

    pub fn init(io: std.Io, argv: []const []const u8) Receiver {
        return .{ .io = io, .argv = argv };
    }

    fn launch(self: *Receiver) void {
        self.errors_length = 0;
        self.running_ms = 0;
        self.has_data = false;
        if (builtin.os.tag == .freestanding) return;
        self.command = Command.start(self.io, self.argv, .{ .errors = true }) catch |err| {
            self.problem = if (err == error.FileNotFound) .missing else .failed;
            self.retry_left_ms = retry_ms;
            return;
        };
    }

    pub fn start(self: *Receiver) void {
        if (self.is_wanted) return;
        self.is_wanted = true;
        self.launch();
    }

    /// Ends the program and lets go of the receiver.
    pub fn stop(self: *Receiver) void {
        self.is_wanted = false;
        self.problem = null;
        if (self.command) |*command| command.stop();
        self.command = null;
    }

    /// The program runs and nothing has gone wrong with it.
    pub fn isListening(self: *const Receiver) bool {
        return self.command != null and self.problem == null;
    }

    /// The program has ended by itself: finds out why.
    fn end(self: *Receiver) void {
        const command = if (self.command) |*running| running else return;
        self.collectErrors();
        const code = command.wait();
        self.command = null;
        self.retry_left_ms = retry_ms;
        const worked = self.has_data or self.running_ms >= settled_ms;
        self.problem = problemIn(self.errors[0..self.errors_length]) orelse if (worked) .lost else .failed;
        std.log.info("{s} ended with {d}: {t}", .{ self.argv[0], code, self.problem.? });
    }

    /// Reads the program's errors, so that it never waits to write them, and keeps the last.
    fn collectErrors(self: *Receiver) void {
        const command = if (self.command) |*running| running else return;
        for (0..16) |_| {
            if (self.errors_length == self.errors.len) {
                const half = self.errors.len / 2;
                std.mem.copyForwards(u8, self.errors[0..half], self.errors[half..]);
                self.errors_length = half;
            }
            const count = command.readErrors(self.errors[self.errors_length..]) catch return;
            if (count == 0) return;
            self.errors_length += count;
        }
    }

    /// What the program has written since the last call. 0 when there is nothing now.
    pub fn read(self: *Receiver, buffer: []u8) usize {
        const command = if (self.command) |*running| running else return 0;
        const count = command.read(buffer) catch {
            self.end();
            return 0;
        };
        if (count > 0) {
            self.has_data = true;
            self.problem = null;
        }
        return count;
    }

    pub fn tick(self: *Receiver, elapsed_ms: u32) void {
        if (!self.is_wanted) return;
        if (self.command == null) {
            self.retry_left_ms -|= elapsed_ms;
            // The problem stays until the program has the receiver, so the screen doesn't flicker.
            if (self.retry_left_ms == 0) self.launch();
            return;
        }
        self.running_ms +|= elapsed_ms;
        self.collectErrors();
        if (self.running_ms >= settled_ms) self.problem = null;
    }
};

/// Ticks until a program that ends at once has ended.
fn waitForProblem(receiver: *Receiver) !Problem {
    var buffer: [64]u8 = undefined;
    for (0..1000) |_| {
        _ = receiver.read(&buffer);
        if (receiver.command == null) return receiver.problem.?;
        try receiver.io.sleep(.fromMilliseconds(5), .awake);
    }
    return error.TestUnexpectedResult;
}

test "it says why there is nothing to hear" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    var receiver: Receiver = .init(io, &.{"qubix-no-such-program"});
    receiver.start();
    try std.testing.expectEqual(.missing, receiver.problem.?);
    const cases = [_]struct { [:0]const u8, Problem }{
        .{ "echo 'No supported devices found.' >&2; exit 1", .no_receiver },
        .{ "echo 'usb_open error -3' >&2; echo 'Please fix the device permissions, e.g. by installing the udev rules file rtl-sdr.rules' >&2; exit 1", .no_permission },
        .{ "echo 'usb_claim_interface error -6' >&2; exit 1", .busy },
        .{ "exit 3", .failed },
    };
    for (cases) |case| {
        receiver = .init(io, &.{ "sh", "-c", case[0] });
        receiver.start();
        try std.testing.expectEqual(case[1], try waitForProblem(&receiver));
        // It stays until the next try has worked for a while.
        receiver.tick(retry_ms);
        try std.testing.expect(receiver.command != null);
        try std.testing.expectEqual(case[1], receiver.problem.?);
        receiver.stop();
        try std.testing.expectEqual(null, receiver.problem);
    }
}

test "it reads the output, notices the end and starts again" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    var receiver: Receiver = .init(io, &.{ "sh", "-c", "echo 'Found 1 device(s):' >&2; echo '*8D;'; sleep 0.05" });
    receiver.start();
    var buffer: [16]u8 = undefined;
    var length: usize = 0;
    for (0..1000) |_| {
        length += receiver.read(buffer[length..]);
        if (length >= 5) break;
        try io.sleep(.fromMilliseconds(5), .awake);
    }
    try std.testing.expectEqualStrings("*8D;\n", buffer[0..length]);
    try std.testing.expect(receiver.isListening());
    try std.testing.expectEqual(.lost, try waitForProblem(&receiver));
    receiver.tick(retry_ms - 1);
    try std.testing.expect(receiver.command == null);
    receiver.tick(1);
    try std.testing.expect(receiver.command != null);
    receiver.stop();
    receiver.stop();
    receiver.tick(retry_ms);
    try std.testing.expect(receiver.command == null);
}
