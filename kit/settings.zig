//! Settings of Qubix OS: their values and the file that keeps them.
//!
//! The file is text, one "key value" line for each setting, such as "brightness 70". Lines
//! that start with # are comments. A key that isn't known is skipped and a value that isn't
//! valid keeps its default, so an older or newer file never stops the system.

const std = @import("std");
const audio_choice = @import("audio_choice.zig");
const BuiltInTheme = @import("theme.zig").BuiltIn;
const paths = @import("paths.zig");

/// Room for every setting. A complete file of them is under 700 bytes, and each of the seven choices for the sound can add 180.
const max_values_size = 2048;
/// The largest file: the settings, then the lines of other apps that saving keeps. An app reads its own line with `readLines`.
pub const max_file_size = 8 * 1024;

/// How many Quick Controls the panel on Home shows. The others are spares.
pub const panel_rows = 6;

/// Brightness and volume change in steps of this many percent.
pub const percent_step = 10;

/// The lowest brightness, so that the screen never goes dark by accident.
pub const min_brightness = 10;

pub const ScreenTimeout = enum {
    @"30s",
    @"1min",
    @"2min",
    @"5min",
    never,

    pub fn label(self: ScreenTimeout) []const u8 {
        return switch (self) {
            .@"30s" => "30 s",
            .@"1min" => "1 min",
            .@"2min" => "2 min",
            .@"5min" => "5 min",
            .never => "Never",
        };
    }

    /// Seconds without a key press before the screen goes dark, or none.
    pub fn seconds(self: ScreenTimeout) ?u32 {
        return switch (self) {
            .@"30s" => 30,
            .@"1min" => 60,
            .@"2min" => 120,
            .@"5min" => 300,
            .never => null,
        };
    }
};

/// A setting that can be a row of Quick Controls.
pub const Control = enum {
    wifi,
    bluetooth,
    airplane,
    mute,
    brightness,
    volume,
    ext_power,
    grove_power,

    pub fn label(self: Control) []const u8 {
        return switch (self) {
            .wifi => "Wi-Fi",
            .bluetooth => "Bluetooth",
            .airplane => "Airplane",
            .mute => "Mute",
            .brightness => "Brightness",
            .volume => "Volume",
            .ext_power => "EXT Power",
            .grove_power => "Grove Power",
        };
    }
};

/// The radios of the device, which airplane mode turns off.
pub const Radio = enum { wifi, bluetooth };

pub const default_order = [_]Control{ .wifi, .bluetooth, .airplane, .mute, .brightness, .volume, .ext_power, .grove_power };

/// A setting that Search finds and Settings opens directly. Quick Controls stands for its
/// whole list of eight rows.
pub const Setting = enum {
    brightness,
    screen_timeout,
    theme,
    volume,
    mute,
    audio_output,
    audio_input,
    wifi,
    bluetooth,
    airplane,
    key_repeat,
    external_keyboards,
    ext_power,
    grove_power,
    networks,
    devices,
    ethernet,
    adb,
    battery,
    restart,
    power_off,
    network_time,
    clock,
    time_zone,
    storage,
    updates,
    about,
    licences,
    quick_controls,
    start_with,
    stock_launcher,

    pub fn label(self: Setting) []const u8 {
        return switch (self) {
            .brightness => "Brightness",
            .screen_timeout => "Screen Timeout",
            .theme => "Theme",
            .volume => "Volume",
            .mute => "Mute",
            .audio_output => "Audio Output",
            .audio_input => "Audio Input",
            .wifi => "Wi-Fi",
            .bluetooth => "Bluetooth",
            .airplane => "Airplane Mode",
            .key_repeat => "Key Repeat",
            .external_keyboards => "External Keyboards",
            .ext_power => "EXT Power",
            .grove_power => "Grove Power",
            .networks => "Networks",
            .devices => "Bluetooth Devices",
            .ethernet => "Ethernet",
            .adb => "ADB",
            .battery => "Battery",
            .restart => "Restart",
            .power_off => "Turn Off",
            .network_time => "Set by Network",
            .clock => "Date and Time",
            .time_zone => "Time Zone",
            .storage => "Storage",
            .updates => "Updates",
            .about => "About",
            .licences => "Licences",
            .quick_controls => "Quick Controls",
            .start_with => "Start With",
            .stock_launcher => "Stock Launcher",
        };
    }

    /// The group of Settings that has it.
    pub fn group(self: Setting) []const u8 {
        return switch (self) {
            .brightness, .screen_timeout, .theme => "Display",
            .volume, .mute, .audio_output, .audio_input => "Sound",
            .wifi, .networks, .bluetooth, .devices, .airplane => "Wireless",
            .ethernet, .adb => "Wired",
            .key_repeat, .external_keyboards => "Keys",
            .battery, .ext_power, .grove_power, .restart, .power_off => "Power",
            .network_time, .clock, .time_zone => "Date and Time",
            .storage, .updates, .about, .licences => "Device",
            .quick_controls => "Quick Controls",
            .start_with, .stock_launcher => "Launcher",
        };
    }

    /// The name that Settings takes as its argument, such as "screen-timeout".
    pub fn name(self: Setting) []const u8 {
        return switch (self) {
            inline else => |setting| comptime dashed(@tagName(setting)),
        };
    }

    pub fn parse(text: []const u8) ?Setting {
        return parseEnum(Setting, text);
    }
};

/// The name of a built-in theme as Settings shows it: its main colour, as its file in assets/themes writes it. A test compares them.
/// In settings.conf a theme keeps the name of that file.
pub fn themeLabel(theme: BuiltInTheme) []const u8 {
    return switch (theme) {
        .default => "#56728B",
        .orange => "#FF7E30",
    };
}

