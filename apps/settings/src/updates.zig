//! Updates of the system: looks which installed packages have a newer version, and installs all of them or
//! one with apt.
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
const old_text = "The lists are old. R tries again.";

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

/// Whether a text can be the name of a package. One goes to apt as an argument, so it must not be an option.
fn isPackage(name: []const u8) bool {
    if (name.len < 2 or name.len > max_name or !std.ascii.isAlphanumeric(name[0])) return false;
    for (name) |letter| if (!std.ascii.isAlphanumeric(letter) and std.mem.indexOfScalar(u8, "+-.:", letter) == null) return false;
    return true;
}

/// The names in the lines "Inst name [old] (new ...)" of "apt-get -s upgrade".
const Packages = struct {
    text: []const u8,

    fn next(self: *Packages) ?[]const u8 {
        while (self.text.len > 0) {
            const end = std.mem.indexOfScalar(u8, self.text, '\n') orelse self.text.len;
            const line = self.text[0..end];
            self.text = self.text[@min(end + 1, self.text.len)..];
            const rest = std.mem.cutPrefix(u8, line, "Inst ") orelse continue;
            const name = rest[0 .. std.mem.indexOfScalar(u8, rest, ' ') orelse rest.len];
            if (isPackage(name)) return name;
        }
        return null;
    }
};

/// The packages that apt doesn't bring up to date: those that somebody holds, and those that need another change first.
const HeldBack = struct {
    const start = "The following packages have been kept back:";

    /// How many, from the line "1 upgraded, 0 newly installed, 0 to remove and 2 not upgraded."
    fn count(text: []const u8) usize {
        var lines = std.mem.tokenizeScalar(u8, text, '\n');
        while (lines.next()) |line| {
            const rest = std.mem.cutSuffix(u8, line, " not upgraded.") orelse continue;
            const space = std.mem.lastIndexOfScalar(u8, rest, ' ') orelse continue;
            return std.fmt.parseInt(usize, rest[space + 1 ..], 10) catch continue;
        }
        return 0;
    }

    /// Their names with a comma between them, as many as fit.
    fn names(text: []const u8, out: *kit.Text(max_held)) void {
        out.length = 0;
        var lines = std.mem.splitScalar(u8, text, '\n');
        while (lines.next()) |line| if (std.mem.startsWith(u8, line, start)) break;
        while (lines.next()) |line| {
            if (!std.mem.startsWith(u8, line, " ")) return;
            var words = std.mem.tokenizeScalar(u8, line, ' ');
            while (words.next()) |name| {
                if (!isPackage(name)) continue;
                var buffer: [max_held]u8 = undefined;
                const longer = std.fmt.bufPrint(&buffer, "{s}{s}{s}", .{ out.get(), if (out.length > 0) ", " else "", name }) catch return;
                out.set(longer);
            }
        }
    }
};

