//! The official catalogue as the Store shows it: the apps of a category, those that dpkg has
//! installed, and their updates.
//!
//! The registry is kept in a file, so the Store shows it at once. When it is older than an hour it
//! is downloaded again, from the mirror if need be, and a failed download keeps the old one.
//! Reading a registry takes a tenth of a second or more on the device, so a background task does
//! it, and the app looks on its ticks whether it is done.

const std = @import("std");
const kit = @import("kit");
const lists = @import("lists.zig");
const official = @import("official.zig");
const sources = @import("source.zig");

const debian = kit.debian;
const Text = kit.Text;
const Allocator = std.mem.Allocator;
const Catalogue = official.Catalogue;
const Status = lists.Status;
const Tab = lists.Tab;

const web_addresses = [_][]const u8{
    "https://cardputer.cc/generated/registry.json",
    "https://cardputerzero.github.io/generated/registry.json",
};
/// How old the list gets before it is downloaded again.
const max_age_seconds = 60 * 60;
const max_status = 64 << 20;
const visible_rows = 4;
/// Threads allocate from it, and each catalogue and download is a few large pieces.
const gpa = std.heap.page_allocator;

pub const Options = struct {
    /// Where the registry is on the web; the next one is tried when one fails.
    addresses: []const []const u8 = &web_addresses,
    /// A registry in a file, read instead.
    file: ?[]const u8 = null,
    /// The file stands for the official registry in a picture of the documentation.
    is_picture: bool = false,
    /// Where a downloaded registry is kept, or null to download it each time.
    cache: ?[]const u8 = null,
    /// dpkg's list of packages.
    dpkg_status: []const u8 = "/var/lib/dpkg/status",
};

/// The installed version of each app of a catalogue.
const Versions = struct {
    arena: std.heap.ArenaAllocator = .init(gpa),
    list: []const ?[]const u8 = &.{},
    /// Why dpkg's list couldn't be read. Nothing is known then, which isn't the same as nothing installed.
    problem: ?anyerror = null,

    /// Without a dpkg, as on a computer, nothing is installed.
    fn read(io: std.Io, path: []const u8, catalogue: *const Catalogue) !Versions {
        var versions: Versions = .{};
        errdefer versions.arena.deinit();
        const allocator = versions.arena.allocator();
        const list = try allocator.alloc(?[]const u8, catalogue.entries.len);
        @memset(list, null);
        versions.list = list;
        const status = std.Io.Dir.cwd().readFileAlloc(io, path, gpa, .limited(max_status)) catch |err| {
            std.log.info("can't read {s}: {t}", .{ path, err });
            if (err != error.FileNotFound) versions.problem = err;
            return versions;
        };
        defer gpa.free(status);
        var packages: debian.InstalledPackages = .init(status);
        while (packages.next()) |package| {
            const index = catalogue.find(package.name) orelse continue;
            if (list[index] == null) list[index] = try allocator.dupe(u8, package.version);
        }
        return versions;
    }

    fn deinit(self: *Versions) void {
        self.arena.deinit();
        self.* = .{};
    }
};

/// Writes a new file and renames it over the old one, so half a file never stays.
pub fn keep(io: std.Io, path: []const u8, text: []const u8) !void {
    try kit.paths.replaceFile(io, path, text);
}

