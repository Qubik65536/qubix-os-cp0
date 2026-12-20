//! Rust's interactive prompt, built into qubix-rust: "qubix-rust prompt" reads lines on
//! standard input and answers on standard output, in Terminal.
//!
//! Rust has no interpreter, so each entry becomes a whole program. The session keeps items
//! (fn, struct, use and so on) at the top level and statements (let, and lines ending in ;)
//! in main. A new entry goes after them, behind a marker that the program prints first, and
//! rustc compiles it. Only what comes after the marker is shown. An expression's value is
//! shown with {:?}. An entry that fails is not kept.

const builtin = @import("builtin");
const std = @import("std");
const line_editor = @import("line_editor.zig");

const max_session = 32 * 1024;
const max_program = 2 * max_session + 4096;
const max_entry = 8 * 1024;
const prompt_text = "rs> ";
const continuation_text = "...> ";
/// Printed just before the new entry runs. Nothing a program prints looks like it.
const marker = "\x1equbix-prompt-output-6c41f2\x1e";
/// Where the program is built, in the home folder.
pub const cache = ".cache/qubix/rust/prompt";
const program_name = "prompt" ++ (if (builtin.os.tag == .windows) ".exe" else "");

const help =
    \\Type Rust and press Enter.
    \\fn, struct, enum, impl, use, trait,
    \\const, static and mod are kept as items.
    \\let lines, and lines ending in ;, are
    \\kept as statements.
    \\Anything else is an expression: its
    \\value is shown with {:?}.
    \\Unclosed brackets continue on ...>.
    \\
    \\Each entry is a whole program built
    \\with rustc. Earlier statements run
    \\again each time, so their side effects
    \\(output, files) repeat. Only the new
    \\entry's output is shown.
    \\
    \\:show  the session  :reset  start again
    \\:help  this text    :quit   leave
    \\Ctrl+D also leaves. Up recalls a line.
    \\
;

pub const Kind = enum { empty, command, item, statement, expression };

const item_words = [_][]const u8{ "fn", "struct", "enum", "impl", "use", "trait", "const", "static", "mod", "type", "extern", "macro_rules!" };
/// Words that may come before an item's own word, such as pub in "pub fn".
const modifier_words = [_][]const u8{ "pub", "pub(crate)", "unsafe", "async" };

fn isWord(word: []const u8, words: []const []const u8) bool {
    for (words) |candidate| if (std.mem.eql(u8, word, candidate)) return true;
    return false;
}

/// Leaves out leading attributes such as #[derive(Debug)].
fn skipAttributes(text: []const u8) []const u8 {
    var rest = std.mem.trimStart(u8, text, " \t\r\n");
    while (std.mem.startsWith(u8, rest, "#[")) {
        const end = std.mem.indexOfScalar(u8, rest, ']') orelse return rest;
        rest = std.mem.trimStart(u8, rest[end + 1 ..], " \t\r\n");
    }
    return rest;
}

/// What an entry is. "unsafe { ... }" is an expression, but "unsafe fn" is an item.
pub fn classify(entry: []const u8) Kind {
    const text = std.mem.trim(u8, entry, " \t\r\n");
    if (text.len == 0) return .empty;
    if (text[0] == ':') return .command;
    var words = std.mem.tokenizeAny(u8, skipAttributes(text), " \t\r\n{(<");
    while (words.next()) |word| {
        if (isWord(word, &item_words)) return .item;
        if (!isWord(word, &modifier_words)) break;
    }
    if (std.mem.startsWith(u8, text, "let ") or std.mem.endsWith(u8, text, ";")) return .statement;
    return .expression;
}

/// Whether the entry has unclosed brackets or an unclosed string, and so goes on in the
/// next line. Comments and the insides of strings and characters don't count.
pub fn needsMore(text: []const u8) bool {
    var depth: isize = 0;
    var index: usize = 0;
    while (index < text.len) : (index += 1) {
        const character = text[index];
        switch (character) {
            '(', '[', '{' => depth += 1,
            ')', ']', '}' => depth -= 1,
            '/' => if (index + 1 < text.len and text[index + 1] == '/') {
                index = std.mem.indexOfScalarPos(u8, text, index, '\n') orelse text.len;
            } else if (index + 1 < text.len and text[index + 1] == '*') {
                index = (std.mem.indexOfPos(u8, text, index + 2, "*/") orelse return true) + 1;
            },
            '"' => {
                index += 1;
                while (index < text.len and text[index] != '"') : (index += 1) {
                    if (text[index] == '\\') index += 1;
                }
                if (index >= text.len) return true;
            },
            // A character such as 'a' or '\n'; a lifetime such as 'a has no closing quote.
            '\'' => if (index + 2 < text.len and text[index + 1] == '\\') {
                index = std.mem.indexOfScalarPos(u8, text, index + 2, '\'') orelse index;
            } else if (index + 2 < text.len and text[index + 2] == '\'') {
                index += 2;
            },
            else => {},
        }
    }
    return depth > 0;
}

