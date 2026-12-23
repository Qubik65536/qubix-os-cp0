//! The pages around the conversations: Channels, which lists them, the form that joins or makes a
//! private one, Your Name, and Region. They change what saved.zig keeps, and say by an outcome what the app
//! has to do about it.

const std = @import("std");
const kit = @import("kit");
const airtime = @import("airtime.zig");
const channels = @import("channel.zig");
const links = @import("link.zig");
const public = @import("public.zig");
const Saved = @import("saved.zig").Saved;
const example = @import("saved.zig").example;

const Form = kit.Form(.{
    .name = kit.field("Name", kit.TextField.init(channels.max_name)),
    .password = kit.field("Password", kit.TextField.initPassword(channels.max_password)),
});

/// Without the input method: a name has letters, digits and signs, as in the official apps.
const NameForm = kit.Form(.{ .name = kit.field("Name", kit.TextField.initSecret(public.max_name)) });

pub const Outcome = union(enum) {
    /// The key is dealt with.
    none,
    /// Esc on the list.
    leave,
    open: channels.Id,
    /// The list of channels or the name has changed: keep it, and tell the link.
    changed,
    region: airtime.Region,
    /// For the user, for some seconds.
    say: []const u8,
};

pub const Page = enum { list, form, name, region };

pub const Pages = struct {
    page: Page = .list,
    /// Region was asked for by a text or a turn that needs it, and goes back there.
    is_asked: bool = false,
    rows: kit.ListState = .{},
    regions: kit.ListState = .{},
    form: Form = .{},
    name_form: NameForm = .{},
    maker: channels.Maker = .{},
    question: ?kit.Confirmation = null,
    question_text: kit.Text(80) = .{},

    /// Public, the private channels, Add a Channel, Your Name and Region.
    fn rowCount(saved: *const Saved) usize {
        return saved.count + 4;
    }

    /// The private channel of the selected row.
    fn selected(self: *const Pages, saved: *const Saved) ?usize {
        const row = self.rows.selected;
        return if (row >= 1 and row <= saved.count) row - 1 else null;
    }

    /// Opens the list with the channel in use selected.
    pub fn show(self: *Pages, saved: *const Saved) void {
        self.page = .list;
        self.rows.reset();
        self.rows.selected = if (saved.find(saved.current)) |index| index + 1 else 0;
    }

    pub fn askRegion(self: *Pages, saved: *const Saved, is_asked: bool) void {
        self.page = .region;
        self.is_asked = is_asked;
        self.regions.reset();
        self.regions.selected = if (saved.region) |region| @backingInt(region) else 0;
    }

    pub fn askName(self: *Pages, saved: *const Saved) void {
        self.page = .name;
        self.name_form = .{};
        self.name_form.control(.name).setText(saved.name.get());
    }

    /// Forgets what was typed.
    fn clearForm(self: *Pages) void {
        std.crypto.secureZero(u8, &self.form.control(.password).bytes);
        self.form = .{};
    }

    fn closeForm(self: *Pages) void {
        self.clearForm();
        self.page = .list;
    }

    fn submit(self: *Pages, io: std.Io) Outcome {
        const name = std.mem.trim(u8, self.form.value(.name), " ");
        const password = self.form.value(.password);
        if (name.len == 0) return .{ .say = "Type a name." };
        if (password.len < channels.min_password) return .{ .say = "Type 8 characters or more." };
        self.maker.start(io, name, password);
        self.clearForm();
        return .none;
    }

    fn listKey(self: *Pages, event: kit.KeyEvent, saved: *Saved) Outcome {
        if (event.is(.esc) and !event.repeat) return .leave;
        if (event.is(.backspace) and !event.repeat) {
            const index = self.selected(saved) orelse return .none;
            self.question_text.print("Leave {s}? To come back you need its password.", .{saved.joined[index].name.get()});
            self.question = .init(.{ .message = self.question_text.get(), .confirm_label = "Leave", .cancel_label = "Stay", .default_choice = .cancel });
            return .none;
        }
        if (!event.is(.enter) or event.repeat) {
            _ = self.rows.handleKey(event, rowCount(saved));
            return .none;
        }
        if (self.selected(saved)) |index| return .{ .open = saved.joined[index].id() };
        if (self.rows.selected == 0) return .{ .open = channels.open_id };
        if (self.rows.selected == saved.count + 3) {
            self.askRegion(saved, false);
        } else if (self.rows.selected == saved.count + 2) {
            self.askName(saved);
        } else if (saved.count == links.max_channels) {
            return .{ .say = "Leave a channel first." };
        } else self.page = .form;
        return .none;
    }

    fn nameKey(self: *Pages, event: kit.KeyEvent, saved: *Saved) Outcome {
        if (event.down and !event.repeat and event.is(.esc)) {
            self.page = .list;
            return .none;
        }
        if (self.name_form.handleKey(event) != .ignored) return .none;
        if (!event.down or event.repeat or !event.is(.enter)) return .none;
        saved.name.set(std.mem.trim(u8, self.name_form.value(.name), " "));
        self.page = .list;
        return .changed;
    }

    fn regionKey(self: *Pages, event: kit.KeyEvent) Outcome {
        const all = std.enums.values(airtime.Region);
        if (event.is(.enter) and !event.repeat) return .{ .region = all[self.regions.selected] };
        if (event.is(.esc) and !event.repeat) {
            if (self.is_asked) return .leave;
            self.page = .list;
        } else _ = self.regions.handleKey(event, all.len);
        return .none;
    }

    pub fn handleKey(self: *Pages, event: kit.KeyEvent, saved: *Saved, io: std.Io) Outcome {
        // The key takes a moment, and nothing can stop it.
        if (self.maker.isRunning()) return .none;
        if (self.question) |*question| {
            const answer = question.handleKey(event);
            if (answer == .pending) return .none;
            self.question = null;
            if (answer != .confirmed) return .none;
            saved.remove(self.selected(saved) orelse return .none);
            self.rows.selected = 0;
            return .changed;
        }
        if (self.page == .form) {
            // Before the fields, which would leave it to the list.
            if (event.is(.esc) and event.down and !self.form.controlConst(.name).isComposing()) {
                self.closeForm();
                return .none;
            }
            if (self.form.handleKey(event) != .ignored) return .none;
            if (!event.down or event.repeat or !event.is(.enter)) return .none;
            if (self.form.focus == .name) {
                self.form.focus = .password;
                return .none;
            }
            return self.submit(io);
        }
        if (self.page == .name) return self.nameKey(event, saved);
        if (!event.down) return .none;
        return if (self.page == .list) self.listKey(event, saved) else self.regionKey(event);
    }

    /// Takes the key when it is made.
    pub fn tick(self: *Pages, saved: *Saved) Outcome {
        const made = self.maker.take() orelse return .none;
        const channel = made catch |err| {
            std.log.info("no key: {t}", .{err});
            return .{ .say = if (err == error.OutOfMemory) "Memory is full. Close some apps." else "The key couldn't be made." };
        };
        const is_new = saved.find(channel.id()) == null;
        _ = saved.add(channel);
        self.page = .list;
        self.rows.selected = saved.find(channel.id()).? + 1;
        return if (is_new) .changed else .{ .say = "You are in this channel." };
    }

    /// The pages leave the front.
    pub fn leave(self: *Pages) void {
        if (self.page == .form and !self.maker.isRunning()) self.closeForm();
        if (self.page == .name) self.page = .list;
        self.question = null;
    }

    fn list(self: *const Pages, b: kit.Builder, saved: *const Saved, unread: anytype) kit.Element {
        const all = rowCount(saved);
        const first = self.rows.first(all);
        var items: [6]kit.ui.ListItem = undefined;
        const shown = items[0..@min(items.len, all - first)];
        for (shown, first..) |*item, row| {
            item.* = if (row == all - 1)
                .{ .label = "Region", .value = if (saved.region) |region| region.label() else "Not Chosen" }
            else if (row == all - 2)
                .{ .label = "Your Name", .value = if (saved.name.get().len > 0) b.format("{s}", .{saved.name.get()}) else "Not Set" }
            else if (row == all - 3)
                .{ .label = "Add a Channel" }
            else if (row == 0)
                .{ .label = "Public", .value = "Anyone Can Read" }
            else
                .{ .label = b.format("{s}", .{saved.joined[row - 1].name.get()}), .value = b.format("Code {d:0>4}", .{saved.joined[row - 1].code()}) };
            if (row > saved.count) continue;
            const new = unread.count(if (row == 0) channels.open_id else saved.joined[row - 1].id());
            if (new > 0) {
                item.value = b.format("{d} New", .{new});
                item.value_color = .highlight;
            }
        }
        return b.listWindow(&self.rows, shown, all, .{ .density = .compact, .scroll_bar = true });
    }

    fn formBody(self: *const Pages, b: kit.Builder) kit.Element {
        if (self.maker.isRunning()) return b.emptyState("Making the Key", .{ .detail = "This takes a few seconds." });
        return b.column(.{
            self.form.view(b),
            b.text("All members type the same two."),
        }).gap(.medium).padding(.medium);
    }

    fn nameBody(self: *const Pages, b: kit.Builder) kit.Element {
        return b.column(.{
            self.name_form.view(b),
            b.text("Others see it before your texts."),
            b.text("Without one they see Peer."),
        }).gap(.medium).padding(.medium);
    }

    fn regionBody(self: *const Pages, b: kit.Builder, kind: airtime.Kind) kit.Element {
        const all = comptime std.enums.values(airtime.Region);
        var items: [all.len]kit.ui.ListItem = undefined;
        for (&items, all) |*item, region| item.* = .{
            .label = region.label(),
            .value = if (region.hasLimit(kind)) b.format("{d} s an Hour", .{airtime.hour_ms / 1000 * region.dutyPercent(kind) / 100}) else "No Time Limit",
        };
        return b.column(.{
            b.listWindow(&self.regions, &items, all.len, .{ .density = .compact }),
            b.text("Choose where you are. All devices of").paddingX(.small),
            b.text("a channel need the same region.").paddingX(.small),
        }).gap(.small);
    }

    /// `kind` is that of the radio, if there is one. `unread` has `count(id)`: the texts of a channel that the user
    /// hasn't seen.
    pub fn view(self: *const Pages, b: kit.Builder, kind: ?airtime.Kind, saved: *const Saved, unread: anytype, notice: ?[]const u8) kit.Screen {
        const app = airtime.titleOf(kind);
        return switch (self.page) {
            .list => .{
                .title = b.format("{s} / Channels", .{app}),
                .body = self.list(b, saved, unread),
                .notification = notice,
                .modal = if (self.question) |*question| b.dialog(question) else null,
                .hints = .of(if (self.selected(saved) != null)
                    &.{ .{ .key = "Ent", .action = "Open" }, .{ .key = "Bksp", .action = "Leave" }, .{ .key = "Esc", .action = "Back" } }
                else
                    &.{ .{ .key = "F/X", .action = "Move" }, .{ .key = "Ent", .action = "Open" }, .{ .key = "Esc", .action = "Back" } }),
            },
            .form => .{
                .title = b.format("{s} / Add", .{app}),
                .body = self.formBody(b),
                .notification = notice,
                .hints = if (self.maker.isRunning()) .{} else .of(&.{
                    .{ .key = "Ent", .action = if (self.form.focus == .name) "Next" else "Join" },
                    if (self.form.focus == .password) kit.showHint(self.form.controlConst(.password).is_shown) else .{ .key = "Tab", .action = "Field" },
                    .{ .key = "Esc", .action = "Cancel" },
                }),
                .focus = if (self.maker.isRunning()) null else self.form.textFocus(),
            },
            .name => .{
                .title = b.format("{s} / Name", .{app}),
                .body = self.nameBody(b),
                .notification = notice,
                .hints = .of(&.{ .{ .key = "Ent", .action = "Save" }, .{ .key = "Esc", .action = "Cancel" } }),
                .focus = self.name_form.textFocus(),
            },
            .region => .{
                .title = b.format("{s} / Region", .{app}),
                .body = self.regionBody(b, kind orelse .lora),
                .notification = notice,
                .hints = .of(&.{ .{ .key = "F/X", .action = "Move" }, .{ .key = "Ent", .action = "Choose" }, .{ .key = "Esc", .action = "Back" } }),
            },
        };
    }
};
