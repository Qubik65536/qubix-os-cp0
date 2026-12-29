//! The apps that Home and Search show: those that come with the system, then the installed ones, of
//! Qubix and official.

const std = @import("std");
const kit = @import("kit");
const seasons = @import("season.zig");

/// The kinds of the apps that come with the system. Each has a page of its own on Home, in this
/// order. The page of the last kind also comes after those of the installed apps, and takes no other app.
pub const Kind = enum { system, hardware, media, tools, code, games, arcade, last };

/// Starts the id of an official app. No other app may have a name that starts like this.
pub const official_prefix = "official:";

/// How an icon shows: `selected` lies on the colour of a filled selection.
pub const IconLook = enum { normal, selected, disabled };

/// A picture in the place of an icon, for the Ui to draw.
const IconPicture = struct {
    picture: *const kit.picture.Picture,
    surface: kit.picture.Surface,

    /// The picture is larger than the place, and reaches over it equally on every side.
    fn paint(self: IconPicture, canvas: *kit.Canvas, rect: kit.Rect, theme: *const kit.Theme) void {
        const over = @divTrunc(kit.picture.size - rect.w, 2);
        self.picture.draw(canvas, rect.x - over, rect.y - over, .on(theme, self.surface));
    }
};
const icon_size = 24;

pub const App = struct {
    /// What an official app is known by in home.conf, as a favourite and in the tour: its name may
    /// be the same as another's. Any other app has none, and is known by its name.
    id: []const u8 = "",
    icon: kit.Icon = .apps,
    /// An installed app brings its own icon.
    bitmap: ?kit.IconBitmap = null,
    /// An official app brings a picture. It lasts as long as the list of apps (see installed.zig).
    picture: ?*const kit.picture.Picture = null,
    /// The name of its folder, or what the maker of an official app calls it. See title.
    name: []const u8,
    /// The title in the app.conf of an installed app, if it has one.
    own_title: []const u8 = "",
    /// Null for an app that was installed.
    kind: ?Kind = null,
    /// When Home shows an app for a time of the year. It is on the last page then.
    season: ?seasons.Season = null,
    /// The program that the app runs. One that comes with the system is a placeholder until its
    /// program exists.
    program: ?[]const u8 = null,
    /// What the program gets: see kit.Program. Only official apps have these.
    argument: ?[]const u8 = null,
    arguments: []const []const u8 = &.{},
    folder: ?[]const u8 = null,
    foreign: bool = false,
    /// It keeps running when it leaves the front, such as GPS while it records. Others are
    /// paused. An installed app asks for it with `background = yes` in its app.conf.
    background: bool = false,
    /// It gets the volume keys while it is in front: see kit.Program. No installed app does.
    takes_volume: bool = false,
    /// The screen timeout doesn't count while it is in front. An installed app asks for it with
    /// `keep-screen-on = yes` in its app.conf.
    keeps_screen_on: bool = false,

    pub fn isOfficial(self: *const App) bool {
        return self.id.len > 0;
    }

    /// What tells the app from every other one.
    pub fn key(self: *const App) []const u8 {
        return if (self.isOfficial()) self.id else self.name;
    }

    /// The name as the screens show it: "Bank Shot" for bank-shot. It may lie in the buffer.
    pub fn title(self: *const App, buffer: *[max_name]u8) []const u8 {
        if (self.isOfficial()) return self.name;
        return if (self.own_title.len > 0) self.own_title else kit.appTitle(self.name, buffer);
    }

    /// What opening the app runs.
    pub fn launch(self: *const App) ?kit.Program {
        return .{
            .path = self.program orelse return null,
            .argument = self.argument,
            .arguments = self.arguments,
            .folder = self.folder,
            .name = if (self.isOfficial()) self.id else null,
            .foreign = self.foreign,
            .background = self.background,
            .takes_volume = self.takes_volume,
            .keeps_screen_on = self.keeps_screen_on,
        };
    }

    /// A tile of Home. A long name is cut, or `moved` pixels further to the left.
    pub fn drawTile(self: *const App, canvas: *kit.Canvas, theme: *const kit.Theme, rect: kit.Rect, is_selected: bool, moved: i32) void {
        var buffer: [max_name]u8 = undefined;
        const bitmap = self.bitmap orelse self.icon.bitmap();
        const shown: kit.widgets.TileIcon = if (self.picture) |picture| .{ .picture = picture } else .{ .bitmap = &bitmap };
        kit.widgets.drawTileWith(canvas, theme, rect, shown, self.title(&buffer), is_selected, moved);
    }

    /// The icon as an element. A picture takes the same room, so that names stay in line.
    pub fn iconOn(self: *const App, b: kit.Builder, surface: kit.picture.Surface) kit.Element {
        if (self.picture) |picture| return b.paint(IconPicture{ .picture = picture, .surface = surface }, IconPicture.paint).size(icon_size, icon_size);
        const bitmap = self.bitmap orelse return b.icon(self.icon);
        return if (b.keep(bitmap)) |kept| b.bitmap(kept) else b.box();
    }

    /// Its icon alone at a place, for a screen that draws its own rows.
    pub fn drawIcon(self: *const App, canvas: *kit.Canvas, theme: *const kit.Theme, x: i32, y: i32, look: IconLook) void {
        if (self.picture) |picture| {
            const over = @divTrunc(kit.picture.size - icon_size, 2);
            return picture.draw(canvas, x - over, y - over, switch (look) {
                .normal => .on(theme, .tile),
                .selected => .on(theme, .selected),
                .disabled => .over(theme.tile, theme.disabled, theme.disabled),
            });
        }
        const bitmap = self.bitmap orelse self.icon.bitmap();
        bitmap.draw(canvas, x, y, switch (look) {
            .normal => theme.icon,
            .selected => theme.text_on_main,
            .disabled => theme.disabled,
        });
    }
};