/// Reads a registry, dpkg's list or both, beside the app.
const Task = struct {
    const Work = union(enum) {
        /// A registry in a file: the kept one, or one that a variable names.
        file: []const u8,
        /// A registry that was just downloaded, and where to keep it.
        download: struct { text: []const u8, cache: ?[]const u8 },
        /// Only what is installed, for the catalogue in use.
        installed: *const Catalogue,
    };

    io: std.Io = undefined,
    work: Work = undefined,
    dpkg_status: []const u8 = "",
    /// The new catalogue, unless the one in use stays.
    catalogue: ?*Catalogue = null,
    versions: Versions = .{},
    /// When the registry was downloaded, in seconds since 1970.
    fetched: i64 = 0,
    result: anyerror!void = {},
    done: std.atomic.Value(bool) = .init(false),
    future: ?std.Io.Future(void) = null,

    fn read(self: *Task) !void {
        switch (self.work) {
            .file => |path| {
                self.fetched = (try std.Io.Dir.cwd().statFile(self.io, path, .{})).mtime.toSeconds();
                const text = kit.paths.readFileAlloc(self.io, .cwd(), path, gpa, .limited(official.max_bytes)) catch |err|
                    return if (err == error.StreamTooLong) error.TooBig else err;
                defer gpa.free(text);
                self.catalogue = try Catalogue.parse(gpa, text);
            },
            .download => |download| {
                self.fetched = std.Io.Clock.real.now(self.io).toSeconds();
                self.catalogue = try Catalogue.parse(gpa, download.text);
                if (download.cache) |path| keep(self.io, path, download.text) catch |err| std.log.info("can't keep the catalogue: {t}", .{err});
            },
            .installed => {},
        }
        const catalogue = self.catalogue orelse self.work.installed;
        self.versions = Versions.read(self.io, self.dpkg_status, catalogue) catch |err| {
            if (self.catalogue) |new| new.destroy();
            self.catalogue = null;
            return err;
        };
    }

    fn run(self: *Task) void {
        self.result = self.read();
        self.done.store(true, .release);
    }

    fn isRunning(self: *const Task) bool {
        return self.future != null;
    }

    /// Without room for a second thread it fails, as the next `finished` finds out. A registry takes too long for the screen.
    fn start(self: *Task, io: std.Io, work: Work, dpkg_status: []const u8) void {
        self.* = .{ .io = io, .work = work, .dpkg_status = dpkg_status };
        self.future = io.concurrent(run, .{self}) catch |err| blk: {
            self.result = err;
            self.done.store(true, .release);
            break :blk .{ .any_future = null, .result = {} };
        };
    }

    /// True once, when it has ended.
    fn finished(self: *Task) bool {
        var future = self.future orelse return false;
        if (!self.done.load(.acquire)) return false;
        future.await(self.io);
        self.future = null;
        return true;
    }

    /// Waits for it and drops what it read.
    fn cancel(self: *Task) void {
        var future = self.future orelse return;
        future.cancel(self.io);
        self.future = null;
        if (std.meta.isError(self.result)) return;
        if (self.catalogue) |catalogue| catalogue.destroy();
        self.versions.deinit();
    }
};

/// A category in the list that G opens. Null is every app.
pub const Group = struct { category: ?u6 = null, count: usize };

/// The indexes of entries, for a tab.
const Indexes = struct {
    list: [official.max_entries]u16 = undefined,
    count: usize = 0,

    fn add(self: *Indexes, index: usize) void {
        self.list[self.count] = @intCast(index);
        self.count += 1;
    }
};

const tab_count = std.meta.fieldNames(Tab).len;

/// What happened since the last look.
pub const Event = enum {
    /// There is a new catalogue or another set of installed apps.
    changed,
    /// Every address failed; `problem` says how the last one did.
    failed,
};

