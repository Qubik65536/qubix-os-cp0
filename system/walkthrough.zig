//! The walkthrough: what the system shows on its first launch, the tour that Home offers once,
//! and the file that remembers both.
//!
//! First launch greets with Light the cube, then teaches the five keys that setup needs. A
//! fresh image goes on to OS setup, which only simulates its changes so far. Any system then
//! goes Home, which offers the tour once:
//! Enter takes it, Esc declines. The tour starts with the other seven lessons, then the
//! examples. Search on Home replays the tour or the keyboard guide at any time.

const std = @import("std");
const kit = @import("kit");
const greeting = @import("greeting.zig");
const lessons = @import("lessons.zig");
const setups = @import("setup.zig");
const tours = @import("tour.zig");

const Practice = lessons.Practice;
const Typing = greeting.Typing;
const Tour = tours.Tour;

/// What the state file remembers, as lines of `key value`, like the settings file.
pub const State = struct {
    /// The greeting and the first five lessons were seen, or skipped.
    greeted: bool = false,
    /// Home offered the tour, and the offer was answered.
    tour_offered: bool = false,
    /// OS setup was applied: simulated so far.
    set_up: bool = false,

    const max_size = 256;

    pub fn parse(text: []const u8) State {
        var state: State = .{};
        var lines = std.mem.tokenizeAny(u8, text, "\r\n");
        while (lines.next()) |line| {
            var words = std.mem.tokenizeAny(u8, line, " \t");
            const key = words.next() orelse continue;
            const is_yes = std.mem.eql(u8, words.next() orelse "", "yes");
            if (std.mem.eql(u8, key, "greeted")) state.greeted = is_yes;
            if (std.mem.eql(u8, key, "tour-offered")) state.tour_offered = is_yes;
            if (std.mem.eql(u8, key, "os-setup")) state.set_up = is_yes;
        }
        return state;
    }

    pub fn format(self: State, buffer: *[max_size]u8) []const u8 {
        return std.fmt.bufPrint(buffer, "greeted {s}\ntour-offered {s}\nos-setup {s}\n", .{
            if (self.greeted) "yes" else "no",
            if (self.tour_offered) "yes" else "no",
            if (self.set_up) "yes" else "no",
        }) catch unreachable;
    }

    /// A missing file is a first launch. One that is there and can't be read whole is an error, and must stay as it is.
    pub fn load(io: std.Io, path: []const u8) !State {
        var buffer: [max_size + 1]u8 = undefined;
        const text = kit.paths.readFile(io, .cwd(), path, &buffer) catch |err| return if (err == error.FileNotFound) .{} else err;
        return if (text.len > max_size) error.FileTooBig else .parse(text);
    }

    /// Replaces the file in one step, so a failed save never leaves half a file.
    pub fn save(self: State, io: std.Io, path: []const u8) !void {
        var buffer: [max_size]u8 = undefined;
        try kit.paths.replaceFile(io, path, self.format(&buffer));
    }
};

/// Where the state file is: QUBIX_SETUP, or setup.conf beside the settings file. In the
/// emulator only QUBIX_SETUP counts, so a computer that runs it isn't taken for a new device.
pub fn statePath(environment: *const std.process.Environ.Map, settings_path: ?[]const u8, buffer: []u8) ?[]const u8 {
    if (environment.get("QUBIX_SETUP")) |chosen| if (chosen.len > 0) return chosen;
    if (kit.hardware.isEmulated(environment)) return null;
    const folder = std.fs.path.dirname(settings_path orelse return null) orelse return null;
    return std.fmt.bufPrint(buffer, "{s}/setup.conf", .{folder}) catch null;
}

/// Whether this is a fresh image: one that its maker marked with etc/qubix/fresh-image, under
/// QUBIX_LINUX_ROOT when it is set. Nothing else counts, so an existing system is never set up
/// again.
pub fn isFreshImage(io: std.Io, environment: *const std.process.Environ.Map) bool {
    var buffer: [512]u8 = undefined;
    const root = environment.get("QUBIX_LINUX_ROOT") orelse "";
    const path = std.fmt.bufPrint(&buffer, "{s}/etc/qubix/fresh-image", .{root}) catch return false;
    std.Io.Dir.cwd().access(io, path, .{}) catch return false;
    return true;
}