/// Writes the program for an entry: the items, a helper that shows a value, and main with
/// the statements, the marker and the entry.
pub fn generate(items: []const u8, statements: []const u8, entry: []const u8, kind: Kind, buffer: []u8) ![]const u8 {
    var writer: std.Io.Writer = .fixed(buffer);
    try writer.writeAll("#![allow(warnings)]\n");
    try writer.writeAll(items);
    if (kind == .item) try writer.print("{s}\n", .{entry});
    // A value of () shows nothing, as after a loop or println!.
    try writer.writeAll("fn __qubix_show<T: ::std::fmt::Debug>(value: T) {\n" ++
        "    let text = format!(\"{:?}\", value);\n" ++
        "    if text != \"()\" { println!(\"{}\", text); }\n}\n");
    try writer.writeAll("fn main() {\n");
    try writer.writeAll(statements);
    try writer.print("println!(\"{s}\"); eprintln!(\"{s}\");\n", .{ marker, marker });
    switch (kind) {
        .statement => try writer.print("{s}\n", .{entry}),
        .expression => try writer.print("__qubix_show({{\n{s}\n}});\n", .{entry}),
        else => {},
    }
    try writer.writeAll("}\n");
    return writer.buffered();
}

/// What the program printed after the marker, which the new entry printed. Without the
/// marker, an earlier line failed first, and everything shows.
pub fn afterMarker(output: []const u8) []const u8 {
    const line = marker ++ "\n";
    const start = std.mem.indexOf(u8, output, line) orelse return output;
    return output[start + line.len ..];
}

/// The answer to one entry.
pub const Answer = struct {
    /// What to show: the output, or rustc's errors. Owned by the caller's allocator.
    text: []u8,
    /// Whether the entry was kept in the session.
    kept: bool,
};

/// Text that grows up to a fixed size, such as the session's items.
const Part = struct {
    bytes: [max_session]u8 = undefined,
    len: usize = 0,

    fn slice(self: *const Part) []const u8 {
        return self.bytes[0..self.len];
    }

    fn add(self: *Part, entry: []const u8) bool {
        if (self.len + entry.len + 1 > self.bytes.len) return false;
        @memcpy(self.bytes[self.len..][0..entry.len], entry);
        self.bytes[self.len + entry.len] = '\n';
        self.len += entry.len + 1;
        return true;
    }
};

