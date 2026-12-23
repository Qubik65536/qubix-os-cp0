//! The pseudoterminal (PTY) between Terminal and the shell. The shell reads keys from it and
//! writes its output to it, as it would with a physical terminal. Linux and macOS only.
//!
//! On Linux the app has no C library, so it talks to the kernel directly: /dev/ptmx, then
//! fork, setsid, TIOCSCTTY, dup2 and execve. macOS has no stable system call interface, so
//! there the same steps go through its C library.

const builtin = @import("builtin");
const std = @import("std");
const kit = @import("kit");

pub const supported = builtin.os.tag == .linux or builtin.os.tag == .macos;

pub const Size = struct { columns: u16, rows: u16 };

/// What a read found: bytes, nothing yet, or the end, when the shell has closed its side.
pub const Read = union(enum) { data: usize, empty, closed };

/// How a program ended: with an exit status, killed by a signal, or in a way the system
/// didn't report, such as when another wait collected it first.
pub const Exit = union(enum) { code: u8, signal: u8, unknown };

/// Reads a status from wait(): the signal in the low 7 bits, else the exit status above them.
pub fn decodeStatus(status: u32) Exit {
    const signal = status & 0x7f;
    if (signal == 0) return .{ .code = @truncate(status >> 8) };
    // 0x7f marks a stopped program, which wait() reports only when asked to.
    if (signal == 0x7f) return .unknown;
    return .{ .signal = @intCast(signal) };
}

/// The script that /bin/sh runs for several arguments: they are a program, which the shell
/// looks up in PATH, and its arguments, which it passes on without parsing them again.
const exec_arguments = "exec \"$0\" \"$@\"";

fn nonEmpty(value: ?[]const u8) ?[]const u8 {
    const text = value orelse return null;
    return if (text.len == 0) null else text;
}

/// The environment of the program: this app's, with TERM for the screen and the variables in
/// `set`, and without those in `unset`.
pub fn programEnvironment(
    arena: std.mem.Allocator,
    environment: *const std.process.Environ.Map,
    set: []const [2][]const u8,
    unset: []const []const u8,
) ![*:null]const ?[*:0]const u8 {
    var map = try environment.clone(arena);
    try map.put("TERM", "xterm");
    // A kit app started from the shell would otherwise draw into this app's frames.
    // The size comes from the PTY, never from old variables.
    for ([_][]const u8{ "QUBIX_FRAMEBUFFER", "QUBIX_CLOCK", "COLUMNS", "LINES" }) |name| _ = map.swapRemove(name);
    // Without the frame such an app would think that it is on the device.
    if (!kit.hardware.mayUse(environment)) try map.put("QUBIX_HARDWARE", "none");
    for (unset) |name| _ = map.swapRemove(name);
    for (set) |pair| try map.put(pair[0], pair[1]);
    const block = try map.createPosixBlock(arena, .{});
    return block.slice.ptr;
}

/// Writes `text` with each place where `folder` starts a path written as ~.
fn abbreviateFolder(writer: *std.Io.Writer, text: []const u8, folder: ?[]const u8) !void {
    const home = folder orelse return writer.writeAll(text);
    var rest = text;
    while (std.mem.find(u8, rest, home)) |at| {
        const after = rest[at + home.len ..];
        const ends_name = after.len == 0 or after[0] == '/' or after[0] == ' ' or after[0] == '\'';
        const starts_word = at == 0 or rest[at - 1] == ' ' or rest[at - 1] == '\'' or rest[at - 1] == '=';
        try writer.writeAll(rest[0..at]);
        try writer.writeAll(if (ends_name and starts_word) "~" else home);
        rest = after;
    }
    try writer.writeAll(rest);
}

