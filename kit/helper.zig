//! A helper: the app's own program, run a second time to change something of the system that
//! must be put back, such as the USB gadget or the power of a cap. With `root` it runs through
//! `sudo -n`, for exactly that step; the app itself, and so its files, stay the user's.
//!
//! The app starts a step by name and reads what the helper says, one line at a time:
//!
//!     helper.start(io, "usb", .{ .root = true });
//!     switch (helper.poll()) { .ready => ..., .failed => show(helper.text()), else => {} }
//!     helper.end();
//!
//! Its `main` gives the steps that it knows, before anything else:
//!
//!     if (try kit.helper.serve(init, &.{.{ .name = "usb", .root = true, .run = keepUsb }})) return;
//!
//! A step makes its change, says `ready` and waits. The app holds a pipe to it that closes when
//! the app ends, also when it crashes or is killed. The step then puts back what it changed.
//! SIGTERM, SIGINT and SIGHUP do the same. A step takes no arguments, so there is nothing for
//! the root side to be told that it doesn't know itself.

const builtin = @import("builtin");
const std = @import("std");
const Command = @import("command.zig").Command;

/// Windows has neither sudo nor the hardware of the device.
pub const supported = builtin.os.tag != .windows and builtin.os.tag != .freestanding;
/// The first argument of a program that runs as a helper.
pub const flag = "--helper";

/// How often a waiting step looks whether a signal came.
const signal_check_ms = 250;
/// The longest line a helper says, with its first word.
const max_line = 200;

pub const State = enum {
    idle,
    /// The step is making its change.
    working,
    /// The change is made, until `end`.
    ready,
    /// The step couldn't be done, or ended by itself. `text` says why.
    failed,
    /// The step is putting back what it changed.
    ending,
};

/// The app's side.
pub const Helper = struct {
    command: ?Command = null,
    state: State = .idle,
    root: bool = false,
    line: [max_line]u8 = undefined,
    line_length: usize = 0,
    said: [max_line]u8 = undefined,
    said_length: usize = 0,

    pub const Options = struct {
        /// Run the step as root.
        root: bool = false,
        /// The program that has the step, by its path: this one, when null.
        program: ?[]const u8 = null,
        /// The program that gives root. The tests put one of their own here.
        sudo: []const u8 = "sudo",
    };

    /// What the helper said after "ready" or "failed", or why there is no helper.
    pub fn text(self: *const Helper) []const u8 {
        return self.said[0..self.said_length];
    }

    fn say(self: *Helper, words: []const u8) void {
        self.said_length = @min(words.len, self.said.len);
        @memcpy(self.said[0..self.said_length], words[0..self.said_length]);
    }

    fn fail(self: *Helper, words: []const u8) void {
        self.say(words);
        self.state = .failed;
    }

    fn isRoot() bool {
        return builtin.os.tag == .linux and std.os.linux.geteuid() == 0;
    }

    /// Starts a step. One that is still putting back what it changed is left to finish; steps
    /// that must not run at once hold a lock (see Keeper.lock).
    pub fn start(self: *Helper, io: std.Io, step: []const u8, options: Options) void {
        if (self.command) |*command| {
            command.closeInput();
            // Its way back must not hold up the screen, and it needs nobody to wait for it.
            if (command.child.stdout) |output| output.close(io);
        }
        self.* = .{ .root = options.root };
        if (!supported) return self.fail("Not on this system");
        var own: [std.Io.Dir.max_path_bytes]u8 = undefined;
        const program = options.program orelse own[0 .. std.process.executablePath(io, &own) catch return self.fail("Can't find its own program")];
        const words = [_][]const u8{ options.sudo, "-n", "--", program, flag, step };
        const child = std.process.spawn(io, .{
            .argv = if (options.root and !isRoot()) &words else words[3..],
            .stdin = .pipe,
            .stdout = .pipe,
            // What sudo and the step say goes to the log of the app.
            .stderr = .inherit,
            // A group of its own: a signal that pauses the app must not pause the way back.
            .pgid = 0,
        }) catch |err| {
            std.log.info("helper {s}: {t}", .{ step, err });
            return self.fail(if (options.root and err == error.FileNotFound) "Needs root: no sudo here" else "Can't start the helper");
        };
        self.command = .{ .io = io, .child = child };
        self.state = .working;
    }

    fn hear(self: *Helper, line: []const u8) void {
        std.log.info("helper: {s}", .{line});
        if (self.state == .ending) return;
        const end_of_word = std.mem.indexOfScalar(u8, line, ' ') orelse line.len;
        const rest = std.mem.trim(u8, line[end_of_word..], " ");
        if (std.mem.eql(u8, line[0..end_of_word], "ready")) {
            self.say(rest);
            self.state = .ready;
        } else if (std.mem.eql(u8, line[0..end_of_word], "failed")) self.fail(rest);
    }

    /// Reads what the helper said, without waiting.
    pub fn poll(self: *Helper) State {
        const command = if (self.command) |*running| running else return self.state;
        while (true) {
            const count = command.read(self.line[self.line_length..]) catch {
                _ = command.wait();
                self.command = null;
                switch (self.state) {
                    .ending => self.state = .idle,
                    // It never ran: sudo wants a password, or this user may not use it.
                    .working => self.fail(if (self.root) "Needs root: sudo refused" else "The helper failed"),
                    .ready => self.fail("The helper stopped"),
                    .failed, .idle => {},
                }
                return self.state;
            };
            if (count == 0) return self.state;
            self.line_length += count;
            while (std.mem.indexOfScalar(u8, self.line[0..self.line_length], '\n')) |end_of_line| {
                self.hear(self.line[0..end_of_line]);
                std.mem.copyForwards(u8, &self.line, self.line[end_of_line + 1 .. self.line_length]);
                self.line_length -= end_of_line + 1;
            }
            // No helper says a line as long as this.
            if (self.line_length == self.line.len) self.line_length = 0;
        }
    }

    /// Whether the helper still runs, so that `poll` has something to do.
    pub fn isRunning(self: *const Helper) bool {
        return self.command != null;
    }

    /// Tells the step to put back what it changed. It does so also when this app is gone.
    pub fn end(self: *Helper) void {
        if (self.command) |*command| {
            command.closeInput();
            self.state = .ending;
        } else self.state = .idle;
    }
};

