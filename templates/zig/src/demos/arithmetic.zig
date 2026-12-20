//! Arithmetic: a tiny calculator. Type an expression, Enter evaluates it.

const std = @import("std");
const kit = @import("kit");
const Demo = @import("../demo.zig").Demo;
const Reply = @import("../demo.zig").Reply;
const ui = @import("../ui.zig");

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

var line: [28]u8 = undefined;
var length: usize = 0;
var answer: [40]u8 = undefined;
var answer_length: usize = 0;

fn handleKey(event: kit.KeyEvent) Reply {
    if (!event.down) return .stay;
    switch (event.key) {
        .character => |character| if (length < line.len and !event.ctrl) {
            line[length] = character;
            length += 1;
        },
        .named => |named| switch (named) {
            .esc => return .leave,
            .space => if (length < line.len) {
                line[length] = ' ';
                length += 1;
            },
            .backspace => length -|= 1,
            .enter => {
                const result = if (evaluate(line[0..length])) |value|
                    std.fmt.bufPrint(&answer, "= {d}", .{value})
                else
                    std.fmt.bufPrint(&answer, "? not an expression", .{});
                answer_length = (result catch unreachable).len;
            },
            else => {},
        },
    }
    return .stay;
}

fn render(canvas: *kit.Canvas, context: kit.Context) void {
    const theme = context.theme;
    kit.widgets.drawTextField(canvas, theme, .{ .x = 4, .y = 22, .w = 312, .h = 23 }, ">", line[0..length]);
    kit.mono.draw(canvas, ui.left, 56, answer[0..answer_length], theme.highlight);
    _ = ui.paragraph(canvas, 80, "Try (1 + 2) * 3 / 4, then 1 / 0.", theme.text);
    kit.widgets.drawTitleBar(canvas, theme, "arithmetic", context.status);
    kit.widgets.drawHintBar(canvas, theme, &.{
        .{ .key = "ent", .action = "evaluate" },
        .{ .key = "bksp", .action = "delete" },
        .{ .key = "esc", .action = "back" },
    }, null);
}

test "the calculator follows precedence and refuses nonsense" {
    try std.testing.expectEqual(@as(?f64, 2.25), evaluate("(1 + 2) * 3 / 4"));
    try std.testing.expectEqual(@as(?f64, -3), evaluate("-(1+2)"));
    for ([_][]const u8{ "", "1 +", "1 / 0", "(2", "2)", "abc" }) |text| try std.testing.expectEqual(@as(?f64, null), evaluate(text));
}

pub const demo: Demo = .{
    .info = .{
        .name = "Arithmetic",
        .category = .recipes,
        .terms = &.{ "calculator", "parser", "expression", "repl" },
        .use = "A line editor and a small parser: a starting point for a calculator.",
        .keys = "Type (1 + 2) * 3 / 4 and press Enter. Then try 1 / 0.",
        .result = "Precedence and brackets work. Invalid input is refused, not guessed.",
    },
    .file = "arithmetic",
    .handleKey = handleKey,
    .render = render,
};
