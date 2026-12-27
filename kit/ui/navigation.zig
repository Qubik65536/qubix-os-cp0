//! Navigation: the screens of an app that open from one place, such as a menu, each with its own
//! state for as long as the app runs. One screen is open at a time; it gets the keys, the frames
//! and the time, and its Back returns to where it was opened from. Any other action, such as
//! quit, goes on to the runtime.
//!
//! A standard menu of the screens is one declaration:
//!
//!     pub const App = kit.MenuApp("tools", .{
//!         .counter = kit.page("counter", Counter),
//!         .second_counter = kit.page("counter 2", Counter),
//!         .stopwatch = kit.page("stopwatch", Stopwatch),
//!     });
//!
//! An app with a home of its own keeps a kit.Navigation, opens a screen with open(.counter),
//! and gives a key to its home when handleKey returns null. Work that goes on after a screen
//! closes, such as a recording, belongs to the app: closing a screen starts, pauses or ends
//! nothing, and a closed screen gets no time.
//!
//! When the app leaves the front, the open screen gets the releases of the keys still down, and
//! hears it when it has `pub fn focused(self: *Screen, on: bool) void`. kit.MenuApp does that by
//! itself. An app with a kit.Navigation of its own calls navigation.focused(on) in its focused.

const std = @import("std");
const Action = @import("../app.zig").Action;
const events = @import("../event.zig");
const HeldKeys = @import("../held_keys.zig").HeldKeys;
const widgets = @import("../widgets.zig");
const builders = @import("builder.zig");
const components = @import("components.zig");
const keys = @import("keys.zig");
const screen_padding = @import("ui.zig").screen_padding;

const KeyEvent = events.KeyEvent;
const Builder = builders.Builder;
const Screen = builders.Screen;

/// A screen that opens from a menu: its name in the menu and its type, which has handleKey and
/// a view that returns a kit.Screen, and may have tickInterval and tick, and focused.
pub const Page = struct { label: []const u8, Screen: type };

pub fn page(comptime label: []const u8, comptime Type: type) Page {
    return .{ .label = label, .Screen = Type };
}

/// The rows of a list that fit in the content box of the standard screen.
const menu_rows = @divTrunc(widgets.content.h - screen_padding.top - screen_padding.bottom, components.row_height);

