//! The Store's screen: Browse, Installed and Updates in tabs, search by name or share code, and
//! the details of an app, where Enter installs or updates it and D removes it.

const std = @import("std");
const kit = @import("kit");
const catalogues = @import("catalogue.zig");
const fixture = @import("fixture.zig");
const installed_apps = @import("installed.zig");
const jobs = @import("job.zig");
const lists = @import("lists.zig");
const sources = @import("source.zig");
const Text = @import("text.zig").Text;

const Catalogue = catalogues.Catalogue;
const Folders = installed_apps.Folders;
const Installed = installed_apps.Installed;
const Item = lists.Item;
const Lists = lists.Lists;
const View = lists.View;
pub const Source = sources.Source;
pub const Tab = lists.Tab;

const max_index = 64 * 1024;
const max_query = 24;
const visible_rows = 4;
const tick_ms = 20;
const tab_count = std.meta.fieldNames(Tab).len;
const tabs_top = 22;
const tab_height = 22;
const tab_width = 102;
const tab_step = 105;
const rows_top = 48;
const row_height = 26;
const row_left = 4;
const row_width = 312;
const status_right = 308;
const message_top = 56;
const outcome_top = 122;
/// Characters of a title that fit beside the status of a row.
const title_room = 22;
/// Characters of a line of text across the screen.
const line_room = 38;
const field: kit.Rect = .{ .x = 4, .y = 22, .w = 312, .h = 23 };
const nothing_changed = "Nothing changed.";

const Screen = enum { list, find, details };

/// Where the catalogue is.
const Loading = enum { none, loading, ready, failed };

/// What a key means on a list. Fn+F/X/Z/C arrive as the arrow keys, plain letters as themselves.
const ListKey = enum { up, down, page_up, page_down, previous_tab, next_tab, enter, find, back };

fn listKey(event: kit.KeyEvent) ?ListKey {
    return switch (event.key) {
        .named => |named| switch (named) {
            .up => .up,
            .down => .down,
            .pgup => .page_up,
            .pgdn => .page_down,
            .left => .previous_tab,
            .right => .next_tab,
            .enter => .enter,
            .space => .find,
            .esc => .back,
            else => null,
        },
        .character => |character| switch (std.ascii.toLower(character)) {
            'f' => .up,
            'x' => .down,
            'z' => .previous_tab,
            'c' => .next_tab,
            ' ' => .find,
            else => null,
        },
    };
}

/// A short reason for a failure, in words.
fn describe(problem: anyerror) []const u8 {
    return switch (problem) {
        error.ChecksumMismatch => "The checksum doesn't match.",
        error.WrongSize, error.TooBig => "The download has the wrong size.",
        error.Timeout => "The store didn't answer in time.",
        error.FileNotFound => "The package is missing.",
        error.WrongApp, error.WrongVersion, error.NoAppConf, error.NoProgram => "The package isn't this app.",
        error.UnsafePath, error.LinkInPackage, error.TooManyFiles => "The package isn't allowed.",
        error.UnexpectedEndOfStream, error.EndOfStream, error.TarHeader, error.TarHeaderChksum, error.TarUnsupportedHeader => "The package is broken.",
        error.NoSpaceLeft => "The disk is full.",
        error.AccessDenied, error.PermissionDenied => "The apps folder can't be changed.",
        error.NoAppsFolder => "There is no apps folder.",
        error.NotInstalled => "It isn't installed.",
        error.NotACatalogue => "It isn't a catalogue.",
        error.ConnectionRefused, error.NetworkUnreachable, error.UnknownHostName, error.ConnectionTimedOut, error.HttpStatus => "Can't reach the store.",
        else => @errorName(problem),
    };
}

/// A title that fits its room. A longer one is cut and ends in ~, as on Home.
fn fitted(text: []const u8, room: usize, buffer: []u8) []const u8 {
    if (text.len <= room) return text;
    @memcpy(buffer[0 .. room - 1], text[0 .. room - 1]);
    buffer[room - 1] = '~';
    return buffer[0..room];
}

