//! Turning the device off and restarting it, from P on Home and in All Apps. Linux does the work: it asks Qubix OS to
//! end, which lets the open apps save and quit first, and then it writes everything to the card.

const std = @import("std");
const kit = @import("kit");

/// How often to look whether Linux has agreed.
const step_ms = 100;
/// Linux answers at once, and stops the device by itself after that.
/// When the device is still on so long after the answer, something is wrong.
const patience_ms = kit.leaving.patience_ms;

const Choice = kit.leaving.Choice;

/// What to do after a request that failed, beside the reason.
const Next = enum {
    /// Settings can ask for a password, and Power can't.
    settings,
    /// Nor can Settings do it now, but `sudo` asks for the password in Terminal.
    terminal,
    /// Linux may still do it.
    wait,
    /// The last try is still on its way, or its count is still there.
    wait_for_count,
    try_again,
    none,

    fn text(self: Next) []const u8 {
        return switch (self) {
            .settings => "Settings can do it too, under Power.",
            // Exactly one line, so that the command has room below the longest reason.
            .terminal => "Save your work. In Terminal, type:",
            .wait => "Wait two minutes before you try again or write something new. Leave the power switch on.",
            .wait_for_count => "It takes two minutes at most.",
            .try_again => "Save your work, and try again.",
            .none => "This computer stays on.",
        };
    }

    /// What to type, on a line of its own, so that it isn't broken in two.
    fn command(self: Next, choice: Choice) []const u8 {
        if (self != .terminal) return "";
        return switch (choice) {
            .turn_off => "sudo poweroff",
            .restart => "sudo reboot",
        };
    }
};

/// When the power switch may be used, as the guides say it. The red light shows that the card is read or written.
const when_off = "Leave the power switch on until the screen is dark and the left red light is off.";

fn labelOf(choice: Choice) []const u8 {
    return switch (choice) {
        .turn_off => "Turn Off",
        .restart => "Restart",
    };
}

const menu_hints = [_]kit.widgets.Hint{
    .{ .key = "F/X", .action = "Move" },
    .{ .key = "Ent", .action = "Choose" },
    .{ .key = "Esc", .action = "Back" },
};

