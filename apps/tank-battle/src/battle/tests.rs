//! Tests of the rules: equal battles, fair maps, tanks that never stand in steel, and players of the computer that
//! play whole games.

use arcade::{Direction, Random};

use super::field::{Cell, Field, CELL, COLUMNS, HEIGHT, NO_WAY, PIXEL, ROWS, TANK, WIDTH};
use super::maps::{Symmetry, MAPS};
use super::pickup::{Pickup, PickupKind};
use super::shell::Shell;
use super::tank::{Kind, Tank, MOST_ARMOUR, STRONG_SHELLS, USUAL_ARMOUR};
use super::waves::GATES;
use super::{
    Battle, Mode, Order, Outcome, Setup, What, BASE_ARMOUR, DUEL_POINTS, DUEL_STARTS, FIRST_ENEMY, WAVE_STARTS,
};

const MODES: [Mode; 3] = [Mode::Waves, Mode::Coop, Mode::Duel];
const NOTHING: [Order; 2] = [Order { direction: None, fire: false }; 2];

fn battle(mode: Mode, map: u8, seed: u32) -> Battle {
    Battle::new(Setup { mode, map, seed })
}

fn go(direction: Direction) -> Order {
    Order { direction: Some(direction), fire: false }
}

/// A battle on a field without anything, and without the computer.
fn empty(mode: Mode) -> Battle {
    let mut battle = battle(mode, 0, 1);
    battle.field = Field::new(0, false);
    for row in battle.field.cells_mut() {
        row.fill(Cell::Floor);
    }
    battle.rest = u16::MAX;
    battle
}

fn put(battle: &mut Battle, slot: usize, kind: Kind, place: (usize, usize), facing: Direction) {
    battle.tanks[slot] = Some(Tank::new(kind, place, facing));
}

/// Holds a key for a while, then lets go, as a hand does.
pub struct RandomHand {
    random: Random,
    order: Order,
    left: u32,
}

impl RandomHand {
    pub fn new(seed: u64) -> RandomHand {
        RandomHand { random: Random::new(seed), order: Order::default(), left: 0 }
    }

    pub fn order(&mut self) -> Order {
        if self.left == 0 {
            self.order = Order::from_bits(self.random.below(16) as u8);
            self.left = self.random.below(25);
        }
        self.left = self.left.saturating_sub(1);
        self.order
    }
}

/// A simple player: it goes to the row or the column of the nearest enemy, faces it and fires.
pub fn simple_player(battle: &Battle, player: usize) -> Order {
    let Some(own) = battle.tanks()[player] else { return Order::default() };
    let others = battle.tanks().iter().enumerate().filter(|(slot, _)| battle.team(*slot) != battle.team(player));
    let Some(enemy) =
        others.filter_map(|(_, tank)| *tank).min_by_key(|tank| (tank.x - own.x).abs() + (tank.y - own.y).abs())
    else {
        return Order::default();
    };
    let (across, down) = (enemy.x - own.x, enemy.y - own.y);
    let toward = |across: i32, down: i32| {
        if across.abs() > down.abs() {
            if across > 0 {
                Direction::Right
            } else {
                Direction::Left
            }
        } else if down > 0 {
            Direction::Down
        } else {
            Direction::Up
        }
    };
    if across.abs() <= CELL / 2 || down.abs() <= CELL / 2 {
        return Order { direction: Some(toward(across, down)), fire: true };
    }
    let distances = battle.field().distances(enemy.place());
    let (column, row) = own.place();
    let direction = Direction::ALL.into_iter().min_by_key(|direction| {
        let (column, row) = (column as i32 + direction.step().0, row as i32 + direction.step().1);
        distances.get(row as usize).and_then(|row| row.get(column as usize)).copied().unwrap_or(NO_WAY)
    });
    Order { direction, fire: true }
}

