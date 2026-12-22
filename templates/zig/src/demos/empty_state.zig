//! Empty state: what a list says when nothing is in it, and how to get out of it.

const std = @import("std");
const kit = @import("kit");
const Demo = @import("../demo.zig").Demo;
const Reply = @import("../demo.zig").Reply;

const names = [_][]const u8{ "Settings", "Files", "Terminal", "Network" };
/// The first match is always the selected one here.
const first_match: kit.ListState = .{};

fn filter(query: []const u8, buffer: *[names.len][]const u8) []const []const u8 {
    var count: usize = 0;
    for (names) |name| {
        if (std.ascii.findIgnoreCase(name, query) == null) continue;
        buffer[count] = name;
        count += 1;
    }
    return buffer[0..count];
}

fn startingQuery() kit.TextField {
    var field: kit.TextField = .init(24);
    field.setText("zz");
    return field;
}

const EmptyState = struct {
    query: kit.TextField = startingQuery(),

    pub fn handleKey(self: *EmptyState, event: kit.KeyEvent) Reply {
        if (!event.down) return .stay;
        if (event.is(.esc)) return .leave;
        // As in the other templates, the field takes letters, even with Alt, and Backspace.
        var plain = event;
        plain.alt = false;
        if ((event.key == .character and !event.ctrl) or event.is(.backspace)) _ = self.query.handleKey(plain);
        return .stay;
    }

    pub fn view(self: *const EmptyState, ui: *kit.Ui) void {
        var buffer: [names.len][]const u8 = undefined;
        const found = filter(self.query.text(), &buffer);
        ui.title("Find");
        ui.hints(&.{
            .{ .key = "Bksp", .action = "Clear" },
            .{ .key = "Esc", .action = "Back" },
        });
        ui.add(.{
            ui.input(&self.query, "~$"),
            if (found.len > 0) ui.list(&first_match, found, .{}) else ui.emptyState("No app has this in its name.", .{
                .detail = "Say what is missing and how to fix it: Backspace clears the filter.",
            }),
        });
    }
};

pub const demo = Demo.of(EmptyState, .{
    .info = .{
        .name = "Empty State",
        .category = .widgets,
        .kind = .component,
        .api = &.{ "ui.emptyState", "ui.list", "ListState" },
        .terms = &.{ "empty", "no results", "nothing found" },
        .use = "A list with nothing to show still explains itself and offers the way back.",
        .keys = "Backspace clears the filter and the list returns. Type to empty it again.",
        .result = "The message replaces the rows. The text field keeps what you typed.",
    },
    .file = "empty_state",
});
