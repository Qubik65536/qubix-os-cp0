//! Runs a program that receives with a USB receiver of the RTL2832U kind, such as rtl_adsb from the
//! Debian package rtl-sdr, and reads what it writes without waiting. It tells apart why there is
//! nothing to hear: no program, no receiver, no permission, or another program that has it. After
//! any of those it tries again by itself, so plugging the receiver in is enough.
//!
//!     var receiver: kit.rtl_sdr.Receiver = .init(io, &.{ "rtl_adsb", "-S" });
//!     receiver.start();
//!     on each tick: receiver.tick(elapsed_ms); const count = receiver.read(&buffer);
//!
//! A receiver has one user at a time. With `share`, the app that came to the front last has it: it
//! writes its name to ~/.local/state/qubix/usb-receiver, the one that had the receiver sees that and
//! lets go, and goes on once the name is gone.

const builtin = @import("builtin");
const std = @import("std");
const Command = @import("command.zig").Command;
const hardware = @import("hardware.zig");
const paths = @import("paths.zig");

const Map = std.process.Environ.Map;

/// How long after a problem it tries again.
const retry_ms = 5000;
/// A program that runs this long without an error has the receiver.
const settled_ms = 2000;
/// The last errors that are kept, to tell what went wrong.
const max_errors = 1024;
/// How often a running app looks whether another one wants the receiver, and how long that one waits
/// before it starts.
const look_ms = 250;
const hand_over_ms = 1200;
/// How long a program has to end, also after it has closed its output, less than the system gives an
/// app that it closes, and how often it is asked.
const patience_ms = 700;
const ask_again_ms = 100;
const max_name = 32;
const has_signals = builtin.os.tag != .windows and builtin.os.tag != .freestanding;

