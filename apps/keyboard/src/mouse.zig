//! Mouse mode: F/X/Z/C move the pointer faster the longer they are held, Space or Enter click and
//! drag while held, D holds the button until it is pressed again, Backspace and P are the right
//! and middle buttons, R and V scroll.

const std = @import("std");
const hid = @import("hid.zig");
const Output = @import("output.zig").Output;
const Press = @import("keys.zig").Press;

pub const Direction = enum { up, down, left, right };

/// The key that started a drag. Only that key ends it.
pub const DragSource = enum { space, enter, d };

/// How often a held direction moves the pointer.
pub const step_ms = 20;
/// The most steps that one tick makes up for, so that a late tick doesn't throw the pointer.
const max_steps = 25;

/// Counts a step moves after a direction has been held this long.
fn speed(held_ms: u32) i32 {
    return @intCast(@min(1 + held_ms / 100, 12));
}

fn direction(press: Press) ?Direction {
    if (press.key == .named) return switch (press.key.named) {
        .up => .up,
        .down => .down,
        .left => .left,
        .right => .right,
        else => null,
    };
    return switch (press.letter() orelse return null) {
        'f' => .up,
        'x' => .down,
        'z' => .left,
        'c' => .right,
        else => null,
    };
}

fn dragSource(press: Press) ?DragSource {
    if (press.is(.space)) return .space;
    if (press.is(.enter)) return .enter;
    if (press.isLetter('d')) return .d;
    return null;
}

pub const Mouse = struct {
    /// How long each direction has been held, or null when it is up.
    held: [4]?u32 = @splat(null),
    drag: ?DragSource = null,
    right: bool = false,
    middle: bool = false,
    /// Time that hasn't made a whole step yet.
    pending_ms: u32 = 0,

    pub fn buttons(self: *const Mouse) hid.Buttons {
        return .{ .left = self.drag != null, .right = self.right, .middle = self.middle };
    }

    pub fn isHeld(self: *const Mouse, which: Direction) bool {
        return self.held[@backingInt(which)] != null;
    }

    pub fn isMoving(self: *const Mouse) bool {
        for (self.held) |held| if (held != null) return true;
        return false;
    }

    fn stepOffset(self: *Mouse, step: u32) [2]i32 {
        var offset: [2]i32 = .{ 0, 0 };
        for (&self.held, 0..) |*held, index| {
            const time = held.* orelse continue;
            held.* = time +| step;
            const amount = speed(time);
            switch (@as(Direction, @fromBackingInt(@intCast(index)))) {
                .up => offset[1] -= amount,
                .down => offset[1] += amount,
                .left => offset[0] -= amount,
                .right => offset[0] += amount,
            }
        }
        return offset;
    }

    /// Space, Enter or D. A drag ends only with the key that started it.
    fn handleDrag(self: *Mouse, out: *Output, source: DragSource, press: Press) void {
        if (press.repeat) return;
        if (press.down) {
            if (self.drag) |current| {
                // Pressing D again drops a D drag. Anything else leaves the button down.
                if (current == .d and source == .d) self.drag = null;
            } else self.drag = source;
        } else if (self.drag == source and source != .d) {
            self.drag = null;
        }
        out.setButtons(self.buttons());
    }

    /// Returns whether the key belongs to Mouse.
    pub fn handle(self: *Mouse, out: *Output, press: Press) bool {
        if (direction(press)) |which| {
            const slot = &self.held[@backingInt(which)];
            if (!press.down) {
                slot.* = null;
            } else if (!press.repeat) {
                // A tap moves a little at once. Holding moves on every tick.
                slot.* = 0;
                const offset: [2]i32 = switch (which) {
                    .up => .{ 0, -2 },
                    .down => .{ 0, 2 },
                    .left => .{ -2, 0 },
                    .right => .{ 2, 0 },
                };
                out.move(offset[0], offset[1], 0);
            }
            return true;
        }
        if (dragSource(press)) |source| {
            self.handleDrag(out, source, press);
            return true;
        }
        if (press.is(.backspace) or press.isLetter('p')) {
            if (press.repeat) return true;
            if (press.is(.backspace)) self.right = press.down else self.middle = press.down;
            out.setButtons(self.buttons());
            return true;
        }
        if (press.isLetter('r') or press.isLetter('v')) {
            if (press.down) out.move(0, 0, if (press.isLetter('r')) 1 else -1);
            return true;
        }
        return false;
    }

    pub fn tick(self: *Mouse, out: *Output, elapsed_ms: u32) void {
        if (!self.isMoving()) {
            self.pending_ms = 0;
            return;
        }
        self.pending_ms +|= elapsed_ms;
        const steps = @min(self.pending_ms / step_ms, max_steps);
        self.pending_ms %= step_ms;
        var total: [2]i32 = .{ 0, 0 };
        for (0..steps) |_| {
            const offset = self.stepOffset(step_ms);
            total[0] += offset[0];
            total[1] += offset[1];
        }
        if (total[0] != 0 or total[1] != 0) out.move(total[0], total[1], 0);
    }

    /// Lets go of the buttons and stops moving, as when Modes opens or focus goes.
    pub fn release(self: *Mouse, out: *Output) void {
        self.* = .{};
        out.setButtons(.{});
    }
};