/// The job keeps pointers into this, so it must not move while it is open.
pub const Power = struct {
    io: std.Io,
    /// The program that asks Linux. The emulator has none: it must not turn the computer off.
    program: ?[]const u8 = "systemctl",
    /// Where Linux lists what runs.
    processes: []const u8 = "/proc",
    stage: enum {
        closed,
        menu,
        /// Packages are being installed. Whether to go on all the same.
        asking,
        /// Linux was asked, and the device goes off soon.
        leaving,
        failed,
        /// Someone else ends Qubix OS: Settings, a command, or the change to the stock launcher.
        closing,
    } = .closed,
    menu: kit.TabsState = .{ .vertical = true },
    question: kit.Confirmation = undefined,
    choice: Choice = .turn_off,
    /// The empty battery asked, and not the user.
    is_automatic: bool = false,
    /// The theme of the screen, which the count goes on with.
    theme: kit.BuiltInTheme = .default,
    /// The service that counts on has the screen for good: it is the last program that Linux ends.
    is_last: bool = false,
    /// How long Linux may take to answer. The tests are shorter.
    answer_ms: u32 = kit.leaving.answer_ms,
    service: [kit.leaving.Request.max_name]u8 = undefined,
    job: ?kit.Job = null,
    output: [256]u8 = undefined,
    waited_ms: u32 = 0,
    problem: kit.Text(120) = .{},
    next: Next = .none,

    /// Whether it has the screen and the keys.
    pub fn isOpen(self: *const Power) bool {
        return self.stage != .closed;
    }

    /// Whether the device or Qubix OS ends now. Then it is shown over everything.
    pub fn isEnding(self: *const Power) bool {
        return self.stage == .leaving or self.stage == .closing;
    }

    /// Whether it says why an empty battery turned nothing off. Nobody asked for that, so it has to be seen.
    pub fn isNews(self: *const Power) bool {
        return self.stage == .failed and self.is_automatic;
    }

    pub fn open(self: *Power, theme: kit.BuiltInTheme) void {
        self.menu.selected = 0;
        self.theme = theme;
        self.stage = .menu;
    }

    /// Holding Esc or Tab leaves the menu. What Linux does already goes on.
    pub fn dismiss(self: *Power) void {
        if (!self.isEnding()) self.stage = .closed;
    }

    /// Linux asks Qubix OS to end.
    pub fn stopping(self: *Power) void {
        if (self.stage != .leaving) self.stage = .closing;
    }

    /// The text may be in the job, so it is kept first.
    fn fail(self: *Power, problem: []const u8, next: Next) void {
        self.problem.setSentence(problem);
        self.next = next;
        self.job = null;
        self.stage = .failed;
    }

    fn go(self: *Power) void {
        const program = self.program orelse return self.fail("The emulator doesn't do that.", .none);
        self.stage = .leaving;
        self.waited_ms = 0;
        self.job = .init(self.io, &self.output);
        self.job.?.own_group = true;
        var request: kit.leaving.Request = .init(self.io, self.choice, self.theme);
        request.limit_ms = self.answer_ms;
        _ = self.job.?.startWith(&request.arguments(program, .{}, &self.service), null, request.patienceMs());
    }

    /// The battery is empty. The power goes soon in any case, so no question comes first, also not while packages are installed.
    /// Returns false when a request is on its way already, which Linux can still refuse.
    pub fn batteryEmpty(self: *Power, theme: kit.BuiltInTheme) bool {
        if (self.isEnding()) return false;
        self.theme = theme;
        self.choice = .turn_off;
        self.is_automatic = true;
        self.go();
        return true;
    }

    fn choose(self: *Power) void {
        self.is_automatic = false;
        self.choice = @fromBackingInt(@as(@typeInfo(Choice).@"enum".tag_type, @intCast(self.menu.selected)));
        // Two counts would take turns on the screen, and a systemd that is slow with the first is slow with the second too.
        if (self.program != null and kit.leaving.isUnderWay(self.io, self.processes)) return self.fail(kit.leaving.still_ending, .wait_for_count);
        if (self.program == null or !kit.apt.isChanging(self.io, self.processes)) return self.go();
        self.question = .init(.{
            .message = "Packages are being installed. Stopping now can break the system.",
            .confirm_label = labelOf(self.choice),
            .cancel_label = "Wait",
            .default_choice = .cancel,
        });
        self.stage = .asking;
    }

    /// Takes every key while it is open.
    pub fn handleKey(self: *Power, event: kit.KeyEvent) void {
        const is_press = event.phase() == .press;
        switch (self.stage) {
            .closed, .leaving, .closing => {},
            .menu => if (is_press and event.is(.esc)) {
                self.stage = .closed;
            } else if (is_press and event.is(.enter)) self.choose() else {
                _ = self.menu.handleKey(event, @typeInfo(Choice).@"enum".field_names.len);
            },
            .asking => switch (self.question.handleKey(event)) {
                .pending => {},
                .cancelled => self.stage = .closed,
                .confirmed => self.go(),
            },
            .failed => if (is_press and (event.is(.esc) or event.is(.enter))) {
                self.stage = .closed;
            },
        }
    }

    pub fn tickInterval(self: *const Power) ?u32 {
        return if (self.stage == .leaving) step_ms else null;
    }

    pub fn tick(self: *Power, elapsed_ms: u32) void {
        if (self.stage != .leaving) return;
        self.waited_ms +|= elapsed_ms;
        if (self.job) |*job| {
            if (!job.finished()) return;
            const is_agreed = job.outcome == .exited and job.code == 0;
            if (!is_agreed) {
                // If it goes on after all, Qubix OS is asked to end and says so.
                if (job.outcome == .timed_out or job.code == kit.leaving.no_answer) return self.fail(self.choice.unanswered(), .wait);
                const reason = job.reason();
                return self.fail(if (job.outcome == .exited and reason.len > 0) reason else "Linux refused, and didn't say why.", if (kit.front.isCounting(self.io)) .settings else .terminal);
            }
            self.job = null;
        }
        if (self.waited_ms >= patience_ms) self.fail(kit.leaving.still_on, .try_again);
    }

    fn advice(self: *const Power) []const u8 {
        const is_off = self.choice == .turn_off;
        if (self.is_last) return if (is_off) "The card is closing. " ++ when_off else "The card is closing. The device starts again by itself.";
        if (self.waited_ms >= kit.leaving.count_ms) return if (is_off) "It takes longer. " ++ when_off else "It takes longer than usual. Leave the power switch on.";
        return if (is_off) when_off else "The device starts again by itself. Leave the power switch on.";
    }

    /// The seconds that are left, large, with what to do. The bar moves too, so that nobody takes the device for frozen. When they are
    /// over, the seconds since then count up. No number says that the card is closed: only the dark screen and the red light do.
    fn viewCount(self: *const Power, b: kit.Builder) kit.Screen {
        const seconds = kit.leaving.secondsLeft(self.waited_ms);
        const most = kit.leaving.secondsLeft(0);
        const over = (self.waited_ms -| kit.leaving.count_ms) / 1000 + 1;
        const is_off = self.choice == .turn_off;
        // Without a title bar: the service that counts on doesn't know the battery or Wi-Fi.
        return .{
            .body = b.column(.{
                b.text(if (is_off) "Turning Off" else "Restarting").color(.highlight),
                b.text("Apps save and close, and everything is written to the card.").wrap().color(.name),
                b.row(.{
                    // Whoever draws last can't count on, and a number that stands still looks like a device that hangs.
                    if (self.is_last) null else if (seconds > 0) b.textf("{d}", .{seconds}).font(.clock).color(.highlight).width(40) else b.row(.{
                        // The font of the clock only has digits.
                        b.text("+").color(.highlight),
                        b.textf("{d}", .{over}).font(.clock).color(.highlight),
                    }).alignment(.center).gap(.small),
                    b.progress(if (self.is_last) 100 else @intCast((most - seconds) * 100 / most), .{}).grow(),
                }).alignment(.center).gap(.medium),
                b.text(self.advice()).wrap(),
            }).gap(.medium).padding(.large).justify(.center).grow(),
        };
    }

    pub fn view(self: *const Power, b: kit.Builder) kit.Screen {
        if (self.stage == .leaving) return self.viewCount(b);
        const words: [3][]const u8 = switch (self.stage) {
            .closing => .{ "Closing Apps", "Qubix OS ends, and its apps save and close.", "Is the device turning off? " ++ when_off },
            .failed => .{ self.problem.get(), self.next.text(), self.next.command(self.choice) },
            .leaving, .closed, .menu, .asking => .{ "", "", "" },
        };
        return .{
            .title = "Power",
            .body = switch (self.stage) {
                .closed, .menu, .asking => b.column(.{
                    b.menu(&self.menu, &.{ labelOf(.turn_off), labelOf(.restart) }).fillWidth(),
                    b.text("Apps save and close first. Do this before you slide the power switch off.").wrap().paddingX(.small),
                }).gap(.medium),
                else => b.column(.{
                    b.text(words[0]).wrap().color(.highlight),
                    b.column(.{
                        b.text(words[1]).wrap().color(.name),
                        b.text(words[2]).wrap(),
                    }).gap(if (self.stage == .failed) .none else .medium),
                    // A reason can take seven lines, and what to do has to fit below it.
                }).gap(if (self.stage == .failed) .small else .medium).padding(.medium).grow(),
            },
            .hints = switch (self.stage) {
                .menu => .of(&menu_hints),
                .failed => .of(&.{.{ .key = "Esc", .action = "Back" }}),
                else => .{},
            },
            .modal = if (self.stage == .asking) b.dialog(&self.question) else null,
        };
    }
};