var asked_to_stop: std.atomic.Value(bool) = .init(false);

fn onSignal(_: std.posix.SIG) callconv(.c) void {
    asked_to_stop.store(true, .release);
}

/// The step's side.
pub const Keeper = struct {
    io: std.Io,
    environment: *const std.process.Environ.Map,
    /// The app's end of the pipe, and where the step answers. The tests put theirs here.
    input: std.Io.File,
    output: std.Io.File,
    has_app: bool = true,

    /// Says one line to the app. An app that has gone hears nothing, and that is no error.
    fn tell(self: *Keeper, comptime format: []const u8, arguments: anytype) void {
        var buffer: [max_line]u8 = undefined;
        const line = std.fmt.bufPrint(&buffer, format ++ "\n", arguments) catch return;
        self.output.writeStreamingAll(self.io, line) catch {};
    }

    /// The change is made. The words after it are for the app.
    pub fn ready(self: *Keeper, comptime format: []const u8, arguments: anytype) void {
        self.tell("ready " ++ format, arguments);
    }

    /// The change can't be made, and why, short enough for the screen.
    pub fn failed(self: *Keeper, comptime format: []const u8, arguments: anytype) void {
        self.tell("failed " ++ format, arguments);
    }

    /// Lets time pass. False once the app has gone, or a signal asked the step to end.
    pub fn wait(self: *Keeper, ms: u32) bool {
        if (!supported) return false;
        var left = ms;
        while (true) {
            if (!self.has_app or asked_to_stop.load(.acquire)) return false;
            var polled = [_]std.posix.pollfd{.{ .fd = self.input.handle, .events = std.posix.POLL.IN, .revents = 0 }};
            const part = @min(left, signal_check_ms);
            const count = std.posix.poll(&polled, @intCast(part)) catch 0;
            if (count > 0) {
                // The app sends nothing, so this is the end of the pipe.
                var buffer: [16]u8 = undefined;
                _ = self.input.readStreaming(self.io, &.{&buffer}) catch {
                    self.has_app = false;
                };
                continue;
            }
            left -= part;
            if (left == 0) return true;
        }
    }

    /// Waits until the app has gone.
    pub fn hold(self: *Keeper) void {
        while (self.wait(60_000)) {}
    }

    /// Takes a lock that ends with this program, so that two copies of a step, such as one that
    /// is ending and one that starts, don't get in each other's way.
    pub fn lock(self: *Keeper, path: []const u8, longest_ms: u32) !std.Io.File {
        const file = try std.Io.Dir.cwd().createFile(self.io, path, .{ .truncate = false });
        errdefer file.close(self.io);
        var waited: u32 = 0;
        while (!try file.tryLock(self.io, .exclusive)) : (waited += 100) {
            if (waited >= longest_ms or !self.wait(100)) return error.InUse;
        }
        return file;
    }
};

