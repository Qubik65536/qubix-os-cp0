//! How a radio sends in each region, how long a packet takes on the air, and how much of an hour a region allows.
//!
//! There are two kinds of radio, LoRa and Sub-GHz. The public channel has the settings of the official chat app of the
//! cap, so that both hear each other. Private channels have settings of their own over LoRa, which are fast enough for
//! speech. Over Sub-GHz their texts share the settings of the public channel. Those are too slow for speech, so Talk
//! has its own there.
//!
//! limits.zig has what the rules allow, with their sources, and checks every plan against it.
//!
//! The time of a LoRa packet is the formula in the SX1261/2 datasheet (section 6.1.4, LoRa time-on-air).

const std = @import("std");

/// The two caps with a radio. They use different signals, and can't hear each other.
pub const Kind = enum {
    lora,
    sub_ghz,

    pub fn label(self: Kind) []const u8 {
        return switch (self) {
            .lora => "LoRa",
            .sub_ghz => "Sub-GHz",
        };
    }

    /// As QUBIX_MESSAGES_RADIO has it: "lora" or "sub-ghz", also in capitals and as the screen writes it. Null for any other
    /// word, which is a mistake that the caller has to say.
    pub fn parse(text: []const u8) ?Kind {
        for ([_][]const u8{ "sub-ghz", "sub_ghz", "subghz" }) |name| if (std.ascii.eqlIgnoreCase(text, name)) return .sub_ghz;
        return if (std.ascii.eqlIgnoreCase(text, "lora")) .lora else null;
    }
};

/// What the title of every page starts with: the radio, or the app without one.
pub fn titleOf(kind: ?Kind) []const u8 {
    return if (kind) |known| known.label() else "Messages";
}

/// What the radio is set up for: texts in the public channel, texts in private ones, or speech.
pub const Use = enum { public, private, talk };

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
    /// A mark at the start of each packet. A radio hears only its own: 0x12 is for private networks, and the
    /// official app has 0x34, the one of public networks.
    sync_word: u8 = 0x12,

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

/// The Sub-GHz modem: FSK, which switches between two frequencies.
pub const Fsk = struct {
    speed: Speed = .texts,

    pub const Speed = enum {
        /// As the official app has it.
        texts,
        /// For speech, where the rules limit the power alone.
        speech,
        /// For speech in North America, where only a signal at least 500 kHz wide may be strong.
        wide_speech,

        /// What the rate is called. The chip can't divide its clock to exactly that: see `bitNs`.
        pub fn bitsPerS(self: Speed) u32 {
            return switch (self) {
                .texts => 2400,
                .speech => 38_400,
                .wide_speech => 100_000,
            };
        }

        /// How far the signal goes to each side, by the registers of cc1101.zig.
        pub fn deviationHz(self: Speed) u32 {
            return switch (self) {
                .texts => 25_391,
                .speech => 20_630,
                .wide_speech => 177_734,
            };
        }

        /// How long a bit takes at most, in nanoseconds. By the datasheet a second has (256 + mantissa) * 2^exponent * 26 MHz /
        /// 2^28 bits, with the numbers that cc1101.zig writes. The crystal may be 40 ppm slow, and 100 ppm are taken.
        fn bitNs(self: Speed) u64 {
            const mantissa: u128, const exponent: u7 = switch (self) {
                .texts => .{ 131, 6 },
                .speech => .{ 131, 10 },
                .wide_speech => .{ 248, 11 },
            };
            const numerator: u128 = (1 << 28) * 1_000_000_000 * 10_001;
            return @intCast(std.math.divCeil(u128, numerator, ((256 + mantissa) << exponent) * 26_000_000 * 10_000) catch unreachable);
        }
    };

    /// The longest packet that the official app takes. A longer one is sent in parts: see parts.zig.
    pub const max_packet = 61;
    /// What a part needs besides the packet's bytes.
    pub const part_header = 7;
    /// 8 bytes of preamble, 2 of sync word, the length and 2 of checksum.
    const around = 13;

    /// Every packet counts as one in parts, so a short one counts for a little more than it takes.
    pub fn timeOnAirUs(self: Fsk, payload: usize) u64 {
        const count = std.math.divCeil(usize, @max(payload, 1), max_packet - part_header) catch unreachable;
        const bits = @as(u64, payload + count * (part_header + around)) * 8;
        return std.math.divCeil(u64, bits * self.speed.bitNs(), 1000) catch unreachable;
    }
};