/// What must hold after every step.
pub fn check(battle: &Battle) {
    for (slot, tank) in battle.tanks().iter().enumerate() {
        let Some(tank) = tank else { continue };
        assert!((0..=WIDTH - TANK).contains(&tank.x) && (0..=HEIGHT - TANK).contains(&tank.y), "{tank:?}");
        assert!(battle.field().fits(tank.x, tank.y), "stands in something: {tank:?}");
        for other in battle.tanks()[slot + 1..].iter().flatten() {
            assert!(!tank.overlaps(other.x, other.y), "{tank:?} covers {other:?}");
        }
        assert!(tank.armour > 0 && tank.armour <= MOST_ARMOUR);
        assert_eq!(tank.kind == Kind::Player, slot < FIRST_ENEMY);
    }
    for shell in battle.shells() {
        assert!((0..WIDTH).contains(&shell.x) && (0..HEIGHT).contains(&shell.y), "{shell:?}");
        assert_eq!(battle.field().stops_shell(shell.x, shell.y), None, "{shell:?}");
    }
    for pickup in battle.pickups() {
        assert!((0..=WIDTH - TANK).contains(&pickup.x) && (0..=HEIGHT - TANK).contains(&pickup.y));
    }
    assert_eq!(battle.events().iter().any(|event| event.what == What::Over), battle.outcome().is_some());
}

#[test]
fn orders_survive_the_way_as_bits_and_any_byte_is_an_order() {
    for bits in 0..=255 {
        let order = Order::from_bits(bits);
        assert!(order.to_bits() < 16);
        assert_eq!(Order::from_bits(order.to_bits()), order);
    }
    for direction in Direction::ALL {
        assert_eq!(Order::from_bits(direction as u8 + 1), go(direction));
    }
    assert_eq!(Order { direction: Some(Direction::Left), fire: true }.to_bits(), 12);
}

#[test]
fn equal_setups_and_orders_give_equal_battles() {
    for (number, mode) in MODES.into_iter().enumerate() {
        for map in 0..MAPS.len() as u8 {
            let mut one = battle(mode, map, 77 + number as u32);
            let mut other = one.clone();
            let mut hands = [RandomHand::new(map as u64 + 5), RandomHand::new(map as u64 + 500)];
            for step in 0..4000 {
                let orders = [hands[0].order(), hands[1].order()];
                one.step(orders);
                other.step(orders.map(|order| Order::from_bits(order.to_bits())));
                assert_eq!(one.checksum(), other.checksum(), "{mode:?} on map {map} at step {step}");
                assert_eq!(one.events(), other.events());
                // A copy goes on like the first.
                if step % 500 == 0 {
                    other = one.clone();
                }
            }
        }
    }
}

#[test]
fn the_checksum_sees_every_difference() {
    let mut battle = battle(Mode::Duel, 0, 3);
    let same = battle.clone();
    let mut sums = vec![battle.checksum()];
    let mut note = |battle: &Battle| {
        let sum = battle.checksum();
        assert!(!sums.contains(&sum));
        sums.push(sum);
    };
    battle.tanks[0].as_mut().unwrap().x += 1;
    note(&battle);
    battle.tanks[1].as_mut().unwrap().shield -= 1;
    note(&battle);
    battle.random.bits();
    note(&battle);
    battle.field.blast(5 * CELL, 3 * CELL, Direction::Right, false);
    note(&battle);
    battle.players[1].score = 1;
    note(&battle);
    battle.tanks.swap(0, 2);
    note(&battle);
    let others = [
        Setup { seed: 4, ..same.setup() },
        Setup { map: 1, ..same.setup() },
        Setup { mode: Mode::Coop, ..same.setup() },
    ];
    others.iter().for_each(|setup| note(&Battle::new(*setup)));
}

#[test]
fn the_maps_are_whole_and_the_same_for_both_sides() {
    for (number, map) in MAPS.iter().enumerate() {
        assert!(map
            .rows
            .iter()
            .all(|row| row.len() == COLUMNS / 2 && row.bytes().all(|mark| b".#@~%-".contains(&mark))));
        let field = Field::new(number as u8, false);
        for row in 0..ROWS {
            for column in 0..COLUMNS {
                let other_row = if map.symmetry == Symmetry::Turn { ROWS - 1 - row } else { row };
                assert_eq!(field.rows()[row][column], field.rows()[other_row][COLUMNS - 1 - column], "{}", map.name);
            }
        }
        for [one, two] in [0, 1, 2].map(|place| [DUEL_STARTS[0][place], DUEL_STARTS[1][place]]) {
            // The places of the two sides belong together: half a turn takes one to the other.
            assert_eq!((one.0 + two.0, one.1 + two.1), (COLUMNS - 2, ROWS - 2));
        }
    }
    assert!(MAPS.iter().enumerate().all(|(at, map)| MAPS[..at].iter().all(|other| other.name != map.name)));
}

