//! Nearby Wi-Fi networks from "iw dev wlan0 scan" or "nmcli device wifi list": each network's
//! frequency, channel and signal, and per channel of a band the number of networks and the
//! strongest signal.

const std = @import("std");

pub const max_networks = 256;

pub const Band = enum {
    ghz_2_4,
    ghz_5,

    pub fn label(self: Band) []const u8 {
        return switch (self) {
            .ghz_2_4 => "2.4 GHz",
            .ghz_5 => "5 GHz",
        };
    }

    /// The 20 MHz channels a network can use, as most countries allow them.
    pub fn channels(self: Band) []const u8 {
        return switch (self) {
            .ghz_2_4 => &.{ 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13 },
            .ghz_5 => &.{ 36, 40, 44, 48, 52, 56, 60, 64, 100, 104, 108, 112, 116, 120, 124, 128, 132, 136, 140, 144, 149, 153, 157, 161, 165 },
        };
    }

    pub fn other(self: Band) Band {
        return if (self == .ghz_2_4) .ghz_5 else .ghz_2_4;
    }
};

pub const Bands = std.EnumSet(Band);

pub const Place = struct { band: Band, channel: u8 };

/// The band and channel of a centre frequency in MHz.
pub fn placeOf(mhz: u32) ?Place {
    if (mhz == 2484) return .{ .band = .ghz_2_4, .channel = 14 };
    if (mhz >= 2412 and mhz <= 2472 and (mhz - 2407) % 5 == 0) return .{ .band = .ghz_2_4, .channel = @intCast((mhz - 2407) / 5) };
    if (mhz >= 5160 and mhz <= 5885 and mhz % 5 == 0) return .{ .band = .ghz_5, .channel = @intCast((mhz - 5000) / 5) };
    return null;
}

/// What the signals of a scan are measured in. nmcli only gives a percentage of its own making,
/// which can't be turned back into dBm.
pub const Unit = enum { dbm, percent };

pub const Network = struct {
    /// The centre frequency in MHz.
    frequency: u32 = 0,
    /// In the unit of the scan.
    signal: ?i32 = null,
    /// From the beacon, for when the frequency is missing.
    channel: ?u8 = null,
    /// The network this device is connected to.
    associated: bool = false,
    ssid_buffer: [32]u8 = undefined,
    ssid_len: usize = 0,

    pub fn ssid(self: *const Network) []const u8 {
        return self.ssid_buffer[0..self.ssid_len];
    }

    pub fn place(self: *const Network) ?Place {
        // A known frequency outside both bands, as in 6 GHz, isn't on the chart.
        if (self.frequency != 0) return placeOf(self.frequency);
        const channel = self.channel orelse return null;
        return .{ .band = if (channel <= 14) .ghz_2_4 else .ghz_5, .channel = channel };
    }
};

pub const Scan = struct {
    networks: [max_networks]Network = undefined,
    count: usize = 0,
    unit: Unit = .dbm,

    pub fn all(self: *const Scan) []const Network {
        return self.networks[0..self.count];
    }

    /// The network this device is connected to, if the scan saw it.
    pub fn associated(self: *const Scan) ?*const Network {
        for (self.all()) |*network| if (network.associated) return network;
        return null;
    }
};

/// What the readings below the chart show for one channel.
pub const Reading = struct {
    count: usize = 0,
    /// In the unit of the scan; none when the channel is empty.
    strongest: ?i32 = null,
};

pub fn readingAt(scan: *const Scan, band: Band, channel: u8) Reading {
    var reading: Reading = .{};
    for (scan.all()) |*network| {
        const found = network.place() orelse continue;
        if (found.band != band or found.channel != channel) continue;
        reading.count += 1;
        if (network.signal) |signal| reading.strongest = @max(reading.strongest orelse signal, signal);
    }
    return reading;
}

/// The most networks on one channel of the band.
pub fn busiest(scan: *const Scan, band: Band) usize {
    var most: usize = 0;
    for (band.channels()) |channel| most = @max(most, readingAt(scan, band, channel).count);
    return most;
}

