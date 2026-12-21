//! Opens Invite on its own: find a guest, write the invitation, check it and send it.
//!
//!     zig build examples        builds invite in zig-out/bin, with tools and counter
//!     zig build test            runs its tests with the kit's
const std = @import("std");
const kit = @import("kit");
const Invite = @import("invite.zig").Invite;

test {
    _ = @import("invite.zig");
}

pub fn main(init: std.process.Init) !void {
    var invite: Invite = .{};
    try kit.run(init, &invite);
}
