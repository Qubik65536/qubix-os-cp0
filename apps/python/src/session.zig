//! A running interpreter behind the interactive prompt: it starts the program on a
//! pseudoterminal, sends entries, reads the answers into the transcript and follows its
//! state. Tests use a fake interpreter in its place.

const std = @import("std");
const dialects = @import("dialect.zig");
const ptys = @import("pty.zig");
const transcript = @import("transcript.zig");

const Dialect = dialects.Dialect;
const Transcript = transcript.Transcript;

/// The size the interpreter is told: what fits on the screen.
pub const size: ptys.Size = .{ .columns = 39, .rows = 7 };

pub const State = enum {
    /// Started, until its first prompt.
    starting,
    /// Waiting for an entry.
    ready,
    /// Waiting for the next line of an entry.
    more,
    /// Working on an entry.
    busy,
    ended,
};

/// A small interpreter in the app itself, for the tests: it answers at once, as Python would
/// with the marks of dialect.zig. "loop" runs until Ctrl+C, "bad" fails, a line ending in :
/// starts a block that an empty line ends, "ask" waits for a line of input, and "quit" ends.
pub const Fake = struct {
    output: [8192]u8 = undefined,
    len: usize = 0,
    looping: bool = false,
    asking: bool = false,
    in_block: bool = false,
    exited: bool = false,
    pending: [1024]u8 = undefined,
    pending_len: usize = 0,

    fn say(self: *Fake, text: []const u8) void {
        const length = @min(text.len, self.output.len - self.len);
        @memcpy(self.output[self.len..][0..length], text[0..length]);
        self.len += length;
    }

    fn answer(self: *Fake, line: []const u8) void {
        if (self.exited) return;
        if (self.looping) return;
        if (self.asking) {
            self.asking = false;
            self.say("got ");
            self.say(line);
            self.say("\r\n" ++ transcript.ready_mark);
        } else if (self.in_block) {
            if (line.len == 0) {
                self.in_block = false;
                self.say("block\r\n" ++ transcript.ready_mark);
            } else self.say(transcript.more_mark);
        } else if (std.mem.eql(u8, line, "loop")) {
            self.looping = true;
        } else if (std.mem.eql(u8, line, "ask")) {
            self.asking = true;
        } else if (std.mem.eql(u8, line, "quit")) {
            self.exited = true;
        } else if (std.mem.eql(u8, line, "bad")) {
            self.say("\x0eError: bad\r\n\x0f" ++ transcript.ready_mark);
        } else if (std.mem.endsWith(u8, line, ":")) {
            self.in_block = true;
            self.say(transcript.more_mark);
        } else {
            self.say("= ");
            self.say(line);
            self.say("\r\n" ++ transcript.ready_mark);
        }
    }

    pub fn start(self: *Fake) void {
        self.* = .{};
        self.say("Fake 1.0\r\n" ++ transcript.ready_mark);
    }

    fn write(self: *Fake, bytes: []const u8) void {
        for (bytes) |byte| {
            if (byte == '\n') {
                self.answer(self.pending[0..self.pending_len]);
                self.pending_len = 0;
            } else if (self.pending_len < self.pending.len) {
                self.pending[self.pending_len] = byte;
                self.pending_len += 1;
            }
        }
    }

    fn read(self: *Fake, buffer: []u8) ptys.Read {
        if (self.len == 0) return if (self.exited) .closed else .empty;
        const length = @min(buffer.len, self.len);
        @memcpy(buffer[0..length], self.output[0..length]);
        std.mem.copyForwards(u8, self.output[0 .. self.len - length], self.output[length..self.len]);
        self.len -= length;
        return .{ .data = length };
    }

    fn interrupt(self: *Fake) void {
        self.looping = false;
        self.asking = false;
        self.in_block = false;
        self.pending_len = 0;
        self.say("\x0e\r\nKeyboardInterrupt\r\n\x0f" ++ transcript.ready_mark);
    }
};

const Backend = union(enum) { none, pty: ptys.Pty, fake: *Fake };

// Too large for the stack: the environment and arguments of the interpreter.
var command_memory: [64 * 1024]u8 = undefined;
var read_buffer: [4096]u8 = undefined;

