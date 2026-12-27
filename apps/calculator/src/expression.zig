//! Calculator expressions: numbers, operators, brackets, functions, names, complex numbers
//! and units. A line can also store a variable (`r = 2`), define a function
//! (`square(x) = x^2`), switch the angle unit (`deg` or `rad`), convert (`5 km to mi`) or
//! plot (`plot(square(x))`).
//!
//! From loosest to tightest: `|`, `xor`, `&`, `<< >>`, `+ -`, `* / ang`, a sign or `~`, `^`,
//! and a unit or i right after a number. So 1 << 2 + 1 is 8, as in C, and 2 km^2 is 2 square
//! kilometres.

const std = @import("std");
const number = @import("number.zig");
const units = @import("units.zig");

pub const Error = number.Error;
pub const Angle = number.Angle;
pub const Domain = number.Domain;
pub const Value = number.Value;
pub const Target = number.Target;
pub const describe = number.describe;

const max_name = 12;
/// The longest body of a function or plot.
pub const max_body = 64;
/// How deep brackets and calls may nest, so that a function that calls itself stops.
const max_depth = 32;
/// A plot's range stays below this, and is no finer than this part of its numbers, so that its
/// points stay apart.
const largest_range = 1e300;
const finest_range = 1e-12;
/// The x range of a plot that gives none.
pub const default_range = [2]f64{ -5, 5 };

const Name = struct {
    bytes: [max_name]u8 = undefined,
    len: u8 = 0,

    fn of(text: []const u8) Error!Name {
        if (text.len == 0 or text.len > max_name) return error.TooLong;
        var name: Name = .{ .len = @intCast(text.len) };
        @memcpy(name.bytes[0..text.len], text);
        return name;
    }

    fn slice(self: *const Name) []const u8 {
        return self.bytes[0..self.len];
    }
};

const Variable = struct { name: Name, value: Value };
const Function = struct { name: Name, parameter: Name, body: [max_body]u8, body_len: u8 };

/// Words of the calculator's own, which can't name a variable or a function.
const reserved = [_][]const u8{ "ans", "pi", "e", "i", "j", "to", "xor", "ang", "plot", "deg", "rad", "cplx", "real" };

fn constant(name: []const u8) ?Value {
    const eql = std.mem.eql;
    if (eql(u8, name, "pi")) return .real(std.math.pi);
    if (eql(u8, name, "e")) return .real(std.math.e);
    if (eql(u8, name, "i") or eql(u8, name, "j")) return Value.i;
    return null;
}

fn isBuiltIn(name: []const u8) bool {
    for (reserved) |word| if (std.mem.eql(u8, word, name)) return true;
    return number.isFunction(name);
}

fn isNameStart(character: u8) bool {
    return std.ascii.isAlphabetic(character) or character == '_';
}

fn isNamePart(character: u8) bool {
    return std.ascii.isAlphanumeric(character) or character == '_';
}

/// A value, and the unit it was converted to with `to`, which only changes how it is shown.
pub const Result = struct { value: Value, target: ?Target = null };

/// A plot: its body, an expression in x, and the ranges it gives.
pub const Plot = struct { body: []const u8, x: [2]f64 = default_range, y: ?[2]f64 = null };

/// The result of a line.
pub const Outcome = union(enum) {
    value: Result,
    /// A function was defined; its name.
    defined: []const u8,
    angle: Angle,
    domain: Domain,
    plot: Plot,
};

/// Units after a number: their scale and powers, or the degC or degF that it is in.
const Scaled = struct { scale: f64, dims: units.Dims, offset_unit: ?u8 = null };

fn applyUnits(value: Value, scaled: Scaled) Error!Value {
    if (value.offset_unit != null) return error.Offset;
    if (value.complex) return error.NotPlain;
    if (scaled.offset_unit) |index| {
        if (!units.isPlain(value.dims)) return error.Offset;
        return .{ .re = value.re, .offset_unit = index };
    }
    return number.multiply(value, .{ .re = scaled.scale, .dims = scaled.dims });
}

/// Converts a value to the units after `to`. Only the way it is shown changes, except for degC
/// and degF, which become a temperature in that unit.
fn convert(value: Value, scaled: Scaled, text: []const u8) Error!Result {
    if (value.complex) return error.NotPlain;
    var base = value;
    if (value.offset_unit) |index| {
        const unit = units.table[index];
        base = .{ .re = value.re * unit.scale + unit.offset, .dims = unit.dims };
    }
    if (!std.mem.eql(i8, &base.dims, &scaled.dims)) return error.Mismatch;
    if (scaled.offset_unit) |index| {
        const unit = units.table[index];
        return .{ .value = .{ .re = (base.re - unit.offset) / unit.scale, .offset_unit = index } };
    }
    base.show = .plain;
    return .{ .value = base, .target = .{ .text = text, .scale = scaled.scale } };
}

