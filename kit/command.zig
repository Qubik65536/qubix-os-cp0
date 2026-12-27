//! Programs that an app runs beside itself, such as arecord, aplay or iw.
//!
//! A `Command` runs while the app reads its output and writes its input a little at a time,
//! on each tick, never waiting: the screen must not stall on a slow program. `stop` ends it.
//! A `Job` runs a command to its end within a time limit and keeps its output, for commands
//! that answer once, such as `iw dev wlan0 scan`. Neither allocates nor starts a thread.
//!
//! The end of a program's output and the end of the program are two events. A program can close its
//! output and go on, so `read` tells the one, and `ended` the other.
//!
//! The program's standard output never goes to the app's own: in the emulator that carries
//! the app's protocol. What is not asked for goes to /dev/null.

const builtin = @import("builtin");
const std = @import("std");

const File = std.Io.File;

/// Windows has no poll for pipes, so a read there waits up to this long for data.
const windows_wait_ms = 1;

/// Windows ends a program at once, and the browser runs none.
const has_signals = switch (builtin.os.tag) {
    .windows, .freestanding, .wasi => false,
    else => true,
};

/// How long a program has to end once it was asked to, before it is killed. The system gives an app
/// that it closes one second, and what the app runs must end within that.
const patience_ms = 700;
/// How long a killed program is waited for. One that waits for the hardware goes only after that.
const killed_ms = 100;

/// How a program ended, or null while it runs: its exit code, or 255 after a signal. The system
/// forgets the program with the first answer, so ask no more after that.
pub fn exitCode(pid: std.process.Child.Id) ?u8 {
    if (!has_signals) return 255;
    const W = std.posix.W;
    var status: c_int = 0;
    if (builtin.os.tag == .linux) {
        const result = std.os.linux.waitpid(pid, &status, W.NOHANG);
        switch (std.os.linux.errno(result)) {
            .SUCCESS => if (result == 0) return null,
            .INTR => return null,
            else => return 255,
        }
    } else {
        const result = std.c.waitpid(pid, &status, W.NOHANG);
        if (result == 0 or (result < 0 and std.c.errno(result) == .INTR)) return null;
        if (result < 0) return 255;
    }
    const bits: u32 = @bitCast(status);
    return if (W.IFEXITED(bits)) W.EXITSTATUS(bits) else 255;
}

/// The programs that nobody waits for any more, or 0. Linux keeps the entry of an ended program until
/// this one asks for it.
var left_behind: [16]std.atomic.Value(i32) = @splat(.init(0));

fn leaveBehind(pid: std.process.Child.Id) void {
    if (!has_signals) return;
    for (&left_behind) |*slot| if (slot.cmpxchgStrong(0, pid, .acq_rel, .monotonic) == null) return;
}

/// Asks for those that have ended meanwhile.
fn clearLeftBehind() void {
    if (!has_signals) return;
    for (&left_behind) |*slot| {
        const pid = slot.load(.monotonic);
        // Another thread may have taken it.
        if (pid == 0 or slot.cmpxchgStrong(pid, 0, .acq_rel, .monotonic) != null) continue;
        if (exitCode(pid) == null) leaveBehind(pid);
    }
}

/// Whether a read from the pipe would return at once: with data, or with its end.
fn isReadable(file: File) bool {
    if (builtin.os.tag == .windows) return true;
    var polled = [_]std.posix.pollfd{.{ .fd = file.handle, .events = std.posix.POLL.IN, .revents = 0 }};
    const count = std.posix.poll(&polled, 0) catch return false;
    return count > 0 and polled[0].revents != 0;
}

/// What the program's end of an input pipe says now.
pub const Room = enum {
    /// The pipe is full: a write would wait until the program reads on.
    full,
    /// There is room for 4 KB on Linux and for 512 bytes on macOS, so a smaller write doesn't wait.
    ready,
    /// The program has closed its end, as when it ended.
    closed,
};

pub fn roomIn(pipe: File) Room {
    if (builtin.os.tag == .windows) return .ready;
    var polled = [_]std.posix.pollfd{.{ .fd = pipe.handle, .events = std.posix.POLL.OUT, .revents = 0 }};
    _ = std.posix.poll(&polled, 0) catch return .full;
    if (polled[0].revents & (std.posix.POLL.ERR | std.posix.POLL.HUP | std.posix.POLL.NVAL) != 0) return .closed;
    return if (polled[0].revents & std.posix.POLL.OUT != 0) .ready else .full;
}