pub const Modem = union(Kind) {
    lora: Settings,
    sub_ghz: Fsk,

    pub fn timeOnAirUs(self: Modem, payload: usize) u64 {
        return switch (self) {
            inline else => |modem| modem.timeOnAirUs(payload),
        };
    }

    /// For the screen, such as "SF7 250 kHz".
    pub fn describe(self: Modem, buffer: []u8) []const u8 {
        return switch (self) {
            .lora => |settings| settings.describe(buffer),
            .sub_ghz => |fsk| std.fmt.bufPrint(buffer, "{d} bit/s", .{fsk.speed.bitsPerS()}) catch "",
        };
    }
};

/// Everything that a radio is set to.
pub const Plan = struct {
    frequency_hz: u32 = 915_000_000,
    modem: Modem = .{ .lora = .{} },
    /// What the chip sends with, rounded for the CC1101. The antenna adds to that: see limits.zig.
    power_dbm: i8 = 22,

    /// Tells the plans apart that can't hear each other, for the simulated radio.
    pub fn tag(self: Plan) u32 {
        return self.frequency_hz ^ @as(u32, @truncate(self.modem.timeOnAirUs(20))) ^ @as(u32, switch (self.modem) {
            .lora => |settings| settings.sync_word,
            .sub_ghz => 0,
        }) << 24;
    }
};

