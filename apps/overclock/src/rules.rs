//! The machine: two cores, the queue, the tasks that wait for a device, and the zombies. It knows neither a screen nor a key.

use arcade::{Bounded, Random, Ring, STEP};

use crate::task::{Class, Policy, Task, PATIENCE};

pub const CORES: usize = 2;
/// The table of processes. A task has a place in it from its start until its zombie is reaped.
pub const SLOTS: usize = 12;
/// The time that a core needs to put one task away and take another one.
pub const SWITCH: f32 = 0.6;
/// The extra work of a task whose data is in the cache of the other core.
pub const COLD: f32 = 0.9;
/// How long a task runs at once with time slices.
const SLICE: f32 = 2.0;
/// The first tasks come when the machine starts, and a wave takes so long.
pub const WAVE: f32 = 30.0;
pub const HOTTEST: f32 = 100.0;
/// After it got too hot the machine is slow until it is this cool again.
const COOL_AGAIN: f32 = 55.0;
/// The timeline has a column for each part of a second.
pub const COLUMN: f32 = 0.2;
pub const COLUMNS: usize = 146;

const STARVED: f32 = 6.0;
const MISSED: f32 = 8.0;
const REFUSED: f32 = 6.0;

/// The clock of both cores.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub enum Clock {
    Cool,
    #[default]
    Normal,
    Fast,
}

impl Clock {
    pub fn name(self) -> &'static str {
        ["0.5x", "1x", "2x"][self as usize]
    }

    pub fn speed(self) -> f32 {
        [0.5, 1.0, 2.0][self as usize]
    }

    /// How much warmer the machine gets in a second.
    fn heat(self) -> f32 {
        [-16.0, -5.0, 11.0][self as usize]
    }
}

/// What a column of the timeline says about a core.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub enum Mark {
    #[default]
    Idle,
    Switch,
    Work(Class),
    Hung,
}

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub enum Event {
    #[default]
    Dispatched,
    Cold,
    Nothing,
    Done,
    Missed,
    Starved,
    Refused,
    Reaped,
    Hung,
    TooHot,
    Clock(Clock),
    Policy(Policy),
    Wave(u32),
    Over,
}

#[derive(Clone, Copy, Debug, Default)]
pub struct Core {
    pub task: Option<Task>,
    /// The seconds until the switch is done.
    pub switch: f32,
    /// How long the task has run, for time slices. It is time on the wall, whatever the clock of the cores does.
    ran: f32,
}

/// A task that waits for a device, and for how long still.
#[derive(Clone, Copy, Debug, Default)]
pub struct Waiting {
    pub task: Task,
    pub left: f32,
}

pub struct Rules {
    pub cores: [Core; CORES],
    /// In the order of the policy.
    pub queue: Bounded<Task, SLOTS>,
    pub waiting: Bounded<Waiting, SLOTS>,
    /// The numbers of the zombies, the oldest one first.
    pub zombies: Bounded<u32, SLOTS>,
    /// The task that is chosen, by its number, so that it stays chosen when the order changes.
    chosen: Option<u32>,
    pub policy: Policy,
    pub clock: Clock,
    pub heat: f32,
    /// It got too hot, and stays slow until it is cool again.
    pub is_throttled: bool,
    pub sla: f32,
    pub score: u32,
    pub done: u32,
    /// Tasks done in a row without a complaint.
    pub streak: u32,
    pub wave: u32,
    pub timeline: Ring<[Mark; CORES], COLUMNS>,
    pub is_over: bool,
    pub events: Bounded<Event, 16>,
    random: Random,
    time: f32,
    next_pid: u32,
    turn: u32,
    until_task: f32,
    until_column: f32,
}

impl Rules {
    pub fn new(seed: u64, first_wave: u32) -> Rules {
        let mut rules = Rules {
            cores: Default::default(),
            queue: Bounded::default(),
            waiting: Bounded::default(),
            zombies: Bounded::default(),
            chosen: None,
            policy: Policy::default(),
            clock: Clock::default(),
            heat: 30.0,
            is_throttled: false,
            sla: 100.0,
            score: 0,
            done: 0,
            streak: 0,
            wave: first_wave,
            timeline: Ring::default(),
            is_over: false,
            events: Bounded::default(),
            random: Random::new(seed),
            time: 0.0,
            next_pid: 100,
            turn: 0,
            until_task: 2.5,
            until_column: COLUMN,
        };
        (0..4).for_each(|_| rules.fork());
        rules
    }

