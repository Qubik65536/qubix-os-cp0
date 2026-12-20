//! Syntax highlighting: a simple tokenizer that marks keywords, strings, comments and numbers.
//! The file's extension chooses the language.

const std = @import("std");
const text = @import("text.zig");

pub const Language = enum { plain, zig, c, cpp, rust, ocaml, python, shell, markdown, json, toml, yaml };

pub const Class = enum(u8) { plain, keyword, string, comment, number };

/// What a line leaves open for the next one.
pub const State = struct {
    /// How deep inside block comments, which OCaml and Rust nest.
    comment_depth: u8 = 0,
    /// The quote of a triple-quoted string that is still open, or 0.
    long_string: u8 = 0,
    /// Inside a fenced block of code in Markdown.
    code_block: bool = false,
};

const extensions = [_]struct { []const u8, Language }{
    .{ ".zig", .zig },           .{ ".zon", .zig },      .{ ".c", .c },           .{ ".h", .c },
    .{ ".cpp", .cpp },           .{ ".cc", .cpp },       .{ ".cxx", .cpp },       .{ ".hpp", .cpp },
    .{ ".hh", .cpp },            .{ ".hxx", .cpp },      .{ ".rs", .rust },       .{ ".ml", .ocaml },
    .{ ".mli", .ocaml },         .{ ".py", .python },    .{ ".sh", .shell },      .{ ".bash", .shell },
    .{ ".zsh", .shell },         .{ ".bashrc", .shell }, .{ ".profile", .shell }, .{ ".md", .markdown },
    .{ ".markdown", .markdown }, .{ ".json", .json },    .{ ".toml", .toml },     .{ ".yaml", .yaml },
    .{ ".yml", .yaml },
};

/// The language of a file, by its extension, or else by the program its first line names.
pub fn detect(path: []const u8, first_line: []const u8) Language {
    const name = std.fs.path.basename(path);
    if (std.mem.findScalarLast(u8, name, '.')) |dot| {
        for (extensions) |entry| if (std.ascii.eqlIgnoreCase(entry[0], name[dot..])) return entry[1];
    }
    if (std.mem.startsWith(u8, first_line, "#!")) {
        if (std.mem.find(u8, first_line, "python") != null) return .python;
        if (std.mem.find(u8, first_line, "sh") != null) return .shell;
    }
    return .plain;
}

const Rules = struct {
    keywords: []const []const u8 = &.{},
    line_comment: []const u8 = "",
    /// The line comment needs a space or the start of the line before it, as # in shell.
    comment_after_space: bool = false,
    block_open: []const u8 = "",
    block_close: []const u8 = "",
    nested: bool = false,
    quotes: []const u8 = "\"",
    /// ' starts a character only when a quote closes it soon after, so that a Rust lifetime
    /// or an OCaml type variable stays plain.
    characters: bool = false,
    triple_quotes: bool = false,
    /// Two backslashes start a line of a multiline string, in Zig.
    line_strings: bool = false,
    /// A # at the start of a line is a preprocessor directive, in C.
    directives: bool = false,
    /// @name is a builtin function, in Zig.
    builtins: bool = false,
    /// A string followed by a colon is a key, in JSON.
    keys: bool = false,
};

const c_keywords = [_][]const u8{
    "auto",   "break",    "case",     "char",     "const", "continue", "default", "do",     "double",
    "else",   "enum",     "extern",   "float",    "for",   "goto",     "if",      "inline", "int",
    "long",   "register", "restrict", "return",   "short", "signed",   "sizeof",  "static", "struct",
    "switch", "typedef",  "union",    "unsigned", "void",  "volatile", "while",   "bool",   "true",
    "false",  "NULL",
};

const cpp_keywords = c_keywords ++ [_][]const u8{
    "class",       "namespace",    "template",         "typename",   "public", "private",  "protected", "virtual",
    "override",    "new",          "delete",           "this",       "using",  "try",      "catch",     "throw",
    "nullptr",     "constexpr",    "noexcept",         "operator",   "friend", "explicit", "mutable",   "final",
    "static_cast", "dynamic_cast", "reinterpret_cast", "const_cast",
};

