//! Key hints: the keys of a screen and what they do, at the bottom.

const kit = @import("kit");
const Demo = @import("../demo.zig").Demo;
const Reply = @import("../demo.zig").Reply;

const Screen = struct { name: []const u8, hints: []const kit.widgets.Hint, pages: ?kit.widgets.PageIndicator = null };

/// The hint bars of three screens, to compare.
const screens = [_]Screen{
    .{ .name = "Home", .hints = &.{
        .{ .key = "ent", .action = "open" },
        .{ .key = "fxzc", .action = "move" },
        .{ .key = "spc", .action = "find" },
    }, .pages = .{ .count = 2, .current = 0 } },
    .{ .name = "Search", .hints = &.{
        .{ .key = "ent", .action = "open" },
        .{ .key = "esc", .action = "back" },
    } },
    .{ .name = "An app", .hints = &.{
        .{ .key = "ent", .action = "act" },
        .{ .key = "f/x", .action = "state" },
        .{ .key = "fn+h", .action = "help" },
    } },
};

const KeyHints = struct {
    shown: kit.TabsState = .{},

    pub fn handleKey(self: *KeyHints, event: kit.KeyEvent) Reply {
        if (event.down and event.is(.esc)) return .leave;
        _ = self.shown.handleKey(event, screens.len);
        return .stay;
    }

    pub fn view(self: *const KeyHints, ui: *kit.Ui) void {
        const screen = screens[self.shown.selected];
        ui.hints(screen.hints);
        if (screen.pages) |pages| ui.pages(pages.count, pages.current);
        ui.add(.{
            ui.column().padding(.small).gap(.medium).children(.{
                ui.textf("{s}  {d} of {d}", .{ screen.name, self.shown.selected + 1, screens.len }).color(.highlight),
                ui.text("Z/C compares screens. Each bar is a hint bar with its own keys. Esc goes back.").wrap().color(.name),
            }),
            ui.spacer(),
            ui.text("live demo: hint bar  v").color(.highlight).padding(.small),
        });
    }
};

pub const demo = Demo.of(KeyHints, .{
    .info = .{
        .name = "Key hints",
        .category = .widgets,
        .kind = .component,
        .api = &.{ "ui.hints", "drawHintBar", "Hint" },
        .terms = &.{"hint bar"},
        .use = "The keys a screen answers to, so nobody has to remember them.",
        .keys = "Z/C switches between Home, Search and an app.",
        .result = "Short key names in badges, actions beside them, page dots at the right end.",
    },
    .file = "key_hints",
});
