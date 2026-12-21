//! Tools: a menu that opens one of its screens. It routes keys, frames and time to the open one.
const kit = @import("kit");
const Counter = @import("screens/counter.zig").Counter;
const Inventory = @import("screens/inventory.zig").Inventory;
const Stopwatch = @import("screens/stopwatch.zig").Stopwatch;

pub const App = struct {
    pub const Route = enum { home, counter, second_counter, inventory, stopwatch };

    const tools = [_]Route{ .counter, .second_counter, .inventory, .stopwatch };
    const labels = [_][]const u8{ "counter", "counter 2", "inventory", "stopwatch" };

    const keys = kit.Bindings(enum { up, down, open, quit }).init(.{
        .up = .repeatable(.up, ""),
        .down = .repeatable(.down, ""),
        .open = .press(.enter, "open"),
        .quit = .press(.esc, "quit"),
    }).group(.up, .down, "select");

    route: Route = .home,
    menu: kit.ListState = .{},
    /// Each screen keeps its state while another is open, so the two counters count apart.
    counter: Counter = .{},
    second_counter: Counter = .{},
    inventory: Inventory = .{},
    stopwatch: Stopwatch = .{},

    fn homeKey(self: *App, event: kit.KeyEvent) kit.Action {
        switch (keys.match(event) orelse return .none) {
            .up => self.menu.selected -|= 1,
            .down => self.menu.selected = @min(self.menu.selected + 1, tools.len - 1),
            .open => self.route = tools[self.menu.selected],
            .quit => return .quit,
        }
        return .none;
    }

    /// Back from a screen returns to the menu, on the same row. Any other action, such as
    /// quit, goes on to the runtime.
    pub fn handleKey(self: *App, event: kit.KeyEvent) kit.Action {
        const action = switch (self.route) {
            .home => return self.homeKey(event),
            .counter => self.counter.handleKey(event),
            .second_counter => self.second_counter.handleKey(event),
            .inventory => self.inventory.handleKey(event),
            .stopwatch => self.stopwatch.handleKey(event),
        };
        if (action != .back) return action;
        self.route = .home;
        return .none;
    }

    /// Only the open stopwatch asks for time: the menu and the other screens need none.
    pub fn tickInterval(self: *const App) ?u32 {
        return if (self.route == .stopwatch) self.stopwatch.tickInterval() else null;
    }

    pub fn tick(self: *App, elapsed_ms: u32) void {
        if (self.route == .stopwatch) self.stopwatch.tick(elapsed_ms);
    }

    /// The open screen, as it returns itself: no second title or layer is added.
    pub fn view(self: *const App, b: kit.Builder) kit.Screen {
        return switch (self.route) {
            .home => .{ .title = "tools", .body = b.list(&self.menu, &labels, .{}), .hints = keys.hints() },
            .counter => self.counter.view(b),
            .second_counter => self.second_counter.view(b),
            .inventory => self.inventory.view(b),
            .stopwatch => self.stopwatch.view(b),
        };
    }
};