/// An app with choices of its own for the sound.
pub const AudioApp = enum { messages, recorder, scope };

/// The name of the value that has a choice for the sound, such as messages_output. Null when there is none: Scope makes no sound.
fn audioField(comptime app: ?AudioApp, comptime side: audio_choice.Side) ?[]const u8 {
    const name = (if (app) |known| @tagName(known) else "audio") ++ "_" ++ @tagName(side);
    return if (@hasField(Values, name)) name else null;
}

/// The longest app name that a favourite keeps.
pub const max_name = 32;

/// An app that a number key opens from any page of Home, by its name. Empty when unset.
pub const Favourite = struct {
    buffer: [max_name]u8 = @splat(0),
    length: u8 = 0,

    /// A favourite for the app, if the name fits and has no spaces.
    pub fn of(app: []const u8) ?Favourite {
        if (app.len == 0 or app.len > max_name or std.mem.indexOfAny(u8, app, " \t") != null) return null;
        var favourite: Favourite = .{ .length = @intCast(app.len) };
        @memcpy(favourite.buffer[0..app.len], app);
        return favourite;
    }

    /// The app's name, or null for an empty slot.
    pub fn name(self: *const Favourite) ?[]const u8 {
        return if (self.length == 0) null else self.buffer[0..self.length];
    }
};

/// The keys of the favourites on Home, in the order of the file.
pub const favourite_keys = "7890";

/// The favourites until the menu of a tile changes them.
const default_favourites = [favourite_keys.len]Favourite{
    Favourite.of("messages").?, Favourite.of("ssh").?, Favourite.of("terminal").?, Favourite.of("files").?,
};

pub const Values = struct {
    /// Percent, from min_brightness to 100 in steps of percent_step.
    brightness: u8 = 70,
    screen_timeout: ScreenTimeout = .@"2min",
    theme: BuiltInTheme = .default,
    /// Percent, from 0 to 100 in steps of percent_step.
    volume: u8 = 50,
    mute: bool = false,
    wifi: bool = true,
    bluetooth: bool = false,
    /// Kept apart from Wi-Fi and Bluetooth, so that turning it off brings back what they were.
    airplane: bool = false,
    key_repeat: bool = true,
    /// Whether a keyboard over USB or Bluetooth types here. Off, it is left to a desktop on an HDMI screen.
    external_keyboards: bool = true,
    ext_power: bool = false,
    grove_power: bool = false,
    /// Every control once: the first panel_rows are on Home, the rest are spares.
    quick_controls: [default_order.len]Control = default_order,
    /// The apps that 7, 8, 9 and 0 open on Home.
    favourites: [favourite_keys.len]Favourite = default_favourites,
    /// Where the sound goes and which microphone is used: for the system, and for the apps that can have their own.
    audio_output: audio_choice.Choice = .automatic,
    audio_input: audio_choice.Choice = .automatic,
    messages_output: audio_choice.Choice = .system,
    messages_input: audio_choice.Choice = .system,
    recorder_output: audio_choice.Choice = .system,
    recorder_input: audio_choice.Choice = .system,
    scope_input: audio_choice.Choice = .system,

    /// The choices that count for the sound of an app, or for one that has none of its own.
    pub fn audio(self: *const Values, app: ?AudioApp, side: audio_choice.Side) audio_choice.Picked {
        return switch (side) {
            inline else => |known| .{
                .system = @field(self, audioField(null, known).?),
                .app = if (app) |owner| switch (owner) {
                    inline else => |each| if (comptime audioField(each, known)) |name| @field(self, name) else .system,
                } else .system,
            },
        };
    }

    /// Changes the choice of an app, or that of the system.
    pub fn chooseAudio(self: *Values, app: ?AudioApp, side: audio_choice.Side, choice: audio_choice.Choice) void {
        switch (side) {
            inline else => |known| if (app) |owner| switch (owner) {
                inline else => |each| if (comptime audioField(each, known)) |name| {
                    @field(self, name) = choice;
                },
            } else {
                @field(self, audioField(null, known).?) = choice;
            },
        }
    }

    /// Reads a settings file. Whatever is missing or not valid keeps its default.
    pub fn parse(text: []const u8) Values {
        var values: Values = .{};
        var lines = std.mem.tokenizeAny(u8, text, "\r\n");
        while (lines.next()) |line| {
            const trimmed = std.mem.trim(u8, line, " \t");
            if (trimmed.len == 0 or trimmed[0] == '#') continue;
            const space = std.mem.indexOfAny(u8, trimmed, " \t") orelse continue;
            values.set(trimmed[0..space], std.mem.trim(u8, trimmed[space..], " \t"));
        }
        return values;
    }

    /// Whether a key in the file names one of these values.
    fn knows(key: []const u8) bool {
        inline for (comptime std.meta.fieldNames(Values)) |name| {
            if (isSameKey(name, key)) return true;
        }
        return false;
    }

    /// Sets one value from its key and text in the file, if both are valid.
    fn set(self: *Values, key: []const u8, text: []const u8) void {
        inline for (comptime std.meta.fieldNames(Values)) |name| {
            if (isSameKey(name, key)) {
                if (parseValue(@FieldType(Values, name), name, text)) |value| @field(self, name) = value;
                return;
            }
        }
    }

    /// Writes the file. It is the same text that parse reads.
    pub fn format(self: *const Values, buffer: *[max_values_size]u8) []const u8 {
        var length: usize = 0;
        const header = "# Qubix OS settings: one \"key value\" line each.\n";
        @memcpy(buffer[0..header.len], header);
        length += header.len;
        inline for (comptime std.meta.fieldNames(Values)) |name| {
            var key: [name.len]u8 = name[0..].*;
            std.mem.replaceScalar(u8, &key, '_', '-');
            const value = @field(self, name);
            const written = switch (@FieldType(Values, name)) {
                u8 => std.fmt.bufPrint(buffer[length..], "{s} {d}\n", .{ &key, value }),
                bool => std.fmt.bufPrint(buffer[length..], "{s} {s}\n", .{ &key, if (value) "on" else "off" }),
                [default_order.len]Control => writeOrder(buffer[length..], &key, &value),
                [favourite_keys.len]Favourite => writeFavourites(buffer[length..], &key, &value),
                audio_choice.Choice => writeAudio(buffer[length..], &key, &value),
                else => std.fmt.bufPrint(buffer[length..], "{s} {t}\n", .{ &key, value }),
            } catch unreachable; // max_values_size has room for every value
            length += written.len;
        }
        return buffer[0..length];
    }

    /// Whether a radio is on, which airplane mode prevents.
    pub fn isRadioOn(self: *const Values, comptime radio: Radio) bool {
        return !self.airplane and @field(self, @tagName(radio));
    }

    /// The value of a control as the panel shows it, such as "On" or "70%".
    pub fn describe(self: *const Values, control: Control, buffer: *[8]u8) []const u8 {
        return switch (control) {
            .brightness => std.fmt.bufPrint(buffer, "{d}%", .{self.brightness}) catch unreachable,
            .volume => std.fmt.bufPrint(buffer, "{d}%", .{self.volume}) catch unreachable,
            .wifi => if (self.isRadioOn(.wifi)) "On" else "Off",
            .bluetooth => if (self.isRadioOn(.bluetooth)) "On" else "Off",
            inline else => |switch_control| if (@field(self, @tagName(switch_control))) "On" else "Off",
        };
    }

    /// The value of a setting as Search shows it, such as "2 min".
    pub fn describeSetting(self: *const Values, setting: Setting, buffer: *[16]u8) []const u8 {
        return switch (setting) {
            .screen_timeout => self.screen_timeout.label(),
            .theme => themeLabel(self.theme),
            .key_repeat => if (self.key_repeat) "On" else "Off",
            .quick_controls => std.fmt.bufPrint(buffer, "{d} on Home", .{panel_rows}) catch unreachable,
            inline .brightness, .volume, .mute, .wifi, .bluetooth, .airplane, .ext_power, .grove_power => |control| self.describe(@field(Control, @tagName(control)), buffer[0..8]),
            // Linux keeps these, and Settings asks it once it is open.
            else => ">",
        };
    }

    /// Lowers a value or turns a switch off, or raises it or turns it on. Raising the volume also
    /// turns the sound on, as someone who does wants to hear something. A radio that is turned on
    /// ends airplane mode, and the other one stays off.
    pub fn change(self: *Values, control: Control, raise: bool) void {
        switch (control) {
            .brightness => self.brightness = stepPercent(self.brightness, min_brightness, raise),
            .volume => {
                self.volume = stepPercent(self.volume, 0, raise);
                if (raise) self.mute = false;
            },
            .wifi, .bluetooth => {
                if (self.airplane) {
                    if (!raise) return;
                    self.airplane = false;
                    self.wifi = false;
                    self.bluetooth = false;
                }
                if (control == .wifi) self.wifi = raise else self.bluetooth = raise;
            },
            inline else => |switch_control| @field(self, @tagName(switch_control)) = raise,
        }
    }
};

