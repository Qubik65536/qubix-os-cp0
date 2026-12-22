//! The app's side of the Pinyin program: it asks for the words of a spelling and never waits.
//!
//! An input method asks when its spelling changes and draws at once, with the kit's small
//! dictionary if there is no answer yet. The runtime (app.zig) calls poll, and draws again when
//! an answer has come. The first question starts the program, and so does the next one after
//! the program ended by itself, crashed or was updated: a question holds the whole spelling, so
//! nothing that was typed is lost. When the program fails again and again, answers nonsense or
//! doesn't answer, the client leaves it alone for a while, and typing goes on without it.
//!
//! A quick user types a letter and at once chooses a word. So that the choice is made from the
//! words of that letter, the runtime holds keys back for up to keys_ms while an answer is on
//! its way; see settling. Its frames and its time go on. Once an answer took longer, keys no
//! longer wait, until one is quick again.

const builtin = @import("builtin");
const std = @import("std");
const Command = @import("command.zig").Command;
const font = @import("font.zig");
const pinyin = @import("pinyin.zig");
const paths = @import("paths.zig");
const protocol = @import("pinyin_protocol.zig");

const Candidate = pinyin.Candidate;
const Map = std.process.Environ.Map;

/// Whether this system has Unix sockets that the kit can wait for.
const supported = switch (builtin.os.tag) {
    .linux, .macos => true,
    else => false,
};

/// Room for a path. A system without files has no longest one.
const max_path = if (supported) std.Io.Dir.max_path_bytes else 0;

/// How long a frame waits for an answer, so that the words of the last letter don't flash.
const frame_ms = 25;
/// How long a key waits for the words it may choose.
const keys_ms = 100;
/// How long the client leaves a program alone that failed.
const rest_ms = 30_000;
/// The program is started again after this many failures in a row, and then left alone.
const max_failures = 3;

fn isReadable(handle: std.posix.fd_t, wait_ms: i32) bool {
    // The tests name this on Windows too, where they are skipped.
    if (!supported) return false;
    var polled = [_]std.posix.pollfd{.{ .fd = handle, .events = std.posix.POLL.IN, .revents = 0 }};
    return (std.posix.poll(&polled, wait_ms) catch return true) > 0;
}

