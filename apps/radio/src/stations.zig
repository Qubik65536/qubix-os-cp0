//! Frequencies, steps, bands that are the same in many countries, and radio.conf: what the app was tuned
//! to last and the saved stations. The file is made for people to read and change:
//!
//!     tuned 98.500 fm
//!     step nfm 12.5
//!     squelch nfm 9
//!     correction 0
//!     station 145.500 nfm Calling channel

const std = @import("std");
const kit = @import("kit");
const Mode = @import("dsp.zig").Mode;

/// What the usual tuners receive. Many begin at 24 MHz and end at 1766.
pub const lowest_hz = 24_000_000;
pub const highest_hz = 1_766_000_000;
pub const max_stations = 64;
pub const max_name = 32;
/// The longest file: every station with its longest name and frequency, and the lines above them.
pub const max_file = max_stations * (max_name + 32) + 1024;

const modes = std.enums.values(Mode).len;

/// Steps in a third of a hertz, as the narrow channels of aircraft are 8.33 kHz apart, a third of 25.
pub const steps = [_]u32{ 1_000 * 3, 5_000 * 3, 6_250 * 3, 25_000, 10_000 * 3, 12_500 * 3, 25_000 * 3, 50_000 * 3, 100_000 * 3, 200_000 * 3, 1_000_000 * 3 };
const third_step = 25_000;

pub fn stepIndex(khz: f64) ?u8 {
    for (steps, 0..) |step, index| if (@abs(@as(f64, @floatFromInt(step)) / 3000 - khz) < 0.01) return @intCast(index);
    return null;
}

/// A step such as 12.5, in kHz.
pub fn writeStep(step: u32, buffer: []u8) []const u8 {
    const khz = @as(f64, @floatFromInt(step)) / 3000;
    if (step == third_step) return std.fmt.bufPrint(buffer, "{d:.2}", .{khz}) catch unreachable;
    return std.fmt.bufPrint(buffer, "{d}", .{khz}) catch unreachable;
}

pub fn clampHz(hz: i64) u32 {
    return @intCast(std.math.clamp(hz, lowest_hz, highest_hz));
}

/// The frequency a step further. The channels of 8.33 kHz are thirds of 25 kHz, so there it goes to the
/// next of them and no error adds up.
pub fn stepped(hz: u32, step: u32, up: bool) u32 {
    if (step != third_step) {
        const by: i64 = step / 3;
        return clampHz(@as(i64, hz) + if (up) by else -by);
    }
    // The frequency is rounded to a hertz, so it can be up to two thirds beside its channel.
    const thirds = @as(i64, hz) * 3;
    const next = if (up) @divFloor(thirds + 2, step) + 1 else -@divFloor(-(thirds - 2), step) - 1;
    return clampHz(@divFloor(next * step + 1, 3));
}

/// A frequency in MHz, with three places after the point and up to five when it needs them.
pub fn writeHz(hz: u32, buffer: []u8) []const u8 {
    const text = std.fmt.bufPrint(buffer, "{d}.{d:0>6}", .{ hz / 1_000_000, hz % 1_000_000 }) catch unreachable;
    var length = text.len - 1;
    while (length > text.len - 3 and text[length - 1] == '0') length -= 1;
    return text[0..length];
}

/// A typed frequency: 98.5 is in MHz, and a number over the highest one, such as 145500, in kHz.
pub const Typed = struct {
    is_khz: bool = false,
    /// Null when it isn't a number, or one that the receiver can't tune to.
    hz: ?u32 = null,
};

pub fn readTyped(text: []const u8) Typed {
    var buffer: [16]u8 = undefined;
    const trimmed = std.mem.trim(u8, text, " ");
    if (trimmed.len == 0 or trimmed.len > buffer.len) return .{};
    for (trimmed, buffer[0..trimmed.len]) |character, *kept| {
        if (!std.ascii.isDigit(character) and character != '.' and character != ',') return .{};
        kept.* = if (character == ',') '.' else character;
    }
    const value = std.fmt.parseFloat(f64, buffer[0..trimmed.len]) catch return .{};
    const is_khz = value * 1e6 > highest_hz;
    const hz = @round(value * @as(f64, if (is_khz) 1e3 else 1e6));
    return .{ .is_khz = is_khz, .hz = if (hz >= lowest_hz and hz <= highest_hz) @intFromFloat(hz) else null };
}

