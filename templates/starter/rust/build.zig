//! Builds this Qubix app, written in Rust. Cargo builds the Rust code as a library, and Zig
//! links it into a program that the kit runs.
//!
//!     zig build           the app, for this computer
//!     zig build test      cargo test for the app and for the kit's Rust binding, then a run
//!                         without a screen
//!     zig build device    a binary for the CardputerZero, in zig-out/device
//!                         (needs: rustup target add aarch64-unknown-linux-gnu)
//!
//! ./qubix run and ./qubix test call these for you.

const std = @import("std");
const manifest = @import("build.zig.zon");
const cargo = @import("kit").cargo;
const linkRustLibrary = @import("kit").linkRustLibrary;

fn addApp(b: *std.Build, target: std.Build.ResolvedTarget, optimize: std.lang.Optimize, rust_target: ?[]const u8) *std.Build.Step.Compile {
    const kit = b.dependency("kit", .{ .target = target, .optimize = optimize, .interface = 5 });
    const root = b.createModule(.{
        .root_source_file = kit.path("c_app.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{.{ .name = "kit", .module = kit.module("kit") }},
        .link_libc = true,
    });
    const app = b.addExecutable(.{ .name = @tagName(manifest.name), .root_module = root });
    linkRustLibrary(b, kit, app, .{ .name = "app", .target = rust_target });
    return app;
}

/// Runs the app with a framebuffer file instead of a screen, and keys on its standard input.
fn addSmokeTest(b: *std.Build, app: *std.Build.Step.Compile) *std.Build.Step.Run {
    const run = b.addRunArtifact(app);
    run.setCwd(b.tmpPath());
    run.setEnvironmentVariable("QUBIX_FRAMEBUFFER", "smoke-test.frame");
    // C counts, Enter asks to reset, Enter keeps the count, and Esc ends the app.
    run.setStdIn(.{ .bytes = "key down c\nkey up c\nkey down enter\nkey up enter\nkey down enter\nkey up enter\n" ++
        "key down esc\nkey up esc\n" });
    run.expectExitCode(0);
    return run;
}

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.option(std.lang.Optimize, "optimize", "Default: safe") orelse .safe;

    const app = addApp(b, target, optimize, null);
    b.installArtifact(app);

    const device_target = b.resolveTargetQuery(.{ .cpu_arch = .aarch64, .os_tag = .linux, .abi = .gnu });
    const device = addApp(b, device_target, optimize, "aarch64-unknown-linux-gnu");
    const install_device = b.addInstallArtifact(device, .{ .dest_dir = .{ .override = .{ .custom = "device" } } });
    b.step("device", "Build for the CardputerZero").dependOn(&install_device.step);

    const kit = b.dependency("kit", .{ .target = target, .optimize = optimize, .interface = 5 });
    const unit_tests = cargo(b, kit, &.{ "test", "--quiet" });
    // The binding's own tests, with the kit's stand-ins.
    const binding_tests = cargo(b, kit, &.{ "test", "--quiet", "-p", "qubix" });
    binding_tests.step.dependOn(&unit_tests.step);
    const test_step = b.step("test", "Run cargo test, then start the app without a screen and press keys");
    test_step.dependOn(&binding_tests.step);
    test_step.dependOn(&addSmokeTest(b, app).step);
}