    /// How many places of the table are taken.
    pub fn used(&self) -> usize {
        let running = self.cores.iter().filter(|core| core.task.is_some()).count();
        self.queue.len() + self.waiting.len() + self.zombies.len() + running
    }

    /// The place of the chosen task in the queue.
    pub fn chosen(&self) -> usize {
        self.queue.iter().position(|task| Some(task.pid) == self.chosen).unwrap_or(0)
    }

    /// Points for a task are worth more after some without a complaint.
    pub fn multiplier(&self) -> u32 {
        1 + (self.streak / 6).min(4)
    }

    /// How hard the wave is, from 0 to nearly 1.
    fn pressure(&self) -> f32 {
        1.0 - 0.87f32.powi(self.wave.saturating_sub(1).min(60) as i32)
    }

    fn lose(&mut self, amount: f32, event: Event) {
        self.sla = (self.sla - amount).max(0.0);
        self.streak = 0;
        self.events.push(event);
        if self.sla <= 0.0 && !self.is_over {
            self.is_over = true;
            self.events.push(Event::Over);
        }
    }

    fn sort(&mut self) {
        self.policy.sort(&mut self.queue);
    }

    /// Puts a task at the end of the queue, and then the policy decides.
    fn enqueue(&mut self, mut task: Task) {
        self.turn += 1;
        task.turn = self.turn;
        task.age = 0.0;
        self.queue.push(task);
        self.sort();
    }

    /// A new task starts, if the table has a place.
    fn fork(&mut self) {
        if self.used() >= SLOTS {
            return self.lose(REFUSED, Event::Refused);
        }
        let class = match self.random.below(100) {
            0..=29 => Class::Rt,
            30..=61 => Class::Io,
            _ => Class::Cpu,
        };
        let burst = match class {
            Class::Rt => self.random.range(1.0, 2.0),
            Class::Io => self.random.range(0.6, 1.2),
            Class::Cpu => self.random.range(2.4, 4.6),
        };
        let spare = self.random.range(8.0, 12.0) - 3.5 * self.pressure();
        self.next_pid = if self.next_pid >= 999 { 100 } else { self.next_pid + 1 };
        let task = Task {
            pid: self.next_pid,
            class,
            left: burst,
            burst,
            deadline: (class == Class::Rt).then_some(burst + spare),
            trips: if class == Class::Io { 1 + self.random.below(2) } else { 0 },
            ..Task::default()
        };
        self.enqueue(task);
    }

    /// Moves the choice up or down the queue, and stops at its ends.
    pub fn choose(&mut self, by: i32) {
        let last = self.queue.len().saturating_sub(1) as i32;
        let index = (self.chosen() as i32 + by).clamp(0, last);
        self.chosen = self.queue.get(index as usize).map(|task| task.pid);
    }

    /// Sends the chosen task to a core. A task that runs there goes back into the queue, and the switch takes time.
    pub fn dispatch(&mut self, core: usize) {
        // A hung task gives its core back only to a reap.
        let is_hung = self.cores[core].task.is_some_and(|task| task.is_hung);
        if self.queue.is_empty() || self.is_over || is_hung {
            self.events.push(Event::Nothing);
            return;
        }
        let index = self.chosen();
        let mut task = self.queue.remove(index);
        // The next one in its place is chosen now, so that two keys fill both cores.
        self.chosen = None;
        let is_cold = task.warm.is_some_and(|warm| warm != core);
        task.age = 0.0;
        let before = self.cores[core].task.replace(task);
        self.cores[core].ran = 0.0;
        if let Some(before) = before {
            self.cores[core].switch = SWITCH;
            self.enqueue(before);
        }
        self.events.push(if is_cold { Event::Cold } else { Event::Dispatched });
    }

    /// Clears one zombie out of the table, and a hung task first, as it also blocks a core.
    pub fn reap(&mut self) {
        let hung = self.cores.iter_mut().find(|core| core.task.is_some_and(|task| task.is_hung));
        let was_there = match hung {
            Some(core) => core.task.take().is_some(),
            None => self.zombies.take_first().is_some(),
        };
        if was_there {
            self.score = self.score.saturating_add(5);
        }
        self.events.push(if was_there { Event::Reaped } else { Event::Nothing });
    }

