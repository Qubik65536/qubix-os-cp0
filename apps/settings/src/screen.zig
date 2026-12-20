//! The Settings screen: the groups with a summary of each, the rows of one group, and the
//! order of Quick Controls.

const std = @import("std");
const kit = @import("kit");

const settings = kit.settings;
const Control = settings.Control;
const Values = settings.Values;

const order_size = settings.default_order.len;

/// One setting in a group.
pub const Row = enum {
    brightness,
    screen_timeout,
    theme,
    volume,
    mute,
    wifi,
    bluetooth,
    airplane,
    key_repeat,
    ext_power,
    grove_power,

    /// The same setting as Search names it.
    fn setting(self: Row) settings.Setting {
        return std.meta.stringToEnum(settings.Setting, @tagName(self)).?;
    }

    fn label(self: Row) []const u8 {
        return self.setting().label();
    }

    /// The Quick Control of the same setting, which changes the same way on Home.
    fn control(self: Row) ?Control {
        return std.meta.stringToEnum(Control, @tagName(self));
    }
};

pub const Group = enum {
    display,
    sound,
    radio,
    keys,
    power,
    quick_controls,

    fn label(self: Group) []const u8 {
        return switch (self) {
            .display => "Display",
            .sound => "Sound",
            .radio => "Radio",
            .keys => "Keys",
            .power => "Power",
            .quick_controls => "Quick Controls",
        };
    }

    fn title(self: Group) []const u8 {
        return switch (self) {
            .quick_controls => "settings / order",
            inline else => |group| "settings / " ++ @tagName(group),
        };
    }

    /// The rows of the group. Quick Controls has its own list instead.
    fn rows(self: Group) []const Row {
        return switch (self) {
            .display => &.{ .brightness, .screen_timeout, .theme },
            .sound => &.{ .volume, .mute },
            .radio => &.{ .wifi, .bluetooth, .airplane },
            .keys => &.{.key_repeat},
            .power => &.{ .ext_power, .grove_power },
            .quick_controls => &.{},
        };
    }

    /// How many rows the cursor can be on.
    fn length(self: Group) usize {
        return if (self == .quick_controls) order_size else self.rows().len;
    }
};

const group_count = std.meta.fieldNames(Group).len;

const percent_labels = [_][]const u8{ "0", "10", "20", "30", "40", "50", "60", "70", "80", "90", "100" };
const brightness_offset = settings.min_brightness / settings.percent_step;

/// How many values a row can have, in the order Z and C step through them.
fn choiceCount(row: Row) usize {
    return switch (row) {
        .brightness => percent_labels.len - brightness_offset,
        .volume => percent_labels.len,
        .screen_timeout => std.meta.fieldNames(settings.ScreenTimeout).len,
        .theme => std.meta.fieldNames(kit.BuiltInTheme).len,
        else => 2,
    };
}

fn choiceLabel(row: Row, index: usize) []const u8 {
    return switch (row) {
        .brightness => percent_labels[index + brightness_offset],
        .volume => percent_labels[index],
        .screen_timeout => @as(settings.ScreenTimeout, @fromBackingInt(@intCast(index))).label(),
        .theme => settings.themeLabel(@fromBackingInt(@intCast(index))),
        else => if (index == 1) "On" else "Off",
    };
}

/// The index of the row's value among its choices.
fn currentChoice(values: *const Values, row: Row) usize {
    return switch (row) {
        .brightness => values.brightness / settings.percent_step - brightness_offset,
        .volume => values.volume / settings.percent_step,
        .screen_timeout => @backingInt(values.screen_timeout),
        .theme => @backingInt(values.theme),
        inline else => |switch_row| @intFromBool(@field(values, @tagName(switch_row))),
    };
}

/// Z lowers and C raises, as in the panel on Home, and both stop at the ends.
fn change(values: *Values, row: Row, raise: bool) void {
    if (row.control()) |control| return values.change(control, raise);
    const index = currentChoice(values, row);
    if (!raise and index == 0) return;
    if (raise and index + 1 == choiceCount(row)) return;
    const next = if (raise) index + 1 else index - 1;
    switch (row) {
        .screen_timeout => values.screen_timeout = @fromBackingInt(@intCast(next)),
        .theme => values.theme = @fromBackingInt(@intCast(next)),
        .key_repeat => values.key_repeat = raise,
        else => unreachable,
    }
}

