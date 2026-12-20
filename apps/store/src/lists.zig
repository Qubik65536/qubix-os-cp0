//! The Store's three lists, Browse, Installed and Updates, and search by name or share code,
//! all made from the catalogue and the apps folder.

const std = @import("std");
const kit = @import("kit");
const catalogues = @import("catalogue.zig");
const installed_apps = @import("installed.zig");
const versions = @import("version.zig");

const Catalogue = catalogues.Catalogue;
const Installed = installed_apps.Installed;

pub const max_items = catalogues.max_entries + installed_apps.max_installed;

pub const Tab = enum {
    browse,
    installed,
    updates,

    pub fn label(self: Tab) []const u8 {
        return switch (self) {
            .browse => "Browse",
            .installed => "Installed",
            .updates => "Updates",
        };
    }
};

pub const Status = enum {
    install,
    installed,
    update,

    pub fn label(self: Status) []const u8 {
        return switch (self) {
            .install => "Install",
            .installed => "Installed",
            .update => "Update",
        };
    }
};

/// An app as the lists show it: in the catalogue, in the apps folder, or both.
pub const Item = struct {
    entry: ?usize = null,
    app: ?usize = null,
};

/// The catalogue and the apps folder together, which every list reads.
pub const View = struct {
    catalogue: *const Catalogue,
    installed: *const Installed,

    pub fn status(self: View, item: Item) Status {
        const app = item.app orelse return .install;
        const entry = item.entry orelse return .installed;
        const current = self.installed.apps[app].version.get();
        // An app with no version, as ./qubix installs it, is never replaced by surprise.
        if (current.len == 0) return .installed;
        return if (versions.isNewer(self.catalogue.entries[entry].version, current)) .update else .installed;
    }

    pub fn name(self: View, item: Item) []const u8 {
        if (item.entry) |entry| return self.catalogue.entries[entry].name;
        return self.installed.apps[item.app.?].name.get();
    }

    pub fn title(self: View, item: Item) []const u8 {
        if (item.entry) |entry| return self.catalogue.entries[entry].title;
        return self.installed.apps[item.app.?].name.get();
    }

    pub fn catalogueEntry(self: View, item: Item) ?*const catalogues.Entry {
        return &self.catalogue.entries[item.entry orelse return null];
    }

    pub fn installedVersion(self: View, item: Item) ?[]const u8 {
        return self.installed.apps[item.app orelse return null].version.get();
    }

    pub fn icon(self: View, item: Item) ?*const kit.IconBitmap {
        if (item.entry) |index| if (self.catalogue.entries[index].icon) |*bitmap| return bitmap;
        if (item.app) |index| if (self.installed.apps[index].icon) |*bitmap| return bitmap;
        return null;
    }

    /// The app of this name, wherever it is.
    pub fn named(self: View, wanted: []const u8) ?Item {
        const item: Item = .{ .entry = self.catalogue.find(wanted), .app = self.installed.find(wanted) };
        return if (item.entry == null and item.app == null) null else item;
    }
};

pub const Lists = struct {
    browse: [catalogues.max_entries]Item = undefined,
    browse_count: usize = 0,
    installed: [max_items]Item = undefined,
    installed_count: usize = 0,
    updates: [catalogues.max_entries]Item = undefined,
    updates_count: usize = 0,

    /// Browse has the catalogue in its order. Installed has the apps of the catalogue in the
    /// same order, then the others by name. Updates has the installed apps with a newer version.
    pub fn build(view: View) Lists {
        var lists: Lists = .{};
        for (0..view.catalogue.count) |index| {
            const item: Item = .{ .entry = index, .app = view.installed.find(view.catalogue.entries[index].name) };
            lists.browse[lists.browse_count] = item;
            lists.browse_count += 1;
            if (item.app == null) continue;
            lists.installed[lists.installed_count] = item;
            lists.installed_count += 1;
            if (view.status(item) != .update) continue;
            lists.updates[lists.updates_count] = item;
            lists.updates_count += 1;
        }
        for (view.installed.list(), 0..) |app, index| {
            if (view.catalogue.find(app.name.get()) != null) continue;
            lists.installed[lists.installed_count] = .{ .app = index };
            lists.installed_count += 1;
        }
        return lists;
    }

    pub fn of(self: *const Lists, tab: Tab) []const Item {
        return switch (tab) {
            .browse => self.browse[0..self.browse_count],
            .installed => self.installed[0..self.installed_count],
            .updates => self.updates[0..self.updates_count],
        };
    }
};

