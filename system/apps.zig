//! The apps that Home and Search show: the built-in groups, then the installed apps.

const kit = @import("kit");

pub const App = struct {
    icon: kit.Icon = .apps,
    /// An installed app brings its own icon.
    bitmap: ?kit.IconBitmap = null,
    name: []const u8,
    /// The program of an installed app. The built-in apps aren't programs yet.
    program: ?[]const u8 = null,

    pub fn drawTile(self: *const App, canvas: *kit.Canvas, theme: *const kit.Theme, rect: kit.Rect, is_selected: bool) void {
        if (self.bitmap) |*bitmap| return kit.widgets.drawTileWith(canvas, theme, rect, bitmap, self.name, is_selected);
        kit.widgets.drawTile(canvas, theme, rect, self.icon, self.name, is_selected);
    }

    pub fn drawListItem(self: *const App, canvas: *kit.Canvas, theme: *const kit.Theme, rect: kit.Rect, is_selected: bool) void {
        const bitmap = self.bitmap orelse self.icon.bitmap();
        kit.widgets.drawListItemWith(canvas, theme, rect, &bitmap, self.name, is_selected);
    }
};

/// Home's pages, one for each group of apps.
pub const Pages = []const []const App;

/// The built-in groups. An app whose program qubix-<name> lies beside the system runs; the
/// others are placeholders until they exist.
pub const built_in = [_][]const App{
    &.{
        .{ .icon = .settings, .name = "settings" },
        .{ .icon = .files, .name = "files" },
        .{ .icon = .terminal, .name = "terminal" },
        .{ .icon = .network, .name = "network" },
        .{ .icon = .ssh, .name = "ssh" },
        .{ .icon = .keyboard, .name = "keyboard" },
    },
    &.{
        .{ .icon = .gps, .name = "gps" },
        .{ .icon = .messages, .name = "messages" },
        .{ .icon = .listener, .name = "listener" },
        .{ .icon = .nfc, .name = "nfc" },
        .{ .icon = .calculator, .name = "calculator" },
        .{ .icon = .editor, .name = "editor" },
    },
    &.{
        .{ .icon = .tailscale, .name = "tailscale" },
        .{ .icon = .python, .name = "python" },
        .{ .icon = .ocaml, .name = "ocaml" },
        .{ .icon = .rust, .name = "rust" },
        .{ .icon = .infrared, .name = "infrared" },
        .{ .icon = .store, .name = "store" },
    },
    &.{
        .{ .icon = .recorder, .name = "recorder" },
        .{ .icon = .scope, .name = "scope" },
        .{ .icon = .tracker, .name = "tracker" },
        .{ .icon = .camera, .name = "camera" },
    },
    &.{
        .{ .icon = .trace, .name = "trace" },
        .{ .icon = .bank_shot, .name = "bank-shot" },
        .{ .icon = .key_lab, .name = "key-lab" },
    },
};

pub const per_page = 6;
/// Home shows this many installed apps, on five pages of their own.
pub const max_installed = 30;
pub const max_pages = built_in.len + max_installed / per_page;
pub const built_in_count = count: {
    var total: usize = 0;
    for (built_in) |group| total += group.len;
    break :count total;
};
pub const max_apps = count: {
    var total: usize = max_installed;
    for (built_in) |group| total += group.len;
    break :count total;
};
