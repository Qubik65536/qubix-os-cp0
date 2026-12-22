//! Updates of the system: looks which installed packages have a newer version, and installs them with apt.
//!
//! apt writes to a log in the state folder and holds its lock. It goes on when Settings closes, as half
//! an update breaks a system, and the page then says so until apt has ended.

const builtin = @import("builtin");
const std = @import("std");
const kit = @import("kit");

const stem = "updates";
const log_name = stem ++ ".log";
const poll_ms = 250;
const count_ms = 60_000;
const max_listed = 200;

const Stage = enum {
    /// Nothing was looked for yet.
    start,
    /// apt fetches the lists.
    fetching,
    /// apt says what it would install.
    counting,
    ready,
    installing,
    /// apt runs from an earlier visit.
    elsewhere,
    failed,
};

/// The names in the lines "Inst name [old] (new ...)" of "apt-get -s upgrade".
const Packages = struct {
    text: []const u8,

    fn next(self: *Packages) ?[]const u8 {
        while (self.text.len > 0) {
            const end = std.mem.indexOfScalar(u8, self.text, '\n') orelse self.text.len;
            const line = self.text[0..end];
            self.text = self.text[@min(end + 1, self.text.len)..];
            const rest = std.mem.cutPrefix(u8, line, "Inst ") orelse continue;
            return rest[0 .. std.mem.indexOfScalar(u8, rest, ' ') orelse rest.len];
        }
        return null;
    }
};

// Large, and only used while the packages are counted.
var said: [512 * 1024]u8 = undefined;

