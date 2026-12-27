//! Builds Music on its own. The build at the root of the repository can build it too, as
//! qubix-music beside the system. With QUBIX_FRAMEBUFFER set, as in the emulator, a folder without
//! music shows invented songs, and an invented laptop plays over Bluetooth.
//!
//!     zig build           the app, for this computer
//!     zig build test      its tests, and a run without a screen
//!     zig build device    a static binary for the CardputerZero, in zig-out/device
//!
//! ./qubix run and ./qubix test call these for you.

const std = @import("std");
const manifest = @import("build.zig.zon");
const taps = @import("kit").taps;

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

/// Runs the app with a framebuffer file instead of a screen, and keys on its standard input: it
/// plays an invented song in each look, opens the list, and lets the invented laptop pair and play.
fn addSmokeTest(b: *std.Build, app: *std.Build.Step.Compile) *std.Build.Step.Run {
    const run = b.addRunArtifact(app);
    // In a fresh folder each time, which is its home too, so that no music of this computer plays.
    run.setCwd(b.tmpPath());
    run.setEnvironmentVariable("QUBIX_FRAMEBUFFER", "smoke-test.frame");
    run.setEnvironmentVariable("QUBIX_HOME", ".");
    run.setEnvironmentVariable("QUBIX_AUDIO_OUT", "none");
    run.setEnvironmentVariable("QUBIX_CLOCK", "manual");
    run.setStdIn(.{ .bytes = "tick 100\n" ++ taps("space") ++ "tick 1000\n" ++ taps("v") ++ "tick 100\n" ++ taps("v") ++ "tick 100\n" ++
        taps("c") ++ "tick 500\n" ++ taps("enter x enter") ++ "tick 500\n" ++ taps("s x enter") ++
        "tick 1000\ntick 1000\ntick 1000\ntick 1000\n" ++ taps("enter") ++ "tick 1000\ntick 1000\n" ++ taps("space esc esc") });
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