pub const Shelf = struct {
    io: std.Io = undefined,
    options: Options = .{},
    catalogue: ?*Catalogue = null,
    versions: Versions = .{},
    /// When the catalogue was downloaded.
    fetched: i64 = 0,
    problem: ?anyerror = null,

    task: Task = .{},
    /// dpkg's list should be read again, after a change.
    wants_installed: bool = false,
    is_downloading: bool = false,
    /// The address in use, by its place in the options.
    address: usize = 0,
    transfer: sources.Transfer = .{},
    /// Holds a download until its task has read it.
    buffer: ?[]u8 = null,

    tab: Tab = .browse,
    category: ?u6 = null,
    selections: [tab_count]kit.ListState = @splat(.{ .rows = visible_rows, .scroll = .as_needed }),
    shown: [tab_count]Indexes = @splat(.{}),

    /// Where the catalogue comes from when it isn't the official one that the Store knows. The
    /// screens then show this place, and don't call it official.
    pub fn namedPlace(self: *const Shelf) ?[]const u8 {
        const options = &self.options;
        if (options.is_picture or (options.file == null and options.addresses.ptr == @as([*]const []const u8, &web_addresses))) return null;
        return options.file orelse if (options.addresses.len > 0) options.addresses[0] else "";
    }

    pub fn entries(self: *const Shelf) []const official.Entry {
        return if (self.catalogue) |catalogue| catalogue.entries else &.{};
    }

    pub fn installedVersion(self: *const Shelf, index: usize) ?[]const u8 {
        return self.versions.list[index];
    }

    pub fn status(self: *const Shelf, index: usize) Status {
        const current = self.versions.list[index] orelse return .install;
        return if (debian.isNewer(self.entries()[index].version, current)) .update else .installed;
    }

    /// Why it isn't known what is installed, or null when it is.
    pub fn unknown(self: *const Shelf) ?anyerror {
        return if (self.catalogue == null) null else self.versions.problem;
    }

    /// The apps of a tab. Nobody knows those of the last two while dpkg's list can't be read.
    pub fn of(self: *const Shelf, tab: Tab) []const u16 {
        if (tab != .browse and self.versions.problem != null) return &.{};
        const indexes = &self.shown[@backingInt(tab)];
        return indexes.list[0..indexes.count];
    }

    pub fn selection(self: *Shelf) *kit.ListState {
        return &self.selections[@backingInt(self.tab)];
    }

    pub fn categoryName(self: *const Shelf, category: ?u6) []const u8 {
        return if (category) |index| self.catalogue.?.categories[index] else "All Apps";
    }

    fn isIn(self: *const Shelf, index: usize, category: ?u6) bool {
        const wanted = category orelse return true;
        return self.entries()[index].categories & (@as(u64, 1) << wanted) != 0;
    }

    /// Makes the three lists again. All of them have the newest first.
    fn rebuild(self: *Shelf) void {
        for (&self.shown) |*indexes| indexes.count = 0;
        for (0..self.entries().len) |index| {
            if (self.isIn(index, self.category)) self.shown[@backingInt(Tab.browse)].add(index);
            const current = self.status(index);
            if (current != .install) self.shown[@backingInt(Tab.installed)].add(index);
            if (current == .update) self.shown[@backingInt(Tab.updates)].add(index);
        }
        for (&self.selections, &self.shown) |*state, *indexes| state.clamp(indexes.count);
    }

    /// Takes what is installed now, for the same catalogue. The selected apps stay selected, wherever they are now. When it
    /// couldn't be read, the versions from before stay for the next time.
    fn follow(self: *Shelf, new: Versions) void {
        var versions = new;
        if (versions.problem) |problem| {
            versions.deinit();
            self.versions.problem = problem;
            return;
        }
        var selected: [tab_count]?u16 = @splat(null);
        for (&selected, self.shown, self.selections) |*index, indexes, state| {
            if (state.selected < indexes.count) index.* = indexes.list[state.selected];
        }
        self.versions.deinit();
        self.versions = versions;
        self.rebuild();
        for (selected, std.enums.values(Tab), &self.selections) |index, tab, *state| {
            state.selected = std.mem.indexOfScalar(u16, self.of(tab), index orelse continue) orelse continue;
            state.clamp(self.of(tab).len);
        }
    }

    /// Shows the apps of a category, from its first.
    pub fn choose(self: *Shelf, category: ?u6) void {
        self.category = category;
        self.selections[@backingInt(Tab.browse)].reset();
        self.rebuild();
    }

    fn hasMore(_: void, a: Group, b: Group) bool {
        return a.count > b.count;
    }

    /// Every app, then the categories with the most apps first.
    pub fn groups(self: *const Shelf, buffer: *[65]Group) []const Group {
        const catalogue = self.catalogue orelse return &.{};
        buffer[0] = .{ .count = catalogue.entries.len };
        for (catalogue.categories, buffer[1..][0..catalogue.categories.len], 0..) |_, *group, category| {
            group.* = .{ .category = @intCast(category), .count = 0 };
            for (0..catalogue.entries.len) |index| group.count += @intFromBool(self.isIn(index, group.category));
        }
        const all = buffer[0 .. catalogue.categories.len + 1];
        std.mem.sort(Group, all[1..], {}, hasMore);
        return all;
    }

    /// Takes a new catalogue. The category and the selected apps stay, wherever they are now;
    /// a list at its top stays there, so that a new app shows.
    fn adopt(self: *Shelf, new: *Catalogue, versions: Versions, fetched: i64) void {
        var names: [tab_count]Text(debian.max_name) = @splat(.{});
        for (&names, std.enums.values(Tab), self.selections) |*name, tab, state| {
            if (state.selected > 0) name.set(self.entries()[self.of(tab)[state.selected]].package);
        }
        var category: ?u6 = null;
        if (self.category) |index| for (new.categories, 0..) |name, place| {
            if (std.mem.eql(u8, name, self.catalogue.?.categories[index])) category = @intCast(place);
        };
        if (self.catalogue) |old| old.destroy();
        self.versions.deinit();
        self.catalogue = new;
        self.versions = versions;
        self.fetched = fetched;
        self.category = category;
        self.rebuild();
        for (names, std.enums.values(Tab), &self.selections) |name, tab, *state| {
            const index = new.find(name.get()) orelse continue;
            state.selected = std.mem.indexOfScalar(u16, self.of(tab), @intCast(index)) orelse continue;
            state.clamp(self.of(tab).len);
        }
    }

    fn freeBuffer(self: *Shelf) void {
        if (self.buffer) |buffer| gpa.free(buffer);
        self.buffer = null;
    }

    /// Starts a download from the address in use, or from the next one that works.
    fn download(self: *Shelf) ?Event {
        while (self.address < self.options.addresses.len) : (self.address += 1) {
            if (self.buffer == null) self.buffer = gpa.alloc(u8, official.max_bytes) catch |err| {
                self.problem = err;
                break;
            };
            self.transfer.start(self.io, self.options.addresses[self.address], .{ .memory = self.buffer.? }, official.max_bytes) catch |err| {
                self.problem = err;
                continue;
            };
            self.is_downloading = true;
            return null;
        }
        self.freeBuffer();
        return .failed;
    }

    fn tryNext(self: *Shelf, problem: anyerror) ?Event {
        std.log.info("can't get the catalogue from {s}: {t}", .{ self.options.addresses[self.address], problem });
        self.problem = problem;
        self.is_downloading = false;
        self.address += 1;
        return self.download();
    }

    /// Whether the list is older than an hour. A clock that was set back says nothing about its
    /// age, so then it is old too.
    fn isOld(self: *const Shelf) bool {
        const seconds = std.Io.Clock.real.now(self.io).toSeconds() - self.fetched;
        return seconds < 0 or seconds >= max_age_seconds;
    }

    pub fn isBusy(self: *const Shelf) bool {
        return self.is_downloading or self.isReading();
    }

    /// Whether what is installed is still being read, or a new catalogue.
    pub fn isReading(self: *const Shelf) bool {
        return self.wants_installed or self.task.isRunning();
    }

    fn readKept(self: *Shelf) bool {
        const path = self.options.file orelse self.options.cache orelse return false;
        self.task.start(self.io, .{ .file = path }, self.options.dpkg_status);
        return true;
    }

    /// Downloads the catalogue again when it is old, as when the Store comes back to the front.
    pub fn refresh(self: *Shelf) void {
        // The kept list may be there, but nothing could read it.
        const was_unread = self.catalogue == null and if (self.problem) |problem| problem == error.ConcurrencyUnavailable else false;
        if (was_unread and !self.isBusy() and self.readKept()) return;
        if (self.isBusy() or self.options.file != null or (self.catalogue != null and !self.isOld())) return;
        self.problem = null;
        self.address = 0;
        // Nothing to start leaves the problem, which the empty list shows.
        _ = self.download();
    }

    /// Reads what is installed again, after apt changed it, or another program may have.
    pub fn rescan(self: *Shelf) void {
        self.wants_installed = self.catalogue != null;
    }

    /// Reads the kept list, or the file that a variable names, or else downloads one.
    pub fn start(self: *Shelf, io: std.Io, options: Options) void {
        self.* = .{ .io = io, .options = options };
        if (!self.readKept()) self.refresh();
    }

    fn finishTask(self: *Shelf) ?Event {
        const task = &self.task;
        const work = task.work;
        if (work == .download) self.freeBuffer();
        if (task.result) {
            self.problem = null;
            if (task.catalogue) |new| self.adopt(new, task.versions, task.fetched) else self.follow(task.versions);
            if (work == .file) self.refresh();
            return .changed;
        } else |err| switch (work) {
            .file => {
                if (self.options.file == null and err != error.ConcurrencyUnavailable) {
                    // There is no kept list yet, or a broken one.
                    std.log.info("no kept catalogue: {t}", .{err});
                    self.address = 0;
                    return self.download();
                }
                self.problem = err;
                return .failed;
            },
            .download => return self.tryNext(err),
            .installed => {
                self.versions.problem = err;
                return .changed;
            },
        }
    }

    /// Looks how far the background work is. The app calls it on each tick while busy.
    pub fn step(self: *Shelf, elapsed_ms: u32) ?Event {
        if (self.task.finished()) return self.finishTask();
        if (self.is_downloading) {
            if (self.transfer.finished()) {
                self.transfer.result catch |err| return self.tryNext(err);
                if (self.task.isRunning()) self.task.cancel();
                self.is_downloading = false;
                self.wants_installed = false;
                self.task.start(self.io, .{ .download = .{ .text = self.transfer.bytes(), .cache = self.options.cache } }, self.options.dpkg_status);
            } else if (self.transfer.isSilent(elapsed_ms)) {
                self.transfer.cancel();
                return self.tryNext(error.Timeout);
            }
        }
        if (self.wants_installed and !self.task.isRunning()) {
            self.wants_installed = false;
            self.task.start(self.io, .{ .installed = self.catalogue.? }, self.options.dpkg_status);
        }
        return null;
    }

    /// Reads a registry in a file here and now, for a picture or a test.
    pub fn load(self: *Shelf, io: std.Io, options: Options) !void {
        self.* = .{ .io = io, .options = options };
        self.task = .{ .io = io, .work = .{ .file = options.file.? }, .dpkg_status = options.dpkg_status };
        self.task.run();
        try self.task.result;
        self.adopt(self.task.catalogue.?, self.task.versions, self.task.fetched);
    }

    pub fn close(self: *Shelf) void {
        if (self.is_downloading) self.transfer.cancel();
        self.is_downloading = false;
        self.wants_installed = false;
        self.task.cancel();
        self.freeBuffer();
        self.versions.deinit();
        if (self.catalogue) |catalogue| catalogue.destroy();
        self.catalogue = null;
        self.rebuild();
    }

    /// The age of the list, such as "3 hours".
    pub fn age(self: *const Shelf, buffer: *[24]u8) []const u8 {
        const seconds: u64 = @intCast(@max(0, std.Io.Clock.real.now(self.io).toSeconds() - self.fetched));
        const steps = [_]struct { u64, []const u8 }{ .{ 86_400, "day" }, .{ 3600, "hour" }, .{ 60, "minute" } };
        for (steps) |step_| {
            const count = seconds / step_[0];
            if (count > 0) return std.fmt.bufPrint(buffer, "{d} {s}{s}", .{ @min(count, 9999), step_[1], if (count == 1) "" else "s" }) catch unreachable;
        }
        return "a minute";
    }
};