/// How many bytes a pipe holds, asked at the end that writes. Only Linux tells it there.
fn bytesHeld(pipe: File) ?usize {
    if (builtin.os.tag != .linux) return null;
    const linux = std.os.linux;
    var count: c_int = 0;
    if (linux.errno(linux.ioctl(pipe.handle, linux.T.FIONREAD, @intFromPtr(&count))) != .SUCCESS) return null;
    return @intCast(@max(count, 0));
}

/// Reads what a pipe holds now, without waiting. error.EndOfStream once the other side has
/// closed it and everything has been read.
fn readNow(io: std.Io, file: File, buffer: []u8) error{EndOfStream}!usize {
    if (buffer.len == 0 or !isReadable(file)) return 0;
    if (builtin.os.tag == .windows) {
        const timeout: std.Io.Timeout = .{ .duration = .{ .raw = .fromMilliseconds(windows_wait_ms), .clock = .awake } };
        const result = io.operateTimeout(.{ .file_read_streaming = .{ .file = file, .data = &.{buffer} } }, timeout) catch return 0;
        return result.file_read_streaming catch |err| if (err == error.EndOfStream) error.EndOfStream else 0;
    }
    return file.readStreaming(io, &.{buffer}) catch |err| if (err == error.EndOfStream) error.EndOfStream else 0;
}