pub const Problem = enum {
    /// The program isn't installed.
    missing,
    no_receiver,
    no_permission,
    /// Another program or a driver of the kernel has it.
    busy,
    /// Another app of Qubix has it, see `share`.
    taken,
    /// It worked, and then the program ended, as when the receiver was pulled out.
    lost,
    failed,

    /// One line for the screen.
    pub fn message(self: Problem) []const u8 {
        return switch (self) {
            .missing => "rtl-sdr isn't installed.",
            .no_receiver => "There is no USB receiver.",
            .no_permission => "The receiver may not be used.",
            .busy => "The receiver is in use.",
            .taken => "Another app has the receiver.",
            .lost => "The receiver is gone.",
            .failed => "The receiver doesn't start.",
        };
    }

    /// What to do. The app names the band that its antenna is for, such as "1090 MHz".
    pub fn advice(self: Problem, comptime band: []const u8) []const u8 {
        return switch (self) {
            .missing => "In Terminal: sudo apt install rtl-sdr. It takes under 1 MB.",
            .no_receiver => "Plug an RTL-SDR Blog V3 (RTL2832U) with an antenna for " ++ band ++ " into the left USB-A port. Set the side switch to Host. Radio's guide has a budget and a newer choice.",
            .no_permission => "In Terminal: sudo usermod -aG plugdev $USER. Then restart the device.",
            .busy => "Close the other program that uses it. If there is none, unplug the receiver and plug it in again.",
            .taken => "The app that came to the front last has it. This one goes on when that one lets go.",
            .lost => "Is it still plugged in? It starts again by itself. If it often drops out, use a powered USB hub.",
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
        // setpriv, which an app can put before the program, starts also without it.
        .{ "failed to execute", .missing },
    };
    for (signs) |sign| if (std.mem.indexOf(u8, errors, sign[0]) != null) return sign[1];
    return null;
}

/// Whether an app may start the program: on the device, or when this variable names a stand-in for it.
pub fn mayStart(environment: *const Map, stand_in: []const u8) bool {
    const program = environment.get(stand_in) orelse "";
    return hardware.mayUse(environment) or program.len > 0;
}

pub const Receiver = struct {
    io: std.Io,
    /// The program and its arguments, which must outlive this.
    argv: []const []const u8,
    command: ?Command = null,
    /// Counts the starts of the program. What two of them wrote never belongs together.
    starts: u32 = 0,
    problem: ?Problem = null,
    is_wanted: bool = false,
    has_data: bool = false,
    running_ms: u32 = 0,
    /// For how long the output of a program that hasn't ended has been closed.
    closed_ms: ?u32 = null,
    retry_left_ms: u32 = 0,
    errors: [max_errors]u8 = undefined,
    errors_length: usize = 0,
    /// The name of this app for the others, or nothing without `share`.
    name: []const u8 = "",
    claim_buffer: [std.Io.Dir.max_path_bytes]u8 = undefined,
    claim_length: usize = 0,
    since_look_ms: u32 = 0,
    other_buffer: [max_name]u8 = undefined,
    other_length: usize = 0,

    pub fn init(io: std.Io, argv: []const []const u8) Receiver {
        return .{ .io = io, .argv = argv };
    }

    /// Shares the receiver with the other apps of Qubix. The name is this app's, and must outlive this.
    pub fn share(self: *Receiver, environment: *const Map, name: []const u8) void {
        self.name = name;
        self.claim_length = (paths.state(environment, "usb-receiver", &self.claim_buffer) orelse return).len;
    }

    /// The other app that had the receiver when this one asked for it, or that has it now.
    pub fn other(self: *const Receiver) ?[]const u8 {
        return if (self.other_length > 0) self.other_buffer[0..self.other_length] else null;
    }

    /// Who wants the receiver.
    fn claimant(self: *const Receiver, buffer: *[max_name]u8) ?[]const u8 {
        if (self.claim_length == 0 or builtin.os.tag == .freestanding) return null;
        const text = paths.readFile(self.io, .cwd(), self.claim_buffer[0..self.claim_length], buffer) catch return null;
        const name = std.mem.trim(u8, text, " \r\n");
        return if (name.len > 0) name else null;
    }

    fn remember(self: *Receiver, name: []const u8) void {
        @memcpy(self.other_buffer[0..name.len], name);
        self.other_length = name.len;
    }

    fn claim(self: *Receiver) void {
        self.other_length = 0;
        if (self.claim_length == 0 or builtin.os.tag == .freestanding) return;
        var buffer: [max_name]u8 = undefined;
        if (self.claimant(&buffer)) |name| if (!std.mem.eql(u8, name, self.name)) self.remember(name);
        const path = self.claim_buffer[0..self.claim_length];
        paths.replaceFile(self.io, path, self.name) catch |err| std.log.info("can't ask for the receiver: {t}", .{err});
    }

    fn unclaim(self: *Receiver) void {
        var buffer: [max_name]u8 = undefined;
        const name = self.claimant(&buffer) orelse return;
        if (std.mem.eql(u8, name, self.name)) std.Io.Dir.cwd().deleteFile(self.io, self.claim_buffer[0..self.claim_length]) catch {};
    }

    /// Reads and drops what the program still writes, so that it can end.
    fn drain(command: *Command) void {
        var buffer: [4096]u8 = undefined;
        for (0..256) |_| if ((command.read(&buffer) catch return) == 0) return;
    }

    /// Ends the program and waits for it, so that the receiver is free afterwards. It is asked more
    /// than once: rtl_tcp takes the first signal for the end of its connection and listens again. It
    /// is killed only if it doesn't end, as that leaves the receiver switched on and warm.
    fn halt(self: *Receiver) void {
        const command = if (self.command) |*running| running else return;
        defer self.command = null;
        if (!has_signals) return command.stop();
        const pid = command.child.id orelse return command.stop();
        var waited: u32 = 0;
        while (waited < patience_ms) : (waited += 10) {
            if (waited % ask_again_ms == 0) std.posix.kill(pid, .TERM) catch break;
            drain(command);
            if (command.ended() != null) return;
            self.io.sleep(.fromMilliseconds(10), .awake) catch break;
        }
        command.kill();
    }

    /// Looks whether another app wants the receiver, or has let go of it.
    fn look(self: *Receiver, elapsed_ms: u32) void {
        self.since_look_ms +|= elapsed_ms;
        if (self.claim_length == 0 or self.since_look_ms < look_ms) return;
        self.since_look_ms = 0;
        var buffer: [max_name]u8 = undefined;
        const name = self.claimant(&buffer);
        if (name == null or std.mem.eql(u8, name.?, self.name)) {
            if (self.problem != .taken) return;
            self.problem = null;
            self.claim();
            return self.launch();
        }
        self.remember(name.?);
        self.halt();
        self.problem = .taken;
    }

    fn launch(self: *Receiver) void {
        self.errors_length = 0;
        self.running_ms = 0;
        self.closed_ms = null;
        self.has_data = false;
        self.starts +%= 1;
        if (builtin.os.tag == .freestanding) return;
        self.command = Command.start(self.io, self.argv, .{ .errors = true }) catch |err| {
            self.problem = if (err == error.FileNotFound) .missing else .failed;
            self.retry_left_ms = retry_ms;
            return;
        };
    }

    /// Starts the program. Another app that has the receiver gets a moment to let go of it.
    pub fn start(self: *Receiver) void {
        if (self.is_wanted and self.problem != .taken) return;
        self.is_wanted = true;
        self.problem = null;
        self.since_look_ms = 0;
        self.claim();
        if (self.other() == null) return self.launch();
        self.retry_left_ms = hand_over_ms;
    }

    /// Ends the program and lets go of the receiver.
    pub fn stop(self: *Receiver) void {
        if (!self.is_wanted) return;
        self.is_wanted = false;
        self.problem = null;
        self.halt();
        self.unclaim();
    }

    /// Ends a program that goes on although the receiver has a problem, and tries again later, as after
    /// one that ended by itself.
    pub fn fail(self: *Receiver, problem: Problem) void {
        self.halt();
        self.problem = problem;
        self.retry_left_ms = retry_ms;
    }

    /// The program runs and nothing has gone wrong with it.
    pub fn isListening(self: *const Receiver) bool {
        return self.command != null and self.problem == null;
    }

    /// The program has closed its output, and so has ended by itself or is about to: finds out why.
    fn end(self: *Receiver) void {
        const command = if (self.command) |*running| running else return;
        self.collectErrors();
        const code = command.ended() orelse {
            if (self.closed_ms == null) self.closed_ms = 0;
            return;
        };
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

    /// A program that has closed its output and goes on gives nothing more. It is asked to end, and killed
    /// after as much time again. `read` then notices the end.
    fn hurry(self: *Receiver, elapsed_ms: u32) void {
        const closed_ms = &(self.closed_ms orelse return);
        closed_ms.* +|= elapsed_ms;
        if (!has_signals or closed_ms.* < patience_ms) return;
        std.posix.kill(self.command.?.child.id orelse return, if (closed_ms.* < 2 * patience_ms) .TERM else .KILL) catch {};
    }

    pub fn tick(self: *Receiver, elapsed_ms: u32) void {
        if (!self.is_wanted) return;
        self.look(elapsed_ms);
        if (self.problem == .taken) return;
        if (self.command == null) {
            self.retry_left_ms -|= elapsed_ms;
            // The problem stays until the program has the receiver, so the screen doesn't flicker.
            if (self.retry_left_ms == 0) self.launch();
            return;
        }
        self.running_ms +|= elapsed_ms;
        self.collectErrors();
        self.hurry(elapsed_ms);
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

test "an emulator starts only a stand-in" {
    var environment: Map = .init(std.testing.allocator);
    defer environment.deinit();
    try std.testing.expect(mayStart(&environment, "QUBIX_RTL_TCP"));
    try environment.put("QUBIX_FRAMEBUFFER", "frame");
    try environment.put("QUBIX_RTL_TCP", "");
    try std.testing.expect(!mayStart(&environment, "QUBIX_RTL_TCP"));
    try environment.put("QUBIX_RTL_TCP", "./rtl_tcp");
    try std.testing.expect(mayStart(&environment, "QUBIX_RTL_TCP"));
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

test "a program that closes its output and goes on holds up no frame, and is ended" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    // The second one doesn't hear the question.
    for ([_][:0]const u8{ "exec >&- 2>&-; exec sleep 9", "trap '' TERM; exec >&- 2>&-; exec sleep 9" }) |script| {
        var receiver: Receiver = .init(io, &.{ "sh", "-c", script });
        receiver.start();
        var buffer: [16]u8 = undefined;
        for (0..1000) |_| {
            const start = std.Io.Clock.awake.now(io).toMilliseconds();
            receiver.tick(20);
            _ = receiver.read(&buffer);
            try std.testing.expect(std.Io.Clock.awake.now(io).toMilliseconds() - start < 1000);
            if (receiver.command == null) break;
            try io.sleep(.fromMilliseconds(5), .awake);
        } else return error.TestTimedOut;
        try std.testing.expect(receiver.problem != null);
        // Letting go of it takes no longer than a second either.
        receiver.start();
        receiver.stop();
        receiver.start();
        try io.sleep(.fromMilliseconds(100), .awake);
        const start = std.Io.Clock.awake.now(io).toMilliseconds();
        receiver.stop();
        try std.testing.expect(std.Io.Clock.awake.now(io).toMilliseconds() - start < 5000);
    }
}

test "the app that asked last has the receiver, and the other goes on after it" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var home: [std.Io.Dir.max_path_bytes]u8 = undefined;
    const length = try directory.dir.realPath(io, &home);
    var environment: Map = .init(std.testing.allocator);
    defer environment.deinit();
    try environment.put("QUBIX_HOME", home[0..length]);
    var music: Receiver = .init(io, &.{ "sleep", "5" });
    var planes: Receiver = .init(io, &.{ "sleep", "5" });
    music.share(&environment, "music");
    planes.share(&environment, "planes");
    music.start();
    try std.testing.expect(music.command != null and music.other() == null);
    planes.start();
    try std.testing.expectEqualStrings("music", planes.other().?);
    // It waits until the first one has let go.
    try std.testing.expect(planes.command == null and planes.problem == null);
    music.tick(look_ms);
    try std.testing.expect(music.command == null);
    try std.testing.expectEqual(.taken, music.problem.?);
    try std.testing.expectEqualStrings("planes", music.other().?);
    planes.tick(hand_over_ms);
    try std.testing.expect(planes.command != null);
    music.tick(60_000);
    try std.testing.expect(music.command == null);
    planes.stop();
    music.tick(look_ms);
    try std.testing.expect(music.command != null and music.problem == null);
    // An app that comes back to the front asks again.
    planes.start();
    music.tick(look_ms);
    music.start();
    try std.testing.expect(music.problem == null);
    planes.tick(look_ms);
    try std.testing.expectEqual(.taken, planes.problem.?);
    music.stop();
    planes.stop();
    var buffer: [max_name]u8 = undefined;
    try std.testing.expectEqual(null, music.claimant(&buffer));
    // A pipe in the place of the file holds nothing up, and the next app that asks takes its place.
    var pipes: paths.TestPipes = try .make(io, &.{music.claim_buffer[0..music.claim_length]});
    const nobody = music.claimant(&buffer);
    music.claim();
    try pipes.expectNoWait();
    try std.testing.expectEqual(null, nobody);
    try std.testing.expectEqualStrings("music", music.claimant(&buffer).?);
}

test "a program that needs a second signal ends, and one that works without the receiver is ended" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    // It leaves a file when it ends by itself. Killed, it would leave none.
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var path_buffer: [128]u8 = undefined;
    const path = try std.fmt.bufPrint(&path_buffer, ".zig-cache/tmp/{s}/ended", .{directory.sub_path});
    var receiver: Receiver = .init(io, &.{ "sh", "-c", "n=0; trap 'n=$((n+1)); [ $n -ge 2 ] && : > \"$1\" && exit 0' TERM; echo ready; while :; do sleep 0.01; done", "sh", path });
    receiver.start();
    var buffer: [16]u8 = undefined;
    for (0..1000) |_| {
        if (receiver.read(&buffer) > 0) break;
        try io.sleep(.fromMilliseconds(5), .awake);
    }
    receiver.fail(.lost);
    _ = try directory.dir.statFile(io, "ended", .{});
    try std.testing.expect(receiver.command == null);
    receiver.tick(retry_ms);
    try std.testing.expect(receiver.command != null);
    receiver.stop();
}