/// The height of a channel's bar in a chart "full" pixels high. An empty channel keeps a thin
/// line, and the chart's scale never drops below four networks, so one network isn't a full bar.
pub fn barHeight(count: usize, most: usize, full: i32) i32 {
    if (count == 0) return 1;
    const scale: i32 = @intCast(@max(most, 4));
    return @max(3, @divTrunc(@as(i32, @intCast(count)) * full, scale));
}

fn parseLeadingInt(text: []const u8) ?i64 {
    var end: usize = 0;
    if (end < text.len and text[end] == '-') end += 1;
    while (end < text.len and std.ascii.isDigit(text[end])) end += 1;
    return std.fmt.parseInt(i64, text[0..end], 10) catch null;
}

/// Reads what iw prints. Each network starts at a line "BSS <address>(on wlan0)", with "-- associated"
/// for the one this device is connected to; its fields follow, indented.
pub fn parse(text: []const u8, scan: *Scan) void {
    scan.* = .{};
    var current: ?*Network = null;
    var lines = std.mem.tokenizeAny(u8, text, "\r\n");
    while (lines.next()) |line| {
        if (std.mem.startsWith(u8, line, "BSS ")) {
            current = null;
            if (scan.count == max_networks) continue;
            scan.networks[scan.count] = .{ .associated = std.mem.indexOf(u8, line, "associated") != null };
            current = &scan.networks[scan.count];
            scan.count += 1;
            continue;
        }
        const network = current orelse continue;
        const field = std.mem.trim(u8, line, " \t*");
        if (std.mem.startsWith(u8, field, "freq: ")) {
            network.frequency = std.math.cast(u32, parseLeadingInt(field[6..]) orelse 0) orelse 0;
        } else if (std.mem.startsWith(u8, field, "signal: ")) {
            const value = field[8..];
            const dbm = std.fmt.parseFloat(f64, value[0 .. std.mem.indexOfScalar(u8, value, ' ') orelse value.len]) catch continue;
            // A damaged file can also say inf or nan, which is no signal.
            if (@abs(dbm) <= std.math.maxInt(i32)) network.signal = @intFromFloat(@round(dbm));
        } else if (std.mem.startsWith(u8, field, "SSID: ") and network.ssid_len == 0) {
            const name = field[6..];
            network.ssid_len = @min(name.len, network.ssid_buffer.len);
            @memcpy(network.ssid_buffer[0..network.ssid_len], name[0..network.ssid_len]);
        } else if (std.mem.startsWith(u8, field, "DS Parameter set: channel ")) {
            network.channel = std.math.cast(u8, parseLeadingInt(field[26..]) orelse 0);
        } else if (std.mem.startsWith(u8, field, "primary channel: ") and network.channel == null) {
            network.channel = std.math.cast(u8, parseLeadingInt(field[17..]) orelse 0);
        }
    }
}

/// The bands that a radio of this device can use, from what "iw phy" prints: a line for each
/// frequency, such as "* 5180.0 MHz [36] (23.0 dBm)" or "* 5180 MHz [36] (disabled)". Null when there
/// is none, as from another version of iw.
pub fn parseBands(text: []const u8) ?Bands {
    var bands: Bands = .empty;
    var has_any = false;
    var lines = std.mem.tokenizeAny(u8, text, "\r\n");
    while (lines.next()) |line| {
        const field = std.mem.cutPrefix(u8, std.mem.trim(u8, line, " \t"), "* ") orelse continue;
        if (std.mem.indexOf(u8, field, " MHz [") == null) continue;
        const place = placeOf(std.math.cast(u32, parseLeadingInt(field) orelse continue) orelse continue) orelse continue;
        has_any = true;
        if (std.mem.indexOf(u8, field, "(disabled)") == null) bands.insert(place.band);
    }
    return if (has_any) bands else null;
}

