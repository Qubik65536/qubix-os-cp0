//! The screens of the official catalogue: its three tabs, the list of categories on G, and the
//! details of an app, where Enter installs or updates it with apt and D removes it.

const std = @import("std");
const kit = @import("kit");
const apt = @import("apt.zig");
const lists = @import("lists.zig");
const official = @import("official.zig");
const reasons = @import("reasons.zig");
const shelves = @import("shelf.zig");

const debian = kit.debian;
const Text = kit.Text;
const Hint = kit.widgets.Hint;
const Tab = lists.Tab;

const visible_rows = 4;
const visible_groups = 6;
/// Characters of a line of text across the screen.
const line_room = 38;
/// Characters of an app's name that the prompt for the password shows.
const title_room = 26;
/// Lines of an app's text in view, alone and above the progress or a message.
const lines_alone = 6;
const lines_above_status = 3;
const tab_count = std.meta.fieldNames(Tab).len;
/// How often it looks at background work.
const tick_ms = 50;
/// How long the notice stays that the list could not be refreshed.
const notice_ms = 4000;

/// Page up and page down move a screen of rows.
pub fn pageStep(event: kit.KeyEvent, rows: usize) ?isize {
    if (event.is(.pgup)) return -@as(isize, @intCast(rows));
    if (event.is(.pgdn)) return @intCast(rows);
    return null;
}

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

/// The first line of a text that fits, and the text after it. A line ends at its last space
/// that fits; a word longer than the line is cut.
fn nextLine(text: []const u8) struct { []const u8, []const u8 } {
    var index: usize = 0;
    var cells: usize = 0;
    var space: usize = 0;
    while (index < text.len) {
        const decoded = kit.utf8.decode(text, index);
        if (decoded.code == ' ') space = index;
        cells += kit.cellsOf(decoded.code);
        if (cells > line_room) {
            const end = if (space > 0) space else index;
            return .{ text[0..end], std.mem.trimStart(u8, text[end..], " ") };
        }
        index += decoded.length;
    }
    return .{ text, "" };
}

