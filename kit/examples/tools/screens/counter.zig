//! A single quantity with a question before it is reset. It runs on its own or inside Tools.
const kit = @import("kit");
const CounterRow = @import("../components/counter_row.zig").CounterRow;

pub const Counter = struct {
    parts: CounterRow = .{ .label = "Parts", .value = 7 },
    /// The reset question while it is open: Keep or Reset.
    question: ?kit.TabsState = null,
    /// The keys of the counter. An app can give it others, and the hints follow.
    keys: Keys = default_keys,

    pub const Keys = kit.Bindings(enum { less, more, reset, back });

    pub const default_keys: Keys = .init(.{
        .less = .repeatable(.left, "-"),
        .more = .repeatable(.right, "+"),
        .reset = .press(.enter, "reset"),
        .back = .press(.esc, "back"),
    });

    const answers = [_][]const u8{ "Keep", "Reset" };

    const question_keys = kit.Bindings(enum { previous, next, choose, keep }).init(.{
        .previous = .repeatable(.left, ""),
        .next = .repeatable(.right, ""),
        .choose = .press(.enter, "choose"),
        .keep = .press(.esc, "keep"),
    }).group(.previous, .next, "move");

    /// While the question is open it has every key, so the Esc that closes it can't also
    /// leave the counter.
    fn questionKey(self: *Counter, choice: *kit.TabsState, event: kit.KeyEvent) void {
        switch (question_keys.match(event) orelse return) {
            .previous, .next => _ = choice.handleKey(event, answers.len),
            .choose => {
                if (choice.selected == 1) self.parts.value = 0;
                self.question = null;
            },
            .keep => self.question = null,
        }
    }

    pub fn handleKey(self: *Counter, event: kit.KeyEvent) kit.Action {
        if (self.question) |*choice| {
            self.questionKey(choice, event);
            return .none;
        }
        switch (self.keys.match(event) orelse return .none) {
            .less => self.parts.decrement(),
            .more => self.parts.increment(),
            // Keep is selected first, so a second Enter keeps the count.
            .reset => self.question = .{},
            .back => return .back,
        }
        return .none;
    }

    pub fn view(self: *const Counter, b: kit.Builder) kit.Screen {
        return .{
            .title = "parts",
            .body = self.parts.view(b, false),
            .hints = self.keys.hints(),
            .modal = if (self.question) |*choice| .{
                .content = b.dialog("Reset the count?", &answers, choice),
                .hints = question_keys.hints(),
            } else null,
        };
    }
};
