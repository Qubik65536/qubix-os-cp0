//! Snapshot tests: renders screens and compares them with saved images.
//!
//!     zig build test        compares; a screen that differs is saved in zig-out/snapshots
//!     zig build snapshots   accepts the new images after a wanted change
//!
//! The images in system/snapshots are at scale 1, exactly what the device shows. Those that
//! the documents use are also rendered at scale 4 into docs/pictures.
//!
//! Look at every new image before you accept it.

const std = @import("std");
const kit = @import("kit");
const apps = @import("apps.zig");
const Calculator = @import("calculator").Calculator;
const Network = @import("network").Network;
const gps_screen = @import("gps");
const Settings = @import("settings").Settings;
const Files = @import("files").Files;
const Editor = @import("editor").Editor;
const Terminal = @import("terminal").Terminal;
const tailscale_screen = @import("tailscale");
const messages_screen = @import("messages");
const ssh_screen = @import("ssh");
const languages = @import("languages");
const keyboard_screen = @import("keyboard");
const nfc_screen = @import("nfc");
const listener_screen = @import("listener");
const Trace = @import("trace").Trace;
const BankShot = @import("bank-shot").BankShot;
const KeyLab = @import("key-lab").KeyLab;
const Tracker = @import("tracker").Tracker;
const Infrared = @import("infrared").Infrared;
const Camera = @import("camera").Camera;
const Recorder = @import("recorder").Recorder;
const scope_screen = @import("scope");
const music_screen = @import("music");
const satellites_screen = @import("satellites");
const aircraft_screen = @import("aircraft");
const radio_screen = @import("radio");
const Store = @import("store").Store;
const Layout = @import("layout.zig").Layout;
const Power = @import("power.zig").Power;
const Removing = @import("removing.zig").Removing;
const System = @import("system.zig").System;
const Walkthrough = @import("walkthrough.zig").Walkthrough;
const setups = @import("setup.zig");
const wifi = @import("wifi.zig");

const differing = "zig-out/snapshots";

const Output = struct { folder: []const u8, scale: usize, for_documents: bool = false };
const outputs = [_]Output{
    .{ .folder = "system/snapshots", .scale = 1 },
    .{ .folder = "docs/pictures", .scale = 4, .for_documents = true },
};

comptime {
    for (outputs) |output| if (output.scale > kit.max_scale) @compileError("The pictures need a kit with -Dmax-scale=4. build.zig gives it to them.");
}

const Snapshot = struct {
    name: []const u8,
    /// The events that lead to this screen, in the text protocol. "wait 600" lets time pass.
    events: []const u8,
    subject: enum { system, colors, calculator, network, gps, settings, files, editor, terminal, terminal_wide, switcher } = .system,
    /// The apps on Home: those that come with the system, also with three installed ones, with
    /// official ones after those, or with as many as Home shows. Or with official ones that were
    /// there before Qubix and are only in All Apps.
    apps: enum { bundled, installed, official, many, before } = .bundled,
    /// The date that Home takes the seasonal apps from.
    season: ?[]const u8 = null,
    /// The app that has just ended with an error, by its key.
    failed: ?[]const u8 = null,
    /// The walkthrough as the system starts: on a first launch, or with the tour's offer.
    /// Fresh with Linux failing: no networks, no connection, no restart.
    walkthrough: enum { none, first_launch, offer, fresh_image, fresh_image_failing } = .none,
    /// An example of the tour, begun before the events.
    example: ?u8 = null,
    /// Tide Table was removed, and Dice Cup can be. The screen that shows for it.
    power: enum { none, menu, turning_off, taking_longer } = .none,
    removing: enum { none, offered, listed, question, copying, password, failed, copy_menu, copy_question } = .none,
    in_documents: bool = true,
    /// The help over the screen, scrolled down this many rows.
    help: ?usize = null,
    /// A screen that the app puts in a state of its own, instead of the subject.
    picture: ?Picture = null,
};

/// Screens of apps that need samples or time to reach: each app puts itself in the state.
const Picture = enum {
    network_channels,
    tailscale,
    tailscale_details,
    tailscale_switch,
    messages,
    messages_radio,
    messages_incoming,
    messages_listening,
    messages_no_codec,
    messages_channels,
    messages_add_channel,
    messages_region,
    messages_audio,
    messages_public,
    messages_public_empty,
    messages_sub_ghz,
    messages_name,
    ssh,
    python,
    ocaml,
    rust,
    keyboard,
    keyboard_usb,
    keyboard_password,
    keyboard_pairing,
    keyboard_question,
    keyboard_classic,
    keyboard_connecting,
    keyboard_forget,
    keyboard_type,
    keyboard_slides,
    keyboard_modes,
    keyboard_mouse,
    keyboard_media,
    keyboard_macros,
    keyboard_form,
    keyboard_shortcut,
    nfc,
    nfc_password,
    nfc_share,
    nfc_records,
    nfc_share_all,
    nfc_other_data,
    nfc_music,
    nfc_write,
    nfc_tap,
    nfc_note,
    nfc_link,
    nfc_open,
    nfc_open_long,
    nfc_contact,
    nfc_pin,
    nfc_nothing,
    nfc_new,
    nfc_custom,
    nfc_edit,
    nfc_edited,
    nfc_overwrite,
    listener,
    listener_scope,
    listener_bursts,
    trace,
    bank_shot,
    key_lab,
    terminal_finished,
    terminal_fish,
    terminal_pinyin,
    terminal_scroll,
    editor_replace,
    editor_sentence,
    pinyin_notice,
    files_picture,
    files_rename,
    files_paste,
    files_copying,
    tracker,
    infrared,
    infrared_rename,
    infrared_more,
    infrared_learn,
    infrared_edit,
    infrared_delete,
    camera,
    gallery,
    recorder,
    timed_notes,
    scope_tuner,
    scope_wave,
    scope_spectrum,
    music_cassette,
    music_record,
    music_minimal,
    music_paused,
    music_remote_cassette,
    music_remote_record,
    music_remote_minimal,
    music_long_cassette,
    music_long_record,
    music_long_minimal,
    music_songs,
    music_sources,
    music_visible,
    music_question,
    music_empty,
    music_no_cover,
    satellites_list,
    satellites_sky,
    satellites_radio,
    satellites_data,
    satellites_place,
    aircraft_radar,
    aircraft_list,
    aircraft_details,
    aircraft_missing,
    radio_fm,
    radio_narrow,
    radio_stations,
    radio_typing,
    radio_missing,
    store,
    store_details,
    store_official,
    store_official_groups,
    store_password,
    store_password_shown,
    store_password_wrong,
    python_prompt,
    python_output,
    python_output_failed,
    go,
    go_missing,
    go_prompt,
};

const device = "clock 14:07\ndate 2026-12-18\nuptime 192\nbattery 82\nwifi 3\n";
const lock = "key down tab\nwait 3000\nkey up tab\n";
const scrambled = "wait 6240\n";
const second_page = "key down right\nkey down right\nkey down right\n";
/// A tap of Tab: the walkthrough acts on its release.
const tab = "key down tab\nkey up tab\n";
/// The events that type text, without Enter.
fn keys(comptime text: []const u8) []const u8 {
    comptime var events: []const u8 = "";
    inline for (text) |character| events = events ++ (if (character == ' ') "key down space\n" else "key down " ++ [_]u8{character} ++ "\n");
    return events;
}
/// OS setup up to the account, with Paris and the sample name.
const setup_to_account = keys("par") ++ tab ++ "key down enter\nkey down enter\n" ++ tab ++ "key down enter\nkey down enter\n";
/// OS setup up to the connection.
const setup_to_network = setup_to_account ++ keys("sampleuser") ++ tab ++ keys("secret1") ++ tab ++ keys("secret1") ++ tab ++
    "key down enter\n";
/// OS setup up to review: offline, with the clock set by hand.
const setup_to_review = setup_to_network ++ "key down x\nkey down x\nkey down enter\n" ++ tab ++ keys("2026-12-19") ++ tab ++ keys("12:00") ++ tab ++
    "key down enter\nkey down c\n" ++ tab ++ "key down enter\n";
/// Takes the tour that Home offers and skips its lessons, up to what the first example is about.
const accept_tour = "key down enter\nkey down 0\n";
/// The same, with the first example begun.
const take_tour = accept_tour ++ "key down enter\n";
/// The tour's lessons up to the Pinyin one, done with the keys as the device sends them.
const tour_lessons = "key down enter\n" ++ "key down shift+a\n" ++ typed("b") ++ "key down shift+a\nkey down shift+b\nkey down shift+c\nkey down enter\n" ++
    typed("a") ++ "key down shift+h\n" ++ drafted("i ") ++ "key down shift+q\n" ++ drafted("ubix") ++ "key down sym+!\nkey down enter\n" ++
    "key down c\nkey down space\nkey down enter\nkey down f\nkey down down\nkey down enter\n";
/// From page one to the page of games, to the one of fast games after it, to the second installed app after that, and to the last page.
const game_page = repeated(second_page, 5);
const arcade_page = repeated(second_page, 6);
const installed_page = repeated(second_page, 7) ++ "key down right\n";
const last_page = "key down l\n";
/// The menu of the selected tile, with an entry further down chosen.
const menu_hide = tab ++ "key down x\nkey down x\nkey down enter\n";

/// Lets that many seconds pass, one at a time.
fn seconds(comptime count: usize) []const u8 {
    comptime var events: []const u8 = "";
    inline for (0..count) |_| events = events ++ "wait 1000\n";
    return events;
}

fn repeated(comptime events: []const u8, comptime count: usize) []const u8 {
    comptime var all: []const u8 = "";
    inline for (0..count) |_| all = all ++ events;
    return all;
}

/// Typed into Calculator, a line at a time.
const calculator_lines = typed("square(x) = x^2") ++ typed("0xFF & 0x0F") ++ typed("32 MiB to KiB") ++ typed("sqrt(-4)");
/// A plot of the function, traced to x = 2.
const calculator_graph = typed("plot(square(x))") ++ repeated("key down c\n", 10);

/// The events that type a line, without Enter.
fn drafted(comptime line: []const u8) []const u8 {
    comptime var events: []const u8 = "";
    inline for (line) |character| events = events ++ (if (character == ' ') "key down space\n" else "key down " ++ [_]u8{character} ++ "\n");
    return events;
}

