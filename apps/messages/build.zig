//! Builds Messages on its own. The build at the root of the repository also builds it, as
//! qubix-messages beside the system. QUBIX_LORA_SIM=peer writes to a simulated peer, and
//! QUBIX_LORA_SIM=<folder> lets two copies of the app talk through that folder.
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

/// Runs the app with a framebuffer file instead of a screen, and keys on its standard input.
fn addSmokeTest(b: *std.Build, app: *std.Build.Step.Compile, radio: []const u8) *std.Build.Step.Run {
    const run = b.addRunArtifact(app);
    // In a fresh folder of the build, which is there wherever the cache is.
    run.setCwd(b.tmpPath());
    run.setEnvironmentVariable("QUBIX_MESSAGES_RADIO", radio);
    run.setEnvironmentVariable("QUBIX_FRAMEBUFFER", "smoke-test.frame");
    run.setEnvironmentVariable("QUBIX_CLOCK", "manual");
    run.setEnvironmentVariable("QUBIX_LORA_SIM", "peer");
    run.setEnvironmentVariable("QUBIX_LORA_FAULTS", "loss=10,late=300,busy=10");
    // Without the microphone and the speaker of this computer.
    run.setEnvironmentVariable("QUBIX_AUDIO_IN", "tone:220");
    run.setEnvironmentVariable("QUBIX_AUDIO_OUT", "off");
    // Type and send a text, wait for the peer's first text, open Radio and talk for a second,
    // then back to Chat and out.
    run.setStdIn(.{ .bytes = taps("h i enter") ++ "tick 2000\ntick 2000\n" ++ taps("tab") ++
        "key down space\ntick 500\ntick 500\nkey up space\n" ++ taps("tab esc") });
    run.expectExitCode(0);
    return run;
}

/// Runs --check, which must say what it didn't look at, and read no radio.
fn addCheckTest(b: *std.Build, app: *std.Build.Step.Compile, variables: []const [2][]const u8, expected: []const u8) *std.Build.Step.Run {
    const run = b.addRunArtifact(app);
    run.addArg("--check");
    for (variables) |variable| run.setEnvironmentVariable(variable[0], variable[1]);
    run.addCheck(.{ .expect_stdout_match = expected });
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
    for ([_][]const u8{ "lora", "sub-ghz" }) |radio| test_step.dependOn(&addSmokeTest(b, app, radio).step);
    test_step.dependOn(&addCheckTest(b, app, &.{.{ "QUBIX_FRAMEBUFFER", "frame" }}, "not used in an emulator").step);
    test_step.dependOn(&addCheckTest(b, app, &.{ .{ "QUBIX_LORA_SIM", "peer" }, .{ "QUBIX_LORA_REGION", "mars" } }, "nothing is sent").step);
}