/// The screens of a declaration of pages, one state for each, even for two of the same type.
pub fn Navigation(comptime pages: anytype) type {
    const Declared = @TypeOf(pages);
    const names = @typeInfo(Declared).@"struct".field_names;
    const Screens = screens: {
        var types: [names.len]type = undefined;
        var attributes: [names.len]std.builtin.Type.Struct.FieldAttributes = undefined;
        for (names, &types, &attributes) |name, *Type, *attribute| {
            const Shown = @field(pages, name).Screen;
            if (@hasDecl(Shown, "tick") != @hasDecl(Shown, "tickInterval"))
                @compileError("page ." ++ name ++ " needs both tick and tickInterval, or neither");
            const initial: Shown = .{};
            Type.* = Shown;
            attribute.* = .{ .default_value_ptr = &initial };
        }
        break :screens @Struct(.auto, null, names, &types, &attributes);
    };

    return struct {
        const Self = @This();

        /// The pages, by the names they were declared with.
        pub const Id = std.meta.FieldEnum(Declared);
        pub const count = names.len;
        /// Each page's name for a menu, in the order of the declaration.
        pub const labels: [names.len][]const u8 = labels: {
            var all: [names.len][]const u8 = undefined;
            for (names, &all) |name, *label| label.* = @field(pages, name).label;
            break :labels all;
        };

        screens: Screens = .{},
        /// The open page. None: the home has the screen.
        current: ?Id = null,
        /// The keys pressed since the last change of page: only theirs repeat and release.
        held: HeldKeys = .{},

        /// The state of a page, whether it is open or not.
        pub fn screen(self: anytype, comptime id: Id) @TypeOf(&@field(self.screens, @tagName(id))) {
            return &@field(self.screens, @tagName(id));
        }

        /// Closes the open page: the home has the screen again. The page gets the releases of
        /// the keys still down, to end what they started, and keeps its state.
        pub fn close(self: *Self) void {
            const id = self.current orelse return;
            const releases = self.held.handOver();
            switch (id) {
                inline else => |each| for (releases.all()) |release| {
                    _ = self.screen(each).handleKey(release);
                },
            }
            self.current = null;
        }

        /// Opens a page, and closes the one that is open first, also when it is the same one. A key
        /// that is down now, such as the Enter that opened it, gives it nothing until it is pressed
        /// again.
        pub fn open(self: *Self, id: Id) void {
            self.close();
            // Without an open page the keys that are down are the home's.
            _ = self.held.handOver();
            self.current = id;
        }

        /// Back from the page closes it; any other action goes on.
        fn after(self: *Self, action: Action) Action {
            if (action != .back) return action;
            self.close();
            return .none;
        }

        /// Gives a key to the open page and returns what is left of its action. Null when no
        /// page is open: the key is the home's.
        pub fn handleKey(self: *Self, event: KeyEvent) ?Action {
            const own = self.held.filter(event) orelse return .none;
            const id = self.current orelse return null;
            return switch (id) {
                inline else => |each| self.after(self.screen(each).handleKey(own)),
            };
        }

        /// The open page's screen, as it returns it. Null when the home has the screen.
        pub fn view(self: *const Self, b: Builder) ?Screen {
            const id = self.current orelse return null;
            return switch (id) {
                inline else => |each| self.screen(each).view(b),
            };
        }

        /// When the open page wants time. A closed page gets none.
        pub fn tickInterval(self: *const Self) ?u32 {
            const id = self.current orelse return null;
            switch (id) {
                inline else => |each| {
                    const shown = self.screen(each);
                    return if (@hasDecl(@TypeOf(shown.*), "tickInterval")) shown.tickInterval() else null;
                },
            }
        }

        /// The app has left the front, or is back. The open page first gets the releases of the keys
        /// still down, as those come up elsewhere, and then hears it, if it has focused.
        pub fn focused(self: *Self, on: bool) void {
            const releases = self.held.handOver();
            self.held.forget();
            const id = self.current orelse return;
            switch (id) {
                inline else => |each| {
                    const shown = self.screen(each);
                    for (releases.all()) |release| _ = shown.handleKey(release);
                    if (@hasDecl(@TypeOf(shown.*), "focused")) shown.focused(on);
                },
            }
        }

        pub fn tick(self: *Self, elapsed_ms: u32) Action {
            const id = self.current orelse return .none;
            switch (id) {
                inline else => |each| {
                    const shown = self.screen(each);
                    if (!@hasDecl(@TypeOf(shown.*), "tick")) return .none;
                    const result = shown.tick(elapsed_ms);
                    return if (@TypeOf(result) == Action) self.after(result) else .none;
                },
            }
        }
    };
}

/// An app that is a menu of pages: F/X choose one, Enter opens it, and its Back returns to the
/// same row. Esc on the menu goes back, which at the root ends the app.
pub fn MenuApp(comptime title: []const u8, comptime pages: anytype) type {
    return struct {
        const Self = @This();

        pub const Pages = Navigation(pages);

        navigation: Pages = .{},
        menu: keys.ListState = .{ .rows = menu_rows, .keys = keys.ListState.default_keys.relabel(.back, "Quit") },

        pub fn handleKey(self: *Self, event: KeyEvent) Action {
            if (self.navigation.handleKey(event)) |action| return action;
            switch (self.menu.handleKey(event, Pages.count) orelse return .none) {
                .select => {},
                .confirm => |index| self.navigation.open(@fromBackingInt(@intCast(index))),
                .cancel => return .back,
            }
            return .none;
        }

        pub fn tickInterval(self: *const Self) ?u32 {
            return self.navigation.tickInterval();
        }

        pub fn tick(self: *Self, elapsed_ms: u32) Action {
            return self.navigation.tick(elapsed_ms);
        }

        /// See Navigation.focused.
        pub fn focused(self: *Self, on: bool) void {
            self.navigation.focused(on);
        }

        /// The open page as it returns itself, or the menu.
        pub fn view(self: *const Self, b: Builder) Screen {
            if (self.navigation.view(b)) |shown| return shown;
            return .{
                .title = title,
                .body = b.list(&self.menu, &Pages.labels, .{ .scroll_bar = true }),
                .hints = self.menu.hints(Pages.count),
            };
        }
    };
}
