//! Saved readings: Enter writes one text file to ~/sub-ghz, named by its time in UTC, such as
//! reading-20261219-140730.txt. Lines are a word and its values:
//!
//!     # Qubix OS Sub-GHz listener reading
//!     kind burst                    levels, scope or burst
//!     time 2026-12-19T14:07:30Z     when it was taken, or when the burst started
//!     frequency 433.920 MHz         the selected channel
//!     trigger -75 dBm
//!
//! then for a burst: peak, duration and its pulses in microseconds, high first; for levels:
//! one line per channel with its level and peak, "-" where there was no sample; for the scope:
//! one line per second of the last 30, oldest first, with the strongest sample or "-".

const std = @import("std");
const bursts = @import("bursts.zig");

pub const folder_name = "sub-ghz";

pub const Time = struct {
    year: u16,
    month: u8,
    day: u8,
    hour: u8,
    minute: u8,
    second: u8,

    pub fn fromMs(ms: i64) Time {
        const seconds: u64 = @intCast(@max(@divFloor(ms, 1000), 0));
        const epoch: std.time.epoch.EpochSeconds = .{ .secs = seconds };
        const year_day = epoch.getEpochDay().calculateYearDay();
        const month_day = year_day.calculateMonthDay();
        const day_seconds = epoch.getDaySeconds();
        return .{
            .year = year_day.year,
            .month = month_day.month.numeric(),
            .day = @as(u8, month_day.day_index) + 1,
            .hour = day_seconds.getHoursIntoDay(),
            .minute = day_seconds.getMinutesIntoHour(),
            .second = day_seconds.getSecondsIntoMinute(),
        };
    }
};

fn writeTime(writer: *std.Io.Writer, ms: i64) !void {
    const time: Time = .fromMs(ms);
    try writer.print("time {d:0>4}-{d:0>2}-{d:0>2}T{d:0>2}:{d:0>2}:{d:0>2}Z\n", .{ time.year, time.month, time.day, time.hour, time.minute, time.second });
}

fn writeFrequency(writer: *std.Io.Writer, khz: u32) !void {
    try writer.print("frequency {d}.{d:0>3} MHz\n", .{ khz / 1000, khz % 1000 });
}

fn writeHeader(writer: *std.Io.Writer, kind: []const u8, ms: i64, khz: u32) !void {
    try writer.writeAll("# Qubix OS Sub-GHz listener reading\n");
    try writer.print("kind {s}\n", .{kind});
    try writeTime(writer, ms);
    try writeFrequency(writer, khz);
    try writer.print("trigger {d} dBm\n", .{bursts.trigger_dbm});
}

fn writeDbm(writer: *std.Io.Writer, dbm: ?i16) !void {
    if (dbm) |value| try writer.print(" {d}", .{value}) else try writer.writeAll(" -");
}

pub fn burst(writer: *std.Io.Writer, found: *const bursts.Burst) !void {
    try writeHeader(writer, "burst", found.start_ms, found.khz);
    try writer.print("peak {d} dBm\nduration {d} ms\n", .{ found.peak_dbm, found.duration_ms });
    if (found.pulses.count == 0) return;
    try writer.writeAll("pulses");
    for (found.pulses.slice()) |duration| try writer.print(" {d}", .{duration});
    try writer.writeAll("\n");
}

pub const ChannelLevel = struct { khz: u32, level: ?i16, peak: ?i16 };

pub fn levels(writer: *std.Io.Writer, now_ms: i64, selected_khz: u32, channels: []const ChannelLevel) !void {
    try writeHeader(writer, "levels", now_ms, selected_khz);
    for (channels) |channel| {
        try writer.print("channel {d}.{d:0>3}", .{ channel.khz / 1000, channel.khz % 1000 });
        try writeDbm(writer, channel.level);
        try writeDbm(writer, channel.peak);
        try writer.writeAll("\n");
    }
}

pub fn scope(writer: *std.Io.Writer, now_ms: i64, khz: u32, seconds: []const ?i16) !void {
    try writeHeader(writer, "scope", now_ms, khz);
    for (seconds, 0..) |value, index| {
        try writer.print("second -{d}", .{seconds.len - index});
        try writeDbm(writer, value);
        try writer.writeAll("\n");
    }
}

