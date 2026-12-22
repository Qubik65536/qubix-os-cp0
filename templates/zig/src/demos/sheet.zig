//! Sheet: details that slide over a list, leaving a strip of it visible.

const kit = @import("kit");
const Demo = @import("../demo.zig").Demo;
const Reply = @import("../demo.zig").Reply;
const control = @import("../control.zig");

const tracks = [_][]const u8{ "Night Train", "Harbour Lights", "Slow River" };
/// The details are those of the first track, which stays selected.
const first_track: kit.ListState = .{};

const Sheet = struct {
    control: control.Control(enum { normal, expanded, disabled }) = .{},
    open: bool = false,

    pub fn handleKey(self: *Sheet, event: kit.KeyEvent) Reply {
        if (!event.down) return .stay;
        if (event.is(.esc)) {
            if (!self.open) return .leave;
            self.open = false;
            self.control.result = "Closed";
            return .stay;
        }
        if (self.control.handleKey(event)) |reply| return reply;
        if (!event.is(.enter) or self.control.refused()) return .stay;
        self.open = !self.open;
        self.control.result = if (self.open) "Details Open" else "Closed";
        return .stay;
    }

    pub fn view(self: *const Sheet, ui: *kit.Ui) void {
        const list = ui.list(&first_track, &tracks, .{ .disabled = self.control.disabled() }).fillWidth();
        self.control.view(ui, &.{.{ .key = "Ent", .action = if (self.open) "Close" else "Details" }}, list);
        // Expanded shows more, so it covers more of the list.
        if (self.open) ui.sheet(list, ui.column().gap(.medium).children(.{
            ui.text("Night Train  3:18  FLAC"),
            if (self.control.state() == .expanded) ui.text("Album: Platforms, 2024").color(.text) else null,
        }));
    }
};

pub const demo = Demo.of(Sheet, .{
    .info = .{
        .name = "Sheet",
        .category = .views,
        .kind = .component,
        .api = &.{ "ui.sheet", "ui.list" },
        .terms = &.{ "bottom sheet", "details", "drawer", "panel" },
        .use = "Show details of one item, such as a track, without leaving the list.",
        .keys = "Enter opens or closes; Esc closes.",
        .result = "A strip of the list always stays visible above it.",
    },
    .file = "sheet",
});
