//! Units: the table of physical and data units, their prefixes, and how a quantity's units
//! are written. A quantity is kept in base units, so 1 km is 1000 m and 1 KiB is 1024 B.

const std = @import("std");

/// The base units: metre, kilogram, second, ampere, kelvin, mole and byte.
pub const base_names = [_][]const u8{ "m", "kg", "s", "A", "K", "mol", "B" };

/// The power of each base unit: m/s^2 is 1, 0, -2, 0, 0, 0, 0.
pub const Dims = [base_names.len]i8;

/// A plain number, without units.
pub const none: Dims = @splat(0);

/// The largest power of a unit. It is the same above and below the line, so that every result can be written both ways and typed
/// again.
pub const max_power = 127;

/// A power that was calculated, if a quantity can have it.
pub fn checkedPower(value: i32) error{UnitPower}!i8 {
    return if (@abs(value) > max_power) error.UnitPower else @intCast(value);
}

/// Which prefixes a unit takes. Data units take only the large decimal ones (kB, MB) and the
/// binary ones (KiB, MiB), which are powers of 1024.
const Prefixes = enum { none, decimal, data };

pub const Unit = struct {
    name: []const u8,
    /// How many base units one is.
    scale: f64,
    dims: Dims,
    /// Added after scaling: degC and degF start from their own zero. Such a unit only converts.
    offset: f64 = 0,
    prefixes: Prefixes = .none,
};

fn dims(metre: i8, kilogram: i8, second: i8, ampere: i8, kelvin: i8, mole: i8, byte: i8) Dims {
    return .{ metre, kilogram, second, ampere, kelvin, mole, byte };
}

const length = dims(1, 0, 0, 0, 0, 0, 0);
const mass = dims(0, 1, 0, 0, 0, 0, 0);
const time = dims(0, 0, 1, 0, 0, 0, 0);
const temperature = dims(0, 0, 0, 0, 1, 0, 0);
const data = dims(0, 0, 0, 0, 0, 0, 1);
const energy = dims(2, 1, -2, 0, 0, 0, 0);
const pressure = dims(-1, 1, -2, 0, 0, 0, 0);

/// The units, base units first. Derived units with a name of their own come after, and a
/// result in exactly their units is written with that name.
pub const table = [_]Unit{
    .{ .name = "m", .scale = 1, .dims = length, .prefixes = .decimal },
    .{ .name = "g", .scale = 1e-3, .dims = mass, .prefixes = .decimal },
    .{ .name = "s", .scale = 1, .dims = time, .prefixes = .decimal },
    .{ .name = "A", .scale = 1, .dims = dims(0, 0, 0, 1, 0, 0, 0), .prefixes = .decimal },
    .{ .name = "K", .scale = 1, .dims = temperature, .prefixes = .decimal },
    .{ .name = "mol", .scale = 1, .dims = dims(0, 0, 0, 0, 0, 1, 0), .prefixes = .decimal },
    .{ .name = "B", .scale = 1, .dims = data, .prefixes = .data },
    .{ .name = "bit", .scale = 0.125, .dims = data, .prefixes = .data },
    .{ .name = "Hz", .scale = 1, .dims = dims(0, 0, -1, 0, 0, 0, 0), .prefixes = .decimal },
    .{ .name = "N", .scale = 1, .dims = dims(1, 1, -2, 0, 0, 0, 0), .prefixes = .decimal },
    .{ .name = "Pa", .scale = 1, .dims = pressure, .prefixes = .decimal },
    .{ .name = "J", .scale = 1, .dims = energy, .prefixes = .decimal },
    .{ .name = "W", .scale = 1, .dims = dims(2, 1, -3, 0, 0, 0, 0), .prefixes = .decimal },
    .{ .name = "C", .scale = 1, .dims = dims(0, 0, 1, 1, 0, 0, 0), .prefixes = .decimal },
    .{ .name = "V", .scale = 1, .dims = dims(2, 1, -3, -1, 0, 0, 0), .prefixes = .decimal },
    .{ .name = "ohm", .scale = 1, .dims = dims(2, 1, -3, -2, 0, 0, 0), .prefixes = .decimal },
    .{ .name = "in", .scale = 0.0254, .dims = length },
    .{ .name = "ft", .scale = 0.3048, .dims = length },
    .{ .name = "yd", .scale = 0.9144, .dims = length },
    .{ .name = "mi", .scale = 1609.344, .dims = length },
    .{ .name = "t", .scale = 1000, .dims = mass },
    .{ .name = "lb", .scale = 0.45359237, .dims = mass },
    .{ .name = "oz", .scale = 0.028349523125, .dims = mass },
    .{ .name = "min", .scale = 60, .dims = time },
    .{ .name = "h", .scale = 3600, .dims = time },
    .{ .name = "d", .scale = 86400, .dims = time },
    .{ .name = "L", .scale = 1e-3, .dims = dims(3, 0, 0, 0, 0, 0, 0), .prefixes = .decimal },
    .{ .name = "eV", .scale = 1.602176634e-19, .dims = energy, .prefixes = .decimal },
    .{ .name = "Wh", .scale = 3600, .dims = energy, .prefixes = .decimal },
    .{ .name = "cal", .scale = 4.184, .dims = energy, .prefixes = .decimal },
    .{ .name = "bar", .scale = 1e5, .dims = pressure, .prefixes = .decimal },
    .{ .name = "atm", .scale = 101325, .dims = pressure },
    .{ .name = "psi", .scale = 6894.757293168361, .dims = pressure },
    .{ .name = "degC", .scale = 1, .dims = temperature, .offset = 273.15 },
    .{ .name = "degF", .scale = 5.0 / 9.0, .dims = temperature, .offset = 459.67 * 5.0 / 9.0 },
};