const languages = struct {
    const zig: Rules = .{
        .keywords = &.{
            "addrspace",   "align",     "allowzero",   "and",       "anyframe", "anytype", "asm",    "break",
            "callconv",    "catch",     "comptime",    "const",     "continue", "defer",   "else",   "enum",
            "errdefer",    "error",     "export",      "extern",    "fn",       "for",     "if",     "inline",
            "linksection", "noalias",   "noinline",    "nosuspend", "opaque",   "or",      "orelse", "packed",
            "pub",         "resume",    "return",      "struct",    "suspend",  "switch",  "test",   "threadlocal",
            "try",         "union",     "unreachable", "var",       "volatile", "while",   "true",   "false",
            "null",        "undefined",
        },
        .line_comment = "//",
        .characters = true,
        .line_strings = true,
        .builtins = true,
    };
    const c: Rules = .{ .keywords = &c_keywords, .line_comment = "//", .block_open = "/*", .block_close = "*/", .characters = true, .directives = true };
    const cpp: Rules = .{ .keywords = &cpp_keywords, .line_comment = "//", .block_open = "/*", .block_close = "*/", .characters = true, .directives = true };
    const rust: Rules = .{
        .keywords = &.{
            "as",     "async", "await", "break", "const",  "continue", "crate", "dyn",   "else",   "enum",
            "extern", "false", "fn",    "for",   "if",     "impl",     "in",    "let",   "loop",   "match",
            "mod",    "move",  "mut",   "pub",   "ref",    "return",   "self",  "Self",  "static", "struct",
            "super",  "trait", "true",  "type",  "unsafe", "use",      "where", "while",
        },
        .line_comment = "//",
        .block_open = "/*",
        .block_close = "*/",
        .nested = true,
        .characters = true,
    };
    const ocaml: Rules = .{
        .keywords = &.{
            "and",      "as",      "assert", "begin",     "class",    "constraint", "do",          "done",
            "downto",   "else",    "end",    "exception", "external", "false",      "for",         "fun",
            "function", "functor", "if",     "in",        "include",  "inherit",    "initializer", "lazy",
            "let",      "match",   "method", "module",    "mutable",  "new",        "nonrec",      "object",
            "of",       "open",    "or",     "private",   "rec",      "sig",        "struct",      "then",
            "to",       "true",    "try",    "type",      "val",      "virtual",    "when",        "while",
            "with",
        },
        .block_open = "(*",
        .block_close = "*)",
        .nested = true,
        .characters = true,
    };
    const python: Rules = .{
        .keywords = &.{
            "False", "None",     "True",  "and",    "as",   "assert", "async",  "await",    "break",
            "class", "continue", "def",   "del",    "elif", "else",   "except", "finally",  "for",
            "from",  "global",   "if",    "import", "in",   "is",     "lambda", "nonlocal", "not",
            "or",    "pass",     "raise", "return", "try",  "while",  "with",   "yield",    "match",
            "case",
        },
        .line_comment = "#",
        .quotes = "\"'",
        .triple_quotes = true,
    };
    const shell: Rules = .{
        .keywords = &.{
            "if",     "then",  "else",     "elif", "fi",       "for",    "while", "until",  "do",
            "done",   "case",  "esac",     "in",   "function", "return", "local", "export", "readonly",
            "select", "break", "continue", "exit", "shift",    "set",    "unset",
        },
        .line_comment = "#",
        .comment_after_space = true,
        .quotes = "\"'",
    };
    const json: Rules = .{ .keywords = &.{ "true", "false", "null" }, .line_comment = "//", .keys = true };
    const toml: Rules = .{ .keywords = &.{ "true", "false" }, .line_comment = "#", .quotes = "\"'", .triple_quotes = true };
    const yaml: Rules = .{
        .keywords = &.{ "true", "false", "null", "yes", "no", "on", "off" },
        .line_comment = "#",
        .comment_after_space = true,
        .quotes = "\"'",
    };
};

/// Where a tokenizer writes the class of each byte. Without classes it only follows the state.
const Marks = struct {
    classes: ?[]Class,

    fn set(self: Marks, from: usize, to: usize, class: Class) void {
        if (self.classes) |classes| @memset(classes[from..to], class);
    }
};

