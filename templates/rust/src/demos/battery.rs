//! Battery: the charge and charging state, as the host reports them.

use crate::demo::{Category, Demo, Info, Reply};
use crate::qubix::{key, Canvas, Context, Font, Hint, Key, Rect};
use crate::ui;

static INFO: Info = Info {
    name: "Battery",
    category: Category::Runtime,
    file: "battery",
    terms: &["battery", "charging", "DeviceStatus", "status"],
    use_case: "Show the real charge. The host sends battery and charging events.",
    keys: "Change the battery and charging in the emulator panel.",
    result: "The next frame shows the new level. At 20% or less the bar turns orange.",
};

pub struct Battery;

impl Demo for Battery {
    fn info(&self) -> &'static Info {
        &INFO
    }

    fn handle_key(&mut self, key: &Key) -> Reply {
        if key.down && key.is(key::ESC) {
            return Reply::Leave;
        }
        Reply::Stay
    }

    fn render(&self, canvas: &mut Canvas, context: &Context) {
        let theme = context.theme();
        let status = &context.status;
        canvas.stroke(Rect::new(20, 40, 120, 50), 2, theme.main);
        canvas.fill(Rect::new(140, 55, 6, 20), theme.main);
        let level = status.battery as i32 * 112 / 100;
        let color = if status.battery <= 20 { theme.highlight } else { theme.main };
        canvas.fill(Rect::new(24, 44, level, 42), color);
        canvas.text_in(Font::Clock, 166, 50, &format!("{}%", status.battery), theme.name);
        canvas.text(20, 104, if status.charging { "charging" } else { "on battery" }, theme.text);
        ui::paragraph(canvas, 122, "Change both in the emulator panel.", theme.text);
        canvas.title_bar("battery");
        canvas.hint_bar(&[Hint { key: "esc", action: "back" }], 0, 0);
    }
}
