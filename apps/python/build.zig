//! Builds Python, OCaml, Rust and Go on their own, as four programs from one source. The
//! build at the root of the repository also builds them, as qubix-python, qubix-ocaml,
//! qubix-rust and qubix-go beside the system. QUBIX_HOME=sample tries them with the files in sample/.
//!
//!     zig build           the apps, for this computer
//!     zig build test      their tests, and a run of each without a screen
//!     zig build device    static binaries for the CardputerZero, in zig-out/device
//!
//! ./qubix run and ./qubix test call these for you.

const std = @import("std");

/// One program for each language; the program's name chooses the language.
const languages = [_][]const u8{ "python", "ocaml", "rust", "go" };

fn addApp(b: *std.Build, name: []const u8, target: std.Build.ResolvedTarget, optimize: std.lang.Optimize) *std.Build.Step.Compile {
    const kit = b.dependency("kit", .{ .target = target, .optimize = optimize }).module("kit");
    return b.addExecutable(.{
        .name = name,
        .root_module = b.createModule(.{
            .root_source_file = b.path("src/main.zig"),
            .target = target,
            .optimize = optimize,
            .imports = &.{.{ .name = "kit", .module = kit }},
            // macOS has no stable system call interface: the interactive prompt's
            // pseudoterminal goes through its C library. Linux needs none, so the device
            // binaries stay static.
            .link_libc = if (target.result.os.tag == .macos) true else null,
        }),
    });
}

/// Runs an app with a framebuffer file instead of a screen, and keys on its standard input.
fn addSmokeTest(b: *std.Build, app: *std.Build.Step.Compile) *std.Build.Step.Run {
    // In a fresh folder of the build, with a copy of the files in sample/.
    const folder = b.addTempFiles();
    _ = folder.addCopyDirectory(b.path("sample"), "sample", .{});
    const run = b.addRunArtifact(app);
    run.setCwd(folder.getDirectory());
    run.setEnvironmentVariable("QUBIX_FRAMEBUFFER", "smoke-test.frame");
    run.setEnvironmentVariable("QUBIX_HOME", "sample");
    // Open the prompt and type an entry, then leave it (where the interpreter is missing, a
    // notice shows, and the key closes it). Run and edit the newest file (no Editor
    // beside the test build, so a notice shows), then quit. New is never pressed, so
    // the sample stays as it is.
    run.setStdIn(.{ .bytes = "key down x\nkey down x\nkey down enter\ntick 100\nkey down 1\nkey down enter\n" ++
        "tick 100\nkey down ctrl+u\nkey down ctrl+d\nkey down f\nkey down f\nkey down f\n" ++
        "key down enter\nkey down e\nkey down up\nkey down esc\n" });
    run.expectExitCode(0);
    return run;
}

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    // Not Debug, which is too slow for animations. This one keeps every safety check.
    const optimize = b.option(std.lang.Optimize, "optimize", "Default: safe") orelse .safe;
    const device_target = b.resolveTargetQuery(.{ .cpu_arch = .aarch64, .os_tag = .linux });

    const device_step = b.step("device", "Build for the CardputerZero");
    const test_step = b.step("test", "Run the tests, then start each app without a screen and press keys");
    for (languages) |name| {
        const app = addApp(b, name, target, optimize);
        b.installArtifact(app);
        // Zig talks to Linux directly, so the device binary needs no libc and runs on any image.
        const device = addApp(b, name, device_target, optimize);
        const install_device = b.addInstallArtifact(device, .{ .dest_dir = .{ .override = .{ .custom = "device" } } });
        device_step.dependOn(&install_device.step);
        test_step.dependOn(&addSmokeTest(b, app).step);
    }

    const tests = b.addTest(.{ .root_module = addApp(b, "python", target, optimize).root_module });
    test_step.dependOn(&b.addRunArtifact(tests).step);
}
