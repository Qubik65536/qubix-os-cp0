//! Key events: every press and release as the app gets it, with its modifiers.

const kit = @import("kit");
const Demo = @import("../demo.zig").Demo;
const Reply = @import("../demo.zig").Reply;

const kept = 6;

/// A key event in words, such as "down  ctrl+c", printed into the frame.
fn describe(ui: *kit.Ui, event: kit.KeyEvent) []const u8 {
    const state = if (event.down) "down" else "up  ";
    const ctrl = if (event.ctrl) "ctrl+" else "";
    const alt = if (event.alt) "alt+" else "";
    return switch (event.key) {
        .character => |character| ui.print("{s}  {s}{s}{c}", .{ state, ctrl, alt, character }),
        .named => |named| ui.print("{s}  {s}{s}{t}", .{ state, ctrl, alt, named }),
    };
}

const KeyEvents = struct {
    /// The newest event first.
    events: [kept]kit.KeyEvent = undefined,
    count: usize = 0,

    pub fn handleKey(self: *KeyEvents, event: kit.KeyEvent) Reply {
        if (event.down and event.is(.esc)) return .leave;
        var index: usize = @min(self.count, kept - 1);
        while (index > 0) : (index -= 1) self.events[index] = self.events[index - 1];
        self.events[0] = event;
        self.count = @min(self.count + 1, kept);
        return .stay;
    }

    pub fn view(self: *const KeyEvents, ui: *kit.Ui) void {
        ui.hint("esc", "back");
        const lines = ui.column().padding(.small).gap(.medium);
        if (self.count == 0) _ = lines.child(ui.text("Press any key. Try f x z c, then Fn with them, then Ctrl+C.").wrap().color(.name));
        for (self.events[0..self.count], 0..) |event, index| {
            _ = lines.child(ui.text(describe(ui, event)).color(if (index == 0) .highlight else .text));
        }
        ui.add(lines);
    }
};

pub const demo = Demo.of(KeyEvents, .{
    .info = .{
        .name = "Key events",
        .category = .input,
        .terms = &.{ "KeyEvent", "handleKey", "modifiers", "ctrl", "Fn" },
        .use = "What an app receives for a key: the key, down or up, and Ctrl and Alt.",
        .keys = "Type fxzc, then Fn with the same keys, then Ctrl+C.",
        .result = "Plain letters arrive as characters, Fn+F/X/Z/C as up, down, left and right.",
    },
    .file = "key_events",
});
