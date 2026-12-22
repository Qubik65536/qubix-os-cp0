//! LoRa time on air, and the airtime budget that a region's duty cycle allows in an hour.
//!
//! It also has the regions, with the frequency and the settings that each allows.
//!
//! The formula is the one in the SX1261/2 datasheet (section 6.1.4, LoRa time-on-air).

const std = @import("std");

/// The LoRa modem settings that decide how long a packet takes.
pub const Settings = struct {
    /// 5 to 12. Each step up doubles the time of a symbol.
    spreading_factor: u4 = 7,
    bandwidth_hz: u32 = 250_000,
    /// 1 to 4, for coding rates 4/5 to 4/8.
    coding_rate: u3 = 1,
    /// Preamble length in symbols.
    preamble: u16 = 8,
    explicit_header: bool = true,
    crc: bool = true,

    /// In nanoseconds, so that the odd bandwidths such as 7.8 kHz lose almost nothing.
    fn symbolNs(self: Settings) u64 {
        return (@as(u64, 1) << self.spreading_factor) * 1_000_000_000 / self.bandwidth_hz;
    }

    /// The datasheet asks for low data rate optimisation when a symbol lasts 16.38 ms or more:
    /// SF11 and SF12 at 125 kHz, SF12 at 250 kHz.
    pub fn lowDataRateOptimisation(self: Settings) bool {
        return self.symbolNs() >= 16_380_000;
    }

    /// Time on air of a packet with `payload` bytes, in microseconds.
    pub fn timeOnAirUs(self: Settings, payload: usize) u64 {
        const sf: i64 = self.spreading_factor;
        // Quarter symbols, since the fixed part ends in .25.
        const fixed_quarters: i64 = if (sf < 7) 4 * 6 + 1 else 4 * 4 + 1;
        var bits: i64 = 8 * @as(i64, @intCast(payload)) - 4 * sf + (if (sf >= 7) @as(i64, 8) else 0);
        if (self.crc) bits += 16;
        if (self.explicit_header) bits += 20;
        const per_block: i64 = 4 * (if (self.lowDataRateOptimisation()) sf - 2 else sf);
        const blocks = std.math.divCeil(i64, @max(bits, 0), per_block) catch unreachable;
        const quarters = 4 * @as(i64, self.preamble) + fixed_quarters + 4 * 8 + 4 * blocks * (@as(i64, self.coding_rate) + 4);
        const nanoseconds = @as(u64, @intCast(quarters)) * self.symbolNs() / 4;
        return (nanoseconds + 500) / 1000;
    }

    /// Settings from text such as "sf9-125": the spreading factor, 5 to 12, and the bandwidth
    /// in kHz, 125, 250 or 500. The rest stays as the default.
    pub fn parse(text: []const u8) error{InvalidSettings}!Settings {
        if (!std.ascii.startsWithIgnoreCase(text, "sf")) return error.InvalidSettings;
        const dash = std.mem.indexOfScalar(u8, text, '-') orelse return error.InvalidSettings;
        const factor = std.fmt.parseInt(u4, text[2..dash], 10) catch return error.InvalidSettings;
        const khz = std.fmt.parseInt(u32, text[dash + 1 ..], 10) catch return error.InvalidSettings;
        if (factor < 5 or factor > 12) return error.InvalidSettings;
        if (khz != 125 and khz != 250 and khz != 500) return error.InvalidSettings;
        return .{ .spreading_factor = factor, .bandwidth_hz = khz * 1000 };
    }

    /// For the Radio screen, such as "SF7 250 kHz".
    pub fn describe(self: Settings, buffer: []u8) []const u8 {
        return std.fmt.bufPrint(buffer, "SF{d} {d} kHz", .{ self.spreading_factor, self.bandwidth_hz / 1000 }) catch "";
    }
};

/// Where the device is, which decides the channel, how the radio sends, and how long. The rules
/// were read in the official texts on Dec 22, 2026. The README of Messages names the paragraphs.
/// A country whose text couldn't be read isn't here.
pub const Region = enum {
    /// USA and Canada, 902 to 928 MHz. A channel at least 500 kHz wide has no limit on time.
    north_america,
    /// 869.40 to 869.65 MHz: 10 % of each hour, which is 360 s.
    europe,
    /// 915 to 928 MHz, without a limit on time.
    australia,

    pub const default: Region = .north_america;

    /// The share of an hour that the radio may send, in percent.
    pub fn dutyPercent(self: Region) u32 {
        return switch (self) {
            .europe => 10,
            .north_america, .australia => 100,
        };
    }

    pub fn hasLimit(self: Region) bool {
        return self.dutyPercent() < 100;
    }

    pub fn frequencyHz(self: Region) u32 {
        return switch (self) {
            .north_america => 915_000_000,
            .europe => 869_525_000,
            .australia => 921_500_000,
        };
    }

    /// How the radio sends there. All of them leave room for live speech in a private channel.
    pub fn settings(self: Region) Settings {
        return switch (self) {
            .north_america, .australia => .{ .spreading_factor = 8, .bandwidth_hz = 500_000 },
            // A quarter of a megahertz has to hold all of the signal, so 250 kHz would be too
            // much. The maker of the radio advises a longer preamble below SF7.
            .europe => .{ .spreading_factor = 6, .bandwidth_hz = 125_000, .preamble = 12 },
        };
    }

    pub fn label(self: Region) []const u8 {
        return switch (self) {
            .north_america => "North America",
            .europe => "Europe",
            .australia => "Australia",
        };
    }

    /// From the settings file or the environment, such as "north-america".
    pub fn parse(text: []const u8) ?Region {
        for (std.enums.values(Region)) |region| if (std.mem.eql(u8, text, region.key())) return region;
        return null;
    }

    pub fn key(self: Region) []const u8 {
        return switch (self) {
            .north_america => "north-america",
            .europe => "europe",
            .australia => "australia",
        };
    }
};

