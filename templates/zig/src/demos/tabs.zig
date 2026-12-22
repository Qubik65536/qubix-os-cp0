//! Tabs: several documents in one place. Ctrl+Tab moves to the next.

const kit = @import("kit");
const Demo = @import("../demo.zig").Demo;
const Reply = @import("../demo.zig").Reply;
const Control = @import("../control.zig").Control;

const documents = [_][]const u8{ "Main", "Notes", "Log" };

const Tabs = struct {
    control: Control(enum { normal, modified, disabled }) = .{},
    documents: kit.TabsState = .{},

    /// The guide picked another state.
    pub fn stateChanged(self: *Tabs) void {
        self.documents.disabled = self.control.disabled();
    }

    pub fn handleKey(self: *Tabs, event: kit.KeyEvent) Reply {
        if (self.control.handleKey(event)) |reply| return reply;
        const next = event.is(.tab) and event.ctrl;
        const moved = if (next) self.documents.next(documents.len) else self.documents.handleKey(event, documents.len);
        if (moved) |outcome| if (outcome == .disabled) {
            _ = self.control.refused();
        };
        return .stay;
    }

    pub fn view(self: *const Tabs, ui: *kit.Ui) void {
        // An asterisk marks the modified document.
        const labels = [_][]const u8{ "Main", if (self.control.state() == .modified) "Notes*" else "Notes", "Log" };
        self.control.view(ui, &.{
            .{ .key = "Ctrl+Tab", .action = "Next" },
            .{ .key = "Z/C", .action = "Move" },
        }, ui.column().fillWidth().children(.{
            ui.tabs(&self.documents, &labels, .{}),
            ui.column().border(.main).padding(.large).child(ui.text(documents[self.documents.selected])),
        }));
    }
};

pub const demo = Demo.of(Tabs, .{
    .info = .{
        .name = "Tabs",
        .category = .navigation,
        .kind = .component,
        .api = &.{ "ui.tabs", "TabsState", "TabsState.next" },
        .terms = &.{ "documents", "ctrl+tab", "pages" },
        .use = "Keep several documents or views in one place, as in Editor.",
        .keys = "Ctrl+Tab or Z/C switches.",
        .result = "An asterisk marks a modified document.",
    },
    .file = "tabs",
});