const testing = std.testing;
// Too large for the stack.
var test_shelf: Shelf = .{};

/// Where the package of the tests is, and its checksum.
pub const TestPackage = struct { url: []const u8 = "https://example.org/a.deb", size: usize = 9, sha256: [32]u8 = @splat(7) };

/// A registry with these apps, given as name, version, category and day of December. The name is
/// the share code too, if it can be one.
pub fn testRegistry(buffer: []u8, package: TestPackage, apps: []const struct { []const u8, []const u8, []const u8, u8 }) ![]const u8 {
    var out: std.Io.Writer = .fixed(buffer);
    try out.writeAll("{\"apps\":[");
    for (apps, 0..) |app, index| {
        if (index > 0) try out.writeByte(',');
        try out.print(
            \\{{"title":"{s}","share_code":"{s}","version":"{s}","categories":["{s}"],"updated_at":"2026-12-{d:0>2}T00:00:00Z","download":{{"type":"deb","package":"{s}","url":"{s}","size":{d},"sha256":"{s}"}}}}
        , .{ app[0], app[0], app[1], app[2], app[3], app[0], package.url, package.size, &std.fmt.bytesToHex(package.sha256, .lower) });
    }
    try out.writeAll("]}");
    return out.buffered();
}

fn testStatus(buffer: []u8, packages: []const [2][]const u8) ![]const u8 {
    var out: std.Io.Writer = .fixed(buffer);
    for (packages) |package| try out.print("Package: {s}\nStatus: install ok installed\nVersion: {s}\n\n", .{ package[0], package[1] });
    return out.buffered();
}