/// Where the device is, which decides the frequency, how the radio sends, and how long. The rules
/// were read in the official texts in December 2026. limits.zig names the paragraphs.
/// A country whose text couldn't be read isn't here: Japan's limits are in a notice that its ministry's site didn't give out.
pub const Region = enum {
    /// USA and Canada, 902 to 928 MHz, without a limit on time. A signal at least 500 kHz wide may be strong, and a
    /// narrower one only very weak.
    north_america,
    /// LoRa on 869.40 to 869.65 MHz, and Sub-GHz on 433.05 to 434.79 MHz, each for 10 % of an hour.
    europe,
    /// 915 to 928 MHz, where only a digital modulation such as that of the private LoRa channels may be strong, and
    /// 433.05 to 434.79 MHz. There is no limit on time.
    australia,
    /// The frequencies of Australia. Its rule limits the whole power and not that of a narrow part, so LoRa may be
    /// strong in Public too.
    new_zealand,
    /// North America for people with an amateur radio licence. Public over LoRa then has the power of the official app, and
    /// every text says who sends it. The rest stays as without a licence, since amateurs may not hide what they say.
    north_america_amateur,

    /// What the radio listens with until the user has chosen a region. Nothing is ever sent with it before that.
    pub const default: Region = .north_america;

    /// The share of an hour that the radio may send, in percent. It is the same for both radios.
    pub fn dutyPercent(self: Region) u32 {
        return switch (self) {
            .europe => 10,
            .north_america, .north_america_amateur, .australia, .new_zealand => 100,
        };
    }

    pub fn hasLimit(self: Region) bool {
        return self.dutyPercent() < 100;
    }

    /// The frequencies are those of the official apps: over LoRa its regions US, EU_868 and ANZ.
    fn lora(self: Region, use: Use) Plan {
        if (use == .public) return .{
            .frequency_hz = switch (self) {
                .north_america, .north_america_amateur => 912_500_000,
                .europe => 869_525_000,
                .australia, .new_zealand => 919_000_000,
            },
            .modem = .{ .lora = .{ .spreading_factor = 12, .bandwidth_hz = 125_000, .preamble = 20, .sync_word = 0x34 } },
            // Its signal is narrow, and not every region allows such a one to be strong. SF12 is heard far away all the
            // same. Each is the most that keeps to limits.zig.
            .power_dbm = switch (self) {
                .north_america => -8,
                .north_america_amateur, .europe, .new_zealand => 22,
                .australia => 7,
            },
        };
        // All of them leave room for live speech. In North America and Australia the limit is the peak in a narrow part of
        // the signal. How high ours is was estimated from a measurement of the cap: limits.zig has the sum.
        return switch (self) {
            .north_america, .north_america_amateur => .{ .frequency_hz = 915_000_000, .modem = .{ .lora = .{ .spreading_factor = 8, .bandwidth_hz = 500_000 } }, .power_dbm = 11 },
            .australia => .{ .frequency_hz = 921_500_000, .modem = .{ .lora = .{ .spreading_factor = 8, .bandwidth_hz = 500_000 } }, .power_dbm = 14 },
            .new_zealand => .{ .frequency_hz = 921_500_000, .modem = .{ .lora = .{ .spreading_factor = 8, .bandwidth_hz = 500_000 } } },
            // A quarter of a megahertz has to hold all of the signal, so 250 kHz would be too
            // much. The maker of the radio advises a longer preamble below SF7.
            .europe => .{ .frequency_hz = 869_525_000, .modem = .{ .lora = .{ .spreading_factor = 6, .bandwidth_hz = 125_000, .preamble = 12 } } },
        };
    }

    /// The official app offers four frequencies, and this is one of them. Private channels share it, so the radio hears
    /// all texts at once. Speech stays on the frequency, so that one antenna is enough.
    fn subGhz(self: Region, use: Use) Plan {
        const is_wide = self == .north_america or self == .north_america_amateur;
        const speed: Fsk.Speed = if (use != .talk) .texts else if (is_wide) .wide_speech else .speech;
        return switch (self) {
            // The wide signal may be fifty times as strong as the narrow one.
            .north_america, .north_america_amateur => .{ .frequency_hz = 915_000_000, .modem = .{ .sub_ghz = .{ .speed = speed } }, .power_dbm = if (use == .talk) 9 else -8 },
            // 868.000 MHz is where two bands meet, and a signal has to lie in one of them.
            .europe => .{ .frequency_hz = 433_920_000, .modem = .{ .sub_ghz = .{ .speed = speed } }, .power_dbm = 6 },
            // 915 MHz is the edge of the band there, and half of the signal would be outside.
            .australia, .new_zealand => .{ .frequency_hz = 433_920_000, .modem = .{ .sub_ghz = .{ .speed = speed } }, .power_dbm = 8 },
        };
    }

    pub fn plan(self: Region, kind: Kind, use: Use) Plan {
        return if (kind == .lora) self.lora(use) else self.subGhz(use);
    }

    /// Whether a text with these settings has to say who sends it: in Public over LoRa, where the licence allows the power.
    pub fn needsCallSign(self: Region, kind: Kind) bool {
        return self == .north_america_amateur and kind == .lora;
    }

    /// What someone chooses in the official app, so that it and the public channel hear each other.
    pub fn officialSetting(self: Region, kind: Kind) []const u8 {
        return switch (kind) {
            .lora => switch (self) {
                .north_america, .north_america_amateur => "US",
                .europe => "EU_868",
                .australia, .new_zealand => "ANZ",
            },
            .sub_ghz => switch (self) {
                .north_america, .north_america_amateur => "915.000 MHz and -10 dBm",
                .europe => "433.920 MHz and 5 dBm",
                .australia, .new_zealand => "433.920 MHz and 7 dBm",
            },
        };
    }

    /// The power of the official app with that setting. LoRa has one for all of these regions, and SubG Chat has a list. limits.zig
    /// compares it with the rules.
    pub fn officialPower(self: Region, kind: Kind) i8 {
        return switch (kind) {
            .lora => 22,
            .sub_ghz => switch (self) {
                .north_america, .north_america_amateur => -10,
                .europe => 5,
                .australia, .new_zealand => 7,
            },
        };
    }

    /// Whether we advise to write with the official app, and not only to read. It always sends with 22 dBm over LoRa, and its
    /// signal is narrow. By our calculation that is more than North America allows without an amateur radio licence, and more
    /// than Australia allows. The radios hear each other all the same.
    pub fn mayOfficialWrite(self: Region, kind: Kind) bool {
        return kind == .sub_ghz or (self != .north_america and self != .australia);
    }

    /// What the other person has to know before they use the official app here. The guide of Messages has the steps.
    pub fn officialAdvice(self: Region, kind: Kind) []const u8 {
        if (kind == .sub_ghz) return "It answers by itself, so set it before the cap is on: see the guide.";
        return switch (self) {
            .north_america => "With it, only read: its 22 dBm need an amateur radio licence here.",
            .north_america_amateur => "Only for licensed amateurs, each with a call sign as the name, where less power won't do. See the guide.",
            .europe, .new_zealand => "Both of you can write.",
            .australia => "With it, only read: by our estimate its 22 dBm are too strong here.",
        };
    }

    /// The same for a user who only listens. The other person needs the same as if they were answered.
    pub fn officialAdviceToListener(self: Region, kind: Kind) []const u8 {
        if (kind == .sub_ghz) return self.officialAdvice(kind);
        return switch (self) {
            .north_america, .australia => self.officialAdvice(kind),
            .north_america_amateur => "Only licensed amateurs write there, to amateurs, with a call sign as the name. You answer nobody.",
            .europe, .new_zealand => "They can write, and you answer nobody.",
        };
    }

    /// Whether the public channel and the private ones have the same settings, so that a radio hears both at once.
    pub fn sharesPlan(self: Region, kind: Kind) bool {
        return std.meta.eql(self.plan(kind, .public), self.plan(kind, .private));
    }

    pub fn label(self: Region) []const u8 {
        return switch (self) {
            .north_america => "North America",
            .north_america_amateur => "N. America, Amateur",
            .europe => "Europe",
            .australia => "Australia",
            .new_zealand => "New Zealand",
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
            .north_america_amateur => "north-america-amateur",
            .europe => "europe",
            .australia => "australia",
            .new_zealand => "new-zealand",
        };
    }
};