pub const Command = struct {
    io: std.Io,
    child: std.process.Child,
    /// How it ended, once `ended` or `wait` knows.
    code: u8 = 255,

    pub const Options = struct {
        /// A pipe to the program's standard input, for `write`.
        input: bool = false,
        /// A pipe from its standard output, for `read`.
        output: bool = true,
        /// A pipe from its standard error, for `readErrors`.
        errors: bool = false,
        /// It gets a process group of its own. An app that leaves the front is paused with its group, so only such a program goes
        /// on then, and past the end of the app.
        own_group: bool = false,
    };

    /// Starts a program. error.FileNotFound says that no program has that name, so that the
    /// screen can say what to install.
    pub fn start(io: std.Io, argv: []const []const u8, options: Options) std.process.SpawnError!Command {
        clearLeftBehind();
        return .{
            .io = io,
            .child = try std.process.spawn(io, .{
                .argv = argv,
                .stdin = if (options.input) .pipe else .ignore,
                .stdout = if (options.output) .pipe else .ignore,
                .stderr = if (options.errors) .pipe else .ignore,
                // Windows has no process groups.
                .pgid = if (builtin.os.tag == .windows) null else if (options.own_group) 0 else null,
            }),
        };
    }

    /// Whether the program has not been stopped or waited for.
    pub fn isRunning(self: *const Command) bool {
        return self.child.id != null;
    }

    /// What the program has written to its standard output since the last read, without
    /// waiting. error.EndOfStream once it has closed it, as when it ends.
    pub fn read(self: *Command, buffer: []u8) error{EndOfStream}!usize {
        return readNow(self.io, self.child.stdout orelse return error.EndOfStream, buffer);
    }

    /// The same for its standard error.
    pub fn readErrors(self: *Command, buffer: []u8) error{EndOfStream}!usize {
        return readNow(self.io, self.child.stderr orelse return error.EndOfStream, buffer);
    }

    /// Writes all of `bytes` to the program's standard input. This waits only while the pipe
    /// is full, which a program that reads as it plays, such as aplay, keeps short.
    pub fn write(self: *Command, bytes: []const u8) !void {
        const pipe = self.child.stdin orelse return error.NoInput;
        try pipe.writeStreamingAll(self.io, bytes);
    }

    /// Whether the program's standard input takes more now. Ask before a write that must not
    /// wait, such as to a player that waits for a busy device itself.
    pub fn room(self: *const Command) Room {
        return roomIn(self.child.stdin orelse return .closed);
    }

    /// How many bytes were written that the program hasn't read yet. Null where the system
    /// doesn't tell.
    pub fn unread(self: *const Command) ?usize {
        return bytesHeld(self.child.stdin orelse return null);
    }

    /// Closes the program's standard input, which tells a program such as aplay that the
    /// samples have ended.
    pub fn closeInput(self: *Command) void {
        const pipe = self.child.stdin orelse return;
        pipe.close(self.io);
        self.child.stdin = null;
    }

    fn closePipes(self: *Command) void {
        for ([_]*?File{ &self.child.stdin, &self.child.stdout, &self.child.stderr }) |pipe| {
            if (pipe.*) |open| open.close(self.io);
            pipe.* = null;
        }
    }

    /// How the program ended, or null while it runs: its exit code, or 255 when a signal ended it. This
    /// never waits. It closes the pipes of a program that has ended, so read the output to its end first.
    pub fn ended(self: *Command) ?u8 {
        const id = self.child.id orelse return self.code;
        if (builtin.os.tag == .windows) {
            const no_time: std.os.windows.LARGE_INTEGER = 0;
            if (std.os.windows.ntdll.NtWaitForSingleObject(id, .FALSE, &no_time) != std.os.windows.NTSTATUS.WAIT_0) return null;
            return self.wait();
        }
        self.code = exitCode(id) orelse return null;
        self.child.id = null;
        self.closePipes();
        return self.code;
    }

    /// Lets go of a program that ends by itself, and closes its pipes. Nobody waits for it.
    pub fn leave(self: *Command) void {
        self.closePipes();
        if (self.ended() != null) return;
        // Windows can't ask later, so the program ends there.
        if (!has_signals) return self.child.kill(self.io);
        leaveBehind(self.child.id.?);
        self.child.id = null;
    }

    fn endsWithin(self: *Command, limit_ms: i64) bool {
        const end_ms = std.Io.Clock.awake.now(self.io).toMilliseconds() + limit_ms;
        while (self.ended() == null) {
            if (std.Io.Clock.awake.now(self.io).toMilliseconds() >= end_ms) return false;
            self.io.sleep(.fromMilliseconds(1), .awake) catch {};
        }
        return true;
    }

    /// Closes the pipes and asks the program to end, without waiting. False when it can't be asked, as
    /// it runs as another user.
    fn askToEnd(self: *Command) bool {
        // Before the signal: a program such as ffmpeg looks at that only after its write, and into a
        // full pipe that nobody reads the write never ends.
        self.closePipes();
        const pid = self.child.id orelse return true;
        if (!has_signals) {
            self.child.kill(self.io);
            return true;
        }
        std.posix.kill(pid, .TERM) catch |err| return err != error.PermissionDenied;
        return true;
    }

    /// Kills the program without waiting for it.
    fn killAndLeave(self: *Command) void {
        if (has_signals) if (self.child.id) |pid| std.posix.kill(pid, .KILL) catch {};
        self.leave();
    }

    /// Kills the program, which leaves it no time to put anything back.
    pub fn kill(self: *Command) void {
        self.closePipes();
        const pid = self.child.id orelse return;
        if (!has_signals) return self.child.kill(self.io);
        std.posix.kill(pid, .KILL) catch {};
        if (!self.endsWithin(killed_ms)) self.leave();
    }

    /// Ends the program and closes its pipes. One that doesn't end within `patience_ms` is killed. Doing
    /// it twice is harmless.
    pub fn stop(self: *Command) void {
        if (!self.askToEnd()) return self.leave();
        if (!self.endsWithin(patience_ms)) self.kill();
    }

    /// Waits for the program to end, however long that takes, and returns its exit code: 255 when a
    /// signal ended it. A frame asks `ended` instead, also after the end of the output.
    pub fn wait(self: *Command) u8 {
        if (!self.isRunning()) return self.code;
        self.closeInput();
        const term = self.child.wait(self.io) catch return 255;
        self.code = switch (term) {
            .exited => |code| code,
            else => 255,
        };
        return self.code;
    }
};

