//! A running interpreter behind the interactive prompt, or a program run from a file for the
//! output screen: it starts the program on a pseudoterminal, sends entries or lines of input,
//! reads the answers into the transcript and follows its state. Tests use a fake in its place.

const std = @import("std");
const dialects = @import("dialect.zig");
const line_editor = @import("line_editor.zig");
const ptys = @import("pty.zig");
const transcript = @import("transcript.zig");

const Dialect = dialects.Dialect;
const Transcript = transcript.Transcript;

/// The size the interpreter is told: what fits on the screen.
pub const size: ptys.Size = .{ .columns = transcript.columns, .rows = 7 };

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
/// with the marks of dialect.zig, or as yaegi would with its plain prompts. "loop" runs until
/// Ctrl+C, which ends the interpreter as it ends yaegi, "bad" fails, a line ending in : or {
/// starts a block that an empty line or } ends, "ask Name? " asks that and waits for a line,
/// "print" prints hi without a newline, "quit" ends, and anything else is echoed back after
/// "= ".
///
/// As a program run from a file, it asks "Name? ", greets the line it gets and ends with
/// status 0; Ctrl+C ends it with status 130, as SIGINT ends a shell's program.
pub const Fake = struct {
    output: [8192]u8 = undefined,
    len: usize = 0,
    /// Prints yaegi's prompts and errors instead of the marks.
    plain: bool = false,
    /// Ctrl+C ends it, as SIGINT ends yaegi.
    interrupt_ends: bool = false,
    looping: bool = false,
    asking: bool = false,
    in_block: bool = false,
    exited: bool = false,
    /// A program run from a file, not an interpreter.
    program: bool = false,
    /// Goes on after Ctrl+C, as a program that handles SIGINT may.
    ignores_interrupt: bool = false,
    /// What it prints as it ends, right when the session asks whether it has ended.
    last_words: ?[]const u8 = null,
    exit_code: u8 = 0,
    pending: [1024]u8 = undefined,
    pending_len: usize = 0,

    fn say(self: *Fake, text: []const u8) void {
        const length = @min(text.len, self.output.len - self.len);
        @memcpy(self.output[self.len..][0..length], text[0..length]);
        self.len += length;
    }

    fn ready(self: *Fake) void {
        self.say(if (self.plain) "> " else transcript.ready_mark);
    }

    fn more(self: *Fake) void {
        self.say(if (self.plain) ". " else transcript.more_mark);
    }

    fn answer(self: *Fake, line: []const u8) void {
        if (self.exited) return;
        if (self.program) {
            self.say("Hello ");
            self.say(line);
            self.say("\r\n");
            self.exited = true;
            return;
        }
        if (self.looping) return;
        if (self.asking) {
            self.asking = false;
            self.say("got ");
            self.say(line);
            self.say("\r\n");
            self.ready();
        } else if (self.in_block) {
            if (line.len == 0 or std.mem.eql(u8, line, "}")) {
                self.in_block = false;
                self.say("block\r\n");
                self.ready();
            } else self.more();
        } else if (std.mem.eql(u8, line, "loop")) {
            self.looping = true;
        } else if (std.mem.startsWith(u8, line, "ask")) {
            self.asking = true;
            // The question, printed without ending its line, as input() does.
            self.say(std.mem.trimStart(u8, line["ask".len..], " "));
        } else if (std.mem.eql(u8, line, "quit")) {
            self.exited = true;
        } else if (std.mem.eql(u8, line, "print")) {
            // No newline after it.
            self.say("hi");
            self.ready();
        } else if (std.mem.eql(u8, line, "bad")) {
            self.say(if (self.plain) "eval:1:1: bad\r\n" else "\x0eError: bad\r\n\x0f");
            self.ready();
        } else if (std.mem.endsWith(u8, line, ":") or std.mem.endsWith(u8, line, "{")) {
            self.in_block = true;
            self.more();
        } else {
            self.say("= ");
            self.say(line);
            self.say("\r\n");
            self.ready();
        }
    }

    pub fn start(self: *Fake, dialect: Dialect) void {
        self.* = .{ .plain = dialect.plain_prompts != null, .interrupt_ends = dialect.interrupt_ends };
        self.say("Fake 1.0\r\n");
        self.ready();
    }

    pub fn startProgram(self: *Fake) void {
        self.* = .{ .program = true };
        self.say("Name? ");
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

    fn hasExited(self: *Fake) bool {
        if (self.last_words) |text| {
            self.last_words = null;
            self.say(text);
            self.exited = true;
        }
        return self.exited;
    }

    fn read(self: *Fake, buffer: []u8) ptys.Read {
        if (self.len == 0) return if (self.exited) .closed else .empty;
        const length = @min(buffer.len, self.len);
        @memcpy(buffer[0..length], self.output[0..length]);
        std.mem.copyForwards(u8, self.output[0 .. self.len - length], self.output[length..self.len]);
        self.len -= length;
        return .{ .data = length };
    }

    fn kill(self: *Fake) void {
        self.exited = true;
        self.exit_code = 137;
    }

    fn interrupt(self: *Fake) void {
        if (self.ignores_interrupt) return;
        if (self.program) {
            self.say("^C\r\n");
            self.exited = true;
            self.exit_code = 130;
            return;
        }
        if (self.interrupt_ends) {
            self.say("^C");
            self.exited = true;
            return;
        }
        self.looping = false;
        self.asking = false;
        self.in_block = false;
        self.pending_len = 0;
        self.say("\x0e\r\nKeyboardInterrupt\r\n\x0f");
        self.ready();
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
            if (check(&session.reading, text)) kind = .failure;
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
                session.stopping = false;
                session.reading = .output;
            },
            .more => session.state = .more,
        }
    }
};

