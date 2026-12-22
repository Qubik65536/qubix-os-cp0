//! Numbers: the value of an expression, which may be complex or have units, the arithmetic
//! on such values, and how a result is written.

const std = @import("std");
const units = @import("units.zig");

const Complex = std.math.Complex(f64);
const cmath = std.math.complex;

pub const Error = error{
    Syntax,
    UnknownName,
    UnknownUnit,
    DivisionByZero,
    NotReal,
    NotPlain,
    Overflow,
    NotWhole,
    TooLarge,
    Shift,
    Mismatch,
    UnitPower,
    Offset,
    Range,
    TooDeep,
    Full,
    BuiltIn,
    TooLong,
    Width,
    Fit,
};

/// What to show for an error.
pub fn describe(err: Error) []const u8 {
    return switch (err) {
        error.Syntax => "Not an Expression",
        error.UnknownName => "Unknown Name",
        error.UnknownUnit => "Unknown Unit",
        error.DivisionByZero => "Division by Zero",
        error.NotReal => "No Real Result",
        error.NotPlain => "Needs a Plain Number",
        error.Overflow => "Too Large",
        error.NotWhole => "Needs a Whole Number",
        error.TooLarge => "Too Large to Be Exact",
        error.Shift => "Shift by 0 to 63",
        error.Mismatch => "Units Don't Match",
        error.UnitPower => "Units Need a Whole Power",
        error.Offset => "degC and degF Only Convert",
        error.Range => "Empty Range",
        error.TooDeep => "Nested Too Deeply",
        error.Full => "No Room for More Names",
        error.BuiltIn => "That Name Is Built In",
        error.TooLong => "Too Long",
        error.Width => "A Width Is 1 to 53 Bits",
        error.Fit => "Doesn't Fit the Width",
    };
}

pub const Angle = enum { radians, degrees };

/// Whether a real input with no real result, such as sqrt(-4), gives a complex one.
pub const Domain = enum { real, complex };

/// How a value is written: as a number, with every digit of a whole number, in another base,
/// or as a magnitude and angle.
pub const Show = enum { plain, whole, hex, bin, oct, polar };

/// Whole numbers are exact in a float up to 2^53, so bit operations stop there.
pub const max_exact: f64 = 9007199254740992;

pub const Value = struct {
    re: f64,
    im: f64 = 0,
    /// Written with i or j, or made from such a value: functions then give complex results,
    /// so sqrt(-4) has no real result but sqrt(-4 + 0i) is 2i.
    complex: bool = false,
    dims: units.Dims = units.none,
    /// A temperature in degC or degF, the index of its unit. It stays in that unit and only
    /// converts, because 20 degC + 5 degC has no single meaning.
    offset_unit: ?u8 = null,
    show: Show = .plain,
    /// The bits a base is written in, padded with zeros, or 0 for no width.
    width: u8 = 0,

    pub fn real(value: f64) Value {
        return .{ .re = value };
    }

    pub const i: Value = .{ .re = 0, .im = 1, .complex = true };

    fn asComplex(self: Value) Complex {
        return .init(self.re, self.im);
    }

    fn fromComplex(z: Complex) Value {
        return .{ .re = z.re, .im = z.im, .complex = true };
    }

    pub fn hasUnits(self: Value) bool {
        return !units.isPlain(self.dims) or self.offset_unit != null;
    }

    /// A real number without units, as functions such as floor need.
    pub fn plainReal(self: Value) Error!f64 {
        if (self.offset_unit != null) return error.Offset;
        if (self.complex or !units.isPlain(self.dims)) return error.NotPlain;
        return self.re;
    }

    /// A whole number that a float holds exactly, for bit operations.
    pub fn whole(self: Value) Error!i64 {
        const value = try self.plainReal();
        if (value != @trunc(value)) return error.NotWhole;
        if (@abs(value) >= max_exact) return error.TooLarge;
        return @intFromFloat(value);
    }
};

fn noOffset(values: []const Value) Error!void {
    for (values) |value| if (value.offset_unit != null) return error.Offset;
}

/// Complex values carry no units: a unit on 3 + 4i would be a guess at what it means.
fn checked(value: Value) Error!Value {
    if (value.complex and !units.isPlain(value.dims)) return error.NotPlain;
    return value;
}

pub fn negate(a: Value) Value {
    var result = a;
    result.re = -a.re;
    result.im = -a.im;
    if (a.show != .whole) result.show = .plain;
    return result;
}

