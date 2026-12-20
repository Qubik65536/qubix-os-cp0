//! Form: two fields and a save, with validation that keeps the last good value.

const std = @import("std");
const kit = @import("kit");
const Demo = @import("../demo.zig").Demo;
const Reply = @import("../demo.zig").Reply;
const ui = @import("../ui.zig");

const Field = enum { name, quantity, save };

var name: [16]u8 = "Washers".* ++ @as([9]u8, @splat(0));
var name_length: usize = 7;
var quantity: [5]u8 = "12".* ++ @as([3]u8, @splat(0));
var quantity_length: usize = 2;
var focus: Field = .name;
var saved: u32 = 12;
var message: []const u8 = "";

fn save() void {
    const value = std.fmt.parseInt(u32, quantity[0..quantity_length], 10) catch {
        message = "Quantity must be a whole number. Kept the last one.";
        return;
    };
    if (name_length == 0) {
        message = "A part needs a name.";
        return;
    }
    saved = value;
    message = "Saved.";
}

fn handleKey(event: kit.KeyEvent) Reply {
    if (!event.down) return .stay;
    if (event.is(.esc)) return .leave;
    if (event.is(.tab) or event.is(.down)) {
        focus = @fromBackingInt(@intCast((@backingInt(focus) + 1) % 3));
        return .stay;
    }
    if (event.is(.up)) {
        focus = @fromBackingInt(@intCast((@as(u8, @backingInt(focus)) + 2) % 3));
        return .stay;
    }
    if (event.is(.enter)) {
        if (focus == .save) save() else focus = @fromBackingInt(@intCast(@backingInt(focus) + 1));
        return .stay;
    }
    switch (focus) {
        .name => edit(&name, &name_length, event),
        .quantity => edit(&quantity, &quantity_length, event),
        .save => {},
    }
    message = "";
    return .stay;
}

fn edit(text: []u8, length: *usize, event: kit.KeyEvent) void {
    switch (event.key) {
        .character => |character| if (length.* < text.len and !event.ctrl) {
            text[length.*] = character;
            length.* += 1;
        },
        .named => |named| if (named == .backspace) {
            length.* -|= 1;
        },
    }
}

fn render(canvas: *kit.Canvas, context: kit.Context) void {
    const theme = context.theme;
    kit.mono.draw(canvas, ui.left, 26, "Part", if (focus == .name) theme.highlight else theme.text);
    if (focus == .name) kit.widgets.drawTextField(canvas, theme, .{ .x = 70, .y = 21, .w = 246, .h = 20 }, ">", name[0..name_length]) else kit.mono.draw(canvas, 86, 26, name[0..name_length], theme.name);
    kit.mono.draw(canvas, ui.left, 52, "Quantity", if (focus == .quantity) theme.highlight else theme.text);
    if (focus == .quantity) kit.widgets.drawTextField(canvas, theme, .{ .x = 86, .y = 47, .w = 230, .h = 20 }, ">", quantity[0..quantity_length]) else kit.mono.draw(canvas, 102, 52, quantity[0..quantity_length], theme.name);
    kit.widgets.drawListItem(canvas, theme, .{ .x = 4, .y = 74, .w = 312, .h = 24 }, null, "Save", focus == .save);
    var buffer: [32]u8 = undefined;
    kit.mono.draw(canvas, ui.left, 106, std.fmt.bufPrint(&buffer, "stored: {d}", .{saved}) catch unreachable, theme.text);
    _ = ui.paragraph(canvas, 122, message, theme.name);
    kit.widgets.drawTitleBar(canvas, theme, "form", context.status);
    kit.widgets.drawHintBar(canvas, theme, &.{
        .{ .key = "tab", .action = "field" },
        .{ .key = "ent", .action = "next or save" },
        .{ .key = "esc", .action = "back" },
    }, null);
}

pub const demo: Demo = .{
    .info = .{
        .name = "Form",
        .category = .recipes,
        .terms = &.{ "validation", "fields", "tab", "save" },
        .use = "Several fields, Tab between them, and checks before saving.",
        .keys = "Tab to Quantity, type x, then Save with Enter. Fix it and save again.",
        .result = "An invalid quantity is refused and the stored value stays.",
    },
    .file = "form",
    .handleKey = handleKey,
    .render = render,
};
