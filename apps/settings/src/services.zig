//! What Linux keeps itself: the clock's settings, the cable network and ADB. Settings asks for them when it
//! opens a group that shows one, and changes them through change.zig.

const builtin = @import("builtin");
const std = @import("std");
const kit = @import("kit");
const changes = @import("change.zig");

const read_ms = 5000;
const poll_ms = 100;

/// The cable network. Without a cable it can't be switched.
pub const Ethernet = enum { missing, off, no_cable, on };

pub const State = struct {
    /// Whether the clock follows the network, or null when nobody has said.
    network_time: ?bool = null,
    is_synced: bool = false,
    zone: kit.Text(64) = .{},
    ethernet: Ethernet = .missing,
    /// Linux's name for the cable network, such as eth0.
    ethernet_name: kit.Text(16) = .{},
    /// Null without ADB.
    adb: ?bool = null,
    /// A second service starts ADB again when the cable comes back.
    has_adb_watcher: bool = false,
    /// Whether the device starts with Qubix. Null when Qubix isn't installed as a package.
    starts_qubix: ?bool = null,

    /// Reads "NTP=yes" and the like, as timedatectl show prints them.
    fn takeClock(self: *State, text: []const u8) void {
        self.network_time = null;
        var lines = std.mem.tokenizeScalar(u8, text, '\n');
        while (lines.next()) |line| {
            const equals = std.mem.indexOfScalar(u8, line, '=') orelse continue;
            const name = line[0..equals];
            const value = line[equals + 1 ..];
            if (std.mem.eql(u8, name, "NTP")) self.network_time = std.mem.eql(u8, value, "yes");
            if (std.mem.eql(u8, name, "NTPSynchronized")) self.is_synced = std.mem.eql(u8, value, "yes");
            if (std.mem.eql(u8, name, "Timezone")) self.zone.set(value);
        }
    }

    /// Reads "eth0:ethernet:connected", as nmcli lists the devices.
    fn takeNetwork(self: *State, text: []const u8) void {
        self.ethernet = .missing;
        var lines = std.mem.tokenizeScalar(u8, text, '\n');
        while (lines.next()) |line| {
            var fields = std.mem.splitScalar(u8, line, ':');
            const name = fields.first();
            if (!std.mem.eql(u8, fields.next() orelse continue, "ethernet")) continue;
            const state = fields.next() orelse continue;
            // ADB's own network over USB is no Ethernet port.
            if (std.mem.startsWith(u8, name, "usb") or std.mem.eql(u8, state, "unmanaged")) continue;
            self.ethernet_name.set(name);
            self.ethernet = if (std.mem.startsWith(u8, state, "connect")) .on else if (std.mem.eql(u8, state, "unavailable")) .no_cable else .off;
            if (self.ethernet == .on) return;
        }
    }

    /// Reads the services of ADB, a block of lines for each, as systemctl show prints them.
    fn takeAdb(self: *State, text: []const u8) void {
        self.adb = null;
        self.has_adb_watcher = false;
        var blocks = std.mem.splitSequence(u8, text, "\n\n");
        while (blocks.next()) |block| {
            if (std.mem.indexOf(u8, block, "LoadState=loaded") == null) continue;
            if (std.mem.indexOf(u8, block, "Id=adbd.service") != null) {
                self.adb = std.mem.indexOf(u8, block, "ActiveState=active") != null or std.mem.indexOf(u8, block, "ActiveState=activating") != null;
            } else self.has_adb_watcher = true;
        }
    }
};

/// Reads "Next Boot  Qubix", as qubix launcher status prints it. An older command writes "Next boot".
fn startsQubix(text: []const u8) ?bool {
    var lines = std.mem.tokenizeScalar(u8, text, '\n');
    while (lines.next()) |line| {
        const name = std.mem.cutPrefix(u8, line, "Next Boot") orelse std.mem.cutPrefix(u8, line, "Next boot") orelse continue;
        return std.mem.eql(u8, std.mem.trim(u8, name, " "), "Qubix");
    }
    return null;
}

pub const Wanted = union(enum) {
    network_time: bool,
    ethernet: bool,
    adb: bool,
    zone: []const u8,
    /// Such as "2026-12-22 14:05:00".
    time: []const u8,
    starts_qubix: bool,
    stock_launcher,
    /// With the theme that the count of the seconds goes on with.
    restart: kit.BuiltInTheme,
    power_off: kit.BuiltInTheme,

    fn purpose(self: Wanted) []const u8 {
        return switch (self) {
            .network_time => "Changing the clock",
            .ethernet => "Changing Ethernet",
            .adb => "Changing ADB",
            .zone => "Changing the time zone",
            .time => "Setting the clock",
            .starts_qubix => "Changing the launcher",
            .stock_launcher => "Opening the launcher",
            .restart => "Restarting",
            .power_off => "Turning off",
        };
    }
};

