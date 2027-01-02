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
/// How much faster a task works on the core that still has its data.
pub const HOT: f32 = 1.5;
/// So many steps of the combo make the points worth one time more, up to MOST times.
pub const COMBO: u32 = 6;
const MOST: u32 = 5;
/// The combo is full just before it would be worth yet another time, so that a complaint always costs something.
pub const FULL_COMBO: u32 = COMBO * MOST - 1;
/// So many deadlines met in a row are a clean burst. It cools the machine down and gives back a part of the SLA.
pub const BURST: u32 = 3;
const BURST_COOLS: f32 = 25.0;
const BURST_GIVES: f32 = 6.0;
const BURST_POINTS: u32 = 50;
/// From here on the player is told about the heat.
pub const WARM: f32 = 80.0;
/// How long a core shows the points of a task that is done.
pub const FLASH: f32 = 0.9;
/// How long a task runs at once with time slices.
const SLICE: f32 = 2.0;
/// The first tasks come when the machine starts, and a wave takes so long.
pub const WAVE: f32 = 30.0;
/// Every third wave begins with so many tasks at once. The player is told some seconds before, to make room in the table.
const SPIKE_EVERY: u32 = 3;
pub const SPIKE: usize = 2;
const SPIKE_NOTICE: f32 = 5.0;
pub const HOTTEST: f32 = 100.0;
const COOLEST: f32 = 25.0;
/// After it got too hot the machine is slow until it is this cool again.
const COOL_AGAIN: f32 = 55.0;
/// The timeline has a column for each part of a second.
pub const COLUMN: f32 = 0.2;
pub const COLUMNS: usize = 146;

/// The seconds between two tasks, in the first wave and in one without an end.
const SLOWEST: f32 = 2.6;
const FASTEST: f32 = 0.6;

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
    /// Work with a warm cache.
    Hot(Class),
    Hung,
}

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub enum Event {
    #[default]
    Dispatched,
    Cold,
    /// A task goes back to the core that has its data.
    Hot,
    Nothing,
    /// The core has a hung task, so it takes no other.
    Blocked,
    Done,
    /// The points are worth more from now on.
    Combo(u32),
    /// Several deadlines were met in a row.
    CleanBurst,
    /// A task in the queue needs a core now.
    Urgent(Class, u32),
    HeatRises,
    /// Several tasks will come at once, and whether the table has too little room for them now.
    SpikeAhead(bool),
    Missed,
    Starved,
    Refused,
    /// So many zombies at once, and none for a hung task.
    Reaped(u32),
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
    /// The points of the task that was done here last, and how long they still show.
    pub paid: u32,
    pub flash: f32,
    /// The task that was sent away, until another one works here, and whether its cache was warm. If it comes back before
    /// that, the switch was for nothing, and it goes on as before.
    interrupted: Option<(u32, bool)>,
}

/// A task that waits for a device, and for how long still.
#[derive(Clone, Copy, Debug, Default)]
pub struct Waiting {
    pub task: Task,
    pub left: f32,
}