/// Draws text over several lines, breaking at spaces.
fn drawWrapped(canvas: *kit.Canvas, x: i32, y: i32, text: []const u8, color: kit.Color, most_lines: usize) void {
    var rest = std.mem.trim(u8, text, " ");
    var line: usize = 0;
    while (rest.len > 0 and line < most_lines) : (line += 1) {
        var end: usize = @min(rest.len, line_room);
        if (end < rest.len) {
            if (std.mem.lastIndexOfScalar(u8, rest[0 .. end + 1], ' ')) |space| end = @max(space, 1);
        }
        kit.mono.draw(canvas, x, y + @as(i32, @intCast(line)) * 13, rest[0..end], color);
        rest = std.mem.trimStart(u8, rest[end..], " ");
    }
}

/// The selected row of a list, and the first row in view.
const Selection = struct {
    index: usize = 0,
    top: usize = 0,

    /// Keeps the selection on the list and in view.
    fn clamp(self: *Selection, count: usize) void {
        if (count == 0) {
            self.* = .{};
            return;
        }
        self.index = @min(self.index, count - 1);
        if (self.index < self.top) self.top = self.index;
        if (self.index >= self.top + visible_rows) self.top = self.index + 1 - visible_rows;
        self.top = @min(self.top, count -| visible_rows);
    }

    fn move(self: *Selection, count: usize, by: isize) void {
        if (count == 0) return;
        const target = @as(isize, @intCast(self.index)) + by;
        self.index = @intCast(std.math.clamp(target, 0, @as(isize, @intCast(count - 1))));
        self.clamp(count);
    }
};

