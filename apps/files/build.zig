//! Builds Files on its own. The build at the root of the repository also builds it, as
//! qubix-files beside the system. QUBIX_HOME=sample tries it with the files in sample/.
//!
//!     zig build           the app, for this computer
//!     zig build test      its tests, and a run without a screen
//!     zig build device    a static binary for the CardputerZero, in zig-out/device
//!
//! ./qubix run and ./qubix test call these for you.

const std = @import("std");
const manifest = @import("build.zig.zon");

fn addApp(b: *std.Build, target: std.Build.ResolvedTarget, optimize: std.lang.Optimize) *std.Build.Step.Compile {
    const kit = b.dependency("kit", .{ .target = target, .optimize = optimize }).module("kit");
    return b.addExecutable(.{
        .name = @tagName(manifest.name),
        .root_module = b.createModule(.{
            .root_source_file = b.path("src/main.zig"),
            .target = target,
            .optimize = optimize,
            .imports = &.{.{ .name = "kit", .module = kit }},
        }),
    });
}

/// Runs the app with a framebuffer file instead of a screen, and keys on its standard input.
fn addSmokeTest(b: *std.Build, app: *std.Build.Step.Compile) *std.Build.Step.Run {
    // In a fresh folder of the build, with a copy of the files in sample/.
    const folder = b.addTempFiles();
    _ = folder.addCopyDirectory(b.path("sample"), "sample", .{});
    const run = b.addRunArtifact(app);
    run.setCwd(folder.getDirectory());
    run.setEnvironmentVariable("QUBIX_FRAMEBUFFER", "smoke-test.frame");
    run.setEnvironmentVariable("QUBIX_HOME", "sample");
    // Into projects/hello, open main.zig (no Editor beside the test build), show hidden
    // entries, show the other key hints, open each form and leave it, take a file, which changes
    // nothing before it is pasted, then back out to quit.
    run.setStdIn(.{ .bytes = "key down x\nkey down enter\nkey down enter\nkey down enter\nkey down .\n" ++
        "key down tab\nkey down n\nkey down a\nkey down esc\nkey down m\nkey down esc\nkey down r\nkey down esc\n" ++
        "key down d\nkey down esc\nkey down ctrl+c\nkey down tab\nkey down c\nkey down backspace\nkey down esc\nkey down esc\n" });
    run.expectExitCode(0);
    return run;
}

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    // Not Debug, which is too slow for animations. This one keeps every safety check.
    const optimize = b.option(std.lang.Optimize, "optimize", "Default: safe") orelse .safe;

    const app = addApp(b, target, optimize);
    b.installArtifact(app);

    // Zig talks to Linux directly, so the device binary needs no libc and runs on any image.
    const device = addApp(b, b.resolveTargetQuery(.{ .cpu_arch = .aarch64, .os_tag = .linux }), optimize);
    const install_device = b.addInstallArtifact(device, .{ .dest_dir = .{ .override = .{ .custom = "device" } } });
    b.step("device", "Build for the CardputerZero").dependOn(&install_device.step);

    const tests = b.addTest(.{ .root_module = app.root_module });
    const test_step = b.step("test", "Run the tests, then start the app without a screen and press keys");
    test_step.dependOn(&b.addRunArtifact(tests).step);
    test_step.dependOn(&addSmokeTest(b, app).step);
}
