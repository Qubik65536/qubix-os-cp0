//! The app: the demo catalogue of the Qubix kit. Change it into your own app.
//!
//! The catalogue draws its frames itself, so it registers as a Render; an app whose screens
//! return a Screen registers with qubix::app! instead.

mod catalogue;
mod control;
mod demo;
mod demos;
mod ui;

use catalogue::Catalogue;
use qubix::{Action, Canvas, Context, Key, Render};

impl Default for Catalogue {
    fn default() -> Self {
        Catalogue::new()
    }
}

impl Render for Catalogue {
    fn handle_key(&mut self, key: &Key) -> Action {
        if Catalogue::handle_key(self, key) {
            Action::Quit
        } else {
            Action::Stay
        }
    }

    fn render(&mut self, canvas: &mut Canvas, context: &Context) {
        Catalogue::render(self, canvas, context);
    }

    fn tick_interval(&self) -> Option<u32> {
        Catalogue::tick_interval(self)
    }

    fn tick(&mut self, elapsed_ms: u32) -> Action {
        Catalogue::tick(self, elapsed_ms);
        Action::Stay
    }
}

qubix::render_app!(Catalogue);