fn stepPercent(value: u8, min: u8, raise: bool) u8 {
    return if (raise) @min(value + percent_step, 100) else @max(value -| percent_step, min);
}

/// A name of Zig as the file writes it: "screen_timeout" becomes "screen-timeout".
fn dashed(comptime field: []const u8) []const u8 {
    comptime var text: [field.len]u8 = field[0..].*;
    std.mem.replaceScalar(u8, &text, '_', '-');
    const finished = text;
    return &finished;
}

/// Files write "screen-timeout" where Zig needs "screen_timeout".
fn isSameKey(field: []const u8, key: []const u8) bool {
    if (field.len != key.len) return false;
    for (field, key) |a, b| if (a != b and !(a == '_' and b == '-')) return false;
    return true;
}

fn writeOrder(buffer: []u8, key: []const u8, order: []const Control) ![]u8 {
    var length = (try std.fmt.bufPrint(buffer, "{s}", .{key})).len;
    for (order) |control| {
        var name: [16]u8 = undefined;
        const tag = @tagName(control);
        @memcpy(name[0..tag.len], tag);
        std.mem.replaceScalar(u8, name[0..tag.len], '_', '-');
        length += (try std.fmt.bufPrint(buffer[length..], " {s}", .{name[0..tag.len]})).len;
    }
    length += (try std.fmt.bufPrint(buffer[length..], "\n", .{})).len;
    return buffer[0..length];
}

fn writeFavourites(buffer: []u8, key: []const u8, favourites: []const Favourite) ![]u8 {
    var length = (try std.fmt.bufPrint(buffer, "{s}", .{key})).len;
    for (favourites) |*favourite| length += (try std.fmt.bufPrint(buffer[length..], " {s}", .{favourite.name() orelse "-"})).len;
    length += (try std.fmt.bufPrint(buffer[length..], "\n", .{})).len;
    return buffer[0..length];
}

fn writeAudio(buffer: []u8, key: []const u8, choice: *const audio_choice.Choice) ![]u8 {
    var length = (try std.fmt.bufPrint(buffer, "{s} ", .{key})).len;
    length += (try choice.write(buffer[length..])).len;
    length += (try std.fmt.bufPrint(buffer[length..], "\n", .{})).len;
    return buffer[0..length];
}

