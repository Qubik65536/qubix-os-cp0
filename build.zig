//! Builds the kit and the system.
//!
//!     zig build             the system, for this computer
//!     zig build test        unit tests and snapshot tests
//!     zig build snapshots   accepts new snapshots after a wanted change
//!     zig build catalogue   the offline browser preview

const std = @import("std");

fn catalogue(b: *std.Build) void {
    // The browser previews both the device pixels and the monitor's 4× render.
    const target = b.resolveTargetQuery(.{ .cpu_arch = .wasm32, .os_tag = .freestanding });
    const kit = b.dependency("kit", .{ .target = target, .optimize = .small, .@"max-scale" = @as(u8, 4) }).module("kit");
    const launcher = b.createModule(.{
        .root_source_file = b.path("system/system.zig"),
        .target = target,
        .optimize = .small,
    });
    launcher.addImport("kit", kit);
    // The catalogue's own screens, from the Zig template, so that the browser shows the app's.
    const screens = b.createModule(.{
        .root_source_file = b.path("templates/zig/src/catalogue.zig"),
        .target = target,
        .optimize = .small,
    });
    screens.addImport("kit", kit);
    const wasm = b.addExecutable(.{
        .name = "catalogue",
        .root_module = b.createModule(.{
            .root_source_file = b.path("catalogue/bridge.zig"),
            .target = target,
            .optimize = .small,
        }),
    });
    wasm.root_module.addImport("kit", kit);
    wasm.root_module.addImport("launcher", launcher);
    wasm.root_module.addImport("catalogue", screens);
    wasm.entry = .disabled;
    wasm.rdynamic = true;

    const step = b.step("catalogue", "Build the offline kit and setup previews");
    const pages = [_]struct { output: []const u8, files: []const []const u8 }{
        .{ .output = "catalogue.html", .files = &.{
            "catalogue/index.html", "catalogue/render.js", "catalogue/components.js",
            "catalogue/preview.js", "catalogue/checks.js",
        } },
        .{ .output = "setup.html", .files = &.{
            "catalogue/setup.html", "catalogue/render.js", "catalogue/typing.js", "catalogue/tour.js", "catalogue/setup.js", "catalogue/setup-checks.js",
        } },
    };
    const tour_screens = [_][]const u8{
        "quick-order",
        "quick-swap",
        "editor-view",
        "editor",
        "find",
        "store-browse",
        "store-installed",
        "store-updates",
        "store-find",
        "switch-editor",
        "switch-gps",
        "lora-chat",
        "lora-radio",
        "lora-text",
        "camera-full",
        "camera-zoom",
        "nfc-read",
        "nfc-share",
        "gps-track",
        "gps-position",
        "gps-trip",
        "scope-tuner",
        "scope-wave",
        "scope-spectrum",
        "sub-ghz-levels",
        "sub-ghz-scope",
        "sub-ghz-bursts",
        "terminal",
        "terminal-wide",
        "python-scripts",
        "python-output",
        "trace",
        "bank-shot",
        "key-lab",
        "settings",
        "settings-display",
        "calc",
        "calc-tools",
        "graph",
        "network-ip",
        "ssh-saved",
        "tailscale-devices",
        "tailscale-networks",
        "keyboard-devices",
        "keyboard-type",
        "mouse-ready",
        "keyboard-modes",
        "ir",
        "ir-more",
        "recorder",
        "timed-notes",
        "tracker",
    };
    for (pages) |page| {
        const bundle = b.addSystemCommand(&.{"python3"});
        bundle.addFileArg(b.path("catalogue/bundle.py"));
        bundle.addFileArg(wasm.getEmittedBin());
        for ([_][]const u8{
            "kit/assets/fonts/qubix-mono-8@4x.font",
            "packaging/licences/parts.txt",
            "kit/assets/themes/default.theme",
            "kit/assets/themes/orange.theme",
        }) |file| bundle.addFileArg(b.path(file));
        // Each line of the list ends with the path of a licence, which the script reads.
        var parts = std.mem.tokenizeScalar(u8, @embedFile("packaging/licences/parts.txt"), '\n');
        while (parts.next()) |line| {
            if (line[0] != '#') bundle.addFileInput(b.path(line[std.mem.lastIndexOfScalar(u8, line, ' ').? + 1 ..]));
        }
        for (page.files) |file| bundle.addFileArg(b.path(file));
        if (std.mem.eql(u8, page.output, "setup.html")) {
            for (tour_screens) |screen| {
                bundle.addFileArg(b.path(b.fmt("docs/pictures/sketch-{s}.png", .{screen})));
            }
        }
        const install = b.addInstallFile(bundle.addOutputFileArg(page.output), page.output);
        step.dependOn(&install.step);
    }
}

