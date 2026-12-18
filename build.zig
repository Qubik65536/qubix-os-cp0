//! Builds the kit and the system.
//!
//!     zig build            the system, as a program for this computer
//!     zig build test       every test, pictures included
//!     zig build pictures   saves new test pictures after a wanted change

const std = @import("std");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});

    const kit = b.addModule("kit", .{
        .root_source_file = b.path("kit/kit.zig"),
        .target = target,
        .optimize = optimize,
    });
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

    // One program draws the test pictures: it either saves them or compares them.
    const pictures = b.addExecutable(.{
        .name = "pictures",
        .root_module = b.createModule(.{
            .root_source_file = b.path("system/pictures.zig"),
            .target = target,
            .optimize = optimize,
            .imports = &imports,
        }),
    });
    const save = b.addRunArtifact(pictures);
    save.setCwd(b.path("."));
    save.addArg("save");
    save.has_side_effects = true;
    b.step("pictures", "Save new test pictures").dependOn(&save.step);

    const compare = b.addRunArtifact(pictures);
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
