//! Fonts: the three sizes of the kit's monospaced font.

const kit = @import("kit");
const Demo = @import("../demo.zig").Demo;
const Reply = @import("../demo.zig").Reply;

const Choice = struct { name: []const u8, font: kit.ui.Font };
const fonts = [_]Choice{
    .{ .name = "kit.small", .font = .small },
    .{ .name = "kit.mono", .font = .mono },
    .{ .name = "kit.clock", .font = .clock },
};

const Fonts = struct {
    chosen: usize = 1,

    pub fn handleKey(self: *Fonts, event: kit.KeyEvent) Reply {
        if (!event.down) return .stay;
        if (event.is(.esc)) return .leave;
        if (kit.nav(event)) |to| switch (to) {
            .left, .up => self.chosen = (self.chosen + fonts.len - 1) % fonts.len,
            .right, .down => self.chosen = (self.chosen + 1) % fonts.len,
            else => {},
        };
        return .stay;
    }

    pub fn view(self: *const Fonts, ui: *kit.Ui) void {
        ui.hints(&.{
            .{ .key = "z/c", .action = "font" },
            .{ .key = "esc", .action = "back" },
        });
        const choice = fonts[self.chosen];
        const face = choice.font.face();
        ui.add(ui.column().padding(.small).gap(.large).children(.{
            ui.text("14:07 Qubix").font(choice.font).color(.name),
            ui.column().gap(.small).children(.{
                ui.text(choice.name).color(.highlight),
                ui.textf("advance {d}  cap height {d}", .{ face.advance, face.cap_height }),
                ui.textf("{d} characters a line", .{@divTrunc(kit.width, face.advance)}),
            }),
        }));
    }
};

pub const demo = Demo.of(Fonts, .{
    .info = .{
        .name = "Fonts",
        .category = .style,
        .kind = .helper,
        .api = &.{ "mono", "small", "clock", "Font" },
        .terms = &.{ "measure", "text" },
        .use = "One typeface in three sizes: small labels, body text and the big clock.",
        .keys = "Z/C switches between small, mono and clock.",
        .result = "Mono fits 40 characters on a line. Measures stay the same at every scale.",
    },
    .file = "fonts",
});
