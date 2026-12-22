//! The Pinyin program around its engine: one process for all apps, a Unix socket, and an end
//! when nobody types Chinese.
//!
//! The program goes on in a process of its own, so the app that started it can end or be paused.
//! A lock on a file beside the socket makes sure that there is one: when two apps start it at
//! once, the second waits until the first listens, and ends. The program holds a clock over
//! each question, so an engine that hangs ends it, and the next question starts a new one.
//!
//! An engine has these functions; rime.zig and stand_in.zig are two.
//!
//!     pub fn open(folder: [:0]const u8) error{Missing}!Engine   finds what it needs
//!     pub fn start(self: *Engine) void                          reads its data
//!     pub fn isReady(self: *Engine) bool
//!     pub fn words(self: *Engine, letters: []const u8, answer: *AnswerWriter) void
//!     pub fn learn(self: *Engine, parts: Parts) void
//!     pub fn stop(self: *Engine) void

const std = @import("std");
const kit = @import("kit");
const protocol = kit.pinyin_protocol;

const c = std.c;
const fd_t = c.fd_t;

/// Apps that can be connected at once. The system keeps up to eight open.
const max_apps = 24;
/// How long to wait for a program that is starting or ending.
const lock_ms = 4000;
const lock_step_ms = 20;
/// A question that takes longer than this many seconds ends the program.
const watchdog_seconds = 10;

pub const Options = struct {
    /// The program ends after this long without a key of Chinese input.
    idle_ms: i64 = 3 * 60 * 1000,
    /// Goes on in a process of its own.
    detach: bool = true,
};

var asked_to_stop: std.atomic.Value(bool) = .init(false);

fn onSignal(_: std.posix.SIG) callconv(.c) void {
    asked_to_stop.store(true, .release);
}

fn nowMs() i64 {
    var time: c.timespec = undefined;
    _ = c.clock_gettime(.MONOTONIC, &time);
    return @as(i64, time.sec) * 1000 + @divTrunc(time.nsec, std.time.ns_per_ms);
}

fn sleepMs(ms: i32) void {
    var none: [0]c.pollfd = .{};
    _ = c.poll(&none, 0, ms);
}

fn addressOf(path: []const u8) c.sockaddr.un {
    var address: c.sockaddr.un = .{ .path = @splat(0) };
    // The protocol gives no path that is too long.
    @memcpy(address.path[0..path.len], path);
    return address;
}

fn canConnect(path: []const u8) bool {
    const socket = c.socket(c.AF.UNIX, c.SOCK.STREAM, 0);
    if (socket < 0) return false;
    defer _ = c.close(socket);
    const address = addressOf(path);
    return c.connect(socket, @ptrCast(&address), @sizeOf(c.sockaddr.un)) == 0;
}

fn listenAt(path: [:0]const u8) !fd_t {
    // The lock is ours, so a socket that is there was left behind by a crash.
    _ = c.unlink(path);
    const socket = c.socket(c.AF.UNIX, c.SOCK.STREAM, 0);
    if (socket < 0) return error.NoSocket;
    errdefer _ = c.close(socket);
    const address = addressOf(path);
    if (c.bind(socket, @ptrCast(&address), @sizeOf(c.sockaddr.un)) != 0) return error.NoSocket;
    if (c.listen(socket, max_apps) != 0) return error.NoSocket;
    return socket;
}

/// Tells the app that started the program, and lets go of its pipe.
fn say(word: protocol.Started) void {
    var buffer: [16]u8 = undefined;
    const line = std.fmt.bufPrint(&buffer, "{t}\n", .{word}) catch unreachable;
    _ = c.write(1, line.ptr, line.len);
    const nothing = c.open("/dev/null", .{ .ACCMODE = .RDWR });
    if (nothing >= 0) for (0..3) |file| {
        _ = c.dup2(nothing, @intCast(file));
    };
}

const App = struct {
    socket: fd_t,
    buffer: [1024]u8 = undefined,
    length: usize = 0,
};

