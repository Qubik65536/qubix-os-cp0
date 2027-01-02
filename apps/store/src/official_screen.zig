//! The screens of the official catalogue: its three tabs, the list of categories on G, and the
//! details of an app, where Enter installs or updates it with apt and D removes it.

const std = @import("std");
const kit = @import("kit");
const apt = @import("apt.zig");
const lists = @import("lists.zig");
const official = @import("official.zig");
const pages = @import("page.zig");
const reasons = @import("reasons.zig");
const shelves = @import("shelf.zig");

const debian = kit.debian;
const Text = kit.Text;
const Hint = kit.widgets.Hint;
const Tab = lists.Tab;
const pageStep = pages.pageStep;
/// Has room for the longest description, with everything before it.
const Page = pages.Page(18 * 1024, 1024);

const visible_rows = 4;
const visible_groups = 6;
/// Characters of an app's name that the prompt for the password shows.
const title_room = 26;
const tab_count = std.meta.fieldNames(Tab).len;
/// How often it looks at background work.
const tick_ms = 50;
/// How long the notice stays that the list could not be refreshed.
const notice_ms = 4000;
/// Characters of the names of what goes that the question has room for.
const names_room = 36;
/// Characters of the title and of the package that it has room for.
const question_title_room = 28;
const package_room = 36;
/// A longer question may not fit the screen, so its names get less room.
const question_room = 200;
/// What the lists and the details say while nobody knows what is installed.
pub const unknown_apps = "Can't read the installed apps.";

fn isLetter(event: kit.KeyEvent, letter: u8) bool {
    return event.key == .character and std.ascii.toLower(event.key.character) == letter;
}

pub fn isRemoveKey(event: kit.KeyEvent) bool {
    return event.is(.delete) or event.is(.backspace) or isLetter(event, 'd');
}

/// The kit's icon for a category.
fn iconOf(category: []const u8) kit.Icon {
    const known = std.StaticStringMap(kit.Icon).initComptime(.{
        .{ "System Tools", .tools },
        .{ "Radio & Comms", .messages },
        .{ "Media", .tracker },
        .{ "Hardware & IoT", .sensors },
        .{ "Games", .trace },
        .{ "Lifestyle", .home },
        .{ "Security", .ssh },
        .{ "Creative & Office", .drawing },
        .{ "AI", .runtime },
        .{ "Development", .python },
        .{ "Education", .recipes },
        .{ "Emulators", .key_lab },
    });
    return known.get(category) orelse .apps;
}

/// A size as "120 KB" or "11 MB", rounded up.
fn sizeText(ui: *kit.Ui, size: u64) []const u8 {
    return if (size < 1 << 20) ui.print("{d} KB", .{(size + 1023) >> 10}) else ui.print("{d} MB", .{(size + (1 << 20) - 1) >> 20});
}

/// Writes the text of an app.
fn describe(out: *std.Io.Writer, shelf: *const shelves.Shelf, entry: *const official.Entry) !void {
    // First, as whoever runs that catalogue also vouches for its checksums.
    if (shelf.namedPlace()) |place| try out.print("From {s}\n", .{place});
    try out.writeAll(shelf.categoryName(@intCast(entry.main_category)));
    for (0..shelf.catalogue.?.categories.len) |index| {
        if (index == entry.main_category or entry.categories & (@as(u64, 1) << @intCast(index)) == 0) continue;
        try out.print(", {s}", .{shelf.categoryName(@intCast(index))});
    }
    if (entry.summary.len > 0) try out.print("\n{s}", .{entry.summary});
    if (entry.needs.len > 0) try out.print("\n\nIt asks for {s}.", .{entry.needs});
    if (entry.description.len > 0) try out.print("\n\n{s}", .{entry.description});
}

/// Room for the longest question, whose names are cut.
const max_question = 480;

/// Writes the names of what goes, as many as fit, and says when there are more.
fn printNames(out: *std.Io.Writer, names: *const apt.Names, room: usize) !void {
    var used: usize = 0;
    var shown: usize = 0;
    for (names.list[0..@min(names.count, names.list.len)]) |*name| {
        // The first one is cut rather than left out.
        if (shown > 0 and used + name.length + 2 > room) break;
        try out.print("{s}{s}", .{ if (shown > 0) ", " else "", kit.utf8.cut(name.get(), room) });
        used += (if (shown > 0) @as(usize, 2) else 0) + name.length;
        shown += 1;
    }
    if (shown < names.count) try out.print(" and {d} more", .{names.count - shown});
}

