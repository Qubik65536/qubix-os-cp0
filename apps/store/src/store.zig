//! The Store's screen: Browse, Installed and Updates in tabs, search by name or share code, and
//! the details of an app, where Enter installs or updates it and D removes it.
//!
//! It shows one catalogue at a time, and Tab changes to the other: Qubix's own, whose apps go into
//! the apps folder, or the official one of the device, which official_screen.zig draws. Search
//! looks in both.

const builtin = @import("builtin");
const std = @import("std");
const kit = @import("kit");
const apt = @import("apt.zig");
const catalogues = @import("catalogue.zig");
const fixture = @import("fixture.zig");
const home = @import("home.zig");
const installed_apps = @import("installed.zig");
const jobs = @import("job.zig");
const lists = @import("lists.zig");
const official_catalogue = @import("official.zig");
const official_screen = @import("official_screen.zig");
const reasons = @import("reasons.zig");
const sources = @import("source.zig");
const Text = kit.Text;

const Catalogue = catalogues.Catalogue;
const Folders = installed_apps.Folders;
const Installed = installed_apps.Installed;
const Item = lists.Item;
const Lists = lists.Lists;
const Official = official_screen.Official;
const View = lists.View;
const shelves = @import("shelf.zig");
const pages = @import("page.zig");
const pageStep = pages.pageStep;
const line_room = pages.line_room;
/// Has room for the longest summary, and the place of the catalogue before it.
const Page = pages.Page(1024, 48);
pub const OfficialOptions = official_screen.Options;
pub const Source = sources.Source;
pub const Tab = lists.Tab;

const max_index = 64 * 1024;
const max_query = 24;
const visible_rows = 4;
const tick_ms = 20;
const tab_count = std.meta.fieldNames(Tab).len;
/// Characters of a title that fit beside the status of a row.
const title_room = 22;
const nothing_changed = "Nothing changed.";

/// The example of the system's tour that this app reports done; see kit/example.zig.
const example_name = "store-code";
/// The share code that the example searches for, and the app that has it.
const example_code = "N42";
const example_title = "Field Notes";

const Screen = enum { list, find, details };

/// Where the catalogue is.
const Loading = enum { none, loading, ready, failed };

/// The two catalogues.
const Origin = enum {
    official,
    qubix,

    fn label(self: Origin) []const u8 {
        return switch (self) {
            .official => "Official",
            .qubix => "Qubix",
        };
    }
};

/// An app that a search found. An official one is an index into its catalogue.
const Result = union(Origin) { official: usize, qubix: Item };

/// The app that a row of the results had.
const SelectedResult = struct { origin: Origin, name: Text(kit.debian.max_name) };

fn isFindKey(event: kit.KeyEvent) bool {
    return event.is(.space) or (event.key == .character and event.key.character == ' ');
}

/// A list of the store: the rows in view scroll only as far as they must.
const list_state: kit.ListState = .{ .rows = visible_rows, .scroll = .as_needed };
/// The results of a search, where letters type, so only the arrows move.
const results_state: kit.ListState = .{ .rows = visible_rows, .scroll = .as_needed, .typing = true };

/// The app on the details screen, and what happened to it. An official app has its details in
/// official_screen.zig.
const Details = struct {
    origin: Origin = .qubix,
    name: Text(catalogues.max_name) = .{},
    /// Where Esc goes back to.
    from: Screen = .list,
    scroll: pages.Scroll = .{},
    confirming: bool = false,
    /// The app that the question is about. Nothing else with its name is removed.
    seen: installed_apps.Seen = undefined,
    /// The question before removing, while confirming. Remove starts selected.
    question: kit.Confirmation = undefined,
    /// The question's text, with the app's title: the question shows it from here.
    question_text: [catalogues.max_title + 48]u8 = undefined,
    /// How the last action ended, and a second line for when nothing changed.
    message: Text(line_room) = .{},
    note: Text(256) = .{},
    /// A key came since the note did. See official_screen.showLongNote.
    is_read: bool = false,
    is_problem: bool = false,
};

/// A state of the app for a picture in the documentation.
pub const Showing = struct {
    tab: Tab = .browse,
    selected: usize = 0,
    /// Typed into search, which then shows.
    query: ?[]const u8 = null,
    /// The app whose details show.
    details: ?[]const u8 = null,
    /// A download of that app, this far along in percent.
    progress: ?u8 = null,
};