/// The events that type a line and press Enter.
fn typed(comptime line: []const u8) []const u8 {
    return drafted(line) ++ "key down enter\n";
}

const built = apps.bundled ++ apps.optional;
const with_installed = built ++ [_]apps.App{
    .{ .icon = .files, .name = "field-notes" },
    .{ .icon = .apps, .name = "moon-phase-calendar" },
    .{ .icon = .tools, .name = "pixel-pet" },
};
/// The pictures of the invented official apps. main draws them, writes each as a PNG file in memory
/// and reads it as the system does. The colours are the pictures' own, as in any app's file.
const drawings = struct {
    const side = 80;
    const Pixel = [4]u8;
    const clear: Pixel = .{ 0, 0, 0, 0 };

    fn isInCircle(x: i32, y: i32, middle_x: i32, middle_y: i32, radius: i32) bool {
        return (x - middle_x) * (x - middle_x) + (y - middle_y) * (y - middle_y) <= radius * radius;
    }

    fn isInBox(x: i32, y: i32, left: i32, top: i32, right: i32, bottom: i32) bool {
        return x >= left and x < right and y >= top and y < bottom;
    }

    /// A box with round corners.
    fn isInCard(x: i32, y: i32, left: i32, top: i32, right: i32, bottom: i32, radius: i32) bool {
        const nearest_x = std.math.clamp(x, left + radius, right - radius);
        const nearest_y = std.math.clamp(y, top + radius, bottom - radius);
        return isInCircle(x, y, nearest_x, nearest_y, radius);
    }

    /// A red die that shows five.
    fn dice(x: i32, y: i32) Pixel {
        if (!isInCard(x, y, 6, 6, 74, 74, 14)) return clear;
        for ([_][2]i32{ .{ 23, 23 }, .{ 57, 23 }, .{ 40, 40 }, .{ 23, 57 }, .{ 57, 57 } }) |dot| {
            if (isInCircle(x, y, dot[0], dot[1], 7)) return .{ 255, 240, 230, 255 };
        }
        return if (y > 66) .{ 110, 20, 30, 255 } else .{ 200, 40, 50, 255 };
    }

    /// A green radio with its aerial out.
    fn radio(x: i32, y: i32) Pixel {
        if (y < 28 and y >= 4 and @abs(x - (74 - y)) < 3) return .{ 190, 200, 200, 255 };
        if (!isInCard(x, y, 4, 28, 76, 74, 8)) return clear;
        if (isInCircle(x, y, 26, 51, 15)) return if (isInCircle(x, y, 26, 51, 6)) .{ 180, 220, 190, 255 } else .{ 20, 50, 40, 255 };
        if (isInBox(x, y, 48, 38, 70, 48)) return .{ 240, 230, 150, 255 };
        if (isInCircle(x, y, 53, 60, 5) or isInCircle(x, y, 66, 60, 5)) return .{ 20, 50, 40, 255 };
        return .{ 60, 140, 100, 255 };
    }

    /// Stars on a round piece of night sky.
    fn stars(x: i32, y: i32) Pixel {
        if (!isInCircle(x, y, 40, 40, 36)) return clear;
        for ([_][3]i32{ .{ 22, 34, 4 }, .{ 36, 22, 5 }, .{ 44, 42, 4 }, .{ 60, 36, 5 }, .{ 52, 60, 4 }, .{ 28, 56, 3 } }) |star| {
            const across = @as(i32, @intCast(@abs(x - star[0])));
            const down = @as(i32, @intCast(@abs(y - star[1])));
            if (across * down <= 3 and across + down <= star[2] * 2) return .{ 255, 250, 210, 255 };
        }
        return if (isInCircle(x, y, 40, 40, 32)) .{ 30, 35, 80, 255 } else .{ 90, 100, 170, 255 };
    }

    /// The sun over two waves. The nearer wave lets the farther one through.
    fn tide(x: i32, y: i32) Pixel {
        const swell = @divTrunc(@as(i32, @intCast(@abs(@mod(x, 26) - 13))) * @as(i32, @intCast(@abs(@mod(x, 26) - 13))), 18);
        if (y >= 56 - swell and y < 74) return .{ 30, 90, 170, 255 };
        if (y >= 44 - swell and y < 56) return .{ 90, 170, 230, 180 };
        return if (isInCircle(x, y, 40, 32, 20)) .{ 250, 200, 70, 255 } else clear;
    }

    var loader: kit.picture.Loader = .{};
    var pictures: [4]kit.picture.Picture = undefined;

    fn read() !void {
        var rows: [side * (side * 4 + 1)]u8 = undefined;
        var file: [rows.len + 256]u8 = undefined;
        for ([_]*const fn (i32, i32) Pixel{ dice, radio, stars, tide }, &pictures) |drawing, *picture| {
            for (0..side) |y| {
                const row = rows[y * (side * 4 + 1) ..][0 .. side * 4 + 1];
                row[0] = 0;
                for (0..side) |x| row[1 + x * 4 ..][0..4].* = drawing(@intCast(x), @intCast(y));
            }
            var writer: std.Io.Writer = .fixed(&file);
            try kit.png.writeStart(&writer, .{ .width = side, .height = side });
            try kit.png.writeStored(&writer, &rows);
            try kit.png.writeChunk(&writer, "IEND", "");
            picture.* = try loader.parse(writer.buffered());
        }
    }
};
/// Official apps with invented names, as their desktop entries give them.
const with_official = with_installed ++ [_]apps.App{
    .{ .id = "official:dice", .icon = .trace, .name = "Dice Cup", .picture = &drawings.pictures[0] },
    .{ .id = "official:radio", .icon = .tracker, .name = "Pocket Radio", .picture = &drawings.pictures[1] },
    .{ .id = "official:stars", .icon = .sensors, .name = "Star Chart", .picture = &drawings.pictures[2] },
    .{ .id = "official:tide", .icon = .recipes, .name = "Tide Table", .picture = &drawings.pictures[3] },
};
/// An official app that was removed, and has a copy.
const removed_apps = [_]apps.App{
    .{ .id = "official:tide", .icon = .recipes, .name = "Tide Table", .picture = &drawings.pictures[3] },
};
/// Official apps from before Qubix, one with the name of a built-in one.
const with_before = built ++ [_]apps.App{
    .{ .id = "official:lens", .icon = .camera, .name = "Camera" },
    .{ .id = "official:dice", .icon = .trace, .name = "Dice Cup", .picture = &drawings.pictures[0] },
    .{ .id = "official:radio", .icon = .tracker, .name = "Pocket Radio", .picture = &drawings.pictures[1] },
    .{ .id = "official:stars", .icon = .sensors, .name = "Star Chart", .picture = &drawings.pictures[2] },
};
/// All Apps, with Dice Cup selected.
const all_apps = "key down a\nkey down c\nkey down x\nkey down x\nkey down x\n";
/// As many installed apps as Home shows, with numbers for names.
const many_apps = many: {
    @setEvalBranchQuota(20_000);
    var list: [apps.max_installed]apps.App = undefined;
    for (&list, 1..) |*app, number| app.* = .{ .name = std.fmt.comptimePrint("app-{d:0>2}", .{number}) };
    break :many apps.bundled ++ list;
};

