//! What a demo gives the catalogue: a description for its list and guide, and its functions.

const std = @import("std");
const kit = @import("kit");

/// Where a demo is listed. The kit's examples fill the first page, the proposed controls the second.
pub const Category = enum {
    widgets,
    input,
    drawing,
    style,
    runtime,
    recipes,
    actions,
    fields,
    navigation,
    feedback,
    views,
    data,

    pub fn title(self: Category) []const u8 {
        return switch (self) {
            .widgets => "Widgets",
            .input => "Input",
            .drawing => "Drawing",
            .style => "Style",
            .runtime => "Runtime",
            .recipes => "Recipes",
            .actions => "Actions",
            .fields => "Fields",
            .navigation => "Navigation",
            .feedback => "Feedback",
            .views => "Views",
            .data => "Data",
        };
    }

    pub fn icon(self: Category) kit.Icon {
        return switch (self) {
            .input => .keyboard,
            inline else => |category| @field(kit.Icon, @tagName(category)),
        };
    }
};

/// What the guide shows. Keep each part to a sentence or two: the screen has nine lines.
pub const Info = struct {
    name: []const u8,
    category: Category,
    /// Other words that find this demo in search, such as kit functions or other names.
    terms: []const []const u8 = &.{},
    /// When you would use it.
    use: []const u8,
    /// Which keys to try.
    keys: []const u8,
    /// What to check afterwards.
    result: []const u8,
};

/// After a key: keep the demo open, or go back to the list.
pub const Reply = enum { stay, leave };

fn lowercase(comptime text: []const u8) []const u8 {
    comptime var buffer: [text.len]u8 = undefined;
    _ = std.ascii.lowerString(&buffer, text);
    const result = buffer;
    return &result;
}

/// What a demo written as a struct says about itself: see Demo.of.
pub const About = struct { info: Info, file: []const u8 };

pub const Demo = struct {
    info: Info,
    /// The name in lowercase, as the title bar shows names.
    title: []const u8,
    /// The source, without folder and extension: "title_bar" is src/demos/title_bar.zig.
    file: []const u8,
    /// Gets every key event, including releases.
    handleKey: *const fn (event: kit.KeyEvent) Reply,
    /// Says what is on the screen, under the demo's title.
    view: *const fn (ui: *kit.Ui) void,
    /// For animations: milliseconds until the next tick, or none while the demo rests.
    tickInterval: ?*const fn () ?u32 = null,
    tick: ?*const fn (elapsed_ms: u32) void = null,

    /// A demo written as a struct whose fields are its state, with
    ///
    ///     pub fn handleKey(self: *T, event: kit.KeyEvent) Reply
    ///     pub fn view(self: *const T, ui: *kit.Ui) void
    ///
    /// and tickInterval and tick if it animates. The catalogue keeps one of each, so a demo
    /// keeps its state while you look elsewhere. The title bar shows the demo's name, in
    /// lowercase as titles are, unless the view sets another.
    pub fn of(comptime T: type, about: About) Demo {
        const Instance = struct {
            var state: T = .{};
            const title = lowercase(about.info.name);

            fn handleKey(event: kit.KeyEvent) Reply {
                return state.handleKey(event);
            }

            fn view(ui: *kit.Ui) void {
                ui.title(title);
                state.view(ui);
            }

            fn tickInterval() ?u32 {
                return state.tickInterval();
            }

            fn tick(elapsed_ms: u32) void {
                state.tick(elapsed_ms);
            }
        };
        const animates = @hasDecl(T, "tick");
        return .{
            .info = about.info,
            .file = about.file,
            .handleKey = Instance.handleKey,
            .title = Instance.title,
            .view = Instance.view,
            .tickInterval = if (animates) Instance.tickInterval else null,
            .tick = if (animates) Instance.tick else null,
        };
    }
};
