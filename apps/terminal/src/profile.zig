//! The optional Fish profile. With "profile fish" in terminal.conf, Terminal starts an
//! interactive fish with the Qubix configuration in qubix.fish, instead of the user's shell.
//!
//! The profile stays inside Terminal: fish gets a configuration folder of Terminal's own,
//! $XDG_CONFIG_HOME/qubix/terminal or ~/.config/qubix/terminal, so the user's fish settings,
//! fish history and login shell stay as they are. Without fish, Terminal runs the user's
//! shell and says why once.
//!
//! Bash gets an rc file of Terminal's own, qubix.bash, in the state folder, which runs the
//! user's ~/.bashrc and then sets Terminal's prompt of two lines. Beside it lies a preset for
//! starship with the same look, which bash and fish use when starship is in PATH. The user's
//! files are never changed.
//!
//! terminal.conf lies beside the system's settings, in the folder that kit.paths.config finds:
//! $XDG_CONFIG_HOME/qubix, else ~/.config/qubix, or the one in QUBIX_HOME when that is set.
//! It has "key value" lines, as settings.conf has:
//!
//!     profile fish        or      profile shell

const std = @import("std");
const builtin = @import("builtin");
const kit = @import("kit");
const ptys = @import("pty.zig");

pub const Profile = enum { shell, fish };

/// What fish runs after its own configuration and before the first prompt.
pub const fish_init = @embedFile("qubix.fish");
/// Terminal's rc file for bash. bash reads it instead of ~/.bashrc, so it runs that first.
pub const bash_rc = @embedFile("qubix.bash");
/// Terminal's preset for starship.
pub const starship_preset = @embedFile("starship.toml");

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

/// Reads the profile from terminal.conf. A missing file means the shell. Of one that is too long only whole lines count.
pub fn load(io: std.Io, environment: *const std.process.Environ.Map) Profile {
    var path_buffer: [max_path]u8 = undefined;
    const path = kit.paths.config(environment, "terminal.conf", &path_buffer) orelse return .shell;
    var buffer: [max_file_size + 1]u8 = undefined;
    const text = kit.paths.readFile(io, .cwd(), path, &buffer) catch return .shell;
    return parse(kit.paths.wholeLines(text, max_file_size));
}

/// Whether the program at `path` is there and may run.
fn canRun(io: std.Io, path: []const u8) bool {
    const stat = std.Io.Dir.cwd().statFile(io, path, .{}) catch return false;
    if (stat.kind != .file) return false;
    std.Io.Dir.cwd().access(io, path, .{ .execute = true }) catch return false;
    return true;
}

/// Where a program lies in PATH, if it is there and may run.
pub fn findProgram(io: std.Io, environment: *const std.process.Environ.Map, name: []const u8, buffer: []u8) ?[]const u8 {
    const search = environment.get("PATH") orelse return null;
    var folders = std.mem.tokenizeScalar(u8, search, ':');
    while (folders.next()) |folder| {
        const path = std.fmt.bufPrint(buffer, "{s}/{s}", .{ folder, name }) catch continue;
        if (canRun(io, path)) return path;
    }
    return null;
}

/// Writes one of Terminal's files into its state folder and gives its path, or null when it
/// can't be written, so that the shell still starts, with a plainer prompt.
fn writeStateFile(arena: std.mem.Allocator, io: std.Io, environment: *const std.process.Environ.Map, name: []const u8, data: []const u8) ?[]const u8 {
    var path_buffer: [max_path]u8 = undefined;
    const path = kit.paths.state(environment, name, &path_buffer) orelse return null;
    kit.paths.makeParent(io, path) catch return null;
    std.Io.Dir.cwd().writeFile(io, .{ .sub_path = path, .data = data }) catch return null;
    return arena.dupe(u8, path) catch null;
}

fn writeStarshipPreset(arena: std.mem.Allocator, io: std.Io, environment: *const std.process.Environ.Map) ?[]const u8 {
    return writeStateFile(arena, io, environment, "terminal/starship.toml", starship_preset);
}