pub const Updates = struct {
    io: std.Io = undefined,
    is_sample: bool = true,
    /// The commands. Tests have some of their own.
    apt: []const []const u8 = &kit.apt.program,
    simulate: []const []const u8 = &.{ "env", "LC_ALL=C", "apt-get" },
    /// Where the log is.
    path: []const u8 = "",
    folder: ?std.Io.Dir = null,
    log: ?std.Io.File = null,
    stage: Stage = .start,
    run: kit.apt.Run = .{},
    job: ?kit.Job = null,
    password: kit.Password = .{},
    question: ?kit.Confirmation = null,
    question_text: kit.Text(96) = .{},
    names: [max_listed]kit.Text(40) = undefined,
    total: usize = 0,
    list: kit.ListState = .{ .rows = 5, .scroll = .as_needed },
    /// How it ended, for the start and the failed page.
    message: kit.Text(80) = .{},
    note: kit.Text(80) = .{},

    pub fn open(self: *Updates) void {
        self.list.reset();
        if (self.is_sample) return;
        if (self.isRunning() or self.stage == .ready) return;
        self.stage = .start;
        self.message.length = 0;
        if (self.path.len == 0) return;
        if (self.folder == null) {
            std.Io.Dir.cwd().createDirPath(self.io, self.path) catch return;
            self.folder = std.Io.Dir.cwd().openDir(self.io, self.path, .{}) catch return;
        }
        if (kit.apt.isLocked(self.io, self.folder.?, stem)) self.stage = .elsewhere;
    }

    pub fn isRunning(self: *const Updates) bool {
        return self.log != null or self.job != null or self.password.isOpen();
    }

    fn fail(self: *Updates, message: []const u8, note: []const u8) void {
        self.stage = .failed;
        self.message.set(message);
        self.note.set(note);
    }

    fn closeLog(self: *Updates) void {
        if (self.log) |log| log.close(self.io);
        self.log = null;
    }

    /// Starts apt for this stage.
    fn begin(self: *Updates, stage: Stage) void {
        self.stage = stage;
        self.message.length = 0;
        const folder = self.folder orelse return self.fail("The log can't be written.", "");
        const log = folder.createFile(self.io, log_name, .{ .read = true, .lock = .exclusive, .lock_nonblocking = true }) catch |err|
            return if (err == error.WouldBlock) self.fail("An update is still running.", "") else self.fail("The log can't be written.", "");
        self.log = log;
        const arguments = if (stage == .fetching) kit.apt.updateArguments(self.apt) else kit.apt.upgradeArguments(self.apt);
        self.run = kit.apt.Run.start(self.io, log, arguments, .{ .is_fetching = true, .percent = 0 }) catch {
            self.closeLog();
            return self.fail("This system has no apt or no sudo.", "");
        };
    }

    fn count(self: *Updates) void {
        self.stage = .counting;
        var arguments: [8][]const u8 = undefined;
        @memcpy(arguments[0..self.simulate.len], self.simulate);
        arguments[self.simulate.len..][0..2].* = .{ "-s", "upgrade" };
        self.job = .init(self.io, &said);
        _ = self.job.?.start(arguments[0 .. self.simulate.len + 2], count_ms);
    }

    fn takeNames(self: *Updates, text: []const u8) void {
        self.total = 0;
        var packages: Packages = .{ .text = text };
        while (packages.next()) |name| : (self.total += 1) {
            if (self.total < max_listed) self.names[self.total].setForeign(name);
        }
        self.list.reset();
        self.stage = .ready;
    }

    fn look(self: *Updates) void {
        if (!self.is_sample) return self.begin(.fetching);
        self.takeNames("Inst libc6 [1]\nInst openssl [1]\nInst curl [1]\nInst tzdata [1]\nInst vim-common [1]\nInst base-files [1]\nInst zlib1g [1]\n");
    }

    fn install(self: *Updates) void {
        if (!self.is_sample) return self.begin(.installing);
        self.total = 0;
        self.stage = .ready;
    }

    /// apt has ended.
    fn settle(self: *Updates, code: u8) void {
        var tail: [4096]u8 = undefined;
        const text = self.run.said(&tail);
        self.closeLog();
        if (code == 0) return self.count();
        const problem = kit.apt.reasonIn(text);
        if (problem == error.NoRoot and kit.apt.isOnlySudo(text)) {
            if (self.stage == .fetching) {
                self.password.open(self.io, .{}, "Looking for updates needs your password", .{});
            } else self.password.open(self.io, .{}, "Installing updates needs your password", .{});
            return;
        }
        const reason = kit.apt.describe(problem) orelse kit.apt.Reason{ .message = "apt failed." };
        // A part of the packages may be installed already.
        self.fail(reason.message, if (problem == error.AptFailed) kit.apt.lastError(text) else if (self.stage == .installing and std.mem.eql(u8, reason.note, kit.apt.nothing_changed)) "" else reason.note);
    }

    pub fn tickInterval(self: *const Updates) ?u32 {
        if (self.password.isOpen()) return self.password.tickInterval();
        return if (self.log != null or self.job != null or self.stage == .elsewhere) poll_ms else null;
    }

    pub fn tick(self: *Updates, elapsed_ms: u32) void {
        if (self.password.isOpen()) if (self.password.tick(elapsed_ms) == .allowed) return self.begin(self.stage);
        if (self.log != null) {
            self.run.follow();
            if (self.run.ended()) |code| self.settle(code);
        }
        if (self.job) |*job| if (job.finished()) {
            const ended = job.*;
            self.job = null;
            if (ended.outcome == .exited and ended.code == 0) self.takeNames(ended.output()) else self.fail("apt can't list the updates.", ended.reason());
        };
        if (self.stage == .elsewhere and !kit.apt.isLocked(self.io, self.folder.?, stem)) self.stage = .start;
    }

    /// The app ends. apt goes on, and keeps the lock of its log.
    pub fn close(self: *Updates) void {
        if (self.job) |*job| job.cancel();
        self.job = null;
        self.password.close();
        self.closeLog();
        if (self.folder) |folder| folder.close(self.io);
        self.folder = null;
    }

    pub fn leave(self: *Updates) void {
        self.password.leave();
    }

    pub fn handleKey(self: *Updates, event: kit.KeyEvent) kit.Action {
        if (self.password.isOpen()) {
            if (self.password.handleKey(event) == .cancelled) self.fail(if (self.password.reason().len > 0) self.password.reason() else "Not done: it needs your password.", "");
            return .none;
        }
        if (self.question) |*question| {
            switch (question.handleKey(event)) {
                .pending => return .none,
                .cancelled => {},
                .confirmed => self.install(),
            }
            self.question = null;
            return .none;
        }
        if (!event.down) return .none;
        if (event.is(.esc)) return .back;
        if (self.isRunning() or self.stage == .elsewhere) return .none;
        if (event.is(.enter)) {
            if (event.repeat) return .none;
            if (self.stage != .ready or self.total == 0) {
                self.look();
                return .none;
            }
            self.question_text.print("Install {d} update{s}? It can take long. Connect the charger.", .{ self.total, if (self.total == 1) "" else "s" });
            self.question = .init(.{ .message = self.question_text.get(), .confirm_label = "Install", .cancel_label = "Not now", .default_choice = .cancel });
            return .none;
        }
        if (self.stage == .ready) _ = self.list.handleKey(event, @min(self.total, max_listed));
        return .none;
    }

    fn progressBody(self: *const Updates, b: kit.Builder) kit.Element {
        const progress = self.run.progress;
        const words = switch (self.stage) {
            .fetching => "Looking for updates",
            .counting => "Counting them",
            else => if (progress.is_fetching) "Fetching the updates" else "Installing the updates",
        };
        return b.column(.{
            b.text(words),
            if (self.stage == .counting) null else b.progress(progress.percent, .{}),
            b.text(if (self.stage == .installing) "It goes on when you leave. Keep the" else "").color(.disabled),
            b.text(if (self.stage == .installing) "device on until it has ended." else "").color(.disabled),
        }).gap(.medium).padding(.medium);
    }

    fn body(self: *const Updates, b: kit.Builder) kit.Element {
        switch (self.stage) {
            .start => return b.emptyState("Enter looks for updates", .{ .detail = "Newer versions of Debian's packages." }),
            .fetching, .counting, .installing => return self.progressBody(b),
            .elsewhere => return b.emptyState("An update is running", .{ .detail = "Keep the device on until it has ended." }),
            .failed => return b.emptyState(b.format("{s}", .{self.message.get()}), .{ .detail = b.format("{s}", .{self.note.get()}) }),
            .ready => {},
        }
        if (self.total == 0) return b.emptyState("Everything is up to date", .{});
        var items: [5]kit.ui.ListItem = undefined;
        const listed = @min(self.total, max_listed);
        const first = self.list.first(listed);
        const shown = self.names[first..@min(first + items.len, listed)];
        for (items[0..shown.len], shown) |*item, *name| item.* = .{ .label = b.format("{s}", .{name.get()}) };
        return b.column(.{
            b.textf("{d} update{s}", .{ self.total, if (self.total == 1) "" else "s" }).color(.highlight).paddingLeft(.small),
            b.listWindow(&self.list, items[0..shown.len], listed, .{ .density = .compact, .scroll_bar = true }),
        }).gap(.screen);
    }

    pub fn view(self: *const Updates, b: kit.Builder) kit.Screen {
        const back: kit.widgets.Hint = .{ .key = "esc", .action = "back" };
        const main_body = self.body(b);
        const asks = self.password.isOpen();
        return .{
            .title = "device / updates",
            .body = main_body,
            .sheet = if (asks) .{ .over = main_body, .content = self.password.content(b.frame) } else null,
            .modal = if (self.question) |*question| b.dialog(question) else null,
            .hints = if (asks) self.password.hints() else .of(switch (self.stage) {
                .fetching, .counting, .installing, .elsewhere => &.{back},
                .start, .failed => &.{ .{ .key = "ent", .action = "look" }, back },
                .ready => if (self.total == 0) &.{ .{ .key = "ent", .action = "look again" }, back } else &.{ .{ .key = "f/x", .action = "move" }, .{ .key = "ent", .action = "install" }, back },
            }),
        };
    }
};