pub const Store = struct {
    io: std.Io = undefined,
    /// The catalogue that the lists show.
    origin: Origin = .qubix,
    /// Null in the tests of Qubix's own catalogue.
    official: ?Official = null,
    /// The file that keeps which catalogue showed last, or null to forget it.
    origin_path: ?[]const u8 = null,
    source: Source = .none,
    /// The source stands for Qubix's own server in a picture of the documentation.
    is_picture: bool = false,
    folders: ?Folders = null,
    loading: Loading = .none,
    load_problem: ?anyerror = null,
    index: [max_index]u8 = undefined,
    index_transfer: sources.Transfer = .{},
    catalogue: Catalogue = .{},
    installed: Installed = .{},
    /// Why the apps folder couldn't be read the last time. The apps from before stay known.
    read_problem: ?anyerror = null,
    lists: Lists = .{},
    screen: Screen = .list,
    tab: Tab = .browse,
    selections: [tab_count]kit.ListState = @splat(list_state),
    /// The keys that are down: a held key that opened a screen does nothing more there.
    held: kit.HeldKeys = .{},
    query: kit.TextField = .init(max_query),
    results: [lists.max_items + official_catalogue.max_entries]Result = undefined,
    result_count: usize = 0,
    result_selection: kit.ListState = results_state,
    details: Details = .{},
    job: jobs.Job = .{},
    /// How the last job ended: done, failed or cancelled.
    outcome: jobs.Phase = .idle,
    /// The result of the tour's example was seen, for the tests.
    example_reached: bool = false,

    /// The catalogue and the apps folder together, which every list reads.
    fn apps(self: *const Store) View {
        return .{ .catalogue = &self.catalogue, .installed = &self.installed };
    }

    /// The app of the share code shows in the results. Only when the system's tour opened
    /// the app for this example.
    fn reachExample(self: *Store) void {
        if (!std.mem.eql(u8, kit.example.name() orelse return, example_name)) return;
        self.example_reached = true;
        kit.example.done();
    }

    /// Where Qubix's catalogue comes from. There is no server yet, so the user has named it.
    fn namedPlace(self: *const Store) ?[]const u8 {
        if (self.is_picture) return null;
        return switch (self.source) {
            .none => null,
            .folder, .web => |named| named,
        };
    }

    fn addResult(self: *Store, result_: Result) void {
        self.results[self.result_count] = result_;
        self.result_count += 1;
    }

    /// Adds the apps that match a query this well: the official ones, then Qubix's in the order
    /// of Browse, then of Installed.
    fn addMatches(self: *Store, query: []const u8, rank: u2) void {
        if (self.official) |*official| for (official.shelf.entries(), 0..) |*entry, index| {
            if (lists.rank(entry.code, entry.title, entry.package, query) == rank) self.addResult(.{ .official = index });
        };
        const apps_ = self.apps();
        for ([_]Tab{ .browse, .installed }) |tab| for (self.lists.of(tab)) |item| {
            // Installed lists the catalogue's apps again; only the others are new.
            if (tab == .installed and item.entry != null) continue;
            const code = if (apps_.catalogueEntry(item)) |entry| entry.code else "";
            if (lists.rank(code, apps_.title(item), apps_.name(item), query) == rank) self.addResult(.{ .qubix = item });
        };
    }

    /// The name of an app that a search found.
    fn resultName(self: *const Store, found: Result) []const u8 {
        return switch (found) {
            .official => |index| self.official.?.shelf.entries()[index].package,
            .qubix => |item| self.apps().name(item),
        };
    }

    /// The app selected in the results. A new list of apps can move it to another row.
    fn selectedResult(self: *const Store) ?SelectedResult {
        if (self.result_count == 0) return null;
        const found = self.results[self.result_selection.selected];
        return .{ .origin = found, .name = .init(self.resultName(found)) };
    }

    /// Finds apps by name or share code in both catalogues and the apps folder. The best matches
    /// come first.
    fn search(self: *Store, kept: ?SelectedResult) void {
        const query = std.mem.trim(u8, self.query.text(), " ");
        self.result_count = 0;
        if (query.len > 0) for (0..lists.rank_count) |rank| self.addMatches(query, @intCast(rank));
        self.result_selection.clamp(self.result_count);
        if (kept) |app| for (self.results[0..self.result_count], 0..) |found, index| {
            if (found != app.origin or !std.mem.eql(u8, self.resultName(found), app.name.get())) continue;
            self.result_selection.selected = index;
            self.result_selection.clamp(self.result_count);
        };
        if (self.screen != .find or !std.ascii.eqlIgnoreCase(query, example_code)) return;
        for (self.results[0..@min(self.result_count, visible_rows)]) |found| switch (found) {
            .qubix => |item| if (std.mem.eql(u8, self.apps().title(item), example_title)) self.reachExample(),
            .official => {},
        };
    }

    /// Reads the apps folder again and rebuilds the lists. The selected apps stay selected, wherever they are now.
    fn refresh(self: *Store) void {
        var names: [tab_count]Text(catalogues.max_name) = @splat(.{});
        for (&names, self.selections, std.enums.values(Tab)) |*name, selection, tab| {
            const items = self.lists.of(tab);
            if (selection.selected < items.len) name.set(self.apps().name(items[selection.selected]));
        }
        const kept = self.selectedResult();
        self.read_problem = null;
        if (self.folders) |folders| folders.load(&self.installed) catch |err| {
            std.log.info("can't read the apps folder: {t}", .{err});
            self.read_problem = err;
        } else self.installed.count = 0;
        self.lists = .build(self.apps());
        for (&self.selections, names, std.enums.values(Tab)) |*selection, name, tab| {
            const items = self.lists.of(tab);
            for (items, 0..) |item, index| if (std.mem.eql(u8, self.apps().name(item), name.get())) {
                selection.selected = index;
            };
            selection.clamp(items.len);
        }
        self.search(kept);
    }

    /// What a tab shows. What is installed is unknown while the apps folder can't be read.
    fn itemsOf(self: *const Store, tab: Tab) []const Item {
        return if (tab != .browse and self.read_problem != null) &.{} else self.lists.of(tab);
    }

    fn failLoading(self: *Store, problem: anyerror) void {
        std.log.info("can't read the catalogue: {t}", .{problem});
        self.loading = .failed;
        self.load_problem = problem;
    }

    fn useIndex(self: *Store, text: []const u8) void {
        self.catalogue = Catalogue.parse(text) catch |err| return self.failLoading(err);
        self.loading = .ready;
        const before = self.selections;
        self.refresh();
        // The apps of the catalogue come first now, so a list at its top stays there.
        for (&self.selections, before) |*selection, state| if (state.selected == 0) selection.reset();
    }

    /// Opens the store and reads the apps folder. A catalogue on the web arrives in the
    /// background; one in a folder is read at once.
    pub fn init(self: *Store, io: std.Io, source: Source, apps_path: ?[]const u8) void {
        self.* = .{ .io = io, .source = source, .folders = if (apps_path) |path| Folders.init(io, path) else null };
        self.refresh();
        switch (source) {
            .none => {},
            .folder => {
                var place: [sources.max_place]u8 = undefined;
                const path = source.indexPlace(&place) catch |err| return self.failLoading(err);
                const text = kit.paths.readFile(io, .cwd(), path, &self.index) catch |err| return self.failLoading(err);
                // A file that fills the memory may go on after it.
                if (text.len == max_index) self.failLoading(error.TooBig) else self.useIndex(text);
            },
            .web => |address| {
                self.loading = .loading;
                self.index_transfer.start(io, address, .{ .memory = &self.index }, max_index) catch |err| self.failLoading(err);
            },
        }
    }

    /// Adds the official catalogue, which shows first unless the other one showed last.
    pub fn addOfficial(self: *Store, options: OfficialOptions, origin_path: ?[]const u8) void {
        self.origin_path = origin_path;
        var buffer: [16]u8 = undefined;
        const kept = if (origin_path) |path| kit.paths.readFile(self.io, .cwd(), path, &buffer) catch "" else "";
        self.origin = std.meta.stringToEnum(Origin, std.mem.trim(u8, kept, " \r\n")) orelse .official;
        self.official = .{};
        self.official.?.start(self.io, options);
    }

    /// Shows the other catalogue, also at the next start.
    fn changeOrigin(self: *Store) void {
        if (self.official == null) return;
        self.origin = if (self.origin == .official) .qubix else .official;
        const path = self.origin_path orelse return;
        shelves.keep(self.io, path, @tagName(self.origin)) catch |err| std.log.info("can't keep the choice of the catalogue: {t}", .{err});
    }

    /// Stops what still runs in the background. Without this, quitting would wait until a
    /// server that doesn't answer gives up, for a minute or more.
    pub fn close(self: *Store) void {
        self.job.cancel();
        self.index_transfer.cancel();
        if (self.official) |*official| official.close();
    }

    /// Takes the question back when it is about an app that is no longer there.
    fn checkQuestion(self: *Store) void {
        const seen = if (self.installed.find(self.details.name.get())) |index| self.installed.apps[index].seen else null;
        if (std.meta.eql(seen, @as(?installed_apps.Seen, self.details.seen))) return;
        self.details.confirming = false;
        self.report(if (seen == null) error.NotInstalled else error.Changed);
    }

    /// The Store has left the front or is back.
    pub fn focused(self: *Store, on: bool) void {
        // Another program may have changed the apps meanwhile. A job reads them when it ends.
        if (on and !self.job.isBusy()) {
            self.refresh();
            if (self.screen == .details and self.details.confirming) self.checkQuestion();
        }
        const official = if (self.official) |*official| official else return;
        if (on) official.returned() else official.password.leave();
    }

    fn detailsItem(self: *const Store) ?Item {
        return self.apps().named(self.details.name.get());
    }

    fn openDetails(self: *Store, item: Item) void {
        self.details = .{ .name = .init(self.apps().name(item)), .from = self.screen };
        self.screen = .details;
    }

    fn openOfficialDetails(self: *Store, index: usize) void {
        self.details = .{ .origin = .official, .from = self.screen };
        self.official.?.openDetails(index);
        self.screen = .details;
    }

    /// The app in a given state, such as for a picture in the documentation. It reads the
    /// catalogue in `store_folder` and the apps in `apps_folder`, and changes neither.
    pub fn showing(self: *Store, io: std.Io, store_folder: []const u8, apps_folder: []const u8, state: Showing) void {
        self.init(io, .{ .folder = store_folder }, apps_folder);
        self.is_picture = true;
        self.tab = state.tab;
        const selection = &self.selections[@backingInt(state.tab)];
        selection.selected = state.selected;
        selection.clamp(self.lists.of(state.tab).len);
        if (state.query) |query| {
            self.screen = .find;
            self.query.setText(query);
            self.search(null);
        }
        const name = state.details orelse return;
        const item = self.apps().named(name) orelse return;
        self.openDetails(item);
        const percent = state.progress orelse return;
        const entry = self.apps().catalogueEntry(item) orelse return;
        const kind: jobs.Kind = if (self.apps().status(item) == .update) .update else .install;
        self.job = .showing(entry, kind, percent);
    }

    /// The same with the official catalogue, from a registry in `folder`, which also stands in
    /// for / to find dpkg's list.
    pub fn showingOfficial(self: *Store, io: std.Io, comptime folder: []const u8, state: enum { list, groups, password, password_shown, wrong_password }) !void {
        self.init(io, .none, null);
        self.origin = .official;
        self.official = .{ .io = io };
        try self.official.?.shelf.load(io, .{ .file = folder ++ "/registry.json", .is_picture = true, .dpkg_status = folder ++ "/var/lib/dpkg/status" });
        switch (state) {
            .list => {},
            .groups => _ = self.handleKey(.{ .key = .{ .character = 'g' }, .down = true }),
            .password, .password_shown, .wrong_password => {
                _ = self.handleKey(.{ .key = .{ .named = .enter }, .down = true });
                self.official.?.showPassword(switch (state) {
                    .password_shown => .shown,
                    .wrong_password => .wrong,
                    else => .typed,
                });
            },
        }
    }

    fn report(self: *Store, problem: anyerror) void {
        self.details.is_read = false;
        self.details.message.set(reasons.describe(problem));
        self.details.note.set(if (problem == error.Changed) "Look at it, then choose again." else nothing_changed);
        // Which folder it is: only the user knows what is in it.
        if (problem == error.FolderInTheWay) if (self.folders) |folders| self.details.note.print("{s}/{s}", .{ folders.apps, self.details.name.get() });
        if (problem == error.HomeIsFull) self.details.note.print("It has {d} apps of Qubix's own kind.", .{home.room});
        self.details.is_problem = true;
    }

    /// Shows how a job ended, and reads the apps folder again after a change.
    fn settle(self: *Store) void {
        const job = &self.job;
        switch (job.phase) {
            .done => {
                if (job.kind == .update) {
                    self.details.message.print("Updated to {s}.", .{job.version.get()});
                } else self.details.message.print("Installed {s}.", .{job.version.get()});
                self.details.note = .{};
                self.details.is_problem = false;
            },
            .failed => self.report(job.problem orelse error.Unknown),
            .cancelled => {
                self.details.message.set("Cancelled.");
                self.details.note.set(nothing_changed);
                self.details.is_problem = false;
            },
            else => return,
        }
        self.outcome = job.phase;
        job.phase = .idle;
        self.refresh();
    }

    /// Installs, updates or repairs the app on screen. Only what the page shows now is replaced.
    fn act(self: *Store) void {
        const item = self.detailsItem() orelse return;
        const status = self.apps().status(item);
        const entry = self.apps().catalogueEntry(item) orelse return;
        if (status == .installed) return;
        self.details.message = .{};
        const seen = if (item.app) |app| self.installed.apps[app].seen else null;
        self.job.begin(self.io, self.folders, self.source, entry, if (status == .update) .update else .install, seen);
        self.settle();
    }

    fn remove(self: *Store) void {
        const folders = self.folders orelse return self.report(error.NoAppsFolder);
        const is_back = folders.remove(self.details.name.get(), self.details.seen) catch |err| {
            self.report(err);
            return self.refresh();
        };
        self.details.message.set("Removed.");
        self.details.note.set(if (is_back) "The version before it is back." else "");
        self.details.is_problem = false;
        self.refresh();
    }

    fn handleListKey(self: *Store, event: kit.KeyEvent) kit.Action {
        if (isFindKey(event)) {
            self.query = .init(max_query);
            self.search(null);
            self.screen = .find;
            return .none;
        }
        if (event.is(.tab)) {
            if (!event.repeat) self.changeOrigin();
            return .none;
        }
        if (self.origin == .official) {
            switch (self.official.?.handleListKey(event)) {
                .none => {},
                .open => |index| self.openOfficialDetails(index),
                .quit => return .quit,
            }
            return .none;
        }
        const shown = self.itemsOf(self.tab);
        const selection = &self.selections[@backingInt(self.tab)];
        if (pageStep(event, visible_rows)) |step| {
            _ = selection.moveBy(step, shown.len);
            return .none;
        }
        var chosen: kit.TabsState = .{ .selected = @backingInt(self.tab) };
        if (chosen.handleKey(event, tab_count) != null) {
            self.tab = @fromBackingInt(@intCast(chosen.selected));
            return .none;
        }
        switch (selection.handleKey(event, shown.len) orelse return .none) {
            .select => {},
            .confirm => |index| self.openDetails(shown[index]),
            .cancel => return .quit,
        }
        return .none;
    }

    /// Letters type here, so moving takes Fn: Fn+F and Fn+X arrive as up and down. The field
    /// gets every key first, its releases too, so that a word being spelled keeps them.
    fn handleFindKey(self: *Store, event: kit.KeyEvent) void {
        switch (self.query.handleKey(event)) {
            .changed => {
                self.result_selection.reset();
                return self.search(null);
            },
            .used => return,
            .ignored => {},
        }
        if (!event.down or event.ctrl or event.alt) return;
        const count = self.result_count;
        if (pageStep(event, visible_rows)) |step| {
            _ = self.result_selection.moveBy(step, count);
            return;
        }
        switch (self.result_selection.handleKey(event, count) orelse return) {
            .select => {},
            .confirm => |index| switch (self.results[index]) {
                .official => |entry| self.openOfficialDetails(entry),
                .qubix => |item| self.openDetails(item),
            },
            .cancel => self.screen = .list,
        }
    }

    fn handleDetailsKey(self: *Store, event: kit.KeyEvent) void {
        if (event.down and !event.repeat) self.details.is_read = true;
        var page: Page = .{};
        self.detailsPage(&page);
        if (self.details.scroll.handleKey(event, page.count, self.visibleLines())) return;
        if (self.job.isBusy()) {
            if (event.is(.esc)) {
                self.job.cancel();
                self.settle();
            }
            return;
        }
        if (event.is(.esc)) {
            self.screen = self.details.from;
        } else if (event.is(.enter)) {
            self.act();
        } else if (official_screen.isRemoveKey(event)) {
            if ((self.detailsItem() orelse return).app == null) return;
            // The question is about what is there now.
            self.refresh();
            const item = self.detailsItem() orelse return self.report(error.NotInstalled);
            if (self.read_problem) |problem| return self.report(problem);
            self.details.seen = self.installed.apps[item.app orelse return self.report(error.NotInstalled)].seen orelse return self.report(error.NotInstalled);
            // The text has room for the longest title.
            const question = std.fmt.bufPrint(&self.details.question_text, "Remove {s}? Its folder and files go too.", .{self.apps().title(item)}) catch unreachable;
            self.details.question = .init(.{ .message = question, .confirm_label = "Remove", .cancel_label = "Keep", .default_choice = .confirm });
            self.details.confirming = true;
            self.details.message = .{};
        }
    }

    /// Enter gives the selected answer, Esc keeps the app.
    fn handleQuestionKey(self: *Store, event: kit.KeyEvent) void {
        switch (self.details.question.handleKey(event)) {
            .pending => {},
            .cancelled => self.details.confirming = false,
            .confirmed => {
                self.details.confirming = false;
                self.remove();
            },
        }
    }

    /// Whether the details of an official app show.
    fn isOfficialApp(self: *const Store) bool {
        return self.screen == .details and self.details.origin == .official;
    }

    /// Whether the list of the official categories shows.
    fn isPicking(self: *const Store) bool {
        return self.screen == .list and self.origin == .official and self.official.?.picking;
    }

    fn isConfirming(self: *const Store) bool {
        return if (self.isOfficialApp()) self.official.?.details.confirming else self.screen == .details and self.details.confirming;
    }

    /// Whether the prompt for the password is open.
    fn isAsking(self: *const Store) bool {
        return if (self.official) |*official| official.password.isOpen() else false;
    }

    /// What has the keys: a screen, or the question, prompt or list over one.
    fn owner(self: *const Store) struct { Screen, bool, bool, bool } {
        return .{ self.screen, self.isConfirming(), self.isAsking(), self.isPicking() };
    }

    pub fn handleKey(self: *Store, key: kit.KeyEvent) kit.Action {
        const event = self.held.filter(key) orelse return .none;
        const before = self.owner();
        defer if (!std.meta.eql(before, self.owner())) {
            _ = self.held.handOver();
        };
        if (self.isAsking()) {
            self.official.?.handlePasswordKey(event);
            return .none;
        }
        // The question has every key, its repeats and releases too.
        if (self.isConfirming()) {
            if (self.isOfficialApp()) self.official.?.handleQuestionKey(event) else self.handleQuestionKey(event);
            return .none;
        }
        if (self.screen == .find) {
            self.handleFindKey(event);
            return .none;
        }
        if (!event.down or event.ctrl or event.alt) return .none;
        if (self.isPicking()) {
            self.official.?.handleGroupKey(event);
            return .none;
        }
        if (self.isOfficialApp()) {
            if (self.official.?.handleDetailsKey(event)) self.screen = self.details.from;
            return .none;
        }
        switch (self.screen) {
            .list => return self.handleListKey(event),
            .find => self.handleFindKey(event),
            // Nothing here moves, so each action takes a fresh press.
            .details => if (!event.repeat) self.handleDetailsKey(event),
        }
        return .none;
    }

    pub fn tickInterval(self: *const Store) ?u32 {
        if (self.job.isBusy() or self.loading == .loading) return tick_ms;
        return if (self.official) |*official| official.tickInterval() else null;
    }

    fn pollIndex(self: *Store, elapsed_ms: u32) void {
        const transfer = &self.index_transfer;
        if (transfer.finished()) {
            transfer.result catch |err| return self.failLoading(err);
            return self.useIndex(transfer.bytes());
        }
        if (transfer.isSilent(elapsed_ms)) {
            transfer.cancel();
            self.failLoading(error.Timeout);
        }
    }

    pub fn tick(self: *Store, elapsed_ms: u32) void {
        if (self.loading == .loading) self.pollIndex(elapsed_ms);
        if (self.job.isBusy()) {
            self.job.step(elapsed_ms);
            self.settle();
        }
        const was_asking = self.isAsking();
        // A new catalogue has other indexes, which the results use.
        const kept = if (self.screen == .list) null else self.selectedResult();
        if (self.official) |*official| if (official.tick(elapsed_ms)) self.search(kept);
        // A key that is down stays with what was there before.
        if (was_asking != self.isAsking()) _ = self.held.handOver();
    }

    /// The three lists as tabs. The count of updates shows on every tab, so an update is never
    /// missed.
    fn tabs(self: *const Store, ui: *kit.Ui) *kit.ui.Element {
        var labels: [tab_count][]const u8 = undefined;
        for (&labels, std.enums.values(Tab)) |*label, tab| label.* = tab.label();
        var counts: [tab_count]usize = @splat(0);
        counts[@backingInt(Tab.updates)] = self.itemsOf(.updates).len;
        return ui.tabs(&.{ .selected = @backingInt(self.tab) }, &labels, .{ .counts = &counts });
    }

    /// A row, which says whether you can install the app, have it or can update it.
    fn itemRow(self: *const Store, ui: *kit.Ui, item: Item, selected: bool) kit.ui.ListItem {
        const apps_ = self.apps();
        const status = apps_.status(item);
        var title_buffer: [4 * title_room]u8 = undefined;
        return .{
            .label = ui.keepBytes(kit.fit(apps_.title(item), title_room, .{}, &title_buffer)),
            .value = status.label(),
            .bitmap = apps_.icon(item),
            .icon = .apps,
            // A filled selected row has its own text colour, which the status takes too.
            .value_color = if (selected and ui.theme.selected == .fill) null else status.color(),
        };
    }

    fn rows(self: *const Store, ui: *kit.Ui, all: []const Item, state: kit.ListState) *kit.ui.Element {
        const first = state.first(all.len);
        const shown = all[first..@min(first + visible_rows, all.len)];
        var rows_: [visible_rows]kit.ui.ListItem = undefined;
        for (rows_[0..shown.len], shown, first..) |*row, item, index| row.* = self.itemRow(ui, item, index == state.selected);
        return ui.listWindow(&state, rows_[0..shown.len], all.len, .{ .scroll_bar = true });
    }

    /// The results in view, each with its catalogue in the colour of its status.
    fn resultRows(self: *const Store, ui: *kit.Ui) *kit.ui.Element {
        const state = &self.result_selection;
        const first = state.first(self.result_count);
        const shown = self.results[first..@min(first + visible_rows, self.result_count)];
        var rows_: [visible_rows]kit.ui.ListItem = undefined;
        for (rows_[0..shown.len], shown, first..) |*row, found, index| switch (found) {
            .official => |entry| row.* = self.official.?.resultRow(ui, entry, index == state.selected),
            .qubix => |item| {
                row.* = self.itemRow(ui, item, index == state.selected);
                row.value = if (self.namedPlace() == null) Origin.qubix.label() else "Custom";
            },
        };
        return ui.listWindow(state, rows_[0..shown.len], self.result_count, .{ .scroll_bar = true });
    }

    fn emptyMessage(self: *const Store) [2][]const u8 {
        if (self.tab != .browse) if (self.read_problem) |problem| return .{ official_screen.unknown_apps, reasons.describeReading(problem) };
        return switch (self.tab) {
            .browse => switch (self.loading) {
                .none => .{ "No store is set.", "Set QUBIX_STORE or store-url." },
                .loading => .{ "Loading the Catalogue...", "" },
                .failed => .{ "Can't read the catalogue.", reasons.describeLoading(self.load_problem orelse error.Unknown) },
                .ready => .{ "The catalogue is empty.", "" },
            },
            .installed => .{ "No apps are installed.", "Browse has apps to install." },
            .updates => .{ "Every app is up to date.", "" },
        };
    }

    fn listScreen(self: *const Store, ui: *kit.Ui) void {
        const shown = self.itemsOf(self.tab);
        const message = self.emptyMessage();
        ui.add(.{
            self.tabs(ui),
            if (shown.len == 0) ui.emptyState(message[0], .{ .detail = message[1] }) else self.rows(ui, shown, self.selections[@backingInt(self.tab)]),
        });
    }

    fn findScreen(self: *const Store, ui: *kit.Ui) void {
        const field = ui.input(&self.query, "~$");
        if (std.mem.trim(u8, self.query.text(), " ").len == 0) return ui.add(.{ field, ui.emptyState("Type a name or a share code.", .{}) });
        if (self.result_count == 0) return ui.add(.{ field, ui.emptyState("No app or share code matches.", .{ .detail = "Esc returns to the list." }) });
        ui.add(.{ field, self.resultRows(ui) });
    }

    /// The download in progress, or how the last action ended. While a removal waits for an
    /// answer, the dialog asks instead.
    fn result(self: *const Store, ui: *kit.Ui) ?*kit.ui.Element {
        if (self.job.isBusy()) {
            const caption = switch (self.job.phase) {
                .downloading => ui.print("Downloading {d}%", .{self.job.percent()}),
                .checking => "Checking the Checksum",
                else => "Installing",
            };
            return ui.progress(if (self.job.phase == .downloading) self.job.percent() else 100, .{ .caption = caption });
        }
        // Two empty lines would take the room of the text above.
        if (self.details.confirming or self.details.message.length == 0) return null;
        return ui.column().children(.{
            ui.text(self.details.message.get()).color(if (self.details.is_problem) .highlight else .name),
            ui.text(self.details.note.get()).ellipsis(),
        });
    }

    fn versionLine(self: *const Store, ui: *kit.Ui, item: Item) []const u8 {
        const apps_ = self.apps();
        const current = apps_.installedVersion(item) orelse "";
        return switch (apps_.status(item)) {
            .install => ui.print("Version {s}", .{apps_.catalogueEntry(item).?.version}),
            .update => ui.print("{s}, Update to {s}", .{ current, apps_.catalogueEntry(item).?.version }),
            .installed => if (current.len > 0) ui.print("Version {s}, Installed", .{current}) else "Installed",
            .damaged => if (current.len > 0) ui.print("Version {s}, Damaged", .{current}) else "Damaged",
            .taken => if (item.app == null)
                ui.print("Version {s}", .{apps_.catalogueEntry(item).?.version})
            else if (current.len > 0) ui.print("Version {s}, Installed", .{current}) else "Installed",
        };
    }

    /// The name of the app on the details screen, also after it was removed.
    fn detailsTitle(self: *const Store, ui: *kit.Ui) []const u8 {
        if (self.detailsItem()) |item| return self.apps().title(item);
        var title: [catalogues.max_title]u8 = undefined;
        return ui.keepBytes(kit.appTitle(self.details.name.get(), &title));
    }

    /// What it says about the app on the details screen: where the catalogue comes from, and the summary.
    fn detailsPage(self: *const Store, page: *Page) void {
        var out: std.Io.Writer = .fixed(&page.text);
        // Whoever runs the catalogue also vouches for its checksums.
        if (self.namedPlace()) |from| out.print("From {s}", .{from}) catch {};
        if (self.detailsItem()) |item| {
            const listed = self.apps().catalogueEntry(item);
            switch (self.apps().status(item)) {
                .damaged => out.print("{s}Home can't start it. {s}", .{ if (out.end > 0) "\n" else "", if (listed == null) "Remove it, or install it again." else "Installing it again repairs it." }) catch {},
                .taken => out.print("{s}Qubix OS uses the name {s} itself, so Home doesn't show this app. {s}", .{ if (out.end > 0) "\n" else "", self.apps().name(item), if (item.app == null) "It can't be installed." else "You can remove it." }) catch {},
                else => {},
            }
            if (listed) |entry| out.print("{s}{s}", .{ if (out.end > 0) "\n" else "", entry.summary }) catch {};
        }
        page.wrap(out.end);
    }

    fn visibleLines(self: *const Store) usize {
        return pages.Scroll.visible(self.job.isBusy() or self.details.message.length > 0);
    }

    /// The app's icon, name and version, its size and share code, then what it does, which scrolls, and at the
    /// bottom how the last action went. It looks like that of an official app.
    fn detailsScreen(self: *const Store, ui: *kit.Ui) void {
        const apps_ = self.apps();
        const content = ui.column().grow().paddingX(.small).gap(.small);
        ui.add(content);
        const item = self.detailsItem() orelse {
            _ = content.children(.{ ui.spacer(), self.result(ui) });
            return;
        };
        const icon = if (apps_.icon(item)) |bitmap| ui.bitmap(bitmap) else ui.icon(.apps);
        _ = content.child(ui.row().gap(.medium).alignment(.center).children(.{
            icon.color(.icon),
            ui.column().grow().children(.{ ui.text(apps_.title(item)).ellipsis().color(.name), ui.text(self.versionLine(ui, item)).ellipsis() }),
        }));
        if (apps_.catalogueEntry(item)) |listed| _ = content.children(.{
            ui.row().gap(.large).children(.{
                ui.pair("Size", ui.print("{d} KB", .{(listed.size + 1023) / 1024}), .{}),
                ui.pair("Code", listed.code, .{}),
            }),
        });
        var page: Page = .{};
        self.detailsPage(&page);
        _ = content.children(.{ self.details.scroll.view(ui, page.list(), self.visibleLines()), self.result(ui) });
        if (!self.job.isBusy()) official_screen.showLongNote(ui, self.details.note.get(), self.details.is_read);
        if (self.details.confirming) ui.confirmation(&self.details.question);
    }

    fn detailsHints(self: *const Store) []const kit.widgets.Hint {
        if (self.job.isBusy()) return &.{.{ .key = "Esc", .action = "Cancel" }};
        // The question gives its own.
        if (self.details.confirming) return &.{};
        const item = self.detailsItem() orelse return &.{.{ .key = "Esc", .action = "Back" }};
        return switch (self.apps().status(item)) {
            .install => &.{ .{ .key = "Ent", .action = "Install" }, .{ .key = "Esc", .action = "Back" } },
            .update => &.{ .{ .key = "Ent", .action = "Update" }, .{ .key = "D", .action = "Remove" }, .{ .key = "Esc", .action = "Back" } },
            .installed => &.{ .{ .key = "D", .action = "Remove" }, .{ .key = "Esc", .action = "Back" } },
            .taken => if (item.app == null)
                &.{.{ .key = "Esc", .action = "Back" }}
            else
                &.{ .{ .key = "D", .action = "Remove" }, .{ .key = "Esc", .action = "Back" } },
            .damaged => if (item.entry == null)
                &.{ .{ .key = "D", .action = "Remove" }, .{ .key = "Esc", .action = "Back" } }
            else
                &.{ .{ .key = "Ent", .action = "Repair" }, .{ .key = "D", .action = "Remove" }, .{ .key = "Esc", .action = "Back" } },
        };
    }

    fn hints(self: *const Store) []const kit.widgets.Hint {
        if (self.screen == .list and self.origin == .official) return self.official.?.listHints();
        if (self.isOfficialApp()) return self.official.?.detailsHints();
        return switch (self.screen) {
            // An empty list has nothing to open.
            .list => if (self.itemsOf(self.tab).len == 0)
                &.{ .{ .key = "Z/C", .action = "Tab" }, .{ .key = "Spc", .action = "Find" }, .{ .key = "Esc", .action = "Back" } }
            else
                &.{ .{ .key = "Z/C", .action = "Tab" }, .{ .key = "Ent", .action = "Open" }, .{ .key = "Spc", .action = "Find" } },
            .find => if (self.result_count == 0) &.{.{ .key = "Esc", .action = "Back" }} else &.{ .{ .key = "Ent", .action = "Open" }, .{ .key = "Esc", .action = "Back" } },
            .details => self.detailsHints(),
        };
    }

    /// The keys that the hint bar doesn't show, for the help.
    fn help(self: *const Store, ui: *kit.Ui) void {
        if (self.screen == .list and self.official != null and !self.isPicking()) ui.help(&.{.{ .key = "Tab", .action = "Source" }});
        if (self.screen == .list and self.origin == .official) return self.official.?.listHelp(ui);
        if (self.isOfficialApp()) return self.official.?.detailsHelp(ui);
        const count = switch (self.screen) {
            .list => self.itemsOf(self.tab).len,
            .find => self.result_count,
            .details => {
                var page: Page = .{};
                self.detailsPage(&page);
                return pages.help(ui, page.count, self.visibleLines());
            },
        };
        // Letters type in search, so there the arrows take Fn.
        if (count > 1) ui.help(&.{.{ .key = if (self.screen == .find) "Fn+F/X" else "F/X", .action = "Select" }});
        if (count > visible_rows) ui.help(&.{.{ .key = "Fn+L/M", .action = "Page" }});
        if (self.screen == .find) ui.help(&.{.{ .key = "Ctrl+Spc", .action = "Input Language" }});
    }

    /// The name of the catalogue, or where it comes from when someone named another one.
    fn listTitle(self: *const Store, ui: *kit.Ui) []const u8 {
        const from = if (self.origin == .official) self.official.?.shelf.namedPlace() else self.namedPlace();
        return ui.print("Store / {s}", .{if (from) |named| catalogues.shortPlace(named) else self.origin.label()});
    }

    pub fn view(self: *const Store, ui: *kit.Ui) void {
        ui.hints(self.hints());
        self.help(ui);
        switch (self.screen) {
            .list => {
                ui.title(self.listTitle(ui));
                if (self.origin == .official) self.official.?.listScreen(ui) else self.listScreen(ui);
            },
            .find => {
                // The input language shows, as in Search.
                ui.title(ui.print("Store / Find {s}", .{self.query.language().label()}));
                self.findScreen(ui);
            },
            .details => if (self.isOfficialApp()) {
                ui.title(ui.print("Store / {s}", .{self.official.?.details.package.get()}));
                self.official.?.detailsScreen(ui);
            } else {
                ui.title(ui.print("Store / {s}", .{self.detailsTitle(ui)}));
                self.detailsScreen(ui);
            },
        }
    }

    /// The whole frame, for the snapshots, which draw the Store outside the runtime.
    pub fn render(self: *const Store, canvas: *kit.Canvas, context: kit.Context) void {
        kit.ui.draw(self, canvas, context);
    }
};

