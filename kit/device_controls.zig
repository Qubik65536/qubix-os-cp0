//! The device's own sound, light and switches: reads the volume, mute, brightness, radios and 5 V that
//! it really has, and changes them. Qubix OS uses it for Quick Controls and the orange keys, and
//! Settings for its rows.
//!
//! The sound goes through PipeWire's wpctl, the brightness through the backlight's folder in /sys, and
//! the radios and the 5 V through switches.zig.
//! wpctl takes a moment, so it never holds up the screen: `apply` starts it, and `poll` collects
//! it later. When changes come faster than it finishes, only the last one is still sent.
//!
//! The screen timeout is here too: after that time without a key the backlight goes off, whatever is
//! in front, and the first key only turns it on again.
//!
//! So is the watch over a low battery, which goes on whatever is in front: see low_battery.zig.
//!
//! In the emulator, and wherever wpctl or the backlight is missing, the levels are only kept and
//! saved. QUBIX_WPCTL and QUBIX_BACKLIGHT name a stand-in for each, for tests.

const builtin = @import("builtin");
const std = @import("std");
const battery = @import("battery.zig");
const Job = @import("command.zig").Job;
const events = @import("event.zig");
const hardware = @import("hardware.zig");
const leaving = @import("leaving.zig");
const low_battery = @import("low_battery.zig");
const sameKey = @import("held_keys.zig").sameKey;
const settings = @import("settings.zig");
const Switches = @import("switches.zig").Switches;
const DeviceStatus = @import("widgets.zig").DeviceStatus;

const Values = settings.Values;
const Dir = std.Io.Dir;

const default_backlight = "/sys/class/backlight/backlight";
const sink = "@DEFAULT_AUDIO_SINK@";
/// How long wpctl may take before it is stopped.
const command_ms = 2000;
/// How often to look whether wpctl has ended.
const poll_ms = 50;
/// How often to look whether the screen timeout has passed. Settings may have changed it since.
const idle_ms = 1000;
/// The screen stays on for so long after the count of Turn Off has gone, so that a message behind it can be seen. It is no longer
/// than half of the shortest timeout.
const after_count_ms = 15_000;
/// How soon to try again to turn the backlight on, and to look again for one that couldn't be seen or isn't there. That is one
/// look at a folder, about as often as the settings are read.
const light_ms = 1000;
/// How long the backlight is off for a screenshot.
const blink_ms = 80;
/// PipeWire may start after Qubix OS: a volume that can't be read is asked for again after this
/// time, this often.
const retry_ms = 2000;
const max_retries = 15;
/// The keyboard repeats about 30 times a second. Every third repeat is a step, so that holding
/// a key goes from silent to loud in a second rather than at once.
const repeats_per_step = 3;

/// The settings that this file carries out.
pub const Levels = struct {
    volume: u8,
    mute: bool,
    brightness: u8,
    /// With airplane mode, what the radios go back to after it.
    wifi: bool = true,
    bluetooth: bool = false,
    airplane: bool = false,
    ext_power: bool = false,
    grove_power: bool = false,

    pub fn of(values: *const Values) Levels {
        var levels: Levels = undefined;
        inline for (comptime std.meta.fieldNames(Levels)) |name| @field(levels, name) = @field(values, name);
        return levels;
    }

    pub fn put(self: Levels, values: *Values) void {
        inline for (comptime std.meta.fieldNames(Levels)) |name| @field(values, name) = @field(self, name);
    }

    /// Takes over what a key changed.
    pub fn follow(self: *Levels, level: events.Level) void {
        switch (level.kind) {
            .volume, .muted => {
                self.volume = level.percent;
                self.mute = level.kind == .muted;
            },
            .brightness => self.brightness = level.percent,
        }
    }
};

/// Whether a key is one of the orange ones for the sound. One app may keep these for itself: see
/// Program.takes_volume.
pub fn isVolumeKey(event: events.KeyEvent) bool {
    if (event.key != .named) return false;
    return switch (event.key.named) {
        .mute, .quieter, .louder => true,
        else => false,
    };
}

/// Whether a key is one of the orange ones for the sound or the light, which are the system's.
pub fn isLevelKey(event: events.KeyEvent) bool {
    return isVolumeKey(event) or event.is(.darker) or event.is(.brighter);
}

/// Whether a key is one that the system takes from every app: the screenshot, and the levels.
pub fn isSystemKey(event: events.KeyEvent) bool {
    return isLevelKey(event) or event.is(.screenshot);
}

/// The step nearest to a value of the device, which may lie between two.
fn nearestStep(percent: u32, min: u8) u8 {
    const step = settings.percent_step;
    return @intCast(std.math.clamp((percent + step / 2) / step * step, min, 100));
}

const Sound = struct { volume: u8, mute: bool };

/// What wpctl get-volume prints, such as "Volume: 0.60 [MUTED]".
fn parseSound(text: []const u8) ?Sound {
    var words = std.mem.tokenizeAny(u8, text, " \r\n\t");
    if (!std.mem.eql(u8, words.next() orelse return null, "Volume:")) return null;
    const volume = std.fmt.parseFloat(f32, words.next() orelse return null) catch return null;
    if (!(volume >= 0 and volume <= 100)) return null;
    const mute = if (words.next()) |word| std.mem.eql(u8, word, "[MUTED]") else false;
    return .{ .volume = nearestStep(@trunc(volume * 100 + 0.5), 0), .mute = mute };
}

fn readNumber(io: std.Io, folder: Dir, name: []const u8) !u32 {
    var buffer: [16]u8 = undefined;
    return std.fmt.parseInt(u32, std.mem.trim(u8, try folder.readFile(io, name, &buffer), " \n"), 10);
}