fn pass(updates: *Updates) !void {
    for (0..5000) |_| {
        updates.tick(0);
        if (updates.log == null and updates.job == null and (!updates.password.isOpen() or updates.password.tickInterval() == null)) return;
        try updates.io.sleep(.fromMilliseconds(1), .awake);
    }
    return error.StillBusy;
}

// Too large for the stack.
var test_updates: Updates = .{};
var test_canvas: kit.Canvas = .{};
const enter: kit.KeyEvent = .{ .key = .{ .named = .enter }, .down = true };

test "updates are looked for, listed and installed after a question" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    // It says what apt says, and has nothing left once it has installed.
    try directory.dir.writeFile(io, .{ .sub_path = "apt", .flags = .{ .permissions = .executable_file }, .data =
        \\#!/bin/sh
        \\cd "$(dirname "$0")"
        \\case "$*" in
        \\  "-s upgrade") [ -e installed ] || printf 'NOTE\nInst libc6 [2.41-12] (2.41-13 Debian [arm64])\nInst curl [8] (9 Debian [arm64])\nConf libc6\n';;
        \\  update*) echo 'dlstatus:1:50.0:Retrieving';;
        \\  upgrade*) [ -e broken ] && { echo 'E: Something new' >&2; exit 100; }; echo 'pmstatus:libc6:60.0:Unpacking'; touch installed;;
        \\esac
        \\
    });
    var buffers: [2][std.fs.max_path_bytes]u8 = undefined;
    const program = [_][]const u8{buffers[0][0..try directory.dir.realPathFile(io, "apt", &buffers[0])]};
    test_updates = .{ .io = io, .is_sample = false, .apt = &program, .simulate = &program, .path = buffers[1][0..try directory.dir.realPathFile(io, ".", &buffers[1])] };
    const updates = &test_updates;
    updates.open();
    defer updates.close();
    const theme = kit.BuiltInTheme.default.load();
    _ = updates.handleKey(enter);
    kit.ui.draw(updates, &test_canvas, .{ .theme = &theme, .status = .{} });
    try pass(updates);
    try std.testing.expectEqual(2, updates.total);
    try std.testing.expectEqualStrings("curl", updates.names[1].get());
    kit.ui.draw(updates, &test_canvas, .{ .theme = &theme, .status = .{} });

    // Enter in the question alone says no.
    _ = updates.handleKey(enter);
    _ = updates.handleKey(enter);
    try std.testing.expectEqual(Stage.ready, updates.stage);
    try directory.dir.writeFile(io, .{ .sub_path = "broken", .data = "" });
    const confirm = [_]kit.KeyEvent{ enter, .{ .key = .{ .character = 'c' }, .down = true }, enter };
    for (confirm) |event| _ = updates.handleKey(event);
    try pass(updates);
    try std.testing.expect(updates.stage == .failed and std.mem.eql(u8, updates.note.get(), "Something new"));
    try directory.dir.deleteFile(io, "broken");
    _ = updates.handleKey(enter);
    try pass(updates);
    for (confirm) |event| _ = updates.handleKey(event);
    try std.testing.expectEqual(Stage.installing, updates.stage);
    try pass(updates);
    try std.testing.expect(updates.stage == .ready and updates.total == 0);
}

test "an update from an earlier visit is told until it has ended" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var buffer: [std.fs.max_path_bytes]u8 = undefined;
    const log = try directory.dir.createFile(io, log_name, .{ .lock = .exclusive });
    test_updates = .{ .io = io, .is_sample = false, .path = buffer[0..try directory.dir.realPathFile(io, ".", &buffer)] };
    test_updates.open();
    defer test_updates.close();
    try std.testing.expectEqual(Stage.elsewhere, test_updates.stage);
    _ = test_updates.handleKey(enter);
    test_updates.tick(poll_ms);
    try std.testing.expectEqual(Stage.elsewhere, test_updates.stage);
    log.close(io);
    test_updates.tick(poll_ms);
    try std.testing.expectEqual(Stage.start, test_updates.stage);
}
