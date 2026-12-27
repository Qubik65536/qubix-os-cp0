//! What a player chooses before a game: the speed, the edge and the field. Each choice of the three has its own best score.

use arcade::Store;

use crate::field::{Edge, Field, Layout};

/// How fast the snake is. It gets faster with each food, by less and less, up to a limit.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Speed {
    Slow,
    Normal,
    Fast,
}

impl Speed {
    /// How long a step takes after so much food.
    pub fn step_ms(self, eaten: u32) -> f32 {
        let (first, last) = match self {
            Speed::Slow => (230.0, 140.0),
            Speed::Normal => (170.0, 100.0),
            Speed::Fast => (125.0, 75.0),
        };
        // Long before the limit nothing changes any more.
        last + (first - last) * 0.96f32.powi(eaten.min(1000) as i32)
    }
}

/// One of a few values with a name. The name in small letters stands in the file.
pub trait Choice: Copy + PartialEq + 'static {
    /// The key in the file.
    const KEY: &'static str;
    const ALL: &'static [Self];

    fn name(self) -> &'static str;

    /// The value after or before this one, around the end.
    fn moved(self, by: i32) -> Self {
        let index = Self::ALL.iter().position(|value| *value == self).unwrap_or(0) as i32;
        Self::ALL[(index + by).rem_euclid(Self::ALL.len() as i32) as usize]
    }

    fn load(store: &Store, usual: Self) -> Self {
        let text = store.text(Self::KEY).unwrap_or_default();
        Self::ALL.iter().copied().find(|value| value.name().eq_ignore_ascii_case(text)).unwrap_or(usual)
    }
}

impl Choice for Speed {
    const KEY: &'static str = "speed";
    const ALL: &'static [Speed] = &[Speed::Slow, Speed::Normal, Speed::Fast];

    fn name(self) -> &'static str {
        match self {
            Speed::Slow => "Slow",
            Speed::Normal => "Normal",
            Speed::Fast => "Fast",
        }
    }
}

impl Choice for Edge {
    const KEY: &'static str = "edge";
    const ALL: &'static [Edge] = &[Edge::Walls, Edge::Wrap];

    fn name(self) -> &'static str {
        match self {
            Edge::Walls => "Walls",
            Edge::Wrap => "Wrap",
        }
    }
}

impl Choice for Layout {
    const KEY: &'static str = "field";
    const ALL: &'static [Layout] = &[Layout::Open, Layout::Pillars, Layout::Rooms];

    fn name(self) -> &'static str {
        match self {
            Layout::Open => "Open",
            Layout::Pillars => "Pillars",
            Layout::Rooms => "Rooms",
        }
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Choices {
    pub speed: Speed,
    pub field: Field,
}

impl Choices {
    pub fn load(store: &Store) -> Choices {
        let field = Field { edge: Edge::load(store, Edge::Walls), layout: Layout::load(store, Layout::Open) };
        Choices { speed: Speed::load(store, Speed::Normal), field }
    }

    pub fn keep(&self, store: &mut Store) {
        for (key, name) in [
            (Speed::KEY, self.speed.name()),
            (Edge::KEY, self.field.edge.name()),
            (Layout::KEY, self.field.layout.name()),
        ] {
            store.set(key, name.to_ascii_lowercase());
        }
    }

    /// Where the best score of these choices stands in the file, such as "best-normal-walls-open".
    pub fn best_key(&self) -> String {
        let names = [self.speed.name(), self.field.edge.name(), self.field.layout.name()];
        format!("best-{}", names.join("-").to_ascii_lowercase())
    }
}

#[cfg(test)]
mod tests {
    use super::{Choice, Choices, Speed};
    use crate::field::tests::all_fields;
    use crate::field::{Edge, Layout};
    use arcade::Store;
    use std::collections::BTreeSet;

    #[test]
    fn the_speed_grows_with_each_food_up_to_a_limit() {
        for speed in Speed::ALL {
            for eaten in 0..300 {
                let (now, next) = (speed.step_ms(eaten), speed.step_ms(eaten + 1));
                assert!(next <= now && now - next < 4.0, "{speed:?} {eaten}: no sudden change");
            }
            assert!(speed.step_ms(300) >= 75.0);
            assert_eq!(speed.step_ms(u32::MAX), speed.step_ms(1000));
        }
        assert!(Speed::Slow.step_ms(0) > Speed::Normal.step_ms(0) && Speed::Normal.step_ms(0) > Speed::Fast.step_ms(0));
    }

    #[test]
    fn values_go_around() {
        assert_eq!((Speed::Fast.moved(1), Speed::Slow.moved(-1)), (Speed::Slow, Speed::Fast));
        assert_eq!((Edge::Walls.moved(1), Layout::Open.moved(1)), (Edge::Wrap, Layout::Pillars));
    }

    #[test]
    fn choices_come_back_and_each_has_its_own_best_score() {
        let mut keys = BTreeSet::new();
        for speed in Speed::ALL.iter().copied() {
            for field in all_fields() {
                let choices = Choices { speed, field };
                let mut store = Store::at(None, "");
                choices.keep(&mut store);
                assert_eq!(Choices::load(&store), choices);
                keys.insert(choices.best_key());
            }
        }
        assert_eq!(keys.len(), 18);
        assert!(keys.contains("best-normal-walls-open"));
        let mut broken = Store::at(None, "");
        broken.set("speed", "ludicrous");
        assert_eq!(Choices::load(&broken), Choices::load(&Store::at(None, "")));
    }
}
