//! Arithmetic: a tiny calculator. Type an expression, Enter evaluates it.

const std = @import("std");
const kit = @import("kit");
const Demo = @import("../demo.zig").Demo;
const Reply = @import("../demo.zig").Reply;

const Parser = struct {
    text: []const u8,
    at: usize = 0,

    fn peek(self: *Parser) ?u8 {
        while (self.at < self.text.len and self.text[self.at] == ' ') self.at += 1;
        return if (self.at < self.text.len) self.text[self.at] else null;
    }

    /// sum = product (("+" | "-") product)*
    fn sum(self: *Parser) error{Invalid}!f64 {
        var value = try self.product();
        while (self.peek()) |next| {
            if (next != '+' and next != '-') break;
            self.at += 1;
            const right = try self.product();
            value = if (next == '+') value + right else value - right;
        }
        return value;
    }

    /// product = factor (("*" | "/") factor)*
    fn product(self: *Parser) error{Invalid}!f64 {
        var value = try self.factor();
        while (self.peek()) |next| {
            if (next != '*' and next != '/') break;
            self.at += 1;
            const right = try self.factor();
            if (next == '/' and right == 0) return error.Invalid;
            value = if (next == '*') value * right else value / right;
        }
        return value;
    }

    /// factor = number | "-" factor | "(" sum ")"
    fn factor(self: *Parser) error{Invalid}!f64 {
        const next = self.peek() orelse return error.Invalid;
        if (next == '-') {
            self.at += 1;
            return -(try self.factor());
        }
        if (next == '(') {
            self.at += 1;
            const value = try self.sum();
            if (self.peek() != ')') return error.Invalid;
            self.at += 1;
            return value;
        }
        const start = self.at;
        while (self.at < self.text.len and (std.ascii.isDigit(self.text[self.at]) or self.text[self.at] == '.')) self.at += 1;
        return std.fmt.parseFloat(f64, self.text[start..self.at]) catch error.Invalid;
    }
};

fn evaluate(text: []const u8) ?f64 {
    var parser: Parser = .{ .text = text };
    const value = parser.sum() catch return null;
    return if (parser.peek() == null) value else null;
}

const Arithmetic = struct {
    line: kit.TextField = .init(28),
    answer: [40]u8 = undefined,
    answer_length: usize = 0,

    pub fn handleKey(self: *Arithmetic, event: kit.KeyEvent) Reply {
        if (!event.down) return .stay;
        if (event.is(.esc)) return .leave;
        if (event.is(.enter)) {
            const result = if (evaluate(self.line.text())) |value|
                std.fmt.bufPrint(&self.answer, "= {d}", .{value})
            else
                std.fmt.bufPrint(&self.answer, "? not an expression", .{});
            self.answer_length = (result catch unreachable).len;
            return .stay;
        }
        // The line takes characters, even with Alt, Space and Backspace, and nothing else.
        if ((event.key == .character and !event.ctrl) or event.is(.space) or event.is(.backspace)) {
            var plain = event;
            plain.alt = false;
            _ = self.line.handleKey(plain);
        }
        return .stay;
    }

    pub fn view(self: *const Arithmetic, ui: *kit.Ui) void {
        ui.hints(&.{
            .{ .key = "ent", .action = "evaluate" },
            .{ .key = "bksp", .action = "delete" },
            .{ .key = "esc", .action = "back" },
        });
        ui.add(.{
            ui.input(&self.line, ">"),
            ui.column().padding(.small).gap(.large).children(.{
                ui.text(self.answer[0..self.answer_length]).color(.highlight),
                ui.text("Try (1 + 2) * 3 / 4, then 1 / 0.").wrap(),
            }),
        });
    }
};

test "the calculator follows precedence and refuses nonsense" {
    try std.testing.expectEqual(@as(?f64, 2.25), evaluate("(1 + 2) * 3 / 4"));
    try std.testing.expectEqual(@as(?f64, -3), evaluate("-(1+2)"));
    for ([_][]const u8{ "", "1 +", "1 / 0", "(2", "2)", "abc" }) |text| try std.testing.expectEqual(@as(?f64, null), evaluate(text));
}

pub const demo = Demo.of(Arithmetic, .{
    .info = .{
        .name = "Arithmetic",
        .category = .recipes,
        .kind = .recipe,
        .api = &.{ "TextField", "ui.input" },
        .terms = &.{ "calculator", "parser", "expression", "repl" },
        .use = "A line editor and a small parser: a starting point for a calculator.",
        .keys = "Type (1 + 2) * 3 / 4 and press Enter. Then try 1 / 0.",
        .result = "Precedence and brackets work. Invalid input is refused, not guessed.",
    },
    .file = "arithmetic",
});