pub const DeviceControls = struct {
    io: std.Io,
    /// The program that sets the volume, or null where the volume is only stored.
    wpctl: ?[]const u8 = null,
    /// The folder of the backlight, or null where the brightness is only stored.
    backlight: ?[]const u8 = null,
    /// The radios and the 5 V.
    switches: Switches = .{},
    /// The settings file, where a key keeps what it changed.
    settings_path: ?[]const u8 = null,
    levels: Levels = .of(&.{}),
    /// What the settings file had when it was last read or written here.
    saved: Levels = .of(&.{}),
    /// What the device refused of the last change. The radios have `switches.problem`.
    refused: ?settings.Control = null,
    /// The sound from before the changes that wpctl hasn't done yet.
    sound_before: ?Sound = null,
    /// What is still to be sent to wpctl. A newer change replaces it.
    volume_due: ?u8 = null,
    mute_due: ?bool = null,
    /// A volume went out since mute was last changed.
    volume_sent: bool = false,
    read_due: bool = false,
    retries: u32 = 0,
    /// When the volume may be asked for again, in milliseconds.
    retry_at: i64 = 0,
    /// What wpctl is doing now.
    task: enum { read, change } = .read,
    job: ?Job = null,
    output: [128]u8 = undefined,
    /// The repeats of the key that is held.
    repeats: u32 = 0,
    /// Where Linux lists what runs.
    processes: []const u8 = "/proc",
    /// Where the home is, for screenshots. Null in tests that take none.
    environment: ?*const std.process.Environ.Map = null,
    /// When a key was last used, in milliseconds. Null until the first look.
    used_at: ?i64 = null,
    /// When the screen timeout was last looked at, and when it has to be again. Null while nothing turns the backlight off.
    looked_at: i64 = 0,
    look_at: ?i64 = null,
    /// The backlight is off because of the screen timeout, or because it couldn't be turned on. No key does anything else then.
    is_dark: bool = false,
    /// When to try again to turn the backlight on, or to see whether it is on, in milliseconds. Null unless that has failed.
    light_at: ?i64 = null,
    /// Nobody could read yet whether the backlight is on. The keys work meanwhile, as it can be, and followIdle looks again.
    is_unsure: bool = false,
    /// There was no backlight at the last look, as on a computer without one. It can still come.
    is_missing: bool = false,
    /// The key that turned the backlight on. Until it comes up nothing gets a key.
    waking: ?events.Key = null,
    /// What to say about a low battery.
    battery: low_battery.Watch = .{},
    /// Where Linux lists the battery, or null where only the events tell its charge.
    power_supplies: ?[]const u8 = null,

    /// Finds what this computer has. The levels are those of the settings until `refresh`.
    pub fn init(io: std.Io, environment: *const std.process.Environ.Map, settings_path: ?[]const u8, values: *const Values) DeviceControls {
        const is_device = builtin.os.tag == .linux and hardware.mayUse(environment);
        return .{
            .io = io,
            .wpctl = environment.get("QUBIX_WPCTL") orelse if (is_device) "wpctl" else null,
            .backlight = environment.get("QUBIX_BACKLIGHT") orelse if (is_device) default_backlight else null,
            .switches = if (is_device) .ofDevice(io) else .{ .io = io },
            .power_supplies = if (is_device and hardware.mayTurnOff(environment)) battery.folder else null,
            .settings_path = settings_path,
            .environment = environment,
            .levels = .of(values),
            .saved = .of(values),
        };
    }

    /// Whether there is a backlight that the screen timeout can turn off.
    pub fn hasBacklight(self: *const DeviceControls) bool {
        return self.backlight != null and !self.is_missing;
    }

    fn now(self: *const DeviceControls) i64 {
        return std.Io.Clock.awake.now(self.io).toMilliseconds();
    }

    /// The brightest value of a backlight. Without one its light can't be turned on again.
    fn readMax(self: *const DeviceControls, folder: Dir) !u32 {
        const max = try readNumber(self.io, folder, "max_brightness");
        return if (max == 0) error.NoRange else max;
    }

    fn readBrightness(self: *DeviceControls) !void {
        var folder = try Dir.cwd().openDir(self.io, self.backlight orelse return, .{});
        defer folder.close(self.io);
        const max = try self.readMax(folder);
        // Dark for a while is no brightness that anyone has chosen.
        if (self.is_dark) return;
        const percent = @as(u64, try readNumber(self.io, folder, "brightness")) * 100 / max;
        self.levels.brightness = nearestStep(@intCast(@min(percent, 100)), settings.min_brightness);
    }

    /// Whether the folder of a backlight is there, also when it can't be written.
    fn isThereBacklight(self: *const DeviceControls) bool {
        Dir.cwd().access(self.io, self.backlight orelse return false, .{}) catch |err| return err != error.FileNotFound;
        return true;
    }

    fn setBacklight(self: *DeviceControls, text: []const u8) !void {
        var folder = try Dir.cwd().openDir(self.io, self.backlight orelse return, .{});
        defer folder.close(self.io);
        try folder.writeFile(self.io, .{ .sub_path = "brightness", .data = text });
    }

    fn writeBrightness(self: *DeviceControls) !void {
        var folder = try Dir.cwd().openDir(self.io, self.backlight orelse return, .{});
        defer folder.close(self.io);
        const max = try self.readMax(folder);
        var buffer: [16]u8 = undefined;
        // 0 is off, also where there are only a few steps.
        const text = std.fmt.bufPrint(&buffer, "{d}\n", .{@max((@as(u64, max) * self.levels.brightness + 50) / 100, 1)}) catch unreachable;
        try self.setBacklight(text);
    }

    /// Turns the backlight off, unless nothing could turn it on again.
    fn turnOff(self: *DeviceControls) !void {
        {
            var folder = try Dir.cwd().openDir(self.io, self.backlight orelse return, .{});
            defer folder.close(self.io);
            _ = try self.readMax(folder);
        }
        try self.setBacklight("0\n");
    }

    /// Turns the backlight on. When that fails the screen counts as dark, so that no key changes what nobody sees, and followIdle tries
    /// again until it works.
    fn turnOn(self: *DeviceControls, now_ms: i64) void {
        if (self.writeBrightness()) {
            self.is_dark = false;
            self.light_at = null;
            self.used_at = now_ms;
        } else |err| {
            if (self.light_at == null) std.log.info("can't turn the backlight on: {t}", .{err});
            self.is_dark = true;
            self.light_at = now_ms + light_ms;
        }
    }

    /// Turns the backlight off for a moment: the sign of a screenshot over a program that can't show a
    /// notice.
    pub fn blink(self: *DeviceControls, now_ms: i64) void {
        self.turnOff() catch return;
        self.io.sleep(.fromMilliseconds(blink_ms), .awake) catch {};
        self.turnOn(now_ms);
    }

    /// Turns the backlight on if it is off, as the settings have it. The stock launcher turns it
    /// off to sleep, and leaves it off when it is stopped then. 0 is no brightness of Qubix OS, so
    /// nobody has chosen it here.
    pub fn lightUp(self: *DeviceControls) void {
        self.is_unsure = false;
        self.is_missing = false;
        var folder = Dir.cwd().openDir(self.io, self.backlight orelse return, .{}) catch |err| {
            self.is_unsure = true;
            self.is_missing = err == error.FileNotFound;
            return;
        };
        defer folder.close(self.io);
        const brightness = readNumber(self.io, folder, "brightness") catch {
            self.is_unsure = true;
            return;
        };
        if (brightness != 0) return;
        self.turnOn(0);
        // The time begins with the first look, on the clock of the main loop.
        self.used_at = null;
    }

    /// Turns the backlight off when no key was used for as long as the screen timeout. `keep_on` is for an
    /// app that is looked at without keys, such as Camera. Returns whether it went dark now.
    pub fn followIdle(self: *DeviceControls, now_ms: i64, keep_on: bool) bool {
        if (self.is_dark) {
            if (self.light_at) |at| if (now_ms >= at) self.turnOn(now_ms);
            return false;
        }
        if (self.backlight == null) return false;
        if (self.is_unsure and now_ms >= self.light_at orelse 0) {
            self.light_at = null;
            self.lightUp();
            if (self.is_dark or self.is_unsure) self.light_at = now_ms + light_ms;
            if (self.is_dark) return true;
        }
        const used_at = self.used_at orelse now_ms;
        if (keep_on or self.used_at == null) self.used_at = now_ms;
        if (keep_on) return false;
        if (now_ms - self.looked_at < idle_ms and now_ms < self.look_at orelse std.math.maxInt(i64)) return false;
        self.looked_at = now_ms;
        self.look_at = null;
        const values: Values = if (self.settings_path) |path| settings.load(self.io, path) else .{};
        const seconds = values.screen_timeout.seconds() orelse return false;
        const dark_at = used_at + @as(i64, seconds) * std.time.ms_per_s;
        self.look_at = dark_at - after_count_ms;
        if (now_ms < self.look_at.?) return false;
        // The count of Turn Off tells the user to wait for a dark screen, and so does Settings while it waits without one. So the time
        // starts over meanwhile. A count that has ended before this first look left the rest of the time to see what is there now.
        self.look_at = @min(now_ms + idle_ms, @max(dark_at, now_ms + 1));
        if (leaving.isUnderWay(self.io, self.processes)) {
            self.used_at = now_ms;
            return false;
        }
        if (now_ms < dark_at) return false;
        self.turnOff() catch |err| {
            std.log.info("can't turn the backlight off: {t}", .{err});
            self.used_at = now_ms;
            return false;
        };
        self.is_dark = true;
        return true;
    }

    /// How long nothing here needs `followIdle`, in milliseconds, or null while only a key changes something. A key that was used since
    /// the last look makes the next one needless, but no later one late.
    pub fn idleWait(self: *const DeviceControls, now_ms: i64) ?i64 {
        const at = (if (self.is_dark) self.light_at else self.look_at) orelse self.light_at orelse return null;
        return @max(@min(at, self.light_at orelse at) - now_ms, 0);
    }

    /// Notes that a key was used. Returns true when it is one that only turns the screen on, so that
    /// nothing else may get it.
    pub fn wakes(self: *DeviceControls, event: events.KeyEvent, now_ms: i64) bool {
        self.used_at = now_ms;
        if (self.is_dark) {
            // What was down before may come up in the dark, and so may the key of a try that failed.
            if (event.phase() == .press) {
                self.turnOn(now_ms);
                self.waking = event.key;
            } else if (event.phase() == .release) if (self.waking) |key| if (sameKey(event.key, key)) {
                self.waking = null;
            };
            return true;
        }
        const key = self.waking orelse return false;
        // Another key says that the release of the first one went missing.
        if (event.phase() == .press or (event.phase() == .release and sameKey(event.key, key))) self.waking = null;
        return true;
    }

    /// Follows the charge, and returns what to show. The count lights the screen, as someone has to see it.
    pub fn followBattery(self: *DeviceControls, status: DeviceStatus, now_ms: i64) events.LowBattery {
        const warning = self.battery.follow(if (status.battery_unknown) null else status.battery, status.charging or status.plugged, now_ms);
        if (warning == .count) {
            if (self.is_dark) self.turnOn(now_ms);
            self.used_at = now_ms;
        }
        return warning;
    }

    /// Whether the count is over and the device has to turn off. The status is some seconds old, so the battery is asked once more:
    /// the charger may have come, and a battery that doesn't answer in full is no reason to turn off.
    pub fn isBatteryEmpty(self: *DeviceControls, now_ms: i64) bool {
        if (!self.battery.isOver()) return false;
        // Someone was faster, such as Settings. That can also be a restart, or a request that Linux refuses or the user takes back at the
        // password. So nothing is decided yet: this count starts over, and goes on when the other request has ended.
        if (leaving.isUnderWay(self.io, self.processes)) {
            self.battery.startOver(now_ms);
            return false;
        }
        const path = self.power_supplies orelse return true;
        if (Dir.cwd().openDir(self.io, path, .{ .iterate = true })) |opened| {
            var supplies = opened;
            defer supplies.close(self.io);
            if (battery.read(self.io, supplies)) |found| if (low_battery.isEmpty(found.percent, found.plugged)) return true;
        } else |_| {}
        self.battery.doubt(now_ms);
        return false;
    }

    fn startJob(self: *DeviceControls, task: @FieldType(DeviceControls, "task"), arguments: []const []const u8) void {
        var argv: [4][]const u8 = undefined;
        argv[0] = self.wpctl.?;
        @memcpy(argv[1..][0..arguments.len], arguments);
        self.task = task;
        self.job = .init(self.io, &self.output);
        _ = self.job.?.start(argv[0 .. arguments.len + 1], command_ms);
    }

    /// Starts what comes next, if wpctl is free. Turning the sound off comes before a new volume,
    /// and turning it on after it, so that nothing is louder than wanted on the way. One volume is
    /// enough for that: held, a key brings new ones all the time, and the sound mustn't wait.
    fn advance(self: *DeviceControls) void {
        if (self.job != null) return;
        if (self.wpctl == null) {
            self.volume_due = null;
            self.mute_due = null;
            self.read_due = false;
            return;
        }
        const volume_goes_first = if (self.mute_due) |mute| !mute and !self.volume_sent else true;
        if (self.volume_due != null and volume_goes_first) {
            var buffer: [8]u8 = undefined;
            const percent = std.fmt.bufPrint(&buffer, "{d}%", .{self.volume_due.?}) catch unreachable;
            self.volume_due = null;
            self.volume_sent = true;
            return self.startJob(.change, &.{ "set-volume", sink, percent });
        }
        if (self.mute_due) |mute| {
            self.mute_due = null;
            return self.startJob(.change, &.{ "set-mute", sink, if (mute) "1" else "0" });
        }
        if (self.read_due and self.now() >= self.retry_at) {
            self.read_due = false;
            self.startJob(.read, &.{ "get-volume", sink });
        }
    }

    /// Takes what wpctl said once it has ended.
    fn settle(self: *DeviceControls, job: *const Job) void {
        if (job.outcome == .missing) {
            std.log.info("no {s} here: the volume is only stored", .{self.wpctl.?});
            self.wpctl = null;
            return;
        }
        const succeeded = job.outcome == .exited and job.code == 0;
        if (!succeeded) std.log.info("wpctl failed: {t}, {s}", .{ job.outcome, job.reason() });
        const has_newer = self.volume_due != null or self.mute_due != null;
        switch (self.task) {
            // A change that came meanwhile is newer than what was read.
            .read => if (parseSound(if (succeeded) job.output() else "")) |sound| {
                if (has_newer) return;
                self.levels.volume = sound.volume;
                self.levels.mute = sound.mute;
            } else if (self.retries < max_retries) {
                self.retries += 1;
                self.retry_at = self.now() + retry_ms;
                self.read_due = true;
            },
            // The levels show what the device has, so look when a change failed. Until there is an answer they are those from before.
            .change => {
                if (!succeeded) self.read_due = true;
                if (has_newer) return;
                defer self.sound_before = null;
                const before = self.sound_before orelse return;
                if (succeeded) return;
                self.refused = if (self.levels.volume != before.volume) .volume else .mute;
                self.levels.volume = before.volume;
                self.levels.mute = before.mute;
            },
        }
    }

    /// Takes over what is on. A radio that is on ends airplane mode: somebody turned it on elsewhere.
    fn readSwitches(self: *DeviceControls) void {
        // What is on its way counts.
        if (self.switches.isBusy()) return;
        const wifi = self.switches.isOn(.wifi);
        const bluetooth = self.switches.isOn(.bluetooth);
        if ((wifi orelse false) or (bluetooth orelse false)) self.levels.airplane = false;
        if (!self.levels.airplane) {
            if (wifi) |on| self.levels.wifi = on;
            if (bluetooth) |on| self.levels.bluetooth = on;
        }
        if (self.switches.hasPower(.ext_power)) |on| self.levels.ext_power = on;
        if (self.switches.hasPower(.grove_power)) |on| self.levels.grove_power = on;
    }

    /// Gives the radios and the 5 V what changed.
    fn applySwitches(self: *DeviceControls, before: *const Values, after: *const Values) void {
        inline for (.{ .wifi, .bluetooth }) |radio| {
            const on = after.isRadioOn(radio);
            if (on != before.isRadioOn(radio)) self.switches.set(radio, on);
        }
        inline for (.{ .ext_power, .grove_power }) |port| {
            const on = @field(after, @tagName(port));
            if (on != @field(before, @tagName(port))) self.switches.setPower(port, on) catch |err| {
                std.log.info("can't switch the 5 V of {t}: {t}", .{ @as(@import("switches.zig").Port, port), err });
                self.refused = port;
                // A port that isn't there can't be read either, so it is what it was before.
                @field(self.levels, @tagName(port)) = self.switches.hasPower(port) orelse @field(before, @tagName(port));
            };
        }
    }

    /// Reads what the device has now: the brightness and the switches at once, the sound with a later
    /// `poll`.
    pub fn refresh(self: *DeviceControls) void {
        self.readSwitches();
        self.readBrightness() catch |err| {
            std.log.info("can't read the backlight at {s}: {t}", .{ self.backlight.?, err });
            // Whether it is dark says the next look. A dark one is tried again anyway.
            if (!self.is_dark) self.lightUp();
        };
        self.read_due = true;
        self.retries = 0;
        self.retry_at = 0;
        self.advance();
    }

    fn isBusy(self: *const DeviceControls) bool {
        return self.job != null or self.switches.isBusy();
    }

    /// When `poll` wants to be called again, in milliseconds, or null when nothing is going on.
    pub fn pollInterval(self: *const DeviceControls) ?u32 {
        if (self.isBusy()) return poll_ms;
        return if (self.read_due) retry_ms else null;
    }

    /// Collects the programs that have ended and starts what is due. Never waits.
    pub fn poll(self: *DeviceControls) void {
        if (self.switches.poll()) self.readSwitches();
        const job = if (self.job) |*running| running else return self.advance();
        if (!job.finished()) return;
        self.settle(job);
        self.job = null;
        self.advance();
    }

    /// Says that the last change failed, or null when it didn't.
    pub fn refusal(self: *const DeviceControls) ?[]const u8 {
        if (self.switches.problem) |problem| return problem;
        return switch (self.refused orelse return null) {
            inline else => |control| comptime control.label() ++ " couldn't be changed.",
        };
    }

    /// The file has what was asked for when a radio or the sound refuses it later. Puts that into `kept`, so that
    /// `settings.saveChanges` writes what the device has in its place. Returns whether there is something to save, once for each refusal.
    pub fn recallRefused(self: *DeviceControls, kept: *Values) bool {
        const radios_failed = self.switches.problem != null and !self.switches.isBusy();
        const sound_failed = self.refused == .volume or self.refused == .mute;
        var found = false;
        inline for (.{ "wifi", "bluetooth", "airplane", "volume", "mute" }, 0..) |name, index| {
            const has_failed = if (index < 3) radios_failed else sound_failed;
            if (has_failed and @field(self.levels, name) != @field(self.saved, name)) {
                @field(kept, name) = @field(self.saved, name);
                @field(self.saved, name) = @field(self.levels, name);
                found = true;
            }
        }
        return found;
    }

    /// Waits until the last change has gone out, for a program that ends. It leaves the screen on.
    pub fn finish(self: *DeviceControls) void {
        if (self.is_dark) self.turnOn(0);
        self.read_due = false;
        while (self.isBusy()) {
            self.poll();
            if (self.isBusy()) self.io.sleep(.fromMilliseconds(5), .awake) catch return;
        }
    }

    /// Gives the device what changed between two values, and leaves the rest as it is.
    /// What it refuses at once is in the levels as it was, and `refused` names it.
    pub fn apply(self: *DeviceControls, before: *const Values, after: *const Values) void {
        self.levels = .of(after);
        self.refused = null;
        self.applySwitches(before, after);
        if (after.brightness != before.brightness) self.writeBrightness() catch |err| {
            std.log.info("can't change the brightness: {t}", .{err});
            // A computer without a backlight only keeps the brightness.
            if (self.isThereBacklight()) {
                self.refused = .brightness;
                self.levels.brightness = before.brightness;
                self.readBrightness() catch {};
            }
        };
        if ((after.volume != before.volume or after.mute != before.mute) and self.wpctl != null and self.sound_before == null)
            self.sound_before = .{ .volume = before.volume, .mute = before.mute };
        if (after.volume != before.volume) self.volume_due = after.volume;
        if (after.mute != before.mute) {
            self.mute_due = after.mute;
            self.volume_sent = false;
        }
        self.advance();
    }

    /// Takes over what another program has saved since: Settings changes the device itself, and
    /// then writes the file. What only the device knows stays.
    pub fn takeSaved(self: *DeviceControls, values: *const Values) void {
        const read: Levels = .of(values);
        inline for (comptime std.meta.fieldNames(Levels)) |field| {
            if (@field(read, field) != @field(self.saved, field)) @field(self.levels, field) = @field(read, field);
        }
        self.saved = read;
    }

    /// Keeps what a key changed in the settings file, and leaves the rest of it as Settings may have
    /// changed it.
    fn save(self: *DeviceControls, before: *Values, after: *Values) void {
        const path = self.settings_path orelse return;
        settings.saveChanges(self.io, path, before, after) catch |err| return std.log.info("can't save {s}: {t}", .{ path, err });
        self.saved = .of(after);
    }

    /// Does what an orange key asks. Returns the level to show, or nothing for a release and for a
    /// repeat between two steps.
    pub fn handleKey(self: *DeviceControls, event: events.KeyEvent) ?events.Level {
        if (!isLevelKey(event)) return null;
        const key = event.key.named;
        switch (event.phase()) {
            .release => return null,
            .press => self.repeats = 0,
            .repeat => {
                defer self.repeats +%= 1;
                if (key == .mute or self.repeats % repeats_per_step != 0) return null;
            },
        }
        var before: Values = .{};
        // Of a file that can't be read nothing is taken over.
        if (self.settings_path) |path| if (settings.read(self.io, path)) |values| {
            before = values;
            self.takeSaved(&before);
        } else |err| std.log.info("can't read {s}: {t}", .{ path, err });
        self.levels.put(&before);
        var after = before;
        switch (key) {
            .mute => after.mute = !after.mute,
            .quieter, .louder => after.change(.volume, key == .louder),
            .darker, .brighter => after.change(.brightness, key == .brighter),
            else => unreachable,
        }
        if (!std.meta.eql(before, after)) {
            self.apply(&before, &after);
            self.levels.put(&after);
            if (!std.meta.eql(before, after)) self.save(&before, &after);
        }
        return switch (key) {
            .darker, .brighter => .{ .kind = .brightness, .percent = self.levels.brightness },
            else => .{ .kind = if (self.levels.mute) .muted else .volume, .percent = self.levels.volume },
        };
    }
};