/// The apps that come with the system, in the order Home starts with. An app whose program
/// qubix-<name> lies beside the system runs; the others are placeholders until they exist.
pub const bundled = [_]App{
    .{ .kind = .system, .icon = .settings, .name = "settings" },
    // A copy of a large file goes on.
    .{ .kind = .system, .icon = .files, .name = "files", .background = true },
    // Running jobs go on.
    .{ .kind = .system, .icon = .terminal, .name = "terminal", .background = true },
    .{ .kind = .system, .icon = .network, .name = "network" },
    .{ .kind = .system, .icon = .ssh, .name = "ssh" },
    .{ .kind = .system, .icon = .tailscale, .name = "tailscale" },

    // Its volume keys are for the connected computer. Paused, it couldn't let go of the keys
    // there.
    .{ .kind = .hardware, .icon = .keyboard, .name = "keyboard", .takes_volume = true, .background = true },
    // GPS keeps recording, and Messages keeps receiving.
    .{ .kind = .hardware, .icon = .gps, .name = "gps", .background = true },
    .{ .kind = .hardware, .icon = .messages, .name = "messages", .background = true },
    .{ .kind = .hardware, .icon = .listener, .name = "listener" },
    .{ .kind = .hardware, .icon = .nfc, .name = "nfc" },
    .{ .kind = .hardware, .icon = .infrared, .name = "infrared" },

    // Music and the tracker keep playing, and the recorder keeps recording.
    .{ .kind = .media, .icon = .music, .name = "music", .background = true },
    // It lets go of the camera out of the front, and finishes a photo. Paused, it couldn't.
    .{ .kind = .media, .icon = .camera, .name = "camera", .background = true, .keeps_screen_on = true },
    .{ .kind = .media, .icon = .recorder, .name = "recorder", .background = true },
    .{ .kind = .media, .icon = .scope, .name = "scope" },
    .{ .kind = .media, .icon = .tracker, .name = "tracker", .background = true },

    .{ .kind = .tools, .icon = .store, .name = "store" },
    .{ .kind = .tools, .icon = .calculator, .name = "calculator" },
    .{ .kind = .tools, .icon = .satellites, .name = "satellites" },
    // It lets go of the USB receiver out of the front. Paused, it couldn't.
    .{ .kind = .tools, .icon = .aircraft, .name = "aircraft", .background = true },
    // It plays on.
    .{ .kind = .tools, .icon = .radio, .name = "radio", .background = true },

    .{ .kind = .code, .icon = .editor, .name = "editor" },
    .{ .kind = .code, .icon = .python, .name = "python" },
    .{ .kind = .code, .icon = .ocaml, .name = "ocaml" },
    .{ .kind = .code, .icon = .rust, .name = "rust" },
    .{ .kind = .code, .icon = .go, .name = "go" },

    .{ .kind = .games, .icon = .trace, .name = "trace" },
    .{ .kind = .games, .icon = .bank_shot, .name = "bank-shot" },
    .{ .kind = .games, .icon = .key_lab, .name = "key-lab" },
};

