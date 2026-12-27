//! The pseudoterminal (PTY) between the interactive prompt and its interpreter, such as
//! python3. The interpreter reads entries from it and writes its answers to it, as it would
//! with a physical terminal, so it behaves as it does for a person. Linux and macOS only.
//!
//! Copied from Terminal's pty.zig (apps/terminal/src/pty.zig) and changed for interpreters:
//! the program is looked up in PATH, the terminal doesn't echo what is typed, Ctrl+C goes to
//! the interpreter's process group, and ending a session ends all that the program started.
//!
//! The program has a terminal of its own, so it is outside the app's process group, which the system
//! pauses and ends. Two small processes make up for that. The supervisor starts the program and
//! follows the second one, the sentinel, which stays in the app's group and only waits. When the
//! sentinel is paused, goes on or ends, the supervisor does the same to all that the program started.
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

/// What wait() tells the supervisor about one of its children.
const Change = struct {
    pid: i32,
    what: union(enum) { stopped, continued, ended: u32 },

    fn decode(pid: i32, status: u32) Change {
        if (status & 0x7f != 0x7f) return .{ .pid = pid, .what = .{ .ended = status } };
        // macOS tells the two apart by the signal, here SIGCONT, and Linux by a value of its own.
        const has_continued = if (builtin.os.tag == .macos) (status >> 8) & 0xff == 0x13 else status == 0xffff;
        return .{ .pid = pid, .what = if (has_continued) .continued else .stopped };
    }
};

/// How long the supervisor may take to end everything, before it is ended itself. The system gives an app a second to quit.
const end_ms = 700;

/// Waits without the kit, which a process made with fork() can't use.
fn pauseFor(ms: i32) void {
    // Windows has no poll() in the library, and nothing gets here.
    if (!supported) return;
    _ = std.posix.poll(&.{}, ms) catch {};
}

/// The script that /bin/sh runs: its arguments are a program, which the shell looks up in
/// PATH, and that program's arguments, which it passes on without parsing them again.
const exec_arguments = "exec \"$0\" \"$@\"";