/// Steps until nothing runs. Returns the last thing that happened.
fn settle(shelf: *Shelf) !?Event {
    var last: ?Event = null;
    for (0..4000) |_| {
        if (!shelf.isBusy()) return last;
        if (shelf.step(5)) |event| last = event;
        try testing.io.sleep(.fromMilliseconds(2), .awake);
    }
    return error.TestTimedOut;
}

/// A folder with paths for a cache and dpkg's list.
const TestFolder = struct {
    directory: std.testing.TmpDir,
    root: [1024]u8 = undefined,
    cache: [1100]u8 = undefined,
    status: [1100]u8 = undefined,
    options: Options = .{},

    fn init(self: *TestFolder) !void {
        self.* = .{ .directory = testing.tmpDir(.{}) };
        const root = self.root[0..try self.directory.dir.realPath(testing.io, &self.root)];
        self.options = .{
            .cache = try std.fmt.bufPrint(&self.cache, "{s}/kept/registry.json", .{root}),
            .dpkg_status = try std.fmt.bufPrint(&self.status, "{s}/status", .{root}),
        };
    }

    fn write(self: *TestFolder, name: []const u8, text: []const u8) !void {
        try self.directory.dir.writeFile(testing.io, .{ .sub_path = name, .data = text });
    }

    /// Makes the kept list look this many seconds old.
    fn setAge(self: *TestFolder, seconds: i64) !void {
        const file = try self.directory.dir.openFile(testing.io, "kept/registry.json", .{ .mode = .read_write });
        defer file.close(testing.io);
        const time: std.Io.Timestamp = .{ .nanoseconds = std.Io.Clock.real.now(testing.io).nanoseconds - @as(i96, seconds) * std.time.ns_per_s };
        try file.setTimestamps(testing.io, .{ .modify_timestamp = .{ .new = time } });
    }
};

