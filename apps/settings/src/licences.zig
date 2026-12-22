//! The licences of Qubix OS and of the parts by others in it, as the README lists them.

const std = @import("std");
const kit = @import("kit");

const Part = struct { name: []const u8, by: []const u8, licence: []const u8 };

const parts = [_]Part{
    .{ .name = "Qubix OS", .by = "This is a personal project, not made or supported by M5Stack.", .licence = "Apache-2.0" },
    .{ .name = "Bitmap Fonts", .by = "It has the glyphs of Monaspace Krypton, by GitHub.", .licence = "OFL 1.1" },
    .{ .name = "Chinese Font", .by = "It has the glyphs of Fusion Pixel Font 12 px, by TakWolf, which combines Ark Pixel Font, Cubic 11 and Galmuri.", .licence = "OFL 1.1" },
    .{ .name = "Pinyin Words", .by = "It is the dictionary of the Pinyin input method of the Android Open Source Project.", .licence = "Apache-2.0" },
    .{ .name = "Go Prompt", .by = "It is yaegi v2, an interpreter of Go, built unchanged.", .licence = "Apache-2.0" },
    .{ .name = "Christmas Tree", .by = "It is by the author of Qubix OS.", .licence = "MIT" },
};

pub const Licences = struct {
    list: kit.ListState = .{},

    pub fn handleKey(self: *Licences, event: kit.KeyEvent) kit.Action {
        if (!event.down) return .none;
        const outcome = self.list.handleKey(event, parts.len) orelse return .none;
        return if (outcome == .cancel) .back else .none;
    }

    pub fn view(self: *const Licences, b: kit.Builder) kit.Screen {
        var items: [parts.len]kit.ui.ListItem = undefined;
        for (&items, parts) |*item, part| item.* = .{ .label = part.name, .value = part.licence };
        return .{
            .title = "Device / Licences",
            .body = b.column(.{
                b.list(&self.list, &items, .{ .density = .dense }),
                b.spacer(),
                b.text(parts[self.list.selected].by).wrap().color(.highlight).paddingLeft(.small),
            }).gap(.screen),
            .hints = .of(&.{ .{ .key = "F/X", .action = "Move" }, .{ .key = "Esc", .action = "Back" } }),
        };
    }
};

test "each part has room for its credit" {
    const theme = kit.BuiltInTheme.default.load();
    const canvas = struct {
        var all: kit.Canvas = .{};
    };
    var page: Licences = .{};
    for (parts) |_| {
        kit.ui.draw(&page, &canvas.all, .{ .theme = &theme, .status = .{} });
        _ = page.handleKey(.{ .key = .{ .named = .down }, .down = true });
    }
    try std.testing.expectEqual(parts.len - 1, page.list.selected);
}
