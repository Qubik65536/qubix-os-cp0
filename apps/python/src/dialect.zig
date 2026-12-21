//! How the interactive prompt talks to each language's interpreter: the command that starts
//! it, what it is sent first, how it shows that an entry has finished, and which lines of
//! its output are errors.
//!
//! Python and OCaml are asked to print marks as their prompts, which no program prints by
//! chance. Python's error stream is wrapped in marks as well; OCaml writes errors to its
//! standard output, so they are told apart by how they start. Go's yaegi can't change its
//! prompts, "> " and ". ", so they count only when the output stops right after them; its
//! errors are told apart by how they start. Rust has no prompt.
//!
//! A file run on the output screen has no prompts and no marks: its errors are told apart by
//! how they start, in every language.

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
    /// The prompt, and the prompt of a further line of an entry.
    mark: []const u8,
    continuation_mark: []const u8,
    /// Says whether a line of output is an error, for an interpreter that doesn't mark them.
    is_failure: ?*const fn (state: *bool, text: []const u8) bool = null,
    /// The prompts an interpreter prints as they are, for one that can't print marks. They
    /// count when the output stops right after them.
    plain_prompts: ?struct { ready: []const u8, more: []const u8 } = null,
    /// Ctrl+C ends the interpreter instead of the entry, as SIGINT ends yaegi.
    interrupt_ends: bool = false,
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

/// Whether a line of yaegi's output is an error: a compile error ("eval:1:5: ..."), a panic
/// or a runtime error ("vm eval: ..."). Each takes one line.
pub fn goIsFailure(in_failure: *bool, text: []const u8) bool {
    const starts = [_][]const u8{ "eval:", "vm eval:", "panic:", "runtime error:" };
    in_failure.* = false;
    for (starts) |start| if (std.mem.startsWith(u8, text, start)) {
        in_failure.* = true;
    };
    return in_failure.*;
}

/// Whether a line of Python's output, run from a file, is an error: a traceback or a syntax
/// error starts one, and the lines after it belong to it, as Python ends with them.
pub fn pythonIsFailure(in_failure: *bool, text: []const u8) bool {
    const starts = [_][]const u8{ "Traceback (most recent call last):", "  File \"" };
    for (starts) |start| if (std.mem.startsWith(u8, text, start)) {
        in_failure.* = true;
    };
    return in_failure.*;
}

/// Whether a line of a Rust build or program is an error: rustc's and cargo's errors, and a
/// panic, which the program ends with.
pub fn rustIsFailure(in_failure: *bool, text: []const u8) bool {
    const starts = [_][]const u8{ "error", "thread '" };
    for (starts) |start| if (std.mem.startsWith(u8, text, start)) {
        in_failure.* = true;
    };
    return in_failure.*;
}

/// Whether a line of a Go file run in yaegi is an error: as at the prompt, or one that
/// names its place in a file, such as "golang/hello.go:3:2: undefined: x".
pub fn goFileIsFailure(in_failure: *bool, text: []const u8) bool {
    if (goIsFailure(in_failure, text)) return true;
    const place = std.mem.indexOf(u8, text, ".go:") orelse return false;
    const after = text[place + ".go:".len ..];
    in_failure.* = after.len > 0 and std.ascii.isDigit(after[0]);
    return in_failure.*;
}

/// How the output screen reads a file run of the language. Only its tool, which names it,
/// its variables and its errors count.
pub fn ofRun(chosen: language.Language) Dialect {
    return .{
        .tool = chosen.info().file_tool,
        .variables = &plain_terminal,
        .mark = "",
        .continuation_mark = "",
        .is_failure = switch (chosen) {
            .python => pythonIsFailure,
            .ocaml => ocamlIsFailure,
            .rust => rustIsFailure,
            .go => goFileIsFailure,
        },
    };
}

/// The language's dialect, or null for a language without a prompt.
pub fn of(chosen: language.Language) ?Dialect {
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
        .rust => null,
        .go => .{
            .tool = .yaegi,
            .arguments = &.{"-i"},
            .variables = &plain_terminal,
            .mark = ">",
            .continuation_mark = ".",
            .is_failure = goIsFailure,
            .plain_prompts = .{ .ready = "> ", .more = ". " },
            .interrupt_ends = true,
        },
    };
}

test "yaegi's errors and panics are failures, and values aren't" {
    var in_failure = false;
    const lines = [_]struct { []const u8, bool }{
        .{ "69", false },
        .{ "eval:1:1: invalid operation: \"a\" + c (mismatched types untyped string and int)", true },
        .{ "vm eval: panic: boom", true },
        .{ "vm eval: runtime error: index out of range [3] with length 1", true },
        .{ "144", false },
    };
    for (lines) |pair| try std.testing.expectEqual(pair[1], goIsFailure(&in_failure, pair[0]));
}

test "a file run's errors are told apart in each language" {
    const cases = [_]struct { language.Language, []const struct { []const u8, bool } }{
        .{ .python, &.{ .{ "69.8", false }, .{ "Traceback (most recent call last):", true }, .{ "    print(c)", true }, .{ "NameError: name 'c' is not defined", true } } },
        .{ .python, &.{ .{ "  File \"python/bad.py\", line 1", true }, .{ "SyntaxError: invalid syntax", true } } },
        .{ .rust, &.{ .{ "   Compiling counter v0.1.0", false }, .{ "error[E0425]: cannot find value `x` in this scope", true }, .{ " --> src/main.rs:2:20", true } } },
        .{ .rust, &.{ .{ "Hello, world!", false }, .{ "thread 'main' panicked at src/main.rs:2:5:", true } } },
        .{ .go, &.{ .{ "69.8", false }, .{ "golang/hello.go:3:2: undefined: x", true }, .{ "see golang/notes.go: done", false }, .{ "panic: boom", true } } },
        .{ .ocaml, &.{ .{ "69.8", false }, .{ "Exception: Not_found.", true } } },
    };
    for (cases) |case| {
        const check = ofRun(case[0]).is_failure.?;
        var in_failure = false;
        for (case[1]) |pair| try std.testing.expectEqual(pair[1], check(&in_failure, pair[0]));
    }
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

test "each language with a prompt has its interpreter and prompts" {
    for (std.enums.values(language.Language)) |chosen| {
        const prompt = chosen.info().prompt orelse {
            try std.testing.expectEqual(null, of(chosen));
            continue;
        };
        const dialect = of(chosen).?;
        try std.testing.expect(dialect.mark.len > 0 and dialect.continuation_mark.len > 0);
        try std.testing.expectEqual(prompt.tool, dialect.tool);
        try std.testing.expectEqualStrings(prompt.mark, dialect.mark);
    }
    // The marks in the setups are the reader's.
    try std.testing.expect(std.mem.indexOf(u8, python_setup, "'\\x1eready\\x1f'") != null);
    try std.testing.expect(std.mem.indexOf(u8, ocaml_setup, "\"\\x1emore\\x1f\"") != null);
    try std.testing.expectEqualStrings("\x1eready\x1f", transcript.ready_mark);
}