// Too large for the stack.
var test_store: Store = undefined;
var test_probe: Store = undefined;
var test_canvas: kit.Canvas = .{};

fn press(store: *Store, key: @FieldType(kit.KeyEvent, "key")) kit.Action {
    return store.handleKey(.{ .key = key, .down = true });
}

fn typeText(store: *Store, text: []const u8) void {
    for (text) |character| _ = press(store, .{ .character = character });
}

/// As if the system opened the app for this example of its tour, or for none with "".
fn setExample(name: []const u8) !void {
    var environment: std.process.Environ.Map = .init(std.testing.allocator);
    defer environment.deinit();
    try environment.put("QUBIX_EXAMPLE", name);
    kit.example.load(null, &environment);
}

/// The help on Fn+H has this key beside the hints, and no key twice.
fn expectHelp(subject: anytype, key: []const u8) !void {
    const theme = kit.BuiltInTheme.default.load();
    var ui: kit.Ui = .begin(&test_canvas, .{ .theme = &theme, .status = .{} });
    kit.ui.build(&ui, subject);
    var keys: [32][]const u8 = undefined;
    var count: usize = 0;
    var found = false;
    for ([_][]const kit.widgets.Hint{ ui.hint_buffer[0..ui.hint_count], ui.help_buffer[0..ui.help_count] }, 0..) |list, part| for (list) |hint| {
        for (keys[0..count]) |other| try std.testing.expect(!std.mem.eql(u8, other, hint.key));
        keys[count] = hint.key;
        count += 1;
        if (part == 1 and std.mem.eql(u8, hint.key, key)) found = true;
    };
    try std.testing.expect(found);
}