    pub fn change_policy(&mut self) {
        self.policy = self.policy.next();
        self.sort();
        self.chosen = None;
        self.events.push(Event::Policy(self.policy));
    }

    /// Asks for a clock. The same again asks for the normal one. A machine that is too hot stays slow.
    pub fn change_clock(&mut self, clock: Clock) {
        if self.is_throttled {
            self.events.push(Event::Nothing);
            return;
        }
        self.clock = if self.clock == clock { Clock::Normal } else { clock };
        self.events.push(Event::Clock(self.clock));
    }

    fn warm_up(&mut self) {
        self.heat = (self.heat + self.clock.heat() * STEP).clamp(25.0, HOTTEST);
        if self.heat >= HOTTEST && !self.is_throttled {
            (self.is_throttled, self.clock) = (true, Clock::Cool);
            self.events.push(Event::TooHot);
        }
        if self.is_throttled && self.heat <= COOL_AGAIN {
            (self.is_throttled, self.clock) = (false, Clock::Normal);
            self.events.push(Event::Clock(Clock::Normal));
        }
    }

    fn finish(&mut self, task: Task) {
        if task.trips > 0 {
            let burst = self.random.range(0.6, 1.2);
            let back = Task { trips: task.trips - 1, left: burst, burst, ..task };
            // A task has a place in the table, and so there is one here.
            self.waiting.push(Waiting { task: back, left: self.random.range(1.8, 3.6) });
            return;
        }
        let points = task.class.points() * self.multiplier() * (10 + self.wave.min(30)) / 10;
        self.score = self.score.saturating_add(points);
        self.done += 1;
        self.streak += 1;
        self.sla = (self.sla + 1.2).min(100.0);
        self.events.push(Event::Done);
        // Its parent doesn't ask for it, so it keeps its place.
        if self.random.chance(24 + (self.pressure() * 26.0) as u32) {
            self.zombies.push(task.pid);
        }
    }

    fn run(&mut self, index: usize) {
        let speed = self.clock.speed();
        let core = &mut self.cores[index];
        if core.switch > 0.0 {
            core.switch = (core.switch - STEP).max(0.0);
            return;
        }
        let Some(task) = core.task.as_mut().filter(|task| !task.is_hung) else { return };
        // Only work brings its data into the cache, so a task that was sent away during the switch hasn't moved.
        if task.warm.replace(index).is_some_and(|warm| warm != index) {
            task.left += COLD;
            task.burst = task.burst.max(task.left);
        }
        let was_early = task.left > task.burst * 0.4;
        task.left -= STEP * speed;
        core.ran += STEP;
        let (task, ran) = (*task, core.ran);
        if task.left <= 0.0 {
            core.task = None;
            return self.finish(task);
        }
        // Now and then a long one stops for good in the middle of its work.
        let reaches_middle = was_early && task.left <= task.burst * 0.4;
        if task.class == Class::Cpu && self.wave >= 2 && reaches_middle && self.random.chance(9) {
            if let Some(task) = &mut self.cores[index].task {
                task.is_hung = true;
            }
            self.events.push(Event::Hung);
            return;
        }
        if self.policy == Policy::Rr && ran >= SLICE && !self.queue.is_empty() {
            self.cores[index] = Core { task: None, switch: SWITCH, ran: 0.0 };
            self.enqueue(task);
        }
    }

    /// Time passes for those that don't run. A task too late is taken out, wherever it is.
    fn age(&mut self) {
        for index in 0..CORES {
            if let Some(deadline) = self.cores[index].task.as_mut().and_then(|task| task.deadline.as_mut()) {
                *deadline -= STEP;
                if *deadline <= 0.0 {
                    self.cores[index].task = None;
                    self.lose(MISSED, Event::Missed);
                }
            }
        }
        let mut index = 0;
        while index < self.queue.len() {
            let task = &mut self.queue[index];
            task.age += STEP;
            if let Some(deadline) = &mut task.deadline {
                *deadline -= STEP;
            }
            let (is_late, is_starved) = (task.deadline.is_some_and(|left| left <= 0.0), task.age >= PATIENCE);
            if is_late {
                self.queue.remove(index);
                self.lose(MISSED, Event::Missed);
                continue;
            }
            if is_starved {
                // It complains, and then waits once more.
                task.age = 0.0;
                self.lose(STARVED, Event::Starved);
            }
            index += 1;
        }
        let mut index = 0;
        while index < self.waiting.len() {
            self.waiting[index].left -= STEP;
            if self.waiting[index].left <= 0.0 {
                let task = self.waiting.remove(index).task;
                self.enqueue(task);
            } else {
                index += 1;
            }
        }
    }