/// What Linux lists of a Turn Off or Restart: of the service that counts, or of a request whose service didn't start.
fn listLeaving(buffer: *[4096]u8, has_count: bool) []const u8 {
    if (has_count) return "/usr/lib/qubix/qubix-system\x00--leaving\x00restart-default-7\x00";
    var name: [leaving.Request.max_name]u8 = undefined;
    const request: leaving.Request = .init(std.testing.io, .restart, .default);
    var length: usize = 0;
    for (request.arguments("systemctl", .{}, &name)) |word| length += (std.fmt.bufPrint(buffer[length..], "{s}\x00", .{word}) catch unreachable).len;
    return buffer[0..length];
}

/// A device in a temporary folder: a backlight, a script in place of wpctl that writes down what it
/// is asked, and a settings file.
const Sample = struct {
    directory: std.testing.TmpDir,
    folder_buffer: [std.fs.max_path_bytes]u8 = undefined,
    folder: []const u8 = "",
    paths: [2][std.fs.max_path_bytes]u8 = undefined,

    const io = std.testing.io;
    const script =
        \\#!/bin/sh
        \\cd "$(dirname "$0")"
        \\echo "$1 $3" >> asked
        \\[ -e broken ] && exit 1
        \\[ "$1" = get-volume ] && cat sound
        \\exit 0
        \\
    ;

    fn open(self: *Sample, sound: []const u8, brightness: []const u8) !DeviceControls {
        self.folder = self.folder_buffer[0..try self.directory.dir.realPathFile(io, ".", &self.folder_buffer)];
        try self.directory.dir.writeFile(io, .{ .sub_path = "wpctl", .data = script, .flags = .{ .permissions = .executable_file } });
        try self.directory.dir.writeFile(io, .{ .sub_path = "sound", .data = sound });
        try self.directory.dir.writeFile(io, .{ .sub_path = "brightness", .data = brightness });
        try self.directory.dir.writeFile(io, .{ .sub_path = "max_brightness", .data = "200\n" });
        return .{
            .io = io,
            .wpctl = try std.fmt.bufPrint(&self.paths[0], "{s}/wpctl", .{self.folder}),
            .backlight = self.folder,
            .settings_path = try std.fmt.bufPrint(&self.paths[1], "{s}/settings.conf", .{self.folder}),
            // Another test can have a request under way.
            .processes = "/nowhere",
        };
    }

    fn expect(self: *Sample, name: []const u8, text: []const u8) !void {
        var buffer: [512]u8 = undefined;
        try std.testing.expectEqualStrings(text, self.directory.dir.readFile(io, name, &buffer) catch "");
    }
};

