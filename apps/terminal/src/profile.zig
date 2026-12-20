//! The optional Fish profile. With "profile fish" in terminal.conf, Terminal starts an
//! interactive fish with the Qubix configuration in qubix.fish, instead of the user's shell.
//!
//! The profile stays inside Terminal: fish gets a configuration folder of Terminal's own,
//! $XDG_CONFIG_HOME/qubix/terminal or ~/.config/qubix/terminal, so the user's fish settings,
//! fish history and login shell stay as they are. Without fish, Terminal runs the user's
//! shell and says why once.
//!
//! terminal.conf lies beside the system's settings, in $XDG_CONFIG_HOME/qubix or else in
//! ~/.config/qubix. It has "key value" lines, as settings.conf has:
//!
//!     profile fish        or      profile shell

const std = @import("std");
const builtin = @import("builtin");
const ptys = @import("pty.zig");

pub const Profile = enum { shell, fish };

/// What fish runs after its own configuration and before the first prompt.
pub const fish_init = @embedFile("qubix.fish");

const max_path = 1024;
const max_file_size = 1024;

/// The profile that terminal.conf chooses. Without a valid "profile" line it is the shell.
pub fn parse(text: []const u8) Profile {
    var profile: Profile = .shell;
    var lines = std.mem.tokenizeAny(u8, text, "\r\n");
    while (lines.next()) |line| {
        const trimmed = std.mem.trim(u8, line, " \t");
        if (trimmed.len == 0 or trimmed[0] == '#') continue;
        const space = std.mem.findAny(u8, trimmed, " \t") orelse continue;
        if (!std.mem.eql(u8, trimmed[0..space], "profile")) continue;
        profile = std.meta.stringToEnum(Profile, std.mem.trim(u8, trimmed[space..], " \t")) orelse profile;
    }
    return profile;
}

/// A place in the "qubix" folder of the user's configuration folder: $XDG_CONFIG_HOME/qubix,
/// else ~/.config/qubix, as for the system's settings.
fn configPath(environment: *const std.process.Environ.Map, name: []const u8, buffer: []u8) ?[]const u8 {
    if (environment.get("XDG_CONFIG_HOME")) |config| if (config.len > 0)
        return std.fmt.bufPrint(buffer, "{s}/qubix/{s}", .{ config, name }) catch null;
    if (environment.get("HOME")) |home| if (home.len > 0)
        return std.fmt.bufPrint(buffer, "{s}/.config/qubix/{s}", .{ home, name }) catch null;
    return null;
}

/// Reads the profile from terminal.conf. A missing file means the shell.
pub fn load(io: std.Io, environment: *const std.process.Environ.Map) Profile {
    var path_buffer: [max_path]u8 = undefined;
    const path = configPath(environment, "terminal.conf", &path_buffer) orelse return .shell;
    var buffer: [max_file_size]u8 = undefined;
    const text = std.Io.Dir.cwd().readFile(io, path, &buffer) catch return .shell;
    return parse(text);
}

/// Where a program lies in PATH, if it is there and may run.
pub fn findProgram(io: std.Io, environment: *const std.process.Environ.Map, name: []const u8, buffer: []u8) ?[]const u8 {
    const search = environment.get("PATH") orelse return null;
    var folders = std.mem.tokenizeScalar(u8, search, ':');
    while (folders.next()) |folder| {
        const path = std.fmt.bufPrint(buffer, "{s}/{s}", .{ folder, name }) catch continue;
        const stat = std.Io.Dir.cwd().statFile(io, path, .{}) catch continue;
        if (stat.kind != .file) continue;
        std.Io.Dir.cwd().access(io, path, .{ .execute = true }) catch continue;
        return path;
    }
    return null;
}

/// fish with the Qubix profile. Its configuration folder is Terminal's own; qubix.fish gives
/// programs started from fish the user's folder back, which QUBIX_XDG_CONFIG_HOME carries.
pub fn fishCommand(arena: std.mem.Allocator, environment: *const std.process.Environ.Map, fish: []const u8) !ptys.Command {
    var folder_buffer: [max_path]u8 = undefined;
    const folder = configPath(environment, "terminal", &folder_buffer) orelse return error.NoHomeFolder;
    var set: [2][2][]const u8 = undefined;
    var count: usize = 0;
    set[count] = .{ "XDG_CONFIG_HOME", try arena.dupe(u8, folder) };
    count += 1;
    if (environment.get("XDG_CONFIG_HOME")) |original| {
        set[count] = .{ "QUBIX_XDG_CONFIG_HOME", original };
        count += 1;
    }
    const path = try arena.dupeSentinel(u8, fish, 0);
    const argv = try arena.allocSentinel(?[*:0]const u8, 4, null);
    argv[0] = path;
    argv[1] = "--interactive";
    argv[2] = "--init-command";
    argv[3] = fish_init;
    return .{
        .path = path,
        .argv = argv.ptr,
        .envp = try ptys.programEnvironment(arena, environment, set[0..count], &.{"QUBIX_XDG_CONFIG_HOME"}),
        .folder = try ptys.Command.startFolder(arena, environment),
        .fish = true,
    };
}