pub const hour_ms: u64 = 60 * 60 * 1000;
const minute_ms: u64 = 60 * 1000;

/// The airtime used in the last hour, kept per minute. A transmission counts until its whole
/// minute is an hour old, so the budget errs on the safe side, by less than a minute.
pub const Budget = struct {
    /// Microseconds the radio may send in any hour.
    limit_us: u64,
    used_us: [slots]u64 = @splat(0),
    /// The minute since the start that each slot holds.
    minute: [slots]u64 = @splat(0),

    /// The minute that is under way and the 60 before it: the first of those may have ended
    /// less than an hour ago.
    const slots = 61;

    pub fn init(region: Region) Budget {
        return .{ .limit_us = hour_ms * 1000 * region.dutyPercent() / 100 };
    }

    /// The user has chosen another region. What was sent in the last hour still counts.
    pub fn change(self: *Budget, region: Region) void {
        self.limit_us = init(region).limit_us;
    }

    fn isCurrent(self: *const Budget, slot: usize, now_minute: u64) bool {
        return self.used_us[slot] > 0 and self.minute[slot] + slots > now_minute;
    }

    pub fn used(self: *const Budget, now_ms: u64) u64 {
        const now_minute = now_ms / minute_ms;
        var sum: u64 = 0;
        for (0..slots) |slot| if (self.isCurrent(slot, now_minute)) {
            sum += self.used_us[slot];
        };
        return sum;
    }

    /// Never below zero, even when a region's limit changes.
    pub fn remaining(self: *const Budget, now_ms: u64) u64 {
        return self.limit_us -| self.used(now_ms);
    }

    pub fn allows(self: *const Budget, now_ms: u64, airtime_us: u64) bool {
        return airtime_us <= self.remaining(now_ms);
    }

    pub fn spend(self: *Budget, now_ms: u64, airtime_us: u64) void {
        const now_minute = now_ms / minute_ms;
        const slot: usize = @intCast(now_minute % slots);
        if (self.minute[slot] != now_minute) {
            self.minute[slot] = now_minute;
            self.used_us[slot] = 0;
        }
        self.used_us[slot] += airtime_us;
    }

    /// How long until `airtime_us` fits again, in milliseconds.
    pub fn waitMs(self: *const Budget, now_ms: u64, airtime_us: u64) u64 {
        if (self.allows(now_ms, airtime_us)) return 0;
        if (airtime_us > self.limit_us) return slots * minute_ms;
        const now_minute = now_ms / minute_ms;
        // The oldest minutes free their airtime first.
        var freed: u64 = 0;
        var minute = now_minute -| (slots - 1);
        while (minute <= now_minute) : (minute += 1) {
            const slot: usize = @intCast(minute % slots);
            if (self.minute[slot] == minute and self.isCurrent(slot, now_minute)) freed += self.used_us[slot];
            if (self.remaining(now_ms) + freed >= airtime_us) return (minute + slots) * minute_ms - now_ms;
        }
        return slots * minute_ms;
    }
};

test "settings are read from text such as sf9-125" {
    const slow = try Settings.parse("sf9-125");
    try std.testing.expectEqual(9, slow.spreading_factor);
    try std.testing.expectEqual(125_000, slow.bandwidth_hz);
    try std.testing.expectEqual(1, slow.coding_rate);
    try std.testing.expectEqual(500_000, (try Settings.parse("SF12-500")).bandwidth_hz);
    for ([_][]const u8{ "", "sf9", "sf4-125", "sf13-125", "sf9-100", "sf-125", "9-125", "sf9-125x" }) |bad| {
        try std.testing.expectError(error.InvalidSettings, Settings.parse(bad));
    }
}