/// The first unit of the table that isn't a base unit.
const first_derived = 8;

const Prefix = struct { []const u8, f64 };

/// Engineering prefixes. u stands for micro.
const decimal_prefixes = [_]Prefix{
    .{ "P", 1e15 }, .{ "T", 1e12 }, .{ "G", 1e9 },  .{ "M", 1e6 },  .{ "k", 1e3 },
    .{ "c", 1e-2 }, .{ "m", 1e-3 }, .{ "u", 1e-6 }, .{ "n", 1e-9 }, .{ "p", 1e-12 },
};

/// Powers of 1024, for data: 1 KiB is 1024 B and 1 kB is 1000 B.
const binary_prefixes = [_]Prefix{
    .{ "Ki", 1024 },
    .{ "Mi", 1024 * 1024 },
    .{ "Gi", 1024 * 1024 * 1024 },
    .{ "Ti", 1024 * 1024 * 1024 * 1024 },
    .{ "Pi", 1024 * 1024 * 1024 * 1024 * 1024 },
};

/// A unit found by name, perhaps with a prefix. `index` is its place in the table.
pub const Found = struct { unit: Unit, index: u8 };

fn exact(name: []const u8) ?Found {
    for (table, 0..) |unit, index| if (std.mem.eql(u8, unit.name, name)) return .{ .unit = unit, .index = @intCast(index) };
    return null;
}

fn withPrefix(name: []const u8, prefixes: []const Prefix, binary: bool) ?Found {
    for (prefixes) |prefix| {
        const rest = std.mem.cutPrefix(u8, name, prefix[0]) orelse continue;
        var found = exact(rest) orelse continue;
        const allowed = switch (found.unit.prefixes) {
            .none => false,
            .decimal => !binary,
            // Data has no fractions of a byte with a prefix: mB would be a guess.
            .data => binary or prefix[1] >= 1000,
        };
        if (!allowed) continue;
        found.unit.scale *= prefix[1];
        return found;
    }
    return null;
}

/// The unit of a name, such as km or MiB. A unit's own name wins over a prefix, so min is
/// minutes and mi is miles.
pub fn lookup(name: []const u8) ?Found {
    if (exact(name)) |found| return found;
    return withPrefix(name, &binary_prefixes, true) orelse withPrefix(name, &decimal_prefixes, false);
}