/// How well an app matches a query: 0 is its share code, 1 a name that starts with the query,
/// 2 a name that has it. Null is no match.
fn rank(view: View, item: Item, query: []const u8) ?u2 {
    if (view.catalogueEntry(item)) |entry| if (std.ascii.eqlIgnoreCase(entry.code, query)) return 0;
    const title = view.title(item);
    const name = view.name(item);
    if (std.ascii.startsWithIgnoreCase(title, query) or std.ascii.startsWithIgnoreCase(name, query)) return 1;
    if (std.ascii.findIgnoreCase(title, query) != null or std.ascii.findIgnoreCase(name, query) != null) return 2;
    return null;
}

/// Finds apps by name or share code, among the catalogue and the apps folder. The best matches
/// come first, and otherwise the order of Browse, then Installed.
pub fn search(view: View, lists: *const Lists, query: []const u8, results: *[max_items]Item) usize {
    const wanted = std.mem.trim(u8, query, " ");
    if (wanted.len == 0) return 0;
    var count: usize = 0;
    for (0..3) |best| {
        for ([_][]const Item{ lists.of(.browse), lists.of(.installed) }, 0..) |items, list| {
            for (items) |item| {
                // Installed lists the catalogue's apps again; only the others are new.
                if (list == 1 and item.entry != null) continue;
                const found = rank(view, item, wanted) orelse continue;
                if (found != best) continue;
                results[count] = item;
                count += 1;
            }
        }
    }
    return count;
}

const test_index =
    \\qubix-store 1
    \\app field-notes
    \\title = Field Notes
    \\version = 1.0.0
    \\size = 10
    \\code = N42
    \\package = a.tar
    \\sha256 = 0000000000000000000000000000000000000000000000000000000000000000
    \\app pocket-timer
    \\title = Pocket Timer
    \\version = 1.1.0
    \\size = 10
    \\code = P08
    \\package = b.tar
    \\sha256 = 0000000000000000000000000000000000000000000000000000000000000000
    \\app notes-sync
    \\title = Sync
    \\version = 2.0
    \\size = 10
    \\code = S01
    \\package = c.tar
    \\sha256 = 0000000000000000000000000000000000000000000000000000000000000000
;

fn testInstalled(apps: []const [2][]const u8) Installed {
    var installed: Installed = .{};
    for (apps) |app| {
        installed.apps[installed.count] = .{ .name = .init(app[0]), .version = .init(app[1]) };
        installed.count += 1;
    }
    return installed;
}

test "the lists and the count of updates agree with the apps folder" {
    const catalogue = try Catalogue.parse(test_index);
    const installed = testInstalled(&.{ .{ "christmas-tree", "" }, .{ "pocket-timer", "1.0.0" }, .{ "notes-sync", "2.0.0" } });
    const view: View = .{ .catalogue = &catalogue, .installed = &installed };
    const lists: Lists = .build(view);
    try std.testing.expectEqual(3, lists.of(.browse).len);
    try std.testing.expectEqual(3, lists.of(.installed).len);
    try std.testing.expectEqualStrings("christmas-tree", view.name(lists.of(.installed)[2]));
    try std.testing.expectEqual(1, lists.of(.updates).len);
    try std.testing.expectEqualStrings("Pocket Timer", view.title(lists.of(.updates)[0]));
    try std.testing.expectEqual(Status.install, view.status(lists.of(.browse)[0]));
    try std.testing.expectEqual(Status.installed, view.status(lists.of(.browse)[2]));
    try std.testing.expectEqual(Status.installed, view.status(lists.of(.installed)[2]));
}

test "search finds a share code first, then names that start with the query" {
    const catalogue = try Catalogue.parse(test_index);
    const installed = testInstalled(&.{.{ "christmas-tree", "" }});
    const view: View = .{ .catalogue = &catalogue, .installed = &installed };
    const lists: Lists = .build(view);
    var results: [max_items]Item = undefined;
    try std.testing.expectEqual(1, search(view, &lists, "n42", &results));
    try std.testing.expectEqualStrings("Field Notes", view.title(results[0]));
    // "notes-sync" starts with it, "Field Notes" only has it.
    try std.testing.expectEqual(2, search(view, &lists, "notes", &results));
    try std.testing.expectEqualStrings("Sync", view.title(results[0]));
    try std.testing.expectEqual(1, search(view, &lists, "TREE", &results));
    try std.testing.expectEqualStrings("christmas-tree", view.name(results[0]));
    try std.testing.expectEqual(0, search(view, &lists, "zzz", &results));
    try std.testing.expectEqual(0, search(view, &lists, "  ", &results));
}