/// The title of a command: the program's file name without its folder, then its arguments
/// with the home folder written as ~, so that no user name shows. One argument is a command
/// line, whose first word is the program, maybe in the single quotes that kit apps add.
pub fn commandTitle(arena: std.mem.Allocator, arguments: []const [:0]const u8, home: ?[]const u8) ![]const u8 {
    var program: []const u8 = arguments[0];
    var rest: []const u8 = "";
    if (arguments.len == 1) {
        const line = arguments[0];
        if (line.len > 0 and line[0] == '\'') {
            const close = std.mem.findScalarPos(u8, line, 1, '\'') orelse line.len;
            program = line[1..close];
            rest = line[@min(close + 1, line.len)..];
        } else {
            const space = std.mem.findScalar(u8, line, ' ') orelse line.len;
            program = line[0..space];
            rest = line[space..];
        }
    } else rest = try std.mem.join(arena, " ", arguments[1..]);
    var title: std.Io.Writer.Allocating = .init(arena);
    const name = std.fs.path.basenamePosix(program);
    try title.writer.writeAll(if (name.len > 0) name else program);
    if (arguments.len > 1 and rest.len > 0) try title.writer.writeByte(' ');
    try abbreviateFolder(&title.writer, rest, home);
    return title.written();
}

/// The shells whose prompt Terminal knows how to write. Others get a prompt that any POSIX
/// shell reads.
pub const ShellKind = enum { bash, zsh, other };

/// What kind of shell the program at `path` is, by its file name.
pub fn shellKind(path: []const u8) ShellKind {
    return std.meta.stringToEnum(ShellKind, std.fs.path.basenamePosix(path)) orelse .other;
}

/// Whether this app runs as root, whose prompt ends in # instead of $.
pub fn isRoot() bool {
    return switch (builtin.os.tag) {
        .linux => std.os.linux.geteuid() == 0,
        .macos => std.c.geteuid() == 0,
        else => false,
    };
}

/// The prompt for zsh and other shells, which get it in the environment: two lines, blocks with
/// the facts, then $ (# for root) and the command, which so has the whole width. Bash and the
/// Fish profile draw theirs in their own files. zsh can't drop user@host as a block or show a
/// virtual environment from PS1 alone, so its first line is cut at the start when it is too
/// wide, keeping the folder's end. A plain POSIX shell shows the whole folder from PWD.
// The folder's block by its own code: zsh draws %K{8} only where the terminal's description has
// more than 8 colours, which Debian's doesn't.
const zsh_prompt = "%-1<...<%K{blue} %n@%m %{\x1b[100m%} %~ %(1j.%K{white} %j .)%(?..%K{red} %? )%<<%k\n%F{yellow}%(!.#.$)%f ";
const bash_prompt = "\\[\\e[100m\\] \\w \\[\\e[m\\]\\n\\[\\e[33m\\]\\$\\[\\e[m\\] ";
const posix_prompt = "\x1b[100m ${PWD} \x1b[m\n\x1b[33m$\x1b[m ";
const posix_root_prompt = "\x1b[100m ${PWD} \x1b[m\n\x1b[33m#\x1b[m ";

/// The prompt that goes into the environment of a shell of this kind.
fn environmentPrompt(kind: ShellKind) []const u8 {
    return switch (kind) {
        // Bash gets its prompt from Terminal's rc file; this one is for bash without it.
        .bash => bash_prompt,
        .zsh => zsh_prompt,
        .other => if (isRoot()) posix_root_prompt else posix_prompt,
    };
}

/// Carries the path of Terminal's starship preset to its bash rc file and the Fish profile,
/// which point STARSHIP_CONFIG at it when starship is there, and then remove this variable.
pub const starship_variable = "QUBIX_STARSHIP_CONFIG";

/// The signals of the system.
const Signal = switch (builtin.os.tag) {
    .linux => std.os.linux.SIG,
    .macos => std.c.SIG,
    else => enum { INT, QUIT, HUP, PIPE },
};

/// In the child: the signals that end a program do so again. A signal that was ignored when
/// the system started, as SIGINT and SIGHUP are for a program that a script starts with nohup
/// and &, would stay ignored across execve: Ctrl+C would do nothing.
fn restoreSignals() void {
    const default: std.posix.Sigaction = .{ .handler = .{ .handler = std.posix.SIG.DFL }, .mask = std.posix.sigemptyset(), .flags = 0 };
    for ([_]Signal{ .INT, .QUIT, .HUP, .PIPE }) |signal| std.posix.sigaction(signal, &default, null);
}