/// The apps that come with the system. Each lives in a folder of its own and can be built there;
/// here each becomes qubix-<name> beside the system, which looks for it there.
const built_in_apps = [_][]const u8{ "calculator", "network", "gps", "settings", "files", "editor", "terminal", "trace", "bank-shot", "key-lab", "tailscale", "messages", "ssh", "keyboard", "nfc", "listener", "tracker", "infrared", "camera", "recorder", "scope", "store", "music", "satellites", "aircraft", "radio", "catalogue" };

/// The folder of an app. The catalogue is the template for apps in Zig.
fn appFolder(b: *std.Build, name: []const u8) []const u8 {
    return if (std.mem.eql(u8, name, "catalogue")) "templates/zig" else b.fmt("apps/{s}", .{name});
}

/// The apps in Rust. Home leaves out those that a build doesn't have.
const rust_apps = [_][]const u8{ "christmas-tree", "firework", "snake", "road-fighter", "tank-battle", "apex", "brickfall", "gridlock", "overclock", "starwave" };

/// Home shows the apps that not every build has with the icons of their folders.
fn addOptionalIcons(b: *std.Build, module: *std.Build.Module) void {
    module.addAnonymousImport("catalogue-icon", .{ .root_source_file = b.path("templates/zig/icon.txt") });
    for (rust_apps) |name| module.addAnonymousImport(b.fmt("{s}-icon", .{name}), .{ .root_source_file = b.path(b.fmt("apps/{s}/icon.txt", .{name})) });
}

/// The target of the Pinyin program, which opens librime while it runs: on Linux that takes the
/// system's own C library, glibc, and Zig's default is another. Null where there is none.
fn pinyinTarget(b: *std.Build, target: std.Build.ResolvedTarget) ?std.Build.ResolvedTarget {
    if (target.result.os.tag == .macos) return target;
    if (target.result.os.tag != .linux) return null;
    if (target.query.isNative()) return target;
    // Debian 12 has 2.36, and the device a later one.
    return b.resolveTargetQuery(.{ .cpu_arch = target.result.cpu.arch, .os_tag = .linux, .abi = .gnu, .glibc_version = .{ .major = 2, .minor = 36, .patch = 0 } });
}

/// The program that knows librime, beside the system, and its tests with a stand-in for librime.
fn addPinyin(b: *std.Build, target: std.Build.ResolvedTarget, optimize: std.lang.Optimize, strip: bool, test_step: *std.Build.Step) void {
    const wanted = pinyinTarget(b, target) orelse return;
    const kit = b.dependency("kit", .{ .target = wanted, .optimize = optimize, .@"max-scale" = @as(u8, 1) }).module("kit");
    var programs: [2]*std.Build.Step.Compile = undefined;
    for (&programs, [_][]const u8{ "pinyin", "pinyin-stand-in" }, [_][]const u8{ "main", "stand_in" }) |*program, name, file| program.* = b.addExecutable(.{
        .name = b.fmt("qubix-{s}", .{name}),
        .root_module = b.createModule(.{
            .root_source_file = b.path(b.fmt("system/pinyin/{s}.zig", .{file})),
            .target = wanted,
            .optimize = optimize,
            .strip = strip,
            .link_libc = true,
            .imports = &.{.{ .name = "kit", .module = kit }},
        }),
    });
    b.installArtifact(programs[0]);
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = programs[0].root_module })).step);
    const paths = b.addOptions();
    paths.addOptionPath("stand_in", programs[1].getEmittedBin());
    const together = b.addTest(.{ .root_module = b.createModule(.{
        .root_source_file = b.path("system/pinyin/tests.zig"),
        .target = wanted,
        .optimize = optimize,
        .imports = &.{.{ .name = "kit", .module = kit }},
    }) });
    together.root_module.addOptions("paths", paths);
    test_step.dependOn(&b.addRunArtifact(together).step);
}