pub const Client = struct {
    /// Null until open: then every question is without an answer, as in tests.
    io: ?std.Io = null,
    /// A program that takes longer to say that it listens, or to answer, hangs. The first answer
    /// after a start reads the dictionary from the SD card.
    hang_ms: i64 = 5000,
    socket_buffer: [128]u8 = undefined,
    socket_length: usize = 0,
    /// The file that says that the user knows what to install.
    told_buffer: [max_path]u8 = undefined,
    told_length: usize = 0,
    program_buffer: [max_path]u8 = undefined,
    program_length: usize = 0,

    state: enum { idle, starting, connected, resting, missing } = .idle,
    /// The program while it starts. It goes on in a process of its own.
    command: ?Command = null,
    said: [16]u8 = undefined,
    said_length: usize = 0,
    connection: ?std.Io.net.Stream = null,
    /// When the program was started, or when it may be tried again.
    since_ms: i64 = 0,
    failures: u8 = 0,
    /// The program said that librime isn't installed, and the user wasn't told yet.
    has_news: bool = false,

    /// The last question, whose answer is still wanted when `question` isn't 0.
    letters: [protocol.max_letters]u8 = undefined,
    letters_length: usize = 0,
    question: u32 = 0,
    last_number: u32 = 0,
    asked_ms: i64 = 0,
    /// The question that the program works on, or 0. The next one waits here until then, so
    /// that writing never has to wait.
    sent: u32 = 0,
    sent_ms: i64 = 0,
    is_slow: bool = false,

    line: [protocol.max_line]u8 = undefined,
    line_length: usize = 0,
    /// The last answer, and the question it is for, or 0.
    answered: u32 = 0,
    text: [protocol.max_line]u8 = undefined,
    words: [protocol.max_words]Candidate = undefined,
    word_count: usize = 0,

    /// Says where the program and its socket are. The system tells the apps it opens with
    /// QUBIX_PINYIN; else the program is looked for beside this one. Nothing starts yet.
    pub fn open(self: *Client, io: std.Io, environment: *const Map) void {
        if (!supported) return;
        self.socket_length = (protocol.socketPath(environment, &self.socket_buffer) orelse return).len;
        self.io = io;
        if (paths.state(environment, "pinyin-told", &self.told_buffer)) |path| self.told_length = path.len;
        const given: []const u8 = environment.get("QUBIX_PINYIN") orelse "";
        if (given.len > 0) {
            const path = std.fmt.bufPrint(&self.program_buffer, "{s}", .{given}) catch return;
            self.program_length = path.len;
            return;
        }
        var folder_buffer: [max_path]u8 = undefined;
        const folder = folder_buffer[0 .. std.process.executableDirPath(io, &folder_buffer) catch return];
        const path = std.fmt.bufPrint(&self.program_buffer, "{s}/qubix-pinyin", .{folder}) catch return;
        std.Io.Dir.cwd().access(io, path, .{}) catch return;
        self.program_length = path.len;
    }

    /// Lets go of the program, which goes on for the other apps.
    pub fn close(self: *Client) void {
        if (!supported) return;
        self.endCommand();
        self.disconnect();
        self.io = null;
        self.question = 0;
        self.state = .idle;
    }

    fn now(self: *const Client) i64 {
        return std.Io.Clock.awake.now(self.io.?).toMilliseconds();
    }

    fn disconnect(self: *Client) void {
        if (self.connection) |connection| connection.close(self.io.?);
        self.connection = null;
        self.line_length = 0;
        self.sent = 0;
        if (self.state == .connected) self.state = .idle;
    }

    fn endCommand(self: *Client) void {
        if (self.command) |*command| command.stop();
        self.command = null;
    }

    fn rest(self: *Client, why: []const u8) void {
        std.log.info("pinyin: {s}; the small dictionary goes on", .{why});
        self.endCommand();
        self.disconnect();
        self.state = .resting;
        self.since_ms = self.now() + rest_ms;
        self.failures = 0;
        self.question = 0;
    }

    fn connect(self: *Client) bool {
        const address = std.Io.net.UnixAddress.init(self.socket_buffer[0..self.socket_length]) catch return false;
        self.connection = address.connect(self.io.?) catch return false;
        self.state = .connected;
        return true;
    }

    /// Connects to the program, or starts it when it isn't there.
    fn begin(self: *Client) void {
        if (self.state == .resting and self.now() >= self.since_ms) self.state = .idle;
        if (self.state != .idle or self.connect()) return;
        if (self.program_length == 0) return;
        self.said_length = 0;
        self.command = Command.start(self.io.?, &.{self.program_buffer[0..self.program_length]}, .{}) catch |err| return self.rest(@errorName(err));
        self.state = .starting;
        self.since_ms = self.now();
    }

    /// The program is gone. It is started again if a question waits for it.
    fn failed(self: *Client, why: []const u8) void {
        self.failures += 1;
        if (self.failures >= max_failures) return self.rest(why);
        std.log.info("pinyin: {s}", .{why});
        self.endCommand();
        self.disconnect();
        self.state = .idle;
        if (self.question == 0) return;
        self.begin();
        self.send();
    }

    /// Sends the last question, unless the program still works on another.
    fn send(self: *Client) void {
        if (self.state != .connected or self.question == 0 or self.sent != 0) return;
        var buffer: [protocol.max_letters + 32]u8 = undefined;
        const request = std.fmt.bufPrint(&buffer, "spell {d}\t{s}\n", .{ self.question, self.letters[0..self.letters_length] }) catch unreachable;
        self.sent = self.question;
        self.sent_ms = self.now();
        // A program that is gone shows when the answer is read.
        self.write(request);
    }

    fn write(self: *Client, bytes: []const u8) void {
        const connection = self.connection orelse return;
        var writer = connection.writer(self.io.?, &.{});
        writer.interface.writeAll(bytes) catch {};
    }

    /// Notices that the program ended by itself while nobody asked, which is no failure.
    fn noticeEnd(self: *Client) void {
        const connection = self.connection orelse return;
        if (self.sent == 0 and isReadable(connection.socket.handle, 0)) self.disconnect();
    }

    /// Starts the program, before the first letter: when the user switches to Chinese.
    pub fn wake(self: *Client) void {
        if (!supported or self.io == null) return;
        self.noticeEnd();
        self.begin();
    }

    /// Asks for the words of a spelling, in place of the last question. The number is for
    /// answer; it is 0 when there is no program to ask.
    pub fn ask(self: *Client, letters: []const u8) u32 {
        if (!supported or self.io == null or !protocol.isSpelling(letters)) return 0;
        self.wake();
        if (self.state != .starting and self.state != .connected) return 0;
        @memcpy(self.letters[0..letters.len], letters);
        self.letters_length = letters.len;
        self.last_number = @max(1, self.last_number +% 1);
        self.question = self.last_number;
        self.asked_ms = self.now();
        self.send();
        return self.question;
    }

    /// Nobody waits for this answer any more, such as after Esc.
    pub fn forget(self: *Client, number: u32) void {
        if (number != 0 and self.question == number) self.question = 0;
    }

    /// The words that answer a question, once they are there. They stay until poll.
    pub fn answer(self: *const Client, number: u32) ?[]const Candidate {
        return if (number != 0 and self.answered == number) self.words[0..self.word_count] else null;
    }

    /// Tells the program what the user chose, as the parts of a learn line, each with its tab.
    /// Without a program there is nobody to learn it.
    pub fn learn(self: *Client, parts: []const u8) void {
        if (!supported or self.state != .connected or parts.len == 0) return;
        self.write("learn");
        self.write(parts);
        self.write("\n");
    }

    /// Takes the words of an answer that is whole and makes sense. Words with a character that
    /// the fonts don't have are left out: they would all look like the same box.
    fn takeWords(self: *Client, line: []const u8) error{Nonsense}!void {
        @memcpy(self.text[0..line.len], line);
        var parts = (protocol.Answer.parse(self.text[0..line.len]) orelse return error.Nonsense).words.parts;
        self.word_count = 0;
        while (try parts.next()) |part| {
            const letters = std.fmt.parseInt(u8, part.letters, 10) catch return error.Nonsense;
            if (letters == 0 or letters > self.letters_length or self.word_count == self.words.len) return error.Nonsense;
            if (!font.canDraw(part.word)) continue;
            self.words[self.word_count] = .{ .word = part.word, .letters = letters };
            self.word_count += 1;
        }
        self.answered = self.question;
    }

    fn takeLine(self: *Client, line: []const u8) error{Nonsense}!void {
        const read = protocol.Answer.parse(line) orelse return error.Nonsense;
        const number = switch (read) {
            .words => |words| words.number,
            .wait => |number| number,
        };
        if (number != self.sent) return error.Nonsense;
        self.sent = 0;
        self.failures = 0;
        if (number != self.question) return self.send();
        if (read == .words) try self.takeWords(line);
        self.question = 0;
        self.is_slow = self.now() - self.asked_ms > keys_ms;
    }

    fn readAnswers(self: *Client) void {
        while (self.connection) |connection| {
            if (!isReadable(connection.socket.handle, 0)) return;
            // A full buffer holds no whole line, so this isn't the program we know.
            if (self.line_length == self.line.len) return self.rest("a line without an end");
            var free = [_][]u8{self.line[self.line_length..]};
            const read = connection.readWithControl(self.io.?, &free, &.{}) catch null;
            const count = if (read) |result| result.data_len else 0;
            if (count == 0) return if (self.sent != 0) self.failed("the program ended") else self.disconnect();
            self.line_length += count;
            while (std.mem.indexOfScalar(u8, self.line[0..self.line_length], '\n')) |end| {
                self.takeLine(self.line[0..end]) catch return self.rest("an answer that makes no sense");
                if (self.connection == null) return;
                std.mem.copyForwards(u8, &self.line, self.line[end + 1 .. self.line_length]);
                self.line_length -= end + 1;
            }
        }
    }

    /// Notes that the user is told what to install. False when that happened before, or when it
    /// can't be noted: better never than every time. On a computer there is nothing to tell.
    fn tellOnce(self: *Client) bool {
        if (self.told_length == 0 or (builtin.os.tag != .linux and !builtin.is_test)) return false;
        const path = self.told_buffer[0..self.told_length];
        paths.makeParent(self.io.?, path) catch return false;
        const file = std.Io.Dir.cwd().createFile(self.io.?, path, .{ .exclusive = true }) catch return false;
        file.close(self.io.?);
        return true;
    }

    /// Reads whether the program listens.
    fn hearStart(self: *Client) void {
        const command = &self.command.?;
        const has_ended = if (command.read(self.said[self.said_length..])) |count| ended: {
            self.said_length += count;
            break :ended false;
        } else |_| true;
        const word = std.mem.trimEnd(u8, self.said[0..self.said_length], "\n");
        const started = if (word.len < self.said_length) std.meta.stringToEnum(protocol.Started, word) else null;
        if (started) |outcome| {
            // What was started ends at once; the program goes on in a process of its own.
            self.endCommand();
            self.state = .idle;
            switch (outcome) {
                .missing => {
                    self.state = .missing;
                    self.question = 0;
                    self.has_news = self.tellOnce();
                },
                .ready => if (self.connect()) self.send() else self.failed("nobody listens"),
            }
        } else if (has_ended or self.said_length == self.said.len) {
            self.failed("the program didn't start");
        } else if (self.now() - self.since_ms > self.hang_ms) self.rest("the program takes too long to start");
    }

    /// Takes what the program sent, without waiting. True when there are new words to draw.
    pub fn poll(self: *Client) bool {
        if (!supported or self.io == null) return false;
        const before = self.answered;
        switch (self.state) {
            .starting => self.hearStart(),
            .connected => self.readAnswers(),
            .idle, .resting, .missing => {},
        }
        if (self.sent != 0 and self.now() - self.sent_ms > self.hang_ms) self.rest("the program hangs");
        return self.answered != before;
    }

    /// Whether poll has something to wait for, so that the runtime calls it again soon.
    pub fn isBusy(self: *const Client) bool {
        return supported and self.io != null and (self.state == .starting or self.sent != 0);
    }

    /// What waits for the answer that is on its way.
    pub fn settling(self: *Client) enum { nothing, keys, frame_and_keys } {
        if (!supported or self.io == null or self.state != .connected or self.question == 0 or self.is_slow) return .nothing;
        const waited = self.now() - self.asked_ms;
        if (waited < frame_ms) return .frame_and_keys;
        if (waited < keys_ms) return .keys;
        self.is_slow = true;
        return .nothing;
    }

    /// Waits a moment for the answer, while the keys do.
    pub fn wait(self: *const Client, limit_ms: i32) void {
        if (!supported) return;
        if (self.connection) |connection| _ = isReadable(connection.socket.handle, limit_ms);
    }

    /// Whether librime isn't installed and the user has to be told, once.
    pub fn takeNews(self: *Client) bool {
        defer self.has_news = false;
        return self.has_news;
    }
};

