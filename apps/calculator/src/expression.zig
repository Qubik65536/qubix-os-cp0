//! Calculator expressions: numbers, + - * / ^, brackets, functions and names. A line can also
//! store a variable (`r = 2`), define a function (`square(x) = x^2`) or switch the angle unit
//! (`deg` or `rad`).

const std = @import("std");

pub const Error = error{ Syntax, UnknownName, DivisionByZero, NotReal, TooDeep, Full, BuiltIn, TooLong };

/// What to show for an error.
pub fn describe(err: Error) []const u8 {
    return switch (err) {
        error.Syntax => "not an expression",
        error.UnknownName => "unknown name",
        error.DivisionByZero => "division by zero",
        error.NotReal => "no real result",
        error.TooDeep => "nested too deeply",
        error.Full => "no room for more names",
        error.BuiltIn => "that name is built in",
        error.TooLong => "too long",
    };
}

pub const Angle = enum { radians, degrees };

const max_name = 12;
const max_body = 64;
/// How deep brackets and calls may nest, so that a function that calls itself stops.
const max_depth = 32;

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

const Variable = struct { name: Name, value: f64 };
const Function = struct { name: Name, parameter: Name, body: [max_body]u8, body_len: u8 };

fn toRadians(value: f64, angle: Angle) f64 {
    return if (angle == .degrees) value * std.math.pi / 180 else value;
}

fn fromRadians(value: f64, angle: Angle) f64 {
    return if (angle == .degrees) value * 180 / std.math.pi else value;
}