/// In the complex domain, a real input with no real result is tried again as complex.
fn asComplex(value: Value) Value {
    var result = value;
    result.complex = true;
    // -4 is 4 negated, with an imaginary part of -0, which would put sqrt(-4) at -2i.
    result.im = 0;
    return result;
}

pub const Session = struct {
    variables: [16]Variable = undefined,
    variable_count: usize = 0,
    functions: [8]Function = undefined,
    function_count: usize = 0,
    angle: Angle = .radians,
    domain: Domain = .real,
    /// The last result, as `ans`.
    answer: Value = .real(0),

    fn variable(self: *const Session, name: []const u8) ?Value {
        for (self.variables[0..self.variable_count]) |*entry| if (std.mem.eql(u8, entry.name.slice(), name)) return entry.value;
        return null;
    }

    fn function(self: *const Session, name: []const u8) ?*const Function {
        for (self.functions[0..self.function_count]) |*entry| if (std.mem.eql(u8, entry.name.slice(), name)) return entry;
        return null;
    }

    fn store(self: *Session, name: []const u8, value: Value) Error!void {
        for (self.variables[0..self.variable_count]) |*entry| if (std.mem.eql(u8, entry.name.slice(), name)) {
            entry.value = value;
            return;
        };
        if (self.variable_count == self.variables.len) return error.Full;
        self.variables[self.variable_count] = .{ .name = try .of(name), .value = value };
        self.variable_count += 1;
    }

    fn define(self: *Session, name: []const u8, parameter: []const u8, body: []const u8) Error!void {
        if (body.len > max_body) return error.TooLong;
        var entry: Function = .{ .name = try .of(name), .parameter = try .of(parameter), .body = undefined, .body_len = @intCast(body.len) };
        @memcpy(entry.body[0..body.len], body);
        for (self.functions[0..self.function_count]) |*existing| if (std.mem.eql(u8, existing.name.slice(), name)) {
            existing.* = entry;
            return;
        };
        if (self.function_count == self.functions.len) return error.Full;
        self.functions[self.function_count] = entry;
        self.function_count += 1;
    }

    pub fn evaluate(self: *const Session, text: []const u8) Error!Result {
        var parser: Parser = .{ .session = self, .text = text };
        const result = try parser.conversion();
        try parser.finish();
        if (std.math.isNan(result.value.re) or std.math.isNan(result.value.im)) return error.NotReal;
        const scale = if (result.target) |target| target.scale else 1;
        if (std.math.isInf(result.value.re / scale) or std.math.isInf(result.value.im)) return error.Overflow;
        return result;
    }

    /// The value of a plot's body at x.
    pub fn evaluateAt(self: *const Session, body: []const u8, x: f64) Error!Value {
        var parser: Parser = .{ .session = self, .text = body, .local = .{ .name = "x", .value = .real(x) } };
        const value = try parser.expression();
        try parser.finish();
        return value;
    }

    /// Checks that a body is an expression. Its names may come later, so they count as 1.
    fn checkShape(self: *const Session, body: []const u8, parameter: []const u8) Error!void {
        var check: Parser = .{ .session = self, .text = body, .local = .{ .name = parameter, .value = .real(1) }, .checking = true };
        // Another mistake, such as units that don't match a 1, shows when the body runs.
        if (check.expression()) |_| try check.finish() else |err| if (err == error.Syntax) return err;
    }

    /// A range of a plot: two plain numbers, the first below the second.
    fn range(self: *const Session, low: []const u8, high: []const u8) Error![2]f64 {
        const from = try (try self.evaluate(low)).value.plainReal();
        const to = try (try self.evaluate(high)).value.plainReal();
        const size = @max(@abs(from), @abs(to));
        if (size > largest_range or to - from <= size * finest_range) return error.Range;
        return .{ from, to };
    }

    /// plot(body), plot(body, x from, x to) or plot(body, x from, x to, y from, y to).
    fn plot(self: *const Session, text: []const u8) Error!Plot {
        const open = std.mem.indexOfScalar(u8, text, '(').?;
        if (text[text.len - 1] != ')') return error.Syntax;
        const inside = text[open + 1 .. text.len - 1];
        var parts: [5][]const u8 = undefined;
        var count: usize = 0;
        var depth: usize = 0;
        var start: usize = 0;
        for (inside, 0..) |character, index| switch (character) {
            '(' => depth += 1,
            ')' => depth = std.math.sub(usize, depth, 1) catch return error.Syntax,
            ',' => if (depth == 0) {
                if (count == parts.len - 1) return error.Syntax;
                parts[count] = inside[start..index];
                count += 1;
                start = index + 1;
            },
            else => {},
        };
        if (depth != 0) return error.Syntax;
        parts[count] = inside[start..];
        count += 1;
        if (count != 1 and count != 3 and count != 5) return error.Syntax;
        const body = std.mem.trim(u8, parts[0], " ");
        if (body.len == 0) return error.Syntax;
        if (body.len > max_body) return error.TooLong;
        try self.checkShape(body, "x");
        var result: Plot = .{ .body = body };
        if (count >= 3) result.x = try self.range(parts[1], parts[2]);
        if (count == 5) result.y = try self.range(parts[3], parts[4]);
        return result;
    }

    /// Runs one line. A value becomes `ans`.
    pub fn run(self: *Session, line: []const u8) Error!Outcome {
        const text = std.mem.trim(u8, line, " ");
        if (std.mem.eql(u8, text, "deg")) {
            self.angle = .degrees;
            return .{ .angle = .degrees };
        }
        if (std.mem.eql(u8, text, "rad")) {
            self.angle = .radians;
            return .{ .angle = .radians };
        }
        if (std.mem.eql(u8, text, "cplx") or std.mem.eql(u8, text, "real")) {
            self.domain = if (text[0] == 'c') .complex else .real;
            return .{ .domain = self.domain };
        }
        var start: Parser = .{ .session = self, .text = text };
        if (start.name()) |first| if (std.mem.eql(u8, first, "plot") and start.take('(')) return .{ .plot = try self.plot(text) };
        if (std.mem.indexOfScalar(u8, text, '=')) |equals| {
            const left = std.mem.trim(u8, text[0..equals], " ");
            const right = std.mem.trim(u8, text[equals + 1 ..], " ");
            var cursor: Parser = .{ .session = self, .text = left };
            const name = cursor.name() orelse return error.Syntax;
            if (isBuiltIn(name)) return error.BuiltIn;
            cursor.skipSpace();
            if (cursor.at == left.len) {
                const result = try self.evaluate(right);
                try self.store(name, result.value);
                self.answer = result.value;
                return .{ .value = result };
            }
            if (!cursor.take('(')) return error.Syntax;
            const parameter = cursor.name() orelse return error.Syntax;
            if (isBuiltIn(parameter)) return error.BuiltIn;
            if (!cursor.take(')')) return error.Syntax;
            cursor.skipSpace();
            if (cursor.at != left.len or right.len == 0) return error.Syntax;
            try self.checkShape(right, parameter);
            try self.define(name, parameter, right);
            return .{ .defined = self.function(name).?.name.slice() };
        }
        const result = try self.evaluate(text);
        self.answer = result.value;
        return .{ .value = result };
    }
};

