//! Page dots: which page of several is showing, at the right of the hint bar.

const kit = @import("kit");
const Demo = @import("../demo.zig").Demo;
const Reply = @import("../demo.zig").Reply;

const labels = [_][]const u8{ "Page  z/c", "Pages  f/x" };
const most = 6;

const PageDots = struct {
    count: usize = 3,
    current: usize = 0,

    pub fn handleKey(self: *PageDots, event: kit.KeyEvent) Reply {
        if (!event.down) return .stay;
        switch (kit.nav(event) orelse return .stay) {
            .left => self.current -|= 1,
            .right => self.current = @min(self.current + 1, self.count - 1),
            .up => self.count = @min(self.count + 1, most),
            .down => {
                self.count = @max(self.count - 1, 1);
                self.current = @min(self.current, self.count - 1);
            },
            .enter => {},
            .back => return .leave,
        }
        return .stay;
    }

    pub fn view(self: *const PageDots, ui: *kit.Ui) void {
        ui.hints(&.{
            .{ .key = "z/c", .action = "page" },
            .{ .key = "f/x", .action = "pages" },
        });
        ui.pages(self.count, self.current);
        const values = [_][]const u8{
            ui.print("{d} of {d}", .{ self.current + 1, self.count }),
            ui.print("{d}", .{self.count}),
        };
        ui.add(.{
            ui.column().padding(.small).gap(.large).children(.{
                ui.text("pages: a count and the current one").color(.highlight),
                ui.descriptionList(&labels, &values, .{}),
            }),
            ui.spacer(),
            // Over the dots, at the right end of the hint bar.
            ui.row().justify(.end).padding(.small).child(ui.text("live demo  v").color(.highlight)),
        });
    }
};

pub const demo = Demo.of(PageDots, .{
    .info = .{
        .name = "Page dots",
        .category = .widgets,
        .kind = .component,
        .api = &.{ "ui.pages", "PageIndicator" },
        .terms = &.{"drawHintBar"},
        .use = "Shows that a screen has more pages, and which one you are on.",
        .keys = "Z/C changes the page. F/X adds or removes pages, from one to six.",
        .result = "The highlighted dot follows the page. One page still shows one dot.",
    },
    .file = "page_dots",
});