var folder: TestFolder = undefined;
var registry_buffer: [8192]u8 = undefined;
var answer_buffer: [8192]u8 = undefined;

fn answerWith(text: []const u8) ![]const u8 {
    return std.fmt.bufPrint(&answer_buffer, "HTTP/1.1 200 OK\r\nContent-Length: {d}\r\n\r\n{s}", .{ text.len, text });
}

test "the lists follow the category and what dpkg has installed" {
    try folder.init();
    defer folder.directory.cleanup();
    try folder.directory.dir.createDirPath(testing.io, "kept");
    try folder.write("kept/registry.json", try testRegistry(&registry_buffer, .{}, &.{ .{ "dice", "1.2", "Games", 3 }, .{ "maze", "2.0", "Games", 9 }, .{ "notes", "1:1.0", "Office", 5 } }));
    var status: [1024]u8 = undefined;
    try folder.write("status", try testStatus(&status, &.{ .{ "dice", "1.10" }, .{ "notes", "9.0" }, .{ "bash", "5.2" } }));
    folder.options.file = folder.options.cache;
    try test_shelf.load(testing.io, folder.options);
    defer test_shelf.close();
    try testing.expectEqualSlices(u16, &.{ 0, 1, 2 }, test_shelf.of(.browse));
    try testing.expectEqualStrings("maze", test_shelf.entries()[0].package);
    // 1.10 is newer than 1.2, but an epoch wins over 9.0. bash isn't in the catalogue.
    try testing.expectEqualSlices(u16, &.{ 1, 2 }, test_shelf.of(.installed));
    try testing.expectEqualSlices(u16, &.{1}, test_shelf.of(.updates));
    var groups: [65]Group = undefined;
    const all = test_shelf.groups(&groups);
    try testing.expectEqual(3, all.len);
    try testing.expectEqual(Group{ .count = 3 }, all[0]);
    try testing.expectEqualStrings("Games", test_shelf.categoryName(all[1].category));
    try testing.expectEqual(2, all[1].count);
    test_shelf.choose(all[1].category);
    try testing.expectEqualSlices(u16, &.{ 0, 2 }, test_shelf.of(.browse));
    // The other tabs don't follow the category.
    try testing.expectEqual(2, test_shelf.of(.installed).len);

    try folder.write("status", "");
    test_shelf.rescan();
    try testing.expectEqual(Event.changed, (try settle(&test_shelf)).?);
    try testing.expectEqual(0, test_shelf.of(.installed).len);
}

