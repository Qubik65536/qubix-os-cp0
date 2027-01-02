//! The Settings screen: the groups with a summary of each, the rows of one group, the order of
//! Quick Controls, and the pages that some rows open.

const std = @import("std");
const kit = @import("kit");
const Bluetooth = @import("bluetooth.zig").Bluetooth;
const Facts = @import("facts.zig").Facts;
const Licences = @import("licences.zig").Licences;
const Services = @import("services.zig").Services;
const Updates = @import("updates.zig").Updates;
const Wifi = @import("wifi.zig").Wifi;
const zone_pages = @import("zone_page.zig");

const settings = kit.settings;
const Control = settings.Control;
const Values = settings.Values;

const order_size = settings.default_order.len;

/// One setting in a group.
pub const Row = enum {
    brightness,
    screen_timeout,
    theme,
    volume,
    mute,
    audio_output,
    audio_input,
    wifi,
    networks,
    bluetooth,
    devices,
    airplane,
    ethernet,
    adb,
    key_repeat,
    external_keyboards,
    battery,
    ext_power,
    grove_power,
    restart,
    power_off,
    network_time,
    clock,
    time_zone,
    about,
    storage,
    updates,
    licences,
    start_with,
    stock_launcher,

    const Kind = enum {
        /// Z and C change it, and it is kept in the settings file.
        value,
        /// A switch that Linux keeps.
        linux,
        /// Enter opens a page.
        page,
        /// Enter does it, after a question.
        action,
    };

    fn kind(self: Row) Kind {
        return switch (self) {
            .ethernet, .adb, .network_time, .start_with => .linux,
            .audio_output, .audio_input, .networks, .devices, .battery, .clock, .time_zone, .about, .storage, .updates, .licences => .page,
            .restart, .power_off, .stock_launcher => .action,
            else => .value,
        };
    }

    /// What a row is for, when its choices don't say it.
    fn note(self: Row) []const u8 {
        return switch (self) {
            .audio_output => "Choose where the sound goes.",
            .audio_input => "Choose the microphone.",
            .networks => "Join, leave and forget networks.",
            .devices => "Pair headphones, keyboards and more.",
            .battery => "See its charge, health and time left.",
            .restart => "Apps save and close first.",
            .power_off => "Do it before the power switch.",
            .clock => "Set it here when no network does.",
            .time_zone => "Choose the place whose time it shows.",
            .about => "See the device's names and versions.",
            .storage => "See how much room the card has.",
            .updates => "Get newer packages from Debian.",
            .licences => "See who made Qubix OS and its parts.",
            .adb => "It lets a computer connect over USB.",
            .start_with => "This opens when the device starts.",
            .stock_launcher => "It opens now, and apps here close.",
            .ethernet => "It needs the side switch on Host.",
            .external_keyboards => "Use USB or Bluetooth ones in any app.",
            else => "",
        };
    }

    /// The same setting as Search names it.
    fn setting(self: Row) settings.Setting {
        return std.meta.stringToEnum(settings.Setting, @tagName(self)).?;
    }

    fn label(self: Row) []const u8 {
        return switch (self) {
            // In the group Sound the rest of the name is clear, and the value needs the room.
            .audio_output => "Output",
            .audio_input => "Input",
            else => self.setting().label(),
        };
    }

    /// The Quick Control of the same setting, which changes the same way on Home.
    fn control(self: Row) ?Control {
        return std.meta.stringToEnum(Control, @tagName(self));
    }
};

pub const Group = enum {
    display,
    sound,
    wireless,
    wired,
    keys,
    power,
    date_time,
    quick_controls,
    device,
    launcher,

    fn label(self: Group) []const u8 {
        return switch (self) {
            .display => "Display",
            .sound => "Sound",
            .wireless => "Wireless",
            .wired => "Wired",
            .keys => "Keys",
            .power => "Power",
            .date_time => "Date and Time",
            .quick_controls => "Quick Controls",
            .device => "Device",
            .launcher => "Launcher",
        };
    }

    fn title(self: Group) []const u8 {
        return switch (self) {
            .quick_controls => "Settings / Order",
            .date_time => "Settings / Date",
            inline else => |group| "Settings / " ++ comptime group.label(),
        };
    }

    /// The rows of the group. Quick Controls has its own list instead.
    fn rows(self: Group) []const Row {
        return switch (self) {
            .display => &.{ .brightness, .screen_timeout, .theme },
            .sound => &.{ .volume, .mute, .audio_output, .audio_input },
            .wireless => &.{ .wifi, .networks, .bluetooth, .devices, .airplane },
            .wired => &.{ .ethernet, .adb },
            .keys => &.{ .key_repeat, .external_keyboards },
            .power => &.{ .battery, .ext_power, .grove_power, .restart, .power_off },
            .date_time => &.{ .network_time, .clock, .time_zone },
            .device => &.{ .about, .storage, .updates, .licences },
            .launcher => &.{ .start_with, .stock_launcher },
            .quick_controls => &.{},
        };
    }

    /// How many rows the cursor can be on.
    fn length(self: Group) usize {
        return if (self == .quick_controls) order_size else self.rows().len;
    }
};

const group_count = std.meta.fieldNames(Group).len;
/// How many groups show at once. The list scrolls.
const shown_groups = 6;

const percent_labels = [_][]const u8{ "0", "10", "20", "30", "40", "50", "60", "70", "80", "90", "100" };
const brightness_offset = settings.min_brightness / settings.percent_step;

/// How many values a row can have, in the order Z and C step through them.
fn choiceCount(row: Row) usize {
    return switch (row) {
        .brightness => percent_labels.len - brightness_offset,
        .volume => percent_labels.len,
        .screen_timeout => std.meta.fieldNames(settings.ScreenTimeout).len,
        .theme => std.meta.fieldNames(kit.BuiltInTheme).len,
        else => 2,
    };
}

fn choiceLabel(row: Row, index: usize) []const u8 {
    return switch (row) {
        .brightness => percent_labels[index + brightness_offset],
        .volume => percent_labels[index],
        .screen_timeout => @as(settings.ScreenTimeout, @fromBackingInt(@intCast(index))).label(),
        .theme => settings.themeLabel(@fromBackingInt(@intCast(index))),
        else => if (index == 1) "On" else "Off",
    };
}

/// The index of the row's value among its choices.
fn currentChoice(values: *const Values, row: Row) usize {
    return switch (row) {
        .brightness => values.brightness / settings.percent_step - brightness_offset,
        .volume => values.volume / settings.percent_step,
        .screen_timeout => @backingInt(values.screen_timeout),
        .theme => @backingInt(values.theme),
        // What the radio does, as in the row and on Home, and not what is saved for later.
        inline .wifi, .bluetooth => |radio| @intFromBool(values.isRadioOn(@field(kit.settings.Radio, @tagName(radio)))),
        inline .mute, .airplane, .key_repeat, .external_keyboards, .ext_power, .grove_power => |switch_row| @intFromBool(@field(values, @tagName(switch_row))),
        else => 0,
    };
}

/// The side of the sound that a row chooses for.
fn sideOf(row: Row) kit.audio_choice.Side {
    return if (row == .audio_input) .input else .output;
}

/// Where a row's value sits on a slider, from 0 to 100: its percent, or its place among the
/// choices.
fn sliderPercent(values: *const Values, row: Row) u8 {
    return switch (row) {
        .brightness => values.brightness,
        .volume => values.volume,
        else => @intCast(currentChoice(values, row) * 100 / (choiceCount(row) - 1)),
    };
}

/// Z lowers and C raises, as in the panel on Home, and both stop at the ends.
fn change(values: *Values, row: Row, raise: bool) void {
    if (row.control()) |control| return values.change(control, raise);
    const index = currentChoice(values, row);
    if (!raise and index == 0) return;
    if (raise and index + 1 == choiceCount(row)) return;
    const next = if (raise) index + 1 else index - 1;
    switch (row) {
        .screen_timeout => values.screen_timeout = @fromBackingInt(@intCast(next)),
        .theme => values.theme = @fromBackingInt(@intCast(next)),
        .key_repeat => values.key_repeat = raise,
        .external_keyboards => values.external_keyboards = raise,
        else => unreachable,
    }
}

/// The line above the choices of a row: what it is for, or what its value doesn't say.
fn noteOf(values: *const Values, row: Row) []const u8 {
    return switch (row) {
        .wifi => if (values.airplane and values.wifi) "It comes back after Airplane Mode." else "",
        .bluetooth => if (values.airplane and values.bluetooth) "It comes back after Airplane Mode." else "",
        // The name promises more than two radios, so its limits stand here.
        .airplane => if (values.airplane) "Caps and infrared can still send." else "Only Wi-Fi and Bluetooth turn off.",
        else => switch (row.kind()) {
            .value, .linux => row.note(),
            // The note takes the place of the choices.
            .page, .action => "",
        },
    };
}

fn valueText(values: *const Values, row: Row, buffer: *[8]u8) []const u8 {
    if (row.control()) |control| return values.describe(control, buffer);
    return choiceLabel(row, currentChoice(values, row));
}

/// The values of a group in a few words, so the list answers most questions without opening.
fn summary(values: *const Values, group: Group, buffer: *[24]u8) []const u8 {
    const on_off = [_][]const u8{ "Off", "On" };
    return switch (group) {
        .display => std.fmt.bufPrint(buffer, "{d}% / {s}", .{ values.brightness, values.screen_timeout.label() }),
        .sound => if (values.mute) "Muted" else std.fmt.bufPrint(buffer, "{d}%", .{values.volume}),
        .wireless => if (values.airplane) "Airplane" else std.fmt.bufPrint(buffer, "Wi-Fi {s}", .{on_off[@intFromBool(values.wifi)]}),
        .wired => if (the_pages.services.state.adb) |on| std.fmt.bufPrint(buffer, "ADB {s}", .{on_off[@intFromBool(on)]}) else "",
        .keys => std.fmt.bufPrint(buffer, "Repeat {s}", .{on_off[@intFromBool(values.key_repeat)]}),
        .power => std.fmt.bufPrint(buffer, "EXT {s}", .{on_off[@intFromBool(values.ext_power)]}),
        .date_time => if (the_pages.services.state.network_time) |on| (if (on) "By Network" else "By Hand") else "",
        .quick_controls => std.fmt.bufPrint(buffer, "{d} on Home", .{settings.panel_rows}),
        .device => "Qubix OS " ++ kit.version,
        .launcher => if (the_pages.services.state.starts_qubix) |on| (if (on) "Qubix" else "Stock") else "",
    } catch unreachable;
}

/// The city of a zone such as America/New_York. The zones named after an offset have its sign the other way
/// round: Etc/GMT+5 is five hours behind UTC.
fn cityOf(zone: []const u8, buffer: *[24]u8) []const u8 {
    if (std.mem.cutPrefix(u8, zone, "Etc/GMT")) |offset| if (offset.len > 1) {
        const sign: u8 = if (offset[0] == '+') '-' else '+';
        return std.fmt.bufPrint(buffer, "UTC{c}{s}", .{ sign, offset[1..] }) catch zone;
    };
    const city = std.fs.path.basenamePosix(zone);
    const length = @min(city.len, buffer.len);
    for (city[0..length], buffer[0..length]) |character, *out| out.* = if (character == '_') ' ' else character;
    return buffer[0..length];
}

/// The key as these screens read it: Shift doesn't change what a letter does.
fn lowered(event: kit.KeyEvent) kit.KeyEvent {
    var plain = event;
    if (event.key == .character) plain.key = .{ .character = std.ascii.toLower(event.key.character) };
    return plain;
}

