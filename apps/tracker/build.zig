//! Builds the tracker on its own. The build at the root of the repository also builds it, as
//! qubix-tracker beside the system.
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
    const run = b.addRunArtifact(app);
    // The pattern is saved in the cache, and nothing is heard.
    run.setCwd(b.path("."));
    run.setEnvironmentVariable("QUBIX_FRAMEBUFFER", ".zig-cache/smoke-test.frame");
    run.setEnvironmentVariable("QUBIX_HOME", ".zig-cache/smoke-test-home");
    run.setEnvironmentVariable("QUBIX_AUDIO_OUT", "off");
    run.setEnvironmentVariable("QUBIX_CLOCK", "manual");
    // Raise the first note, add a drum hit on step 06, play two seconds, stop and leave.
    run.setStdIn(.{ .bytes = "key down +\nkey down +\nkey down +\nkey down x\nkey down x\nkey down x\n" ++
        "key down c\nkey down c\nkey down c\nkey down c\nkey down c\nkey down enter\nkey down space\n" ++
        comptime repeated("tick 20\n", 100) ++ "key down space\nkey down esc\n" });
    run.expectExitCode(0);
    return run;
}

/// An export that can't be done must say so, not open the app or write another tune.
fn addExportTest(b: *std.Build, app: *std.Build.Step.Compile, arguments: []const []const u8, message: []const u8) *std.Build.Step.Run {
    const run = b.addRunArtifact(app);
    run.setCwd(b.path("."));
    run.setEnvironmentVariable("QUBIX_HOME", ".zig-cache/no-such-home");
    run.addArg("--export");
    run.addArgs(arguments);
    run.addCheck(.{ .expect_stderr_match = message });
    run.expectExitCode(1);
    return run;
}

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    // Not Debug, which is too slow for sound. This one keeps every safety check.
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
    test_step.dependOn(&addExportTest(b, app, &.{}, "use: tracker --export").step);
    test_step.dependOn(&addExportTest(b, app, &.{ ".zig-cache/none.wav", "many" }, "number of passes").step);
    test_step.dependOn(&addExportTest(b, app, &.{"src/sample.txt"}, "src/sample.txt is already there").step);
}
