//! Alignment: text from the left, centred, or from the right.

const kit = @import("kit");
const Demo = @import("../demo.zig").Demo;
const Reply = @import("../demo.zig").Reply;

const sample = "Battery 82%";

const Alignment = struct {
    side: kit.ui.Justify = .start,

    pub fn handleKey(self: *Alignment, event: kit.KeyEvent) Reply {
        if (!event.down) return .stay;
        if (event.is(.esc)) return .leave;
        if (kit.nav(event)) |to| switch (to) {
            .left => self.side = if (self.side == .end) .center else .start,
            .right => self.side = if (self.side == .start) .center else .end,
            else => {},
        };
        return .stay;
    }

    pub fn view(self: *const Alignment, ui: *kit.Ui) void {
        ui.hints(&.{
            .{ .key = "Z/C", .action = "Align" },
            .{ .key = "Esc", .action = "Back" },
        });
        const code = switch (self.side) {
            .center => "x + (width - text width) / 2",
            .end => "x + width - text width",
            else => "x",
        };
        ui.add(ui.column().padding(.large).gap(.large).children(.{
            ui.row().height(kit.ui.row_height).alignment(.center).justify(self.side).paddingX(.medium).border(.main)
                .child(ui.text(sample).color(.name)),
            ui.text(code).color(.highlight),
        }));
    }
};

pub const demo = Demo.of(Alignment, .{
    .info = .{
        .name = "Alignment",
        .category = .style,
        .kind = .helper,
        .api = &.{ "Justify", "Align" },
        .terms = &.{ "drawRightAligned", "measure", "centre", "center" },
        .use = "Numbers line up on the right, titles on the left, single words in the middle.",
        .keys = "Z/C moves the text left, centre and right.",
        .result = "The width comes from measure, so centring is plain arithmetic.",
    },
    .file = "alignment",
});
