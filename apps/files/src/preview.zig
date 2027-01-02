//! A picture of the folder on the whole screen, and the way to the next one. The kit reads the picture beside the screen, scaled to fit it.
//! Which files are pictures is found out by their first bytes, a few files at a time, so that a folder of thousands stops no key.

const std = @import("std");
const kit = @import("kit");
const listing = @import("listing.zig");
const paths = @import("paths.zig");

const Listing = listing.Listing;

/// A short wait shows nothing but the background, as words that flash would only disturb.
const quiet_ms = 200;
/// How many files one tick looks into.
const files_per_tick = 16;

/// As large as the content area. Too large for the stack, and one is enough: it takes memory only after a picture was opened.
var reader: kit.PictureReader(kit.widgets.content.w, kit.widgets.content.h) = undefined;
var is_reader_ready = false;

/// A search for the next or the previous picture, which goes around at the end of the folder.
const Search = struct { down: bool, at: usize, left: usize };

pub const Preview = struct {
    is_open: bool = false,
    search: ?Search = null,
    waited_ms: u32 = 0,

    /// Shows a picture at a whole path, in place of the one before.
    pub fn open(self: *Preview, io: std.Io, path: []const u8) void {
        if (!is_reader_ready) reader.init(io);
        is_reader_ready = true;
        self.* = .{ .is_open = true };
        reader.open(path);
    }

    pub fn close(self: *Preview) void {
        if (self.is_open) reader.clear();
        self.* = .{};
    }

    /// Before the app ends.
    pub fn end(self: *Preview) void {
        self.* = .{};
        if (is_reader_ready) reader.close();
    }

    /// Starts to look for the next or the previous picture. A key that is held goes on with the search that runs.
    pub fn look(self: *Preview, entries: *const Listing, selected: usize, down: bool) void {
        if (self.search) |search| if (search.down == down) return;
        self.search = .{ .down = down, .at = selected, .left = entries.count -| 1 };
    }

    pub const Found = union(enum) { nothing_yet, none, entry: usize };

    /// Looks into the next few files of the folder.
    pub fn lookFurther(self: *Preview, io: std.Io, folder: []const u8, entries: *const Listing) Found {
        const search = if (self.search) |*running| running else return .nothing_yet;
        var opened: usize = 0;
        while (opened < files_per_tick) {
            if (search.left == 0) {
                self.search = null;
                return .none;
            }
            search.left -= 1;
            search.at = if (search.down) (search.at + 1) % entries.count else (search.at + entries.count - 1) % entries.count;
            const entry = entries.entries[search.at];
            if (entry.kind != .file or !entry.readable) continue;
            opened += 1;
            if (!isPicture(io, folder, entries.name(search.at))) continue;
            const at = search.at;
            self.search = null;
            return .{ .entry = at };
        }
        return .nothing_yet;
    }

    /// How often to call `tick`, in milliseconds, or null while nothing is read.
    pub fn interval(self: *const Preview) ?u32 {
        if (self.search != null) return 10;
        return if (is_reader_ready and reader.isBusy()) 20 else null;
    }

    pub fn tick(self: *Preview, elapsed_ms: u32) void {
        if (!is_reader_ready or !reader.isBusy()) return;
        self.waited_ms +|= elapsed_ms;
        _ = reader.poll();
    }

    pub fn state(_: *const Preview) kit.picture_reader.State {
        return reader.state;
    }

    fn drawPicture(_: *const Preview, canvas: *kit.Canvas, place: kit.Rect, theme: *const kit.Theme) void {
        reader.draw(canvas, place, theme.background);
    }

    /// The picture from edge to edge between the bars, as far as it is there.
    pub fn view(self: *const Preview, ui: *kit.Ui) void {
        if (reader.state == .failed) return ui.add(ui.emptyState(reader.problem(), .{}));
        if (reader.size() == null and self.waited_ms >= quiet_ms) return ui.add(ui.emptyState("Reading the Picture", .{}));
        _ = ui.root().padding(.none);
        ui.add(ui.paint(self, drawPicture).grow().fillWidth());
    }
};

/// Whether an entry of a folder is a picture, by its first bytes.
pub fn isPicture(io: std.Io, folder: []const u8, name: []const u8) bool {
    var path: [paths.max_path]u8 = undefined;
    @memcpy(path[0..folder.len], folder);
    const length = paths.join(&path, folder.len, name) orelse return false;
    return kit.picture_reader.kindOfFile(io, .cwd(), path[0..length]) != null;
}
