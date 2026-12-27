//! What the keys do to the car. There are two ways to drive, and in both each thumb has one job: the left one steers, and
//! the right one is for the speed. So nobody has to hold three keys with one hand in a bend.

use std::collections::VecDeque;

use arcade::{Direction, Held, Store};
use qubix::{key, Hint, Key};

use crate::race::Input;

/// The key in the file of the game.
const KEY: &str = "driving";

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Driving {
    /// The car accelerates by itself, and Space brakes.
    Auto,
    /// Space is the gas, and Enter the brake.
    Thumb,
}

impl Driving {
    pub const ALL: [Driving; 2] = [Driving::Auto, Driving::Thumb];

    pub fn name(self) -> &'static str {
        match self {
            Driving::Auto => "Auto Gas",
            Driving::Thumb => "Thumb Gas",
        }
    }

    /// The word in the file.
    fn word(self) -> &'static str {
        match self {
            Driving::Auto => "auto",
            Driving::Thumb => "thumb",
        }
    }

    pub fn other(self) -> Driving {
        match self {
            Driving::Auto => Driving::Thumb,
            Driving::Thumb => Driving::Auto,
        }
    }

    /// The one in the file. A file from before there was a choice has none.
    pub fn load(store: &Store) -> Driving {
        let word = store.text(KEY).unwrap_or_default();
        Driving::ALL.into_iter().find(|driving| driving.word() == word).unwrap_or(Driving::Auto)
    }

    pub fn keep(self, store: &mut Store) {
        store.set(KEY, self.word());
    }

    /// The keys of a race, for the bar below it.
    pub fn hints(self) -> &'static [Hint<'static>] {
        const STEER: Hint = Hint { key: "Z/C", action: "Steer" };
        const PAUSE: Hint = Hint { key: "P", action: "Pause" };
        match self {
            Driving::Auto => &[STEER, Hint { key: "Spc", action: "Brake" }, PAUSE],
            Driving::Thumb => &[STEER, Hint { key: "Spc", action: "Gas" }, Hint { key: "Ent", action: "Brake" }, PAUSE],
        }
    }

    /// The same keys on the card of a pause.
    pub fn summary(self) -> [&'static str; 2] {
        match self {
            Driving::Auto => ["Z/C Steer", "Spc Brake"],
            Driving::Thumb => ["Z/C Steer", "Spc Gas  Ent Brake"],
        }
    }

    /// Every key and what it does.
    pub fn keys(self) -> [(&'static str, &'static str); 6] {
        let [space, third] = match self {
            Driving::Auto => [("Spc", "Brake. The gas is always on."), ("X", "Brake too. So does S.")],
            Driving::Thumb => [("Spc", "Gas. So do F and W."), ("Ent", "Brake. So do X and S.")],
        };
        [
            ("Z/C", "Steer. So do A and D."),
            space,
            third,
            ("P", "Pause, or go on."),
            ("M", "Turn the sound on or off."),
            ("Esc", "Pause, then leave the race."),
        ]
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
enum Control {
    Gas,
    Brake,
    Left,
    Right,
}

pub struct Controls {
    pub driving: Driving,
    held: Held,
    space: bool,
    enter: bool,
    /// The keys that went down and that no step of the race has seen yet, the first one first. A key may be up again
    /// before the next step comes, and it counts all the same.
    fresh: VecDeque<Control>,
}

impl Controls {
    pub fn new(driving: Driving) -> Controls {
        Controls { driving, held: Held::default(), space: false, enter: false, fresh: VecDeque::new() }
    }

    fn control_of(&self, key: &Key) -> Option<Control> {
        if let Some(direction) = Direction::of(key) {
            return Some(match direction {
                Direction::Up => Control::Gas,
                Direction::Down => Control::Brake,
                Direction::Left => Control::Left,
                Direction::Right => Control::Right,
            });
        }
        match (self.driving, key.named) {
            (Driving::Auto, key::SPACE) | (Driving::Thumb, key::ENTER) => Some(Control::Brake),
            (Driving::Thumb, key::SPACE) => Some(Control::Gas),
            _ => None,
        }
    }

    /// Takes a key. `counts` says whether it drives the car now: Space and Enter also start a race and end a pause, and a
    /// thumb that is still on them then must not brake.
    pub fn handle(&mut self, key: &Key, counts: bool) {
        self.held.handle(key);
        let pedal = match key.named {
            key::SPACE => Some(&mut self.space),
            key::ENTER => Some(&mut self.enter),
            _ => None,
        };
        if !key.down {
            // Letting go counts with Ctrl or Alt too, or the key would stay down.
            if let Some(pedal) = pedal {
                *pedal = false;
            }
            return;
        }
        if key.repeat || key.ctrl || key.alt || !counts {
            return;
        }
        if let Some(pedal) = pedal {
            *pedal = true;
        }
        self.fresh.extend(self.control_of(key));
    }

    fn is_down(&self, control: Control) -> bool {
        match (control, self.driving) {
            (Control::Gas, Driving::Auto) => true,
            (Control::Gas, Driving::Thumb) => self.space || self.held.is_down(Direction::Up),
            (Control::Brake, Driving::Auto) => self.space || self.held.is_down(Direction::Down),
            (Control::Brake, Driving::Thumb) => self.enter || self.held.is_down(Direction::Down),
            (Control::Left, _) => self.held.is_down(Direction::Left),
            (Control::Right, _) => self.held.is_down(Direction::Right),
        }
    }

    /// What the keys that are down say.
    pub fn held(&self) -> Input {
        Input {
            gas: self.is_down(Control::Gas),
            brake: self.is_down(Control::Brake),
            steer: self.is_down(Control::Right) as i32 - self.is_down(Control::Left) as i32,
        }
    }

    /// What one step of the race gets. A key that is up again has this step for itself, in its turn.
    pub fn next(&mut self) -> Input {
        let mut input = self.held();
        match self.fresh.pop_front().filter(|control| !self.is_down(*control)) {
            Some(Control::Gas) => input.gas = true,
            Some(Control::Brake) => input.brake = true,
            Some(Control::Left) => input.steer = -1,
            Some(Control::Right) => input.steer = 1,
            None => {}
        }
        input
    }

    /// Forgets the keys that no step has seen, as after a pause.
    pub fn forget(&mut self) {
        self.fresh.clear();
    }

    /// Lets go of all, before a race and when nobody tells the game about a key that comes up.
    pub fn clear(&mut self) {
        self.held.clear();
        (self.space, self.enter) = (false, false);
        self.forget();
    }
}

#[cfg(test)]
mod tests {
    use super::{Controls, Driving};
    use crate::race::Input;
    use arcade::Store;
    use qubix::{key, Key};

    const NOTHING: Input = Input { gas: false, brake: false, steer: 0 };

    fn down(controls: &mut Controls, key: Key) {
        controls.handle(&key, true);
    }

    fn up(controls: &mut Controls, key: Key) {
        controls.handle(&Key { down: false, ..key }, true);
    }

    #[test]
    fn each_mode_has_its_pedals_and_the_letters_work_in_both() {
        let space = Key::named(key::SPACE);
        let enter = Key::named(key::ENTER);
        let mut auto = Controls::new(Driving::Auto);
        assert_eq!(auto.next(), Input { gas: true, ..NOTHING });
        down(&mut auto, space);
        down(&mut auto, Key::typed('d'));
        assert_eq!(auto.held(), Input { gas: true, brake: true, steer: 1 });
        up(&mut auto, Key { ctrl: true, ..space });
        down(&mut auto, enter);
        assert_eq!(auto.held(), Input { gas: true, brake: false, steer: 1 });

        let mut thumb = Controls::new(Driving::Thumb);
        assert_eq!(thumb.next(), NOTHING);
        down(&mut thumb, space);
        down(&mut thumb, Key::typed('a'));
        assert_eq!(thumb.held(), Input { gas: true, brake: false, steer: -1 });
        down(&mut thumb, enter);
        assert!(thumb.held().brake);
        up(&mut thumb, space);
        up(&mut thumb, enter);
        assert_eq!(thumb.held(), Input { steer: -1, ..NOTHING });

        for driving in Driving::ALL {
            for (letter, is_gas) in [('w', true), ('f', true), ('s', false), ('x', false)] {
                let mut controls = Controls::new(driving);
                down(&mut controls, Key::typed(letter));
                assert!(if is_gas { controls.held().gas } else { controls.held().brake }, "{driving:?} {letter}");
            }
        }
    }

    #[test]
    fn the_keys_with_the_printed_arrows_come_first_and_the_others_steer_too() {
        for driving in Driving::ALL {
            assert_eq!((driving.hints()[0].key, driving.keys()[0].0), ("Z/C", "Z/C"));
            assert!(driving.summary()[0].starts_with("Z/C"));
            for (letter, steer) in [('z', -1), ('c', 1), ('a', -1), ('d', 1)] {
                let mut controls = Controls::new(driving);
                down(&mut controls, Key::typed(letter));
                assert_eq!(controls.held().steer, steer, "{driving:?} {letter}");
            }
        }
    }

    #[test]
    fn a_tap_between_two_steps_steers_for_one_step_in_its_turn() {
        for (left, right) in [('a', 'd'), ('z', 'c')] {
            let mut controls = Controls::new(Driving::Auto);
            for letter in [left, right, left] {
                down(&mut controls, Key::typed(letter));
                up(&mut controls, Key::typed(letter));
            }
            assert_eq!([0; 4].map(|_| controls.next().steer), [-1, 1, -1, 0]);
            // The second key stays down: the tap before it has its step, and then the held one goes on.
            down(&mut controls, Key::typed(left));
            up(&mut controls, Key::typed(left));
            down(&mut controls, Key::typed(right));
            assert_eq!([0; 3].map(|_| controls.next().steer), [-1, 1, 1]);
        }
        let mut controls = Controls::new(Driving::Auto);
        down(&mut controls, Key::named(key::SPACE));
        up(&mut controls, Key::named(key::SPACE));
        assert_eq!([0; 2].map(|_| controls.next().brake), [true, false]);
    }

    #[test]
    fn keys_that_do_something_else_and_repeats_drive_nothing() {
        let mut controls = Controls::new(Driving::Thumb);
        for key in [Key::named(key::SPACE), Key::named(key::ENTER)] {
            controls.handle(&key, false);
            for other in [Key { repeat: true, ..key }, Key { ctrl: true, ..key }, Key { alt: true, ..key }] {
                controls.handle(&other, true);
            }
        }
        assert_eq!((controls.held(), controls.next()), (NOTHING, NOTHING));
        down(&mut controls, Key::named(key::SPACE));
        down(&mut controls, Key::typed('a'));
        controls.clear();
        assert_eq!((controls.held(), controls.next()), (NOTHING, NOTHING));
    }

    #[test]
    fn the_choice_is_kept_and_an_old_file_has_the_first_one() {
        let mut store = Store::at(None, "");
        assert_eq!(Driving::load(&store), Driving::Auto);
        for driving in Driving::ALL {
            driving.keep(&mut store);
            assert_eq!(Driving::load(&store), driving);
        }
        store.set("driving", "backwards");
        assert_eq!(Driving::load(&store), Driving::Auto);
    }
}