const Step = enum { nothing, clock, network, adb, launcher };

/// Linux must refuse at once, and the prompt of Settings then asks for the password. Without this option polkit opens the dialog of the
/// desktop that runs behind Qubix OS. Nobody sees it, and after 25 seconds the change ends with "Method call timed out".
const no_dialog = "--no-ask-password";

const not_here = "The emulator doesn't do that.";
/// Settings can't tell whether a choice is from before a pause, so it sends none. Home is never paused. It fits one line, and the one below names Terminal, for when Linux refuses Home.
const not_now = "Not possible now. Use Power on Home.";

pub const Services = struct {
    io: std.Io = undefined,
    /// Invented values that change in memory alone, in the emulator and in pictures.
    is_sample: bool = true,
    state: State = .{},
    has_read: bool = false,
    step: Step = .nothing,
    job: ?kit.Job = null,
    output: [4096]u8 = undefined,
    change: changes.Change = .{},
    is_changing: bool = false,
    /// What the last change was for.
    wanted: Wanted = .stock_launcher,
    wanted_zone: kit.Text(64) = .{},
    /// This change ends the app. It goes on changing until then, so nothing else can be started.
    is_leaving: bool = false,
    /// Why the last change failed.
    problem: kit.Text(changes.max_reason) = .{},
    /// The last Turn Off or Restart that got no answer, and when. See `unanswered`.
    late: ?struct { choice: kit.leaving.Choice, at_ms: u64 } = null,
    /// What sets the clock. The tests have another.
    clock: []const u8 = "timedatectl",
    /// What asks Linux to turn off, or null in the emulator, and how long it may take. The tests have others.
    leaver: ?[]const u8 = "systemctl",
    answer_ms: u32 = kit.leaving.answer_ms,

    /// Invented values for pictures.
    pub fn showSample(self: *Services) void {
        self.is_sample = true;
        self.has_read = true;
        self.state = .{ .network_time = true, .is_synced = true, .zone = .init("Europe/Lisbon"), .ethernet = .no_cable, .ethernet_name = .init("eth0"), .adb = true, .starts_qubix = true };
    }

    fn ask(self: *Services, step: Step) void {
        self.step = step;
        const argv: []const []const u8 = switch (step) {
            .nothing => return,
            .clock => &.{ "env", changes.language, self.clock, "show" },
            .network => &.{ "env", changes.language, "nmcli", "-t", "-f", "DEVICE,TYPE,STATE", "device" },
            .adb => &.{ "env", changes.language, "systemctl", "show", "-p", "Id,LoadState,ActiveState", "adbd.service", "cardputer-adb-hotplug.service" },
            .launcher => &.{ "qubix", "launcher", "status" },
        };
        self.job = .init(self.io, &self.output);
        _ = self.job.?.start(argv, read_ms);
    }

    /// Asks Linux for everything. The answers come with the ticks. It starts again when it was on its way, as a part of that can be
    /// from before the last change.
    pub fn read(self: *Services) void {
        if (self.is_sample) return self.showSampleOnce();
        if (self.job) |*job| job.cancel();
        self.ask(.clock);
    }

    /// Shows what a change has led to, before Linux is asked again. Until then a page would open on the old value.
    fn assume(self: *Services, wanted: Wanted) void {
        switch (wanted) {
            .network_time => |on| self.state.network_time = on,
            .ethernet => |on| self.state.ethernet = if (on) .on else .off,
            .adb => |on| self.state.adb = on,
            .zone => |zone| self.state.zone.set(zone),
            .starts_qubix => |on| self.state.starts_qubix = on,
            .time, .stock_launcher, .restart, .power_off => {},
        }
    }

    fn showSampleOnce(self: *Services) void {
        if (!self.has_read) self.showSample();
    }

    fn settle(self: *Services, job: *const kit.Job) void {
        const text = if (job.outcome == .exited and job.code == 0) job.output() else "";
        switch (self.step) {
            .nothing => {},
            .clock => {
                self.state.takeClock(text);
                self.ask(.network);
            },
            .network => {
                self.state.takeNetwork(text);
                self.ask(.adb);
            },
            .adb => {
                self.state.takeAdb(text);
                self.ask(.launcher);
            },
            .launcher => {
                self.state.starts_qubix = startsQubix(text);
                self.step = .nothing;
                self.has_read = true;
            },
        }
    }

    /// The Turn Off or Restart that Linux may still carry out. It is over when a device that agreed would be off.
    pub fn unanswered(self: *const Services) ?kit.leaving.Choice {
        const late = self.late orelse return null;
        return if (kit.leaving.Request.nowMs(self.io) -| late.at_ms < kit.leaving.patience_ms) late.choice else null;
    }

    /// How long ago the Turn Off or Restart was asked for that Linux has agreed to. Null without one.
    fn agreedMs(self: *const Services) ?u32 {
        if (!self.is_changing or !self.is_leaving or self.change.isBusy()) return null;
        // The change to the stock launcher has none, and nothing covers the screen for it.
        const request = self.change.leaving orelse return null;
        return request.waitedMs(kit.leaving.Request.nowMs(self.io));
    }

    /// Whether Linux agreed and the device is still on, as Power says it on Home.
    pub fn isStillOn(self: *const Services) bool {
        return std.mem.eql(u8, self.problem.get(), kit.leaving.still_on);
    }

    /// Whether Settings couldn't send a Turn Off or Restart at all. Home may be refused too, so the row has a third way.
    pub fn isNotNow(self: *const Services) bool {
        return std.mem.eql(u8, self.problem.get(), not_now);
    }

    pub fn set(self: *Services, wanted: Wanted) void {
        if (self.is_changing) return;
        self.problem.length = 0;
        if (self.is_sample) {
            self.assume(wanted);
            return switch (wanted) {
                .stock_launcher, .restart, .power_off => self.problem.set(not_here),
                else => {},
            };
        }
        switch (wanted) {
            .restart, .power_off => {
                if (self.leaver == null) return self.problem.set(not_here);
                if (!self.change.stay.isKnown()) return self.problem.set(not_now);
                if (kit.leaving.isUnderWay(self.io, self.change.processes)) return self.problem.set(kit.leaving.still_ending);
            },
            else => {},
        }
        var words: [8][]const u8 = undefined;
        var count: usize = 0;
        const leaving: ?kit.leaving.Request = switch (wanted) {
            .restart => |theme| .{ .choice = .restart, .theme = theme, .limit_ms = self.answer_ms },
            .power_off => |theme| .{ .choice = .turn_off, .theme = theme, .limit_ms = self.answer_ms },
            else => null,
        };
        const parts: []const []const u8 = switch (wanted) {
            .network_time => |on| &.{ self.clock, no_dialog, "set-ntp", if (on) "yes" else "no" },
            .ethernet => |on| &.{ "nmcli", "device", if (on) "connect" else "disconnect", self.state.ethernet_name.get() },
            // The watcher first, as it would start ADB again.
            .adb => |on| &.{ "systemctl", no_dialog, if (on) "enable" else "disable", "--now", if (self.state.has_adb_watcher and !on) "cardputer-adb-hotplug.service" else "adbd.service", if (self.state.has_adb_watcher) (if (on) "cardputer-adb-hotplug.service" else "adbd.service") else "" },
            .zone => |zone| &.{ self.clock, no_dialog, "set-timezone", zone },
            .time => |time| &.{ self.clock, no_dialog, "set-time", time },
            .starts_qubix => |on| &.{ "qubix", "launcher", "set", if (on) "qubix" else "stock" },
            .stock_launcher => &.{ "qubix", "launcher", "open", "stock" },
            .restart, .power_off => &.{self.leaver.?},
        };
        for (parts) |part| if (part.len > 0) {
            words[count] = part;
            count += 1;
        };
        self.is_changing = true;
        self.wanted = wanted;
        // The page that gave the name can be gone before the change has ended.
        if (wanted == .zone) {
            self.wanted_zone.set(wanted.zone);
            self.wanted = .{ .zone = self.wanted_zone.get() };
        }
        if (leaving != null) self.late = null;
        self.is_leaving = switch (wanted) {
            .stock_launcher, .restart, .power_off => true,
            else => false,
        };
        self.change.start(self.io, words[0..count], if (leaving) |request|
            .{ .purpose = wanted.purpose(), .limit_ms = request.patienceMs(), .too_late = request.choice.unanswered(), .leaving = request }
        else
            .{ .purpose = wanted.purpose(), .limit_ms = 40_000 });
    }

    pub fn tickInterval(self: *const Services) ?u32 {
        // An agreed request ends this app before that, or it needs a word.
        const patience: ?u32 = if (self.agreedMs()) |waited| @max(kit.leaving.patience_ms -| waited, changes.covered_ms) else null;
        const own = if (self.job != null) poll_ms else patience;
        const other = self.change.tickInterval() orelse return own;
        return @min(own orelse other, other);
    }

    /// True once a change has been carried out.
    pub fn tick(self: *Services, elapsed_ms: u32) bool {
        const result = self.change.tick(elapsed_ms);
        if (self.is_changing and result != .pending) {
            self.is_changing = self.is_leaving and result == .done;
            if (result == .done) self.assume(self.wanted);
            if (result == .failed) self.problem.setSentence(self.change.reason());
            if (result == .failed and self.change.is_too_late) if (self.change.leaving) |request| {
                self.late = .{ .choice = request.choice, .at_ms = kit.leaving.Request.nowMs(self.io) };
            };
            self.read();
        }
        // While a count has the display the request can still be carried out, and a second one would come too early.
        if (self.agreedMs()) |waited| if (waited >= kit.leaving.patience_ms and !kit.leaving.isCounting(self.io, self.change.processes)) {
            self.is_changing = false;
            self.problem.set(kit.leaving.still_on);
        };
        if (self.job) |*job| if (job.finished()) {
            const ended = job.*;
            self.job = null;
            self.settle(&ended);
        };
        return result == .done;
    }

    pub fn close(self: *Services) void {
        if (self.job) |*job| job.cancel();
        self.job = null;
        self.change.close();
    }
};