const Parser = struct {
    session: *const Session,
    text: []const u8,
    at: usize = 0,
    depth: u8 = 0,
    /// The parameter of a function, or the x of a plot, while its body is evaluated.
    local: ?struct { name: []const u8, value: Value } = null,
    /// Only the shape is checked: unknown names count as 1.
    checking: bool = false,

    fn skipSpace(self: *Parser) void {
        while (self.at < self.text.len and self.text[self.at] == ' ') self.at += 1;
    }

    fn finish(self: *Parser) Error!void {
        self.skipSpace();
        if (self.at != self.text.len) return error.Syntax;
    }

    fn take(self: *Parser, character: u8) bool {
        self.skipSpace();
        if (self.at < self.text.len and self.text[self.at] == character) {
            self.at += 1;
            return true;
        }
        return false;
    }

    /// An operator of two characters, such as <<.
    fn takePair(self: *Parser, pair: *const [2]u8) bool {
        self.skipSpace();
        if (!std.mem.startsWith(u8, self.text[self.at..], pair)) return false;
        self.at += 2;
        return true;
    }

    fn name(self: *Parser) ?[]const u8 {
        self.skipSpace();
        if (self.at >= self.text.len or !isNameStart(self.text[self.at])) return null;
        const start = self.at;
        while (self.at < self.text.len and isNamePart(self.text[self.at])) self.at += 1;
        return self.text[start..self.at];
    }

    /// A word such as xor, only when it is the whole next name.
    fn takeWord(self: *Parser, word: []const u8) bool {
        const start = self.at;
        if (self.name()) |found| if (std.mem.eql(u8, found, word)) return true;
        self.at = start;
        return false;
    }

    fn deeper(self: *Parser) Error!void {
        self.depth += 1;
        if (self.depth > max_depth) return error.TooDeep;
    }

    /// An expression, then perhaps `to` and units.
    fn conversion(self: *Parser) Error!Result {
        const value = try self.expression();
        if (!self.takeWord("to")) return .{ .value = value };
        self.skipSpace();
        const start = self.at;
        const scaled = try self.unitList() orelse return if (self.name() != null) error.UnknownUnit else error.Syntax;
        return convert(value, scaled, self.text[start..self.at]);
    }

    fn expression(self: *Parser) Error!Value {
        var value = try self.bitXor();
        while (self.take('|')) value = try number.bits(value, try self.bitXor(), .@"or");
        return value;
    }

    fn bitXor(self: *Parser) Error!Value {
        var value = try self.bitAnd();
        while (self.takeWord("xor")) value = try number.bits(value, try self.bitAnd(), .xor);
        return value;
    }

    fn bitAnd(self: *Parser) Error!Value {
        var value = try self.shift();
        while (self.take('&')) value = try number.bits(value, try self.shift(), .@"and");
        return value;
    }

    fn shift(self: *Parser) Error!Value {
        var value = try self.sum();
        while (true) {
            if (self.takePair("<<")) {
                value = try number.bits(value, try self.sum(), .left);
            } else if (self.takePair(">>")) {
                value = try number.bits(value, try self.sum(), .right);
            } else return value;
        }
    }

    /// Sums and differences, from left to right.
    fn sum(self: *Parser) Error!Value {
        var value = try self.term();
        while (true) {
            if (self.take('+')) {
                value = try number.add(value, try self.term(), 1);
            } else if (self.take('-')) {
                value = try number.add(value, try self.term(), -1);
            } else return value;
        }
    }

    /// Products, quotients and magnitudes with an angle, from left to right.
    fn term(self: *Parser) Error!Value {
        var value = try self.unary();
        while (true) {
            if (self.take('*')) {
                value = try number.multiply(value, try self.unary());
            } else if (self.take('/')) {
                const divisor = try self.unary();
                value = if (self.checking and divisor.re == 0 and divisor.im == 0) value else try number.divide(value, divisor);
            } else if (self.takeWord("ang")) {
                value = try number.fromPolar(value, try self.unary(), self.session.angle);
            } else return value;
        }
    }

    /// A minus sign binds more loosely than a power, so -2^2 is -4.
    fn unary(self: *Parser) Error!Value {
        if (self.take('-')) return number.negate(try self.unary());
        if (self.take('+')) return self.unary();
        if (self.take('~')) return number.bitNot(try self.unary());
        return self.power();
    }

    /// Powers, from right to left: 2^3^2 is 2^9.
    fn power(self: *Parser) Error!Value {
        const base = try self.postfix();
        if (!self.take('^')) return base;
        try self.deeper();
        defer self.depth -= 1;
        const exponent = try self.unary();
        return number.power(base, exponent) catch |err| {
            if (err != error.NotReal or self.session.domain == .real) return err;
            return number.power(asComplex(base), exponent);
        };
    }

    /// A whole power after a unit, as in m^2 or s^-1.
    fn integer(self: *Parser) Error!i8 {
        self.skipSpace();
        const start = self.at;
        if (self.at < self.text.len and self.text[self.at] == '-') self.at += 1;
        while (self.at < self.text.len and std.ascii.isDigit(self.text[self.at])) self.at += 1;
        return units.checkedPower(std.fmt.parseInt(i32, self.text[start..self.at], 10) catch return error.UnitPower);
    }

    /// One unit, perhaps to a power, or null when the next name isn't a unit.
    fn unitFactor(self: *Parser) Error!?Scaled {
        const start = self.at;
        const found_name = self.name() orelse return null;
        const found = units.lookup(found_name) orelse {
            self.at = start;
            return null;
        };
        var result: Scaled = .{ .scale = found.unit.scale, .dims = found.unit.dims };
        if (found.unit.offset != 0) result.offset_unit = found.index;
        if (self.take('^')) {
            const exponent = try self.integer();
            if (result.offset_unit != null) return error.Offset;
            result.scale = std.math.pow(f64, result.scale, @floatFromInt(exponent));
            for (&result.dims) |*dim| dim.* = try units.checkedPower(@as(i32, dim.*) * exponent);
        }
        return result;
    }

    /// Units written together, such as km/h, m/s^2 or N m. A * or / that isn't followed by a
    /// unit belongs to the expression: 5 m * 2.
    fn unitList(self: *Parser) Error!?Scaled {
        var result = try self.unitFactor() orelse return null;
        while (true) {
            const before = self.at;
            const dividing = self.take('/');
            if (!dividing) _ = self.take('*');
            const next = try self.unitFactor() orelse {
                self.at = before;
                return result;
            };
            if (result.offset_unit != null or next.offset_unit != null) return error.Offset;
            const sign: i32 = if (dividing) -1 else 1;
            result.scale = if (dividing) result.scale / next.scale else result.scale * next.scale;
            for (&result.dims, next.dims) |*dim, other| {
                dim.* = try units.checkedPower(dim.* + sign * other);
            }
        }
    }

    /// A value, and the units or i that follow a number or a bracket: 5 km, 4i, (1 + 2) m.
    fn postfix(self: *Parser) Error!Value {
        self.skipSpace();
        const can_have_units = self.at < self.text.len and (std.ascii.isDigit(self.text[self.at]) or self.text[self.at] == '.' or self.text[self.at] == '(');
        const value = try self.primary();
        if (!can_have_units) return value;
        const before = self.at;
        if (self.name()) |found| {
            if (std.mem.eql(u8, found, "i") or std.mem.eql(u8, found, "j")) {
                // 4i^2 is 4 times i^2, as 2 km^2 is 2 square kilometres.
                var imaginary = Value.i;
                if (self.take('^')) imaginary = try number.power(imaginary, try self.unary());
                return number.multiply(value, imaginary);
            }
            self.at = before;
        }
        const scaled = try self.unitList() orelse return value;
        return applyUnits(value, scaled);
    }

    fn number_(self: *Parser) Error!Value {
        const start = self.at;
        const text = self.text;
        // 0x1F, 0b1010 and 0o17: whole numbers in another base.
        if (start + 2 < text.len and text[start] == '0') {
            const base: ?u8 = switch (text[start + 1]) {
                'x' => 16,
                'b' => 2,
                'o' => 8,
                else => null,
            };
            if (base) |radix| if (std.fmt.charToDigit(text[start + 2], radix)) |_| {
                self.at = start + 2;
                while (self.at < text.len and std.ascii.isAlphanumeric(text[self.at])) self.at += 1;
                const whole = std.fmt.parseInt(u64, text[start + 2 .. self.at], radix) catch |err| return switch (err) {
                    error.Overflow => error.TooLarge,
                    error.InvalidCharacter => error.Syntax,
                };
                if (whole >= @as(u64, @intFromFloat(number.max_exact))) return error.TooLarge;
                return .real(@floatFromInt(whole));
            } else |_| {};
        }
        while (self.at < text.len and (std.ascii.isDigit(text[self.at]) or text[self.at] == '.')) self.at += 1;
        // An exponent, as in 1.5e3.
        if (self.at + 1 < text.len and (text[self.at] == 'e' or text[self.at] == 'E')) {
            var end = self.at + 1;
            if (text[end] == '-' or text[end] == '+') end += 1;
            if (end < text.len and std.ascii.isDigit(text[end])) {
                self.at = end;
                while (self.at < text.len and std.ascii.isDigit(text[self.at])) self.at += 1;
            }
        }
        return .real(std.fmt.parseFloat(f64, text[start..self.at]) catch return error.Syntax);
    }

    fn call(self: *Parser, called: []const u8) Error!Value {
        try self.deeper();
        defer self.depth -= 1;
        // A plot is a line of its own.
        if (std.mem.eql(u8, called, "plot")) return error.Syntax;
        const argument = try self.expression();
        if (self.take(',')) {
            const width = try self.expression();
            if (!self.take(')')) return error.Syntax;
            return number.inWidth(called, argument, width);
        }
        if (!self.take(')')) return error.Syntax;
        const builtin = number.function(called, argument, self.session.angle) catch |err| blk: {
            if (err != error.NotReal or self.session.domain == .real) return err;
            break :blk try number.function(called, asComplex(argument), self.session.angle);
        };
        if (builtin) |value| return value;
        const function = self.session.function(called) orelse return if (self.checking) .real(1) else error.UnknownName;
        if (self.checking) return .real(1);
        var body: Parser = .{
            .session = self.session,
            .text = function.body[0..function.body_len],
            .depth = self.depth,
            .local = .{ .name = function.parameter.slice(), .value = argument },
        };
        const value = try body.expression();
        try body.finish();
        return value;
    }

    fn primary(self: *Parser) Error!Value {
        self.skipSpace();
        if (self.at >= self.text.len) return error.Syntax;
        const character = self.text[self.at];
        if (std.ascii.isDigit(character) or character == '.') return self.number_();
        if (self.take('(')) {
            try self.deeper();
            defer self.depth -= 1;
            const value = try self.expression();
            if (!self.take(')')) return error.Syntax;
            return value;
        }
        const found = self.name() orelse return error.Syntax;
        if (self.take('(')) return self.call(found);
        if (self.local) |local| if (std.mem.eql(u8, local.name, found)) return local.value;
        if (std.mem.eql(u8, found, "ans")) return self.session.answer;
        if (constant(found)) |value| return value;
        if (self.session.variable(found)) |value| return value;
        return if (self.checking) .real(1) else error.UnknownName;
    }
};

