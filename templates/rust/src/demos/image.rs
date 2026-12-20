//! Image: a picture with a name, and the name alone when the picture is missing.

use crate::control::{self, Screen};
use crate::demo::{Category, Demo, Info, Reply};
use crate::qubix::{key, text_width, Canvas, Color, Context, Hint, Key, Rect, Theme};

static INFO: Info = Info {
    name: "Image",
    category: Category::Views,
    file: "image",
    terms: &["picture", "cover", "album art", "thumbnail", "Canvas.image", "pixels"],
    use_case: "A picture, such as album art, with its name beside it.",
    keys: "Z/C chooses a cover. F/X: Normal, Missing and Disabled.",
    result: "Missing art shows the name in its place. The layout stays.",
};

const STATES: [&str; 3] = ["Normal", "Missing", "Disabled"];
const COVERS: [&str; 3] = ["Platforms", "Harbour", "River"];

/// The side of a cover, in pixels.
const SIDE: usize = 70;

/// Mixes two colours, `at` of `last` of the way from `from` to `to`. Whole numbers only, so
/// that every language gets the same pixels.
fn mix(from: Color, to: Color, at: u32, last: u32) -> [u8; 3] {
    let channel = |a: u8, b: u8| ((u32::from(a) * (last - at) + u32::from(b) * at) / last) as u8;
    [channel(from.r, to.r), channel(from.g, to.g), channel(from.b, to.b)]
}

/// A cover, different for each album: a gradient as a picture, with a shape on it.
fn draw_cover(canvas: &mut Canvas, theme: &Theme, rect: Rect, index: usize) {
    let ends = [(theme.main, theme.highlight), (theme.icon, theme.main), (theme.tile, theme.highlight)];
    let (from, to) = ends[index];
    let mut pixels = vec![0u8; SIDE * SIDE * 3];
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

#[derive(Default)]
pub struct Image {
    state: usize,
    chosen: usize,
    result: &'static str,
}

impl Demo for Image {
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
        if control::change_state(&mut self.state, STATES.len(), key) {
            self.result = "";
            return Reply::Stay;
        }
        if control::step(key) == 0 {
            return Reply::Stay;
        }
        if self.state == 2 {
            self.result = control::DISABLED_RESULT;
            return Reply::Stay;
        }
        self.chosen = control::cycle(self.chosen, COVERS.len(), key);
        Reply::Stay
    }

    fn render(&self, canvas: &mut Canvas, context: &Context) {
        let theme = context.theme();
        let rect = Rect::new(125, 46, 70, 70);
        let name = COVERS[self.chosen];
        if self.state == 1 {
            canvas.stroke(rect, 1, theme.main);
            canvas.text(rect.x + (rect.w - text_width(name)) / 2, 77, name, theme.name);
        } else {
            draw_cover(canvas, theme, rect, self.chosen);
        }
        canvas.text(210, 77, name, theme.text);
        let hints = [Hint { key: "z/c", action: "cover" }];
        control::frame(
            canvas,
            context,
            Screen { title: "Image", states: &STATES, state: self.state, result: self.result, hints: &hints },
        );
    }
}
