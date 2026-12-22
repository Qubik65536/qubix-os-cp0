//! Message: a conversation of bubbles, one selected at a time.

const kit = @import("kit");
const Demo = @import("../demo.zig").Demo;
const Reply = @import("../demo.zig").Reply;
const control = @import("../control.zig");

const Line = struct { mine: bool, text: []const u8 };

const lines = [_]Line{
    .{ .mine = false, .text = "Are you at the park?" },
    .{ .mine = true, .text = "Yes, by the lake" },
    .{ .mine = false, .text = "Coming now" },
};

/// A message: yours on the right in the main colour, the others on the left.
fn bubble(ui: *kit.Ui, text: []const u8, mine: bool, selected: bool) *kit.ui.Element {
    const box = ui.row().height(kit.ui.compact_height).alignment(.center).paddingX(.medium)
        .background(if (mine) .main else .tile)
        .color(if (mine) .text_on_main else .name)
        .child(ui.text(text));
    if (selected) _ = box.border(.highlight);
    return ui.row().justify(if (mine) .end else .start).child(box);
}

const Message = struct {
    control: control.Control(enum { normal, attachment, disabled }) = .{},
    selected: kit.TabsState = .{ .selected = 1, .vertical = true },

    pub fn handleKey(self: *Message, event: kit.KeyEvent) Reply {
        if (self.control.handleKey(event)) |reply| return reply;
        if (control.rowStep(event) == 0 or self.control.refused()) return .stay;
        _ = self.selected.handleKey(event, lines.len);
        return .stay;
    }

    pub fn view(self: *const Message, ui: *kit.Ui) void {
        const conversation = ui.column().fillWidth().gap(.small).disabled(self.control.disabled());
        for (lines, 0..) |line, index| {
            const attachment = self.control.state() == .attachment and index == 1;
            _ = conversation.child(bubble(ui, if (attachment) "[photo.jpg 12 KB]" else line.text, line.mine, index == self.selected.selected));
        }
        self.control.view(ui, &.{.{ .key = "F/X", .action = "Select" }}, conversation);
    }
};

pub const demo = Demo.of(Message, .{
    .info = .{
        .name = "Message",
        .category = .feedback,
        .kind = .recipe,
        .api = &.{"TabsState"},
        .terms = &.{ "chat", "bubble", "conversation", "lora" },
        .use = "Show a conversation, as in LoRa Messages.",
        .keys = "F/X selects a message.",
        .result = "Yours sit on the right. The selection shows in context.",
    },
    .file = "message",
});