fn finishJob(store: *Store) void {
    var ticks: usize = 0;
    while (store.job.isBusy() and ticks < 100) : (ticks += 1) store.tick(tick_ms);
}

fn renderBoth(store: *const Store) void {
    for ([_]kit.BuiltInTheme{ .default, .orange }) |name| {
        const theme = name.load();
        store.render(&test_canvas, .{ .theme = &theme, .status = .{} });
    }
}

/// What the apps folder holds, read again from the disk.
fn onDisk(store: *const Store) Installed {
    var installed: Installed = .{};
    store.folders.?.load(&installed) catch unreachable;
    return installed;
}

fn sameApps(a: *const Installed, b: *const Installed) bool {
    if (a.count != b.count) return false;
    for (a.list(), b.list()) |left, right| {
        if (!std.mem.eql(u8, left.name.get(), right.name.get())) return false;
        if (!std.mem.eql(u8, left.version.get(), right.version.get())) return false;
    }
    return true;
}

/// Whether the work folder is empty: no download or unpacked folder was left behind.
fn workIsEmpty(directory: *std.testing.TmpDir) !bool {
    const io = std.testing.io;
    var work = directory.dir.openDir(io, installed_apps.work_name, .{ .iterate = true }) catch return true;
    defer work.close(io);
    var entries = work.iterate();
    return try entries.next(io) == null;
}

fn openStore(directory: *std.testing.TmpDir, damaged: ?[]const u8, damage: fixture.Damage) !*Store {
    const paths = try fixture.make(directory, damaged, damage);
    test_store.init(std.testing.io, .{ .folder = paths.store }, paths.apps);
    return &test_store;
}

test "tabs, cancelling an update, and applying the last update with its count" {
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    const store = try openStore(&directory, null, .none);
    try std.testing.expectEqual(Tab.browse, store.tab);
    try std.testing.expectEqual(5, store.lists.of(.browse).len);
    try std.testing.expectEqual(3, store.lists.of(.installed).len);
    try std.testing.expectEqual(1, store.lists.of(.updates).len);
    _ = press(store, .{ .character = 'c' });
    try std.testing.expectEqual(Tab.installed, store.tab);
    _ = press(store, .{ .character = 'z' });
    _ = press(store, .{ .character = 'z' });
    try std.testing.expectEqual(Tab.updates, store.tab);
    _ = press(store, .{ .named = .right });
    try std.testing.expectEqual(Tab.browse, store.tab);
    _ = press(store, .{ .character = 'c' });
    _ = press(store, .{ .character = 'c' });
    renderBoth(store);

    // Enter shows the update for Pocket Timer; Enter starts it, Esc cancels it.
    _ = press(store, .{ .named = .enter });
    try std.testing.expectEqualStrings("pocket-timer", store.details.name.get());
    _ = press(store, .{ .named = .enter });
    try std.testing.expect(store.job.isBusy());
    store.tick(tick_ms);
    renderBoth(store);
    _ = press(store, .{ .named = .esc });
    try std.testing.expectEqual(jobs.Phase.cancelled, store.outcome);
    try std.testing.expectEqual(1, store.lists.of(.updates).len);
    try std.testing.expectEqualStrings("1.0.0", onDisk(store).apps[store.installed.find("pocket-timer").?].version.get());
    try std.testing.expect(try workIsEmpty(&directory));

    // This time it finishes: the count and all three lists follow.
    _ = press(store, .{ .named = .enter });
    finishJob(store);
    try std.testing.expectEqual(jobs.Phase.done, store.outcome);
    try std.testing.expectEqualStrings("Updated to 1.1.0.", store.details.message.get());
    try std.testing.expectEqual(0, store.lists.of(.updates).len);
    try std.testing.expectEqual(3, store.lists.of(.installed).len);
    try std.testing.expectEqual(lists.Status.installed, store.apps().status(store.lists.of(.browse)[2]));
    try std.testing.expectEqualStrings("1.1.0", onDisk(store).apps[store.installed.find("pocket-timer").?].version.get());
    try std.testing.expect(try workIsEmpty(&directory));
    renderBoth(store);
    _ = press(store, .{ .named = .esc });
    try std.testing.expectEqual(Screen.list, store.screen);
    try std.testing.expectEqual(Tab.updates, store.tab);
    renderBoth(store);
    try std.testing.expectEqual(kit.Action.quit, press(store, .{ .named = .esc }));
}

test "install from Browse, then remove from Installed" {
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    const store = try openStore(&directory, null, .none);
    _ = press(store, .{ .named = .enter });
    try std.testing.expectEqualStrings("field-notes", store.details.name.get());
    _ = press(store, .{ .named = .enter });
    finishJob(store);
    try std.testing.expectEqualStrings("Installed 1.0.0.", store.details.message.get());
    try std.testing.expectEqual(4, onDisk(store).count);
    _ = press(store, .{ .character = 'd' });
    try std.testing.expect(store.details.confirming);
    renderBoth(store);
    _ = press(store, .{ .named = .esc });
    try std.testing.expectEqual(4, onDisk(store).count);
    _ = press(store, .{ .character = 'd' });
    _ = press(store, .{ .named = .enter });
    try std.testing.expectEqualStrings("Removed.", store.details.message.get());
    try std.testing.expectEqual(3, onDisk(store).count);
    try std.testing.expectEqual(3, store.lists.of(.installed).len);
    try std.testing.expect(try workIsEmpty(&directory));
}

test "removing takes only the app that the question was about" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    const store = try openStore(&directory, null, .none);
    _ = press(store, .{ .named = .enter });
    _ = press(store, .{ .named = .enter });
    finishJob(store);
    var buffer: [512]u8 = undefined;
    const conf = try directory.dir.readFile(io, "apps/field-notes/app.conf", &buffer);
    // Another program installs the app anew while the question shows.
    _ = press(store, .{ .character = 'd' });
    try directory.dir.rename("apps/field-notes", directory.dir, "first", io);
    try directory.dir.createDirPath(io, "apps/field-notes");
    try directory.dir.writeFile(io, .{ .sub_path = "apps/field-notes/app.conf", .data = conf });
    try directory.dir.writeFile(io, .{ .sub_path = "apps/field-notes/personal.md", .data = "mine" });
    _ = press(store, .{ .named = .enter });
    try std.testing.expectEqualStrings("It has changed, so it stays.", store.details.message.get());
    renderBoth(store);
    _ = try directory.dir.statFile(io, "apps/field-notes/personal.md", .{});
    // Asked again, the question is about what is there now.
    _ = press(store, .{ .character = 'd' });
    _ = press(store, .{ .named = .enter });
    try std.testing.expectEqualStrings("Removed.", store.details.message.get());
    try std.testing.expectError(error.FileNotFound, directory.dir.statFile(io, "apps/field-notes", .{}));
    // It went away before the key.
    try directory.dir.rename("first", directory.dir, "apps/field-notes", io);
    store.refresh();
    try directory.dir.deleteTree(io, "apps/field-notes");
    _ = press(store, .{ .character = 'd' });
    try std.testing.expect(!store.details.confirming);
    try std.testing.expectEqualStrings("It isn't installed.", store.details.message.get());
}

test "an app that came while the download ran stays, and the page shows it" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    const store = try openStore(&directory, null, .none);
    // The page offers to install Field Notes, or to update Pocket Timer.
    for ([_][]const u8{ "field-notes", "pocket-timer" }) |name| {
        store.screen = .list;
        store.openDetails(store.apps().named(name).?);
        _ = press(store, .{ .named = .enter });
        store.tick(tick_ms);
        try std.testing.expect(store.job.isBusy());
        // Meanwhile ./qubix puts another version there.
        var path: [64]u8 = undefined;
        const folder = try std.fmt.bufPrint(&path, "apps/{s}", .{name});
        try directory.dir.deleteTree(io, folder);
        try installed_apps.testInstall(io, directory.dir, folder, "9.0");
        try directory.dir.writeFile(io, .{ .sub_path = try std.fmt.bufPrint(&path, "apps/{s}/personal.md", .{name}), .data = "mine" });
        finishJob(store);
        try std.testing.expectEqual(jobs.Phase.failed, store.outcome);
        try std.testing.expectEqualStrings("It has changed, so it stays.", store.details.message.get());
        try std.testing.expectEqualStrings("Look at it, then choose again.", store.details.note.get());
        _ = try directory.dir.statFile(io, path[0 .. "apps/".len + name.len + "/personal.md".len], .{});
        try std.testing.expectEqualStrings("9.0", store.apps().installedVersion(store.detailsItem().?).?);
        try std.testing.expect(try workIsEmpty(&directory));
        renderBoth(store);
    }
}

test "a damaged app says so, and Enter repairs it or D removes it" {
    if (!std.Io.File.Permissions.has_executable_bit) return error.SkipZigTest;
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    const store = try openStore(&directory, null, .none);
    try directory.dir.writeFile(io, .{ .sub_path = "apps/pocket-timer/app", .data = "" });
    try installed_apps.testInstall(io, directory.dir, "apps/my-own", "1.0");
    try directory.dir.deleteFile(io, "apps/my-own/app");
    store.focused(true);
    // It isn't an update, as nothing works there.
    try std.testing.expectEqual(0, store.lists.of(.updates).len);
    try std.testing.expectEqual(4, store.lists.of(.installed).len);
    store.tab = .installed;
    renderBoth(store);
    store.openDetails(store.apps().named("pocket-timer").?);
    try std.testing.expectEqual(lists.Status.damaged, store.apps().status(store.detailsItem().?));
    try std.testing.expectEqualStrings("Repair", store.hints()[0].action);
    renderBoth(store);
    _ = press(store, .{ .named = .enter });
    finishJob(store);
    try std.testing.expectEqualStrings("Installed 1.1.0.", store.details.message.get());
    try std.testing.expectEqual(lists.Status.installed, store.apps().status(store.detailsItem().?));

    // One that no catalogue has can only go.
    store.screen = .list;
    store.openDetails(store.apps().named("my-own").?);
    try std.testing.expectEqualStrings("Remove", store.hints()[0].action);
    renderBoth(store);
    _ = press(store, .{ .named = .enter });
    try std.testing.expect(!store.job.isBusy());
    _ = press(store, .{ .character = 'd' });
    _ = press(store, .{ .named = .enter });
    try std.testing.expectEqualStrings("Removed.", store.details.message.get());
    try std.testing.expectEqual(3, onDisk(store).count);
}