fn valueText(values: *const Values, row: Row, buffer: *[8]u8) []const u8 {
    if (row.control()) |control| return values.describe(control, buffer);
    return choiceLabel(row, currentChoice(values, row));
}

/// The values of a group in a few words, so the list answers most questions without opening.
fn summary(values: *const Values, group: Group, buffer: *[24]u8) []const u8 {
    const on_off = [_][]const u8{ "Off", "On" };
    return switch (group) {
        .display => std.fmt.bufPrint(buffer, "{d}% / {s}", .{ values.brightness, values.screen_timeout.label() }),
        .sound => if (values.mute) "Muted" else std.fmt.bufPrint(buffer, "{d}%", .{values.volume}),
        .radio => if (values.airplane) "Airplane" else std.fmt.bufPrint(buffer, "Wi-Fi {s}", .{on_off[@intFromBool(values.wifi)]}),
        .keys => std.fmt.bufPrint(buffer, "Repeat {s}", .{on_off[@intFromBool(values.key_repeat)]}),
        .power => std.fmt.bufPrint(buffer, "EXT {s}", .{on_off[@intFromBool(values.ext_power)]}),
        .quick_controls => std.fmt.bufPrint(buffer, "{d} on Home", .{settings.panel_rows}),
    } catch unreachable;
}

/// What a key means here. Fn+F/X/Z/C arrive as the arrow keys, and plain letters as themselves.
const Key = union(enum) {
    up,
    down,
    lower,
    raise,
    enter,
    back,
    /// A row number, from 0.
    row: usize,

    fn of(event: kit.KeyEvent) ?Key {
        return switch (event.key) {
            .named => |named| switch (named) {
                .up => .up,
                .down => .down,
                .left => .lower,
                .right => .raise,
                .enter => .enter,
                .esc => .back,
                else => null,
            },
            .character => |character| switch (std.ascii.toLower(character)) {
                'f' => .up,
                'x' => .down,
                'z' => .lower,
                'c' => .raise,
                '1'...'0' + order_size => .{ .row = character - '1' },
                else => null,
            },
        };
    }
};

/// Where the values are saved.
pub const Storage = struct {
    io: std.Io,
    path: []const u8,
};

const list_top = 21;
const list_step = 19;
const list_row_height = 17;
const group_top = 24;
const group_step = 22;
const group_row_height = 19;
const choices_top = 130;
const group_message_top = 110;
const list_message_top = 139;
const quick_top = 20;
const quick_step = 16;
const quick_row_height = 15;
const row_left = 4;
const row_width = kit.width - 2 * row_left;
const value_right = kit.width - 12;