const snapshots = [_]Snapshot{
    .{ .name = "home", .events = device },
    .{ .name = "home-orange", .events = device ++ "theme orange\n", .in_documents = false },
    .{ .name = "home-second-page", .events = device ++ second_page },
    .{ .name = "home-second-page-orange", .events = device ++ "theme orange\n" ++ second_page },
    .{ .name = "placeholder", .events = device ++ "key down enter\n", .in_documents = false },
    .{ .name = "search", .events = device ++ "key down space\nkey down s\n" },
    .{ .name = "search-orange", .events = device ++ "theme orange\nkey down space\nkey down s\n", .in_documents = false },
    .{ .name = "search-nothing", .events = device ++ "key down space\nkey down j\n", .in_documents = false },
    .{ .name = "hold", .events = device ++ "key down c\nkey down esc\nwait 1800\n" },
    .{ .name = "hold-lock", .events = device ++ "theme orange\nkey down tab\nwait 2400\n", .in_documents = false },
    .{ .name = "volume", .events = device ++ "level volume 60\n" },
    .{ .name = "battery-low", .events = device ++ "battery 15\n" },
    .{ .name = "battery-warning", .events = device ++ "battery 4\n" },
    .{ .name = "battery-count", .events = device ++ "battery 3\n" },
    .{ .name = "battery-count-orange", .events = device ++ "theme orange\nbattery 3\n", .in_documents = false },
    .{ .name = "battery-warning-orange", .events = device ++ "theme orange\nbattery 4\n", .in_documents = false },
    .{ .name = "volume-muted", .events = device ++ "theme orange\nlevel muted 60\n", .in_documents = false },
    .{ .name = "lock-solved", .events = device ++ lock, .in_documents = false },
    .{ .name = "lock", .events = device ++ "cap lora\n" ++ lock ++ scrambled },
    .{ .name = "lock-turning", .events = device ++ "charging on\n" ++ lock ++ scrambled ++ "wait 1030\nkey down tab\n", .in_documents = false },
    .{ .name = "lock-orange", .events = device ++ "cap lora\ntheme orange\n" ++ lock ++ scrambled ++ "wait 1030\n" },
    .{ .name = "colours", .events = "", .subject = .colors },
    .{ .name = "colours-orange", .events = "theme orange\n", .subject = .colors },
    .{ .name = "full-battery", .events = "clock 00:00\nbattery 100\ncharging on\nwifi 0\n", .in_documents = false },
    .{ .name = "on-charger", .events = "clock 14:07\nbattery 97\nplugged on\nwifi 3\n", .in_documents = false },
    .{ .name = "battery-unknown", .events = "clock 14:07\nbattery unknown\nwifi 3\n", .in_documents = false },
    .{ .name = "home-games", .events = device ++ game_page },
    .{ .name = "home-arcade", .events = device ++ arcade_page },
    .{ .name = "home-last", .events = device ++ last_page, .apps = .installed },
    // The page before the first one is the last one.
    .{ .name = "home-seasonal", .events = device ++ last_page, .season = "2026-12-24" },
    .{ .name = "home-seasonal-orange", .events = device ++ "theme orange\n" ++ last_page, .season = "2026-12-24", .in_documents = false },
    .{ .name = "home-seasonal-menu", .events = device ++ last_page ++ "key down c\n" ++ tab, .season = "2026-12-24", .in_documents = false },
    .{ .name = "home-installed", .events = device ++ installed_page, .apps = .installed },
    // A long name on its way to its end.
    .{ .name = "home-scrolled", .events = device ++ installed_page ++ "wait 3000\n", .apps = .installed },
    .{ .name = "home-official", .events = device ++ installed_page ++ "key down x\n", .apps = .official },
    .{ .name = "home-official-orange", .events = device ++ "theme orange\n" ++ installed_page ++ "key down x\n", .apps = .official },
    .{ .name = "home-official-failed", .events = device ++ installed_page ++ "key down x\nkey down c\n", .apps = .official, .failed = "official:radio" },
    .{ .name = "home-official-menu", .events = device ++ installed_page ++ "key down x\nkey down c\n" ++ tab, .apps = .official },
    .{ .name = "home-official-menu-orange", .events = device ++ "theme orange\n" ++ installed_page ++ "key down x\n" ++ tab, .apps = .official, .in_documents = false },
    .{ .name = "home-official-move", .events = device ++ installed_page ++ "key down x\n" ++ tab ++ "key down enter\nkey down c\n", .apps = .official, .in_documents = false },
    .{ .name = "search-official-orange", .events = device ++ "theme orange\nkey down space\nkey down d\nkey down i\nkey down c\n", .apps = .official, .in_documents = false },
    .{ .name = "search-official", .events = device ++ "key down space\nkey down t\nkey down i\nkey down d\n", .apps = .official, .in_documents = false },
    .{ .name = "home-many", .events = device ++ repeated(second_page, 6) ++ "key down right\n", .apps = .many },
    .{ .name = "home-menu", .events = device ++ "key down c\n" ++ tab },
    .{ .name = "home-menu-orange", .events = device ++ "theme orange\n" ++ installed_page ++ tab ++ "wait 2500\n", .apps = .installed, .in_documents = false },
    .{ .name = "home-move", .events = device ++ "key down c\n" ++ tab ++ "key down enter\nkey down c\nkey down c\n" },
    .{ .name = "home-move-orange", .events = device ++ "theme orange\n" ++ tab ++ "key down enter\nkey down x\n", .in_documents = false },
    .{ .name = "home-favourite", .events = device ++ second_page ++ "key down c\n" ++ tab ++ "key down x\nkey down enter\n" },
    .{ .name = "home-reset", .events = device ++ "key down c\n" ++ tab ++ "key down x\nkey down x\nkey down x\nkey down enter\n", .in_documents = false },
    .{ .name = "search-hidden", .events = device ++ "key down c\n" ++ menu_hide ++ "key down space\nkey down f\nkey down i\nkey down l\nkey down e\n" },
    .{ .name = "all-apps", .events = device ++ all_apps, .apps = .before },
    .{ .name = "all-apps-orange", .events = device ++ "theme orange\n" ++ all_apps, .apps = .before, .in_documents = false },
    // Further down, with a long name before its mark on its way to its end.
    .{ .name = "all-apps-scrolled", .events = device ++ "key down a\nkey down c\n" ++ repeated("key down x\n", 10) ++ "wait 1500\n", .apps = .before, .in_documents = false },
    .{ .name = "all-apps-menu", .events = device ++ all_apps ++ tab, .apps = .before, .removing = .offered },
    .{ .name = "all-apps-menu-orange", .events = device ++ "theme orange\nkey down a\n" ++ tab, .apps = .before, .in_documents = false },
    .{ .name = "all-apps-removed", .events = device ++ "key down a\n" ++ repeated("key down x\n", 17), .apps = .before, .removing = .listed },
    .{ .name = "power", .events = device, .power = .menu },
    .{ .name = "power-turning-off", .events = device, .power = .turning_off },
    .{ .name = "power-taking-longer", .events = device, .power = .taking_longer },
    .{ .name = "remove-question", .events = device ++ all_apps, .apps = .before, .removing = .question },
    .{ .name = "remove-copying", .events = device ++ all_apps, .apps = .before, .removing = .copying },
    .{ .name = "remove-password", .events = device ++ all_apps, .apps = .before, .removing = .password, .in_documents = false },
    .{ .name = "remove-failed", .events = device ++ all_apps, .apps = .before, .removing = .failed, .in_documents = false },
    .{ .name = "remove-failed-orange", .events = device ++ "theme orange\n" ++ all_apps, .apps = .before, .removing = .failed, .in_documents = false },
    .{ .name = "removed-app", .events = device ++ all_apps, .apps = .before, .removing = .copy_menu },
    .{ .name = "removed-app-delete", .events = device ++ all_apps, .apps = .before, .removing = .copy_question, .in_documents = false },
    .{ .name = "home-hidden", .events = device ++ "key down c\n" ++ menu_hide, .in_documents = false },
    .{ .name = "all-apps-favourite", .events = device ++ all_apps ++ tab ++ "key down x\nkey down enter\n", .apps = .before, .in_documents = false },
    .{ .name = "all-apps-help", .events = device ++ all_apps, .apps = .before, .help = 0, .in_documents = false },
    .{ .name = "calculator", .events = device ++ calculator_lines ++ drafted("plot(square(x))"), .subject = .calculator },
    .{ .name = "calculator-orange", .events = device ++ "theme orange\n" ++ calculator_lines, .subject = .calculator, .in_documents = false },
    .{ .name = "calculator-tools", .events = device ++ calculator_lines ++ "key down tab\n", .subject = .calculator },
    .{ .name = "calculator-graph", .events = device ++ calculator_lines ++ calculator_graph, .subject = .calculator },
    .{ .name = "calculator-graph-orange", .events = device ++ "theme orange\n" ++ calculator_lines ++ calculator_graph, .subject = .calculator, .in_documents = false },
    .{ .name = "network", .events = device, .subject = .network },
    .{ .name = "gps", .events = device ++ "key down enter\n" ++ seconds(75), .subject = .gps },
    .{ .name = "gps-trip", .events = device ++ "key down enter\n" ++ seconds(75) ++ "key down c\nkey down c\n", .subject = .gps, .in_documents = false },
    .{ .name = "settings", .events = device, .subject = .settings },
    .{ .name = "settings-display", .events = device ++ "key down enter\nkey down x\n", .subject = .settings, .in_documents = false },
    .{ .name = "settings-theme", .events = device ++ "key down enter\nkey down x\nkey down x\n", .subject = .settings, .in_documents = false },
    .{ .name = "settings-theme-orange", .events = device ++ "theme orange\nkey down enter\nkey down x\nkey down x\nkey down c\n", .subject = .settings, .in_documents = false },
    .{ .name = "settings-order", .events = device ++ "key down x\nkey down x\nkey down x\nkey down x\nkey down x\nkey down x\nkey down x\nkey down enter\nkey down 3\n", .subject = .settings },
    .{ .name = "settings-sound", .events = device ++ "key down x\nkey down enter\nkey down x\nkey down x\n", .subject = .settings, .in_documents = false },
    .{ .name = "settings-output", .events = device ++ "key down x\nkey down enter\nkey down x\nkey down x\nkey down enter\n", .subject = .settings },
    .{ .name = "settings-wireless", .events = device ++ "key down x\nkey down x\nkey down enter\nkey down x\n", .subject = .settings },
    .{ .name = "settings-airplane", .events = device ++ "key down x\nkey down x\nkey down enter\nkey down x\nkey down x\nkey down x\nkey down x\nkey down c\n", .subject = .settings },
    .{ .name = "settings-airplane-wifi", .events = device ++ "key down x\nkey down x\nkey down enter\nkey down x\nkey down x\nkey down x\nkey down x\nkey down c\nkey down f\nkey down f\nkey down f\nkey down f\n", .subject = .settings, .in_documents = false },
    .{ .name = "settings-networks", .events = device ++ "key down x\nkey down x\nkey down enter\nkey down x\nkey down enter\nkey down x\n", .subject = .settings },
    .{ .name = "settings-join", .events = device ++ "key down x\nkey down x\nkey down enter\nkey down x\nkey down enter\nkey down x\nkey down x\nkey down enter\nkey down s\nkey down e\nkey down s\nkey down a\nkey down m\nkey down e\nkey down 1\nkey down 2\n", .subject = .settings, .in_documents = false },
    .{ .name = "settings-network-menu", .events = device ++ "key down x\nkey down x\nkey down enter\nkey down x\nkey down enter\nkey down x\nkey down tab\n", .subject = .settings, .in_documents = false },
    .{ .name = "settings-devices", .events = device ++ "key down x\nkey down x\nkey down enter\nkey down x\nkey down x\nkey down x\nkey down enter\nkey down x\nkey down x\n", .subject = .settings },
    .{ .name = "settings-keys", .events = device ++ "key down x\nkey down x\nkey down x\nkey down x\nkey down enter\nkey down x\n", .subject = .settings },
    .{ .name = "settings-power", .events = device ++ "key down x\nkey down x\nkey down x\nkey down x\nkey down x\nkey down enter\n", .subject = .settings },
    .{ .name = "settings-battery", .events = device ++ "key down x\nkey down x\nkey down x\nkey down x\nkey down x\nkey down enter\nkey down enter\n", .subject = .settings },
    .{ .name = "settings-date", .events = device ++ "key down x\nkey down x\nkey down x\nkey down x\nkey down x\nkey down x\nkey down enter\n", .subject = .settings, .in_documents = false },
    .{ .name = "settings-zone", .events = device ++ "key down x\nkey down x\nkey down x\nkey down x\nkey down x\nkey down x\nkey down enter\nkey down x\nkey down x\nkey down enter\n", .subject = .settings, .in_documents = false },
    .{ .name = "settings-updates", .events = device ++ "key down x\nkey down x\nkey down x\nkey down x\nkey down x\nkey down x\nkey down x\nkey down x\nkey down enter\nkey down x\nkey down x\nkey down enter\nkey down enter\n", .subject = .settings },
    .{ .name = "settings-launcher", .events = device ++ "key down x\nkey down x\nkey down x\nkey down x\nkey down x\nkey down x\nkey down x\nkey down x\nkey down x\nkey down enter\n", .subject = .settings },
    .{ .name = "settings-about", .events = device ++ "key down x\nkey down x\nkey down x\nkey down x\nkey down x\nkey down x\nkey down x\nkey down x\nkey down enter\nkey down enter\n", .subject = .settings, .in_documents = false },
    .{ .name = "settings-storage", .events = device ++ "key down x\nkey down x\nkey down x\nkey down x\nkey down x\nkey down x\nkey down x\nkey down x\nkey down enter\nkey down x\nkey down enter\n", .subject = .settings, .in_documents = false },
    .{ .name = "settings-licences", .events = device ++ "key down x\nkey down x\nkey down x\nkey down x\nkey down x\nkey down x\nkey down x\nkey down x\nkey down enter\nkey down x\nkey down x\nkey down x\nkey down enter\n", .subject = .settings, .in_documents = false },
    .{ .name = "settings-wired", .events = device ++ "key down x\nkey down x\nkey down x\nkey down enter\nkey down x\n", .subject = .settings, .in_documents = false },
    .{ .name = "files", .events = device, .subject = .files },
    .{ .name = "editor", .events = device, .subject = .editor },
    .{ .name = "editor-edit", .events = device ++ "key down enter\n", .subject = .editor },
    .{ .name = "editor-find", .events = device ++ "key down ctrl+f\nkey down s\nkey down q\nkey down u\nkey down a\nkey down r\nkey down e\n", .subject = .editor },
    .{ .name = "terminal", .events = device, .subject = .terminal },
    .{ .name = "terminal-wide", .events = device, .subject = .terminal_wide },
    .{ .name = "files-folder", .events = device ++ "key down x\nkey down enter\nkey down enter\n", .subject = .files, .in_documents = false },
    .{ .name = "files-delete", .events = device ++ "key down x\nkey down x\nkey down d\n", .subject = .files },
    .{ .name = "editor-pinyin", .events = device ++ "key down enter\nkey down end\nkey down ctrl+space\nkey down n\nkey down i\nkey down h\nkey down a\nkey down o\n", .subject = .editor },
    .{ .name = "quick", .events = device ++ "key down d\nkey down x\nkey down x\nkey down x\nkey down x\n" },
    .{ .name = "quick-orange", .events = device ++ "theme orange\nkey down d\nkey down x\nkey down c\n", .in_documents = false },
    .{ .name = "search-setting", .events = device ++ "key down space\nkey down s\nkey down down\nkey down down\n" },
    .{ .name = "help", .events = device, .help = 0 },
    .{ .name = "help-scrolled", .events = device, .help = 9, .in_documents = false },
    .{ .name = "help-orange", .events = device ++ "theme orange\nkey down d\n", .help = 0, .in_documents = false },
    .{ .name = "help-search", .events = device ++ "key down space\nkey down s\n", .help = 0, .in_documents = false },
    .{ .name = "search-page", .events = device ++ "key down space\nkey down pgdn\nkey down pgdn\n", .in_documents = false },
    .{ .name = "switcher", .events = device, .subject = .switcher },
    .{ .name = "switcher-running", .events = device ++ "key down c\n", .subject = .switcher },
    .{ .name = "wifi-channels", .events = device, .picture = .network_channels },
    .{ .name = "tailscale", .events = device, .picture = .tailscale },
    .{ .name = "tailscale-details", .events = device, .picture = .tailscale_details },
    .{ .name = "tailscale-switch", .events = device, .picture = .tailscale_switch },
    .{ .name = "messages", .events = device, .picture = .messages },
    .{ .name = "messages-radio", .events = device, .picture = .messages_radio },
    .{ .name = "messages-incoming", .events = device, .picture = .messages_incoming },
    .{ .name = "messages-listening", .events = device, .picture = .messages_listening },
    .{ .name = "messages-no-codec", .events = device, .picture = .messages_no_codec },
    .{ .name = "messages-channels", .events = device, .picture = .messages_channels },
    .{ .name = "messages-add-channel", .events = device, .picture = .messages_add_channel },
    .{ .name = "messages-region", .events = device, .picture = .messages_region },
    .{ .name = "messages-audio", .events = device, .picture = .messages_audio },
    .{ .name = "messages-public", .events = device, .picture = .messages_public },
    .{ .name = "messages-public-empty", .events = device, .picture = .messages_public_empty },
    .{ .name = "messages-sub-ghz", .events = device, .picture = .messages_sub_ghz },
    .{ .name = "messages-name", .events = device, .picture = .messages_name },
    .{ .name = "ssh", .events = device, .picture = .ssh },
    .{ .name = "python", .events = device, .picture = .python },
    .{ .name = "ocaml", .events = device, .picture = .ocaml, .in_documents = false },
    .{ .name = "rust", .events = device, .picture = .rust },
    .{ .name = "keyboard", .events = device, .picture = .keyboard },
    .{ .name = "keyboard-usb", .events = device, .picture = .keyboard_usb },
    .{ .name = "keyboard-password", .events = device, .picture = .keyboard_password },
    .{ .name = "keyboard-password-orange", .events = device ++ "theme orange\n", .picture = .keyboard_password, .in_documents = false },
    .{ .name = "keyboard-pairing", .events = device, .picture = .keyboard_pairing },
    .{ .name = "keyboard-question", .events = device, .picture = .keyboard_question },
    .{ .name = "keyboard-classic", .events = device, .picture = .keyboard_classic },
    .{ .name = "keyboard-connecting", .events = device, .picture = .keyboard_connecting, .in_documents = false },
    .{ .name = "keyboard-forget", .events = device, .picture = .keyboard_forget, .in_documents = false },
    .{ .name = "keyboard-type", .events = device, .picture = .keyboard_type },
    .{ .name = "keyboard-slides", .events = device, .picture = .keyboard_slides },
    .{ .name = "keyboard-modes", .events = device, .picture = .keyboard_modes },
    .{ .name = "keyboard-mouse", .events = device, .picture = .keyboard_mouse },
    .{ .name = "keyboard-media", .events = device, .picture = .keyboard_media },
    .{ .name = "keyboard-macros", .events = device, .picture = .keyboard_macros },
    .{ .name = "keyboard-form", .events = device, .picture = .keyboard_form },
    .{ .name = "keyboard-shortcut", .events = device, .picture = .keyboard_shortcut },
    .{ .name = "nfc", .events = device, .picture = .nfc },
    .{ .name = "nfc-password", .events = device, .picture = .nfc_password, .in_documents = false },
    .{ .name = "nfc-share", .events = device, .picture = .nfc_share },
    .{ .name = "nfc-records", .events = device, .picture = .nfc_records },
    .{ .name = "nfc-share-all", .events = device, .picture = .nfc_share_all },
    .{ .name = "nfc-other-data", .events = device, .picture = .nfc_other_data },
    .{ .name = "nfc-music", .events = device, .picture = .nfc_music, .in_documents = false },
    .{ .name = "nfc-write", .events = device, .picture = .nfc_write, .in_documents = false },
    .{ .name = "nfc-tap", .events = device, .picture = .nfc_tap, .in_documents = false },
    .{ .name = "nfc-note", .events = device, .picture = .nfc_note },
    .{ .name = "nfc-link", .events = device, .picture = .nfc_link },
    .{ .name = "nfc-open", .events = device, .picture = .nfc_open },
    .{ .name = "nfc-open-long", .events = device, .picture = .nfc_open_long },
    .{ .name = "nfc-contact", .events = device, .picture = .nfc_contact },
    .{ .name = "nfc-pin", .events = device, .picture = .nfc_pin },
    .{ .name = "nfc-nothing", .events = device, .picture = .nfc_nothing },
    .{ .name = "nfc-new", .events = device, .picture = .nfc_new },
    .{ .name = "nfc-custom", .events = device, .picture = .nfc_custom },
    .{ .name = "nfc-edit", .events = device, .picture = .nfc_edit },
    .{ .name = "nfc-edited", .events = device, .picture = .nfc_edited },
    .{ .name = "nfc-overwrite", .events = device, .picture = .nfc_overwrite },
    .{ .name = "listener", .events = device, .picture = .listener },
    .{ .name = "listener-scope", .events = device, .picture = .listener_scope },
    .{ .name = "listener-bursts", .events = device, .picture = .listener_bursts },
    .{ .name = "trace", .events = device, .picture = .trace },
    .{ .name = "bank-shot", .events = device, .picture = .bank_shot },
    .{ .name = "key-lab", .events = device, .picture = .key_lab },
    .{ .name = "terminal-finished", .events = device, .picture = .terminal_finished, .in_documents = false },
    .{ .name = "terminal-fish", .events = device, .picture = .terminal_fish },
    .{ .name = "terminal-pinyin", .events = device, .picture = .terminal_pinyin },
    .{ .name = "terminal-scroll", .events = device, .picture = .terminal_scroll },
    .{ .name = "editor-replace", .events = device, .picture = .editor_replace, .in_documents = false },
    .{ .name = "editor-sentence", .events = device, .picture = .editor_sentence },
    .{ .name = "pinyin-notice", .events = device, .picture = .pinyin_notice },
    .{ .name = "files-picture", .events = device, .picture = .files_picture },
    .{ .name = "files-rename", .events = device, .picture = .files_rename },
    .{ .name = "files-paste", .events = device, .picture = .files_paste },
    .{ .name = "files-copying", .events = device, .picture = .files_copying },
    .{ .name = "tracker", .events = device, .picture = .tracker },
    .{ .name = "infrared", .events = device, .picture = .infrared },
    .{ .name = "infrared-rename", .events = device, .picture = .infrared_rename },
    .{ .name = "infrared-more", .events = device, .picture = .infrared_more },
    .{ .name = "infrared-learn", .events = device, .picture = .infrared_learn },
    .{ .name = "infrared-edit", .events = device, .picture = .infrared_edit },
    .{ .name = "infrared-delete", .events = device, .picture = .infrared_delete },
    .{ .name = "camera", .events = device, .picture = .camera },
    .{ .name = "gallery", .events = device, .picture = .gallery },
    .{ .name = "recorder", .events = device, .picture = .recorder },
    .{ .name = "timed-notes", .events = device, .picture = .timed_notes },
    .{ .name = "scope", .events = device, .picture = .scope_tuner },
    .{ .name = "scope-wave", .events = device, .picture = .scope_wave },
    .{ .name = "scope-spectrum", .events = device, .picture = .scope_spectrum },
    .{ .name = "music-cassette", .events = device, .picture = .music_cassette },
    .{ .name = "music-cassette-orange", .events = device ++ "theme orange\n", .picture = .music_cassette },
    .{ .name = "music-record", .events = device, .picture = .music_record },
    .{ .name = "music-record-orange", .events = device ++ "theme orange\n", .picture = .music_record, .in_documents = false },
    .{ .name = "music-minimal", .events = device, .picture = .music_minimal },
    .{ .name = "music-minimal-orange", .events = device ++ "theme orange\n", .picture = .music_minimal, .in_documents = false },
    .{ .name = "music-paused", .events = device, .picture = .music_paused, .in_documents = false },
    .{ .name = "music-remote-cassette", .events = device, .picture = .music_remote_cassette, .in_documents = false },
    .{ .name = "music-remote-record", .events = device, .picture = .music_remote_record },
    .{ .name = "music-remote-minimal", .events = device, .picture = .music_remote_minimal, .in_documents = false },
    .{ .name = "music-long-cassette", .events = device, .picture = .music_long_cassette, .in_documents = false },
    .{ .name = "music-long-record", .events = device, .picture = .music_long_record, .in_documents = false },
    .{ .name = "music-long-minimal", .events = device, .picture = .music_long_minimal, .in_documents = false },
    .{ .name = "music-songs", .events = device, .picture = .music_songs },
    .{ .name = "music-songs-orange", .events = device ++ "theme orange\n", .picture = .music_songs, .in_documents = false },
    .{ .name = "music-sources", .events = device, .picture = .music_sources, .in_documents = false },
    .{ .name = "music-visible", .events = device, .picture = .music_visible },
    .{ .name = "music-question", .events = device, .picture = .music_question },
    .{ .name = "music-question-orange", .events = device ++ "theme orange\n", .picture = .music_question, .in_documents = false },
    .{ .name = "music-empty", .events = device, .picture = .music_empty, .in_documents = false },
    .{ .name = "music-no-cover", .events = device, .picture = .music_no_cover },
    .{ .name = "satellites", .events = device, .picture = .satellites_list },
    .{ .name = "satellites-orange", .events = device ++ "theme orange\n", .picture = .satellites_list, .in_documents = false },
    .{ .name = "satellites-sky", .events = device, .picture = .satellites_sky },
    .{ .name = "satellites-sky-orange", .events = device ++ "theme orange\n", .picture = .satellites_sky },
    .{ .name = "satellites-radio", .events = device, .picture = .satellites_radio },
    .{ .name = "satellites-data", .events = device, .picture = .satellites_data, .in_documents = false },
    .{ .name = "satellites-place", .events = device, .picture = .satellites_place, .in_documents = false },
    .{ .name = "aircraft", .events = device, .picture = .aircraft_radar },
    .{ .name = "aircraft-orange", .events = device ++ "theme orange\n", .picture = .aircraft_radar },
    .{ .name = "aircraft-list", .events = device, .picture = .aircraft_list },
    .{ .name = "aircraft-details", .events = device, .picture = .aircraft_details },
    .{ .name = "aircraft-missing", .events = device, .picture = .aircraft_missing, .in_documents = false },
    .{ .name = "radio", .events = device, .picture = .radio_fm },
    .{ .name = "radio-orange", .events = device ++ "theme orange\n", .picture = .radio_fm },
    .{ .name = "radio-narrow", .events = device, .picture = .radio_narrow },
    .{ .name = "radio-stations", .events = device, .picture = .radio_stations },
    .{ .name = "radio-typing", .events = device, .picture = .radio_typing, .in_documents = false },
    .{ .name = "radio-missing", .events = device, .picture = .radio_missing, .in_documents = false },
    .{ .name = "store", .events = device, .picture = .store },
    .{ .name = "store-details", .events = device, .picture = .store_details },
    .{ .name = "store-official", .events = device, .picture = .store_official },
    .{ .name = "store-official-groups", .events = device, .picture = .store_official_groups },
    .{ .name = "store-password", .events = device, .picture = .store_password },
    .{ .name = "store-password-shown", .events = device, .picture = .store_password_shown },
    .{ .name = "store-password-wrong", .events = device ++ "theme orange\n", .picture = .store_password_wrong },
    .{ .name = "python-prompt", .events = device, .picture = .python_prompt },
    .{ .name = "python-output", .events = device, .picture = .python_output },
    .{ .name = "python-output-failed", .events = device, .picture = .python_output_failed },
    .{ .name = "go", .events = device, .picture = .go, .in_documents = false },
    .{ .name = "go-missing", .events = device, .picture = .go_missing, .in_documents = false },
    .{ .name = "go-prompt", .events = device, .picture = .go_prompt },
    .{ .name = "switcher-orange", .events = device ++ "theme orange\nkey down z\n", .subject = .switcher, .in_documents = false },
    .{ .name = "walkthrough-greeting", .events = device ++ "key down h\n", .walkthrough = .first_launch },
    .{ .name = "walkthrough-greeting-orange", .events = device ++ "theme orange\nkey down h\nkey down i\n", .walkthrough = .first_launch, .in_documents = false },
    .{ .name = "walkthrough-lesson", .events = device ++ typed("hi") ++ "key down a\nkey down b\nkey down x\n", .walkthrough = .first_launch },
    .{ .name = "walkthrough-shift", .events = device ++ typed("hi") ++ typed("abc") ++ "modifiers shift\n", .walkthrough = .first_launch },
    .{ .name = "walkthrough-pinyin", .events = device ++ tour_lessons ++ "key down ctrl+space\nkey down n\nkey down i\nkey down h\n", .walkthrough = .offer, .in_documents = false },
    .{ .name = "walkthrough-reference", .events = device ++ typed("hi") ++ "key down help\nkey down x\n", .walkthrough = .first_launch, .in_documents = false },
    .{ .name = "setup-zone", .events = device ++ keys("par"), .walkthrough = .fresh_image },
    .{ .name = "setup-account", .events = device ++ setup_to_account ++ keys("sampleuser") ++ tab ++ keys("secret"), .walkthrough = .fresh_image, .in_documents = false },
    .{ .name = "setup-review", .events = device ++ setup_to_review ++ "key down f\nkey down enter\n", .walkthrough = .fresh_image },
    .{ .name = "setup-wifi", .events = device ++ setup_to_network ++ "key down enter\n", .walkthrough = .fresh_image },
    .{ .name = "setup-no-networks", .events = device ++ setup_to_network ++ "key down enter\n", .walkthrough = .fresh_image_failing, .in_documents = false },
    .{ .name = "setup-connection-failed", .events = device ++ setup_to_network ++ "key down x\nkey down enter\nkey down enter\n", .walkthrough = .fresh_image_failing },
    .{ .name = "setup-restart-failed", .events = device ++ setup_to_review ++ "key down f\nkey down enter\nkey down enter\nkey down enter\n", .walkthrough = .fresh_image_failing, .in_documents = false },
    .{ .name = "tour-offer", .events = device, .walkthrough = .offer },
    .{ .name = "tour-before", .events = device ++ accept_tour ++ repeated("key down c\n", 3), .walkthrough = .offer },
    .{ .name = "tour-example", .events = device ++ take_tour ++ "key down c\n", .walkthrough = .offer, .in_documents = false },
    .{ .name = "tour-guide", .events = device ++ take_tour ++ second_page, .walkthrough = .offer },
    .{ .name = "tour-topics", .events = device ++ take_tour ++ second_page ++ "key down tab\nkey up tab\n", .walkthrough = .offer, .in_documents = false },
    .{ .name = "tour-done", .events = device ++ take_tour ++ second_page ++ "key down esc\nkey up esc\n", .walkthrough = .offer },
    .{ .name = "tour-tried", .events = device ++ "key down esc\nkey up esc\n", .example = 14 },
    .{ .name = "tour-list", .events = device ++ "key down esc\nkey up esc\nkey down x\n", .example = 23 },
    .{ .name = "tour-topic", .events = device ++ take_tour ++ second_page ++ "key down tab\nkey up tab\nkey down enter\nkey down x\n", .walkthrough = .offer, .in_documents = false },
};

