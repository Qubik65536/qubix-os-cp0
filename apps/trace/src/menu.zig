//! The menu over a board, with the tiers and a field for a code, and the line that says how a board went. Trace and Bank
//! Shot have the same file.

const std = @import("std");
const kit = @import("kit");
const levels = @import("levels.zig");

const Level = levels.Level;
const Tier = levels.Tier;

/// The rows of the menu. The tiers are in the middle.
const Row = enum {
    new_board,
    start_over,
    classic,
    easy,
    normal,
    hard,
    expert,
    enter_code,
    how_to_play,
    quit,

    const count = std.enums.values(Row).len;

    fn tier(self: Row) ?Tier {
        return switch (self) {
            .new_board, .start_over, .enter_code, .how_to_play, .quit => null,
            inline else => |row| @field(Tier, @tagName(row)),
        };
    }
};

pub const Menu = struct {
    /// The name of the game.
    game: []const u8,
    progress: levels.Progress,
    /// The steps of the shortest solution of the board behind the menu.
    par: u16,
    is_unsaved: bool,
    /// F on the first row goes to the last, so Quit is near.
    rows: kit.ListState = .{ .wrap = true, .rows = @divTrunc(kit.ui.body_height, kit.ui.dense_height) },
    /// The field for a code, while it is open.
    code: ?kit.TextField = null,
    /// The code in the field names no board.
    is_wrong: bool = false,

    /// What the game does after a key.
    pub const Choice = union(enum) { stay, close, start_over, guide, quit, open: Level };

    fn choose(self: *Menu, row: Row) Choice {
        switch (row) {
            .new_board => return .{ .open = self.progress.following() },
            .start_over => return .start_over,
            .how_to_play => return .guide,
            .quit => return .quit,
            .enter_code => {
                // A field for secrets types English alone, and a code needs no other language.
                self.code = .initSecret(levels.code_length + 2);
                self.is_wrong = false;
                return .stay;
            },
            else => {
                const tier = row.tier().?;
                return .{ .open = .{ .tier = tier, .number = self.progress.next[@backingInt(tier)] } };
            },
        }
    }

    fn codeKey(self: *Menu, field: *kit.TextField, event: kit.KeyEvent) Choice {
        if (event.is(.esc) or event.is(.enter)) {
            if (event.repeat) return .stay;
            if (event.is(.enter)) {
                if (Level.parse(field.text())) |level| return .{ .open = level };
                self.is_wrong = true;
            } else self.code = null;
            return .stay;
        }
        if (field.handleKey(event) == .changed) self.is_wrong = false;
        return .stay;
    }

    /// W and S move in the list too, as they do on the board.
    fn arrowOf(event: kit.KeyEvent) kit.KeyEvent {
        var arrow = event;
        if (event.key == .character) switch (event.key.character) {
            'w', 'W' => arrow.key = .{ .named = .up },
            's', 'S' => arrow.key = .{ .named = .down },
            else => {},
        };
        return arrow;
    }

    /// Takes every key while the menu is open. Esc goes back, and so does M where it types nothing.
    pub fn handleKey(self: *Menu, event: kit.KeyEvent) Choice {
        if (self.code) |*field| return self.codeKey(field, event);
        if (isMenuKey(event)) return .close;
        // A held key that opened the menu doesn't close it again.
        if (event.is(.esc)) return .stay;
        return switch (self.rows.handleKey(arrowOf(event), Row.count) orelse return .stay) {
            .select => .stay,
            .confirm => |row| self.choose(@fromBackingInt(@intCast(row))),
            .cancel => .close,
        };
    }

    fn valueOf(self: *const Menu, b: kit.Builder, row: Row) ?[]const u8 {
        if (row.tier()) |tier| {
            const done = self.progress.done[@backingInt(tier)];
            return if (done == 0) null else b.format("{d} Done", .{done});
        }
        var buffer: [levels.code_length]u8 = undefined;
        return switch (row) {
            .new_board => b.format("{s}", .{self.progress.following().name(&buffer)}),
            .start_over => if (self.progress.best == 0) b.format("Par {d}", .{self.par}) else b.format("Best {d}, Par {d}", .{ self.progress.best, self.par }),
            else => null,
        };
    }

    fn codeView(self: *const Menu, b: kit.Builder, field: *const kit.TextField) kit.Screen {
        return .{
            .title = "Enter a Code",
            .body = b.column(.{
                b.text(if (self.is_wrong) "No board has this code." else "Type a letter and a number.").color(if (self.is_wrong) .highlight else .text),
                b.input(field, ""),
                b.text("For example, H-0427 is a hard board."),
                b.text("E Easy  N Normal  H Hard  X Expert").color(.name),
            }).gap(.large),
            .hints = kit.Hints.of(&.{ .{ .key = "Ent", .action = "Open" }, .{ .key = "Esc", .action = "Back" } }),
        };
    }

    pub fn view(self: *const Menu, b: kit.Builder) kit.Screen {
        if (self.code) |*field| return self.codeView(b, field);
        var items: [Row.count]kit.ui.ListItem = undefined;
        for (&items, std.enums.values(Row)) |*item, row| item.* = .{
            .label = switch (row) {
                .new_board => "New Board",
                .start_over => "Start Over",
                .enter_code => "Enter a Code",
                .how_to_play => "How to Play",
                .quit => "Quit",
                else => row.tier().?.name(),
            },
            .value = self.valueOf(b, row),
        };
        return .{
            .title = if (self.is_unsaved) b.format("{s} Not Saved", .{self.game}) else self.game,
            .body = b.list(&self.rows, &items, .{ .density = .dense }),
            .hints = self.rows.hints(Row.count),
        };
    }
};

