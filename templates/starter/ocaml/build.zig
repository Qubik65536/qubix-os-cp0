//! Builds this Qubix app, written in OCaml. dune builds the OCaml code and its runtime into one
//! object file, and Zig links it with the C stubs into a program that the kit runs. The OCaml
//! binding, qubix.ml and qubix_stubs.c, comes from the kit that build.zig.zon names.
//!
//!     zig build           the app, for this computer
//!     zig build test      dune test, then a run without a screen
//!
//! There is no device build yet: it needs an OCaml cross compiler for 64-bit ARM Linux.
//! ./qubix run and ./qubix test call these for you.

const std = @import("std");
const manifest = @import("build.zig.zon");

/// The folder of the kit that build.zig.zon names, in full.
fn kitFolder(b: *std.Build, kit: *std.Build.Dependency) []const u8 {
    return kit.builder.root.root_dir.handle.realPathFileAlloc(b.graph.io, ".", b.allocator) catch @panic("the kit's folder can't be read");
}

/// Runs dune in this folder with the kit's OCaml binding from the kit that build.zig.zon names.
fn duneRun(b: *std.Build, kit: *std.Build.Dependency, arguments: []const []const u8) *std.Build.Step.Run {
    // Zig keeps a build's environment with the build, and would run dune with an old one later.
    b.graph.poisonCache();
    const run = b.addSystemCommand(arguments);
    run.setCwd(b.path("."));
    run.setEnvironmentVariable("QUBIX_KIT", kitFolder(b, kit));
    // The user's settings can name another folder for the output. Zig would then link what an earlier build left behind.
    run.setEnvironmentVariable("DUNE_BUILD_DIR", "_build");
    // dune knows when its output is up to date, so let it decide each time.
    run.has_side_effects = true;
    return run;
}

fn addApp(b: *std.Build, target: std.Build.ResolvedTarget, optimize: std.lang.Optimize) *std.Build.Step.Compile {
    const kit = b.dependency("kit", .{ .target = target, .optimize = optimize, .interface = 5 });
    const dune = duneRun(b, kit, &.{ "dune", "build", "--root", ".", "./src/app.exe.o" });
    const ocaml_headers = std.mem.trim(u8, b.run(&.{ "ocamlc", "-where" }), " \n");

    const root = b.createModule(.{
        .root_source_file = kit.path("c_app.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{.{ .name = "kit", .module = kit.module("kit") }},
        .link_libc = true,
    });
    root.addObjectFile(b.path("_build/default/src/app.exe.o"));
    root.addCSourceFile(.{ .file = kit.path("bindings/ocaml/qubix_stubs.c"), .flags = &.{ "-Wall", "-Wextra", "-Werror" } });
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
    // C counts, Enter asks to reset, Enter keeps the count, and Esc ends the app.
    run.setStdIn(.{ .bytes = "key down c\nkey up c\nkey down enter\nkey up enter\nkey down enter\nkey up enter\n" ++
        "key down esc\nkey up esc\n" });
    run.expectExitCode(0);
    return run;
}

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.option(std.lang.Optimize, "optimize", "Default: safe") orelse .safe;

    const app = addApp(b, target, optimize);
    b.installArtifact(app);

    const kit = b.dependency("kit", .{ .target = target, .optimize = optimize, .interface = 5 });
    const unit_tests = duneRun(b, kit, &.{ "dune", "test", "--root", "." });
    const test_step = b.step("test", "Run dune test, then start the app without a screen and press keys");
    test_step.dependOn(&unit_tests.step);
    test_step.dependOn(&addSmokeTest(b, app).step);
}
