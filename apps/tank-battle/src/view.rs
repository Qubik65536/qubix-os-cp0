//! A running battle on the screen: the battle, the keys that are held, the effects, the sounds and the picture.
//!
//! It never steps by itself. Whoever has it asks for the order of this device with `take_order`, and gives the
//! orders of both players to `step`, wherever they come from.

use arcade::{Direction, Held, Picture, Sound};
use qubix::{key, Canvas, Context, Key};

use crate::battle::field::PIXEL;
use crate::battle::{Battle, Mode, Order, Setup, What, STEPS_PER_SECOND};
use crate::draw::{self, palette::Palette};
use crate::effects::Effects;
use crate::noises;
use crate::ui;

/// The time between two frames while a battle runs, in milliseconds.
pub const FRAME: u32 = 33;
/// More steps at once would jump, so after a delay the battle goes on where it was.
const MOST_STEPS: u32 = 3;
/// How long the own tank is marked at the start and when it comes back, in steps.
const MARK: u32 = 3 * STEPS_PER_SECOND;
const SHORT_MARK: u32 = 3 * STEPS_PER_SECOND / 2;
const BANNER: u32 = 3 * STEPS_PER_SECOND / 2;
/// A tank with its last armour smokes once in so many steps.
const SMOKE_PAUSE: u32 = 9;

/// Makes steps of a fixed length from the time that passes.
#[derive(Clone, Copy, Debug, Default)]
pub struct Pace {
    /// The time that is left, in parts of a step: a second has 1000 x `STEPS_PER_SECOND` of them.
    rest: u32,
}

impl Pace {
    /// How many steps are due after so many milliseconds.
    pub fn steps(&mut self, elapsed_ms: u32) -> u32 {
        self.rest += elapsed_ms.min(1000) * STEPS_PER_SECOND;
        let due = self.rest / 1000;
        self.rest %= 1000;
        due.min(MOST_STEPS)
    }
}

/// The keys that fire, each with a bit of its own. They lie at the right edge and in the lowest row, for the right thumb,
/// while the left one steers. In a plan for a round Enter sends instead.
fn fire_bit(key: &Key) -> Option<u8> {
    match key.character().map(|letter| letter.to_ascii_lowercase()) {
        _ if key.is(key::SPACE) => Some(1),
        _ if key.is(key::ENTER) => Some(2),
        Some('l') => Some(4),
        Some('k') => Some(8),
        _ => None,
    }
}

/// Whether a key fires in a running battle.
pub fn is_fire(key: &Key) -> bool {
    fire_bit(key).is_some()
}

pub struct View {
    battle: Battle,
    /// The player at this device, 0 or 1.
    own: usize,
    held: Held,
    /// The bits of the fire keys that are down. The tank fires until the last one is let go.
    firing: u8,
    /// Keys that went down since the last order. A short press counts, even when it ends before the next step.
    tapped: Option<Direction>,
    has_fired: bool,
    effects: Effects,
    picture: Picture,
    mark: u32,
    /// A word in the middle of the field, and the steps that it stays.
    banner: Option<(String, u32)>,
    /// What the title bar says instead of the score.
    pub title: Option<String>,
}

impl View {
    pub fn new(setup: Setup, own: usize) -> View {
        View {
            battle: Battle::new(setup),
            own,
            held: Held::default(),
            firing: 0,
            tapped: None,
            has_fired: false,
            effects: Effects::default(),
            picture: Picture::new(),
            mark: MARK,
            banner: None,
            title: None,
        }
    }

    pub fn battle(&self) -> &Battle {
        &self.battle
    }

    /// Keeps the first wave away for one more step.
    pub fn hold_wave(&mut self) {
        self.battle.hold_wave();
    }

    /// Takes a key that drives or fires. False for any other key.
    pub fn handle_key(&mut self, key: &Key) -> bool {
        let is_plain = !key.ctrl && !key.alt;
        if let Some(bit) = fire_bit(key) {
            if !key.down {
                self.firing &= !bit;
            } else if is_plain && !key.repeat {
                self.firing |= bit;
                self.has_fired = true;
            }
            return is_plain;
        }
        if !self.held.handle(key) {
            return false;
        }
        if key.down && !key.repeat {
            self.tapped = self.held.direction();
        }
        true
    }

    /// Lets go of all keys, as when the game pauses.
    pub fn release(&mut self) {
        self.held.clear();
        self.firing = 0;
        self.tapped = None;
        self.has_fired = false;
    }