/// Writes the question before removing. `room` is that for the names of each kind.
fn writeQuestion(buffer: *[max_question]u8, opening: []const u8, title: []const u8, package: []const u8, plan: *const apt.Plan, room: usize) []const u8 {
    var out: std.Io.Writer = .fixed(buffer);
    out.print("{s}Remove {s}? The package is {s}.", .{ opening, title, package }) catch unreachable;
    if (plan.apps.count > 1) {
        out.print(" It has {d} apps: ", .{plan.apps.count}) catch unreachable;
        printNames(&out, &plan.apps, room) catch unreachable;
        out.writeByte('.') catch unreachable;
    }
    if (plan.packages.count > 0) {
        out.print(" {d} more {s} with it: ", .{ plan.packages.count, if (plan.packages.count == 1) "package goes" else "packages go" }) catch unreachable;
        printNames(&out, &plan.packages, room) catch unreachable;
        out.writeByte('.') catch unreachable;
    }
    return out.buffered();
}

/// The app on the details screen, and what happened to it.
const Details = struct {
    package: Text(debian.max_name) = .{},
    page: Page = .{},
    scroll: pages.Scroll = .{},
    confirming: bool = false,
    /// The question before removing, while confirming. Remove starts selected.
    question: kit.Confirmation = undefined,
    question_text: [max_question]u8 = undefined,
    /// What goes with it, as the question says.
    plan: apt.Plan = .{},
    /// How the last action ended, and a second line about it.
    message: Text(48) = .{},
    note: Text(160) = .{},
    /// A key came since the note did. Until then one that is too long for its line shows whole, over the screen.
    is_read: bool = false,
    is_problem: bool = false,
};

pub const Options = struct {
    shelf: shelves.Options = .{},
    /// Where packages are downloaded to, or null without a home folder.
    work_folder: ?[]const u8 = null,
    tools: apt.Tools = .{},
};

/// Shows a note that its line would cut, whole and over the screen, until a key.
pub fn showLongNote(ui: *kit.Ui, note: []const u8, is_read: bool) void {
    const line_width = kit.width - 2 * kit.ui.screen_padding.left - 8;
    if (!is_read and kit.mono.measure(note) > line_width) ui.notification(note);
}