/// Whether Rust can build for a target here: cargo is there, and so is the target's library.
fn hasRust(b: *std.Build, rust_target: ?[]const u8) bool {
    if (b.findProgram(.{ .names = &.{"cargo"} }) == null) return false;
    const triple = rust_target orelse return true;
    var exit_code: u8 = 0;
    const folder = b.runAllowFail(&.{ "rustc", "--print", "target-libdir", "--target", triple }, &exit_code, .ignore) catch return false;
    std.Io.Dir.cwd().access(b.graph.io, std.mem.trim(u8, folder, " \r\n"), .{}) catch return false;
    return true;
}

/// Whether the programs are for a computer like this one, also when they must run on every processor.
fn isForHere(query: std.Target.Query) bool {
    return query.cpu_arch == null and query.os_tag == null and query.abi == null;
}

/// Takes the apps in Rust of an earlier build out of the folder of the programs. Home, the emulator and ./qubix push take
/// what is there, so they would pass for apps of this build. The apps that a user installed are in another folder.
fn removeRustApps(b: *std.Build) void {
    // Windows has never built one, and no rm.
    if (b.graph.host.result.os.tag == .windows) return;
    const remove = b.addSystemCommand(&.{ "rm", "-f" });
    remove.setName("remove the apps in Rust of an earlier build");
    for (rust_apps) |name| remove.addDirectoryArg(b.graph.path(.install_bin, b.fmt("qubix-{s}", .{name})));
    remove.has_side_effects = true;
    b.getInstallStep().dependOn(&remove.step);
}

/// The apps in Rust, beside the system. Cargo builds them, so a computer without Rust, or without its
/// library for the device, leaves them out, and Home doesn't show them.
fn addRustApps(b: *std.Build, target: std.Build.ResolvedTarget, optimize: std.lang.Optimize, strip: bool) void {
    const is_device = target.result.os.tag == .linux and target.result.cpu.arch == .aarch64 and !isForHere(target.query);
    // Windows names the library of the Rust code differently.
    if (target.result.os.tag == .windows or (!is_device and !isForHere(target.query))) return removeRustApps(b);
    if (!hasRust(b, if (is_device) "aarch64-unknown-linux-gnu" else null)) {
        std.log.info("left out the apps in Rust, as this computer {s}", .{if (is_device) "needs Rust and: rustup target add aarch64-unknown-linux-gnu" else "has no Rust"});
        return removeRustApps(b);
    }
    // Rust's library for the device needs glibc.
    const wanted = if (is_device) b.resolveTargetQuery(.{ .cpu_arch = .aarch64, .os_tag = .linux, .abi = .gnu }) else target;
    for (rust_apps) |name| {
        // Zig names a package, and Cargo a library, with underscores.
        const id = std.mem.replaceOwned(u8, b.allocator, name, "-", "_") catch @panic("out of memory");
        const app = b.dependency(id, .{ .target = wanted, .optimize = optimize }).artifact(id);
        if (strip) app.root_module.strip = true;
        b.getInstallStep().dependOn(&b.addInstallArtifact(app, .{ .dest_sub_path = b.fmt("qubix-{s}", .{name}) }).step);
    }
}