pub const Settings = struct {
    /// Null keeps the values in memory only, as in tests.
    storage: ?Storage = null,
    values: Values = .{},
    /// The group on screen, or null for the list of groups.
    open: ?Group = null,
    /// The group selected on the list.
    group: Group = .display,
    /// The selected row of each group, kept for when it opens again.
    rows: [group_count]usize = @splat(0),
    /// The first row of a swap in Quick Controls, until the second is chosen.
    picked: ?usize = null,
    /// The theme chosen here, shown at once. Until then the system's theme is used.
    theme: ?kit.Theme = null,
    save_error: ?anyerror = null,
    /// Opened on one setting, as from Search: Esc there quits, back to Search.
    direct: bool = false,

    /// The app in a given state, such as for a picture in the documentation.
    pub fn showing(values: Values, open: ?Group, row: usize, picked: ?usize) Settings {
        var screen: Settings = .{ .values = values, .open = open, .picked = picked };
        if (open) |group| {
            screen.group = group;
            screen.rows[@backingInt(group)] = @min(row, group.length() - 1);
        }
        return screen;
    }

    /// Opens the group of a setting with its row selected. Returns false for a name that
    /// isn't a setting, and the list of groups shows.
    pub fn openAt(self: *Settings, name: []const u8) bool {
        const wanted = settings.Setting.parse(name) orelse return false;
        for (std.enums.values(Group)) |group| {
            const index = for (group.rows(), 0..) |row, index| {
                if (row.setting() == wanted) break index;
            } else if (group == .quick_controls and wanted == .quick_controls) 0 else continue;
            self.group = group;
            self.open = group;
            self.rows[@backingInt(group)] = index;
            self.direct = true;
            return true;
        }
        return false;
    }

    fn selectedRow(self: *const Settings, group: Group) usize {
        return self.rows[@backingInt(group)];
    }

    fn save(self: *Settings) void {
        const storage = self.storage orelse return;
        settings.save(storage.io, storage.path, &self.values) catch |err| {
            std.log.info("can't save {s}: {t}", .{ storage.path, err });
            self.save_error = err;
            return;
        };
        self.save_error = null;
    }

    /// Called after every change of a value.
    fn changed(self: *Settings, row: Row) void {
        if (row == .theme) self.theme = self.values.theme.load();
        // Nothing reaches the hardware yet. The device step applies brightness and the screen
        // timeout to the backlight, volume and mute to the sound card, the radios through
        // rfkill, key repeat to the keyboard and EXT and Grove power to their switches.
        self.save();
    }

    fn move(self: *Settings, group: Group, key: Key) void {
        const row = &self.rows[@backingInt(group)];
        if (key == .up) row.* -|= 1;
        if (key == .down and row.* + 1 < group.length()) row.* += 1;
    }

    fn handleListKey(self: *Settings, key: Key) kit.Action {
        const index = @backingInt(self.group);
        switch (key) {
            .up => self.group = @fromBackingInt(@intCast(index -| 1)),
            .down => self.group = @fromBackingInt(@intCast(@min(index + 1, group_count - 1))),
            .enter => self.open = self.group,
            .back => return .quit,
            else => {},
        }
        return .none;
    }

    fn handleGroupKey(self: *Settings, group: Group, key: Key) void {
        switch (key) {
            .up, .down => self.move(group, key),
            .lower, .raise => {
                const row = group.rows()[self.selectedRow(group)];
                const before = self.values;
                change(&self.values, row, key == .raise);
                if (!std.meta.eql(before, self.values)) self.changed(row);
            },
            .back => self.open = null,
            else => {},
        }
    }

    /// The first row is picked; the second is swapped with it. Picking it again cancels.
    fn pickOrSwap(self: *Settings, row: usize) void {
        const first = self.picked orelse {
            self.picked = row;
            return;
        };
        self.picked = null;
        if (first == row) return;
        const order = &self.values.quick_controls;
        std.mem.swap(Control, &order[first], &order[row]);
        self.save();
    }

    fn handleQuickKey(self: *Settings, key: Key) void {
        switch (key) {
            .up, .down => self.move(.quick_controls, key),
            .enter => self.pickOrSwap(self.selectedRow(.quick_controls)),
            .row => |row| {
                self.rows[@backingInt(Group.quick_controls)] = row;
                self.pickOrSwap(row);
            },
            .back => if (self.picked == null) {
                self.open = null;
            } else {
                self.picked = null;
            },
            else => {},
        }
    }

    pub fn handleKey(self: *Settings, event: kit.KeyEvent) kit.Action {
        if (!event.down or event.ctrl or event.alt) return .none;
        const key = Key.of(event) orelse return .none;
        const group = self.open orelse return self.handleListKey(key);
        if (key == .back and self.direct and self.picked == null) return .quit;
        if (group == .quick_controls) self.handleQuickKey(key) else self.handleGroupKey(group, key);
        return .none;
    }

    fn drawValue(canvas: *kit.Canvas, theme: *const kit.Theme, rect: kit.Rect, text: []const u8, is_selected: bool) void {
        const filled = is_selected and theme.selected == .fill;
        const top = rect.y + @divTrunc(rect.h - kit.mono.cap_height, 2);
        kit.mono.drawRightAligned(canvas, value_right, top, text, if (filled) theme.text_on_main else theme.text);
    }

    fn renderList(self: *const Settings, canvas: *kit.Canvas, theme: *const kit.Theme) void {
        for (std.enums.values(Group), 0..) |group, index| {
            const rect: kit.Rect = .{ .x = row_left, .y = list_top + @as(i32, @intCast(index)) * list_step, .w = row_width, .h = list_row_height };
            const is_selected = group == self.group;
            kit.widgets.drawListItem(canvas, theme, rect, null, group.label(), is_selected);
            var buffer: [24]u8 = undefined;
            var shown: [28]u8 = undefined;
            const text = std.fmt.bufPrint(&shown, "{s} >", .{summary(&self.values, group, &buffer)}) catch unreachable;
            drawValue(canvas, theme, rect, text, is_selected);
        }
    }

    /// The choices of the selected row in one line, with the current one marked.
    fn renderChoices(self: *const Settings, canvas: *kit.Canvas, theme: *const kit.Theme, row: Row) void {
        const count = choiceCount(row);
        var width: i32 = 0;
        for (0..count) |index| width += kit.mono.measure(choiceLabel(row, index));
        const room = kit.width - 16 - width;
        const gap = @min(3 * kit.mono.advance, @divTrunc(room, @as(i32, @intCast(@max(count - 1, 1)))));
        const current = currentChoice(&self.values, row);
        var x: i32 = 8;
        for (0..count) |index| {
            const text = choiceLabel(row, index);
            const is_current = index == current;
            kit.mono.draw(canvas, x, choices_top, text, if (is_current) theme.highlight else theme.text);
            if (is_current) canvas.fill(.{ .x = x, .y = choices_top + kit.mono.cap_height + 3, .w = kit.mono.measure(text), .h = 1 }, theme.highlight);
            x += kit.mono.measure(text) + gap;
        }
    }

    fn renderGroup(self: *const Settings, canvas: *kit.Canvas, theme: *const kit.Theme, group: Group) void {
        for (group.rows(), 0..) |row, index| {
            const rect: kit.Rect = .{ .x = row_left, .y = group_top + @as(i32, @intCast(index)) * group_step, .w = row_width, .h = group_row_height };
            const is_selected = index == self.selectedRow(group);
            kit.widgets.drawListItem(canvas, theme, rect, null, row.label(), is_selected);
            var buffer: [8]u8 = undefined;
            drawValue(canvas, theme, rect, valueText(&self.values, row, &buffer), is_selected);
        }
        self.renderChoices(canvas, theme, group.rows()[self.selectedRow(group)]);
    }

    fn renderQuick(self: *const Settings, canvas: *kit.Canvas, theme: *const kit.Theme) void {
        for (self.values.quick_controls, 0..) |control, index| {
            // A line after the rows on Home sets the spares apart.
            const spare_gap: i32 = if (index < settings.panel_rows) 0 else 4;
            const rect: kit.Rect = .{ .x = row_left, .y = quick_top + @as(i32, @intCast(index)) * quick_step + spare_gap, .w = row_width, .h = quick_row_height };
            const is_selected = index == self.selectedRow(.quick_controls);
            const is_picked = self.picked == index;
            const filled = is_selected and theme.selected == .fill;
            canvas.fill(rect, if (is_selected) theme.selected_tile else theme.tile);
            if (is_selected and !filled) canvas.stroke(rect, 1, theme.main);
            const top = rect.y + @divTrunc(rect.h - kit.mono.cap_height, 2);
            const name_color = if (is_picked) theme.highlight else if (filled) theme.text_on_main else theme.name;
            const other_color = if (is_picked) theme.highlight else if (filled) theme.text_on_main else theme.text;
            var number: [2]u8 = undefined;
            kit.mono.draw(canvas, rect.x + 8, top, std.fmt.bufPrint(&number, "{d}", .{index + 1}) catch unreachable, other_color);
            kit.mono.draw(canvas, rect.x + 33, top, control.label(), name_color);
            var place: [8]u8 = undefined;
            const status = if (is_picked) "Picked" else if (index < settings.panel_rows) std.fmt.bufPrint(&place, "Row {d}", .{index + 1}) catch unreachable else "Spare";
            kit.mono.draw(canvas, rect.x + 240, top, status, other_color);
        }
        const line_y = quick_top + settings.panel_rows * quick_step;
        canvas.fill(.{ .x = row_left, .y = line_y, .w = row_width, .h = 1 }, theme.highlight);
    }

    fn hints(self: *const Settings) []const kit.widgets.Hint {
        const group = self.open orelse return &.{
            .{ .key = "f/x", .action = "move" },
            .{ .key = "ent", .action = "open" },
            .{ .key = "esc", .action = "back" },
        };
        if (group != .quick_controls) return &.{
            .{ .key = "f/x", .action = "move" },
            .{ .key = "z/c", .action = "change" },
            .{ .key = "esc", .action = "back" },
        };
        if (self.picked != null) return &.{
            .{ .key = "f/x", .action = "pick" },
            .{ .key = "ent", .action = "swap" },
            .{ .key = "esc", .action = "cancel" },
        };
        return &.{
            .{ .key = "f/x", .action = "move" },
            .{ .key = "ent", .action = "pick" },
            .{ .key = "1-8", .action = "select" },
        };
    }

    pub fn render(self: *const Settings, canvas: *kit.Canvas, context: kit.Context) void {
        const theme = if (self.theme) |*own| own else context.theme;
        canvas.clear(theme.background);
        kit.wallpaper.drawDots(canvas, theme);
        var title_buffer: [16]u8 = undefined;
        var title: []const u8 = "settings";
        // Where a failed save is reported. Quick Controls has no room, and says so in the title.
        var message_top: ?i32 = list_message_top;
        if (self.open) |group| {
            title = group.title();
            if (group == .quick_controls) {
                self.renderQuick(canvas, theme);
                message_top = null;
                if (self.save_error != null) title = "settings / not saved";
            } else {
                self.renderGroup(canvas, theme, group);
                message_top = group_message_top;
            }
        } else {
            self.renderList(canvas, theme);
            if (self.save_error == null) kit.mono.draw(canvas, 8, list_message_top, "Choose a group", theme.text);
        }
        if (self.picked) |row| title = std.fmt.bufPrint(&title_buffer, "swap row {d}", .{row + 1}) catch unreachable;
        if (self.save_error) |err| if (message_top) |top| {
            var message: [48]u8 = undefined;
            const text = std.fmt.bufPrint(&message, "Not saved: {t}", .{err}) catch "Not saved";
            kit.mono.draw(canvas, 8, top, text, theme.highlight);
        };
        kit.widgets.drawTitleBar(canvas, theme, title, context.status);
        kit.widgets.drawHintBar(canvas, theme, self.hints(), null);
    }
};