/// The signals of the system.
const Signal = switch (builtin.os.tag) {
    .linux => std.os.linux.SIG,
    .macos => std.c.SIG,
    else => enum { INT, STOP, CONT, KILL },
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

/// A line of /proc/<pid>/stat, for the supervisor on Linux.
const Process = struct {
    pid: i32,
    parent: i32,
    state: u8,
    is_started: bool = false,

    /// The name stands in brackets and may have brackets and spaces itself.
    fn parse(text: []const u8) ?Process {
        const open = std.mem.indexOfScalar(u8, text, '(') orelse return null;
        const shut = std.mem.lastIndexOfScalar(u8, text, ')') orelse return null;
        var words = std.mem.tokenizeAny(u8, text[shut + 1 ..], " \n");
        const state = words.next() orelse return null;
        return .{
            .pid = std.fmt.parseInt(i32, std.mem.trim(u8, text[0..open], " "), 10) catch return null,
            .parent = std.fmt.parseInt(i32, words.next() orelse return null, 10) catch return null,
            .state = state[0],
        };
    }

    /// Marks all that descends from the supervisor, but for the sentinel.
    fn mark(all: []Process, supervisor: i32, sentinel: i32) void {
        var has_more = true;
        while (has_more) {
            has_more = false;
            for (all) |*process| {
                if (process.is_started or process.pid == sentinel) continue;
                const is_child = process.parent == supervisor or for (all) |other| {
                    if (other.is_started and other.pid == process.parent) break true;
                } else false;
                if (!is_child) continue;
                process.is_started = true;
                has_more = true;
            }
        }
    }

    /// Whether it needs the signal no more. One that has ended is gone, though it is listed until it is collected.
    fn follows(self: Process, signal: Signal) bool {
        const is_stopped = self.state == 'T' or self.state == 't';
        return switch (self.state) {
            'Z', 'X' => true,
            else => switch (signal) {
                .STOP => is_stopped,
                .CONT => !is_stopped,
                else => false,
            },
        };
    }
};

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

    /// The pipe between the app and the sentinel: its end to read, and its end to write.
    fn openPipe() ![2]i32 {
        var ends: [2]i32 = undefined;
        if (!succeeded(linux.pipe2(&ends, .{ .CLOEXEC = true }))) return error.NoPipe;
        return ends;
    }

    /// Closes what a process made with fork() got from the app, such as its keyboard.
    fn closeAllBut(kept: i32) void {
        const plain: linux.CLOSE_RANGE = @bitCast(@as(u32, 0));
        if (kept > 0) _ = linux.close_range(0, kept - 1, plain);
        _ = linux.close_range(kept + 1, -1, plain);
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

    fn leave(code: u8) noreturn {
        linux.exit_group(code);
    }

    /// Ends as the program did, so that the app reads the same status.
    fn leaveAs(status: u32) noreturn {
        switch (decodeStatus(status)) {
            .code => |code| leave(code),
            .signal => |number| {
                // One memory dump, the program's own, is enough.
                _ = linux.prctl(@backingInt(linux.PR.SET_DUMPABLE), 0, 0, 0, 0);
                const signal: linux.SIG = @fromBackingInt(number);
                const default: std.posix.Sigaction = .{ .handler = .{ .handler = std.posix.SIG.DFL }, .mask = std.posix.sigemptyset(), .flags = 0 };
                if (signal != .KILL) std.posix.sigaction(signal, &default, null);
                _ = linux.kill(linux.getpid(), signal);
                var others = linux.sigfillset();
                linux.sigdelset(&others, signal);
                _ = linux.sigprocmask(linux.SIG.SETMASK, &others, null);
                leave(@truncate(128 + @as(u32, number)));
            },
            .unknown => leave(126),
        }
    }

    /// A process without signals, but for SIGKILL and SIGSTOP. What a program sends to its whole process group reaches the supervisor too.
    fn blockSignals() void {
        const all = linux.sigfillset();
        _ = linux.sigprocmask(linux.SIG.SETMASK, &all, null);
    }

    /// In the supervisor: a session of its own with the PTY as its terminal.
    fn takeTerminal(slave: [*:0]const u8, size: Size) ?i32 {
        // What the program started and left behind becomes a child of the supervisor, so that it is found.
        _ = linux.prctl(@backingInt(linux.PR.SET_CHILD_SUBREAPER), 1, 0, 0, 0);
        _ = linux.setsid();
        const opened = linux.open(slave, .{ .ACCMODE = .RDWR }, 0);
        if (!succeeded(opened)) return null;
        const terminal: i32 = @intCast(opened);
        _ = linux.ioctl(terminal, linux.T.IOCSCTTY, 0);
        setSize(terminal, size);
        return terminal;
    }

    /// Waits until a child ends, is paused or goes on.
    fn nextChange() ?Change {
        var status: i32 = 0;
        const result = linux.wait4(-1, &status, linux.W.UNTRACED | linux.W.CONTINUED, null);
        return switch (linux.errno(result)) {
            .SUCCESS => .decode(@intCast(result), @bitCast(status)),
            .INTR => null,
            // There is always the sentinel to wait for.
            else => leave(126),
        };
    }

    /// Waits for the end of a child that is ending.
    fn statusOf(pid: i32) u32 {
        var status: i32 = 0;
        while (true) switch (linux.errno(linux.wait4(pid, &status, 0, null))) {
            .SUCCESS => return @bitCast(status),
            .INTR => {},
            else => leave(126),
        };
    }

    // Too large for the stack.
    var processes: [4096]Process = undefined;

    /// Reads all processes of the system from /proc.
    fn readProcesses() []Process {
        const opened = linux.open("/proc", .{ .DIRECTORY = true, .CLOEXEC = true }, 0);
        if (!succeeded(opened)) return processes[0..0];
        const folder: i32 = @intCast(opened);
        defer _ = linux.close(folder);
        var count: usize = 0;
        var entries: [4096]u8 align(@alignOf(linux.dirent64)) = undefined;
        while (true) {
            const length = linux.getdents64(folder, &entries, entries.len);
            if (!succeeded(length) or length == 0) return processes[0..count];
            var at: usize = 0;
            while (at < length) {
                const size = std.mem.readInt(u16, entries[at + @offsetOf(linux.dirent64, "reclen") ..][0..2], .native);
                const name = std.mem.sliceTo(entries[at + @offsetOf(linux.dirent64, "name") .. at + size], 0);
                at += size;
                _ = std.fmt.parseInt(i32, name, 10) catch continue;
                var path: [32]u8 = undefined;
                const file = linux.open(std.fmt.bufPrintSentinel(&path, "/proc/{s}/stat", .{name}, 0) catch continue, .{ .CLOEXEC = true }, 0);
                if (!succeeded(file)) continue;
                defer _ = linux.close(@intCast(file));
                var text: [512]u8 = undefined;
                const read_length = linux.read(@intCast(file), &text, text.len);
                if (!succeeded(read_length)) continue;
                if (count == processes.len) return &processes;
                processes[count] = Process.parse(text[0..read_length]) orelse continue;
                count += 1;
            }
        }
    }

    /// Sends a signal to the program and all that it started, also in process groups and sessions of their own. It looks again
    /// until everything has followed, since a program may start another one meanwhile. One that runs as root never does.
    fn signalStarted(program: ?i32, sentinel: i32, signal: linux.SIG) void {
        if (program) |pid| _ = linux.kill(pid, signal);
        for (0..20) |_| {
            const found = readProcesses();
            Process.mark(found, linux.getpid(), sentinel);
            var is_done = true;
            for (found) |process| if (process.is_started and !process.follows(signal)) {
                is_done = false;
                _ = linux.kill(process.pid, signal);
            };
            if (is_done) return;
            pauseFor(10);
        }
    }

    /// In the program's process: takes the terminal and becomes the program.
    fn becomeProgram(terminal: i32, command: Command) noreturn {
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

    fn signalOne(pid: i32, signal: linux.SIG) void {
        _ = linux.kill(pid, signal);
    }

    /// Sends a signal to the program and everything it started in its process group.
    fn signalGroup(pid: i32, signal: linux.SIG) void {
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
    // From libproc.h: the processes of a group. It returns how many.
    extern "c" fn proc_listpgrppids(group: c.pid_t, pids: [*]c.pid_t, size: c_int) c_int;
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

    /// The pipe between the app and the sentinel: its end to read, and its end to write.
    fn openPipe() ![2]i32 {
        var ends: [2]i32 = undefined;
        if (c.pipe(&ends) != 0) return error.NoPipe;
        for (ends) |end| _ = c.fcntl(end, c.F.SETFD, @as(c_int, c.FD_CLOEXEC));
        return ends;
    }

    /// Closes what a process made with fork() got from the app. The app opens far fewer files than that.
    fn closeAllBut(kept: i32) void {
        for (0..1024) |number| if (number != kept) {
            _ = c.close(@intCast(number));
        };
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

    fn leave(code: u8) noreturn {
        c._exit(code);
    }

    /// Ends as the program did, so that the app reads the same status.
    fn leaveAs(status: u32) noreturn {
        switch (decodeStatus(status)) {
            .code => |code| leave(code),
            .signal => |number| {
                const signal: c.SIG = @fromBackingInt(number);
                const default: std.posix.Sigaction = .{ .handler = .{ .handler = std.posix.SIG.DFL }, .mask = std.posix.sigemptyset(), .flags = 0 };
                if (signal != .KILL) std.posix.sigaction(signal, &default, null);
                _ = c.kill(c.getpid(), signal);
                var only = std.posix.sigemptyset();
                std.posix.sigaddset(&only, signal);
                _ = c.sigprocmask(c.SIG.UNBLOCK, &only, null);
                leave(@truncate(128 + @as(u32, number)));
            },
            .unknown => leave(126),
        }
    }

    /// A process without signals, but for SIGKILL and SIGSTOP. What a program sends to its whole process group reaches the supervisor too.
    fn blockSignals() void {
        var all: c.sigset_t = undefined;
        _ = c.sigfillset(&all);
        _ = c.sigprocmask(c.SIG.SETMASK, &all, null);
    }

    /// In the supervisor: a session of its own with the PTY as its terminal.
    fn takeTerminal(slave: [*:0]const u8, size: Size) ?i32 {
        _ = c.setsid();
        const flags: c.O = .{ .ACCMODE = .RDWR };
        const terminal = c.open(slave, flags);
        if (terminal < 0) return null;
        _ = c.ioctl(terminal, @bitCast(TIOCSCTTY), @as(c_int, 0));
        // macOS forgets a size set before the first open of the terminal.
        setSize(terminal, size);
        return terminal;
    }

    var has_paused = false;

    /// Waits until a child ends, is paused or goes on. macOS reports one that goes on, but doesn't end the wait for it, so this
    /// looks now and then once something was paused.
    fn nextChange() ?Change {
        // WUNTRACED and WCONTINUED. The standard library has only the first.
        const paused_and_continued: c_int = 0x2 | 0x10;
        const at_once: c_int = c.W.NOHANG;
        var status: c_int = 0;
        const result = c.waitpid(-1, &status, if (has_paused) paused_and_continued | at_once else paused_and_continued);
        if (result > 0) {
            const change: Change = .decode(result, @bitCast(status));
            if (change.what == .stopped) has_paused = true;
            return change;
        }
        if (result == 0) {
            pauseFor(50);
            return null;
        }
        // There is always the sentinel to wait for.
        return if (c.errno(result) == .INTR) null else leave(126);
    }

    /// Waits for the end of a child that is ending.
    fn statusOf(pid: i32) u32 {
        var status: c_int = 0;
        while (c.waitpid(pid, &status, 0) != pid) {}
        return @bitCast(status);
    }

    /// Sends a signal to the program and what it started in its process group. macOS doesn't tell who started the others.
    fn signalStarted(program: ?i32, sentinel: i32, signal: c.SIG) void {
        if (program) |pid| _ = c.kill(pid, signal);
        const own = c.getpid();
        var pids: [1024]c.pid_t = undefined;
        // More than once, since a program may start another one meanwhile.
        for (0..3) |_| {
            const count = proc_listpgrppids(own, &pids, @sizeOf(@TypeOf(pids)));
            for (pids[0..@intCast(std.math.clamp(count, 0, pids.len))]) |pid| if (pid > 0 and pid != own and pid != sentinel) {
                _ = c.kill(pid, signal);
            };
        }
    }

    /// In the program's process: takes the terminal and becomes the program.
    fn becomeProgram(terminal: i32, command: Command) noreturn {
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

    fn signalOne(pid: i32, signal: c.SIG) void {
        _ = c.kill(pid, signal);
    }

    /// Sends a signal to the program and everything it started in its process group.
    fn signalGroup(pid: i32, signal: c.SIG) void {
        _ = c.kill(-pid, signal);
    }

    fn close(master: i32) void {
        _ = c.close(master);
    }
};

/// On other systems nothing starts, and the screen says why.
const unsupported_calls = struct {
    fn read(_: i32, _: []u8) Read {
        return .closed;
    }
    fn write(_: i32, bytes: []const u8) usize {
        return bytes.len;
    }
    fn exitOf(_: i32, _: bool) ?Exit {
        return .unknown;
    }
    fn signalOne(_: i32, _: Signal) void {}
    fn signalGroup(_: i32, _: Signal) void {}
    fn close(_: i32) void {}
};

const calls = switch (builtin.os.tag) {
    .linux => linux_calls,
    .macos => macos_calls,
    else => unsupported_calls,
};

/// In the first process made with fork(): starts the program, and pauses, continues and ends all that it started with the app.
fn supervise(control: i32, slave: [*:0]const u8, command: Command, size: Size) noreturn {
    calls.blockSignals();
    calls.closeAllBut(control);
    const sentinel = calls.fork() catch calls.leave(126);
    if (sentinel == 0) {
        // The end of the pipe comes when the app closes the session, and also when the app has gone.
        var byte: [1]u8 = undefined;
        while (calls.read(control, &byte) == .empty) {}
        calls.leave(0);
    }
    calls.close(control);
    const terminal = calls.takeTerminal(slave, size) orelse calls.leave(126);
    const program = calls.fork() catch calls.leave(126);
    if (program == 0) calls.becomeProgram(terminal, command);
    calls.close(terminal);
    while (true) {
        const change = calls.nextChange() orelse continue;
        if (change.pid == sentinel) switch (change.what) {
            .stopped => calls.signalStarted(program, sentinel, .STOP),
            .continued => calls.signalStarted(program, sentinel, .CONT),
            .ended => {
                calls.signalStarted(program, sentinel, .KILL);
                calls.leaveAs(calls.statusOf(program));
            },
        } else if (change.pid == program and change.what == .ended) {
            calls.signalOne(sentinel, .KILL);
            calls.signalStarted(null, sentinel, .KILL);
            calls.leaveAs(change.what.ended);
        }
    }
}

pub const Pty = struct {
    master: i32,
    /// The supervisor, which leads the program's process group and ends as the program does.
    pid: i32,
    /// The app's end of the pipe to the sentinel. Closing it ends everything.
    control: ?i32,
    /// How the program ended, once a call to hasExited has seen it.
    exit: ?Exit = null,

    /// Starts the command on a new PTY of the given size.
    pub fn start(command: Command, size: Size) !Pty {
        if (!supported) return error.Unsupported;
        var slave: [64:0]u8 = @splat(0);
        const master = try calls.openMaster(&slave);
        errdefer calls.close(master);
        // Before the program starts, so that it knows its size at once.
        calls.setSize(master, size);
        const ends = try calls.openPipe();
        errdefer calls.close(ends[1]);
        defer calls.close(ends[0]);
        const pid = try calls.fork();
        if (pid == 0) supervise(ends[0], &slave, command, size);
        return .{ .master = master, .pid = pid, .control = ends[1] };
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

    /// Ends the program and all that it started with SIGKILL, for one that goes on after SIGINT.
    /// What it wrote before can still be read.
    pub fn kill(self: *Pty) void {
        if (self.control) |control| calls.close(control);
        self.control = null;
        // A program can have paused its whole process group, and with it the supervisor.
        if (self.exit == null) calls.signalOne(self.pid, .CONT);
    }

    /// Ends the session at once, with SIGKILL, which nothing can catch. Then the supervisor is collected
    /// so that no zombie stays behind. The terminal closes first: on macOS a program can't finish
    /// exiting while output it wrote to its terminal waits to be read.
    pub fn end(self: *Pty) void {
        self.kill();
        calls.close(self.master);
        var waited_ms: i32 = 0;
        while (!self.hasExited() and waited_ms < end_ms) : (waited_ms += 5) pauseFor(5);
        if (self.exit != null) return;
        // It waits for a program that it may not end, such as one that runs as root.
        calls.signalGroup(self.pid, .KILL);
        self.exit = calls.exitOf(self.pid, true) orelse .unknown;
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

/// A loop of the shell that makes a file longer for as long as it runs.
fn countingLoop(comptime name: []const u8) []const u8 {
    return "while :; do echo x >> " ++ name ++ "; sleep 0.02; done";
}

fn fileLength(folder: std.Io.Dir, name: []const u8) usize {
    var buffer: [64 * 1024]u8 = undefined;
    return (folder.readFile(std.testing.io, name, &buffer) catch return 0).len;
}

fn expectCounting(folder: std.Io.Dir, name: []const u8) !void {
    const before = fileLength(folder, name);
    for (0..500) |_| {
        if (fileLength(folder, name) > before + 4) return;
        pauseFor(10);
    }
    return error.StandsStill;
}

fn expectStandsStill(folder: std.Io.Dir, name: []const u8) !void {
    // It follows within some milliseconds, on a busy computer later.
    pauseFor(300);
    const before = fileLength(folder, name);
    pauseFor(300);
    try std.testing.expectEqual(before, fileLength(folder, name));
}

test "what a program started is paused, goes on and ends with the app, also when it ignores the hangup" {
    if (!supported) return error.SkipZigTest;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var arena_state: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    var environment: std.process.Environ.Map = .init(arena);
    try environment.put("PATH", "/usr/bin:/bin");
    const folder = try directory.dir.realPathFileAlloc(std.testing.io, ".", arena);
    // A child in the background and, on Linux, one that left the session of the program and whose parent has ended.
    const has_session = builtin.os.tag == .linux;
    const script = comptime "trap '' HUP INT TERM; (" ++ countingLoop("child") ++ ") & " ++
        (if (has_session) "(setsid sh -c '" ++ countingLoop("session") ++ "' &); " else "") ++ countingLoop("leader");
    const names: []const []const u8 = if (has_session) &.{ "leader", "child", "session" } else &.{ "leader", "child" };
    const command: Command = try .prepare(arena, &environment, &.{ "sh", "-c", script }, &.{}, folder);
    const size: Size = .{ .columns = 39, .rows = 7 };

    // A stand-in for the app, in a process group of its own, as the system starts one.
    const app = try calls.fork();
    if (app == 0) {
        _ = if (builtin.os.tag == .linux) std.os.linux.setpgid(0, 0) else std.c.setpgid(0, 0);
        const pty = Pty.start(command, size) catch calls.leave(1);
        var output: [256]u8 = undefined;
        while (true) {
            _ = pty.read(&output);
            pauseFor(10);
        }
    }
    errdefer calls.signalGroup(app, .KILL);
    for (names) |name| try expectCounting(directory.dir, name);
    for (0..2) |_| {
        calls.signalGroup(app, .STOP);
        for (names) |name| try expectStandsStill(directory.dir, name);
        calls.signalGroup(app, .CONT);
        for (names) |name| try expectCounting(directory.dir, name);
    }
    // The system ends an app that doesn't answer like this.
    calls.signalGroup(app, .KILL);
    _ = calls.exitOf(app, true);
    for (names) |name| try expectStandsStill(directory.dir, name);

    // An app that quits closes the session.
    var pty: Pty = try .start(command, size);
    for (names) |name| try expectCounting(directory.dir, name);
    pty.interrupt();
    for (names) |name| try expectCounting(directory.dir, name);
    pty.end();
    try std.testing.expectEqual(Exit{ .signal = 9 }, pty.exit.?);
    for (names) |name| try expectStandsStill(directory.dir, name);

    // One that is paused then ends too.
    var paused: Pty = try .start(try .prepare(arena, &environment, &.{ "sh", "-c", "kill -STOP 0" }, &.{}, folder), size);
    pauseFor(200);
    paused.end();
    try std.testing.expectEqual(Exit{ .signal = 9 }, paused.exit.?);
}

test "the supervisor ends as the program does" {
    if (!supported) return error.SkipZigTest;
    var arena_state: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    var environment: std.process.Environ.Map = .init(arena);
    try environment.put("PATH", "/usr/bin:/bin");
    for ([_]struct { []const u8, Exit }{ .{ "exit 7", .{ .code = 7 } }, .{ "kill -TERM $$", .{ .signal = 15 } }, .{ "kill -USR1 $$", .{ .signal = if (builtin.os.tag == .linux) 10 else 30 } } }) |case| {
        const script, const expected = case;
        var pty: Pty = try .start(try .prepare(arena, &environment, &.{ "sh", "-c", script }, &.{}, null), .{ .columns = 39, .rows = 7 });
        var waited_ms: u32 = 0;
        while (!pty.hasExited() and waited_ms < 5_000) : (waited_ms += 10) pauseFor(10);
        pty.end();
        try std.testing.expectEqual(expected, pty.exit.?);
    }
}

test "all that descends from the supervisor is found, and the sentinel left out" {
    var all = [_]Process{
        Process.parse("30 (grandchild) S 20 30 30 0 -1").?,
        Process.parse("20 (a (b) c) T 10 10 10 0 -1\n").?,
        Process.parse("11 (qubix-python) S 10 5 5 0 -1").?,
        Process.parse("21 (gone) Z 10 10 10 0 -1").?,
        Process.parse("40 (other) S 1 40 40 0 -1").?,
    };
    try std.testing.expectEqual(null, Process.parse("no process"));
    Process.mark(&all, 10, 11);
    for (all, [_]bool{ true, true, false, true, false }) |process, is_started| try std.testing.expectEqual(is_started, process.is_started);
    if (!supported) return;
    try std.testing.expect(!all[0].follows(.STOP) and all[1].follows(.STOP) and all[3].follows(.STOP));
    try std.testing.expect(all[0].follows(.CONT) and !all[1].follows(.CONT));
    try std.testing.expect(!all[0].follows(.KILL) and !all[1].follows(.KILL) and all[3].follows(.KILL));
}