/// The favourites, if there is a name or "-" for each key.
fn parseFavourites(text: []const u8) ?[favourite_keys.len]Favourite {
    var favourites: [favourite_keys.len]Favourite = undefined;
    var count: usize = 0;
    var words = std.mem.tokenizeAny(u8, text, " \t");
    while (words.next()) |word| {
        if (count == favourites.len) return null;
        favourites[count] = if (std.mem.eql(u8, word, "-")) .{} else Favourite.of(word) orelse return null;
        count += 1;
    }
    return if (count == favourites.len) favourites else null;
}

/// The order of Quick Controls, if it names every control exactly once.
fn parseOrder(text: []const u8) ?[default_order.len]Control {
    var order: [default_order.len]Control = undefined;
    var seen: [default_order.len]bool = @splat(false);
    var count: usize = 0;
    var words = std.mem.tokenizeAny(u8, text, " \t");
    while (words.next()) |word| {
        if (count == order.len) return null;
        const control = parseEnum(Control, word) orelse return null;
        if (seen[@backingInt(control)]) return null;
        seen[@backingInt(control)] = true;
        order[count] = control;
        count += 1;
    }
    return if (count == order.len) order else null;
}

fn parseEnum(comptime E: type, text: []const u8) ?E {
    inline for (comptime std.meta.fieldNames(E)) |name| if (isSameKey(name, text)) return @field(E, name);
    return null;
}

fn parseValue(comptime T: type, comptime name: []const u8, text: []const u8) ?T {
    return switch (T) {
        u8 => {
            const min: u8 = if (std.mem.eql(u8, name, "brightness")) min_brightness else 0;
            // parseInt also takes "+40" and "9_0", which are no spellings of this file.
            for (text) |digit| if (!std.ascii.isDigit(digit)) return null;
            const percent = std.fmt.parseInt(u8, text, 10) catch return null;
            if (percent < min or percent > 100 or percent % percent_step != 0) return null;
            return percent;
        },
        bool => if (std.mem.eql(u8, text, "on")) true else if (std.mem.eql(u8, text, "off")) false else null,
        [default_order.len]Control => parseOrder(text),
        [favourite_keys.len]Favourite => parseFavourites(text),
        audio_choice.Choice => audio_choice.Choice.parse(
            text,
            if (comptime std.mem.endsWith(u8, name, "_output")) .output else .input,
            comptime !std.mem.startsWith(u8, name, "audio_"),
        ),
        else => parseEnum(T, text),
    };
}

/// Where the settings are kept: QUBIX_SETTINGS, or settings.conf in the "qubix" folder of the
/// user's configuration folder, as paths.zig finds it. Null when there is no home folder.
pub fn path(environment: *const std.process.Environ.Map, buffer: []u8) ?[]const u8 {
    if (environment.get("QUBIX_SETTINGS")) |chosen| if (chosen.len > 0) return chosen;
    return paths.config(environment, "settings.conf", buffer);
}

/// Copies the lines of an old file that no value here knows, such as an app's own setting
/// like the Store's address, so that saving keeps them.
fn keptLines(old: []const u8, out: []u8) error{FileTooBig}![]const u8 {
    var length: usize = 0;
    var lines = std.mem.tokenizeAny(u8, old, "\r\n");
    while (lines.next()) |line| {
        const trimmed = std.mem.trim(u8, line, " \t");
        if (trimmed.len == 0 or trimmed[0] == '#') continue;
        const key = trimmed[0 .. std.mem.indexOfAny(u8, trimmed, " \t") orelse trimmed.len];
        if (Values.knows(key)) continue;
        if (length + trimmed.len + 1 > out.len) return error.FileTooBig;
        @memcpy(out[length..][0..trimmed.len], trimmed);
        out[length + trimmed.len] = '\n';
        length += trimmed.len + 1;
    }
    return out[0..length];
}

/// What the file has, or nothing when it isn't there. One byte more tells a file that is too long from one that just fits.
fn readText(io: std.Io, file_path: []const u8, buffer: *[max_file_size + 1]u8) ![]const u8 {
    return paths.readFile(io, .cwd(), file_path, buffer) catch |err| if (err == error.FileNotFound) "" else err;
}

/// The lines of the file, for an app that looks for its own there, such as the Store's address. A missing file has none, and one that
/// can't be read is an error. Of one that is too long, the lines count that are whole within the size.
pub fn readLines(io: std.Io, file_path: []const u8, buffer: *[max_file_size + 1]u8) ![]const u8 {
    return paths.wholeLines(try readText(io, file_path, buffer), max_file_size);
}

/// Reads the settings. A missing file gives the defaults, and one that can't be read an error.
pub fn read(io: std.Io, file_path: []const u8) !Values {
    var buffer: [max_file_size + 1]u8 = undefined;
    return .parse(try readLines(io, file_path, &buffer));
}

/// Reads the settings for a program that never saves them. An unreadable file gives the defaults.
pub fn load(io: std.Io, file_path: []const u8) Values {
    return read(io, file_path) catch .{};
}

/// Writes every value and the other lines of the old file, which has to be whole.
fn replace(io: std.Io, file_path: []const u8, old: []const u8, values: *const Values) !void {
    if (old.len > max_file_size) return error.FileTooBig;
    var text: [max_file_size]u8 = undefined;
    const known = values.format(text[0..max_values_size]);
    const length = known.len + (try keptLines(old, text[known.len..])).len;
    try paths.replaceFile(io, file_path, text[0..length]);
}