pub fn add(a: Value, b: Value, sign: f64) Error!Value {
    try noOffset(&.{ a, b });
    if (!std.mem.eql(i8, &a.dims, &b.dims)) return error.Mismatch;
    return .{ .re = a.re + sign * b.re, .im = a.im + sign * b.im, .complex = a.complex or b.complex, .dims = a.dims };
}

fn combinedDims(a: units.Dims, b: units.Dims, sign: i8) Error!units.Dims {
    var result: units.Dims = undefined;
    for (&result, a, b) |*exponent, left, right| {
        const sum = @as(i16, left) + sign * @as(i16, right);
        exponent.* = std.math.cast(i8, sum) orelse return error.UnitPower;
    }
    return result;
}

pub fn multiply(a: Value, b: Value) Error!Value {
    try noOffset(&.{ a, b });
    const dims = try combinedDims(a.dims, b.dims, 1);
    if (!a.complex and !b.complex) return .{ .re = a.re * b.re, .dims = dims };
    var result = Value.fromComplex(a.asComplex().mul(b.asComplex()));
    result.dims = dims;
    return checked(result);
}

pub fn divide(a: Value, b: Value) Error!Value {
    try noOffset(&.{ a, b });
    if (b.re == 0 and b.im == 0) return error.DivisionByZero;
    const dims = try combinedDims(a.dims, b.dims, -1);
    if (!a.complex and !b.complex) return .{ .re = a.re / b.re, .dims = dims };
    var result = Value.fromComplex(a.asComplex().div(b.asComplex()));
    result.dims = dims;
    return checked(result);
}

/// Repeated multiplication, so that (3 + 4i)^2 and i^2 are exact.
fn integerPower(base: Complex, exponent: i64) Complex {
    var result: Complex = .init(1, 0);
    var factor = base;
    var left: u64 = @abs(exponent);
    while (left > 0) : (left >>= 1) {
        if (left & 1 == 1) result = result.mul(factor);
        factor = factor.mul(factor);
    }
    return if (exponent < 0) Complex.init(1, 0).div(result) else result;
}

pub fn power(base: Value, exponent: Value) Error!Value {
    try noOffset(&.{ base, exponent });
    if (exponent.hasUnits()) return error.NotPlain;
    if (base.hasUnits()) {
        // Units take a whole power: (2 m)^2 is 4 m^2, and sqrt(m) is no unit.
        const p = try exponent.plainReal();
        var dims: units.Dims = undefined;
        for (&dims, base.dims) |*result, start| {
            const scaled = @as(f64, @floatFromInt(start)) * p;
            if (scaled != @trunc(scaled) or @abs(scaled) > 127) return error.UnitPower;
            result.* = @intFromFloat(scaled);
        }
        if (base.complex) return error.NotPlain;
        return .{ .re = std.math.pow(f64, base.re, p), .dims = dims };
    }
    if (!base.complex and !exponent.complex) {
        if (base.re == 0 and exponent.re < 0) return error.DivisionByZero;
        const value = std.math.pow(f64, base.re, exponent.re);
        if (std.math.isNan(value)) return error.NotReal;
        return .real(value);
    }
    if (exponent.im == 0 and exponent.re == @trunc(exponent.re) and @abs(exponent.re) <= 64) {
        if (base.re == 0 and base.im == 0 and exponent.re < 0) return error.DivisionByZero;
        return .fromComplex(integerPower(base.asComplex(), @intFromFloat(exponent.re)));
    }
    if (base.re == 0 and base.im == 0) {
        if (exponent.re > 0) return .fromComplex(.init(0, 0));
        return error.DivisionByZero;
    }
    return .fromComplex(cmath.pow(base.asComplex(), exponent.asComplex()));
}

/// Magnitude and angle: 5 ang 53.13 in degrees is about 3 + 4i.
pub fn fromPolar(magnitude: Value, angle_value: Value, angle: Angle) Error!Value {
    const r = try magnitude.plainReal();
    const turn = toRadians(try angle_value.plainReal(), angle);
    return .fromComplex(.init(r * @cos(turn), r * @sin(turn)));
}

pub fn toRadians(value: f64, angle: Angle) f64 {
    return if (angle == .degrees) value * std.math.pi / 180 else value;
}

pub fn fromRadians(value: f64, angle: Angle) f64 {
    return if (angle == .degrees) value * 180 / std.math.pi else value;
}

