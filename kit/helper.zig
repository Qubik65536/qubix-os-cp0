//! A helper: the app's own program, run a second time to change something of the system that
//! must be put back, such as the USB gadget or the power of a cap. With `root` it runs through
//! `sudo -n`, for exactly that step; the app itself, and so its files, stay the user's. sudo -n
//! never asks: when it wants a password the state is `refused`, and the app asks with
//! kit.Password and starts the step again.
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
/// The same for the process that does the step, when the helper itself only watches over it.
const watched_flag = "--helper-step";

/// What a helper answers to a step that it doesn't have.
pub const no_such_step = "There is no such step.";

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
    /// sudo didn't start the step, as it wants a password. Nothing has changed.
    refused,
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
    given: bool = false,
    line: [max_line]u8 = undefined,
    line_length: usize = 0,
    said: [max_line]u8 = undefined,
    said_length: usize = 0,

    pub const Options = struct {
        /// Run the step as root.
        root: bool = false,
        /// The user has just given the password, so a refusal now is a failure: asking again
        /// wouldn't help.
        given: bool = false,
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
        // Its way back must not hold up the screen, and it needs nobody to wait for it.
        if (self.command) |*command| command.leave();
        self.* = .{ .root = options.root, .given = options.given };
        if (!supported) return self.fail("This system can't do that.");
        var own: [std.Io.Dir.max_path_bytes]u8 = undefined;
        const program = options.program orelse own[0 .. std.process.executablePath(io, &own) catch return self.fail("The app can't find its own program.")];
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
            return self.fail(if (options.root and err == error.FileNotFound) "This needs root, and there is no sudo here." else "The helper can't start.");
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
                // One that has said its last word can still be putting things back.
                const code = command.ended() orelse return self.state;
                self.command = null;
                switch (self.state) {
                    .ending => self.state = .idle,
                    // It said nothing, so it never ran. sudo ends with 1 when it refuses.
                    .working => if (!self.root or isRoot() or code != 1) self.fail("The helper failed.") else if (self.given) self.fail("sudo refused the step.") else {
                        self.say("This needs root, and sudo asks for a password.");
                        self.state = .refused;
                    },
                    .ready => self.fail("The helper stopped."),
                    .failed, .refused, .idle => {},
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
/// The process that does the step, or 0.
var watched: std.atomic.Value(i32) = .init(0);

fn onSignal(signal: std.posix.SIG) callconv(.c) void {
    asked_to_stop.store(true, .release);
    const process = watched.load(.acquire);
    if (process > 0) std.posix.kill(process, signal) catch {};
}

/// Gives a file or a device to a user, for a step that runs as root. Never through a link, which
/// could lead anywhere. It asks Linux itself: std's setFileOwner is a panic in Zig 0.17.
pub fn giveTo(path: []const u8, uid: std.posix.uid_t) !void {
    if (builtin.os.tag != .linux) return;
    const linux = std.os.linux;
    const same_group = std.math.maxInt(linux.gid_t);
    const name = try std.posix.toPosixPath(path);
    return switch (linux.errno(linux.fchownat(linux.AT.FDCWD, &name, uid, same_group, linux.AT.SYMLINK_NOFOLLOW))) {
        .SUCCESS => {},
        .NOENT => error.FileNotFound,
        .PERM, .ACCES => error.AccessDenied,
        else => error.Unexpected,
    };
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
    /// Puts things right after `run` crashed or was killed, from what it finds. A step that has
    /// one runs in a process of its own, and the helper waits for its end.
    recover: ?*const fn (keeper: *Keeper) void = null,
};

/// The step that the arguments of a program ask for: null when it was started as an app, and an
/// error for a step that it doesn't have or for words that no step takes.
fn stepOf(arguments: []const []const u8, steps: []const Step) error{NoSuchStep}!?Step {
    if (arguments.len < 2) return null;
    if (!std.mem.eql(u8, arguments[1], flag) and !std.mem.eql(u8, arguments[1], watched_flag)) return null;
    if (arguments.len == 3) for (steps) |step| if (std.mem.eql(u8, step.name, arguments[2])) return step;
    return error.NoSuchStep;
}

/// Runs a step in a process of its own, and its `recover` when that ends badly.
fn watchOver(keeper: *Keeper, step: Step, program: []const u8) void {
    var child = std.process.spawn(keeper.io, .{ .argv = &.{ program, watched_flag, step.name } }) catch |err| {
        std.log.info("helper {s}: {t}", .{ step.name, err });
        return keeper.failed("The helper can't start.", .{});
    };
    watched.store(child.id.?, .release);
    // A signal that came before there was somebody to pass it to.
    if (asked_to_stop.load(.acquire)) std.posix.kill(child.id.?, .TERM) catch {};
    const ended_well = if (child.wait(keeper.io)) |term| term.success() else |_| false;
    watched.store(0, .release);
    if (ended_well) return;
    std.log.info("helper {s}: it crashed or was killed, putting things right", .{step.name});
    keeper.failed("The helper stopped.", .{});
    step.recover.?(keeper);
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
        keeper.failed(no_such_step, .{});
        return true;
    } orelse return false;
    if (step.root and !Helper.isRoot()) {
        keeper.failed("This needs root.", .{});
        return true;
    }
    const action: std.posix.Sigaction = .{ .handler = .{ .handler = onSignal }, .mask = std.posix.sigemptyset(), .flags = 0 };
    for ([_]std.posix.SIG{ .TERM, .INT, .HUP }) |signal| std.posix.sigaction(signal, &action, null);
    if (step.recover != null and std.mem.eql(u8, words[1], flag)) {
        var own: [std.Io.Dir.max_path_bytes]u8 = undefined;
        const length = std.process.executablePath(init.io, &own) catch {
            keeper.failed("The app can't find its own program.", .{});
            return true;
        };
        watchOver(&keeper, step, own[0..length]);
    } else step.run(&keeper);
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
        \\printf '%s\n' "$*" > words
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

test "a refusal, a crash, a failure, a missing sudo and a helper that stops each say so" {
    if (!supported) return error.SkipZigTest;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var path: [1024]u8 = undefined;
    const Case = struct { script: []const u8, says: []const u8, state: State = .failed, given: bool = false };
    for ([_]Case{
        .{ .script = "#!/bin/sh\nexit 1\n", .says = "This needs root, and sudo asks for a password.", .state = .refused },
        // After the password was given, asking again would go round for ever.
        .{ .script = "#!/bin/sh\nexit 1\n", .says = "sudo refused the step.", .given = true },
        .{ .script = "#!/bin/sh\nexit 134\n", .says = "The helper failed." },
        .{ .script = "#!/bin/sh\necho 'failed USB port in use'\n", .says = "USB port in use" },
        .{ .script = "#!/bin/sh\necho 'note 1'\necho ready\n", .says = "The helper stopped." },
    }) |case| {
        const sudo = try writeScript(&directory, "sudo", case.script, &path);
        var helper: Helper = .{};
        helper.start(std.testing.io, "usb", .{ .root = true, .given = case.given, .program = "/bin/qubix-app", .sudo = sudo });
        for (0..2000) |_| {
            _ = helper.poll();
            if (!helper.isRunning()) break;
            std.testing.io.sleep(.fromMilliseconds(5), .awake) catch {};
        }
        try std.testing.expectEqual(case.state, helper.state);
        try std.testing.expectEqualStrings(case.says, helper.text());
    }
    var helper: Helper = .{};
    helper.start(std.testing.io, "usb", .{ .root = true, .sudo = "qubix-no-such-sudo" });
    try std.testing.expectEqual(State.failed, helper.poll());
    try std.testing.expectEqualStrings("This needs root, and there is no sudo here.", helper.text());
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

var recoveries: usize = 0;

fn countRecovery(_: *Keeper) void {
    recoveries += 1;
}

test "a step that crashes is put right, one that ends isn't touched" {
    if (!supported) return error.SkipZigTest;
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    const output = try directory.dir.createFile(io, "said", .{ .read = true });
    defer output.close(io);
    var environment: std.process.Environ.Map = .init(std.testing.allocator);
    defer environment.deinit();
    var keeper: Keeper = .{ .io = io, .environment = &environment, .input = undefined, .output = output };
    const step: Step = .{ .name = "usb", .run = doNothing, .recover = countRecovery };
    recoveries = 0;
    for ([_][]const u8{ "exit 0", "kill -9 $$", "kill -ABRT $$" }, [_]usize{ 0, 1, 2 }) |end, wanted| {
        var script: [100]u8 = undefined;
        var path: [1024]u8 = undefined;
        const program = try writeScript(&directory, "app", try std.fmt.bufPrint(&script, "#!/bin/sh\n[ \"$*\" = '--helper-step usb' ] || exit 0\n{s}\n", .{end}), &path);
        watchOver(&keeper, step, program);
        try std.testing.expectEqual(wanted, recoveries);
    }
    var buffer: [100]u8 = undefined;
    try std.testing.expectEqualStrings("failed The helper stopped.\nfailed The helper stopped.\n", try directory.dir.readFile(io, "said", &buffer));
}

test "a file is given to a user, a link's target isn't" {
    if (builtin.os.tag != .linux) return error.SkipZigTest;
    const io = std.testing.io;
    const linux = std.os.linux;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    try directory.dir.writeFile(io, .{ .sub_path = "node", .data = "" });
    try directory.dir.symLink(io, "node", "link", .{});
    var here: [900]u8 = undefined;
    var path: [1024]u8 = undefined;
    const folder = here[0..try directory.dir.realPathFile(io, ".", &here)];
    const before = linux.getuid();
    // Only root can give a file away.
    const user = if (linux.geteuid() == 0) 1234 else before;
    for ([_][]const u8{ "link", "node" }, [_]linux.uid_t{ before, user }) |name, owner| {
        try giveTo(try std.fmt.bufPrint(&path, "{s}/{s}", .{ folder, name }), user);
        var status: linux.Statx = undefined;
        const node = try std.posix.toPosixPath(try std.fmt.bufPrint(&path, "{s}/node", .{folder}));
        try std.testing.expectEqual(.SUCCESS, linux.errno(linux.statx(linux.AT.FDCWD, &node, 0, .{ .UID = true }, &status)));
        try std.testing.expectEqual(owner, status.uid);
    }
    try std.testing.expectError(error.FileNotFound, giveTo("/no/such/file", user));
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