/// Replaces the file in one step, so a failed save leaves the old one whole. It fails when it can't keep the lines of
/// other apps, because the old file can't be read or is too long. A program that changes some values uses `saveChanges`.
pub fn save(io: std.Io, file_path: []const u8, values: *const Values) !void {
    var buffer: [max_file_size + 1]u8 = undefined;
    try replace(io, file_path, try readText(io, file_path, &buffer), values);
}

/// Saves the values that differ from `kept`, which are those of the file when it was last read or written here. The file may be
/// newer by now, so every other value is taken from it. Afterwards both have what the file has. A failed save changes neither.
pub fn saveChanges(io: std.Io, file_path: []const u8, kept: *Values, values: *Values) !void {
    var buffer: [max_file_size + 1]u8 = undefined;
    const old = try readText(io, file_path, &buffer);
    var newest: Values = .parse(old);
    inline for (comptime std.meta.fieldNames(Values)) |name| {
        if (!std.meta.eql(@field(kept, name), @field(values, name))) @field(newest, name) = @field(values, name);
    }
    try replace(io, file_path, old, &newest);
    kept.* = newest;
    values.* = newest;
}

test "a file without settings gives the defaults" {
    const values = Values.parse("");
    try std.testing.expectEqual(Values{}, values);
    try std.testing.expectEqual(70, values.brightness);
    try std.testing.expectEqual(ScreenTimeout.@"2min", values.screen_timeout);
    try std.testing.expectEqualSlices(Control, &default_order, &values.quick_controls);
}

test "settings are parsed, and unknown keys and bad values are skipped" {
    const values = Values.parse(
        \\# a comment
        \\brightness 40
        \\screen-timeout   never
        \\theme orange
        \\volume 55
        \\mute on
        \\wifi maybe
        \\bluetooth on
        \\colour purple
        \\key-repeat off
        \\quick-controls volume bluetooth airplane mute brightness wifi grove-power ext-power
        \\
    );
    try std.testing.expectEqual(40, values.brightness);
    try std.testing.expectEqual(ScreenTimeout.never, values.screen_timeout);
    try std.testing.expectEqual(BuiltInTheme.orange, values.theme);
    try std.testing.expectEqual(50, values.volume); // not a step of 10
    try std.testing.expect(values.mute and values.wifi and values.bluetooth and !values.key_repeat);
    try std.testing.expectEqual(Control.volume, values.quick_controls[0]);
    try std.testing.expectEqual(Control.ext_power, values.quick_controls[7]);
}

// packaging/qubix reads this value too, before anything else runs. The test of the package in scripts/qubix has the same samples.
test "the last valid brightness counts, however it is spaced" {
    for ([_]struct { []const u8, u8 }{
        .{ "brightness 10\n", 10 },                   .{ "brightness  10\n", 10 },                                                            .{ "brightness\t10\n", 10 },                .{ "\tbrightness 10 \t\n", 10 },
        .{ "brightness 10\r\nvolume 20\r\n", 10 },    .{ "brightness 010\n", 10 },                                                            .{ "brightness 080\n", 80 },                .{ "brightness 100", 100 },
        .{ "brightness 30\nbrightness 1\n", 30 },     .{ "brightness 30\nbrightness 60\nbrightness 110\nbrightness 65\nbrightness 0\n", 60 }, .{ "brightness 20\nbrightness +40\n", 20 }, .{ "brightness 60\nbrightness 9_0\n", 60 },
        .{ "brightness 30\nbrightness 70 80\n", 30 }, .{ "brightness 30\n# brightness 70\nbrightnesses 70\nbrightness70\n", 30 },
    }) |case| {
        errdefer std.debug.print("{s}\n", .{case[0]});
        try std.testing.expectEqual(case[1], Values.parse(case[0]).brightness);
    }
}

test "an order that misses or repeats a control keeps the default" {
    for ([_][]const u8{
        "quick-controls wifi bluetooth",
        "quick-controls wifi wifi airplane mute brightness volume ext-power grove-power",
        "quick-controls wifi bluetooth airplane mute brightness volume ext-power grove-power wifi",
        "quick-controls wifi bluetooth airplane mute brightness volume ext-power lamp",
        "brightness 0",
        "brightness 110",
        "volume -10",
        "screen-timeout 3min",
        "theme",
    }) |line| try std.testing.expectEqual(Values{}, Values.parse(line));
}

test "settings are written as they are read" {
    var values: Values = .{ .brightness = 100, .screen_timeout = .@"30s", .theme = .orange, .volume = 0, .mute = true, .wifi = false, .airplane = true, .ext_power = true };
    values.quick_controls[2] = .grove_power;
    values.quick_controls[7] = .airplane;
    var buffer: [max_values_size]u8 = undefined;
    const text = values.format(&buffer);
    try std.testing.expect(std.mem.indexOf(u8, text, "\nscreen-timeout 30s\n") != null);
    try std.testing.expect(std.mem.indexOf(u8, text, "\nquick-controls wifi bluetooth grove-power mute brightness volume ext-power airplane\n") != null);
    try std.testing.expectEqual(values, Values.parse(text));
}