/// The angle of a complex number, in the angle unit.
fn angleOf(value: Value, angle: Angle) f64 {
    // A negative zero would turn -2 into 2 ang -180.
    const im = if (value.im == 0) 0 else value.im;
    return fromRadians(std.math.atan2(im, value.re), angle);
}

/// The sine or cosine of an angle. The angle is rounded, as pi is, so a value smaller than that
/// rounding is 0: sin(180) in degrees is 0, not 1.2e-16.
fn settled(value: f64, turn: f64) f64 {
    return if (@abs(value) < 1e-9 and @abs(value) <= std.math.floatEps(f64) * @abs(turn)) 0 else value;
}

fn tangent(turn: f64) Error!f64 {
    if (settled(@cos(turn), turn) == 0) return error.DivisionByZero;
    return settled(@tan(turn), turn);
}

fn realFunction(name: []const u8, x: f64, angle: Angle) Error!?f64 {
    const eql = std.mem.eql;
    if (eql(u8, name, "sqrt")) return if (x < 0) error.NotReal else @sqrt(x);
    if (eql(u8, name, "sin")) return settled(@sin(toRadians(x, angle)), toRadians(x, angle));
    if (eql(u8, name, "cos")) return settled(@cos(toRadians(x, angle)), toRadians(x, angle));
    if (eql(u8, name, "tan")) return try tangent(toRadians(x, angle));
    if (eql(u8, name, "asin")) return if (@abs(x) > 1) error.NotReal else fromRadians(std.math.asin(x), angle);
    if (eql(u8, name, "acos")) return if (@abs(x) > 1) error.NotReal else fromRadians(std.math.acos(x), angle);
    if (eql(u8, name, "atan")) return fromRadians(std.math.atan(x), angle);
    if (eql(u8, name, "ln")) return if (x <= 0) error.NotReal else @log(x);
    if (eql(u8, name, "log")) return if (x <= 0) error.NotReal else @log10(x);
    if (eql(u8, name, "exp")) return @exp(x);
    if (eql(u8, name, "round")) return @round(x);
    if (eql(u8, name, "floor")) return @floor(x);
    if (eql(u8, name, "ceil")) return @ceil(x);
    return null;
}

fn complexFunction(name: []const u8, z: Complex, angle: Angle) Error!?Complex {
    const eql = std.mem.eql;
    const scale: Complex = .init(toRadians(1, angle), 0);
    if (eql(u8, name, "sqrt")) return cmath.sqrt(z);
    if (eql(u8, name, "exp")) return cmath.exp(z);
    if (eql(u8, name, "sin")) return cmath.sin(z.mul(scale));
    if (eql(u8, name, "cos")) return cmath.cos(z.mul(scale));
    if (eql(u8, name, "tan")) return cmath.tan(z.mul(scale));
    if (eql(u8, name, "asin")) return cmath.asin(z).div(scale);
    if (eql(u8, name, "acos")) return cmath.acos(z).div(scale);
    if (eql(u8, name, "atan")) return cmath.atan(z).div(scale);
    if (eql(u8, name, "ln") or eql(u8, name, "log")) {
        if (z.re == 0 and z.im == 0) return error.NotReal;
        const natural = cmath.log(z);
        return if (eql(u8, name, "ln")) natural else natural.div(.init(std.math.ln10, 0));
    }
    return null;
}

/// The names of the functions that come with the calculator. Each takes one argument.
pub const function_names = [_][]const u8{
    "sqrt",  "abs",  "sin", "cos", "tan",  "asin", "acos",  "atan", "ln",  "log", "exp", "round",
    "floor", "ceil", "re",  "im",  "conj", "arg",  "polar", "hex",  "bin", "oct",
};

pub fn isFunction(name: []const u8) bool {
    for (function_names) |known| if (std.mem.eql(u8, known, name)) return true;
    return false;
}

fn shown(value: Value, show: Show) Value {
    var result = value;
    result.show = show;
    return result;
}

