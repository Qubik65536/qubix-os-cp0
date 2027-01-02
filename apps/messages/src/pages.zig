//! The pages around the conversations: Channels, which lists them, the form that joins or makes a
//! private one, Your Name, Region and Audio. They change what saved.zig keeps, and say by an outcome what the app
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
    /// The user wants to change the region.
    ask_region,
    /// The user wants to choose the output and the microphone.
    ask_audio,
    /// The user is there, and Messages may send.
    region: airtime.Region,
    /// The user is there, and Messages may only listen.
    listen: airtime.Region,
    /// For the user, for some seconds.
    say: []const u8,
};

pub const Page = enum { list, form, name, region, audio };

/// Regions in view at once, so that what is said about the selected one fits below.
const region_rows = 4;

pub const Pages = struct {
    page: Page = .list,
    /// Region was asked for by a text or a turn that needs it, and goes back there.
    is_asked: bool = false,
    rows: kit.ListState = .{},
    regions: kit.ListState = .{ .rows = region_rows },
    /// What the region is now. Without one the list starts with a row that says so, and Enter there chooses nothing.
    region: ?airtime.Region = null,
    /// It is that of last time, and the device was off since.
    is_unconfirmed: bool = false,
    audio: kit.AudioPage = .{},
    form: Form = .{},
    name_form: NameForm = .{},
    maker: channels.Maker = .{},
    question: ?kit.Confirmation = null,
    question_text: kit.Text(100) = .{},

    /// Public, the private channels, Add a Channel, Your Name, Region and Audio.
    fn rowCount(saved: *const Saved) usize {
        return saved.count + 5;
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

    pub fn askRegion(self: *Pages, region: ?airtime.Region, is_unconfirmed: bool, is_asked: bool) void {
        self.page = .region;
        self.is_asked = is_asked;
        self.is_unconfirmed = is_unconfirmed;
        self.region = region;
        self.regions.reset();
        self.regions.selected = if (region) |known| @backingInt(known) else 0;
    }

    pub fn openAudio(self: *Pages, options: kit.AudioPage.Options) void {
        self.page = .audio;
        self.audio.open(options, .output);
    }

    fn closeAudio(self: *Pages) void {
        self.audio.close();
        self.page = .list;
    }

    /// The region of the selected row, or null on the row that chooses nothing.
    fn selectedRegion(self: *const Pages) ?airtime.Region {
        const row = self.regions.selected;
        const all = std.enums.values(airtime.Region);
        if (self.region != null) return all[row];
        return if (row == 0) null else all[row - 1];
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
        if (Saved.isReserved(name)) return .{ .say = "Public is taken. Type another name." };
        if (password.len < channels.min_password) return .{ .say = "Type 8 characters or more." };
        self.maker.start(io, name, password);
        self.clearForm();
        return .none;
    }

    fn listKey(self: *Pages, event: kit.KeyEvent, saved: *Saved) Outcome {
        if (event.is(.esc) and !event.repeat) return .leave;
        if (event.is(.backspace) and !event.repeat) {
            const index = self.selected(saved) orelse return .none;
            self.question_text.print("Leave {s}? Only this device forgets it. To come back you need its password.", .{saved.nameOf(saved.joined[index].id())});
            self.question = .init(.{ .message = self.question_text.get(), .confirm_label = "Leave", .cancel_label = "Stay", .default_choice = .cancel });
            return .none;
        }
        if (!event.is(.enter) or event.repeat) {
            _ = self.rows.handleKey(event, rowCount(saved));
            return .none;
        }
        if (self.selected(saved)) |index| return .{ .open = saved.joined[index].id() };
        if (self.rows.selected == 0) return .{ .open = channels.open_id };
        if (self.rows.selected == saved.count + 4) {
            return .ask_audio;
        } else if (self.rows.selected == saved.count + 3) {
            return .ask_region;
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
        saved.chooseName(std.mem.trim(u8, self.name_form.value(.name), " "));
        self.page = .list;
        return .changed;
    }

    fn regionKey(self: *Pages, event: kit.KeyEvent) Outcome {
        const rows = std.enums.values(airtime.Region).len + @intFromBool(self.region == null);
        const listens = event.key == .character and !event.ctrl and !event.alt and std.ascii.toLower(event.key.character) == 'l';
        if ((event.is(.enter) or listens) and !event.repeat) {
            const region = self.selectedRegion() orelse return .{ .say = "Choose where you are first." };
            return if (listens) .{ .listen = region } else .{ .region = region };
        }
        if (event.is(.esc) and !event.repeat) {
            if (self.is_asked) return .leave;
            self.page = .list;
        } else _ = self.regions.handleKey(event, rows);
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
        if (self.page == .audio) {
            // A new choice counts for the next turn, and needs nothing here.
            if (self.audio.handleKey(event) == .back) self.closeAudio();
            return .none;
        }
        return if (self.page == .list) self.listKey(event, saved) else self.regionKey(event);
    }

    /// Takes the key when it is made.
    pub fn tick(self: *Pages, saved: *Saved) Outcome {
        const made = self.maker.take() orelse return .none;
        const channel = made catch |err| {
            std.log.info("no key: {t}", .{err});
            return .{ .say = switch (err) {
                error.OutOfMemory => "Memory is full. Close some apps.",
                error.ConcurrencyUnavailable => "The system is busy. Close some apps.",
                else => "The key couldn't be made.",
            } };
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

    fn list(self: *const Pages, b: kit.Builder, saved: *const Saved, region: ?airtime.Region, last: ?airtime.Region, unread: anytype) kit.Element {
        const all = rowCount(saved);
        const first = self.rows.first(all);
        var items: [6]kit.ui.ListItem = undefined;
        const shown = items[0..@min(items.len, all - first)];
        for (shown, first..) |*item, row| {
            item.* = if (row == all - 1)
                .{ .label = "Audio", .value = "Output, Microphone" }
            else if (row == all - 2)
                .{ .label = "Region", .value = if (region) |known| known.label() else if (last) |known| b.format("{s}, Not Confirmed", .{known.label()}) else "Not Chosen" }
            else if (row == all - 3)
                .{ .label = "Your Name", .value = if (saved.name.get().len > 0) b.format("{s}", .{saved.name.get()}) else "None" }
            else if (row == all - 4)
                .{ .label = "Add a Channel" }
            else if (row == 0)
                .{ .label = "Public", .value = "Open to Everyone" }
            else
                .{ .label = b.format("{s}", .{saved.nameOf(saved.joined[row - 1].id())}), .value = b.format("Private, Code {d:0>4}", .{saved.joined[row - 1].code()}) };
            if (row > saved.count) continue;
            const new = unread.count(if (row == 0) channels.open_id else saved.joined[row - 1].id());
            if (new > 0) {
                item.value = b.format("{s}, {d} New", .{ if (row == 0) "Open" else "Private", new });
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

    fn regionBody(self: *const Pages, b: kit.Builder) kit.Element {
        const all = comptime std.enums.values(airtime.Region);
        var buffer: [all.len + 1]kit.ui.ListItem = undefined;
        buffer[0] = .{ .label = "Region", .value = "Not Chosen" };
        // The limit is what this app allows itself. Whether a rule has one for something else isn't said here.
        for (buffer[1..], all) |*item, region| item.* = .{
            .label = region.label(),
            .value = if (region.hasLimit()) b.format("App Limit: {d} s/h", .{airtime.hour_ms / 1000 * region.dutyPercent() / 100}) else "No App Limit",
        };
        const items = buffer[@intFromBool(self.region != null)..];
        const first = self.regions.first(items.len);
        const chosen = self.selectedRegion();
        return b.column(.{
            b.listWindow(&self.regions, items[first..][0..@min(region_rows, items.len - first)], items.len, .{ .density = .compact, .scroll_bar = true }),
            b.text(if (chosen) |region| switch (region) {
                .north_america => "It is made for the USA and Canada.",
                .north_america_amateur => "Only with an amateur radio licence.",
                .europe => "It is made for the EU countries.",
                .australia => "It is made for Australia only.",
                .new_zealand => "It is made for New Zealand only.",
            } else "Choose where you are now.").color(.name).paddingX(.small),
            b.text(if (self.is_unconfirmed) "Are you there now? Then press Enter." else if (chosen == .north_america_amateur) "Your name starts with your call sign." else "Members need the same region.").paddingX(.small),
            // Also for those who only want to read: a text that comes in gets its answer without a key.
            b.text("Enter lets it send and answer texts.").paddingX(.small),
        }).gap(.small);
    }

    /// `kind` is that of the radio, if there is one, and `region` the one it is set to. `unread` has `count(id)`: the
    /// texts of a channel that the user hasn't seen.
    pub fn view(self: *const Pages, b: kit.Builder, kind: ?airtime.Kind, saved: *const Saved, region: ?airtime.Region, last: ?airtime.Region, unread: anytype, notice: ?[]const u8) kit.Screen {
        const app = airtime.titleOf(kind);
        return switch (self.page) {
            .list => .{
                .title = b.format("{s} / Channels", .{app}),
                .body = self.list(b, saved, region, last, unread),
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
            .audio => self.audio.view(b, b.format("{s} / Audio", .{app}), notice),
            .region => .{
                .title = b.format("{s} / Region", .{app}),
                .body = self.regionBody(b),
                .notification = notice,
                .hints = .of(&.{ .{ .key = "Ent", .action = "Choose" }, .{ .key = "L", .action = "Only Listen" }, .{ .key = "Esc", .action = "Back" } }),
            },
        };
    }
};