/// The functions that come with the calculator. Each takes one argument.
fn builtIn(name: []const u8, x: f64, angle: Angle) Error!?f64 {
    const eql = std.mem.eql;
    if (eql(u8, name, "sqrt")) return if (x < 0) error.NotReal else @sqrt(x);
    if (eql(u8, name, "abs")) return @abs(x);
    if (eql(u8, name, "sin")) return @sin(toRadians(x, angle));
    if (eql(u8, name, "cos")) return @cos(toRadians(x, angle));
    if (eql(u8, name, "tan")) return @tan(toRadians(x, angle));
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

fn constant(name: []const u8) ?f64 {
    if (std.mem.eql(u8, name, "pi")) return std.math.pi;
    if (std.mem.eql(u8, name, "e")) return std.math.e;
    return null;
}

fn isBuiltIn(name: []const u8) bool {
    return constant(name) != null or (builtIn(name, 1, .radians) catch null) != null or std.mem.eql(u8, name, "ans");
}

fn isNameStart(character: u8) bool {
    return std.ascii.isAlphabetic(character) or character == '_';
}

fn isNamePart(character: u8) bool {
    return std.ascii.isAlphanumeric(character) or character == '_';
}

/// The result of a line.
pub const Outcome = union(enum) {
    value: f64,
    /// A function was defined; its name.
    defined: []const u8,
    angle: Angle,
};

pub const Session = struct {
    variables: [16]Variable = undefined,
    variable_count: usize = 0,
    functions: [8]Function = undefined,
    function_count: usize = 0,
    angle: Angle = .radians,
    /// The last result, as `ans`.
    answer: f64 = 0,

    fn variable(self: *const Session, name: []const u8) ?f64 {
        for (self.variables[0..self.variable_count]) |*entry| if (std.mem.eql(u8, entry.name.slice(), name)) return entry.value;
        return null;
    }

    fn function(self: *const Session, name: []const u8) ?*const Function {
        for (self.functions[0..self.function_count]) |*entry| if (std.mem.eql(u8, entry.name.slice(), name)) return entry;
        return null;
    }

    fn store(self: *Session, name: []const u8, value: f64) Error!void {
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

    pub fn evaluate(self: *const Session, text: []const u8) Error!f64 {
        var parser: Parser = .{ .session = self, .text = text };
        const value = try parser.expression();
        parser.skipSpace();
        if (parser.at != text.len) return error.Syntax;
        if (std.math.isNan(value)) return error.NotReal;
        return value;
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
        if (std.mem.indexOfScalar(u8, text, '=')) |equals| {
            const left = std.mem.trim(u8, text[0..equals], " ");
            const right = std.mem.trim(u8, text[equals + 1 ..], " ");
            var cursor: Parser = .{ .session = self, .text = left };
            const name = cursor.name() orelse return error.Syntax;
            if (isBuiltIn(name)) return error.BuiltIn;
            cursor.skipSpace();
            if (cursor.at == left.len) {
                const value = try self.evaluate(right);
                try self.store(name, value);
                self.answer = value;
                return .{ .value = value };
            }
            if (!cursor.take('(')) return error.Syntax;
            const parameter = cursor.name() orelse return error.Syntax;
            if (!cursor.take(')')) return error.Syntax;
            cursor.skipSpace();
            if (cursor.at != left.len or right.len == 0) return error.Syntax;
            // The body must at least be an expression; its names may come later.
            var check: Parser = .{ .session = self, .text = right, .local = .{ .name = parameter, .value = 1 }, .checking = true };
            _ = check.expression() catch |err| if (err == error.Syntax) return err;
            check.skipSpace();
            if (check.at != right.len) return error.Syntax;
            try self.define(name, parameter, right);
            return .{ .defined = self.function(name).?.name.slice() };
        }
        const value = try self.evaluate(text);
        self.answer = value;
        return .{ .value = value };
    }
};

const Parser = struct {
    session: *const Session,
    text: []const u8,
    at: usize = 0,
    depth: u8 = 0,
    /// The parameter of a function while its body is evaluated.
    local: ?struct { name: []const u8, value: f64 } = null,
    /// Only the shape is checked: unknown names count as 1.
    checking: bool = false,

    fn skipSpace(self: *Parser) void {
        while (self.at < self.text.len and self.text[self.at] == ' ') self.at += 1;
    }

    fn take(self: *Parser, character: u8) bool {
        self.skipSpace();
        if (self.at < self.text.len and self.text[self.at] == character) {
            self.at += 1;
            return true;
        }
        return false;
    }

    fn name(self: *Parser) ?[]const u8 {
        self.skipSpace();
        if (self.at >= self.text.len or !isNameStart(self.text[self.at])) return null;
        const start = self.at;
        while (self.at < self.text.len and isNamePart(self.text[self.at])) self.at += 1;
        return self.text[start..self.at];
    }

    fn deeper(self: *Parser) Error!void {
        self.depth += 1;
        if (self.depth > max_depth) return error.TooDeep;
    }

    /// Sums and differences, from left to right.
    fn expression(self: *Parser) Error!f64 {
        var value = try self.term();
        while (true) {
            if (self.take('+')) value += try self.term() else if (self.take('-')) value -= try self.term() else return value;
        }
    }

    /// Products and quotients, from left to right.
    fn term(self: *Parser) Error!f64 {
        var value = try self.unary();
        while (true) {
            if (self.take('*')) {
                value *= try self.unary();
            } else if (self.take('/')) {
                const divisor = try self.unary();
                if (divisor == 0 and !self.checking) return error.DivisionByZero;
                value = if (divisor == 0) 1 else value / divisor;
            } else return value;
        }
    }

    /// A minus sign binds more loosely than a power, so -2^2 is -4.
    fn unary(self: *Parser) Error!f64 {
        if (self.take('-')) return -(try self.unary());
        if (self.take('+')) return self.unary();
        return self.power();
    }

    /// Powers, from right to left: 2^3^2 is 2^9.
    fn power(self: *Parser) Error!f64 {
        const base = try self.primary();
        if (!self.take('^')) return base;
        try self.deeper();
        defer self.depth -= 1;
        const exponent = try self.unary();
        const value = std.math.pow(f64, base, exponent);
        if (std.math.isNan(value) and !self.checking) return error.NotReal;
        return value;
    }

    fn number(self: *Parser) Error!f64 {
        const start = self.at;
        while (self.at < self.text.len and (std.ascii.isDigit(self.text[self.at]) or self.text[self.at] == '.')) self.at += 1;
        // An exponent, as in 1.5e3.
        if (self.at + 1 < self.text.len and (self.text[self.at] == 'e' or self.text[self.at] == 'E')) {
            var end = self.at + 1;
            if (self.text[end] == '-' or self.text[end] == '+') end += 1;
            if (end < self.text.len and std.ascii.isDigit(self.text[end])) {
                self.at = end;
                while (self.at < self.text.len and std.ascii.isDigit(self.text[self.at])) self.at += 1;
            }
        }
        return std.fmt.parseFloat(f64, self.text[start..self.at]) catch error.Syntax;
    }

    fn call(self: *Parser, called: []const u8) Error!f64 {
        try self.deeper();
        defer self.depth -= 1;
        const argument = try self.expression();
        if (!self.take(')')) return error.Syntax;
        if (try builtIn(called, argument, self.session.angle)) |value| return value;
        const function = self.session.function(called) orelse return if (self.checking) 1 else error.UnknownName;
        if (self.checking) return 1;
        var body: Parser = .{
            .session = self.session,
            .text = function.body[0..function.body_len],
            .depth = self.depth,
            .local = .{ .name = function.parameter.slice(), .value = argument },
        };
        const value = try body.expression();
        body.skipSpace();
        if (body.at != body.text.len) return error.Syntax;
        return value;
    }

    fn primary(self: *Parser) Error!f64 {
        self.skipSpace();
        if (self.at >= self.text.len) return error.Syntax;
        const character = self.text[self.at];
        if (std.ascii.isDigit(character) or character == '.') return self.number();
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
        return if (self.checking) 1 else error.UnknownName;
    }
};

/// Writes a result with up to ten significant digits, and in scientific notation when it is
/// very large or very small.
pub fn format(value: f64, buffer: *[32]u8) []const u8 {
    if (std.math.isInf(value)) return if (value > 0) "too large" else "too small";
    const plain = if (value == 0) 0 else value; // no -0
    const size = @abs(plain);
    if (size != 0 and (size >= 1e12 or size < 1e-6)) {
        return std.fmt.bufPrint(buffer, "{e:.6}", .{plain}) catch unreachable;
    }
    const whole_digits: usize = if (size < 1) 1 else @as(usize, @intFromFloat(@floor(@log10(size)))) + 1;
    const decimals = 10 -| whole_digits;
    var text: []const u8 = std.fmt.bufPrint(buffer, "{d:.[1]}", .{ plain, decimals }) catch unreachable;
    if (std.mem.indexOfScalar(u8, text, '.') != null) {
        text = std.mem.trimEnd(u8, text, "0");
        text = std.mem.trimEnd(u8, text, ".");
    }
    if (std.mem.eql(u8, text, "-0")) return "0";
    return text;
}

fn expectValue(session: *Session, line: []const u8, expected: f64) !void {
    const outcome = try session.run(line);
    try std.testing.expectApproxEqRel(expected, outcome.value, 1e-12);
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
        .{ "pi = 3", error.BuiltIn },
        .{ "f(x) = x +", error.Syntax },
        .{ "", error.Syntax },
    };
    for (cases) |case| try std.testing.expectError(case[1], session.run(case[0]));
    _ = try session.run("loop(x) = loop(x)");
    try std.testing.expectError(error.TooDeep, session.run("loop(1)"));
}

test "results are written plainly" {
    var buffer: [32]u8 = undefined;
    try std.testing.expectEqualStrings("144", format(144, &buffer));
    try std.testing.expectEqualStrings("0.3", format(0.1 + 0.2, &buffer));
    try std.testing.expectEqualStrings("2.25", format(2.25, &buffer));
    try std.testing.expectEqualStrings("-4", format(-4, &buffer));
    try std.testing.expectEqualStrings("0", format(-0.0, &buffer));
    try std.testing.expectEqualStrings("3.141592654", format(std.math.pi, &buffer));
    try std.testing.expectEqualStrings("1.000000e12", format(1e12, &buffer));
    try std.testing.expectEqualStrings("too large", format(std.math.inf(f64), &buffer));
}

test "random lines never crash" {
    var prng: std.Random.DefaultPrng = .init(0xca1c);
    const random = prng.random();
    const pieces = [_][]const u8{ "1", "2.5", "pi", "x", "f", "(", ")", "+", "-", "*", "/", "^", "=", "sqrt", "sin", "e", " ", "9e9", "ans", "0" };
    var session: Session = .{};
    var line: [40]u8 = undefined;
    for (0..20000) |_| {
        var length: usize = 0;
        for (0..random.uintLessThan(usize, 10)) |_| {
            const piece = pieces[random.uintLessThan(usize, pieces.len)];
            if (length + piece.len > line.len) break;
            @memcpy(line[length..][0..piece.len], piece);
            length += piece.len;
        }
        _ = session.run(line[0..length]) catch continue;
    }
}