/// What the walkthrough asks of the system after a key.
pub const Command = enum {
    none,
    /// Home as it starts: the first page, the first tile, nothing over it.
    begin,
    /// The walkthrough is over, and the screens behind it show as they were.
    close,
    /// The walkthrough is over: Home as it starts.
    home,
    /// Open the app that the tour's list chose.
    open_app,
    /// An example is over: its apps with samples end.
    end_example,
    /// Put the setting that the example changed back as it was.
    put_back,
};

/// Where the lessons lead.
const Then = enum {
    /// After the first five: OS setup on a fresh image, Home otherwise.
    setup_or_home,
    /// The launcher tour's examples.
    tour,
    /// Back to the screen that was there before a replay.
    back,
    /// Back to the tour's summary.
    summary,
};

pub const Stage = union(enum) {
    typing: Typing,
    lessons: struct { practice: Practice, then: Then },
    setup: setups.Setup,
    /// The question over Home. Its focus is the answer that Enter gives.
    offer: kit.TabsState,
    tour,
};

const offer_answers = [_][]const u8{ "Tour", "Later" };

pub const Walkthrough = struct {
    stage: Stage,
    state: State = .{},
    tour: Tour = .start(),
    /// The state changed, and the system should write it.
    changed: bool = false,
    /// A fresh image, which OS setup configures.
    fresh_image: bool = false,
    /// OS setup as it starts, with what it asks of Linux and the places it lists.
    fresh_setup: setups.Setup = .{},

    fn needsSetup(self: *const Walkthrough) bool {
        return self.fresh_image and !self.state.set_up;
    }

    /// What the system shows when it starts, from the state file. Nothing once the greeting,
    /// any OS setup and the offer are behind.
    pub fn atLaunch(state: State, fresh_image: bool, fresh_setup: setups.Setup) ?Walkthrough {
        var walkthrough: Walkthrough = .{ .state = state, .fresh_image = fresh_image, .fresh_setup = fresh_setup, .stage = .tour };
        if (!state.greeted) {
            walkthrough.stage = .{ .typing = .{ .leave = if (walkthrough.needsSetup()) "Setup" else "Home" } };
        } else if (walkthrough.needsSetup()) {
            walkthrough.stage = .{ .setup = fresh_setup };
        } else if (!state.tour_offered) {
            walkthrough.stage = .{ .offer = .{} };
        } else return null;
        return walkthrough;
    }

    /// The keyboard guide again, all twelve lessons, from Home's search.
    pub fn keyboardGuide() Walkthrough {
        return .{ .stage = .{ .lessons = .{ .practice = .init(lessons.all), .then = .back } } };
    }

    /// The launcher tour again, from Home's search.
    pub fn launcherTour() Walkthrough {
        return .{ .stage = .{ .lessons = .{ .practice = .init(lessons.tour_lessons), .then = .tour } } };
    }

    /// Whether the system's own screens show: under the offer, and while an example runs.
    pub fn showsSystem(self: *const Walkthrough) bool {
        return switch (self.stage) {
            .offer => true,
            .tour => self.tour.showsSystem(),
            else => false,
        };
    }

    /// Whether the walkthrough takes the keys, instead of the system's screens.
    pub fn takesKeys(self: *const Walkthrough) bool {
        return !(self.stage == .tour and self.tour.showsSystem());
    }

    /// Whether holding Tab locks. Not before the device is set up, and not in practice, where
    /// holds are practised.
    pub fn allowsLock(self: *const Walkthrough) bool {
        return switch (self.stage) {
            .typing => |typing| typing.beat != .opening,
            .lessons, .setup => false,
            .offer, .tour => true,
        };
    }

    fn beginTour(self: *Walkthrough) Command {
        self.tour = .start();
        self.stage = .tour;
        return .none;
    }

    fn afterLessons(self: *Walkthrough, then: Then) Command {
        switch (then) {
            .setup_or_home => {
                self.state.greeted = true;
                self.changed = true;
                if (self.needsSetup()) {
                    self.stage = .{ .setup = self.fresh_setup };
                    return .none;
                }
                return self.toHome();
            },
            .tour => return self.beginTour(),
            .back => return .close,
            .summary => {
                self.stage = .tour;
                self.tour.showSummary();
                return .none;
            },
        }
    }

    /// Home, with the tour's offer until it was answered.
    fn toHome(self: *Walkthrough) Command {
        if (self.state.tour_offered) return .home;
        self.stage = .{ .offer = .{} };
        return .begin;
    }

    fn afterTyping(self: *Walkthrough, typing: Typing, outcome: Typing.Outcome) Command {
        switch (typing.beat) {
            .opening => {
                if (outcome == .done) {
                    self.stage = .{ .lessons = .{ .practice = .init(lessons.first_five), .then = .setup_or_home } };
                    return .none;
                }
                return self.afterLessons(.setup_or_home);
            },
            .halfway => {
                self.stage = .tour;
                if (outcome == .leave) {
                    self.tour.showSummary();
                    return .none;
                }
                return self.fromTour(self.tour.afterHalfway());
            },
            .finale => {
                self.stage = .tour;
                self.tour.showSummary();
                return .none;
            },
        }
    }

    fn fromTour(self: *Walkthrough, command: tours.Command) Command {
        return switch (command) {
            .none, .resume_example => .none,
            .begin => .begin,
            .open_app => .open_app,
            .end_example => .end_example,
            .put_back => .put_back,
            .halfway, .finale => {
                self.stage = .{ .typing = .{ .beat = if (command == .halfway) .halfway else .finale, .leave = "End" } };
                return .end_example;
            },
            .leave => .home,
            .keyboard_guide => {
                self.stage = .{ .lessons = .{ .practice = .init(lessons.all), .then = .summary } };
                return .none;
            },
        };
    }

    fn answerOffer(self: *Walkthrough, take: bool) Command {
        self.state.tour_offered = true;
        self.changed = true;
        if (!take) return .close;
        self.stage = .{ .lessons = .{ .practice = .init(lessons.tour_lessons), .then = .tour } };
        return .none;
    }

    pub fn handleKey(self: *Walkthrough, event: kit.KeyEvent) Command {
        switch (self.stage) {
            .typing => |*typing| {
                const outcome = typing.handleKey(event);
                if (outcome != .none) return self.afterTyping(typing.*, outcome);
            },
            .lessons => |*shown| {
                const then = shown.then;
                if (shown.practice.handleKey(event) != .none) return self.afterLessons(then);
            },
            .setup => |*setup| if (setup.handleKey(event) == .finished) {
                // Restarting is simulated too: Home comes as after a restart.
                self.state.set_up = true;
                self.changed = true;
                return self.toHome();
            },
            .offer => |*focus| {
                if (!event.down) return .none;
                if (event.is(.enter)) return self.answerOffer(focus.selected == 0);
                if (event.is(.esc)) return self.answerOffer(false);
                _ = focus.handleKey(event, offer_answers.len);
            },
            .tour => return self.fromTour(self.tour.handleKey(event)),
        }
        return .none;
    }

    /// Esc or Tab, released before it counted as held. The system holds them back until then,
    /// so that the lessons can tell a tap from a hold.
    pub fn tapped(self: *Walkthrough, key: kit.NamedKey) Command {
        switch (self.stage) {
            .typing => |*typing| return self.afterTyping(typing.*, typing.tapped(key)),
            .lessons => |*shown| {
                const then = shown.then;
                if (shown.practice.tapped(key) != .none) return self.afterLessons(then);
                return .none;
            },
            .setup, .offer, .tour => return self.handleKey(.{ .key = .{ .named = key }, .down = true }),
        }
    }

    /// Esc or Tab went down or came up, which a lesson shows on its key.
    pub fn touched(self: *Walkthrough, key: kit.NamedKey, is_down: bool) void {
        if (self.stage == .lessons) self.stage.lessons.practice.touched(key, is_down);
    }

    /// A modifier went down or came up, which a lesson shows too.
    pub fn modifiersChanged(self: *Walkthrough, modifiers: kit.Modifiers) void {
        if (self.stage == .lessons) self.stage.lessons.practice.modifiersChanged(modifiers);
    }

    /// Esc or Tab, down long enough to count as held, where it doesn't go Home or lock.
    pub fn held(self: *Walkthrough, key: kit.NamedKey) void {
        if (self.stage == .lessons) self.stage.lessons.practice.held(key);
    }

    pub fn tick(self: *Walkthrough, elapsed_ms: u32) void {
        if (self.stage == .tour) self.tour.tick(elapsed_ms);
    }

    pub fn tickInterval(self: *const Walkthrough) ?u32 {
        return if (self.stage == .tour) self.tour.tickInterval() else null;
    }

    /// Esc on Home during an example opens the guide, as paused.
    pub fn pause(self: *Walkthrough) void {
        if (self.stage == .tour) self.tour.pause();
    }

    /// Fn+H during an example: How to.
    pub fn help(self: *Walkthrough) void {
        if (self.stage == .tour) _ = self.tour.handleKey(.{ .key = .{ .named = .help }, .down = true });
    }

    /// Looks at the system's screens during an example. Returns whether the guide opened.
    pub fn watch(self: *Walkthrough, facts: tours.Facts) bool {
        return self.stage == .tour and self.tour.watch(facts);
    }

    /// What shows over the system's screens: the offer, or the hints of an example.
    pub fn viewOver(self: *const Walkthrough, ui: *kit.Ui, facts: tours.Facts) void {
        if (facts.on_home) ui.pages(facts.page_count, facts.page);
        switch (self.stage) {
            .offer => |*focus| {
                ui.hints(&.{ .{ .key = "Ent", .action = "Tour" }, .{ .key = "Esc", .action = "Later" } });
                ui.dialog("Home is ready. Take the launcher tour? It has 7 key lessons and 24 examples.", &offer_answers, focus);
            },
            .tour => {
                // Fn+H opens the How to of the example.
                ui.ownHelp();
                if (facts.on_home or facts.in_search) {
                    var buffer: [2]kit.widgets.Hint = undefined;
                    ui.hints(self.tour.exerciseHints(facts, &buffer));
                }
            },
            else => {},
        }
    }

    pub fn view(self: *const Walkthrough, ui: *kit.Ui, thumbnail: ?*const tours.Thumbnail) void {
        switch (self.stage) {
            .typing => |*typing| typing.view(ui),
            .lessons => |*shown| shown.practice.view(ui),
            .setup => |*setup| setup.view(ui),
            .offer => {},
            .tour => self.tour.view(ui, thumbnail),
        }
    }
};