/// Whether a name starts with something that looks like a call sign of the USA or Canada, such as W1AW or VE3ABC/P: one or two
/// letters, a digit, and one to three letters. Whether it is the user's own, only they know.
pub fn hasCallSign(name: []const u8) bool {
    const word = name[0 .. std.mem.indexOfAny(u8, name, " /-") orelse name.len];
    const digit = std.mem.indexOfAny(u8, word, "0123456789") orelse return false;
    if (digit < 1 or digit > 2 or word.len < digit + 2 or word.len > digit + 4) return false;
    for (word, 0..) |byte, index| if (index != digit and !std.ascii.isAlphabetic(byte)) return false;
    return std.mem.indexOfScalar(u8, "AKNWCVX", std.ascii.toUpper(word[0])) != null;
}

/// The official chat app of a cap, made by M5Stack.
pub const Official = struct {
    name: []const u8,
    package: []const u8,
    /// The first version with a setting that fits. Those before have 868.0 MHz, which no region of ours may use, or a list without ours.
    first_version: []const u8,

    pub fn of(kind: Kind) Official {
        return switch (kind) {
            .lora => .{ .name = "LoRa", .package = "m5cardputerzero-cap-lora-1262", .first_version = "1.0.3" },
            .sub_ghz => .{ .name = "SubG Chat", .package = "m5cardputerzero-cap-cc1101-subg-chat", .first_version = "1.0.2" },
        };
    }
};

