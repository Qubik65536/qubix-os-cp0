//! Light the cube: the three typing breaks of the walkthrough. Each one lights a face of the
//! Qubix cube, a sticker for each correct character.
//!
//! There is no timer. A wrong key leaves the correct letters in place, Backspace undoes the
//! last one, Tab skips the break and Esc leaves: to setup or Home from the opening, to the
//! summary from the others.

const std = @import("std");
const kit = @import("kit");
const cube = @import("cube.zig");
const lessons = @import("lessons.zig");

pub const Beat = enum { opening, halfway, finale };

const Moment = struct {
    target: []const u8,
    title: []const u8,
    hint: []const u8,
    reply: []const u8,
    label: []const u8,
};

const moments = std.EnumArray(Beat, Moment).init(.{
    .opening = .{ .target = "hi", .title = "qubix / welcome", .hint = "Say hi to Qubix", .reply = "First face lit!", .label = "01   Welcome" },
    .halfway = .{ .target = "Q", .title = "qubix / halfway", .hint = "A capital Q", .reply = "Two faces lit!", .label = "02   Halfway" },
    .finale = .{ .target = "Hi Qubix!", .title = "qubix / finale", .hint = "One last hello", .reply = "Cube complete!", .label = "03   Finale" },
});

/// Each face has nine stickers, one for each character of the longest greeting.
const stickers = 9;
/// The cube's edge on screen: small enough to sit beside the letters.
const cube_size = 15;