/// The apps of the switcher's picture, open as programs.
const switcher_apps = [_]apps.App{
    .{ .icon = .settings, .name = "settings", .program = "qubix-settings" },
    .{ .icon = .calculator, .name = "calculator", .program = "qubix-calculator" },
    .{ .icon = .gps, .name = "gps", .program = "qubix-gps", .background = true },
};
var previews: [switcher_apps.len][kit.preview_size]u8 = undefined;

var canvas: kit.Canvas = .{};
var calculator: Calculator = .{};
var network: Network = undefined;
var gps: gps_screen.Gps = undefined;
var settings: Settings = .{};
// Large: a folder's entries and its paths.
var files: Files = undefined;
var editor: Editor = undefined;
var terminal: Terminal = undefined;
var tailscale: tailscale_screen.Tailscale = undefined;
var messages: messages_screen.Messages = undefined;
var ssh: ssh_screen.Ssh = undefined;
var runner: languages.Runner = undefined;
var keyboard: keyboard_screen.Keyboard = undefined;
var nfc_simulator: nfc_screen.Simulator = .{};
var nfc: nfc_screen.Nfc = undefined;
var playback: listener_screen.Playback = undefined;
var listener: listener_screen.Listener = undefined;
var tracker: Tracker = undefined;
var infrared: Infrared = undefined;
var camera: Camera = undefined;
var recorder: Recorder = undefined;
var scope: scope_screen.Scope = undefined;
var music: music_screen.Music = undefined;
var satellites: satellites_screen.Satellites = undefined;
var aircraft: aircraft_screen.Radar = undefined;
var radio_app: radio_screen.Radio = undefined;
var radio_tuner: radio_screen.Tuner = undefined;
var store: Store = undefined;
var removing: Removing = undefined;
var power: Power = undefined;
var frame_buffer: [kit.max_frame_size]u8 = undefined;

