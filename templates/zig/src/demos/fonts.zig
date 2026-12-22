//! Fonts: the three sizes of the kit's monospaced font.

const kit = @import("kit");
const Demo = @import("../demo.zig").Demo;
const Reply = @import("../demo.zig").Reply;

/// A font, a sample that it can draw whole, and the characters it has.
const Choice = struct { name: []const u8, font: kit.ui.Font, sample: []const u8, has: []const u8 };
const fonts = [_]Choice{
    .{ .name = "kit.small", .font = .small, .sample = "14:07 Qubix", .has = "has ASCII and Chinese." },
    .{ .name = "kit.mono", .font = .mono, .sample = "14:07 Qubix", .has = "has ASCII and Chinese." },
    .{ .name = "kit.clock", .font = .clock, .sample = "14:07", .has = "has 0 to 9 and : only." },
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
            .{ .key = "Z/C", .action = "Font" },
            .{ .key = "Esc", .action = "Back" },
        });
        const choice = fonts[self.chosen];
        const face = choice.font.face();
        ui.add(ui.column().padding(.small).gap(.large).children(.{
            ui.text(choice.sample).font(choice.font).color(.name),
            ui.column().gap(.small).children(.{
                ui.textf("{s}, {s}", .{ choice.name, choice.has }).color(.highlight),
                ui.textf("Advance {d}  Cap Height {d}", .{ face.advance, face.cap_height }),
                ui.textf("{d} Characters a Line", .{@divTrunc(kit.width, face.advance)}),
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
        .use = "Write with one typeface in three sizes: small labels, body text and the big clock.",
        .keys = "Z/C switches between small, mono and clock.",
        .result = "Mono fits 40 characters a line. Clock has digits and : only.",
    },
    .file = "fonts",
});
