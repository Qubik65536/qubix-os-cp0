//! Builds this Qubix app, written in C++. Zig compiles the C++ and the kit runs it. The C++
//! binding, qubix.hpp, comes from the kit that build.zig.zon names.
//!
//!     zig build           the app, for this computer
//!     zig build test      run the unit tests, then start the app without a screen, press keys,
//!                         and check it quits cleanly
//!     zig build device    a binary for the CardputerZero, in zig-out/device
//!
//! ./qubix run and ./qubix test call these for you.

const std = @import("std");
const manifest = @import("build.zig.zon");

/// The C++ files besides the demos. Every file in src/demos is compiled too.
const sources = [_][]const u8{ "main.cpp", "catalogue.cpp", "ui.cpp", "demos.cpp" };
/// The unit tests use the same files without main.cpp, and the kit's stand-ins instead of the kit.
const tested = [_][]const u8{ "catalogue.cpp", "ui.cpp", "demos.cpp" };
const test_sources = [_][]const u8{ "catalogue.cpp", "wrapper.cpp" };
/// The binding's stand-ins and its own tests, from the kit.
const binding_test_sources = [_][]const u8{ "stand_ins.cpp", "app_tests.cpp" };
// Zig never fuses a multiply and an add into one rounding step, so shapes drawn from floats
// land on the same pixels only if C++ doesn't either.
const flags = [_][]const u8{ "-std=c++20", "-Wall", "-Wextra", "-Werror", "-ffp-contract=off" };

/// The files in src/demos, so that a new demo needs no change here.
fn demoFiles(b: *std.Build) []const []const u8 {
    const io = b.graph.io;
    // Configure again when a file is added or removed.
    b.dependOnDirectoryMetadata(b.path("src/demos"));
    var folder = b.root.root_dir.handle.openDir(io, "src/demos", .{ .iterate = true }) catch @panic("src/demos is missing");
    defer folder.close(io);
    var files: std.ArrayList([]const u8) = .empty;
    var entries = folder.iterate();
    while (entries.next(io) catch @panic("can't read src/demos")) |entry| {
        if (entry.kind != .file or !std.mem.endsWith(u8, entry.name, ".cpp")) continue;
        files.append(b.allocator, b.fmt("demos/{s}", .{entry.name})) catch @panic("out of memory");
    }
    return files.items;
}

fn addApp(b: *std.Build, target: std.Build.ResolvedTarget, optimize: std.lang.Optimize) *std.Build.Step.Compile {
    const kit = b.dependency("kit", .{ .target = target, .optimize = optimize, .interface = 2 });
    const root = b.createModule(.{
        .root_source_file = kit.path("c_app.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{.{ .name = "kit", .module = kit.module("kit") }},
    });
    root.addCSourceFiles(.{ .root = b.path("src"), .files = &sources, .flags = &flags });
    root.addCSourceFiles(.{ .root = b.path("src"), .files = demoFiles(b), .flags = &flags });
    root.addIncludePath(kit.path("include"));
    root.addIncludePath(kit.path("bindings/cpp"));
    root.link_libcpp = true;
    return b.addExecutable(.{ .name = @tagName(manifest.name), .root_module = root });
}

/// The unit tests in test/, as a program that exits with 1 when a check fails.
fn addUnitTests(b: *std.Build, target: std.Build.ResolvedTarget, optimize: std.lang.Optimize) *std.Build.Step.Run {
    const kit = b.dependency("kit", .{ .target = target, .optimize = optimize, .interface = 2 });
    const root = b.createModule(.{ .target = target, .optimize = optimize });
    root.addCSourceFiles(.{ .root = b.path("src"), .files = &tested, .flags = &flags });
    root.addCSourceFiles(.{ .root = b.path("src"), .files = demoFiles(b), .flags = &flags });
    root.addCSourceFiles(.{ .root = b.path("test"), .files = &test_sources, .flags = &flags });
    root.addCSourceFiles(.{ .root = kit.path("bindings/cpp"), .files = &binding_test_sources, .flags = &flags });
    root.addIncludePath(kit.path("include"));
    root.addIncludePath(kit.path("bindings/cpp"));
    root.link_libcpp = true;
    const run = b.addRunArtifact(b.addExecutable(.{ .name = "unit-tests", .root_module = root }));
    run.expectExitCode(0);
    return run;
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

    const unit_tests = addUnitTests(b, target, optimize);
    const smoke_test = addSmokeTest(b, app);
    smoke_test.step.dependOn(&unit_tests.step);
    b.step("test", "Run the unit tests, then start the app without a screen and press keys").dependOn(&smoke_test.step);
}