/// The client of this app, which the runtime opens. All its text fields share it.
pub var shared: Client = .{};

/// The program's side of the socket, for tests, which read and answer by hand.
pub const TestProgram = if (!builtin.is_test) void else struct {
    const Self = @This();

    directory: std.testing.TmpDir,
    environment: Map,
    server: std.Io.net.Server,
    stream: ?std.Io.net.Stream = null,
    buffer: [1024]u8 = undefined,

    /// Listens, and opens the client for it.
    pub fn init(self: *Self, client: *Client) !void {
        if (!supported) return error.SkipZigTest;
        const io = std.testing.io;
        self.* = .{ .directory = std.testing.tmpDir(.{}), .environment = .init(std.testing.allocator), .server = undefined };
        // Named from the working folder, as the whole name can be too long for a socket.
        var home: [128]u8 = undefined;
        try self.environment.put("HOME", try std.fmt.bufPrint(&home, ".zig-cache/tmp/{s}", .{self.directory.sub_path}));
        var path_buffer: [128]u8 = undefined;
        const path = protocol.socketPath(&self.environment, &path_buffer).?;
        try paths.makeParent(io, path);
        const address: std.Io.net.UnixAddress = try .init(path);
        self.server = try address.listen(io, .{});
        client.* = .{};
        client.open(io, &self.environment);
    }

    pub fn deinit(self: *Self) void {
        self.hangUp();
        self.server.deinit(std.testing.io);
        self.environment.deinit();
        self.directory.cleanup();
    }

    pub fn hangUp(self: *Self) void {
        if (self.stream) |stream| stream.close(std.testing.io);
        self.stream = null;
    }

    /// Whether the app has sent something that wasn't read, or has connected.
    pub fn hasMore(self: *Self) bool {
        return isReadable(if (self.stream) |stream| stream.socket.handle else self.server.socket.handle, 0);
    }

    /// What the app has sent since the last call.
    pub fn read(self: *Self) ![]const u8 {
        if (self.stream == null) self.stream = try self.server.accept(std.testing.io);
        var into = [_][]u8{&self.buffer};
        return self.buffer[0..(try self.stream.?.readWithControl(std.testing.io, &into, &.{})).data_len];
    }

    pub fn write(self: *Self, bytes: []const u8) !void {
        var writer = self.stream.?.writer(std.testing.io, &.{});
        try writer.interface.writeAll(bytes);
    }

    /// Answers the question of this number.
    pub fn answer(self: *Self, number: u32, parts: []const u8) !void {
        var line: [512]u8 = undefined;
        try self.write(try std.fmt.bufPrint(&line, "words {d}{s}\n", .{ number, parts }));
    }
};

