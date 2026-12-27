//! Builds the games in Rust. Cargo builds the code of a game as a library, and Zig links it into a
//! program that the kit runs. The build.zig of each game calls addGame.
//!
//!     zig build test      the tests of the parts that the games share

const std = @import("std");

/// The revision of the kit's C interface that the games are written for.
const interface = 5;
/// What Rust calls the CardputerZero.
const device_rust_target = "aarch64-unknown-linux-gnu";

/// A game: the name of its folder, and the keys that its run without a screen presses.
pub const Game = struct {
    name: []const u8,
    /// Lines such as "key down enter". The last ones leave the game.
    keys: []const u8,
};

/// The folder of the kit that build.zig.zon names, in full.
fn kitFolder(b: *std.Build, kit: *std.Build.Dependency) []const u8 {
    return kit.builder.root.root_dir.handle.realPathFileAlloc(b.graph.io, ".", b.allocator) catch @panic("the kit's folder can't be read");
}

/// Runs cargo in the folder of the game. QUBIX_KIT names the kit that build.zig.zon gives, so that the
/// qubix crate stops the build when Cargo.toml takes it from another kit.
fn cargoRun(b: *std.Build, kit: *std.Build.Dependency, arguments: []const []const u8) *std.Build.Step.Run {
    const run = b.addSystemCommand(arguments);
    run.setCwd(b.path("."));
    run.setEnvironmentVariable("QUBIX_KIT", kitFolder(b, kit));
    // Cargo knows when the library is up to date, so let it decide each time.
    run.has_side_effects = true;
    return run;
}

/// The name of the Rust library of a game: hyphens are underscores.
fn libraryName(b: *std.Build, name: []const u8) []const u8 {
    return std.mem.replaceOwned(u8, b.allocator, name, "-", "_") catch @panic("out of memory");
}

fn addProgram(b: *std.Build, game: Game, target: std.Build.ResolvedTarget, optimize: std.lang.Optimize, rust_target: ?[]const u8) *std.Build.Step.Compile {
    const kit = b.dependency("kit", .{ .target = target, .optimize = optimize, .interface = interface });
    const rust = cargoRun(b, kit, &.{ "cargo", "build", "--release", "--quiet" });
    if (rust_target) |triple| rust.addArgs(&.{ "--target", triple });
    const name = libraryName(b, game.name);
    const folder = if (rust_target) |triple| b.fmt("../arcade/target/{s}/release", .{triple}) else "../arcade/target/release";
    const root = b.createModule(.{
        .root_source_file = kit.path("c_app.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{.{ .name = "kit", .module = kit.module("kit") }},
        .link_libc = true,
    });
    root.addObjectFile(b.path(b.fmt("{s}/lib{s}.a", .{ folder, name })));
    // Rust's standard library unwinds with libunwind, which Zig links together with libc++. On
    // macOS the system provides it.
    if (rust_target != null or target.result.os.tag == .linux) root.link_libcpp = true;
    const program = b.addExecutable(.{ .name = name, .root_module = root });
    program.step.dependOn(&rust.step);
    return program;
}

/// Runs the game with a framebuffer file instead of a screen, and keys on its standard input. Its files
/// go into the same temporary folder, not into the home folder of whoever tests, and it plays no sound.
fn addSmokeTest(b: *std.Build, program: *std.Build.Step.Compile, keys: []const u8) *std.Build.Step.Run {
    const run = b.addRunArtifact(program);
    run.setCwd(b.tmpPath());
    run.setEnvironmentVariable("QUBIX_FRAMEBUFFER", "smoke-test.frame");
    run.setEnvironmentVariable("QUBIX_HOME", ".");
    run.setEnvironmentVariable("QUBIX_AUDIO_OUT", "none");
    run.setStdIn(.{ .bytes = keys });
    run.expectExitCode(0);
    return run;
}

/// Adds the steps of a game: zig build, zig build test and zig build device.
pub fn addGame(b: *std.Build, game: Game) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.option(std.lang.Optimize, "optimize", "Default: safe") orelse .safe;

    // The system's build asks for the device as its target. A download is for a computer like this one, but
    // for every processor, and then the query names the processor alone.
    const is_native = target.query.os_tag == null and target.query.abi == null;
    const program = addProgram(b, game, target, optimize, if (is_native) null else device_rust_target);
    b.installArtifact(program);

    const device_target = b.resolveTargetQuery(.{ .cpu_arch = .aarch64, .os_tag = .linux, .abi = .gnu });
    const device = addProgram(b, game, device_target, optimize, device_rust_target);
    const install_device = b.addInstallArtifact(device, .{ .dest_dir = .{ .override = .{ .custom = "device" } } });
    b.step("device", "Build for the CardputerZero").dependOn(&install_device.step);

    const kit = b.dependency("kit", .{ .target = target, .optimize = optimize, .interface = interface });
    const unit_tests = cargoRun(b, kit, &.{ "cargo", "test", "--quiet" });
    const test_step = b.step("test", "Run cargo test, then start the game without a screen and press keys");
    test_step.dependOn(&unit_tests.step);
    test_step.dependOn(&addSmokeTest(b, program, game.keys).step);
}

pub fn build(b: *std.Build) void {
    const kit = b.dependency("kit", .{ .interface = interface });
    b.step("test", "Run the tests of the parts that the games share").dependOn(&cargoRun(b, kit, &.{ "cargo", "test", "--quiet" }).step);
}