pub const Session = struct {
    items: Part = .{},
    statements: Part = .{},
    /// The folder where the program is built.
    folder: []const u8,

    pub fn reset(self: *Session) void {
        self.items.len = 0;
        self.statements.len = 0;
    }

    /// Builds the program with the entry, and for anything but an item runs it. On success
    /// an item or a statement is kept. `compiling` is called while rustc works.
    pub fn evaluate(self: *Session, io: std.Io, gpa: std.mem.Allocator, entry: []const u8, compiling: ?*const fn (bool) void) !Answer {
        const kind = classify(entry);
        const buffer = try gpa.alloc(u8, max_program);
        defer gpa.free(buffer);
        const program = generate(self.items.slice(), self.statements.slice(), entry, kind, buffer) catch
            return .{ .text = try gpa.dupe(u8, "The session is too long. :reset starts again.\n"), .kept = false };

        const cwd = std.Io.Dir.cwd();
        try cwd.createDirPath(io, self.folder);
        var source_buffer: [1024]u8 = undefined;
        var binary_buffer: [1024]u8 = undefined;
        const source = try std.fmt.bufPrint(&source_buffer, "{s}/main.rs", .{self.folder});
        const binary = try std.fmt.bufPrint(&binary_buffer, "{s}/{s}", .{ self.folder, program_name });
        try cwd.writeFile(io, .{ .sub_path = source, .data = program });

        if (compiling) |status| status(true);
        // In the folder, so that rustc's errors name main.rs and not a long path.
        const built = std.process.run(gpa, io, .{ .argv = &.{ "rustc", "--edition", "2021", "-o", program_name, "main.rs" }, .cwd = .{ .path = self.folder } });
        if (compiling) |status| status(false);
        const compiled = try built;
        defer gpa.free(compiled.stdout);
        if (!compiled.term.success()) return .{ .text = compiled.stderr, .kept = false };
        gpa.free(compiled.stderr);
        if (kind == .item) {
            if (!self.items.add(entry)) return .{ .text = try gpa.dupe(u8, "The session is full. :reset starts again.\n"), .kept = false };
            return .{ .text = try gpa.dupe(u8, ""), .kept = true };
        }

        const ran = try std.process.run(gpa, io, .{ .argv = &.{binary} });
        defer gpa.free(ran.stdout);
        defer gpa.free(ran.stderr);
        const text = try std.mem.concat(gpa, u8, &.{ afterMarker(ran.stdout), afterMarker(ran.stderr) });
        // A statement that fails would stop every later program before its marker.
        const kept = kind == .statement and ran.term.success() and self.statements.add(entry);
        return .{ .text = text, .kept = kept };
    }

    /// The session as :show writes it.
    pub fn show(self: *const Session, writer: *std.Io.Writer) !void {
        if (self.items.len + self.statements.len == 0) return writer.writeAll("The session is empty.\n");
        try writer.writeAll(self.items.slice());
        try writer.writeAll(self.statements.slice());
    }
};

// Big buffers stay out of the stack.
var session: Session = .{ .folder = "" };
var editor: line_editor.LineEditor = .{};
var entry_buffer: [max_entry]u8 = undefined;
var input_buffer: [max_entry]u8 = undefined;
var output_buffer: [4096]u8 = undefined;

const Console = struct {
    io: std.Io,
    raw: ?line_editor.RawMode,
    reader: std.Io.File.Reader,

    fn write(self: *Console, bytes: []const u8) void {
        std.Io.File.stdout().writeStreamingAll(self.io, bytes) catch {};
    }

    /// One line, or null at the end of the input. In raw mode the line editor reads keys.
    fn readLine(self: *Console, prompt: []const u8) ?[]const u8 {
        self.write(prompt);
        if (self.raw == null) {
            const line = self.reader.interface.takeDelimiter('\n') catch return null;
            return std.mem.trimEnd(u8, line orelse return null, "\r");
        }
        editor.clear();
        while (true) {
            var byte: [1]u8 = undefined;
            const count = std.Io.File.stdin().readStreaming(self.io, &.{&byte}) catch return null;
            if (count == 0) return null;
            var redraw: [line_editor.max_line + 64]u8 = undefined;
            switch (editor.feed(byte[0])) {
                .none => {},
                .redraw => self.write(editor.render(prompt, &redraw)),
                .done => {
                    self.write("\r\n");
                    editor.remember(editor.line());
                    return editor.line();
                },
                .cancel => {
                    self.write("^C\r\n");
                    editor.clear();
                    return "";
                },
                .end => {
                    self.write("\r\n");
                    return null;
                },
            }
        }
    }
};

var console_for_status: ?*Console = null;

/// Shows "compiling..." while rustc runs, on a terminal only, and then clears it.
fn showCompiling(active: bool) void {
    const console = console_for_status orelse return;
    if (console.raw == null) return;
    console.write(if (active) "compiling\xe2\x80\xa6" else "\r\x1b[K");
}

/// Writes text with each LF as CRLF, as the raw terminal needs.
fn writeOutput(console: *Console, text: []const u8) void {
    var lines = std.mem.splitScalar(u8, text, '\n');
    var first = true;
    while (lines.next()) |line| {
        if (!first) console.write(if (console.raw != null) "\r\n" else "\n");
        console.write(line);
        first = false;
    }
}