/// Runs a line and writes its result, as the history shows it.
fn expectShown(session: *Session, line: []const u8, expected: []const u8) !void {
    const outcome = try session.run(line);
    var buffer: [48]u8 = undefined;
    var writer: std.Io.Writer = .fixed(&buffer);
    try number.write(&writer, outcome.value.value, outcome.value.target, session.angle);
    std.testing.expectEqualStrings(expected, writer.buffered()) catch |err| {
        std.debug.print("for {s}\n", .{line});
        return err;
    };
}

fn expectValue(session: *Session, line: []const u8, expected: f64) !void {
    const outcome = try session.run(line);
    try std.testing.expectApproxEqRel(expected, outcome.value.value.re, 1e-12);
}

test "precedence, brackets and powers" {
    var session: Session = .{};
    try expectValue(&session, "1 + 2 * 3", 7);
    try expectValue(&session, "(1 + 2) * 3 / 4", 2.25);
    try expectValue(&session, "2^3^2", 512);
    try expectValue(&session, "-2^2", -4);
    try expectValue(&session, "2 * -3", -6);
    try expectValue(&session, "1.5e3 + .5", 1500.5);
    try expectValue(&session, "10 - 4 - 3", 3);
    try expectValue(&session, "ans * 2", 6);
}

test "functions, constants and angles" {
    var session: Session = .{};
    try expectValue(&session, "sqrt(16) + abs(-2)", 6);
    try expectValue(&session, "cos(pi)", -1);
    try expectValue(&session, "ln(e^2)", 2);
    try expectValue(&session, "log(1000)", 3);
    _ = try session.run("deg");
    try expectValue(&session, "sin(30)", 0.5);
    try expectValue(&session, "atan(1)", 45);
    _ = try session.run("rad");
    try expectValue(&session, "atan(1) * 4", std.math.pi);
}