/// A function that comes with the calculator, or null for another name.
pub fn function(name: []const u8, x: Value, angle: Angle) Error!?Value {
    const eql = std.mem.eql;
    if (!isFunction(name)) return null;
    try noOffset(&.{x});
    if (eql(u8, name, "abs")) {
        if (!x.complex) return .{ .re = @abs(x.re), .dims = x.dims };
        return .real(cmath.abs(x.asComplex()));
    }
    if (eql(u8, name, "sqrt") and x.hasUnits()) return try power(x, .real(0.5));
    if (eql(u8, name, "hex") or eql(u8, name, "bin") or eql(u8, name, "oct")) {
        _ = try x.whole();
        return shown(x, std.meta.stringToEnum(Show, name).?);
    }
    if (x.hasUnits()) return error.NotPlain;
    if (eql(u8, name, "re")) return .real(x.re);
    if (eql(u8, name, "im")) return .real(x.im);
    if (eql(u8, name, "conj")) return .{ .re = x.re, .im = -x.im, .complex = x.complex };
    if (eql(u8, name, "arg")) return .real(angleOf(x, angle));
    if (eql(u8, name, "polar")) {
        var result = x;
        result.complex = true;
        return shown(result, .polar);
    }
    if (x.complex) {
        const z = try complexFunction(name, x.asComplex(), angle) orelse return error.NotPlain;
        if (std.math.isNan(z.re) or std.math.isNan(z.im)) return error.NotReal;
        return .fromComplex(z);
    }
    const value = (try realFunction(name, x.re, angle)).?;
    if (std.math.isNan(value)) return error.NotReal;
    return .real(value);
}

/// A whole number in a base and a width, as a program stores it: a negative number
/// becomes its two's complement, so hex(-1, 32) is 0xFFFFFFFF. A width stops at 53 bits,
/// where whole numbers stop being exact, so the result can be typed again.
pub fn inWidth(name: []const u8, x: Value, width: Value) Error!Value {
    const show = std.meta.stringToEnum(Show, name) orelse return error.Syntax;
    if (show == .plain or show == .whole or show == .polar) return error.Syntax;
    const size = try width.whole();
    if (size < 1 or size > 53) return error.Width;
    const whole_value = try x.whole();
    const limit = @as(i64, 1) << @intCast(size);
    // Both readings of the bits fit: -128 to 255 in 8 bits.
    if (whole_value >= limit or whole_value < -@divExact(limit, 2)) return error.Fit;
    const stored = if (whole_value < 0) whole_value + limit else whole_value;
    return .{ .re = @floatFromInt(stored), .show = show, .width = @intCast(size) };
}

pub const Bits = enum { @"and", @"or", xor, left, right };

pub fn bits(a: Value, b: Value, operation: Bits) Error!Value {
    const left = try a.whole();
    const right = try b.whole();
    const result: i64 = switch (operation) {
        .@"and" => left & right,
        .@"or" => left | right,
        .xor => left ^ right,
        .left, .right => blk: {
            if (right < 0 or right > 63) return error.Shift;
            const amount: u6 = @intCast(right);
            if (operation == .right) break :blk left >> amount;
            const shifted = @shlWithOverflow(left, amount);
            if (shifted[1] != 0 or (shifted[0] >> amount) != left) return error.TooLarge;
            break :blk shifted[0];
        },
    };
    const value: f64 = @floatFromInt(result);
    if (@abs(value) >= max_exact) return error.TooLarge;
    // Bits are exact, so every digit shows: 1 << 40 is 1099511627776.
    return .{ .re = value, .show = .whole };
}

pub fn bitNot(a: Value) Error!Value {
    return .{ .re = @floatFromInt(~try a.whole()), .show = .whole };
}

/// Writes a number with up to ten significant digits, or seven to nine below 1, and in
/// scientific notation when it is very large or very small.
pub fn format(value: f64, buffer: *[32]u8) []const u8 {
    if (std.math.isInf(value)) return "Too Large";
    const plain = if (value == 0) 0 else value; // no -0
    const size = @abs(plain);
    if (size != 0 and (size >= 1e12 or size < 1e-6)) {
        return std.fmt.bufPrint(buffer, "{e:.6}", .{plain}) catch unreachable;
    }
    const exponent: i32 = if (size == 0) -1 else @intFromFloat(@floor(@log10(size)));
    // The zeros after the point of a small number aren't significant. Twelve decimals leave
    // both parts of a complex number room in a row.
    const decimals: usize = @intCast(if (exponent < 0) @min(8 - exponent, 12) else @max(9 - exponent, 0));
    var text: []const u8 = std.fmt.bufPrint(buffer, "{d:.[1]}", .{ plain, decimals }) catch unreachable;
    if (std.mem.indexOfScalar(u8, text, '.') != null) {
        text = std.mem.trimEnd(u8, text, "0");
        text = std.mem.trimEnd(u8, text, ".");
    }
    if (std.mem.eql(u8, text, "-0")) return "0";
    return text;
}