/// The apps that not every build has, as most of them need Rust. They show only where their program is.
pub const optional = [_]App{
    .{ .kind = .games, .name = "snake", .bitmap = iconOf(@embedFile("snake-icon")) },
    // It ends a game for two when it leaves the front. Paused at once, the program that has the radio for it couldn't turn the radio off.
    .{ .kind = .games, .name = "tank-battle", .bitmap = iconOf(@embedFile("tank-battle-icon")), .background = true },
    .{ .kind = .games, .name = "road-fighter", .bitmap = iconOf(@embedFile("road-fighter-icon")) },
    // The page of games is full, so the fast ones for high scores have the next one.
    .{ .kind = .arcade, .name = "starwave", .bitmap = iconOf(@embedFile("starwave-icon")) },
    .{ .kind = .arcade, .name = "brickfall", .bitmap = iconOf(@embedFile("brickfall-icon")) },
    .{ .kind = .arcade, .name = "apex", .bitmap = iconOf(@embedFile("apex-icon")) },
    .{ .kind = .arcade, .name = "gridlock", .bitmap = iconOf(@embedFile("gridlock-icon")) },
    .{ .kind = .arcade, .name = "overclock", .bitmap = iconOf(@embedFile("overclock-icon")) },
    .{ .kind = .last, .name = "catalogue", .bitmap = iconOf(@embedFile("catalogue-icon")) },
    .{ .kind = .last, .season = seasons.christmas, .name = "christmas-tree", .bitmap = iconOf(@embedFile("christmas-tree-icon")) },
    .{ .kind = .last, .season = seasons.new_year, .name = "firework", .bitmap = iconOf(@embedFile("firework-icon")) },
};
const optional_count = 11;

/// The names of the two programs of the system that aren't apps.
const helpers = [_][]const u8{ "system", "pinyin" };

/// Whether the system uses this name itself, also when a build has no program for it. No installed app shows under such a name.
pub fn isTaken(name: []const u8) bool {
    for (bundled ++ optional) |app| if (std.mem.eql(u8, app.name, name)) return true;
    for (helpers) |helper| if (std.mem.eql(u8, helper, name)) return true;
    return false;
}

fn iconOf(comptime text: []const u8) kit.IconBitmap {
    // The limit counts all icons of the list together.
    @setEvalBranchQuota(100_000);
    return kit.IconBitmap.parse(text) catch unreachable;
}

pub const per_page = 6;
/// Home and Search show this many installed apps. The Store and ./qubix install no more, so they have the same number.
pub const max_installed = 96;
pub const max_apps = bundled.len + optional_count + max_installed;
/// The longest name of an app in bytes. More of an installed app's name is left out.
pub const max_name = 64;
/// The longest id of an official app in bytes. One with a longer file name isn't shown.
pub const max_id = 128;

test "each kind of app fits the page it starts on" {
    for (std.enums.values(Kind)) |kind| {
        var count: usize = 0;
        for (bundled ++ optional) |app| {
            // An app with a season is on the last page.
            try std.testing.expect(app.season == null or app.kind == .last);
            if (app.kind == kind) count += 1;
        }
        try std.testing.expect(count > 0 and count <= per_page);
    }
    try std.testing.expectEqual(optional_count, optional.len);
}

test "an app shows its own title or one made from its name, and an official app the name it has" {
    var buffer: [max_name]u8 = undefined;
    for ([_]struct { App, []const u8 }{
        .{ .{ .name = "bank-shot" }, "Bank Shot" },
        .{ .{ .name = "gps" }, "GPS" },
        .{ .{ .name = "pet", .own_title = "My Pet" }, "My Pet" },
        .{ .{ .id = "official:dice", .name = "dice-cup" }, "dice-cup" },
    }) |case| {
        try std.testing.expectEqualStrings(case[1], case[0].title(&buffer));
        // The title is only for the screens.
        try std.testing.expectEqualStrings(if (case[0].isOfficial()) case[0].id else case[0].name, case[0].key());
    }
}

test "only keyboard gets the volume keys" {
    for (bundled ++ optional) |app| {
        const runs: App = .{ .name = app.name, .program = "/bin/app", .takes_volume = app.takes_volume };
        try std.testing.expectEqual(std.mem.eql(u8, app.name, "keyboard"), runs.launch().?.takes_volume);
    }
}