fn waitFor(controls: *DeviceControls) !void {
    for (0..2000) |_| {
        controls.poll();
        if (controls.pollInterval() == null) return;
        controls.io.sleep(.fromMilliseconds(2), .awake) catch {};
    }
    return error.StillBusy;
}

fn pressed(named: events.NamedKey) events.KeyEvent {
    return .{ .key = .{ .named = named }, .down = true };
}

test "what wpctl prints becomes a step and mute" {
    try std.testing.expectEqual(Sound{ .volume = 60, .mute = false }, parseSound("Volume: 0.60\n").?);
    try std.testing.expectEqual(Sound{ .volume = 60, .mute = true }, parseSound("Volume: 0.64 [MUTED]\n").?);
    try std.testing.expectEqual(Sound{ .volume = 100, .mute = false }, parseSound("Volume: 1.50\n").?);
    for ([_][]const u8{ "", "Volume:", "Volume: loud", "Volume: nan", "Volume: -1", "Error 0.5" }) |text| try std.testing.expectEqual(null, parseSound(text));
}

test "the levels are those of the device, and reading them changes nothing" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    var sample: Sample = .{ .directory = std.testing.tmpDir(.{}) };
    defer sample.directory.cleanup();
    var controls = try sample.open("Volume: 0.34 [MUTED]\n", "87\n");
    controls.refresh();
    try std.testing.expectEqual(40, controls.levels.brightness);
    try waitFor(&controls);
    try std.testing.expectEqual(Levels{ .volume = 30, .mute = true, .brightness = 40 }, controls.levels);
    try sample.expect("asked", "get-volume \n");
    try sample.expect("brightness", "87\n");
    try sample.expect("settings.conf", "");
    // A dark screen still shows the lowest step.
    try sample.directory.dir.writeFile(Sample.io, .{ .sub_path = "brightness", .data = "0\n" });
    controls.refresh();
    try std.testing.expectEqual(settings.min_brightness, controls.levels.brightness);
    try waitFor(&controls);
}

test "a backlight that is off gets the brightness of the settings, and one that is on stays" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    var sample: Sample = .{ .directory = std.testing.tmpDir(.{}) };
    defer sample.directory.cleanup();
    var controls = try sample.open("Volume: 0.34\n", "0\n");
    controls.levels.brightness = 70;
    controls.lightUp();
    try sample.expect("brightness", "140\n");
    controls.levels.brightness = 50;
    controls.lightUp();
    try sample.expect("brightness", "140\n");
    controls.backlight = null;
    controls.lightUp();
}

