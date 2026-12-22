//! Tiles: a full Home grid, six tiles a page, with the same movement as Home.

const kit = @import("kit");
const Demo = @import("../demo.zig").Demo;
const Reply = @import("../demo.zig").Reply;
const paging = @import("../ui.zig");

const App = struct { icon: kit.Icon, name: []const u8 };

const apps = [_]App{
    .{ .icon = .settings, .name = "Settings" },
    .{ .icon = .files, .name = "Files" },
    .{ .icon = .terminal, .name = "Terminal" },
    .{ .icon = .network, .name = "Network" },
    .{ .icon = .ssh, .name = "SSH" },
    .{ .icon = .keyboard, .name = "Keyboard" },
    .{ .icon = .gps, .name = "GPS" },
    .{ .icon = .messages, .name = "Messages" },
    .{ .icon = .listener, .name = "Listener" },
    .{ .icon = .nfc, .name = "NFC" },
};

const Tiles = struct {
    selected: usize = 0,
    opened: bool = false,

    pub fn handleKey(self: *Tiles, event: kit.KeyEvent) Reply {
        if (!event.down) return .stay;
        if (self.opened) {
            if (event.is(.esc)) self.opened = false;
            return .stay;
        }
        if (event.is(.esc)) return .leave;
        if (event.is(.enter)) self.opened = true;
        if (paging.direction(event)) |to| self.selected = paging.turnPage(self.selected, to, apps.len);
        return .stay;
    }

    /// Two rows of three, spaced as on Home.
    fn grid(self: *const Tiles, ui: *kit.Ui) *kit.ui.Element {
        const first = self.selected / paging.per_page * paging.per_page;
        const rows = ui.column().gap(.small);
        var row = ui.row();
        for (apps[first..@min(first + paging.per_page, apps.len)], first..) |app, index| {
            if (index % paging.columns == 0) {
                row = ui.row().gap(.px(kit.ui.screen_gap));
                _ = rows.child(row);
            }
            _ = row.child(ui.tile(app.icon, app.name, index == self.selected));
        }
        return rows;
    }

    pub fn view(self: *const Tiles, ui: *kit.Ui) void {
        if (self.opened) {
            ui.title(apps[self.selected].name);
            ui.hint("Esc", "Back");
            ui.add(ui.text("This is a placeholder for the app. Esc returns to the same tile.").wrap().color(.name).padding(.medium));
            return;
        }
        ui.title("qubix@cp0:~$");
        ui.hints(&.{
            .{ .key = "Ent", .action = "Open" },
            .{ .key = "FXZC", .action = "Move" },
            .{ .key = "Esc", .action = "Back" },
        });
        ui.pages((apps.len + paging.per_page - 1) / paging.per_page, self.selected / paging.per_page);
        ui.add(self.grid(ui));
    }
};

pub const demo = Demo.of(Tiles, .{
    .info = .{
        .name = "Tiles",
        .category = .widgets,
        .kind = .component,
        .api = &.{ "ui.tile", "drawTile", "ui.pages" },
        .terms = &.{ "grid", "home" },
        .use = "Show a launcher-style grid: big targets that four keys reach.",
        .keys = "F/X/Z/C move, across the page edge too. Enter opens, Esc returns.",
        .result = "A short last row ends at its last tile. The selection survives the placeholder.",
    },
    .file = "tiles",
});
