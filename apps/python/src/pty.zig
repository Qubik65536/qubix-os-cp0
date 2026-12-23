//! The pseudoterminal (PTY) between the interactive prompt and its interpreter, such as
//! python3. The interpreter reads entries from it and writes its answers to it, as it would
//! with a physical terminal, so it behaves as it does for a person. Linux and macOS only.
//!
//! Copied from Terminal's pty.zig (apps/terminal/src/pty.zig) and changed for interpreters:
//! the program is looked up in PATH, the terminal doesn't echo what is typed, Ctrl+C goes to
//! the interpreter's process group, and ending a session collects the program at once.
//!
//! On Linux the app has no C library, so it talks to the kernel directly: /dev/ptmx, then
//! fork, setsid, TIOCSCTTY, dup2 and execve. macOS has no stable system call interface, so
//! there the same steps go through its C library.

const builtin = @import("builtin");
const std = @import("std");
const kit = @import("kit");

pub const supported = builtin.os.tag == .linux or builtin.os.tag == .macos;

pub const Size = struct { columns: u16, rows: u16 };

/// What a read found: bytes, nothing yet, or the end, when the program has closed its side.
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

/// The script that /bin/sh runs: its arguments are a program, which the shell looks up in
/// PATH, and that program's arguments, which it passes on without parsing them again.
const exec_arguments = "exec \"$0\" \"$@\"";

/// The signals of the system.
const Signal = switch (builtin.os.tag) {
    .linux => std.os.linux.SIG,
    .macos => std.c.SIG,
    else => enum { INT, KILL },
};

/// Variables that the interpreter must not see: a kit app started from it would draw into
/// this app's frames, and the size comes from the PTY.
const hidden_variables = [_][]const u8{ "QUBIX_FRAMEBUFFER", "QUBIX_CLOCK", "COLUMNS", "LINES" };

/// The program to start. Everything is prepared before fork(), since the child may not
/// allocate.
pub const Command = struct {
    path: [*:0]const u8,
    argv: [*:null]const ?[*:0]const u8,
    envp: [*:null]const ?[*:0]const u8,
    /// The folder to start in, or null to stay in this one.
    folder: ?[*:0]const u8 = null,

    /// The program, looked up in PATH by /bin/sh, with its arguments and `extra` variables
    /// added to the environment.
    pub fn prepare(
        arena: std.mem.Allocator,
        environment: *const std.process.Environ.Map,
        arguments: []const []const u8,
        extra: []const [2][]const u8,
        folder: ?[]const u8,
    ) !Command {
        var map = try environment.clone(arena);
        for (hidden_variables) |name| _ = map.swapRemove(name);
        // Without the frame such an app would think that it is on the device.
        if (!kit.hardware.mayUse(environment)) try map.put("QUBIX_HARDWARE", "none");
        for (extra) |pair| try map.put(pair[0], pair[1]);
        const block = try map.createPosixBlock(arena, .{});
        const argv = try arena.allocSentinel(?[*:0]const u8, 3 + arguments.len, null);
        argv[0] = "/bin/sh";
        argv[1] = "-c";
        argv[2] = exec_arguments;
        for (arguments, argv[3..]) |argument, *slot| slot.* = (try arena.dupeSentinel(u8, argument, 0)).ptr;
        return .{
            .path = "/bin/sh",
            .argv = argv.ptr,
            .envp = block.slice.ptr,
            .folder = if (folder) |path| (try arena.dupeSentinel(u8, path, 0)).ptr else null,
        };
    }
};

/// In the child: the signals that end a program do so again. A signal that was ignored when
/// the system started, as SIGINT and SIGHUP are for a program that a script starts with nohup
/// and &, would stay ignored across execve: Ctrl+C would do nothing.
fn restoreSignals() void {
    const default: std.posix.Sigaction = .{ .handler = .{ .handler = std.posix.SIG.DFL }, .mask = std.posix.sigemptyset(), .flags = 0 };
    for ([_]Signal{ .INT, .QUIT, .HUP, .PIPE }) |signal| std.posix.sigaction(signal, &default, null);
}

