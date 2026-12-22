//! Volume and Brightness in one form. A change waits here as a pending value: this example
//! writes nothing to the device.
const kit = @import("kit");

pub const Preferences = struct {
    pub const Controls = kit.Form(.{
        .volume = kit.field("Volume", kit.SliderState.init(.{ .min = 0, .max = 100, .step = 10, .value = 70 })),
        .brightness = kit.field("Brightness", kit.SliderState.init(.{ .min = 0, .max = 100, .step = 5, .value = 40 })),
    });

    controls: Controls = .{},
    pending_volume: ?i32 = null,
    pending_brightness: ?i32 = null,

    const keys = kit.Bindings(enum { back }).init(.{ .back = .press(.esc, "Back") });

    pub fn handleKey(self: *Preferences, event: kit.KeyEvent) kit.Action {
        switch (self.controls.handleKey(event)) {
            .changed => |field| {
                switch (field) {
                    .volume => self.pending_volume = self.controls.value(.volume),
                    .brightness => self.pending_brightness = self.controls.value(.brightness),
                }
                return .none;
            },
            .used => return .none,
            .ignored => {},
        }
        if (keys.match(event) != null) return .back;
        return .none;
    }

    /// The values that wait to be applied, for the line under the form.
    fn pending(self: *const Preferences, b: kit.Builder) []const u8 {
        if (self.pending_volume == null and self.pending_brightness == null) return "Nothing to Apply";
        return b.format("To Apply:{s}{s}", .{
            if (self.pending_volume) |volume| b.format(" Volume {d}%", .{volume}) else "",
            if (self.pending_brightness) |brightness| b.format(" Brightness {d}%", .{brightness}) else "",
        });
    }

    pub fn view(self: *const Preferences, b: kit.Builder) kit.Screen {
        return .{
            .title = "Preferences",
            .body = b.column(.{
                b.form(&self.controls),
                b.spacer(),
                b.text(self.pending(b)).ellipsis().paddingX(.small),
            }),
            .hints = self.controls.hints().concat(keys.hints()),
        };
    }
};
