//! A change of the system by a program, such as nmcli joining a network. It runs as the user first. When
//! that is refused, it runs again as root, and the password prompt opens if sudo wants a password.
//!
//!     change.start(io, &.{ "nmcli", "connection", "delete", "uuid", id }, .{ .purpose = "Forgetting Cafe" });
//!     if (change.handleKey(event)) return .none;                    // the prompt has the keys
//!     switch (change.tick(ms)) { .done => ..., .failed => show(change.reason()), else => {} }

const builtin = @import("builtin");
const std = @import("std");
const kit = @import("kit");

/// Room for what the program says, of which only the start of an error is shown.
const output_size = 4096;
/// Room for why a change failed. A notification shows all of it.
pub const max_reason = 240;
const poll_ms = 100;
/// How often to look whether the count has left the display. It reads the name of every program that runs.
pub const covered_ms = 250;

/// English messages, which `isRefused` and the screens read, and names in UTF-8 as they are.
pub const language = "LC_ALL=C.UTF-8";
const as_user = [_][]const u8{ "env", language };

/// Whether a program says that this user may not do it.
fn isRefused(said: []const u8) bool {
    for ([_][]const u8{ "nsufficient privileges", "ot authorized", "checking authorization", "authentication required", "Access denied", "ermission denied", "are you root" }) |words| {
        if (std.mem.indexOf(u8, said, words) != null) return true;
    }
    return false;
}

/// What a program says about its failure, without the word that starts it.
fn plain(reason: []const u8) []const u8 {
    for ([_][]const u8{ "Error: ", "E: " }) |start| if (std.mem.startsWith(u8, reason, start)) return reason[start.len..];
    return reason;
}