// Too large for the stack at the largest render scale.
var test_canvas: kit.Canvas = .{};

fn press(screen: *Settings, keys: []const u8) kit.Action {
    var action: kit.Action = .none;
    for (keys) |character| {
        const event: kit.KeyEvent = switch (character) {
            '^' => .{ .key = .{ .named = .up }, .down = true },
            'v' => .{ .key = .{ .named = .down }, .down = true },
            '<' => .{ .key = .{ .named = .left }, .down = true },
            '>' => .{ .key = .{ .named = .right }, .down = true },
            '\n' => .{ .key = .{ .named = .enter }, .down = true },
            'q' => .{ .key = .{ .named = .esc }, .down = true },
            else => .{ .key = .{ .character = character }, .down = true },
        };
        action = screen.handleKey(event);
    }
    return action;
}

test "the list sums up each group" {
    var buffer: [24]u8 = undefined;
    var values: Values = .{};
    try std.testing.expectEqualStrings("70% / 2 min", summary(&values, .display, &buffer));
    try std.testing.expectEqualStrings("50%", summary(&values, .sound, &buffer));
    try std.testing.expectEqualStrings("Wi-Fi On", summary(&values, .radio, &buffer));
    try std.testing.expectEqualStrings("Repeat On", summary(&values, .keys, &buffer));
    try std.testing.expectEqualStrings("EXT Off", summary(&values, .power, &buffer));
    try std.testing.expectEqualStrings("6 on Home", summary(&values, .quick_controls, &buffer));
    values.mute = true;
    values.airplane = true;
    try std.testing.expectEqualStrings("Muted", summary(&values, .sound, &buffer));
    try std.testing.expectEqualStrings("Airplane", summary(&values, .radio, &buffer));
}