    fn load(&mut self) {
        self.time += STEP;
        if self.time >= WAVE {
            self.time = 0.0;
            self.wave += 1;
            self.events.push(Event::Wave(self.wave));
            // Every third wave begins with a crowd.
            (0..if self.wave.is_multiple_of(3) { 2 } else { 0 }).for_each(|_| self.fork());
        }
        self.until_task -= STEP;
        if self.until_task <= 0.0 {
            self.until_task = self.random.range(0.75, 1.25) * (2.3 - 1.65 * self.pressure());
            self.fork();
        }
    }

    fn mark(&self, core: &Core) -> Mark {
        match core.task {
            _ if core.switch > 0.0 => Mark::Switch,
            None => Mark::Idle,
            Some(task) if task.is_hung => Mark::Hung,
            Some(task) => Mark::Work(task.class),
        }
    }

    pub fn step(&mut self) {
        if self.is_over {
            return;
        }
        self.warm_up();
        (0..CORES).for_each(|index| self.run(index));
        self.age();
        self.load();
        self.until_column -= STEP;
        if self.until_column <= 0.0 {
            self.until_column += COLUMN;
            self.timeline.push([self.mark(&self.cores[0]), self.mark(&self.cores[1])]);
        }
    }
}

#[cfg(test)]
pub mod tests {
    use super::*;

    /// A machine without any task, to which none comes.
    fn empty() -> Rules {
        let mut rules = Rules::new(1, 1);
        rules.queue.clear();
        rules.until_task = 1e9;
        rules
    }

    fn task(pid: u32, left: f32) -> Task {
        Task { pid, left, burst: left, ..Task::default() }
    }

    fn run(rules: &mut Rules, seconds: f32) {
        (0..(seconds / STEP).round() as u32).for_each(|_| rules.step());
    }

    /// Fills idle cores from the front of the queue, with the nearest deadlines first, and reaps.
    pub fn operate(rules: &mut Rules) {
        if rules.policy != Policy::Edf {
            rules.change_policy();
        }
        let is_hung = rules.cores.iter().any(|core| core.task.is_some_and(|task| task.is_hung));
        if is_hung || rules.zombies.len() > 2 {
            rules.reap();
        }
        let wants_fast = rules.queue.len() > 3 && rules.heat < 85.0;
        if !rules.is_throttled && wants_fast != (rules.clock == Clock::Fast) && (wants_fast || rules.heat > 92.0) {
            rules.change_clock(Clock::Fast);
        }
        for core in 0..CORES {
            if rules.cores[core].task.is_none() && !rules.queue.is_empty() {
                rules.dispatch(core);
            }
        }
    }

    #[test]
    fn a_task_on_the_other_core_starts_with_a_cold_cache() {
        for (core, extra, event) in [(0, 0.0, Event::Dispatched), (1, COLD, Event::Cold)] {
            let mut rules = empty();
            rules.enqueue(Task { warm: Some(0), ..task(1, 2.0) });
            rules.dispatch(core);
            assert_eq!((rules.cores[core].task.unwrap().left, rules.events[0]), (2.0, event));
            rules.step();
            let running = rules.cores[core].task.unwrap();
            assert_eq!((running.left, running.warm), (2.0 + extra - STEP, Some(core)));
            assert!(running.left <= running.burst);
        }
        // One that never ran has nothing in any cache.
        let mut rules = empty();
        rules.enqueue(task(1, 2.0));
        rules.dispatch(1);
        rules.step();
        assert_eq!(rules.cores[1].task.unwrap().left, 2.0 - STEP);
    }

