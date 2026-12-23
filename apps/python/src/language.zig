//! The languages the app runs, in one table: Python, OCaml, Rust and Go share every screen and
//! differ only in their folder, their files, their tools, their interactive prompt if they
//! have one, and the commands built from them.

const std = @import("std");
const shell = @import("shell.zig");

/// How to get a missing tool: what to do, and a command that does it, if there is one.
pub const Help = struct {
    message: []const u8,
    command: ?[]const u8 = null,
};

/// The commands that a language needs, looked up in PATH.
pub const Tool = enum {
    python3,
    ocaml,
    rustc,
    cargo,
    /// Go's own tool, which builds a file.
    go,
    /// A Go interpreter, for the prompt. It can't run a file without `go`, and is then slower.
    yaegi,

    /// How to get it, as lines of a notice: what to do, the command, and another way.
    pub fn install(self: Tool) Help {
        const debian = "Use this command on Debian.";
        return switch (self) {
            .python3 => .{ .message = debian, .command = "sudo apt install python3" },
            .ocaml => .{ .message = debian, .command = "sudo apt install ocaml" },
            .rustc, .cargo => .{ .message = "Use this command on Debian, or use rustup.", .command = "sudo apt install rustc cargo" },
            .go => .{ .message = debian, .command = "sudo apt install golang-go" },
            // Distributions package the older version 0 of yaegi, so Qubix builds version 2.
            .yaegi => .{ .message = "It comes with the releases of Qubix OS. The guide has the commands, under The Prompt of Go." },
        };
    }
};

pub const Tools = std.EnumSet(Tool);

/// What a recent entry is: a source file, or a folder that cargo builds.
pub const Kind = enum { file, project };

pub const Prompt = struct {
    /// The interpreter that it runs.
    tool: Tool,
    /// Shown at the end of the prompt's row.
    mark: []const u8,
};

pub const Info = struct {
    /// The title.
    name: []const u8,
    /// The folder in the home folder that holds the files.
    folder: []const u8,
    extension: []const u8,
    /// The heading of the recent list, and the row that starts a new file.
    recent: []const u8,
    new: []const u8,
    /// What runs a file.
    file_tool: Tool,
    /// The interactive prompt, if the language has one.
    prompt: ?Prompt = null,
    /// Whether folders with a Cargo.toml are listed too.
    projects: bool = false,
};

pub const Language = enum {
    python,
    ocaml,
    rust,
    go,

    /// The language of a program named qubix-python, qubix-ocaml, qubix-rust or qubix-go, with or
    /// without its folder and .exe. Other names are Python, the first language.
    pub fn fromProgram(path: []const u8) Language {
        var name = std.fs.path.basename(path);
        if (std.mem.endsWith(u8, name, ".exe")) name = name[0 .. name.len - 4];
        if (std.mem.startsWith(u8, name, "qubix-")) name = name["qubix-".len..];
        return std.meta.stringToEnum(Language, name) orelse .python;
    }

    pub fn info(self: Language) Info {
        return switch (self) {
            .python => .{
                .name = "Python",
                .folder = "python",
                .extension = ".py",
                .recent = "Recent Scripts",
                .new = "New Script",
                .file_tool = .python3,
                .prompt = .{ .tool = .python3, .mark = ">>>" },
            },
            .ocaml => .{
                .name = "OCaml",
                .folder = "ocaml",
                .extension = ".ml",
                .recent = "Recent Scripts",
                .new = "New Script",
                .file_tool = .ocaml,
                // Not utop: it draws a full-screen interface, and the screen edits lines itself.
                .prompt = .{ .tool = .ocaml, .mark = "#" },
            },
            .rust => .{
                .name = "Rust",
                .folder = "rust",
                .extension = ".rs",
                .recent = "Recent Programs",
                .new = "New Program",
                .file_tool = .rustc,
                // No prompt: the REPLs for Rust need more memory than the device has.
                .projects = true,
            },
            .go => .{
                .name = "Go",
                // Not ~/go: Go's own tools keep their modules and programs there.
                .folder = "golang",
                .extension = ".go",
                .recent = "Recent Programs",
                .new = "New Program",
                .file_tool = .go,
                .prompt = .{ .tool = .yaegi, .mark = ">" },
            },
        };
    }
};

/// Where the programs that Rust and Go compile from single files are kept, in the home folder.
pub const rust_cache = ".cache/qubix/rust";
pub const go_cache = ".cache/qubix/go";

/// The folder that must be there before a file of the language is compiled.
pub fn cacheFolder(language: Language) ?[]const u8 {
    return switch (language) {
        .rust => rust_cache,
        .go => go_cache,
        .python, .ocaml => null,
    };
}

/// Whether rustc takes the file's name for the name of its crate: letters, digits, _ and -, but
/// not - first. It refuses the others, such as one with a space, unless it is given a name.
fn isCrateName(stem: []const u8) bool {
    if (stem.len == 0 or stem[0] == '-') return false;
    for (stem) |character| switch (character) {
        'a'...'z', 'A'...'Z', '0'...'9', '_', '-', 0x80...0xff => {},
        else => return false,
    };
    return true;
}