/// Runs the prompt until :quit, Ctrl+D or the end of the input.
pub fn run(init: std.process.Init, home: []const u8) !void {
    const io = init.io;
    const gpa = init.gpa;
    var folder_buffer: [1024]u8 = undefined;
    session = .{ .folder = try std.fmt.bufPrint(&folder_buffer, "{s}/{s}", .{ home, cache }) };
    var console: Console = .{ .io = io, .raw = line_editor.RawMode.enter(), .reader = std.Io.File.stdin().reader(io, &input_buffer) };
    defer if (console.raw) |*raw| raw.leave();
    console_for_status = &console;
    writeOutput(&console, "Rust prompt. :help lists the commands.\n");

    while (true) {
        var length: usize = 0;
        var line = console.readLine(prompt_text) orelse break;
        while (true) {
            if (length + line.len + 1 > entry_buffer.len) break;
            if (length > 0) {
                entry_buffer[length] = '\n';
                length += 1;
            }
            @memcpy(entry_buffer[length..][0..line.len], line);
            length += line.len;
            if (!needsMore(entry_buffer[0..length])) break;
            line = console.readLine(continuation_text) orelse break;
        }
        const entry = std.mem.trim(u8, entry_buffer[0..length], " \t\r\n");
        switch (classify(entry)) {
            .empty => continue,
            .command => {
                if (std.mem.eql(u8, entry, ":quit") or std.mem.eql(u8, entry, ":q")) break;
                if (std.mem.eql(u8, entry, ":help")) {
                    writeOutput(&console, help);
                } else if (std.mem.eql(u8, entry, ":reset")) {
                    session.reset();
                    writeOutput(&console, "The session is empty again.\n");
                } else if (std.mem.eql(u8, entry, ":show")) {
                    var writer: std.Io.Writer = .fixed(&output_buffer);
                    session.show(&writer) catch {};
                    writeOutput(&console, writer.buffered());
                } else writeOutput(&console, "Unknown command. :help lists them.\n");
                continue;
            },
            else => {},
        }
        // The program gets the terminal as it was, with Ctrl+C working.
        const was_raw = console.raw;
        if (was_raw) |raw| raw.leave();
        const evaluated = session.evaluate(io, gpa, entry, showCompiling);
        if (was_raw) |raw| console.raw = line_editor.RawMode.enter() orelse raw;
        const answer = evaluated catch |err| {
            writeOutput(&console, if (err == error.FileNotFound) "rustc isn't installed.\n" else "The entry couldn't run.\n");
            continue;
        };
        defer gpa.free(answer.text);
        writeOutput(&console, answer.text);
    }
}

test "lines are items, statements or expressions" {
    try std.testing.expectEqual(Kind.item, classify("fn square(n: i32) -> i32 { n * n }"));
    try std.testing.expectEqual(Kind.item, classify("pub struct Point { x: i32 }"));
    try std.testing.expectEqual(Kind.item, classify("#[derive(Debug)]\nenum Colour { Red }"));
    try std.testing.expectEqual(Kind.item, classify("use std::collections::HashMap;"));
    try std.testing.expectEqual(Kind.item, classify("const LIMIT: u32 = 3;"));
    try std.testing.expectEqual(Kind.item, classify("unsafe fn danger() {}"));
    try std.testing.expectEqual(Kind.item, classify("impl<T> Trait for T {}"));
    try std.testing.expectEqual(Kind.statement, classify("let x = 21;"));
    try std.testing.expectEqual(Kind.statement, classify("let mut list = vec![1,\n2];"));
    try std.testing.expectEqual(Kind.statement, classify("println!(\"hi\");"));
    try std.testing.expectEqual(Kind.expression, classify("x * 9 / 5 + 32"));
    try std.testing.expectEqual(Kind.expression, classify("unsafe { 1 }"));
    try std.testing.expectEqual(Kind.expression, classify("functional(3)"));
    try std.testing.expectEqual(Kind.expression, classify("if x > 1 { \"big\" } else { \"small\" }"));
    try std.testing.expectEqual(Kind.command, classify(" :help "));
    try std.testing.expectEqual(Kind.empty, classify("  \n"));
}