fn press(power: *Power, named: kit.NamedKey) void {
    power.handleKey(.{ .key = .{ .named = named }, .down = true });
    power.handleKey(.{ .key = .{ .named = named }, .down = false });
}

fn settle(power: *Power) !void {
    for (0..2000) |_| {
        if (power.stage != .leaving or power.job == null) return;
        power.tick(1);
        try std.testing.io.sleep(.fromMilliseconds(2), .awake);
    }
    return error.StillBusy;
}

test "the menu turns off or restarts, says why it can't, and gives up waiting" {
    if (@import("builtin").os.tag == .windows) return error.SkipZigTest;
    var power: Power = .{ .io = std.testing.io, .program = "true", .processes = "/nowhere" };
    power.open(.default);
    press(&power, .down);
    press(&power, .enter);
    try std.testing.expectEqual(Choice.restart, power.choice);
    try settle(&power);
    try std.testing.expect(power.isEnding());
    // No key ends it, but time does.
    press(&power, .esc);
    try std.testing.expect(power.isEnding());
    power.tick(patience_ms);
    try std.testing.expect(power.stage == .failed);
    press(&power, .esc);
    try std.testing.expect(!power.isOpen());

    power.program = "false";
    power.open(.default);
    press(&power, .enter);
    try std.testing.expectEqual(Choice.turn_off, power.choice);
    try settle(&power);
    try std.testing.expect(power.stage == .failed);

    // The emulator never touches the computer.
    power.stage = .closed;
    power.program = null;
    power.open(.default);
    press(&power, .enter);
    try std.testing.expect(power.stage == .failed and power.job == null);
}