/// What nmcli is asked for, in the order that parseNmcli reads. The chart doesn't show names, and
/// none of these can hold the colon that separates them, so nothing needs its escapes.
pub const nmcli_fields = "IN-USE,CHAN,FREQ,SIGNAL";

/// Reads what "nmcli -t -f <nmcli_fields> device wifi list" prints: a line for each access point,
/// such as "*:6:2437 MHz:87", with a star for the one this device is connected to.
pub fn parseNmcli(text: []const u8, scan: *Scan) void {
    scan.* = .{ .unit = .percent };
    var lines = std.mem.tokenizeAny(u8, text, "\r\n");
    while (lines.next()) |line| {
        if (scan.count == max_networks) return;
        var fields = std.mem.splitScalar(u8, line, ':');
        const in_use = fields.first();
        const channel = std.fmt.parseInt(u8, fields.next() orelse continue, 10) catch continue;
        const frequency = parseLeadingInt(fields.next() orelse continue) orelse 0;
        scan.networks[scan.count] = .{
            .frequency = std.math.cast(u32, frequency) orelse 0,
            .signal = std.fmt.parseInt(u7, fields.next() orelse continue, 10) catch null,
            .channel = channel,
            .associated = std.mem.eql(u8, in_use, "*"),
        };
        scan.count += 1;
    }
}

const sample_scan =
    \\BSS 02:00:00:00:00:01(on wlan0) -- associated
    \\    last seen: 1031.452s [boottime]
    \\    TSF: 0 usec (0d, 00:00:00)
    \\    freq: 2437
    \\    beacon interval: 100 TUs
    \\    signal: -58.00 dBm
    \\    SSID: home
    \\    DS Parameter set: channel 6
    \\BSS 02:00:00:00:00:02(on wlan0)
    \\    freq: 2437.0
    \\    signal: -52.00 dBm
    \\    SSID: cafe
    \\BSS 02:00:00:00:00:03(on wlan0)
    \\    freq: 5180
    \\    signal: -71.00 dBm
    \\    SSID:
    \\    HT operation:
    \\         * primary channel: 36
    \\BSS 02:00:00:00:00:04(on wlan0)
    \\    signal: -80.00 dBm
    \\    SSID: old-router
    \\    DS Parameter set: channel 11
;

test "networks with their frequency, channel, signal and name" {
    var scan: Scan = .{};
    parse(sample_scan, &scan);
    try std.testing.expectEqual(4, scan.count);
    const home = scan.associated().?;
    try std.testing.expectEqualStrings("home", home.ssid());
    try std.testing.expectEqual(2437, home.frequency);
    try std.testing.expectEqual(-58, home.signal.?);
    try std.testing.expectEqual(Place{ .band = .ghz_2_4, .channel = 6 }, home.place().?);
    try std.testing.expectEqual(2437, scan.networks[1].frequency);
    // A hidden network has no name and still counts.
    try std.testing.expectEqualStrings("", scan.networks[2].ssid());
    try std.testing.expectEqual(Place{ .band = .ghz_5, .channel = 36 }, scan.networks[2].place().?);
    // Without a frequency the beacon's channel places it.
    try std.testing.expectEqual(Place{ .band = .ghz_2_4, .channel = 11 }, scan.networks[3].place().?);
}

test "nmcli's networks have a percentage, and the connected one a star" {
    var scan: Scan = .{};
    parseNmcli(" :1:2412 MHz:72\n*:6:2437 MHz:58\n :6:2437 MHz:100\n :36:5180 MHz:40\n :37:6135 MHz:30\n", &scan);
    try std.testing.expectEqual(5, scan.count);
    try std.testing.expectEqual(Unit.percent, scan.unit);
    try std.testing.expectEqual(Place{ .band = .ghz_2_4, .channel = 6 }, scan.associated().?.place().?);
    try std.testing.expectEqual(Reading{ .count = 2, .strongest = 100 }, readingAt(&scan, .ghz_2_4, 6));
    try std.testing.expectEqual(Reading{ .count = 1, .strongest = 72 }, readingAt(&scan, .ghz_2_4, 1));
    try std.testing.expectEqual(Reading{ .count = 1, .strongest = 40 }, readingAt(&scan, .ghz_5, 36));
    // 6 GHz has channels with the same numbers, and isn't on the chart.
    try std.testing.expectEqual(null, scan.networks[4].place());
    // Lines that aren't networks are left out.
    parseNmcli("Error: NetworkManager is not running.\n\n*:\n :6\n :x:2437 MHz:50\n", &scan);
    try std.testing.expectEqual(0, scan.count);
}

