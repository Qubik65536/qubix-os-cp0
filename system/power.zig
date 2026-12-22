//! Turning the device off and restarting it, from P on Home and in All Apps. Linux does the work: it asks Qubix OS to
//! end, which lets the open apps save and quit first, and then it writes everything to the card.

const std = @import("std");
const kit = @import("kit");

/// How often to look whether Linux has agreed.
const step_ms = 100;
/// Linux answers at once, and stops the device by itself after that.
const answer_ms = 10_000;
/// When the device is still on so long after the answer, something is wrong.
const patience_ms = 60_000;

const Choice = enum {
    turn_off,
    restart,

    fn label(self: Choice) []const u8 {
        return switch (self) {
            .turn_off => "Turn Off",
            .restart => "Restart",
        };
    }

    fn command(self: Choice) []const u8 {
        return switch (self) {
            .turn_off => "poweroff",
            .restart => "reboot",
        };
    }
};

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
    job: ?kit.Job = null,
    output: [256]u8 = undefined,
    waited_ms: u32 = 0,
    problem: kit.Text(120) = .{},

    /// Whether it has the screen and the keys.
    pub fn isOpen(self: *const Power) bool {
        return self.stage != .closed;
    }

    /// Whether the device or Qubix OS ends now. Then it is shown over everything.
    pub fn isEnding(self: *const Power) bool {
        return self.stage == .leaving or self.stage == .closing;
    }

    pub fn open(self: *Power) void {
        self.menu.selected = 0;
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

    fn fail(self: *Power, problem: []const u8) void {
        self.job = null;
        self.problem.set(problem);
        self.stage = .failed;
    }

    fn go(self: *Power) void {
        const program = self.program orelse return self.fail("The emulator doesn't do that.");
        self.stage = .leaving;
        self.waited_ms = 0;
        self.job = .init(self.io, &self.output);
        _ = self.job.?.startWith(&.{ program, "--no-ask-password", self.choice.command() }, null, answer_ms);
    }

    fn choose(self: *Power) void {
        self.choice = @fromBackingInt(@as(@typeInfo(Choice).@"enum".tag_type, @intCast(self.menu.selected)));
        if (self.program == null or !kit.apt.isChanging(self.io, self.processes)) return self.go();
        self.question = .init(.{
            .message = "Packages are being installed. Stopping now can break the system.",
            .confirm_label = self.choice.label(),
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
                const reason = job.reason();
                return self.fail(if (job.outcome == .exited and reason.len > 0) reason else "Linux didn't answer.");
            }
            self.job = null;
        }
        if (self.waited_ms >= patience_ms) self.fail("The device is still on.");
    }

    pub fn view(self: *const Power, b: kit.Builder) kit.Screen {
        const words: [3][]const u8 = switch (self.stage) {
            .leaving => switch (self.choice) {
                .turn_off => .{ "Turning Off", "Apps save and close, and everything is written to the card.", "Wait 15 seconds. Then slide the power switch off." },
                .restart => .{ "Restarting", "Apps save and close, and everything is written to the card.", "Leave the power switch on." },
            },
            .closing => .{ "Closing Apps", "Qubix OS ends, and its apps save and close.", "Is the device turning off? Wait 15 seconds before you slide the power switch." },
            .failed => .{ self.problem.get(), "Settings can do it too, under Power.", "" },
            .closed, .menu, .asking => .{ "", "", "" },
        };
        return .{
            .title = "Power",
            .body = switch (self.stage) {
                .closed, .menu, .asking => b.column(.{
                    b.menu(&self.menu, &.{ Choice.turn_off.label(), Choice.restart.label() }).fillWidth(),
                    b.text("Apps save and close first. Do this before you slide the power switch off.").wrap().paddingX(.small),
                }).gap(.medium),
                else => b.column(.{
                    b.text(words[0]).wrap().color(.highlight),
                    b.text(words[1]).wrap().color(.name),
                    b.text(words[2]).wrap(),
                }).gap(.medium).padding(.medium).grow(),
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
    power.open();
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
    power.open();
    press(&power, .enter);
    try std.testing.expectEqual(Choice.turn_off, power.choice);
    try settle(&power);
    try std.testing.expect(power.stage == .failed);

    // The emulator never touches the computer.
    power.stage = .closed;
    power.program = null;
    power.open();
    press(&power, .enter);
    try std.testing.expect(power.stage == .failed and power.job == null);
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
    power.open();
    press(&power, .enter);
    try std.testing.expect(power.stage == .asking);
    press(&power, .enter);
    try std.testing.expect(!power.isOpen());
}
