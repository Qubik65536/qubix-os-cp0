//! Description list: labels and values aligned, with long values shortened.

const kit = @import("kit");
const Demo = @import("../demo.zig").Demo;
const Reply = @import("../demo.zig").Reply;
const control = @import("../control.zig");

const labels = [_][]const u8{ "Title", "Album", "Length" };

const DescriptionList = struct {
    control: control.Control(enum { normal, long_value, disabled }) = .{},
    property: kit.TabsState = .{ .vertical = true },

    fn values(self: *const DescriptionList) [labels.len][]const u8 {
        const long = self.control.state() == .long_value;
        return .{ if (long) "A very long title that does not fit on this line" else "Night train", "Platforms", "3:18" };
    }

    pub fn handleKey(self: *DescriptionList, event: kit.KeyEvent) Reply {
        if (self.control.handleKey(event)) |reply| return reply;
        if (control.rowStep(event) == 0 or self.control.refused()) return .stay;
        _ = self.property.handleKey(event, labels.len);
        // The result line shows the start of a value that the list shortens.
        const value = self.values()[self.property.selected];
        self.control.result = if (value.len > 24) value[0..24] else "";
        return .stay;
    }

    pub fn view(self: *const DescriptionList, ui: *kit.Ui) void {
        const shown = self.values();
        self.control.view(ui, &.{.{ .key = "f/x", .action = "select" }}, ui.descriptionList(&labels, &shown, .{
            .selected = if (self.control.disabled()) null else self.property.selected,
        }).fillWidth());
    }
};

pub const demo = Demo.of(DescriptionList, .{
    .info = .{
        .name = "Description list",
        .category = .data,
        .kind = .component,
        .api = &.{"ui.descriptionList"},
        .terms = &.{ "properties", "details", "key value", "info" },
        .use = "Named properties of one thing, such as a track.",
        .keys = "F/X selects a property.",
        .result = "Long values end in ... and the labels stay aligned.",
    },
    .file = "description_list",
});
