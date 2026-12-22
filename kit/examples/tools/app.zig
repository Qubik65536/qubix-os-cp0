//! Tools: a menu of screens, each with its own state. Two of them are counters that count apart.
const kit = @import("kit");
const Contact = @import("screens/contact.zig").Contact;
const Counter = @import("screens/counter.zig").Counter;
const Inventory = @import("screens/inventory.zig").Inventory;
const Preferences = @import("screens/preferences.zig").Preferences;
const Stopwatch = @import("screens/stopwatch.zig").Stopwatch;

/// Enter opens a screen and its Back returns to the same row. The menu forwards keys, frames and
/// time to the open screen only, so a closed stopwatch gets no ticks.
pub const App = kit.MenuApp("Tools", .{
    .counter = kit.page("Counter", Counter),
    .second_counter = kit.page("Counter 2", Counter),
    .inventory = kit.page("Inventory", Inventory),
    .stopwatch = kit.page("Stopwatch", Stopwatch),
    .preferences = kit.page("Preferences", Preferences),
    .contact = kit.page("Contact", Contact),
});
