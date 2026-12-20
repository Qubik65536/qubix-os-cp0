//! Alignment: text from the left, centred, or from the right.

use crate::demo::{Category, Demo, Info, Reply};
use crate::qubix::{key, text_width, Canvas, Context, Hint, Key, Rect};
use crate::ui::{self, Direction};

static INFO: Info = Info {
    name: "Alignment",
    category: Category::Style,
    file: "alignment",
    terms: &["drawRightAligned", "measure", "centre", "center"],
    use_case: "Numbers line up on the right, titles on the left, single words in the middle.",
    keys: "Z/C moves the text left, centre and right.",
    result: "measure gives the width, so centring is plain arithmetic.",
};

const SAMPLE: &str = "Battery 82%";

/// Where the text starts from.
#[derive(Clone, Copy, Default, PartialEq, Eq)]
enum Side {
    #[default]
    Left,
    Centre,
    Right,
}

#[derive(Default)]
pub struct Alignment {
    side: Side,
}

impl Demo for Alignment {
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
        self.side = match (ui::direction(key), self.side) {
            (Some(Direction::Left), Side::Right) => Side::Centre,
            (Some(Direction::Left), _) => Side::Left,
            (Some(Direction::Right), Side::Left) => Side::Centre,
            (Some(Direction::Right), _) => Side::Right,
            (_, side) => side,
        };
        Reply::Stay
    }

    fn render(&self, canvas: &mut Canvas, context: &Context) {
        let theme = context.theme();
        let frame = Rect::new(20, 40, 280, 30);
        canvas.stroke(frame, 1, theme.main);
        let y = frame.y + 10;
        let code = match self.side {
            Side::Left => {
                canvas.text(frame.x + 8, y, SAMPLE, theme.name);
                "starts at x"
            }
            Side::Centre => {
                canvas.text(frame.x + (frame.w - text_width(SAMPLE)) / 2, y, SAMPLE, theme.name);
                "x + (width - text width) / 2"
            }
            Side::Right => {
                canvas.text_right(frame.x + frame.w - 8, y, SAMPLE, theme.name);
                "ends at the right edge"
            }
        };
        canvas.text(20, 90, code, theme.highlight);
        canvas.title_bar("alignment");
        canvas.hint_bar(&[Hint { key: "z/c", action: "align" }, Hint { key: "esc", action: "back" }], 0, 0);
    }
}