/// The row of Quick Controls that a number key picks, from 0.
fn rowNumber(event: kit.KeyEvent) ?usize {
    if (event.key != .character) return null;
    return switch (event.key.character) {
        '1'...'0' + order_size => |character| character - '1',
        else => null,
    };
}

/// Moves a selection with F/X among count rows, and says what else the key did.
fn moveIn(selected: *usize, event: kit.KeyEvent, count: usize) ?kit.ListState.Event {
    var list: kit.ListState = .{ .selected = selected.* };
    const outcome = list.handleKey(event, count);
    selected.* = list.selected;
    return outcome;
}

/// Why saving failed, in words, for the errors a card meets most often.
fn saveFailure(err: anyerror) []const u8 {
    return switch (err) {
        error.AccessDenied, error.PermissionDenied => "You may not save this.",
        error.NoSpaceLeft, error.DiskQuota => "The disk is full, so it isn't saved.",
        error.ReadOnlyFileSystem => "The read-only disk can't save this.",
        error.FileTooBig => "The settings file is too long.",
        else => "The settings file can't be written.",
    };
}

/// Where the values are saved.
pub const Storage = struct {
    io: std.Io,
    path: []const u8,
};

/// The pages that rows open, and what Linux keeps. They show invented values until begin says that this is
/// the device.
const Pages = struct {
    services: Services = .{},
    wifi: Wifi = .{},
    bluetooth: Bluetooth = .{},
    facts: Facts = .{},
    zone: zone_pages.ZonePage = .{},
    clock: zone_pages.ClockPage = .{},
    updates: Updates = .{},
    licences: Licences = .{},
    audio: kit.AudioPage = .{},
};

// Too large for the stack, and an app has them once.
var the_pages: Pages = .{};
/// The date and time that the clock's page starts with in the emulator.
const sample_now: kit.time.DateTime = .{ .year = 2026, .month = 12, .day = 22, .hour = 14, .minute = 5 };

/// The room of the line under the rows, in pixels: the screen without its edges and the room in front of the text.
const message_width = 308;

/// The most rows of a group at full height. More are compact, so that all show.
const max_tall_rows = 3;

/// The most choices a segmented control shows. A row with more, such as brightness, has a slider.
const max_segments = 5;
/// In the place of the note of Restart and Turn Off while Linux may still do what it didn't answer.
const late_note = "Keep the switch on. Wait two minutes.";
/// On the pages of the clock, when Enter comes before Linux has ended something else.
const busy_note = "One Moment. Then press Enter again.";
/// The same after two minutes, when Linux had agreed and the device is still on.
const still_on_note = "Save your work, and try again.";