test "only what changed goes to the device, and raising the volume turns the sound on last" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    var sample: Sample = .{ .directory = std.testing.tmpDir(.{}) };
    defer sample.directory.cleanup();
    var controls = try sample.open("Volume: 0.34\n", "87\n");
    controls.refresh();
    try waitFor(&controls);
    try std.testing.expectEqual(events.Level{ .kind = .muted, .percent = 30 }, controls.handleKey(pressed(.mute)).?);
    try waitFor(&controls);
    // The volume stays at 34% until the user changes it.
    try sample.expect("asked", "get-volume \nset-mute 1\n");
    try std.testing.expectEqual(events.Level{ .kind = .volume, .percent = 40 }, controls.handleKey(pressed(.louder)).?);
    try waitFor(&controls);
    try sample.expect("asked", "get-volume \nset-mute 1\nset-volume 40%\nset-mute 0\n");
    try sample.expect("brightness", "87\n");
    try std.testing.expectEqual(events.Level{ .kind = .brightness, .percent = 50 }, controls.handleKey(pressed(.brighter)).?);
    try sample.expect("brightness", "100\n");
    const saved = settings.load(Sample.io, controls.settings_path.?);
    try std.testing.expectEqual(Levels{ .volume = 40, .mute = false, .brightness = 50 }, Levels.of(&saved));
}

test "the sound goes off before a new volume" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    var sample: Sample = .{ .directory = std.testing.tmpDir(.{}) };
    defer sample.directory.cleanup();
    var controls = try sample.open("Volume: 0.50\n", "100\n");
    controls.apply(&.{ .volume = 50 }, &.{ .volume = 90, .mute = true });
    controls.finish();
    try sample.expect("asked", "set-mute 1\nset-volume 90%\n");
}

test "holding louder while muted turns the sound on after the first step" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    var sample: Sample = .{ .directory = std.testing.tmpDir(.{}) };
    defer sample.directory.cleanup();
    var controls = try sample.open("Volume: 0.10\n", "100\n");
    controls.levels = .{ .volume = 10, .mute = true, .brightness = 100 };
    for (0..6) |_| _ = controls.handleKey(pressed(.louder));
    controls.finish();
    try sample.expect("asked", "set-volume 20%\nset-mute 0\nset-volume 70%\n");
}

test "of changes that come faster than wpctl, only the last one is still sent" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    var sample: Sample = .{ .directory = std.testing.tmpDir(.{}) };
    defer sample.directory.cleanup();
    var controls = try sample.open("Volume: 0.10\n", "100\n");
    controls.levels.volume = 10;
    for (0..6) |_| _ = controls.handleKey(pressed(.louder));
    controls.finish();
    try std.testing.expect(!controls.isBusy());
    try sample.expect("asked", "set-volume 20%\nset-volume 70%\n");
}

test "a held key steps on every third repeat, and mute only once" {
    var controls: DeviceControls = .{ .io = std.testing.io, .levels = .{ .volume = 20, .mute = false, .brightness = 50 } };
    var repeat = pressed(.louder);
    repeat.repeat = true;
    _ = controls.handleKey(pressed(.louder));
    var steps: usize = 0;
    for (0..9) |_| steps += @intFromBool(controls.handleKey(repeat) != null);
    try std.testing.expectEqual(3, steps);
    try std.testing.expectEqual(60, controls.levels.volume);
    // At the end of the scale the level still shows.
    controls.levels.volume = 100;
    try std.testing.expectEqual(100, controls.handleKey(pressed(.louder)).?.percent);
    _ = controls.handleKey(pressed(.mute));
    repeat = pressed(.mute);
    repeat.repeat = true;
    for (0..9) |_| try std.testing.expectEqual(null, controls.handleKey(repeat));
    try std.testing.expect(controls.levels.mute);
    try std.testing.expectEqual(null, controls.handleKey(.{ .key = .{ .named = .mute }, .down = false }));
    try std.testing.expectEqual(null, controls.handleKey(pressed(.up)));
}

test "without wpctl and a backlight the levels are kept and saved" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    var sample: Sample = .{ .directory = std.testing.tmpDir(.{}) };
    defer sample.directory.cleanup();
    var controls = try sample.open("", "");
    controls.wpctl = "qubix-no-such-program";
    controls.backlight = "/no/such/folder";
    controls.refresh();
    try waitFor(&controls);
    try std.testing.expect(controls.wpctl == null and !controls.hasBacklight());
    _ = controls.handleKey(pressed(.quieter));
    _ = controls.handleKey(pressed(.darker));
    try std.testing.expect(!controls.isBusy());
    const saved = settings.load(Sample.io, controls.settings_path.?);
    try std.testing.expectEqual(40, saved.volume);
    try std.testing.expectEqual(60, saved.brightness);
}

test "when a change fails, the levels show what the device has" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    var sample: Sample = .{ .directory = std.testing.tmpDir(.{}) };
    defer sample.directory.cleanup();
    var controls = try sample.open("Volume: 0.20\n", "100\n");
    try sample.directory.dir.writeFile(Sample.io, .{ .sub_path = "broken", .data = "" });
    _ = controls.handleKey(pressed(.louder));
    try std.testing.expectEqual(60, controls.levels.volume);
    // The first call fails, and the read that follows it is answered.
    while (!controls.job.?.finished()) try Sample.io.sleep(.fromMilliseconds(2), .awake);
    controls.settle(&controls.job.?);
    controls.job = null;
    try sample.directory.dir.deleteFile(Sample.io, "broken");
    controls.advance();
    try waitFor(&controls);
    try std.testing.expectEqual(null, controls.pollInterval());
    try std.testing.expectEqual(20, controls.levels.volume);
    try sample.expect("asked", "set-volume 60%\nget-volume \n");
}

test "a change that is refused, and can't be read either, leaves what was there" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    var sample: Sample = .{ .directory = std.testing.tmpDir(.{}) };
    defer sample.directory.cleanup();
    const io = Sample.io;
    var controls = try sample.open("Volume: 0.50\n", "140\n");
    // Folders where the files should be, so that nothing can be written or read.
    try sample.directory.dir.deleteFile(io, "brightness");
    try sample.directory.dir.createDirPath(io, "brightness");
    try sample.directory.dir.createDirPath(io, "ports/grove_5v_out/brightness");
    var ports_buffer: [std.fs.max_path_bytes]u8 = undefined;
    controls.switches = .{ .io = io, .ports = try std.fmt.bufPrint(&ports_buffer, "{s}/ports", .{sample.folder}) };
    const before: Values = .{ .ext_power = true };
    for ([_]settings.Control{ .brightness, .ext_power, .grove_power }) |control| {
        var after = before;
        after.change(control, control == .grove_power);
        try std.testing.expect(!std.meta.eql(before, after));
        controls.apply(&before, &after);
        try std.testing.expectEqual(control, controls.refused.?);
        try std.testing.expectEqual(Levels.of(&before), controls.levels);
    }
    try std.testing.expectEqualStrings("Grove Power couldn't be changed.", controls.refusal().?);
    // Several changes on their way: what was before the first one counts.
    try sample.directory.dir.writeFile(io, .{ .sub_path = "broken", .data = "" });
    var kept = before;
    var values = before;
    for (0..3) |_| {
        const last = values;
        values.change(.volume, true);
        controls.apply(&last, &values);
        controls.saved = .of(&values);
    }
    for (0..2000) |_| {
        controls.poll();
        if (controls.retries > 0) break;
        io.sleep(.fromMilliseconds(2), .awake) catch {};
    }
    try std.testing.expectEqual(50, controls.levels.volume);
    try std.testing.expectEqualStrings("Volume couldn't be changed.", controls.refusal().?);
    // The file has what was asked for, once.
    try std.testing.expect(controls.recallRefused(&kept) and kept.volume == 80);
    try std.testing.expect(!controls.recallRefused(&kept));
}

test "an orange key takes nothing over from settings that can't be read" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    var sample: Sample = .{ .directory = std.testing.tmpDir(.{}) };
    defer sample.directory.cleanup();
    var controls = try sample.open("Volume: 0.20\n", "100\n");
    try settings.save(Sample.io, controls.settings_path.?, &.{ .volume = 20, .brightness = 50, .theme = .orange });
    controls.levels = .of(&settings.load(Sample.io, controls.settings_path.?));
    controls.saved = controls.levels;
    const path = controls.settings_path.?;
    controls.settings_path = sample.folder;
    try std.testing.expectEqual(events.Level{ .kind = .volume, .percent = 30 }, controls.handleKey(pressed(.louder)).?);
    controls.settings_path = path;
    try std.testing.expectEqual(events.Level{ .kind = .brightness, .percent = 60 }, controls.handleKey(pressed(.brighter)).?);
    try waitFor(&controls);
    try std.testing.expectEqual(Values{ .volume = 20, .brightness = 60, .theme = .orange }, settings.load(Sample.io, path));
}