/// Taps the sample tag of that name, as a phone or a card would.
fn tapSampleTag(io: std.Io, name: []const u8) void {
    nfc_simulator = .{};
    nfc_simulator.load(io, "apps/nfc/sample/tags");
    for (nfc_simulator.images[0..nfc_simulator.count], 0..) |*image, index| {
        if (std.mem.eql(u8, image.name(), name)) return nfc_simulator.tap(index);
    }
    @panic("no such sample tag");
}

/// Each key pressed and released, for the pictures of Keyboard and mouse.
fn taps(comptime pressed: []const @FieldType(kit.KeyEvent, "key")) [2 * pressed.len]kit.KeyEvent {
    var events: [2 * pressed.len]kit.KeyEvent = undefined;
    for (pressed, 0..) |key, index| {
        events[2 * index] = .{ .key = key, .down = true };
        events[2 * index + 1] = .{ .key = key, .down = false };
    }
    return events;
}

/// Puts an app in the state of the picture and renders it.
fn renderPicture(io: std.Io, picture: Picture, context: kit.Context) !void {
    switch (picture) {
        .network_channels => {
            network.showSample(io, "apps/network/sample", .channels);
            network.render(&canvas, context);
        },
        .tailscale, .tailscale_details, .tailscale_switch => {
            tailscale.showSample(io, "apps/tailscale/sample", switch (picture) {
                .tailscale => .devices,
                .tailscale_details => .details,
                else => .confirm,
            });
            tailscale.render(&canvas, context);
        },
        .messages, .messages_radio, .messages_incoming, .messages_listening, .messages_no_codec, .messages_channels, .messages_add_channel, .messages_region, .messages_audio, .messages_public, .messages_public_empty, .messages_sub_ghz, .messages_name => {
            messages.showExample(switch (picture) {
                .messages => .chat,
                .messages_radio => .talking,
                .messages_listening => .listening,
                .messages_no_codec => .no_codec,
                .messages_channels => .channels,
                .messages_add_channel => .add_channel,
                .messages_region => .region,
                .messages_audio => .audio,
                .messages_public => .public,
                .messages_public_empty => .public_empty,
                .messages_sub_ghz => .sub_ghz,
                .messages_name => .name,
                else => .incoming,
            });
            messages.render(&canvas, context);
        },
        .ssh => {
            ssh.io = io;
            ssh.showExample(.saved);
            ssh.render(&canvas, context);
        },
        .python, .ocaml, .rust, .go, .go_missing => {
            runner.io = io;
            runner.showExample(switch (picture) {
                .python => .python,
                .ocaml => .ocaml,
                .rust => .rust,
                else => .go,
            }, if (picture == .go_missing) .missing_tool else .recent);
            runner.render(&canvas, context);
        },
        .keyboard => {
            keyboard.showing(.{ .saved_computer = "Laptop" });
            keyboard.render(&canvas, context);
        },
        .keyboard_usb => {
            keyboard.showing(.{ .screen = .usb });
            keyboard.render(&canvas, context);
        },
        .keyboard_password => {
            keyboard.showing(.{ .screen = .usb, .password = io });
            keyboard.render(&canvas, context);
        },
        .keyboard_connecting => {
            keyboard.showing(.{ .screen = .connecting, .saved_computer = "Laptop" });
            keyboard.render(&canvas, context);
        },
        .keyboard_pairing, .keyboard_question, .keyboard_classic => {
            keyboard.showing(.{ .screen = .pairing, .asks = picture == .keyboard_question, .is_classic = picture == .keyboard_classic });
            keyboard.render(&canvas, context);
        },
        .keyboard_forget => {
            keyboard.showing(.{ .saved_computer = "Laptop", .keys = &taps(&.{ .{ .character = 'x' }, .{ .character = 'x' }, .{ .character = 'd' } }) });
            keyboard.render(&canvas, context);
        },
        .nfc_password => {
            nfc = .{ .io = io };
            nfc.showPassword();
            nfc.render(&canvas, context);
        },
        .keyboard_type => {
            keyboard.showing(.{ .screen = .session, .saved_computer = "Laptop" });
            keyboard.render(&canvas, context);
        },
        .keyboard_slides => {
            keyboard.showing(.{ .screen = .session, .saved_computer = "Laptop", .mode = .slides, .slides_view = .countdown, .slides_elapsed_ms = 480_000 });
            keyboard.render(&canvas, context);
        },
        .keyboard_modes, .keyboard_mouse, .keyboard_media, .keyboard_macros, .keyboard_form, .keyboard_shortcut => {
            keyboard.showing(switch (picture) {
                .keyboard_modes => .{ .screen = .session, .saved_computer = "Laptop", .mode = .slides, .modes_open = true },
                // A drag with D, moving right.
                .keyboard_mouse => .{ .screen = .session, .saved_computer = "Laptop", .mode = .mouse, .keys = &(taps(&.{.{ .character = 'd' }}) ++ [_]kit.KeyEvent{.{ .key = .{ .character = 'c' }, .down = true }}) },
                .keyboard_media => .{ .screen = .session, .saved_computer = "Laptop", .mode = .media, .keys = &taps(&.{ .{ .character = 'e' }, .{ .character = 'd' }, .{ .character = 'q' } }) },
                .keyboard_macros => .{ .screen = .session, .saved_computer = "Laptop", .mode = .macros, .tab = .text },
                // Back at 3 becomes Back at 4.
                .keyboard_form => .{ .screen = .session, .saved_computer = "Laptop", .mode = .macros, .tab = .text, .keys = &taps(&.{ .{ .character = 'x' }, .{ .character = 'x' }, .{ .character = 'e' }, .{ .named = .tab }, .{ .named = .backspace }, .{ .character = '4' } }) },
                // 1, 2 and K build Ctrl+Shift+K.
                else => .{ .screen = .session, .saved_computer = "Laptop", .mode = .macros, .keys = &taps(&.{ .{ .character = 'n' }, .{ .character = 'C' }, .{ .character = 'u' }, .{ .character = 't' }, .{ .named = .tab }, .{ .character = '1' }, .{ .character = '2' }, .{ .character = 'k' } }) },
            });
            keyboard.render(&canvas, context);
        },
        .nfc_nothing => {
            nfc_simulator = .{};
            nfc_simulator.load(io, "apps/nfc/sample/tags");
            nfc = .{ .io = io, .reader = .{ .simulated = &nfc_simulator } };
            nfc.render(&canvas, context);
        },
        .nfc, .nfc_new, .nfc_custom, .nfc_edit, .nfc_edited, .nfc_overwrite, .nfc_share, .nfc_records, .nfc_share_all, .nfc_other_data, .nfc_music, .nfc_write, .nfc_tap, .nfc_note, .nfc_link, .nfc_open, .nfc_open_long, .nfc_contact, .nfc_pin => {
            tapSampleTag(io, switch (picture) {
                .nfc_music => "06-music-card.tag",
                .nfc_link, .nfc_open => "02-link.tag",
                .nfc_open_long => "11-long-link.tag",
                .nfc_contact => "03-contact.tag",
                .nfc_pin => "04-pin.tag",
                .nfc_records, .nfc_share_all => "13-three-records.tag",
                .nfc_other_data, .nfc_edited, .nfc_overwrite => "01-note.tag",
                else => "05-event.tag",
            });
            nfc = .showing(io, .{ .simulated = &nfc_simulator }, "apps/nfc/sample/music", switch (picture) {
                .nfc_new => .kinds,
                .nfc, .nfc_custom, .nfc_edit, .nfc_edited, .nfc_records, .nfc_link, .nfc_open, .nfc_open_long, .nfc_contact, .nfc_pin => .read,
                .nfc_music => .music,
                .nfc_write, .nfc_other_data, .nfc_overwrite => .write,
                .nfc_tap => .tap,
                .nfc_note => .compose,
                else => .share,
            });
            if (picture == .nfc_write) nfc.showConfirm("09-blank-ntag216.tag");
            if (picture == .nfc_other_data) nfc.showConfirm("12-other-data.tag");
            if (picture == .nfc_overwrite) nfc.showConfirm("13-three-records.tag");
            if (picture == .nfc_custom) {
                nfc.showDraft(.custom, 0);
                _ = nfc.handleKey(.{ .key = .{ .character = 'c' }, .down = true });
                nfc.draft.moveTo(1);
                nfc.typeText("example.org:thing");
                nfc.draft.moveTo(3);
                nfc.typeText("hello");
                nfc.draft.moveTo(2);
            }
            if (picture == .nfc_edit) nfc.showDraft(null, 1);
            if (picture == .nfc_edited) {
                nfc.showDraft(null, 0);
                nfc.typeText(". Bring a friend.");
                for ([_]@FieldType(kit.KeyEvent, "key"){ .{ .named = .enter }, .{ .named = .esc } }) |key| _ = nfc.handleKey(.{ .key = key, .down = true });
            }
            if (picture == .nfc_records or picture == .nfc_share_all) _ = nfc.handleKey(.{ .key = .{ .character = 'c' }, .down = true });
            if (picture == .nfc_open or picture == .nfc_open_long) nfc.showOpenQuestion();
            nfc.render(&canvas, context);
        },
        .listener, .listener_scope, .listener_bursts => {
            playback = .init(try listener_screen.Recording.init(listener_screen.sample_recording));
            listener = .showing(io, .{ .recorded = &playback }, switch (picture) {
                .listener => .levels,
                .listener_scope => .scope,
                else => .bursts,
            }, 31, 2);
            listener.render(&canvas, context);
        },
        .trace => Trace.sketched().render(&canvas, context),
        .bank_shot => BankShot.firstShot().render(&canvas, context),
        .key_lab => KeyLab.sketched().render(&canvas, context),
        .terminal_finished, .terminal_fish, .terminal_pinyin, .terminal_scroll => {
            terminal.showExample(switch (picture) {
                .terminal_fish => .fish,
                .terminal_pinyin => .pinyin,
                .terminal_scroll => .scrolled,
                else => .finished,
            });
            terminal.render(&canvas, context);
        },
        .editor_replace => {
            editor.showExample(.replace);
            editor.render(&canvas, context);
        },
        .editor_sentence => {
            editor.showSentence();
            editor.render(&canvas, context);
        },
        .pinyin_notice => {
            editor.showExample(.edit);
            _ = editor.handleKey(.{ .key = .{ .named = .space }, .down = true, .ctrl = true });
            editor.render(&canvas, context);
            const notice: kit.PinyinNotice = .{ .is_open = true };
            notice.draw(&canvas, context.theme);
        },
        .files_picture => {
            try files.goTo("photos", "photo-20261220-101530.png");
            _ = files.handleKey(.{ .key = .{ .named = .enter }, .down = true });
            defer files.close();
            while (files.tickInterval()) |interval| {
                files.tick(interval);
                try io.sleep(.fromMilliseconds(1), .awake);
            }
            files.render(&canvas, context);
        },
        .files_rename => {
            try files.goTo("", "notes.md");
            files.showForm(.rename, "ideas.md");
            files.render(&canvas, context);
        },
        .files_paste, .files_copying => {
            const is_question = picture == .files_paste;
            try files.goTo("", if (is_question) "notes.md" else "photos");
            files.showPaste(if (is_question) .question else .copying);
            try files.goTo("projects", null);
            files.render(&canvas, context);
        },
        .tracker => {
            tracker.showExample(.playing);
            tracker.render(&canvas, context);
        },
        .infrared, .infrared_rename, .infrared_more, .infrared_learn, .infrared_edit, .infrared_delete => {
            infrared.showing(io, switch (picture) {
                .infrared => .{ .slot = 3 },
                .infrared_rename => .{ .slot = 3, .mode = .renaming },
                // Back, on the second page.
                .infrared_more => .{ .page = 1, .slot = 3 },
                // New page focused, with Mute selected.
                .infrared_edit => .{ .slot = 3, .mode = .editing, .item = .new_page },
                // The question before the second page of the TV goes.
                .infrared_delete => .{ .page = 1, .slot = 3, .mode = .confirming, .item = .delete_page },
                else => .{ .slot = 3, .mode = .captured },
            });
            infrared.render(&canvas, context);
        },
        .camera, .gallery => {
            camera.showExample(if (picture == .camera) .zoomed else .gallery);
            camera.render(&canvas, context);
        },
        .recorder, .timed_notes => {
            recorder.showSample(io, if (picture == .recorder) .recording else .notes);
            recorder.render(&canvas, context);
        },
        .scope_tuner, .scope_wave, .scope_spectrum => {
            scope.showSample(io, switch (picture) {
                .scope_tuner => .tuner,
                .scope_wave => .wave,
                else => .spectrum,
            });
            scope.render(&canvas, context);
        },
        .music_cassette, .music_record, .music_minimal, .music_paused, .music_remote_cassette, .music_remote_record, .music_remote_minimal, .music_long_cassette, .music_long_record, .music_long_minimal, .music_songs, .music_sources, .music_visible, .music_question, .music_empty, .music_no_cover => {
            // Both lists have the same names, but for the start.
            const name = @tagName(picture)["music_".len..];
            music_screen.showExample(&music, io, std.meta.stringToEnum(music_screen.Example, name).?);
            music.render(&canvas, context);
        },
        .satellites_list, .satellites_sky, .satellites_radio, .satellites_data, .satellites_place => {
            const name = @tagName(picture)["satellites_".len..];
            satellites_screen.showExample(&satellites, std.meta.stringToEnum(satellites_screen.Example, name).?);
            satellites.render(&canvas, context);
        },
        .aircraft_radar, .aircraft_list, .aircraft_details, .aircraft_missing => {
            const name = @tagName(picture)["aircraft_".len..];
            // It isn't started: a picture needs no program.
            var receiver: kit.rtl_sdr.Receiver = .init(io, &.{});
            aircraft_screen.showExample(&aircraft, std.meta.stringToEnum(aircraft_screen.Example, name).?, &receiver);
            aircraft.render(&canvas, context);
        },
        .radio_fm, .radio_narrow, .radio_stations, .radio_typing, .radio_missing => {
            const name = @tagName(picture)["radio_".len..];
            // The tuner isn't started: a picture needs no program.
            radio_screen.showExample(&radio_app, io, std.meta.stringToEnum(radio_screen.Example, name).?, &radio_tuner);
            radio_app.render(&canvas, context);
        },
        .python_prompt, .go_prompt => {
            runner.io = io;
            runner.showPromptExample(if (picture == .python_prompt) .python else .go, .sketch);
            runner.render(&canvas, context);
        },
        .python_output, .python_output_failed => {
            runner.io = io;
            runner.showOutputExample(.python, if (picture == .python_output) .done else .failed);
            runner.render(&canvas, context);
        },
        .store, .store_details => {
            store.showing(io, "apps/store/sample/store", "apps/store/sample/apps", if (picture == .store) .{} else .{ .details = "pocket-timer", .progress = 40 });
            store.render(&canvas, context);
        },
        .store_official, .store_official_groups, .store_password, .store_password_shown, .store_password_wrong => {
            store.showingOfficial(io, "apps/store/sample/official", switch (picture) {
                .store_official => .list,
                .store_official_groups => .groups,
                .store_password => .password,
                .store_password_shown => .password_shown,
                else => .wrong_password,
            }) catch @panic("the Store's sample is missing");
            store.render(&canvas, context);
        },
    }
}

