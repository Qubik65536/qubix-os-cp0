//! The languages the app runs, in one table: Python, OCaml and Rust share every screen and
//! differ only in their folder, their files, their tools and the commands built from them.

const std = @import("std");
const shell = @import("shell.zig");

/// The commands that a language needs, looked up in PATH.
pub const Tool = enum {
    python3,
    ocaml,
    utop,
    rustc,
    cargo,
    evcxr,

    /// How to get it, as lines of a notice: what to do, the command, and another way.
    pub fn install(self: Tool) [3]?[]const u8 {
        const debian = "On Debian, install it with:";
        return switch (self) {
            .python3 => .{ debian, "sudo apt install python3", null },
            .ocaml => .{ debian, "sudo apt install ocaml", null },
            .utop => .{ debian, "sudo apt install utop", null },
            .rustc, .cargo => .{ debian, "sudo apt install rustc cargo", "or use rustup." },
            .evcxr => .{ "Install it with cargo:", "cargo install evcxr_repl", null },
        };
    }
};

pub const Tools = std.EnumSet(Tool);

/// What a recent entry is: a source file, or a folder that cargo builds.
pub const Kind = enum { file, project };

pub const Language = enum {
    python,
    ocaml,
    rust,

    /// The language of a program named qubix-python, qubix-ocaml or qubix-rust, with or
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
                .name = "python",
                .extension = ".py",
                .recent = "Recent scripts",
                .new = "New script",
                .file_tool = .python3,
                .prompts = &.{.python3},
                .prompt_mark = ">>>",
                .template = "print(\"Hello, world!\")\n",
            },
            .ocaml => .{
                .name = "ocaml",
                .extension = ".ml",
                .recent = "Recent scripts",
                .new = "New script",
                .file_tool = .ocaml,
                // utop has completion and history; the plain toplevel comes with OCaml.
                .prompts = &.{ .utop, .ocaml },
                .prompt_mark = "#",
                .template = "let () = print_endline \"Hello, world!\"\n",
            },
            .rust => .{
                .name = "rust",
                .extension = ".rs",
                .recent = "Recent programs",
                .new = "New program",
                .file_tool = .rustc,
                // Without evcxr, the app's own prompt, which needs rustc.
                .prompts = &.{ .evcxr, .rustc },
                .prompt_mark = ">>",
                .template = "fn main() {\n    println!(\"Hello, world!\");\n}\n",
                .projects = true,
            },
        };
    }
};

pub const Info = struct {
    /// The title, and the folder in the home folder that holds the files.
    name: []const u8,
    extension: []const u8,
    /// The heading of the recent list, and the row that starts a new file.
    recent: []const u8,
    new: []const u8,
    /// What runs a file.
    file_tool: Tool,
    /// What the interactive prompt runs: the first one installed. For Rust, rustc stands
    /// for the app's own prompt, "qubix-rust prompt", which builds each entry with rustc.
    prompts: []const Tool,
    /// Shown at the end of the prompt's row.
    prompt_mark: []const u8,
    /// A new file starts with this.
    template: []const u8,
    /// Whether folders with a Cargo.toml are listed too.
    projects: bool = false,
};

/// Where Rust keeps the programs it compiles from single files, in the home folder.
pub const rust_cache = ".cache/qubix/rust";

/// The tool that runs an entry.
pub fn runTool(language: Language, kind: Kind) Tool {
    return if (kind == .project) .cargo else language.info().file_tool;
}

/// The interactive prompt's tool, or null when none is installed.
pub fn promptTool(language: Language, tools: Tools) ?Tool {
    for (language.info().prompts) |tool| if (tools.contains(tool)) return tool;
    return null;
}

/// The tool to name when the prompt can't open: the last choice, which comes with the language.
pub fn missingPrompt(language: Language) Tool {
    const prompts = language.info().prompts;
    return prompts[prompts.len - 1];
}

/// The command line that runs an entry of the language's folder, from the home folder,
/// where Terminal starts: python3 python/convert.py, ocaml ocaml/hello.ml, rustc into
/// rust_cache and then the program, or cargo run in a project's folder.
pub fn runLine(language: Language, name: []const u8, kind: Kind, line: *shell.Line) void {
    var buffer: [512]u8 = undefined;
    const relative = std.fmt.bufPrint(&buffer, "{s}/{s}", .{ language.info().name, name }) catch {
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
        .rust => if (kind == .project) {
            line.word("cd");
            line.word(relative);
            line.raw("&&");
            line.word("cargo");
            line.word("run");
        } else {
            var program_buffer: [512]u8 = undefined;
            const stem = name[0 .. name.len - @min(name.len, language.info().extension.len)];
            const program = std.fmt.bufPrint(&program_buffer, "{s}/{s}", .{ rust_cache, stem }) catch {
                line.too_long = true;
                return;
            };
            // The source first, so that the title shows it. The app makes the cache folder.
            line.word("rustc");
            line.word(relative);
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

test "each language has its folder, files and new file" {
    for (std.enums.values(Language)) |language| {
        const info = language.info();
        try std.testing.expectEqualStrings(@tagName(language), info.name);
        try std.testing.expect(info.extension[0] == '.');
        try std.testing.expect(std.mem.endsWith(u8, info.template, "\n"));
        try std.testing.expect(std.mem.indexOf(u8, info.template, "Hello, world!") != null);
        try std.testing.expect(info.prompts.len > 0);
    }
    try std.testing.expect(Language.rust.info().projects);
    try std.testing.expect(!Language.python.info().projects);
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
    try expectLine(.rust, "a b.rs", .file, "rustc 'rust/a b.rs' -o '.cache/qubix/rust/a b' && '.cache/qubix/rust/a b'");
    try expectLine(.rust, "counter", .project, "cd rust/counter && cargo run");
    try expectLine(.rust, "$(x)", .project, "cd 'rust/$(x)' && cargo run");
}

test "the prompt uses the first tool installed, and says what is missing" {
    var tools: Tools = .initMany(&.{ .python3, .ocaml });
    try std.testing.expectEqual(Tool.python3, promptTool(.python, tools).?);
    try std.testing.expectEqual(Tool.ocaml, promptTool(.ocaml, tools).?);
    tools.insert(.utop);
    try std.testing.expectEqual(Tool.utop, promptTool(.ocaml, tools).?);
    try std.testing.expectEqual(null, promptTool(.rust, tools));
    tools.insert(.rustc);
    try std.testing.expectEqual(Tool.rustc, promptTool(.rust, tools));
    tools.insert(.evcxr);
    try std.testing.expectEqual(Tool.evcxr, promptTool(.rust, tools));
    try std.testing.expectEqual(Tool.rustc, missingPrompt(.rust));
    try std.testing.expectEqual(Tool.ocaml, missingPrompt(.ocaml));
    try std.testing.expectEqual(Tool.cargo, runTool(.rust, .project));
    try std.testing.expectEqual(Tool.rustc, runTool(.rust, .file));
    try std.testing.expectEqualStrings("sudo apt install rustc cargo", Tool.cargo.install()[1].?);
}