fn expectAsked(program: *TestProgram, number: u32, letters: []const u8) !void {
    var buffer: [128]u8 = undefined;
    try std.testing.expectEqualStrings(try std.fmt.bufPrint(&buffer, "spell {d}\t{s}\n", .{ number, letters }), try program.read());
}

var test_client: Client = .{};
var test_program: TestProgram = undefined;

test "an answer is taken when it has come whole, and a frame and keys wait for it a moment" {
    try test_program.init(&test_client);
    defer test_program.deinit();
    defer test_client.close();
    const number = test_client.ask("nihao");
    try std.testing.expect(number != 0);
    try std.testing.expectEqual(null, test_client.answer(number));
    try std.testing.expectEqual(.frame_and_keys, test_client.settling());
    try expectAsked(&test_program, number, "nihao");
    // An answer can come in pieces, also in the middle of a character.
    try test_program.write("words 1\t5 \xe4\xbd");
    try std.testing.expect(!test_client.poll());
    // A word with a character that the fonts don't have isn't shown.
    try test_program.write("\xa0\u{597d}\t5 \u{2a700}\t2 \u{4f60}\n");
    try std.testing.expect(test_client.poll());
    const words = test_client.answer(number).?;
    try std.testing.expectEqual(2, words.len);
    try std.testing.expectEqualStrings("\u{4f60}\u{597d}", words[0].text());
    try std.testing.expectEqual(2, words[1].letters);
    try std.testing.expectEqual(.nothing, test_client.settling());
    try std.testing.expect(!test_client.isBusy());
}