pub const Change = struct {
    pub const Result = enum { pending, done, failed, cancelled };

    pub const Options = struct {
        /// What happens, for the prompt: "Forgetting Cafe" becomes "Forgetting Cafe needs your password."
        purpose: []const u8,
        /// A text for the program's standard input, such as the password of a network. It is
        /// overwritten once the change has ended.
        input: []const u8 = "",
        limit_ms: u32 = 20_000,
        /// What to say when it takes longer than that.
        too_late: []const u8 = "It took too long.",
        /// Turn Off or Restart, with systemctl as the program. It goes on while Settings is paused, and ends by itself. See
        /// kit/leaving.zig.
        leaving: ?kit.leaving.Request = null,
        /// Never allowed as the user, so the first try is skipped.
        needs_root: bool = false,
    };

    io: std.Io = undefined,
    /// The program that gives root. The tests put one of their own here.
    sudo: []const u8 = "sudo",
    password: kit.Password = .{},
    job: ?kit.Job = null,
    output: [output_size]u8 = undefined,
    said_length: usize = 0,
    /// The program and its arguments, one after the other, each with a zero byte at its end.
    words: [2048]u8 = undefined,
    words_length: usize = 0,
    input: [256]u8 = @splat(0),
    input_length: usize = 0,
    purpose: kit.Text(80) = .{},
    limit_ms: u32 = 0,
    too_late: kit.Text(80) = .{},
    leaving: ?kit.leaving.Request = null,
    /// The stay of Settings in front that it knows of, and the one in which the user chose the change or gave the password for it. The
    /// second is taken at that key and not at the try: a pause can come before the try as root, and while sudo checks the password.
    stay: kit.front.Stay = .{},
    chosen: kit.front.Stay = .{},
    /// Where Linux lists what runs.
    processes: []const u8 = "/proc",
    /// Linux wants a password, but the count of the refused try is still on the display. The prompt opens when that has ended, as
    /// nobody could see it before, or what is typed.
    is_covered: bool = false,
    /// It runs as root now.
    is_root: bool = false,
    problem: kit.Text(max_reason) = .{},
    /// No answer came in time, so what was asked can still happen.
    is_too_late: bool = false,

    fn wipe(self: *Change) void {
        std.crypto.secureZero(u8, &self.input);
        self.input_length = 0;
    }

    /// Whether a change is on its way, or waits for the password.
    pub fn isBusy(self: *const Change) bool {
        return self.job != null or self.password.isOpen();
    }

    fn run(self: *Change) void {
        var arguments: [24][]const u8 = undefined;
        const before: []const []const u8 = if (self.is_root) &.{ self.sudo, "-n", language } else &as_user;
        @memcpy(arguments[0..before.len], before);
        var count = before.len;
        var words = std.mem.splitScalar(u8, self.words[0..self.words_length], 0);
        while (words.next()) |word| {
            if (words.peek() == null) break;
            arguments[count] = word;
            count += 1;
        }
        var service: [kit.leaving.Request.max_name]u8 = undefined;
        if (self.leaving) |*request| {
            // Each try counts from its own start, not from before the password. Its name differs too, so a late end of the try
            // before doesn't end this one.
            request.at_ms = kit.leaving.Request.nowMs(self.io);
            const timed = request.arguments(self.words[0 .. self.words_length - 1], self.chosen, &service);
            count = before.len + timed.len;
            @memcpy(arguments[before.len..count], &timed);
        }
        self.job = .init(self.io, &self.output);
        self.job.?.own_group = self.leaving != null;
        _ = self.job.?.startWith(arguments[0..count], if (self.input_length > 0) self.input[0..self.input_length] else null, self.limit_ms);
    }

    /// Starts a change. One at a time: the caller asks `isBusy` first.
    pub fn start(self: *Change, io: std.Io, program: []const []const u8, options: Options) void {
        std.debug.assert(!self.isBusy());
        self.io = io;
        self.words_length = 0;
        for (program) |word| {
            @memcpy(self.words[self.words_length..][0..word.len], word);
            self.words[self.words_length + word.len] = 0;
            self.words_length += word.len + 1;
        }
        self.wipe();
        self.input_length = options.input.len;
        @memcpy(self.input[0..options.input.len], options.input);
        self.purpose.set(options.purpose);
        self.limit_ms = options.limit_ms;
        self.too_late.set(options.too_late);
        self.leaving = options.leaving;
        self.chosen = self.stay;
        self.problem.length = 0;
        self.is_too_late = false;
        self.is_root = options.needs_root;
        self.run();
    }

    /// Why the last change failed.
    pub fn reason(self: *const Change) []const u8 {
        return self.problem.get();
    }

    /// The output of the last program.
    pub fn said(self: *const Change) []const u8 {
        return self.output[0..self.said_length];
    }

    fn end(self: *Change, result: Result, problem: []const u8) Result {
        self.wipe();
        self.problem.setSentence(problem);
        return result;
    }

    fn endLate(self: *Change) Result {
        self.is_too_late = true;
        return self.end(.failed, self.too_late.get());
    }

    fn openPassword(self: *Change) void {
        self.password.open(self.io, .{ .sudo = self.sudo }, "{s} needs your password.", .{self.purpose.get()});
    }

    fn settle(self: *Change, job: *const kit.Job) Result {
        self.said_length = job.length;
        switch (job.outcome) {
            .missing => return self.end(.failed, if (self.is_root) "There is no sudo here." else "The program for this is missing."),
            .timed_out => return self.endLate(),
            .failed => return self.end(.failed, "It couldn't be started."),
            .exited => {},
        }
        if (job.code == 0) return self.end(.done, "");
        if (self.leaving != null and job.code == kit.leaving.no_answer) return self.endLate();
        if (self.leaving != null and job.code == kit.leaving.not_sent) return self.end(.failed, kit.leaving.sent_nothing);
        // env found no such program.
        if (job.code == 127) return self.end(.failed, "The program for this is missing.");
        const words = job.reason();
        std.log.info("{s} failed with {d}: {s}", .{ self.words[0 .. std.mem.indexOfScalar(u8, &self.words, 0) orelse 0], job.code, words });
        if (!self.is_root and (isRefused(words) or isRefused(job.output()))) {
            // sudo may still know the password from a moment ago.
            self.is_root = true;
            self.job = null;
            self.run();
            return .pending;
        }
        if (self.is_root and std.mem.startsWith(u8, words, "sudo:")) {
            self.is_covered = self.leaving != null and kit.leaving.isCounting(self.io, self.processes);
            if (!self.is_covered) self.openPassword();
            return .pending;
        }
        return self.end(.failed, if (words.len > 0) plain(words) else "It didn't work.");
    }

    /// Gives a key to the prompt. False when it isn't open, and won't open soon.
    pub fn handleKey(self: *Change, event: kit.KeyEvent) bool {
        if (self.is_covered) {
            // The screen shows the count, so no other key does anything. The tick after the count reports it.
            if (event.down and event.key == .named and event.key.named == .esc) self.words_length = 0;
            return true;
        }
        if (!self.password.isOpen()) return false;
        const was_checking = self.password.isChecking();
        const outcome = self.password.handleKey(event);
        // Whoever gives it wants the change now.
        if (!was_checking and self.password.isChecking()) self.chosen = self.stay;
        if (outcome == .cancelled) {
            // The next tick reports it.
            self.problem.set(if (self.password.wasLeft()) "" else self.password.reason());
            self.words_length = 0;
        }
        return true;
    }

    pub fn tickInterval(self: *const Change) ?u32 {
        if (self.password.isOpen()) return self.password.tickInterval();
        if (self.is_covered) return covered_ms;
        // A prompt that was closed is reported at once.
        return if (self.job != null) poll_ms else null;
    }

    /// Looks how far the change is. Anything but pending comes once.
    pub fn tick(self: *Change, elapsed_ms: u32) Result {
        if (self.password.isOpen()) {
            if (self.password.tick(elapsed_ms) == .allowed) {
                self.is_root = true;
                self.run();
            }
            return .pending;
        }
        if (self.is_covered) {
            if (kit.leaving.isCounting(self.io, self.processes)) return .pending;
            self.is_covered = false;
            if (self.words_length > 0) {
                self.openPassword();
                return .pending;
            }
        }
        const job = if (self.job) |*running| running else return .pending;
        if (self.words_length == 0) {
            self.job = null;
            self.wipe();
            return if (self.problem.length > 0) .failed else .cancelled;
        }
        // While the prompt was open the job stood still, and is over.
        if (!job.finished()) return .pending;
        const ended = job.*;
        const result = self.settle(&ended);
        if (result != .pending) self.job = null;
        return result;
    }

    /// The app leaves the front: what was typed of the password goes.
    pub fn leave(self: *Change) void {
        if (self.password.isOpen()) self.password.leave();
    }

    /// The app starts, or is in front again.
    pub fn enter(self: *Change, stay: kit.front.Stay) void {
        self.stay = stay;
    }

    /// Ends the prompt and forgets the secrets, when the app ends. A program that runs goes on alone.
    pub fn close(self: *Change) void {
        self.password.close();
        self.wipe();
    }

    /// Adds the prompt to a screen while it is open. As it has the keys, a question or a prompt that the screen has open itself waits
    /// below it, and is there again after it.
    pub fn over(self: *const Change, b: kit.Builder, screen: kit.Screen) kit.Screen {
        if (!self.password.isOpen()) return screen;
        var covered = screen;
        const body = screen.body orelse b.box();
        covered.sheet = .{ .over = body, .content = self.password.content(b.frame) };
        covered.hints = self.password.hints();
        covered.modal = null;
        covered.focus = null;
        return covered;
    }
};