test "the reason of a refusal shows, wherever Linux wrote it" {
    if (@import("builtin").os.tag == .windows) return error.SkipZigTest;
    const long: [116]u8 = @splat('x');
    const cases = .{
        .{ "echo 'Access denied' >&2; echo more >&2; exit 4", "Access denied" },
        .{ "echo 'A program holds it.'; exit 1", "A program holds it." },
        .{ "echo quiet; echo 'This counts.' >&2; exit 1", "This counts." },
        .{ "exit 1", "Linux refused, and didn't say why." },
        // Both are longer than there is room for, and the limit of the second is inside a character.
        .{ "echo 'One of the programs wants to keep running. This is a long sample reason for not being able to turn off the device at present.' >&2; exit 1", "One of the programs wants to keep running. This is a long sample reason for not being able to turn off the device at..." },
        .{ "echo '" ++ long ++ "\u{e9}\u{e9}\u{e9}' >&2; exit 1", long ++ "..." },
    };
    inline for (cases) |case| {
        var systemctl: kit.leaving.StandIn = try .init("  *poweroff | *reboot) " ++ case[0] ++ ";;");
        defer systemctl.deinit();
        for (std.enums.values(Choice)) |choice| {
            var power: Power = .{ .io = std.testing.io, .program = systemctl.program(), .processes = "/nowhere" };
            power.open(.default);
            power.menu.selected = @backingInt(choice);
            press(&power, .enter);
            try settle(&power);
            try std.testing.expect(power.stage == .failed);
            try std.testing.expectEqual(choice, power.choice);
            try std.testing.expectEqualStrings(case[1], power.problem.get());
        }
    }
}

