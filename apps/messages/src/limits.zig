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
/// The strongest that each chip can send. That of the CC1101 is what TI measured at 915 MHz (design note DN013, table 4).
const lora_max_dbm = 22;
const sub_ghz_max_dbm = 9.4;
/// The power that the cap's laboratory report for the USA (2504A01367E-RF-00A) set for a LoRa signal 500 kHz wide. It doesn't say
/// with which spreading factor, and it measured nothing stronger. So what is concluded from it is an estimate until someone
/// measures our own signal.
const reported_dbm = 9.0;
/// The strongest 3 kHz of that signal, before the antenna (pages 40 to 43).
///
/// The report took the peak. 47 CFR 15.247 (b)(3) and (e) also allow the average over the symbols, which is 22 dB below the power
/// for a signal as wide and even as this, so by the density alone 22 dBm would be allowed. What the cap sends far outside of its
/// band forbids them: see `harmonic_dbuv`. So the peak, which leads to about the same power, stays the measure here.
const reported_peak_dbm = 2.40;
/// The strongest that the report found in a band which has to stay quiet (47 CFR 15.205): the eighth harmonic of 914.9 MHz, at
/// 7,315.75 MHz, on average and 3 m away (page 32). Its antenna is in that number.
const harmonic_dbuv = 50.29;
/// What is allowed there: 500 microvolts per metre (47 CFR 15.209).
const harmonic_limit_dbuv = 53.98;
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
    /// The harmonics have to stay below `harmonic_limit_dbuv`.
    has_quiet_bands: bool = false,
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
    const is_fast = use == .talk or (kind == .lora and use == .private);
    // An amateur keeps to the rule for everyone except in Public over LoRa.
    if (region == .north_america_amateur and !(kind == .lora and use == .public)) return ruleOf(.north_america, kind, use);
    return switch (region) {
        .north_america_amateur => .{
            // 10 W is the limit for a spread signal, which is the lowest that LoRa could come under.
            .source = "47 CFR 97.303, 97.305 (c) and 97.313 (j), and RBR-4 Issue 3, schedule 1",
            .low_hz = 902e6,
            .high_hz = 928e6,
            .conducted = dbm(10_000),
        },
        .north_america => if (is_fast) .{
            .source = "47 CFR 15.247 (a)(2), (b)(3), (b)(4), (e), and RSS-247 Issue 4, 6.3",
            .low_hz = 902e6,
            .high_hz = 928e6,
            .conducted = dbm(1000),
            // With an antenna of up to 6 dBi. Canada also has 4 W after the antenna.
            .eirp = dbm(4000),
            .conducted_in_3khz = 8,
            .least_width_hz = 500e3,
            .has_quiet_bands = true,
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
        } else .{
            // For any digital modulation, however narrow. Clause 43 limits the peak in 3 kHz.
            .source = "LIPD Class Licence 2025, schedule 1, item 6 of part 8, and clause 43",
            .low_hz = 915e6,
            .high_hz = 928e6,
            .eirp = dbm(1000),
            .eirp_in_3khz = dbm(25),
        },
        // The notice in the Gazette couldn't be opened. These are the numbers of its licence in the regulator's public register.
        .new_zealand => if (kind == .sub_ghz) .{
            .source = "General User Radio Licence for Short Range Devices, licence 296531, 433.05 to 434.79 MHz: -16 dBW",
            .low_hz = 433.05e6,
            .high_hz = 434.79e6,
            .eirp = dbm(25),
        } else .{
            // Special condition 23 also limits what falls below 915 MHz and above 928 MHz. A test at the end estimates both.
            .source = "General User Radio Licence for Short Range Devices, licence 296531, 915 to 928 MHz: 0 dBW",
            .low_hz = 915e6,
            .high_hz = 928e6,
            .eirp = dbm(1000),
        },
    };
}

/// The width of a signal, and how far the crystal of a cap may move it.
fn widthOf(plan: airtime.Plan) struct { signal: f64, drift: f64 } {
    const hz: f64 = @floatFromInt(plan.frequency_hz);
    return switch (plan.modem) {
        // The datasheet of the SX1262 expects 30 ppm from a whole device.
        .lora => |settings| .{ .signal = @floatFromInt(settings.bandwidth_hz), .drift = hz * 30e-6 },
        .sub_ghz => |fsk| .{
            .signal = switch (fsk.speed) {
                // TI measured where it is 6 dB down (design note DN006, table 2). Half the rate more than the deviation is less.
                .wide_speech => 577e3,
                else => 2 * (@as(f64, @floatFromInt(fsk.speed.deviationHz())) + @as(f64, @floatFromInt(fsk.speed.bitsPerS())) / 2),
            },
            // By the datasheet of the CC1101.
            .drift = hz * 40e-6,
        },
    };
}

/// How much less than the power of the chip the strongest 3 kHz of its signal have.
fn peakBelowDb(plan: airtime.Plan) f64 {
    return switch (plan.modem) {
        // A narrow signal moves so slowly that nearly all of it is in 3 kHz for a moment.
        .lora => |settings| if (settings.bandwidth_hz == 500_000) reported_dbm - reported_peak_dbm else 0,
        // TI sent 11.4 dBm and found 6.68 dBm there, as the average of five boards (DN006, table 2).
        .sub_ghz => |fsk| if (fsk.speed == .wide_speech) 11.4 - 6.68 else 0,
    };
}

