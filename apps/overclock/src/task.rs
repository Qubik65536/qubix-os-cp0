//! A task: what kind of work it is, how much is left, and how long it has waited. And the four orders of the queue.

/// How long a task may wait before it starves, in seconds.
pub const PATIENCE: f32 = 16.0;
/// A task is urgent when it has to begin within so many seconds to be done in time.
const LAST_CALL: f32 = 2.5;
/// And so is one that starves within so many.
const HUNGRY: f32 = 4.0;

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub enum Class {
    /// It has to be done by a certain time.
    Rt,
    /// It works for a moment, waits for a disk or a network, and comes back.
    Io,
    /// It computes for long.
    #[default]
    Cpu,
}

impl Class {
    pub fn name(self) -> &'static str {
        match self {
            Class::Rt => "RT",
            Class::Io => "IO",
            Class::Cpu => "CPU",
        }
    }

    pub fn points(self) -> u32 {
        match self {
            Class::Rt => 40,
            Class::Io => 25,
            Class::Cpu => 30,
        }
    }
}

#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub struct Task {
    pub pid: u32,
    pub class: Class,
    /// The seconds of work that are left, at the normal clock.
    pub left: f32,
    /// All the work of this burst, for the bar.
    pub burst: f32,
    /// How long it has waited in the queue since it last ran.
    pub age: f32,
    /// The seconds until an RT task has to be done.
    pub deadline: Option<f32>,
    /// The core whose cache still has its data.
    pub warm: Option<usize>,
    /// It runs on the core that still has its data, and so it is faster.
    pub is_hot: bool,
    /// The player has been told that it is urgent.
    pub is_warned: bool,
    /// How often an IO task still goes away and comes back.
    pub trips: u32,
    /// It does no more work, and only a reap ends it.
    pub is_hung: bool,
    /// When it came into the queue, as a number that only grows.
    pub turn: u32,
}

impl Task {
    /// The seconds until a task in the queue costs a part of the SLA, whole ones, when that is worth a number.
    pub fn countdown(&self) -> Option<f32> {
        self.deadline.or_else(|| Some(PATIENCE - self.age).filter(|left| *left <= HUNGRY))
    }

    /// Whether a task in the queue needs a core now.
    pub fn is_urgent(&self) -> bool {
        self.deadline.is_some_and(|deadline| deadline - self.left <= LAST_CALL) || PATIENCE - self.age <= HUNGRY
    }
}

/// Which task stands first in the queue.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub enum Policy {
    /// The one that came first.
    #[default]
    Fifo,
    /// The one with the least work left.
    Sjf,
    /// The one with the nearest deadline, and those without one after them.
    Edf,
    /// The one that came first, and each goes back to the end after a slice of time.
    Rr,
}

impl Policy {
    pub const ALL: [Policy; 4] = [Policy::Fifo, Policy::Sjf, Policy::Edf, Policy::Rr];

    pub fn name(self) -> &'static str {
        ["FIFO", "SJF", "EDF", "RR"][self as usize]
    }

    /// What it puts first, for a message.
    pub fn about(self) -> &'static str {
        ["First Come", "Shortest Job", "Deadline", "Time Slices"][self as usize]
    }

    pub fn next(self) -> Policy {
        Policy::ALL[(self as usize + 1) % 4]
    }

    /// Orders a queue. Tasks that are equal stay in the order in which they came.
    pub fn sort(self, queue: &mut [Task]) {
        let deadline = |task: &Task| task.deadline.unwrap_or(f32::MAX);
        queue.sort_unstable_by(|a, b| {
            let order = match self {
                Policy::Fifo | Policy::Rr => std::cmp::Ordering::Equal,
                Policy::Sjf => a.left.total_cmp(&b.left),
                Policy::Edf => deadline(a).total_cmp(&deadline(b)),
            };
            order.then(a.turn.cmp(&b.turn))
        });
    }
}

#[cfg(test)]
mod tests {
    use super::{Policy, Task, PATIENCE};

    #[test]
    fn a_task_is_urgent_before_it_costs_anything() {
        let real_time = |deadline| Task { left: 2.0, deadline: Some(deadline), ..Task::default() };
        assert!(!real_time(5.0).is_urgent() && real_time(4.4).is_urgent());
        assert_eq!(real_time(5.0).countdown(), Some(5.0));
        let waits = |age| Task { left: 2.0, age, ..Task::default() };
        assert!(!waits(PATIENCE - 5.0).is_urgent() && waits(PATIENCE - 3.0).is_urgent());
        assert_eq!((waits(PATIENCE - 5.0).countdown(), waits(PATIENCE - 3.0).countdown()), (None, Some(3.0)));
    }

    #[test]
    fn each_policy_has_its_own_order_and_equal_tasks_keep_theirs() {
        let task = |pid, left, deadline| Task { pid, left, deadline, turn: pid, ..Task::default() };
        let queue = [
            task(4, 1.0, None),
            task(1, 5.0, Some(9.0)),
            task(3, 2.0, Some(4.0)),
            task(2, 1.0, None),
            task(5, 3.0, Some(4.0)),
        ];
        for (policy, wanted) in [
            (Policy::Fifo, [1, 2, 3, 4, 5]),
            (Policy::Sjf, [2, 4, 3, 5, 1]),
            (Policy::Edf, [3, 5, 1, 2, 4]),
            (Policy::Rr, [1, 2, 3, 4, 5]),
        ] {
            let mut sorted = queue;
            policy.sort(&mut sorted);
            assert_eq!(sorted.map(|task| task.pid), wanted, "{policy:?}");
        }
        let round = Policy::ALL.iter().fold(Policy::Fifo, |policy, _| policy.next());
        assert_eq!(round, Policy::Fifo);
    }
}