fn press(walkthrough: *Walkthrough, keys: []const u8) Command {
    var command: Command = .none;
    for (keys) |character| command = walkthrough.handleKey(switch (character) {
        '\n' => .{ .key = .{ .named = .enter }, .down = true },
        else => .{ .key = .{ .character = character }, .down = true },
    });
    return command;
}

test "the state file says what was seen, and keeps nothing it doesn't know" {
    try std.testing.expectEqual(State{}, State.parse(""));
    const state = State.parse("greeted yes\ntour-offered no\ncolour blue\n");
    try std.testing.expect(state.greeted and !state.tour_offered);
    var buffer: [State.max_size]u8 = undefined;
    try std.testing.expectEqualStrings("greeted yes\ntour-offered no\nos-setup no\n", state.format(&buffer));
}

test "the state file is saved and read again" {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var buffer: [1024]u8 = undefined;
    const length = try directory.dir.realPathFile(io, ".", &buffer);
    var path_buffer: [1100]u8 = undefined;
    const path = try std.fmt.bufPrint(&path_buffer, "{s}/qubix/setup.conf", .{buffer[0..length]});
    try std.testing.expectEqual(State{}, try State.load(io, path));
    try (State{ .greeted = true }).save(io, path);
    try std.testing.expectEqual(State{ .greeted = true }, try State.load(io, path));
    // A device that was set up isn't taken for a new one when its file can't be read.
    try directory.dir.writeFile(io, .{ .sub_path = "qubix/setup.conf", .data = "greeted yes\n#" ++ @as([State.max_size]u8, @splat('x')) });
    try std.testing.expectError(error.FileTooBig, State.load(io, path));
    try directory.dir.deleteFile(io, "qubix/setup.conf");
    try directory.dir.createDirPath(io, "qubix/setup.conf");
    if (State.load(io, path)) |_| return error.TestUnexpectedResult else |_| {}
}