#[test]
fn starts_and_gates_are_free_and_connected_on_every_map() {
    let fits = |field: &Field, place: (usize, usize)| field.fits(place.0 as i32 * CELL, place.1 as i32 * CELL);
    for (number, map) in MAPS.iter().enumerate() {
        let duel = Field::new(number as u8, false);
        let from_one = duel.distances(DUEL_STARTS[0][0]);
        for start in DUEL_STARTS.into_iter().flatten() {
            assert!(fits(&duel, start), "{}: {start:?}", map.name);
            assert_ne!(from_one[start.1][start.0], NO_WAY, "{}: {start:?}", map.name);
        }
        let middle = (0..ROWS - 1).filter(|row| fits(&duel, (16, *row)) && from_one[*row][16] != NO_WAY).count();
        assert!(middle >= 2, "{} has no room for pickups in the middle", map.name);
        let waves = Field::new(number as u8, true);
        let from_base = waves.distances(super::field::BASE);
        for place in WAVE_STARTS.into_iter().chain(GATES) {
            assert!(fits(&waves, place), "{}: {place:?}", map.name);
            assert_ne!(from_base[place.1][place.0], NO_WAY, "{}: {place:?}", map.name);
        }
    }
}

#[test]
fn nobody_can_hit_the_other_right_from_the_start_of_a_duel() {
    for map in 0..MAPS.len() as u8 {
        let mut battle = battle(Mode::Duel, map, 1);
        battle.tanks.iter_mut().flatten().for_each(|tank| tank.shield = 0);
        for _ in 0..150 {
            battle.step([Order { direction: None, fire: true }; 2]);
        }
        assert_eq!((battle.score(0), battle.score(1)), (0, 0), "{}", MAPS[map as usize].name);
        assert!(battle.tanks[..2].iter().flatten().all(|tank| tank.armour == USUAL_ARMOUR));
    }
}

#[test]
fn thousands_of_random_orders_break_no_rule() {
    for mode in MODES {
        for map in 0..MAPS.len() as u8 {
            for seed in 0..6 {
                let mut battle = battle(mode, map, seed);
                let mut hands = [RandomHand::new(seed as u64), RandomHand::new(seed as u64 + 99)];
                for _ in 0..4000 {
                    battle.step([hands[0].order(), hands[1].order()]);
                    check(&battle);
                    if battle.outcome().is_some() {
                        break;
                    }
                }
            }
        }
    }
}

#[test]
fn a_tank_slides_into_the_line_at_a_corner() {
    let mut battle = empty(Mode::Waves);
    // A wall with a gap that is just as wide as a tank.
    for row in (0..ROWS).filter(|row| ![6, 7].contains(row)) {
        battle.field.cells_mut()[row][12] = Cell::Steel;
    }
    for start in -4..=4 {
        put(&mut battle, 0, Kind::Player, (10, 6), Direction::Right);
        battle.tanks[0].as_mut().unwrap().y += start * PIXEL;
        for _ in 0..30 {
            battle.step([go(Direction::Right), Order::default()]);
        }
        let tank = battle.tanks[0].unwrap();
        assert!(tank.x > 13 * CELL && tank.y == 6 * CELL, "from {start}: {tank:?}");
    }
    // Between two lines it takes the open one, also when that is farther away.
    put(&mut battle, 0, Kind::Player, (10, 7), Direction::Right);
    battle.tanks[0].as_mut().unwrap().y -= 3 * PIXEL;
    (0..30).for_each(|_| battle.step([go(Direction::Right), Order::default()]));
    assert!(battle.tanks[0].unwrap().x > 13 * CELL);
}