/// Hands what the reader finds to the session and its transcript.
const Sink = struct {
    session: *Session,
    lines: *Transcript,

    pub fn line(self: Sink, text: []const u8, is_failure: bool) void {
        const session = self.session;
        if (session.state == .starting) return self.lines.add(.notice, text);
        var kind: transcript.Kind = if (is_failure) .failure else .output;
        if (session.dialect.is_failure) |check| {
            if (check(&session.in_failure, text)) kind = .failure;
        }
        self.lines.add(kind, text);
    }

    pub fn event(self: Sink, found: transcript.Event) void {
        const session = self.session;
        switch (found) {
            .ready => {
                // What the interpreter printed as it started, such as its banner, isn't shown.
                if (session.state == .starting) self.lines.clear();
                session.state = .ready;
                session.in_failure = false;
            },
            .more => session.state = .more,
            .succeeded => {},
            .failed => self.lines.markFailures(session.entry_start),
        }
    }
};

pub const Session = struct {
    dialect: Dialect,
    reader: transcript.Reader = .{},
    backend: Backend = .none,
    state: State = .ended,
    exit: ?ptys.Exit = null,
    /// The number of the first line of the running entry's answer, for evcxr's failed mark.
    entry_start: u64 = 0,
    /// Whether OCaml's output is inside an error.
    in_failure: bool = false,
    /// Whether the setup has gone to the interpreter. It goes once the interpreter has
    /// written something: what is typed before it has opened its terminal can be lost.
    setup_sent: bool = false,

    fn begin(dialect: Dialect, backend: Backend) Session {
        return .{ .dialect = dialect, .reader = .{ .options = dialect.reader }, .backend = backend, .state = .starting };
    }

    fn write(self: *Session, bytes: []const u8) void {
        switch (self.backend) {
            .none => {},
            .pty => |*pty| pty.write(bytes),
            .fake => |fake| fake.write(bytes),
        }
    }

    /// Starts the interpreter in `folder`, with the app's environment.
    pub fn start(dialect: Dialect, environment: *const std.process.Environ.Map, folder: ?[]const u8) !Session {
        var memory: std.heap.FixedBufferAllocator = .init(&command_memory);
        const arena = memory.allocator();
        const arguments = try arena.alloc([]const u8, 1 + dialect.arguments.len);
        arguments[0] = @tagName(dialect.tool);
        @memcpy(arguments[1..], dialect.arguments);
        const command: ptys.Command = try .prepare(arena, environment, arguments, dialect.variables, folder);
        return begin(dialect, .{ .pty = try ptys.Pty.start(command, size) });
    }

    pub fn startFake(dialect: Dialect, fake: *Fake) Session {
        fake.start();
        return begin(dialect, .{ .fake = fake });
    }

    /// A session in a state, with nothing behind it: for documentation snapshots.
    pub fn showing(dialect: Dialect, state: State) Session {
        var session = begin(dialect, .none);
        session.state = state;
        return session;
    }

    /// Sends an entry, or a line of one, and waits for the answer. `answer_start` is the
    /// number of the transcript's next line.
    pub fn send(self: *Session, text: []const u8, answer_start: u64) void {
        self.reader.expectEcho(text);
        self.write(text);
        self.write("\n");
        self.entry_start = answer_start;
        self.state = .busy;
    }

    /// Sends a line to a running entry, such as an answer to Python's input().
    pub fn sendInput(self: *Session, text: []const u8) void {
        self.reader.expectEcho(text);
        self.write(text);
        self.write("\n");
    }

    /// Ctrl+C: SIGINT to the interpreter and what it started.
    pub fn interrupt(self: *Session) void {
        switch (self.backend) {
            .none => {},
            .pty => |*pty| pty.interrupt(),
            .fake => |fake| fake.interrupt(),
        }
    }

    pub fn isRunning(self: *const Session) bool {
        return self.backend != .none;
    }

    /// Stops the interpreter, if it still runs, and collects it.
    pub fn end(self: *Session) void {
        switch (self.backend) {
            .none, .fake => {},
            .pty => |*pty| {
                pty.end();
                self.exit = pty.exit;
            },
        }
        self.backend = .none;
        if (self.state != .ended) self.state = .ended;
    }

    fn readSome(self: *Session, buffer: []u8) ptys.Read {
        return switch (self.backend) {
            .none => .closed,
            .pty => |*pty| pty.read(buffer),
            .fake => |fake| fake.read(buffer),
        };
    }

    fn hasExited(self: *Session) bool {
        return switch (self.backend) {
            .none => true,
            .pty => |*pty| pty.hasExited(),
            .fake => |fake| fake.exited,
        };
    }

    /// Says in the transcript how the interpreter ended.
    fn noteEnd(self: *Session, lines: *Transcript) void {
        var buffer: [64]u8 = undefined;
        const name = @tagName(self.dialect.tool);
        const text = switch (self.exit orelse .unknown) {
            .code => |code| if (code == 0)
                std.fmt.bufPrint(&buffer, "{s} has ended.", .{name})
            else
                std.fmt.bufPrint(&buffer, "{s} has ended with status {d}.", .{ name, code }),
            .signal => |signal| std.fmt.bufPrint(&buffer, "{s} was stopped by signal {d}.", .{ name, signal }),
            .unknown => std.fmt.bufPrint(&buffer, "{s} has ended.", .{name}),
        } catch unreachable;
        lines.add(.notice, text);
    }

    /// Reads what the interpreter wrote into the transcript, without waiting. Returns
    /// whether anything came, or the interpreter ended.
    pub fn poll(self: *Session, lines: *Transcript) bool {
        if (self.backend == .none) return false;
        const sink: Sink = .{ .session = self, .lines = lines };
        var changed = false;
        var closed = false;
        // A limit, so that a flood of output can't keep the app from drawing.
        for (0..64) |_| switch (self.readSome(&read_buffer)) {
            .data => |length| {
                if (!self.setup_sent) {
                    self.setup_sent = true;
                    self.write(self.dialect.setup);
                }
                self.reader.feed(read_buffer[0..length], sink);
                changed = true;
            },
            .empty => break,
            .closed => {
                closed = true;
                break;
            },
        };
        if (!closed and !self.hasExited()) return changed;
        // What is left after the last newline, such as an error without one.
        if (self.reader.partial_len > 0) self.reader.feed("\n", sink);
        self.end();
        self.noteEnd(lines);
        return true;
    }
};