/// A part far below the precision of the other is shown as 0, so e^(i pi) is -1.
fn significant(part: f64, other: f64) f64 {
    return if (@abs(part) < @abs(other) * 1e-12) 0 else part;
}

fn writeComplex(writer: *std.Io.Writer, re: f64, im: f64) std.Io.Writer.Error!void {
    var buffer: [32]u8 = undefined;
    const shown_re = significant(re, im);
    const shown_im = significant(im, re);
    if (shown_im == 0) return writer.writeAll(format(shown_re, &buffer));
    if (shown_re != 0) {
        try writer.writeAll(format(shown_re, &buffer));
        try writer.writeAll(if (shown_im < 0) " - " else " + ");
    } else if (shown_im < 0) try writer.writeByte('-');
    const size = @abs(shown_im);
    if (size != 1) try writer.writeAll(format(size, &buffer));
    try writer.writeByte('i');
}

fn writeBase(writer: *std.Io.Writer, value: f64, show: Show, width: u8) std.Io.Writer.Error!void {
    const whole: i64 = @intFromFloat(value);
    if (whole < 0) try writer.writeByte('-');
    const magnitude = @abs(whole);
    // A width writes every digit it holds; a negated one has no width left to show.
    const size: usize = if (whole < 0) 0 else width;
    switch (show) {
        .hex => try writer.print("0x{[value]X:0>[digits]}", .{ .value = magnitude, .digits = (size + 3) / 4 }),
        .bin => try writer.print("0b{[value]b:0>[digits]}", .{ .value = magnitude, .digits = size }),
        .oct => try writer.print("0o{[value]o:0>[digits]}", .{ .value = magnitude, .digits = (size + 2) / 3 }),
        else => unreachable,
    }
}

/// Where a result is converted to with `to`: the unit as typed, and its scale.
pub const Target = struct { text: []const u8, scale: f64 };

/// Writes a result as it can be typed again: 3 + 4i, 5 ang 53.13010235, 0xFF, 2.5 km.
pub fn write(writer: *std.Io.Writer, value: Value, target: ?Target, angle: Angle) std.Io.Writer.Error!void {
    var buffer: [32]u8 = undefined;
    if (target) |unit| return writer.print("{s} {s}", .{ format(value.re / unit.scale, &buffer), unit.text });
    if (value.offset_unit) |index| return writer.print("{s} {s}", .{ format(value.re, &buffer), units.table[index].name });
    switch (value.show) {
        .hex, .bin, .oct => return writeBase(writer, value.re, value.show, value.width),
        .polar => {
            const magnitude = cmath.abs(value.asComplex());
            var second: [32]u8 = undefined;
            return writer.print("{s} ang {s}", .{ format(magnitude, &buffer), format(angleOf(value, angle), &second) });
        },
        .whole => return writer.print("{d}", .{@as(i64, @intFromFloat(value.re))}),
        .plain => {},
    }
    if (value.complex) return writeComplex(writer, value.re, value.im);
    try writer.writeAll(format(value.re, &buffer));
    if (!units.isPlain(value.dims)) {
        try writer.writeByte(' ');
        try units.write(writer, value.dims);
    }
}

fn expectWritten(expected: []const u8, value: Value) !void {
    var buffer: [48]u8 = undefined;
    var writer: std.Io.Writer = .fixed(&buffer);
    try write(&writer, value, null, .degrees);
    try std.testing.expectEqualStrings(expected, writer.buffered());
}

const celsius = units.lookup("degC").?.index;

test "complex arithmetic" {
    const z: Value = .{ .re = 3, .im = 4, .complex = true };
    const product = try multiply(z, z);
    try std.testing.expectEqual(-7, product.re);
    try std.testing.expectEqual(24, product.im);
    const square = try power(Value.i, .real(2));
    try std.testing.expectEqual(-1, square.re);
    try std.testing.expectEqual(0, square.im);
    const quotient = try divide(.real(1), Value.i);
    try std.testing.expectEqual(-1, quotient.im);
    try std.testing.expectEqual(5, (try function("abs", z, .radians)).?.re);
    const root = (try function("sqrt", .{ .re = -4, .complex = true }, .radians)).?;
    try std.testing.expectApproxEqAbs(2, root.im, 1e-15);
    try std.testing.expectError(error.NotReal, function("sqrt", .real(-4), .radians));
    try std.testing.expectError(error.DivisionByZero, divide(z, .{ .re = 0, .complex = true }));
    const turned = try fromPolar(.real(2), .real(90), .degrees);
    try std.testing.expectApproxEqAbs(2, turned.im, 1e-15);
    try std.testing.expectApproxEqAbs(90, (try function("arg", turned, .degrees)).?.re, 1e-12);
}