test "a value changes in place, and Esc returns to the same group" {
    var screen: Settings = .{};
    // Display, Screen timeout, one step up and two down.
    try std.testing.expectEqual(kit.Action.none, press(&screen, "\nxc"));
    try std.testing.expectEqual(settings.ScreenTimeout.@"5min", screen.values.screen_timeout);
    _ = press(&screen, "<<");
    try std.testing.expectEqual(settings.ScreenTimeout.@"1min", screen.values.screen_timeout);
    _ = press(&screen, "q");
    try std.testing.expectEqual(null, screen.open);
    try std.testing.expectEqual(Group.display, screen.group);
    var buffer: [24]u8 = undefined;
    try std.testing.expectEqualStrings("70% / 1 min", summary(&screen.values, .display, &buffer));
    // Sound and back: Display opens again on Screen timeout.
    _ = press(&screen, "x\nqf\n");
    try std.testing.expectEqual(Group.display, screen.open.?);
    try std.testing.expectEqual(1, screen.selectedRow(.display));
    try std.testing.expectEqual(kit.Action.quit, press(&screen, "qq"));
}

test "values stop at the ends of their choices" {
    var screen: Settings = .{};
    _ = press(&screen, "\ncccccccccccc");
    try std.testing.expectEqual(100, screen.values.brightness);
    _ = press(&screen, "zzzzzzzzzzzz");
    try std.testing.expectEqual(settings.min_brightness, screen.values.brightness);
    _ = press(&screen, "xx" ++ "zzz");
    try std.testing.expectEqual(kit.BuiltInTheme.default, screen.values.theme);
    try std.testing.expectEqual(0, currentChoice(&screen.values, .theme));
}

