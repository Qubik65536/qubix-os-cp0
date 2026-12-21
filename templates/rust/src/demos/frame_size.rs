//! Frame size: the bytes of one frame at each render scale.

use crate::demo::{Category, Demo, Info, Kind, Reply};
use qubix::{key, nav, Hint, Key, Nav, Role, Space, Ui, HEIGHT, WIDTH};

pub static INFO: Info = Info {
    name: "Frame size",
    category: Category::Drawing,
    kind: Kind::Helper,
    api: &["Canvas.frameSize", "width", "height"],
    terms: &["scale", "setScale", "resolution"],
    use_case: "Apps draw in 320 by 170 logical pixels. The host may ask for more.",
    keys: "Z/C picks a scale. Change the zoom in the emulator panel too.",
    result: "Twice the scale means four times the bytes.",
};

/// Bytes of a pixel in RGB565.
const PIXEL_BYTES: i32 = 2;
/// The scales the emulator may ask for. The device stays at 1.
const LARGEST_SCALE: i32 = 4;

pub struct FrameSize {
    chosen: i32,
}

impl Default for FrameSize {
    fn default() -> Self {
        FrameSize { chosen: 1 }
    }
}

impl Demo for FrameSize {
    fn handle_key(&mut self, key: &Key) -> Reply {
        if !key.down {
            return Reply::Stay;
        }
        if key.is(key::ESC) {
            return Reply::Leave;
        }
        match nav(key) {
            Some(Nav::Left | Nav::Up) => self.chosen = (self.chosen - 1).max(1),
            Some(Nav::Right | Nav::Down) => self.chosen = (self.chosen + 1).min(LARGEST_SCALE),
            _ => {}
        }
        Reply::Stay
    }

    fn view(&self, ui: &mut Ui) {
        ui.hints(&[Hint { key: "z/c", action: "scale" }, Hint { key: "esc", action: "back" }]);
        let scales = ui.column().gap(Space::Small);
        for scale in 1..=LARGEST_SCALE {
            let bytes = WIDTH * HEIGHT * scale * scale * PIXEL_BYTES;
            let (width, height) = (WIDTH * scale, HEIGHT * scale);
            let role = if scale == self.chosen { Role::Highlight } else { Role::Name };
            scales.child(ui.textf(format_args!("{scale}x  {width:>4} by {height:>3}  {bytes:>7} bytes")).color(role));
        }
        let (scale, bytes) = (ui.scale(), ui.frame_size());
        ui.add(ui.column().padding(Space::Small).gap(Space::Large).children([
            scales,
            ui.column().gap(Space::Small).children([
                ui.textf(format_args!("this frame: {scale}x, {bytes} bytes")),
                ui.text("The emulator's zoom changes the scale.").wrap(),
            ]),
        ]));
    }
}
