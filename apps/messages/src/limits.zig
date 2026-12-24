//! What the rules of each region allow, with their sources, and the check that every plan of airtime.zig keeps to it.
//!
//! These are calculations, not measurements. They hold only with the antenna that comes with the cap: another one, or an
//! amplifier, can send more than the rules allow. The texts were read in December 2026. A limit here is copied from its
//! source and not from a plan, so that a wrong plan fails.

const std = @import("std");
const airtime = @import("airtime.zig");
const cc1101 = @import("cc1101.zig");

/// Our own allowance for what the chip and the antenna send beyond their numbers. No datasheet says how far the power can be from
/// the one that is set. That of the SX1262 only says how even its steps are: from one setting to another the power is typically
/// up to 2 dB off (table 3-9, TXACC, "RF output power step accuracy"). The CC1101 typically changes by 1 dB with temperature and
/// voltage (tables 11 and 12, at 868 and 915 MHz). So the tests check this calculation, and not a real cap.
const margin_db = 3.0;
/// How much stronger the antenna makes the signal. That of the LoRa cap has 3 dBi on its maker's page and 3.54 dBi in its
/// certificate for the EU, so the larger number counts. For those of the CC1101 cap there is none, and 3 dBi are assumed.
fn antennaDbi(kind: airtime.Kind) f64 {
    return if (kind == .lora) 3.54 else 3.0;
}
/// The strongest that the SX1262 can send.
const lora_max_dbm = 22;
/// How much less than the power that is set the strongest 3 kHz of a LoRa signal 500 kHz wide have. The cap's laboratory report
/// for the USA (2504A01367E-RF-00A, pages 7 and 40 to 43) set 9 dBm and found up to 2.40 dBm there. It doesn't say with which
/// spreading factor, and it measured nothing stronger. So this is an estimate until someone measures our own signal.
const peak_below_db = 9.0 - 2.40;
/// A power against a dipole (ERP) is this much less than the same one against an antenna that sends in all directions alike (EIRP).
const dipole_db = 2.15;

/// One way in which a region allows a signal. Powers are in dBm.
const Rule = struct {
    source: []const u8,
    low_hz: f64,
    high_hz: f64,
    /// The power that leaves the antenna, against one that sends in all directions alike.
    eirp: ?f64 = null,
    /// The power that the chip gives to the antenna.
    conducted: ?f64 = null,
    /// How much may be in any 3 kHz, before the antenna or after it.
    conducted_in_3khz: ?f64 = null,
    eirp_in_3khz: ?f64 = null,
    /// A narrower signal needs another rule.
    least_width_hz: f64 = 0,
    percent: u32 = 100,
};

fn dbm(milliwatts: f64) f64 {
    return 10 * std.math.log10(milliwatts);
}

/// The EIRP that makes a field of so many millivolts per metre at a distance, in free space: P = (E d)^2 / 30.
fn ofField(millivolts: f64, metres: f64) f64 {
    const volts = millivolts / 1000 * metres;
    return dbm(volts * volts / 30 * 1000);
}

fn ruleOf(region: airtime.Region, kind: airtime.Kind, use: airtime.Use) Rule {
    return switch (region) {
        .north_america => if (kind == .lora and use == .private) .{
            .source = "47 CFR 15.247 (a)(2), (b)(3), (b)(4), (e), and RSS-247 Issue 4, 6.3",
            .low_hz = 902e6,
            .high_hz = 928e6,
            .conducted = dbm(1000),
            // With an antenna of up to 6 dBi. Canada also has 4 W after the antenna.
            .eirp = dbm(4000),
            .conducted_in_3khz = 8,
            .least_width_hz = 500e3,
        } else .{
            .source = "47 CFR 15.249 (a), and RSS-210 Issue 11, B.10",
            .low_hz = 902e6,
            .high_hz = 928e6,
            .eirp = ofField(50, 3),
        },
        .europe => if (kind == .lora) .{
            .source = "ETSI EN 300 220-2 V3.3.1, table 4, band O, and Decision (EU) 2025/105, entry 54",
            .low_hz = 869.4e6,
            .high_hz = 869.65e6,
            .eirp = dbm(500) + dipole_db,
            .percent = 10,
        } else .{
            .source = "Decision (EU) 2025/105, entry 44b",
            .low_hz = 433.05e6,
            .high_hz = 434.79e6,
            .eirp = dbm(10) + dipole_db,
            .percent = 10,
        },
        .australia => if (kind == .sub_ghz) .{
            .source = "LIPD Class Licence 2025, schedule 1, item 19 of any transmitter",
            .low_hz = 433.05e6,
            .high_hz = 434.79e6,
            .eirp = dbm(25),
        } else if (use == .private) .{
            .source = "LIPD Class Licence 2025, schedule 1, item 6 of part 8, and clause 43",
            .low_hz = 915e6,
            .high_hz = 928e6,
            .eirp = dbm(1000),
            .eirp_in_3khz = dbm(25),
        } else .{
            .source = "LIPD Class Licence 2025, schedule 1, item 20 of any transmitter",
            .low_hz = 915e6,
            .high_hz = 928e6,
            .eirp = dbm(3),
        },
    };
}