    #[test]
    fn a_task_that_is_replaced_during_the_switch_has_not_moved_to_that_core() {
        let mut rules = empty();
        rules.enqueue(task(1, 9.0));
        rules.dispatch(0);
        run(&mut rules, 1.0);
        for (pid, warm) in [(2, None), (3, Some(1))] {
            rules.enqueue(Task { warm, ..task(pid, 2.0) });
            rules.dispatch(0);
            run(&mut rules, SWITCH * 0.5);
            // The first one takes its core back before the other has done any work.
            rules.dispatch(0);
            let back = rules.queue[0];
            assert_eq!((back.pid, back.left, back.burst, back.warm), (pid, 2.0, 2.0, warm));
            rules.queue.clear();
            run(&mut rules, SWITCH + 0.1);
        }
    }

    #[test]
    fn a_busy_core_needs_time_to_switch_and_an_idle_one_does_not() {
        let mut rules = empty();
        rules.enqueue(task(1, 3.0));
        rules.dispatch(0);
        assert_eq!(rules.cores[0].switch, 0.0);
        run(&mut rules, 1.0);
        rules.enqueue(task(2, 1.0));
        rules.dispatch(0);
        assert_eq!((rules.cores[0].switch, rules.cores[0].task.unwrap().pid), (SWITCH, 2));
        // The first one went back, with what was left of it and its warm cache.
        let back = rules.queue[0];
        assert!(back.pid == 1 && (back.left - 2.0).abs() < 0.05 && back.warm == Some(0));
        run(&mut rules, SWITCH * 0.8);
        assert_eq!(rules.cores[0].task.unwrap().left, 1.0, "no work is done in the switch");
        assert_eq!(rules.timeline.back(0).unwrap()[0], Mark::Switch);
        run(&mut rules, SWITCH);
        assert!(rules.cores[0].task.unwrap().left < 1.0);
    }

    #[test]
    fn time_slices_send_a_task_back_to_the_end() {
        let mut rules = empty();
        rules.policy = Policy::Rr;
        rules.enqueue(task(1, 9.0));
        rules.dispatch(0);
        run(&mut rules, SLICE + 1.0);
        assert!(rules.cores[0].task.is_some(), "alone it goes on");
        rules.enqueue(task(2, 9.0));
        run(&mut rules, 0.1);
        assert!(rules.cores[0].task.is_none() && rules.cores[0].switch > 0.0);
        assert_eq!([rules.queue[0].pid, rules.queue[1].pid], [2, 1]);
    }

    #[test]
    fn a_slice_and_a_switch_take_the_same_time_at_every_clock() {
        for clock in [Clock::Cool, Clock::Normal, Clock::Fast] {
            let mut rules = empty();
            (rules.policy, rules.clock) = (Policy::Rr, clock);
            rules.enqueue(task(1, 9.0));
            rules.enqueue(task(2, 9.0));
            rules.dispatch(0);
            run(&mut rules, SLICE - 0.1);
            assert!(rules.cores[0].task.is_some(), "{clock:?}");
            run(&mut rules, 0.15);
            assert!(rules.cores[0].task.is_none(), "{clock:?}");
            run(&mut rules, SWITCH - 0.15);
            assert!(rules.cores[0].switch > 0.0, "{clock:?}");
            run(&mut rules, 0.15);
            assert_eq!(rules.cores[0].switch, 0.0, "{clock:?}");
        }
    }

    #[test]
    fn the_queue_follows_the_policy_and_the_choice_stays_on_its_task() {
        let mut rules = empty();
        rules.enqueue(task(1, 5.0));
        rules.enqueue(Task { deadline: Some(30.0), ..task(2, 3.0) });
        rules.enqueue(task(3, 1.0));
        let pids = |rules: &Rules| rules.queue.iter().map(|task| task.pid).collect::<Vec<u32>>();
        for wanted in [[3, 2, 1], [2, 1, 3], [1, 2, 3], [1, 2, 3]] {
            rules.change_policy();
            assert_eq!(pids(&rules), wanted, "{:?}", rules.policy);
        }
        rules.policy = Policy::Sjf;
        rules.sort();
        rules.choose(1);
        rules.enqueue(task(4, 0.5));
        assert_eq!((rules.chosen(), rules.queue[rules.chosen()].pid), (2, 2));
        rules.choose(9);
        assert_eq!(rules.chosen(), 3);
        rules.choose(-9);
        rules.dispatch(1);
        assert_eq!((rules.cores[1].task.unwrap().pid, rules.chosen()), (4, 0));
    }

