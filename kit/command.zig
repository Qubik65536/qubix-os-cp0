//! Programs that an app runs beside itself, such as arecord, aplay or iw.
//!
//! A `Command` runs while the app reads its output and writes its input a little at a time,
//! on each tick, never waiting: the screen must not stall on a slow program. `stop` ends it.
//! A `Job` runs a command to its end within a time limit and keeps its output, for commands
//! that answer once, such as `iw dev wlan0 scan`. Neither allocates nor starts a thread.
//!
//! The program's standard output never goes to the app's own: in the emulator that carries
//! the app's protocol. What is not asked for goes to /dev/null.

const builtin = @import("builtin");
const std = @import("std");

const File = std.Io.File;

/// Windows has no poll for pipes, so a read there waits up to this long for data.
const windows_wait_ms = 1;

/// Whether a read from the pipe would return at once: with data, or with its end.
fn isReadable(file: File) bool {
    if (builtin.os.tag == .windows) return true;
    var polled = [_]std.posix.pollfd{.{ .fd = file.handle, .events = std.posix.POLL.IN, .revents = 0 }};
    const count = std.posix.poll(&polled, 0) catch return false;
    return count > 0 and polled[0].revents != 0;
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

    pub const Options = struct {
        /// A pipe to the program's standard input, for `write`.
        input: bool = false,
        /// A pipe from its standard output, for `read`.
        output: bool = true,
        /// A pipe from its standard error, for `readErrors`.
        errors: bool = false,
    };

    /// Starts a program. error.FileNotFound says that no program has that name, so that the
    /// screen can say what to install.
    pub fn start(io: std.Io, argv: []const []const u8, options: Options) std.process.SpawnError!Command {
        return .{ .io = io, .child = try std.process.spawn(io, .{
            .argv = argv,
            .stdin = if (options.input) .pipe else .ignore,
            .stdout = if (options.output) .pipe else .ignore,
            .stderr = if (options.errors) .pipe else .ignore,
        }) };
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

    /// Closes the program's standard input, which tells a program such as aplay that the
    /// samples have ended.
    pub fn closeInput(self: *Command) void {
        const pipe = self.child.stdin orelse return;
        pipe.close(self.io);
        self.child.stdin = null;
    }

    /// Ends the program at once and closes its pipes. Doing it twice is harmless.
    pub fn stop(self: *Command) void {
        self.closeInput();
        self.child.kill(self.io);
    }

    /// Waits for the program to end, once its output has ended, and returns its exit code:
    /// 255 when a signal ended it.
    pub fn wait(self: *Command) u8 {
        if (!self.isRunning()) return 255;
        self.closeInput();
        const term = self.child.wait(self.io) catch return 255;
        return switch (term) {
            .exited => |code| code,
            else => 255,
        };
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
    /// When the command is stopped, in milliseconds of the awake clock.
    deadline_ms: i64 = 0,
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
        if (self.isRunning()) return false;
        self.length = 0;
        self.errors_length = 0;
        self.code = 0;
        self.is_done = false;
        self.command = Command.start(self.io, argv, .{ .errors = true }) catch |err| {
            self.end(if (err == error.FileNotFound) .missing else .failed);
            return true;
        };
        self.has_output = true;
        self.has_errors = true;
        self.deadline_ms = self.now() + timeout_ms;
        return true;
    }

    fn end(self: *Job, outcome: Outcome) void {
        if (self.command) |*command| {
            if (outcome == .exited) self.code = command.wait() else command.stop();
        }
        self.command = null;
        self.outcome = outcome;
        self.is_done = true;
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
                if (extra > 0) return self.end(.failed);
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
        if (self.command != null) {
            self.collect();
            if (self.command != null) {
                if (!self.has_output and !self.has_errors) {
                    self.end(.exited);
                } else if (self.now() >= self.deadline_ms) self.end(.timed_out);
            }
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