/// The screens that the snapshots render: the name they are imported by, and their file.
const snapshot_screens = [_]struct { []const u8, []const u8 }{
    .{ "calculator", "apps/calculator/src/calculator.zig" },
    .{ "network", "apps/network/src/screen.zig" },
    .{ "gps", "apps/gps/src/screen.zig" },
    .{ "settings", "apps/settings/src/screen.zig" },
    .{ "files", "apps/files/src/files.zig" },
    .{ "editor", "apps/editor/src/editor.zig" },
    .{ "terminal", "apps/terminal/src/terminal.zig" },
    .{ "tailscale", "apps/tailscale/src/screen.zig" },
    .{ "messages", "apps/messages/src/screen.zig" },
    .{ "ssh", "apps/ssh/src/screen.zig" },
    .{ "languages", "apps/python/src/runner.zig" },
    .{ "keyboard", "apps/keyboard/src/keyboard.zig" },
    .{ "nfc", "apps/nfc/src/screen.zig" },
    .{ "listener", "apps/listener/src/screen.zig" },
    .{ "trace", "apps/trace/src/screen.zig" },
    .{ "bank-shot", "apps/bank-shot/src/screen.zig" },
    .{ "key-lab", "apps/key-lab/src/screen.zig" },
    .{ "tracker", "apps/tracker/src/screen.zig" },
    .{ "infrared", "apps/infrared/src/screen.zig" },
    .{ "camera", "apps/camera/src/screen.zig" },
    .{ "recorder", "apps/recorder/src/recorder.zig" },
    .{ "scope", "apps/scope/src/scope.zig" },
    .{ "music", "apps/music/src/screen.zig" },
    .{ "satellites", "apps/satellites/src/screen.zig" },
    .{ "aircraft", "apps/aircraft/src/screen.zig" },
    .{ "radio", "apps/radio/src/screen.zig" },
    .{ "store", "apps/store/src/store.zig" },
};

/// One app for several languages, each its own program; it reads its language from its name.
const languages = [_][]const u8{ "python", "ocaml", "rust", "go" };

comptime {
    // Settings shows the kit's version as that of Qubix OS. VERSION has it, and Zig reads versions only from its own manifests.
    const version = std.mem.trimEnd(u8, @embedFile("VERSION"), "\r\n");
    for ([_][]const u8{ @import("build.zig.zon").version, @import("kit").version }) |copy| {
        if (!std.mem.eql(u8, copy, version)) @compileError("build.zig.zon and kit/build.zig.zon must have the version of VERSION. Run python3 scripts/version.py --sync.");
    }
}