/// The longest name of a package that is kept.
const max_name = 100;
/// Room for the names of those that are held back, in two lines of the page.
const max_held = 72;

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
    names: [max_listed]kit.Text(max_name) = undefined,
    total: usize = 0,
    /// How many have a newer version that apt doesn't install, and the names of the first ones.
    held: usize = 0,
    held_names: kit.Text(max_held) = .{},
    /// Some lists couldn't be fetched, so newer packages can be missing here.
    is_old: bool = false,
    /// The number of the package to install, or null for all of them.
    chosen: ?usize = null,
    /// The first row is Update All, and the packages follow.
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
        const arguments = if (stage == .fetching)
            kit.apt.updateArguments(self.apt)
        else if (self.chosen) |number|
            kit.apt.upgradeOneArguments(self.apt, self.names[number].get())
        else
            kit.apt.upgradeArguments(self.apt);
        self.run = kit.apt.Run.start(self.io, log, arguments, .{ .is_fetching = true, .percent = 0 }) catch |err| {
            self.closeLog();
            const reason = kit.apt.describe(if (err == error.NotTheDevice) err else error.NoApt).?;
            return self.fail(reason.message, "");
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
        self.held = HeldBack.count(text);
        HeldBack.names(text, &self.held_names);
        self.list.reset();
        self.stage = .ready;
    }

    fn look(self: *Updates) void {
        if (!self.is_sample) return self.begin(.fetching);
        self.takeNames("Inst libc6 [1]\nInst openssl [1]\nInst curl [1]\nInst tzdata [1]\nInst vim-common [1]\nInst base-files [1]\nInst zlib1g [1]\n");
    }

    fn install(self: *Updates) void {
        if (!self.is_sample) return self.begin(.installing);
        const number = self.chosen orelse self.total;
        if (number < self.total) {
            for (number..self.total - 1) |place| self.names[place] = self.names[place + 1];
            self.total -= 1;
        } else self.total = 0;
        self.list.reset();
        self.stage = .ready;
    }

    /// How many rows the list has: Update All and the packages.
    fn rows(self: *const Updates) usize {
        return if (self.total == 0) 0 else 1 + @min(self.total, max_listed);
    }

    /// Asks before the selected row is installed.
    fn ask(self: *Updates) void {
        self.chosen = if (self.list.selected == 0) null else self.list.selected - 1;
        if (self.chosen) |number| {
            var buffer: [96]u8 = undefined;
            self.question_text.print("Update {s}? Connect the charger.", .{kit.fit(self.names[number].get(), 48, .{}, &buffer)});
        } else if (self.total == 1)
            self.question_text.set("Install the update? Connect the charger.")
        else
            self.question_text.print("Install all {d} updates? It can take long. Connect the charger.", .{self.total});
        self.question = .init(.{ .message = self.question_text.get(), .confirm_label = "Update", .cancel_label = "Not Now", .default_choice = .cancel });
    }

    /// apt has ended.
    fn settle(self: *Updates, code: u8) void {
        var tail: [4096]u8 = undefined;
        const text = self.run.said(&tail);
        self.closeLog();
        if (code == 0) {
            if (self.stage == .fetching) self.is_old = false;
            return self.count();
        }
        const problem = kit.apt.reasonIn(text);
        // One source that is gone must not keep the updates of the others away.
        if (self.stage == .fetching and problem == error.CantFetch) {
            self.is_old = true;
            return self.count();
        }
        if (problem == error.NoRoot and kit.apt.isOnlySudo(text)) {
            if (self.stage == .fetching) {
                self.password.open(self.io, .{}, "Looking for updates needs your password.", .{});
            } else self.password.open(self.io, .{}, "Installing updates needs your password.", .{});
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
            if (self.password.handleKey(event) == .cancelled) self.fail(if (self.password.reason().len > 0) self.password.reason() else "Nothing was done without a password.", "");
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
            self.ask();
            return .none;
        }
        if (self.stage != .ready) return .none;
        if (event.key == .character and std.ascii.toLower(event.key.character) == 'r') {
            if (!event.repeat) self.look();
            return .none;
        }
        _ = self.list.handleKey(event, self.rows());
        return .none;
    }

    fn progressBody(self: *const Updates, b: kit.Builder) kit.Element {
        const progress = self.run.progress;
        const words = switch (self.stage) {
            .fetching => "Looking for Updates",
            .counting => "Counting Them",
            else => if (progress.is_fetching) "Fetching the Updates" else "Installing the Updates",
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
            .start => return b.emptyState("Enter looks for updates.", .{ .detail = "They are newer versions of Debian's packages." }),
            .fetching, .counting, .installing => return self.progressBody(b),
            .elsewhere => return b.emptyState("An update is running.", .{ .detail = "Keep the device on until it has ended." }),
            .failed => return b.emptyState(b.format("{s}", .{self.message.get()}), .{ .detail = b.format("{s}", .{self.note.get()}) }),
            .ready => {},
        }
        if (self.total == 0 and self.is_old) return b.emptyState("The package lists are old.", .{ .detail = "Some couldn't be fetched, so there can be updates. Check the network, then try again." });
        if (self.total == 0 and self.held > 0) return b.emptyState(
            b.format("{d} update{s} held back.", .{ self.held, if (self.held == 1) " is" else "s are" }),
            .{ .detail = if (self.held_names.length > 0) b.format("apt doesn't install {s}.", .{self.held_names.get()}) else "apt doesn't install what somebody holds, or what needs other changes." },
        );
        if (self.total == 0) return b.emptyState("Everything is up to date.", .{});
        var items: [5]kit.ui.ListItem = undefined;
        const all = self.rows();
        const first = self.list.first(all);
        const shown = items[0..@min(items.len, all - first)];
        for (shown, first..) |*item, row| item.* = if (row == 0)
            .{ .label = "Update All", .value = b.format("{d}", .{self.total}) }
        else
            .{ .label = b.format("{s}", .{self.names[row - 1].get()}) };
        const held = if (self.held > 0) b.format(", {d} Held Back", .{self.held}) else "";
        return b.column(.{
            (if (self.total > max_listed)
                // The line has room for only one of the two.
                b.textf("{s}{d} of {d} Updates{s}", .{ if (self.held > 0) "" else "The First ", max_listed, self.total, held })
            else
                b.textf("{d} Update{s}{s}", .{ self.total, if (self.total == 1) "" else "s", held })).color(.highlight).paddingLeft(.small),
            b.listWindow(&self.list, shown, all, .{ .density = .compact, .scroll_bar = true }),
            if (self.is_old) b.text(old_text).color(.highlight).paddingLeft(.small) else null,
        }).gap(.screen);
    }

    pub fn view(self: *const Updates, b: kit.Builder) kit.Screen {
        const back: kit.widgets.Hint = .{ .key = "Esc", .action = "Back" };
        const main_body = self.body(b);
        const asks = self.password.isOpen();
        if (self.stage == .ready and !asks and self.question == null) b.help(&.{.{ .key = "R", .action = "Look Again" }});
        return .{
            .title = "Device / Updates",
            .body = main_body,
            .sheet = if (asks) .{ .over = main_body, .content = self.password.content(b.frame) } else null,
            .modal = if (self.question) |*question| b.dialog(question) else null,
            .hints = if (asks) self.password.hints() else .of(switch (self.stage) {
                .fetching, .counting, .installing, .elsewhere => &.{back},
                .start, .failed => &.{ .{ .key = "Ent", .action = "Look" }, back },
                .ready => if (self.total == 0) &.{ .{ .key = "Ent", .action = if (self.is_old) "Try Again" else "Look Again" }, back } else &.{ .{ .key = "F/X", .action = "Move" }, .{ .key = "Ent", .action = if (self.list.selected == 0) "Update All" else "Update" }, back },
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

/// Whether some text of the frame has this in it.
fn shows(updates: *const Updates, wanted: []const u8) bool {
    const theme = kit.BuiltInTheme.default.load();
    var ui: kit.Ui = .begin(&test_canvas, .{ .theme = &theme, .status = .{} });
    kit.ui.build(&ui, updates);
    for (0..ui.count) |index| switch (ui.element(@intCast(index)).content) {
        .text => |text| if (std.mem.indexOf(u8, text, wanted) != null) return true,
        else => {},
    };
    return false;
}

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
        \\  "-s upgrade") [ -e held ] && printf 'The following packages have been kept back:\n  linux-image-sample\n0 upgraded, 0 newly installed, 0 to remove and 1 not upgraded.\n'; [ -e installed ] || { printf 'NOTE\nInst libc6 [2.41-12] (2.41-13 Debian [arm64])\nInst --yes [1]\n'; [ -e curl ] || printf 'Inst curl [8] (9 Debian [arm64])\n'; echo 'Conf libc6'; };;
        \\  update*) echo 'dlstatus:1:50.0:Retrieving'
        \\    if [ -e offline ]; then printf 'E: Failed to fetch https://example.org/InRelease\nE: Some index files failed to download. They have been ignored, or old ones used instead.\n' >&2; exit 100; fi;;
        \\  "install --only-upgrade"*" curl") touch curl;;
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

    // A row of its own updates one package, and the others stay.
    for (0..2) |_| _ = updates.handleKey(.{ .key = .{ .character = 'x' }, .down = true });
    _ = updates.handleKey(enter);
    try std.testing.expectEqualStrings("Update curl? Connect the charger.", updates.question_text.get());
    _ = updates.handleKey(.{ .key = .{ .character = 'c' }, .down = true });
    _ = updates.handleKey(enter);
    try pass(updates);
    try std.testing.expectEqual(1, updates.total);
    try std.testing.expectEqualStrings("libc6", updates.names[0].get());
    try std.testing.expectEqual(0, updates.list.selected);

    // The first row is Update All. Enter in the question alone says no.
    _ = updates.handleKey(enter);
    _ = updates.handleKey(enter);
    try std.testing.expectEqual(Stage.ready, updates.stage);
    try std.testing.expectEqual(null, updates.chosen);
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

    // Nothing is newer in the old lists, which says nothing about today. Enter looks again.
    try directory.dir.writeFile(io, .{ .sub_path = "offline", .data = "" });
    _ = updates.handleKey(enter);
    try pass(updates);
    try std.testing.expect(updates.stage == .ready and updates.total == 0 and updates.is_old);
    kit.ui.draw(updates, &test_canvas, .{ .theme = &theme, .status = .{} });
    // What the old lists have can still be installed, and R looks again.
    try directory.dir.deleteFile(io, "installed");
    _ = updates.handleKey(enter);
    try pass(updates);
    try std.testing.expect(updates.total == 1 and updates.is_old);
    kit.ui.draw(updates, &test_canvas, .{ .theme = &theme, .status = .{} });
    for (confirm) |event| _ = updates.handleKey(event);
    try pass(updates);
    try std.testing.expect(updates.total == 0 and updates.is_old);
    try directory.dir.deleteFile(io, "installed");
    try directory.dir.deleteFile(io, "offline");
    _ = updates.handleKey(enter);
    try pass(updates);
    try std.testing.expect(updates.total == 1 and !updates.is_old);
    // R looks again with new lists too: what is newer can have come since. A package that apt holds back isn't up to date.
    const retry: kit.KeyEvent = .{ .key = .{ .character = 'r' }, .down = true };
    try directory.dir.writeFile(io, .{ .sub_path = "held", .data = "" });
    _ = updates.handleKey(retry);
    try std.testing.expectEqual(Stage.fetching, updates.stage);
    try pass(updates);
    try std.testing.expect(updates.stage == .ready and updates.total == 1 and updates.held == 1);
    kit.ui.draw(updates, &test_canvas, .{ .theme = &theme, .status = .{} });
    for (confirm) |event| _ = updates.handleKey(event);
    try pass(updates);
    try std.testing.expect(updates.total == 0 and updates.held == 1);
    try std.testing.expectEqualStrings("linux-image-sample", updates.held_names.get());
    try std.testing.expect(shows(updates, "1 update is held back.") and !shows(updates, "Everything is up to date."));
    try directory.dir.deleteFile(io, "held");
    _ = updates.handleKey(retry);
    try pass(updates);
    try std.testing.expect(updates.held == 0 and shows(updates, "Everything is up to date."));
}

