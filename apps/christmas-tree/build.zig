//! Builds the Christmas tree app, written in Rust. Cargo builds the Rust code as a library, and Zig
//! links it into a program that the kit runs.
//!
//!     zig build           the app, for this computer
//!     zig build test      cargo test, then a run without a screen
//!     zig build device    a binary for the CardputerZero, in zig-out/device
//!                         (needs: rustup target add aarch64-unknown-linux-gnu)
//!
//! ./qubix run and ./qubix test call these for you.

const std = @import("std");
const manifest = @import("build.zig.zon");

/// What Rust calls the CardputerZero.
const device_rust_target = "aarch64-unknown-linux-gnu";

/// The folder of the kit that build.zig.zon names, in full.
fn kitFolder(b: *std.Build, kit: *std.Build.Dependency) []const u8 {
    return kit.builder.root.root_dir.handle.realPathFileAlloc(b.graph.io, ".", b.allocator) catch @panic("the kit's folder can't be read");
}

/// Runs cargo in this folder. QUBIX_KIT names the kit that build.zig.zon gives, so that the
/// qubix crate stops the build when Cargo.toml takes it from another kit.
fn cargoRun(b: *std.Build, kit: *std.Build.Dependency, arguments: []const []const u8) *std.Build.Step.Run {
    const run = b.addSystemCommand(arguments);
    run.setCwd(b.path("."));
    run.setEnvironmentVariable("QUBIX_KIT", kitFolder(b, kit));
    // Cargo knows when the library is up to date, so let it decide each time.
    run.has_side_effects = true;
    return run;
}

/// Builds the Rust library for a Rust target, or for this computer.
fn cargo(b: *std.Build, kit: *std.Build.Dependency, rust_target: ?[]const u8) struct { step: *std.Build.Step, library: std.Build.LazyPath } {
    const run = cargoRun(b, kit, &.{ "cargo", "build", "--release", "--quiet" });
    if (rust_target) |triple| run.addArgs(&.{ "--target", triple });
    const library = if (rust_target) |triple| b.fmt("target/{s}/release/libapp.a", .{triple}) else "target/release/libapp.a";
    return .{ .step = &run.step, .library = b.path(library) };
}

fn addApp(b: *std.Build, target: std.Build.ResolvedTarget, optimize: std.lang.Optimize, rust_target: ?[]const u8) *std.Build.Step.Compile {
    const kit = b.dependency("kit", .{ .target = target, .optimize = optimize, .interface = 4 });
    const rust = cargo(b, kit, rust_target);
    const root = b.createModule(.{
        .root_source_file = kit.path("c_app.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{.{ .name = "kit", .module = kit.module("kit") }},
        .link_libc = true,
    });
    root.addObjectFile(rust.library);
    // Rust's standard library unwinds with libunwind, which Zig links together with libc++. On
    // macOS the system provides it.
    if (rust_target != null or target.result.os.tag == .linux) root.link_libcpp = true;
    const app = b.addExecutable(.{ .name = @tagName(manifest.name), .root_module = root });
    app.step.dependOn(rust.step);
    return app;
}

/// Runs the app with a framebuffer file instead of a screen, and keys on its standard input. Its
/// settings file goes into the same temporary folder, not into the home folder of whoever tests.
fn addSmokeTest(b: *std.Build, app: *std.Build.Step.Compile) *std.Build.Step.Run {
    const run = b.addRunArtifact(app);
    run.setCwd(b.tmpPath());
    run.setEnvironmentVariable("QUBIX_FRAMEBUFFER", "smoke-test.frame");
    run.setEnvironmentVariable("QUBIX_HOME", ".");
    run.setStdIn(.{ .bytes = "key down enter\nkey down 3\nkey down s\nkey down l\nkey down c\nkey down x\n" ++
        "key down space\nkey down m\nkey down help\nkey down f\nkey down esc\nkey down esc\n" });
    run.expectExitCode(0);
    return run;
}

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.option(std.lang.Optimize, "optimize", "Default: safe") orelse .safe;

    // The system's build asks for the device as its target. A download is for a computer like this one, but
    // for every processor, and then the query names the processor alone.
    const is_native = target.query.os_tag == null and target.query.abi == null;
    const app = addApp(b, target, optimize, if (is_native) null else device_rust_target);
    b.installArtifact(app);

    const device_target = b.resolveTargetQuery(.{ .cpu_arch = .aarch64, .os_tag = .linux, .abi = .gnu });
    const device = addApp(b, device_target, optimize, device_rust_target);
    const install_device = b.addInstallArtifact(device, .{ .dest_dir = .{ .override = .{ .custom = "device" } } });
    b.step("device", "Build for the CardputerZero").dependOn(&install_device.step);

    const kit = b.dependency("kit", .{ .target = target, .optimize = optimize, .interface = 4 });
    const unit_tests = cargoRun(b, kit, &.{ "cargo", "test", "--quiet" });
    const test_step = b.step("test", "Run cargo test, then start the app without a screen and press keys");
    test_step.dependOn(&unit_tests.step);
    test_step.dependOn(&addSmokeTest(b, app).step);
}