test "only the built-in addresses are the official catalogue" {
    const builtin_shelf: Shelf = .{};
    try testing.expectEqual(null, builtin_shelf.namedPlace());
    const other: Shelf = .{ .options = .{ .addresses = &.{"https://example.org/registry.json"} } };
    try testing.expectEqualStrings("https://example.org/registry.json", other.namedPlace().?);
    const in_file: Shelf = .{ .options = .{ .file = "sample/registry.json" } };
    try testing.expectEqualStrings("sample/registry.json", in_file.namedPlace().?);
    for (web_addresses) |address| try testing.expect(std.mem.startsWith(u8, address, "https://"));
}

test "a list is downloaded once an hour, and kept for the next start" {
    try folder.init();
    defer folder.directory.cleanup();
    const registry = try testRegistry(&registry_buffer, .{}, &.{.{ "dice", "1.2", "Games", 3 }});
    {
        const address = try sources.test_server.start(testing.io, try answerWith(registry));
        defer sources.test_server.stop();
        folder.options.addresses = &.{address};
        test_shelf.start(testing.io, folder.options);
        defer test_shelf.close();
        try testing.expectEqual(Event.changed, (try settle(&test_shelf)).?);
        try testing.expectEqual(1, test_shelf.entries().len);
    }
    // Nothing answers now, and a fresh list needs no answer.
    folder.options.addresses = &.{"http://127.0.0.1:9/registry.json"};
    try folder.setAge(max_age_seconds - 60);
    test_shelf.start(testing.io, folder.options);
    try testing.expectEqual(Event.changed, (try settle(&test_shelf)).?);
    test_shelf.close();
    // An old one, or one from the future, shows at once, and stays when the download fails.
    for ([_]i64{ 3 * 86_400 + 60, -86_400 }) |seconds| {
        try folder.setAge(seconds);
        test_shelf.start(testing.io, folder.options);
        defer test_shelf.close();
        try testing.expectEqual(Event.failed, (try settle(&test_shelf)).?);
        try testing.expect(test_shelf.problem != null);
        try testing.expectEqual(1, test_shelf.entries().len);
        if (seconds > 0) {
            var buffer: [24]u8 = undefined;
            try testing.expectEqualStrings("3 days", test_shelf.age(&buffer));
        }
    }
}

test "the mirror takes over, and a broken answer doesn't replace the kept list" {
    try folder.init();
    defer folder.directory.cleanup();
    var mirror: sources.TestServer = undefined;
    const kept = try testRegistry(&registry_buffer, .{}, &.{.{ "dice", "1.2", "Games", 3 }});
    const address = try mirror.start(testing.io, try answerWith(kept));
    folder.options.addresses = &.{ "http://127.0.0.1:9/registry.json", address };
    test_shelf.start(testing.io, folder.options);
    try testing.expectEqual(Event.changed, (try settle(&test_shelf)).?);
    test_shelf.close();
    mirror.stop();

    try folder.setAge(2 * max_age_seconds);
    folder.options.addresses = &.{try mirror.start(testing.io, try answerWith("<html>Sign in to the Wi-Fi</html>"))};
    defer mirror.stop();
    test_shelf.start(testing.io, folder.options);
    defer test_shelf.close();
    try testing.expectEqual(Event.failed, (try settle(&test_shelf)).?);
    try testing.expectEqual(error.NotACatalogue, test_shelf.problem.?);
    try testing.expectEqual(1, test_shelf.entries().len);
    var buffer: [8192]u8 = undefined;
    try testing.expectEqualStrings(kept, try folder.directory.dir.readFile(testing.io, "kept/registry.json", &buffer));
}

