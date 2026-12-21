//! LoRa time on air, and the airtime budget that a region's duty cycle allows in an hour.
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

/// Where the device is, which decides how much it may send. Neither profile is verified on a
/// device yet: the frequencies are examples, and a device driver refuses to send until one is.
pub const Region = enum {
    /// Europe, 868.0 to 868.6 MHz: 1 % of each hour, 36 s.
    eu868,
    /// North America, 902 to 928 MHz: no duty cycle, but at most 400 ms per packet.
    us915,

    /// The share of an hour that the radio may send, in thousandths.
    pub fn dutyPermille(self: Region) u32 {
        return switch (self) {
            .eu868 => 10,
            .us915 => 1000,
        };
    }

    /// The longest packet allowed, in microseconds, if the region limits it.
    pub fn maxPacketUs(self: Region) ?u64 {
        return switch (self) {
            .eu868 => null,
            .us915 => 400_000,
        };
    }

    pub fn frequencyHz(self: Region) u32 {
        return switch (self) {
            .eu868 => 868_300_000,
            .us915 => 915_000_000,
        };
    }

    pub fn label(self: Region) []const u8 {
        return switch (self) {
            .eu868 => "EU868",
            .us915 => "US915",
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
        return .{ .limit_us = hour_ms * 1000 * region.dutyPermille() / 1000 };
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

test "the budget allows 36 s an hour in Europe, and frees it an hour later" {
    var budget: Budget = .init(.eu868);
    try std.testing.expectEqual(36_000_000, budget.limit_us);
    var now: u64 = 0;
    var sent: usize = 0;
    // One second of airtime every minute until it is spent.
    while (budget.allows(now, 1_000_000)) : (now += minute_ms) {
        budget.spend(now, 1_000_000);
        sent += 1;
    }
    try std.testing.expectEqual(36, sent);
    try std.testing.expectEqual(0, budget.remaining(now));
    // The first second frees when the whole of its minute is an hour old.
    const wait = budget.waitMs(now, 1_000_000);
    try std.testing.expectEqual(hour_ms + minute_ms - now, wait);
    try std.testing.expect(budget.allows(now + wait, 1_000_000));
    try std.testing.expect(!budget.allows(now + wait - 1, 1_000_000));
    try std.testing.expectEqual(0, budget.used(now + 2 * hour_ms));
}

test "no hour holds more than the limit, wherever in a minute the sending starts" {
    // All of it in the last moment of a minute, and again as soon as the budget allows.
    for ([_]u64{ 0, 1, minute_ms / 2, minute_ms - 1 }) |start| {
        var budget: Budget = .init(.eu868);
        budget.spend(start, budget.limit_us);
        const next = start + budget.waitMs(start, 1);
        try std.testing.expect(next - start >= hour_ms);
        try std.testing.expect(next - start <= hour_ms + minute_ms);
        try std.testing.expect(!budget.allows(start + hour_ms - 1, 1));
        try std.testing.expect(budget.allows(next, budget.limit_us));
    }
}

test "the budget never goes below zero" {
    var budget: Budget = .init(.eu868);
    budget.spend(0, 50_000_000);
    try std.testing.expectEqual(0, budget.remaining(0));
    try std.testing.expectEqual(hour_ms + minute_ms, budget.waitMs(0, 40_000_000));
    try std.testing.expectEqual(hour_ms * 1000, Budget.init(.us915).limit_us);
}