pub fn parseHz(text: []const u8) ?u32 {
    return readTyped(text).hz;
}

/// A band that is the same in many countries.
pub const Band = struct {
    name: []const u8,
    from: u32,
    to: u32,
    /// Where it opens.
    start: u32,
    mode: Mode,
    step_khz: f64,
};

/// The limits are the widest that a region has. Seek stays within them. The airband opens at its lower
/// end, as a choice in a list mustn't lead to the emergency channel.
pub const bands = [_]Band{
    .{ .name = "FM Broadcast", .from = 87_500_000, .to = 108_000_000, .start = 98_500_000, .mode = .fm, .step_khz = 100 },
    .{ .name = "Airband", .from = 118_000_000, .to = 137_000_000, .start = 118_000_000, .mode = .am, .step_khz = 25 },
    .{ .name = "2 m Amateur", .from = 144_000_000, .to = 148_000_000, .start = 145_500_000, .mode = .nfm, .step_khz = 12.5 },
    .{ .name = "433 MHz", .from = 433_050_000, .to = 434_790_000, .start = 433_920_000, .mode = .nfm, .step_khz = 25 },
};

pub fn bandOf(hz: u32) ?*const Band {
    for (&bands) |*band| if (hz >= band.from and hz <= band.to) return band;
    return null;
}

const emergency_hz = 121_500_000;
/// Voices are heard this far beside the middle of a channel.
const beside_hz = 5_000;

/// Whether this is the emergency channel of aircraft, which is the same everywhere.
pub fn isEmergency(hz: u32) bool {
    return hz > emergency_hz - beside_hz and hz < emergency_hz + beside_hz;
}

pub const Name = kit.Text(max_name);

pub const Station = struct {
    hz: u32,
    mode: Mode,
    name: Name,
};