test "a new theme shows at once" {
    var screen: Settings = .{};
    try std.testing.expectEqual(null, screen.theme);
    _ = press(&screen, "\nxxc");
    try std.testing.expectEqual(kit.BuiltInTheme.orange, screen.values.theme);
    try std.testing.expectEqual(kit.BuiltInTheme.orange.load().main, screen.theme.?.main);
}

test "airplane mode keeps Wi-Fi and Bluetooth as they were" {
    var screen: Settings = .{};
    _ = press(&screen, "xx\nxcxxc");
    try std.testing.expect(screen.values.airplane and screen.values.wifi and screen.values.bluetooth);
}

test "two row numbers swap two controls and nothing else" {
    var screen = Settings.showing(.{}, .quick_controls, 0, null);
    const before = screen.values;
    _ = press(&screen, "3");
    try std.testing.expectEqual(2, screen.picked.?);
    _ = press(&screen, "7");
    try std.testing.expectEqual(null, screen.picked);
    _ = press(&screen, "45");
    const order = screen.values.quick_controls;
    try std.testing.expectEqualSlices(Control, &.{ .wifi, .bluetooth, .ext_power, .brightness, .mute, .volume, .airplane, .grove_power }, &order);
    var unchanged = screen.values;
    unchanged.quick_controls = before.quick_controls;
    try std.testing.expectEqual(before, unchanged);
}

test "Enter picks and swaps, and Esc cancels a pick" {
    var screen = Settings.showing(.{}, .quick_controls, 0, null);
    _ = press(&screen, "\nq");
    try std.testing.expectEqual(null, screen.picked);
    try std.testing.expectEqual(Group.quick_controls, screen.open.?);
    _ = press(&screen, "\nx\n");
    try std.testing.expectEqual(Control.bluetooth, screen.values.quick_controls[0]);
    // The same row twice is no swap.
    _ = press(&screen, "22");
    try std.testing.expectEqual(Control.wifi, screen.values.quick_controls[1]);
    try std.testing.expectEqual(kit.Action.quit, press(&screen, "qq"));
}

test "every change is saved, and a failed save is shown" {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var buffer: [1024]u8 = undefined;
    const length = try directory.dir.realPathFile(io, ".", &buffer);
    var path_buffer: [1100]u8 = undefined;
    const path = try std.fmt.bufPrint(&path_buffer, "{s}/settings.conf", .{buffer[0..length]});
    var screen: Settings = .{ .storage = .{ .io = io, .path = path } };
    _ = press(&screen, "x\nz");
    try std.testing.expectEqual(40, settings.load(io, path).volume);
    _ = press(&screen, "qvvvvv\n12");
    try std.testing.expectEqual(Control.bluetooth, settings.load(io, path).quick_controls[0]);
    try std.testing.expectEqual(null, screen.save_error);

    // A folder where the file should be can't be replaced.
    try directory.dir.createDirPath(io, "blocked");
    const blocked = try std.fmt.bufPrint(&path_buffer, "{s}/blocked", .{buffer[0..length]});
    screen.storage = .{ .io = io, .path = blocked };
    _ = press(&screen, "12");
    try std.testing.expect(screen.save_error != null);
    const theme = kit.BuiltInTheme.default.load();
    screen.render(&test_canvas, .{ .theme = &theme, .status = .{} });
    _ = press(&screen, "q");
    screen.render(&test_canvas, .{ .theme = &theme, .status = .{} });
}

