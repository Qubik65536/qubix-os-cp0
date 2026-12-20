//! Tests of the interactive prompt with the real interpreters: python3, ocaml and evcxr,
//! each where it is installed. The others are skipped, and the test log says which ran.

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

/// Starts the language's interpreter, or says that the test is skipped.
fn start(chosen: language.Language) !*Repl {
    if (!ptys.supported) return error.SkipZigTest;
    const environment = try std.testing.environ.createMap(std.testing.allocator);
    defer @constCast(&environment).deinit();
    const found = tools.find(std.testing.io, environment.get("PATH") orelse "");
    const tool = chosen.info().prompt_tool;
    if (!found.contains(tool) or (tool == .evcxr and !found.contains(.cargo))) {
        std.log.info("{t} isn't installed: its test is skipped", .{tool});
        return error.SkipZigTest;
    }
    std.log.info("testing the prompt with {t}", .{tool});
    const repl = &live_repl;
    repl.* = .{};
    repl.open(chosen, &environment, null);
    // evcxr builds a first program as it starts.
    try waitForPrompt(repl, if (tool == .evcxr) 180_000 else 20_000);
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

test "evcxr at the prompt: values, an error, a function and Ctrl+C" {
    const repl = try start(.rust);
    defer repl.close();
    const slow = 180_000;
    try enter(repl, "let x = 21;", slow);
    try enter(repl, "x * 9 / 5 + 32", slow);
    try expectLast(repl, .output, "69");
    try enter(repl, "fn square(n: i32) -> i32 {", slow);
    try std.testing.expectEqual(sessions.State.more, repl.session.state);
    try enter(repl, "n * n }", slow);
    try enter(repl, "square(12)", slow);
    try expectLast(repl, .output, "144");
    const before = repl.lines.count;
    try enter(repl, "undefined_name + 1", slow);
    try std.testing.expect(repl.lines.count > before + 1);
    for (before + 1..repl.lines.count) |index| try std.testing.expectEqual(transcript.Kind.failure, repl.lines.get(index).kind);
    try expectInterrupt(repl, "loop {}", slow);
    try std.testing.expectEqual(transcript.Kind.failure, lastLine(repl, 0).kind);
    try enter(repl, "square(3)", slow);
    try expectLast(repl, .output, "9");
}