/// Stands in for sudo in the tests: it takes the password "open" and writes down what it runs.
pub const fake_sudo =
    \\#!/bin/sh
    \\cd "$(dirname "$0")" || exit
    \\case "$1" in
    \\  -S) read -r word; [ "$word" = open ] || { echo 'Sorry, try again.' >&2; exit 1; }; touch allowed;;
    \\  -n) [ -e allowed ] || { echo 'sudo: a password is required' >&2; exit 1; }
    \\      shift; echo "root $*" >> asked; export "$1"; shift; QUBIX_ROOT=1 exec "$@";;
    \\esac
    \\
;

pub fn pass(change: *Change) !Change.Result {
    for (0..2000) |_| {
        const result = change.tick(5);
        if (result != .pending) return result;
        if (change.password.isOpen() and change.password.tickInterval() == null) return .pending;
        try change.io.sleep(.fromMilliseconds(2), .awake);
    }
    return error.StillBusy;
}

pub fn typePassword(change: *Change, text: []const u8) void {
    for (text) |character| _ = change.handleKey(.{ .key = .{ .character = character }, .down = true });
    _ = change.handleKey(.{ .key = .{ .named = .enter }, .down = true });
}

test "a change runs as the user, and as root after the password when it is refused" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var buffers: [2][std.fs.max_path_bytes]u8 = undefined;
    const script = "#!/bin/sh\ncd \"$(dirname \"$0\")\"\necho \"$*\" >> asked\ncat > input\n[ \"$1\" = free ] && exit 0\n[ \"$1\" = broken ] && { echo 'Error: No such network.' >&2; exit 10; }\n" ++
        "[ -n \"$QUBIX_ROOT\" ] || { echo 'Error: Connection deletion failed: Insufficient privileges' >&2; exit 4; }\n";
    try directory.dir.writeFile(io, .{ .sub_path = "program", .data = script, .flags = .{ .permissions = .executable_file } });
    try directory.dir.writeFile(io, .{ .sub_path = "sudo", .data = fake_sudo, .flags = .{ .permissions = .executable_file } });
    const program = buffers[0][0..try directory.dir.realPathFile(io, "program", &buffers[0])];
    var change: Change = .{ .sudo = buffers[1][0..try directory.dir.realPathFile(io, "sudo", &buffers[1])] };
    defer change.close();

    change.start(io, &.{ program, "free", "one two" }, .{ .purpose = "Trying" });
    try std.testing.expectEqual(.done, try pass(&change));
    change.start(io, &.{ program, "broken" }, .{ .purpose = "Trying" });
    try std.testing.expectEqual(.failed, try pass(&change));
    try std.testing.expectEqualStrings("No such network.", change.reason());

    // Refused. A wrong password asks again, and the right one runs it with the same input.
    change.start(io, &.{ program, "guarded" }, .{ .purpose = "Trying", .input = "secret" });
    try std.testing.expectEqual(.pending, try pass(&change));
    try std.testing.expect(change.password.isOpen() and change.isBusy());
    typePassword(&change, "shut");
    try std.testing.expectEqual(.pending, try pass(&change));
    typePassword(&change, "open");
    try std.testing.expectEqual(.done, try pass(&change));
    var text: [512]u8 = undefined;
    try std.testing.expectEqualStrings("secret", try directory.dir.readFile(io, "input", &text));
    try std.testing.expect(std.mem.allEqual(u8, &change.input, 0) and !change.isBusy());
    const asked = try directory.dir.readFile(io, "asked", &text);
    try std.testing.expect(std.mem.startsWith(u8, asked, "free one two\nbroken\nguarded\nroot LC_ALL=C.UTF-8 "));

    // Esc in the prompt changes nothing.
    try directory.dir.deleteFile(io, "allowed");
    change.start(io, &.{ program, "guarded" }, .{ .purpose = "Trying" });
    try std.testing.expectEqual(.pending, try pass(&change));
    _ = change.handleKey(.{ .key = .{ .named = .esc }, .down = true });
    try std.testing.expect(change.tickInterval() != null);
    try std.testing.expectEqual(.cancelled, try pass(&change));
    try std.testing.expect(!change.isBusy() and change.reason().len == 0);
}