test "while the program works on a question, only the last one after it is sent" {
    try test_program.init(&test_client);
    defer test_program.deinit();
    defer test_client.close();
    const first = test_client.ask("n");
    _ = test_client.ask("ni");
    const last = test_client.ask("nih");
    try expectAsked(&test_program, first, "n");
    try test_program.answer(first, "\t1 \u{4f60}");
    // Its answer comes too late to be shown.
    try std.testing.expect(!test_client.poll());
    try std.testing.expectEqual(null, test_client.answer(first));
    try expectAsked(&test_program, last, "nih");
    // After Esc nobody waits, and the answer goes nowhere.
    test_client.forget(last);
    try std.testing.expectEqual(.nothing, test_client.settling());
    try test_program.answer(last, "\t2 \u{4f60}");
    try std.testing.expect(!test_client.poll());
    try std.testing.expect(!test_client.isBusy());
}

test "a slow program holds keys once, and its answer is still taken" {
    try test_program.init(&test_client);
    defer test_program.deinit();
    defer test_client.close();
    const number = test_client.ask("ni");
    try std.testing.io.sleep(.fromMilliseconds(frame_ms + 10), .awake);
    try std.testing.expect(test_client.settling() != .frame_and_keys);
    try std.testing.io.sleep(.fromMilliseconds(keys_ms), .awake);
    try std.testing.expectEqual(.nothing, test_client.settling());
    try expectAsked(&test_program, number, "ni");
    try test_program.answer(number, "\t2 \u{4f60}");
    try std.testing.expect(test_client.poll());
    // The next key doesn't wait, until an answer was quick again.
    const next = test_client.ask("nih");
    try std.testing.expectEqual(.nothing, test_client.settling());
    try expectAsked(&test_program, next, "nih");
    try test_program.answer(next, "\t2 \u{4f60}");
    try std.testing.expect(test_client.poll());
    _ = test_client.ask("niha");
    try std.testing.expectEqual(.frame_and_keys, test_client.settling());
}