/// The user's shell with Terminal's prompt, through Terminal's rc file when it is bash. When
/// SHELL names a program that can't run, it is /bin/sh, with a notice that says so.
pub fn prepareShell(arena: std.mem.Allocator, io: std.Io, environment: *const std.process.Environ.Map) !ptys.Command {
    const path = ptys.Command.shellPath(environment);
    if (!canRun(io, path)) {
        // sh gets its own prompt, since it can't read that of bash or zsh.
        var plain = try environment.clone(arena);
        try plain.put("SHELL", "/bin/sh");
        var command = try ptys.Command.shell(arena, &plain, null, null);
        command.notice = try std.fmt.allocPrint(arena, "{s} can't run, so sh runs.", .{std.fs.path.basenamePosix(path)});
        return command;
    }
    const bash = ptys.shellKind(path) == .bash;
    if (!bash) return ptys.Command.shell(arena, environment, null, null);
    const rc = writeStateFile(arena, io, environment, "terminal/bashrc", bash_rc);
    return ptys.Command.shell(arena, environment, rc, writeStarshipPreset(arena, io, environment));
}

/// fish with the Qubix profile. Its configuration folder is Terminal's own; qubix.fish gives
/// programs started from fish the user's folder back, which QUBIX_XDG_CONFIG_HOME carries.
/// `starship` is the path of Terminal's starship preset, for when starship is there.
pub fn fishCommand(arena: std.mem.Allocator, environment: *const std.process.Environ.Map, fish: []const u8, starship: ?[]const u8) !ptys.Command {
    var folder_buffer: [max_path]u8 = undefined;
    const folder = kit.paths.config(environment, "terminal", &folder_buffer) orelse return error.NoHomeFolder;
    var set: [3][2][]const u8 = undefined;
    var count: usize = 0;
    set[count] = .{ "XDG_CONFIG_HOME", try arena.dupe(u8, folder) };
    count += 1;
    if (environment.get("XDG_CONFIG_HOME")) |original| {
        set[count] = .{ "QUBIX_XDG_CONFIG_HOME", original };
        count += 1;
    }
    if (starship) |path| {
        set[count] = .{ ptys.starship_variable, path };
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
        .envp = try ptys.programEnvironment(arena, environment, set[0..count], &.{ "QUBIX_XDG_CONFIG_HOME", ptys.starship_variable }),
        .folder = try ptys.Command.startFolder(arena, environment),
        .fish = true,
    };
}

/// fish with the Qubix profile, or the user's shell with a notice that says why.
pub fn prepareFish(arena: std.mem.Allocator, io: std.Io, environment: *const std.process.Environ.Map) !ptys.Command {
    var fish_buffer: [max_path]u8 = undefined;
    const found = findProgram(io, environment, "fish", &fish_buffer);
    if (found) |fish| {
        if (fishCommand(arena, environment, fish, writeStarshipPreset(arena, io, environment))) |command| return command else |err| std.log.info("can't set up fish: {t}", .{err});
    }
    var command = try prepareShell(arena, io, environment);
    const shell = std.fs.path.basenamePosix(std.mem.span(command.path));
    command.notice = try std.fmt.allocPrint(arena, "fish {s}, so {s} runs.", .{ if (found == null) "isn't installed" else "can't be set up", shell });
    return command;
}

/// What Terminal runs: the arguments as a command; else fish with the Qubix profile, when
/// terminal.conf chooses it and fish is installed; else the user's shell with Terminal's prompt.
pub fn prepare(arena: std.mem.Allocator, io: std.Io, environment: *const std.process.Environ.Map, arguments: []const [:0]const u8) !ptys.Command {
    if (arguments.len > 0) return ptys.Command.prepare(arena, environment, arguments);
    if (load(io, environment) == .fish) return prepareFish(arena, io, environment);
    return prepareShell(arena, io, environment);
}

test "terminal.conf chooses the profile, and anything else is the shell" {
    try std.testing.expectEqual(Profile.fish, parse("profile fish\n"));
    try std.testing.expectEqual(Profile.fish, parse("# Terminal\n  profile \t fish  \r\nother line\n"));
    try std.testing.expectEqual(Profile.shell, parse("profile shell"));
    try std.testing.expectEqual(Profile.shell, parse("profile zsh"));
    try std.testing.expectEqual(Profile.shell, parse(""));
    try std.testing.expectEqual(Profile.shell, parse("profilefish"));
}