test "the choices for the sound are kept for the system and for each app" {
    const headphones: audio_choice.Choice = .{ .device = audio_choice.Device.init("bluez_output.02_00_00_00_00_01.1", "Studio Headphones").? };
    var values: Values = .{};
    values.chooseAudio(null, .output, headphones);
    values.chooseAudio(.messages, .output, .speaker);
    values.chooseAudio(.recorder, .input, .headset);
    // It makes no sound.
    values.chooseAudio(.scope, .output, .speaker);
    var buffer: [max_values_size]u8 = undefined;
    const text = values.format(&buffer);
    try std.testing.expect(std.mem.indexOf(u8, text, "\naudio-output device bluez_output.02_00_00_00_00_01.1 Studio Headphones\naudio-input automatic\nmessages-output speaker\n") != null);
    const read_again = Values.parse(text);
    try std.testing.expectEqual(values, read_again);
    try std.testing.expectEqual(audio_choice.Picked{ .app = .speaker, .system = headphones }, read_again.audio(.messages, .output));
    try std.testing.expectEqual(audio_choice.Picked{ .app = .system, .system = .automatic }, read_again.audio(.messages, .input));
    try std.testing.expectEqual(audio_choice.Picked{ .app = .headset, .system = .automatic }, read_again.audio(.recorder, .input));
    try std.testing.expectEqual(audio_choice.Picked{ .app = .system, .system = headphones }, read_again.audio(.scope, .output));
    try std.testing.expectEqual(audio_choice.Picked{ .app = .system, .system = headphones }, read_again.audio(null, .output));
    // What isn't known, or belongs to the other side, keeps what was before.
    try std.testing.expectEqual(Values{}, Values.parse("audio-output system\naudio-input speaker\nmessages-output automatic\nrecorder-input lamp\nscope-input device\nscope-output speaker\n"));
    // The longest values have room, each of them.
    const long: audio_choice.Choice = .{ .device = audio_choice.Device.init(&@as([128]u8, @splat('n')), &@as([40]u8, @splat('l'))).? };
    for ([_]?AudioApp{ null, .messages, .recorder, .scope }) |app| for (std.enums.values(audio_choice.Side)) |side| values.chooseAudio(app, side, long);
    try std.testing.expectEqual(values, Values.parse(values.format(&buffer)));
}

test "values are changed in steps and stay in range" {
    var values: Values = .{};
    for (0..20) |_| values.change(.brightness, false);
    try std.testing.expectEqual(min_brightness, values.brightness);
    for (0..20) |_| values.change(.volume, true);
    try std.testing.expectEqual(100, values.volume);
    // Lowering the volume leaves the sound off, and raising it turns it on, also at the end.
    values.mute = true;
    values.change(.volume, false);
    try std.testing.expect(values.mute and values.volume == 90);
    values.volume = 100;
    values.change(.volume, true);
    try std.testing.expect(!values.mute);
    values.change(.bluetooth, true);
    values.change(.wifi, false);
    var buffer: [8]u8 = undefined;
    try std.testing.expectEqualStrings("On", values.describe(.bluetooth, &buffer));
    try std.testing.expectEqualStrings("Off", values.describe(.wifi, &buffer));
    try std.testing.expectEqualStrings("10%", values.describe(.brightness, &buffer));
}

test "a radio that is turned on ends airplane mode, and the other one stays off" {
    var values: Values = .{ .wifi = true, .bluetooth = true, .airplane = true };
    var buffer: [8]u8 = undefined;
    try std.testing.expectEqualStrings("Off", values.describe(.wifi, &buffer));
    // Off already.
    values.change(.wifi, false);
    try std.testing.expect(values.airplane and values.wifi);
    values.change(.bluetooth, true);
    try std.testing.expect(!values.airplane and !values.wifi and values.bluetooth);
    try std.testing.expectEqualStrings("On", values.describe(.bluetooth, &buffer));
    // After airplane mode both are what they were.
    values.change(.wifi, true);
    values.change(.airplane, true);
    values.change(.airplane, false);
    try std.testing.expect(values.wifi and values.bluetooth);
}

test "favourites are written and read, and a bad line keeps the default" {
    var values: Values = .{};
    values.favourites[1] = .{};
    values.favourites[2] = Favourite.of("christmas-tree").?;
    var buffer: [max_values_size]u8 = undefined;
    const text = values.format(&buffer);
    try std.testing.expect(std.mem.indexOf(u8, text, "\nfavourites messages - christmas-tree files\n") != null);
    try std.testing.expectEqual(values, Values.parse(text));
    try std.testing.expectEqualStrings("ssh", Values.parse("favourites a b").favourites[1].name().?);
    try std.testing.expectEqual(null, Values.parse("favourites - - - -").favourites[3].name());
    // Longer than max_name.
    try std.testing.expectEqualStrings("files", Values.parse("favourites - - - abcdefghijklmnopqrstuvwxyzabcdefghijkl").favourites[3].name().?);
}

test "a theme is named after its main colour" {
    for (std.enums.values(BuiltInTheme)) |theme| {
        const main = theme.load().main;
        var buffer: [7]u8 = undefined;
        try std.testing.expectEqualStrings(try std.fmt.bufPrint(&buffer, "#{X:0>2}{X:0>2}{X:0>2}", .{ main.r, main.g, main.b }), themeLabel(theme));
    }
}

test "each setting has a name for Settings, a group and a value" {
    const values: Values = .{};
    var buffer: [16]u8 = undefined;
    try std.testing.expectEqualStrings("screen-timeout", Setting.screen_timeout.name());
    try std.testing.expectEqual(Setting.quick_controls, Setting.parse("quick-controls").?);
    try std.testing.expectEqual(null, Setting.parse("lamp"));
    try std.testing.expectEqualStrings("Display", Setting.screen_timeout.group());
    try std.testing.expectEqualStrings("2 min", values.describeSetting(.screen_timeout, &buffer));
    try std.testing.expectEqualStrings("70%", values.describeSetting(.brightness, &buffer));
    try std.testing.expectEqualStrings("#56728B", values.describeSetting(.theme, &buffer));
    try std.testing.expectEqualStrings("6 on Home", values.describeSetting(.quick_controls, &buffer));
    for (std.enums.values(Setting)) |setting| {
        try std.testing.expectEqual(setting, Setting.parse(setting.name()).?);
        try std.testing.expect(values.describeSetting(setting, &buffer).len > 0);
    }
}