/// The program to start. Everything is prepared before fork(), since the child may not
/// allocate.
pub const Command = struct {
    path: [*:0]const u8,
    argv: [*:null]const ?[*:0]const u8,
    envp: [*:null]const ?[*:0]const u8,
    /// The folder to start in, or null to stay in this one.
    folder: ?[*:0]const u8 = null,
    /// The command as the title shows it, or null for the user's shell.
    line: ?[]const u8 = null,
    /// Why Terminal runs something else than was chosen, shown once above it.
    notice: ?[]const u8 = null,
    /// It is fish with the Qubix profile.
    fish: bool = false,

    /// The argument vector for /bin/sh: one argument is a command line for the shell to run,
    /// and several are a program and its arguments, passed on unchanged.
    fn commandArgv(arena: std.mem.Allocator, arguments: []const [:0]const u8) ![*:null]const ?[*:0]const u8 {
        const extra: usize = if (arguments.len == 1) 0 else 1;
        const argv = try arena.allocSentinel(?[*:0]const u8, 2 + extra + arguments.len, null);
        argv[0] = "/bin/sh";
        argv[1] = "-c";
        if (extra == 1) argv[2] = exec_arguments;
        for (arguments, argv[2 + extra ..]) |argument, *slot| slot.* = argument.ptr;
        return argv.ptr;
    }

    /// The user's shell, as SHELL names it, else /bin/sh.
    pub fn shellPath(environment: *const std.process.Environ.Map) []const u8 {
        return nonEmpty(environment.get("SHELL")) orelse "/bin/sh";
    }

    /// The home folder, as a C string for chdir in the child.
    pub fn startFolder(arena: std.mem.Allocator, environment: *const std.process.Environ.Map) !?[*:0]const u8 {
        const home = kit.paths.home(environment) orelse return null;
        return try arena.dupeSentinel(u8, home, 0);
    }

    /// The user's shell, interactive and not a login shell, in their home folder, with
    /// Terminal's prompt. `bash_rc` is Terminal's rc file for bash, which runs the user's
    /// ~/.bashrc and then sets the prompt, so that a long PS1 there doesn't win. Without it,
    /// the prompt goes into the environment, where the shell's own start files may change it.
    /// `starship` is Terminal's starship preset, which the rc file uses when starship is there.
    pub fn shell(arena: std.mem.Allocator, environment: *const std.process.Environ.Map, bash_rc: ?[]const u8, starship: ?[]const u8) !Command {
        const path = try arena.dupeSentinel(u8, shellPath(environment), 0);
        const kind = shellKind(shellPath(environment));
        const rc = if (kind == .bash) bash_rc else null;
        const argv = try arena.allocSentinel(?[*:0]const u8, if (rc == null) 2 else 4, null);
        argv[0] = path;
        if (rc) |rc_path| {
            argv[1] = "--rcfile";
            argv[2] = try arena.dupeSentinel(u8, rc_path, 0);
        }
        argv[argv.len - 1] = "-i";
        var set: [1][2][]const u8 = .{.{ "PS1", environmentPrompt(kind) }};
        if (rc != null) set[0] = .{ starship_variable, starship orelse "" };
        const count: usize = if (rc == null or starship != null) 1 else 0;
        return .{
            .path = path,
            .argv = argv.ptr,
            .envp = try programEnvironment(arena, environment, set[0..count], &.{starship_variable}),
            .folder = try startFolder(arena, environment),
        };
    }

    /// With arguments, /bin/sh runs them in the home folder, as commandArgv describes, and
    /// their environment stays this app's. Without, the user's shell runs, as `shell` says.
    pub fn prepare(arena: std.mem.Allocator, environment: *const std.process.Environ.Map, arguments: []const [:0]const u8) !Command {
        if (arguments.len == 0) return shell(arena, environment, null, null);
        return .{
            .path = "/bin/sh",
            .argv = try commandArgv(arena, arguments),
            .envp = try programEnvironment(arena, environment, &.{}, &.{}),
            .folder = try startFolder(arena, environment),
            .line = try commandTitle(arena, arguments, kit.paths.home(environment)),
        };
    }
};

/// A shell that can't start says so on the terminal, and this one takes its place.
const fallback_shell = "/bin/sh";
const fallback_argv = [_:null]?[*:0]const u8{ fallback_shell, "-i" };

