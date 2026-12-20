//! How the interactive prompt talks to each language's interpreter: the command that starts
//! it, what it is sent first, how it shows that an entry has finished, and which lines of
//! its output are errors.
//!
//! Python and OCaml are asked to print marks as their prompts, which no program prints by
//! chance. evcxr's prompt can't be changed, but its --ide-mode prints a mark after each entry
//! that says whether it failed. Python's error stream is wrapped in marks as well; OCaml
//! writes errors to its standard output, so they are told apart by how they start.

const std = @import("std");
const language = @import("language.zig");
const transcript = @import("transcript.zig");

pub const Dialect = struct {
    /// The interpreter, found in PATH.
    tool: language.Tool,
    /// Its arguments, after its name.
    arguments: []const []const u8 = &.{},
    /// Environment variables it gets besides the app's.
    variables: []const [2][]const u8 = &.{},
    /// Typed in once at the start, before the first entry. What it prints is not shown.
    setup: []const u8 = "",
    reader: transcript.Options = .{},
    /// Whether the interpreter asks for the next line of an unfinished entry itself. If not,
    /// the screen decides with needsMore, and sends the entry when it is complete.
    asks_for_more: bool = true,
    /// What joins the lines of an entry that the screen sends at once.
    joiner: []const u8 = "\n",
    /// The prompt, and the prompt of a further line of an entry.
    mark: []const u8,
    continuation_mark: []const u8,
    /// Says whether a line of output is an error, for an interpreter that doesn't mark them.
    is_failure: ?*const fn (state: *bool, text: []const u8) bool = null,
};

/// Python 3's own prompt without readline: the basic one, which reads lines from the
/// terminal as they come. readline would echo and redraw the line, and the screen edits the
/// line itself. -c runs this before the prompt; it sets the prompts to marks, wraps the error
/// stream in marks, and removes the hook through which Python would load readline.
const python_setup =
    \\import sys
    \\sys.ps1 = '\x1eready\x1f'
    \\sys.ps2 = '\x1emore\x1f'
    \\class QubixErrors:
    \\    def __init__(self, stream): self.stream = stream
    \\    def write(self, text):
    \\        self.stream.write('\x0e' + text + '\x0f')
    \\        self.stream.flush()
    \\        return len(text)
    \\    def __getattr__(self, name): return getattr(self.stream, name)
    \\sys.stderr = QubixErrors(sys.stderr)
    \\if hasattr(sys, '__interactivehook__'): del sys.__interactivehook__
    \\del QubixErrors
;

/// The toplevel reads its prompts through Toploop.read_interactive_input, which comes with
/// the compiler's libraries: "# " starts an entry, and anything else continues one.
const ocaml_setup =
    \\#directory "+compiler-libs";;
    \\let () = let read = !Toploop.read_interactive_input in Toploop.read_interactive_input := (fun prompt buffer length -> read (if prompt = "# " then "\x1eready\x1f" else "\x1emore\x1f") buffer length);;
    \\
;

/// Programs that a dumb terminal can't show colours or redraws to.
const plain_terminal = [_][2][]const u8{ .{ "TERM", "dumb" }, .{ "NO_COLOR", "1" } };

/// Whether a line of the OCaml toplevel's output is an error. An error, a warning or an
/// exception starts with its place or its word; the lines after it belong to it, until a
/// value is shown, as after a warning.
pub fn ocamlIsFailure(in_failure: *bool, text: []const u8) bool {
    const starts = [_][]const u8{ "Line ", "File \"", "Characters ", "Error:", "Warning ", "Alert ", "Exception:", "Interrupted." };
    const values = [_][]const u8{ "- :", "val ", "type ", "module ", "exception ", "class ", "external " };
    for (starts) |start| if (std.mem.startsWith(u8, text, start)) {
        in_failure.* = true;
    };
    for (values) |value| if (std.mem.startsWith(u8, text, value)) {
        in_failure.* = false;
    };
    return in_failure.*;
}

pub fn of(chosen: language.Language) Dialect {
    return switch (chosen) {
        .python => .{
            .tool = .python3,
            .arguments = &.{ "-q", "-i", "-c", python_setup },
            .variables = &(plain_terminal ++ [_][2][]const u8{ .{ "PYTHON_BASIC_REPL", "1" }, .{ "PYTHON_COLORS", "0" } }),
            .mark = ">>>",
            .continuation_mark = "...",
        },
        .ocaml => .{
            .tool = .ocaml,
            .variables = &plain_terminal,
            .setup = ocaml_setup,
            .mark = "#",
            .continuation_mark = " ",
            .is_failure = ocamlIsFailure,
        },
        .rust => .{
            .tool = .evcxr,
            // Without readline, evcxr reads plain lines, where U+2028 stands for a newline.
            .arguments = &.{ "--disable-readline", "--ide-mode" },
            .variables = &plain_terminal,
            .reader = .{ .prompt = ">> ", .done_marks = true },
            .asks_for_more = false,
            .joiner = "\u{2028}",
            .mark = ">>",
            .continuation_mark = "..",
        },
    };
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

test "OCaml's errors, warnings and exceptions are failures, and values aren't" {
    var in_failure = false;
    const lines = [_]struct { []const u8, bool }{
        .{ "- : int = 69", false },
        .{ "Line 1, characters 4-7:", true },
        .{ "1 | 1 + \"a\";;", true },
        .{ "Error: This constant has type string", true },
        .{ "         int", true },
        .{ "Warning 26 [unused-var]: unused variable y.", true },
        .{ "", true },
        .{ "val f : 'a -> 'a = <fun>", false },
        .{ "hi", false },
        .{ "Exception: Failure \"hd\".", true },
        .{ "Interrupted.", true },
    };
    for (lines) |pair| try std.testing.expectEqual(pair[1], ocamlIsFailure(&in_failure, pair[0]));
}

test "each language has its interpreter and prompts" {
    for (std.enums.values(language.Language)) |chosen| {
        const dialect = of(chosen);
        try std.testing.expect(dialect.mark.len > 0 and dialect.continuation_mark.len > 0);
        try std.testing.expectEqual(chosen.info().prompt_tool, dialect.tool);
        try std.testing.expect(dialect.asks_for_more == (dialect.reader.prompt == null));
    }
    // The marks in the setups are the reader's.
    try std.testing.expect(std.mem.indexOf(u8, python_setup, "'\\x1eready\\x1f'") != null);
    try std.testing.expect(std.mem.indexOf(u8, ocaml_setup, "\"\\x1emore\\x1f\"") != null);
    try std.testing.expectEqualStrings("\x1eready\x1f", transcript.ready_mark);
}