test "a sine or cosine that is 0 says 0, and a tangent there has no value" {
    var session: Session = .{};
    try expectShown(&session, "sin(pi)", "0");
    try expectShown(&session, "cos(pi / 2)", "0");
    try expectShown(&session, "sin(1e-20)", "1.000000e-20");
    try std.testing.expectError(error.DivisionByZero, session.run("tan(pi / 2)"));
    _ = try session.run("deg");
    for ([_][]const u8{ "sin(180)", "cos(90)", "cos(270)", "tan(180)", "sin(-360)", "sin(360000)" }) |line| try expectShown(&session, line, "0");
    try expectShown(&session, "tan(45)", "1");
    try std.testing.expectError(error.DivisionByZero, session.run("tan(90)"));
}

test "the complex domain answers what has no real result" {
    var session: Session = .{};
    try std.testing.expectError(error.NotReal, session.run("sqrt(-4)"));
    try std.testing.expectEqual(Domain.complex, (try session.run("cplx")).domain);
    try expectShown(&session, "sqrt(-4)", "2i");
    try expectShown(&session, "ln(-1)", "3.141592654i");
    try expectShown(&session, "(-4)^0.5", "2i");
    try expectShown(&session, "sqrt(4)", "2");
    try expectShown(&session, "floor(2.5)", "2");
    try expectShown(&session, "asin(2)", "1.570796327 + 1.316957897i");
    // A value with units stays real: complex values carry none.
    try std.testing.expectError(error.NotReal, session.run("sqrt(-4 m^2)"));
    _ = try session.run("deg");
    try expectShown(&session, "acos(2)", "-75.45612929i");
    try std.testing.expectEqual(Domain.real, (try session.run("real")).domain);
    try std.testing.expectError(error.NotReal, session.run("ln(-1)"));
}

