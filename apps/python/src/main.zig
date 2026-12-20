//! Python, OCaml and Rust: one app for each, built from this source. Each lists the recent
//! files of its folder, opens its interactive prompt and starts new files.
//!
//! The program's name chooses the language: qubix-python, qubix-ocaml or qubix-rust.
//! QUBIX_LANGUAGE overrides it. QUBIX_HOME, or else HOME, is the home folder, and the files
//! are in its python, ocaml or rust folder.
//!
//!     qubix-rust prompt    Rust's own interactive prompt, on standard input and output,
//!                          for Terminal to run when evcxr isn't installed

const std = @import("std");
const kit = @import("kit");
const Language = @import("language.zig").Language;
const prompt = @import("prompt.zig");
const Runner = @import("runner.zig").Runner;

// Too large for the stack, with the list and the paths.
var runner: Runner = undefined;

pub fn main(init: std.process.Init) !void {
    const environment = init.environ_map;
    const arguments = try init.minimal.args.toSlice(init.arena.allocator());
    const by_name = Language.fromProgram(if (arguments.len > 0) arguments[0] else "");
    const chosen = if (environment.get("QUBIX_LANGUAGE")) |name| std.meta.stringToEnum(Language, name) orelse by_name else by_name;
    const home = environment.get("QUBIX_HOME") orelse environment.get("HOME") orelse ".";
    if (chosen == .rust and arguments.len > 1 and std.mem.eql(u8, arguments[1], "prompt")) return prompt.run(init, home);
    runner.init(init.io, chosen, .{
        .home = home,
        // Terminal and Editor lie beside the app, as every built-in app lies beside the system.
        .programs = std.process.executableDirPathAlloc(init.io, init.arena.allocator()) catch null,
        .path = environment.get("PATH") orelse "",
    });
    try kit.run(init, &runner);
}

test {
    _ = @import("language.zig");
    _ = @import("line_editor.zig");
    _ = @import("prompt.zig");
    _ = @import("runner.zig");
    _ = @import("scripts.zig");
    _ = @import("shell.zig");
    _ = @import("tools.zig");
}