    /// What this device wants in the next step.
    pub fn take_order(&mut self) -> Order {
        let fire = std::mem::take(&mut self.has_fired) || self.firing != 0;
        Order { direction: self.tapped.take().or(self.held.direction()), fire }
    }

    /// Shows a word in the middle of the field for a moment.
    pub fn say(&mut self, text: impl Into<String>) {
        self.banner = Some((text.into(), BANNER));
    }

    /// Lets the last step of the battle be seen and heard.
    fn follow(&mut self, sound: &Sound) {
        self.settle();
        for index in 0..self.battle.events().len() {
            let event = self.battle.events()[index];
            self.effects.follow(&event);
            let notes = noises::of(event.what);
            if !notes.is_empty() {
                sound.play(notes);
            }
            match event.what {
                What::Return { player } if player as usize == self.own => self.mark = SHORT_MARK,
                What::WaveStarted => self.say(format!("Wave {}", self.battle.wave())),
                What::WaveCleared => self.say("Wave Cleared"),
                _ => {}
            }
        }
        if self.battle.steps().is_multiple_of(SMOKE_PAUSE) {
            for tank in self.battle.tanks()[..2].iter().flatten() {
                if tank.armour == 1 && tank.arriving == 0 {
                    let (x, y) = tank.center();
                    self.effects.smoke(x / PIXEL, y / PIXEL);
                }
            }
        }
    }

    /// Advances the battle by one step, with the orders of both players.
    pub fn step(&mut self, orders: [Order; 2], sound: &Sound) {
        self.battle.step(orders);
        self.follow(sound);
    }

    /// Takes over a battle that somebody else has just advanced by one step.
    pub fn show_step(&mut self, battle: &Battle, sound: &Sound) {
        self.battle.clone_from(battle);
        self.follow(sound);
    }

    /// Lets only the effects go on, as after the end.
    pub fn settle(&mut self) {
        self.effects.step();
        self.mark = self.mark.saturating_sub(1);
        if let Some((_, left)) = &mut self.banner {
            *left -= 1;
            if *left == 0 {
                self.banner = None;
            }
        }
    }

    /// Whether nothing on the field moves any more once the battle stands still.
    pub fn is_quiet(&self) -> bool {
        self.effects.is_quiet() && self.banner.is_none()
    }

    /// Draws all between the bars, and the title. The screen adds the hints, and what lies over the field, such as a
    /// card. Under a card the banner stays away.
    pub fn render(&mut self, canvas: &mut Canvas, context: &Context, shows_banner: bool) {
        let theme = context.theme();
        let palette = Palette::new(theme);
        let shift = self.effects.shift();
        let own = (self.mark > 0 && self.battle.outcome().is_none()).then_some(self.own);
        draw::draw_field(&mut self.picture, &self.battle, own, shift, &palette);
        self.effects.draw(&mut self.picture, (draw::FIELD.0 + shift.0, draw::FIELD.1 + shift.1), &palette);
        draw::clear_bars(&mut self.picture, theme.background);
        draw::draw_panel(&mut self.picture, &self.battle, &palette);
        self.picture.show(canvas);
        if let Some(title) = &self.title {
            canvas.title_bar(title);
        } else if self.battle.setup().mode == Mode::Duel {
            canvas.title_bar("Tank Battle");
        } else {
            canvas.title_bar(&format!("Score {}", self.score()));
        }
        draw::write_panel(canvas, &self.battle, theme);
        if let Some((text, _)) = self.banner.as_ref().filter(|_| shows_banner) {
            ui::card(canvas, theme, &[(text.clone(), theme.highlight)]);
        }
    }

    pub fn score(&self) -> u32 {
        self.battle.total()
    }
}

#[cfg(test)]
mod tests {
    use super::{Pace, View, FRAME, MOST_STEPS};
    use crate::battle::tests::{simple_player, RandomHand};
    use crate::battle::{Mode, Order, Setup, STEPS_PER_SECOND};
    use crate::draw::palette::tests::themes;
    use arcade::{Direction, Sound};
    use qubix::{key, Canvas, Key};

    fn view(mode: Mode) -> View {
        View::new(Setup { mode, map: 0, seed: 1 }, 0)
    }