pub const Settings = struct {
    /// Null keeps the values in memory only, as in tests.
    storage: ?Storage = null,
    /// The volume and the brightness of the device. Null in tests.
    controls: ?*kit.DeviceControls = null,
    values: Values = .{},
    /// The values when they were last read or written, with the levels of the device. What differs is a change that isn't saved yet.
    kept: Values = .{},
    /// The settings file is there and couldn't be read, so what shows isn't what it has.
    is_unread: bool = false,
    /// The group on screen, or null for the list of groups.
    open: ?Group = null,
    /// The group selected on the list.
    group: Group = .display,
    /// The selected row of each group, kept for when it opens again.
    rows: [group_count]usize = @splat(0),
    /// The first row of a swap in Quick Controls, until the second is chosen.
    picked: ?usize = null,
    /// The theme chosen here, shown at once. Until then the system's theme is used.
    theme: ?kit.Theme = null,
    save_error: ?anyerror = null,
    /// Opened on one setting, as from Search: Esc there goes back, which ends Settings and
    /// shows Search again.
    direct: bool = false,
    /// The page on screen, named by the row that opened it.
    page: ?Row = null,
    /// The page of the clock says why its Enter did nothing, until the next key.
    is_held_up: bool = false,
    /// A question about a row, such as whether to restart.
    question: ?kit.Confirmation = null,
    asked: Row = .restart,
    io: std.Io = undefined,
    /// Null in the emulator, in tests and in pictures, where the pages have invented values.
    environment: ?*const std.process.Environ.Map = null,

    /// Lets the pages read and change the device. Without it their values are invented.
    pub fn begin(self: *Settings, io: std.Io, environment: *const std.process.Environ.Map, state_path: []const u8) void {
        self.io = io;
        self.environment = environment;
        the_pages.zone.io = io;
        the_pages.services.io = io;
        the_pages.services.is_sample = false;
        the_pages.services.change.enter(.now(io, environment));
        if (!kit.hardware.mayTurnOff(environment)) the_pages.services.leaver = null;
        the_pages.facts = .{ .io = io, .is_sample = false, .has_panel = kit.hardware.isEmulated(environment), .user = environment.get("USER") orelse environment.get("LOGNAME") orelse "", .home = environment.get("HOME") orelse "" };
        the_pages.updates = .{ .io = io, .is_sample = false, .path = state_path };
        the_pages.services.read();
        the_pages.audio.begin(.{ .io = io });
    }

    /// Gives the switches that Linux keeps their invented values, as nothing reads the real ones.
    pub fn beginSample() void {
        the_pages.services.showSample();
    }

    /// Ends what the pages have started. An update goes on by itself.
    pub fn close(self: *Settings) void {
        self.closePage();
        if (self.environment == null) return;
        the_pages.wifi.close();
        the_pages.wifi.change.close();
        the_pages.services.close();
        the_pages.updates.close();
        the_pages.audio.close();
    }

    /// The app in a given state, such as for a picture in the documentation.
    pub fn showing(values: Values, open: ?Group, row: usize, picked: ?usize) Settings {
        the_pages = .{};
        beginSample();
        var screen: Settings = .{ .values = values, .open = open, .picked = picked };
        if (open) |group| {
            screen.group = group;
            screen.rows[@backingInt(group)] = @min(row, group.length() - 1);
        }
        return screen;
    }

    /// Opens the group of a setting with its row selected. Returns false for a name that
    /// isn't a setting, and the list of groups shows.
    pub fn openAt(self: *Settings, name: []const u8) bool {
        const wanted = settings.Setting.parse(name) orelse return false;
        for (std.enums.values(Group)) |group| {
            const index = for (group.rows(), 0..) |row, index| {
                if (row.setting() == wanted) break index;
            } else if (group == .quick_controls and wanted == .quick_controls) 0 else continue;
            self.group = group;
            self.open = group;
            self.rows[@backingInt(group)] = index;
            self.direct = true;
            return true;
        }
        return false;
    }

    fn selectedRow(self: *const Settings, group: Group) usize {
        return self.rows[@backingInt(group)];
    }

    /// Back in front: Quick Controls on Home may have changed a value meanwhile, which the next
    /// save would undo.
    pub fn focused(self: *Settings, on: bool) void {
        if (!on) {
            the_pages.services.change.leave();
            the_pages.wifi.leave();
            the_pages.bluetooth.leave();
            the_pages.updates.leave();
            return;
        }
        // Not sooner: what was chosen before the pause can still be on its way through here.
        if (self.environment) |environment| the_pages.services.change.enter(.now(self.io, environment));
        const before = self.values.theme;
        self.readValues();
        self.save_error = null;
        if (self.values.theme != before) self.theme = self.values.theme.load();
        self.readLevels();
    }

    /// Reads the settings file. When it is there and can't be read, the values stay as they are.
    pub fn readValues(self: *Settings) void {
        const storage = self.storage orelse return;
        self.is_unread = true;
        self.kept = settings.read(storage.io, storage.path) catch |err| return std.log.info("can't read {s}: {t}", .{ storage.path, err });
        self.values = self.kept;
        self.is_unread = false;
    }

    /// Shows the levels of the device. Read from there they are no change of the user, so they don't go into the file.
    fn showLevels(self: *Settings) void {
        const controls = self.controls orelse return;
        controls.levels.put(&self.values);
        controls.levels.put(&self.kept);
    }

    /// Shows the volume and the brightness that the device has: the brightness at once, and the
    /// volume with a later tick.
    pub fn readLevels(self: *Settings) void {
        const controls = self.controls orelse return;
        controls.levels = .of(&self.values);
        controls.saved = controls.levels;
        controls.refresh();
        self.showLevels();
    }

    /// An orange key has changed a level, which the system has carried out and saved.
    pub fn levelChanged(self: *Settings, level: kit.Level) void {
        var levels: kit.Levels = .of(&self.values);
        levels.follow(level);
        levels.put(&self.values);
        levels.put(&self.kept);
        if (self.controls) |controls| {
            controls.levels = levels;
            controls.saved.follow(level);
        }
    }

    /// Keeps a change, and takes over what another program has saved since.
    fn save(self: *Settings) void {
        const storage = self.storage orelse return;
        const before = self.values.theme;
        settings.saveChanges(storage.io, storage.path, &self.kept, &self.values) catch |err| {
            std.log.info("can't save {s}: {t}", .{ storage.path, err });
            self.save_error = err;
            return;
        };
        self.save_error = null;
        self.is_unread = false;
        if (self.values.theme != before) self.theme = self.values.theme.load();
        if (self.controls) |controls| controls.takeSaved(&self.values);
        self.showLevels();
    }

    fn soonest(a: ?u32, b: ?u32) ?u32 {
        const first = a orelse return b;
        return @min(first, b orelse return a);
    }

    /// The rows of Sound say what is in use now, and so do their pages.
    fn showsAudio(self: *const Settings) bool {
        return self.open == .sound;
    }

    /// Time passes while the device takes a change or is asked for something, and on some pages.
    pub fn tickInterval(self: *const Settings) ?u32 {
        var interval: ?u32 = if (self.controls) |controls| controls.pollInterval() else null;
        interval = soonest(interval, the_pages.services.tickInterval());
        interval = soonest(interval, the_pages.updates.tickInterval());
        if (self.page == .networks or the_pages.wifi.doing != .nothing) interval = soonest(interval, the_pages.wifi.tickInterval());
        if (self.showsAudio() or the_pages.audio.devices.isSetting()) interval = soonest(interval, the_pages.audio.tickInterval());
        return switch (self.page orelse return interval) {
            .devices => soonest(interval, the_pages.bluetooth.tickInterval()),
            .battery, .storage, .about => soonest(interval, the_pages.facts.tickInterval()),
            else => interval,
        };
    }

    /// The battery's page changes together with the top of the screen.
    pub fn statusChanged(self: *Settings, status: kit.widgets.DeviceStatus) void {
        the_pages.facts.follow(status, self.page == .battery);
    }

    pub fn tick(self: *Settings, elapsed_ms: u32) void {
        if (self.controls) |controls| {
            controls.poll();
            self.showLevels();
            if (controls.recallRefused(&self.kept)) self.save();
        }
        _ = the_pages.services.tick(elapsed_ms);
        the_pages.updates.tick(elapsed_ms);
        // Joining a network goes on without its page.
        if (self.page == .networks or the_pages.wifi.doing != .nothing) the_pages.wifi.tick(elapsed_ms);
        if (self.showsAudio()) the_pages.audio.tick(elapsed_ms) else if (the_pages.audio.devices.isSetting()) the_pages.audio.devices.tick(elapsed_ms, false);
        switch (self.page orelse return) {
            .devices => the_pages.bluetooth.tick(elapsed_ms),
            .battery, .storage, .about => the_pages.facts.tick(elapsed_ms),
            else => {},
        }
    }

    /// Called after every change of a value. The levels, the radios and the power of the caps act on
    /// the device at once.
    fn changed(self: *Settings, row: Row, before: *const Values) void {
        if (row == .theme) self.theme = self.values.theme.load();
        if (self.controls) |controls| {
            controls.apply(before, &self.values);
            // What the device refuses at once stays as it was.
            controls.levels.put(&self.values);
        }
        self.save();
    }

    fn handleListKey(self: *Settings, event: kit.KeyEvent) kit.Action {
        var index: usize = @backingInt(self.group);
        const outcome = moveIn(&index, event, group_count) orelse return .none;
        self.group = @fromBackingInt(@intCast(index));
        switch (outcome) {
            .select => {},
            .confirm => self.open = self.group,
            .cancel => return .back,
        }
        return .none;
    }

    fn openPage(self: *Settings, row: Row) void {
        const is_sample = self.environment == null;
        switch (row) {
            .audio_output, .audio_input => {
                the_pages.audio.values = self.values;
                the_pages.audio.open(.{ .io = if (is_sample) null else self.io }, sideOf(row));
            },
            .networks => the_pages.wifi.open(self.io, is_sample),
            .devices => the_pages.bluetooth.open(self.io, self.environment, is_sample),
            .battery => the_pages.facts.open(.battery),
            .storage => the_pages.facts.open(.storage),
            .about => the_pages.facts.open(.about),
            .updates => the_pages.updates.open(),
            .licences => the_pages.licences = .{},
            .time_zone => {
                the_pages.zone.open(the_pages.services.state.zone.get());
            },
            .clock => {
                if (the_pages.services.state.network_time orelse false) return the_pages.services.problem.set("Turn off Set by Network first.");
                the_pages.clock.open(if (self.environment) |environment| kit.time.Zone.load(self.io, environment).local(std.Io.Clock.real.now(self.io).toSeconds()) else sample_now);
            },
            else => return,
        }
        self.page = row;
        self.is_held_up = false;
    }

    fn closePage(self: *Settings) void {
        switch (self.page orelse return) {
            .networks => the_pages.wifi.close(),
            .devices => the_pages.bluetooth.close(),
            else => {},
        }
        self.page = null;
    }

    /// A new output or microphone acts at once and is saved, as every value here.
    fn takeAudio(self: *Settings) void {
        self.values.audio_output = the_pages.audio.values.audio_output;
        self.values.audio_input = the_pages.audio.values.audio_input;
        self.save();
        the_pages.audio.save_failed = self.save_error != null;
    }

    fn handlePageKey(self: *Settings, page: Row, event: kit.KeyEvent) void {
        if (self.is_held_up and event.down and !event.repeat) {
            self.is_held_up = false;
            if (!the_pages.services.is_changing) the_pages.services.problem.length = 0;
        }
        const outcome: zone_pages.ZonePage.Outcome = switch (page) {
            .time_zone => the_pages.zone.handleKey(event),
            .clock => the_pages.clock.handleKey(event),
            .audio_output, .audio_input => switch (the_pages.audio.handleKey(event)) {
                .none => .none,
                .back => .back,
                .changed => return self.takeAudio(),
            },
            else => if (switch (page) {
                .networks => the_pages.wifi.handleKey(event),
                .devices => the_pages.bluetooth.handleKey(event),
                .updates => the_pages.updates.handleKey(event),
                .licences => the_pages.licences.handleKey(event),
                else => the_pages.facts.handleKey(event),
            } == .back) .back else .none,
        };
        switch (outcome) {
            .none => return,
            .back => {},
            .chosen => |text| {
                // Linux takes one change at a time, and what came of the last one has to be seen before the next. What is typed stays.
                if (the_pages.services.is_changing or the_pages.services.problem.length > 0) {
                    self.is_held_up = true;
                    return;
                }
                the_pages.services.set(if (page == .clock) .{ .time = text } else .{ .zone = text });
            },
        }
        self.closePage();
    }

    fn ask(self: *Settings, row: Row) void {
        self.asked = row;
        const is_changing = !the_pages.services.is_sample and kit.apt.isChanging(the_pages.services.io, "/proc");
        const late: ?[]const u8 = if (is_changing) null else if (the_pages.services.unanswered()) |choice| switch (choice) {
            .turn_off => "The last try may still turn the device off. Wait two minutes before you try again.",
            .restart => "The last try may still restart the device. Wait two minutes before you try again.",
        } else null;
        const words, const confirm = switch (row) {
            .restart => .{ if (is_changing) "Packages are being installed. Restarting now can break the system." else late orelse "Restart now? Apps save and close first.", "Restart" },
            .power_off => .{ if (is_changing) "Packages are being installed. Turning off now can break the system." else late orelse "Turn off now? Apps save and close first.", "Turn Off" },
            .stock_launcher => .{ "Open the stock launcher? Apps close. Its Qubix tile brings you back.", "Open" },
            else => .{ "Turn ADB off? A computer that uses it loses this device.", "Turn Off" },
        };
        self.question = .init(.{ .message = words, .confirm_label = confirm, .cancel_label = "Cancel", .default_choice = .cancel });
    }

    fn answer(self: *Settings, event: kit.KeyEvent) void {
        switch (self.question.?.handleKey(event)) {
            .pending => return,
            .cancelled => {},
            .confirmed => the_pages.services.set(switch (self.asked) {
                .restart => .{ .restart = self.values.theme },
                .power_off => .{ .power_off = self.values.theme },
                .stock_launcher => .stock_launcher,
                else => .{ .adb = false },
            }),
        }
        self.question = null;
    }

    /// The state of a switch that Linux keeps, or null when there is none or it can't be switched now.
    fn linuxSwitch(row: Row) ?bool {
        const state = &the_pages.services.state;
        return switch (row) {
            .ethernet => switch (state.ethernet) {
                .missing, .no_cable => null,
                .on => true,
                .off => false,
            },
            .adb => state.adb,
            .network_time => state.network_time,
            .start_with => state.starts_qubix,
            else => null,
        };
    }

    /// What the two sides of a switch are called.
    fn switchLabels(row: Row) *const [2][]const u8 {
        return if (row == .start_with) &.{ "Stock", "Qubix" } else &.{ "Off", "On" };
    }

    fn setLinuxSwitch(self: *Settings, row: Row, on: bool) void {
        const current = linuxSwitch(row) orelse return;
        if (on == current or the_pages.services.is_changing) return;
        switch (row) {
            .ethernet => the_pages.services.set(.{ .ethernet = on }),
            .network_time => the_pages.services.set(.{ .network_time = on }),
            .start_with => the_pages.services.set(.{ .starts_qubix = on }),
            .adb => if (on) the_pages.services.set(.{ .adb = true }) else self.ask(.adb),
            else => {},
        }
    }

    /// F/X move, Z lowers and C raises the selected value, Enter opens a page, Esc closes the group.
    fn handleGroupKey(self: *Settings, group: Group, event: kit.KeyEvent) void {
        if (moveIn(&self.rows[@backingInt(group)], event, group.length())) |outcome| {
            const row = group.rows()[self.selectedRow(group)];
            switch (outcome) {
                .cancel => self.open = null,
                .select => {},
                .confirm => if (!event.repeat) switch (row.kind()) {
                    .page => self.openPage(row),
                    .action => if (row == .stock_launcher and the_pages.services.state.starts_qubix == null)
                        the_pages.services.problem.set("Qubix must be installed as a package.")
                    else if (!the_pages.services.is_changing)
                        // Its answer would do nothing now.
                        self.ask(row),
                    .value, .linux => {},
                },
            }
            return;
        }
        const direction = kit.nav(event) orelse return;
        if (direction != .left and direction != .right) return;
        const row = group.rows()[self.selectedRow(group)];
        if (row.kind() == .linux) {
            // A held key would send it when Linux is free again, and take away what Linux said before.
            if (!event.repeat) self.setLinuxSwitch(row, direction == .right);
            return;
        }
        if (row.kind() != .value) return;
        const before = self.values;
        change(&self.values, row, direction == .right);
        if (!std.meta.eql(before, self.values)) self.changed(row, &before);
    }

    /// The first row is picked; the second is swapped with it. Picking it again cancels.
    fn pickOrSwap(self: *Settings, row: usize) void {
        const first = self.picked orelse {
            self.picked = row;
            return;
        };
        self.picked = null;
        if (first == row) return;
        const order = &self.values.quick_controls;
        std.mem.swap(Control, &order[first], &order[row]);
        self.save();
    }

    fn handleQuickKey(self: *Settings, event: kit.KeyEvent) void {
        const selected = &self.rows[@backingInt(Group.quick_controls)];
        if (rowNumber(event)) |row| {
            // Held, a number would pick its row and drop it again.
            if (event.repeat) return;
            selected.* = row;
            return self.pickOrSwap(row);
        }
        switch (moveIn(selected, event, order_size) orelse return) {
            .select => {},
            .confirm => |row| self.pickOrSwap(row),
            .cancel => if (self.picked == null) {
                self.open = null;
            } else {
                self.picked = null;
            },
        }
    }

    /// While the count covers the screen, only the Esc for a password that is still to come does something. See change.zig.
    pub fn coveredKey(_: *Settings, event: kit.KeyEvent) ?kit.Action {
        const change_of_linux = &the_pages.services.change;
        if (!change_of_linux.is_covered or !event.is(.esc)) return null;
        _ = change_of_linux.handleKey(event);
        return .none;
    }

    pub fn handleKey(self: *Settings, event: kit.KeyEvent) kit.Action {
        // The password of a change comes first, then a question, and a page has its keys as they are.
        if (the_pages.services.change.handleKey(event)) return .none;
        if (self.question != null) {
            self.answer(event);
            return .none;
        }
        if (self.page) |page| {
            self.handlePageKey(page, event);
            return .none;
        }
        if (!event.down or event.ctrl or event.alt) return .none;
        // The message has been read, in whichever list it came. A key that is still held from before says nothing about that.
        if (!event.repeat) the_pages.services.problem.length = 0;
        const key = lowered(event);
        const group = self.open orelse return self.handleListKey(key);
        if (kit.nav(key)) |direction| if (direction == .back and self.direct and self.picked == null) return .back;
        if (group == .quick_controls) self.handleQuickKey(key) else self.handleGroupKey(group, key);
        return .none;
    }

    /// The groups, each with its values in a few words. The rows are compact, so six show at once.
    fn groupList(self: *const Settings, b: kit.Builder) kit.Element {
        var items: [group_count]kit.ui.ListItem = undefined;
        for (&items, std.enums.values(Group)) |*item, group| {
            var buffer: [24]u8 = undefined;
            item.* = .{ .label = group.label(), .value = b.format("{s} >", .{summary(&self.values, group, &buffer)}) };
        }
        const list: kit.ListState = .{ .selected = @backingInt(self.group), .rows = shown_groups };
        const first = list.first(group_count);
        return b.listWindow(&list, items[first..][0..shown_groups], group_count, .{ .density = .compact, .scroll_bar = true });
    }

    /// What a row shows on the right: its value, or a mark that Enter opens something.
    fn rowValue(self: *const Settings, b: kit.Builder, row: Row) []const u8 {
        const state = &the_pages.services.state;
        switch (row.kind()) {
            .value => {
                var buffer: [8]u8 = undefined;
                return b.format("{s}", .{valueText(&self.values, row, &buffer)});
            },
            .linux => {
                if (linuxSwitch(row)) |on| return switchLabels(row)[@intFromBool(on)];
                if (!the_pages.services.has_read) return "...";
                return if (row == .ethernet and state.ethernet == .no_cable) "No Cable" else "None Here";
            },
            .page => {
                if (row == .audio_output or row == .audio_input) return b.format("{s} >", .{the_pages.audio.summary(b, sideOf(row), if (row == .audio_output) &self.values.audio_output else &self.values.audio_input)});
                var buffer: [24]u8 = undefined;
                return if (row == .time_zone and state.zone.length > 0) b.format("{s} >", .{cityOf(state.zone.get(), &buffer)}) else ">";
            },
            .action => return "",
        }
    }

    /// The rows of a group, each with its value. The list copies the values into the frame.
    fn groupRows(self: *const Settings, b: kit.Builder, group: Group) kit.Element {
        var items: [std.meta.fieldNames(Row).len]kit.ui.ListItem = undefined;
        const rows = group.rows();
        for (items[0..rows.len], rows) |*item, row| item.* = .{ .label = row.label(), .value = self.rowValue(b, row) };
        return b.list(&.{ .selected = self.selectedRow(group) }, items[0..rows.len], .{ .density = if (rows.len > max_tall_rows) .compact else .standard });
    }

    /// The line under a row. After a request that didn't end well, what to do now goes first.
    fn noteNow(row: Row) []const u8 {
        if (row == .restart or row == .power_off) {
            if (the_pages.services.unanswered() != null) return late_note;
            if (the_pages.services.isStillOn()) return still_on_note;
            if (the_pages.services.isNotNow()) return if (row == .restart) "Or type sudo reboot in Terminal." else "Or type sudo poweroff in Terminal.";
        }
        return row.note();
    }

    /// The choices of a row: up to five as the parts of a segmented control, the current one
    /// filled, and more on a slider with the value beside it.
    fn choices(self: *const Settings, b: kit.Builder, row: Row) ?kit.Element {
        switch (row.kind()) {
            .value => {},
            .linux => {
                const on = linuxSwitch(row) orelse return null;
                return b.tabs(&.{ .selected = @intFromBool(on) }, switchLabels(row), .{ .style = .segmented });
            },
            .page, .action => return b.text(noteNow(row)).paddingLeft(.small),
        }
        const count = choiceCount(row);
        if (count > max_segments) {
            var buffer: [8]u8 = undefined;
            // The value has the room of the widest, so the slider keeps its length.
            const value = b.row(b.text(valueText(&self.values, row, &buffer))).width(kit.mono.measure("100%")).justify(.end);
            return b.row(.{ b.slider(sliderPercent(&self.values, row), .{}), value }).gap(.medium).alignment(.center);
        }
        var labels: [max_segments][]const u8 = undefined;
        for (labels[0..count], 0..) |*label, index| label.* = choiceLabel(row, index);
        return b.tabs(&.{ .selected = currentChoice(&self.values, row) }, labels[0..count], .{ .style = .segmented });
    }

    /// All eight controls in dense rows, so that every one shows. A line under the rows that
    /// Home shows sets the spares apart, and the row picked for a swap says so in the highlight.
    fn quickRows(self: *const Settings, b: kit.Builder) kit.Element {
        const selected = self.selectedRow(.quick_controls);
        var items: [order_size]kit.ui.ListItem = undefined;
        for (&items, self.values.quick_controls, 0..) |*item, control, index| {
            const is_picked = self.picked == index;
            item.* = .{
                .label = b.format("{d}  {s}", .{ index + 1, control.label() }),
                .value = if (is_picked) "Picked" else if (index < settings.panel_rows) b.format("Row {d}", .{index + 1}) else "Spare",
                .value_color = if (is_picked) b.selectedRole(index == selected, .highlight) else null,
            };
        }
        // Each part marks the selection only while it holds it: past its end, no row is marked.
        const on_home: kit.ListState = .{ .selected = selected };
        const spares: kit.ListState = .{ .selected = if (selected >= settings.panel_rows) selected - settings.panel_rows else order_size };
        return b.column(.{
            b.column(b.list(&on_home, items[0..settings.panel_rows], .{ .density = .dense })).paddingBottom(.tiny).borderBottom(.highlight),
            b.list(&spares, items[settings.panel_rows..], .{ .density = .dense }),
        });
    }

    /// What went wrong, on the line under the rows: something of Linux's, a failed save or a radio. What the last Enter led to goes
    /// first, or nobody could tell a Turn Off that was refused from one that may still come. The next key takes it away, and a
    /// save that failed before is there again.
    fn problem(self: *const Settings) ?[]const u8 {
        if (the_pages.services.is_changing) return "One Moment...";
        if (the_pages.services.problem.length > 0) return the_pages.services.problem.get();
        if (self.save_error) |err| return saveFailure(err);
        if (self.is_unread) return "The settings file can't be read.";
        const controls = self.controls orelse return null;
        return controls.refusal();
    }

    /// Whether the line under the rows has room for the whole message. A longer one goes into a notification, which wraps.
    fn fitsLine(text: []const u8) bool {
        return kit.mono.measure(text) <= message_width;
    }

    /// What has no line of its own: a message that is too long for the one under the rows, and what Linux said over the first row of Quick
    /// Controls, which has no such line, and on a page of the clock that waits for it. It stays until a key.
    fn notification(self: *const Settings) ?[]const u8 {
        if (self.page == null and self.open != .quick_controls) {
            const text = self.problem() orelse return null;
            return if (fitsLine(text)) null else text;
        }
        const services = &the_pages.services;
        if (if (self.page == null) self.open != .quick_controls else !self.is_held_up) return null;
        if (services.is_changing) return if (self.is_held_up) busy_note else null;
        return if (services.problem.length > 0) services.problem.get() else null;
    }

    fn message(self: *const Settings, b: kit.Builder) ?kit.Element {
        const text = self.problem() orelse return null;
        return if (fitsLine(text)) b.text(text).color(.highlight).paddingLeft(.small) else null;
    }

    fn title(self: *const Settings, b: kit.Builder) []const u8 {
        if (self.picked) |row| return b.format("Swap Row {d}", .{row + 1});
        const group = self.open orelse return "Settings";
        // Quick Controls has no room for a failed save, and says so in the title.
        if (group == .quick_controls and self.save_error != null) return "Settings / Not Saved";
        return group.title();
    }

    fn hints(self: *const Settings) []const kit.widgets.Hint {
        const group = self.open orelse return &.{
            .{ .key = "F/X", .action = "Move" },
            .{ .key = "Ent", .action = "Open" },
            .{ .key = "Esc", .action = "Back" },
        };
        if (group != .quick_controls) return switch (group.rows()[self.selectedRow(group)].kind()) {
            .value, .linux => &.{
                .{ .key = "F/X", .action = "Move" },
                .{ .key = "Z/C", .action = "Change" },
                .{ .key = "Esc", .action = "Back" },
            },
            .page => &.{
                .{ .key = "F/X", .action = "Move" },
                .{ .key = "Ent", .action = "Open" },
                .{ .key = "Esc", .action = "Back" },
            },
            .action => &.{
                .{ .key = "F/X", .action = "Move" },
                .{ .key = "Ent", .action = "Choose" },
                .{ .key = "Esc", .action = "Back" },
            },
        };
        if (self.picked != null) return &.{
            .{ .key = "F/X", .action = "Pick" },
            .{ .key = "Ent", .action = "Swap" },
            .{ .key = "Esc", .action = "Cancel" },
        };
        return &.{
            .{ .key = "F/X", .action = "Move" },
            .{ .key = "Ent", .action = "Pick" },
            .{ .key = "1-8", .action = "Select" },
        };
    }

    /// The list of groups, a group's rows and the choices of the selected one, or the order of
    /// Quick Controls.
    fn body(self: *const Settings, b: kit.Builder) kit.Element {
        const group = self.open orelse return b.column(.{
            self.groupList(b),
            b.spacer(),
            self.message(b) orelse b.text("Choose a group.").paddingLeft(.small),
        }).gap(.screen);
        if (group == .quick_controls) return self.quickRows(b);
        const row = group.rows()[self.selectedRow(group)];
        const note = noteOf(&self.values, row);
        return b.column(.{
            self.groupRows(b, group),
            b.spacer(),
            self.message(b) orelse if (note.len > 0) b.text(note).paddingLeft(.small) else null,
            self.choices(b, row),
        }).gap(.screen);
    }

    pub fn view(self: *const Settings, b: kit.Builder) kit.Screen {
        // A theme chosen here shows at once, so it comes before the rows that take their look
        // from it. The system applies it when Settings quits.
        if (self.theme) |*own| b.useTheme(own);
        const asks = the_pages.services.change.password.isOpen();
        // While a row is picked, its hints have no room for the numbers. A password takes them itself.
        if (self.picked != null and !asks) b.help(&.{.{ .key = "1-8", .action = "Swap" }});
        var screen: kit.Screen = if (self.page) |page| switch (page) {
            .audio_output, .audio_input => the_pages.audio.view(b, if (page == .audio_output) "Settings / Output" else "Settings / Input", null),
            .networks => the_pages.wifi.view(b),
            .devices => the_pages.bluetooth.view(b),
            .time_zone => the_pages.zone.view(b),
            .clock => the_pages.clock.view(b),
            .updates => the_pages.updates.view(b),
            .licences => the_pages.licences.view(b),
            else => the_pages.facts.view(b),
        } else .{
            .title = self.title(b),
            .body = self.body(b),
            .modal = if (self.question) |*question| b.dialog(question) else null,
            .hints = .of(self.hints()),
        };
        if (!asks) if (self.notification()) |text| {
            screen.notification = text;
        };
        // Linux can ask for the password later, when another page is open. The prompt has the keys there too.
        return the_pages.services.change.over(b, screen);
    }

    /// The whole frame, for the snapshots, which draw Settings outside the runtime.
    pub fn render(self: *const Settings, canvas: *kit.Canvas, context: kit.Context) void {
        kit.ui.draw(self, canvas, context);
    }
};