/// A command run to its end within a time limit. The app calls `finished` on each tick and
/// reads the output once it says true.
pub const Job = struct {
    io: std.Io,
    /// Holds the command's standard output.
    buffer: []u8,
    length: usize = 0,
    /// The start of the error output, to tell the user why a command failed.
    errors: [160]u8 = undefined,
    errors_length: usize = 0,
    outcome: Outcome = .failed,
    code: u8 = 0,
    command: ?Command = null,
    /// See the same option of a command.
    own_group: bool = false,
    /// When the command is stopped, or killed once it was asked to end, in milliseconds of the awake clock.
    deadline_ms: i64 = 0,
    /// The outcome of a command that was asked to end and hasn't yet.
    given_up: ?Outcome = null,
    has_output: bool = false,
    has_errors: bool = false,
    /// The outcome is known and not yet reported by `finished`.
    is_done: bool = false,

    pub const Outcome = enum {
        /// The command ran; `code` says how it ended.
        exited,
        /// No program has that name.
        missing,
        timed_out,
        /// The command could not run, or wrote more than the buffer holds.
        failed,
    };

    pub fn init(io: std.Io, buffer: []u8) Job {
        return .{ .io = io, .buffer = buffer };
    }

    pub fn isRunning(self: *const Job) bool {
        return self.command != null or self.is_done;
    }

    pub fn output(self: *const Job) []const u8 {
        return self.buffer[0..self.length];
    }

    /// The first line of the error output, or of the output when there is none.
    pub fn reason(self: *const Job) []const u8 {
        const text = if (self.errors_length > 0) self.errors[0..self.errors_length] else self.output();
        const line = text[0 .. std.mem.indexOfScalar(u8, text, '\n') orelse text.len];
        return std.mem.trim(u8, line, " \r\t");
    }

    fn now(self: *const Job) i64 {
        return std.Io.Clock.awake.now(self.io).toMilliseconds();
    }

    /// Starts the command. Returns false when one is already running. A command that can't
    /// start is finished at once, with the outcome that says why.
    pub fn start(self: *Job, argv: []const []const u8, timeout_ms: u32) bool {
        return self.startWith(argv, null, timeout_ms);
    }

    /// The same, and gives the command a short text on its standard input, such as a password, which
    /// others could read among its arguments.
    pub fn startWith(self: *Job, argv: []const []const u8, input: ?[]const u8, timeout_ms: u32) bool {
        if (self.isRunning()) return false;
        self.length = 0;
        self.errors_length = 0;
        self.code = 0;
        self.is_done = false;
        self.given_up = null;
        self.command = Command.start(self.io, argv, .{ .input = input != null, .errors = true, .own_group = self.own_group }) catch |err| {
            self.end(if (err == error.FileNotFound) .missing else .failed);
            return true;
        };
        if (input) |text| {
            // One that has ended without reading it says why itself.
            self.command.?.write(text) catch {};
            self.command.?.closeInput();
        }
        self.has_output = true;
        self.has_errors = true;
        self.deadline_ms = self.now() + timeout_ms;
        return true;
    }

    fn end(self: *Job, outcome: Outcome) void {
        self.command = null;
        self.outcome = outcome;
        self.is_done = true;
    }

    /// Asks the command to end. `finished` looks for that, as a frame must not wait for it.
    fn giveUp(self: *Job, outcome: Outcome) void {
        self.given_up = outcome;
        self.deadline_ms = if (self.command.?.askToEnd()) self.now() + patience_ms else 0;
    }

    /// Reads what the command has written, without waiting.
    fn collect(self: *Job) void {
        const command = if (self.command) |*running| running else return;
        while (self.has_output) {
            if (self.length == self.buffer.len) {
                // More than the buffer holds: the output would be cut, so it is no answer.
                var probe: [1]u8 = undefined;
                const extra = command.read(&probe) catch {
                    self.has_output = false;
                    break;
                };
                if (extra > 0) return self.giveUp(.failed);
                break;
            }
            const count = command.read(self.buffer[self.length..]) catch {
                self.has_output = false;
                break;
            };
            if (count == 0) break;
            self.length += count;
        }
        while (self.has_errors) {
            // Errors past the start are read and dropped, so that the program never waits.
            var spill: [256]u8 = undefined;
            const room = if (self.errors_length < self.errors.len) self.errors[self.errors_length..] else &spill;
            const count = command.readErrors(room) catch {
                self.has_errors = false;
                break;
            };
            if (count == 0) break;
            if (room.ptr != &spill) self.errors_length += count;
        }
    }

    /// True once, when the command has ended and its output can be read.
    pub fn finished(self: *Job) bool {
        if (self.command) |*command| {
            if (self.given_up == null) self.collect();
            const is_late = self.now() >= self.deadline_ms;
            if (self.given_up) |outcome| {
                if (command.ended() != null) self.end(outcome) else if (is_late) {
                    command.killAndLeave();
                    self.end(outcome);
                }
            } else if (if (self.has_output or self.has_errors) null else command.ended()) |code| {
                self.code = code;
                self.end(.exited);
            } else if (is_late) self.giveUp(.timed_out);
        }
        if (!self.is_done) return false;
        self.is_done = false;
        return true;
    }

    /// Stops the command. `finished` then says nothing about it.
    pub fn cancel(self: *Job) void {
        if (self.command) |*command| command.stop();
        self.command = null;
        self.is_done = false;
    }
};

