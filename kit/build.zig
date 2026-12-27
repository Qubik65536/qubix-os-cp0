//! Builds the kit as a package, so that apps can depend on it alone.
//!
//!     zig build test        the kit's own tests, and those of the examples
//!     zig build examples    the Counter, Tools and Invite examples, in zig-out/bin
//!
//! An app adds it to build.zig.zon and imports the module "kit". See templates/zig.

const std = @import("std");

pub const version: []const u8 = @import("build.zig.zon").version;

/// The lines of whole taps, for the run of an app without a screen: each key of a list with spaces, such as "ctrl+c esc", goes down and
/// comes up. The kit follows only a few keys that are down, and says so when more of them never came up.
pub inline fn taps(comptime keys: []const u8) []const u8 {
    comptime {
        var lines: []const u8 = "";
        var names = std.mem.tokenizeScalar(u8, keys, ' ');
        while (names.next()) |name| lines = lines ++ "key down " ++ name ++ "\nkey up " ++ name ++ "\n";
        return lines;
    }
}

/// The tests of c_app.zig, with the header translated for a target.
fn addInterfaceTests(b: *std.Build, kit: *std.Build.Module, target: std.Build.ResolvedTarget, optimize: std.lang.Optimize) *std.Build.Step.Compile {
    const header = b.addTranslateC(.{ .root_source_file = b.path("include/qubix.h"), .target = target, .optimize = optimize });
    return b.addTest(.{ .root_module = b.createModule(.{
        .root_source_file = b.path("c_app.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{ .{ .name = "kit", .module = kit }, .{ .name = "qubix_h", .module = header.createModule() } },
    }) });
}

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
    // The kit and the system are released together, so they have one version.
    config.addOption([]const u8, "version", version);
    // An app in C++, Rust or OCaml names the revision of the C interface it was written for, and
    // c_app.zig stops a build whose revision isn't the kit's, before it links.
    config.addOption(?u32, "app_interface", b.option(u32, "interface", "The revision of the C interface that the app was written for"));

    const kit = b.addModule("kit", .{
        .root_source_file = b.path("kit.zig"),
        .target = target,
        .optimize = optimize,
    });
    kit.addOptions("config", config);

    const tests = b.addTest(.{ .root_module = kit });
    const test_step = b.step("test", "Run the kit's tests");
    test_step.dependOn(&b.addRunArtifact(tests).step);
    // The C interface, which apps in other languages link with. Its tests read the header as
    // Zig reads it, and are built for the other targets too, so that the layouts are checked
    // there as well.
    test_step.dependOn(&b.addRunArtifact(addInterfaceTests(b, kit, target, optimize)).step);
    for ([_]std.Target.Query{ .{ .cpu_arch = .x86_64, .os_tag = .windows }, .{ .cpu_arch = .aarch64, .os_tag = .linux } }) |query| {
        const other = b.resolveTargetQuery(query);
        const other_kit = b.createModule(.{ .root_source_file = b.path("kit.zig"), .target = other, .optimize = optimize });
        other_kit.addOptions("config", config);
        test_step.dependOn(&addInterfaceTests(b, other_kit, other, optimize).step);
    }

    // Counter on its own, Tools, which opens two of them beside other screens, and Invite, a
    // search and a form with a question.
    const examples_step = b.step("examples", "Build the Counter, Tools and Invite examples");
    for ([_][2][]const u8{
        .{ "tools", "examples/tools/main.zig" },
        .{ "counter", "examples/tools/counter_main.zig" },
        .{ "invite", "examples/invite/main.zig" },
    }) |example| {
        const module = b.createModule(.{
            .root_source_file = b.path(example[1]),
            .target = target,
            .optimize = optimize,
            .imports = &.{.{ .name = "kit", .module = kit }},
        });
        const program = b.addExecutable(.{ .name = example[0], .root_module = module });
        examples_step.dependOn(&b.addInstallArtifact(program, .{}).step);
        // The tests build both programs too, so an example that stops compiling fails them.
        test_step.dependOn(&program.step);
        test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = module })).step);
    }
}
