//! Builds NFC on its own. QUBIX_NFC_SIM=sample/tags tries it with the sample tags, and
//! QUBIX_MUSIC=sample/music with the sample music library.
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
    // In a fresh folder of the build, with a copy of the samples.
    const folder = b.addTempFiles();
    _ = folder.addCopyDirectory(b.path("sample"), "sample", .{});
    const run = b.addRunArtifact(app);
    run.setCwd(folder.getDirectory());
    run.setEnvironmentVariable("QUBIX_FRAMEBUFFER", "smoke-test.frame");
    run.setEnvironmentVariable("QUBIX_NFC_SIM", "sample/tags");
    run.setEnvironmentVariable("QUBIX_MUSIC", "sample/music");
    run.setEnvironmentVariable("QUBIX_CLOCK", "manual");
    // Read the note, look at its tag and share it by writing: tap past the read-only tags, keep
    // the music card when it asks to overwrite that, and write to the blank tag. Then share by tap
    // until a phone reads it, back out, and read the next tag.
    run.setStdIn(.{ .bytes = "key down t\nkey down tab\nkey down esc\nkey down s\nkey down enter\n" ++
        "key down t\nkey down t\nkey down t\nkey down t\nkey down t\nkey down esc\n" ++
        "key down t\nkey down t\nkey down enter\nkey down enter\n" ++
        "tick 2000\nkey down enter\nkey down x\nkey down enter\nkey down t\nkey down esc\nkey down esc\n" ++
        "key down t\nkey down enter\nkey down esc\nkey down esc\n" });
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
