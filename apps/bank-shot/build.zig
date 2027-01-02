//! Builds Bank Shot on its own. The build at the root of the repository also builds it, as
//! qubix-bank-shot beside the system.
//!
//!     zig build           the app, for this computer
//!     zig build test      its tests, and a run without a screen
//!     zig build device    a static binary for the CardputerZero, in zig-out/device
//!
//! ./qubix run and ./qubix test call these for you.

const std = @import("std");

// A package name can't have a hyphen, so the program has its name here.
const program_name = "bank-shot";

fn addApp(b: *std.Build, target: std.Build.ResolvedTarget, optimize: std.lang.Optimize) *std.Build.Step.Compile {
    const kit = b.dependency("kit", .{ .target = target, .optimize = optimize }).module("kit");
    return b.addExecutable(.{
        .name = program_name,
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
    const run = b.addRunArtifact(app);
    run.setCwd(b.tmpPath());
    run.setEnvironmentVariable("QUBIX_FRAMEBUFFER", "smoke-test.frame");
    // In the fresh folder too, so that the test never touches the real file.
    run.setEnvironmentVariable("QUBIX_HOME", ".");
    run.setEnvironmentVariable("QUBIX_CLOCK", "manual");
    // The guide of the first start, and the Esc that closes it. Then Classic to its end, the next arena, a code from the menu, a new start, the menu again, and out.
    run.setStdIn(.{ .bytes = "key down enter\nkey up enter\nkey down esc\nkey up esc\n" ++
        "key down space\nkey up space\ntick 2000\nkey down z\nkey up z\nkey down f\nkey up f\nkey down space\nkey up space\ntick 2000\n" ++
        "key down x\nkey up x\nkey down c\nkey up c\nkey down enter\nkey up enter\nkey down space\nkey up space\ntick 2000\n" ++
        "key down m\nkey up m\nkey down f\nkey up f\nkey down f\nkey up f\nkey down f\nkey up f\nkey down enter\nkey up enter\n" ++
        "key down x\nkey up x\nkey down 4\nkey up 4\nkey down 2\nkey up 2\nkey down enter\nkey up enter\n" ++
        "key down enter\nkey up enter\nkey down m\nkey up m\nkey down f\nkey up f\nkey down enter\n" });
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
