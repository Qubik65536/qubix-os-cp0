//! Tells a radio that misses once from one that has failed.
//!
//! One look at the chip can go wrong without a reason to stop, so the next one simply tries again. A chip that goes on failing
//! would otherwise look like a quiet channel, or like one that is never free.

const std = @import("std");

/// Looks at the chip that failed one after another, without a good one in between.
pub const Trouble = struct {
    looks: u8 = 0,
    since_ms: u64 = 0,
    last_ms: u64 = 0,

    const lasting_ms = 1000;
    /// A system that stood still for a second must not turn one or two bad looks into a fault.
    const lasting_looks = 5;

    /// Several failures at one time are one look.
    pub fn note(self: *Trouble, now_ms: u64) void {
        if (self.hasFailedAt(now_ms)) return;
        if (self.looks == 0) self.since_ms = now_ms;
        self.looks +|= 1;
        self.last_ms = now_ms;
    }

    /// The last look failed, so nobody knows what the chip does.
    pub fn isOpen(self: *const Trouble) bool {
        return self.looks > 0;
    }

    pub fn hasFailedAt(self: *const Trouble, now_ms: u64) bool {
        return self.isOpen() and self.last_ms == now_ms;
    }

    /// The chip has to be set up again.
    pub fn isLasting(self: *const Trouble) bool {
        return self.looks >= lasting_looks and self.last_ms - self.since_ms >= lasting_ms;
    }
};

test "a fault lasts only after some looks and some time" {
    var trouble: Trouble = .{};
    for (0..20) |_| trouble.note(500);
    try std.testing.expect(trouble.isOpen() and !trouble.isLasting());
    // The system stood still.
    trouble.note(9000);
    try std.testing.expect(!trouble.isLasting());
    trouble = .{};
    for (0..20) |step| trouble.note(step * 50);
    try std.testing.expect(!trouble.isLasting());
    trouble.note(1000);
    try std.testing.expect(trouble.isLasting());
}