test "the volume is asked for again while PipeWire isn't there yet" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    var sample: Sample = .{ .directory = std.testing.tmpDir(.{}) };
    defer sample.directory.cleanup();
    var controls = try sample.open("Volume: 0.20\n", "100\n");
    try sample.directory.dir.writeFile(Sample.io, .{ .sub_path = "broken", .data = "" });
    controls.refresh();
    for (0..2000) |_| {
        controls.poll();
        if (!controls.isBusy()) break;
        try Sample.io.sleep(.fromMilliseconds(2), .awake);
    }
    try std.testing.expectEqual(retry_ms, controls.pollInterval().?);
    try sample.directory.dir.deleteFile(Sample.io, "broken");
    controls.retry_at = 0;
    try waitFor(&controls);
    try std.testing.expectEqual(20, controls.levels.volume);
}

test "a key goes on from what Settings changed, and keeps its other settings" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    var sample: Sample = .{ .directory = std.testing.tmpDir(.{}) };
    defer sample.directory.cleanup();
    var controls = try sample.open("Volume: 0.20\n", "100\n");
    const path = controls.settings_path.?;
    controls.refresh();
    try waitFor(&controls);
    // The file still has the volume of before: the device's own counts.
    try std.testing.expectEqual(30, controls.handleKey(pressed(.louder)).?.percent);
    controls.finish();
    try settings.save(Sample.io, path, &.{ .volume = 80, .key_repeat = false });
    try std.testing.expectEqual(90, controls.handleKey(pressed(.louder)).?.percent);
    controls.finish();
    const saved = settings.load(Sample.io, path);
    try std.testing.expect(saved.volume == 90 and !saved.key_repeat);
}

test "the backlight goes off after the screen timeout, and the first key only turns it on" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    var sample: Sample = .{ .directory = std.testing.tmpDir(.{}) };
    defer sample.directory.cleanup();
    var controls = try sample.open("Volume: 0.50\n", "100\n");
    controls.refresh();
    try waitFor(&controls);
    try settings.save(Sample.io, controls.settings_path.?, &.{ .screen_timeout = .@"30s", .brightness = 50 });
    const letter: events.KeyEvent = .{ .key = .{ .character = 'a' }, .down = true };
    const up: events.KeyEvent = .{ .key = .{ .character = 'a' }, .down = false };
    try std.testing.expect(!controls.followIdle(0, false));
    try std.testing.expect(!controls.wakes(letter, 10_000));
    try std.testing.expect(!controls.followIdle(39_000, false));
    // An app that keeps the screen on starts the time over.
    try std.testing.expect(!controls.followIdle(41_000, true));
    try std.testing.expect(!controls.followIdle(70_000, false));
    // While the seconds of Turn Off count, a dark screen would say that the power may go.
    try sample.directory.dir.createDirPath(Sample.io, "proc/7");
    try sample.directory.dir.writeFile(Sample.io, .{ .sub_path = "proc/7/cmdline", .data = "/usr/lib/qubix/qubix-system\x00--leaving\x00off-default-7\x00" });
    var processes_buffer: [std.fs.max_path_bytes]u8 = undefined;
    controls.processes = processes_buffer[0..try sample.directory.dir.realPathFile(Sample.io, "proc", &processes_buffer)];
    try std.testing.expect(!controls.followIdle(71_000, false));
    try std.testing.expect(!controls.followIdle(300_000, false));
    try sample.expect("brightness", "100\n");
    try sample.directory.dir.deleteFile(Sample.io, "proc/7/cmdline");
    // What was behind the count gets its own time.
    try std.testing.expect(!controls.followIdle(301_000, false));
    try std.testing.expect(!controls.followIdle(329_000, false));
    try std.testing.expect(controls.followIdle(330_000, false));
    try sample.expect("brightness", "0\n");
    // Reading the levels meanwhile keeps the brightness that was chosen.
    controls.refresh();
    try std.testing.expectEqual(50, controls.levels.brightness);
    try waitFor(&controls);

    try std.testing.expect(controls.wakes(up, 80_000));
    try sample.expect("brightness", "0\n");
    try std.testing.expect(controls.wakes(letter, 81_000));
    try sample.expect("brightness", "100\n");
    try std.testing.expect(controls.wakes(up, 81_100));
    try std.testing.expect(!controls.wakes(letter, 82_000));

    // Never means never, and a change of Settings counts from then on.
    try settings.save(Sample.io, controls.settings_path.?, &.{ .screen_timeout = .never });
    try std.testing.expect(!controls.followIdle(900_000, false));
    try settings.save(Sample.io, controls.settings_path.?, &.{ .screen_timeout = .@"5min" });
    try std.testing.expect(controls.followIdle(902_000, false));
    // A program that ends leaves the screen on.
    controls.finish();
    try sample.expect("brightness", "100\n");
}

test "the count of an empty battery lights the screen, and asks the battery once more at its end" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    var sample: Sample = .{ .directory = std.testing.tmpDir(.{}) };
    defer sample.directory.cleanup();
    var controls = try sample.open("Volume: 0.50\n", "45\n");
    const folder = &sample.directory.dir;
    for ([_][]const u8{ "proc/7", "supplies/bq27220-0" }) |name| try folder.createDirPath(Sample.io, name);
    var processes_buffer: [std.fs.max_path_bytes]u8 = undefined;
    controls.processes = processes_buffer[0..try folder.realPathFile(Sample.io, "proc", &processes_buffer)];
    var supplies_buffer: [std.fs.max_path_bytes]u8 = undefined;
    controls.power_supplies = supplies_buffer[0..try folder.realPathFile(Sample.io, "supplies", &supplies_buffer)];
    try folder.writeFile(Sample.io, .{ .sub_path = "supplies/bq27220-0/type", .data = "Battery\n" });
    try folder.writeFile(Sample.io, .{ .sub_path = "supplies/bq27220-0/present", .data = "1\n" });

    const empty: DeviceStatus = .{ .battery = 3 };
    controls.is_dark = true;
    // A warning lets a dark screen be.
    _ = controls.followBattery(.{ .battery = 4 }, 0);
    try std.testing.expect(controls.is_dark);
    const Case = struct { capacity: []const u8 = "2\n", status: []const u8 = "Discharging\n", is_empty: bool = false };
    for ([_]Case{ .{ .is_empty = true }, .{ .status = "Charging\n" }, .{ .status = "Not charging\n" }, .{ .status = "Full\n" }, .{ .status = "Unknown\n" }, .{ .status = "" }, .{ .capacity = "40\n" }, .{ .capacity = "\n" } }) |case| {
        try folder.writeFile(Sample.io, .{ .sub_path = "supplies/bq27220-0/capacity", .data = case.capacity });
        try folder.writeFile(Sample.io, .{ .sub_path = "supplies/bq27220-0/status", .data = case.status });
        controls.battery = .{};
        _ = controls.followBattery(empty, 0);
        try std.testing.expect(!controls.is_dark);
        try std.testing.expect(!controls.isBatteryEmpty(0));
        const over = low_battery.count_ms;
        _ = controls.followBattery(empty, over);
        try std.testing.expectEqual(case.is_empty, controls.isBatteryEmpty(over));
        if (case.is_empty) continue;
        // What the system knows is old. It lights no screen, until a newer charge could have come and still says so.
        controls.is_dark = true;
        try std.testing.expectEqual(events.LowBattery.none, controls.followBattery(empty, over));
        try std.testing.expectEqual(events.LowBattery.none, controls.followBattery(.{ .battery = 3, .battery_unknown = true }, over + low_battery.doubt_ms));
        try std.testing.expect(controls.is_dark);
        try std.testing.expectEqual(15, controls.followBattery(empty, over + low_battery.doubt_ms).count);
    }
}