/// The name of a role as theme files write it.
fn roleName(comptime field: []const u8) []const u8 {
    comptime var name: [field.len]u8 = undefined;
    inline for (field, 0..) |character, index| name[index] = if (character == '_') '-' else character;
    const finished = name;
    return &finished;
}

const color_rows = 6;

/// Renders every colour of a theme next to its role.
fn renderColors(context: kit.Context) void {
    const theme = context.theme;
    canvas.clear(theme.background);
    comptime var count: i32 = 0;
    inline for (comptime std.meta.fieldNames(@TypeOf(theme.*))) |field| {
        if (@FieldType(@TypeOf(theme.*), field) == kit.Color) {
            // Two columns of six have room for all eleven.
            const x = 8 + @divTrunc(count, color_rows) * 158;
            const y = 5 + @mod(count, color_rows) * 27;
            const swatch: kit.Rect = .{ .x = x, .y = y, .w = 26, .h = 24 };
            canvas.fill(swatch, @field(theme, field));
            canvas.stroke(swatch, 1, theme.text);
            kit.mono.draw(&canvas, x + 36, y + 7, comptime roleName(field), theme.name);
            count += 1;
        }
    }
    comptime std.debug.assert(count <= 2 * color_rows);
}

/// Opens the switcher over three programs, each with its last frame.
fn openSwitcher(system: *System) void {
    const theme = kit.BuiltInTheme.default.load();
    const status: kit.widgets.DeviceStatus = .{ .clock = .{ 14, 7 }, .battery = 82, .wifi = 3 };
    const own: kit.Context = .{ .theme = &theme, .status = status };
    var display = Settings.showing(.{}, .display, 1, null);
    var typed_lines = std.mem.tokenizeScalar(u8, calculator_lines, '\n');
    while (typed_lines.next()) |line| _ = calculator.handleKey((kit.Event.parse(line) catch continue).key);
    // GPS records in the background.
    _ = gps.handleKey(.{ .key = .{ .named = .enter }, .down = true });
    for (0..90) |_| gps.tick(1000);
    canvas.setScale(1);
    for (0..switcher_apps.len) |index| {
        switch (index) {
            0 => display.render(&canvas, own),
            1 => calculator.render(&canvas, own),
            else => gps.render(&canvas, own),
        }
        canvas.encodeRgb565(&previews[index]);
    }
    system.home = .init(&switcher_apps);
    const programs = [_]kit.OpenProgram{
        .{ .id = 1, .path = "qubix-settings", .argument = "screen-timeout", .preview = &previews[0], .memory_kib = 9 * 1024 },
        .{ .id = 2, .path = "qubix-calculator", .argument = null, .preview = &previews[1], .memory_kib = 12 * 1024 },
        .{ .id = 3, .path = "qubix-gps", .argument = null, .preview = &previews[2], .memory_kib = 16 * 1024, .background = true },
    };
    system.left(.switcher, 2, &programs);
}