fn isIdentifierStart(character: u8) bool {
    return std.ascii.isAlphabetic(character) or character == '_';
}

fn isIdentifier(character: u8) bool {
    return std.ascii.isAlphanumeric(character) or character == '_';
}

fn identifierEnd(line: []const u8, from: usize) usize {
    var end = from;
    while (end < line.len and isIdentifier(line[end])) end += 1;
    return end;
}

fn firstNonBlank(line: []const u8) usize {
    return std.mem.findNone(u8, line, " \t") orelse line.len;
}

fn isKeyword(rules: Rules, word: []const u8) bool {
    for (rules.keywords) |keyword| if (std.mem.eql(u8, keyword, word)) return true;
    return false;
}

/// The end of a string that starts at a quote: after the closing quote, or the line's end.
fn stringEnd(line: []const u8, start: usize, quote: u8) usize {
    var index = start + 1;
    while (index < line.len) {
        if (line[index] == '\\') {
            index += 2;
        } else if (line[index] == quote) {
            return index + 1;
        } else index += 1;
    }
    return line.len;
}

fn characterEnd(line: []const u8, start: usize) ?usize {
    if (start + 2 >= line.len) return null;
    if (line[start + 1] == '\\') {
        const close = std.mem.findScalar(u8, line[start + 2 .. @min(line.len, start + 12)], '\'') orelse return null;
        return start + 2 + close + 1;
    }
    const after = text.next(line, start + 1);
    return if (after < line.len and line[after] == '\'') after + 1 else null;
}

fn blockCommentEnd(rules: Rules, state: *State, line: []const u8, from: usize) usize {
    var index = from;
    while (index < line.len) {
        if (std.mem.startsWith(u8, line[index..], rules.block_close)) {
            index += rules.block_close.len;
            state.comment_depth -= 1;
            if (state.comment_depth == 0) return index;
        } else if (rules.nested and std.mem.startsWith(u8, line[index..], rules.block_open)) {
            index += rules.block_open.len;
            state.comment_depth +|= 1;
        } else index += 1;
    }
    return line.len;
}

fn longStringEnd(state: *State, line: []const u8, from: usize) usize {
    const quotes = [3]u8{ state.long_string, state.long_string, state.long_string };
    const close = std.mem.findPos(u8, line, from, &quotes) orelse return line.len;
    state.long_string = 0;
    return close + 3;
}

/// Whether a colon follows, after spaces: then the string before is a key.
fn isKey(line: []const u8, from: usize) bool {
    const after = from + firstNonBlank(line[from..]);
    return after < line.len and line[after] == ':';
}

fn scanCode(rules: Rules, state: *State, line: []const u8, from: usize, marks: Marks) void {
    var index = from;
    if (state.comment_depth > 0) {
        index = blockCommentEnd(rules, state, line, from);
        marks.set(from, index, .comment);
    } else if (state.long_string != 0) {
        index = longStringEnd(state, line, from);
        marks.set(from, index, .string);
    }
    while (index < line.len) {
        const rest = line[index..];
        const character = line[index];
        const start = index;
        if (rules.line_comment.len > 0 and std.mem.startsWith(u8, rest, rules.line_comment) and
            (!rules.comment_after_space or index == 0 or line[index - 1] == ' ' or line[index - 1] == '\t'))
        {
            marks.set(index, line.len, .comment);
            return;
        }
        if (rules.block_open.len > 0 and std.mem.startsWith(u8, rest, rules.block_open)) {
            state.comment_depth = 1;
            index = blockCommentEnd(rules, state, line, index + rules.block_open.len);
            marks.set(start, index, .comment);
        } else if (rules.line_strings and std.mem.startsWith(u8, rest, "\\\\")) {
            marks.set(index, line.len, .string);
            return;
        } else if (rules.triple_quotes and rest.len >= 3 and (character == '"' or character == '\'') and rest[1] == character and rest[2] == character) {
            state.long_string = character;
            index = longStringEnd(state, line, index + 3);
            marks.set(start, index, .string);
        } else if (std.mem.findScalar(u8, rules.quotes, character) != null) {
            index = stringEnd(line, index, character);
            marks.set(start, index, if (rules.keys and isKey(line, index)) .keyword else .string);
        } else if (rules.characters and character == '\'') {
            index = characterEnd(line, index) orelse index + 1;
            if (index > start + 1) marks.set(start, index, .string);
        } else if (rules.directives and character == '#' and firstNonBlank(line[from..index]) == index - from) {
            index = identifierEnd(line, index + 1);
            marks.set(start, index, .keyword);
        } else if (rules.builtins and character == '@' and index + 1 < line.len and isIdentifierStart(line[index + 1])) {
            index = identifierEnd(line, index + 1);
            marks.set(start, index, .keyword);
        } else if (std.ascii.isDigit(character)) {
            index += 1;
            while (index < line.len and (isIdentifier(line[index]) or
                (line[index] == '.' and index + 1 < line.len and std.ascii.isDigit(line[index + 1])))) index += 1;
            marks.set(start, index, .number);
        } else if (isIdentifierStart(character)) {
            index = identifierEnd(line, index);
            if (isKeyword(rules, line[start..index])) marks.set(start, index, .keyword);
        } else index += 1;
    }
}

