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

/// What a demo is, which says what a developer takes from it. The guide shows it above the
/// source.
pub const Kind = enum {
    /// The kit draws it, and the demo gives it values and keys.
    component,
    /// The kit does the work, such as reading keys or drawing pixels, and the demo shows it.
    helper,
    /// The demo builds it from simpler parts of the kit: copy its file and change it.
    recipe,
    /// The demo pretends the effect, such as a copy that goes nowhere, to show how it would look.
    simulation,

    pub fn label(self: Kind) []const u8 {
        return switch (self) {
            .component => "Kit component",
            .helper => "Kit helper",
            .recipe => "Recipe: built in this file",
            .simulation => "Simulation: the effect is pretend",
        };
    }
};

/// What the guide shows. Keep each part to a sentence or two: the screen has nine lines.
pub const Info = struct {
    name: []const u8,
    category: Category,
    kind: Kind,
    /// The public names of the kit that the demo uses, as Zig spells them, such as ListState
    /// and ui.list. Search finds them in any spelling: list_window finds listWindow.
    api: []const []const u8 = &.{},
    /// Other words that find this demo in search, such as other names for it.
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
    /// Back to how the demo starts, for a run that must start the same each time.
    reset: *const fn () void,
    /// The states of a control demo, which its guide picks. Empty for other demos.
    states: []const []const u8 = &.{},
    /// The state shown, and a change of it.
    state: ?*const fn () usize = null,
    pick: ?*const fn (index: usize) void = null,

    /// A demo written as a struct whose fields are its state, with
    ///
    ///     pub fn handleKey(self: *T, event: kit.KeyEvent) Reply
    ///     pub fn view(self: *const T, ui: *kit.Ui) void
    ///
    /// and tickInterval and tick if it animates. The catalogue keeps one of each, so a demo
    /// keeps its state while you look elsewhere. The title bar shows the demo's name, in
    /// lowercase as titles are, unless the view sets another.
    ///
    /// A control demo has a field `control` (see control.zig), whose states its guide picks.
    /// After a pick the catalogue calls `pub fn stateChanged(self: *T) void` if the demo has
    /// one, to set what the new state starts with.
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

            fn reset() void {
                state = .{};
            }

            fn current() usize {
                return state.control.index();
            }

            fn pick(index: usize) void {
                state.control.select(index);
                if (@hasDecl(T, "stateChanged")) state.stateChanged();
            }
        };
        const animates = @hasDecl(T, "tick");
        const controlled = @hasField(T, "control");
        return .{
            .info = about.info,
            .file = about.file,
            .handleKey = Instance.handleKey,
            .title = Instance.title,
            .view = Instance.view,
            .tickInterval = if (animates) Instance.tickInterval else null,
            .tick = if (animates) Instance.tick else null,
            .reset = Instance.reset,
            .states = if (controlled) &@FieldType(T, "control").names else &.{},
            .state = if (controlled) Instance.current else null,
            .pick = if (controlled) Instance.pick else null,
        };
    }
};