// Too large for the stack at the largest render scale.
var test_canvas: kit.Canvas = .{};

fn press(screen: *Settings, keys: []const u8) kit.Action {
    var action: kit.Action = .none;
    for (keys) |character| {
        const event: kit.KeyEvent = switch (character) {
            '^' => .{ .key = .{ .named = .up }, .down = true },
            'v' => .{ .key = .{ .named = .down }, .down = true },
            '<' => .{ .key = .{ .named = .left }, .down = true },
            '>' => .{ .key = .{ .named = .right }, .down = true },
            '\n' => .{ .key = .{ .named = .enter }, .down = true },
            'q' => .{ .key = .{ .named = .esc }, .down = true },
            else => .{ .key = .{ .character = character }, .down = true },
        };
        action = screen.handleKey(event);
    }
    return action;
}

/// What the screen looks like, kept to compare it. It fails when the screen isn't built as it should be.
const Shown = struct {
    var frames: [3][kit.max_frame_size]u8 = undefined;

    fn draw(screen: *const Settings, theme: *const kit.Theme, index: usize) ![]const u8 {
        const context: kit.Context = .{ .theme = theme, .status = .{} };
        var ui: kit.Ui = .begin(&test_canvas, context);
        kit.ui.build(&ui, screen);
        ui.end();
        try std.testing.expectEqual(null, ui.problem);
        kit.ui.draw(screen, &test_canvas, context);
        const buffer = frames[index][0..test_canvas.frameSize()];
        test_canvas.encodeRgb565(buffer);
        return buffer;
    }
};

