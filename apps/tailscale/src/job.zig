//! Runs a command in the background with a time limit, so that a slow command never holds up
//! the screen. The app looks at `finished` on each tick and reads the output once it is there.

const std = @import("std");

const max_words = 8;
const max_word_bytes = 256;

pub const Outcome = enum {
    /// The command ran; `code` says how it ended.
    exited,
    /// No program has that name.
    missing,
    timed_out,
    /// The command could not run, or wrote more than the buffer holds.
    failed,
};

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
    timeout_ms: u32 = 10_000,
    words: [max_words][]const u8 = undefined,
    word_count: usize = 0,
    word_bytes: [max_word_bytes]u8 = undefined,
    future: ?std.Io.Future(void) = null,
    done: std.atomic.Value(bool) = .init(false),

    pub fn init(io: std.Io, buffer: []u8) Job {
        return .{ .io = io, .buffer = buffer };
    }

    pub fn isRunning(self: *const Job) bool {
        return self.future != null;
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

    fn work(self: *Job) void {
        defer self.done.store(true, .release);
        self.length = 0;
        self.errors_length = 0;
        const result = std.process.run(std.heap.page_allocator, self.io, .{
            .argv = self.words[0..self.word_count],
            .stdout_limit = .limited(self.buffer.len),
            .stderr_limit = .limited(64 * 1024),
            .timeout = .{ .duration = .{ .raw = .fromMilliseconds(self.timeout_ms), .clock = .awake } },
        }) catch |err| {
            self.outcome = switch (err) {
                error.FileNotFound => .missing,
                error.Timeout => .timed_out,
                else => .failed,
            };
            return;
        };
        defer std.heap.page_allocator.free(result.stdout);
        defer std.heap.page_allocator.free(result.stderr);
        self.length = @min(result.stdout.len, self.buffer.len);
        @memcpy(self.buffer[0..self.length], result.stdout[0..self.length]);
        self.errors_length = @min(result.stderr.len, self.errors.len);
        @memcpy(self.errors[0..self.errors_length], result.stderr[0..self.errors_length]);
        self.outcome = .exited;
        self.code = switch (result.term) {
            .exited => |code| code,
            else => 255,
        };
    }

    /// Starts the command. Without a second task it runs here and now, which still keeps its
    /// time limit. Returns false when a command is already running or the words don't fit.
    pub fn start(self: *Job, argv: []const []const u8, timeout_ms: u32) bool {
        if (self.isRunning() or argv.len > max_words) return false;
        var used: usize = 0;
        for (argv, 0..) |word, index| {
            if (used + word.len > max_word_bytes) return false;
            @memcpy(self.word_bytes[used..][0..word.len], word);
            self.words[index] = self.word_bytes[used..][0..word.len];
            used += word.len;
        }
        self.word_count = argv.len;
        self.timeout_ms = timeout_ms;
        self.done.store(false, .release);
        self.future = self.io.concurrent(work, .{self}) catch blk: {
            self.work();
            break :blk .{ .any_future = null, .result = {} };
        };
        return true;
    }

    /// True once, when the command has ended and its output can be read.
    pub fn finished(self: *Job) bool {
        var future = self.future orelse return false;
        if (!self.done.load(.acquire)) return false;
        future.await(self.io);
        self.future = null;
        return true;
    }
};

var test_buffer: [4096]u8 = undefined;

fn waitFor(job: *Job) void {
    while (!job.finished()) std.Io.sleep(job.io, .fromMilliseconds(5), .awake) catch {};
}

test "a missing program is told apart from one that failed" {
    var job: Job = .init(std.testing.io, &test_buffer);
    try std.testing.expect(job.start(&.{"qubix-no-such-program"}, 2000));
    waitFor(&job);
    try std.testing.expectEqual(Outcome.missing, job.outcome);
    try std.testing.expect(!job.isRunning());
}

test "words that don't fit are refused" {
    var job: Job = .init(std.testing.io, &test_buffer);
    const long: [max_word_bytes + 1]u8 = @splat('a');
    try std.testing.expect(!job.start(&.{&long}, 100));
}
