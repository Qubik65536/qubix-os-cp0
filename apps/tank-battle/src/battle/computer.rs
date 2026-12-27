//! How the tanks of the computer think. They fire at what a player could see, and know the way to what they hunt.
//! Their chances come from the random numbers of the battle.

use arcade::Direction;

use super::field::{Cell, BASE, CELL, NO_WAY, PLACES_ACROSS, PLACES_DOWN, QUARTER};
use super::shell::Shell;
use super::tank::{Kind, Tank};
use super::{Battle, Command, FIRST_ENEMY, STEPS_PER_SECOND};

/// What is ahead of a tank in a direction.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
enum Sight {
    Nothing,
    Brick,
    Player,
    Base,
    Friend,
}

/// A tank in the bushes is seen from this close.
const NEAR: i32 = 5 * CELL;

impl Battle {
    /// Follows the way of a shell.
    fn look(&self, slot: usize, direction: Direction) -> Sight {
        let Some(tank) = self.tanks[slot] else { return Sight::Nothing };
        let ((x, y), (across, down)) = (tank.center(), direction.step());
        let mut shell = Shell { x, y, direction, speed: 0, is_strong: false, owner: slot as u8 };
        let mut seen = 0;
        loop {
            for (other_slot, other) in self.tanks.iter().enumerate() {
                let Some(other) = other.filter(|other| other_slot != slot && shell.hits(other)) else { continue };
                if other_slot >= FIRST_ENEMY {
                    return Sight::Friend;
                }
                if seen < NEAR || !self.field.is_hidden(other.x, other.y) {
                    return Sight::Player;
                }
            }
            match shell.tips().iter().find_map(|(x, y)| self.field.stops_shell(*x, *y)) {
                Some(Cell::Brick(_)) => return Sight::Brick,
                Some(Cell::Base) => return Sight::Base,
                Some(_) => return Sight::Nothing,
                None => {}
            }
            shell.x += across * QUARTER;
            shell.y += down * QUARTER;
            seen += QUARTER;
        }
    }

    /// Where a hunt leads: scouts and heavy tanks go for the base, the sharpshooter for a player, and a patrol for
    /// what is nearer.
    fn goal(&self, tank: &Tank) -> (usize, usize) {
        let away = |place: (usize, usize)| {
            let own = tank.place();
            own.0.abs_diff(place.0) + own.1.abs_diff(place.1)
        };
        let player = self.tanks[..FIRST_ENEMY].iter().flatten().map(Tank::place).min_by_key(|place| away(*place));
        match (tank.kind, player) {
            (Kind::Sharpshooter, Some(player)) => player,
            (Kind::Patrol, Some(player)) if away(player) < away(BASE) => player,
            _ => BASE,
        }
    }

    /// The next step on the shortest way.
    fn way(&self, tank: &Tank, goal: (usize, usize)) -> Option<Direction> {
        let distances = self.field.distances(goal);
        let (column, row) = tank.place();
        let distance = |direction: Direction| {
            let (across, down) = direction.step();
            let (column, row) = (column as i32 + across, row as i32 + down);
            let is_inside = (0..PLACES_ACROSS as i32).contains(&column) && (0..PLACES_DOWN as i32).contains(&row);
            if is_inside {
                distances[row as usize][column as usize]
            } else {
                NO_WAY
            }
        };
        Direction::ALL.into_iter().min_by_key(|direction| distance(*direction)).filter(|best| distance(*best) != NO_WAY)
    }

    /// A direction to roam in. It seldom turns back.
    fn stroll(&mut self, slot: usize, tank: &Tank) -> Direction {
        let first = self.random.below(4) as usize;
        let open = (0..4).map(|step| Direction::ALL[(first + step) % 4]).find(|direction| {
            let (across, down) = direction.step();
            *direction != tank.facing.opposite()
                && self.is_free(slot, tank.x + across * CELL / 2, tank.y + down * CELL / 2)
        });
        open.unwrap_or(tank.facing.opposite())
    }

    /// Chooses the way for the next moment.
    fn plan(&mut self, slot: usize, tank: &mut Tank) {
        if tank.hunt == 0 && self.random.chance(self.wave.saturating_mul(8).saturating_add(2).min(85)) {
            tank.hunt = self.random.between(3, 8) as u16 * STEPS_PER_SECOND as u16;
        }
        if tank.hunt > 0 {
            let goal = self.goal(tank);
            if let Some(direction) = self.way(tank, goal) {
                tank.facing = direction;
                // About a cell further on it looks again.
                tank.think = (CELL / self.speed(tank)) as u8;
                return;
            }
            tank.hunt = 0;
        }
        tank.facing = self.stroll(slot, tank);
        tank.think = self.random.between(15, 50) as u8;
    }

    /// The chance in percent to fire in this step.
    fn urge(&self, sight: Sight, is_stuck: bool) -> u32 {
        match sight {
            Sight::Player | Sight::Base => self.wave.saturating_mul(4).saturating_add(8).min(40),
            Sight::Brick if is_stuck => 20,
            Sight::Brick => 3,
            Sight::Nothing => 1,
            Sight::Friend => 0,
        }
    }

    /// A sharpshooter that has a player in line stops, aims and fires.
    fn aim(&mut self, slot: usize, tank: &mut Tank) -> Option<Command> {
        let target = Direction::ALL.into_iter().find(|direction| self.look(slot, *direction) == Sight::Player);
        let Some(direction) = target else {
            tank.aim = 0;
            return None;
        };
        tank.facing = direction;
        tank.aim = tank.aim.saturating_add(1);
        let patience = 24 - self.wave.min(12) as u8;
        // It moves on while it loads, or it would be an easy target.
        (tank.reload < patience).then_some(Command { turn: Some(direction), drive: false, fire: tank.aim >= patience })
    }

    /// What a tank of the computer does in this step.
    pub(super) fn decide(&mut self, slot: usize) -> Command {
        let Some(mut tank) = self.tanks[slot] else { return Command::default() };
        tank.hunt = tank.hunt.saturating_sub(1);
        tank.think = tank.think.saturating_sub(1);
        let aimed = if tank.kind == Kind::Sharpshooter { self.aim(slot, &mut tank) } else { None };
        let command = aimed.unwrap_or_else(|| {
            let ahead = self.look(slot, tank.facing);
            // Stuck at bricks it stays and shoots them, and elsewhere it looks for another way.
            let must_turn = tank.is_stuck && !(ahead == Sight::Brick && tank.hunt > 0) && ahead != Sight::Base;
            if tank.think == 0 || must_turn {
                self.plan(slot, &mut tank);
            }
            let urge = self.urge(self.look(slot, tank.facing), tank.is_stuck);
            Command { turn: Some(tank.facing), drive: true, fire: self.random.chance(urge) }
        });
        self.tanks[slot] = Some(tank);
        command
    }
}