test "each reason comes with the step that fits it" {
    const io = std.testing.io;
    var power: Power = .{ .io = io, .program = null };
    power.open(.default);
    press(&power, .enter);
    try std.testing.expect(power.stage == .failed and power.next == .none);
    if (@import("builtin").os.tag == .windows) return;
    var environment: std.process.Environ.Map = .init(std.testing.allocator);
    defer environment.deinit();
    // Settings can't do it when it can't tell its choices apart, and would only send the user back here.
    inline for (.{
        .{ "  *poweroff) echo no >&2; exit 1;;", true, .settings },
        .{ "  *poweroff) echo no >&2; exit 1;;", false, .terminal },
        .{ "  *poweroff) exit 124;;", true, .wait },
    }) |case| {
        var systemctl: kit.leaving.StandIn = try .init(case[0]);
        defer systemctl.deinit();
        var buffer: [std.fs.max_path_bytes]u8 = undefined;
        try environment.put("XDG_RUNTIME_DIR", buffer[0..try systemctl.directory.dir.realPath(io, &buffer)]);
        if (case[1]) try kit.front.begin(io, &environment);
        defer kit.front.finish(io);
        power = .{ .io = io, .program = systemctl.program(), .processes = "/nowhere" };
        power.open(.default);
        press(&power, .enter);
        try settle(&power);
        try std.testing.expect(power.stage == .failed);
        try std.testing.expectEqual(@as(Next, case[2]), power.next);
    }
    for (std.enums.values(Choice), [_][]const u8{ "sudo poweroff", "sudo reboot" }) |choice, command| try std.testing.expectEqualStrings(command, Next.terminal.command(choice));
    try std.testing.expectEqualStrings("", Next.settings.command(.restart));
    // Linux agreed, and nothing happened.
    power = .{ .io = io, .stage = .leaving };
    power.tick(patience_ms);
    try std.testing.expect(power.stage == .failed and power.next == .try_again);
}

test "what to do shows whole under the longest reason" {
    const Frame = struct {
        const row_bytes = kit.width * 2;
        const line = 13 * row_bytes;
        var canvas: kit.Canvas = .{};
        var bytes: [kit.max_frame_size]u8 = undefined;

        /// The last line of text above the hints.
        fn lastLine(power: *const Power) *const [line]u8 {
            const theme = power.theme.load();
            kit.ui.draw(power, &canvas, .{ .theme = &theme, .status = .{} });
            canvas.encodeRgb565(bytes[0..canvas.frameSize()]);
            // The last row of the content, over the line of the hint bar.
            var row: usize = 151;
            while (std.mem.eql(u8, bytes[row * row_bytes ..][0 .. row_bytes - 2], bytes[row * row_bytes + 2 ..][0 .. row_bytes - 2])) row -= 1;
            return bytes[(row + 1) * row_bytes - line ..][0..line];
        }
    };
    // The first word of a line didn't fit on the one before. So two lines and the space after them take 39 bytes or more, and 120 bytes
    // are never more than seven lines.
    const reasons = [_][]const u8{
        "xxxxxxxxxxxxxxxxxxx xxxxxxxxxxxxxxxxxxx xxxxxxxxxxxxxxxxxxx xxxxxxxxxxxxxxxxxxx xxxxxxxxxxxxxxxxxxx xxxxxxxxxxxxxxxxxxx",
        "xxxxxxxxxxxxxxxxxx xxxxxxxxxxxxxxxxxxx xxxxxxxxxxxxxxxxxx xxxxxxxxxxxxxxxxxxx xxxxxxxxxxxxxxxxxx xxxxxxxxxxxxxxxxxxx",
        "a xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx a xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx a xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx",
        "\u{7535}\u{7535}\u{7535}\u{7535}\u{7535}\u{7535}\u{7535}\u{7535}\u{7535} \u{7535}\u{7535}\u{7535}\u{7535}\u{7535}\u{7535}\u{7535}\u{7535}\u{7535} \u{7535}\u{7535}\u{7535}\u{7535}\u{7535}\u{7535}\u{7535}\u{7535}\u{7535} \u{7535}\u{7535}\u{7535}\u{7535}\u{7535}\u{7535}\u{7535}\u{7535}\u{7535}",
        "xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx",
    };
    for ([_]kit.BuiltInTheme{ .default, .orange }) |theme| for ([_]Next{ .settings, .terminal }) |next| for (std.enums.values(Choice)) |choice| {
        var power: Power = .{ .io = std.testing.io, .theme = theme, .choice = choice };
        power.fail("Refused.", next);
        const shown = Frame.lastLine(&power).*;
        for (reasons) |reason| {
            power.fail(reason, next);
            try std.testing.expectEqualSlices(u8, &shown, Frame.lastLine(&power));
        }
        // Two words in turn that are just too long for one line.
        for (1..37) |first| {
            var words: [7 * 38]u8 = @splat('x');
            var end: usize = 0;
            for (0..7) |index| {
                end += if (index % 2 == 0) first else 37 - first;
                words[end] = ' ';
                end += 1;
            }
            power.fail(words[0..end -| 1], next);
            try std.testing.expectEqualSlices(u8, &shown, Frame.lastLine(&power));
        }
    };
}

