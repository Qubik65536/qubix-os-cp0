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

/// What the Rust compiler answers in the folder of an app, which can choose a version of its own. It is empty without a compiler.
fn askRust(b: *std.Build, arguments: []const []const u8) []const u8 {
    const command = std.mem.concat(b.allocator, []const u8, &.{ &.{"rustc"}, arguments }) catch @panic("out of memory");
    return switch (b.runFallible(command, .{ .cwd = .{ .dir = b.root.root_dir.handle }, .stderr_behavior = .ignore })) {
        .success => |answer| std.mem.trim(u8, answer, "\r\n"),
        else => "",
    };
}

/// The rest of the line that starts with a name, such as host in the answer to rustc -vV.
fn valueOf(answer: []const u8, name: []const u8) ?[]const u8 {
    var lines = std.mem.tokenizeAny(u8, answer, "\r\n");
    while (lines.next()) |line| if (std.mem.cutPrefix(u8, line, name)) |value| return value;
    return null;
}

/// Adds a flag for rustc to those of the caller.
fn addRustFlag(run: *std.Build.Step.Run, flag: []const u8) void {
    const b = run.step.owner;
    const environment = run.getEnvMap();
    // Cargo reads only the first of these that is there. The last one adds to the flags of cargo's configuration files.
    // Flags for one target in such a file go before it: then those count, and this one doesn't.
    const name = for ([_][]const u8{ "CARGO_ENCODED_RUSTFLAGS", "RUSTFLAGS" }) |name| {
        if (environment.get(name) != null) break name;
    } else "CARGO_BUILD_RUSTFLAGS";
    const is_encoded = std.mem.eql(u8, name, "CARGO_ENCODED_RUSTFLAGS");
    // Spaces separate the flags of the other two, so a flag with a space in it can't be there.
    if (!is_encoded and std.mem.findAny(u8, flag, &std.ascii.whitespace) != null) return;
    const flags = environment.get(name) orelse "";
    const separator = if (flags.len == 0) "" else if (is_encoded) "\x1f" else " ";
    run.setEnvironmentVariable(name, b.fmt("{s}{s}{s}", .{ flags, separator, flag }));
}

/// Rust writes the paths of source files into a program, for its messages about a panic. This takes the folders of this computer
/// out of them, so that a program doesn't tell who built it and where. A message then has apps/snake/src/rules.rs:12:5.
fn shortenPaths(run: *std.Build.Step.Run, kit_folder: []const u8, about_rust: []const u8) void {
    const b = run.step.owner;
    if (std.fs.path.dirname(kit_folder)) |above| addRustFlag(run, b.fmt("--remap-path-prefix={s}=", .{above}));
    // With its source installed, Rust names its own files by their place here, and otherwise by its revision.
    const revision = valueOf(about_rust, "commit-hash: ") orelse return;
    const rust_folder = askRust(b, &.{ "--print", "sysroot" });
    if (rust_folder.len == 0 or std.mem.eql(u8, revision, "unknown")) return;
    addRustFlag(run, b.fmt("--remap-path-prefix={s}=/rustc/{s}", .{ b.pathJoin(&.{ rust_folder, "lib/rustlib/src/rust" }), revision }));
}

/// The folder of the kit that the build.zig.zon of an app names, in full.
fn folderOf(kit: *std.Build.Dependency) []const u8 {
    const b = kit.builder;
    return b.root.root_dir.handle.realPathFileAlloc(b.graph.io, ".", b.allocator) catch @panic("the kit's folder can't be read");
}

/// Runs cargo in the folder of an app. QUBIX_KIT names the kit that build.zig.zon gives, so that the qubix crate stops the build when
/// Cargo.toml takes it from another kit.
pub fn cargo(b: *std.Build, kit: *std.Build.Dependency, arguments: []const []const u8) *std.Build.Step.Run {
    // Zig keeps a build's environment with the build, and would run cargo with an old one later.
    b.graph.poisonCache();
    const run = b.addSystemCommand(&.{"cargo"});
    run.addArgs(arguments);
    run.setCwd(b.path("."));
    run.setEnvironmentVariable("QUBIX_KIT", folderOf(kit));
    // Cargo knows when its output is up to date, so let it decide each time.
    run.has_side_effects = true;
    return run;
}

pub const RustLibraryOptions = struct {
    /// The name of the library in Cargo.toml, with underscores for hyphens.
    name: []const u8,
    /// What Rust calls the target. Null is this computer.
    target: ?[]const u8 = null,
    /// The folder of cargo's output, from the folder of the app.
    output: []const u8 = "target",
};

/// Builds the Rust code of an app, and links it into the app's program. Cargo is told where its output goes and for which target, as
/// the settings of the user can name others. Zig would then link what an earlier build left behind.
pub fn linkRustLibrary(b: *std.Build, kit: *std.Build.Dependency, program: *std.Build.Step.Compile, options: RustLibraryOptions) void {
    const about_rust = askRust(b, &.{"-vV"});
    // Without a compiler cargo fails at any name, and says what is missing.
    const triple = options.target orelse valueOf(about_rust, "host: ") orelse "unknown";
    const run = cargo(b, kit, &.{ "build", "--release", "--quiet", "--target", triple, "--target-dir", options.output });
    shortenPaths(run, folderOf(kit), about_rust);
    program.root_module.addObjectFile(b.path(b.fmt("{s}/{s}/release/lib{s}.a", .{ options.output, triple, options.name })));
    program.step.dependOn(&run.step);
    // Rust's standard library unwinds with libunwind, which Zig links together with libc++. On macOS the system provides it.
    if (program.root_module.resolved_target.?.result.os.tag == .linux) program.root_module.link_libcpp = true;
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
