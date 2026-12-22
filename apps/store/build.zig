//! Builds Store on its own. The build at the root of the repository may also build it, as
//! qubix-store beside the system. QUBIX_STORE=sample/store tries it with the sample catalogue,
//! QUBIX_STORE_OFFICIAL=sample/official/registry.json with a sample of the official one, and
//! QUBIX_APPS names the apps folder it installs into.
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
    const run = b.addRunArtifact(app);
    // In the app's folder, for the sample catalogue. The apps folder and the settings are in the
    // build's cache, so the test never touches the real ones, and it removes what it installs.
    run.setCwd(b.path("."));
    run.setEnvironmentVariable("QUBIX_FRAMEBUFFER", ".zig-cache/smoke-test.frame");
    run.setEnvironmentVariable("QUBIX_APPS", ".zig-cache/smoke-test-apps");
    run.setEnvironmentVariable("QUBIX_SETTINGS", ".zig-cache/smoke-test-settings.conf");
    run.setEnvironmentVariable("QUBIX_STORE", "sample/store");
    // The Store keeps the catalogue that showed last, so the keys leave it as they found it.
    run.setEnvironmentVariable("QUBIX_HOME", ".zig-cache/smoke-test-home");
    run.setEnvironmentVariable("QUBIX_STORE_OFFICIAL", "sample/official/registry.json");
    run.setEnvironmentVariable("QUBIX_LINUX_ROOT", "sample/official");
    // Time passes only with "tick" lines, so the install finishes where the test says.
    run.setEnvironmentVariable("QUBIX_CLOCK", "manual");
    // Tab to Qubix's catalogue. Field Notes: details, install, back. Installed: details, remove. Find N42, open, back.
    // Tab to the official one: its categories, then out.
    run.setStdIn(.{ .bytes = "key down tab\nkey down enter\nkey down enter\ntick 20\ntick 20\ntick 20\ntick 20\nkey down esc\n" ++
        "key down c\nkey down enter\nkey down d\nkey down enter\nkey down esc\nkey up c\nkey up d\n" ++
        "key down space\nkey down n\nkey down 4\nkey down 2\nkey up n\nkey up 4\nkey up 2\nkey down enter\nkey down esc\nkey down esc\n" ++
        "key down tab\ntick 50\nkey down g\nkey down enter\nkey down esc\nkey down esc\n" });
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