#[test]
fn a_tank_turns_at_once_and_stops_at_a_wall_without_a_gap() {
    let mut battle = empty(Mode::Waves);
    put(&mut battle, 0, Kind::Player, (5, 5), Direction::Right);
    battle.field.cells_mut()[8][5] = Cell::Steel;
    battle.step([go(Direction::Down), Order::default()]);
    assert_eq!(battle.tanks[0].unwrap().facing, Direction::Down);
    (0..30).for_each(|_| battle.step([go(Direction::Down), Order::default()]));
    assert_eq!(battle.tanks[0].unwrap().y, 6 * CELL);
    (0..200).for_each(|_| battle.step([go(Direction::Left), Order::default()]));
    assert_eq!(battle.tanks[0].unwrap().x, 0);
}

#[test]
fn ice_lets_a_tank_slide_on() {
    let glide = |cell: Cell| {
        let mut battle = empty(Mode::Waves);
        battle.field.cells_mut().iter_mut().for_each(|row| row.fill(cell));
        put(&mut battle, 0, Kind::Player, (5, 5), Direction::Right);
        (0..5).for_each(|_| battle.step([go(Direction::Right), Order::default()]));
        let let_go = battle.tanks[0].unwrap().x;
        (0..40).for_each(|_| battle.step(NOTHING));
        battle.tanks[0].unwrap().x - let_go
    };
    assert_eq!(glide(Cell::Floor), 0);
    assert!((CELL..3 * CELL).contains(&glide(Cell::Ice)));
}

#[test]
fn bricks_break_in_slabs_and_only_strong_shells_break_steel() {
    let shoot = |cell: Cell, level: u8| {
        let mut battle = empty(Mode::Waves);
        for row in 4..8 {
            battle.field.cells_mut()[row][12] = cell;
        }
        put(&mut battle, 0, Kind::Player, (5, 5), Direction::Right);
        battle.tanks[0].as_mut().unwrap().level = level;
        battle.step([Order { direction: None, fire: true }, Order::default()]);
        (0..40).for_each(|_| battle.step(NOTHING));
        assert_eq!(battle.shells().count(), if cell == Cell::Water { 1 } else { 0 });
        [4, 5, 6, 7].map(|row| battle.field.rows()[row][12])
    };
    let (whole, half) = (Cell::Brick(0b1111), Cell::Brick(0b1010));
    assert_eq!(shoot(whole, 0), [whole, half, half, whole]);
    assert_eq!(shoot(whole, STRONG_SHELLS), [whole, Cell::Brick(0), Cell::Brick(0), whole]);
    assert_eq!(shoot(Cell::Steel, 2), [Cell::Steel; 4]);
    assert_eq!(shoot(Cell::Steel, STRONG_SHELLS), [Cell::Steel, Cell::Floor, Cell::Floor, Cell::Steel]);
    assert_eq!(shoot(Cell::Water, 0), [Cell::Water; 4]);
}

#[test]
fn shells_meet_and_a_shield_holds() {
    let mut battle = empty(Mode::Duel);
    put(&mut battle, 0, Kind::Player, (5, 5), Direction::Right);
    put(&mut battle, 1, Kind::Player, (20, 5), Direction::Left);
    battle.step([Order { direction: None, fire: true }; 2]);
    assert_eq!(battle.shells().count(), 2);
    let mut has_met = false;
    for _ in 0..60 {
        battle.step(NOTHING);
        has_met |= battle.events().iter().any(|event| event.what == What::Meeting);
    }
    assert!(has_met && battle.shells().count() == 0);
    battle.tanks[1].as_mut().unwrap().shield = 1000;
    for _ in 0..200 {
        battle.step([Order { direction: None, fire: true }, Order::default()]);
    }
    assert_eq!((battle.score(0), battle.tanks[1].unwrap().armour), (0, USUAL_ARMOUR));
}