test "a program that hangs, or answers nonsense, is left alone" {
    for ([_]?[]const u8{ null, "words 7\t2 \u{4f60}\n", "words 1\t9 \u{4f60}\n", "words 1\t0 \u{4f60}\n", "words 1\tx\n", "words 1\t2 \xff\n", "hello\n", "\n" }) |nonsense| {
        try test_program.init(&test_client);
        defer test_program.deinit();
        defer test_client.close();
        test_client.hang_ms = if (nonsense == null) 20 else 5000;
        const number = test_client.ask("ni");
        try expectAsked(&test_program, number, "ni");
        if (nonsense) |bytes| try test_program.write(bytes) else try std.testing.io.sleep(.fromMilliseconds(30), .awake);
        try std.testing.expect(!test_client.poll());
        try std.testing.expectEqual(.resting, test_client.state);
        try std.testing.expectEqual(.nothing, test_client.settling());
        try std.testing.expect(!test_client.isBusy());
        try std.testing.expectEqual(0, test_client.ask("nih"));
        // After its rest it is tried again.
        test_client.since_ms = 0;
        try std.testing.expect(test_client.ask("nih") != 0);
    }
}

test "a line without an end is nonsense" {
    try test_program.init(&test_client);
    defer test_program.deinit();
    defer test_client.close();
    try expectAsked(&test_program, test_client.ask("ni"), "ni");
    const piece: [1024]u8 = @splat('x');
    for (0..protocol.max_line / piece.len + 1) |_| {
        try test_program.write(&piece);
        _ = test_client.poll();
    }
    try std.testing.expectEqual(.resting, test_client.state);
}

test "a program that dies half way is asked again, three times at most" {
    try test_program.init(&test_client);
    defer test_program.deinit();
    defer test_client.close();
    const number = test_client.ask("nihao");
    for (1..max_failures) |_| {
        try expectAsked(&test_program, number, "nihao");
        try test_program.write("words 1\t5 \u{4f60}");
        test_program.hangUp();
        try std.testing.expect(!test_client.poll());
        try std.testing.expectEqual(.connected, test_client.state);
    }
    try expectAsked(&test_program, number, "nihao");
    test_program.hangUp();
    try std.testing.expect(!test_client.poll());
    try std.testing.expectEqual(.resting, test_client.state);
}

test "a program that ended because nobody typed is no failure" {
    try test_program.init(&test_client);
    defer test_program.deinit();
    defer test_client.close();
    for (0..2 * max_failures) |_| {
        const number = test_client.ask("ni");
        try expectAsked(&test_program, number, "ni");
        try test_program.answer(number, "\t2 \u{4f60}");
        try std.testing.expect(test_client.poll());
        test_program.hangUp();
    }
    try std.testing.expectEqual(0, test_client.failures);
}

test "without a program every question goes without an answer" {
    var client: Client = .{};
    try std.testing.expectEqual(0, client.ask("ni"));
    client.wake();
    client.learn("\tni \u{4f60}");
    try std.testing.expect(!client.poll() and !client.isBusy());
    try std.testing.expectEqual(.nothing, client.settling());
    try std.testing.expectEqual(null, client.answer(0));
}