/// The help on Fn+H has this key beside the hints, and no key twice.
fn expectHelp(subject: anytype, key: []const u8) !void {
    const theme = kit.BuiltInTheme.default.load();
    var ui: kit.Ui = .begin(&test_canvas, .{ .theme = &theme, .status = .{} });
    kit.ui.build(&ui, subject);
    var keys: [32][]const u8 = undefined;
    var count: usize = 0;
    var found = false;
    for ([_][]const kit.widgets.Hint{ ui.hint_buffer[0..ui.hint_count], ui.help_buffer[0..ui.help_count] }, 0..) |list, part| for (list) |hint| {
        for (keys[0..count]) |other| try std.testing.expect(!std.mem.eql(u8, other, hint.key));
        keys[count] = hint.key;
        count += 1;
        if (part == 1 and std.mem.eql(u8, hint.key, key)) found = true;
    };
    try std.testing.expect(found);
}

/// The value of the row that has this label, in this role.
fn expectValue(screen: *const Settings, theme: *const kit.Theme, label: []const u8, value: []const u8, role: kit.Role) !void {
    var ui: kit.Ui = .begin(&test_canvas, .{ .theme = theme, .status = .{} });
    kit.ui.build(&ui, screen);
    ui.end();
    for (0..ui.count) |index| {
        const row = ui.element(@intCast(index));
        if (row.part != .row and row.part != .selected_row) continue;
        if (!std.mem.endsWith(u8, ui.element(row.first).content.text, label)) continue;
        const shown = ui.element(row.last);
        try std.testing.expectEqualStrings(value, shown.content.text);
        return std.testing.expectEqual(role, shown.style.color.?);
    }
    return error.NoSuchRow;
}

test "the list sums up each group" {
    var buffer: [24]u8 = undefined;
    var values: Values = .{};
    try std.testing.expectEqualStrings("70% / 2 min", summary(&values, .display, &buffer));
    try std.testing.expectEqualStrings("50%", summary(&values, .sound, &buffer));
    try std.testing.expectEqualStrings("Wi-Fi On", summary(&values, .wireless, &buffer));
    try std.testing.expectEqualStrings("Repeat On", summary(&values, .keys, &buffer));
    try std.testing.expectEqualStrings("EXT Off", summary(&values, .power, &buffer));
    try std.testing.expectEqualStrings("6 on Home", summary(&values, .quick_controls, &buffer));
    values.mute = true;
    values.airplane = true;
    try std.testing.expectEqualStrings("Muted", summary(&values, .sound, &buffer));
    try std.testing.expectEqualStrings("Airplane", summary(&values, .wireless, &buffer));
}

test "a value changes in place, and Esc returns to the same group" {
    var screen: Settings = .{};
    // Display, Screen timeout, one step up and two down.
    try std.testing.expectEqual(kit.Action.none, press(&screen, "\nxc"));
    try std.testing.expectEqual(settings.ScreenTimeout.@"5min", screen.values.screen_timeout);
    _ = press(&screen, "<<");
    try std.testing.expectEqual(settings.ScreenTimeout.@"1min", screen.values.screen_timeout);
    _ = press(&screen, "q");
    try std.testing.expectEqual(null, screen.open);
    try std.testing.expectEqual(Group.display, screen.group);
    var buffer: [24]u8 = undefined;
    try std.testing.expectEqualStrings("70% / 1 min", summary(&screen.values, .display, &buffer));
    // Sound and back: Display opens again on Screen timeout.
    _ = press(&screen, "x\nqf\n");
    try std.testing.expectEqual(Group.display, screen.open.?);
    try std.testing.expectEqual(1, screen.selectedRow(.display));
    try std.testing.expectEqual(kit.Action.back, press(&screen, "qq"));
}

test "values stop at the ends of their choices" {
    var screen: Settings = .{};
    _ = press(&screen, "\ncccccccccccc");
    try std.testing.expectEqual(100, screen.values.brightness);
    _ = press(&screen, "zzzzzzzzzzzz");
    try std.testing.expectEqual(settings.min_brightness, screen.values.brightness);
    _ = press(&screen, "xx" ++ "zzz");
    try std.testing.expectEqual(kit.BuiltInTheme.default, screen.values.theme);
    try std.testing.expectEqual(0, currentChoice(&screen.values, .theme));
}

test "a new theme shows at once" {
    var screen: Settings = .{};
    try std.testing.expectEqual(null, screen.theme);
    _ = press(&screen, "\nxxc");
    try std.testing.expectEqual(kit.BuiltInTheme.orange, screen.values.theme);
    try std.testing.expectEqual(kit.BuiltInTheme.orange.load().main, screen.theme.?.main);
}

test "airplane mode shows both radios as off, and says what comes back" {
    var screen: Settings = .{ .values = .{ .wifi = true, .bluetooth = false, .airplane = true } };
    // The row and its choices say the same.
    for ([_]Row{ .wifi, .bluetooth }) |row| {
        var buffer: [8]u8 = undefined;
        try std.testing.expectEqualStrings("Off", valueText(&screen.values, row, &buffer));
        try std.testing.expectEqual(0, currentChoice(&screen.values, row));
    }
    // Only a radio that was on comes back by itself.
    try std.testing.expectEqualStrings("It comes back after Airplane Mode.", noteOf(&screen.values, .wifi));
    try std.testing.expectEqualStrings("", noteOf(&screen.values, .bluetooth));
    screen.values.airplane = false;
    try std.testing.expectEqual(1, currentChoice(&screen.values, .wifi));
    try std.testing.expectEqualStrings("", noteOf(&screen.values, .wifi));
}

test "airplane mode keeps Wi-Fi and Bluetooth as they were" {
    var screen: Settings = .{};
    _ = press(&screen, "xx\nxxcxxc");
    try std.testing.expect(screen.values.airplane and screen.values.wifi and screen.values.bluetooth);
}

test "two row numbers swap two controls and nothing else" {
    var screen = Settings.showing(.{}, .quick_controls, 0, null);
    const before = screen.values;
    _ = press(&screen, "3");
    try std.testing.expectEqual(2, screen.picked.?);
    // The hints of a picked row leave the numbers out, so the help on Fn+H has them.
    try expectHelp(&screen, "1-8");
    _ = press(&screen, "7");
    try std.testing.expectEqual(null, screen.picked);
    _ = press(&screen, "45");
    const order = screen.values.quick_controls;
    try std.testing.expectEqualSlices(Control, &.{ .wifi, .bluetooth, .ext_power, .brightness, .mute, .volume, .airplane, .grove_power }, &order);
    var unchanged = screen.values;
    unchanged.quick_controls = before.quick_controls;
    try std.testing.expectEqual(before, unchanged);
}

test "Enter picks and swaps, and Esc cancels a pick" {
    var screen = Settings.showing(.{}, .quick_controls, 0, null);
    _ = press(&screen, "\nq");
    try std.testing.expectEqual(null, screen.picked);
    try std.testing.expectEqual(Group.quick_controls, screen.open.?);
    _ = press(&screen, "\nx\n");
    try std.testing.expectEqual(Control.bluetooth, screen.values.quick_controls[0]);
    // The same row twice is no swap.
    _ = press(&screen, "22");
    try std.testing.expectEqual(Control.wifi, screen.values.quick_controls[1]);
    try std.testing.expectEqual(kit.Action.back, press(&screen, "qq"));
}

test "a failed save is told in words" {
    try std.testing.expectEqualStrings("The disk is full, so it isn't saved.", saveFailure(error.NoSpaceLeft));
    try std.testing.expectEqualStrings("You may not save this.", saveFailure(error.AccessDenied));
    try std.testing.expectEqualStrings("The settings file can't be written.", saveFailure(error.IsDir));
}

test "a held number picks its row once" {
    var screen = Settings.showing(.{}, .quick_controls, 0, null);
    _ = press(&screen, "3");
    for (0..3) |_| _ = screen.handleKey(.{ .key = .{ .character = '3' }, .down = true, .repeat = true });
    try std.testing.expectEqual(2, screen.picked.?);
}

test "a change made on Home meanwhile shows, and the next save keeps it" {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var buffer: [1024]u8 = undefined;
    const length = try directory.dir.realPathFile(io, ".", &buffer);
    var path_buffer: [1100]u8 = undefined;
    const path = try std.fmt.bufPrint(&path_buffer, "{s}/settings.conf", .{buffer[0..length]});
    var screen: Settings = .{ .storage = .{ .io = io, .path = path } };
    _ = press(&screen, "\nz");
    // Quick Controls turns Bluetooth on while Settings is behind Home.
    screen.focused(false);
    var values = settings.load(io, path);
    try std.testing.expect(!values.bluetooth);
    values.change(.bluetooth, true);
    try settings.save(io, path, &values);
    screen.focused(true);
    _ = press(&screen, "z");
    try std.testing.expectEqual(50, settings.load(io, path).brightness);
    try std.testing.expect(settings.load(io, path).bluetooth);
}

test "settings that couldn't be read lose nothing once they can be" {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var path_buffer: [256]u8 = undefined;
    const path = try std.fmt.bufPrint(&path_buffer, ".zig-cache/tmp/{s}/settings.conf", .{directory.sub_path});
    try directory.dir.createDirPath(io, "settings.conf");
    var controls: kit.DeviceControls = .{ .io = io };
    var screen: Settings = .{ .storage = .{ .io = io, .path = path }, .controls = &controls };
    screen.readValues();
    screen.readLevels();
    try std.testing.expectEqualStrings("The settings file can't be read.", screen.problem().?);
    _ = press(&screen, "\nz");
    try std.testing.expect(screen.save_error != null);
    // Another session repairs it while Settings is open.
    try directory.dir.deleteDir(io, "settings.conf");
    try directory.dir.writeFile(io, .{ .sub_path = "settings.conf", .data = "brightness 40\nvolume 20\ntheme orange\nbluetooth on\n" });
    screen.tick(0);
    _ = press(&screen, "z");
    try std.testing.expectEqual(Values{ .brightness = 50, .volume = 20, .theme = .orange, .bluetooth = true }, settings.load(io, path));
    try std.testing.expectEqual(null, screen.problem());
    // The screen follows, also after a tick, and the next change goes on from there.
    screen.tick(0);
    try std.testing.expect(screen.values.volume == 20 and screen.theme != null);
    _ = press(&screen, "qx\nc");
    try std.testing.expectEqual(30, settings.load(io, path).volume);
}