test "the apps folder is read again when the Store is back, and the selection stays on its app" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    const store = try openStore(&directory, null, .none);
    store.tab = .installed;
    const selection = &store.selections[@backingInt(Tab.installed)];
    _ = press(store, .{ .named = .down });
    const name = "pocket-timer";
    try std.testing.expectEqualStrings(name, store.apps().name(store.itemsOf(.installed)[selection.selected]));
    try installed_apps.testInstall(io, directory.dir, "apps/field-notes", "1.0.0");
    store.focused(false);
    store.focused(true);
    try std.testing.expectEqual(4, store.itemsOf(.installed).len);
    try std.testing.expectEqualStrings(name, store.apps().name(store.itemsOf(.installed)[selection.selected]));
    // It goes away while the question about it shows.
    _ = press(store, .{ .named = .enter });
    _ = press(store, .{ .character = 'd' });
    try std.testing.expect(store.details.confirming);
    store.focused(true);
    try std.testing.expect(store.details.confirming);
    try directory.dir.rename("apps/" ++ name, directory.dir, "aside", io);
    store.focused(true);
    try std.testing.expect(!store.details.confirming);
    try std.testing.expectEqualStrings("It isn't installed.", store.details.message.get());
    try directory.dir.rename("aside", directory.dir, "apps/" ++ name, io);
    _ = press(store, .{ .named = .esc });
    store.focused(true);

    // A file in place of the folder isn't a folder without apps.
    try directory.dir.rename("apps", directory.dir, "aside", io);
    try directory.dir.writeFile(io, .{ .sub_path = "apps", .data = "" });
    store.focused(true);
    for ([_]Tab{ .installed, .updates }) |tab| {
        store.tab = tab;
        try std.testing.expectEqual(0, store.itemsOf(tab).len);
        try std.testing.expectEqualStrings(official_screen.unknown_apps, store.emptyMessage()[0]);
        try std.testing.expectEqualStrings("The apps folder is a file.", store.emptyMessage()[1]);
        _ = press(store, .{ .named = .enter });
        try std.testing.expectEqual(Screen.list, store.screen);
        renderBoth(store);
    }
    // Readable again, everything is as before.
    try directory.dir.deleteFile(io, "apps");
    try directory.dir.rename("aside", directory.dir, "apps", io);
    store.focused(true);
    try std.testing.expectEqual(4, store.itemsOf(.installed).len);
}

test "an app doesn't take the place of a folder that isn't it" {
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    const store = try openStore(&directory, null, .none);
    try directory.dir.createDirPath(std.testing.io, "apps/field-notes");
    try directory.dir.writeFile(std.testing.io, .{ .sub_path = "apps/field-notes/diary.txt", .data = "mine" });
    _ = press(store, .{ .named = .enter });
    try std.testing.expectEqualStrings("field-notes", store.details.name.get());
    _ = press(store, .{ .named = .enter });
    // Before the download, so without a tick.
    try std.testing.expectEqual(jobs.Phase.failed, store.outcome);
    try std.testing.expectEqual(0, store.job.received);
    try std.testing.expectEqualStrings("That folder isn't this app. Rename it.", store.details.message.get());
    try std.testing.expectEqualStrings("apps/field-notes", store.details.note.get());
    renderBoth(store);
    var buffer: [16]u8 = undefined;
    try std.testing.expectEqualStrings("mine", try directory.dir.readFile(std.testing.io, "apps/field-notes/diary.txt", &buffer));
    try std.testing.expect(try workIsEmpty(&directory));
}

/// Opens a store whose catalogue has this app alone, on the page of the app.
fn openPage(directory: *std.testing.TmpDir, name: []const u8, version: []const u8) !*Store {
    const paths = try fixture.make(directory, null, .none);
    try fixture.offer(directory, .{ .name = name, .title = "Test App", .version = version, .code = "T01" });
    test_store.init(std.testing.io, .{ .folder = paths.store }, paths.apps);
    _ = press(&test_store, .{ .named = .enter });
    try std.testing.expectEqualStrings(name, test_store.details.name.get());
    return &test_store;
}

test "an app with a name of Qubix OS isn't installed, and a copy from before can only go" {
    const io = std.testing.io;
    for ([_][]const u8{ "calculator", "snake", "catalogue", "firework", "system", "pinyin", "sky-notes" }) |name| {
        for ([_]?[]const u8{ null, "0.9.0" }) |before| {
            var directory = std.testing.tmpDir(.{});
            defer directory.cleanup();
            var path: [64]u8 = undefined;
            const there = try std.fmt.bufPrint(&path, "apps/{s}", .{name});
            if (before != null) try installed_apps.testInstall(io, directory.dir, there, before);
            const store = try openPage(&directory, name, "1.0.0");
            const count = onDisk(store).count;
            const is_free = std.mem.eql(u8, name, "sky-notes");
            try std.testing.expectEqual(!is_free, store.apps().status(store.detailsItem().?) == .taken);
            try std.testing.expectEqual(@as(usize, if (is_free and before != null) 1 else 0), store.lists.of(.updates).len);
            renderBoth(store);
            _ = press(store, .{ .named = .enter });
            // Before the download, so without a tick.
            try std.testing.expectEqual(is_free, store.job.isBusy());
            finishJob(store);
            renderBoth(store);
            if (is_free) {
                try std.testing.expectEqual(jobs.Phase.done, store.outcome);
                try std.testing.expectEqualStrings("1.0.0", onDisk(store).apps[store.installed.find(name).?].version.get());
                continue;
            }
            try std.testing.expectEqualStrings("Qubix OS uses this name itself.", store.details.message.get());
            try std.testing.expectEqual(count, onDisk(store).count);
            for (store.hints()) |hint| try std.testing.expect(!std.mem.eql(u8, hint.key, "Ent"));
            _ = press(store, .{ .character = 'd' });
            try std.testing.expectEqual(before != null, store.details.confirming);
            if (before == null) continue;
            _ = press(store, .{ .named = .enter });
            try std.testing.expectEqualStrings("Removed.", store.details.message.get());
            try std.testing.expectEqual(count - 1, onDisk(store).count);
            try std.testing.expect(try workIsEmpty(&directory));
        }
    }
}

test "apps are installed until Home is full, and then only replaced and removed" {
    if (!std.Io.File.Permissions.has_executable_bit) return error.SkipZigTest;
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var path: [64]u8 = undefined;
    // The fixture has three more. Copies with a name of Qubix OS and a damaged app take no place on Home.
    const own = 3;
    const taken = [_][]const u8{ "snake", "firework", "system", "pinyin" };
    for (taken) |name| try installed_apps.testInstall(io, directory.dir, try std.fmt.bufPrint(&path, "apps/{s}", .{name}), "1.0.0");
    try installed_apps.testInstall(io, directory.dir, "apps/broken", "1.0.0");
    try directory.dir.deleteFile(io, "apps/broken/app");
    for (0..home.room) |number| {
        const filled = number + own;
        if (filled == 63 or filled == 64 or filled == home.room - 1 or filled == home.room) {
            const store = try openPage(&directory, "gps-notes", "1.0.0");
            _ = press(store, .{ .named = .enter });
            finishJob(store);
            renderBoth(store);
            if (filled == home.room) {
                try std.testing.expectEqualStrings("Home is full. Remove an app first.", store.details.message.get());
                try std.testing.expectEqualStrings("It has 96 apps of Qubix's own kind.", store.details.note.get());
                try std.testing.expectEqual(home.room + taken.len + 1, onDisk(store).count);
                break;
            }
            try std.testing.expectEqualStrings("Installed 1.0.0.", store.details.message.get());
            try std.testing.expectEqual(filled + taken.len + 2, store.lists.of(.installed).len);
            _ = press(store, .{ .character = 'd' });
            _ = press(store, .{ .named = .enter });
            try std.testing.expectEqualStrings("Removed.", store.details.message.get());
        }
        try installed_apps.testInstall(io, directory.dir, try std.fmt.bufPrint(&path, "apps/app-{d}", .{number}), "1.0.0");
    }

    // A newer version takes the place of the one that is there.
    var store = try openPage(&directory, "app-0", "2.0.0");
    _ = press(store, .{ .named = .enter });
    finishJob(store);
    try std.testing.expectEqualStrings("Updated to 2.0.0.", store.details.message.get());
    // A repaired app would be one more on Home. It can go.
    store = try openPage(&directory, "broken", "1.0.0");
    _ = press(store, .{ .named = .enter });
    try std.testing.expectEqualStrings("Home is full. Remove an app first.", store.details.message.get());
    _ = press(store, .{ .character = 'd' });
    _ = press(store, .{ .named = .enter });
    try std.testing.expectEqualStrings("Removed.", store.details.message.get());
    // The last place goes to another app while the download runs.
    try directory.dir.deleteTree(io, "apps/app-1");
    store = try openPage(&directory, "gps-notes", "1.0.0");
    _ = press(store, .{ .named = .enter });
    try std.testing.expect(store.job.isBusy());
    try installed_apps.testInstall(io, directory.dir, "apps/app-1", "1.0.0");
    finishJob(store);
    try std.testing.expectEqualStrings("Home is full. Remove an app first.", store.details.message.get());
    try std.testing.expect(try workIsEmpty(&directory));
    try directory.dir.deleteTree(io, "apps/app-1");
    _ = press(store, .{ .named = .enter });
    finishJob(store);
    try std.testing.expectEqualStrings("Installed 1.0.0.", store.details.message.get());
}

test "a catalogue that someone named shows its place, and is never called official" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const store = try openOfficial("");
    defer fake.deinit();
    defer sources.test_server.stop();
    defer store.close();
    const theme = kit.BuiltInTheme.default.load();
    for ([_]Origin{ .official, .qubix }) |origin| {
        store.origin = origin;
        store.source = .{ .web = "https://example.org/qubix/index" };
        store.official.?.shelf.options = .{ .addresses = &.{"https://example.org/registry.json"} };
        var ui: kit.Ui = .begin(&test_canvas, .{ .theme = &theme, .status = .{} });
        kit.ui.build(&ui, store);
        try std.testing.expectEqualStrings(if (origin == .official) "Store / example.org/registry.json" else "Store / example.org/qubix/index", ui.title_text.?);
        try std.testing.expectEqualStrings("Custom", store.official.?.resultRow(&ui, 0, false).value.?);
    }
    store.origin = .official;
    _ = press(store, .{ .named = .enter });
    try std.testing.expectEqualStrings("From https://example.org/registry.json", store.official.?.details.page.lines[0]);
    renderBoth(store);
}

test "a wrong checksum or a broken archive changes nothing" {
    for ([_]fixture.Damage{ .wrong_checksum, .broken_archive }) |damage| {
        var directory = std.testing.tmpDir(.{});
        defer directory.cleanup();
        const store = try openStore(&directory, "pocket-timer", damage);
        const before = onDisk(store);
        store.tab = .updates;
        _ = press(store, .{ .named = .enter });
        _ = press(store, .{ .named = .enter });
        finishJob(store);
        try std.testing.expectEqual(jobs.Phase.failed, store.outcome);
        try std.testing.expect(store.details.is_problem);
        try std.testing.expectEqualStrings(nothing_changed, store.details.note.get());
        const after = onDisk(store);
        try std.testing.expect(sameApps(&before, &after));
        try std.testing.expectEqual(1, store.lists.of(.updates).len);
        try std.testing.expect(try workIsEmpty(&directory));
        renderBoth(store);
    }
}