// packaging/qubix looks for the file in the same order, with its own test.
test "the path follows the environment" {
    var environment: std.process.Environ.Map = .init(std.testing.allocator);
    defer environment.deinit();
    var buffer: [256]u8 = undefined;
    try std.testing.expectEqual(null, path(&environment, &buffer));
    try environment.put("HOME", "/home/pi");
    try std.testing.expectEqualStrings("/home/pi/.config/qubix/settings.conf", path(&environment, &buffer).?);
    try environment.put("XDG_CONFIG_HOME", "/etc/xdg");
    try std.testing.expectEqualStrings("/etc/xdg/qubix/settings.conf", path(&environment, &buffer).?);
    try environment.put("QUBIX_HOME", "sample");
    try std.testing.expectEqualStrings("sample/.config/qubix/settings.conf", path(&environment, &buffer).?);
    try environment.put("QUBIX_SETTINGS", "here.conf");
    try std.testing.expectEqualStrings("here.conf", path(&environment, &buffer).?);
    // An empty one counts as unset.
    for ([_][2][]const u8{
        .{ "QUBIX_SETTINGS", "sample/.config/qubix/settings.conf" },
        .{ "QUBIX_HOME", "/etc/xdg/qubix/settings.conf" },
        .{ "XDG_CONFIG_HOME", "/home/pi/.config/qubix/settings.conf" },
    }) |step| {
        try environment.put(step[0], "");
        try std.testing.expectEqualStrings(step[1], path(&environment, &buffer).?);
    }
}

test "settings are saved and loaded again" {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var buffer: [1024]u8 = undefined;
    const length = try directory.dir.realPathFile(io, ".", &buffer);
    var path_buffer: [1100]u8 = undefined;
    const file_path = try std.fmt.bufPrint(&path_buffer, "{s}/qubix/settings.conf", .{buffer[0..length]});

    try std.testing.expectEqual(Values{}, load(io, file_path));
    const values: Values = .{ .theme = .orange, .volume = 20 };
    try save(io, file_path, &values);
    try std.testing.expectEqual(values, load(io, file_path));
    // Saved again over the first file, and nothing temporary left beside it.
    try save(io, file_path, &Values{});
    try std.testing.expectEqual(Values{}, load(io, file_path));
    try std.testing.expectError(error.FileNotFound, directory.dir.statFile(io, "qubix/settings.conf.new", .{}));
}

test "a pipe in the place of the settings holds nothing up, and is never replaced" {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var path_buffer: [128]u8 = undefined;
    const file_path = try std.fmt.bufPrint(&path_buffer, ".zig-cache/tmp/{s}/settings.conf", .{directory.sub_path});
    var pipes: paths.TestPipes = try .make(io, &.{file_path});
    var buffer: [max_file_size + 1]u8 = undefined;
    const values = read(io, file_path);
    const lines = readLines(io, file_path, &buffer);
    const loaded = load(io, file_path);
    const saved = save(io, file_path, &Values{ .volume = 20 });
    try pipes.expectNoWait();
    try std.testing.expectError(error.NotAFile, values);
    try std.testing.expectError(error.NotAFile, lines);
    try std.testing.expectEqual(Values{}, loaded);
    if (saved) |_| return error.TestUnexpectedResult else |_| {}
    try std.testing.expectEqual(.named_pipe, (try directory.dir.statFile(io, "settings.conf", .{})).kind);
}

test "long lines of other apps are read and kept, and hide no setting after them" {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var path_buffer: [256]u8 = undefined;
    const file_path = try std.fmt.bufPrint(&path_buffer, ".zig-cache/tmp/{s}/settings.conf", .{directory.sub_path});
    const long: [700]u8 = @splat('a');
    try directory.dir.writeFile(io, .{ .sub_path = "settings.conf", .data = "one " ++ long ++ "\ntwo " ++ long ++ "\nbrightness 40\n" });
    const values = load(io, file_path);
    try std.testing.expectEqual(40, values.brightness);
    for (0..2) |_| try save(io, file_path, &values);
    var buffer: [4096]u8 = undefined;
    const saved = try directory.dir.readFile(io, "settings.conf", &buffer);
    try std.testing.expect(std.mem.indexOf(u8, saved, "two " ++ long ++ "\n") != null);
    try std.testing.expectEqual(40, load(io, file_path).brightness);
}

test "a save that can't keep every line of other apps changes nothing" {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var path_buffer: [256]u8 = undefined;
    const file_path = try std.fmt.bufPrint(&path_buffer, ".zig-cache/tmp/{s}/settings.conf", .{directory.sub_path});
    var lines: [2 * max_file_size]u8 = undefined;
    var out: std.Io.Writer = .fixed(&lines);
    // More than 2,048 bytes, which was the limit once.
    for (0..100) |number| try out.print("demo-{d:0>3} the value of an app that is long\n", .{number});
    try directory.dir.writeFile(io, .{ .sub_path = "settings.conf", .data = out.buffered() });
    try save(io, file_path, &.{ .volume = 20 });
    var buffer: [2 * max_file_size]u8 = undefined;
    try std.testing.expect(std.mem.endsWith(u8, try directory.dir.readFile(io, "settings.conf", &buffer), out.buffered()));
    // One that only just fits has no room for the settings too, and one can be longer than any that is read.
    for ([_]usize{ max_file_size, max_file_size + 1, lines.len }) |size| {
        @memset(&lines, 'a');
        lines[size - 1] = '\n';
        try directory.dir.writeFile(io, .{ .sub_path = "settings.conf", .data = lines[0..size] });
        try std.testing.expectError(error.FileTooBig, save(io, file_path, &.{}));
        try std.testing.expectEqualStrings(lines[0..size], try directory.dir.readFile(io, "settings.conf", &buffer));
    }
    // What can't be read isn't replaced either. Windows has no such permission, and nothing stops root.
    if (@import("builtin").os.tag == .windows) return;
    try directory.dir.setFilePermissions(io, "settings.conf", .fromMode(0), .{});
    if (directory.dir.readFile(io, "settings.conf", &buffer)) |_| return else |_| {}
    try std.testing.expectError(error.AccessDenied, save(io, file_path, &.{}));
    try directory.dir.setFilePermissions(io, "settings.conf", .fromMode(0o600), .{});
    try std.testing.expectEqualStrings(&lines, try directory.dir.readFile(io, "settings.conf", &buffer));
}