pub const Session = struct {
    dialect: Dialect,
    reader: transcript.Reader = .{},
    backend: Backend = .none,
    state: State = .ended,
    exit: ?ptys.Exit = null,
    /// Where the dialect's checker of errors is in the output (see Dialect.is_failure).
    reading: dialects.Reading = .output,
    /// Ctrl+C was sent, which ends an interpreter such as yaegi.
    interrupted: bool = false,
    /// Esc has asked what runs to stop, and it hasn't ended yet.
    stopping: bool = false,
    /// Whether the setup has gone to the interpreter. It goes once the interpreter has
    /// written something: what is typed before it has opened its terminal can be lost.
    setup_sent: bool = false,
    /// A program run from a file: it has no prompts, and the output screen says how it ended.
    program: bool = false,

    fn begin(dialect: Dialect, backend: Backend) Session {
        return .{ .dialect = dialect, .backend = backend, .state = .starting };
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
        fake.start(dialect);
        return begin(dialect, .{ .fake = fake });
    }

    /// Starts a shell command line in `folder`, such as `python3 python/convert.py`: a
    /// program that works from the start and has no prompts.
    pub fn startProgram(dialect: Dialect, line: []const u8, environment: *const std.process.Environ.Map, folder: ?[]const u8) !Session {
        var memory: std.heap.FixedBufferAllocator = .init(&command_memory);
        const command: ptys.Command = try .prepare(memory.allocator(), environment, &.{ "sh", "-c", line }, dialect.variables, folder);
        return asProgram(begin(dialect, .{ .pty = try ptys.Pty.start(command, size) }));
    }

    pub fn startFakeProgram(dialect: Dialect, fake: *Fake) Session {
        fake.startProgram();
        return asProgram(begin(dialect, .{ .fake = fake }));
    }

    fn asProgram(session: Session) Session {
        var program = session;
        program.program = true;
        program.state = .busy;
        return program;
    }

    /// A session in a state, with nothing behind it: for documentation snapshots.
    pub fn showing(dialect: Dialect, state: State) Session {
        var session = begin(dialect, .none);
        session.state = state;
        return session;
    }

    fn writeLine(self: *Session, text: []const u8) void {
        // Only where one comes: an answer that reads like the entry, as 5 does, is no echo.
        const echoes = switch (self.backend) {
            .pty => |*pty| pty.echoes(),
            else => false,
        };
        if (echoes) self.reader.expectEcho(text);
        self.write(text);
        self.write("\n");
    }

    /// Sends an entry, or a line of one, and waits for the answer.
    pub fn send(self: *Session, text: []const u8) void {
        self.writeLine(text);
        self.state = .busy;
        self.stopping = false;
    }

    /// Sends a line to a running program, such as an answer to Python's input(). What the
    /// program printed before, such as the question, starts the line in the transcript, as on
    /// a terminal.
    pub fn answer(self: *Session, text: []const u8, lines: *Transcript) void {
        var buffer: [transcript.max_text + line_editor.max_line]u8 = undefined;
        const asked = self.reader.partialText();
        @memcpy(buffer[0..asked.len], asked);
        @memcpy(buffer[asked.len..][0..text.len], text);
        self.reader.partial_len = 0;
        lines.add(.input, buffer[0 .. asked.len + text.len]);
        self.writeLine(text);
    }

    /// Ctrl+D: the end of the input, as a terminal reads it at the start of a line.
    pub fn endInput(self: *Session) void {
        self.write("\x04");
    }

    /// Ctrl+C: SIGINT to the interpreter and what it started.
    pub fn interrupt(self: *Session) void {
        self.interrupted = true;
        switch (self.backend) {
            .none => {},
            .pty => |*pty| pty.interrupt(),
            .fake => |fake| fake.interrupt(),
        }
    }

    /// Esc: asks what runs to stop, as Ctrl+C does, so that it can tidy up. The next Esc ends it
    /// at once, if it goes on. Either way its output stays.
    pub fn stop(self: *Session) void {
        if (!self.stopping) {
            self.stopping = true;
            return self.interrupt();
        }
        self.interrupted = true;
        switch (self.backend) {
            .none => {},
            .pty => |*pty| pty.kill(),
            .fake => |fake| fake.kill(),
        }
    }

    pub fn isRunning(self: *const Session) bool {
        return self.backend != .none;
    }

    /// Stops the interpreter, if it still runs, and collects it.
    pub fn end(self: *Session) void {
        switch (self.backend) {
            .none => {},
            .fake => |fake| if (fake.exited) {
                self.exit = .{ .code = fake.exit_code };
            },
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
            .fake => |fake| fake.hasExited(),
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
        // Where Ctrl+C ended the interpreter, the screen says so, and how to go on.
        if (self.interrupted and self.dialect.interrupt_ends) {
            lines.add(.notice, "Stopping it ends its session.");
            lines.add(.notice, "Open the prompt again for a new one.");
        }
    }

    /// A prompt that the interpreter printed as it is, which counts once the output stops
    /// right after it.
    fn findPlainPrompt(self: *Session, sink: Sink) void {
        const prompts = self.dialect.plain_prompts orelse return;
        const partial = self.reader.partialText();
        const found: transcript.Event = if (std.mem.eql(u8, partial, prompts.more))
            .more
        else if (std.mem.endsWith(u8, partial, prompts.ready))
            .ready
        else
            return;
        // What the entry printed without ending its line stands before the prompt.
        if (found == .ready and partial.len > prompts.ready.len) {
            self.reader.partial_len -= prompts.ready.len;
            self.reader.feed("\n", sink);
        }
        self.reader.partial_len = 0;
        self.reader.echo_len = null;
        sink.event(found);
    }

    /// Reads what the interpreter wrote into the transcript, without waiting. Returns
    /// whether anything came, or the interpreter ended.
    pub fn poll(self: *Session, lines: *Transcript) bool {
        if (self.backend == .none) return false;
        const sink: Sink = .{ .session = self, .lines = lines };
        var changed = false;
        var closed = false;
        // Asked first: what the program wrote before it ended is then still read below.
        const exited = self.hasExited();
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
        if (changed and !closed) self.findPlainPrompt(sink);
        if (!closed and !exited) return changed;
        // What is left after the last newline, such as an error without one.
        if (self.reader.partial_len > 0) self.reader.feed("\n", sink);
        self.end();
        if (!self.program) self.noteEnd(lines);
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
    var session: Session = .startFake(dialects.of(.python).?, &test_fake);
    try std.testing.expectEqual(State.starting, session.state);
    _ = session.poll(lines);
    // The banner is gone with the first prompt.
    try std.testing.expectEqual(State.ready, session.state);
    try std.testing.expectEqual(0, lines.count);

    session.send("1 + 1");
    try std.testing.expectEqual(State.busy, session.state);
    _ = session.poll(lines);
    try expectLast(lines, .output, "= 1 + 1");
    try std.testing.expectEqual(State.ready, session.state);

    session.send("bad");
    _ = session.poll(lines);
    try expectLast(lines, .failure, "Error: bad");

    session.send("def f():");
    _ = session.poll(lines);
    try std.testing.expectEqual(State.more, session.state);
    session.send("");
    _ = session.poll(lines);
    try expectLast(lines, .output, "block");

    session.send("ask");
    _ = session.poll(lines);
    try std.testing.expectEqual(State.busy, session.state);
    session.answer("yes", lines);
    _ = session.poll(lines);
    try expectLast(lines, .output, "got yes");

    session.send("loop");
    try std.testing.expect(!session.poll(lines));
    try std.testing.expectEqual(State.busy, session.state);
    session.interrupt();
    _ = session.poll(lines);
    try expectLast(lines, .failure, "KeyboardInterrupt");
    try std.testing.expectEqual(State.ready, session.state);

    session.send("quit");
    try std.testing.expect(session.poll(lines));
    try std.testing.expectEqual(State.ended, session.state);
    try expectLast(lines, .notice, "python3 has ended.");
}

test "what a program prints as it ends is still read" {
    const lines = &test_transcript;
    lines.* = .{};
    var session: Session = .startFakeProgram(dialects.ofRun(.python), &test_fake);
    _ = session.poll(lines);
    test_fake.last_words = "\r\nbye\r\n";
    while (session.state != .ended) _ = session.poll(lines);
    try expectLast(lines, .output, "bye");
}

test "yaegi's plain prompts count where the output stops, and Ctrl+C ends its session" {
    const lines = &test_transcript;
    lines.* = .{};
    var session: Session = .startFake(dialects.of(.go).?, &test_fake);
    _ = session.poll(lines);
    try std.testing.expectEqual(State.ready, session.state);
    try std.testing.expectEqual(0, lines.count);

    session.send("c * 9 / 5 + 32");
    _ = session.poll(lines);
    try expectLast(lines, .output, "= c * 9 / 5 + 32");
    try std.testing.expectEqual(State.ready, session.state);

    session.send("bad");
    _ = session.poll(lines);
    try expectLast(lines, .failure, "eval:1:1: bad");

    // The prompt comes right after output without a newline.
    session.send("print");
    _ = session.poll(lines);
    try expectLast(lines, .output, "hi");
    try std.testing.expectEqual(State.ready, session.state);

    session.send("func square(x int) int {");
    _ = session.poll(lines);
    try std.testing.expectEqual(State.more, session.state);
    session.send("}");
    _ = session.poll(lines);
    try expectLast(lines, .output, "block");
    try std.testing.expectEqual(State.ready, session.state);

    session.send("loop");
    _ = session.poll(lines);
    try std.testing.expectEqual(State.busy, session.state);
    session.interrupt();
    try std.testing.expect(session.poll(lines));
    try std.testing.expectEqual(State.ended, session.state);
    try expectLast(lines, .notice, "Open the prompt again for a new one.");
    try std.testing.expectEqualStrings("yaegi has ended.", lines.get(lines.count - 3).slice());
}
