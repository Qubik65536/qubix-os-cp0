//! Rating: a few stars that Z and C add or remove. Zero clears it.

const kit = @import("kit");
const Demo = @import("../demo.zig").Demo;
const Reply = @import("../demo.zig").Reply;
const control = @import("../control.zig");

const Rating = struct {
    control: control.Control(enum { normal, three_stars, disabled }) = .{},
    // The kit's state counts the stars, stays within zero and the most, and gives the hint.
    stars: kit.StepperState = .init(.{ .max = 5, .value = 3, .keys = kit.StepperState.default_keys.group(.less, .more, "-/+") }),

    /// The guide picked another state.
    pub fn stateChanged(self: *Rating) void {
        self.stars.max = if (self.control.state() == .three_stars) 3 else 5;
        self.stars.value = @min(self.stars.value, self.stars.max);
        self.stars.disabled = self.control.disabled();
    }

    pub fn handleKey(self: *Rating, event: kit.KeyEvent) Reply {
        if (self.control.handleKey(event)) |reply| return reply;
        switch (self.stars.handleKey(event)) {
            .ignored => {},
            .used => self.control.result = if (self.stars.disabled) control.disabled_result else if (self.stars.value == 0) "Rating Cleared" else "",
            .changed => self.control.result = if (self.stars.value == 0) "Rating Cleared" else "",
        }
        return .stay;
    }

    pub fn view(self: *const Rating, ui: *kit.Ui) void {
        const stars: usize = @intCast(self.stars.value);
        const most: usize = @intCast(self.stars.max);
        ui.addHints(self.stars.hints());
        self.control.view(ui, &.{}, ui.column().alignment(.center).gap(.medium).children(.{
            ui.rating(stars, most, .{ .disabled = self.stars.disabled }),
            ui.textf("{d} of {d}", .{ stars, most }).color(.name),
        }));
    }
};

pub const demo = Demo.of(Rating, .{
    .info = .{
        .name = "Rating",
        .category = .actions,
        .kind = .component,
        .api = &.{ "ui.rating", "StepperState" },
        .terms = &.{ "stars", "favourite", "score" },
        .use = "Give a quick score, such as for a track.",
        .keys = "Z/C removes or adds a star.",
        .result = "It stops at zero and at the most stars. Zero clears the rating.",
    },
    .file = "rating",
});