var test_buffer: [64]u8 = undefined;

fn waitFor(job: *Job) void {
    for (0..2000) |_| {
        if (job.finished()) return;
        job.io.sleep(.fromMilliseconds(5), .awake) catch {};
    }
}

test "a missing program is told apart from one that failed" {
    var job: Job = .init(std.testing.io, &test_buffer);
    try std.testing.expect(job.start(&.{"qubix-no-such-program"}, 2000));
    try std.testing.expect(!job.start(&.{"qubix-no-such-program"}, 2000));
    try std.testing.expect(job.finished());
    try std.testing.expectEqual(Job.Outcome.missing, job.outcome);
    try std.testing.expect(!job.isRunning());
    try std.testing.expect(!job.finished());
}

test "a job keeps the output and the exit code" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    var job: Job = .init(std.testing.io, &test_buffer);
    try std.testing.expect(job.start(&.{ "sh", "-c", "printf 'two\\nlines'; echo 'no such thing' >&2; exit 3" }, 5000));
    waitFor(&job);
    try std.testing.expectEqual(Job.Outcome.exited, job.outcome);
    try std.testing.expectEqual(3, job.code);
    try std.testing.expectEqualStrings("two\nlines", job.output());
    try std.testing.expectEqualStrings("no such thing", job.reason());
}

test "a job that takes too long is stopped, and one that says too much fails" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    var job: Job = .init(std.testing.io, &test_buffer);
    try std.testing.expect(job.start(&.{ "sleep", "5" }, 50));
    waitFor(&job);
    try std.testing.expectEqual(Job.Outcome.timed_out, job.outcome);
    try std.testing.expect(job.start(&.{ "sh", "-c", "yes | head -c 1000" }, 5000));
    waitFor(&job);
    try std.testing.expectEqual(Job.Outcome.failed, job.outcome);
}

/// Asks until the job is finished, and gives the longest time that one question took.
fn longestAnswer(job: *Job) !i64 {
    var longest: i64 = 0;
    for (0..2000) |_| {
        const start = job.now();
        const is_finished = job.finished();
        longest = @max(longest, job.now() - start);
        if (is_finished) return longest;
        try job.io.sleep(.fromMilliseconds(5), .awake);
    }
    return error.TestTimedOut;
}

test "a program that closes its output goes on, and its end is another event" {
    if (!has_signals) return error.SkipZigTest;
    var job: Job = .init(std.testing.io, &test_buffer);
    // Its exit code comes later.
    try std.testing.expect(job.start(&.{ "sh", "-c", "echo said; exec >&- 2>&-; sleep 1.5; exit 7" }, 10_000));
    try std.testing.expect(try longestAnswer(&job) < 1000);
    try std.testing.expectEqual(Job.Outcome.exited, job.outcome);
    try std.testing.expectEqual(7, job.code);
    try std.testing.expectEqualStrings("said\n", job.output());
    // The limit holds for it too.
    const start = job.now();
    try std.testing.expect(job.start(&.{ "sh", "-c", "exec >&- 2>&-; exec sleep 5" }, 90));
    try std.testing.expect(try longestAnswer(&job) < 1000);
    try std.testing.expectEqual(Job.Outcome.timed_out, job.outcome);
    try std.testing.expect(job.now() - start < 4000);
    // So does the end of the app, or another choice of the user.
    try std.testing.expect(job.start(&.{ "sh", "-c", "exec >&- 2>&-; exec sleep 5" }, 10_000));
    try std.testing.io.sleep(.fromMilliseconds(50), .awake);
    try std.testing.expect(!job.finished());
    const cancelled = job.now();
    job.cancel();
    try std.testing.expect(job.now() - cancelled < 2000);
    try std.testing.expect(!job.isRunning() and !job.finished());
}