test "terminal.conf is read from the kit's configuration folder" {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var folder: [1024]u8 = undefined;
    const home = folder[0..try directory.dir.realPathFile(io, ".", &folder)];
    var environment = std.process.Environ.Map.init(std.testing.allocator);
    defer environment.deinit();
    try std.testing.expectEqual(Profile.shell, load(io, &environment));
    try environment.put("QUBIX_HOME", home);
    try directory.dir.createDirPath(io, ".config/qubix");
    try directory.dir.writeFile(io, .{ .sub_path = ".config/qubix/terminal.conf", .data = "profile fish\n" });
    try std.testing.expectEqual(Profile.fish, load(io, &environment));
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
    for ([_][]const u8{ "function fish_prompt", "fish_color_autosuggestion brblack", "set -g fish_history qubix" }) |part| {
        try std.testing.expect(std.mem.find(u8, fish_init, part) != null);
    }
}

/// Where `part` first lies in `text`; the test fails without it.
fn findPart(text: []const u8, part: []const u8) !usize {
    return std.mem.find(u8, text, part) orelse {
        std.debug.print("missing: {s}\n", .{part});
        return error.TestUnexpectedResult;
    };
}

test "the Fish prompt draws the blocks of bash's, in the same order and colours" {
    // user@host, the folder, a virtual environment, jobs and a failed status, then $.
    var at: usize = try findPart(fish_init, "function fish_prompt");
    for ([_][]const u8{ "--background blue", "--background brblack", "--background green", "--background white", "--background red", "set_color normal", "printf '\\n'", "set_color yellow" }) |part| {
        at += try findPart(fish_init[at..], part) + part.len;
    }
    var lines = std.mem.tokenizeScalar(u8, bash_rc, '\n');
    var codes: [5][]const u8 = undefined;
    var count: usize = 0;
    while (lines.next()) |line| {
        const start = std.mem.find(u8, line, "\\[\\e[") orelse continue;
        const code = line[start + 5 ..][0..2];
        if (code[1] == 'm' or count == codes.len) continue;
        codes[count] = code;
        count += 1;
    }
    // Blue, bright black, green, white and red, as background codes.
    try std.testing.expectEqual(5, count);
    for ([_][]const u8{ "44", "10", "42", "47", "41" }, codes) |wanted, code| try std.testing.expectEqualStrings(wanted, code);
    // With starship, its own prompt from Terminal's preset; the variable goes either way.
    const starship = try findPart(fish_init, "starship init fish | source");
    try std.testing.expect(try findPart(fish_init, "set -e QUBIX_STARSHIP_CONFIG") > starship);
    // The profile's last command succeeds, so that the first prompt shows no failed status.
    try std.testing.expect(std.mem.endsWith(u8, fish_init, "    set -e QUBIX_STARSHIP_CONFIG\nend\n"));
}

test "the bash rc file runs the user's first and keeps their PROMPT_COMMAND" {
    const user = try findPart(bash_rc, ". ~/.bashrc");
    try std.testing.expect(try findPart(bash_rc, "__qubix_starship=${QUBIX_STARSHIP_CONFIG-}") < user);
    try std.testing.expect(try findPart(bash_rc, "eval \"$(starship init bash)\"") > user);
    try std.testing.expect(try findPart(bash_rc, "PROMPT_COMMAND=$'__qubix_keep\\n'\"${PROMPT_COMMAND-}\"$'\\n__qubix_prompt'") > user);
    // A folder's name is text in a variable, never prompt code.
    _ = try findPart(bash_rc, "PS1+='\\[\\e[100m\\] ${__qubix_shown_folder} '");
}

