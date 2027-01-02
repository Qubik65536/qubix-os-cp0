//! The screens of the game. One is open at a time, and says which one comes next.

use qubix::{Canvas, Context, Key};

use crate::menu::Menu;
use crate::play::Play;
use crate::practice::Practice;
use crate::shared::Shared;
use crate::two::Two;

pub enum Screen {
    Menu(Menu),
    /// One player against the waves. In a box, because it is much larger than the others.
    Play(Box<Play>),
    /// The guide for the first time.
    Practice(Box<Practice>),
    /// In a box too, as its lists are large.
    Two(Box<Two>),
}

/// What follows after a key or a tick.
pub enum Next {
    Stay,
    Open(Screen),
    /// The guide, and then back here.
    Guide,
    Quit,
}

impl Screen {
    pub fn handle_key(&mut self, key: &Key, shared: &mut Shared) -> Next {
        match self {
            Screen::Menu(menu) => menu.handle_key(key, shared),
            Screen::Play(play) => play.handle_key(key, shared),
            Screen::Practice(practice) => practice.handle_key(key, shared),
            Screen::Two(two) => two.handle_key(key, shared),
        }
    }

    pub fn render(&mut self, canvas: &mut Canvas, context: &Context, shared: &Shared) {
        match self {
            Screen::Menu(menu) => menu.render(canvas, context, shared),
            Screen::Play(play) => play.render(canvas, context, shared),
            Screen::Practice(practice) => practice.render(canvas, context),
            Screen::Two(two) => two.render(canvas, context, shared),
        }
    }

    /// None while nothing moves, so that the processor sleeps.
    pub fn tick_interval(&self) -> Option<u32> {
        match self {
            Screen::Menu(_) => None,
            Screen::Play(play) => play.tick_interval(),
            Screen::Practice(practice) => practice.tick_interval(),
            Screen::Two(two) => two.tick_interval(),
        }
    }

    pub fn tick(&mut self, elapsed_ms: u32, shared: &mut Shared) -> Next {
        match self {
            Screen::Menu(_) => Next::Stay,
            Screen::Play(play) => play.tick(elapsed_ms, shared),
            Screen::Practice(practice) => practice.tick(elapsed_ms, shared),
            Screen::Two(two) => two.tick(elapsed_ms, shared),
        }
    }

    /// A card covers the screen.
    pub fn rest(&mut self) {
        match self {
            Screen::Menu(_) => {}
            Screen::Play(play) => play.rest(),
            Screen::Practice(practice) => practice.rest(),
            Screen::Two(two) => two.rest(),
        }
    }

    pub fn enter_front(&mut self) {
        if let Screen::Two(two) = self {
            two.enter_front();
        }
    }

    /// Another app comes to the front.
    pub fn leave_front(&mut self) {
        match self {
            Screen::Two(two) => two.leave_front(),
            _ => self.rest(),
        }
    }
}
