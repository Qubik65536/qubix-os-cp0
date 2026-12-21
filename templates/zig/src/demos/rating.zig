//! Rating: a few stars that Z and C add or remove. Zero clears it.

const kit = @import("kit");
const Demo = @import("../demo.zig").Demo;
const Reply = @import("../demo.zig").Reply;
const control = @import("../control.zig");

const Rating = struct {
    control: control.Control(enum { normal, three_stars, disabled }) = .{},
    stars: i32 = 3,

    fn most(self: *const Rating) i32 {
        return if (self.control.state() == .three_stars) 3 else 5;
    }

    /// The guide picked another state.
    pub fn stateChanged(self: *Rating) void {
        self.stars = @min(self.stars, self.most());
    }

    pub fn handleKey(self: *Rating, event: kit.KeyEvent) Reply {
        if (self.control.handleKey(event)) |reply| return reply;
        if (control.step(event) == 0 or self.control.refused()) return .stay;
        self.stars = control.adjust(self.stars, 1, 0, self.most(), event);
        self.control.result = if (self.stars == 0) "Rating cleared" else "";
        return .stay;
    }

    pub fn view(self: *const Rating, ui: *kit.Ui) void {
        self.control.view(ui, &.{.{ .key = "z/c", .action = "-/+" }}, ui.column().alignment(.center).gap(.medium).children(.{
            ui.rating(@intCast(self.stars), @intCast(self.most()), .{ .disabled = self.control.disabled() }),
            ui.textf("{d} of {d}", .{ self.stars, self.most() }).color(.name),
        }));
    }
};

pub const demo = Demo.of(Rating, .{
    .info = .{
        .name = "Rating",
        .category = .actions,
        .kind = .component,
        .api = &.{"ui.rating"},
        .terms = &.{ "stars", "favourite", "score" },
        .use = "A quick score, such as for a track.",
        .keys = "Z/C removes or adds a star.",
        .result = "It stops at zero and at the most stars. Zero clears the rating.",
    },
    .file = "rating",
});