const linux_calls = struct {
    const linux = std.os.linux;

    fn succeeded(result: usize) bool {
        return linux.errno(result) == .SUCCESS;
    }

    fn openMaster(slave: *[64:0]u8) !i32 {
        const opened = linux.open("/dev/ptmx", .{ .ACCMODE = .RDWR, .NOCTTY = true, .CLOEXEC = true, .NONBLOCK = true }, 0);
        if (!succeeded(opened)) return error.NoPseudoterminal;
        const master: i32 = @intCast(opened);
        errdefer _ = linux.close(master);
        var lock: c_int = 0;
        if (!succeeded(linux.ioctl(master, linux.T.IOCSPTLCK, @intFromPtr(&lock)))) return error.NoPseudoterminal;
        var number: c_uint = 0;
        if (!succeeded(linux.ioctl(master, linux.T.IOCGPTN, @intFromPtr(&number)))) return error.NoPseudoterminal;
        _ = std.fmt.bufPrintSentinel(slave, "/dev/pts/{d}", .{number}, 0) catch return error.NoPseudoterminal;
        return master;
    }

    fn setSize(terminal: i32, size: Size) void {
        const window: std.posix.winsize = .{ .row = size.rows, .col = size.columns, .xpixel = 0, .ypixel = 0 };
        _ = linux.ioctl(terminal, linux.T.IOCSWINSZ, @intFromPtr(&window));
    }

    fn fork() !i32 {
        const result = linux.fork();
        if (!succeeded(result)) return error.ProcessNotStarted;
        return @intCast(result);
    }

    /// In the child: makes the PTY its controlling terminal and becomes the shell.
    fn becomeShell(slave: [*:0]const u8, command: Command, size: Size) noreturn {
        _ = linux.setsid();
        const opened = linux.open(slave, .{ .ACCMODE = .RDWR }, 0);
        if (!succeeded(opened)) linux.exit_group(126);
        const terminal: i32 = @intCast(opened);
        _ = linux.ioctl(terminal, linux.T.IOCSCTTY, 0);
        setSize(terminal, size);
        for (0..3) |target| _ = linux.dup2(terminal, @intCast(target));
        if (terminal > 2) _ = linux.close(terminal);
        if (command.folder) |folder| _ = linux.chdir(folder);
        // Blocked signals stay blocked across execve, and the shell expects none.
        const none = linux.sigemptyset();
        _ = linux.sigprocmask(linux.SIG.SETMASK, &none, null);
        restoreSignals();
        _ = linux.execve(command.path, command.argv, command.envp);
        _ = linux.execve(fallback_shell, &fallback_argv, command.envp);
        linux.exit_group(127);
    }

    fn read(master: i32, buffer: []u8) Read {
        const result = linux.read(master, buffer.ptr, buffer.len);
        return switch (linux.errno(result)) {
            .SUCCESS => if (result == 0) .closed else .{ .data = result },
            .AGAIN, .INTR => .empty,
            // EIO: the shell and everything it started have closed the terminal.
            else => .closed,
        };
    }

    fn write(master: i32, bytes: []const u8) usize {
        const result = linux.write(master, bytes.ptr, bytes.len);
        return if (succeeded(result)) result else 0;
    }

    fn wait(master: i32, timeout_ms: i32, to_write: bool) bool {
        const events: i16 = if (to_write) linux.POLL.IN | linux.POLL.OUT else linux.POLL.IN;
        var waiting = [_]linux.pollfd{.{ .fd = master, .events = events, .revents = 0 }};
        const result = linux.poll(&waiting, 1, timeout_ms);
        return succeeded(result) and result > 0;
    }

    /// How the program ended, or null while it runs.
    fn exitOf(pid: i32) ?Exit {
        var status: i32 = 0;
        const result = linux.wait4(pid, &status, linux.W.NOHANG, null);
        return switch (linux.errno(result)) {
            .SUCCESS => if (result == 0) null else decodeStatus(@bitCast(status)),
            .INTR => null,
            else => .unknown,
        };
    }

    fn hangUp(pid: i32) void {
        _ = linux.kill(pid, .HUP);
    }

    fn close(master: i32) void {
        _ = linux.close(master);
    }
};