/// Esc opens and closes the menu, and so does M.
pub fn isMenuKey(event: kit.KeyEvent) bool {
    if (!event.down or event.repeat) return false;
    return event.is(.esc) or (event.key == .character and std.ascii.toLower(event.key.character) == 'm');
}

/// Steps are counted up to here.
pub const most_steps = 999;

pub const menu_hint: kit.widgets.Hint = .{ .key = "Esc", .action = "Menu" };
/// The other key for it, for the help.
pub const other_menu_hint: kit.widgets.Hint = .{ .key = "M", .action = "Menu" };

/// The hints of a board that is done. The result is beside them.
pub const done_hints = [_]kit.widgets.Hint{ .{ .key = "Ent", .action = "Next" }, menu_hint };

/// Less space than usual between the hints, or the last one has no room.
const spacing: kit.widgets.BarSpacing = .tight;

/// How wide the hint bar is with these hints.
pub fn widthOf(hints: []const kit.widgets.Hint) i32 {
    var used: i32 = 4;
    for (hints) |hint| used += kit.widgets.hintWidthWith(hint, spacing);
    return used;
}

pub fn drawHints(canvas: *kit.Canvas, theme: *const kit.Theme, hints: []const kit.widgets.Hint) void {
    kit.widgets.drawHintBarWith(canvas, theme, hints, null, spacing);
}

/// How a board went, at the right end of the hint bar.
fn resultText(steps: u16, par: u16, is_unsaved: bool, buffer: *[32]u8) []const u8 {
    return if (is_unsaved)
        std.fmt.bufPrint(buffer, "{d}/{d} Not Saved", .{ steps, par }) catch unreachable
    else
        std.fmt.bufPrint(buffer, "Done in {d}. Par {d}.", .{ steps, par }) catch unreachable;
}

/// Draws the result over the hint bar with its done_hints.
pub fn drawResult(canvas: *kit.Canvas, theme: *const kit.Theme, steps: u16, par: u16, is_unsaved: bool) void {
    var buffer: [32]u8 = undefined;
    const bar_top = kit.widgets.content.y + kit.widgets.content.h;
    kit.mono.drawRightAligned(canvas, kit.width - 4, bar_top + 4, resultText(steps, par, is_unsaved, &buffer), theme.highlight);
}

var test_canvas: kit.Canvas = .{};

fn testMenu() Menu {
    var progress: levels.Progress = .{};
    progress.open(.{ .tier = .hard, .number = 427 });
    progress.done[@backingInt(Tier.hard)] = 12;
    return .{ .game = "Bank Shot", .progress = progress, .par = 31, .is_unsaved = false };
}

fn press(menu: *Menu, key: @FieldType(kit.KeyEvent, "key")) Menu.Choice {
    return menu.handleKey(.{ .key = key, .down = true });
}