/// The app on the details screen, and what happened to it.
const Details = struct {
    name: Text(catalogues.max_name) = .{},
    /// Where Esc goes back to.
    from: Screen = .list,
    confirming: bool = false,
    /// How the last action ended, and a second line for when nothing changed.
    message: Text(line_room) = .{},
    note: []const u8 = "",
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
    source: Source = .none,
    folders: ?Folders = null,
    loading: Loading = .none,
    load_problem: ?anyerror = null,
    index: [max_index]u8 = undefined,
    index_transfer: sources.Transfer = .{},
    index_received: u64 = 0,
    index_waited_ms: u32 = 0,
    catalogue: Catalogue = .{},
    installed: Installed = .{},
    lists: Lists = .{},
    screen: Screen = .list,
    tab: Tab = .browse,
    selections: [tab_count]Selection = @splat(.{}),
    query: Text(max_query) = .{},
    results: [lists.max_items]Item = undefined,
    result_count: usize = 0,
    result_selection: Selection = .{},
    details: Details = .{},
    job: jobs.Job = .{},
    /// How the last job ended: done, failed or cancelled.
    outcome: jobs.Phase = .idle,

    fn view(self: *const Store) View {
        return .{ .catalogue = &self.catalogue, .installed = &self.installed };
    }

    fn search(self: *Store) void {
        self.result_count = lists.search(self.view(), &self.lists, self.query.get(), &self.results);
        self.result_selection.clamp(self.result_count);
    }

    /// Reads the apps folder again and rebuilds the lists, keeping each selection in range.
    fn refresh(self: *Store) void {
        if (self.folders) |folders| folders.load(&self.installed) else self.installed.count = 0;
        self.lists = .build(self.view());
        for (&self.selections, std.enums.values(Tab)) |*selection, tab| selection.clamp(self.lists.of(tab).len);
        self.search();
    }

    fn failLoading(self: *Store, problem: anyerror) void {
        std.log.info("can't read the catalogue: {t}", .{problem});
        self.loading = .failed;
        self.load_problem = problem;
    }

    fn useIndex(self: *Store, text: []const u8) void {
        self.catalogue = Catalogue.parse(text) catch |err| return self.failLoading(err);
        self.loading = .ready;
        self.refresh();
    }

    /// Opens the store and reads the apps folder. A catalogue on the web arrives in the
    /// background; one in a folder is read at once.
    pub fn init(self: *Store, io: std.Io, source: Source, apps_path: ?[]const u8) void {
        self.* = .{ .io = io, .source = source, .folders = if (apps_path) |path| Folders.init(io, path) else null };
        switch (source) {
            .none => {},
            .folder => {
                var place: [sources.max_place]u8 = undefined;
                const path = source.indexPlace(&place) catch |err| return self.failLoading(err);
                const text = std.Io.Dir.cwd().readFile(io, path, &self.index) catch |err| return self.failLoading(err);
                self.useIndex(text);
            },
            .web => |address| {
                self.loading = .loading;
                self.index_transfer.start(io, address, .{ .memory = &self.index }, max_index) catch |err| self.failLoading(err);
            },
        }
        self.refresh();
    }

    fn detailsItem(self: *const Store) ?Item {
        return self.view().named(self.details.name.get());
    }

    fn openDetails(self: *Store, item: Item) void {
        self.details = .{ .name = .init(self.view().name(item)), .from = self.screen };
        self.screen = .details;
    }

    /// The app in a given state, such as for a picture in the documentation. It reads the
    /// catalogue in `store_folder` and the apps in `apps_folder`, and changes neither.
    pub fn showing(self: *Store, io: std.Io, store_folder: []const u8, apps_folder: []const u8, state: Showing) void {
        self.init(io, .{ .folder = store_folder }, apps_folder);
        self.tab = state.tab;
        const selection = &self.selections[@backingInt(state.tab)];
        selection.index = state.selected;
        selection.clamp(self.lists.of(state.tab).len);
        if (state.query) |query| {
            self.screen = .find;
            self.query.set(query);
            self.search();
        }
        const name = state.details orelse return;
        const item = self.view().named(name) orelse return;
        self.openDetails(item);
        const percent = state.progress orelse return;
        const entry = self.view().catalogueEntry(item) orelse return;
        const kind: jobs.Kind = if (self.view().status(item) == .update) .update else .install;
        self.job = .showing(entry, kind, percent);
    }

    fn report(self: *Store, problem: anyerror) void {
        self.details.message.set(describe(problem));
        self.details.note = nothing_changed;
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
                self.details.note = "";
                self.details.is_problem = false;
                self.refresh();
            },
            .failed => self.report(job.problem orelse error.Unknown),
            .cancelled => {
                self.details.message.set("Cancelled.");
                self.details.note = nothing_changed;
                self.details.is_problem = false;
            },
            else => return,
        }
        self.outcome = job.phase;
        job.phase = .idle;
    }

    /// Installs or updates the app on screen.
    fn act(self: *Store) void {
        const item = self.detailsItem() orelse return;
        const status = self.view().status(item);
        const entry = self.view().catalogueEntry(item) orelse return;
        if (status == .installed) return;
        self.details.message = .{};
        self.job.begin(self.io, self.folders, self.source, entry, if (status == .update) .update else .install);
        self.settle();
    }

    fn remove(self: *Store) void {
        const folders = self.folders orelse return self.report(error.NoAppsFolder);
        folders.remove(self.details.name.get()) catch |err| return self.report(err);
        self.details.message.set("Removed.");
        self.details.note = "";
        self.details.is_problem = false;
        self.refresh();
    }

    fn handleListKey(self: *Store, event: kit.KeyEvent) kit.Action {
        const key = listKey(event) orelse return .none;
        const tab_index: usize = @backingInt(self.tab);
        const items = self.lists.of(self.tab);
        const selection = &self.selections[tab_index];
        switch (key) {
            .up => selection.move(items.len, -1),
            .down => selection.move(items.len, 1),
            .page_up => selection.move(items.len, -visible_rows),
            .page_down => selection.move(items.len, visible_rows),
            .previous_tab => self.tab = @fromBackingInt(@intCast((tab_index + tab_count - 1) % tab_count)),
            .next_tab => self.tab = @fromBackingInt(@intCast((tab_index + 1) % tab_count)),
            .enter => if (items.len > 0) self.openDetails(items[selection.index]),
            .find => {
                self.query = .{};
                self.search();
                self.screen = .find;
            },
            .back => return .quit,
        }
        return .none;
    }

    fn typeCharacter(self: *Store, character: u8) void {
        if (character < ' ' or character > '~' or self.query.length == max_query) return;
        self.query.bytes[self.query.length] = character;
        self.query.length += 1;
        self.result_selection = .{};
        self.search();
    }

    /// Letters type here, so moving takes Fn: Fn+F and Fn+X arrive as up and down.
    fn handleFindKey(self: *Store, event: kit.KeyEvent) void {
        const count = self.result_count;
        switch (event.key) {
            .character => |character| self.typeCharacter(character),
            .named => |named| switch (named) {
                .up => self.result_selection.move(count, -1),
                .down => self.result_selection.move(count, 1),
                .pgup => self.result_selection.move(count, -visible_rows),
                .pgdn => self.result_selection.move(count, visible_rows),
                .space => self.typeCharacter(' '),
                .backspace => if (self.query.length > 0) {
                    self.query.length -= 1;
                    self.search();
                },
                .enter => if (count > 0) self.openDetails(self.results[self.result_selection.index]),
                .esc => self.screen = .list,
                else => {},
            },
        }
    }

    fn isRemoveKey(event: kit.KeyEvent) bool {
        if (event.is(.delete) or event.is(.backspace)) return true;
        return event.key == .character and std.ascii.toLower(event.key.character) == 'd';
    }

    fn handleDetailsKey(self: *Store, event: kit.KeyEvent) void {
        if (self.job.isBusy()) {
            if (event.is(.esc)) {
                self.job.cancel();
                self.settle();
            }
            return;
        }
        if (self.details.confirming) {
            if (event.is(.enter)) self.remove();
            if (event.is(.enter) or event.is(.esc)) self.details.confirming = false;
            return;
        }
        if (event.is(.esc)) {
            self.screen = self.details.from;
        } else if (event.is(.enter)) {
            self.act();
        } else if (isRemoveKey(event)) {
            const item = self.detailsItem() orelse return;
            if (item.app == null) return;
            self.details.confirming = true;
            self.details.message = .{};
        }
    }

    pub fn handleKey(self: *Store, event: kit.KeyEvent) kit.Action {
        if (!event.down or event.ctrl or event.alt) return .none;
        switch (self.screen) {
            .list => return self.handleListKey(event),
            .find => self.handleFindKey(event),
            .details => self.handleDetailsKey(event),
        }
        return .none;
    }

    pub fn tickInterval(self: *const Store) ?u32 {
        return if (self.job.isBusy() or self.loading == .loading) tick_ms else null;
    }

    fn pollIndex(self: *Store, elapsed_ms: u32) void {
        const transfer = &self.index_transfer;
        if (transfer.finished()) {
            transfer.result catch |err| return self.failLoading(err);
            return self.useIndex(transfer.bytes());
        }
        const received = transfer.received.load(.acquire);
        self.index_waited_ms = if (received != self.index_received) 0 else self.index_waited_ms +| elapsed_ms;
        self.index_received = received;
        if (self.index_waited_ms > jobs.timeout_ms) {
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
    }

    fn renderTabs(self: *const Store, canvas: *kit.Canvas, theme: *const kit.Theme) void {
        for (std.enums.values(Tab), 0..) |tab, index| {
            const rect: kit.Rect = .{ .x = row_left + @as(i32, @intCast(index)) * tab_step, .y = tabs_top, .w = tab_width, .h = tab_height };
            const is_selected = tab == self.tab;
            const is_filled = is_selected and theme.selected == .fill;
            canvas.fill(rect, if (is_selected) theme.selected_tile else theme.tile);
            if (is_selected and !is_filled) canvas.stroke(rect, 1, theme.main);
            if (is_selected) canvas.fill(.{ .x = rect.x, .y = rect.y + rect.h - 1, .w = rect.w, .h = 1 }, theme.highlight);
            var label: Text(16) = .init(tab.label());
            const updates = self.lists.of(.updates).len;
            // The count shows on every tab, so an update is never missed.
            if (tab == .updates and updates > 0) label.print("Updates {d}", .{updates});
            const x = rect.x + @divTrunc(rect.w - kit.mono.measure(label.get()), 2);
            const y = rect.y + @divTrunc(rect.h - kit.mono.cap_height, 2);
            kit.mono.draw(canvas, x, y, label.get(), if (is_filled) theme.text_on_main else theme.name);
        }
    }

    fn renderRows(self: *const Store, canvas: *kit.Canvas, theme: *const kit.Theme, items: []const Item, selection: Selection) void {
        const view_ = self.view();
        const fallback = kit.Icon.apps.bitmap();
        const end = @min(selection.top + visible_rows, items.len);
        for (items[selection.top..end], selection.top..) |item, index| {
            const rect: kit.Rect = .{ .x = row_left, .y = rows_top + @as(i32, @intCast(index - selection.top)) * row_height, .w = row_width, .h = row_height };
            const is_selected = index == selection.index;
            const is_filled = is_selected and theme.selected == .fill;
            var buffer: [title_room]u8 = undefined;
            kit.widgets.drawListItemWith(canvas, theme, rect, view_.icon(item) orelse &fallback, fitted(view_.title(item), title_room, &buffer), is_selected);
            const status = view_.status(item);
            const color = if (is_filled) theme.text_on_main else switch (status) {
                .update => theme.highlight,
                .install => theme.name,
                .installed => theme.text,
            };
            kit.mono.drawRightAligned(canvas, status_right, rect.y + @divTrunc(rect.h - kit.mono.cap_height, 2), status.label(), color);
        }
        // A bar at the right edge says where the rows in view are, when there are more.
        if (items.len > visible_rows) {
            const track = visible_rows * row_height;
            const count: i32 = @intCast(items.len);
            const top: i32 = @intCast(selection.top);
            canvas.fill(.{ .x = 317, .y = rows_top + @divTrunc(track * top, count), .w = 2, .h = @divTrunc(track * visible_rows, count) }, theme.main);
        }
    }

    fn drawMessage(canvas: *kit.Canvas, theme: *const kit.Theme, lines: [2][]const u8) void {
        kit.mono.draw(canvas, 8, message_top, lines[0], theme.name);
        kit.mono.draw(canvas, 8, message_top + 16, lines[1], theme.text);
    }

    fn emptyMessage(self: *const Store) [2][]const u8 {
        return switch (self.tab) {
            .browse => switch (self.loading) {
                .none => .{ "No store is set.", "Set QUBIX_STORE or store-url." },
                .loading => .{ "Loading the catalogue...", "" },
                .failed => .{ "Can't read the catalogue.", describe(self.load_problem orelse error.Unknown) },
                .ready => .{ "The catalogue is empty.", "" },
            },
            .installed => .{ "No apps are installed.", "Browse has apps to install." },
            .updates => .{ "Every app is up to date.", "" },
        };
    }

    fn renderList(self: *const Store, canvas: *kit.Canvas, theme: *const kit.Theme) void {
        self.renderTabs(canvas, theme);
        const items = self.lists.of(self.tab);
        if (items.len == 0) return drawMessage(canvas, theme, self.emptyMessage());
        self.renderRows(canvas, theme, items, self.selections[@backingInt(self.tab)]);
    }

    fn renderFind(self: *const Store, canvas: *kit.Canvas, theme: *const kit.Theme) void {
        kit.wallpaper.drawDots(canvas, theme);
        kit.widgets.drawTextField(canvas, theme, field, "~$", self.query.get());
        if (std.mem.trim(u8, self.query.get(), " ").len == 0) {
            drawMessage(canvas, theme, .{ "Type a name or a share code.", "" });
        } else if (self.result_count == 0) {
            drawMessage(canvas, theme, .{ "No app or share code matches.", "Esc returns to the list." });
        } else self.renderRows(canvas, theme, self.results[0..self.result_count], self.result_selection);
    }

    /// The download in progress, the question before removing, or how the last action ended.
    fn renderOutcome(self: *const Store, canvas: *kit.Canvas, theme: *const kit.Theme, title: []const u8) void {
        var line: Text(line_room) = .{};
        if (self.job.isBusy()) {
            switch (self.job.phase) {
                .downloading => line.print("Downloading {d}%", .{self.job.percent()}),
                .checking => line.set("Checking the checksum"),
                else => line.set("Installing"),
            }
            kit.mono.draw(canvas, 8, outcome_top, line.get(), theme.name);
            const bar: kit.Rect = .{ .x = 8, .y = outcome_top + 14, .w = 304, .h = 6 };
            const done: i32 = if (self.job.phase == .downloading) self.job.percent() else 100;
            canvas.fill(bar, theme.tile);
            canvas.fill(.{ .x = bar.x, .y = bar.y, .w = @divTrunc(bar.w * done, 100), .h = bar.h }, theme.highlight);
            return;
        }
        if (self.details.confirming) {
            line.print("Remove {s}?", .{title});
            kit.mono.draw(canvas, 8, outcome_top, line.get(), theme.highlight);
            kit.mono.draw(canvas, 8, outcome_top + 14, "Its folder and files go too.", theme.text);
            return;
        }
        kit.mono.draw(canvas, 8, outcome_top, self.details.message.get(), if (self.details.is_problem) theme.highlight else theme.name);
        kit.mono.draw(canvas, 8, outcome_top + 14, self.details.note, theme.text);
    }

    fn renderDetails(self: *const Store, canvas: *kit.Canvas, theme: *const kit.Theme) void {
        const view_ = self.view();
        const item = self.detailsItem() orelse return self.renderOutcome(canvas, theme, self.details.name.get());
        const fallback = kit.Icon.apps.bitmap();
        (view_.icon(item) orelse &fallback).draw(canvas, 8, 24, theme.icon);
        var buffer: [line_room]u8 = undefined;
        const title = fitted(view_.title(item), line_room - 5, &buffer);
        kit.mono.draw(canvas, 40, 26, title, theme.name);
        var line: Text(line_room) = .{};
        const current = view_.installedVersion(item) orelse "";
        const entry = view_.catalogueEntry(item);
        switch (view_.status(item)) {
            .install => line.print("Version {s}", .{entry.?.version}),
            .update => line.print("{s}, update to {s}", .{ current, entry.?.version }),
            .installed => if (current.len > 0) line.print("Version {s}, installed", .{current}) else line.set("Installed"),
        }
        kit.mono.draw(canvas, 40, 40, line.get(), theme.text);
        if (entry) |listed| {
            drawWrapped(canvas, 8, 60, listed.summary, theme.text, 2);
            line.print("Size {d} KB   Code {s}", .{ (listed.size + 1023) / 1024, listed.code });
            kit.mono.draw(canvas, 8, 92, line.get(), theme.text);
        }
        self.renderOutcome(canvas, theme, title);
    }

    fn detailsHints(self: *const Store) []const kit.widgets.Hint {
        if (self.job.isBusy()) return &.{.{ .key = "esc", .action = "cancel" }};
        if (self.details.confirming) return &.{ .{ .key = "ent", .action = "remove" }, .{ .key = "esc", .action = "keep" } };
        const item = self.detailsItem() orelse return &.{.{ .key = "esc", .action = "back" }};
        return switch (self.view().status(item)) {
            .install => &.{ .{ .key = "ent", .action = "install" }, .{ .key = "esc", .action = "back" } },
            .update => &.{ .{ .key = "ent", .action = "update" }, .{ .key = "d", .action = "remove" }, .{ .key = "esc", .action = "back" } },
            .installed => &.{ .{ .key = "d", .action = "remove" }, .{ .key = "esc", .action = "back" } },
        };
    }

    fn hints(self: *const Store) []const kit.widgets.Hint {
        return switch (self.screen) {
            .list => &.{ .{ .key = "z/c", .action = "tab" }, .{ .key = "ent", .action = "details" }, .{ .key = "spc", .action = "find" } },
            .find => &.{ .{ .key = "ent", .action = "details" }, .{ .key = "esc", .action = "back" } },
            .details => self.detailsHints(),
        };
    }

    pub fn render(self: *const Store, canvas: *kit.Canvas, context: kit.Context) void {
        const theme = context.theme;
        canvas.clear(theme.background);
        var title: Text(48) = .init("store");
        switch (self.screen) {
            .list => self.renderList(canvas, theme),
            .find => {
                title.set("store / find");
                self.renderFind(canvas, theme);
            },
            .details => {
                title.print("store / {s}", .{self.details.name.get()});
                self.renderDetails(canvas, theme);
            },
        }
        kit.widgets.drawTitleBar(canvas, theme, title.get(), context.status);
        kit.widgets.drawHintBar(canvas, theme, self.hints(), null);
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
    store.folders.?.load(&installed);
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
    try std.testing.expectEqual(lists.Status.installed, store.view().status(store.lists.of(.browse)[2]));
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
        try std.testing.expectEqualStrings(nothing_changed, store.details.note);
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
        try std.testing.expectEqualStrings("Field Notes", store.view().title(store.results[0]));
        _ = press(store, .{ .named = .enter });
        try std.testing.expectEqualStrings("field-notes", store.details.name.get());
        renderBoth(store);
        _ = press(store, .{ .named = .esc });
        try std.testing.expectEqual(Screen.find, store.screen);
        try std.testing.expectEqualStrings("n42", store.query.get());
        _ = press(store, .{ .named = .esc });
        try std.testing.expectEqual(Screen.list, store.screen);
        try std.testing.expectEqual(tab, store.tab);
        try std.testing.expectEqual(before, store.selections);
    }
    _ = press(store, .{ .named = .space });
    typeText(store, "trail");
    try std.testing.expectEqual(2, store.result_count);
    _ = press(store, .{ .named = .down });
    try std.testing.expectEqualStrings("Trail Log", store.view().title(store.results[store.result_selection.index]));
    for (0..5) |_| _ = press(store, .{ .named = .backspace });
    typeText(store, "P08");
    try std.testing.expectEqualStrings("Pocket Timer", store.view().title(store.results[0]));
    _ = press(store, .{ .character = 'x' });
    try std.testing.expectEqual(0, store.result_count);
    renderBoth(store);
    _ = press(store, .{ .named = .enter });
    try std.testing.expectEqual(Screen.find, store.screen);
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

/// The rules that hold after every key.
fn checkRules(store: *const Store) !void {
    for (std.enums.values(Tab)) |tab| {
        const selection = store.selections[@backingInt(tab)];
        const count = store.lists.of(tab).len;
        try std.testing.expect(selection.index < @max(count, 1));
        try std.testing.expect(selection.top <= selection.index and selection.index < selection.top + visible_rows);
    }
    try std.testing.expect(store.result_selection.index < @max(store.result_count, 1));
    try std.testing.expectEqual(store.catalogue.count, store.lists.of(.browse).len);
    try std.testing.expectEqual(store.installed.count, store.lists.of(.installed).len);
    var updates: usize = 0;
    for (store.lists.of(.browse)) |item| {
        if (store.view().status(item) == .update) updates += 1;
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