test "iw tells which bands the radios have" {
    const both = parseBands("Wiphy phy0\n\tBand 1:\n\t\tFrequencies:\n\t\t\t* 2412.0 MHz [1] (20.0 dBm)\n\tBand 2:\n\t\t\t* 5180 MHz [36] (23.0 dBm) (no IR)\n").?;
    try std.testing.expect(both.contains(.ghz_2_4) and both.contains(.ghz_5));
    const one = parseBands("\t\t\t* 2412 MHz [1] (20.0 dBm)\n\t\t\t* 5180 MHz [36] (disabled)\n").?;
    try std.testing.expect(one.contains(.ghz_2_4) and !one.contains(.ghz_5));
    try std.testing.expectEqual(null, parseBands("command not understood"));
}

test "frequencies map to channels" {
    try std.testing.expectEqual(Place{ .band = .ghz_2_4, .channel = 1 }, placeOf(2412).?);
    try std.testing.expectEqual(Place{ .band = .ghz_2_4, .channel = 13 }, placeOf(2472).?);
    try std.testing.expectEqual(Place{ .band = .ghz_2_4, .channel = 14 }, placeOf(2484).?);
    try std.testing.expectEqual(Place{ .band = .ghz_5, .channel = 165 }, placeOf(5825).?);
    try std.testing.expectEqual(null, placeOf(2400));
    try std.testing.expectEqual(null, placeOf(5955)); // 6 GHz
}

test "a channel's reading counts its networks and keeps the strongest signal" {
    var scan: Scan = .{};
    parse(sample_scan, &scan);
    try std.testing.expectEqual(Reading{ .count = 2, .strongest = -52 }, readingAt(&scan, .ghz_2_4, 6));
    try std.testing.expectEqual(Reading{ .count = 1, .strongest = -80 }, readingAt(&scan, .ghz_2_4, 11));
    try std.testing.expectEqual(Reading{}, readingAt(&scan, .ghz_2_4, 1));
    try std.testing.expectEqual(2, busiest(&scan, .ghz_2_4));
    try std.testing.expectEqual(1, busiest(&scan, .ghz_5));
}

test "bars grow with the count, against at least four networks" {
    try std.testing.expectEqual(1, barHeight(0, 5, 40));
    try std.testing.expectEqual(40, barHeight(5, 5, 40));
    try std.testing.expectEqual(10, barHeight(1, 1, 40));
    try std.testing.expect(barHeight(2, 5, 40) < barHeight(3, 5, 40));
    try std.testing.expectEqual(3, barHeight(1, 40, 40));
}

test "a signal that is no number of dBm stays unknown" {
    var scan: Scan = .{};
    for ([_][]const u8{ "-inf", "inf", "nan", "-1e300", "" }) |signal| {
        var text: [128]u8 = undefined;
        parse(try std.fmt.bufPrint(&text, "BSS 02:00:00:00:00:01(on wlan0)\n\tfreq: 2437\n\tsignal: {s} dBm\n", .{signal}), &scan);
        try std.testing.expectEqual(1, scan.count);
        try std.testing.expectEqual(null, scan.networks[0].signal);
        try std.testing.expectEqual(6, scan.networks[0].place().?.channel);
    }
}

test "an empty or broken scan has no networks" {
    var scan: Scan = .{};
    parse("", &scan);
    try std.testing.expectEqual(0, scan.count);
    parse("command failed: Operation not permitted (-1)\n\tfreq: 2412\n", &scan);
    try std.testing.expectEqual(0, scan.count);
}