test "variables and your own functions" {
    var session: Session = .{};
    try expectValue(&session, "r = 2", 2);
    try expectValue(&session, "pi * r^2", 4 * std.math.pi);
    try std.testing.expectEqualStrings("square", (try session.run("square(x) = x^2")).defined);
    try expectValue(&session, "square(12)", 144);
    try expectValue(&session, "square(r + 1)", 9);
    // A body may use a name defined later.
    _ = try session.run("area(x) = k * x");
    try std.testing.expectError(error.UnknownName, session.run("area(2)"));
    try expectValue(&session, "k = 3", 3);
    try expectValue(&session, "area(2)", 6);
    // Units in a body are checked when it runs.
    _ = try session.run("walk(x) = x + 1 km");
    try expectShown(&session, "walk(500 m)", "1500 m");
    try std.testing.expectError(error.Mismatch, session.run("walk(2)"));
}

test "complex numbers with i or j, in rectangular and polar form" {
    var session: Session = .{};
    try expectShown(&session, "(3 + 4i) * (1 - 2j)", "11 - 2i");
    try expectShown(&session, "abs(3+4i)", "5");
    try expectShown(&session, "4i^2", "-4");
    try expectShown(&session, "i^2", "-1");
    try expectShown(&session, "sqrt(-4 + 0i)", "2i");
    try expectShown(&session, "conj(ans)", "-2i");
    try expectShown(&session, "e^(i * pi)", "-1");
    try expectShown(&session, "re(3+4i) + im(3+4i)", "7");
    _ = try session.run("deg");
    try expectShown(&session, "polar(3+4i)", "5 ang 53.13010235");
    try expectShown(&session, "2 ang 90", "2i");
    try expectShown(&session, "arg(1 + i)", "45");
    try expectShown(&session, "polar(-2)", "2 ang 180");
    _ = try session.run("rad");
    try expectShown(&session, "polar(1 + i)", "1.414213562 ang 0.785398163");
    try std.testing.expectError(error.NotReal, session.run("sqrt(-4)"));
    try std.testing.expectError(error.NotPlain, session.run("floor(1 + i)"));
}

