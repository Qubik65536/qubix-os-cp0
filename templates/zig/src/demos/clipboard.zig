//! Clipboard: copies the selection. An empty selection copies nothing.

const std = @import("std");
const kit = @import("kit");
const Demo = @import("../demo.zig").Demo;
const Reply = @import("../demo.zig").Reply;
const control = @import("../control.zig");

const sample = "Hello Qubix";

const Clipboard = struct {
    control: control.Control(enum { normal, no_text, disabled }) = .{},
    copied: bool = false,

    pub fn handleKey(self: *Clipboard, event: kit.KeyEvent) Reply {
        if (self.control.handleKey(event)) |reply| return reply;
        if (!event.is(.enter) or self.control.refused()) return .stay;
        if (self.control.state() == .no_text) {
            self.control.result = "Nothing selected: nothing copied";
            return .stay;
        }
        self.copied = true;
        self.control.result = std.fmt.comptimePrint("Copied {d} characters", .{sample.len});
        return .stay;
    }

    pub fn view(self: *const Clipboard, ui: *kit.Ui) void {
        // The sample is the selection, unless the state has none. It keeps its height either way.
        const selection = ui.text(sample).paddingY(.tiny);
        if (self.control.state() != .no_text) _ = selection.background(.main).color(.text_on_main);
        self.control.view(ui, &.{.{ .key = "ent", .action = "copy" }}, ui.column().gap(.medium).disabled(self.control.disabled()).children(.{
            ui.row().alignment(.center).children(.{ ui.text("Say "), selection, ui.text(" to your friends") }),
            ui.textf("clipboard: {s}", .{if (self.copied) sample else "empty"}).color(.name),
        }));
    }
};

pub const demo = Demo.of(Clipboard, .{
    .info = .{
        .name = "Clipboard",
        .category = .actions,
        .terms = &.{ "copy", "paste", "selection" },
        .use = "Copy what is selected, for pasting elsewhere.",
        .keys = "Enter copies. F/X: Normal, No text and Disabled.",
        .result = "With nothing selected, the clipboard keeps what it had.",
    },
    .file = "clipboard",
});