// Too large for the stack.
var test_transcript: Transcript = .{};
var test_fake: Fake = .{};

fn expectLast(lines: *const Transcript, kind: transcript.Kind, text: []const u8) !void {
    const line = lines.get(lines.count - 1);
    try std.testing.expectEqualStrings(text, line.slice());
    try std.testing.expectEqual(kind, line.kind);
}

test "a session follows the fake interpreter through entries, blocks, input and Ctrl+C" {
    const lines = &test_transcript;
    lines.* = .{};
    var session: Session = .startFake(dialects.of(.python), &test_fake);
    try std.testing.expectEqual(State.starting, session.state);
    _ = session.poll(lines);
    // The banner is gone with the first prompt.
    try std.testing.expectEqual(State.ready, session.state);
    try std.testing.expectEqual(0, lines.count);

    session.send("1 + 1", lines.added);
    try std.testing.expectEqual(State.busy, session.state);
    _ = session.poll(lines);
    try expectLast(lines, .output, "= 1 + 1");
    try std.testing.expectEqual(State.ready, session.state);

    session.send("bad", lines.added);
    _ = session.poll(lines);
    try expectLast(lines, .failure, "Error: bad");

    session.send("def f():", lines.added);
    _ = session.poll(lines);
    try std.testing.expectEqual(State.more, session.state);
    session.send("", lines.added);
    _ = session.poll(lines);
    try expectLast(lines, .output, "block");

    session.send("ask", lines.added);
    _ = session.poll(lines);
    try std.testing.expectEqual(State.busy, session.state);
    session.sendInput("yes");
    _ = session.poll(lines);
    try expectLast(lines, .output, "got yes");

    session.send("loop", lines.added);
    try std.testing.expect(!session.poll(lines));
    try std.testing.expectEqual(State.busy, session.state);
    session.interrupt();
    _ = session.poll(lines);
    try expectLast(lines, .failure, "KeyboardInterrupt");
    try std.testing.expectEqual(State.ready, session.state);

    session.send("quit", lines.added);
    try std.testing.expect(session.poll(lines));
    try std.testing.expectEqual(State.ended, session.state);
    try expectLast(lines, .notice, "python3 has ended.");
}

test "evcxr's failed mark turns the entry's output into failures" {
    const lines = &test_transcript;
    lines.* = .{};
    var session: Session = .showing(dialects.of(.rust), .starting);
    const sink: Sink = .{ .session = &session, .lines = lines };
    session.reader.feed("Welcome to evcxr.\r\n\x1b[33m>> \x1b[0m", sink);
    try std.testing.expectEqual(State.ready, session.state);
    try std.testing.expectEqual(0, lines.count);
    lines.add(.entry, "undefined + 1");
    session.state = .busy;
    session.entry_start = lines.added;
    session.reader.feed("[E0425] Error: cannot find value\r\n\xc2\x92\x1b[33m>> \x1b[0m", sink);
    try expectLast(lines, .failure, "[E0425] Error: cannot find value");
    try std.testing.expectEqual(transcript.Kind.entry, lines.get(0).kind);
    try std.testing.expectEqual(State.ready, session.state);
}