pub const Step = struct {
    name: []const u8,
    /// Refuse to run as anyone else.
    root: bool = false,
    run: *const fn (keeper: *Keeper) void,
};

/// The step that the arguments of a program ask for: null when it was started as an app, and an
/// error for a step that it doesn't have or for words that no step takes.
fn stepOf(arguments: []const []const u8, steps: []const Step) error{NoSuchStep}!?Step {
    if (arguments.len < 2 or !std.mem.eql(u8, arguments[1], flag)) return null;
    if (arguments.len == 3) for (steps) |step| if (std.mem.eql(u8, step.name, arguments[2])) return step;
    return error.NoSuchStep;
}

/// Runs the step this program was started for and returns true, or returns false when it was
/// started as an app.
pub fn serve(init: std.process.Init, steps: []const Step) !bool {
    if (!supported) return false;
    const arguments = try init.minimal.args.toSlice(init.arena.allocator());
    var words: [4][]const u8 = undefined;
    const count = @min(words.len, arguments.len);
    for (words[0..count], arguments[0..count]) |*word, argument| word.* = argument;
    var keeper: Keeper = .{ .io = init.io, .environment = init.environ_map, .input = .stdin(), .output = .stdout() };
    const step = stepOf(words[0..count], steps) catch {
        keeper.failed("No such step", .{});
        return true;
    } orelse return false;
    if (step.root and !Helper.isRoot()) {
        keeper.failed("Needs root", .{});
        return true;
    }
    const action: std.posix.Sigaction = .{ .handler = .{ .handler = onSignal }, .mask = std.posix.sigemptyset(), .flags = 0 };
    for ([_]std.posix.SIG{ .TERM, .INT, .HUP }) |signal| std.posix.sigaction(signal, &action, null);
    step.run(&keeper);
    return true;
}

fn doNothing(_: *Keeper) void {}

/// A program for the tests that stands in for sudo or for the app's own, as a script.
fn writeScript(directory: *std.testing.TmpDir, name: []const u8, script: []const u8, buffer: []u8) ![]const u8 {
    try directory.dir.writeFile(std.testing.io, .{ .sub_path = name, .data = script, .flags = .{ .permissions = .fromMode(0o755) } });
    return buffer[0..try directory.dir.realPathFile(std.testing.io, name, buffer)];
}

fn pollUntil(helper: *Helper, wanted: State) !void {
    for (0..2000) |_| {
        if (helper.poll() == wanted) return;
        std.testing.io.sleep(.fromMilliseconds(5), .awake) catch {};
    }
    return error.TestUnexpectedResult;
}

test "only a step that the program has runs, and nothing can be passed to it" {
    const steps = [_]Step{ .{ .name = "usb", .root = true, .run = doNothing }, .{ .name = "power", .run = doNothing } };
    try std.testing.expectEqual(null, try stepOf(&.{"qubix-app"}, &steps));
    try std.testing.expectEqual(null, try stepOf(&.{ "qubix-app", "--check" }, &steps));
    try std.testing.expectEqualStrings("power", (try stepOf(&.{ "qubix-app", flag, "power" }, &steps)).?.name);
    try std.testing.expectError(error.NoSuchStep, stepOf(&.{ "qubix-app", flag }, &steps));
    try std.testing.expectError(error.NoSuchStep, stepOf(&.{ "qubix-app", flag, "usb; reboot" }, &steps));
    try std.testing.expectError(error.NoSuchStep, stepOf(&.{ "qubix-app", flag, "usb", "/etc" }, &steps));
}