test "pipes in the places of the files that the start reads hold nothing up, and stay" {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var buffers: [3][128]u8 = undefined;
    var files: [3][]const u8 = undefined;
    for (&files, &buffers, [_][]const u8{ "setup.conf", "home.conf", "iw-scan.txt" }) |*file, *buffer, name| file.* = try std.fmt.bufPrint(buffer, ".zig-cache/tmp/{s}/{s}", .{ directory.sub_path, name });
    var pipes: kit.paths.TestPipes = try .make(io, &files);
    const state = State.load(io, files[0]);
    const order = @import("layout.zig").load(io, files[1], &.{});
    const scan = @import("wifi.zig").readFile(io, files[2]);
    try pipes.expectNoWait();
    try std.testing.expectError(error.NotAFile, state);
    try std.testing.expectError(error.NotAFile, order);
    try std.testing.expectError(error.NotAFile, scan);
}

test "the state file is beside the settings, and the emulator needs QUBIX_SETUP" {
    var environment: std.process.Environ.Map = .init(std.testing.allocator);
    defer environment.deinit();
    var buffer: [256]u8 = undefined;
    try std.testing.expectEqualStrings("/home/me/.config/qubix/setup.conf", statePath(&environment, "/home/me/.config/qubix/settings.conf", &buffer).?);
    // Ours, and the stock one.
    for ([_][]const u8{ "QUBIX_FRAMEBUFFER", "CARDPUTER_FB" }) |name| {
        try environment.put(name, "frame");
        try std.testing.expect(statePath(&environment, "/home/me/.config/qubix/settings.conf", &buffer) == null);
        _ = environment.swapRemove(name);
    }
    try environment.put("QUBIX_FRAMEBUFFER", "frame");
    try environment.put("QUBIX_SETUP", "/tmp/setup.conf");
    try std.testing.expectEqualStrings("/tmp/setup.conf", statePath(&environment, null, &buffer).?);
}