pub const hour_ms: u64 = 60 * 60 * 1000;
pub const minute_ms: u64 = 60 * 1000;

/// The airtime used in the last hour, kept per minute. A transmission belongs to the minute in which it ends, and counts
/// until that whole minute is an hour old, so the budget errs on the safe side, by less than two minutes.
pub const Budget = struct {
    /// Microseconds the radio may send in any hour.
    limit_us: u64,
    used_us: [slots]u64 = @splat(0),
    /// The minute that each slot holds, on the clock that the caller gives.
    minute: [slots]u64 = @splat(0),

    /// The minute that is under way and the 60 before it: the first of those may have ended
    /// less than an hour ago.
    const window = 61;
    /// One more for a transmission that ends in the next minute.
    pub const slots = window + 1;

    pub fn init(region: Region) Budget {
        return .{ .limit_us = hour_ms * 1000 * region.dutyPercent() / 100 };
    }

    /// The user has chosen another region. What was sent in the last hour still counts.
    pub fn change(self: *Budget, region: Region) void {
        self.limit_us = init(region).limit_us;
    }

    pub fn isCurrent(self: *const Budget, slot: usize, now_minute: u64) bool {
        return self.used_us[slot] > 0 and self.minute[slot] + window > now_minute;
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
        return self.limit_us >= hour_ms * 1000 or airtime_us <= self.remaining(now_ms);
    }

    /// Counts airtime in a minute, such as one that was read from the record.
    pub fn put(self: *Budget, minute: u64, airtime_us: u64) void {
        const slot: usize = @intCast(minute % slots);
        if (self.minute[slot] != minute) {
            self.minute[slot] = minute;
            self.used_us[slot] = 0;
        }
        self.used_us[slot] +|= airtime_us;
    }

    /// Counts a transmission, which has to happen before it starts. No packet is longer than a minute.
    pub fn spend(self: *Budget, now_ms: u64, airtime_us: u64) void {
        const now_minute = now_ms / minute_ms;
        self.put(@min((now_ms + (airtime_us + 999) / 1000) / minute_ms, now_minute + 1), airtime_us);
    }

    /// How long until `airtime_us` fits again, in milliseconds.
    pub fn waitMs(self: *const Budget, now_ms: u64, airtime_us: u64) u64 {
        if (self.allows(now_ms, airtime_us)) return 0;
        if (airtime_us > self.limit_us) return slots * minute_ms;
        const now_minute = now_ms / minute_ms;
        const used_now = self.used(now_ms);
        // The oldest minutes free their airtime first.
        var freed: u64 = 0;
        var minute = now_minute -| (window - 1);
        while (minute <= now_minute + 1) : (minute += 1) {
            const slot: usize = @intCast(minute % slots);
            if (self.minute[slot] == minute and self.isCurrent(slot, now_minute)) freed += self.used_us[slot];
            if (self.limit_us -| (used_now - freed) >= airtime_us) return (minute + window) * minute_ms - now_ms;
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
    // Packets of nearly 9 seconds, as fast as the budget allows, over three hours. Many of them cross the edge of a minute.
    const packet_ms = 8_900;
    for ([_]u64{ 0, 1, 4_321, minute_ms / 2, minute_ms - 1 }) |start| {
        var budget: Budget = .init(.europe);
        var starts: [200]u64 = undefined;
        var count: usize = 0;
        var now = start;
        while (now < start + 3 * hour_ms) {
            const wait = budget.waitMs(now, packet_ms * 1000);
            if (wait > 0) {
                try std.testing.expect(!budget.allows(now + wait - 1, packet_ms * 1000));
                now += wait;
            }
            try std.testing.expect(budget.allows(now, packet_ms * 1000));
            budget.spend(now, packet_ms * 1000);
            starts[count] = now;
            count += 1;
            now += packet_ms + 7;
        }
        try std.testing.expect(count > 100);
        // The hour that ends with each packet holds the most, with the part of a packet that reaches into it.
        for (starts[0..count], 0..) |last, index| {
            const until = last + packet_ms;
            var held: u64 = 0;
            for (starts[0 .. index + 1]) |one| held += (one + packet_ms) -| @max(one, until -| hour_ms);
            try std.testing.expect(held * 1000 <= budget.limit_us);
        }
    }
}

test "a transmission that crosses into the next minute counts from the end of that one, and takes nothing off the oldest" {
    var budget: Budget = .init(.europe);
    const base = 100 * minute_ms;
    // The oldest minute that still counts at the end of minute 100 is 40.
    budget.put(40, 5_000_000);
    budget.spend(base + minute_ms - 100, 2_000_000);
    try std.testing.expectEqual(7_000_000, budget.used(base + minute_ms - 100));
    try std.testing.expectEqual(2_000_000, budget.used(base + minute_ms));
    try std.testing.expectEqual(2_000_000, budget.used(base + minute_ms + hour_ms + minute_ms - 1));
    try std.testing.expectEqual(0, budget.used(base + minute_ms + hour_ms + minute_ms));
}

test "the budget never goes below zero, and without a limit nothing waits" {
    var budget: Budget = .init(.europe);
    budget.put(0, 500_000_000);
    try std.testing.expectEqual(0, budget.remaining(0));
    try std.testing.expectEqual(hour_ms + minute_ms, budget.waitMs(0, 40_000_000));
    budget.change(.north_america);
    budget.put(0, hour_ms * 1000);
    try std.testing.expect(budget.allows(0, 40_000_000));
    try std.testing.expectEqual(0, budget.waitMs(0, 40_000_000));
}

test "every region has its key, and room for speech over both radios" {
    for (std.enums.values(Region)) |region| {
        // 67 bytes carry 160 ms of speech.
        for (std.enums.values(Kind)) |kind| try std.testing.expect(region.plan(kind, .talk).modem.timeOnAirUs(67) < 80_000);
        try std.testing.expectEqual(region.plan(.lora, .private), region.plan(.lora, .talk));
        try std.testing.expect(region.plan(.sub_ghz, .private).tag() != region.plan(.sub_ghz, .talk).tag());
        try std.testing.expectEqual(region, Region.parse(region.key()));
        try std.testing.expect(region.plan(.lora, .public).tag() != region.plan(.lora, .private).tag());
        try std.testing.expect(!region.sharesPlan(.lora));
        try std.testing.expect(region.sharesPlan(.sub_ghz));
    }
    try std.testing.expectEqual(null, Region.parse("us915"));
}

test "a packet over Sub-GHz takes its bits, in as many parts as it needs" {
    const fsk: Fsk = .{};
    // 20 bytes around each part, at 2,398.97 bit/s. Never less than that, and at most 200 ppm more.
    for ([_][2]usize{ .{ 10, 30 }, .{ 40, 60 }, .{ 54, 74 }, .{ 55, 95 }, .{ 108, 148 }, .{ 109, 169 } }) |case| {
        const exact = @as(f64, @floatFromInt(case[1] * 8)) / 2398.967743 * 1e6;
        const counted: f64 = @floatFromInt(fsk.timeOnAirUs(case[0]));
        try std.testing.expect(counted > exact * 1.00004 and counted < exact * 1.0002);
    }
    // A packet of speech is 67 bytes, in two parts.
    for ([_]Fsk.Speed{ .speech, .wide_speech }, [_]f64{ 38_383.48, 99_975.59 }) |speed, rate| {
        const exact = 107.0 * 8 / rate * 1e6;
        const counted: f64 = @floatFromInt((Fsk{ .speed = speed }).timeOnAirUs(67));
        try std.testing.expect(counted > exact * 1.00004 and counted < exact * 1.0003);
    }
}

test "a call sign of the USA or Canada is known at the start of a name" {
    for ([_][]const u8{ "W1AW", "k2abc", "KD2XYZ", "VE3ABC/P", "VA7XX Ada", "N0A-Ada" }) |name| try std.testing.expect(hasCallSign(name));
    for ([_][]const u8{ "", "Ada", "Ada W1AW", "W1", "1AW", "W12AW", "WAB1C", "W1ABCD", "G4ABC", "K9", "W1A!", "A1" }) |name| try std.testing.expect(!hasCallSign(name));
}

test "only the amateur region asks for a call sign, and only in Public over LoRa does it differ" {
    for (std.enums.values(Region)) |region| for (std.enums.values(Kind)) |kind| {
        try std.testing.expectEqual(region == .north_america_amateur and kind == .lora, region.needsCallSign(kind));
    };
    var strong = Region.north_america.plan(.lora, .public);
    strong.power_dbm = 22;
    try std.testing.expectEqual(strong, Region.north_america_amateur.plan(.lora, .public));
    for ([_]Use{ .private, .talk }) |use| try std.testing.expectEqual(Region.north_america.plan(.lora, use), Region.north_america_amateur.plan(.lora, use));
    for (std.enums.values(Use)) |use| try std.testing.expectEqual(Region.north_america.plan(.sub_ghz, use), Region.north_america_amateur.plan(.sub_ghz, use));
}

test "what the CC1101 sends in Europe stays below 360 s an hour at the speed that it really has" {
    var budget: Budget = .init(.europe);
    const cost = (Fsk{}).timeOnAirUs(40);
    var sent: u32 = 0;
    // Private texts of one letter, one after the other: 60 bytes on the air.
    while (budget.allows(@as(u64, sent) * 300, cost)) : (sent += 1) budget.spend(@as(u64, sent) * 300, cost);
    try std.testing.expectEqual(1799, sent);
    // With 2,400 bit/s it would have been 1,800, which take 360.15 s.
    try std.testing.expect(@as(f64, @floatFromInt(sent * 60 * 8)) / 2398.967743 < 360.0);
}

test "the public channel has the frequency that the official app shows for the region" {
    for (std.enums.values(Region)) |region| {
        const setting = region.officialSetting(.sub_ghz);
        const mhz = try std.fmt.parseFloat(f64, setting[0..std.mem.indexOf(u8, setting, " MHz").?]);
        var power: [20]u8 = undefined;
        try std.testing.expect(std.mem.endsWith(u8, setting, try std.fmt.bufPrint(&power, " and {d} dBm", .{region.officialPower(.sub_ghz)})));
        try std.testing.expectApproxEqAbs(mhz * 1e6, @as(f64, @floatFromInt(region.plan(.sub_ghz, .public).frequency_hz)), 0.5);
        // The app LoRa 1.0.5 sends in the middle of each region: 902 to 923, 869.525, and 915 to 923 MHz.
        const middle: u32 = if (std.mem.eql(u8, region.officialSetting(.lora), "US")) 912_500_000 else if (region == .europe) 869_525_000 else 919_000_000;
        try std.testing.expectEqual(middle, region.plan(.lora, .public).frequency_hz);
    }
}

test "a radio is named as the settings and as the screen write it, and any other word is a mistake" {
    for ([_][]const u8{ "lora", "LoRa", "LORA" }) |name| try std.testing.expectEqual(.lora, Kind.parse(name).?);
    for ([_][]const u8{ "sub-ghz", "Sub-GHz", "sub_ghz", "subghz" }) |name| try std.testing.expectEqual(.sub_ghz, Kind.parse(name).?);
    for (std.enums.values(Kind)) |kind| try std.testing.expectEqual(kind, Kind.parse(kind.label()).?);
    for ([_][]const u8{ "", " lora", "loraa", "lora1262", "cc1101", "sub" }) |name| try std.testing.expectEqual(null, Kind.parse(name));
}

test "what was sent still counts in another region" {
    var budget: Budget = .init(.north_america);
    budget.put(0, 300_000_000);
    budget.change(.europe);
    try std.testing.expectEqual(60_000_000, budget.remaining(0));
}
