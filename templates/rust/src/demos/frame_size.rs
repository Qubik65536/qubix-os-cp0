//! Frame size: the bytes of one frame at each render scale.

use crate::demo::{Category, Demo, Info, Reply};
use crate::qubix::{key, Canvas, Context, Hint, Key, HEIGHT, WIDTH};
use crate::ui::{self, Direction};

static INFO: Info = Info {
    name: "Frame size",
    category: Category::Drawing,
    file: "frame_size",
    terms: &["frameSize", "scale", "setScale", "resolution"],
    use_case: "Apps draw in 320 by 170 logical pixels. The host may ask for more.",
    keys: "Z/C picks a scale. Change the zoom in the emulator panel too.",
    result: "Twice the scale means four times the bytes.",
};

pub struct FrameSize {
    chosen: i32,
}

impl Default for FrameSize {
    fn default() -> Self {
        FrameSize { chosen: 1 }
    }
}

impl Demo for FrameSize {
    fn info(&self) -> &'static Info {
        &INFO
    }

    fn handle_key(&mut self, key: &Key) -> Reply {
        if !key.down {
            return Reply::Stay;
        }
        if key.is(key::ESC) {
            return Reply::Leave;
        }
        match ui::direction(key) {
            Some(Direction::Left | Direction::Up) => self.chosen = (self.chosen - 1).max(1),
            Some(Direction::Right | Direction::Down) => self.chosen = (self.chosen + 1).min(4),
            None => {}
        }
        Reply::Stay
    }

    fn render(&self, canvas: &mut Canvas, context: &Context) {
        let theme = context.theme();
        for scale in 1..5 {
            let bytes = WIDTH * HEIGHT * scale * scale * 2;
            let line = format!("{}x  {:>4} by {:>3}  {:>7} bytes", scale, WIDTH * scale, HEIGHT * scale, bytes);
            let color = if scale == self.chosen { theme.highlight } else { theme.name };
            canvas.text(ui::LEFT, 28 + (scale - 1) * 18, &line, color);
        }
        let this = format!("this frame: {}x, {} bytes", canvas.scale(), canvas.frame_size());
        canvas.text(ui::LEFT, 110, &this, theme.text);
        ui::paragraph(canvas, 126, "The emulator's zoom changes the scale.", theme.text);
        canvas.title_bar("frame size");
        canvas.hint_bar(&[Hint { key: "z/c", action: "scale" }, Hint { key: "esc", action: "back" }], 0, 0);
    }
}