test "first launch: hi, the five lessons skipped with 0, then Home offers the tour" {
    var walkthrough = Walkthrough.atLaunch(.{}, false, .{}).?;
    try std.testing.expectEqual(.none, press(&walkthrough, "hi\n"));
    try std.testing.expect(walkthrough.stage == .lessons);
    try std.testing.expectEqual(.begin, press(&walkthrough, "0"));
    try std.testing.expect(walkthrough.state.greeted and walkthrough.changed);
    try std.testing.expect(walkthrough.showsSystem());
    // Esc declines, and the offer is not made again.
    try std.testing.expectEqual(.close, walkthrough.tapped(.esc));
    try std.testing.expect(walkthrough.state.tour_offered);
    try std.testing.expect(Walkthrough.atLaunch(walkthrough.state, false, .{}) == null);
}

test "esc in the opening skips the greeting and the lessons, tab only the greeting" {
    var skipped = Walkthrough.atLaunch(.{}, false, .{}).?;
    try std.testing.expectEqual(.begin, skipped.tapped(.esc));
    try std.testing.expect(skipped.stage == .offer);
    var greeted = Walkthrough.atLaunch(.{}, false, .{}).?;
    try std.testing.expectEqual(.none, greeted.tapped(.tab));
    try std.testing.expect(greeted.stage == .lessons);
}

test "the offer leads to the seven other lessons, then the first example" {
    var walkthrough = Walkthrough.atLaunch(.{ .greeted = true }, false, .{}).?;
    try std.testing.expectEqual(.none, press(&walkthrough, "\n"));
    try std.testing.expectEqual(lessons.essentials, walkthrough.stage.lessons.practice.lesson);
    try std.testing.expectEqual(.none, press(&walkthrough, "0"));
    try std.testing.expect(walkthrough.stage == .tour and walkthrough.takesKeys());
    try std.testing.expectEqual(.begin, press(&walkthrough, "\n"));
    try std.testing.expect(walkthrough.showsSystem() and !walkthrough.takesKeys());
    try std.testing.expect(walkthrough.watch(.{ .page = 1 }));
    try std.testing.expect(walkthrough.takesKeys());
}

test "the keyboard guide replayed returns to where it was opened" {
    var walkthrough = Walkthrough.keyboardGuide();
    try std.testing.expectEqual(0, walkthrough.stage.lessons.practice.lesson);
    try std.testing.expectEqual(.close, press(&walkthrough, "0"));
}

test "a fresh image goes from the lessons to OS setup, and then to Home's offer" {
    var walkthrough = Walkthrough.atLaunch(.{}, true, .{}).?;
    try std.testing.expectEqualStrings("Setup", walkthrough.stage.typing.leave);
    _ = walkthrough.tapped(.esc);
    try std.testing.expect(walkthrough.stage == .setup);
    try std.testing.expect(!walkthrough.allowsLock());
    // A restart in the middle of setup comes back to it, and after setup it is done.
    try std.testing.expect(Walkthrough.atLaunch(walkthrough.state, true, .{}).?.stage == .setup);
    walkthrough.stage.setup.screen = .done;
    try std.testing.expectEqual(.begin, press(&walkthrough, "\n"));
    try std.testing.expect(walkthrough.state.set_up and walkthrough.stage == .offer);
    try std.testing.expect(Walkthrough.atLaunch(walkthrough.state, true, .{}).?.stage == .offer);
}
