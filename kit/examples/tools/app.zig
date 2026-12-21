//! Tools: a menu of screens, each with its own state. Two of them are counters that count apart.
const kit = @import("kit");
const Contact = @import("screens/contact.zig").Contact;
const Counter = @import("screens/counter.zig").Counter;
const Inventory = @import("screens/inventory.zig").Inventory;
const Preferences = @import("screens/preferences.zig").Preferences;
const Stopwatch = @import("screens/stopwatch.zig").Stopwatch;

/// Enter opens a screen and its Back returns to the same row. The menu forwards keys, frames and
/// time to the open screen only, so a closed stopwatch gets no ticks.
pub const App = kit.MenuApp("tools", .{
    .counter = kit.page("counter", Counter),
    .second_counter = kit.page("counter 2", Counter),
    .inventory = kit.page("inventory", Inventory),
    .stopwatch = kit.page("stopwatch", Stopwatch),
    .preferences = kit.page("preferences", Preferences),
    .contact = kit.page("contact", Contact),
});