test "search from each tab returns to the same list, by name or share code" {
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    const store = try openStore(&directory, null, .none);
    for (std.enums.values(Tab)) |tab| {
        store.tab = tab;
        _ = press(store, .{ .character = 'x' });
        const before = store.selections;
        _ = press(store, .{ .named = .space });
        try std.testing.expectEqual(Screen.find, store.screen);
        typeText(store, "n42");
        try std.testing.expectEqual(1, store.result_count);
        try std.testing.expectEqualStrings("Field Notes", store.apps().title(store.results[0].qubix));
        _ = press(store, .{ .named = .enter });
        try std.testing.expectEqualStrings("field-notes", store.details.name.get());
        renderBoth(store);
        _ = press(store, .{ .named = .esc });
        try std.testing.expectEqual(Screen.find, store.screen);
        try std.testing.expectEqualStrings("n42", store.query.text());
        _ = press(store, .{ .named = .esc });
        try std.testing.expectEqual(Screen.list, store.screen);
        try std.testing.expectEqual(tab, store.tab);
        try std.testing.expectEqual(before, store.selections);
    }
    _ = press(store, .{ .named = .space });
    typeText(store, "trail");
    try std.testing.expectEqual(2, store.result_count);
    _ = press(store, .{ .named = .down });
    try std.testing.expectEqualStrings("Trail Log", store.apps().title(store.results[store.result_selection.selected].qubix));
    for (0..5) |_| _ = press(store, .{ .named = .backspace });
    typeText(store, "P08");
    try std.testing.expectEqualStrings("Pocket Timer", store.apps().title(store.results[0].qubix));
    _ = press(store, .{ .character = 'x' });
    try std.testing.expectEqual(0, store.result_count);
    renderBoth(store);
    _ = press(store, .{ .named = .enter });
    try std.testing.expectEqual(Screen.find, store.screen);
}

test "the tour's example is done when the code N42 finds Field Notes, and only then" {
    defer setExample("") catch {};
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    for ([_][]const u8{ example_name, "files-rename", "" }) |example| {
        try setExample(example);
        const store = try openStore(&directory, null, .none);
        // By its name the app shows too, but that isn't the example.
        _ = press(store, .{ .named = .space });
        typeText(store, "field");
        try std.testing.expectEqual(1, store.result_count);
        for (0..5) |_| _ = press(store, .{ .named = .backspace });
        typeText(store, "n4");
        try std.testing.expect(!store.example_reached);
        typeText(store, "2");
        try std.testing.expectEqual(std.mem.eql(u8, example, example_name), store.example_reached);
    }
}

test "the help on Fn+H has the keys that the hints leave out" {
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    const store = try openStore(&directory, null, .none);
    try expectHelp(store, "F/X");
    try expectHelp(store, "Fn+L/M");
    _ = press(store, .{ .named = .space });
    try expectHelp(store, "Ctrl+Spc");
}

test "without a store, Browse says how to set one, and Installed still works" {
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    const paths = try fixture.make(&directory, null, .none);
    test_store.init(std.testing.io, .none, paths.apps);
    try std.testing.expectEqual(0, test_store.lists.of(.browse).len);
    try std.testing.expectEqual(3, test_store.lists.of(.installed).len);
    renderBoth(&test_store);
    test_store.init(std.testing.io, .{ .folder = "/no/such/store" }, paths.apps);
    try std.testing.expectEqual(Loading.failed, test_store.loading);
    renderBoth(&test_store);
}

test "a store that isn't there, is too large or doesn't answer says so" {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    const paths = try fixture.make(&directory, null, .none);
    test_store.init(io, .{ .folder = "/no/such/store" }, paths.apps);
    try std.testing.expectEqualStrings("It isn't there.", test_store.emptyMessage()[1]);
    // Installed apps stay in reach, and the empty list doesn't offer Enter.
    try std.testing.expectEqual(3, test_store.lists.of(.installed).len);
    for (test_store.hints()) |hint| try std.testing.expect(!std.mem.eql(u8, "Ent", hint.key));

    test_store.index = @splat('\n');
    try directory.dir.writeFile(io, .{ .sub_path = "store/index", .data = &test_store.index });
    test_store.init(io, .{ .folder = paths.store }, paths.apps);
    try std.testing.expectEqualStrings("It is too large.", test_store.emptyMessage()[1]);

    // Quitting while the catalogue loads doesn't wait for the server.
    const address = try sources.test_server.start(io, "");
    defer sources.test_server.stop();
    test_store.init(io, .{ .web = address }, paths.apps);
    try std.testing.expectEqual(Loading.loading, test_store.loading);
    try std.testing.expectEqual(kit.Action.quit, press(&test_store, .{ .named = .esc }));
    test_store.close();
    try std.testing.expect(!test_store.index_transfer.isRunning());
}

test "a held Enter opens the details and installs nothing" {
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    const store = try openStore(&directory, null, .none);
    const held: kit.KeyEvent = .{ .key = .{ .named = .enter }, .down = true, .repeat = true };
    _ = press(store, .{ .named = .enter });
    for (0..5) |_| _ = store.handleKey(held);
    try std.testing.expectEqual(Screen.details, store.screen);
    try std.testing.expect(!store.job.isBusy());
    // Held in the details, Enter doesn't start again after it was cancelled.
    _ = press(store, .{ .named = .enter });
    try std.testing.expect(store.job.isBusy());
    store.job.cancel();
    store.settle();
    _ = store.handleKey(held);
    try std.testing.expect(!store.job.isBusy());
    // A held Space opens the search and types nothing into it.
    _ = press(store, .{ .named = .esc });
    _ = press(store, .{ .named = .space });
    _ = store.handleKey(.{ .key = .{ .named = .space }, .down = true, .repeat = true });
    try std.testing.expectEqualStrings("", store.query.text());
}

test "the longest summary can be read to its end, also below a named catalogue and above a message" {
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    const store = try openStore(&directory, null, .none);
    store.source = .{ .web = "https://example.org/qubix/index" };
    _ = press(store, .{ .named = .enter });
    const name = store.details.name.get();
    const summary = "Keeps every note with its time and place, finds them again by any word, and shows a week or a month at once, with pictures and lists that you can tick, on END.";
    try std.testing.expect(summary.len <= catalogues.max_summary);
    for (store.catalogue.entries[0..store.catalogue.count]) |*entry| if (std.mem.eql(u8, entry.name, name)) {
        entry.summary = summary;
    };
    store.details.message.set("Cancelled.");
    var page: Page = .{};
    store.detailsPage(&page);
    try std.testing.expectEqualStrings("From https://example.org/qubix/index", page.lines[0]);
    try std.testing.expect(page.count > store.visibleLines());
    for (0..page.count) |_| {
        _ = press(store, .{ .character = 'x' });
        renderBoth(store);
    }
    try std.testing.expectEqual(page.count - store.visibleLines(), store.details.scroll.top);
    try std.testing.expect(std.mem.endsWith(u8, page.lines[page.count - 1], "END."));
}

test "the details fit the screen, long or short, with a message or without one" {
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    const store = try openStore(&directory, null, .none);
    _ = press(store, .{ .named = .enter });
    const name = store.details.name.get();
    const theme = kit.BuiltInTheme.default.load();
    for ([_][]const u8{ "", "Short.", "Keeps every note with its time and place, finds them again by any word, and shows a week or a month at once, with pictures and lists that you can tick, on END." }) |summary| {
        for (store.catalogue.entries[0..store.catalogue.count]) |*entry| if (std.mem.eql(u8, entry.name, name)) {
            entry.summary = summary;
        };
        for ([_][]const u8{ "", "Cancelled." }) |message| for ([_]bool{ false, true }) |is_named| {
            store.source = if (is_named) .{ .web = "https://example.org/qubix/index" } else .none;
            store.details.message.set(message);
            var ui: kit.Ui = .begin(&test_canvas, .{ .theme = &theme, .status = .{} });
            kit.ui.build(&ui, store);
            ui.end();
            try std.testing.expectEqual(null, ui.problem);
        };
    }
}

test "the documentation states show what they ask for" {
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    const paths = try fixture.make(&directory, null, .none);
    test_store.showing(std.testing.io, paths.store, paths.apps, .{ .details = "pocket-timer", .progress = 40 });
    try std.testing.expectEqual(40, test_store.job.percent());
    renderBoth(&test_store);
    test_store.showing(std.testing.io, paths.store, paths.apps, .{ .tab = .installed, .query = "N42" });
    try std.testing.expectEqual(1, test_store.result_count);
    renderBoth(&test_store);
}

test "Z/C move the focus of the question before removing, and Enter gives the focused answer" {
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    const store = try openStore(&directory, null, .none);
    store.tab = .installed;
    _ = press(store, .{ .named = .enter });
    _ = press(store, .{ .character = 'd' });
    try std.testing.expectEqual(.confirm, store.details.question.selected);
    _ = press(store, .{ .character = 'z' });
    _ = press(store, .{ .named = .enter });
    try std.testing.expect(!store.details.confirming);
    try std.testing.expectEqual(3, onDisk(store).count);
    // A new question has Remove focused again; Z, then C, moves back to it.
    _ = press(store, .{ .character = 'd' });
    try std.testing.expectEqual(.confirm, store.details.question.selected);
    _ = press(store, .{ .character = 'z' });
    _ = press(store, .{ .character = 'c' });
    try std.testing.expectEqual(.confirm, store.details.question.selected);
    renderBoth(store);
    _ = press(store, .{ .named = .enter });
    try std.testing.expectEqual(2, onDisk(store).count);
}

test "the D that asks answers nothing, held or let go, and Esc keeps the app" {
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    const store = try openStore(&directory, null, .none);
    store.tab = .installed;
    _ = press(store, .{ .named = .enter });
    _ = press(store, .{ .character = 'd' });
    try std.testing.expect(store.details.confirming);
    // The D, held and let go, an Enter held from before, and keys of the screen behind.
    _ = store.handleKey(.{ .key = .{ .character = 'd' }, .down = true, .repeat = true });
    _ = store.handleKey(.{ .key = .{ .character = 'd' }, .down = false });
    _ = store.handleKey(.{ .key = .{ .named = .enter }, .down = true, .repeat = true });
    _ = press(store, .{ .named = .tab });
    try std.testing.expect(store.details.confirming);
    try std.testing.expectEqual(Screen.details, store.screen);
    try std.testing.expectEqual(3, onDisk(store).count);
    // Esc keeps the app with Remove selected.
    _ = press(store, .{ .named = .esc });
    try std.testing.expect(!store.details.confirming);
    try std.testing.expectEqual(Screen.details, store.screen);
    try std.testing.expectEqual(3, onDisk(store).count);
}

var fake: apt.Fake = undefined;

/// A list of dpkg's and a registry with four apps, whose package a web server
/// of the test gives. Pocket Dice can be updated.
fn openOfficial(script: []const u8) !*Store {
    const io = std.testing.io;
    try fake.init(script, "pocket-dice");
    const entry = apt.testEntry(try sources.test_server.start(io, apt.test_answer));
    var buffer: [4096]u8 = undefined;
    const registry = try shelves.testRegistry(&buffer, .{ .url = entry.url, .size = entry.size, .sha256 = entry.sha256 }, &.{
        .{ "pocket-dice", "1.2-1", "Games", 9 },
        .{ "maze", "1.0", "Games", 8 },
        .{ "radio", "1.0", "Media", 7 },
        .{ "field-atlas", "1.0", "Education", 6 },
    });
    try fake.directory.dir.writeFile(io, .{ .sub_path = "registry.json", .data = registry });
    try fake.directory.dir.writeFile(io, .{ .sub_path = "status", .data = "Package: pocket-dice\nStatus: install ok installed\nVersion: 1.1-9\n" });
    test_store.init(io, .none, null);
    const Paths = struct {
        var registry_path: [1100]u8 = undefined;
        var status_path: [1100]u8 = undefined;
        var origin_path: [1100]u8 = undefined;
    };
    const root = fake.root[0..fake.root_length];
    test_store.addOfficial(.{
        .shelf = .{
            .file = try std.fmt.bufPrint(&Paths.registry_path, "{s}/registry.json", .{root}),
            .dpkg_status = try std.fmt.bufPrint(&Paths.status_path, "{s}/status", .{root}),
        },
        .work_folder = fake.workPath(),
        .tools = fake.tools(),
    }, try std.fmt.bufPrint(&Paths.origin_path, "{s}/kept/catalogue", .{root}));
    try waitForOfficial(&test_store);
    return &test_store;
}

/// Ticks until neither the catalogue nor a job needs it.
fn waitForOfficial(store: *Store) !void {
    for (0..4000) |_| {
        if (store.tickInterval() == null) return;
        store.tick(5);
        try std.testing.io.sleep(.fromMilliseconds(2), .awake);
    }
    return error.TestTimedOut;
}

/// D in the details of an official app, until the question shows.
fn pressRemove(store: *Store) !void {
    _ = press(store, .{ .character = 'd' });
    try waitForOfficial(store);
    try std.testing.expect(store.official.?.details.confirming);
}

test "the official catalogue shows first, and Tab changes to the other for the next start too" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const store = try openOfficial("");
    defer fake.deinit();
    defer sources.test_server.stop();
    try std.testing.expectEqual(Origin.official, store.origin);
    try expectHelp(store, "Tab");
    renderBoth(store);
    _ = press(store, .{ .named = .tab });
    try std.testing.expectEqual(Origin.qubix, store.origin);
    try expectHelp(store, "Tab");
    renderBoth(store);
    var buffer: [16]u8 = undefined;
    try std.testing.expectEqualStrings("qubix", fake.read("kept/catalogue", &buffer));
    // A new start.
    const path = store.origin_path;
    const options = store.official.?.options;
    store.close();
    store.init(std.testing.io, .none, null);
    store.addOfficial(options, path);
    try std.testing.expectEqual(Origin.qubix, store.origin);
    _ = press(store, .{ .named = .tab });
    try std.testing.expectEqualStrings("official", fake.read("kept/catalogue", &buffer));
    store.close();
}