test "results are written plainly" {
    var buffer: [32]u8 = undefined;
    try std.testing.expectEqualStrings("144", format(144, &buffer));
    try std.testing.expectEqualStrings("0.3", format(0.1 + 0.2, &buffer));
    try std.testing.expectEqualStrings("-4", format(-4, &buffer));
    try std.testing.expectEqualStrings("0", format(-0.0, &buffer));
    try std.testing.expectEqualStrings("3.141592654", format(std.math.pi, &buffer));
    try std.testing.expectEqualStrings("1.000000e12", format(1e12, &buffer));
    try std.testing.expectEqualStrings("Too Large", format(std.math.inf(f64), &buffer));
    try std.testing.expectEqualStrings("0.785398163", format(std.math.pi / 4.0, &buffer));
    // A small number keeps its digits after the zeros.
    try std.testing.expectEqualStrings("0.000001234568", format(1.23456789e-6, &buffer));
    try std.testing.expectEqualStrings("0.001", format(0.001, &buffer));
    try expectWritten("3 + 4i", .{ .re = 3, .im = 4, .complex = true });
    try expectWritten("3 - i", .{ .re = 3, .im = -1, .complex = true });
    try expectWritten("-2.5i", .{ .re = 0, .im = -2.5, .complex = true });
    try expectWritten("-1", .{ .re = -1, .im = 1.2e-16, .complex = true });
    try expectWritten("5 ang 53.13010235", .{ .re = 3, .im = 4, .complex = true, .show = .polar });
    try expectWritten("0xFF", .{ .re = 255, .show = .hex });
    try expectWritten("-0b101", .{ .re = -5, .show = .bin });
    try expectWritten("0o17", .{ .re = 15, .show = .oct });
    try expectWritten("2.5 m/s", .{ .re = 2.5, .dims = .{ 1, 0, -1, 0, 0, 0, 0 } });
    try expectWritten("20 degC", .{ .re = 20, .offset_unit = celsius });
}

test "bits of whole numbers, exact or refused" {
    try std.testing.expectEqual(15, (try bits(.real(255), .real(15), .@"and")).re);
    try std.testing.expectEqual(255, (try bits(.real(240), .real(15), .@"or")).re);
    try std.testing.expectEqual(6, (try bits(.real(5), .real(3), .xor)).re);
    try std.testing.expectEqual(16, (try bits(.real(1), .real(4), .left)).re);
    try std.testing.expectEqual(-4, (try bits(.real(-16), .real(2), .right)).re);
    try std.testing.expectEqual(-6, (try bitNot(.real(5))).re);
    try std.testing.expectError(error.NotWhole, bits(.real(1.5), .real(1), .@"and"));
    try std.testing.expectError(error.Shift, bits(.real(1), .real(64), .left));
    try std.testing.expectError(error.TooLarge, bits(.real(1), .real(53), .left));
    try std.testing.expectError(error.TooLarge, bits(.real(max_exact), .real(1), .@"and"));
    try std.testing.expectError(error.NotPlain, bits(Value.i, .real(1), .@"and"));
}

test "units multiply, divide and take whole powers" {
    const metre: Value = .{ .re = 3, .dims = .{ 1, 0, 0, 0, 0, 0, 0 } };
    const area = try multiply(metre, metre);
    try std.testing.expectEqual(2, area.dims[0]);
    try std.testing.expectEqual(3, (try function("sqrt", area, .radians)).?.re);
    try std.testing.expectError(error.UnitPower, function("sqrt", metre, .radians));
    try std.testing.expectError(error.Mismatch, add(metre, .real(1), 1));
    try std.testing.expectError(error.NotPlain, function("sin", metre, .radians));
    try std.testing.expectError(error.NotPlain, multiply(metre, Value.i));
    try std.testing.expectError(error.Offset, add(.{ .re = 20, .offset_unit = celsius }, .{ .re = 5, .offset_unit = celsius }, 1));
}