#[test]
fn a_shell_never_jumps_over_another_at_any_distance() {
    for apart in 0..200 {
        let mut battle = empty(Mode::Duel);
        battle.tanks = [None; 8];
        battle.players = Default::default();
        let shell =
            |x, direction, owner| Some(Shell { x, y: 5 * CELL, direction, speed: 6 * PIXEL, is_strong: false, owner });
        battle.shells[0] = shell(5 * CELL, Direction::Right, 0);
        battle.shells[1] = shell(12 * CELL + apart, Direction::Left, 1);
        (0..15).for_each(|_| battle.step(NOTHING));
        assert_eq!(battle.shells().count(), 0, "{apart} apart");
    }
}

#[test]
fn a_duel_counts_points_and_ends() {
    let mut battle = empty(Mode::Duel);
    let mut downs = 0;
    for step in 0..20_000 {
        battle.step([simple_player(&battle, 0), Order::default()]);
        check(&battle);
        for event in battle.events() {
            downs += (event.what == What::PlayerDown { player: 1 }) as u32;
        }
        assert_eq!(battle.score(0), downs);
        if battle.outcome().is_some() {
            assert!(step > 300);
            break;
        }
    }
    assert_eq!((battle.outcome(), downs), (Some(Outcome::Winner(0)), DUEL_POINTS));
    let end = battle.checksum();
    battle.step([go(Direction::Up); 2]);
    assert_eq!(battle.checksum(), end);
    assert!(battle.events().is_empty());
}

#[test]
fn a_draw_at_the_end_of_a_duel_goes_on() {
    let mut battle = empty(Mode::Duel);
    battle.players[0].score = DUEL_POINTS;
    battle.players[1].score = DUEL_POINTS;
    battle.step(NOTHING);
    assert_eq!(battle.outcome(), None);
    battle.players[1].score += 1;
    battle.step(NOTHING);
    assert_eq!(battle.outcome(), Some(Outcome::Winner(1)));
}

#[test]
fn duels_between_simple_players_end_on_every_map() {
    for map in 0..MAPS.len() as u8 {
        let mut wins = [0; 2];
        for seed in 0..6 {
            let mut battle = battle(Mode::Duel, map, seed);
            // A little chance, or two equal players would only ever hit each other's shells.
            let mut hands = [RandomHand::new(seed as u64 + 1), RandomHand::new(seed as u64 + 2)];
            let mut chance = Random::new(seed as u64);
            for _ in 0..30_000 {
                let orders = [0, 1].map(|player| {
                    let wild = hands[player].order();
                    if chance.chance(35) {
                        wild
                    } else {
                        simple_player(&battle, player)
                    }
                });
                battle.step(orders);
                if let Some(Outcome::Winner(player)) = battle.outcome() {
                    wins[player] += 1;
                    break;
                }
            }
        }
        assert_eq!(wins[0] + wins[1], 6, "{}: {wins:?}", MAPS[map as usize].name);
    }
}

#[test]
fn players_come_back_with_a_shield_and_far_from_the_other() {
    let mut battle = empty(Mode::Duel);
    put(&mut battle, 0, Kind::Player, (28, 13), Direction::Right);
    battle.tanks[1].as_mut().unwrap().shield = 0;
    battle.damage(1, 0, 9);
    (0..45).for_each(|_| battle.step(NOTHING));
    let tank = battle.tanks[1].expect("it is back");
    assert_eq!(tank.place(), (31, 1));
    assert!(tank.shield > 60);
    // Nobody appears where a tank stands.
    put(&mut battle, 1, Kind::Player, (1, 1), Direction::Right);
    battle.damage(0, 1, 9);
    (0..45).for_each(|_| battle.step(NOTHING));
    assert_eq!(battle.tanks[0].unwrap().place(), (1, 13));
}

#[test]
fn the_computer_leaves_the_player_alone_at_the_start() {
    for map in 0..MAPS.len() as u8 {
        for seed in 0..20 {
            let mut battle = battle(Mode::Waves, map, seed);
            for step in 0..150 {
                battle.step(NOTHING);
                assert!(step > 90 || battle.shells().count() == 0, "a shell at step {step}");
            }
            assert_eq!((battle.lives(0), battle.base()), (3, BASE_ARMOUR));
        }
    }
}