    #[test]
    fn the_pace_follows_the_time_and_does_not_jump() {
        let mut pace = Pace::default();
        let steps: u32 = (0..1000).map(|_| pace.steps(FRAME)).sum();
        assert_eq!(steps, FRAME * STEPS_PER_SECOND);
        assert_eq!((pace.steps(0), pace.steps(u32::MAX)), (0, MOST_STEPS));
        assert!(pace.steps(FRAME) <= 1);
    }

    #[test]
    fn a_short_press_counts_for_one_step_and_a_held_key_for_all() {
        let mut view = view(Mode::Waves);
        let release = |key: Key| Key { down: false, ..key };
        assert!(view.handle_key(&Key::typed('f')) && view.handle_key(&release(Key::typed('f'))));
        assert!(view.handle_key(&Key::named(key::SPACE)) && view.handle_key(&release(Key::named(key::SPACE))));
        assert_eq!(view.take_order(), Order { direction: Some(Direction::Up), fire: true });
        assert_eq!(view.take_order(), Order::default());
        view.handle_key(&Key::typed('c'));
        view.handle_key(&Key::named(key::SPACE));
        view.handle_key(&Key { repeat: true, ..Key::named(key::SPACE) });
        for _ in 0..3 {
            assert_eq!(view.take_order(), Order { direction: Some(Direction::Right), fire: true });
        }
        // Letting go counts with Ctrl too.
        view.handle_key(&Key { ctrl: true, ..release(Key::named(key::SPACE)) });
        view.handle_key(&Key { ctrl: true, ..release(Key::typed('c')) });
        assert_eq!(view.take_order(), Order::default());
        view.handle_key(&Key { ctrl: true, ..Key::typed('f') });
        view.handle_key(&Key { alt: true, ..Key::named(key::SPACE) });
        assert_eq!(view.take_order(), Order::default());
        view.handle_key(&Key::typed('x'));
        view.release();
        assert_eq!(view.take_order(), Order::default());
    }

    #[test]
    fn two_thumbs_drive_and_fire_with_any_of_their_keys() {
        let mut view = view(Mode::Waves);
        let release = |key: Key| Key { down: false, ..key };
        let fires = [Key::named(key::SPACE), Key::named(key::ENTER), Key::typed('l'), Key::typed('K')];
        for (steer, direction) in
            [('w', Direction::Up), ('a', Direction::Left), ('s', Direction::Down), ('d', Direction::Right)]
        {
            view.handle_key(&Key::typed(steer));
            for fire in fires {
                assert!(view.handle_key(&fire));
                assert_eq!(view.take_order(), Order { direction: Some(direction), fire: true });
                assert_eq!(view.take_order(), Order { direction: Some(direction), fire: true });
                assert!(view.handle_key(&release(fire)));
                assert_eq!(view.take_order(), Order { direction: Some(direction), fire: false });
            }
            view.handle_key(&release(Key::typed(steer)));
        }
        // Sliding from one fire key to the next doesn't stop the fire.
        view.handle_key(&fires[0]);
        view.handle_key(&fires[1]);
        view.handle_key(&release(fires[0]));
        view.take_order();
        assert!(view.take_order().fire);
        view.handle_key(&release(fires[1]));
        assert!(!view.take_order().fire);
    }

    #[test]
    fn whole_battles_render_in_both_themes() {
        for (number, mode) in [Mode::Waves, Mode::Coop, Mode::Duel].into_iter().enumerate() {
            for map in 0..crate::battle::maps::MAPS.len() as u8 {
                let mut view = View::new(Setup { mode, map, seed: map as u32 }, number % 2);
                let mut hand = RandomHand::new(map as u64);
                for step in 0..3000 {
                    let first = simple_player(view.battle(), 0);
                    view.step([first, hand.order()], &Sound::silent());
                    if step % 25 == 0 {
                        let theme = &themes()[step / 25 % 2];
                        let context = qubix::stand_ins::context(theme);
                        view.render(&mut Canvas::new(std::ptr::null_mut()), &context, step % 2 == 0);
                    }
                }
                (0..200).for_each(|_| view.settle());
                assert!(view.is_quiet());
            }
        }
    }

    #[test]
    fn a_view_steps_like_the_battle_alone() {
        let mut view = view(Mode::Duel);
        let mut battle = view.battle().clone();
        let mut hands = [RandomHand::new(3), RandomHand::new(4)];
        for _ in 0..1000 {
            let orders = [hands[0].order(), hands[1].order()];
            view.step(orders, &Sound::silent());
            battle.step(orders);
            assert_eq!(view.battle().checksum(), battle.checksum());
        }
    }
}
