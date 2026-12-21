//! Key events: every press, repeat and release as the app gets it, with its modifiers.

const kit = @import("kit");
const Demo = @import("../demo.zig").Demo;
const Reply = @import("../demo.zig").Reply;

const kept = 6;

/// A key event in words, such as "down  ctrl+c", printed into the frame. The modifiers come in
/// the order of the event protocol.
fn describe(ui: *kit.Ui, event: kit.KeyEvent) []const u8 {
    const phase = switch (event.phase()) {
        .press => "down",
        .repeat => "rep ",
        .release => "up  ",
    };
    const modifiers = ui.print("{s}{s}{s}{s}{s}", .{
        if (event.ctrl) "ctrl+" else "",
        if (event.alt) "alt+" else "",
        if (event.shift) "shift+" else "",
        if (event.sym) "sym+" else "",
        if (event.function) "fn+" else "",
    });
    return switch (event.key) {
        .character => |character| ui.print("{s}  {s}{c}", .{ phase, modifiers, character }),
        .named => |named| ui.print("{s}  {s}{t}", .{ phase, modifiers, named }),
    };
}

const KeyEvents = struct {
    /// The newest event first.
    events: [kept]kit.KeyEvent = undefined,
    count: usize = 0,

    pub fn handleKey(self: *KeyEvents, event: kit.KeyEvent) Reply {
        if (event.phase() == .press and event.is(.esc)) return .leave;
        var index: usize = @min(self.count, kept - 1);
        while (index > 0) : (index -= 1) self.events[index] = self.events[index - 1];
        self.events[0] = event;
        self.count = @min(self.count + 1, kept);
        return .stay;
    }

    pub fn view(self: *const KeyEvents, ui: *kit.Ui) void {
        ui.hint("esc", "back");
        const lines = ui.column().padding(.small).gap(.medium);
        if (self.count == 0) _ = lines.child(ui.text("Press any key. Try f x z c, then Fn with them, then Ctrl+C. Hold one down.").wrap().color(.name));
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
        .kind = .helper,
        .api = &.{ "KeyEvent", "KeyEvent.is", "NamedKey" },
        .terms = &.{ "handleKey", "modifiers", "repeat", "release", "ctrl", "Fn" },
        .use = "What an app gets for a key: the key, its phase and its modifiers.",
        .keys = "Type fxzc, then Fn with the same keys, then Ctrl+C. Hold a key down.",
        .result = "Fn+F/X/Z/C arrive as up, down, left and right. A held key repeats until it comes up.",
    },
    .file = "key_events",
});
