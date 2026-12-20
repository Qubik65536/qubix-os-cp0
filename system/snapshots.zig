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
const System = @import("system.zig").System;

const differing = "zig-out/snapshots";

const Output = struct { folder: []const u8, scale: usize, for_documents: bool = false };
const outputs = [_]Output{
    .{ .folder = "system/snapshots", .scale = 1 },
    .{ .folder = "docs/pictures", .scale = 4, .for_documents = true },
};

const Snapshot = struct {
    name: []const u8,
    /// The events that lead to this screen, in the text protocol. "wait 600" lets time pass.
    events: []const u8,
    subject: enum { system, colors, calculator, network, gps, settings, files, editor, terminal, terminal_wide } = .system,
    /// With two installed apps after the built-in pages.
    installed: bool = false,
    in_documents: bool = true,
};

const device = "clock 14:07\ndate 2026-12-18\nuptime 192\nbattery 82\nwifi 3\n";
const lock = "key down tab\nwait 600\nkey up tab\n";
const scrambled = "wait 6240\n";
const second_page = "key down right\nkey down right\nkey down right\n";
const installed_page = second_page ++ second_page;

/// Lets that many seconds pass, one at a time.
fn seconds(comptime count: usize) []const u8 {
    comptime var events: []const u8 = "";
    inline for (0..count) |_| events = events ++ "wait 1000\n";
    return events;
}

/// Typed into Calculator, a line at a time.
const calculator_lines = typed("square(x) = x^2") ++ typed("square(12)") ++ typed("r = 2") ++ typed("pi * r^2") ++ typed("1 / 0");

/// The events that type a line and press Enter.
fn typed(comptime line: []const u8) []const u8 {
    comptime var events: []const u8 = "";
    inline for (line) |character| events = events ++ (if (character == ' ') "key down space\n" else "key down " ++ [_]u8{character} ++ "\n");
    return events ++ "key down enter\n";
}

const sample_installed = [_]apps.App{
    .{ .icon = .apps, .name = "christmas-tree", .program = "app" },
    .{ .icon = .tools, .name = "pixel-pet", .program = "app" },
};
const with_installed = apps.built_in ++ [_][]const apps.App{&sample_installed};

const snapshots = [_]Snapshot{
    .{ .name = "home", .events = device },
    .{ .name = "home-orange", .events = device ++ "theme orange\n", .in_documents = false },
    .{ .name = "home-second-page", .events = device ++ second_page },
    .{ .name = "home-second-page-orange", .events = device ++ "theme orange\n" ++ second_page },
    .{ .name = "placeholder", .events = device ++ "key down enter\n", .in_documents = false },
    .{ .name = "search", .events = device ++ "key down space\nkey down s\n" },
    .{ .name = "search-orange", .events = device ++ "theme orange\nkey down space\nkey down s\n", .in_documents = false },
    .{ .name = "search-nothing", .events = device ++ "key down space\nkey down q\n", .in_documents = false },
    .{ .name = "lock-solved", .events = device ++ lock, .in_documents = false },
    .{ .name = "lock", .events = device ++ "cap lora\n" ++ lock ++ scrambled },
    .{ .name = "lock-turning", .events = device ++ "charging on\n" ++ lock ++ scrambled ++ "wait 1030\nkey down tab\n", .in_documents = false },
    .{ .name = "lock-orange", .events = device ++ "cap lora\ntheme orange\n" ++ lock ++ scrambled ++ "wait 1030\n" },
    .{ .name = "colours", .events = "", .subject = .colors },
    .{ .name = "colours-orange", .events = "theme orange\n", .subject = .colors },
    .{ .name = "full-battery", .events = "clock 00:00\nbattery 100\ncharging on\nwifi 0\n", .in_documents = false },
    .{ .name = "home-installed", .events = device ++ installed_page, .installed = true },
    .{ .name = "calculator", .events = device ++ calculator_lines, .subject = .calculator },
    .{ .name = "network", .events = device, .subject = .network },
    .{ .name = "gps", .events = device ++ "key down enter\n" ++ seconds(75), .subject = .gps },
    .{ .name = "gps-trip", .events = device ++ "key down enter\n" ++ seconds(75) ++ "key down c\nkey down c\n", .subject = .gps, .in_documents = false },
    .{ .name = "settings", .events = device, .subject = .settings },
    .{ .name = "settings-display", .events = device ++ "key down enter\nkey down x\n", .subject = .settings },
    .{ .name = "settings-order", .events = device ++ "key down x\nkey down x\nkey down x\nkey down x\nkey down x\nkey down enter\nkey down 3\n", .subject = .settings },
    .{ .name = "files", .events = device, .subject = .files },
    .{ .name = "editor", .events = device, .subject = .editor },
    .{ .name = "editor-edit", .events = device ++ "key down enter\n", .subject = .editor },
    .{ .name = "editor-find", .events = device ++ "key down ctrl+f\nkey down s\nkey down q\nkey down u\nkey down a\nkey down r\nkey down e\n", .subject = .editor },
    .{ .name = "terminal", .events = device, .subject = .terminal },
    .{ .name = "terminal-wide", .events = device, .subject = .terminal_wide },
    .{ .name = "files-folder", .events = device ++ "key down x\nkey down enter\nkey down enter\n", .subject = .files, .in_documents = false },
};