test "G lists the categories by their number of apps, and Enter shows one" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const store = try openOfficial("");
    defer fake.deinit();
    defer sources.test_server.stop();
    defer store.close();
    const official = &store.official.?;
    _ = press(store, .{ .character = 'g' });
    try std.testing.expect(official.picking);
    renderBoth(store);
    // The G held from before doesn't close it again; a new one does, and so does Esc.
    _ = store.handleKey(.{ .key = .{ .character = 'g' }, .down = true, .repeat = true });
    try std.testing.expect(official.picking);
    _ = press(store, .{ .character = 'g' });
    try std.testing.expect(!official.picking);
    _ = press(store, .{ .character = 'g' });
    try std.testing.expectEqual(kit.Action.none, press(store, .{ .named = .esc }));
    try std.testing.expect(!official.picking);
    // Games has two apps, so it follows All apps.
    _ = press(store, .{ .character = 'g' });
    _ = press(store, .{ .character = 'x' });
    _ = press(store, .{ .named = .enter });
    try std.testing.expectEqual(2, official.shelf.of(.browse).len);
    renderBoth(store);
    // It opens on the category that shows.
    _ = press(store, .{ .character = 'g' });
    try std.testing.expectEqual(1, official.picker.selected);
    _ = press(store, .{ .character = 'f' });
    _ = press(store, .{ .named = .enter });
    try std.testing.expectEqual(4, official.shelf.of(.browse).len);
    // The other tabs have no categories.
    _ = press(store, .{ .character = 'c' });
    _ = press(store, .{ .character = 'g' });
    try std.testing.expect(!official.picking);
    // Nor has Qubix's catalogue.
    _ = press(store, .{ .named = .tab });
    _ = press(store, .{ .character = 'g' });
    try std.testing.expect(!official.picking);
}

test "an official app is updated, removed and installed, and the lists follow dpkg" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const store = try openOfficial(
        \\echo "$1" >> ran
        \\sleep 0.1
        \\if [ "$1" = remove ]; then : > status; else printf 'Package: pocket-dice\nStatus: install ok installed\nVersion: 1.2-1\n' > status; fi
    );
    defer fake.deinit();
    defer sources.test_server.stop();
    defer store.close();
    const official = &store.official.?;
    try std.testing.expectEqual(1, official.shelf.of(.updates).len);
    _ = press(store, .{ .named = .enter });
    try std.testing.expectEqual(Screen.details, store.screen);
    renderBoth(store);
    _ = press(store, .{ .named = .enter });
    try std.testing.expect(official.job.isBusy());
    while (official.job.phase != .running) {
        try std.testing.expect(official.job.isBusy());
        renderBoth(store);
        store.tick(5);
        try std.testing.io.sleep(.fromMilliseconds(2), .awake);
    }
    // apt can't be stopped, and the hints don't offer it.
    for (store.hints()) |hint| try std.testing.expect(!std.mem.eql(u8, "Cancel", hint.action));
    _ = press(store, .{ .named = .esc });
    try std.testing.expectEqual(Screen.details, store.screen);
    renderBoth(store);
    try waitForOfficial(store);
    try std.testing.expectEqualStrings("Updated to 1.2-1.", official.details.message.get());
    try std.testing.expectEqual(0, official.shelf.of(.updates).len);
    try std.testing.expectEqual(1, official.shelf.of(.installed).len);
    renderBoth(store);

    // Keep, then Remove. apt says first what would go.
    _ = press(store, .{ .character = 'd' });
    try std.testing.expect(official.job.canCancel());
    renderBoth(store);
    try waitForOfficial(store);
    try std.testing.expect(official.details.confirming);
    try std.testing.expectEqualStrings("Remove pocket-dice? The package is pocket-dice.", official.details.question.message);
    renderBoth(store);
    _ = press(store, .{ .named = .esc });
    try std.testing.expect(!official.details.confirming);
    try pressRemove(store);
    _ = press(store, .{ .named = .enter });
    try waitForOfficial(store);
    try std.testing.expectEqualStrings("Removed.", official.details.message.get());
    try std.testing.expectEqual(0, official.shelf.of(.installed).len);

    // The test's web server answers once, so a cancelled download comes last.
    _ = press(store, .{ .named = .enter });
    try std.testing.expect(official.job.canCancel());
    _ = press(store, .{ .named = .esc });
    try std.testing.expectEqualStrings("Cancelled.", official.details.message.get());
    try std.testing.expectEqual(Screen.details, store.screen);
    var buffer: [64]u8 = undefined;
    try std.testing.expectEqualStrings("install\nremove", fake.read("ran", &buffer));
    _ = press(store, .{ .named = .esc });
    try std.testing.expectEqual(Screen.list, store.screen);
}

test "the question names what goes with a package, and only that goes" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    // Locked, so that the plan can change before the question is answered and while sudo asks.
    const store = try openOfficial(locked_apt);
    defer fake.deinit();
    defer sources.test_server.stop();
    defer store.close();
    const io = std.testing.io;
    const dir = fake.directory.dir;
    const details = &store.official.?.details;
    var buffer: [512]u8 = undefined;
    const root = fake.root[0..fake.root_length];
    try dir.createDirPath(io, "info");
    try dir.createDirPath(io, "share/applications");
    try dir.writeFile(io, .{ .sub_path = "share/applications/one.desktop", .data = "[Desktop Entry]\nName[fr]=Autre\nName = Pocket Dice\n" });
    try dir.writeFile(io, .{ .sub_path = "share/applications/two.desktop", .data = "[Desktop Entry]\nName=Dice Table\n" });
    try dir.writeFile(io, .{ .sub_path = "info/pocket-dice.list", .data = try std.fmt.bufPrint(&buffer, "/.\n{0s}/share/applications/one.desktop\n{0s}/share/applications/two.desktop\n", .{root}) });
    try dir.writeFile(io, .{ .sub_path = "plan", .data = "Remv maze [1.0]\nRemv pocket-dice [1.1-9]\n" });
    _ = press(store, .{ .named = .enter });
    try pressRemove(store);
    try std.testing.expectEqualStrings("Remove pocket-dice? The package is pocket-dice. It has 2 apps: Pocket Dice, Dice Table. 1 more package goes with it: maze.", details.question.message);
    renderBoth(store);
    // One more package needs it by now.
    try dir.writeFile(io, .{ .sub_path = "plan", .data = "Remv notes [2.0]\nRemv maze [1.0]\nRemv pocket-dice [1.1-9]\n" });
    _ = press(store, .{ .named = .enter });
    try waitForOfficial(store);
    try std.testing.expect(details.confirming and !store.isAsking());
    try std.testing.expectEqualStrings("It has changed. Remove pocket-dice? The package is pocket-dice. It has 2 apps: Pocket Dice, Dice Table. 2 more packages go with it: notes, maze.", details.question.message);
    renderBoth(store);
    // Another version of one, while sudo asks for the password.
    _ = press(store, .{ .named = .enter });
    try waitForOfficial(store);
    try std.testing.expect(store.isAsking());
    try dir.writeFile(io, .{ .sub_path = "plan", .data = "Remv notes [2.1]\nRemv maze [1.0]\nRemv pocket-dice [1.1-9]\n" });
    typeText(store, "sample");
    _ = press(store, .{ .named = .enter });
    try waitForOfficial(store);
    try std.testing.expect(details.confirming and !store.isAsking());
    try std.testing.expectEqualStrings("", fake.read("ran", &buffer));
    try std.testing.expectEqual(0, try fake.workFiles());
    // The same in another order is the same.
    try dir.writeFile(io, .{ .sub_path = "plan", .data = "Remv maze [1.0]\nRemv notes [2.1]\nRemv pocket-dice [1.1-9]\n" });
    _ = press(store, .{ .named = .enter });
    try waitForOfficial(store);
    try std.testing.expectEqualStrings("Removed.", details.message.get());
    try std.testing.expectEqualStrings("remove", fake.read("ran", &buffer));
}

test "a package that apt wouldn't remove, or that is gone, asks nothing" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const store = try openOfficial("touch ran");
    defer fake.deinit();
    defer sources.test_server.stop();
    defer store.close();
    const io = std.testing.io;
    const official = &store.official.?;
    _ = press(store, .{ .named = .enter });
    try fake.directory.dir.writeFile(io, .{ .sub_path = "plan", .data = "" });
    _ = press(store, .{ .character = 'd' });
    try waitForOfficial(store);
    try std.testing.expect(!official.details.confirming);
    try std.testing.expectEqualStrings("apt wouldn't remove it.", official.details.message.get());
    // Another program removes it while the question shows.
    try fake.directory.dir.writeFile(io, .{ .sub_path = "plan", .data = "Remv pocket-dice [1.1-9]\n" });
    try pressRemove(store);
    try fake.directory.dir.writeFile(io, .{ .sub_path = "status", .data = "" });
    store.focused(true);
    try waitForOfficial(store);
    try std.testing.expect(!official.details.confirming);
    try std.testing.expectEqualStrings("It isn't installed.", official.details.message.get());
    try std.testing.expectError(error.FileNotFound, fake.directory.dir.statFile(io, "ran", .{}));
}

test "an install starts only while the installed version is the one that showed" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const store = try openOfficial("touch ran");
    defer fake.deinit();
    defer sources.test_server.stop();
    defer store.close();
    const official = &store.official.?;
    _ = press(store, .{ .named = .enter });
    _ = press(store, .{ .named = .enter });
    // Another program updates it during the download, to a version that the catalogue doesn't have.
    try fake.directory.dir.writeFile(std.testing.io, .{ .sub_path = "status", .data = "Package: pocket-dice\nStatus: install ok installed\nVersion: 1.3\n" });
    try waitForOfficial(store);
    try std.testing.expectEqualStrings("It has changed, so it stays.", official.details.message.get());
    try std.testing.expectError(error.FileNotFound, fake.directory.dir.statFile(std.testing.io, "ran", .{}));
    // The page shows it.
    try std.testing.expectEqualStrings("1.3", official.shelf.installedVersion(official.detailsIndex().?).?);
    try std.testing.expectEqual(0, official.shelf.of(.updates).len);
    renderBoth(store);
}

test "what another program installed shows when the Store is back, and an unreadable list says so" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const store = try openOfficial("touch ran");
    defer fake.deinit();
    defer sources.test_server.stop();
    defer store.close();
    const io = std.testing.io;
    const dir = fake.directory.dir;
    const shelf = &store.official.?.shelf;
    const both = "Package: pocket-dice\nStatus: install ok installed\nVersion: 1.1-9\n\nPackage: radio\nStatus: install ok installed\nVersion: 1.0\n\n";
    shelf.tab = .installed;
    try dir.writeFile(io, .{ .sub_path = "status", .data = both });
    store.focused(false);
    store.focused(true);
    try waitForOfficial(store);
    try std.testing.expectEqual(2, shelf.of(.installed).len);
    // Radio stays selected when an app comes before it.
    _ = press(store, .{ .named = .down });
    try dir.writeFile(io, .{ .sub_path = "status", .data = both ++ "Package: maze\nStatus: install ok installed\nVersion: 1.0\n" });
    store.focused(true);
    try waitForOfficial(store);
    try std.testing.expectEqual(3, shelf.of(.installed).len);
    try std.testing.expectEqualStrings("radio", shelf.entries()[shelf.of(.installed)[shelf.selection().selected]].package);

    // A folder there can't be read as a list.
    try dir.deleteFile(io, "status");
    try dir.createDirPath(io, "status");
    store.focused(true);
    try waitForOfficial(store);
    for ([_]Tab{ .installed, .updates }) |tab| {
        shelf.tab = tab;
        try std.testing.expectEqualStrings(official_screen.unknown_apps, store.official.?.emptyMessage()[0]);
        renderBoth(store);
    }
    // Nothing is installed or removed then.
    shelf.tab = .browse;
    _ = press(store, .{ .named = .enter });
    for ([_]@FieldType(kit.KeyEvent, "key"){ .{ .named = .enter }, .{ .character = 'd' } }) |key| {
        store.official.?.details.message = .{};
        _ = press(store, key);
        try std.testing.expectEqualStrings(official_screen.unknown_apps, store.official.?.details.message.get());
        try std.testing.expect(!store.official.?.job.isBusy());
    }
    renderBoth(store);
    _ = press(store, .{ .named = .esc });
    // Readable again, the same app is still selected.
    try dir.deleteDir(io, "status");
    try dir.writeFile(io, .{ .sub_path = "status", .data = both });
    shelf.tab = .installed;
    store.focused(true);
    try waitForOfficial(store);
    try std.testing.expectEqual(2, shelf.of(.installed).len);
    try std.testing.expectEqualStrings("radio", shelf.entries()[shelf.of(.installed)[shelf.selection().selected]].package);
}

