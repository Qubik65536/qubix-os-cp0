//! What a demo gives the catalogue: a description for its list and guide, and its functions.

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

pub const Demo = struct {
    info: Info,
    /// The source, without folder and extension: "title_bar" is src/demos/title_bar.zig.
    file: []const u8,
    /// Gets every key event, including releases.
    handleKey: *const fn (event: kit.KeyEvent) Reply,
    render: *const fn (canvas: *kit.Canvas, context: kit.Context) void,
    /// For animations: milliseconds until the next tick, or none while the demo rests.
    tickInterval: ?*const fn () ?u32 = null,
    tick: ?*const fn (elapsed_ms: u32) void = null,
};
