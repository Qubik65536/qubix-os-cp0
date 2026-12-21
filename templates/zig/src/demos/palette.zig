//! Palette: the colour roles of a theme. Apps ask for a role, never for a colour.

const std = @import("std");
const kit = @import("kit");
const Demo = @import("../demo.zig").Demo;
const Reply = @import("../demo.zig").Reply;

const themes = [_]kit.BuiltInTheme{ .default, .orange };
/// The roles in two columns.
const per_column = 5;

/// The roles: every colour field of a theme that the C interface has too, so that the four
/// languages show the same ten. The disabled role joins them with the shared bindings.
const roles = list: {
    var names: []const []const u8 = &.{};
    for (std.meta.fieldNames(kit.Theme)) |field| {
        if (@FieldType(kit.Theme, field) == kit.Color and !std.mem.eql(u8, field, "disabled")) names = names ++ .{field};
    }
    break :list names;
};

fn colorOf(theme: *const kit.Theme, index: usize) kit.Color {
    inline for (roles, 0..) |field, at| if (at == index) return @field(theme, field);
    unreachable;
}

/// A colour of the theme on show, which need not be the theme of the screen.
fn drawSwatch(color: kit.Color, canvas: *kit.Canvas, rect: kit.Rect, _: *const kit.Theme) void {
    canvas.fill(rect, color);
}

const Palette = struct {
    theme: usize = 0,
    role: usize = 0,

    pub fn handleKey(self: *Palette, event: kit.KeyEvent) Reply {
        if (!event.down) return .stay;
        if (event.is(.esc)) return .leave;
        if (kit.nav(event)) |to| switch (to) {
            .left, .right => self.theme = (self.theme + 1) % themes.len,
            .up => self.role = (self.role + roles.len - 1) % roles.len,
            .down => self.role = (self.role + 1) % roles.len,
            else => {},
        };
        return .stay;
    }

    pub fn view(self: *const Palette, ui: *kit.Ui) void {
        ui.hints(&.{
            .{ .key = "f/x", .action = "role" },
            .{ .key = "z/c", .action = "theme" },
            .{ .key = "esc", .action = "back" },
        });
        const shown = themes[self.theme].load();
        const columns = ui.row().gap(.large);
        var column = ui.column();
        for (roles, 0..) |name, index| {
            if (index % per_column == 0) {
                column = ui.column().grow().gap(.small);
                _ = columns.child(column);
            }
            const chosen = index == self.role;
            // A swatch as high as a compact control, framed in the colour of the screen.
            const swatch = ui.box().size(kit.ui.compact_height, kit.ui.compact_height).border(if (chosen) .highlight else .main).padding(.px(1))
                .child(ui.paint(colorOf(&shown, index), drawSwatch).grow());
            _ = column.child(ui.row().alignment(.center).gap(.small).children(.{
                swatch,
                ui.text(name).color(if (chosen) .highlight else .name),
            }));
        }
        const color = colorOf(&shown, self.role);
        ui.add(ui.column().grow().paddingX(.tiny).children(.{
            columns,
            ui.spacer(),
            ui.textf("{t}  {s} = #{X:0>2}{X:0>2}{X:0>2}", .{ themes[self.theme], roles[self.role], color.r, color.g, color.b }).paddingX(.small),
        }));
    }
};

pub const demo = Demo.of(Palette, .{
    .info = .{
        .name = "Palette",
        .category = .style,
        .kind = .helper,
        .api = &.{ "Theme", "BuiltInTheme", "Role" },
        .terms = &.{ "colour role", "color", "theme.main", "highlight" },
        .use = "Ask for a role such as main or highlight. The theme picks the colour.",
        .keys = "F/X selects a role. Z/C switches the default and orange themes.",
        .result = "The same role has another colour in each theme. The code stays.",
    },
    .file = "palette",
});