/// Linux as setup finds it in the pictures of failures: the scan finds nothing, connecting and
/// restarting fail, and applying works.
const Failing = struct {
    fn scan(_: *const anyopaque, found: *wifi.Scan) anyerror!void {
        found.* = .{};
    }
    fn connect(_: *const anyopaque, _: *const setups.Choices) anyerror!void {
        return error.NetworkUnreachable;
    }
    fn apply(_: *const anyopaque, _: *const setups.Choices) anyerror!void {}
    fn restart(_: *const anyopaque) anyerror!void {
        return error.DeviceBusy;
    }
    const unused: u8 = 0;
    const linux: setups.Linux = .{ .context = &unused, .scanFn = scan, .connectFn = connect, .applyFn = apply, .restartFn = restart };
};

/// The network the lock screen names.
fn sampleNetwork(buffer: *[32]u8) []const u8 {
    const name = "home";
    @memcpy(buffer[0..name.len], name);
    return buffer[0..name.len];
}

/// Renders a snapshot and returns its frame in RGB565.
fn render(io: std.Io, snapshot: Snapshot, scale: usize) ![]const u8 {
    var system: System = .{ .network_name = sampleNetwork };
    switch (snapshot.apps) {
        .bundled => system.home = .init(&built),
        .installed => system.home = .init(&with_installed),
        // They came after Qubix, so they are on Home.
        .official => system.home = .{ .layout = Layout.arrange(&with_official, "before\n").layout },
        .before => system.home = .init(&with_before),
        .many => system.home = .init(&many_apps),
    }
    // Without one Home looks as it does in the middle of the year.
    if (snapshot.season) |date| system.statusChanged(.{ .date = try .parse(date) });
    system.walkthrough = switch (snapshot.walkthrough) {
        .none => null,
        .first_launch => Walkthrough.atLaunch(.{}, false, .{}),
        .offer => Walkthrough.atLaunch(.{ .greeted = true }, false, .{}),
        // OS setup, as after the greeting on a fresh image.
        .fresh_image => Walkthrough.atLaunch(.{ .greeted = true }, true, .{}),
        .fresh_image_failing => Walkthrough.atLaunch(.{ .greeted = true }, true, .{ .linux = Failing.linux }),
    };
    if (snapshot.example) |stop| _ = system.beginExample(stop);
    calculator = .{};
    // The simulated files of the app, read from the root of the repository.
    network = .{ .io = io, .root = "apps/network/sample" };
    network.refresh();
    gps = .{ .io = io, .source = .{ .replay = .{ .text = gps_screen.sample } } };
    gps.tick(1000); // the first second of the walk
    // Without a file to save to: a picture changes nothing.
    settings = .showing(.{}, null, 0, null);
    files.init(io, "apps/files/sample", null);
    editor.init(io);
    editor.showExample(.view);
    // A screen of the shell, without starting one.
    terminal.showExample(if (snapshot.subject == .terminal_wide) .wide else .shell);
    var environment: kit.Environment = .init();
    if (snapshot.removing != .none) system.all.removed = &removed_apps;
    if (snapshot.subject == .switcher) openSwitcher(&system);
    // The runtime draws this notice, and a picture is made without it.
    var level: ?kit.Level = null;
    var lines = std.mem.tokenizeScalar(u8, snapshot.events, '\n');
    while (lines.next()) |line| {
        if (std.mem.cutPrefix(u8, line, "wait ")) |time| {
            const ms = try std.fmt.parseInt(u32, time, 10);
            if (snapshot.subject == .gps) gps.tick(ms) else system.tick(ms);
            continue;
        }
        const event = try kit.Event.parse(line);
        environment.apply(event);
        settings.statusChanged(environment.status);
        if (event == .level) level = event.level;
        if (event == .modifiers) system.modifiersChanged(event.modifiers);
        if (event == .key) {
            switch (snapshot.subject) {
                .calculator => _ = calculator.handleKey(event.key),
                .gps => _ = gps.handleKey(event.key),
                .settings => _ = settings.handleKey(event.key),
                .files => _ = files.handleKey(event.key),
                .editor => _ = editor.handleKey(event.key),
                else => _ = system.handleKey(event.key),
            }
        }
    }
    if (snapshot.failed) |key| {
        system.front = key;
        system.failed(.{ .exit = 1 });
        system.front = null;
    }
    removing = .{ .place = .{ .io = io, .environment = undefined } };
    power = .{ .io = io };
    if (snapshot.power != .none) {
        system.power = &power;
        power.open(.default);
        if (snapshot.power != .menu) {
            power.stage = .leaving;
            // Since the choice.
            power.waited_ms = if (snapshot.power == .turning_off) 4_000 else 26_000;
        }
    }
    switch (snapshot.removing) {
        .none, .listed => {},
        .offered => system.home.setRemovable(true),
        inline else => |state| {
            system.removing = &removing;
            removing.showSample(@field(Removing.Sample, @tagName(state)), system.all.app(&system.home.layout), &removed_apps);
        },
    }
    canvas.setScale(scale);
    if (snapshot.picture) |picture| {
        try renderPicture(io, picture, environment.context());
        const frame = frame_buffer[0..canvas.frameSize()];
        canvas.encodeRgb565(frame);
        return frame;
    }
    switch (snapshot.subject) {
        .system, .switcher => system.render(&canvas, environment.context()),
        .colors => renderColors(environment.context()),
        .calculator => calculator.render(&canvas, environment.context()),
        .network => network.render(&canvas, environment.context()),
        .gps => gps.render(&canvas, environment.context()),
        .settings => settings.render(&canvas, environment.context()),
        .files => files.render(&canvas, environment.context()),
        .editor => editor.render(&canvas, environment.context()),
        .terminal, .terminal_wide => terminal.render(&canvas, environment.context()),
    }
    if (level) |shown| kit.widgets.drawLevelNotice(&canvas, &environment.theme, shown);
    // The runtime of an app shows this, which isn't part of a snapshot.
    var watch: kit.low_battery.Watch = .{};
    const status = environment.status;
    const warning = watch.follow(if (status.battery_unknown) null else status.battery, status.charging or status.plugged, 0);
    // A few seconds into the count.
    kit.widgets.drawBatteryWarning(&canvas, &environment.theme, if (warning == .count) watch.follow(status.battery, false, 3000) else warning, status);
    if (snapshot.help) |first| {
        const help: kit.help.Layer = .{ .is_open = true, .first = first };
        help.paint(&canvas);
    }
    const frame = frame_buffer[0..canvas.frameSize()];
    canvas.encodeRgb565(frame);
    return frame;
}