test "a program that ignores the question to end is killed, and holds nobody up for long" {
    if (!has_signals) return error.SkipZigTest;
    const io = std.testing.io;
    const deaf = [_][]const u8{ "sh", "-c", "trap '' TERM; echo ready; exec sleep 9" };
    var job: Job = .init(io, &test_buffer);
    try std.testing.expect(job.start(&deaf, 300));
    const start = job.now();
    try std.testing.expect(try longestAnswer(&job) < 1000);
    try std.testing.expectEqual(Job.Outcome.timed_out, job.outcome);
    try std.testing.expect(job.now() - start < 6000);

    var command: Command = try .start(io, &deaf, .{});
    const pid = command.child.id.?;
    var buffer: [16]u8 = undefined;
    while (try command.read(&buffer) == 0) try io.sleep(.fromMilliseconds(5), .awake);
    const asked = job.now();
    command.stop();
    try std.testing.expect(job.now() - asked < 5000);
    try std.testing.expectEqual(255, command.ended());
    // It was waited for, so the system doesn't know it any more.
    try std.testing.expectError(error.ProcessNotFound, std.posix.kill(pid, .CONT));
}

test "a program that is left ends by itself, and is waited for later" {
    if (!has_signals) return error.SkipZigTest;
    const io = std.testing.io;
    var command: Command = try .start(io, &.{ "sleep", "0.05" }, .{});
    const pid = command.child.id.?;
    command.leave();
    try std.testing.expect(!command.isRunning());
    for (0..1000) |_| {
        try io.sleep(.fromMilliseconds(5), .awake);
        clearLeftBehind();
        for (&left_behind) |*slot| {
            if (slot.load(.monotonic) == pid) break;
        } else break;
    } else return error.TestTimedOut;
    try std.testing.expectError(error.ProcessNotFound, std.posix.kill(pid, .CONT));
}

test "a program that waits to write and doesn't end on the signal is stopped too" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    var command = try Command.start(io, &.{ "sh", "-c", "trap '' TERM; exec yes" }, .{});
    // Time to fill the pipe.
    try io.sleep(.fromMilliseconds(100), .awake);
    command.stop();
    try std.testing.expect(!command.isRunning());
}

test "a command is read without waiting, written to, and stopped" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    var command: Command = try .start(io, &.{"cat"}, .{ .input = true });
    var buffer: [16]u8 = undefined;
    // Nothing has come yet, and reading doesn't wait for it.
    try std.testing.expectEqual(0, try command.read(&buffer));
    try command.write("echo");
    var length: usize = 0;
    for (0..1000) |_| {
        length += try command.read(buffer[length..]);
        if (length == 4) break;
        io.sleep(.fromMilliseconds(2), .awake) catch {};
    }
    try std.testing.expectEqualStrings("echo", buffer[0..length]);
    command.closeInput();
    for (0..1000) |_| {
        _ = command.read(&buffer) catch break;
        io.sleep(.fromMilliseconds(2), .awake) catch {};
    } else return error.TestUnexpectedResult;
    try std.testing.expectEqual(0, command.wait());
    try std.testing.expect(!command.isRunning());
    command.stop();
    try std.testing.expectEqual(0, command.ended());
}

test "a full pipe is told apart from one with room and from a closed one" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    var command: Command = try .start(io, &.{ "sleep", "5" }, .{ .input = true, .output = false });
    try std.testing.expectEqual(Room.ready, command.room());
    try command.write("four");
    if (builtin.os.tag == .linux) try std.testing.expectEqual(4, command.unread());
    const piece: [256]u8 = @splat(0);
    for (0..1000) |_| {
        if (command.room() == .full) break;
        try command.write(&piece);
    } else return error.TestUnexpectedResult;
    command.stop();
    try std.testing.expectEqual(Room.closed, command.room());
    try std.testing.expectEqual(null, command.unread());
}

test "a stopped command can be stopped again" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    var command: Command = try .start(std.testing.io, &.{ "sleep", "5" }, .{ .output = false });
    try std.testing.expect(command.isRunning());
    command.stop();
    command.stop();
    try std.testing.expect(!command.isRunning());
    try std.testing.expectError(error.FileNotFound, Command.start(std.testing.io, &.{"qubix-no-such-program"}, .{}));
}

test "a command reads the text it is given, and its end" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    var job: Job = .init(std.testing.io, &test_buffer);
    try std.testing.expect(job.startWith(&.{"cat"}, "one\ntwo", 5000));
    waitFor(&job);
    try std.testing.expectEqualStrings("one\ntwo", job.output());
}