/// The tool that runs an entry.
pub fn runTool(language: Language, kind: Kind) Tool {
    return if (kind == .project) .cargo else language.info().file_tool;
}

/// The command line that runs an entry of the language's folder, from the home folder,
/// where Terminal starts: python3 python/convert.py, ocaml ocaml/hello.ml, rustc or go
/// into the cache folder and then the program, or cargo run in a project's folder.
pub fn runLine(language: Language, name: []const u8, kind: Kind, line: *shell.Line) void {
    var buffer: [512]u8 = undefined;
    const relative = std.fmt.bufPrint(&buffer, "{s}/{s}", .{ language.info().folder, name }) catch {
        line.too_long = true;
        return;
    };
    // The program of a compiled file.
    var program_buffer: [512]u8 = undefined;
    const stem = name[0 .. name.len - @min(name.len, language.info().extension.len)];
    const program = std.fmt.bufPrint(&program_buffer, "{s}/{s}", .{ cacheFolder(language) orelse "", stem }) catch {
        line.too_long = true;
        return;
    };
    switch (language) {
        .python => {
            line.word("python3");
            line.word(relative);
        },
        .ocaml => {
            line.word("ocaml");
            line.word(relative);
        },
        .go => {
            // Not go run, which hides the program's exit status.
            line.word("go");
            line.word("build");
            line.word("-o");
            line.word(program);
            line.word(relative);
            line.raw("&&");
            line.word(program);
        },
        .rust => if (kind == .project) {
            line.word("cd");
            line.word(relative);
            line.raw("&&");
            line.word("cargo");
            line.word("run");
        } else {
            // The source first, so that the title shows it. The app makes the cache folder.
            line.word("rustc");
            line.word(relative);
            if (!isCrateName(stem)) {
                line.word("--crate-name");
                line.word("program");
            }
            line.word("-o");
            line.word(program);
            line.raw("&&");
            line.word(program);
        },
    }
}

test "a program's name chooses its language" {
    try std.testing.expectEqual(Language.ocaml, Language.fromProgram("/usr/lib/qubix/qubix-ocaml"));
    try std.testing.expectEqual(Language.rust, Language.fromProgram("qubix-rust.exe"));
    try std.testing.expectEqual(Language.rust, Language.fromProgram("zig-out/bin/rust"));
    try std.testing.expectEqual(Language.python, Language.fromProgram("qubix-python"));
    try std.testing.expectEqual(Language.python, Language.fromProgram("test"));
}

test "each language has its folder and files" {
    for (std.enums.values(Language), [_][]const u8{ "Python", "OCaml", "Rust", "Go" }) |language, name| {
        const info = language.info();
        try std.testing.expectEqualStrings(name, info.name);
        try std.testing.expect(info.folder.len > 0);
        try std.testing.expect(info.extension[0] == '.');
    }
    try std.testing.expect(Language.rust.info().projects);
    try std.testing.expect(!Language.python.info().projects);
    try std.testing.expectEqual(Tool.ocaml, Language.ocaml.info().prompt.?.tool);
    try std.testing.expectEqual(null, Language.rust.info().prompt);
    try std.testing.expectEqualStrings("golang", Language.go.info().folder);
    try std.testing.expectEqual(Language.go, Language.fromProgram("qubix-go"));
}

fn expectLine(language: Language, name: []const u8, kind: Kind, expected: []const u8) !void {
    var line: shell.Line = .{};
    runLine(language, name, kind, &line);
    try std.testing.expectEqualStrings(expected, line.text().?);
}

test "each language runs its files with its own command, quoted for the shell" {
    try expectLine(.python, "convert.py", .file, "python3 python/convert.py");
    try expectLine(.python, "my script.py", .file, "python3 'python/my script.py'");
    try expectLine(.ocaml, "hello.ml", .file, "ocaml ocaml/hello.ml");
    try expectLine(.ocaml, "it's.ml", .file, "ocaml 'ocaml/it'\\''s.ml'");
    try expectLine(.rust, "hello.rs", .file, "rustc rust/hello.rs -o .cache/qubix/rust/hello && .cache/qubix/rust/hello");
    try expectLine(.rust, "a b.rs", .file, "rustc 'rust/a b.rs' --crate-name program -o '.cache/qubix/rust/a b' && '.cache/qubix/rust/a b'");
    try expectLine(.rust, "counter", .project, "cd rust/counter && cargo run");
    try expectLine(.rust, "$(x)", .project, "cd 'rust/$(x)' && cargo run");
    try expectLine(.go, "hello.go", .file, "go build -o .cache/qubix/go/hello golang/hello.go && .cache/qubix/go/hello");
    try expectLine(.go, "a b.go", .file, "go build -o '.cache/qubix/go/a b' 'golang/a b.go' && '.cache/qubix/go/a b'");
}

test "a tool's notice says how to get it" {
    try std.testing.expectEqualStrings("sudo apt install rustc cargo", Tool.cargo.install().command.?);
    try std.testing.expectEqual(Tool.cargo, runTool(.rust, .project));
    try std.testing.expectEqual(Tool.rustc, runTool(.rust, .file));
}