const macos_calls = struct {
    const c = std.c;
    // Not declared by the standard library.
    extern "c" fn posix_openpt(flags: c_int) c_int;
    extern "c" fn grantpt(fd: c_int) c_int;
    extern "c" fn unlockpt(fd: c_int) c_int;
    extern "c" fn ptsname(fd: c_int) ?[*:0]const u8;
    // From sys/ttycom.h; the standard library has only TIOCGWINSZ for macOS.
    const TIOCSCTTY: u32 = 0x20007461;
    const TIOCSWINSZ: u32 = 0x80087467;

    fn openMaster(slave: *[64:0]u8) !i32 {
        const flags: c.O = .{ .ACCMODE = .RDWR, .NOCTTY = true };
        const master = posix_openpt(@bitCast(flags));
        if (master < 0) return error.NoPseudoterminal;
        errdefer _ = c.close(master);
        if (grantpt(master) != 0 or unlockpt(master) != 0) return error.NoPseudoterminal;
        const name = std.mem.span(ptsname(master) orelse return error.NoPseudoterminal);
        if (name.len >= slave.len) return error.NoPseudoterminal;
        @memcpy(slave[0..name.len], name);
        slave[name.len] = 0;
        const nonblocking: c.O = .{ .NONBLOCK = true };
        _ = c.fcntl(master, c.F.SETFL, c.fcntl(master, c.F.GETFL) | @as(c_int, @bitCast(nonblocking)));
        _ = c.fcntl(master, c.F.SETFD, @as(c_int, c.FD_CLOEXEC));
        return master;
    }

    fn setSize(terminal: i32, size: Size) void {
        var window: std.posix.winsize = .{ .row = size.rows, .col = size.columns, .xpixel = 0, .ypixel = 0 };
        _ = c.ioctl(terminal, @bitCast(TIOCSWINSZ), &window);
    }

    fn fork() !i32 {
        const pid = c.fork();
        if (pid < 0) return error.ProcessNotStarted;
        return pid;
    }

    /// In the child: makes the PTY its controlling terminal and becomes the shell.
    fn becomeShell(slave: [*:0]const u8, command: Command, size: Size) noreturn {
        _ = c.setsid();
        const flags: c.O = .{ .ACCMODE = .RDWR };
        const terminal = c.open(slave, flags);
        if (terminal < 0) c._exit(126);
        _ = c.ioctl(terminal, @bitCast(TIOCSCTTY), @as(c_int, 0));
        // macOS forgets a size set before the first open of the terminal.
        setSize(terminal, size);
        for (0..3) |target| _ = c.dup2(terminal, @intCast(target));
        if (terminal > 2) _ = c.close(terminal);
        if (command.folder) |folder| _ = c.chdir(folder);
        // Blocked signals stay blocked across execve, and the shell expects none.
        var none: c.sigset_t = undefined;
        _ = c.sigemptyset(&none);
        _ = c.sigprocmask(c.SIG.SETMASK, &none, null);
        restoreSignals();
        _ = c.execve(command.path, command.argv, command.envp);
        _ = c.execve(fallback_shell, &fallback_argv, command.envp);
        c._exit(127);
    }

    fn read(master: i32, buffer: []u8) Read {
        const result = c.read(master, buffer.ptr, buffer.len);
        if (result > 0) return .{ .data = @intCast(result) };
        if (result == 0) return .closed;
        return switch (c.errno(result)) {
            .AGAIN, .INTR => .empty,
            else => .closed,
        };
    }

    fn write(master: i32, bytes: []const u8) usize {
        const result = c.write(master, bytes.ptr, bytes.len);
        return if (result > 0) @intCast(result) else 0;
    }

    fn wait(master: i32, timeout_ms: i32, to_write: bool) bool {
        const events: i16 = if (to_write) c.POLL.IN | c.POLL.OUT else c.POLL.IN;
        var waiting = [_]c.pollfd{.{ .fd = master, .events = events, .revents = 0 }};
        return c.poll(&waiting, 1, timeout_ms) > 0;
    }

    /// How the program ended, or null while it runs.
    fn exitOf(pid: i32) ?Exit {
        var status: c_int = 0;
        const result = c.waitpid(pid, &status, c.W.NOHANG);
        if (result == 0) return null;
        if (result == pid) return decodeStatus(@bitCast(status));
        return if (c.errno(result) == .INTR) null else .unknown;
    }

    fn hangUp(pid: i32) void {
        _ = c.kill(pid, .HUP);
    }

    fn close(master: i32) void {
        _ = c.close(master);
    }
};