/// The width of a signal, and how far the crystal of a cap may move it.
fn widthOf(plan: airtime.Plan) struct { signal: f64, drift: f64 } {
    const hz: f64 = @floatFromInt(plan.frequency_hz);
    return switch (plan.modem) {
        // The datasheet of the SX1262 expects 30 ppm from a whole device.
        .lora => |settings| .{ .signal = @floatFromInt(settings.bandwidth_hz), .drift = hz * 30e-6 },
        // 25.4 kHz to each side and half the rate more, and the 40 ppm of the CC1101's datasheet.
        .sub_ghz => |fsk| .{ .signal = 2 * (25.4e3 + @as(f64, @floatFromInt(fsk.bits_per_s)) / 2), .drift = hz * 40e-6 },
    };
}

/// What the chip gives to the antenna, in dBm.
fn powerOf(plan: airtime.Plan) f64 {
    return if (plan.modem == .lora) @floatFromInt(plan.power_dbm) else cc1101.powerOf(plan);
}

/// Whether a chip that sends with so many dBm keeps to every power of a rule, with the margin.
fn isWeakEnough(plan: airtime.Plan, rule: Rule, power_dbm: f64) bool {
    const conducted = power_dbm + margin_db;
    const eirp = conducted + antennaDbi(plan.modem);
    if (rule.conducted) |limit| if (conducted > limit) return false;
    if (rule.eirp) |limit| if (eirp > limit) return false;
    // Only the wide signal has such a limit, and only that one was measured.
    if (rule.conducted_in_3khz) |limit| if (conducted - peak_below_db > limit) return false;
    if (rule.eirp_in_3khz) |limit| if (eirp - peak_below_db > limit) return false;
    return true;
}

fn isInside(plan: airtime.Plan, rule: Rule) bool {
    const width = widthOf(plan);
    const hz: f64 = @floatFromInt(plan.frequency_hz);
    const reach = width.signal / 2 + width.drift;
    return hz - reach >= rule.low_hz and hz + reach <= rule.high_hz;
}

test "a field of 50 mV/m at 3 m is -1.2 dBm" {
    try std.testing.expectApproxEqAbs(-1.25, ofField(50, 3), 0.02);
}

test "every plan keeps to the frequencies, the power, the density and the time of a rule" {
    for (std.enums.values(airtime.Region)) |region| for (std.enums.values(airtime.Kind)) |kind| for (std.enums.values(airtime.Use)) |use| {
        const plan = region.plan(kind, use);
        const rule = ruleOf(region, kind, use);
        errdefer std.debug.print("{s}, {s}, {t}: {s}\n", .{ region.label(), kind.label(), use, rule.source });
        const width = widthOf(plan).signal;
        try std.testing.expect(isInside(plan, rule));
        try std.testing.expect(width >= rule.least_width_hz);
        try std.testing.expect(region.dutyPercent() <= rule.percent);
        // The peak was measured at that width.
        if (rule.conducted_in_3khz != null or rule.eirp_in_3khz != null) try std.testing.expectEqual(500e3, width);
        try std.testing.expect(isWeakEnough(plan, rule, powerOf(plan)));
    };
}

test "no plan is weaker than it has to be" {
    for (std.enums.values(airtime.Region)) |region| for (std.enums.values(airtime.Kind)) |kind| for (std.enums.values(airtime.Use)) |use| {
        const plan = region.plan(kind, use);
        errdefer std.debug.print("{s}, {s}, {t}\n", .{ region.label(), kind.label(), use });
        // The next step of the SX1262 is 1 dB more. Those of the CC1101 are in DN013, at 915 and 434 MHz.
        const next: f64 = if (kind == .lora) powerOf(plan) + 1 else switch (region) {
            .north_america => -7.2,
            .europe => 6.3,
            .australia => 8.1,
        };
        try std.testing.expect(next > lora_max_dbm or !isWeakEnough(plan, ruleOf(region, kind, use), next));
    };
}

test "the official apps are advised to write where their power fits, and with the highest that does" {
    // The powers that SubG Chat 1.0.3 offers.
    const powers = [_]f64{ -30, -20, -15, -10, 0, 5, 7, 10 };
    for (std.enums.values(airtime.Region)) |region| for (std.enums.values(airtime.Kind)) |kind| {
        const plan = region.plan(kind, .public);
        const rule = ruleOf(region, kind, .public);
        const power: f64 = @floatFromInt(region.officialPower(kind));
        errdefer std.debug.print("{s}, {s}\n", .{ region.label(), kind.label() });
        try std.testing.expectEqual(region.mayOfficialWrite(kind), isWeakEnough(plan, rule, power));
        try std.testing.expectEqual(!region.mayOfficialWrite(kind), std.mem.indexOf(u8, region.officialAdvice(kind), "only read") != null);
        if (kind == .lora) continue;
        const index = std.mem.indexOfScalar(f64, &powers, power).?;
        try std.testing.expect(!isWeakEnough(plan, rule, powers[index + 1]));
    };
}

test "868.0 MHz, the only frequency of the first official apps, lies in no single band in Europe" {
    var plan = airtime.Region.europe.plan(.sub_ghz, .public);
    plan.frequency_hz = 868_000_000;
    // Decision (EU) 2025/105, entries 47 and 48. A channel lies entirely within one band: ETSI EN 300 220-2 V3.3.1, clause 4.2.3.
    for ([_][2]f64{ .{ 865e6, 868e6 }, .{ 868e6, 868.6e6 } }) |band| {
        try std.testing.expect(!isInside(plan, .{ .source = "", .low_hz = band[0], .high_hz = band[1] }));
    }
}
