//! Dialog: a question that keeps the focus until it is answered.

const std = @import("std");
const kit = @import("kit");
const Demo = @import("../demo.zig").Demo;
const Reply = @import("../demo.zig").Reply;
const control = @import("../control.zig");

const two = [_][]const u8{ "Cancel", "Discard" };
const three = [_][]const u8{ "Cancel", "Save", "Discard" };

const Dialog = struct {
    control: control.Control(enum { normal, three_keys, disabled }) = .{},
    focus: kit.TabsState = .{},
    answered: bool = false,
    chosen: [24]u8 = undefined,

    fn answers(self: *const Dialog) []const []const u8 {
        return if (self.control.state() == .three_keys) &three else &two;
    }

    /// The guide picked another state.
    pub fn stateChanged(self: *Dialog) void {
        self.focus = .{ .disabled = self.control.disabled() };
        self.answered = false;
    }

    pub fn handleKey(self: *Dialog, event: kit.KeyEvent) Reply {
        if (!event.down) return .stay;
        if (event.is(.esc)) {
            // Esc first answers Cancel. Only a closed dialog lets Esc leave.
            if (self.answered) return .leave;
            self.answered = true;
            self.control.result = "Cancelled: edits kept. Focus back on Editor.";
            return .stay;
        }
        if (self.control.handleKey(event)) |reply| return reply;
        if (self.answered) {
            if (event.is(.enter)) {
                self.answered = false;
                self.control.result = "";
            }
            return .stay;
        }
        if (!control.acts(event) or self.control.refused()) return .stay;
        // Z/C stays inside the dialog: it wraps instead of leaving.
        _ = self.focus.handleKey(event, self.answers().len);
        if (event.is(.enter)) {
            self.answered = true;
            self.control.result = std.fmt.bufPrint(&self.chosen, "Chose {s}", .{self.answers()[self.focus.selected]}) catch unreachable;
        }
        return .stay;
    }

    pub fn view(self: *const Dialog, ui: *kit.Ui) void {
        const hints: []const kit.widgets.Hint = if (self.answered) &.{
            .{ .key = "ent", .action = "ask again" },
            .{ .key = "esc", .action = "back" },
        } else &.{
            .{ .key = "z/c", .action = "move" },
            .{ .key = "ent", .action = "choose" },
            .{ .key = "esc", .action = "cancel" },
        };
        // The question covers the editor until it is answered.
        if (!self.answered) ui.dialog("Discard your edits?", self.answers(), &self.focus);
        const editor = if (self.answered) ui.text("Editor: notes.txt (changed)") else null;
        self.control.view(ui, hints, ui.column().fillWidth().fillHeight().child(editor));
    }
};

pub const demo = Demo.of(Dialog, .{
    .info = .{
        .name = "Dialog",
        .category = .views,
        .kind = .component,
        .api = &.{ "ui.dialog", "TabsState" },
        .terms = &.{ "Confirmation", "Focus trap", "modal", "question", "discard" },
        .use = "A question that must be answered first, such as discarding edits.",
        .keys = "Z/C moves inside it, Enter chooses, Esc cancels.",
        .result = "Cancel keeps the edits and the focus.",
    },
    .file = "dialog",
});