/// On other systems nothing starts, and the app says why.
const unsupported_calls = struct {
    fn openMaster(_: *[64:0]u8) !i32 {
        return error.Unsupported;
    }
    fn setSize(_: i32, _: Size) void {}
    fn fork() !i32 {
        return error.Unsupported;
    }
    fn becomeShell(_: [*:0]const u8, _: Command, _: Size) noreturn {
        unreachable;
    }
    fn read(_: i32, _: []u8) Read {
        return .closed;
    }
    fn write(_: i32, bytes: []const u8) usize {
        return bytes.len;
    }
    fn wait(_: i32, _: i32, _: bool) bool {
        return false;
    }
    fn exitOf(_: i32) ?Exit {
        return .unknown;
    }
    fn hangUp(_: i32) void {}
    fn close(_: i32) void {}
};

const calls = switch (builtin.os.tag) {
    .linux => linux_calls,
    .macos => macos_calls,
    else => unsupported_calls,
};

pub const Pty = struct {
    master: i32,
    pid: i32,
    /// How the program ended, once a call to hasExited has seen it.
    exit: ?Exit = null,

    /// Starts the command on a new PTY of the given size.
    pub fn start(command: Command, size: Size) !Pty {
        var slave: [64:0]u8 = @splat(0);
        const master = try calls.openMaster(&slave);
        errdefer calls.close(master);
        // Before the shell starts, so that it knows its size at once.
        calls.setSize(master, size);
        const pid = try calls.fork();
        if (pid == 0) calls.becomeShell(&slave, command, size);
        return .{ .master = master, .pid = pid };
    }

    /// Reads what the shell wrote, without waiting.
    pub fn read(self: *const Pty, buffer: []u8) Read {
        return calls.read(self.master, buffer);
    }

    /// Waits a short time for more output, or, to write, for room for more input. Returns whether
    /// there is some, or the end.
    pub fn wait(self: *const Pty, timeout_ms: i32, to_write: bool) bool {
        return calls.wait(self.master, timeout_ms, to_write);
    }

    /// Writes to the shell without waiting, and returns how many bytes went. When the shell reads
    /// none, the kernel's buffer of a few KiB fills, and the rest is the caller's to keep: see
    /// Outbox.
    pub fn write(self: *const Pty, bytes: []const u8) usize {
        var written: usize = 0;
        while (written < bytes.len) {
            const count = calls.write(self.master, bytes[written..]);
            if (count == 0) break;
            written += count;
        }
        return written;
    }

    /// Tells the program its new size. The kernel sends it SIGWINCH.
    pub fn resize(self: *const Pty, size: Size) void {
        calls.setSize(self.master, size);
    }

    /// Whether the shell has ended. The first call that says so collects its exit status
    /// into `exit`.
    pub fn hasExited(self: *Pty) bool {
        if (self.exit == null) self.exit = calls.exitOf(self.pid);
        return self.exit != null;
    }

    /// Sends SIGHUP, as when a terminal is closed, to a program that still runs. Once it has
    /// been collected, its process ID may belong to another program.
    pub fn hangUp(self: *const Pty) void {
        if (self.exit == null) calls.hangUp(self.pid);
    }

    /// Ends the session: the shell gets SIGHUP, as when a terminal is closed.
    pub fn close(self: *Pty) void {
        self.hangUp();
        calls.close(self.master);
        _ = self.hasExited();
    }
};

/// What the program hasn't taken yet, in order: the rest of a long paste, and the keys after it.
pub const Outbox = struct {
    /// Room for a paste of all of the clipboard, and many keys after it.
    const capacity = kit.clipboard.max_bytes + 4096;

    bytes: [capacity]u8 = undefined,
    start: usize = 0,
    end: usize = 0,

    pub fn isEmpty(self: *const Outbox) bool {
        return self.start == self.end;
    }

    /// Whether so many bytes more fit.
    pub fn hasRoom(self: *const Outbox, count: usize) bool {
        return count <= capacity - (self.end - self.start);
    }

    /// Adds bytes at the end. Those that don't fit are dropped whole, never in part.
    pub fn add(self: *Outbox, bytes: []const u8) void {
        if (!self.hasRoom(bytes.len)) return;
        if (bytes.len > capacity - self.end) {
            std.mem.copyForwards(u8, &self.bytes, self.bytes[self.start..self.end]);
            self.end -= self.start;
            self.start = 0;
        }
        @memcpy(self.bytes[self.end..][0..bytes.len], bytes);
        self.end += bytes.len;
    }

    /// Writes as much as the program takes now. Returns whether it took any.
    pub fn flush(self: *Outbox, pty: *const Pty) bool {
        const written = pty.write(self.bytes[self.start..self.end]);
        self.start += written;
        if (self.isEmpty()) {
            self.start = 0;
            self.end = 0;
        }
        return written > 0;
    }
};