/// The text of an app, broken into the lines of the screen once, when its details open.
const Page = struct {
    text: [18 * 1024]u8 = undefined,
    lines: [1024][]const u8 = undefined,
    count: usize = 0,

    fn set(self: *Page, shelf: *const shelves.Shelf, entry: *const official.Entry) void {
        var out: std.Io.Writer = .fixed(&self.text);
        write(&out, shelf, entry) catch {};
        self.count = 0;
        var paragraphs = std.mem.splitScalar(u8, out.buffered(), '\n');
        while (paragraphs.next()) |paragraph| {
            var rest = paragraph;
            while (true) {
                if (self.count == self.lines.len) return;
                self.lines[self.count], rest = nextLine(rest);
                self.count += 1;
                if (rest.len == 0) break;
            }
        }
    }

    fn write(out: *std.Io.Writer, shelf: *const shelves.Shelf, entry: *const official.Entry) !void {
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
};

/// The app on the details screen, and what happened to it.
const Details = struct {
    package: Text(debian.max_name) = .{},
    page: Page = .{},
    /// The first line in view.
    top: usize = 0,
    confirming: bool = false,
    /// The question before removing, while confirming. Remove starts selected.
    question: kit.Confirmation = undefined,
    question_text: [160]u8 = undefined,
    /// How the last action ended, and a second line about it.
    message: Text(48) = .{},
    note: Text(160) = .{},
    is_problem: bool = false,
};

pub const Options = struct {
    shelf: shelves.Options = .{},
    /// Where packages are downloaded to, or null without a home folder.
    work_folder: ?[]const u8 = null,
    tools: apt.Tools = .{},
};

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
    fn detailsIndex(self: *const Official) ?usize {
        return (self.shelf.catalogue orelse return null).find(self.details.package.get());
    }

    pub fn openDetails(self: *Official, index: usize) void {
        self.details = .{ .package = .init(self.entryOf(index).package) };
        self.details.page.set(&self.shelf, self.entryOf(index));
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
        self.details.note.set(note);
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
            else => return,
        }
        job.phase = .idle;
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
        if (!self.settling and self.job.has_run) {
            self.shelf.rescan();
            self.settling = true;
        }
        if (!self.settling or !self.shelf.isReading()) self.settle();
    }

    /// The Store is back in front, perhaps after days, or with a network it didn't have.
    pub fn returned(self: *Official) void {
        self.shelf.refresh();
    }

    /// Time has passed. Returns true when the lists may have changed.
    pub fn tick(self: *Official, elapsed_ms: u32) bool {
        self.notice_left_ms -|= elapsed_ms;
        const event = self.shelf.step(elapsed_ms);
        if (event == .changed) {
            // Its text may have changed too.
            if (self.detailsIndex()) |index| self.details.page.set(&self.shelf, self.entryOf(index));
        }
        if (event == .failed and self.shelf.catalogue != null) self.notice_left_ms = notice_ms;
        if (self.password.tick(elapsed_ms) == .allowed) self.job.unlock();
        if (self.job.isBusy()) self.job.step(elapsed_ms);
        self.followJob();
        return event == .changed;
    }

    /// Installs or updates the app on screen.
    fn act(self: *Official) void {
        const index = self.detailsIndex() orelse return;
        const status = self.shelf.status(index);
        if (status == .installed) return;
        self.job.begin(self.io, self.options.tools, self.options.work_folder, self.entryOf(index), if (status == .update) .update else .install);
        self.followJob();
    }

    fn askToRemove(self: *Official) void {
        const index = self.detailsIndex() orelse return;
        if (self.shelf.status(index) == .install) return;
        const details = &self.details;
        // The text has room for the longest title.
        const question = std.fmt.bufPrint(&details.question_text, "Remove {s} from this device?", .{self.entryOf(index).title}) catch unreachable;
        details.question = .init(.{ .message = question, .confirm_label = "Remove", .cancel_label = "Keep", .default_choice = .confirm });
        details.confirming = true;
        self.say("", "", false);
    }

    /// Enter gives the selected answer, Esc keeps the app.
    pub fn handleQuestionKey(self: *Official, event: kit.KeyEvent) void {
        switch (self.details.question.handleKey(event)) {
            .pending => {},
            .cancelled => self.details.confirming = false,
            .confirmed => {
                self.details.confirming = false;
                self.job.beginRemove(self.io, self.options.tools, self.options.work_folder, self.details.package.get());
                self.followJob();
            },
        }
    }

    fn visibleLines(self: *const Official) usize {
        return if (self.isWorking() or self.details.message.length > 0) lines_above_status else lines_alone;
    }

    fn scroll(self: *Official, lines: isize) void {
        const last: isize = @intCast(self.details.page.count -| self.visibleLines());
        self.details.top = @intCast(std.math.clamp(@as(isize, @intCast(self.details.top)) + lines, 0, last));
    }

    /// A key of the details. Returns true when it leaves them.
    pub fn handleDetailsKey(self: *Official, event: kit.KeyEvent) bool {
        if (pageStep(event, self.visibleLines() - 1)) |lines| {
            self.scroll(lines);
            return false;
        }
        const way = kit.nav(event);
        if (way == .up or way == .down) {
            self.scroll(if (way == .up) -1 else 1);
            return false;
        }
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

    fn emptyMessage(self: *const Official) [2][]const u8 {
        const shelf = &self.shelf;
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
        const current = self.shelf.installedVersion(index) orelse return ui.print("Version {s}", .{listed});
        return if (self.shelf.status(index) == .update) ui.print("{s}, Update to {s}", .{ current, listed }) else ui.print("Version {s}, Installed", .{current});
    }

    /// What the job does now, or how the last action ended.
    fn statusPart(self: *const Official, ui: *kit.Ui) ?*kit.ui.Element {
        const percent = self.job.percent();
        if (self.isWorking()) {
            const caption = switch (self.job.phase) {
                .downloading => ui.print("Downloading {d}%", .{percent}),
                .checking => "Checking the Package",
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
        const page = &self.details.page;
        const visible = self.visibleLines();
        // It may be past the end after the room or the text changed.
        const first = @min(self.details.top, page.count -| visible);
        const lines = ui.column().grow().clip();
        for (page.lines[first..@min(first + visible, page.count)]) |line| _ = lines.child(ui.text(line).height(kit.mono.lineHeight()));
        if (page.count > visible) _ = lines.child(ui.scrollBar(first, visible, page.count).at(.top_right, .none, .none).height(@as(i32, @intCast(visible)) * kit.mono.lineHeight()));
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
        if (self.password.isOpen()) self.password.show(ui, body);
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
            .installed => &.{ .{ .key = "D", .action = "Remove" }, .{ .key = "Esc", .action = "Back" } },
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
        if (self.details.page.count > self.visibleLines()) ui.help(&.{ .{ .key = "F/X", .action = "Read On" }, .{ .key = "Fn+L/M", .action = "Page" } });
    }
};

test "text breaks at spaces, and between Chinese characters" {
    const first = nextLine("The quick brown fox jumps over the lazy dog");
    try std.testing.expectEqualStrings("The quick brown fox jumps over the", first[0]);
    try std.testing.expectEqualStrings("lazy dog", first[1]);
    const twenty: [20][3]u8 = @splat("旗".*);
    const chinese = nextLine(std.mem.asBytes(&twenty));
    try std.testing.expectEqual(19 * 3, chinese[0].len);
    try std.testing.expectEqual(3, chinese[1].len);
    try std.testing.expectEqualStrings("", nextLine("")[0]);
}
