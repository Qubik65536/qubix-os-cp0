//! Builds this Qubix app, written in OCaml. dune builds the OCaml code and its runtime into one
//! object file, and Zig links it with the C stubs into a program that the kit runs.
//!
//!     zig build           the app, for this computer
//!     zig build test      dune test, then a run without a screen
//!
//! There is no device build yet: it needs an OCaml cross compiler for 64-bit ARM Linux.
//! ./qubix run and ./qubix test call these for you.

const std = @import("std");
const manifest = @import("build.zig.zon");

fn addApp(b: *std.Build, target: std.Build.ResolvedTarget, optimize: std.lang.Optimize) *std.Build.Step.Compile {
    const kit = b.dependency("kit", .{ .target = target, .optimize = optimize, .interface = 2 });
    const dune = b.addSystemCommand(&.{ "dune", "build", "--root", ".", "./src/app.exe.o" });
    dune.setCwd(b.path("."));
    // dune knows when the object is up to date, so let it decide each time.
    dune.has_side_effects = true;
    const ocaml_headers = std.mem.trim(u8, b.run(&.{ "ocamlc", "-where" }), " \n");

    const root = b.createModule(.{
        .root_source_file = kit.path("c_app.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{.{ .name = "kit", .module = kit.module("kit") }},
        .link_libc = true,
    });
    root.addObjectFile(b.path("_build/default/src/app.exe.o"));
    root.addCSourceFile(.{ .file = b.path("src/qubix_stubs.c"), .flags = &.{ "-Wall", "-Wextra", "-Werror" } });
    root.addIncludePath(kit.path("include"));
    root.addIncludePath(.{ .cwd_relative = ocaml_headers });
    if (target.result.os.tag == .linux) {
        root.linkSystemLibrary("m", .{});
        root.linkSystemLibrary("dl", .{});
    }
    const app = b.addExecutable(.{ .name = @tagName(manifest.name), .root_module = root });
    app.step.dependOn(&dune.step);
    return app;
}

/// Runs the app with a framebuffer file instead of a screen, and keys on its standard input.
fn addSmokeTest(b: *std.Build, app: *std.Build.Step.Compile) *std.Build.Step.Run {
    const run = b.addRunArtifact(app);
    run.setCwd(b.tmpPath());
    run.setEnvironmentVariable("QUBIX_FRAMEBUFFER", "smoke-test.frame");
    run.setStdIn(.{ .bytes = "key down enter\nkey down x\nkey down enter\nkey down help\nkey down esc\nkey down esc\n" ++
        "key down space\nkey down m\nkey down enter\nkey down c\nkey down esc\nkey down esc\nkey down esc\n" });
    run.expectExitCode(0);
    return run;
}

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.option(std.lang.Optimize, "optimize", "Default: safe") orelse .safe;

    const app = addApp(b, target, optimize);
    b.installArtifact(app);

    const unit_tests = b.addSystemCommand(&.{ "dune", "test", "--root", "." });
    unit_tests.setCwd(b.path("."));
    unit_tests.has_side_effects = true;
    const test_step = b.step("test", "Run dune test, then start the app without a screen and press keys");
    test_step.dependOn(&unit_tests.step);
    test_step.dependOn(&addSmokeTest(b, app).step);
}