/// Whether an environment block holds the variable, as "NAME=value".
fn hasVariable(envp: [*:null]const ?[*:0]const u8, pair: []const u8) bool {
    var index: usize = 0;
    while (envp[index]) |entry| : (index += 1) {
        if (std.mem.eql(u8, std.mem.span(entry), pair)) return true;
    }
    return false;
}

// Too large for the stack.
var test_grid: @import("grid.zig").Grid = .{};

test "a shell on a PTY runs commands and knows the size of its terminal" {
    if (!supported) return error.SkipZigTest;
    const argv = [_:null]?[*:0]const u8{"/bin/sh"};
    const envp = [_:null]?[*:0]const u8{ "TERM=xterm", "PATH=/usr/bin:/bin", "PS1=$ ", "ENV=" };
    var pty: Pty = try .start(.{ .path = "/bin/sh", .argv = &argv, .envp = &envp }, .{ .columns = 40, .rows = 8 });
    defer pty.close();
    test_grid.init(40, 8);

    // Keys typed before the shell has opened its terminal can be lost, and shells echo
    // typed-ahead lines differently, so the test waits for each prompt, as a person would.
    const commands = [_][]const u8{ "stty size\n", "printf 'one\\ntwo\\n' | wc -l\n", "exit\n" };
    var typed: usize = 0;
    var buffer: [4096]u8 = undefined;
    var waited_ms: u32 = 0;
    while (waited_ms < 10_000) {
        switch (pty.read(&buffer)) {
            .data => |length| {
                test_grid.feed(buffer[0..length]);
                if (typed < commands.len and std.mem.endsWith(u8, buffer[0..length], "$ ")) {
                    _ = pty.write(commands[typed]);
                    typed += 1;
                }
            },
            .empty => {
                if (pty.hasExited()) break;
                try std.Io.sleep(std.testing.io, .fromMilliseconds(10), .awake);
                waited_ms += 10;
            },
            .closed => break,
        }
    }

    var found_size = false;
    var found_count = false;
    var text: [256]u8 = undefined;
    // The answers may have scrolled into the scrollback.
    const kept = test_grid.history_count + test_grid.rows;
    for (0..kept) |position| {
        const line = std.mem.trim(u8, test_grid.lineText(test_grid.anyLine(position), &text), " ");
        if (std.mem.eql(u8, line, "8 40")) found_size = true;
        if (std.mem.eql(u8, line, "2")) found_count = true;
    }
    if (!found_size or !found_count) {
        for (0..kept) |position| std.log.info("{s}", .{test_grid.lineText(test_grid.anyLine(position), &text)});
    }
    try std.testing.expect(found_size);
    try std.testing.expect(found_count);
}

test "Ctrl+C ends a program although this one ignores it, as when a script started it" {
    if (!supported) return error.SkipZigTest;
    var arena_state: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    var environment: std.process.Environ.Map = .init(arena);
    try environment.put("PATH", "/usr/bin:/bin");
    const ignore: std.posix.Sigaction = .{ .handler = .{ .handler = std.posix.SIG.IGN }, .mask = std.posix.sigemptyset(), .flags = 0 };
    var before: std.posix.Sigaction = undefined;
    std.posix.sigaction(.INT, &ignore, &before);
    defer std.posix.sigaction(.INT, &before, null);
    const command: Command = .{
        .path = "/bin/sleep",
        .argv = try arena.dupeSentinel(?[*:0]const u8, &.{ "sleep", "30" }, null),
        .envp = try arena.dupeSentinel(?[*:0]const u8, &.{"PATH=/usr/bin:/bin"}, null),
    };
    var pty: Pty = try .start(command, .{ .columns = 40, .rows = 8 });
    defer pty.close();
    // More than once: the first may come before the program has its terminal.
    var waited_ms: u32 = 0;
    while (!pty.hasExited() and waited_ms < 5_000) : (waited_ms += 50) {
        _ = pty.write("\x03");
        // The terminal echoes ^C, and macOS lets a program end only once its output is read.
        var echoed: [256]u8 = undefined;
        _ = pty.read(&echoed);
        try std.Io.sleep(std.testing.io, .fromMilliseconds(50), .awake);
    }
    try std.testing.expect(waited_ms < 5_000);
}