pub fn build(b: *std.Build) void {
    catalogue(b);
    const target = b.standardTargetOptions(.{});
    // Not Debug, which is too slow for animations at the resolution of a monitor. This one keeps
    // every safety check.
    const optimize = b.option(std.lang.Optimize, "optimize", "Default: safe") orelse .safe;

    // The kit picks the largest render scale for the target. See kit/build.zig.
    const max_scale = b.option(u8, "max-scale", "Largest render scale, 1 to 4");
    const kit = b.dependency("kit", .{ .target = target, .optimize = optimize, .@"max-scale" = max_scale }).module("kit");
    const imports = [_]std.Build.Module.Import{.{ .name = "kit", .module = kit }};
    // Without debug information a program is half as large, but a crash names no lines of the source.
    const strip = b.option(bool, "strip", "Leave the debug information out") orelse false;

    const system = b.addExecutable(.{
        .name = "qubix-system",
        .root_module = b.createModule(.{
            .root_source_file = b.path("system/main.zig"),
            .target = target,
            .optimize = optimize,
            .strip = strip,
            .imports = &imports,
        }),
    });
    addOptionalIcons(b, system.root_module);
    b.installArtifact(system);
    addRustApps(b, target, optimize, strip);

    // One program renders the snapshots: it either saves them or compares them. It renders the
    // built-in apps' screens too, each imported by name. The pictures of the documents are at scale 4,
    // so it has a kit of its own that can, whatever the target and max-scale leave to the system.
    const pictures_kit = b.dependency("kit", .{ .target = target, .optimize = optimize, .@"max-scale" = @as(u8, 4) }).module("kit");
    const picture_imports = [_]std.Build.Module.Import{.{ .name = "kit", .module = pictures_kit }};
    const snapshot_root = b.createModule(.{
        .root_source_file = b.path("system/snapshots.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &picture_imports,
    });
    addOptionalIcons(b, snapshot_root);
    for (snapshot_screens) |screen| {
        const name, const path = screen;
        snapshot_root.addImport(name, b.createModule(.{
            .root_source_file = b.path(path),
            .target = target,
            .optimize = optimize,
            .imports = &picture_imports,
            // Terminal and the language apps' REPL open a pseudoterminal through libc on macOS.
            .link_libc = if ((std.mem.eql(u8, name, "terminal") or std.mem.eql(u8, name, "languages")) and target.result.os.tag == .macos) true else null,
        }));
    }
    const snapshots = b.addExecutable(.{ .name = "snapshots", .root_module = snapshot_root });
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
    // What two apps do together, with the screens that the snapshots import.
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = snapshot_root })).step);
    // The headless run of the real system needs GPS and Editor beside it.
    const headless_folder = b.addWriteFiles();
    _ = headless_folder.addCopyFile(system.getEmittedBin(), system.out_filename);
    for (built_in_apps) |name| {
        const app = b.addExecutable(.{
            .name = b.fmt("qubix-{s}", .{name}),
            .root_module = b.createModule(.{
                .root_source_file = b.path(b.fmt("{s}/src/main.zig", .{appFolder(b, name)})),
                .target = target,
                .optimize = optimize,
                .strip = strip,
                .imports = &imports,
                // Terminal opens a pseudoterminal through libc on macOS. On Linux it needs none.
                .link_libc = if (std.mem.eql(u8, name, "terminal") and target.result.os.tag == .macos) true else null,
            }),
        });
        b.installArtifact(app);
        if (std.mem.eql(u8, name, "gps") or std.mem.eql(u8, name, "editor"))
            _ = headless_folder.addCopyFile(app.getEmittedBin(), app.out_filename);
        // In the app's folder, where its sample files are.
        const app_tests = b.addRunArtifact(b.addTest(.{ .root_module = app.root_module }));
        app_tests.setCwd(b.path(appFolder(b, name)));
        test_step.dependOn(&app_tests.step);
    }
    for (languages) |language| {
        const app = b.addExecutable(.{
            .name = b.fmt("qubix-{s}", .{language}),
            .root_module = b.createModule(.{
                .root_source_file = b.path("apps/python/src/main.zig"),
                .target = target,
                .optimize = optimize,
                .strip = strip,
                .imports = &imports,
                // The REPL opens a pseudoterminal through libc on macOS.
                .link_libc = if (target.result.os.tag == .macos) true else null,
            }),
        });
        b.installArtifact(app);
    }
    const language_tests = b.addRunArtifact(b.addTest(.{ .root_module = b.createModule(.{
        .root_source_file = b.path("apps/python/src/main.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &imports,
        .link_libc = if (target.result.os.tag == .macos) true else null,
    }) }));
    language_tests.setCwd(b.path("apps/python"));
    test_step.dependOn(&language_tests.step);
    const kit_tests = b.addTest(.{ .root_module = kit });
    const system_tests = b.addTest(.{ .root_module = system.root_module });
    test_step.dependOn(&b.addRunArtifact(kit_tests).step);
    test_step.dependOn(&b.addRunArtifact(system_tests).step);

    addPinyin(b, target, optimize, strip, test_step);

    // GPS keeps recording behind Editor, through the real system. Windows has no background.
    if (target.result.os.tag != .windows) {
        const headless = b.addRunArtifact(b.addExecutable(.{
            .name = "headless",
            .root_module = b.createModule(.{ .root_source_file = b.path("system/headless.zig"), .target = b.graph.host, .optimize = optimize }),
        }));
        headless.addDirectoryArg(headless_folder.getDirectory());
        headless.addFileArg(b.path("apps/gps/src/walk.nmea"));
        _ = headless.addOutputDirectoryArg("headless");
        test_step.dependOn(&headless.step);
    }
}