/// In the child, on its terminal: no echo, since the screen shows the entry itself. A
/// program may turn echo back on, and then the screen removes it.
fn turnOffEcho() void {
    var settings = std.posix.tcgetattr(0) catch return;
    settings.lflag.ECHO = false;
    std.posix.tcsetattr(0, .NOW, settings) catch {};
}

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

    /// In the child: makes the PTY its controlling terminal and becomes the program.
    fn becomeProgram(slave: [*:0]const u8, command: Command, size: Size) noreturn {
        _ = linux.setsid();
        const opened = linux.open(slave, .{ .ACCMODE = .RDWR }, 0);
        if (!succeeded(opened)) linux.exit_group(126);
        const terminal: i32 = @intCast(opened);
        _ = linux.ioctl(terminal, linux.T.IOCSCTTY, 0);
        setSize(terminal, size);
        for (0..3) |target| _ = linux.dup2(terminal, @intCast(target));
        if (terminal > 2) _ = linux.close(terminal);
        turnOffEcho();
        if (command.folder) |folder| _ = linux.chdir(folder);
        // Blocked signals stay blocked across execve, and the program expects none.
        const none = linux.sigemptyset();
        _ = linux.sigprocmask(linux.SIG.SETMASK, &none, null);
        restoreSignals();
        _ = linux.execve(command.path, command.argv, command.envp);
        linux.exit_group(127);
    }

    fn read(master: i32, buffer: []u8) Read {
        const result = linux.read(master, buffer.ptr, buffer.len);
        return switch (linux.errno(result)) {
            .SUCCESS => if (result == 0) .closed else .{ .data = result },
            .AGAIN, .INTR => .empty,
            // EIO: the program and everything it started have closed the terminal.
            else => .closed,
        };
    }

    fn write(master: i32, bytes: []const u8) usize {
        const result = linux.write(master, bytes.ptr, bytes.len);
        return if (succeeded(result)) result else 0;
    }

    /// How the program ended, or null while it runs. With `wait`, until it ends.
    fn exitOf(pid: i32, wait: bool) ?Exit {
        var status: i32 = 0;
        const result = linux.wait4(pid, &status, if (wait) 0 else linux.W.NOHANG, null);
        return switch (linux.errno(result)) {
            .SUCCESS => if (result == 0) null else decodeStatus(@bitCast(status)),
            .INTR => null,
            else => .unknown,
        };
    }

    /// Sends a signal to the program and everything it started in its process group.
    fn signalGroup(pid: i32, signal: std.os.linux.SIG) void {
        _ = linux.kill(-pid, signal);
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

    /// In the child: makes the PTY its controlling terminal and becomes the program.
    fn becomeProgram(slave: [*:0]const u8, command: Command, size: Size) noreturn {
        _ = c.setsid();
        const flags: c.O = .{ .ACCMODE = .RDWR };
        const terminal = c.open(slave, flags);
        if (terminal < 0) c._exit(126);
        _ = c.ioctl(terminal, @bitCast(TIOCSCTTY), @as(c_int, 0));
        // macOS forgets a size set before the first open of the terminal.
        setSize(terminal, size);
        for (0..3) |target| _ = c.dup2(terminal, @intCast(target));
        if (terminal > 2) _ = c.close(terminal);
        turnOffEcho();
        if (command.folder) |folder| _ = c.chdir(folder);
        // Blocked signals stay blocked across execve, and the program expects none.
        var none: c.sigset_t = undefined;
        _ = c.sigemptyset(&none);
        _ = c.sigprocmask(c.SIG.SETMASK, &none, null);
        restoreSignals();
        _ = c.execve(command.path, command.argv, command.envp);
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

    /// How the program ended, or null while it runs. With `wait`, until it ends.
    fn exitOf(pid: i32, wait: bool) ?Exit {
        var status: c_int = 0;
        const result = c.waitpid(pid, &status, if (wait) 0 else c.W.NOHANG);
        if (result == 0) return null;
        if (result == pid) return decodeStatus(@bitCast(status));
        return if (c.errno(result) == .INTR) null else .unknown;
    }

    /// Sends a signal to the program and everything it started in its process group.
    fn signalGroup(pid: i32, signal: std.c.SIG) void {
        _ = c.kill(-pid, signal);
    }

    fn close(master: i32) void {
        _ = c.close(master);
    }
};

/// On other systems nothing starts, and the screen says why.
const unsupported_calls = struct {
    fn openMaster(_: *[64:0]u8) !i32 {
        return error.Unsupported;
    }
    fn setSize(_: i32, _: Size) void {}
    fn fork() !i32 {
        return error.Unsupported;
    }
    fn becomeProgram(_: [*:0]const u8, _: Command, _: Size) noreturn {
        unreachable;
    }
    fn read(_: i32, _: []u8) Read {
        return .closed;
    }
    fn write(_: i32, bytes: []const u8) usize {
        return bytes.len;
    }
    fn exitOf(_: i32, _: bool) ?Exit {
        return .unknown;
    }
    fn signalGroup(_: i32, _: Signal) void {}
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
        // Before the program starts, so that it knows its size at once.
        calls.setSize(master, size);
        const pid = try calls.fork();
        if (pid == 0) calls.becomeProgram(&slave, command, size);
        return .{ .master = master, .pid = pid };
    }

    /// Reads what the program wrote, without waiting.
    pub fn read(self: *const Pty, buffer: []u8) Read {
        return calls.read(self.master, buffer);
    }

    /// Writes to the program. When it reads nothing for a long time, the kernel's buffer
    /// fills, and the rest is dropped instead of freezing the app.
    pub fn write(self: *const Pty, bytes: []const u8) void {
        var written: usize = 0;
        var attempts: usize = 0;
        while (written < bytes.len and attempts < 100) : (attempts += 1) {
            written += calls.write(self.master, bytes[written..]);
        }
    }

    /// Whether the terminal shows what is typed: the program has turned echo back on.
    pub fn echoes(self: *const Pty) bool {
        if (!supported) return false;
        const settings = std.posix.tcgetattr(self.master) catch return false;
        return settings.lflag.ECHO;
    }

    /// Whether the program has ended. The first call that says so collects its exit status
    /// into `exit`.
    pub fn hasExited(self: *Pty) bool {
        if (self.exit == null) self.exit = calls.exitOf(self.pid, false);
        return self.exit != null;
    }

    /// Sends SIGINT, as Ctrl+C in a terminal does, to the program and the processes it
    /// started. Once the program has been collected, its process ID may belong to another
    /// program, so nothing is sent then.
    pub fn interrupt(self: *const Pty) void {
        if (self.exit == null) calls.signalGroup(self.pid, .INT);
    }

    /// Sends SIGKILL to the program and the processes it started, for one that goes on after
    /// SIGINT. What it wrote before can still be read.
    pub fn kill(self: *const Pty) void {
        if (self.exit == null) calls.signalGroup(self.pid, .KILL);
    }

    /// Ends the session at once: SIGKILL to the program's process group, which nothing can
    /// catch, then the program is collected so that no zombie stays behind. The terminal
    /// closes first: on macOS a program can't finish exiting while output it wrote to its
    /// terminal waits to be read.
    pub fn end(self: *Pty) void {
        if (self.exit == null) calls.signalGroup(self.pid, .KILL);
        calls.close(self.master);
        if (self.exit == null) self.exit = calls.exitOf(self.pid, true) orelse .unknown;
    }
};