test "a setting's name opens its row, and Esc there quits" {
    var screen: Settings = .{};
    try std.testing.expect(screen.openAt("screen-timeout"));
    try std.testing.expectEqual(Group.display, screen.open.?);
    try std.testing.expectEqual(1, screen.selectedRow(.display));
    _ = press(&screen, "c");
    try std.testing.expectEqual(settings.ScreenTimeout.@"5min", screen.values.screen_timeout);
    try std.testing.expectEqual(kit.Action.quit, press(&screen, "q"));

    var quick: Settings = .{};
    try std.testing.expect(quick.openAt("quick-controls"));
    try std.testing.expectEqual(Group.quick_controls, quick.open.?);
    // Esc cancels a pick first.
    try std.testing.expectEqual(kit.Action.none, press(&quick, "3q"));
    try std.testing.expectEqual(kit.Action.quit, press(&quick, "q"));

    var other: Settings = .{};
    try std.testing.expect(!other.openAt("lamp"));
    try std.testing.expectEqual(null, other.open);
    for (std.enums.values(settings.Setting)) |setting| {
        var each: Settings = .{};
        try std.testing.expect(each.openAt(setting.name()));
    }
}

fn isPermutation(order: []const Control) bool {
    var seen: [order_size]bool = @splat(false);
    for (order) |control| {
        if (seen[@backingInt(control)]) return false;
        seen[@backingInt(control)] = true;
    }
    return true;
}

fn expectRules(screen: *const Settings) !void {
    for (std.enums.values(Group)) |group| try std.testing.expect(screen.selectedRow(group) < group.length());
    if (screen.picked) |row| {
        try std.testing.expect(row < order_size);
        try std.testing.expectEqual(Group.quick_controls, screen.open.?);
    }
    try std.testing.expect(isPermutation(&screen.values.quick_controls));
    const values = screen.values;
    try std.testing.expect(values.brightness >= settings.min_brightness and values.brightness <= 100);
    try std.testing.expect(values.volume <= 100);
    try std.testing.expectEqual(0, values.brightness % settings.percent_step);
    try std.testing.expectEqual(0, values.volume % settings.percent_step);
}

test "random keys keep every rule" {
    var prng: std.Random.DefaultPrng = .init(0x5e7);
    const random = prng.random();
    const keys = "fxzcFX^v<>\nq1234567890aq";
    var screen: Settings = .{};
    const themes = [_]kit.Theme{ kit.BuiltInTheme.default.load(), kit.BuiltInTheme.orange.load() };
    for (0..5000) |step| {
        const before = screen.values;
        const was_quick = screen.open == .quick_controls;
        if (press(&screen, &.{keys[random.uintLessThan(usize, keys.len)]}) == .quit) screen = .{ .values = screen.values };
        try expectRules(&screen);
        if (was_quick) {
            var unchanged = screen.values;
            unchanged.quick_controls = before.quick_controls;
            try std.testing.expectEqual(before, unchanged);
        }
        screen.render(&test_canvas, .{ .theme = &themes[step % 2], .status = .{} });
        // Esc leads out from anywhere: cancel a pick, close the group, leave the app.
        var leaving = screen;
        var presses: usize = 0;
        while (press(&leaving, "q") != .quit) : (presses += 1) try std.testing.expect(presses < 3);
    }
}

test "every screen renders in both themes" {
    for ([_]kit.BuiltInTheme{ .default, .orange }) |name| {
        const theme = name.load();
        const context: kit.Context = .{ .theme = &theme, .status = .{} };
        for ([_]?Group{ null, .display, .sound, .radio, .keys, .power, .quick_controls }) |group| {
            var screen = Settings.showing(.{ .mute = true, .airplane = true }, group, 7, null);
            screen.render(&test_canvas, context);
        }
        Settings.showing(.{}, .quick_controls, 6, 2).render(&test_canvas, context);
    }
}