pub fn isPlain(of: Dims) bool {
    return std.mem.eql(i8, &of, &none);
}

/// Writes units as they can be typed again: a named unit such as J when the units are exactly
/// its own, or else the base units, such as m/s^2 or kg/m/s^2.
pub fn write(writer: *std.Io.Writer, of: Dims) std.Io.Writer.Error!void {
    for (table[first_derived..]) |unit| {
        if (unit.scale == 1 and unit.offset == 0 and std.mem.eql(i8, &unit.dims, &of)) return writer.writeAll(unit.name);
    }
    var any_above = false;
    var any_below = false;
    for (of, base_names) |power, name| if (power > 0) {
        if (any_above) try writer.writeByte(' ');
        try writer.writeAll(name);
        if (power != 1) try writer.print("^{d}", .{power});
        any_above = true;
    };
    for (of, base_names) |power, name| if (power < 0) {
        if (any_above) {
            try writer.print("/{s}", .{name});
            if (power != -1) try writer.print("^{d}", .{@abs(power)});
        } else {
            // With nothing above the line, negative powers say it: m^-1.
            if (any_below) try writer.writeByte(' ');
            try writer.print("{s}^{d}", .{ name, power });
            any_below = true;
        }
    };
}

fn expectWritten(expected: []const u8, of: Dims) !void {
    var buffer: [32]u8 = undefined;
    var writer: std.Io.Writer = .fixed(&buffer);
    try write(&writer, of);
    try std.testing.expectEqualStrings(expected, writer.buffered());
}

test "names, prefixes and the units of each" {
    try std.testing.expectEqual(1000, lookup("km").?.unit.scale);
    try std.testing.expectEqual(1e-3, lookup("mm").?.unit.scale);
    try std.testing.expectEqual(60, lookup("min").?.unit.scale);
    try std.testing.expectEqual(1609.344, lookup("mi").?.unit.scale);
    try std.testing.expectEqual(1e-6, lookup("us").?.unit.scale);
    try std.testing.expectEqual(1, lookup("kg").?.unit.scale);
    try std.testing.expectEqual(1e6, lookup("MB").?.unit.scale);
    try std.testing.expectEqual(1024 * 1024, lookup("MiB").?.unit.scale);
    try std.testing.expectEqual(1024 * 128, lookup("Mibit").?.unit.scale);
    try std.testing.expectEqual(3.6e6, lookup("kWh").?.unit.scale);
    try std.testing.expectEqualStrings("Pa", lookup("Pa").?.unit.name);
    try std.testing.expectEqual(1e15, lookup("PB").?.unit.scale);
    // No prefix where it would be a guess.
    for ([_][]const u8{ "KB", "mB", "cd", "kmi", "Kim", "x", "kdegC", "" }) |name| {
        try std.testing.expectEqual(null, lookup(name));
    }
}

test "units are written in base units, or with the name of a derived unit" {
    try expectWritten("m", length);
    try expectWritten("m/s^2", dims(1, 0, -2, 0, 0, 0, 0));
    try expectWritten("kg/m/s", dims(-1, 1, -1, 0, 0, 0, 0));
    try expectWritten("Pa", pressure);
    try expectWritten("m^-1 s^-1", dims(-1, 0, -1, 0, 0, 0, 0));
    try expectWritten("J", energy);
    try expectWritten("Hz", dims(0, 0, -1, 0, 0, 0, 0));
    try expectWritten("m^-1", dims(-1, 0, 0, 0, 0, 0, 0));
    try expectWritten("m^3", dims(3, 0, 0, 0, 0, 0, 0));
    try expectWritten("B", data);
    try expectWritten("B/s", dims(0, 0, -1, 0, 0, 0, 1));
    try expectWritten("m/s^127", dims(1, 0, -max_power, 0, 0, 0, 0));
}