fn scanMarkdown(state: *State, line: []const u8, marks: Marks) void {
    const rest = line[firstNonBlank(line)..];
    if (std.mem.startsWith(u8, rest, "```") or std.mem.startsWith(u8, rest, "~~~")) {
        state.code_block = !state.code_block;
        return marks.set(0, line.len, .string);
    }
    if (state.code_block) return marks.set(0, line.len, .string);
    if (std.mem.startsWith(u8, rest, "#")) return marks.set(0, line.len, .keyword);
    if (std.mem.startsWith(u8, rest, ">")) return marks.set(0, line.len, .comment);
    // Code within a line, between backticks.
    var index: usize = 0;
    while (std.mem.findScalarPos(u8, line, index, '`')) |open| {
        const close = std.mem.findScalarPos(u8, line, open + 1, '`') orelse break;
        marks.set(open, close + 1, .string);
        index = close + 1;
    }
}

/// A key, as in "name: value" or "- name: value", marked as a keyword. Returns where it ends.
fn scanYamlKey(line: []const u8, marks: Marks) usize {
    var start = firstNonBlank(line);
    while (std.mem.startsWith(u8, line[start..], "- ")) start += 2 + firstNonBlank(line[start + 2 ..]);
    const end = std.mem.findAnyPos(u8, line, start, ":#\"'{[") orelse return start;
    if (end == start or line[end] != ':' or (end + 1 < line.len and line[end + 1] != ' ')) return start;
    marks.set(start, end, .keyword);
    return end;
}

/// A table header, as in "[package]", or a key before "=", marked as a keyword.
fn scanTomlKey(line: []const u8, marks: Marks) usize {
    const start = firstNonBlank(line);
    if (start == line.len) return start;
    if (line[start] == '[') {
        const end = if (std.mem.findScalarPos(u8, line, start, ']')) |close| close + 1 else line.len;
        marks.set(start, end, .keyword);
        return end;
    }
    const end = std.mem.findAnyPos(u8, line, start, "=#\"'") orelse return start;
    if (line[end] != '=') return start;
    marks.set(start, end, .keyword);
    return end;
}

/// Marks each byte of a line with its class, and carries the state on to the next line.
/// Without classes it only follows the state, for the lines above the screen.
pub fn highlight(language: Language, state: *State, line: []const u8, classes: ?[]Class) void {
    const marks: Marks = .{ .classes = if (classes) |all| all[0..line.len] else null };
    marks.set(0, line.len, .plain);
    switch (language) {
        .plain => {},
        .markdown => scanMarkdown(state, line, marks),
        .yaml => scanCode(languages.yaml, state, line, scanYamlKey(line, marks), marks),
        .toml => scanCode(languages.toml, state, line, if (state.long_string == 0) scanTomlKey(line, marks) else 0, marks),
        inline else => |name| scanCode(@field(languages, @tagName(name)), state, line, 0, marks),
    }
}

