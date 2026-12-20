//! Text entry: a field where plain letters type, with Backspace and a line to commit.

const kit = @import("kit");
const Demo = @import("../demo.zig").Demo;
const Reply = @import("../demo.zig").Reply;

const limit = 30;

const TextEntry = struct {
    line: kit.TextField = .init(limit),
    /// The committed lines, newest first.
    committed: [3][limit]u8 = undefined,
    committed_length: [3]usize = @splat(0),
    count: usize = 0,

    fn commit(self: *TextEntry) void {
        const text = self.line.text();
        if (text.len == 0) return;
        var index: usize = @min(self.count, self.committed.len - 1);
        while (index > 0) : (index -= 1) {
            self.committed[index] = self.committed[index - 1];
            self.committed_length[index] = self.committed_length[index - 1];
        }
        @memcpy(self.committed[0][0..text.len], text);
        self.committed_length[0] = text.len;
        self.count = @min(self.count + 1, self.committed.len);
        self.line.setText("");
    }

    pub fn handleKey(self: *TextEntry, event: kit.KeyEvent) Reply {
        if (!event.down) return .stay;
        if (event.is(.esc)) return .leave;
        if (event.is(.enter)) {
            self.commit();
        } else if (event.ctrl and event.key == .character and event.key.character == 'u') {
            self.line.setText("");
        } else if ((event.key == .character and !event.ctrl and !event.alt) or event.is(.space) or event.is(.backspace)) {
            // The field takes characters, Space and Backspace, and nothing else.
            _ = self.line.handleKey(event);
        }
        return .stay;
    }

    pub fn view(self: *const TextEntry, ui: *kit.Ui) void {
        ui.hints(&.{
            .{ .key = "ent", .action = "commit" },
            .{ .key = "bksp", .action = "delete" },
            .{ .key = "ctrl+u", .action = "clear" },
        });
        const lines = ui.column().gap(.small);
        for (0..self.count) |index| {
            _ = lines.child(ui.text(self.committed[index][0..self.committed_length[index]]).color(if (index == 0) .name else .text));
        }
        ui.add(.{
            ui.input(&self.line, "~$"),
            ui.column().padding(.small).gap(.medium).children(.{
                ui.textf("{d} of {d} characters", .{ self.line.text().len, limit }),
                lines,
            }),
        });
    }
};

pub const demo = Demo.of(TextEntry, .{
    .info = .{
        .name = "Text entry",
        .category = .input,
        .terms = &.{ "drawTextField", "typing", "field", "input" },
        .use = "Typing into a field. Plain letters type, so they cannot move.",
        .keys = "Type fxzc: they appear as text. Backspace deletes, Ctrl+U clears, Enter commits.",
        .result = "The field stops at 30 characters. Committed lines list below, newest first.",
    },
    .file = "text_entry",
});
