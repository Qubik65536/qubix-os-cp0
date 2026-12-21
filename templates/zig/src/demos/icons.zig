//! Icons: the kit's 24 by 24 icons, one at a time at its real size.

const std = @import("std");
const kit = @import("kit");
const Demo = @import("../demo.zig").Demo;
const Reply = @import("../demo.zig").Reply;

const all = std.enums.values(kit.Icon);

const Icons = struct {
    shown: usize = 0,

    pub fn handleKey(self: *Icons, event: kit.KeyEvent) Reply {
        if (!event.down) return .stay;
        if (event.is(.esc)) return .leave;
        if (kit.nav(event)) |to| switch (to) {
            .left, .up => self.shown = (self.shown + all.len - 1) % all.len,
            .right, .down => self.shown = (self.shown + 1) % all.len,
            else => {},
        };
        return .stay;
    }

    pub fn view(self: *const Icons, ui: *kit.Ui) void {
        ui.hints(&.{
            .{ .key = "z/c", .action = "browse" },
            .{ .key = "esc", .action = "back" },
        });
        const icon = all[self.shown];
        // Centred on the screen, not scaled: icons are drawn pixel for pixel. The space above
        // and the names below share the room, so the icon stays in the middle.
        ui.add(ui.column().grow().alignment(.center).children(.{
            ui.spacer(),
            ui.icon(icon).color(.icon),
            ui.column().grow().alignment(.center).paddingTop(.medium).gap(.small).children(.{
                ui.text(@tagName(icon)).color(.name),
                ui.textf("{d} of {d}", .{ self.shown + 1, all.len }),
            }),
        }));
    }
};

pub const demo = Demo.of(Icons, .{
    .info = .{
        .name = "Icons",
        .category = .style,
        .kind = .component,
        .api = &.{ "ui.icon", "Icon" },
        .terms = &.{ "icon.draw", "kit/assets/icons", "icon.txt" },
        .use = "Icons are text files where # is a pixel, like your app's icon.txt. The kit's are in kit/assets/icons.",
        .keys = "Z/C browses every icon.",
        .result = "Each icon is centred at 24 by 24 and drawn in the icon role.",
    },
    .file = "icons",
});