var canvas: kit.Canvas = .{};
var calculator: Calculator = .{};
var network: Network = undefined;
var gps: gps_screen.Gps = undefined;
var settings: Settings = .{};
// Large: a folder's entries and its paths.
var files: Files = undefined;
var editor: Editor = undefined;
var terminal: Terminal = undefined;
var frame_buffer: [kit.max_frame_size]u8 = undefined;

/// The name of a role as theme files write it.
fn roleName(comptime field: []const u8) []const u8 {
    comptime var name: [field.len]u8 = undefined;
    inline for (field, 0..) |character, index| name[index] = if (character == '_') '-' else character;
    const finished = name;
    return &finished;
}

/// Renders every colour of a theme next to its role.
fn renderColors(context: kit.Context) void {
    const theme = context.theme;
    canvas.clear(theme.background);
    comptime var count: i32 = 0;
    inline for (comptime std.meta.fieldNames(@TypeOf(theme.*))) |field| {
        if (@FieldType(@TypeOf(theme.*), field) == kit.Color) {
            const x = 8 + @divTrunc(count, 5) * 158;
            const y = 8 + @mod(count, 5) * 32;
            const swatch: kit.Rect = .{ .x = x, .y = y, .w = 26, .h = 26 };
            canvas.fill(swatch, @field(theme, field));
            canvas.stroke(swatch, 1, theme.text);
            kit.mono.draw(&canvas, x + 36, y + 8, comptime roleName(field), theme.name);
            count += 1;
        }
    }
}

/// Renders a snapshot and returns its frame in RGB565.
fn render(io: std.Io, snapshot: Snapshot, scale: usize) ![]const u8 {
    var system: System = .{};
    if (snapshot.installed) system.home.pages = &with_installed;
    calculator = .{};
    // The simulated files of the app, read from the root of the repository.
    network = .{ .io = io, .root = "apps/network/sample" };
    network.refresh();
    gps = .{ .io = io, .source = .{ .replay = .{ .text = gps_screen.sample } } };
    gps.tick(1000); // the first second of the walk
    // Without a file to save to: a picture changes nothing.
    settings = .{};
    files.init(io, "apps/files/sample", null);
    editor.init(io);
    editor.showExample(.view);
    // A screen of the shell, without starting one.
    terminal.showExample(if (snapshot.subject == .terminal_wide) .wide else .shell);
    var environment: kit.Environment = .init();
    var lines = std.mem.tokenizeScalar(u8, snapshot.events, '\n');
    while (lines.next()) |line| {
        if (std.mem.cutPrefix(u8, line, "wait ")) |time| {
            const ms = try std.fmt.parseInt(u32, time, 10);
            if (snapshot.subject == .gps) gps.tick(ms) else system.tick(ms);
            continue;
        }
        const event = try kit.Event.parse(line);
        environment.apply(event);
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
    canvas.setScale(scale);
    switch (snapshot.subject) {
        .system => system.render(&canvas, environment.context()),
        .colors => renderColors(environment.context()),
        .calculator => calculator.render(&canvas, environment.context()),
        .network => network.render(&canvas, environment.context()),
        .gps => gps.render(&canvas, environment.context()),
        .settings => settings.render(&canvas, environment.context()),
        .files => files.render(&canvas, environment.context()),
        .editor => editor.render(&canvas, environment.context()),
        .terminal, .terminal_wide => terminal.render(&canvas, environment.context()),
    }
    const frame = frame_buffer[0..canvas.frameSize()];
    canvas.encodeRgb565(frame);
    return frame;
}

fn writeChunk(out: *std.Io.Writer, kind: *const [4]u8, data: []const u8) !void {
    try out.writeInt(u32, @intCast(data.len), .big);
    try out.writeAll(kind);
    try out.writeAll(data);
    var sum = std.hash.Crc32.init();
    sum.update(kind);
    sum.update(data);
    try out.writeInt(u32, sum.final(), .big);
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
    try out.writer.writeAll("\x89PNG\r\n\x1a\n");
    var header: [13]u8 = undefined;
    std.mem.writeInt(u32, header[0..4], @intCast(width), .big);
    std.mem.writeInt(u32, header[4..8], @intCast(height), .big);
    header[8..13].* = .{ 8, 2, 0, 0, 0 }; // 8 bits for each of red, green and blue
    try writeChunk(&out.writer, "IHDR", &header);
    try writeChunk(&out.writer, "IDAT", packed_data.written());
    try writeChunk(&out.writer, "IEND", "");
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
