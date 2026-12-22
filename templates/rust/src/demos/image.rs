//! Image: a picture with a name, and the name alone when the picture is missing.

use crate::control::{self, guide_picks_states, states, Control};
use crate::demo::{Category, Demo, Info, Kind, Reply};
use qubix::{Align, Canvas, Color, Hint, Key, Rect, Role, Space, Theme, Ui};

pub static INFO: Info = Info {
    name: "Image",
    category: Category::Views,
    kind: Kind::Recipe,
    api: &["Canvas.image", "Canvas.fillPolygon", "ui.paint"],
    terms: &["picture", "cover", "album art", "thumbnail", "pixels"],
    use_case: "Show a picture, such as album art, with its name beside it.",
    keys: "Z/C chooses a cover.",
    result: "Missing art shows the name in its place. The layout stays.",
};

const COVERS: [&str; 3] = ["Platforms", "Harbour", "River"];
/// A cover is this many pixels square.
const SIDE: usize = 70;

/// Mixes two colours, at of last of the way from one to the other. Whole numbers only, so
/// that every language gets the same pixels.
fn mix(from: Color, to: Color, at: u32, last: u32) -> [u8; 3] {
    let channel = |a: u8, b: u8| ((u32::from(a) * (last - at) + u32::from(b) * at) / last) as u8;
    [channel(from.r, to.r), channel(from.g, to.g), channel(from.b, to.b)]
}

/// A cover, different for each album: a gradient as a picture, with a shape on it.
fn draw_cover(index: usize, canvas: &mut Canvas, rect: Rect, theme: &Theme) {
    let ends = [(theme.main, theme.highlight), (theme.icon, theme.main), (theme.tile, theme.highlight)];
    let (from, to) = ends[index];
    let mut pixels = vec![0; SIDE * SIDE * 3];
    for row in 0..SIDE {
        for column in 0..SIDE {
            // Down, across, or along the diagonal.
            let at = match index {
                0 => row,
                1 => column,
                _ => (row + column) / 2,
            };
            let start = (row * SIDE + column) * 3;
            pixels[start..start + 3].copy_from_slice(&mix(from, to, at as u32, SIDE as u32 - 1));
        }
    }
    canvas.image(rect, &pixels);
    let (x, y) = (rect.x as f32, rect.y as f32);
    match index {
        0 => canvas.polygon(&[x + 10.0, y + 60.0, x + 35.0, y + 15.0, x + 60.0, y + 60.0], theme.tile),
        1 => canvas
            .polygon(&[x + 10.0, y + 40.0, x + 60.0, y + 30.0, x + 60.0, y + 60.0, x + 10.0, y + 60.0], theme.tile),
        _ => canvas.polygon(
            &[x + 35.0, y + 10.0, x + 60.0, y + 35.0, x + 35.0, y + 60.0, x + 10.0, y + 35.0],
            theme.background,
        ),
    }
}

states!(State: Normal, Missing, Disabled);

#[derive(Default)]
pub struct Image {
    control: Control<State>,
    chosen: usize,
}

impl Demo for Image {
    guide_picks_states!();

    fn handle_key(&mut self, key: &Key) -> Reply {
        if let Some(reply) = self.control.handle_key(key) {
            return reply;
        }
        if control::step(key) == 0 || self.control.refused() {
            return Reply::Stay;
        }
        self.chosen = control::cycle(self.chosen, COVERS.len(), key);
        Reply::Stay
    }

    fn view(&self, ui: &mut Ui) {
        let name = COVERS[self.chosen];
        let side = SIDE as i32;
        // Missing art keeps its place, with the name in it.
        let cover = if self.control.state() == State::Missing {
            ui.box_().size(side, side).border(Role::Main).center().child(ui.text(name).color(Role::Name))
        } else {
            let chosen = self.chosen;
            ui.paint(move |canvas, rect, theme| draw_cover(chosen, canvas, rect, theme)).size(side, side)
        };
        // The cover stays in the middle; the name follows it.
        self.control.view(
            ui,
            &[Hint { key: "Z/C", action: "Cover" }],
            ui.row().fill_width().alignment(Align::Center).disabled(self.control.disabled()).children([
                ui.spacer(),
                cover,
                ui.row().grow().padding_left(Space::Large).child(ui.text(name)),
            ]),
        );
    }
}