test "the clock leaves the network and follows it again, with the password of Settings and never a dialog of the desktop" {
    if (@import("builtin").os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    // As on the device: with a desktop behind Qubix OS, a question without the option waits for a dialog that nobody sees.
    const script = "#!/bin/sh\ncd \"$(dirname \"$0\")\"\n" ++
        "[ \"$1\" = show ] && { echo NTP=$(cat ntp); exit; }\n" ++
        "[ \"$1\" = --no-ask-password ] || { echo 'Failed to set ntp: Method call timed out' >&2; exit 1; }\n" ++
        "[ -n \"$QUBIX_ROOT\" ] || { echo 'Failed to set ntp: Interactive authentication required.' >&2; exit 1; }\n" ++
        "[ \"$2\" = set-ntp ] && echo \"$3\" > ntp\n";
    try directory.dir.writeFile(io, .{ .sub_path = "ntp", .data = "yes\n" });
    try directory.dir.writeFile(io, .{ .sub_path = "timedatectl", .data = script, .flags = .{ .permissions = .executable_file } });
    try directory.dir.writeFile(io, .{ .sub_path = "sudo", .data = changes.fake_sudo, .flags = .{ .permissions = .executable_file } });
    var buffers: [2][std.fs.max_path_bytes]u8 = undefined;
    var services: Services = .{
        .io = io,
        .is_sample = false,
        .clock = buffers[0][0..try directory.dir.realPathFile(io, "timedatectl", &buffers[0])],
        .change = .{ .sudo = buffers[1][0..try directory.dir.realPathFile(io, "sudo", &buffers[1])] },
    };
    defer services.close();
    services.state.network_time = true;
    for ([_]bool{ false, true }) |on| {
        services.set(.{ .network_time = on });
        for (0..2000) |_| {
            _ = services.tick(5);
            if (!services.is_changing) break;
            // sudo knows the password the second time.
            if (services.change.password.isOpen() and !services.change.password.isChecking()) {
                try std.testing.expect(!on);
                changes.typePassword(&services.change, "open");
            }
            try io.sleep(.fromMilliseconds(5), .awake);
        } else return error.Timeout;
        try std.testing.expectEqualStrings("", services.problem.get());
        try std.testing.expectEqual(on, services.state.network_time.?);
        var text: [8]u8 = undefined;
        try std.testing.expectEqualStrings(if (on) "yes\n" else "no\n", try directory.dir.readFile(io, "ntp", &text));
    }
}

test "a Linux that doesn't answer may still turn off, and one that refuses says why" {
    if (@import("builtin").os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    for ([_]Wanted{ .{ .power_off = .default }, .{ .restart = .default } }, [_]kit.leaving.Choice{ .turn_off, .restart }) |wanted, choice| {
        inline for (.{ "exec sleep 20", "echo 'A program holds it.' >&2; exit 1" }, [_]?[]const u8{ null, "A program holds it." }) |answer, words| {
            var systemctl: kit.leaving.StandIn = try .init("  *poweroff | *reboot) " ++ answer ++ ";;");
            defer systemctl.deinit();
            var services: Services = .{ .io = io, .is_sample = false, .leaver = systemctl.program(), .answer_ms = 500, .change = .{ .processes = "/nowhere" } };
            defer services.close();
            services.set(wanted);
            for (0..2000) |_| {
                try std.testing.expect(!services.tick(5));
                if (!services.is_changing) break;
                try io.sleep(.fromMilliseconds(5), .awake);
            }
            try std.testing.expectEqualStrings(words orelse choice.unanswered(), services.problem.get());
            // Only without an answer it can still happen, and that is over after two minutes.
            try std.testing.expectEqual(if (words == null) choice else null, services.unanswered());
            if (services.late) |*late| {
                late.at_ms -= 119_000;
                try std.testing.expectEqual(choice, services.unanswered());
                late.at_ms -= 1000;
                try std.testing.expectEqual(null, services.unanswered());
            }
            try systemctl.waitForWord(".service\n");
            // A new try waits for the count of this one.
            const folder = &systemctl.directory.dir;
            try folder.createDirPath(io, "proc/7");
            try folder.writeFile(io, .{ .sub_path = "proc/7/cmdline", .data = "/usr/lib/qubix/qubix-system\x00--leaving\x00off-default-7\x00" });
            var buffer: [std.fs.max_path_bytes]u8 = undefined;
            services.change.processes = buffer[0..try folder.realPathFile(io, "proc", &buffer)];
            services.set(wanted);
            try std.testing.expect(!services.is_changing);
            try std.testing.expectEqualStrings(kit.leaving.still_ending, services.problem.get());
        }
    }
}

test "a Turn Off or Restart that was chosen before a pause isn't sent after it, and a new choice is" {
    if (@import("builtin").os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    const Pause = enum { never, before_the_try, before_root, before_the_prompt, heard_after_the_prompt, while_checking, heard_after_the_check, while_checking_a_wrong_one };
    for ([_]Wanted{ .{ .power_off = .default }, .{ .restart = .default } }, [_][]const u8{ "poweroff\n", "reboot\n" }) |wanted, word| for (std.enums.values(Pause)) |pause| {
        errdefer std.debug.print("{t}, {t}\n", .{ wanted, pause });
        // Root may, and the user only when nothing says that root has to.
        var systemctl: kit.leaving.StandIn = try .init("  *poweroff | *reboot) [ ! -e root ] || [ -n \"$QUBIX_ROOT\" ] || { echo 'Access denied' >&2; exit 1; };;");
        defer systemctl.deinit();
        const folder = &systemctl.directory.dir;
        try folder.writeFile(io, .{ .sub_path = "sudo", .data = changes.fake_sudo, .flags = .{ .permissions = .fromMode(0o755) } });
        const is_refused = pause != .never and pause != .before_the_try;
        if (is_refused) try folder.writeFile(io, .{ .sub_path = "root", .data = "" });
        // sudo wants no password.
        if (pause == .before_root) try folder.writeFile(io, .{ .sub_path = "allowed", .data = "" });
        var buffers: [2][std.fs.max_path_bytes]u8 = undefined;
        var environment: std.process.Environ.Map = .init(std.testing.allocator);
        defer environment.deinit();
        try environment.put("XDG_RUNTIME_DIR", buffers[0][0..try folder.realPath(io, &buffers[0])]);
        try kit.front.begin(io, &environment);
        defer kit.front.finish(io);
        var services: Services = .{ .io = io, .is_sample = false, .leaver = systemctl.program(), .change = .{ .processes = "/nowhere", .sudo = buffers[1][0..try folder.realPathFile(io, "sudo", &buffers[1])] } };
        defer services.close();
        const change = &services.change;
        change.enter(.now(io, &environment));
        // The system pauses Settings after the key. Settings goes on from there, and hears only later that it is in front again.
        if (pause == .before_the_try) kit.front.end(io);
        services.set(wanted);
        if (is_refused) {
            // So much of it was sent in time, and refused.
            for (0..2000) |_| {
                if (std.mem.indexOf(u8, systemctl.asked(), "--no-block stop") != null) break;
                try io.sleep(.fromMilliseconds(5), .awake);
            } else return error.Timeout;
            try std.testing.expect(std.mem.indexOf(u8, systemctl.asked(), word) != null);
            try folder.deleteFile(io, "said");
            if (pause == .before_root or pause == .before_the_prompt or pause == .heard_after_the_prompt) kit.front.end(io);
            // Also when it hears that before it goes on.
            if (pause == .before_root or pause == .before_the_prompt) change.enter(.now(io, &environment));
        }
        for (0..2000) |_| {
            _ = services.tick(5);
            if (!services.is_changing or !change.isBusy() or change.password.isOpen()) break;
            try io.sleep(.fromMilliseconds(5), .awake);
        }
        switch (pause) {
            .while_checking, .heard_after_the_check, .while_checking_a_wrong_one => {
                try std.testing.expect(change.password.isOpen());
                changes.typePassword(change, if (pause == .while_checking_a_wrong_one) "wrong" else "open");
                try std.testing.expect(change.password.isChecking());
                kit.front.end(io);
                change.leave();
                if (pause != .heard_after_the_check) change.enter(.now(io, &environment));
                for (0..2000) |_| {
                    _ = services.tick(5);
                    if (!services.is_changing or (change.password.isOpen() and !change.password.isChecking())) break;
                    try io.sleep(.fromMilliseconds(5), .awake);
                }
            },
            else => {},
        }
        const is_sent = std.mem.endsWith(u8, systemctl.asked(), word);
        switch (pause) {
            .never => {
                try std.testing.expect(is_sent and services.is_changing);
                continue;
            },
            .before_the_try, .before_root, .while_checking, .heard_after_the_check => {
                try std.testing.expect(!is_sent and !services.is_changing);
                try std.testing.expectEqualStrings(kit.leaving.sent_nothing, services.problem.get());
                // It is certain that nothing happens.
                try std.testing.expect(services.unanswered() == null and !services.isStillOn());
                change.enter(.now(io, &environment));
                services.set(wanted);
            },
            .before_the_prompt, .heard_after_the_prompt, .while_checking_a_wrong_one => {
                try std.testing.expect(!is_sent and change.password.isOpen());
                if (pause == .heard_after_the_prompt) change.enter(.now(io, &environment));
                changes.typePassword(change, "open");
            },
        }
        for (0..2000) |_| {
            _ = services.tick(5);
            if (!change.isBusy()) break;
            try io.sleep(.fromMilliseconds(5), .awake);
        }
        try std.testing.expect(services.is_changing and services.problem.length == 0);
        try std.testing.expect(std.mem.indexOf(u8, systemctl.asked(), word) != null);
    };
}

test "without a count of the pauses Settings sends neither Turn Off nor Restart, and says where to do it" {
    var services: Services = .{ .io = std.testing.io, .is_sample = false, .leaver = "/no/such/program", .change = .{ .processes = "/nowhere" } };
    defer services.close();
    services.change.enter(.{ .path = "/dev/null" });
    for ([_]Wanted{ .{ .power_off = .default }, .{ .restart = .default } }) |wanted| {
        services.set(wanted);
        try std.testing.expect(!services.is_changing and !services.change.isBusy());
        try std.testing.expect(services.isNotNow());
    }
}

test "a device that agreed and is still on after two minutes says so, and only then takes a new request" {
    if (@import("builtin").os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    for ([_]Wanted{ .{ .power_off = .default }, .{ .restart = .default } }, [_][]const u8{ "poweroff\n", "reboot\n" }) |wanted, word| {
        var systemctl: kit.leaving.StandIn = try .init("  *poweroff | *reboot) exit 0;;");
        defer systemctl.deinit();
        const folder = &systemctl.directory.dir;
        try folder.createDirPath(io, "proc/7");
        var buffer: [std.fs.max_path_bytes]u8 = undefined;
        var services: Services = .{ .io = io, .is_sample = false, .leaver = systemctl.program() };
        services.change.processes = buffer[0..try folder.realPathFile(io, "proc", &buffer)];
        defer services.close();
        services.set(wanted);
        for (0..2000) |_| {
            if (services.tick(5)) break;
            try io.sleep(.fromMilliseconds(5), .awake);
        }
        while (services.job != null) {
            _ = services.tick(5);
            try io.sleep(.fromMilliseconds(5), .awake);
        }
        try std.testing.expect(services.is_changing and services.tickInterval().? > 100_000);
        const count = struct {
            fn of(text: []const u8, part: []const u8) usize {
                return std.mem.count(u8, text, part);
            }
        }.of;
        // Another answer changes nothing before the time is over, and it ends in time without a key.
        const at_ms = &services.change.leaving.?.at_ms;
        at_ms.* = kit.leaving.Request.nowMs(io) -| 119_000;
        if (at_ms.* == 0) return error.SkipZigTest;
        services.set(wanted);
        _ = services.tick(1000);
        try std.testing.expect(services.is_changing and services.problem.length == 0 and services.tickInterval().? <= 1000);
        try std.testing.expectEqual(1, count(systemctl.asked(), word));
        // The count that is still there goes first.
        at_ms.* -|= 1000;
        try folder.writeFile(io, .{ .sub_path = "proc/7/cmdline", .data = "/usr/lib/qubix/qubix-system\x00--leaving\x00off-default-7\x00" });
        _ = services.tick(1000);
        try std.testing.expect(services.is_changing and services.tickInterval().? == changes.covered_ms);
        try folder.deleteFile(io, "proc/7/cmdline");
        _ = services.tick(changes.covered_ms);
        try std.testing.expect(!services.is_changing and services.isStillOn() and services.unanswered() == null);
        try std.testing.expectEqual(1, count(systemctl.asked(), word));
        services.set(wanted);
        try std.testing.expect(services.is_changing and !services.isStillOn());
        for (0..2000) |_| {
            if (services.tick(5)) break;
            try io.sleep(.fromMilliseconds(5), .awake);
        }
        try std.testing.expectEqual(2, count(systemctl.asked(), word));
    }
    // The change to the stock launcher has no such end: Qubix OS is stopped by it.
    var services: Services = .{ .io = io, .is_sample = false, .is_changing = true, .is_leaving = true };
    _ = services.tick(1_000_000);
    try std.testing.expect(services.is_changing and services.tickInterval() == null);
}

test "a request ends by itself while Settings is paused, and Settings says why when it comes back" {
    if (@import("builtin").os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    var systemctl: kit.leaving.StandIn = try .init("  *--no-block*) : >ended;;\n  *poweroff) exec sleep 20;;");
    defer systemctl.deinit();
    var services: Services = .{ .io = io, .is_sample = false, .leaver = systemctl.program(), .answer_ms = 300, .change = .{ .processes = "/nowhere" } };
    defer services.close();
    services.set(.{ .power_off = .default });
    // It leads a group of its own, so a signal to that of Settings doesn't reach it.
    try std.posix.kill(-services.change.job.?.command.?.child.id.?, .CONT);
    // No tick comes meanwhile.
    try systemctl.waitForFile("ended");
    for (0..2000) |_| {
        try std.testing.expect(!services.tick(5));
        if (!services.is_changing) break;
        try io.sleep(.fromMilliseconds(5), .awake);
    }
    try std.testing.expectEqualStrings("No answer. It may still turn off.", services.problem.get());
}

test "the count starts after the password, and a late end of the first try doesn't end it" {
    if (@import("builtin").os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    const Request = kit.leaving.Request;
    for ([_]Wanted{ .{ .power_off = .default }, .{ .restart = .orange } }) |wanted| for ([_]enum { known, typed, cancelled }{ .known, .typed, .cancelled }) |password| {
        errdefer std.debug.print("{t}, {t}\n", .{ wanted, password });
        // Linux is slow to say how it is, so the end of the first count comes when the second one runs.
        var systemctl: kit.leaving.StandIn = try .init(
            \\  *--no-block*) : >ended;;
            \\  *poweroff | *reboot) [ -n "$QUBIX_ROOT" ] || { echo 'Interactive authentication required.' >&2; exit 1; };;
            \\  is-system-running) sleep 1; echo running;;
        );
        defer systemctl.deinit();
        const folder = &systemctl.directory.dir;
        try folder.writeFile(io, .{ .sub_path = "sudo", .data = changes.fake_sudo, .flags = .{ .permissions = .executable_file } });
        if (password == .known) try folder.writeFile(io, .{ .sub_path = "allowed", .data = "" });
        var buffer: [std.fs.max_path_bytes]u8 = undefined;
        var services: Services = .{ .io = io, .is_sample = false, .leaver = systemctl.program(), .change = .{ .processes = "/nowhere" } };
        services.change.sudo = buffer[0..try folder.realPathFile(io, "sudo", &buffer)];
        defer services.close();
        services.set(wanted);
        var typed_ms: u64 = 0;
        if (password != .known) {
            for (0..2000) |_| {
                _ = services.tick(5);
                if (services.change.password.isOpen()) break;
                try io.sleep(.fromMilliseconds(5), .awake);
            }
            try std.testing.expect(services.change.password.isOpen());
            try io.sleep(.fromMilliseconds(300), .awake);
            typed_ms = Request.nowMs(io);
            if (password == .typed) changes.typePassword(&services.change, "open") else _ = services.change.handleKey(.{ .key = .{ .named = .esc }, .down = true });
        }
        var is_done = false;
        for (0..2000) |_| {
            is_done = services.tick(5);
            if (is_done or !services.is_changing) break;
            try io.sleep(.fromMilliseconds(5), .awake);
        }
        try std.testing.expectEqual(password != .cancelled, is_done);
        try systemctl.waitForFile("ended");
        // What was started, and what was ended.
        var started: [2]Request = undefined;
        var count: usize = 0;
        var ended: ?Request = null;
        var lines = std.mem.tokenizeScalar(u8, systemctl.asked(), '\n');
        while (lines.next()) |line| {
            const at = std.mem.indexOfScalar(u8, line, '@') orelse continue;
            const request = Request.parse(line[at + 1 .. std.mem.lastIndexOfScalar(u8, line, '.').?]).?;
            if (std.mem.startsWith(u8, line, "start ")) {
                started[count] = request;
                count += 1;
            } else {
                try std.testing.expectEqual(null, ended);
                ended = request;
            }
        }
        try std.testing.expectEqual(started[0], ended.?);
        try std.testing.expectEqual(@as(usize, if (password == .cancelled) 1 else 2), count);
        if (password == .cancelled) continue;
        try std.testing.expect(started[1].at_ms > started[0].at_ms and started[1].at_ms >= typed_ms);
        try std.testing.expect(started[1].choice == started[0].choice and started[1].theme == started[0].theme);
    };
}

test "the password is asked for when the count of the refused try has left the display" {
    if (@import("builtin").os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    for ([_]Wanted{ .{ .power_off = .default }, .{ .restart = .orange } }) |wanted| for ([_]bool{ false, true }) |is_cancelled| {
        errdefer std.debug.print("{t}, {}\n", .{ wanted, is_cancelled });
        var systemctl: kit.leaving.StandIn = try .init(
            \\  *" start "*) mkdir proc/7; printf '/usr/lib/qubix/qubix-system\0--leaving\0off-default-7\0' >proc/7/cmdline;;
            \\  *poweroff | *reboot) echo 'Interactive authentication required.' >&2; exit 1;;
        );
        defer systemctl.deinit();
        const folder = &systemctl.directory.dir;
        try folder.createDirPath(io, "proc");
        try folder.writeFile(io, .{ .sub_path = "sudo", .data = changes.fake_sudo, .flags = .{ .permissions = .executable_file } });
        var buffers: [2][std.fs.max_path_bytes]u8 = undefined;
        var services: Services = .{ .io = io, .is_sample = false, .leaver = systemctl.program() };
        services.change.sudo = buffers[0][0..try folder.realPathFile(io, "sudo", &buffers[0])];
        services.change.processes = buffers[1][0..try folder.realPathFile(io, "proc", &buffers[1])];
        defer services.close();
        services.set(wanted);
        for (0..2000) |_| {
            _ = services.tick(5);
            if (services.change.is_covered or services.change.password.isOpen()) break;
            try io.sleep(.fromMilliseconds(5), .awake);
        }
        // Nobody sees the prompt yet, so keys go neither there nor to the page.
        const change = &services.change;
        try std.testing.expect(change.is_covered and !change.password.isOpen());
        changes.typePassword(change, "open");
        if (is_cancelled) try std.testing.expect(change.handleKey(.{ .key = .{ .named = .esc }, .down = true }));
        try std.testing.expect(!services.tick(5) and services.is_changing and !change.password.isOpen());
        try std.testing.expect(change.handleKey(.{ .key = .{ .character = 'x' }, .down = true }));
        try std.testing.expectEqual(changes.covered_ms, services.tickInterval());

        try folder.deleteFile(io, "proc/7/cmdline");
        try std.testing.expect(!services.tick(5));
        try std.testing.expectEqual(!is_cancelled, services.is_changing);
        try std.testing.expectEqual(!is_cancelled, change.password.isOpen());
        try std.testing.expect(change.password.count == 0 and services.problem.length == 0);
    };
}

test "after a change its value shows at once, and an older reading is started again" {
    if (@import("builtin").os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    for ([_]bool{ true, false }) |succeeds| {
        var services: Services = .{ .io = io, .is_sample = false };
        defer services.close();
        services.state.zone.set("Etc/UTC");
        // The clock was read already, and the launcher answers slowly.
        services.step = .launcher;
        services.job = .init(io, &services.output);
        _ = services.job.?.start(&.{ "sleep", "20" }, read_ms);
        // The real command would set the clock of whoever runs the tests.
        services.is_changing = true;
        services.wanted = .{ .zone = "Europe/Paris" };
        services.change.start(io, &.{if (succeeds) "true" else "false"}, .{ .purpose = "Trying" });
        for (0..2000) |_| {
            const is_done = services.tick(5);
            if (services.is_changing) {
                try io.sleep(.fromMilliseconds(2), .awake);
                continue;
            }
            try std.testing.expectEqual(succeeds, is_done);
            break;
        } else return error.StillBusy;
        // A quick computer has answered about its own clock within the same tick. Only a new reading goes from the clock to the network.
        if (services.step == .network) continue;
        try std.testing.expectEqual(Step.clock, services.step);
        try std.testing.expectEqualStrings(if (succeeds) "Europe/Paris" else "Etc/UTC", services.state.zone.get());
    }
}

test "the clock, the cable network and ADB are read from what the programs print" {
    var state: State = .{};
    state.takeClock("Timezone=Etc/GMT+5\nLocalRTC=no\nCanNTP=yes\nNTP=yes\nNTPSynchronized=no\n");
    try std.testing.expect(state.network_time.? and !state.is_synced);
    try std.testing.expectEqualStrings("Etc/GMT+5", state.zone.get());
    state.takeClock("");
    try std.testing.expectEqual(null, state.network_time);

    state.takeNetwork("wlan0:wifi:connected\nlo:loopback:connected (externally)\n");
    try std.testing.expectEqual(.missing, state.ethernet);
    state.takeNetwork("eth0:ethernet:unavailable\nwlan0:wifi:connected\n");
    try std.testing.expectEqual(.no_cable, state.ethernet);
    state.takeNetwork("eth0:ethernet:unavailable\neth1:ethernet:connected\n");
    try std.testing.expect(state.ethernet == .on and std.mem.eql(u8, state.ethernet_name.get(), "eth1"));
    state.takeNetwork("eth0:ethernet:disconnected\nusb0:ethernet:connected\n");
    try std.testing.expectEqual(.off, state.ethernet);

    state.takeAdb("Id=adbd.service\nLoadState=loaded\nActiveState=active\n\nId=cardputer-adb-hotplug.service\nLoadState=not-found\nActiveState=inactive\n");
    try std.testing.expect(state.adb.? and !state.has_adb_watcher);
    state.takeAdb("Id=adbd.service\nLoadState=not-found\nActiveState=inactive\n");
    try std.testing.expectEqual(null, state.adb);

    // The second form is that of an older command.
    for ([_][]const u8{ "Running    Stock\nNext Boot  Qubix\n", "Running    Stock\nNext boot  Qubix\n" }) |text| try std.testing.expect(startsQubix(text).?);
    for ([_][]const u8{ "Running    Qubix\nNext Boot  Stock\n", "Running    Qubix\nNext boot  Stock\n" }) |text| try std.testing.expect(!startsQubix(text).?);
    try std.testing.expectEqual(null, startsQubix(""));
}