test "a program on a PTY gets its arguments, finds its tools in PATH and doesn't echo" {
    if (!supported) return error.SkipZigTest;
    var arena_state: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    var environment: std.process.Environ.Map = .init(arena);
    try environment.put("PATH", "/usr/bin:/bin");
    try environment.put("QUBIX_FRAMEBUFFER", "frame");
    // sh reads a line, prints it with what the PTY's settings say, the hidden variable, and that it is in an emulator.
    const script = "echo start; read line; echo \"[$line] $QUBIX_FRAMEBUFFER $QUBIX_HARDWARE $EXTRA\"; stty -a | grep -o -- '-echo ' | head -1";
    const command: Command = try .prepare(arena, &environment, &.{ "sh", "-c", script }, &.{.{ "EXTRA", "extra" }}, null);
    var pty: Pty = try .start(command, .{ .columns = 39, .rows = 7 });
    defer pty.end();
    var output: [1024]u8 = undefined;
    var length: usize = 0;
    var waited_ms: u32 = 0;
    var typed = false;
    while (waited_ms < 10_000) {
        // What is typed before the program has opened its terminal can be lost.
        if (!typed and std.mem.indexOf(u8, output[0..length], "start") != null) {
            pty.write("typed\n");
            typed = true;
        }
        switch (pty.read(output[length..])) {
            .data => |count| length += count,
            .empty => {
                if (pty.hasExited() and waited_ms > 200) break;
                try std.Io.sleep(std.testing.io, .fromMilliseconds(10), .awake);
                waited_ms += 10;
            },
            .closed => break,
        }
    }
    const text = output[0..length];
    // Without echo, the typed line shows only where the program prints it.
    try std.testing.expectEqual(1, std.mem.count(u8, text, "typed"));
    try std.testing.expect(std.mem.indexOf(u8, text, "[typed]  none extra") != null);
    try std.testing.expect(std.mem.indexOf(u8, text, "-echo") != null);
}

test "Ctrl+C reaches the program, and ending collects it" {
    if (!supported) return error.SkipZigTest;
    var arena_state: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    var environment: std.process.Environ.Map = .init(arena);
    try environment.put("PATH", "/usr/bin:/bin");
    const command: Command = try .prepare(arena, &environment, &.{ "sh", "-c", "trap 'echo caught; exit 3' INT; echo ready; while :; do sleep 0.05; done" }, &.{}, null);
    var pty: Pty = try .start(command, .{ .columns = 39, .rows = 7 });
    var output: [1024]u8 = undefined;
    var length: usize = 0;
    var sent = false;
    var waited_ms: u32 = 0;
    while (waited_ms < 10_000 and !pty.hasExited()) {
        switch (pty.read(output[length..])) {
            .data => |count| length += count,
            else => {
                try std.Io.sleep(std.testing.io, .fromMilliseconds(10), .awake);
                waited_ms += 10;
            },
        }
        if (!sent and std.mem.indexOf(u8, output[0..length], "ready") != null) {
            pty.interrupt();
            sent = true;
        }
    }
    pty.end();
    try std.testing.expect(sent);
    try std.testing.expectEqual(Exit{ .code = 3 }, pty.exit.?);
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
    const command: Command = try .prepare(arena, &environment, &.{ "sleep", "30" }, &.{}, null);
    var pty: Pty = try .start(command, .{ .columns = 39, .rows = 7 });
    defer pty.end();
    // More than once: the first may come before the program has its signals back.
    var waited_ms: u32 = 0;
    while (!pty.hasExited() and waited_ms < 5_000) : (waited_ms += 50) {
        pty.interrupt();
        try std.Io.sleep(std.testing.io, .fromMilliseconds(50), .awake);
    }
    try std.testing.expectEqual(Exit{ .signal = 2 }, pty.exit.?);
}