    #[test]
    fn a_task_that_waits_too_long_costs_a_part_of_the_sla() {
        let mut rules = empty();
        rules.enqueue(task(1, 5.0));
        rules.streak = 9;
        run(&mut rules, PATIENCE - 0.1);
        assert_eq!((rules.sla, rules.queue[0].age > PATIENCE * 0.9), (100.0, true));
        run(&mut rules, 0.2);
        assert_eq!((rules.sla, rules.streak, rules.queue.len()), (100.0 - STARVED, 0, 1));
        assert!(rules.queue[0].age < 1.0 && rules.events.contains(&Event::Starved));
        // On a core it doesn't age.
        rules.dispatch(0);
        run(&mut rules, 2.0);
        assert_eq!(rules.cores[0].task.unwrap().age, 0.0);
    }

    #[test]
    fn a_task_that_is_too_late_is_gone_from_the_queue_and_from_a_core() {
        let mut rules = empty();
        rules.enqueue(Task { class: Class::Rt, deadline: Some(1.0), ..task(1, 5.0) });
        rules.enqueue(Task { class: Class::Rt, deadline: Some(1.5), ..task(2, 5.0) });
        rules.dispatch(0);
        run(&mut rules, 1.1);
        assert!(rules.cores[0].task.is_none() && rules.sla == 100.0 - MISSED);
        run(&mut rules, 0.5);
        assert!(rules.queue.is_empty() && rules.sla == 100.0 - 2.0 * MISSED);
    }

    #[test]
    fn an_io_task_goes_away_and_comes_back() {
        let mut rules = empty();
        rules.enqueue(Task { class: Class::Io, trips: 1, ..task(1, 0.5) });
        rules.dispatch(1);
        run(&mut rules, 0.6);
        assert!(rules.waiting.len() == 1 && rules.queue.is_empty() && rules.done == 0 && rules.used() == 1);
        run(&mut rules, 3.7);
        assert!(rules.waiting.is_empty());
        assert_eq!((rules.queue[0].pid, rules.queue[0].warm, rules.queue[0].trips), (1, Some(1), 0));
        rules.dispatch(1);
        run(&mut rules, 1.3);
        assert_eq!((rules.done, rules.queue.len(), rules.waiting.len()), (1, 0, 0));
    }

    #[test]
    fn zombies_take_places_until_they_are_reaped() {
        let mut rules = empty();
        (0..SLOTS as u32).for_each(|pid| assert!(rules.zombies.push(pid)));
        assert_eq!(rules.used(), SLOTS);
        rules.fork();
        assert!(rules.queue.is_empty() && rules.sla == 100.0 - REFUSED && rules.events.contains(&Event::Refused));
        rules.reap();
        assert_eq!((rules.used(), rules.zombies[0]), (SLOTS - 1, 1), "the oldest one goes first");
        rules.fork();
        assert_eq!((rules.queue.len(), rules.sla), (1, 100.0 - REFUSED));
        // Tasks that end leave some behind.
        let mut rules = empty();
        for pid in 0..40 {
            rules.finish(task(pid, 0.0));
            rules.events.clear();
        }
        assert!((3..=SLOTS).contains(&rules.zombies.len()));
    }

    #[test]
    fn a_hung_task_blocks_its_core_until_it_is_reaped() {
        let mut rules = empty();
        rules.zombies.push(7);
        rules.enqueue(Task { is_hung: true, ..task(1, 2.0) });
        rules.dispatch(0);
        run(&mut rules, 5.0);
        assert_eq!((rules.cores[0].task.unwrap().left, rules.done), (2.0, 0));
        assert_eq!(rules.timeline.back(0).unwrap()[0], Mark::Hung);
        // No other task takes its place, and the one that was chosen stays in the queue.
        rules.enqueue(task(2, 1.0));
        rules.events.clear();
        rules.dispatch(0);
        assert_eq!(
            (rules.cores[0].task.unwrap().pid, rules.cores[0].switch, rules.events[0]),
            (1, 0.0, Event::Nothing)
        );
        assert_eq!((rules.queue.len(), rules.queue[0].pid), (1, 2));
        rules.reap();
        assert!(rules.cores[0].task.is_none() && rules.zombies.len() == 1);
        rules.reap();
        rules.events.clear();
        rules.reap();
        assert_eq!(rules.events[0], Event::Nothing);
    }