test "the starship preset has the same blocks, ASCII symbols and no git branch" {
    for (starship_preset) |byte| try std.testing.expect(byte < 0x80);
    _ = try findPart(starship_preset, "format = \"\"\"\n$username\\\n$hostname\\\n$directory\\\n$python\\\n");
    _ = try findPart(starship_preset, "$all\\\n$jobs\\\n$status\\\n$line_break\\\n$character\"\"\"");
    _ = try findPart(starship_preset, "add_newline = false");
    for ([_][]const u8{ "git_branch", "git_commit", "git_state", "git_status" }) |module| {
        var buffer: [64]u8 = undefined;
        _ = try findPart(starship_preset, try std.fmt.bufPrint(&buffer, "[{s}]\ndisabled = true", .{module}));
    }
    // Only backgrounds that Terminal maps to theme roles; the text colour is Terminal's choice.
    const backgrounds = [_][]const u8{ "bg:blue", "bg:bright-black", "bg:green", "bg:white", "bg:red" };
    var lines = std.mem.tokenizeScalar(u8, starship_preset, '\n');
    var styles: usize = 0;
    while (lines.next()) |line| {
        if (!std.mem.startsWith(u8, line, "style") and !std.mem.startsWith(u8, line, "read_only_style")) continue;
        styles += 1;
        const value = std.mem.trim(u8, line[std.mem.findScalar(u8, line, '=').? + 1 ..], " \"");
        for (backgrounds) |background| {
            if (std.mem.eql(u8, value, background)) break;
        } else return error.NotATerminalBackground;
    }
    try std.testing.expect(styles > 10);
}

test "a profile that is cut off in a long file isn't chosen" {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var home: [128]u8 = undefined;
    var environment = std.process.Environ.Map.init(std.testing.allocator);
    defer environment.deinit();
    try environment.put("QUBIX_HOME", try std.fmt.bufPrint(&home, ".zig-cache/tmp/{s}", .{directory.sub_path}));
    try std.testing.expectEqual(Profile.shell, load(io, &environment));
    try directory.dir.createDirPath(io, ".config/qubix");
    // The file just fits, with and without the end of its line, and then the line goes on.
    for ([_]struct { []const u8, usize, Profile }{
        .{ "\nprofile fish", max_file_size, .fish },
        .{ "\nprofile fish\n", max_file_size, .fish },
        .{ "\nprofile fish-of-my-own\n", max_file_size + "-of-my-own\n".len, .shell },
        .{ "\nprofile fish\n#", max_file_size + 1, .fish },
    }) |case| {
        const end, const size, const profile = case;
        var text: [2 * max_file_size]u8 = @splat('#');
        @memcpy(text[size - end.len ..][0..end.len], end);
        try directory.dir.writeFile(io, .{ .sub_path = ".config/qubix/terminal.conf", .data = text[0..size] });
        errdefer std.debug.print("{s}\n", .{end});
        try std.testing.expectEqual(profile, load(io, &environment));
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
    const shell = try std.fmt.allocPrint(arena.allocator(), "{s}/zsh", .{folder});
    try environment.put("SHELL", shell);

    // SHELL names a program that isn't there: sh runs, with a prompt that it can read.
    const missing = try prepareShell(arena.allocator(), io, &environment);
    try std.testing.expectEqualStrings("/bin/sh", std.mem.span(missing.path));
    try std.testing.expectEqualStrings("zsh can't run, so sh runs.", missing.notice.?);
    var index: usize = 0;
    while (missing.envp[index]) |entry| : (index += 1) {
        const variable = std.mem.span(entry);
        try std.testing.expect(!std.mem.startsWith(u8, variable, "PS1=") or std.mem.find(u8, variable, "${PWD}") != null);
    }
    try directory.dir.writeFile(io, .{ .sub_path = "zsh", .data = "#!/bin/sh\n" });
    const zsh = try directory.dir.openFile(io, "zsh", .{});
    try zsh.setPermissions(io, .executable_file);
    zsh.close(io);
    try std.testing.expectEqual(null, (try prepareShell(arena.allocator(), io, &environment)).notice);

    var fish_buffer: [max_path]u8 = undefined;
    try std.testing.expectEqual(null, findProgram(io, &environment, "fish", &fish_buffer));
    const fallback = try prepareFish(arena.allocator(), io, &environment);
    try std.testing.expectEqualStrings(shell, std.mem.span(fallback.path));
    try std.testing.expectEqualStrings("fish isn't installed, so zsh runs.", fallback.notice.?);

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
    // Fish is there, and what it needs isn't: the notice doesn't send anyone to install it again.
    _ = environment.swapRemove("HOME");
    const unset = try prepareFish(arena.allocator(), io, &environment);
    try std.testing.expectEqualStrings("fish can't be set up, so zsh runs.", unset.notice.?);
}
