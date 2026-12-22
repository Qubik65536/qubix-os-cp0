//! A stopwatch. It pauses when its screen closes, and asks for time only while it runs.
const kit = @import("kit");

pub const Stopwatch = struct {
    elapsed_ms: u64 = 0,
    running: bool = false,

    const Keys = kit.Bindings(enum { toggle, back });

    /// Enter starts or pauses, and its hint says which.
    fn keys(self: *const Stopwatch) Keys {
        return .init(.{
            .toggle = .press(.enter, if (self.running) "Pause" else "Start"),
            .back = .press(.esc, "Back"),
        });
    }

    pub fn handleKey(self: *Stopwatch, event: kit.KeyEvent) kit.Action {
        switch (self.keys().match(event) orelse return .none) {
            .toggle => self.running = !self.running,
            .back => {
                self.running = false;
                return .back;
            },
        }
        return .none;
    }

    pub fn tickInterval(self: *const Stopwatch) ?u32 {
        return if (self.running) 100 else null;
    }

    pub fn tick(self: *Stopwatch, elapsed_ms: u32) void {
        if (self.running) self.elapsed_ms +|= elapsed_ms;
    }

    pub fn view(self: *const Stopwatch, b: kit.Builder) kit.Screen {
        return .{
            .title = "Stopwatch",
            .body = b.textf("{d} ms", .{self.elapsed_ms}),
            .hints = self.keys().hints(),
        };
    }
};