// packaging/qubix cuts such a file too. Its test has the same samples.
test "of a file that is too long only whole lines count" {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var buffer: [1024]u8 = undefined;
    const length = try directory.dir.realPathFile(io, ".", &buffer);
    var path_buffer: [1100]u8 = undefined;
    const file_path = try std.fmt.bufPrint(&path_buffer, "{s}/settings.conf", .{buffer[0..length]});
    const start = "brightness 30\n#";
    for ([_]struct { []const u8, usize, u8 }{
        .{ "\nbrightness 100", max_file_size - 1, 100 },
        .{ "\nbrightness 100", max_file_size, 100 },
        .{ "\nbrightness 100", max_file_size + 1, 30 },
        .{ "\nbrightness 80", max_file_size + 1, 30 },
        .{ "\nbrightness 100\n", max_file_size + 1, 30 },
        .{ "\nbrightness 100\nv", max_file_size + 1, 100 },
        .{ "\rbrightness 100\rv", max_file_size + 1, 100 },
        .{ "\nbrightness 60\nbrightness 100", max_file_size + 9, 60 },
    }) |sample| {
        const end, const size, const brightness = sample;
        var text: [2 * max_file_size]u8 = @splat('x');
        @memcpy(text[0..start.len], start);
        @memcpy(text[size - end.len ..][0..end.len], end);
        try directory.dir.writeFile(io, .{ .sub_path = "settings.conf", .data = text[0..size] });
        errdefer std.debug.print("{d} {s}\n", .{ size, end });
        try std.testing.expectEqual(brightness, load(io, file_path).brightness);
    }
    // One long line has nothing that is whole.
    const line: [max_file_size + 1]u8 = @splat('x');
    try directory.dir.writeFile(io, .{ .sub_path = "settings.conf", .data = &line });
    try std.testing.expectEqual(Values{}, load(io, file_path));
}

test "a program saves what it changed, and takes over what others have changed since" {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var path_buffer: [256]u8 = undefined;
    const file_path = try std.fmt.bufPrint(&path_buffer, ".zig-cache/tmp/{s}/settings.conf", .{directory.sub_path});
    // A folder in its place, which can't be read, has never been the settings.
    try directory.dir.createDirPath(io, "settings.conf");
    if (read(io, file_path)) |_| return error.TestUnexpectedResult else |_| {}
    var kept: Values = .{};
    var values: Values = .{ .brightness = 60 };
    if (saveChanges(io, file_path, &kept, &values)) |_| return error.TestUnexpectedResult else |_| {}
    try std.testing.expect(kept.brightness == 70 and values.brightness == 60);
    try directory.dir.deleteDir(io, "settings.conf");
    // Now it can be read. Only the change goes into it.
    const text = "brightness 40\nvolume 20\ntheme orange\nbluetooth on\nstore-url http://example.org/index\n";
    try directory.dir.writeFile(io, .{ .sub_path = "settings.conf", .data = text });
    try saveChanges(io, file_path, &kept, &values);
    const wanted: Values = .{ .brightness = 60, .volume = 20, .theme = .orange, .bluetooth = true };
    try std.testing.expectEqual(wanted, values);
    try std.testing.expectEqual(wanted, kept);
    try std.testing.expectEqual(wanted, try read(io, file_path));
    var buffer: [1024]u8 = undefined;
    try std.testing.expect(std.mem.endsWith(u8, try directory.dir.readFile(io, "settings.conf", &buffer), "store-url http://example.org/index\n"));
    // A missing file is a new one.
    try directory.dir.deleteFile(io, "settings.conf");
    values.volume = 30;
    try saveChanges(io, file_path, &kept, &values);
    try std.testing.expectEqual(Values{ .volume = 30 }, try read(io, file_path));
}

test "saving keeps the lines of other apps" {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    try directory.dir.writeFile(io, .{ .sub_path = "settings.conf", .data = "theme orange\nstore-url http://example.org/index\n# a note\nspeech-model base\n" });
    var buffer: [1024]u8 = undefined;
    const length = try directory.dir.realPathFile(io, ".", &buffer);
    var path_buffer: [1100]u8 = undefined;
    const file_path = try std.fmt.bufPrint(&path_buffer, "{s}/settings.conf", .{buffer[0..length]});
    try save(io, file_path, &Values{ .volume = 20 });
    var text_buffer: [2048]u8 = undefined;
    const text = try directory.dir.readFile(io, "settings.conf", &text_buffer);
    try std.testing.expect(std.mem.indexOf(u8, text, "store-url http://example.org/index\n") != null);
    try std.testing.expect(std.mem.indexOf(u8, text, "speech-model base\n") != null);
    try std.testing.expect(std.mem.indexOf(u8, text, "theme orange") == null);
    try std.testing.expectEqual(20, load(io, file_path).volume);
}