/// The points for so many zombies at once.
pub fn reaped_points(zombies: u32) -> u32 {
    5 * zombies * zombies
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
    /// It grows with each task that is done, twice as fast with a warm cache, and a complaint halves it.
    pub combo: u32,
    /// The deadlines met since the last clean burst or the last one that was missed.
    pub met: u32,
    /// How long the full row of a clean burst still shows.
    burst_flash: f32,
    is_heat_told: bool,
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
            // The deadlines come first, so that a new player can simply fill the cores.
            policy: Policy::Edf,
            clock: Clock::default(),
            heat: 30.0,
            is_throttled: false,
            sla: 100.0,
            score: 0,
            done: 0,
            combo: 0,
            met: 0,
            burst_flash: 0.0,
            is_heat_told: false,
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
        (0..if first_wave == 1 { 3 } else { 4 }).for_each(|_| rules.fork());
        rules
    }

    /// Puts some zombies into the table, for a lesson of the guide.
    pub fn prepare_zombies(&mut self) {
        while self.zombies.len() < 4 && self.used() < SLOTS {
            self.next_pid += 1;
            self.zombies.push(self.next_pid);
        }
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

    /// The deadlines met in a row, for the picture. A clean burst shows all of them for a moment before it starts again.
    pub fn met_shown(&self) -> u32 {
        if self.burst_flash > 0.0 {
            BURST
        } else {
            self.met
        }
    }

    /// Several tasks come at once within the next seconds.
    pub fn is_spike_ahead(&self) -> bool {
        self.time >= WAVE - SPIKE_NOTICE && (self.wave + 1).is_multiple_of(SPIKE_EVERY)
    }

    /// How much a task is worth.
    pub fn multiplier(&self) -> u32 {
        1 + self.combo.min(FULL_COMBO) / COMBO
    }

    /// Goes to a moment of the wave, for a test of the picture.
    #[cfg(test)]
    pub fn set_time(&mut self, time: f32) {
        self.time = time;
    }

    /// Something that is there half of the time, for what the player has to see now.
    pub fn is_blinking(&self) -> bool {
        self.time % 0.5 < 0.25
    }

    /// How much work a task on a core gets done in a second.
    fn speed_of(&self, task: &Task) -> f32 {
        self.clock.speed() * if task.is_hot { HOT } else { 1.0 }
    }

    /// Whether the task on a core misses its deadline unless the clock gets faster.
    pub fn is_too_slow(&self, index: usize) -> bool {
        let core = &self.cores[index];
        core.task.is_some_and(|task| {
            // The data of a cold cache comes only with the first work, but it takes its time then.
            let cold = if task.warm.is_some_and(|warm| warm != index) { COLD } else { 0.0 };
            let work = (task.left + cold) / self.speed_of(&task);
            task.deadline.is_some_and(|deadline| core.switch + work > deadline)
        })
    }

    fn raise_combo(&mut self, by: u32) {
        let before = self.multiplier();
        self.combo = (self.combo + by).min(FULL_COMBO);
        if self.multiplier() > before {
            self.events.push(Event::Combo(self.multiplier()));
        }
    }

    /// How hard the wave is, from 0 to nearly 1.
    fn pressure(&self) -> f32 {
        1.0 - 0.8f32.powi(self.wave.saturating_sub(1).min(60) as i32)
    }

    fn lose(&mut self, amount: f32, event: Event) {
        self.sla = (self.sla - amount).max(0.0);
        self.combo /= 2;
        self.events.push(event);
        if self.sla <= 0.0 && !self.is_over {
            self.is_over = true;
            self.events.push(Event::Over);
        }
    }

    fn sort(&mut self) {
        self.policy.sort(&mut self.queue);
    }

    /// Puts a task at the end of the queue, and then the policy decides. One that has done no work since it left the queue
    /// has still waited as long as before.
    fn enqueue(&mut self, mut task: Task) {
        self.turn += 1;
        task.turn = self.turn;
        task.is_hot = false;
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
        // The first wave leaves time to find the keys.
        let spare = self.random.range(8.0, 12.0) - 3.5 * self.pressure() + if self.wave == 1 { 3.0 } else { 0.0 };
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
            self.events.push(if is_hung { Event::Blocked } else { Event::Nothing });
            return;
        }
        let index = self.chosen();
        let mut task = self.queue.remove(index);
        // The next one in its place is chosen now, so that two keys fill both cores.
        self.chosen = None;
        let is_cold = task.warm.is_some_and(|warm| warm != core);
        // One that comes back before another has worked there gets only what it had. Else two keys would warm any cache.
        let interrupted = self.cores[core].interrupted;
        let had = interrupted.filter(|(pid, _)| *pid == task.pid).map(|(_, was_hot)| was_hot);
        task.is_hot = task.warm == Some(core) && had.unwrap_or(true);
        let is_hot = task.is_hot;
        let before = self.cores[core].task.replace(task);
        (self.cores[core].ran, self.cores[core].flash) = (0.0, 0.0);
        if had.is_some() {
            self.cores[core].interrupted = None;
        }
        if let Some(before) = before {
            self.cores[core].switch = SWITCH;
            if had.is_none() {
                self.cores[core].interrupted.get_or_insert((before.pid, before.is_hot));
            }
            self.enqueue(before);
        }
        self.events.push(match (is_hot, is_cold) {
            (true, _) => Event::Hot,
            (_, true) => Event::Cold,
            _ => Event::Dispatched,
        });
    }

    /// Ends a hung task, as it blocks a core, or else clears all zombies out of the table. Many at once give many more points.
    pub fn reap(&mut self) {
        let hung = self.cores.iter_mut().find(|core| core.task.is_some_and(|task| task.is_hung));
        let is_hung = hung.is_some();
        let zombies = if is_hung { 0 } else { self.zombies.len() as u32 };
        match hung {
            Some(core) => core.task = None,
            None => self.zombies.clear(),
        }
        self.score = self.score.saturating_add(reaped_points(zombies));
        self.events.push(if is_hung || zombies > 0 { Event::Reaped(zombies) } else { Event::Nothing });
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
        self.heat = (self.heat + self.clock.heat() * STEP).clamp(COOLEST, HOTTEST);
        if self.heat >= WARM && self.clock == Clock::Fast && !self.is_heat_told {
            self.is_heat_told = true;
            self.events.push(Event::HeatRises);
        }
        self.is_heat_told &= self.heat > WARM - 10.0;
        if self.heat >= HOTTEST && !self.is_throttled {
            (self.is_throttled, self.clock) = (true, Clock::Cool);
            self.events.push(Event::TooHot);
        }
        if self.is_throttled && self.heat <= COOL_AGAIN {
            (self.is_throttled, self.clock) = (false, Clock::Normal);
            self.events.push(Event::Clock(Clock::Normal));
        }
    }

    fn finish(&mut self, task: Task, core: usize) {
        if task.trips > 0 {
            // It isn't done yet, but going back to its own core counts already.
            self.raise_combo(task.is_hot as u32);
            let burst = self.random.range(0.6, 1.2);
            let back = Task { trips: task.trips - 1, left: burst, burst, ..task };
            // A task has a place in the table, and so there is one here.
            self.waiting.push(Waiting { task: back, left: self.random.range(1.8, 3.6) });
            return;
        }
        self.events.push(Event::Done);
        self.raise_combo(1 + task.is_hot as u32);
        let mut points = task.class.points() * self.multiplier() * (10 + self.wave.min(30)) / 10;
        // The fast clock is a risk, so it pays.
        if self.clock == Clock::Fast {
            points = points * 3 / 2;
        }
        self.sla = (self.sla + 1.2).min(100.0);
        self.met += task.deadline.is_some() as u32;
        if self.met >= BURST {
            (self.met, self.burst_flash) = (0, FLASH);
            points += BURST_POINTS * self.multiplier();
            self.sla = (self.sla + BURST_GIVES).min(100.0);
            self.heat = (self.heat - BURST_COOLS).max(COOLEST);
            self.events.push(Event::CleanBurst);
        }
        self.score = self.score.saturating_add(points);
        self.done += 1;
        (self.cores[core].paid, self.cores[core].flash) = (points, FLASH);
        // Its parent doesn't ask for it, so it keeps its place. The first wave has none, as there is enough to learn.
        if self.wave >= 2 && self.random.chance(24 + (self.pressure() * 26.0) as u32) {
            self.zombies.push(task.pid);
        }
    }

    fn run(&mut self, index: usize) {
        let speed = self.cores[index].task.map_or(1.0, |task| self.speed_of(&task));
        let core = &mut self.cores[index];
        core.flash = (core.flash - STEP).max(0.0);
        if core.switch > 0.0 {
            core.switch = (core.switch - STEP).max(0.0);
            return;
        }
        let Some(task) = core.task.as_mut().filter(|task| !task.is_hung) else { return };
        core.interrupted = None;
        // Only work brings its data into the cache, so a task that was sent away during the switch hasn't moved.
        if task.warm.replace(index).is_some_and(|warm| warm != index) {
            task.left += COLD;
            task.burst = task.burst.max(task.left);
        }
        // Its waiting ends with the work, and not with the switch before it.
        (task.age, task.is_warned) = (0.0, false);
        let was_early = task.left > task.burst * 0.4;
        let is_late = task.deadline.is_some_and(|deadline| task.left / speed > deadline);
        task.left -= STEP * speed;
        core.ran += STEP;
        let (task, ran) = (*task, core.ran);
        if task.left <= 0.0 {
            // Its deadline came first, within this step. It stays, and `age` takes it out as one that was missed.
            if is_late {
                return;
            }
            core.task = None;
            return self.finish(task, index);
        }
        // Now and then a long one stops for good in the middle of its work.
        let reaches_middle = was_early && task.left <= task.burst * 0.4;
        if task.class == Class::Cpu && self.wave >= 3 && reaches_middle && self.random.chance(9) {
            if let Some(task) = &mut self.cores[index].task {
                task.is_hung = true;
            }
            self.events.push(Event::Hung);
            return;
        }
        if self.policy == Policy::Rr && ran >= SLICE && !self.queue.is_empty() {
            let interrupted = Some((task.pid, task.is_hot));
            self.cores[index] = Core { switch: SWITCH, interrupted, ..Core::default() };
            self.enqueue(task);
        }
    }

    fn miss(&mut self) {
        (self.met, self.burst_flash) = (0, 0.0);
        self.lose(MISSED, Event::Missed);
    }

    /// Time passes for those that don't run. A task too late is taken out, wherever it is.
    fn age(&mut self) {
        for index in 0..CORES {
            if let Some(deadline) = self.cores[index].task.as_mut().and_then(|task| task.deadline.as_mut()) {
                *deadline -= STEP;
                if *deadline <= 0.0 {
                    self.cores[index].task = None;
                    self.miss();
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
            if task.is_urgent() && !task.is_warned {
                task.is_warned = true;
                self.events.push(Event::Urgent(task.class, task.pid));
            }
            if is_late {
                self.queue.remove(index);
                self.miss();
                continue;
            }
            if is_starved {
                // It complains, and then waits once more.
                (task.age, task.is_warned) = (0.0, false);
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
        let was_ahead = self.is_spike_ahead();
        self.time += STEP;
        if self.is_spike_ahead() && !was_ahead {
            self.events.push(Event::SpikeAhead(self.used() + SPIKE > SLOTS));
        }
        if self.time >= WAVE {
            self.time = 0.0;
            self.wave += 1;
            self.events.push(Event::Wave(self.wave));
            (0..if self.wave.is_multiple_of(SPIKE_EVERY) { SPIKE } else { 0 }).for_each(|_| self.fork());
        }
        self.until_task -= STEP;
        if self.until_task <= 0.0 {
            self.until_task = self.random.range(0.75, 1.25) * (SLOWEST - (SLOWEST - FASTEST) * self.pressure());
            self.fork();
        }
    }

    fn mark(&self, core: &Core) -> Mark {
        match core.task {
            _ if core.switch > 0.0 => Mark::Switch,
            None => Mark::Idle,
            Some(task) if task.is_hung => Mark::Hung,
            Some(task) if task.is_hot => Mark::Hot(task.class),
            Some(task) => Mark::Work(task.class),
        }
    }

    pub fn step(&mut self) {
        if self.is_over {
            return;
        }
        self.warm_up();
        self.burst_flash = (self.burst_flash - STEP).max(0.0);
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
        rules.policy = Policy::Fifo;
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

    /// Does the same with an eye on the cache: a task that isn't urgent goes to the core that has its data.
    pub fn operate_warmly(rules: &mut Rules) {
        for core in 0..CORES {
            if rules.cores[core].task.is_none() && !rules.queue.iter().any(|task| task.is_urgent()) {
                if let Some(task) = rules.queue.iter().find(|task| task.warm == Some(core)) {
                    rules.chosen = Some(task.pid);
                    rules.dispatch(core);
                }
            }
        }
        operate(rules);
    }

    #[test]
    fn a_task_on_the_other_core_starts_with_a_cold_cache() {
        for (core, extra, event, speed) in [(0, 0.0, Event::Hot, HOT), (1, COLD, Event::Cold, 1.0)] {
            let mut rules = empty();
            rules.enqueue(Task { warm: Some(0), ..task(1, 2.0) });
            rules.dispatch(core);
            assert_eq!((rules.cores[core].task.unwrap().left, rules.events[0]), (2.0, event));
            rules.step();
            let running = rules.cores[core].task.unwrap();
            assert!((running.left - (2.0 + extra - STEP * speed)).abs() < 1e-5);
            assert_eq!((running.warm, running.is_hot), (Some(core), core == 0));
            assert!(running.left <= running.burst);
        }
        // One that never ran has nothing in any cache.
        let mut rules = empty();
        rules.enqueue(task(1, 2.0));
        rules.dispatch(1);
        rules.step();
        assert_eq!(rules.cores[1].task.unwrap().left, 2.0 - STEP);
        assert_eq!(rules.events[0], Event::Dispatched);
    }

    #[test]
    fn a_warm_cache_lasts_until_the_task_leaves_its_core() {
        let mut rules = empty();
        rules.enqueue(Task { warm: Some(0), ..task(1, 6.0) });
        rules.dispatch(0);
        run(&mut rules, 2.0);
        assert!((rules.cores[0].task.unwrap().left - (6.0 - 2.0 * HOT)).abs() < 0.05);
        assert_eq!(rules.timeline.back(0).unwrap()[0], Mark::Hot(Class::Cpu));
        rules.enqueue(task(2, 1.0));
        rules.dispatch(0);
        assert_eq!((rules.queue[0].pid, rules.queue[0].is_hot, rules.queue[0].warm), (1, false, Some(0)));
    }

    #[test]
    fn a_switch_that_is_taken_back_warms_no_cache() {
        // The first task runs, others take its place without any work, and it comes back.
        for (was_hot, others) in [(false, 1), (false, 2), (true, 1), (true, 2)] {
            let mut rules = empty();
            rules.enqueue(Task { warm: was_hot.then_some(0), ..task(1, 4.0) });
            rules.dispatch(0);
            run(&mut rules, 1.0);
            for _ in 0..3 {
                for pid in 2..2 + others {
                    rules.enqueue(task(pid, 4.0));
                    rules.chosen = Some(pid);
                    rules.dispatch(0);
                    run(&mut rules, SWITCH * 0.5);
                }
                rules.chosen = Some(1);
                rules.events.clear();
                rules.dispatch(0);
                assert_eq!(rules.cores[0].task.unwrap().is_hot, was_hot, "{others}");
                assert_eq!(rules.events[0], if was_hot { Event::Hot } else { Event::Dispatched });
                // Also when it is sent away once more before it has worked again.
                rules.queue.clear();
            }
            run(&mut rules, 5.0);
            assert_eq!((rules.done, rules.combo), (1, 1 + was_hot as u32));
        }
        // After real work of another one its return is worth something.
        let mut rules = empty();
        rules.enqueue(task(1, 4.0));
        rules.dispatch(0);
        run(&mut rules, 1.0);
        rules.enqueue(task(2, 4.0));
        rules.dispatch(0);
        run(&mut rules, SWITCH + 0.1);
        rules.dispatch(0);
        assert!(rules.cores[0].task.is_some_and(|task| task.pid == 1 && task.is_hot));
        // The end of a time slice is no other work either.
        let mut rules = empty();
        rules.policy = Policy::Rr;
        rules.enqueue(task(1, 9.0));
        rules.enqueue(task(2, 9.0));
        rules.dispatch(0);
        run(&mut rules, SLICE + 0.1);
        rules.chosen = Some(1);
        rules.dispatch(0);
        assert!(rules.cores[0].task.is_some_and(|task| task.pid == 1 && !task.is_hot));
    }

    #[test]
    fn the_combo_grows_twice_as_fast_with_a_warm_cache_and_a_complaint_halves_it() {
        let mut rules = empty();
        rules.finish(task(1, 0.0), 0);
        rules.finish(Task { is_hot: true, ..task(2, 0.0) }, 1);
        assert_eq!((rules.combo, rules.multiplier()), (3, 1));
        // An IO task that isn't done yet counts only when it went back to its own core.
        for (is_hot, combo) in [(false, 3), (true, 4)] {
            rules.finish(Task { class: Class::Io, trips: 1, is_hot, ..task(3, 0.0) }, 0);
            assert_eq!((rules.combo, rules.done), (combo, 2));
        }
        rules.events.clear();
        rules.finish(task(4, 0.0), 0);
        assert_eq!((rules.combo, rules.multiplier()), (5, 1));
        rules.finish(task(5, 0.0), 0);
        assert_eq!((rules.multiplier(), rules.events.contains(&Event::Combo(2))), (2, true));
        (0..40).for_each(|pid| rules.finish(task(pid, 0.0), 0));
        assert_eq!((rules.combo, rules.multiplier()), (FULL_COMBO, MOST));
        rules.lose(1.0, Event::Missed);
        assert_eq!((rules.combo, rules.multiplier()), (14, 3), "also a full one costs something");
    }

    #[test]
    fn a_task_that_is_done_shows_its_points_and_the_fast_clock_pays_more() {
        let paid = |clock| {
            let mut rules = empty();
            rules.clock = clock;
            rules.finish(task(1, 0.0), 1);
            assert_eq!((rules.cores[1].paid, rules.cores[1].flash), (rules.score, FLASH));
            run(&mut rules, FLASH + 0.1);
            assert_eq!(rules.cores[1].flash, 0.0);
            rules.score
        };
        assert_eq!([Clock::Cool, Clock::Normal, Clock::Fast].map(paid), [33, 33, 49]);
    }

    #[test]
    fn three_deadlines_in_a_row_are_a_clean_burst() {
        let real_time = |pid| Task { class: Class::Rt, deadline: Some(1.0), ..task(pid, 0.0) };
        let mut rules = empty();
        (rules.sla, rules.heat) = (50.0, 90.0);
        (0..BURST - 1).for_each(|pid| rules.finish(real_time(pid), 0));
        // Other tasks neither count nor disturb.
        rules.finish(task(9, 0.0), 0);
        assert_eq!((rules.met, rules.heat, rules.events.contains(&Event::CleanBurst)), (BURST - 1, 90.0, false));
        let sla = rules.sla;
        rules.finish(real_time(10), 0);
        assert!((rules.sla - sla - BURST_GIVES - 1.2).abs() < 0.01);
        // All squares are lit for a moment, and then the next row begins.
        assert_eq!(rules.met_shown(), BURST);
        run(&mut rules, FLASH - 0.1);
        assert_eq!(rules.met_shown(), BURST);
        run(&mut rules, 0.2);
        assert_eq!(rules.met_shown(), 0);
        rules.heat = 90.0 - BURST_COOLS;
        assert_eq!((rules.met, rules.heat, rules.events.contains(&Event::CleanBurst)), (0, 90.0 - BURST_COOLS, true));
        // One that is missed breaks the row, on a core and in the queue.
        for is_running in [true, false] {
            let mut rules = empty();
            rules.met = BURST - 1;
            rules.enqueue(Task { deadline: Some(0.1), ..task(1, 5.0) });
            if is_running {
                rules.dispatch(0);
            }
            run(&mut rules, 0.2);
            assert_eq!((rules.met, rules.sla), (0, 100.0 - MISSED));
        }
    }

    #[test]
    fn the_player_is_told_once_before_something_goes_wrong() {
        let told = |rules: &Rules, event| rules.events.iter().filter(|other| **other == event).count();
        let mut rules = empty();
        rules.enqueue(Task { class: Class::Rt, deadline: Some(6.0), ..task(1, 2.0) });
        run(&mut rules, 1.0);
        assert_eq!(told(&rules, Event::Urgent(Class::Rt, 1)), 0);
        run(&mut rules, 2.0);
        assert_eq!((told(&rules, Event::Urgent(Class::Rt, 1)), rules.sla), (1, 100.0));
        let mut rules = empty();
        rules.enqueue(task(2, 2.0));
        run(&mut rules, PATIENCE - 1.0);
        assert_eq!((told(&rules, Event::Urgent(Class::Cpu, 2)), rules.sla), (1, 100.0));
        rules.events.clear();
        run(&mut rules, PATIENCE);
        assert_eq!(told(&rules, Event::Urgent(Class::Cpu, 2)), 1, "it waits once more, so it is told once more");

        let mut rules = empty();
        rules.heat = WARM - 1.0;
        rules.change_clock(Clock::Fast);
        run(&mut rules, 1.0);
        assert_eq!((told(&rules, Event::HeatRises), rules.is_throttled), (1, false));
        // A little cooler and hot again is nothing new.
        rules.change_clock(Clock::Fast);
        run(&mut rules, 2.0);
        rules.change_clock(Clock::Fast);
        run(&mut rules, 0.5);
        assert_eq!(told(&rules, Event::HeatRises), 1);
    }

    #[test]
    fn a_missed_deadline_ends_the_light_of_a_clean_burst() {
        let mut rules = empty();
        rules.met = BURST - 1;
        rules.finish(Task { class: Class::Rt, deadline: Some(1.0), ..task(1, 0.0) }, 0);
        assert_eq!(rules.met_shown(), BURST);
        rules.miss();
        assert_eq!(rules.met_shown(), 0);
    }

    #[test]
    fn several_tasks_at_once_are_announced_in_time_to_make_room() {
        for (wave, is_announced) in [(1, false), (2, true), (3, false), (5, true)] {
            for zombies in [0, 11] {
                let mut rules = empty();
                (rules.wave, rules.time) = (wave, WAVE - SPIKE_NOTICE - 0.5);
                (0..zombies).for_each(|pid| assert!(rules.zombies.push(pid)));
                run(&mut rules, 1.0);
                let told: Vec<Event> =
                    rules.events.iter().copied().filter(|event| matches!(event, Event::SpikeAhead(_))).collect();
                let wanted = if is_announced { vec![Event::SpikeAhead(zombies == 11)] } else { vec![] };
                assert_eq!((told, rules.is_spike_ahead()), (wanted, is_announced), "{wave} {zombies}");
                // One key makes room for all of them.
                rules.reap();
                rules.events.clear();
                run(&mut rules, SPIKE_NOTICE);
                assert_eq!((rules.wave, rules.sla), (wave + 1, 100.0));
                assert_eq!(rules.queue.len(), if is_announced { SPIKE } else { 0 });
                assert!(!rules.is_spike_ahead() && !rules.events.contains(&Event::Refused));
            }
        }
    }

    #[test]
    fn a_deadline_that_only_a_faster_clock_can_meet_is_known() {
        let mut rules = empty();
        rules.enqueue(Task { deadline: Some(3.0), ..task(1, 4.0) });
        assert!(!rules.is_too_slow(0), "nothing runs there");
        rules.dispatch(0);
        assert!(rules.is_too_slow(0));
        rules.change_clock(Clock::Fast);
        assert!(!rules.is_too_slow(0));
    }

    #[test]
    fn the_time_of_a_cold_cache_is_known_from_the_start() {
        // Without the cold cache it would be done in time.
        for (warm, is_too_slow) in [(None, false), (Some(0), false), (Some(1), true)] {
            let mut rules = empty();
            rules.enqueue(task(1, 9.0));
            rules.dispatch(0);
            run(&mut rules, 0.1);
            rules.enqueue(Task { class: Class::Rt, warm, deadline: Some(SWITCH + 2.0 + COLD / 2.0), ..task(2, 2.0) });
            rules.choose(9);
            rules.dispatch(0);
            assert_eq!((rules.cores[0].task.unwrap().pid, rules.cores[0].switch), (2, SWITCH));
            assert_eq!(rules.is_too_slow(0), is_too_slow, "{warm:?}");
            // The switch and the first work change nothing about it, and it comes true.
            run(&mut rules, SWITCH + 0.1);
            assert_eq!(rules.is_too_slow(0), is_too_slow, "{warm:?}");
            run(&mut rules, 3.0);
            assert_eq!((rules.sla < 100.0, rules.events.contains(&Event::Missed)), (is_too_slow, is_too_slow));
        }
    }

    #[test]
    fn a_task_that_is_done_just_after_its_deadline_has_missed_it() {
        // Both the end of the work and the deadline are within the next step.
        for (work, deadline, is_met) in [(0.9, 0.2, false), (0.2, 0.9, true), (0.9, 1.5, true)] {
            for (is_hot, clock) in [(false, Clock::Normal), (true, Clock::Normal), (false, Clock::Fast)] {
                let mut rules = empty();
                (rules.clock, rules.sla, rules.met) = (clock, 50.0, 1);
                let speed = clock.speed() * if is_hot { HOT } else { 1.0 };
                let warm = is_hot.then_some(0);
                let real_time = Task { class: Class::Rt, warm, ..task(1, work * STEP * speed) };
                rules.enqueue(Task { deadline: Some(deadline * STEP), ..real_time });
                rules.dispatch(0);
                rules.step();
                assert!(rules.cores[0].task.is_none());
                assert_eq!((rules.done, rules.score > 0, rules.sla > 50.0), (is_met as u32, is_met, is_met));
                assert_eq!((rules.met, rules.events.contains(&Event::Missed)), (2 * is_met as u32, !is_met));
            }
        }
    }

    #[test]
    fn a_task_that_did_no_work_has_still_waited_as_long() {
        let mut rules = empty();
        rules.enqueue(task(1, 60.0));
        rules.dispatch(0);
        run(&mut rules, 1.0);
        rules.enqueue(task(2, 9.0));
        run(&mut rules, PATIENCE - 1.0);
        let told = |rules: &Rules| rules.events.iter().filter(|event| **event == Event::Urgent(Class::Cpu, 2)).count();
        let waited = rules.queue[0].age;
        assert!(waited > PATIENCE - 1.1 && told(&rules) == 1);
        // It goes to the core and back within the switch.
        rules.dispatch(0);
        run(&mut rules, SWITCH * 0.5);
        rules.dispatch(0);
        assert_eq!((rules.queue[0].pid, rules.queue[0].age, rules.queue[0].is_warned), (2, waited, true));
        run(&mut rules, 1.2);
        assert_eq!((told(&rules), rules.sla), (1, 100.0 - STARVED), "it isn't told twice, and it starves in time");
        // With the first work its waiting is over.
        rules.dispatch(0);
        run(&mut rules, SWITCH + 0.1);
        assert_eq!(rules.cores[0].task.unwrap().age, 0.0);
        rules.dispatch(0);
        assert_eq!((rules.queue[0].pid, rules.queue[0].age, rules.queue[0].is_warned), (2, 0.0, false));
    }

    #[test]
    fn the_first_waves_bring_one_new_thing_each() {
        for (wave, zombies, hangs) in [(1, false, false), (2, true, false), (3, true, true)] {
            let mut rules = empty();
            rules.wave = wave;
            let mut hung = 0;
            for pid in 0..60 {
                rules.time = 0.0;
                rules.enqueue(task(pid, 1.0));
                rules.dispatch(0);
                run(&mut rules, 1.1);
                hung += rules.cores[0].task.take().is_some() as u32;
            }
            assert_eq!((!rules.zombies.is_empty(), hung > 0), (zombies, hangs), "wave {wave}");
        }
        assert_eq!((Rules::new(1, 1).queue.len(), Rules::new(1, 1).policy), (3, Policy::Edf));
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
        rules.combo = 9;
        run(&mut rules, PATIENCE - 0.1);
        assert_eq!((rules.sla, rules.queue[0].age > PATIENCE * 0.9), (100.0, true));
        run(&mut rules, 0.2);
        assert_eq!((rules.sla, rules.combo, rules.queue.len()), (100.0 - STARVED, 4, 1));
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
        rules.events.clear();
        rules.reap();
        assert_eq!((rules.used(), rules.score, rules.events[0]), (0, 5 * 144, Event::Reaped(12)), "one key takes all");
        assert!(reaped_points(6) > 2 * reaped_points(3), "it pays to wait for more");
        rules.fork();
        assert_eq!((rules.queue.len(), rules.sla), (1, 100.0 - REFUSED));
        // Tasks that end leave some behind.
        let mut rules = empty();
        for pid in 0..40 {
            rules.wave = 2;
            rules.finish(task(pid, 0.0), 0);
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
            (1, 0.0, Event::Blocked)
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
        let play = |operate: fn(&mut Rules)| {
            let games = (0..10).map(|seed| {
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
                (steps as f32 * STEP / 10.0, rules.score / 10)
            });
            games.fold((0.0, 0), |all, game| (all.0 + game.0, all.1 + game.1))
        };
        let ((alone, _), (run, score), (warmly, more)) = (play(|_| ()), play(operate), play(operate_warmly));
        assert!((30.0..90.0).contains(&alone), "{alone}");
        assert!((240.0..600.0).contains(&run), "{run}");
        assert!(warmly > run && more > score * 5 / 4, "the cache is worth it: {warmly} s, {more} points and {score}");
    }

    #[test]
    fn a_new_player_has_a_calm_first_minute_and_a_hard_time_later() {
        for seed in 0..20 {
            let mut rules = Rules::new(seed, 1);
            let mut steps = 0u32;
            while !rules.is_over {
                // One key every 1.2 seconds, and never the clock, the queue or the cache.
                if steps.is_multiple_of(72) {
                    let is_hung = rules.cores.iter().any(|core| core.task.is_some_and(|task| task.is_hung));
                    match (0..CORES).find(|core| rules.cores[*core].task.is_none()) {
                        _ if is_hung || rules.zombies.len() > 5 => rules.reap(),
                        Some(core) => rules.dispatch(core),
                        None => {}
                    }
                }
                rules.step();
                rules.events.clear();
                steps += 1;
                assert!(steps as f32 * STEP > 60.0 || rules.sla == 100.0, "{seed}: {} after {steps} steps", rules.sla);
            }
            let time = steps as f32 * STEP;
            assert!((130.0..300.0).contains(&time), "{seed}: {time} s");
        }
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
        assert_eq!((rules.score, rules.done, rules.wave, rules.sla, rules.combo), (0, 0, 3, 100.0, 0));
        assert_eq!((rules.queue.len(), rules.used(), rules.timeline.len(), rules.heat), (4, 4, 0, 30.0));
        assert!(!rules.is_over && !rules.is_throttled && rules.clock == Clock::Normal);
    }
}
