//! Skeleton: grey bars in the shape of the content, while it loads.

const kit = @import("kit");
const Demo = @import("../demo.zig").Demo;
const Reply = @import("../demo.zig").Reply;
const control = @import("../control.zig");

const files = [_][]const u8{ "notes.txt", "photo.jpg", "track.mp3" };
const size = "2 KB";
/// How long the bars guess the names are, in characters, so that they look like names.
const guesses = [_]usize{ 15, 12, 10 };

const Skeleton = struct {
    control: control.Control(enum { normal, no_results, disabled }) = .{},
    loaded: bool = false,

    /// The guide picked another state.
    pub fn stateChanged(self: *Skeleton) void {
        self.loaded = false;
    }

    pub fn handleKey(self: *Skeleton, event: kit.KeyEvent) Reply {
        if (self.control.handleKey(event)) |reply| return reply;
        if (!event.is(.enter) or self.control.refused()) return .stay;
        self.loaded = !self.loaded;
        self.control.result = if (self.loaded) "Loaded" else "Loading";
        return .stay;
    }

    /// The same rows loading and loaded, so nothing jumps when the content arrives.
    fn rows(self: *const Skeleton, ui: *kit.Ui) *kit.ui.Element {
        const column = ui.column().fillWidth().gap(.medium);
        for (files, guesses) |name, guess| _ = column.child(ui.row().children(.{
            if (self.loaded) ui.text(name).color(.name) else ui.skeleton(guess),
            ui.spacer(),
            if (self.loaded) ui.text(size) else ui.skeleton(size.len),
        }));
        return column;
    }

    pub fn view(self: *const Skeleton, ui: *kit.Ui) void {
        const empty = self.loaded and self.control.state() == .no_results;
        const content = if (empty) ui.emptyState("This folder is empty.", .{}) else self.rows(ui);
        self.control.view(ui, &.{.{ .key = "Ent", .action = "Load" }}, content.disabled(self.control.disabled()));
    }
};

pub const demo = Demo.of(Skeleton, .{
    .info = .{
        .name = "Skeleton",
        .category = .feedback,
        .kind = .component,
        .api = &.{ "ui.skeleton", "ui.emptyState" },
        .terms = &.{ "loading", "placeholder", "shimmer", "empty" },
        .use = "Show rows that are on their way, such as a folder being read.",
        .keys = "Enter loads or unloads.",
        .result = "Rows keep their places when content arrives. Empty says so.",
    },
    .file = "skeleton",
});