test "a title shows the program's name without its folder, and home as ~" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const allocator = arena.allocator();
    const home = "/home/qubix";
    try std.testing.expectEqualStrings("printf %s ~/notes.md", try commandTitle(allocator, &.{ "/usr/bin/printf", "%s", "/home/qubix/notes.md" }, home));
    try std.testing.expectEqualStrings("qubix-rust 'prompt'", try commandTitle(allocator, &.{"'/home/qubix/apps/qubix-rust' 'prompt'"}, home));
    try std.testing.expectEqualStrings("python3 python/convert.py", try commandTitle(allocator, &.{"python3 python/convert.py"}, home));
    try std.testing.expectEqualStrings("ssh -F ~/.config/qubix/ssh Archive", try commandTitle(allocator, &.{"ssh -F /home/qubix/.config/qubix/ssh Archive"}, home));
    // Only whole folder names: /home/qubix2 is another folder.
    try std.testing.expectEqualStrings("ls /home/qubix2 ~", try commandTitle(allocator, &.{ "ls", "/home/qubix2", "/home/qubix" }, home));
    try std.testing.expectEqualStrings("env", try commandTitle(allocator, &.{"/usr/bin/env"}, null));
}

test "each kind of shell gets Terminal's prompt: bash through its rc file, others in PS1" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    try std.testing.expectEqual(ShellKind.bash, shellKind("/bin/bash"));
    try std.testing.expectEqual(ShellKind.zsh, shellKind("/usr/bin/zsh"));
    try std.testing.expectEqual(ShellKind.other, shellKind("/bin/dash"));
    var environment = std.process.Environ.Map.init(arena.allocator());
    try environment.put("SHELL", "/bin/bash");
    // A starship setting from outside doesn't reach the rc file as Terminal's preset.
    try environment.put(starship_variable, "/elsewhere.toml");
    const bash = try Command.shell(arena.allocator(), &environment, "/state/bashrc", "/state/starship.toml");
    try std.testing.expectEqualStrings("--rcfile", std.mem.span(bash.argv[1].?));
    try std.testing.expectEqualStrings("/state/bashrc", std.mem.span(bash.argv[2].?));
    try std.testing.expectEqualStrings("-i", std.mem.span(bash.argv[3].?));
    try std.testing.expectEqual(null, bash.argv[4]);
    try std.testing.expect(hasVariable(bash.envp, starship_variable ++ "=/state/starship.toml"));
    try std.testing.expect(!hasVariable(bash.envp, starship_variable ++ "=/elsewhere.toml"));
    const plain_bash = try Command.shell(arena.allocator(), &environment, "/state/bashrc", null);
    try std.testing.expect(!hasVariable(plain_bash.envp, starship_variable ++ "=/elsewhere.toml"));
    try environment.put("SHELL", "/bin/zsh");
    const zsh = try Command.shell(arena.allocator(), &environment, "/state/bashrc", "/state/starship.toml");
    try std.testing.expectEqualStrings("-i", std.mem.span(zsh.argv[1].?));
    try std.testing.expectEqual(null, zsh.argv[2]);
    try std.testing.expect(hasVariable(zsh.envp, "PS1=" ++ zsh_prompt));
    try std.testing.expect(!hasVariable(zsh.envp, starship_variable ++ "=/state/starship.toml"));
    // Two lines: the blocks, then the mark; the first line keeps its end when it is cut.
    try std.testing.expect(std.mem.startsWith(u8, zsh_prompt, "%-1<...<%K{blue} %n@%m %{\x1b[100m%} %~ "));
    try std.testing.expect(std.mem.endsWith(u8, zsh_prompt, "%k\n%F{yellow}%(!.#.$)%f "));
}