    #[test]
    fn the_fast_clock_does_twice_the_work_and_gets_hot() {
        let left = |clock| {
            let mut rules = empty();
            rules.enqueue(task(1, 9.0));
            rules.dispatch(0);
            rules.change_clock(clock);
            run(&mut rules, 2.0);
            (9.0 - rules.cores[0].task.unwrap().left, rules.heat)
        };
        let ((cool, cool_heat), (fast, fast_heat)) = (left(Clock::Cool), left(Clock::Fast));
        assert!((cool - 1.0).abs() < 0.05 && (fast - 4.0).abs() < 0.1 && cool_heat < 30.0 && fast_heat > 50.0);

        let mut rules = empty();
        rules.change_clock(Clock::Fast);
        run(&mut rules, 20.0);
        assert!(rules.events.contains(&Event::TooHot));
        let mut rules = empty();
        rules.heat = 99.9;
        rules.change_clock(Clock::Fast);
        run(&mut rules, 0.2);
        assert!(rules.is_throttled && rules.clock == Clock::Cool && rules.heat <= HOTTEST);
        rules.change_clock(Clock::Fast);
        assert_eq!(rules.clock, Clock::Cool, "it can't be made fast now");
        run(&mut rules, 3.0);
        assert!(!rules.is_throttled && rules.clock == Clock::Normal);
        run(&mut rules, 60.0);
        assert_eq!(rules.heat, 25.0);
        rules.change_clock(Clock::Fast);
        rules.change_clock(Clock::Fast);
        assert_eq!(rules.clock, Clock::Normal, "the same key again takes it back");
    }

    #[test]
    fn the_timeline_forgets_its_oldest_columns() {
        let mut rules = empty();
        rules.enqueue(task(1, 1.0));
        rules.dispatch(1);
        run(&mut rules, 1.5);
        assert!(rules.timeline.iter().any(|marks| marks == [Mark::Idle, Mark::Work(Class::Cpu)]));
        run(&mut rules, COLUMNS as f32 * COLUMN);
        assert_eq!(rules.timeline.len(), COLUMNS);
        assert!(rules.timeline.iter().all(|marks| marks == [Mark::Idle; 2]));
    }

    #[test]
    fn a_machine_that_nobody_runs_ends_and_one_that_is_run_well_goes_on_longer() {
        let time = |operate: fn(&mut Rules)| {
            (0..10)
                .map(|seed| {
                    let mut rules = Rules::new(seed, 1);
                    let mut steps = 0;
                    while !rules.is_over && steps < 60 * 1800 {
                        // A hand is not faster than this.
                        if steps % 25 == 0 {
                            operate(&mut rules);
                        }
                        rules.step();
                        rules.events.clear();
                        assert!(rules.used() <= SLOTS && (0.0..=100.0).contains(&rules.sla));
                        steps += 1;
                    }
                    assert!(rules.is_over, "it goes on forever");
                    steps as f32 * STEP
                })
                .sum::<f32>()
                / 10.0
        };
        let (alone, run) = (time(|_| ()), time(operate));
        assert!((30.0..90.0).contains(&alone), "{alone}");
        assert!((180.0..1200.0).contains(&run), "{run}");
    }

    #[test]
    fn a_new_machine_has_nothing_of_the_last_one() {
        let mut rules = Rules::new(4, 1);
        for _ in 0..3000 {
            operate(&mut rules);
            rules.step();
        }
        assert!(rules.score > 0);
        rules = Rules::new(4, 3);
        assert_eq!((rules.score, rules.done, rules.wave, rules.sla, rules.streak), (0, 0, 3, 100.0, 0));
        assert_eq!((rules.queue.len(), rules.used(), rules.timeline.len(), rules.heat), (4, 4, 0, 30.0));
        assert!(!rules.is_over && !rules.is_throttled && rules.clock == Clock::Normal);
    }
}