pub const Typing = struct {
    beat: Beat = .opening,
    /// Correct characters so far.
    typed: usize = 0,
    wrong: bool = false,
    /// Where Esc leaves to, for its hint: "setup", "home" or "end".
    leave: []const u8 = "home",

    pub const Outcome = enum {
        none,
        /// Enter after the greeting, or Tab to skip it.
        done,
        /// Esc.
        leave,
    };

    fn moment(self: *const Typing) Moment {
        return moments.get(self.beat);
    }

    /// The next character to type, or none once the greeting is complete.
    fn goal(self: *const Typing) ?u8 {
        const target = self.moment().target;
        return if (self.typed < target.len) target[self.typed] else null;
    }

    /// How to type the next character, said as the keys.
    fn nextPress(self: *const Typing, buffer: *[16]u8) []const u8 {
        const character = self.goal() orelse return "Enter";
        return switch (character) {
            ' ' => "Space",
            '!' => "Sym then 1",
            'A'...'Z' => std.fmt.bufPrint(buffer, "Shift + {c}", .{character}) catch unreachable,
            else => std.fmt.bufPrint(buffer, "{c}", .{character}) catch unreachable,
        };
    }

    pub fn handleKey(self: *Typing, event: kit.KeyEvent) Outcome {
        if (!event.down or event.ctrl or event.alt) return .none;
        if (event.is(.esc)) return self.tapped(.esc);
        if (event.is(.tab)) return self.tapped(.tab);
        if (event.is(.backspace)) {
            self.typed -|= 1;
            self.wrong = false;
            return .none;
        }
        const wanted = self.goal() orelse return if (event.is(.enter)) .done else .none;
        const character: u8 = switch (event.key) {
            .character => |character| character,
            .named => |key| if (key == .space) ' ' else {
                // Enter too early, or a key that types nothing.
                self.wrong = key == .enter;
                return .none;
            },
        };
        if (character == wanted) {
            self.typed += 1;
            self.wrong = false;
        } else self.wrong = true;
        return .none;
    }

    pub fn tapped(self: *Typing, key: kit.NamedKey) Outcome {
        _ = self;
        return if (key == .esc) .leave else .done;
    }

    fn letter(ui: *kit.Ui, character: u8, state: enum { done, next, later }) *kit.ui.Element {
        const box = ui.row().size(16, kit.ui.row_height).alignment(.center).justify(.center).background(.tile);
        switch (state) {
            .done => _ = box.color(.highlight),
            .later => _ = box.color(.text),
            .next => if (ui.theme.selected == .fill) {
                _ = box.background(.selected_tile).color(.text_on_main);
            } else {
                _ = box.background(.selected_tile).border(.main).color(.name);
            },
        }
        // A space shows as an open box, so the gap between the words can be lit too.
        return box.child(if (character == ' ') ui.text("_") else ui.text(ui.keepBytes(&.{character})));
    }

    const Lit = struct { face: usize, lit: usize };

    fn drawCube(data: Lit, canvas: *kit.Canvas, rect: kit.Rect, theme: *const kit.Theme) void {
        const center: [2]f32 = .{ @floatFromInt(rect.x + @divTrunc(rect.w, 2)), @floatFromInt(rect.y + @divTrunc(rect.h, 2)) };
        cube.drawLit(canvas, theme, center, cube_size, data.face, data.lit);
    }

    pub fn view(self: *const Typing, ui: *kit.Ui) void {
        const moment_now = self.moment();
        const goal_now = self.goal();
        ui.title(moment_now.title);
        if (goal_now != null) {
            ui.hints(&.{ .{ .key = "bksp", .action = "undo" }, .{ .key = "tab", .action = "skip" }, .{ .key = "esc", .action = self.leave } });
        } else ui.hints(&.{ .{ .key = "ent", .action = "next" }, .{ .key = "bksp", .action = "undo" }, .{ .key = "esc", .action = self.leave } });
        const letters = ui.row().gap(.tiny);
        for (moment_now.target, 0..) |character, index| {
            _ = letters.child(letter(ui, character, if (index < self.typed) .done else if (index == self.typed) .next else .later));
        }
        var buffer: [16]u8 = undefined;
        const keys = self.nextPress(&buffer);
        const help = if (self.wrong)
            ui.textf("Try {s} again", .{keys}).color(.highlight)
        else if (goal_now == null)
            ui.text(if (self.beat == .opening) "Enter for keyboard guide" else "Enter to continue").color(.name)
        else if (goal_now.? == '!' or std.ascii.isUpper(goal_now.?))
            ui.text(ui.keepBytes(keys)).color(.name)
        else
            ui.textf("Next   {s}", .{keys}).color(.name);
        const target_length = moment_now.target.len;
        const face = @backingInt(self.beat);
        const lit = if (goal_now == null) stickers else self.typed * stickers / target_length;
        ui.add(ui.row().grow().gap(.medium).children(.{
            ui.column().grow().gap(.medium).paddingX(.small).children(.{
                lessons.meter(ui, face + @intFromBool(goal_now == null), 3),
                ui.text(if (goal_now == null) moment_now.reply else moment_now.hint).color(.highlight),
                letters,
                help,
                ui.spacer(),
                ui.text(moment_now.label),
            }),
            ui.paint(Lit{ .face = face, .lit = lit }, drawCube).width(110).fillHeight(),
        }));
    }
};

fn press(typing: *Typing, keys: []const u8) Typing.Outcome {
    var outcome: Typing.Outcome = .none;
    for (keys) |character| outcome = typing.handleKey(switch (character) {
        '\n' => .{ .key = .{ .named = .enter }, .down = true },
        '<' => .{ .key = .{ .named = .backspace }, .down = true },
        ' ' => .{ .key = .{ .named = .space }, .down = true },
        else => .{ .key = .{ .character = character }, .down = true },
    });
    return outcome;
}

test "hi, then Enter" {
    var typing: Typing = .{};
    try std.testing.expectEqual(.none, press(&typing, "h\n"));
    try std.testing.expect(typing.wrong);
    try std.testing.expectEqual(.none, press(&typing, "ix<i"));
    try std.testing.expectEqual(2, typing.typed);
    try std.testing.expectEqual(.done, press(&typing, "\n"));
}

test "the finale takes capitals, a space and a symbol as the keys carry them" {
    var typing: Typing = .{ .beat = .finale };
    _ = press(&typing, "hi");
    try std.testing.expectEqual(0, typing.typed);
    _ = press(&typing, "Hi Qubix!");
    try std.testing.expect(typing.goal() == null);
    try std.testing.expectEqual(.leave, typing.tapped(.esc));
    try std.testing.expectEqual(.done, typing.tapped(.tab));
}