fn expectPutOff(has_count: bool) !void {
    var sample: Sample = .{ .directory = std.testing.tmpDir(.{}) };
    defer sample.directory.cleanup();
    var controls = try sample.open("Volume: 0.50\n", "45\n");
    const folder = &sample.directory.dir;
    try folder.createDirPath(Sample.io, "proc/7");
    var processes_buffer: [std.fs.max_path_bytes]u8 = undefined;
    controls.processes = processes_buffer[0..try folder.realPathFile(Sample.io, "proc", &processes_buffer)];
    var list: [4096]u8 = undefined;
    try folder.writeFile(Sample.io, .{ .sub_path = "proc/7/cmdline", .data = listLeaving(&list, has_count) });
    const empty: DeviceStatus = .{ .battery = 3 };
    const over = low_battery.count_ms;
    for (0..3) |round| {
        const at: i64 = @as(i64, @intCast(round)) * over;
        _ = controls.followBattery(empty, at);
        try std.testing.expect(!controls.isBatteryEmpty(at));
        _ = controls.followBattery(empty, at + over);
        try std.testing.expect(!controls.isBatteryEmpty(at + over));
        try std.testing.expectEqual(events.LowBattery{ .count = 15 }, controls.battery.warning);
    }
    // Linux refused that one, or its user didn't type the password. The battery is empty all the same.
    try folder.deleteFile(Sample.io, "proc/7/cmdline");
    _ = controls.followBattery(empty, 4 * over - 1);
    try std.testing.expect(!controls.isBatteryEmpty(4 * over - 1));
    _ = controls.followBattery(empty, 4 * over);
    try std.testing.expect(controls.isBatteryEmpty(4 * over));
}

test "a Turn Off or Restart that is on its way puts the end of the battery's count off, and doesn't take its place" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    for ([_]bool{ true, false }) |has_count| try expectPutOff(has_count);
}

test "a backlight without a range is dark until it has one, and one that nobody can read yet is looked at again" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const enter: events.KeyEvent = .{ .key = .{ .named = .enter }, .down = true };
    const Case = struct { max: []const u8 = "200\n", brightness: []const u8, is_dark: bool };
    for ([_]Case{
        .{ .max = "0\n", .brightness = "0\n", .is_dark = true },
        .{ .max = "\n", .brightness = "0\n", .is_dark = true },
        // It can be on, so the keys work.
        .{ .brightness = "\n", .is_dark = false },
        .{ .max = "0\n", .brightness = "\n", .is_dark = false },
    }) |case| {
        errdefer std.debug.print("{s}{s}", .{ case.max, case.brightness });
        var sample: Sample = .{ .directory = std.testing.tmpDir(.{}) };
        defer sample.directory.cleanup();
        const folder = &sample.directory.dir;
        var controls = try sample.open("Volume: 0.50\n", case.brightness);
        controls.levels.brightness = 70;
        try folder.writeFile(Sample.io, .{ .sub_path = "max_brightness", .data = case.max });
        controls.lightUp();
        controls.refresh();
        try waitFor(&controls);
        try std.testing.expectEqual(case.is_dark, controls.is_dark);
        try std.testing.expectEqual(case.is_dark, controls.wakes(enter, 10_000));
        controls.waking = null;
        // Now it can be read, and is off.
        _ = controls.followIdle(20_000, false);
        try folder.writeFile(Sample.io, .{ .sub_path = "brightness", .data = "0\n" });
        try std.testing.expect(controls.idleWait(20_000).? <= light_ms);
        try folder.writeFile(Sample.io, .{ .sub_path = "max_brightness", .data = "0\n" });
        _ = controls.followIdle(21_000, false);
        try std.testing.expect(controls.is_dark and controls.wakes(enter, 21_100));
        controls.waking = null;
        try folder.writeFile(Sample.io, .{ .sub_path = "max_brightness", .data = "200\n" });
        _ = controls.followIdle(22_100, false);
        try std.testing.expect(!controls.is_dark and !controls.wakes(enter, 22_200));
        try sample.expect("brightness", "140\n");
    }
    // The lowest step of a backlight with few of them is no darkness.
    var sample: Sample = .{ .directory = std.testing.tmpDir(.{}) };
    defer sample.directory.cleanup();
    var controls = try sample.open("Volume: 0.50\n", "0\n");
    try sample.directory.dir.writeFile(Sample.io, .{ .sub_path = "max_brightness", .data = "1\n" });
    controls.levels.brightness = settings.min_brightness;
    controls.lightUp();
    try sample.expect("brightness", "1\n");
}

test "a backlight whose folder can't be opened at the start is looked for again, and the keys work until it is found dark" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const enter: events.KeyEvent = .{ .key = .{ .named = .enter }, .down = true };
    for ([_]bool{ true, false }) |is_missing| {
        var sample: Sample = .{ .directory = std.testing.tmpDir(.{}) };
        defer sample.directory.cleanup();
        const folder = &sample.directory.dir;
        var controls = try sample.open("Volume: 0.50\n", "100\n");
        try folder.createDirPath(Sample.io, "class/light");
        for ([_][2][]const u8{ .{ "brightness", "0\n" }, .{ "max_brightness", "200\n" } }) |file| {
            var path: [40]u8 = undefined;
            try folder.writeFile(Sample.io, .{ .sub_path = try std.fmt.bufPrint(&path, "class/light/{s}", .{file[0]}), .data = file[1] });
        }
        var path_buffer: [std.fs.max_path_bytes]u8 = undefined;
        controls.backlight = try std.fmt.bufPrint(&path_buffer, "{s}/class/light", .{sample.folder});
        controls.levels.brightness = 70;
        if (is_missing) try folder.rename("class/light", folder.*, "gone", Sample.io) else try folder.setFilePermissions(Sample.io, "class", .fromMode(0), .{});
        // Root may open every folder.
        if (!is_missing) if (Dir.cwd().openDir(Sample.io, controls.backlight.?, .{})) |opened| {
            var open_folder = opened;
            open_folder.close(Sample.io);
            continue;
        } else |_| {};
        controls.lightUp();
        controls.refresh();
        try waitFor(&controls);
        try std.testing.expectEqual(!is_missing, controls.hasBacklight());
        // The guide says once a second, so these are numbers and not the constant.
        for ([_]i64{ 5000, 6000, 7000 }) |now_ms| {
            try std.testing.expect(!controls.followIdle(now_ms, false));
            try std.testing.expect(!controls.wakes(enter, now_ms));
            try std.testing.expectEqual(1000, controls.idleWait(now_ms).?);
        }
        if (is_missing) try folder.rename("gone", folder.*, "class/light", Sample.io) else try folder.setFilePermissions(Sample.io, "class", .fromMode(0o755), .{});
        _ = controls.followIdle(7999, false);
        try sample.expect("class/light/brightness", "0\n");
        _ = controls.followIdle(8000, false);
        try std.testing.expect(controls.hasBacklight() and !controls.is_dark and !controls.is_unsure);
        try sample.expect("class/light/brightness", "140\n");
    }
}

test "while the backlight doesn't turn on no key does anything, and it is tried again until it works" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    var sample: Sample = .{ .directory = std.testing.tmpDir(.{}) };
    defer sample.directory.cleanup();
    var controls = try sample.open("Volume: 0.50\n", "100\n");
    controls.refresh();
    try waitFor(&controls);
    try settings.save(Sample.io, controls.settings_path.?, &.{ .screen_timeout = .@"30s" });
    const folder = &sample.directory.dir;
    const down: events.KeyEvent = .{ .key = .{ .named = .enter }, .down = true };
    const up: events.KeyEvent = .{ .key = .{ .named = .enter }, .down = false };
    for ([_]bool{ true, false }) |comes_up_first| {
        controls.used_at = null;
        _ = controls.followIdle(0, false);
        try std.testing.expect(controls.followIdle(30_000, false));
        try std.testing.expectEqual(null, controls.idleWait(30_000));
        try folder.rename("max_brightness", folder.*, "gone", Sample.io);
        try std.testing.expect(controls.wakes(down, 40_000));
        try std.testing.expect(controls.is_dark);
        if (comes_up_first) try std.testing.expect(controls.wakes(up, 40_100));
        try std.testing.expectEqual(500, controls.idleWait(40_500));
        // Another key tries it too.
        try std.testing.expect(!controls.followIdle(41_000, false));
        try std.testing.expect(controls.is_dark);
        try sample.expect("brightness", "0\n");
        try folder.rename("gone", folder.*, "max_brightness", Sample.io);
        try std.testing.expect(!controls.followIdle(41_500, false));
        try std.testing.expect(controls.is_dark);
        try std.testing.expect(!controls.followIdle(42_000, false));
        try std.testing.expect(!controls.is_dark);
        try sample.expect("brightness", "100\n");
        // The key of the first try does nothing until it is up. The next one is a key as always.
        if (!comes_up_first) try std.testing.expect(controls.wakes(up, 42_100));
        try std.testing.expect(!controls.wakes(down, 42_200));
        try std.testing.expect(!controls.wakes(up, 42_300));
        controls.looked_at = -idle_ms;
        controls.look_at = null;
    }
    // What can't be turned on again isn't turned off: neither by the timeout nor for a screenshot.
    for ([_]?[]const u8{ null, "0\n" }) |max| {
        try folder.rename("max_brightness", folder.*, "gone", Sample.io);
        if (max) |text| try folder.writeFile(Sample.io, .{ .sub_path = "max_brightness", .data = text });
        controls.blink(50_000);
        controls.used_at = 0;
        controls.look_at = 0;
        try std.testing.expect(!controls.followIdle(60_000, false));
        try std.testing.expect(!controls.is_dark);
        try sample.expect("brightness", "100\n");
        try folder.rename("gone", folder.*, "max_brightness", Sample.io);
    }
    // The count of an empty battery goes on in the dark.
    try folder.rename("max_brightness", folder.*, "gone", Sample.io);
    controls.is_dark = true;
    try std.testing.expectEqual(15, controls.followBattery(.{ .battery = 3 }, 50_200).count);
    try std.testing.expect(controls.is_dark);
    try folder.rename("gone", folder.*, "max_brightness", Sample.io);
    try std.testing.expectEqual(14, controls.followBattery(.{ .battery = 3 }, 51_200).count);
    try std.testing.expect(!controls.is_dark);
}

