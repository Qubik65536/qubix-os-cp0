//! Key hints: the keys of a screen and what they do, at the bottom, and the help that lists them all.

const kit = @import("kit");
const Demo = @import("../demo.zig").Demo;
const Reply = @import("../demo.zig").Reply;

/// `others` are the keys without a hint, which only the help lists.
const Screen = struct { name: []const u8, hints: []const kit.widgets.Hint, others: []const kit.widgets.Hint, pages: ?kit.widgets.PageIndicator = null };

/// The keys of three screens, to compare.
const screens = [_]Screen{
    .{ .name = "Home", .hints = &.{
        .{ .key = "Ent", .action = "Open" },
        .{ .key = "FXZC", .action = "Move" },
        .{ .key = "Spc", .action = "Find" },
    }, .others = &.{
        .{ .key = "1-6", .action = "Open a Tile" },
        .{ .key = "D", .action = "Quick Controls" },
    }, .pages = .{ .count = 2, .current = 0 } },
    .{ .name = "Search", .hints = &.{
        .{ .key = "Ent", .action = "Open" },
        .{ .key = "Esc", .action = "Back" },
    }, .others = &.{
        .{ .key = "Ctrl+Spc", .action = "Input Language" },
    } },
    .{ .name = "An App", .hints = &.{
        .{ .key = "Ent", .action = "Act" },
        .{ .key = "F/X", .action = "State" },
        .{ .key = "Fn+H", .action = "Help" },
    }, .others = &.{
        .{ .key = "Ctrl+S", .action = "Save" },
        .{ .key = "Ctrl+Z", .action = "Undo" },
    } },
};

const KeyHints = struct {
    shown: kit.TabsState = .{},

    pub fn handleKey(self: *KeyHints, event: kit.KeyEvent) Reply {
        if (event.down and event.is(.esc)) return .leave;
        if (event.phase() == .press and event.is(.enter)) kit.help.open();
        _ = self.shown.handleKey(event, screens.len);
        return .stay;
    }

    pub fn view(self: *const KeyHints, ui: *kit.Ui) void {
        const screen = screens[self.shown.selected];
        ui.hints(screen.hints);
        ui.help(screen.others);
        if (screen.pages) |pages| ui.pages(pages.count, pages.current);
        ui.add(.{
            ui.column().padding(.small).gap(.medium).children(.{
                ui.textf("{s}  {d} of {d}", .{ screen.name, self.shown.selected + 1, screens.len }).color(.highlight),
                ui.text("Z/C compares screens. Each bar is a hint bar with its own keys. Enter opens the screen's help, as Fn+H does in an app.").wrap().color(.name),
            }),
            ui.spacer(),
            ui.text("Live Demo: Hint Bar  v").color(.highlight).padding(.small),
        });
    }
};

pub const demo = Demo.of(KeyHints, .{
    .info = .{
        .name = "Key Hints",
        .category = .widgets,
        .kind = .component,
        .api = &.{ "ui.hints", "ui.help", "help.open", "drawHintBar", "Hint" },
        .terms = &.{"hint bar"},
        .use = "Show the keys a screen answers to, so nobody has to remember them.",
        .keys = "Z/C compares Home, Search and an app. Enter opens their help.",
        .result = "Badges show the keys, with actions beside them and page dots at the right. The help lists all.",
    },
    .file = "key_hints",
});