test "what apt holds back is counted, and named as far as it fits" {
    const said_text =
        \\Reading package lists...
        \\The following packages have been kept back:
        \\  libsample2 linux-image-sample
        \\  --yes a-package-with-a-long-name-that-has-no-room-here-any-more
        \\The following packages will be upgraded:
        \\  curl
        \\1 upgraded, 0 newly installed, 0 to remove and 13 not upgraded.
        \\Inst curl [8] (9 Debian [arm64])
        \\
    ;
    test_updates = .{ .stage = .counting };
    test_updates.takeNames(said_text);
    try std.testing.expect(test_updates.total == 1 and test_updates.held == 13);
    try std.testing.expectEqualStrings("libsample2, linux-image-sample", test_updates.held_names.get());
    try std.testing.expect(shows(&test_updates, "1 Update, 13 Held Back"));
    test_updates.takeNames("0 upgraded, 0 newly installed, 0 to remove and 0 not upgraded.\n");
    try std.testing.expect(test_updates.held == 0 and test_updates.held_names.length == 0);
}

test "more updates than the list holds are counted, and it says how many it shows" {
    var text: [16 * 1024]u8 = undefined;
    var writer: std.Io.Writer = .fixed(&text);
    for (0..max_listed + 5) |number| try writer.print("Inst package-{d} [1]\n", .{number});
    test_updates = .{ .stage = .counting, .is_old = true };
    test_updates.takeNames(writer.buffered());
    try std.testing.expectEqual(max_listed + 5, test_updates.total);
    try std.testing.expectEqual(max_listed + 1, test_updates.rows());
    try std.testing.expectEqualStrings("package-199", test_updates.names[max_listed - 1].get());
    const theme = kit.BuiltInTheme.default.load();
    kit.ui.draw(&test_updates, &test_canvas, .{ .theme = &theme, .status = .{} });
    try std.testing.expect(kit.mono.measure(old_text) <= kit.width - 16);
}

test "without the device the real sudo and apt never start, and the page says why" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var buffer: [std.fs.max_path_bytes]u8 = undefined;
    // With the commands of the device, which a test and an emulator must not run.
    test_updates = .{ .io = io, .is_sample = false, .path = buffer[0..try directory.dir.realPathFile(io, ".", &buffer)] };
    test_updates.open();
    defer test_updates.close();
    _ = test_updates.handleKey(enter);
    try std.testing.expectEqual(Stage.failed, test_updates.stage);
    try std.testing.expectEqualStrings("This needs the device.", test_updates.message.get());
    try std.testing.expect(!test_updates.isRunning());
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