test "integers in four bases, bits and shifts" {
    var session: Session = .{};
    try expectShown(&session, "0xFF & 0x0F", "15");
    try expectShown(&session, "hex(144)", "0x90");
    try expectShown(&session, "bin(10)", "0b1010");
    try expectShown(&session, "oct(64)", "0o100");
    try expectShown(&session, "0b1010 | 0o5", "15");
    try expectShown(&session, "5 xor 3", "6");
    try expectShown(&session, "1 << 40", "1099511627776");
    try expectShown(&session, "-(1 << 52)", "-4503599627370496");
    try expectShown(&session, "~(1 << 40)", "-1099511627777");
    try expectShown(&session, "~5", "-6");
    try expectShown(&session, "1 << 2 + 1", "8");
    try expectShown(&session, "256 >> 2", "64");
    try expectShown(&session, "hex(-1 & 0xFFFF)", "0xFFFF");
    try expectShown(&session, "0x10 + 1", "17");
    try std.testing.expectError(error.NotWhole, session.run("hex(1.5)"));
    try std.testing.expectError(error.TooLarge, session.run("0xFFFFFFFFFFFFFFFFF"));
    try std.testing.expectError(error.TooLarge, session.run("0x20000000000000"));
    try std.testing.expectError(error.Shift, session.run("1 << -1"));
    try std.testing.expectError(error.Syntax, session.run("0xZZ"));
}

test "a width writes a number as a program stores it" {
    var session: Session = .{};
    try expectShown(&session, "hex(-1)", "-0x1");
    try expectShown(&session, "hex(-1, 32)", "0xFFFFFFFF");
    try expectValue(&session, "ans", 4294967295);
    try expectShown(&session, "bin(-6, 8)", "0b11111010");
    try expectShown(&session, "bin(5, 8)", "0b00000101");
    try expectShown(&session, "oct(8, 6)", "0o10");
    try expectShown(&session, "hex(255, 8)", "0xFF");
    try expectShown(&session, "hex(-128, 8)", "0x80");
    try expectShown(&session, "hex(-1, 53)", "0x1FFFFFFFFFFFFF");
    try std.testing.expectError(error.Fit, session.run("hex(300, 8)"));
    try std.testing.expectError(error.Fit, session.run("hex(-129, 8)"));
    try std.testing.expectError(error.Width, session.run("hex(-1, 64)"));
    try std.testing.expectError(error.Width, session.run("hex(1, 0)"));
    try std.testing.expectError(error.Syntax, session.run("sqrt(4, 2)"));
}

test "units convert, with prefixes, decimal and binary data and temperatures" {
    var session: Session = .{};
    try expectShown(&session, "32 MiB to KiB", "32768 KiB");
    try expectShown(&session, "2 MiB to MB", "2.097152 MB");
    try expectShown(&session, "1 GB to MiB", "953.6743164 MiB");
    try expectShown(&session, "8 bit", "1 B");
    try expectShown(&session, "5 km to mi", "3.106855961 mi");
    try expectShown(&session, "100 km/h to mi/h", "62.13711922 mi/h");
    try expectShown(&session, "2 km + 300 m", "2300 m");
    try expectShown(&session, "9.81 m/s^2 * 2 kg", "19.62 N");
    try expectShown(&session, "2 km^2 to m^2", "2000000 m^2");
    try expectShown(&session, "1 kWh to J", "3600000 J");
    try expectShown(&session, "60 / 1 min", "1 Hz");
    try expectShown(&session, "20 degC to degF", "68 degF");
    try expectShown(&session, "-40 degF to degC", "-40 degC");
    try expectShown(&session, "300 K to degC", "26.85 degC");
    try expectShown(&session, "20 degC", "20 degC");
    try expectShown(&session, "ans to K", "293.15 K");
    try expectShown(&session, "(1 + 2) m", "3 m");
    try expectShown(&session, "5 m * 2", "10 m");
    try expectShown(&session, "d = 5 km", "5000 m");
    try expectShown(&session, "d to ft", "16404.19948 ft");
    try std.testing.expectError(error.Mismatch, session.run("5 km to kg"));
    try std.testing.expectError(error.Mismatch, session.run("1 m + 1 s"));
    try std.testing.expectError(error.UnknownUnit, session.run("5 km to parsec"));
    try std.testing.expectError(error.Offset, session.run("20 degC + 5 degC"));
    try std.testing.expectError(error.Offset, session.run("2 degC/s"));
    try std.testing.expectError(error.UnitPower, session.run("sqrt(2 m)"));
    try std.testing.expectError(error.NotPlain, session.run("(1 + i) m"));
    try std.testing.expectError(error.Syntax, session.run("2 x"));
}

