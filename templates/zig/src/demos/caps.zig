//! Caps: which add-on board is on the device, LoRa, CC1101 or none.

const std = @import("std");
const kit = @import("kit");
const Demo = @import("../demo.zig").Demo;
const Reply = @import("../demo.zig").Reply;

const Cap = struct { tag: []const u8, name: []const u8, unlocks: []const u8 };
const caps = [_]Cap{
    .{ .tag = "none", .name = "no cap", .unlocks = "Network, SSH and the other tools" },
    .{ .tag = "lora", .name = "LoRa cap", .unlocks = "Messages, Radio and GPS" },
    .{ .tag = "cc1101", .name = "CC1101 cap", .unlocks = "Sub-GHz listener and NFC" },
};

const Caps = struct {
    pub fn handleKey(_: *Caps, event: kit.KeyEvent) Reply {
        if (event.down and event.is(.esc)) return .leave;
        return .stay;
    }

    pub fn view(_: *const Caps, ui: *kit.Ui) void {
        ui.hint("esc", "back");
        const current = @tagName(ui.status.cap);
        const list = ui.column().gap(.medium);
        for (caps) |cap| {
            const on = std.mem.eql(u8, cap.tag, current);
            _ = list.child(ui.column().children(.{
                ui.text(cap.name).color(if (on) .highlight else .name),
                ui.text(cap.unlocks).font(.small),
            }));
        }
        ui.add(ui.column().grow().padding(.small).children(.{
            list,
            ui.spacer(),
            ui.text("Switch the cap in the emulator panel.").wrap(),
        }));
    }
};

pub const demo = Demo.of(Caps, .{
    .info = .{
        .name = "Caps",
        .category = .runtime,
        .kind = .helper,
        .api = &.{"Context.status"},
        .terms = &.{ "cap", "lora", "cc1101", "hardware" },
        .use = "Some apps need a cap. Show what works with the one attached.",
        .keys = "Switch caps in the emulator panel.",
        .result = "The highlighted line follows the cap event on the next frame.",
    },
    .file = "caps",
});