test "without a key the backlight goes off on time, when nothing but idleWait asks for a look" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    var sample: Sample = .{ .directory = std.testing.tmpDir(.{}) };
    defer sample.directory.cleanup();
    var controls = try sample.open("Volume: 0.50\n", "100\n");
    controls.processes = "/nowhere";
    try settings.save(Sample.io, controls.settings_path.?, &.{ .screen_timeout = .@"30s" });
    var now_ms: i64 = 5000;
    try std.testing.expect(!controls.followIdle(now_ms, false));
    const letter: events.KeyEvent = .{ .key = .{ .character = 'a' }, .down = true };
    _ = controls.wakes(letter, 6400);
    var looks: usize = 1;
    while (true) : (looks += 1) {
        now_ms += controls.idleWait(now_ms).?;
        if (controls.followIdle(now_ms, false)) break;
        try std.testing.expect(looks < 30);
    }
    try std.testing.expectEqual(36_400, now_ms);
    // Until the key, and in the last 15 seconds, when a count may have come.
    try std.testing.expect(looks <= 18);
}

fn expectLit(has_count: bool) !void {
    var sample: Sample = .{ .directory = std.testing.tmpDir(.{}) };
    defer sample.directory.cleanup();
    var controls = try sample.open("Volume: 0.50\n", "45\n");
    try settings.save(Sample.io, controls.settings_path.?, &.{ .screen_timeout = .@"30s", .brightness = 45 });
    const folder = &sample.directory.dir;
    try folder.createDirPath(Sample.io, "proc/7");
    var processes_buffer: [std.fs.max_path_bytes]u8 = undefined;
    controls.processes = processes_buffer[0..try folder.realPathFile(Sample.io, "proc", &processes_buffer)];
    // The last key is at 0. The looks come at a time of their own, as the count does.
    var ends_ms: i64 = 500;
    while (ends_ms < 65_000) : (ends_ms += 1_310) {
        errdefer std.debug.print("the count ended at {d} ms\n", .{ends_ms});
        controls.used_at = null;
        controls.looked_at = -idle_ms;
        controls.look_at = null;
        controls.is_dark = false;
        var list: [4096]u8 = undefined;
        try folder.writeFile(Sample.io, .{ .sub_path = "proc/7/cmdline", .data = listLeaving(&list, has_count) });
        var is_counting = true;
        var now_ms: i64 = 0;
        while (!controls.followIdle(now_ms, false)) : (now_ms += 100) {
            if (is_counting and now_ms >= ends_ms) {
                try folder.deleteFile(Sample.io, "proc/7/cmdline");
                is_counting = false;
            }
            try std.testing.expect(now_ms < 200_000);
        }
        try std.testing.expect(!is_counting);
        // It goes dark, neither too soon nor much later than after a key.
        try std.testing.expect(now_ms - ends_ms >= after_count_ms - idle_ms and now_ms - ends_ms <= 31_000);
    }
}

test "whenever a Turn Off ends, with a count or without, the screen stays on long enough to see what is there then" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    for ([_]bool{ true, false }) |has_count| try expectLit(has_count);
}

test "the emulator only stores the levels, unless a stand-in is named" {
    var environment: std.process.Environ.Map = .init(std.testing.allocator);
    defer environment.deinit();
    try environment.put("QUBIX_FRAMEBUFFER", "frame");
    const values: Values = .{ .volume = 80 };
    const stored: DeviceControls = .init(std.testing.io, &environment, null, &values);
    try std.testing.expect(stored.wpctl == null and stored.backlight == null);
    try std.testing.expectEqual(80, stored.levels.volume);
    try environment.put("QUBIX_WPCTL", "/sample/wpctl");
    try environment.put("QUBIX_BACKLIGHT", "/sample/backlight");
    const named: DeviceControls = .init(std.testing.io, &environment, null, &values);
    // The battery of a computer never ends the count of the emulator, which has a simulated one.
    try environment.put("QUBIX_FRAMEBUFFER", "frame");
    try environment.put("QUBIX_HARDWARE", "real");
    const emulated: DeviceControls = .init(std.testing.io, &environment, null, &values);
    try std.testing.expectEqual(null, emulated.power_supplies);
    try std.testing.expectEqualStrings("/sample/wpctl", named.wpctl.?);
    try std.testing.expectEqualStrings("/sample/backlight", named.backlight.?);
}

test "the radios and the 5 V follow the device, and airplane mode turns both radios off" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var buffer: [std.fs.max_path_bytes]u8 = undefined;
    const folder = buffer[0..try directory.dir.realPathFile(io, ".", &buffer)];
    try directory.dir.createDirPath(io, "wlan");
    try directory.dir.createDirPath(io, "ext_5v_out");
    for ([_][]const u8{ "wlan/type", "wlan/soft", "ext_5v_out/brightness" }, [_][]const u8{ "wlan\n", "0\n", "0\n" }) |name, data|
        try directory.dir.writeFile(io, .{ .sub_path = name, .data = data });
    const script = "#!/bin/sh\ncd \"$(dirname \"$0\")\"\necho \"$*\" >> asked\n[ -e broken ] && exit 1\n[ $3 = on ]\necho $? > wlan/soft\n";
    try directory.dir.writeFile(io, .{ .sub_path = "program", .data = script, .flags = .{ .permissions = .executable_file } });
    var path_buffer: [std.fs.max_path_bytes]u8 = undefined;
    const program = try std.fmt.bufPrint(&path_buffer, "{s}/program", .{folder});
    var controls: DeviceControls = .{ .io = io, .switches = .{ .io = io, .radios = folder, .ports = folder, .nmcli = program, .rfkill = program, .bluetoothctl = program } };

    // Stored as off and as in airplane mode, but the device has Wi-Fi on.
    var values: Values = .{ .wifi = false, .bluetooth = true, .airplane = true };
    controls.levels = .of(&values);
    controls.refresh();
    controls.levels.put(&values);
    try std.testing.expect(values.wifi and !values.airplane);

    var after = values;
    after.change(.airplane, true);
    after.change(.ext_power, true);
    controls.apply(&values, &after);
    controls.finish();
    var text: [256]u8 = undefined;
    try std.testing.expectEqualStrings("radio wifi off\nblock bluetooth\n", try directory.dir.readFile(io, "asked", &text));
    try std.testing.expectEqualStrings("1\n", try directory.dir.readFile(io, "ext_5v_out/brightness", &text));
    // It stays, and so does what the radios go back to.
    try std.testing.expect(controls.levels.airplane and controls.levels.wifi and controls.levels.bluetooth and controls.levels.ext_power);

    // A change that is refused shows what the device has.
    try directory.dir.writeFile(io, .{ .sub_path = "broken", .data = "" });
    values = after;
    after.change(.wifi, true);
    controls.apply(&values, &after);
    controls.finish();
    try std.testing.expect(!controls.levels.wifi and controls.switches.problem != null);
}