/// Writes a reading into ~/sub-ghz under a new name. Returns the name.
pub fn save(io: std.Io, home: []const u8, now_ms: i64, text: []const u8, name_buffer: *[40]u8) ![]const u8 {
    var home_folder = try std.Io.Dir.cwd().openDir(io, home, .{});
    defer home_folder.close(io);
    try home_folder.createDirPath(io, folder_name);
    var folder = try home_folder.openDir(io, folder_name, .{});
    defer folder.close(io);
    const time: Time = .fromMs(now_ms);
    // Two in the same second get a number.
    for (1..100) |number| {
        const name = if (number == 1)
            try std.fmt.bufPrint(name_buffer, "reading-{d:0>4}{d:0>2}{d:0>2}-{d:0>2}{d:0>2}{d:0>2}.txt", .{ time.year, time.month, time.day, time.hour, time.minute, time.second })
        else
            try std.fmt.bufPrint(name_buffer, "reading-{d:0>4}{d:0>2}{d:0>2}-{d:0>2}{d:0>2}{d:0>2}-{d}.txt", .{ time.year, time.month, time.day, time.hour, time.minute, time.second, number });
        const file = folder.createFile(io, name, .{ .exclusive = true }) catch |err| switch (err) {
            error.PathAlreadyExists => continue,
            else => return err,
        };
        defer file.close(io);
        var buffer: [1024]u8 = undefined;
        var writer = file.writer(io, &buffer);
        writer.interface.writeAll(text) catch return writer.err orelse error.WriteFailed;
        writer.interface.flush() catch return writer.err orelse error.WriteFailed;
        return name;
    }
    return error.PathAlreadyExists;
}

test "times are written in UTC" {
    const time: Time = .fromMs(1_797_689_250_000);
    try std.testing.expectEqual(Time{ .year = 2026, .month = 12, .day = 19, .hour = 14, .minute = 7, .second = 30 }, time);
}

test "a burst, levels and the scope are written as documented, and saved under new names" {
    var buffer: [1024]u8 = undefined;
    var writer: std.Io.Writer = .fixed(&buffer);
    var found: bursts.Burst = .{ .id = 1, .start_ms = 1_797_689_250_000, .khz = 433_920, .peak_dbm = -52, .duration_ms = 400 };
    found.pulses.durations[0] = 350;
    found.pulses.durations[1] = 1050;
    found.pulses.count = 2;
    try burst(&writer, &found);
    try std.testing.expectEqualStrings("# Qubix OS Sub-GHz listener reading\nkind burst\ntime 2026-12-19T14:07:30Z\n" ++
        "frequency 433.920 MHz\ntrigger -75 dBm\npeak -52 dBm\nduration 400 ms\npulses 350 1050\n", writer.buffered());

    writer = .fixed(&buffer);
    try levels(&writer, 0, 433_920, &.{ .{ .khz = 433_220, .level = -93, .peak = -88 }, .{ .khz = 433_920, .level = null, .peak = null } });
    try std.testing.expect(std.mem.endsWith(u8, writer.buffered(), "channel 433.220 -93 -88\nchannel 433.920 - -\n"));
    writer = .fixed(&buffer);
    try scope(&writer, 0, 433_920, &.{ -96, null, -52 });
    try std.testing.expect(std.mem.endsWith(u8, writer.buffered(), "second -3 -96\nsecond -2 -\nsecond -1 -52\n"));

    const io = std.testing.io;
    var home = std.testing.tmpDir(.{});
    defer home.cleanup();
    var path_buffer: [1024]u8 = undefined;
    const path = path_buffer[0..try home.dir.realPathFile(io, ".", &path_buffer)];
    var names: [2][40]u8 = undefined;
    const first = try save(io, path, found.start_ms, "one", &names[0]);
    const second = try save(io, path, found.start_ms, "two", &names[1]);
    try std.testing.expectEqualStrings("reading-20261219-140730.txt", first);
    try std.testing.expectEqualStrings("reading-20261219-140730-2.txt", second);
    var read_buffer: [16]u8 = undefined;
    try std.testing.expectEqualStrings("two", try home.dir.readFile(io, "sub-ghz/reading-20261219-140730-2.txt", &read_buffer));
    try std.testing.expectError(error.FileNotFound, save(io, "/no/such/home", 0, "x", &names[0]));
}