/// Checks a line against a pattern with a letter for each byte: p plain, k keyword, s string,
/// c comment and n number.
fn expectClasses(language: Language, state: *State, line: []const u8, pattern: []const u8) !void {
    var classes: [128]Class = undefined;
    highlight(language, state, line, &classes);
    var found: [128]u8 = undefined;
    for (classes[0..line.len], 0..) |class, index| found[index] = switch (class) {
        .plain => 'p',
        .keyword => 'k',
        .string => 's',
        .comment => 'c',
        .number => 'n',
    };
    try std.testing.expectEqualStrings(pattern, found[0..line.len]);
}

test "the language comes from the extension or the first line" {
    try std.testing.expectEqual(Language.zig, detect("/home/qubix/main.zig", ""));
    try std.testing.expectEqual(Language.cpp, detect("src/App.HPP", ""));
    try std.testing.expectEqual(Language.markdown, detect("notes.md", ""));
    try std.testing.expectEqual(Language.python, detect("tool", "#!/usr/bin/env python3"));
    try std.testing.expectEqual(Language.shell, detect("start", "#!/bin/sh"));
    try std.testing.expectEqual(Language.plain, detect("README", "Hello"));
}

test "Zig: keywords, numbers, strings, comments and builtins" {
    var state: State = .{};
    try expectClasses(.zig, &state, "const area = square(12); // m2", "kkkkkpppppppppppppppnnpppccccc");
    try expectClasses(.zig, &state, "@import(\"std\") 'a' x1", "kkkkkkkpsssssppsssppp");
    try expectClasses(.zig, &state, "    \\\\ text", "ppppsssssss");
}

test "C and C++: directives and block comments across lines" {
    var state: State = .{};
    try expectClasses(.c, &state, "#include <stdio.h> /* a", "kkkkkkkkpppppppppppcccc");
    try std.testing.expectEqual(1, state.comment_depth);
    try expectClasses(.c, &state, "b */ int x = 0x1F;", "ccccpkkkpppppnnnnp");
    try expectClasses(.cpp, &state, "class A {};", "kkkkkpppppp");
}

test "Rust: a lifetime is not a character, and comments nest" {
    var state: State = .{};
    try expectClasses(.rust, &state, "fn f<'a>(c: char) { 'x' }", "kkppppppppppppppppppssspp");
    try expectClasses(.rust, &state, "/* a /* b */ c */ let", "cccccccccccccccccpkkk");
}

test "OCaml: nested comments carry over to the next line" {
    var state: State = .{};
    try expectClasses(.ocaml, &state, "let x = 1 (* a (* b *)", "kkkpppppnpcccccccccccc");
    try std.testing.expectEqual(1, state.comment_depth);
    try expectClasses(.ocaml, &state, "*) in x", "ccpkkpp");
}

test "Python: triple-quoted strings span lines" {
    var state: State = .{};
    try expectClasses(.python, &state, "def f(): \"\"\"doc", "kkkppppppssssss");
    try expectClasses(.python, &state, "more\"\"\" # end", "ssssssspccccc");
    try std.testing.expectEqual(0, state.long_string);
}

test "shell: a comment needs a space before it" {
    var state: State = .{};
    try expectClasses(.shell, &state, "if [ $# -gt 0 ]; then # x", "kkppppppppppnppppkkkkpccc");
}

test "Markdown: headings, quotes, fenced and inline code" {
    var state: State = .{};
    try expectClasses(.markdown, &state, "# Title", "kkkkkkk");
    try expectClasses(.markdown, &state, "use `zig` now", "ppppssssspppp");
    try expectClasses(.markdown, &state, "```zig", "ssssss");
    try expectClasses(.markdown, &state, "# not a title", "sssssssssssss");
    try expectClasses(.markdown, &state, "```", "sss");
    try expectClasses(.markdown, &state, "> quote", "ccccccc");
}

test "JSON, TOML and YAML: keys, values and comments" {
    var state: State = .{};
    try expectClasses(.json, &state, "{\"a\": [1, true, \"b\"]}", "pkkkpppnppkkkkppssspp");
    try expectClasses(.toml, &state, "[package]", "kkkkkkkkk");
    try expectClasses(.toml, &state, "name = \"qubix\" # x", "kkkkkppssssssspccc");
    try expectClasses(.yaml, &state, "- name: on # x", "ppkkkkppkkpccc");
}