/// Whether the box of a question reaches the last row of the screen, so that a part of it is cut off.
fn boxReachesEdge(store: *const Store) bool {
    const theme = kit.BuiltInTheme.default.load();
    const place = 2 * ((kit.height - 1) * kit.width + kit.width / 2);
    const Frame = struct {
        var bytes: [2 * kit.width * kit.height]u8 = undefined;
    };
    store.render(&test_canvas, .{ .theme = &theme, .status = .{} });
    test_canvas.encodeRgb565(&Frame.bytes);
    const last = Frame.bytes[place..][0..2].*;
    test_canvas.clear(theme.tile);
    test_canvas.encodeRgb565(&Frame.bytes);
    return std.mem.eql(u8, &last, Frame.bytes[0..2]);
}

test "the longest question about an official app fits the screen" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const store = try openOfficial("");
    defer fake.deinit();
    defer sources.test_server.stop();
    defer store.close();
    const official = &store.official.?;
    _ = press(store, .{ .named = .enter });
    // The names are as long as they can be.
    const long = "a-package-that-has-the-longest-name-that-any-of-them-could-have-";
    const index = official.detailsIndex().?;
    const entry: *official_catalogue.Entry = @constCast(&official.shelf.entries()[index]);
    entry.title = long ++ long[0..32];
    entry.package = long;
    const catalogue = official.shelf.catalogue.?;
    try catalogue.by_package.put(catalogue.arena.allocator(), long, @intCast(index));
    official.details.package.set(long);
    official.job.saw_change = true;
    for ([_]usize{ 0, 1, 12 }) |count| for ([_]usize{ 1, 12 }) |apps| {
        var names: apt.Names = .{ .count = count };
        for (&names.list) |*name| name.set(long);
        official.job.plan = .{ .packages = names, .apps = .{ .count = apps, .list = names.list } };
        official.ask();
        try std.testing.expect(official.details.confirming);
        try std.testing.expect(!boxReachesEdge(store));
        renderBoth(store);
    };
}

/// As sudo does for apt: it refuses until the right password was given.
const locked_apt = "[ -e ticket ] || { echo 'sudo: a password is required' >&2; exit 1; }; echo \"$1\" >> ran; cat > input";

test "sudo asks for the password, and apt runs once it is right" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const store = try openOfficial(locked_apt);
    defer fake.deinit();
    defer sources.test_server.stop();
    defer store.close();
    const official = &store.official.?;
    const details = &official.details;
    var buffer: [64]u8 = undefined;
    _ = press(store, .{ .named = .enter });
    _ = press(store, .{ .named = .enter });
    try waitForOfficial(store);
    try std.testing.expect(store.isAsking());
    try std.testing.expectEqual(1, try fake.workFiles() - 1);
    renderBoth(store);
    // D and Enter are the prompt's now.
    _ = press(store, .{ .character = 'd' });
    try std.testing.expect(!details.confirming);
    store.focused(false);
    try std.testing.expect(std.mem.allEqual(u8, &official.password.typed, 0));
    // The wrong one first.
    typeText(store, "other");
    _ = press(store, .{ .named = .enter });
    try waitForOfficial(store);
    try std.testing.expect(store.isAsking());
    typeText(store, "sample");
    _ = press(store, .{ .named = .enter });
    try waitForOfficial(store);
    try std.testing.expect(!store.isAsking());
    try std.testing.expectEqualStrings("Updated to 1.2-1.", details.message.get());
    try std.testing.expectEqualStrings("install", fake.read("ran", &buffer));
    // apt got nothing to read, so no password either.
    try std.testing.expectEqualStrings("", fake.read("input", &buffer));
    try std.testing.expectEqual(0, try fake.workFiles());
}

test "without the password nothing changes, and the details say why" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const store = try openOfficial(locked_apt);
    defer fake.deinit();
    defer sources.test_server.stop();
    defer store.close();
    const details = &store.official.?.details;
    // The test's web server answers once, so Remove asks the other times.
    _ = press(store, .{ .named = .enter });
    _ = press(store, .{ .named = .enter });
    try waitForOfficial(store);
    typeText(store, "sam");
    _ = press(store, .{ .named = .esc });
    try std.testing.expectEqual(Screen.details, store.screen);
    try std.testing.expectEqualStrings("Cancelled.", details.message.get());
    try std.testing.expect(!details.is_problem);
    try std.testing.expectEqual(0, try fake.workFiles());
    renderBoth(store);
    try pressRemove(store);
    _ = press(store, .{ .named = .enter });
    try waitForOfficial(store);
    try std.testing.expect(store.isAsking());
    for (0..3) |_| {
        typeText(store, "other");
        _ = press(store, .{ .named = .enter });
        try waitForOfficial(store);
    }
    renderBoth(store);
    _ = press(store, .{ .named = .esc });
    try std.testing.expectEqualStrings("Too Many Tries", details.message.get());
    try std.testing.expectEqualStrings(nothing_changed, details.note.get());
    try std.testing.expect(details.is_problem);
    try std.testing.expectEqual(1, store.official.?.shelf.of(.updates).len);
    // The Store quits while it asks.
    try pressRemove(store);
    _ = press(store, .{ .named = .enter });
    try waitForOfficial(store);
    typeText(store, "sam");
    store.close();
    try std.testing.expect(std.mem.allEqual(u8, &store.official.?.password.typed, 0));
    try std.testing.expectEqual(0, try fake.workFiles());
}

test "when sudo refuses after the password, the details say so" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const store = try openOfficial("echo 'sudo: a password is required' >&2; exit 1");
    defer fake.deinit();
    defer sources.test_server.stop();
    defer store.close();
    _ = press(store, .{ .named = .enter });
    _ = press(store, .{ .named = .enter });
    try waitForOfficial(store);
    typeText(store, "sample");
    _ = press(store, .{ .named = .enter });
    try waitForOfficial(store);
    const details = &store.official.?.details;
    try std.testing.expect(details.is_problem);
    try std.testing.expectEqualStrings("sudo refused to run apt as root.", details.message.get());
    try std.testing.expectEqualStrings("sudo: a password is required", details.note.get());
    try std.testing.expectEqual(1, store.official.?.shelf.of(.updates).len);
    renderBoth(store);
}

test "search looks in both catalogues and says which one an app is from" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const store = try openOfficial("");
    defer fake.deinit();
    defer sources.test_server.stop();
    defer store.close();
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    const paths = try fixture.make(&directory, null, .none);
    // Qubix's catalogue beside the official one, as main opens them.
    const options = store.official.?.options;
    store.close();
    store.init(std.testing.io, .{ .folder = paths.store }, paths.apps);
    store.addOfficial(options, null);
    try waitForOfficial(store);
    _ = press(store, .{ .named = .space });
    typeText(store, "field");
    try std.testing.expectEqual(2, store.result_count);
    try std.testing.expectEqualStrings("field-atlas", store.official.?.shelf.entries()[store.results[0].official].package);
    try std.testing.expectEqualStrings("Field Notes", store.apps().title(store.results[1].qubix));
    renderBoth(store);
    // Each opens its own details, and Esc comes back to the results.
    _ = press(store, .{ .named = .enter });
    try std.testing.expect(store.isOfficialApp());
    renderBoth(store);
    _ = press(store, .{ .named = .esc });
    _ = press(store, .{ .named = .down });
    _ = press(store, .{ .named = .enter });
    try std.testing.expect(!store.isOfficialApp());
    try std.testing.expectEqualStrings("field-notes", store.details.name.get());
    _ = press(store, .{ .named = .esc });
    try std.testing.expectEqual(Screen.find, store.screen);
}

test "random keys in the official catalogue keep the rules, and Esc leads out" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const store = try openOfficial("exit 1");
    defer fake.deinit();
    defer sources.test_server.stop();
    defer store.close();
    // Nothing here is the device, so no key starts a job that takes real time.
    store.official.?.options.tools.is_device = false;
    const keys = [_]@FieldType(kit.KeyEvent, "key"){
        .{ .character = 'z' }, .{ .character = 'c' }, .{ .character = 'f' }, .{ .character = 'x' },
        .{ .character = 'g' }, .{ .character = 'd' }, .{ .character = 'a' }, .{ .named = .enter },
        .{ .named = .enter },  .{ .named = .esc },    .{ .named = .space },  .{ .named = .tab },
        .{ .named = .pgdn },   .{ .named = .pgup },   .{ .named = .up },     .{ .named = .down },
    };
    var random = std.Random.DefaultPrng.init(0x0ff1c);
    for (0..4000) |_| {
        _ = press(store, keys[random.random().uintLessThan(usize, keys.len)]);
        const official = &store.official.?;
        for (std.enums.values(Tab)) |tab| try std.testing.expect(official.shelf.selections[@backingInt(tab)].selected < @max(official.shelf.of(tab).len, 1));
        try std.testing.expect(official.details.scroll.top <= official.details.page.count);
        try std.testing.expect(!official.job.isBusy());
        // The hint bar has room for four keys.
        try std.testing.expect(store.hints().len <= 4);
        renderBoth(store);
    }
    var quit = false;
    for (0..5) |_| quit = quit or press(store, .{ .named = .esc }) == .quit;
    try std.testing.expect(quit);
}

/// The rules that hold after every key.
fn checkRules(store: *const Store) !void {
    for (std.enums.values(Tab)) |tab| {
        const selection = store.selections[@backingInt(tab)];
        const count = store.lists.of(tab).len;
        try std.testing.expect(selection.selected < @max(count, 1));
        try std.testing.expect(selection.top <= selection.selected and selection.selected < selection.top + visible_rows);
    }
    try std.testing.expect(store.result_selection.selected < @max(store.result_count, 1));
    try std.testing.expectEqual(store.catalogue.count, store.lists.of(.browse).len);
    try std.testing.expectEqual(store.installed.count, store.lists.of(.installed).len);
    var updates: usize = 0;
    for (store.lists.of(.browse)) |item| {
        if (store.apps().status(item) == .update) updates += 1;
    }
    try std.testing.expectEqual(updates, store.lists.of(.updates).len);
    if (!store.job.isBusy()) {
        const disk = onDisk(store);
        try std.testing.expect(sameApps(&disk, &store.installed));
    }
    renderBoth(store);
}

/// Esc, pressed a few times, quits from anywhere.
fn checkEscLeadsOut(store: *const Store) !void {
    test_probe = store.*;
    for (0..4) |_| {
        if (press(&test_probe, .{ .named = .esc }) == .quit) return;
    }
    return error.EscDoesNotLeadOut;
}

test "thousands of random keys keep the rules" {
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    const store = try openStore(&directory, null, .none);
    const keys = [_]@FieldType(kit.KeyEvent, "key"){
        .{ .character = 'z' }, .{ .character = 'c' },    .{ .character = 'f' }, .{ .character = 'x' },
        .{ .character = 'd' }, .{ .character = 'n' },    .{ .character = '4' }, .{ .character = '2' },
        .{ .character = 't' }, .{ .named = .up },        .{ .named = .down },   .{ .named = .left },
        .{ .named = .right },  .{ .named = .enter },     .{ .named = .enter },  .{ .named = .esc },
        .{ .named = .space },  .{ .named = .backspace }, .{ .named = .pgdn },   .{ .named = .pgup },
    };
    var random = std.Random.DefaultPrng.init(0x5703e);
    var before_job: Installed = .{};
    var cancelled: usize = 0;
    var finished: usize = 0;
    for (0..4000) |step| {
        const was_busy = store.job.isBusy();
        if (!was_busy) before_job = store.installed;
        // Ticks come as often as keys, so jobs both finish and get cancelled.
        const choice = random.random().uintLessThan(usize, keys.len * 2);
        if (choice >= keys.len) store.tick(tick_ms) else _ = press(store, keys[choice]);
        if (was_busy and !store.job.isBusy()) {
            if (store.outcome == .cancelled) {
                cancelled += 1;
                const disk = onDisk(store);
                try std.testing.expect(sameApps(&disk, &before_job));
            } else finished += 1;
            try std.testing.expect(try workIsEmpty(&directory));
        }
        try checkRules(store);
        if (step % 100 == 0 and !store.job.isBusy()) try checkEscLeadsOut(store);
    }
    try std.testing.expect(cancelled > 0 and finished > 0);
    var quit = false;
    for (0..5) |_| quit = quit or press(store, .{ .named = .esc }) == .quit;
    try std.testing.expect(quit);
}
