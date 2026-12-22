//! A new contact: a name, a city found by typing its start, and how often to send news. Enter
//! checks the form and asks before saving. Both fields take English or Pinyin.
const std = @import("std");
const kit = @import("kit");

/// The cities the City field finds, in English and in Chinese.
pub const cities = [_][]const u8{ "Lima", "Lisbon", "Lyon", "Osaka", "Oslo", "北京", "上海" };

/// The cities whose name starts with the typed text, whatever the case of its letters.
fn matches(typed: []const u8, found: *[cities.len][]const u8) [][]const u8 {
    var count: usize = 0;
    for (cities) |city| {
        if (typed.len == 0 or !std.ascii.startsWithIgnoreCase(city, typed)) continue;
        found[count] = city;
        count += 1;
    }
    return found[0..count];
}

pub const Contact = struct {
    pub const Fields = kit.Form(.{
        .name = kit.field("Name", kit.TextField.init(24)),
        .city = kit.field("City", kit.TextField.init(24)),
        // A shorter hint than "Choose", so that Esc's still fits in the bar.
        .news = kit.field("News", kit.ChoiceState{
            .labels = &.{ "None", "Weekly", "Daily" },
            .keys = kit.ChoiceState.default_keys.relabel(.previous, "Set"),
        }),
    });

    form: Fields = .{},
    /// Why the form can't be saved yet. It shows until a field changes.
    problem: ?[]const u8 = null,
    question: ?kit.Confirmation = null,
    /// Contacts saved since the screen opened. This example keeps no file.
    saved: usize = 0,

    const keys = kit.Bindings(enum { save, back }).init(.{
        .save = .press(.enter, "Save"),
        .back = .press(.esc, "Back"),
    });

    /// Checks each field before the question: a field that is wrong gets the focus and a mark.
    fn check(self: *Contact) void {
        var found: [cities.len][]const u8 = undefined;
        const city = matches(self.form.value(.city), &found);
        if (std.mem.trim(u8, self.form.value(.name), " ").len == 0) {
            self.problem = "Type a name.";
            self.form.reject(.name);
        } else if (city.len != 1) {
            self.problem = if (city.len == 0) "No city starts so." else "Type more of the city.";
            self.form.reject(.city);
        } else {
            self.form.control(.city).setText(city[0]);
            self.question = .init(.{
                .message = "Save this contact?",
                .confirm_label = "Save",
                .cancel_label = "Edit",
                .default_choice = .confirm,
                .order = .confirm_first,
            });
        }
    }

    pub fn handleKey(self: *Contact, event: kit.KeyEvent) kit.Action {
        if (self.question) |*question| {
            switch (question.handleKey(event)) {
                .pending => return .none,
                .cancelled => {},
                .confirmed => {
                    self.saved += 1;
                    self.form = .{};
                },
            }
            self.question = null;
            return .none;
        }
        switch (self.form.handleKey(event)) {
            .changed => {
                self.problem = null;
                return .none;
            },
            .used => return .none,
            .ignored => {},
        }
        switch (keys.match(event) orelse return .none) {
            .save => self.check(),
            .back => return .back,
        }
        return .none;
    }

    /// The line under the form: what is wrong, the cities that match, or what was saved.
    fn status(self: *const Contact, b: kit.Builder) kit.Element {
        if (self.problem) |problem| return b.text(problem).color(.highlight);
        if (self.form.focus == .city) {
            var found: [cities.len][]const u8 = undefined;
            const city = matches(self.form.value(.city), &found);
            if (city.len == 0) return b.text("Type the start of a city.");
            var line = b.format("{d} Found:", .{city.len});
            for (city) |each| line = b.format("{s} {s}", .{ line, each });
            return b.text(line).ellipsis();
        }
        return b.textf("{d} Saved", .{self.saved});
    }

    pub fn view(self: *const Contact, b: kit.Builder) kit.Screen {
        const typing = self.form.textFocus();
        return .{
            .title = if (typing) |field| b.format("Contact {s}", .{field.language().label()}) else "Contact",
            .body = b.column(.{ self.form.view(b), b.spacer(), self.status(b).paddingX(.small) }),
            .focus = typing,
            .hints = self.form.hints().concat(keys.hints()),
            .modal = if (self.question) |*question| b.dialog(question) else null,
        };
    }
};