pub const Settings = struct {
    hz: u32 = 98_500_000,
    mode: Mode = .fm,
    /// For each mode its step and its squelch.
    step: [modes]u8 = .{ 8, 5, 6 },
    squelch: [modes]u8 = .{ 0, 9, 9 },
    /// How far the receiver's crystal is off, in millionths.
    correction: i16 = 0,
    stations: [max_stations]Station = undefined,
    count: usize = 0,

    pub fn stepSize(self: *const Settings) u32 {
        return steps[self.step[@backingInt(self.mode)]];
    }

    pub fn saved(self: *const Settings) []const Station {
        return self.stations[0..self.count];
    }

    /// Takes the frequency, the mode, the steps and the squelches of others.
    pub fn takeDial(self: *Settings, other: *const Settings) void {
        self.hz = other.hz;
        self.mode = other.mode;
        self.step = other.step;
        self.squelch = other.squelch;
    }

    /// The saved station that it is tuned to.
    pub fn current(self: *const Settings) ?*const Station {
        for (self.saved()) |*station| if (station.hz == self.hz and station.mode == self.mode) return station;
        return null;
    }

    /// Adds a station in the order of the frequencies, and says where it is. One for the same frequency
    /// and mode gets the new name.
    pub fn add(self: *Settings, station: Station) error{Full}!usize {
        var at: usize = 0;
        while (at < self.count and self.stations[at].hz < station.hz) at += 1;
        for (self.saved(), 0..) |*other, index| if (other.hz == station.hz and other.mode == station.mode) {
            self.stations[index] = station;
            return index;
        };
        if (self.count == max_stations) return error.Full;
        std.mem.copyBackwards(Station, self.stations[at + 1 .. self.count + 1], self.stations[at..self.count]);
        self.stations[at] = station;
        self.count += 1;
        return at;
    }

    pub fn remove(self: *Settings, index: usize) void {
        std.mem.copyForwards(Station, self.stations[index .. self.count - 1], self.stations[index + 1 .. self.count]);
        self.count -= 1;
    }

    fn parseLine(self: *Settings, line: []const u8) !void {
        var words = std.mem.tokenizeScalar(u8, line, ' ');
        const Kind = enum { tuned, step, squelch, correction, station };
        const kind = std.meta.stringToEnum(Kind, words.next().?) orelse return error.UnknownLine;
        const first = words.next() orelse return error.TooShort;
        switch (kind) {
            .tuned => {
                self.hz = parseHz(first) orelse return error.NoFrequency;
                self.mode = std.meta.stringToEnum(Mode, words.next() orelse return error.TooShort) orelse return error.UnknownMode;
            },
            .step, .squelch => {
                const mode = @backingInt(std.meta.stringToEnum(Mode, first) orelse return error.UnknownMode);
                const value = words.next() orelse return error.TooShort;
                if (kind == .step) {
                    self.step[mode] = stepIndex(try std.fmt.parseFloat(f64, value)) orelse return error.UnknownStep;
                } else self.squelch[mode] = @min(try std.fmt.parseInt(u8, value, 10), max_squelch);
            },
            .correction => self.correction = std.math.clamp(try std.fmt.parseInt(i16, first, 10), -500, 500),
            .station => {
                const hz = parseHz(first) orelse return error.NoFrequency;
                const mode = std.meta.stringToEnum(Mode, words.next() orelse return error.TooShort) orelse return error.UnknownMode;
                const name = std.mem.trim(u8, words.rest(), " ");
                if (name.len == 0) return error.TooShort;
                var station: Station = .{ .hz = hz, .mode = mode, .name = .{} };
                station.name.setForeign(name);
                _ = try self.add(station);
            },
        }
    }

    /// Reads a file. An error names its line in `mistake`.
    pub fn parse(self: *Settings, text: []const u8, mistake: *usize) !void {
        var lines = std.mem.splitScalar(u8, text, '\n');
        mistake.* = 0;
        while (lines.next()) |raw| {
            mistake.* += 1;
            const line = std.mem.trim(u8, raw, " \t\r");
            if (line.len > 0 and line[0] != '#') try self.parseLine(line);
        }
    }

    pub fn write(self: *const Settings, writer: *std.Io.Writer) !void {
        var buffer: [16]u8 = undefined;
        try writer.writeAll("# Radio: what it was tuned to last, and the saved stations. Frequencies are in MHz, steps in\n" ++
            "# kHz and squelches in decibels above the noise. fm is broadcast, nfm narrow FM. The correction\n" ++
            "# is how far the receiver is off, in parts per million.\n");
        try writer.print("tuned {s} {t}\n", .{ writeHz(self.hz, &buffer), self.mode });
        for (std.enums.values(Mode), self.step, self.squelch) |mode, step, squelch| {
            try writer.print("step {t} {s}\n", .{ mode, writeStep(steps[step], &buffer) });
            try writer.print("squelch {t} {d}\n", .{ mode, squelch });
        }
        try writer.print("correction {d}\n", .{self.correction});
        for (self.saved()) |*station| try writer.print("station {s} {t} {s}\n", .{ writeHz(station.hz, &buffer), station.mode, station.name.get() });
    }
};

pub const max_squelch = 45;

test "steps go up and down again, and those of 8.33 kHz never drift" {
    try std.testing.expectEqual(98_600_000, stepped(98_500_000, 300_000, true));
    try std.testing.expectEqual(98_400_000, stepped(98_500_000, 300_000, false));
    var hz: u32 = 118_000_000;
    for (0..3000) |_| hz = stepped(hz, third_step, true);
    try std.testing.expectEqual(143_000_000, hz);
    for (0..3000) |_| hz = stepped(hz, third_step, false);
    try std.testing.expectEqual(118_000_000, hz);
    try std.testing.expectEqual(118_008_333, stepped(118_000_000, third_step, true));
    try std.testing.expectEqual(118_008_333, stepped(118_005_000, third_step, true));
    try std.testing.expectEqual(lowest_hz, stepped(lowest_hz, 3_000_000, false));
    try std.testing.expectEqual(highest_hz, stepped(highest_hz, 3_000_000, true));
}