pub const Official = struct {
    io: std.Io = undefined,
    options: Options = .{},
    shelf: shelves.Shelf = .{},
    /// The list of categories is open.
    picking: bool = false,
    picker: kit.ListState = .{ .rows = visible_groups, .scroll = .as_needed },
    details: Details = .{},
    job: apt.Job = .{},
    /// Asks for the user's password when sudo wants it for apt.
    password: kit.Password = .{},
    /// The job has ended, and dpkg's list is read before the result shows.
    settling: bool = false,
    /// What is left of the time that the notice stays.
    notice_left_ms: u32 = 0,

    pub fn start(self: *Official, io: std.Io, options: Options) void {
        self.* = .{ .io = io, .options = options };
        self.options.tools.dpkg_status = options.shelf.dpkg_status;
        // What an earlier start left, such as a download that the battery cut short.
        if (options.work_folder) |path| apt.sweepAt(io, path);
        self.shelf.start(io, options.shelf);
    }

    /// The Store quits. A running apt goes on by itself.
    pub fn close(self: *Official) void {
        self.password.close();
        self.job.leave();
        self.shelf.close();
    }

    fn entryOf(self: *const Official, index: usize) *const official.Entry {
        return &self.shelf.entries()[index];
    }

    /// The app on the details screen, or null when a new catalogue no longer has it.
    pub fn detailsIndex(self: *const Official) ?usize {
        return (self.shelf.catalogue orelse return null).find(self.details.package.get());
    }

    /// Breaks the text into lines once, as it can be long.
    fn setPage(self: *Official, index: usize) void {
        const page = &self.details.page;
        var out: std.Io.Writer = .fixed(&page.text);
        describe(&out, &self.shelf, self.entryOf(index)) catch {};
        page.wrap(out.buffered().len);
    }

    pub fn openDetails(self: *Official, index: usize) void {
        self.details = .{ .package = .init(self.entryOf(index).package) };
        self.setPage(index);
    }

    /// Whether an app is being installed, updated or removed.
    fn isWorking(self: *const Official) bool {
        return self.job.isBusy() or self.settling;
    }

    pub fn tickInterval(self: *const Official) ?u32 {
        const is_waiting = self.password.isOpen() and self.password.tickInterval() == null;
        if ((self.isWorking() and !is_waiting) or self.shelf.isBusy()) return tick_ms;
        return if (self.notice_left_ms > 0) self.notice_left_ms else null;
    }

    fn say(self: *Official, message: []const u8, note: []const u8, is_problem: bool) void {
        self.details.message.set(message);
        self.details.note.setSentence(note);
        self.details.is_read = false;
        self.details.is_problem = is_problem;
    }

    /// Shows how the job ended.
    fn settle(self: *Official) void {
        const job = &self.job;
        self.settling = false;
        self.say("", "", false);
        switch (job.phase) {
            .done => switch (job.kind) {
                .install => self.details.message.print("Installed {s}.", .{job.version.get()}),
                .update => self.details.message.print("Updated to {s}.", .{job.version.get()}),
                .remove => self.details.message.set("Removed."),
            },
            .failed => self.say(job.message.get(), job.note.get(), true),
            .cancelled => self.say("Cancelled.", "Nothing changed.", false),
            .planned => self.ask(),
            else => return,
        }
        job.phase = .idle;
    }

    /// Asks before removing, now that it is known what goes. The job saw a change when an earlier question said something else.
    pub fn ask(self: *Official) void {
        const details = &self.details;
        const index = self.detailsIndex() orelse return;
        if (self.shelf.status(index) == .install) return self.say(reasons.describe(error.NotInstalled), "", true);
        details.plan = self.job.plan;
        const plan = &details.plan;
        var name: [160]u8 = undefined;
        // The title of the screen has the whole name.
        var package: [160]u8 = undefined;
        const title = kit.fit(self.entryOf(index).title, question_title_room, .{}, &name);
        const package_name = kit.fit(details.package.get(), package_room, .{}, &package);
        const opening = if (self.job.saw_change) "It has changed. " else "";
        var question = writeQuestion(&details.question_text, opening, title, package_name, plan, names_room);
        if (question.len > question_room) question = writeQuestion(&details.question_text, opening, title, package_name, plan, names_room / 2);
        details.question = .init(.{ .message = question, .confirm_label = "Remove", .cancel_label = "Keep", .default_choice = .confirm });
        details.confirming = true;
    }

    /// Asks for the password once sudo wants it for apt.
    fn askPassword(self: *Official, user: ?[]const u8) void {
        var name: [160]u8 = undefined;
        const title = if (self.detailsIndex()) |index| self.entryOf(index).title else self.job.name.get();
        const act_name = switch (self.job.kind) {
            .install => "Installing",
            .update => "Updating",
            .remove => "Removing",
        };
        self.password.open(self.io, .{ .sudo = self.options.tools.sudo, .user = user }, "{s} {s} needs your password.", .{ act_name, kit.fit(title, title_room, .{}, &name) });
    }

    /// Asks for the password to install the app on screen, for a picture: with some of it typed, as
    /// dots or shown, or after a wrong one.
    pub fn showPassword(self: *Official, state: enum { typed, shown, wrong }) void {
        self.askPassword("sample");
        if (state == .wrong) self.password.showWrong() else self.password.showTyped(state == .shown);
    }

    /// A key while the prompt is open. Esc gives up the job, and nothing has changed.
    pub fn handlePasswordKey(self: *Official, event: kit.KeyEvent) void {
        if (self.password.handleKey(event) != .cancelled) return;
        if (self.password.wasLeft()) self.job.cancel() else self.job.refuse(self.password.reason());
        self.followJob();
    }

    /// Once the job has ended, after a look at what is installed now if apt has run.
    fn followJob(self: *Official) void {
        if (self.job.phase == .locked and !self.password.isOpen()) self.askPassword(null);
        if (self.job.isBusy() or self.job.phase == .idle) return;
        if (!self.settling and (self.job.has_run or self.job.saw_change)) {
            self.shelf.rescan();
            self.settling = true;
        }
        if (!self.settling or !self.shelf.isReading()) self.settle();
    }

    /// The Store is back in front, perhaps after days, or with a network it didn't have.
    pub fn returned(self: *Official) void {
        self.shelf.refresh();
        // Another program may have installed or removed something, however new the catalogue is. After apt it is read anyway.
        if (self.job.phase != .running) self.shelf.rescan();
    }

    /// Takes the question back when its app is gone.
    fn checkQuestion(self: *Official) void {
        if (!self.details.confirming or self.shelf.unknown() != null) return;
        if (self.detailsIndex()) |index| if (self.shelf.status(index) != .install) return;
        self.details.confirming = false;
        self.say(reasons.describe(error.NotInstalled), "", true);
    }

    /// Time has passed. Returns true when the lists may have changed.
    pub fn tick(self: *Official, elapsed_ms: u32) bool {
        self.notice_left_ms -|= elapsed_ms;
        const event = self.shelf.step(elapsed_ms);
        if (event == .changed) {
            // Its text may have changed too.
            if (self.detailsIndex()) |index| self.setPage(index);
            self.checkQuestion();
        }
        if (event == .failed and self.shelf.catalogue != null) self.notice_left_ms = notice_ms;
        if (self.password.tick(elapsed_ms) == .allowed) self.job.unlock();
        if (self.job.isBusy()) self.job.step(elapsed_ms);
        self.followJob();
        return event == .changed;
    }

    /// Whether nobody knows what is installed. Then nothing is installed or removed, and the list is read again.
    fn isUnknown(self: *Official) bool {
        const problem = self.shelf.unknown() orelse return false;
        self.say(unknown_apps, reasons.describeReading(problem), true);
        self.shelf.rescan();
        return true;
    }

    /// Installs or updates the app on screen, while the installed version is the one that shows.
    fn act(self: *Official) void {
        const index = self.detailsIndex() orelse return;
        if (self.isUnknown()) return;
        const status = self.shelf.status(index);
        if (status == .installed) return;
        self.job.begin(self.io, self.options.tools, self.options.work_folder, self.entryOf(index), if (status == .update) .update else .install, self.shelf.installedVersion(index));
        self.followJob();
    }

    /// Finds out first what would go with the app. Then the question names it.
    fn askToRemove(self: *Official) void {
        const index = self.detailsIndex() orelse return;
        if (self.isUnknown() or self.shelf.status(index) == .install) return;
        self.say("", "", false);
        self.job.beginLook(self.io, self.options.tools, self.details.package.get());
        self.followJob();
    }

    /// Enter gives the selected answer, Esc keeps the app.
    pub fn handleQuestionKey(self: *Official, event: kit.KeyEvent) void {
        switch (self.details.question.handleKey(event)) {
            .pending => {},
            .cancelled => self.details.confirming = false,
            .confirmed => {
                self.details.confirming = false;
                self.job.beginRemove(self.io, self.options.tools, self.options.work_folder, self.details.package.get(), self.details.plan);
                self.followJob();
            },
        }
    }

    fn visibleLines(self: *const Official) usize {
        return pages.Scroll.visible(self.isWorking() or self.details.message.length > 0);
    }

    /// A key of the details. Returns true when it leaves them.
    pub fn handleDetailsKey(self: *Official, event: kit.KeyEvent) bool {
        if (event.down and !event.repeat) self.details.is_read = true;
        if (self.details.scroll.handleKey(event, self.details.page.count, self.visibleLines())) return false;
        // Moving repeats; each action takes a fresh press.
        if (event.repeat) return false;
        if (self.isWorking()) {
            if (event.is(.esc)) self.job.cancel();
            self.followJob();
            return false;
        }
        if (event.is(.esc)) return true;
        if (event.is(.enter)) self.act() else if (isRemoveKey(event)) self.askToRemove();
        return false;
    }

    /// A key of the list of categories. Enter chooses one, and G or Esc closes the list.
    pub fn handleGroupKey(self: *Official, event: kit.KeyEvent) void {
        var buffer: [65]shelves.Group = undefined;
        const groups = self.shelf.groups(&buffer);
        if (pageStep(event, visible_groups)) |step| {
            _ = self.picker.moveBy(step, groups.len);
        } else if (isLetter(event, 'g') and !event.repeat) {
            self.picking = false;
        } else switch (self.picker.handleKey(event, groups.len) orelse return) {
            .select => {},
            .confirm => |index| {
                self.shelf.choose(groups[index].category);
                self.picking = false;
            },
            .cancel => self.picking = false,
        }
    }

    fn openGroups(self: *Official) void {
        var buffer: [65]shelves.Group = undefined;
        const groups = self.shelf.groups(&buffer);
        if (groups.len == 0) return;
        self.picker.reset();
        for (groups, 0..) |group, index| if (std.meta.eql(group.category, self.shelf.category)) {
            _ = self.picker.moveBy(@intCast(index), groups.len);
        };
        self.picking = true;
    }

    pub const Choice = union(enum) { none, open: usize, quit };

    /// A key of the lists.
    pub fn handleListKey(self: *Official, event: kit.KeyEvent) Choice {
        const shelf = &self.shelf;
        const items = shelf.of(shelf.tab);
        if (pageStep(event, visible_rows)) |step| {
            _ = shelf.selection().moveBy(step, items.len);
            return .none;
        }
        if (isLetter(event, 'g')) {
            // The other tabs are short, and show every category.
            if (shelf.tab == .browse and !event.repeat) self.openGroups();
            return .none;
        }
        var chosen: kit.TabsState = .{ .selected = @backingInt(shelf.tab) };
        if (chosen.handleKey(event, tab_count) != null) {
            shelf.tab = @fromBackingInt(@intCast(chosen.selected));
            return .none;
        }
        return switch (shelf.selection().handleKey(event, items.len) orelse return .none) {
            .select => .none,
            .confirm => |index| .{ .open = items[index] },
            .cancel => .quit,
        };
    }

    /// The three tabs. The first has the name of the category, cut where the others need room.
    fn tabs(self: *const Official, ui: *kit.Ui) *kit.ui.Element {
        const updates = self.shelf.of(.updates).len;
        var counts: [tab_count]usize = @splat(0);
        counts[@backingInt(Tab.updates)] = updates;
        var name: [64]u8 = undefined;
        const room: usize = if (updates > 0) 13 else 16;
        const labels = [tab_count][]const u8{ ui.keepBytes(kit.fit(self.shelf.categoryName(self.shelf.category), room, .{}, &name)), Tab.installed.label(), Tab.updates.label() };
        return ui.tabs(&.{ .selected = @backingInt(self.shelf.tab) }, &labels, .{ .counts = &counts });
    }

    fn icon(self: *const Official, index: usize) kit.Icon {
        return iconOf(self.shelf.categoryName(@intCast(self.entryOf(index).main_category)));
    }

    /// The colour that marks an app's status, or null on a filled row, whose text has its own.
    fn colorOf(self: *const Official, ui: *const kit.Ui, index: usize, selected: bool) ?kit.Role {
        if (selected and ui.theme.selected == .fill) return null;
        return self.shelf.status(index).color();
    }

    /// A row of the search, which says where the app is from. Its colour is the status.
    pub fn resultRow(self: *const Official, ui: *const kit.Ui, index: usize, selected: bool) kit.ui.ListItem {
        return .{ .label = self.entryOf(index).title, .icon = self.icon(index), .value = if (self.shelf.namedPlace() == null) "Official" else "Custom", .value_color = self.colorOf(ui, index, selected) };
    }

    /// Browse shows the sizes. The other tabs show what can be done.
    fn rows(self: *const Official, ui: *kit.Ui, items: []const u16) *kit.ui.Element {
        const shelf = &self.shelf;
        const state = &shelf.selections[@backingInt(shelf.tab)];
        const first = state.first(items.len);
        const shown = items[first..@min(first + visible_rows, items.len)];
        var rows_: [visible_rows]kit.ui.ListItem = undefined;
        for (rows_[0..shown.len], shown, first..) |*row, index, place| {
            const status = shelf.status(index);
            row.* = .{
                .label = self.entryOf(index).title,
                .icon = self.icon(index),
                .value = if (shelf.tab == .browse) sizeText(ui, self.entryOf(index).size) else status.label(),
                .value_color = if (shelf.tab == .browse and status != .update) null else self.colorOf(ui, index, place == state.selected),
            };
        }
        return ui.listWindow(state, rows_[0..shown.len], items.len, .{ .scroll_bar = true });
    }

    pub fn emptyMessage(self: *const Official) [2][]const u8 {
        const shelf = &self.shelf;
        if (shelf.tab != .browse) if (shelf.unknown()) |problem| return .{ unknown_apps, reasons.describeReading(problem) };
        if (shelf.catalogue == null) {
            if (shelf.isBusy()) return .{ "Loading the Catalogue...", "" };
            return .{ "Can't read the catalogue.", reasons.describeLoading(shelf.problem orelse error.FileNotFound) };
        }
        return switch (shelf.tab) {
            .browse => .{ "The catalogue is empty.", "" },
            .installed => .{ "No official apps are installed.", "The first tab has apps to install." },
            .updates => .{ "Every app is up to date.", "" },
        };
    }

    fn groupsScreen(self: *const Official, ui: *kit.Ui) void {
        var buffer: [65]shelves.Group = undefined;
        const groups = self.shelf.groups(&buffer);
        const first = self.picker.first(groups.len);
        const shown = groups[first..@min(first + visible_groups, groups.len)];
        var rows_: [visible_groups]kit.ui.ListItem = undefined;
        for (rows_[0..shown.len], shown) |*row, group| row.* = .{ .label = self.shelf.categoryName(group.category), .value = ui.print("{d}", .{group.count}) };
        ui.add(ui.listWindow(&self.picker, rows_[0..shown.len], groups.len, .{ .scroll_bar = true, .compact = true }));
    }

    pub fn listScreen(self: *const Official, ui: *kit.Ui) void {
        if (self.picking) return self.groupsScreen(ui);
        const items = self.shelf.of(self.shelf.tab);
        const message = self.emptyMessage();
        ui.add(.{ self.tabs(ui), if (items.len == 0) ui.emptyState(message[0], .{ .detail = message[1] }) else self.rows(ui, items) });
        if (self.notice_left_ms == 0) return;
        var buffer: [24]u8 = undefined;
        ui.notification(ui.print("Can't refresh. It is {s} old.", .{self.shelf.age(&buffer)}));
    }

    fn versionLine(self: *const Official, ui: *kit.Ui, index: usize) []const u8 {
        const listed = self.entryOf(index).version;
        if (self.shelf.unknown() != null) return ui.print("Version {s}", .{listed});
        const current = self.shelf.installedVersion(index) orelse return ui.print("Version {s}", .{listed});
        return if (self.shelf.status(index) == .update) ui.print("{s}, Update to {s}", .{ current, listed }) else ui.print("Version {s}, Installed", .{current});
    }

    /// What the job does now, or how the last action ended.
    fn statusPart(self: *const Official, ui: *kit.Ui) ?*kit.ui.Element {
        const percent = self.job.percent();
        if (self.isWorking()) {
            const caption = switch (self.job.phase) {
                .downloading => ui.print("Downloading {d}%", .{percent}),
                .looking, .checking => if (self.job.kind == .remove) "Checking What Goes with It" else "Checking the Package",
                .locked => "Waiting for Your Password",
                .running => ui.print("{s} {d}%. It can't stop now.", .{ if (self.job.progress.is_fetching) "Fetched" else if (self.job.kind == .remove) "Removed" else "Installed", percent }),
                else => "Finishing",
            };
            return ui.progress(percent, .{ .caption = caption });
        }
        if (self.details.message.length == 0) return null;
        return ui.column().children(.{
            ui.text(self.details.message.get()).color(if (self.details.is_problem) .highlight else .name),
            ui.text(self.details.note.get()).ellipsis(),
        });
    }

    /// The app's icon, name and version, its size and share code, then its text, which scrolls,
    /// and at the bottom how the last action went.
    pub fn detailsScreen(self: *const Official, ui: *kit.Ui) void {
        const index = self.detailsIndex() orelse return ui.add(ui.emptyState("The catalogue no longer has it.", .{}));
        const entry = self.entryOf(index);
        const lines = self.details.scroll.view(ui, self.details.page.list(), self.visibleLines());
        const body = ui.column().grow().paddingX(.small).gap(.small).children(.{
            ui.row().gap(.medium).alignment(.center).children(.{
                ui.icon(self.icon(index)).color(.icon),
                ui.column().grow().children(.{ ui.text(entry.title).ellipsis().color(.name), ui.text(self.versionLine(ui, index)).ellipsis() }),
            }),
            ui.row().gap(.large).children(.{
                ui.pair("Size", sizeText(ui, entry.size), .{}),
                if (entry.code.len > 0) ui.pair("Code", entry.code, .{}) else null,
            }),
            lines,
            // The prompt covers what is here, and says itself what goes on.
            if (self.password.isOpen()) null else self.statusPart(ui),
        });
        ui.add(body);
        if (self.password.isOpen()) self.password.show(ui, body) else if (!self.isWorking()) showLongNote(ui, self.details.note.get(), self.details.is_read);
        if (self.details.confirming) ui.confirmation(&self.details.question);
    }

    pub fn listHints(self: *const Official) []const Hint {
        if (self.picking) return &.{ .{ .key = "Ent", .action = "Choose" }, .{ .key = "Esc", .action = "Close" } };
        if (self.shelf.of(self.shelf.tab).len == 0) return &.{ .{ .key = "Z/C", .action = "Tab" }, .{ .key = "Spc", .action = "Find" }, .{ .key = "Esc", .action = "Back" } };
        if (self.shelf.tab != .browse) return &.{ .{ .key = "Z/C", .action = "Tab" }, .{ .key = "Ent", .action = "Open" }, .{ .key = "Spc", .action = "Find" } };
        return &.{ .{ .key = "Z/C", .action = "Tab" }, .{ .key = "Ent", .action = "Open" }, .{ .key = "G", .action = "Group" }, .{ .key = "Spc", .action = "Find" } };
    }

    pub fn detailsHints(self: *const Official) []const Hint {
        // The prompt gives its own.
        if (self.password.isOpen()) return &.{};
        if (self.job.canCancel()) return &.{.{ .key = "Esc", .action = "Cancel" }};
        // apt goes on in the background.
        if (self.isWorking()) return &.{.{ .key = "Hold Esc", .action = "Home" }};
        // The question gives its own.
        if (self.details.confirming) return &.{};
        const index = self.detailsIndex() orelse return &.{.{ .key = "Esc", .action = "Back" }};
        return switch (self.shelf.status(index)) {
            .install => &.{ .{ .key = "Ent", .action = "Install" }, .{ .key = "Esc", .action = "Back" } },
            .update => &.{ .{ .key = "Ent", .action = "Update" }, .{ .key = "D", .action = "Remove" }, .{ .key = "Esc", .action = "Back" } },
            // Only Qubix's own apps are looked at for damage and for a name that is taken. dpkg keeps the packages whole.
            .installed, .damaged, .taken => &.{ .{ .key = "D", .action = "Remove" }, .{ .key = "Esc", .action = "Back" } },
        };
    }

    /// The keys that the hint bar doesn't show, for the help.
    pub fn listHelp(self: *const Official, ui: *kit.Ui) void {
        if (self.picking) return ui.help(&.{ .{ .key = "F/X", .action = "Select" }, .{ .key = "Fn+L/M", .action = "Page" } });
        const count = self.shelf.of(self.shelf.tab).len;
        if (count > 1) ui.help(&.{.{ .key = "F/X", .action = "Select" }});
        if (count > visible_rows) ui.help(&.{.{ .key = "Fn+L/M", .action = "Page" }});
    }

    pub fn detailsHelp(self: *const Official, ui: *kit.Ui) void {
        pages.help(ui, self.details.page.count, self.visibleLines());
    }
};
