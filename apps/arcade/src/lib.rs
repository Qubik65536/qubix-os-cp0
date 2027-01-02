//! What the games in Rust share: a picture to draw in, pixel sprites, random numbers, sounds, files,
//! held keys, and the pages around a game. A game takes what it needs, and draws its bars and its text with the kit.

pub mod bounded;
pub mod guide;
pub mod held;
pub mod pad;
pub mod pause;
pub mod picture;
pub mod place;
pub mod random;
mod replace;
pub mod season;
pub mod shell;
pub mod sound;
pub mod store;
#[cfg(any(test, feature = "testing"))]
pub mod testing;
pub mod ui;

pub use bounded::{Bounded, Ring};
pub use guide::{Guide, Lesson};
pub use held::{Direction, Held};
pub use pad::{Button, Pad, Repeat};
pub use pause::{PauseMenu, Wish};
pub use picture::{mix, scaled, Picture, Sprite, HEIGHT, WIDTH};
pub use random::Random;
pub use shell::{put, put_score, Choice, Game, Shell, STEP, STEP_MS};
pub use sound::{Note, Sound, Wave};
pub use store::Store;
