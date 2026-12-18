//! Builds the kit and the system.
//!
//!     zig build             the system, for this computer
//!     zig build test        unit tests and snapshot tests
//!     zig build snapshots   accepts new snapshots after a wanted change

const std = @import("std");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    // Not Debug, which is too slow for animations at the resolution of a monitor. This one keeps
    // every safety check.
    const optimize = b.option(std.lang.Optimize, "optimize", "Default: safe") orelse .safe;

    // The emulator can ask for frames at up to 4 times the resolution of the device. The
    // device never does, so its build leaves out the larger fonts and buffers.
    const is_device = target.result.os.tag == .linux and target.result.cpu.arch == .aarch64;
    const max_scale = b.option(u8, "max-scale", "Largest render scale, 1 to 4") orelse
        @as(u8, if (is_device) 1 else 4);
    const config = b.addOptions();
    config.addOption(u8, "max_scale", max_scale);

    const kit = b.addModule("kit", .{
        .root_source_file = b.path("kit/kit.zig"),
        .target = target,
        .optimize = optimize,
    });
    kit.addOptions("config", config);
    const imports = [_]std.Build.Module.Import{.{ .name = "kit", .module = kit }};

    const system = b.addExecutable(.{
        .name = "qubix-system",
        .root_module = b.createModule(.{
            .root_source_file = b.path("system/main.zig"),
            .target = target,
            .optimize = optimize,
            .imports = &imports,
        }),
    });
    b.installArtifact(system);

    // One program renders the snapshots: it either saves them or compares them.
    const snapshots = b.addExecutable(.{
        .name = "snapshots",
        .root_module = b.createModule(.{
            .root_source_file = b.path("system/snapshots.zig"),
            .target = target,
            .optimize = optimize,
            .imports = &imports,
        }),
    });
    const save = b.addRunArtifact(snapshots);
    save.setCwd(b.path("."));
    save.addArg("save");
    save.has_side_effects = true;
    b.step("snapshots", "Accept new snapshots").dependOn(&save.step);

    const compare = b.addRunArtifact(snapshots);
    compare.setCwd(b.path("."));
    compare.addArg("compare");
    compare.has_side_effects = true;

    const test_step = b.step("test", "Run every test");
    test_step.dependOn(&compare.step);
    const kit_tests = b.addTest(.{ .root_module = kit });
    const system_tests = b.addTest(.{ .root_module = system.root_module });
    test_step.dependOn(&b.addRunArtifact(kit_tests).step);
    test_step.dependOn(&b.addRunArtifact(system_tests).step);
}
