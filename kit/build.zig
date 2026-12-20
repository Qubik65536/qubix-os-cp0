//! Builds the kit as a package, so that apps can depend on it alone.
//!
//!     zig build test    the kit's own tests
//!
//! An app adds it to build.zig.zon and imports the module "kit". See templates/zig.

const std = @import("std");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.option(std.lang.Optimize, "optimize", "Default: safe") orelse .safe;

    // The emulator can ask for frames at up to 4 times the resolution of the device. The
    // device never does, so its build leaves out the larger fonts and buffers.
    const is_device = target.result.os.tag == .linux and target.result.cpu.arch == .aarch64;
    const max_scale = b.option(u8, "max-scale", "Largest render scale, 1 to 4") orelse
        @as(u8, if (is_device) 1 else 4);
    const config = b.addOptions();
    config.addOption(u8, "max_scale", max_scale);

    const kit = b.addModule("kit", .{
        .root_source_file = b.path("kit.zig"),
        .target = target,
        .optimize = optimize,
    });
    kit.addOptions("config", config);

    const tests = b.addTest(.{ .root_module = kit });
    const test_step = b.step("test", "Run the kit's tests");
    test_step.dependOn(&b.addRunArtifact(tests).step);
    // The C interface, which apps in other languages link with.
    const c_tests = b.addTest(.{ .root_module = b.createModule(.{
        .root_source_file = b.path("c_app.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{.{ .name = "kit", .module = kit }},
    }) });
    test_step.dependOn(&b.addRunArtifact(c_tests).step);
}
