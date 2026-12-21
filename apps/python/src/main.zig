//! Python, OCaml, Rust and Go: one app for each, built from this source. Each lists the
//! recent files of its folder and starts new files; Python, OCaml and Go also open an
//! interactive prompt.
//!
//! The program's name chooses the language: qubix-python, qubix-ocaml, qubix-rust or
//! qubix-go. QUBIX_LANGUAGE overrides it. QUBIX_HOME, or else HOME, is the home folder, and
//! the files are in its python, ocaml, rust or golang folder.

const std = @import("std");
const kit = @import("kit");
const Language = @import("language.zig").Language;
const Runner = @import("runner.zig").Runner;

// Too large for the stack, with the list, the paths and the prompt's history.
var runner: Runner = undefined;

pub fn main(init: std.process.Init) !void {
    const environment = init.environ_map;
    const arguments = try init.minimal.args.toSlice(init.arena.allocator());
    const by_name = Language.fromProgram(if (arguments.len > 0) arguments[0] else "");
    const chosen = if (environment.get("QUBIX_LANGUAGE")) |name| std.meta.stringToEnum(Language, name) orelse by_name else by_name;
    const home = environment.get("QUBIX_HOME") orelse environment.get("HOME") orelse ".";
    runner.init(init.io, chosen, .{
        .home = home,
        // Terminal and Editor lie beside the app, as every built-in app lies beside the system.
        .programs = std.process.executableDirPathAlloc(init.io, init.arena.allocator()) catch null,
        .path = environment.get("PATH") orelse "",
        .environment = environment,
    });
    try kit.run(init, &runner);
}

test {
    _ = @import("dialect.zig");
    _ = @import("language.zig");
    _ = @import("line_editor.zig");
    _ = @import("output.zig");
    _ = @import("live_test.zig");
    _ = @import("pty.zig");
    _ = @import("repl.zig");
    _ = @import("runner.zig");
    _ = @import("scripts.zig");
    _ = @import("session.zig");
    _ = @import("shell.zig");
    _ = @import("tools.zig");
    _ = @import("transcript.zig");
}
