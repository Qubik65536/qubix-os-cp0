//! Tests of the interactive prompt with the real interpreters: python3, ocaml and yaegi, each
//! where it is installed. The others are skipped, and the test log says which ran.

const builtin = @import("builtin");
const std = @import("std");
const kit = @import("kit");
const language = @import("language.zig");
const ptys = @import("pty.zig");
const repls = @import("repl.zig");
const sessions = @import("session.zig");
const tools = @import("tools.zig");
const transcript = @import("transcript.zig");

const Repl = repls.Repl;

// Too large for the stack.
var live_repl: Repl = .{};

fn press(repl: *Repl, event: kit.KeyEvent) void {
    _ = repl.handleKey(event);
}

fn typeText(repl: *Repl, text: []const u8) void {
    for (text) |character| press(repl, if (character == ' ')
        .{ .key = .{ .named = .space }, .down = true }
    else
        .{ .key = .{ .character = character }, .down = true });
}

/// Ticks until the interpreter waits for a line, or the time is up.
fn waitForPrompt(repl: *Repl, timeout_ms: u32) !void {
    var waited_ms: u32 = 0;
    while (waited_ms < timeout_ms) : (waited_ms += 20) {
        repl.tick(20);
        switch (repl.session.state) {
            .ready, .more => return,
            .ended => return error.InterpreterEnded,
            .starting, .busy => try std.Io.sleep(std.testing.io, .fromMilliseconds(20), .awake),
        }
    }
    return error.Timeout;
}

/// Ticks until the program has printed this without ending its line, such as a question.
fn waitForPartial(repl: *Repl, text: []const u8, timeout_ms: u32) !void {
    var waited_ms: u32 = 0;
    while (waited_ms < timeout_ms) : (waited_ms += 20) {
        repl.tick(20);
        if (std.mem.eql(u8, text, repl.session.reader.partialText())) return;
        try std.Io.sleep(std.testing.io, .fromMilliseconds(20), .awake);
    }
    return error.Timeout;
}

/// Types a line, presses Enter and waits for the answer.
fn enter(repl: *Repl, text: []const u8, timeout_ms: u32) !void {
    typeText(repl, text);
    press(repl, .{ .key = .{ .named = .enter }, .down = true });
    try waitForPrompt(repl, timeout_ms);
}

fn lastLine(repl: *const Repl, from_end: usize) *const transcript.Line {
    return repl.lines.get(repl.lines.count - 1 - from_end);
}

fn expectLast(repl: *const Repl, kind: transcript.Kind, text: []const u8) !void {
    const line = lastLine(repl, 0);
    if (!std.mem.eql(u8, text, line.slice()) or kind != line.kind) {
        for (0..repl.lines.count) |index| std.log.info("{t}: {s}", .{ repl.lines.get(index).kind, repl.lines.get(index).slice() });
    }
    try std.testing.expectEqualStrings(text, line.slice());
    try std.testing.expectEqual(kind, line.kind);
}

/// Starts the interpreter of a language with a prompt, or says that the test is skipped.
fn start(chosen: language.Language) !*Repl {
    if (!ptys.supported) return error.SkipZigTest;
    const environment = try std.testing.environ.createMap(std.testing.allocator);
    defer @constCast(&environment).deinit();
    const found = tools.find(std.testing.io, environment.get("PATH") orelse "");
    const tool = chosen.info().prompt.?.tool;
    if (!found.contains(tool)) {
        std.log.info("{t} isn't installed: its test is skipped", .{tool});
        return error.SkipZigTest;
    }
    std.log.info("testing the prompt with {t}", .{tool});
    const repl = &live_repl;
    repl.* = .{};
    repl.open(chosen, &environment, null);
    try waitForPrompt(repl, 20_000);
    return repl;
}

/// Ctrl+C stops the running entry, and the interpreter waits for the next one.
fn expectInterrupt(repl: *Repl, entry: []const u8, timeout_ms: u32) !void {
    typeText(repl, entry);
    press(repl, .{ .key = .{ .named = .enter }, .down = true });
    for (0..25) |_| {
        repl.tick(20);
        try std.Io.sleep(std.testing.io, .fromMilliseconds(20), .awake);
    }
    try std.testing.expectEqual(sessions.State.busy, repl.session.state);
    press(repl, .{ .key = .{ .character = 'c' }, .down = true, .ctrl = true });
    try waitForPrompt(repl, timeout_ms);
    try std.testing.expectEqual(sessions.State.ready, repl.session.state);
}

test "python3 at the prompt: values, an error, a function and Ctrl+C" {
    const repl = try start(.python);
    defer repl.close();
    try enter(repl, "21 * 9 / 5 + 32", 10_000);
    try expectLast(repl, .output, "69.8");
    try enter(repl, "21 * 9 / 5 +", 10_000);
    try expectLast(repl, .failure, "SyntaxError: invalid syntax");
    try std.testing.expectEqual(sessions.State.ready, repl.session.state);
    try enter(repl, "def square(n):", 10_000);
    try std.testing.expectEqual(sessions.State.more, repl.session.state);
    try enter(repl, "    return n * n", 10_000);
    try enter(repl, "", 10_000);
    try std.testing.expectEqual(sessions.State.ready, repl.session.state);
    try enter(repl, "square(12)", 10_000);
    try expectLast(repl, .output, "144");
    try enter(repl, "print('a\\tb')", 10_000);
    try expectLast(repl, .output, "a       b");
    try enter(repl, "while True: pass", 10_000);
    try expectInterrupt(repl, "", 10_000);
    try expectLast(repl, .failure, "KeyboardInterrupt");
    // The session goes on, with what it had.
    try enter(repl, "square(3)", 10_000);
    try expectLast(repl, .output, "9");
    // Nothing that the screen sent shows twice.
    for (0..repl.lines.count) |index| try std.testing.expect(!std.mem.eql(u8, repl.lines.get(index).slice(), "squa"));
}