test "a unit has powers up to 127 both ways, and every way beyond is refused" {
    var session: Session = .{};
    try expectShown(&session, "1 m s^-127", "1 m/s^127");
    try expectShown(&session, "1 m/s^127", "1 m/s^127");
    try expectShown(&session, "1 m/s^-127", "1 m s^127");
    try expectShown(&session, "1 s^-127", "1 s^-127");
    for ([_][]const u8{
        "1 s^-128",          "1 m s^-128",  "1 m/s^-128",       "1 m/s^128",     "1 m^128",     "1 N^64",
        "1 m s^-127 s^-1",   "1 m/s^127/s", "1 m s^-127 / 1 s", "1 m s^-127 Hz", "(1 s^-2)^64", "(1 s^2)^-64",
        "1 m^-999999999999", "1 Hz^-32769",
    }) |line| {
        errdefer std.debug.print("{s}\n", .{line});
        try std.testing.expectError(error.UnitPower, session.run(line));
    }
}

test "a plot line gives its body and ranges" {
    var session: Session = .{};
    const plot = (try session.run("plot(square(x))")).plot;
    try std.testing.expectEqualStrings("square(x)", plot.body);
    try std.testing.expectEqual(default_range, plot.x);
    const ranged = (try session.run("plot(sin(x), -pi, pi, -1, 1)")).plot;
    try std.testing.expectApproxEqRel(std.math.pi, ranged.x[1], 1e-12);
    try std.testing.expectEqual([2]f64{ -1, 1 }, ranged.y.?);
    try std.testing.expectError(error.Range, session.run("plot(x, 2, 1)"));
    try std.testing.expectError(error.Syntax, session.run("plot(x, 2)"));
    try std.testing.expectError(error.Syntax, session.run("plot(x +)"));
    try std.testing.expectError(error.Syntax, session.run("1 + plot(x)"));
    try std.testing.expectError(error.BuiltIn, session.run("plot = 2"));
    _ = try session.run("square(x) = x^2");
    try std.testing.expectEqual(9, (try session.evaluateAt("square(x)", -3)).re);
}

test "mistakes are named, not guessed" {
    var session: Session = .{};
    const cases = [_]struct { []const u8, Error }{
        .{ "1 / 0", error.DivisionByZero },
        .{ "1 +", error.Syntax },
        .{ "(1 + 2", error.Syntax },
        .{ "2 3", error.Syntax },
        .{ "q + 1", error.UnknownName },
        .{ "sqrt(-1)", error.NotReal },
        .{ "(-8)^(1/3)", error.NotReal },
        .{ "2^2000", error.Overflow },
        .{ "-(2^2000)", error.Overflow },
        .{ "1e300 m to pm", error.Overflow },
        .{ "plot(x, 1e15, 1e15 + 1e-3)", error.Range },
        .{ "plot(x, -1e308, 1e308)", error.Range },
        .{ "pi = 3", error.BuiltIn },
        .{ "i = 3", error.BuiltIn },
        .{ "f(x) = x +", error.Syntax },
        .{ "", error.Syntax },
    };
    for (cases) |case| try std.testing.expectError(case[1], session.run(case[0]));
    _ = try session.run("loop(x) = loop(x)");
    try std.testing.expectError(error.TooDeep, session.run("loop(1)"));
}

test "random lines never crash" {
    var prng: std.Random.DefaultPrng = .init(0xca1c);
    const random = prng.random();
    const pieces = [_][]const u8{
        "1",   "2.5", "pi",    "x",    "f",     "(", ")",    "+",      "-",    "*",   "/",  "^",  "=", "sqrt", "sin",
        "e",   " ",   "9e9",   "ans",  "0",     "i", "km",   "MiB",    " to ", "m",   "<<", ">>", "&", "|",    "~",
        "0xF", "xor", " ang ", "degC", "plot(", ",", "hex(", "polar(", "s^2",  "deg",
    };
    var session: Session = .{};
    var line: [48]u8 = undefined;
    for (0..30000) |round| {
        if (round == 15000) session.domain = .complex;
        var length: usize = 0;
        for (0..random.uintLessThan(usize, 12)) |_| {
            const piece = pieces[random.uintLessThan(usize, pieces.len)];
            if (length + piece.len > line.len) break;
            @memcpy(line[length..][0..piece.len], piece);
            length += piece.len;
        }
        _ = session.run(line[0..length]) catch continue;
    }
}
