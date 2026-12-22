//! Page dots: which page of several is showing, at the right of the hint bar. The pages turn with L
//! and M and go round, as on Home.

const kit = @import("kit");
const Demo = @import("../demo.zig").Demo;
const Reply = @import("../demo.zig").Reply;

const labels = [_][]const u8{ "Page  L/M", "Pages  F/X" };
const most = 6;

const PageDots = struct {
    pages: kit.TabsState = .{ .pages = true },
    count: usize = 3,

    pub fn handleKey(self: *PageDots, event: kit.KeyEvent) Reply {
        if (self.pages.handleKey(event, self.count) != null) return .stay;
        if (!event.down) return .stay;
        switch (kit.nav(event) orelse return .stay) {
            .up => self.count = @min(self.count + 1, most),
            .down => {
                self.count = @max(self.count - 1, 1);
                self.pages.selected = @min(self.pages.selected, self.count - 1);
            },
            .left, .right, .enter => {},
            .back => return .leave,
        }
        return .stay;
    }

    pub fn view(self: *const PageDots, ui: *kit.Ui) void {
        ui.hints(&.{
            .{ .key = "L/M", .action = "Page" },
            .{ .key = "F/X", .action = "Pages" },
        });
        ui.pages(self.count, self.pages.selected);
        const values = [_][]const u8{
            ui.print("{d} of {d}", .{ self.pages.selected + 1, self.count }),
            ui.print("{d}", .{self.count}),
        };
        ui.add(.{
            ui.column().padding(.small).gap(.large).children(.{
                ui.text("Pages: a Count and the Current One").color(.highlight),
                ui.descriptionList(&labels, &values, .{}),
            }),
            ui.spacer(),
            // Over the dots, at the right end of the hint bar.
            ui.row().justify(.end).padding(.small).child(ui.text("Live Demo  v").color(.highlight)),
        });
    }
};

pub const demo = Demo.of(PageDots, .{
    .info = .{
        .name = "Page Dots",
        .category = .widgets,
        .kind = .component,
        .api = &.{ "ui.pages", "PageIndicator", "TabsState.pages" },
        .terms = &.{"drawHintBar"},
        .use = "Shows that a screen has more pages, and which one you are on.",
        .keys = "L/M or Z/C turns the pages, which go round. F/X adds or removes one, up to six.",
        .result = "The highlighted dot follows the page. A held key stops at the last one.",
    },
    .file = "page_dots",
});
