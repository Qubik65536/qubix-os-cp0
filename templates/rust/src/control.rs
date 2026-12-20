//! What the proposed controls share: states along the top that F/X steps through, a line for
//! the result of the last action, and the hint bar. Control is the frame for demos with a
//! view; the functions after it are for those that draw by hand.

use std::marker::PhantomData;

use crate::demo::Reply;
use crate::qubix::{
    key, text_width, Canvas, Context, Element, Hint, Key, Rect, Role, Sides, Space, TabStyle, TabsOptions, TabsState,
    Theme, Ui, WIDTH,
};
use crate::ui::{self, Direction};

/// What a key does in the Disabled state, which every control has.
pub const DISABLED_RESULT: &str = "Disabled: no change";

/// The states of a control demo, such as Normal, Mixed and Disabled. The one named Disabled
/// refuses every key.
pub trait States: Copy + PartialEq + 'static {
    const ALL: &'static [Self];
    /// Their names on the strip, in the same order.
    const NAMES: &'static [&'static str];
}

/// The frame of a control demo: its states along the top, the control in the middle, the
/// result of the last key under it, and the hints.
pub struct Control<S: States> {
    pub states: TabsState,
    /// What the last key did, or why it did nothing.
    pub result: &'static str,
    kind: PhantomData<S>,
}

impl<S: States> Default for Control<S> {
    fn default() -> Self {
        Control { states: TabsState { vertical: true, ..TabsState::new() }, result: "", kind: PhantomData }
    }
}

impl<S: States> Control<S> {
    pub fn state(&self) -> S {
        S::ALL[self.states.selected as usize]
    }

    pub fn disabled(&self) -> bool {
        S::NAMES[self.states.selected as usize] == "Disabled"
    }

    /// The keys every control shares: Esc leaves, and F/X moves to another state and clears
    /// the result. None when the key is the control's own.
    pub fn handle_key(&mut self, key: &Key) -> Option<Reply> {
        if !key.down {
            return Some(Reply::Stay);
        }
        if key.is(key::ESC) {
            return Some(Reply::Leave);
        }
        self.states.handle_key(key, S::NAMES.len())?;
        self.result = "";
        Some(Reply::Stay)
    }

    /// In the Disabled state, says that the key changes nothing. Returns whether it did.
    pub fn refused(&mut self) -> bool {
        if self.disabled() {
            self.result = DISABLED_RESULT;
        }
        self.disabled()
    }

    /// The screen: the control's own hints, then F/X and Fn+H while they fit.
    pub fn view<'frame>(&self, ui: &Ui<'frame>, hints: &[Hint], control: Element<'frame>) {
        ui.hints(hints);
        ui.hint("f/x", "state");
        ui.hint("fn+h", "help");
        ui.add([
            ui.tabs(&self.states, S::NAMES, TabsOptions { style: TabStyle::Segmented }),
            ui.column().grow().center().padding_sides(Sides::x(Space::Large)).child(control),
            ui.text(self.result).color(Role::Highlight).padding(Space::Small),
        ]);
    }
}

/// F/X, or Fn with them, moves to the previous or next state. Returns whether it did.
pub fn change_state(state: &mut usize, count: usize, key: &Key) -> bool {
    match ui::direction(key) {
        Some(Direction::Up) => *state = (*state + count - 1) % count,
        Some(Direction::Down) => *state = (*state + 1) % count,
        _ => return false,
    }
    true
}

/// Z/C, or Fn with them, as -1 or +1. Anything else is 0.
pub fn step(key: &Key) -> i32 {
    match ui::direction(key) {
        Some(Direction::Left) => -1,
        Some(Direction::Right) => 1,
        _ => 0,
    }
}

pub fn acts(key: &Key) -> bool {
    key.is(key::ENTER) || step(key) != 0
}

pub fn cycle(index: usize, count: usize, key: &Key) -> usize {
    (index as i32 + step(key) + count as i32) as usize % count
}

pub fn adjust(value: i32, amount: i32, low: i32, high: i32, key: &Key) -> i32 {
    (value + step(key) * amount).clamp(low, high)
}

/// The width that the hint bar uses for some hints.
fn hint_width(hints: &[Hint]) -> i32 {
    4 + hints.iter().map(|hint| text_width(hint.key) + 8 + 5 + text_width(hint.action) + 10).sum::<i32>()
}

pub struct Screen<'a> {
    pub title: &'a str,
    pub states: &'a [&'a str],
    pub state: usize,
    pub result: &'a str,
    /// The control's own keys. F/X for the state and Fn+H for the guide are added while they fit.
    pub hints: &'a [Hint<'a>],
}

/// Draws everything around the control: its title, states, result and hints.
pub fn frame(canvas: &mut Canvas, context: &Context, screen: Screen) {
    let theme = context.theme();
    let width = 312 / screen.states.len() as i32;
    for (index, name) in screen.states.iter().enumerate() {
        let rect = Rect::new(4 + index as i32 * width, 22, width - 3, 18);
        let chosen = index == screen.state;
        if chosen {
            canvas.fill(rect, theme.main);
        } else {
            canvas.corners(rect, 4, theme.main);
        }
        canvas.text(
            rect.x + (rect.w - text_width(name)) / 2,
            rect.y + 5,
            name,
            if chosen { theme.text_on_main } else { theme.text },
        );
    }
    canvas.text(ui::LEFT, 136, screen.result, theme.highlight);
    canvas.title_bar(&screen.title.to_lowercase());
    let mut hints: Vec<Hint> = screen.hints.iter().take(3).copied().collect();
    for extra in [Hint { key: "f/x", action: "state" }, Hint { key: "fn+h", action: "help" }] {
        hints.push(extra);
        if hint_width(&hints) > WIDTH {
            hints.pop();
            break;
        }
    }
    canvas.hint_bar(&hints, 0, 0);
}

/// A labelled box for buttons and fields, centred across the screen.
pub fn label_box(canvas: &mut Canvas, theme: &Theme, y: i32, width: i32, label: &str, filled: bool, muted: bool) {
    let rect = Rect::new(160 - width / 2, y, width, 24);
    canvas.fill(rect, if filled && !muted { theme.main } else { theme.tile });
    canvas.corners(rect, 4, if muted { theme.wallpaper } else { theme.highlight });
    let color = if muted {
        theme.wallpaper
    } else if filled {
        theme.text_on_main
    } else {
        theme.name
    };
    canvas.text(rect.x + (width - text_width(label)) / 2, y + 8, label, color);
}

#[cfg(test)]
mod tests {
    use super::*;

    #[derive(Clone, Copy, PartialEq, Eq, Debug)]
    enum State {
        Normal,
        Disabled,
    }

    impl States for State {
        const ALL: &'static [Self] = &[State::Normal, State::Disabled];
        const NAMES: &'static [&'static str] = &["Normal", "Disabled"];
    }

    #[test]
    fn f_and_x_change_the_state_and_disabled_refuses() {
        let mut control = Control::<State> { result: "Saved", ..Control::default() };
        assert_eq!(control.handle_key(&Key::named(key::ENTER)), None);
        assert_eq!(control.handle_key(&Key::typed('x')), Some(Reply::Stay));
        assert_eq!((control.state(), control.result), (State::Disabled, ""));
        assert!(control.refused());
        assert_eq!(control.result, DISABLED_RESULT);
        assert_eq!(control.handle_key(&Key::named(key::ESC)), Some(Reply::Leave));
    }
}