test "a helper with root is started through sudo without a question, and undoes when it is ended" {
    if (!supported) return error.SkipZigTest;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var sudo_buffer: [1024]u8 = undefined;
    // It writes down its words, then does as a step does: ready, and the way back at the end.
    const sudo = try writeScript(&directory, "sudo",
        \\#!/bin/sh
        \\cd "$(dirname "$0")"
        \\echo "$@" > words
        \\echo "ready 3 4"
        \\read line
        \\echo undone > after
        \\
    , &sudo_buffer);
    var helper: Helper = .{};
    helper.start(std.testing.io, "usb", .{ .root = true, .program = "/bin/qubix-app", .sudo = sudo });
    try pollUntil(&helper, .ready);
    try std.testing.expectEqualStrings("3 4", helper.text());
    var buffer: [64]u8 = undefined;
    try std.testing.expectEqualStrings("-n -- /bin/qubix-app --helper usb\n", try directory.dir.readFile(std.testing.io, "words", &buffer));
    helper.end();
    try pollUntil(&helper, .idle);
    try std.testing.expect(!helper.isRunning());
    try std.testing.expectEqualStrings("undone\n", try directory.dir.readFile(std.testing.io, "after", &buffer));
}

test "a refusal, a failure, a missing sudo and a helper that stops each say so" {
    if (!supported) return error.SkipZigTest;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var path: [1024]u8 = undefined;
    const Case = struct { script: []const u8, says: []const u8 };
    for ([_]Case{
        .{ .script = "#!/bin/sh\nexit 1\n", .says = "Needs root: sudo refused" },
        .{ .script = "#!/bin/sh\necho 'failed USB port in use'\n", .says = "USB port in use" },
        .{ .script = "#!/bin/sh\necho 'note 1'\necho ready\n", .says = "The helper stopped" },
    }) |case| {
        const sudo = try writeScript(&directory, "sudo", case.script, &path);
        var helper: Helper = .{};
        helper.start(std.testing.io, "usb", .{ .root = true, .program = "/bin/qubix-app", .sudo = sudo });
        for (0..2000) |_| {
            _ = helper.poll();
            if (!helper.isRunning()) break;
            std.testing.io.sleep(.fromMilliseconds(5), .awake) catch {};
        }
        try std.testing.expectEqual(State.failed, helper.state);
        try std.testing.expectEqualStrings(case.says, helper.text());
    }
    var helper: Helper = .{};
    helper.start(std.testing.io, "usb", .{ .root = true, .sudo = "qubix-no-such-sudo" });
    try std.testing.expectEqual(State.failed, helper.poll());
    try std.testing.expectEqualStrings("Needs root: no sudo here", helper.text());
}

test "a step waits until the app's end of the pipe closes" {
    if (!supported) return error.SkipZigTest;
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    const output = try directory.dir.createFile(io, "said", .{ .read = true });
    defer output.close(io);
    const ends = try std.Io.Threaded.pipe2(.{});
    const app: std.Io.File = .{ .handle = ends[1], .flags = .{ .nonblocking = false } };
    var environment: std.process.Environ.Map = .init(std.testing.allocator);
    defer environment.deinit();
    var keeper: Keeper = .{ .io = io, .environment = &environment, .input = .{ .handle = ends[0], .flags = .{ .nonblocking = false } }, .output = output };
    defer keeper.input.close(io);
    keeper.ready("{d}", .{7});
    try std.testing.expect(keeper.wait(10));
    app.close(io);
    try std.testing.expect(!keeper.wait(60_000));
    keeper.hold();
    var buffer: [32]u8 = undefined;
    try std.testing.expectEqualStrings("ready 7\n", try directory.dir.readFile(io, "said", &buffer));
}

test "a lock that another copy holds is waited for, then refused" {
    if (!supported) return error.SkipZigTest;
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var folder: [1000]u8 = undefined;
    var path: [1024]u8 = undefined;
    const lock_path = try std.fmt.bufPrint(&path, "{s}/lock", .{folder[0..try directory.dir.realPathFile(io, ".", &folder)]});
    const ends = try std.Io.Threaded.pipe2(.{});
    const app: std.Io.File = .{ .handle = ends[1], .flags = .{ .nonblocking = false } };
    defer app.close(io);
    var environment: std.process.Environ.Map = .init(std.testing.allocator);
    defer environment.deinit();
    var keeper: Keeper = .{ .io = io, .environment = &environment, .input = .{ .handle = ends[0], .flags = .{ .nonblocking = false } }, .output = undefined };
    defer keeper.input.close(io);
    const first = try keeper.lock(lock_path, 0);
    try std.testing.expectError(error.InUse, keeper.lock(lock_path, 200));
    first.close(io);
    (try keeper.lock(lock_path, 200)).close(io);
}
