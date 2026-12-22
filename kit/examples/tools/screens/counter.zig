//! A single quantity with a question before it is reset. It runs on its own or inside Tools.
const kit = @import("kit");
const CounterRow = @import("../components/counter_row.zig").CounterRow;

pub const Counter = struct {
    parts: CounterRow = .init("Parts", 7),
    /// The reset question while it is open. It has every key until it is answered.
    question: ?kit.Confirmation = null,
    /// The counter's own keys. An app can give it others, and the hints follow.
    keys: Keys = default_keys,

    pub const Keys = kit.Bindings(enum { reset, back });

    pub const default_keys: Keys = .init(.{
        .reset = .press(.enter, "Reset"),
        .back = .press(.esc, "Back"),
    });

    pub fn handleKey(self: *Counter, event: kit.KeyEvent) kit.Action {
        if (self.question) |*question| {
            switch (question.handleKey(event)) {
                .pending => return .none,
                .cancelled => {},
                .confirmed => self.parts.count.value = 0,
            }
            // The Esc that closes the question can't also leave the counter.
            self.question = null;
            return .none;
        }
        switch (self.parts.count.handleKey(event)) {
            .changed, .used => return .none,
            .ignored => {},
        }
        switch (self.keys.match(event) orelse return .none) {
            .reset => self.question = .init(.{
                .message = "Reset the count?",
                .confirm_label = "Reset",
                .cancel_label = "Keep",
                // Keep is selected first, so a second Enter keeps the count.
                .default_choice = .cancel,
            }),
            .back => return .back,
        }
        return .none;
    }

    pub fn view(self: *const Counter, b: kit.Builder) kit.Screen {
        return .{
            .title = "Parts",
            .body = self.parts.view(b, false),
            .hints = self.parts.count.hints().concat(self.keys.hints()),
            .modal = if (self.question) |*question| b.dialog(question) else null,
        };
    }
};