test "frequencies are written and read" {
    var buffer: [16]u8 = undefined;
    for ([_]struct { u32, []const u8 }{ .{ 98_500_000, "98.500" }, .{ 145_012_500, "145.0125" }, .{ 446_006_250, "446.00625" }, .{ 1_090_000_000, "1090.000" }, .{ 118_008_333, "118.00833" } }) |case| {
        try std.testing.expectEqualStrings(case[1], writeHz(case[0], &buffer));
    }
    for ([_]struct { []const u8, ?u32 }{ .{ "98.5", 98_500_000 }, .{ "98,5", 98_500_000 }, .{ "145500", 145_500_000 }, .{ "433.92", 433_920_000 }, .{ "1090", 1_090_000_000 }, .{ "10", null }, .{ "", null }, .{ "9.8.5", null }, .{ "1e8", null }, .{ "98 5", null }, .{ "12345678901234567", null } }) |case| {
        try std.testing.expectEqual(case[1], parseHz(case[0]));
    }
}

test "a typed number says its unit, and the emergency channel is known" {
    try std.testing.expectEqual(Typed{ .is_khz = false, .hz = 145_500_000 }, readTyped("145.5"));
    try std.testing.expectEqual(Typed{ .is_khz = true, .hz = 145_500_000 }, readTyped("145500"));
    // On the way to 145500 the number is in kHz already, but too low.
    try std.testing.expectEqual(Typed{ .is_khz = true, .hz = null }, readTyped("14550"));
    try std.testing.expectEqual(Typed{}, readTyped("14.5.5"));
    for ([_]u32{ 121_500_000, 121_498_000, 121_504_999 }) |hz| try std.testing.expect(isEmergency(hz));
    for ([_]u32{ 121_491_667, 121_508_333, 121_525_000, 118_000_000 }) |hz| try std.testing.expect(!isEmergency(hz));
}

test "the file brings everything back, and names the line of a mistake" {
    var settings: Settings = .{ .hz = 145_012_500, .mode = .nfm, .correction = -23 };
    settings.step[2] = stepIndex(8.33).?;
    settings.squelch[1] = 15;
    _ = try settings.add(.{ .hz = 145_800_000, .mode = .nfm, .name = .init("Space station") });
    try std.testing.expectEqual(0, try settings.add(.{ .hz = 100_000_000, .mode = .fm, .name = .init("Example") }));
    // The same station once more only changes its name.
    try std.testing.expectEqual(1, try settings.add(.{ .hz = 145_800_000, .mode = .nfm, .name = .init("ISS") }));
    var buffer: [max_file]u8 = undefined;
    var writer: std.Io.Writer = .fixed(&buffer);
    try settings.write(&writer);
    var again: Settings = .{};
    var mistake: usize = 0;
    try again.parse(writer.buffered(), &mistake);
    try std.testing.expectEqual(settings.hz, again.hz);
    try std.testing.expectEqual(settings.mode, again.mode);
    try std.testing.expectEqual(settings.step, again.step);
    try std.testing.expectEqual(settings.squelch, again.squelch);
    try std.testing.expectEqual(settings.correction, again.correction);
    try std.testing.expectEqual(2, again.count);
    try std.testing.expectEqualStrings("ISS", again.stations[1].name.get());
    again.remove(0);
    try std.testing.expectEqualStrings("ISS", again.saved()[0].name.get());
    for ([_][]const u8{ "tuned 98.5 fm\nstation 1 fm x", "# a\nstation 98.5 ssb x", "\nsquelch fm loud", "\nvolume 3", "\nstation 98.5 fm" }) |text| {
        again = .{};
        try std.testing.expect(std.meta.isError(again.parse(text, &mistake)));
        try std.testing.expectEqual(2, mistake);
    }
}

test "the longest file fits" {
    var settings: Settings = .{};
    for (0..max_stations) |index| _ = try settings.add(.{ .hz = @intCast(1_700_000_001 + index), .mode = .nfm, .name = .init(&(@as([max_name]u8, @splat('w')))) });
    try std.testing.expectError(error.Full, settings.add(.{ .hz = 98_500_000, .mode = .fm, .name = .init("x") }));
    var buffer: [max_file]u8 = undefined;
    var writer: std.Io.Writer = .fixed(&buffer);
    try settings.write(&writer);
}

test "every band opens inside its limits, with a step that exists, and not on the emergency channel" {
    for (&bands) |*band| {
        try std.testing.expect(@abs(@as(i64, band.start) - 121_500_000) > 25_000);
        try std.testing.expectEqual(band, bandOf(band.start).?);
        try std.testing.expect(stepIndex(band.step_khz) != null);
    }
    try std.testing.expectEqual(null, bandOf(110_000_000));
}