/// Encodes a frame as PNG, with the colours that RGB565 leaves.
fn encodePng(gpa: std.mem.Allocator, frame: []const u8, scale: usize) ![]u8 {
    const width = kit.width * scale;
    const height = kit.height * scale;
    const stride = 1 + width * 3; // each row starts with its filter type, 0 for none
    const raw = try gpa.alloc(u8, stride * height);
    defer gpa.free(raw);
    for (0..height) |y| {
        raw[y * stride] = 0;
        for (0..width) |x| {
            const value = std.mem.readInt(u16, frame[(y * width + x) * 2 ..][0..2], .little);
            const red: u8 = @intCast(value >> 11);
            const green: u8 = @intCast((value >> 5) & 0x3F);
            const blue: u8 = @intCast(value & 0x1F);
            raw[y * stride + 1 + x * 3 ..][0..3].* = .{
                red << 3 | red >> 2,
                green << 2 | green >> 4,
                blue << 3 | blue >> 2,
            };
        }
    }

    var packed_data: std.Io.Writer.Allocating = try .initCapacity(gpa, 4096);
    defer packed_data.deinit();
    const window = try gpa.alloc(u8, std.compress.flate.max_window_len);
    defer gpa.free(window);
    var compress: std.compress.flate.Compress = try .init(&packed_data.writer, window, .zlib, .default);
    try compress.writer.writeAll(raw);
    try compress.finish();

    var out: std.Io.Writer.Allocating = .init(gpa);
    errdefer out.deinit();
    try kit.png.writeStart(&out.writer, .{ .width = @intCast(width), .height = @intCast(height), .kind = .rgb });
    try kit.png.writeChunk(&out.writer, "IDAT", packed_data.written());
    try kit.png.writeChunk(&out.writer, "IEND", "");
    return out.toOwnedSlice();
}

/// Saves a snapshot, or compares it with the saved one. Returns whether it matches.
fn process(io: std.Io, gpa: std.mem.Allocator, snapshot: Snapshot, output: Output, save: bool) !bool {
    const here = std.Io.Dir.cwd();
    const png = try encodePng(gpa, try render(io, snapshot, output.scale), output.scale);
    defer gpa.free(png);

    var path_buffer: [128]u8 = undefined;
    const path = try std.fmt.bufPrint(&path_buffer, "{s}/{s}.png", .{ output.folder, snapshot.name });
    if (save) {
        try here.createDirPath(io, output.folder);
        try here.writeFile(io, .{ .sub_path = path, .data = png });
        return true;
    }
    const expected = here.readFileAlloc(io, path, gpa, .limited(4 << 20)) catch |err| {
        std.debug.print("{s}: can't read it ({t})\n", .{ path, err });
        return false;
    };
    defer gpa.free(expected);
    if (std.mem.eql(u8, expected, png)) return true;

    try here.createDirPath(io, differing);
    var new_buffer: [128]u8 = undefined;
    const new_path = try std.fmt.bufPrint(&new_buffer, "{s}/{s}@{d}x.png", .{ differing, snapshot.name, output.scale });
    try here.writeFile(io, .{ .sub_path = new_path, .data = png });
    std.debug.print("{s} differs. The new one is {s}\n", .{ path, new_path });
    return false;
}

pub fn main(init: std.process.Init) !void {
    const arguments = try init.minimal.args.toSlice(init.arena.allocator());
    const save = arguments.len > 1 and std.mem.eql(u8, arguments[1], "save");
    try drawings.read();

    var failures: usize = 0;
    for (snapshots) |snapshot| {
        for (outputs) |output| {
            if (output.for_documents and !snapshot.in_documents) continue;
            if (!try process(init.io, init.gpa, snapshot, output, save)) failures += 1;
        }
    }
    if (failures > 0) {
        std.debug.print("{d} snapshots differ. To accept them: zig build snapshots\n", .{failures});
        std.process.exit(1);
    }
}

/// Lets the program in Terminal run until a row shows the text, or 10 s have passed.
fn waitForRow(row: usize, wanted: []const u8) !void {
    var text: [256]u8 = undefined;
    for (0..1000) |_| {
        _ = terminal.tick(10);
        if (std.mem.eql(u8, terminal.grid.rowText(row, &text), wanted)) return;
        try std.Io.sleep(std.testing.io, .fromMilliseconds(10), .awake);
    }
    return error.Timeout;
}

test "a line copied in Editor pastes into a program in Terminal" {
    if (@import("builtin").os.tag == .windows) return error.SkipZigTest;
    // The two apps are programs of their own: all they share is one file, here in a folder of the
    // test.
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var folder: [1024]u8 = undefined;
    var environment: std.process.Environ.Map = .init(std.testing.allocator);
    defer environment.deinit();
    try environment.put("QUBIX_HOME", folder[0..try directory.dir.realPathFile(std.testing.io, ".", &folder)]);

    editor.init(std.testing.io);
    editor.shareClipboard(&environment);
    editor.showExample(.view);
    _ = editor.handleKey(.{ .key = .{ .character = 'c' }, .down = true, .ctrl = true });

    const argv = [_:null]?[*:0]const u8{ "/bin/sh", "-c", "stty -echo; printf ready; read line; printf '\\n[%s]' \"$line\"; read line" };
    const envp = [_:null]?[*:0]const u8{"PATH=/usr/bin:/bin"};
    terminal.setUp(.{ .path = "/bin/sh", .argv = &argv, .envp = &envp });
    terminal.shareClipboard(std.testing.io, &environment);
    _ = terminal.start();
    try waitForRow(0, "ready");
    // The line end of the copy is the Enter that ends the line.
    _ = terminal.handleKey(.{ .key = .{ .character = 'v' }, .down = true, .ctrl = true });
    try waitForRow(1, "[const area = square(12);]");
    _ = terminal.handleKey(.{ .key = .{ .named = .enter }, .down = true });
}