test "time on air matches the worked examples" {
    // The voice examples in the design: 34 bytes, preamble 8, explicit header, CRC, 4/5.
    try std.testing.expectEqual(38_528, (Settings{ .spreading_factor = 7, .bandwidth_hz = 250_000 }).timeOnAirUs(34));
    try std.testing.expectEqual(77_056, (Settings{ .spreading_factor = 7, .bandwidth_hz = 125_000 }).timeOnAirUs(34));
    try std.testing.expectEqual(246_784, (Settings{ .spreading_factor = 9, .bandwidth_hz = 125_000 }).timeOnAirUs(34));
    // Semtech's calculator: SF12, 125 kHz, 10 bytes, with low data rate optimisation.
    const slow: Settings = .{ .spreading_factor = 12, .bandwidth_hz = 125_000 };
    try std.testing.expect(slow.lowDataRateOptimisation());
    try std.testing.expectEqual(991_232, slow.timeOnAirUs(10));
    // SF6 has a longer fixed part. Without a header or CRC: 8 + 6.25 + 8 + 3 * 5 symbols of
    // 256 us.
    try std.testing.expectEqual(9_536, (Settings{ .spreading_factor = 6, .bandwidth_hz = 250_000, .explicit_header = false, .crc = false }).timeOnAirUs(10));
}

test "low data rate optimisation follows the symbol time" {
    try std.testing.expect(!(Settings{ .spreading_factor = 10, .bandwidth_hz = 125_000 }).lowDataRateOptimisation());
    try std.testing.expect((Settings{ .spreading_factor = 11, .bandwidth_hz = 125_000 }).lowDataRateOptimisation());
    try std.testing.expect((Settings{ .spreading_factor = 12, .bandwidth_hz = 250_000 }).lowDataRateOptimisation());
    try std.testing.expect(!(Settings{ .spreading_factor = 11, .bandwidth_hz = 250_000 }).lowDataRateOptimisation());
}

test "the budget allows 360 s an hour in Europe, and frees it an hour later" {
    var budget: Budget = .init(.europe);
    try std.testing.expectEqual(360_000_000, budget.limit_us);
    var now: u64 = 0;
    var sent: usize = 0;
    // Ten seconds of airtime every minute until it is spent.
    while (budget.allows(now, 10_000_000)) : (now += minute_ms) {
        budget.spend(now, 10_000_000);
        sent += 1;
    }
    try std.testing.expectEqual(36, sent);
    try std.testing.expectEqual(0, budget.remaining(now));
    // The first second frees when the whole of its minute is an hour old.
    const wait = budget.waitMs(now, 10_000_000);
    try std.testing.expectEqual(hour_ms + minute_ms - now, wait);
    try std.testing.expect(budget.allows(now + wait, 10_000_000));
    try std.testing.expect(!budget.allows(now + wait - 1, 10_000_000));
    try std.testing.expectEqual(0, budget.used(now + 2 * hour_ms));
}

test "no hour holds more than the limit, wherever in a minute the sending starts" {
    // All of it in the last moment of a minute, and again as soon as the budget allows.
    for ([_]u64{ 0, 1, minute_ms / 2, minute_ms - 1 }) |start| {
        var budget: Budget = .init(.europe);
        budget.spend(start, budget.limit_us);
        const next = start + budget.waitMs(start, 1);
        try std.testing.expect(next - start >= hour_ms);
        try std.testing.expect(next - start <= hour_ms + minute_ms);
        try std.testing.expect(!budget.allows(start + hour_ms - 1, 1));
        try std.testing.expect(budget.allows(next, budget.limit_us));
    }
}

test "the budget never goes below zero" {
    var budget: Budget = .init(.europe);
    budget.spend(0, 500_000_000);
    try std.testing.expectEqual(0, budget.remaining(0));
    try std.testing.expectEqual(hour_ms + minute_ms, budget.waitMs(0, 40_000_000));
    try std.testing.expectEqual(hour_ms * 1000, Budget.init(.north_america).limit_us);
}

test "every region leaves room for live speech in a private channel, on the frequencies it allows" {
    for (std.enums.values(Region)) |region| {
        const settings = region.settings();
        // 67 bytes carry 160 ms of speech there.
        try std.testing.expect(settings.timeOnAirUs(67) < 80_000);
        const low = region.frequencyHz() - settings.bandwidth_hz / 2;
        const high = region.frequencyHz() + settings.bandwidth_hz / 2;
        const band: [2]u32 = switch (region) {
            .north_america => .{ 902_000_000, 928_000_000 },
            .europe => .{ 869_400_000, 869_650_000 },
            .australia => .{ 915_000_000, 928_000_000 },
        };
        try std.testing.expect(low >= band[0] and high <= band[1]);
        if (region == .north_america) try std.testing.expect(settings.bandwidth_hz >= 500_000);
        try std.testing.expectEqual(region, Region.parse(region.key()));
    }
    try std.testing.expectEqual(null, Region.parse("us915"));
}

test "what was sent still counts in another region" {
    var budget: Budget = .init(.north_america);
    budget.spend(0, 300_000_000);
    budget.change(.europe);
    try std.testing.expectEqual(60_000_000, budget.remaining(0));
}
