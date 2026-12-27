//! Builds the voice recorder on its own. The build at the root of the repository can build it
//! too, as qubix-recorder beside the system. QUBIX_AUDIO_IN=tone:220:bursts records a tone that
//! comes and goes instead of the microphone.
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

/// Runs the app with a framebuffer file instead of a screen, and keys on its standard input:
/// it records three seconds of a tone with a pause between, saves them, plays them faster, gives
/// them a name and opens the list.
fn addSmokeTest(b: *std.Build, app: *std.Build.Step.Compile) *std.Build.Step.Run {
    const run = b.addRunArtifact(app);
    // In a fresh folder each time, which is its home too, so that its recordings don't pile up.
    run.setCwd(b.tmpPath());
    run.setEnvironmentVariable("QUBIX_FRAMEBUFFER", "smoke-test.frame");
    run.setEnvironmentVariable("QUBIX_HOME", ".");
    run.setEnvironmentVariable("QUBIX_AUDIO_IN", "tone:220:bursts");
    // Silent, and without a speech-to-text program, whatever this computer has.
    run.setEnvironmentVariable("QUBIX_AUDIO_OUT", "none");
    run.setEnvironmentVariable("QUBIX_WHISPER", "qubix-no-whisper");
    run.setEnvironmentVariable("QUBIX_CLOCK", "manual");
    const ticks = "tick 500\ntick 500\ntick 500\ntick 500\ntick 500\ntick 500\n";
    run.setStdIn(.{ .bytes = "key down r\nkey up r\n" ++ ticks[0..27] ++ "key down enter\ntick 500\nkey down enter\n" ++ ticks[27..] ++ "key down space\nkey up space\n" ++
        "key down enter\ntick 500\nkey down s\ntick 500\nkey down enter\nkey down c\n" ++
        "key down n\nkey up n\nkey down x\nkey up x\nkey down enter\nkey up enter\nkey down b\nkey down enter\n" ++
        "key down r\nkey up r\ntick 500\nkey down esc\nkey down esc\nkey down esc\n" });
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