test "unclosed brackets and strings go on in the next line" {
    try std.testing.expect(needsMore("fn square(n: i32) -> i32 {"));
    try std.testing.expect(needsMore("fn square(n: i32) -> i32 {\n    n * n"));
    try std.testing.expect(!needsMore("fn square(n: i32) -> i32 {\n    n * n\n}"));
    try std.testing.expect(needsMore("let v = vec![1,"));
    try std.testing.expect(needsMore("let s = \"open"));
    try std.testing.expect(!needsMore("let s = \"{ (\";"));
    try std.testing.expect(!needsMore("let c = '{';"));
    try std.testing.expect(!needsMore("let c = '\\'';"));
    try std.testing.expect(!needsMore("fn f<'a>(s: &'a str) -> &'a str { s }"));
    try std.testing.expect(!needsMore("1 + 2 // a { comment"));
    try std.testing.expect(needsMore("/* not closed"));
    try std.testing.expect(!needsMore("}"));
}

test "the program has items at the top, statements in main, and the entry after the marker" {
    var buffer: [4096]u8 = undefined;
    const program = try generate("fn square(n: i32) -> i32 { n * n }\n", "let x = 21;\n", "square(x)", .expression, &buffer);
    const item = std.mem.indexOf(u8, program, "fn square").?;
    const main = std.mem.indexOf(u8, program, "fn main() {").?;
    const statement = std.mem.indexOf(u8, program, "let x = 21;").?;
    const mark = std.mem.indexOf(u8, program, "println!(\"" ++ marker).?;
    const entry = std.mem.indexOf(u8, program, "__qubix_show({\nsquare(x)\n});").?;
    try std.testing.expect(item < main and main < statement and statement < mark and mark < entry);
    const with_item = try generate("", "", "struct Unit;", .item, &buffer);
    try std.testing.expect(std.mem.indexOf(u8, with_item, "struct Unit;\n").? < std.mem.indexOf(u8, with_item, "fn main").?);
    const with_statement = try generate("", "", "let y = 2;", .statement, &buffer);
    try std.testing.expect(std.mem.endsWith(u8, with_statement, "\nlet y = 2;\n}\n"));
    var small: [16]u8 = undefined;
    try std.testing.expectError(error.WriteFailed, generate("", "", "1", .expression, &small));
}

test "only the output after the marker shows" {
    try std.testing.expectEqualStrings("144\n", afterMarker("earlier\n" ++ marker ++ "\n144\n"));
    try std.testing.expectEqualStrings("", afterMarker(marker ++ "\n"));
    try std.testing.expectEqualStrings("panicked early\n", afterMarker("panicked early\n"));
}

/// Whether rustc runs here, for the test that needs it.
fn hasRustc() bool {
    const result = std.process.run(std.testing.allocator, std.testing.io, .{ .argv = &.{ "rustc", "--version" } }) catch return false;
    std.testing.allocator.free(result.stdout);
    std.testing.allocator.free(result.stderr);
    return result.term.success();
}

fn expectAnswer(current: *Session, entry: []const u8, expected: []const u8, kept: bool) !void {
    const answer = try current.evaluate(std.testing.io, std.testing.allocator, entry, null);
    defer std.testing.allocator.free(answer.text);
    try std.testing.expectEqualStrings(expected, answer.text);
    try std.testing.expectEqual(kept, answer.kept);
}

var test_session: Session = .{ .folder = "" };

test "a session with rustc keeps its lines and shows only new output" {
    if (!hasRustc()) return error.SkipZigTest;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var folder: [1024]u8 = undefined;
    test_session = .{ .folder = try std.fmt.bufPrint(&folder, ".zig-cache/tmp/{s}/prompt", .{directory.sub_path}) };
    const current = &test_session;
    try expectAnswer(current, "let x = 21;", "", true);
    try expectAnswer(current, "x * 9 / 5 + 32", "69\n", false);
    try expectAnswer(current, "fn square(n: i32) -> i32 { n * n }", "", true);
    try expectAnswer(current, "square(12)", "144\n", false);
    try expectAnswer(current, "println!(\"once\");", "once\n", true);
    // The earlier println! runs again, but only the new entry's output shows.
    try expectAnswer(current, "x", "21\n", false);

    const items = current.items.len;
    const statements = current.statements.len;
    const failed = try current.evaluate(std.testing.io, std.testing.allocator, "let y: i32 = \"no\";", null);
    defer std.testing.allocator.free(failed.text);
    try std.testing.expect(!failed.kept);
    try std.testing.expect(std.mem.indexOf(u8, failed.text, "error") != null);
    try std.testing.expectEqual(items, current.items.len);
    try std.testing.expectEqual(statements, current.statements.len);
    try expectAnswer(current, "square(x)", "441\n", false);
}
