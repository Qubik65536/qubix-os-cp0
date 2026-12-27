//! Builds Infrared on its own. QUBIX_IR_SIM=src/remote.ir learns from recorded button presses
//! in place of the receiver.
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

/// A line many times over, made when the build compiles.
fn repeated(comptime line: []const u8, comptime count: usize) []const u8 {
    comptime var text: []const u8 = "";
    inline for (0..count) |_| text = text ++ line;
    return text;
}

/// Runs the app with a framebuffer file instead of a screen, and keys on its standard input.
fn addSmokeTest(b: *std.Build, app: *std.Build.Step.Compile) *std.Build.Step.Run {
    // In a fresh folder of the build, with a copy of the recording. The remotes and what was sent go there too.
    const folder = b.addTempFiles();
    _ = folder.addCopyFile(b.path("src/remote.ir"), "src/remote.ir");
    const run = b.addRunArtifact(app);
    run.setCwd(folder.getDirectory());
    run.setEnvironmentVariable("QUBIX_FRAMEBUFFER", "smoke-test.frame");
    run.setEnvironmentVariable("QUBIX_IR_SIM", "src/remote.ir");
    run.setEnvironmentVariable("QUBIX_IR_SENT", "smoke-test-sent.ir");
    run.setEnvironmentVariable("QUBIX_HOME", ".");
    run.setEnvironmentVariable("QUBIX_CLOCK", "manual");
    // Learn Mute and save it, hold it for three repeats, then switch remotes, turn the page, start
    // renaming and cancel it, and leave.
    run.setStdIn(.{ .bytes = "key down x\nkey down l\n" ++ comptime repeated("tick 100\n", 6) ++ "key down enter\nkey down enter\n" ++
        repeated("tick 108\n", 3) ++ "key up enter\nkey down tab\nkey up tab\nkey down n\nkey down r\nkey down a\nkey down esc\nkey down esc\n" });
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