// Too large for the stack.
var test_output: Output = .{ .transport = .{ .simulated = .{} } };

fn startOutput() *Output {
    test_output = .{ .transport = .{ .simulated = .{ .delay_ms = 0 } } };
    test_output.transport.start(.usb);
    return &test_output;
}

fn named(key: @import("kit").NamedKey, down: bool, repeat: bool) Press {
    return .{ .key = .{ .named = key }, .down = down, .repeat = repeat };
}

fn letter(value: u8, down: bool, repeat: bool) Press {
    return .{ .key = .{ .character = value }, .down = down, .repeat = repeat };
}

test "a tap of Space clicks" {
    const out = startOutput();
    var mouse: Mouse = .{};
    _ = mouse.handle(out, named(.space, true, false));
    try std.testing.expect(out.buttons.left);
    _ = mouse.handle(out, named(.space, false, false));
    try std.testing.expect(out.buttons.isEmpty());
    try std.testing.expectEqual(2, out.sent);
}

test "holding a direction speeds up" {
    const out = startOutput();
    var mouse: Mouse = .{};
    _ = mouse.handle(out, letter('c', true, false));
    try std.testing.expectEqual(2, out.simulated().?.recent(0).?.report.mouse.x);
    mouse.tick(out, step_ms);
    const first = out.simulated().?.recent(0).?.report.mouse.x;
    mouse.tick(out, 400);
    mouse.tick(out, step_ms);
    const later = out.simulated().?.recent(0).?.report.mouse.x;
    try std.testing.expect(later > first);
    // Repeats of the key change nothing: the ticks move.
    const sent = out.sent;
    _ = mouse.handle(out, letter('c', true, true));
    try std.testing.expectEqual(sent, out.sent);
    _ = mouse.handle(out, letter('c', false, false));
    mouse.tick(out, 100);
    try std.testing.expectEqual(sent, out.sent);
    try std.testing.expect(!mouse.isMoving());
}

test "only the key that started a drag ends it" {
    const out = startOutput();
    var mouse: Mouse = .{};
    _ = mouse.handle(out, named(.space, true, false));
    // D during a Space drag has no effect, and Enter doesn't drop it.
    _ = mouse.handle(out, letter('d', true, false));
    _ = mouse.handle(out, letter('d', false, false));
    _ = mouse.handle(out, named(.enter, true, false));
    _ = mouse.handle(out, named(.enter, false, false));
    try std.testing.expectEqual(DragSource.space, mouse.drag.?);
    try std.testing.expect(out.buttons.left);
    _ = mouse.handle(out, named(.space, false, false));
    try std.testing.expect(!out.buttons.left);
}

test "D holds the button until it is pressed again, through key repeat" {
    const out = startOutput();
    var mouse: Mouse = .{};
    _ = mouse.handle(out, letter('d', true, false));
    for (0..10) |_| _ = mouse.handle(out, letter('d', true, true));
    _ = mouse.handle(out, letter('d', false, false));
    try std.testing.expect(out.buttons.left);
    // Taps of Space or Enter leave the button down.
    _ = mouse.handle(out, named(.space, true, false));
    _ = mouse.handle(out, named(.space, false, false));
    _ = mouse.handle(out, named(.enter, true, false));
    _ = mouse.handle(out, named(.enter, false, false));
    try std.testing.expect(out.buttons.left);
    _ = mouse.handle(out, letter('D', true, false));
    try std.testing.expect(!out.buttons.left);
    try std.testing.expectEqual(null, mouse.drag);
}

test "right, middle and both scroll directions" {
    const out = startOutput();
    var mouse: Mouse = .{};
    _ = mouse.handle(out, named(.backspace, true, false));
    try std.testing.expect(out.buttons.right);
    _ = mouse.handle(out, named(.backspace, false, false));
    _ = mouse.handle(out, letter('p', true, false));
    try std.testing.expect(out.buttons.middle);
    _ = mouse.handle(out, letter('p', false, false));
    try std.testing.expect(out.buttons.isEmpty());
    _ = mouse.handle(out, letter('r', true, false));
    try std.testing.expectEqual(1, out.simulated().?.recent(0).?.report.mouse.wheel);
    _ = mouse.handle(out, letter('v', true, false));
    _ = mouse.handle(out, letter('v', true, true));
    try std.testing.expectEqual(-1, out.simulated().?.recent(0).?.report.mouse.wheel);
    try std.testing.expectEqual(-1, out.simulated().?.recent(1).?.report.mouse.wheel);
}

test "letting go drops a drag and the first click after works" {
    const out = startOutput();
    var mouse: Mouse = .{};
    _ = mouse.handle(out, letter('d', true, false));
    _ = mouse.handle(out, letter('z', true, false));
    mouse.release(out);
    try std.testing.expect(out.buttons.isEmpty() and !mouse.isMoving());
    try std.testing.expect(out.simulated().?.computer.isIdle());
    _ = mouse.handle(out, named(.enter, true, false));
    try std.testing.expect(out.buttons.left);
    _ = mouse.handle(out, named(.enter, false, false));
    try std.testing.expect(out.buttons.isEmpty());
}