/// Whether the harmonics stay below their limit. They are taken to grow as much as the signal. The report measured them with the
/// cap and its antenna, so no margin is added. For the CC1101 they are those of TI's own board (design note DN013, table 4), whose
/// strongest one in a quiet band has -55.8 dBm at the highest power, far below the -41.2 dBm that the limit comes to.
fn isQuietEnough(plan: airtime.Plan, power_dbm: f64) bool {
    return plan.modem == .sub_ghz or harmonic_dbuv + power_dbm - reported_dbm <= harmonic_limit_dbuv;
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
    if (rule.conducted_in_3khz) |limit| if (conducted - peakBelowDb(plan) > limit) return false;
    if (rule.eirp_in_3khz) |limit| if (eirp - peakBelowDb(plan) > limit) return false;
    return !rule.has_quiet_bands or isQuietEnough(plan, power_dbm);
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
        try std.testing.expect(isWeakEnough(plan, rule, powerOf(plan)));
    };
}

test "no plan is weaker than it has to be" {
    for (std.enums.values(airtime.Region)) |region| for (std.enums.values(airtime.Kind)) |kind| for (std.enums.values(airtime.Use)) |use| {
        const plan = region.plan(kind, use);
        errdefer std.debug.print("{s}, {s}, {t}\n", .{ region.label(), kind.label(), use });
        // The next step of the SX1262 is 1 dB more. Those of the CC1101 are in DN013, at 915 and 434 MHz.
        const next: f64 = if (kind == .lora) powerOf(plan) + 1 else switch (region) {
            .north_america, .north_america_amateur => if (use == .talk) sub_ghz_max_dbm + 1 else -7.2,
            .europe => 6.3,
            .australia, .new_zealand => 8.1,
        };
        const highest: f64 = if (kind == .lora) lora_max_dbm else sub_ghz_max_dbm;
        try std.testing.expect(next > highest or !isWeakEnough(plan, ruleOf(region, kind, use), next));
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

test "in North America 22 dBm stay out of private channels because of the eighth harmonic, whatever the density allows" {
    const plan = airtime.Region.north_america.plan(.lora, .private);
    try std.testing.expect(isQuietEnough(plan, powerOf(plan)));
    // Without any margin 12 dBm would still pass, and 13 dBm wouldn't.
    try std.testing.expect(isQuietEnough(plan, 12) and !isQuietEnough(plan, 13) and !isQuietEnough(plan, 22));
    // The average over the symbols, as if the power were spread evenly, with 3 dB for two lines of the signal in the same 3 kHz.
    const average_below_db = 10 * std.math.log10(500.0 / 3.0) - 3;
    try std.testing.expect(22 + margin_db - average_below_db < 8);
}

/// The noise of the SX1262 so many MHz beside its frequency, in 1 Hz and against the signal, between the -120 dB at 1 MHz and the
/// -135 dB at 10 MHz of its datasheet (table 3-7).
fn noiseDb(offset_mhz: f64) f64 {
    return -120 - 15 * std.math.log10(offset_mhz);
}

test "in New Zealand both signals of LoRa stay below the limits for what falls outside of the band, by the datasheet" {
    // Special condition 23 has two parts, each for what is in any 100 kHz: up to -49 dBm EIRP from 800 to 915 MHz, and up to
    // -33 dBm EIRP from 928 to 1,000 MHz. Only the noise at each edge is estimated here. Nobody has measured the cap there,
    // and for the harmonics and everything farther away the standard of the radio has other limits.
    for (std.enums.values(airtime.Use), [_]u32{ 919_000_000, 921_500_000, 921_500_000 }) |use, frequency_hz| {
        const plan = airtime.Region.new_zealand.plan(.lora, use);
        errdefer std.debug.print("{t}\n", .{use});
        try std.testing.expectEqual(frequency_hz, plan.frequency_hz);
        const width = widthOf(plan);
        const middle_mhz = @as(f64, @floatFromInt(plan.frequency_hz)) / 1e6;
        const reach_mhz = (width.signal / 2 + width.drift) / 1e6;
        const eirp = powerOf(plan) + margin_db + antennaDbi(.lora);
        const in_100khz = 10 * std.math.log10(100e3);
        try std.testing.expect(eirp + noiseDb(middle_mhz - reach_mhz - 915) + in_100khz < -49);
        try std.testing.expect(eirp + noiseDb(928 - middle_mhz - reach_mhz) + in_100khz < -33);
    }
}

test "868.0 MHz, the only frequency of the first official apps, lies in no single band in Europe" {
    var plan = airtime.Region.europe.plan(.sub_ghz, .public);
    plan.frequency_hz = 868_000_000;
    // Decision (EU) 2025/105, entries 47 and 48. A channel lies entirely within one band: ETSI EN 300 220-2 V3.3.1, clause 4.2.3.
    for ([_][2]f64{ .{ 865e6, 868e6 }, .{ 868e6, 868.6e6 } }) |band| {
        try std.testing.expect(!isInside(plan, .{ .source = "", .low_hz = band[0], .high_hz = band[1] }));
    }
}
