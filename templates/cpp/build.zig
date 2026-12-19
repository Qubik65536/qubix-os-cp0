//! Builds this Qubix app, written in C++. Zig compiles the C++ and the kit runs it.
//!
//!     zig build           the app, for this computer
//!     zig build test      start it without a screen, press keys, and check it quits cleanly
//!     zig build device    a binary for the CardputerZero, in zig-out/device
//!
//! ./qubix run and ./qubix test call these for you.

const std = @import("std");
const manifest = @import("build.zig.zon");

/// The C++ files. src/demos.cpp includes every demo, so a new demo needs no change here.
const sources = [_][]const u8{ "main.cpp", "catalogue.cpp", "ui.cpp", "demos.cpp" };

fn addApp(b: *std.Build, target: std.Build.ResolvedTarget, optimize: std.lang.Optimize) *std.Build.Step.Compile {
    const kit = b.dependency("kit", .{ .target = target, .optimize = optimize });
    const root = b.createModule(.{
        .root_source_file = kit.path("c_app.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{.{ .name = "kit", .module = kit.module("kit") }},
    });
    root.addCSourceFiles(.{ .root = b.path("src"), .files = &sources, .flags = &.{ "-std=c++20", "-Wall", "-Wextra", "-Werror" } });
    root.addIncludePath(kit.path("include"));
    root.link_libcpp = true;
    return b.addExecutable(.{ .name = @tagName(manifest.name), .root_module = root });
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

    const device = addApp(b, b.resolveTargetQuery(.{ .cpu_arch = .aarch64, .os_tag = .linux, .abi = .musl }), optimize);
    const install_device = b.addInstallArtifact(device, .{ .dest_dir = .{ .override = .{ .custom = "device" } } });
    b.step("device", "Build for the CardputerZero").dependOn(&install_device.step);

    b.step("test", "Start the app without a screen and press keys").dependOn(&addSmokeTest(b, app).step);
}