test "an output that can't be switched stays as it was, on the screen and in the file" {
    if (@import("builtin").os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var paths: [2][256]u8 = undefined;
    const path = try std.fmt.bufPrint(&paths[0], ".zig-cache/tmp/{s}/settings.conf", .{directory.sub_path});
    const folder = try std.fmt.bufPrint(&paths[1], ".zig-cache/tmp/{s}", .{directory.sub_path});
    // There are no such outputs.
    var controls: kit.DeviceControls = .{ .io = io, .switches = .{ .io = io, .ports = folder } };
    var screen: Settings = .{ .storage = .{ .io = io, .path = path }, .controls = &controls };
    try std.testing.expect(screen.openAt("ext-power"));
    _ = press(&screen, "c");
    screen.tick(0);
    try std.testing.expect(!screen.values.ext_power and !settings.load(io, path).ext_power);
    try std.testing.expectEqualStrings("EXT Power couldn't be changed.", screen.problem().?);
    _ = press(&screen, "xc");
    try std.testing.expectEqualStrings("Grove Power couldn't be changed.", screen.problem().?);
    // With one that is there it works again.
    try directory.dir.createDirPath(io, "ext_5v_out");
    try directory.dir.writeFile(io, .{ .sub_path = "ext_5v_out/brightness", .data = "0\n" });
    _ = press(&screen, "fc");
    try std.testing.expect(screen.values.ext_power and settings.load(io, path).ext_power);
    try std.testing.expectEqual(null, screen.problem());
}

test "the volume and the brightness act on the device, and the orange keys show" {
    if (@import("builtin").os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var buffer: [1024]u8 = undefined;
    const folder = buffer[0..try directory.dir.realPathFile(io, ".", &buffer)];
    var paths: [2][1100]u8 = undefined;
    const path = try std.fmt.bufPrint(&paths[0], "{s}/settings.conf", .{folder});
    // A folder in place of the backlight and a script in place of wpctl.
    try directory.dir.writeFile(io, .{ .sub_path = "max_brightness", .data = "100\n" });
    try directory.dir.writeFile(io, .{ .sub_path = "brightness", .data = "42\n" });
    try directory.dir.writeFile(io, .{ .sub_path = "wpctl", .data = "#!/bin/sh\necho \"$1 $3\" >> \"$(dirname \"$0\")/asked\"\necho 'Volume: 0.20 [MUTED]'\n", .flags = .{ .permissions = .executable_file } });
    var controls: kit.DeviceControls = .{ .io = io, .backlight = folder, .wpctl = try std.fmt.bufPrint(&paths[1], "{s}/wpctl", .{folder}) };
    var screen: Settings = .{ .storage = .{ .io = io, .path = path }, .controls = &controls };
    screen.readLevels();
    try std.testing.expectEqual(40, screen.values.brightness);
    while (screen.tickInterval() != null) {
        screen.tick(1);
        try io.sleep(.fromMilliseconds(2), .awake);
    }
    try std.testing.expect(screen.values.volume == 20 and screen.values.mute);
    // Brightness up, then the volume, which turns the sound on.
    _ = press(&screen, "\ncqx\nc");
    // Settings may quit right after a change: main waits for it.
    controls.finish();
    var text: [256]u8 = undefined;
    try std.testing.expectEqualStrings("50\n", try directory.dir.readFile(io, "brightness", &text));
    try std.testing.expectEqualStrings("get-volume \nset-volume 30%\nset-mute 0\n", try directory.dir.readFile(io, "asked", &text));
    // The system changed the volume meanwhile: the next step goes on from there.
    screen.levelChanged(.{ .kind = .volume, .percent = 70 });
    _ = press(&screen, "z");
    controls.finish();
    try std.testing.expectEqual(60, settings.load(io, path).volume);
}

test "every change is saved, and a failed save is shown" {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var buffer: [1024]u8 = undefined;
    const length = try directory.dir.realPathFile(io, ".", &buffer);
    var path_buffer: [1100]u8 = undefined;
    const path = try std.fmt.bufPrint(&path_buffer, "{s}/settings.conf", .{buffer[0..length]});
    var screen: Settings = .{ .storage = .{ .io = io, .path = path } };
    _ = press(&screen, "x\nz");
    try std.testing.expectEqual(40, settings.load(io, path).volume);
    _ = press(&screen, "qvvvvvv\n12");
    try std.testing.expectEqual(Control.bluetooth, settings.load(io, path).quick_controls[0]);
    try std.testing.expectEqual(null, screen.save_error);

    // A folder where the file should be can't be replaced.
    try directory.dir.createDirPath(io, "blocked");
    const blocked = try std.fmt.bufPrint(&path_buffer, "{s}/blocked", .{buffer[0..length]});
    screen.storage = .{ .io = io, .path = blocked };
    _ = press(&screen, "12");
    try std.testing.expect(screen.save_error != null);
    const theme = kit.BuiltInTheme.default.load();
    screen.render(&test_canvas, .{ .theme = &theme, .status = .{} });
    _ = press(&screen, "q");
    screen.render(&test_canvas, .{ .theme = &theme, .status = .{} });
}

test "a setting's name opens its row, and Esc there goes back" {
    var screen: Settings = .{};
    try std.testing.expect(screen.openAt("screen-timeout"));
    try std.testing.expectEqual(Group.display, screen.open.?);
    try std.testing.expectEqual(1, screen.selectedRow(.display));
    _ = press(&screen, "c");
    try std.testing.expectEqual(settings.ScreenTimeout.@"5min", screen.values.screen_timeout);
    try std.testing.expectEqual(kit.Action.back, press(&screen, "q"));

    var quick: Settings = .{};
    try std.testing.expect(quick.openAt("quick-controls"));
    try std.testing.expectEqual(Group.quick_controls, quick.open.?);
    // Esc cancels a pick first.
    try std.testing.expectEqual(kit.Action.none, press(&quick, "3q"));
    try std.testing.expectEqual(kit.Action.back, press(&quick, "q"));

    var other: Settings = .{};
    try std.testing.expect(!other.openAt("lamp"));
    try std.testing.expectEqual(null, other.open);
    for (std.enums.values(settings.Setting)) |setting| {
        var each: Settings = .{};
        try std.testing.expect(each.openAt(setting.name()));
    }
}

fn isPermutation(order: []const Control) bool {
    var seen: [order_size]bool = @splat(false);
    for (order) |control| {
        if (seen[@backingInt(control)]) return false;
        seen[@backingInt(control)] = true;
    }
    return true;
}

fn expectRules(screen: *const Settings) !void {
    for (std.enums.values(Group)) |group| try std.testing.expect(screen.selectedRow(group) < group.length());
    if (screen.picked) |row| {
        try std.testing.expect(row < order_size);
        try std.testing.expectEqual(Group.quick_controls, screen.open.?);
    }
    try std.testing.expect(isPermutation(&screen.values.quick_controls));
    const values = screen.values;
    try std.testing.expect(values.brightness >= settings.min_brightness and values.brightness <= 100);
    try std.testing.expect(values.volume <= 100);
    try std.testing.expectEqual(0, values.brightness % settings.percent_step);
    try std.testing.expectEqual(0, values.volume % settings.percent_step);
}

test "random keys keep every rule" {
    var prng: std.Random.DefaultPrng = .init(0x5e7);
    const random = prng.random();
    const keys = "fxzcFX^v<>\nq1234567890aq";
    var screen: Settings = .{};
    const themes = [_]kit.Theme{ kit.BuiltInTheme.default.load(), kit.BuiltInTheme.orange.load() };
    for (0..5000) |step| {
        const before = screen.values;
        const was_quick = screen.open == .quick_controls;
        if (press(&screen, &.{keys[random.uintLessThan(usize, keys.len)]}) == .back) screen = .{ .values = screen.values };
        try expectRules(&screen);
        if (was_quick) {
            var unchanged = screen.values;
            unchanged.quick_controls = before.quick_controls;
            try std.testing.expectEqual(before, unchanged);
        }
        screen.render(&test_canvas, .{ .theme = &themes[step % 2], .status = .{} });
        // Esc leads out from anywhere: cancel a pick, close the group, leave the app.
        var leaving = screen;
        var presses: usize = 0;
        // A page may have a menu open, or a question over it.
        while (press(&leaving, "q") != .back) : (presses += 1) try std.testing.expect(presses < 6);
        screen.page = null;
    }
}

test "the pages open from their rows, and Esc comes back to them" {
    const theme = kit.BuiltInTheme.default.load();
    var screen = Settings.showing(.{}, null, 0, null);
    var pages: usize = 0;
    for (std.enums.values(Group)) |group| for (group.rows(), 0..) |row, index| {
        screen = Settings.showing(.{}, group, index, null);
        // The clock has a page once the network doesn't set it.
        the_pages.services.state.network_time = row != .clock;
        _ = press(&screen, "\n");
        screen.tick(1000);
        screen.render(&test_canvas, .{ .theme = &theme, .status = .{} });
        try std.testing.expectEqual(row.kind() == .page, screen.page != null);
        try std.testing.expectEqual(row.kind() == .action, screen.question != null);
        if (screen.page == null and screen.question == null) continue;
        _ = press(&screen, "q");
        try std.testing.expect(screen.page == null and screen.question == null and screen.open == group and screen.selectedRow(group) == index);
        if (row.kind() == .page) pages += 1;
    };
    try std.testing.expectEqual(11, pages);
}

test "the group Sound says what is in use, and its pages change the output and the input apart" {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var path_buffer: [128]u8 = undefined;
    const path = try std.fmt.bufPrint(&path_buffer, ".zig-cache/tmp/{s}/settings.conf", .{directory.sub_path});
    const themes = [_]kit.Theme{ kit.BuiltInTheme.default.load(), kit.BuiltInTheme.orange.load() };
    for (themes) |theme| {
        try directory.dir.writeFile(io, .{ .sub_path = "settings.conf", .data = "messages-output speaker\n" });
        var screen = Settings.showing(.{}, .sound, 2, null);
        screen.storage = .{ .io = io, .path = path };
        screen.readValues();
        // The invented headphones have no microphone that anybody knows of.
        try expectRow(&screen, .audio_output, "Automatic (Headphones) >");
        try expectRow(&screen, .audio_input, "Automatic (Built-in) >");
        _ = press(&screen, "x\nx\n");
        screen.render(&test_canvas, .{ .theme = &theme, .status = .{} });
        // The first x went to the row Input, where the second chose the built-in microphone.
        try std.testing.expect(screen.page == .audio_input and screen.values.audio_input == .built_in and screen.values.audio_output == .automatic);
        _ = press(&screen, "x\nqf\n");
        try std.testing.expect(screen.page == .audio_output and screen.values.audio_input == .headset);
        _ = press(&screen, "xx\n");
        screen.render(&test_canvas, .{ .theme = &theme, .status = .{} });
        _ = press(&screen, "q");
        try expectRow(&screen, .audio_output, "Desk Screen >");
        try expectRow(&screen, .audio_input, "Headset >");
        const saved = settings.load(io, path);
        try std.testing.expect(saved.audio_input == .headset and saved.audio_output == .device and saved.messages_output == .speaker);
        // The plug goes, and the choice stays.
        the_pages.audio.devices.present.plug = false;
        try expectRow(&screen, .audio_input, "Built-in for Now >");
        screen.render(&test_canvas, .{ .theme = &theme, .status = .{} });
    }
    the_pages = .{};
}

fn expectRow(screen: *const Settings, row: Row, value: []const u8) !void {
    const theme = kit.BuiltInTheme.default.load();
    var ui: kit.Ui = .begin(&test_canvas, .{ .theme = &theme, .status = .{} });
    try std.testing.expectEqualStrings(value, screen.rowValue(ui.builder(), row));
}

test "in an emulator that may use this computer the battery is still the panel's, and nothing turns off" {
    if (@import("builtin").os.tag == .windows) return error.SkipZigTest;
    var environment: std.process.Environ.Map = .init(std.testing.allocator);
    defer environment.deinit();
    for ([_][2][]const u8{ .{ "QUBIX_HARDWARE", "real" }, .{ "PATH", "/nowhere" }, .{ "QUBIX_FRAMEBUFFER", "frame" } }) |pair| try environment.put(pair[0], pair[1]);
    defer the_pages = .{};
    for ([_]bool{ true, false }) |has_panel| {
        if (!has_panel) _ = environment.swapRemove("QUBIX_FRAMEBUFFER");
        var screen = Settings.showing(.{}, .power, 0, null);
        defer screen.close();
        screen.begin(std.testing.io, &environment, "");
        the_pages.facts.root = "/nowhere";
        try std.testing.expectEqual(has_panel, the_pages.services.leaver == null);
        _ = press(&screen, "\n");
        for ([_]u8{ 82, 25 }) |charge| {
            screen.statusChanged(.{ .battery = charge, .charging = true });
            const facts = &the_pages.facts;
            var buffer: [8]u8 = undefined;
            try std.testing.expectEqualStrings(try std.fmt.bufPrint(&buffer, "{d}%", .{charge}), facts.facts[0].value.get());
            // Only the panel's battery has details here.
            try std.testing.expectEqual(has_panel, facts.count > 2);
        }
    }
}

test "Settings has a new stay in front when it hears that it is there again, and not sooner" {
    if (@import("builtin").os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var buffer: [std.fs.max_path_bytes]u8 = undefined;
    var environment: std.process.Environ.Map = .init(std.testing.allocator);
    defer environment.deinit();
    for ([_][2][]const u8{ .{ "PATH", "/nowhere" }, .{ "QUBIX_FRAMEBUFFER", "frame" }, .{ "XDG_RUNTIME_DIR", buffer[0..try directory.dir.realPath(io, &buffer)] } }) |pair| try environment.put(pair[0], pair[1]);
    try kit.front.begin(io, &environment);
    defer kit.front.finish(io);
    // An app from before was paused once.
    kit.front.end(io);
    defer the_pages = .{};
    var screen = Settings.showing(.{}, .power, 0, null);
    defer screen.close();
    screen.begin(io, &environment, "");
    const stay = &the_pages.services.change.stay;
    for (1..4) |number| {
        try std.testing.expectEqual(number, stay.number);
        kit.front.end(io);
        // A key that was on its way acts now.
        _ = press(&screen, "x");
        screen.focused(false);
        try std.testing.expectEqual(number, stay.number);
        screen.focused(true);
    }
}

test "a zone shows as its city, or as the offset that it means" {
    var buffer: [24]u8 = undefined;
    try std.testing.expectEqualStrings("New York", cityOf("America/New_York", &buffer));
    try std.testing.expectEqualStrings("UTC-5", cityOf("Etc/GMT+5", &buffer));
    try std.testing.expectEqualStrings("UTC+12", cityOf("Etc/GMT-12", &buffer));
    try std.testing.expectEqualStrings("UTC", cityOf("Etc/UTC", &buffer));
}

test "what Linux keeps changes with Z and C, and ADB asks before it goes" {
    const state = &the_pages.services.state;
    var screen = Settings.showing(.{}, .wired, 0, null);
    // Without a cable there is nothing to switch.
    _ = press(&screen, "c");
    try std.testing.expectEqual(.no_cable, state.ethernet);
    state.ethernet = .on;
    _ = press(&screen, "z");
    try std.testing.expectEqual(.off, state.ethernet);
    _ = press(&screen, "xz\n");
    try std.testing.expect(state.adb.? and screen.question == null);
    _ = press(&screen, "zc\n");
    try std.testing.expect(!state.adb.?);
    _ = press(&screen, "c");
    try std.testing.expect(state.adb.?);

    // While the network sets the clock, it has no page, and the line under the rows says why.
    screen = Settings.showing(.{}, .date_time, 1, null);
    _ = press(&screen, "\n");
    try std.testing.expect(screen.page == null and screen.problem() != null);
    _ = press(&screen, "fzx\n");
    try std.testing.expectEqual(Row.clock, screen.page.?);
    _ = press(&screen, "\n");
    try std.testing.expect(screen.page == null and !state.network_time.?);
    _ = press(&screen, "x\nkath\n");
    try std.testing.expectEqualStrings("Asia/Kathmandu", state.zone.get());
}

test "a key that is held since before an answer of Linux sends no change, and a new press does" {
    defer the_pages = .{};
    const services = &the_pages.services;
    const theme = kit.BuiltInTheme.default.load();
    for ([_]Row{ .ethernet, .adb, .network_time, .start_with }) |row| for ([_]bool{ false, true }) |on| for (std.enums.values(Group)) |group| {
        const index = std.mem.indexOfScalar(Row, group.rows(), row) orelse continue;
        errdefer std.debug.print("{t} to {}\n", .{ row, on });
        var screen = Settings.showing(.{}, group, index, null);
        const state = &services.state;
        state.ethernet = if (on) .off else .on;
        state.adb = !on;
        state.network_time = !on;
        state.starts_qubix = !on;
        const key: u8 = if (on) 'c' else 'z';
        services.is_changing = true;
        _ = screen.handleKey(.{ .key = .{ .character = key }, .down = true });
        services.is_changing = false;
        services.problem.set("No answer. It may still turn off.");
        const answered = try Shown.draw(&screen, &theme, 0);
        for (0..3) |_| _ = screen.handleKey(.{ .key = .{ .character = key }, .down = true, .repeat = true });
        try std.testing.expectEqualSlices(u8, answered, try Shown.draw(&screen, &theme, 1));
        try std.testing.expectEqual(!on, Settings.linuxSwitch(row).?);
        _ = screen.handleKey(.{ .key = .{ .character = key }, .down = true });
        try std.testing.expectEqual(null, screen.problem());
        // Without ADB a computer would lose the device, so that asks first.
        const asks = row == .adb and !on;
        try std.testing.expectEqual(asks, screen.question != null);
        try std.testing.expectEqual(on != asks, Settings.linuxSwitch(row).?);
    };
}

test "the launcher that starts first is a choice, and the stock one opens after a question" {
    const state = &the_pages.services.state;
    var screen = Settings.showing(.{}, .launcher, 0, null);
    _ = press(&screen, "z");
    try std.testing.expect(!state.starts_qubix.?);
    _ = press(&screen, "c");
    try std.testing.expect(state.starts_qubix.?);
    _ = press(&screen, "x\n");
    try std.testing.expect(screen.question != null);
    // Without the package there is nothing to choose, and it says so.
    screen = Settings.showing(.{}, .launcher, 1, null);
    state.starts_qubix = null;
    _ = press(&screen, "\n");
    try std.testing.expect(screen.question == null and screen.problem() != null);
    the_pages.services.showSample();
}

test "after a Turn Off without an answer its rows and its question say to wait, and nothing else does" {
    const theme = kit.BuiltInTheme.default.load();
    const services = &the_pages.services;
    try std.testing.expect(kit.mono.measure(late_note) <= kit.widgets.content.w - 16);
    defer services.showSample();
    defer services.late = null;
    for (Group.power.rows(), 0..) |row, index| for ([_]kit.leaving.Choice{ .turn_off, .restart }) |choice| {
        services.late = null;
        var screen = Settings.showing(.{}, .power, index, null);
        services.io = std.testing.io;
        const usual = try Shown.draw(&screen, &theme, 0);
        services.late = .{ .choice = choice, .at_ms = kit.leaving.Request.nowMs(std.testing.io) };
        const is_ending = row == .restart or row == .power_off;
        try std.testing.expectEqual(!is_ending, std.mem.eql(u8, usual, try Shown.draw(&screen, &theme, 1)));
        if (!is_ending) continue;
        _ = press(&screen, "\n");
        try std.testing.expectStringStartsWith(screen.question.?.message, if (choice == .turn_off) "The last try may still turn the device off. Wait two minutes" else "The last try may still restart the device. Wait two minutes");
        // Cancel is selected, and the advice stays for the next look.
        _ = press(&screen, "\n");
        try std.testing.expect(screen.question == null and services.problem.length == 0);
        services.late.?.at_ms -|= kit.leaving.patience_ms;
        if (services.unanswered() != null) return error.SkipZigTest;
        _ = press(&screen, "\n");
        try std.testing.expect(std.mem.endsWith(u8, screen.question.?.message, "Apps save and close first."));
        try std.testing.expectEqualSlices(u8, usual, blk: {
            screen.question = null;
            break :blk try Shown.draw(&screen, &theme, 1);
        });
    };
}

test "while Linux ends the device no question opens, and when it is still on the rows say what to do" {
    const services = &the_pages.services;
    defer services.showSample();
    var screen = Settings.showing(.{}, .power, 0, null);
    for (Group.power.rows(), 0..) |row, index| if (row == .restart or row == .power_off) {
        screen.rows[@backingInt(Group.power)] = index;
        services.is_changing = true;
        _ = press(&screen, "\n");
        try std.testing.expect(screen.question == null);
        try std.testing.expectEqualStrings("One Moment...", screen.problem().?);
        services.is_changing = false;
        services.problem.set(kit.leaving.still_on);
        try std.testing.expectEqualStrings(still_on_note, Settings.noteNow(row));
        _ = press(&screen, "\n");
        try std.testing.expect(screen.question != null and screen.problem() == null);
        try std.testing.expectEqualStrings(row.note(), Settings.noteNow(row));
        screen.question = null;
    };
}

test "a Turn Off or Restart that Settings can't send names Home and Terminal, whatever Home says" {
    const io = std.testing.io;
    defer the_pages = .{};
    var screen = Settings.showing(.{}, .power, 0, null);
    the_pages.services = .{ .io = io, .is_sample = false, .leaver = "/no/such/program", .change = .{ .processes = "/nowhere" } };
    the_pages.services.change.enter(.{ .path = "/dev/null" });
    for (Group.power.rows(), 0..) |row, index| if (row == .restart or row == .power_off) {
        screen.rows[@backingInt(Group.power)] = index;
        try std.testing.expectEqualStrings(row.note(), Settings.noteNow(row));
        the_pages.services.set(if (row == .restart) .{ .restart = .default } else .{ .power_off = .default });
        try std.testing.expectEqualStrings("Not possible now. Use Power on Home.", screen.problem().?);
        try std.testing.expectEqualStrings(if (row == .restart) "Or type sudo reboot in Terminal." else "Or type sudo poweroff in Terminal.", Settings.noteNow(row));
        the_pages.services.problem.length = 0;
    };
}

test "how a Turn Off or Restart went shows before an older save that failed, which is back after the next key" {
    defer the_pages = .{};
    const services = &the_pages.services;
    for (Group.power.rows(), 0..) |row, index| if (row == .restart or row == .power_off) {
        var screen = Settings.showing(.{}, .power, index, null);
        screen.save_error = error.AccessDenied;
        const unsaved = saveFailure(error.AccessDenied);
        try std.testing.expectEqualStrings(unsaved, screen.problem().?);
        services.is_changing = true;
        try std.testing.expectEqualStrings("One Moment...", screen.problem().?);
        services.is_changing = false;
        for ([_][]const u8{ kit.leaving.sent_nothing, kit.leaving.still_on, kit.leaving.Choice.turn_off.unanswered(), "Refused." }) |outcome| {
            services.problem.set(outcome);
            try std.testing.expectEqualStrings(outcome, screen.problem().?);
            _ = press(&screen, "f");
            try std.testing.expectEqualStrings(unsaved, screen.problem().?);
            _ = press(&screen, "x");
        }
        // With Esc too, on the list of groups.
        services.problem.set("Refused.");
        _ = press(&screen, "q");
        try std.testing.expect(screen.open == null);
        try std.testing.expectEqualStrings(unsaved, screen.problem().?);
    };
    // While C is held, the outcome stays, whether the setting can be saved or not. A failed save shows after it.
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    try directory.dir.createDirPath(io, "blocked");
    var buffer: [1024]u8 = undefined;
    const length = try directory.dir.realPathFile(io, ".", &buffer);
    var path_buffer: [1100]u8 = undefined;
    for ([_][]const u8{ "blocked", "settings.conf" }) |name| {
        var screen = Settings.showing(.{}, .display, 1, null);
        screen.storage = .{ .io = io, .path = try std.fmt.bufPrint(&path_buffer, "{s}/{s}", .{ buffer[0..length], name }) };
        services.problem.set("Refused.");
        _ = screen.handleKey(.{ .key = .{ .character = 'c' }, .down = true, .repeat = true });
        try std.testing.expectEqual(screen.save_error == null, std.mem.eql(u8, name, "settings.conf"));
        try std.testing.expectEqualStrings("Refused.", screen.problem().?);
        _ = press(&screen, "f");
        try std.testing.expectEqual(screen.save_error != null, screen.problem() != null);
    }
}

test "a late answer of Linux shows in any list until the next key, and a held key doesn't count" {
    defer the_pages = .{};
    const problem = &the_pages.services.problem;
    const unsaved = saveFailure(error.FileTooBig);
    for ([_]?Group{ null, .display, .sound, .power }) |group| for ([_][]const u8{ "f", "x", "\n", "z", "c" }) |key| {
        var screen = Settings.showing(.{}, group, 1, null);
        screen.save_error = error.FileTooBig;
        problem.set("Refused.");
        try std.testing.expectEqualStrings("Refused.", screen.problem().?);
        _ = screen.handleKey(.{ .key = .{ .character = 'x' }, .down = true, .repeat = true });
        try std.testing.expectEqualStrings("Refused.", screen.problem().?);
        _ = screen.handleKey(.{ .key = .{ .character = 'x' }, .down = false });
        try std.testing.expectEqualStrings("Refused.", screen.problem().?);
        _ = press(&screen, key);
        try std.testing.expectEqualStrings(unsaved, screen.problem().?);
    };
}

test "Quick Controls shows a late answer of Linux over its rows until the next key" {
    defer the_pages = .{};
    const theme = kit.BuiltInTheme.default.load();
    const services = &the_pages.services;
    for ([_]?anyerror{ null, error.FileTooBig }) |save_error| for ([_]?usize{ null, 0 }) |picked| {
        var screen = Settings.showing(.{}, .quick_controls, 0, picked);
        screen.save_error = save_error;
        // The wait isn't told there, as it would cover a row for long.
        services.is_changing = true;
        try std.testing.expectEqual(null, screen.notification());
        services.is_changing = false;
        try std.testing.expectEqual(null, screen.notification());
        for ([_][]const u8{ "x", "2", "q" }) |key| {
            screen.open = .quick_controls;
            screen.picked = picked;
            const usual = try Shown.draw(&screen, &theme, 0);
            services.problem.set("Refused.");
            try std.testing.expect(!std.mem.eql(u8, usual, try Shown.draw(&screen, &theme, 1)));
            _ = screen.handleKey(.{ .key = .{ .character = 'x' }, .down = true, .repeat = true });
            try std.testing.expectEqualStrings("Refused.", screen.notification().?);
            _ = press(&screen, key);
            try std.testing.expectEqual(null, screen.notification());
        }
    };
    // The other groups have a line for it.
    var screen = Settings.showing(.{}, .display, 0, null);
    services.problem.set("Refused.");
    try std.testing.expectEqual(null, screen.notification());
}

test "the swap by number is no key of the help while a password takes the numbers" {
    defer the_pages = .{};
    const theme = kit.BuiltInTheme.default.load();
    var screen = Settings.showing(.{}, .quick_controls, 0, 0);
    try expectHelp(&screen, "1-8");
    const password = &the_pages.services.change.password;
    password.open(std.testing.io, .{ .user = "ada" }, "{s} needs your password.", .{"Restarting"});
    var ui: kit.Ui = .begin(&test_canvas, .{ .theme = &theme, .status = .{} });
    kit.ui.build(&ui, &screen);
    ui.end();
    try std.testing.expectEqual(0, ui.help_count);
    _ = press(&screen, "1q");
    try std.testing.expectEqual(0, screen.picked);
    try expectHelp(&screen, "1-8");
}

test "the pages of the clock keep what is typed until Linux has ended the last change and its answer was seen" {
    defer the_pages = .{};
    const services = &the_pages.services;
    const theme = kit.BuiltInTheme.default.load();
    try std.testing.expect(kit.mono.measure(busy_note) <= 288);
    for ([_]Row{ .time_zone, .clock }) |row| for ([_]bool{ false, true }) |is_early| {
        var screen = Settings.showing(.{}, .date_time, 0, null);
        services.state.network_time = false;
        const before = services.state.zone;
        screen.openPage(row);
        if (row == .time_zone) _ = press(&screen, "paris");
        const usual = try Shown.draw(&screen, &theme, 0);
        if (is_early) {
            services.is_changing = true;
            _ = press(&screen, "\n");
            try std.testing.expect(!std.mem.eql(u8, usual, try Shown.draw(&screen, &theme, 1)));
            try std.testing.expectEqualStrings(busy_note, screen.notification().?);
            // Going on with the page takes the notification away, and Enter brings it back.
            _ = press(&screen, "^");
            try std.testing.expectEqual(null, screen.notification());
            _ = press(&screen, "\n");
            services.is_changing = false;
        }
        services.problem.set("No answer. It may still turn off.");
        if (!is_early) {
            try std.testing.expectEqual(null, screen.notification());
            _ = press(&screen, "\n");
        }
        // A held Enter hasn't read it.
        _ = screen.handleKey(.{ .key = .{ .named = .enter }, .down = true, .repeat = true });
        try std.testing.expectEqualStrings("No answer. It may still turn off.", screen.notification().?);
        try std.testing.expectEqual(row, screen.page.?);
        try std.testing.expectEqualStrings(before.get(), services.state.zone.get());
        if (row == .time_zone) try std.testing.expectEqualStrings("paris", the_pages.zone.field.text());
        _ = press(&screen, "\n");
        try std.testing.expect(screen.page == null and services.problem.length == 0 and screen.notification() == null);
        if (row == .time_zone) try std.testing.expectEqualStrings("Europe/Paris", services.state.zone.get());
        // An Enter that is held since before does nothing.
        screen.openPage(row);
        _ = screen.handleKey(.{ .key = .{ .named = .enter }, .down = true, .repeat = true });
        try std.testing.expectEqual(row, screen.page.?);
    };
    // Esc leaves the page, and the answer is on the line of the group.
    var screen = Settings.showing(.{}, .date_time, 0, null);
    screen.openPage(.time_zone);
    services.problem.set("Refused.");
    _ = press(&screen, "q");
    try std.testing.expect(screen.page == null);
    try std.testing.expectEqualStrings("Refused.", screen.problem().?);
}

test "a password that Linux wants late is asked for on every page, and Esc cancels it before the page goes" {
    const io = std.testing.io;
    defer the_pages = .{};
    const password = &the_pages.services.change.password;
    for ([_]kit.BuiltInTheme{ .default, .orange }) |name| for (std.enums.values(Group)) |group| for (group.rows(), 0..) |row, index| if (row.kind() == .page) {
        errdefer std.debug.print("{t}\n", .{row});
        // With a question of the page open too, where it has one.
        for ([_]bool{ false, true }) |asks| {
            const theme = name.load();
            var screen = Settings.showing(.{}, group, index, null);
            the_pages.services.state.network_time = false;
            screen.io = io;
            _ = press(&screen, "\n");
            try std.testing.expectEqual(row, screen.page.?);
            if (asks) switch (row) {
                .networks => {
                    the_pages.wifi.mode = .question;
                    the_pages.wifi.question = .init(.{ .message = "Forget Seagull?", .confirm_label = "Forget", .cancel_label = "Keep", .default_choice = .cancel });
                },
                .devices => the_pages.bluetooth.forgetting = .init(.{ .message = "Forget all?", .confirm_label = "Forget", .cancel_label = "Keep", .default_choice = .cancel }),
                .updates => the_pages.updates.question = .init(.{ .message = "Install all?", .confirm_label = "Update", .cancel_label = "Not Now", .default_choice = .cancel }),
                else => continue,
            };
            const before = try Shown.draw(&screen, &theme, 0);
            password.open(io, .{ .user = "ada" }, "{s} needs your password.", .{"Restarting"});
            const asking = try Shown.draw(&screen, &theme, 1);
            try std.testing.expect(!std.mem.eql(u8, before, asking));
            // What is typed goes where it shows.
            _ = press(&screen, "x");
            try std.testing.expectEqual(1, password.count);
            try std.testing.expect(!std.mem.eql(u8, asking, try Shown.draw(&screen, &theme, 2)));
            _ = press(&screen, "q");
            try std.testing.expect(!password.isOpen());
            try std.testing.expectEqual(row, screen.page.?);
            try std.testing.expectEqualSlices(u8, before, try Shown.draw(&screen, &theme, 2));
            if (asks) continue;
            _ = press(&screen, "q");
            try std.testing.expectEqual(null, screen.page);
        }
    };
}

test "each screen is built without mistakes, in a small part of the frame's storage" {
    const theme = kit.BuiltInTheme.default.load();
    const context: kit.Context = .{ .theme = &theme, .status = .{} };
    for ([_]?Group{ null, .display, .sound, .wireless, .wired, .keys, .power, .date_time, .device, .launcher, .quick_controls }) |group| {
        var screen = Settings.showing(.{}, group, 2, if (group == .quick_controls) 1 else null);
        screen.save_error = error.AccessDenied;
        screen.theme = kit.BuiltInTheme.orange.load();
        var ui: kit.Ui = .begin(&test_canvas, context);
        kit.ui.build(&ui, &screen);
        ui.end();
        try std.testing.expectEqual(null, ui.problem);
        try std.testing.expect(ui.used <= 192 and ui.count <= 48);
    }
}

test "a value in the highlight has the colour of text on main where the selected row is filled" {
    for ([_]kit.BuiltInTheme{ .default, .orange }) |name| {
        const theme = name.load();
        const on_selected: kit.Role = if (theme.selected == .fill) .text_on_main else .highlight;
        // The first row is picked, and then the selection leaves it.
        var screen = Settings.showing(.{}, .quick_controls, 0, 0);
        screen.theme = theme;
        const picked = screen.values.quick_controls[0].label();
        try expectValue(&screen, &theme, picked, "Picked", on_selected);
        _ = press(&screen, "x");
        try expectValue(&screen, &theme, picked, "Picked", .highlight);

        screen = Settings.showing(.{}, .wireless, 1, null);
        screen.theme = theme;
        _ = press(&screen, "\n");
        try expectValue(&screen, &theme, "Lighthouse", "Connected", on_selected);
        _ = press(&screen, "x");
        try expectValue(&screen, &theme, "Lighthouse", "Connected", .highlight);

        screen = Settings.showing(.{}, .wireless, 3, null);
        screen.theme = theme;
        _ = press(&screen, "\nx");
        const bluetooth = &the_pages.bluetooth;
        bluetooth.visible_left_ms = 120_000;
        try expectValue(&screen, &theme, "Visible to Others", "2:00", on_selected);
        try expectValue(&screen, &theme, "Sample Headphones", "Connected", .highlight);
        _ = press(&screen, "xx");
        try expectValue(&screen, &theme, "Visible to Others", "2:00", .highlight);
        try expectValue(&screen, &theme, "Sample Headphones", "Connected", on_selected);
        bluetooth.visible_left_ms = null;
    }
}

test "every screen renders in both themes" {
    for ([_]kit.BuiltInTheme{ .default, .orange }) |name| {
        const theme = name.load();
        const context: kit.Context = .{ .theme = &theme, .status = .{} };
        for ([_]?Group{ null, .display, .sound, .wireless, .wired, .keys, .power, .date_time, .device, .launcher, .quick_controls }) |group| {
            var screen = Settings.showing(.{ .mute = true, .airplane = true }, group, 7, null);
            screen.render(&test_canvas, context);
        }
        Settings.showing(.{}, .quick_controls, 6, 2).render(&test_canvas, context);
    }
}