#[test]
fn nobody_at_the_keys_loses_in_the_end() {
    for map in 0..MAPS.len() as u8 {
        let mut ends: Vec<u32> = (0..9)
            .map(|seed| {
                let mut battle = battle(Mode::Waves, map, seed);
                while battle.outcome().is_none() && battle.steps() < 60_000 {
                    battle.step(NOTHING);
                }
                assert_eq!(battle.outcome(), Some(Outcome::Lost), "{}", MAPS[map as usize].name);
                battle.steps()
            })
            .collect();
        ends.sort();
        // There is time to come back to the base, usually more than half a minute.
        assert!(ends[0] > 300 && ends[4] > 900, "{}: {ends:?}", MAPS[map as usize].name);
    }
}

#[test]
fn a_simple_player_reaches_the_second_wave() {
    for mode in [Mode::Waves, Mode::Coop] {
        for map in 0..MAPS.len() as u8 {
            let waves = (0..8).map(|seed| {
                let mut battle = battle(mode, map, seed);
                for _ in 0..40_000 {
                    battle.step([simple_player(&battle, 0), simple_player(&battle, 1)]);
                    check(&battle);
                    if battle.outcome().is_some() {
                        break;
                    }
                }
                battle.wave()
            });
            let waves: Vec<u32> = waves.collect();
            let good = waves.iter().filter(|wave| **wave >= 2).count();
            assert!(good >= 5, "{mode:?} {}: {waves:?}", MAPS[map as usize].name);
        }
    }
}

#[test]
fn a_new_wave_is_larger_and_puts_the_bricks_back() {
    let mut battle = battle(Mode::Waves, 0, 5);
    battle.step(NOTHING);
    let first = battle.enemies_left();
    battle.field.blast(5 * CELL, 3 * CELL, Direction::Right, false);
    battle.to_come = 0;
    battle.step(NOTHING);
    assert_eq!(battle.events()[0].what, What::WaveCleared);
    (0..100).for_each(|_| battle.step(NOTHING));
    assert_eq!(battle.wave(), 2);
    assert!(battle.enemies_left() > first);
    assert_eq!(battle.field, Field::new(0, true));
}

#[test]
fn the_waves_go_on_at_the_largest_numbers() {
    for wave in [19, 9_266, u32::MAX / 8, u32::MAX - 2, u32::MAX] {
        for mode in [Mode::Waves, Mode::Coop] {
            let mut battle = battle(mode, 0, 5);
            battle.step(NOTHING);
            battle.wave = wave;
            battle.players[0].score = u32::MAX - 60;
            battle.players[1].score = u32::MAX - 60;
            for _ in 0..3 {
                let before = battle.wave;
                // All tanks of the wave are destroyed.
                battle.to_come = 0;
                battle.tanks[FIRST_ENEMY..].fill(None);
                battle.step(NOTHING);
                assert!(battle.events().iter().any(|event| event.what == What::WaveCleared));
                let mut most = 0;
                for _ in 0..600 {
                    battle.step([simple_player(&battle, 0), simple_player(&battle, 1)]);
                    check(&battle);
                    most = most.max(battle.enemies_left());
                    battle.base = BASE_ARMOUR;
                    battle.players.iter_mut().for_each(|player| player.lives = player.lives.max(1));
                }
                assert!(battle.wave > before || before == u32::MAX);
                // As many tanks come as in wave 20, and they still arrive.
                assert_eq!(most, if mode == Mode::Coop { 30 } else { 20 });
                assert!(battle.tanks[FIRST_ENEMY..].iter().flatten().count() > 0 && battle.outcome().is_none());
            }
            assert_eq!((battle.score(0), battle.total()), (u32::MAX, u32::MAX));
        }
    }
}

