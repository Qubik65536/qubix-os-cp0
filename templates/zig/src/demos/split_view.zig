//! Split view: two panes side by side, with a divider you can move.

const kit = @import("kit");
const Demo = @import("../demo.zig").Demo;
const Reply = @import("../demo.zig").Reply;
const control = @import("../control.zig");

/// The left pane's share, in tenths. Neither pane gets less than three.
const smallest = 3;
const largest = 10 - smallest;

const SplitView = struct {
    control: control.Control(enum { normal, stacked, disabled }) = .{},
    share: i32 = 5,

    pub fn handleKey(self: *SplitView, event: kit.KeyEvent) Reply {
        if (self.control.handleKey(event)) |reply| return reply;
        if (control.step(event) == 0 or self.control.refused()) return .stay;
        self.share = control.adjust(self.share, 1, smallest, largest, event);
        self.control.result = if (self.share == smallest or self.share == largest) "Smallest Pane Reached" else "";
        return .stay;
    }

    pub fn view(self: *const SplitView, ui: *kit.Ui) void {
        self.control.view(ui, &.{.{ .key = "Z/C", .action = "Resize" }}, ui.splitView(ui.text("Files").color(.name), ui.text("Preview").color(.name), .{
            .share = @intCast(self.share * 10),
            .stacked = self.control.state() == .stacked,
            .disabled = self.control.disabled(),
        }));
    }
};

pub const demo = Demo.of(SplitView, .{
    .info = .{
        .name = "Split View",
        .category = .views,
        .kind = .component,
        .api = &.{"ui.splitView"},
        .terms = &.{ "panes", "divider", "preview", "columns" },
        .use = "Show two things side by side, such as files and a preview.",
        .keys = "Z/C moves the divider.",
        .result = "Neither pane gets smaller than three tenths.",
    },
    .file = "split_view",
});