test "each row does what it says" {
    const expected = [Row.count]Menu.Choice{
        .{ .open = .{ .tier = .hard, .number = 428 } },
        .start_over,
        .{ .open = .{} },
        .{ .open = .{ .tier = .easy, .number = 1 } },
        .{ .open = .{ .tier = .normal, .number = 1 } },
        .{ .open = .{ .tier = .hard, .number = 427 } },
        .{ .open = .{ .tier = .expert, .number = 1 } },
        .stay,
        .guide,
        .quit,
    };
    for (expected, 0..) |choice, row| {
        var menu = testMenu();
        for (0..row) |_| try std.testing.expectEqualDeep(Menu.Choice.stay, press(&menu, .{ .character = 'x' }));
        try std.testing.expectEqualDeep(choice, press(&menu, .{ .named = .enter }));
        try std.testing.expectEqual(row == @backingInt(Row.enter_code), menu.code != null);
    }
}

test "W and S move in the list, and type in the field for a code" {
    var menu = testMenu();
    _ = press(&menu, .{ .character = 's' });
    _ = press(&menu, .{ .character = 'S' });
    try std.testing.expectEqual(2, menu.rows.selected);
    _ = press(&menu, .{ .character = 'w' });
    try std.testing.expectEqual(1, menu.rows.selected);
    _ = menu.choose(.enter_code);
    _ = press(&menu, .{ .character = 's' });
    try std.testing.expectEqualStrings("s", menu.code.?.text());
}

test "Esc and M close the menu, but M types in the field for a code" {
    var menu = testMenu();
    try std.testing.expectEqualDeep(Menu.Choice.close, press(&menu, .{ .named = .esc }));
    try std.testing.expectEqualDeep(Menu.Choice.close, press(&menu, .{ .character = 'm' }));
    try std.testing.expectEqualDeep(Menu.Choice.stay, menu.handleKey(.{ .key = .{ .character = 'm' }, .down = true, .repeat = true }));
    try std.testing.expectEqualDeep(Menu.Choice.stay, menu.handleKey(.{ .key = .{ .named = .esc }, .down = true, .repeat = true }));
    _ = menu.choose(.enter_code);
    try std.testing.expectEqualDeep(Menu.Choice.stay, press(&menu, .{ .character = 'm' }));
    try std.testing.expectEqualStrings("m", menu.code.?.text());
    try std.testing.expectEqualDeep(Menu.Choice.stay, press(&menu, .{ .named = .esc }));
    try std.testing.expectEqual(null, menu.code);
}

test "a code opens its board, and a wrong one says so until it changes" {
    var menu = testMenu();
    _ = menu.choose(.enter_code);
    for ("x-00429") |character| _ = press(&menu, .{ .character = character });
    try std.testing.expectEqualDeep(Menu.Choice.stay, press(&menu, .{ .named = .enter }));
    try std.testing.expect(menu.is_wrong);
    _ = press(&menu, .{ .named = .backspace });
    try std.testing.expect(!menu.is_wrong);
    try std.testing.expectEqualDeep(Menu.Choice{ .open = .{ .tier = .expert, .number = 42 } }, press(&menu, .{ .named = .enter }));
}

test "every row and the longest texts fit, in both themes" {
    for ([_]kit.BuiltInTheme{ .default, .orange }) |name| {
        const theme = name.load();
        for ([_]bool{ false, true }) |is_unsaved| {
            var menu = testMenu();
            menu.is_unsaved = is_unsaved;
            menu.progress.best = most_steps;
            menu.progress.done = @splat(std.math.maxInt(u32));
            for (0..Row.count) |_| {
                var ui: kit.Ui = .begin(&test_canvas, .{ .theme = &theme, .status = .{} });
                const screen = menu.view(ui.builder());
                try std.testing.expect(screen.title.?.len <= kit.ui.title_room);
                ui.end();
                kit.ui.draw(&menu, &test_canvas, .{ .theme = &theme, .status = .{} });
                _ = press(&menu, .{ .character = 'x' });
            }
            // Round to the first row, and back to the code.
            for (@backingInt(Row.enter_code)..Row.count) |_| _ = press(&menu, .{ .character = 'f' });
            _ = press(&menu, .{ .named = .enter });
            _ = press(&menu, .{ .named = .enter });
            try std.testing.expect(menu.is_wrong);
            kit.ui.draw(&menu, &test_canvas, .{ .theme = &theme, .status = .{} });
        }
    }
    // The longest result beside the hints.
    var buffer: [32]u8 = undefined;
    for ([_]bool{ false, true }) |is_unsaved| {
        try std.testing.expect(widthOf(&done_hints) + kit.mono.measure(resultText(most_steps, 60, is_unsaved, &buffer)) + 4 <= kit.width);
    }
}