test "python3 at the prompt: an answer like its entry, a question, Chinese and long output" {
    const repl = try start(.python);
    defer repl.close();
    // The answer is the entry again, and no echo of it.
    try enter(repl, "5", 10_000);
    try expectLast(repl, .output, "5");
    // A program that reads input: its question shows while it waits, and the answer after it.
    typeText(repl, "name = input('Name? ')");
    press(repl, .{ .key = .{ .named = .enter }, .down = true });
    try waitForPartial(repl, "Name? ", 10_000);
    try enter(repl, "Ada", 10_000);
    try expectLast(repl, .input, "Name? Ada");
    typeText(repl, "print(input())");
    press(repl, .{ .key = .{ .named = .enter }, .down = true });
    for (0..10) |_| {
        repl.tick(20);
        try std.Io.sleep(std.testing.io, .fromMilliseconds(20), .awake);
    }
    try enter(repl, "yes", 10_000);
    try expectLast(repl, .output, "yes");
    repl.editor.insert("name + '你好'");
    try enter(repl, "", 10_000);
    try expectLast(repl, .output, "'Ada你好'");
    // Far more than the pseudoterminal and the transcript hold.
    try enter(repl, "for i in range(60000): print(i)", 10_000);
    try enter(repl, "", 60_000);
    try expectLast(repl, .output, "59999");
}

test "ocaml at the prompt: values, an error, a function and Ctrl+C" {
    const repl = try start(.ocaml);
    defer repl.close();
    try enter(repl, "21. *. 9. /. 5. +. 32.;;", 10_000);
    try expectLast(repl, .output, "- : float = 69.8");
    try enter(repl, "1 + \"a\";;", 10_000);
    try std.testing.expect(std.mem.startsWith(u8, lastLine(repl, 0).slice(), "  ") or std.mem.startsWith(u8, lastLine(repl, 0).slice(), "Error"));
    try std.testing.expectEqual(transcript.Kind.failure, lastLine(repl, 0).kind);
    try enter(repl, "let square n =", 10_000);
    try std.testing.expectEqual(sessions.State.more, repl.session.state);
    try enter(repl, "  n * n;;", 10_000);
    try expectLast(repl, .output, "val square : int -> int = <fun>");
    try enter(repl, "square 12;;", 10_000);
    try expectLast(repl, .output, "- : int = 144");
    try expectInterrupt(repl, "let rec loop () = loop () in loop ();;", 10_000);
    try expectLast(repl, .failure, "Interrupted.");
    try enter(repl, "square 3;;", 10_000);
    try expectLast(repl, .output, "- : int = 9");
}

test "yaegi at the prompt: values, an error, a function, Chinese, and Ctrl+C ends it" {
    const repl = try start(.go);
    defer repl.close();
    try enter(repl, "21.0 * 9 / 5 + 32", 10_000);
    try expectLast(repl, .output, "69.8");
    try enter(repl, "\"a\" + 32", 10_000);
    try std.testing.expect(std.mem.startsWith(u8, lastLine(repl, 0).slice(), "eval:"));
    try std.testing.expectEqual(transcript.Kind.failure, lastLine(repl, 0).kind);
    try enter(repl, "func square(n int) int {", 10_000);
    try std.testing.expectEqual(sessions.State.more, repl.session.state);
    try enter(repl, "return n * n", 10_000);
    try enter(repl, "}", 10_000);
    try std.testing.expectEqual(sessions.State.ready, repl.session.state);
    try enter(repl, "square(12)", 10_000);
    try expectLast(repl, .output, "144");
    // What a program prints without a newline doesn't hide the prompt after it.
    try enter(repl, "func hi() { print(\"hi\") }", 10_000);
    try enter(repl, "hi()", 10_000);
    try expectLast(repl, .output, "hi");
    // A word spelled in Pinyin goes into the entry as UTF-8, and comes back whole.
    try enter(repl, "import \"fmt\"", 10_000);
    typeText(repl, "fmt.Println(\"");
    const switch_language: kit.KeyEvent = .{ .key = .{ .named = .space }, .down = true, .ctrl = true };
    press(repl, switch_language);
    typeText(repl, "nihao1");
    press(repl, switch_language);
    try enter(repl, "\")", 10_000);
    try expectLast(repl, .output, "你好");
    // yaegi can't stop a running entry: Ctrl+C ends it, and the screen says so.
    typeText(repl, "for {}");
    press(repl, .{ .key = .{ .named = .enter }, .down = true });
    for (0..25) |_| {
        repl.tick(20);
        try std.Io.sleep(std.testing.io, .fromMilliseconds(20), .awake);
    }
    try std.testing.expectEqual(sessions.State.busy, repl.session.state);
    press(repl, .{ .key = .{ .character = 'c' }, .down = true, .ctrl = true });
    var waited_ms: u32 = 0;
    while (repl.session.state != .ended and waited_ms < 10_000) : (waited_ms += 20) {
        repl.tick(20);
        try std.Io.sleep(std.testing.io, .fromMilliseconds(20), .awake);
    }
    try std.testing.expectEqual(sessions.State.ended, repl.session.state);
    var said = false;
    for (0..repl.lines.count) |index| said = said or std.mem.eql(u8, repl.lines.get(index).slice(), "Stopping it ends its session.");
    try std.testing.expect(said);
}