#[test]
fn pickups_do_what_they_say() {
    let with = |mode: Mode, kind: PickupKind| {
        let mut battle = empty(mode);
        put(&mut battle, 0, Kind::Player, (10, 5), Direction::Right);
        put(&mut battle, 2, Kind::Patrol, (30, 1), Direction::Right);
        put(&mut battle, 3, Kind::Heavy, (30, 12), Direction::Right);
        if mode == Mode::Duel {
            battle.tanks[2] = None;
            battle.tanks[3] = None;
        }
        battle.base = 1;
        battle.pickups[0] = Some(Pickup { kind, x: 10 * CELL, y: 5 * CELL, left: 50 });
        battle.step(NOTHING);
        assert_eq!(battle.pickups().count(), 0);
        battle
    };
    assert!(with(Mode::Waves, PickupKind::Shield).tanks[0].unwrap().shield > 250);
    assert_eq!(with(Mode::Waves, PickupKind::Shells).tanks[0].unwrap().level, 1);
    let repaired = with(Mode::Waves, PickupKind::Repair);
    assert_eq!((repaired.base(), repaired.tanks[0].unwrap().armour), (BASE_ARMOUR, MOST_ARMOUR));
    assert_eq!(repaired.field.rows()[6][0], Cell::Brick(0b1111));
    let frozen = with(Mode::Waves, PickupKind::Freeze);
    assert!(frozen.is_frozen(2) && !frozen.is_frozen(0));
    let bombed = with(Mode::Waves, PickupKind::Bomb);
    assert!(bombed.tanks[2].is_none() && bombed.tanks[3].unwrap().armour == 1);
    assert!(bombed.score(0) >= 100);
    let duel = with(Mode::Duel, PickupKind::Freeze);
    assert!(duel.is_frozen(1) && !duel.is_frozen(0));
}

#[test]
fn pickups_appear_and_go_away() {
    for mode in MODES {
        let mut seen = 0;
        for seed in 0..10 {
            let mut battle = battle(mode, seed as u8, seed);
            battle.drop_pickup();
            seen += battle.pickups().count();
            if let Some(pickup) = battle.pickups().next() {
                assert!(battle.field.fits(pickup.x, pickup.y));
                assert!(mode != Mode::Duel || (pickup.x == 16 * CELL && pickup.kind != PickupKind::Bomb));
            }
            battle.until_pickup = u16::MAX;
            battle.rest = u16::MAX;
            (0..450).for_each(|_| battle.step(NOTHING));
            assert_eq!(battle.pickups().count(), 0);
        }
        assert!(seen >= 8, "{mode:?}: {seen}");
    }
}

#[test]
fn the_base_stands_the_shells_of_the_players_and_falls_to_the_others() {
    let mut battle = battle(Mode::Waves, 0, 1);
    battle.rest = u16::MAX;
    battle.field.cells_mut()[7][2] = Cell::Floor;
    battle.field.cells_mut()[8][2] = Cell::Floor;
    put(&mut battle, 0, Kind::Player, (3, 7), Direction::Left);
    (0..60).for_each(|_| battle.step([Order { direction: None, fire: true }, Order::default()]));
    assert_eq!(battle.base(), BASE_ARMOUR);
    battle.tanks[0] = None;
    battle.players[0].wait = u16::MAX;
    put(&mut battle, 2, Kind::Patrol, (3, 7), Direction::Left);
    let end = (0..20_000).find_map(|_| {
        battle.step(NOTHING);
        battle.outcome()
    });
    assert_eq!((end, battle.base()), (Some(Outcome::Lost), 0));
}

#[test]
fn bushes_hide_a_tank_from_afar() {
    let shots = |cell: Cell| {
        let mut battle = empty(Mode::Waves);
        for row in 5..7 {
            for column in 5..7 {
                battle.field.cells_mut()[row][column] = cell;
            }
        }
        put(&mut battle, 0, Kind::Player, (5, 5), Direction::Up);
        battle.tanks[0].as_mut().unwrap().shield = u16::MAX;
        put(&mut battle, 2, Kind::Sharpshooter, (25, 5), Direction::Left);
        let mut shots = 0;
        for _ in 0..60 {
            battle.tanks[2] = battle.tanks[2].map(|tank| Tank { x: 25 * CELL, y: 5 * CELL, ..tank });
            battle.step(NOTHING);
            shots += battle.events().iter().filter(|event| matches!(event.what, What::Shot { .. })).count();
        }
        shots
    };
    assert!(shots(Cell::Floor) >= 1);
    assert!(shots(Cell::Bush) <= 1, "{}", shots(Cell::Bush));
}