/// Answers the apps that connect.
fn Server(comptime Engine: type) type {
    return struct {
        const Self = @This();

        engine: *Engine,
        apps: [max_apps]?App = @splat(null),
        typed_ms: i64,
        answer: [protocol.max_line]u8 = undefined,

        fn drop(slot: *?App) void {
            _ = c.close(slot.*.?.socket);
            slot.* = null;
        }

        /// Answers a line. False when it makes no sense or the app takes no answer.
        fn handle(self: *Self, socket: fd_t, line: []const u8) bool {
            const request = protocol.Request.parse(line) orelse return false;
            self.typed_ms = nowMs();
            _ = c.alarm(watchdog_seconds);
            defer _ = c.alarm(0);
            const answer = switch (request) {
                .learn => |parts| {
                    if (self.engine.isReady()) self.engine.learn(parts);
                    return true;
                },
                .spell => |spell| answer: {
                    if (!self.engine.isReady()) break :answer std.fmt.bufPrint(&self.answer, "wait {d}\n", .{spell.number}) catch unreachable;
                    var writer: protocol.AnswerWriter = .init(&self.answer, spell.number);
                    self.engine.words(spell.letters, &writer);
                    break :answer writer.line();
                },
            };
            // One answer at a time is on its way to an app, so there is room for all of it. An app
            // that broke this rule must not hold up the others.
            return c.send(socket, answer.ptr, answer.len, c.MSG.DONTWAIT) == answer.len;
        }

        fn read(self: *Self, slot: *?App) void {
            const app = &slot.*.?;
            const count = c.recv(app.socket, app.buffer[app.length..].ptr, app.buffer.len - app.length, 0);
            if (count <= 0) return drop(slot);
            app.length += @intCast(count);
            while (std.mem.indexOfScalar(u8, app.buffer[0..app.length], '\n')) |end| {
                if (!self.handle(app.socket, app.buffer[0..end])) return drop(slot);
                std.mem.copyForwards(u8, &app.buffer, app.buffer[end + 1 .. app.length]);
                app.length -= end + 1;
            }
            if (app.length == app.buffer.len) drop(slot);
        }

        fn accept(self: *Self, listener: fd_t) void {
            const socket = c.accept(listener, null, null);
            if (socket < 0) return;
            for (&self.apps) |*slot| if (slot.* == null) {
                slot.* = .{ .socket = socket };
                return;
            };
            _ = c.close(socket);
        }

        /// Answers until nobody typed for a while, or a signal asks it to stop.
        fn run(self: *Self, listener: fd_t, idle_ms: i64) void {
            while (!asked_to_stop.load(.acquire)) {
                const left = self.typed_ms + idle_ms - nowMs();
                if (left <= 0) return;
                var polled: [max_apps + 1]c.pollfd = undefined;
                var slots: [max_apps]*?App = undefined;
                polled[0] = .{ .fd = listener, .events = c.POLL.IN, .revents = 0 };
                var count: usize = 0;
                for (&self.apps) |*slot| if (slot.*) |app| {
                    slots[count] = slot;
                    count += 1;
                    polled[count] = .{ .fd = app.socket, .events = c.POLL.IN, .revents = 0 };
                };
                // A signal ends the wait too.
                if (c.poll(&polled, @intCast(count + 1), @intCast(@min(left, std.math.maxInt(c_int)))) <= 0) continue;
                for (slots[0..count], polled[1..][0..count]) |slot, state| if (state.revents != 0) self.read(slot);
                if (polled[0].revents != 0) self.accept(listener);
            }
        }
    };
}

/// Runs the program until its end. The first thing it says is one of protocol.Started.
pub fn serve(comptime Engine: type, init: std.process.Init, options: Options) !void {
    const cwd = std.Io.Dir.cwd();
    var socket_buffer: [128]u8 = undefined;
    const socket = protocol.socketPath(init.environ_map, &socket_buffer) orelse return error.NoFolder;
    var folder_buffer: [std.Io.Dir.max_path_bytes]u8 = undefined;
    const folder = kit.paths.data(init.environ_map, "rime", &folder_buffer) orelse return error.NoFolder;
    const arena = init.arena.allocator();
    const socket_path = try arena.dupeSentinel(u8, socket, 0);
    const lock_path = try std.fmt.allocPrintSentinel(arena, "{s}.lock", .{socket}, 0);
    const user = try arena.dupeSentinel(u8, folder, 0);
    // Only the user reads the learned words, and only the user connects.
    _ = c.umask(0o077);
    try kit.paths.makeParent(init.io, socket);
    try cwd.createDirPath(init.io, folder);

    if (options.detach) {
        if (c.fork() != 0) c._exit(0);
        _ = c.setsid();
    }
    const action: std.posix.Sigaction = .{ .handler = .{ .handler = onSignal }, .mask = std.posix.sigemptyset(), .flags = 0 };
    for ([_]std.posix.SIG{ .TERM, .INT }) |signal| std.posix.sigaction(signal, &action, null);

    const lock = c.open(lock_path, .{ .ACCMODE = .RDWR, .CREAT = true, .CLOEXEC = true }, @as(c.mode_t, 0o600));
    if (lock < 0) return error.NoLock;
    const deadline = nowMs() + lock_ms;
    while (c.flock(lock, c.LOCK.EX | c.LOCK.NB) != 0) {
        // Another one starts, listens or ends.
        if (canConnect(socket_path)) return say(.ready);
        if (nowMs() > deadline) return error.Locked;
        sleepMs(lock_step_ms);
    }

    var engine = Engine.open(user) catch return say(.missing);
    const listener = try listenAt(socket_path);
    say(.ready);
    engine.start();
    // The first question finds the data read.
    _ = engine.isReady();
    var server: Server(Engine) = .{ .engine = &engine, .typed_ms = nowMs() };
    server.run(listener, options.idle_ms);
    // An app that connects from here on finds nobody, and starts a new program, which waits
    // for the lock until this one has written what it learned and ended.
    _ = c.close(listener);
    _ = c.unlink(socket_path);
    engine.stop();
}
