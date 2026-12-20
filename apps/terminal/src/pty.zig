//! The pseudoterminal (PTY) between Terminal and the shell. The shell reads keys from it and
//! writes its output to it, as it would with a physical terminal. Linux and macOS only.
//!
//! On Linux the app has no C library, so it talks to the kernel directly: /dev/ptmx, then
//! fork, setsid, TIOCSCTTY, dup2 and execve. macOS has no stable system call interface, so
//! there the same steps go through its C library.

const builtin = @import("builtin");
const std = @import("std");

pub const supported = builtin.os.tag == .linux or builtin.os.tag == .macos;

pub const Size = struct { columns: u16, rows: u16 };

/// What a read found: bytes, nothing yet, or the end, when the shell has closed its side.
pub const Read = union(enum) { data: usize, empty, closed };

/// The program to start. Everything is prepared before fork(), since the child may not
/// allocate.
pub const Command = struct {
    path: [*:0]const u8,
    argv: [*:null]const ?[*:0]const u8,
    envp: [*:null]const ?[*:0]const u8,
    /// The folder to start in, or null to stay in this one.
    folder: ?[*:0]const u8 = null,

    fn nonEmpty(value: ?[]const u8) ?[]const u8 {
        const text = value orelse return null;
        return if (text.len == 0) null else text;
    }

    /// The user's shell, interactive and not a login shell, in their home folder.
    pub fn prepare(arena: std.mem.Allocator, environment: *const std.process.Environ.Map) !Command {
        const shell = nonEmpty(environment.get("SHELL")) orelse "/bin/sh";
        const folder = nonEmpty(environment.get("QUBIX_HOME")) orelse nonEmpty(environment.get("HOME"));
        var map = try environment.clone(arena);
        try map.put("TERM", "xterm");
        // A kit app started from the shell would otherwise draw into this app's frames.
        // The size comes from the PTY, never from old variables.
        for ([_][]const u8{ "QUBIX_FRAMEBUFFER", "QUBIX_CLOCK", "COLUMNS", "LINES" }) |name| _ = map.swapRemove(name);
        const block = try map.createPosixBlock(arena, .{});
        const path = try arena.dupeSentinel(u8, shell, 0);
        const argv = try arena.allocSentinel(?[*:0]const u8, 2, null);
        argv[0] = path;
        argv[1] = "-i";
        return .{
            .path = path,
            .argv = argv.ptr,
            .envp = block.slice.ptr,
            .folder = if (folder) |home| try arena.dupeSentinel(u8, home, 0) else null,
        };
    }
};

/// A shell that can't start says so on the terminal, then the app quits with it.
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

    fn hasExited(pid: i32) bool {
        var status: i32 = 0;
        const result = linux.wait4(pid, &status, linux.W.NOHANG, null);
        return switch (linux.errno(result)) {
            .SUCCESS => result != 0,
            .INTR => false,
            else => true,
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

    fn hasExited(pid: i32) bool {
        var status: c_int = 0;
        const result = c.waitpid(pid, &status, c.W.NOHANG);
        if (result == 0) return false;
        return result == pid or c.errno(result) != .INTR;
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
    fn hasExited(_: i32) bool {
        return true;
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

    /// Writes keys to the shell. When the shell reads none for a long time, the kernel's
    /// buffer fills, and the rest is dropped instead of freezing the app.
    pub fn write(self: *const Pty, bytes: []const u8) void {
        var written: usize = 0;
        var attempts: usize = 0;
        while (written < bytes.len and attempts < 100) : (attempts += 1) {
            written += calls.write(self.master, bytes[written..]);
        }
    }

    /// Tells the program its new size. The kernel sends it SIGWINCH.
    pub fn resize(self: *const Pty, size: Size) void {
        calls.setSize(self.master, size);
    }

    /// Whether the shell has ended. The first call that says so also collects its exit status.
    pub fn hasExited(self: *const Pty) bool {
        return calls.hasExited(self.pid);
    }

    /// Ends the session: the shell gets SIGHUP, as when a terminal is closed.
    pub fn close(self: *const Pty) void {
        calls.hangUp(self.pid);
        calls.close(self.master);
        _ = calls.hasExited(self.pid);
    }
};

// Too large for the stack.
var test_grid: @import("grid.zig").Grid = .{};

test "a shell on a PTY runs commands and knows the size of its terminal" {
    if (!supported) return error.SkipZigTest;
    const argv = [_:null]?[*:0]const u8{"/bin/sh"};
    const envp = [_:null]?[*:0]const u8{ "TERM=xterm", "PATH=/usr/bin:/bin", "PS1=$ ", "ENV=" };
    const pty: Pty = try .start(.{ .path = "/bin/sh", .argv = &argv, .envp = &envp }, .{ .columns = 40, .rows = 8 });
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
                    pty.write(commands[typed]);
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