/// fish with the Qubix profile, or the user's shell with a notice that says why.
pub fn prepareFish(arena: std.mem.Allocator, io: std.Io, environment: *const std.process.Environ.Map) !ptys.Command {
    var fish_buffer: [max_path]u8 = undefined;
    if (findProgram(io, environment, "fish", &fish_buffer)) |fish| {
        if (fishCommand(arena, environment, fish)) |command| return command else |_| {}
    }
    var command = try ptys.Command.prepare(arena, environment, &.{});
    const shell = std.fs.path.basenamePosix(ptys.Command.shellPath(environment));
    command.notice = try std.fmt.allocPrint(arena, "fish isn't installed: using {s}.", .{shell});
    return command;
}

/// What Terminal runs: the arguments as a command; else fish with the Qubix profile, when
/// terminal.conf chooses it and fish is installed; else the user's shell.
pub fn prepare(arena: std.mem.Allocator, io: std.Io, environment: *const std.process.Environ.Map, arguments: []const [:0]const u8) !ptys.Command {
    if (arguments.len > 0 or load(io, environment) != .fish) return ptys.Command.prepare(arena, environment, arguments);
    return prepareFish(arena, io, environment);
}

test "terminal.conf chooses the profile, and anything else is the shell" {
    try std.testing.expectEqual(Profile.fish, parse("profile fish\n"));
    try std.testing.expectEqual(Profile.fish, parse("# Terminal\n  profile \t fish  \r\nother line\n"));
    try std.testing.expectEqual(Profile.shell, parse("profile shell"));
    try std.testing.expectEqual(Profile.shell, parse("profile zsh"));
    try std.testing.expectEqual(Profile.shell, parse(""));
    try std.testing.expectEqual(Profile.shell, parse("profilefish"));
}

test "terminal.conf and fish's folder lie beside the system's settings" {
    var environment = std.process.Environ.Map.init(std.testing.allocator);
    defer environment.deinit();
    var buffer: [256]u8 = undefined;
    try std.testing.expectEqual(null, configPath(&environment, "terminal.conf", &buffer));
    try environment.put("HOME", "/home/qubix");
    try std.testing.expectEqualStrings("/home/qubix/.config/qubix/terminal.conf", configPath(&environment, "terminal.conf", &buffer).?);
    try environment.put("XDG_CONFIG_HOME", "/config");
    try std.testing.expectEqualStrings("/config/qubix/terminal", configPath(&environment, "terminal", &buffer).?);
}

test "the fish configuration uses named colours only, globally, and draws its own prompt" {
    const named = [_][]const u8{ "normal", "black", "red", "green", "yellow", "blue", "magenta", "cyan", "white", "brblack", "brred", "brgreen", "bryellow", "brblue", "brmagenta", "brcyan", "brwhite" };
    var lines = std.mem.tokenizeScalar(u8, fish_init, '\n');
    var colours: usize = 0;
    while (lines.next()) |line| {
        // Nothing universal, which fish would save in its variables file.
        try std.testing.expect(std.mem.find(u8, line, "set -U") == null and std.mem.find(u8, line, "--universal") == null);
        if (!std.mem.startsWith(u8, line, "set -g fish_color_") and !std.mem.startsWith(u8, line, "set -g fish_pager_color_")) continue;
        colours += 1;
        var words = std.mem.tokenizeScalar(u8, line, ' ');
        for (0..3) |_| _ = words.next();
        while (words.next()) |word| {
            const colour = if (std.mem.startsWith(u8, word, "--background=")) word["--background=".len..] else word;
            if (std.mem.startsWith(u8, colour, "--")) continue;
            for (named) |name| {
                if (std.mem.eql(u8, colour, name)) break;
            } else return error.NotANamedColour;
        }
    }
    try std.testing.expect(colours > 20);
    for ([_][]const u8{ "function fish_prompt", "set mark '!'", "fish_color_autosuggestion brblack", "set -g fish_history qubix" }) |part| {
        try std.testing.expect(std.mem.find(u8, fish_init, part) != null);
    }
}

test "fish is found in PATH; without it the shell runs and says why" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    var folder_buffer: [max_path]u8 = undefined;
    const folder = folder_buffer[0..try directory.dir.realPathFile(io, ".", &folder_buffer)];
    var environment = std.process.Environ.Map.init(arena.allocator());
    try environment.put("PATH", folder);
    try environment.put("HOME", folder);
    try environment.put("SHELL", "/bin/zsh");

    var fish_buffer: [max_path]u8 = undefined;
    try std.testing.expectEqual(null, findProgram(io, &environment, "fish", &fish_buffer));
    const fallback = try prepareFish(arena.allocator(), io, &environment);
    try std.testing.expectEqualStrings("/bin/zsh", std.mem.span(fallback.path));
    try std.testing.expectEqualStrings("fish isn't installed: using zsh.", fallback.notice.?);

    // A file named fish that may not run doesn't count; one that may, does.
    try directory.dir.writeFile(io, .{ .sub_path = "fish", .data = "#!/bin/sh\n" });
    try std.testing.expectEqual(null, findProgram(io, &environment, "fish", &fish_buffer));
    const file = try directory.dir.openFile(io, "fish", .{});
    try file.setPermissions(io, .executable_file);
    file.close(io);
    const command = try prepareFish(arena.allocator(), io, &environment);
    try std.testing.expect(std.mem.endsWith(u8, std.mem.span(command.path), "/fish"));
    try std.testing.expectEqual(null, command.notice);
    try std.testing.expectEqualStrings("--init-command", std.mem.span(command.argv[2].?));
}