test "a new list keeps the category and the selected app" {
    try folder.init();
    defer folder.directory.cleanup();
    try folder.directory.dir.createDirPath(testing.io, "kept");
    try folder.write("kept/registry.json", try testRegistry(&registry_buffer, .{}, &.{ .{ "dice", "1", "Games", 3 }, .{ "maze", "1", "Games", 9 }, .{ "notes", "1", "Office", 5 } }));
    folder.options.file = folder.options.cache;
    try test_shelf.load(testing.io, folder.options);
    defer test_shelf.close();
    var groups: [65]Group = undefined;
    test_shelf.choose(test_shelf.groups(&groups)[1].category);
    _ = test_shelf.selection().moveBy(1, 2);
    const newer = try testRegistry(&registry_buffer, .{}, &.{ .{ "music", "1", "Media", 12 }, .{ "chess", "1", "Games", 11 }, .{ "maze", "1", "Games", 9 }, .{ "go", "1", "Games", 8 }, .{ "dice", "1", "Games", 3 } });
    test_shelf.adopt(try Catalogue.parse(gpa, newer), .{ .list = &@as([5]?[]const u8, @splat(null)) }, 0);
    try testing.expectEqualStrings("Games", test_shelf.categoryName(test_shelf.category));
    try testing.expectEqual(4, test_shelf.of(.browse).len);
    try testing.expectEqualStrings("dice", test_shelf.entries()[test_shelf.of(.browse)[test_shelf.selection().selected]].package);
}

test "without room for a second task the Store says so, and reads the kept list when it is back" {
    try folder.init();
    defer folder.directory.cleanup();
    var threaded: std.Io.Threaded = .init(testing.allocator, .{ .concurrent_limit = .limited(0) });
    defer threaded.deinit();
    try folder.directory.dir.createDirPath(testing.io, "kept");
    try folder.write("kept/registry.json", try testRegistry(&registry_buffer, .{}, &.{.{ "dice", "1.2", "Games", 3 }}));
    var status: [256]u8 = undefined;
    try folder.write("status", try testStatus(&status, &.{.{ "dice", "1.2" }}));
    test_shelf.start(threaded.io(), folder.options);
    defer test_shelf.close();
    try testing.expectEqual(Event.failed, (try settle(&test_shelf)).?);
    try testing.expectEqual(error.ConcurrencyUnavailable, test_shelf.problem.?);
    test_shelf.io = testing.io;
    test_shelf.refresh();
    try testing.expectEqual(Event.changed, (try settle(&test_shelf)).?);
    try testing.expectEqual(null, test_shelf.problem);
    try testing.expectEqual(1, test_shelf.of(.installed).len);

    // What is installed isn't known when nothing can read it, and the versions stay for the next time.
    test_shelf.io = threaded.io();
    test_shelf.rescan();
    try testing.expectEqual(Event.changed, (try settle(&test_shelf)).?);
    try testing.expectEqual(error.ConcurrencyUnavailable, test_shelf.unknown().?);
    test_shelf.io = testing.io;
    test_shelf.rescan();
    try testing.expectEqual(Event.changed, (try settle(&test_shelf)).?);
    try testing.expectEqual(null, test_shelf.unknown());
    try testing.expectEqual(1, test_shelf.of(.installed).len);
}

test "quitting stops a download at once" {
    try folder.init();
    defer folder.directory.cleanup();
    folder.options.addresses = &.{try sources.test_server.start(testing.io, "")};
    defer sources.test_server.stop();
    test_shelf.start(testing.io, folder.options);
    for (0..100) |_| {
        _ = test_shelf.step(5);
        if (test_shelf.is_downloading) break;
        try testing.io.sleep(.fromMilliseconds(5), .awake);
    }
    try testing.expect(test_shelf.is_downloading);
    test_shelf.close();
    try testing.expect(!test_shelf.isBusy());
}