test "a new try waits until the count of the last one has gone" {
    if (@import("builtin").os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    var systemctl: kit.leaving.StandIn = try .init("  *poweroff | *reboot) exit 0;;");
    defer systemctl.deinit();
    const folder = &systemctl.directory.dir;
    try folder.createDirPath(io, "proc/7");
    try folder.writeFile(io, .{ .sub_path = "proc/7/cmdline", .data = "/usr/lib/qubix/qubix-system\x00--leaving\x00off-default-7\x00" });
    var buffer: [std.fs.max_path_bytes]u8 = undefined;
    var power: Power = .{ .io = io, .program = systemctl.program(), .processes = buffer[0..try folder.realPathFile(io, "proc", &buffer)] };
    for (std.enums.values(Choice)) |choice| {
        power.open(.default);
        power.menu.selected = @backingInt(choice);
        press(&power, .enter);
        try std.testing.expect(power.stage == .failed and power.job == null);
        try std.testing.expectEqualStrings(kit.leaving.still_ending, power.problem.get());
        press(&power, .esc);
        try std.testing.expect(!power.isOpen());
    }
    try std.testing.expectEqualStrings("", systemctl.asked());
    // Nor does it start beside a request of Settings whose count didn't come.
    var name: [kit.leaving.Request.max_name]u8 = undefined;
    const other = kit.leaving.Request.init(io, .restart, .default).arguments("systemctl", .{}, &name);
    const list = try std.mem.join(std.testing.allocator, "\x00", &other);
    defer std.testing.allocator.free(list);
    try folder.writeFile(io, .{ .sub_path = "proc/7/cmdline", .data = list });
    power.open(.default);
    press(&power, .enter);
    try std.testing.expect(power.stage == .failed and power.job == null);
    press(&power, .esc);
    try std.testing.expectEqualStrings("", systemctl.asked());
    // Then it goes on as always.
    try folder.deleteFile(io, "proc/7/cmdline");
    power.open(.default);
    press(&power, .enter);
    try settle(&power);
    try std.testing.expect(power.stage == .leaving and power.job == null);
}

test "a refusal that comes too late ends the count too" {
    if (@import("builtin").os.tag == .windows) return error.SkipZigTest;
    var systemctl: kit.leaving.StandIn = try .init("  *poweroff) sleep 20; exit 1;;\n  is-system-running) sleep 2; echo running;;\n  *--no-block*) sleep 2;;");
    defer systemctl.deinit();
    var power: Power = .{ .io = std.testing.io, .program = systemctl.program(), .processes = "/nowhere", .answer_ms = 1000 };
    power.open(.default);
    press(&power, .enter);
    // Nor does the screen stand still for a systemd that is slow all the time.
    var longest: i64 = 0;
    for (0..1000) |_| {
        if (power.stage != .leaving) break;
        const before = std.Io.Clock.awake.now(std.testing.io).toMilliseconds();
        power.tick(5);
        longest = @max(longest, std.Io.Clock.awake.now(std.testing.io).toMilliseconds() - before);
        try std.testing.io.sleep(.fromMilliseconds(5), .awake);
    }
    try std.testing.expect(longest < 1000);
    try std.testing.expect(power.stage == .failed);
    try std.testing.expectEqualStrings("No answer. It may still turn off.", power.problem.get());
    try systemctl.waitForWord(".service\n");
    var name_buffer: [120]u8 = undefined;
    try systemctl.waitForWord(try std.fmt.bufPrint(&name_buffer, "stop {s}\n", .{std.mem.sliceTo(systemctl.asked()["start ".len..], '\n')}));
    const asked = systemctl.asked();
    const start = std.mem.indexOf(u8, asked, "start ").?;
    const stop = std.mem.indexOf(u8, asked, "stop ").?;
    try std.testing.expect(start < std.mem.indexOf(u8, asked, "poweroff\n").? and std.mem.indexOf(u8, asked, "poweroff\n").? < stop);
    // It is the same count.
    try std.testing.expectEqualStrings(std.mem.sliceTo(asked[start + "start ".len ..], '\n'), std.mem.sliceTo(asked[stop + "stop ".len ..], '\n'));
}

test "at no time does the count say that the power may go, only the dark screen and the red light do" {
    var power: Power = .{ .io = std.testing.io, .stage = .leaving, .choice = .turn_off };
    for ([_]bool{ false, true }) |is_last| {
        power.is_last = is_last;
        for (0..patience_ms / 1000 + 1) |second| {
            power.waited_ms = @intCast(second * 1000);
            try std.testing.expect(std.mem.endsWith(u8, power.advice(), "until the screen is dark and the left red light is off."));
        }
    }
}

test "the screen changes with every second, and not in between" {
    const Frame = struct {
        var canvas: kit.Canvas = .{};
        var now: [kit.max_frame_size]u8 = undefined;
        var before: [kit.max_frame_size]u8 = undefined;

        fn changes(power: *const Power) bool {
            const theme = power.theme.load();
            kit.ui.draw(power, &canvas, .{ .theme = &theme, .status = .{} });
            const size = canvas.frameSize();
            @memcpy(before[0..size], now[0..size]);
            canvas.encodeRgb565(now[0..size]);
            return !std.mem.eql(u8, now[0..size], before[0..size]);
        }
    };
    for ([_]Choice{ .turn_off, .restart }) |choice| {
        var power: Power = .{ .io = std.testing.io, .stage = .leaving, .choice = choice };
        _ = Frame.changes(&power);
        var second: u32 = 0;
        // It goes on when the device takes longer than usual.
        while (second < 2 * kit.leaving.count_ms / 1000) : (second += 1) {
            for (1..10) |_| {
                power.tick(step_ms);
                try std.testing.expect(!Frame.changes(&power));
            }
            power.tick(step_ms);
            try std.testing.expect(Frame.changes(&power));
        }
        // The program that draws last says something else.
        power.is_last = true;
        try std.testing.expect(Frame.changes(&power));
    }
}

test "packages that are being installed are asked about, and Wait is selected" {
    if (@import("builtin").os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    var processes = std.testing.tmpDir(.{ .iterate = true });
    defer processes.cleanup();
    var buffer: [std.fs.max_path_bytes]u8 = undefined;
    const path = buffer[0..try processes.dir.realPathFile(io, ".", &buffer)];
    try processes.dir.createDirPath(io, "72");
    try processes.dir.writeFile(io, .{ .sub_path = "72/comm", .data = "dpkg\n" });
    var power: Power = .{ .io = io, .program = "true", .processes = path };
    power.open(.default);
    press(&power, .enter);
    try std.testing.expect(power.stage == .asking);
    press(&power, .enter);
    try std.testing.expect(!power.isOpen());
}
