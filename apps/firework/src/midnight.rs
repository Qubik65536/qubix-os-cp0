//! Which year the greeting names, and the last seconds of the old one.

use qubix::{DateTime, Status};

/// The app is from this year. A device that says an earlier one doesn't know the date.
const FIRST_YEAR: u16 = 2026;
/// From this month on the greeting is for the year to come.
const LOOKS_AHEAD_FROM: u8 = 7;
/// The last seconds that are counted.
const COUNTED: u8 = 10;

/// The year that people wish each other on this day, or None when the device doesn't know the date.
pub fn greeted_year(year: u16, month: u8) -> Option<u16> {
    (year >= FIRST_YEAR).then(|| if month >= LOOKS_AHEAD_FROM { year + 1 } else { year })
}

/// The last minute of a year has begun, says the system.
pub fn is_near(status: &Status) -> bool {
    (status.month, status.day, status.hour, status.minute) == (12, 31, 23, 59) && status.year >= FIRST_YEAR
}

/// The seconds that are left of the year, for the last ten. The status has no seconds, so the clock of the device gives
/// them, and only when it agrees with the status about the minute. Otherwise nothing is counted.
pub fn seconds_left(status: &Status, clock: &DateTime) -> Option<u8> {
    let minute = (clock.year, clock.month, clock.day, clock.hour, clock.minute);
    if !is_near(status) || minute != (status.year, 12, 31, 23, 59) {
        return None;
    }
    let left = 60u8.saturating_sub(clock.second);
    (1..=COUNTED).contains(&left).then_some(left)
}

/// Whether a new year began between two looks at the status, and which one.
pub fn new_year(before: &Status, now: &Status) -> Option<u16> {
    let was_last_day = (before.month, before.day) == (12, 31) && before.year >= FIRST_YEAR;
    (was_last_day && (now.year, now.month, now.day) == (before.year + 1, 1, 1)).then_some(now.year)
}

#[cfg(test)]
pub mod tests {
    use super::{greeted_year, new_year, seconds_left};
    use crate::palette::tests::themes;
    use qubix::{DateTime, Status};

    /// The status on a day, at a time.
    pub fn status((year, month, day): (u16, u8, u8), (hour, minute): (u8, u8)) -> Status {
        Status { year, month, day, hour, minute, ..qubix::stand_ins::context(&themes()[0]).status }
    }

    fn clock((year, month, day): (u16, u8, u8), (hour, minute, second): (u8, u8, u8)) -> DateTime {
        DateTime { year, month, day, hour, minute, second }
    }

    #[test]
    fn the_greeting_looks_ahead_from_july_on() {
        for (year, month, expected) in [
            (2026, 6, Some(2026)),
            (2026, 7, Some(2027)),
            (2026, 12, Some(2027)),
            (2027, 1, Some(2027)),
            (2027, 6, Some(2027)),
            (2099, 12, Some(2100)),
            (1970, 1, None),
            (2025, 12, None),
        ] {
            assert_eq!(greeted_year(year, month), expected, "{year}-{month}");
        }
    }

    #[test]
    fn the_last_ten_seconds_are_counted_when_both_clocks_agree() {
        let last = status((2026, 12, 31), (23, 59));
        let left = |second| seconds_left(&last, &clock((2026, 12, 31), (23, 59, second)));
        assert_eq!([0, 49, 50, 51, 59, 60].map(left), [None, None, Some(10), Some(9), Some(1), None]);
        for other in [
            clock((2027, 1, 1), (0, 0, 0)),
            clock((2026, 12, 31), (22, 59, 55)),
            clock((2025, 12, 31), (23, 59, 55)),
            clock((1970, 1, 1), (0, 0, 55)),
        ] {
            assert_eq!(seconds_left(&last, &other), None, "{other:?}");
        }
        let day_before = status((2026, 12, 30), (23, 59));
        assert_eq!(seconds_left(&day_before, &clock((2026, 12, 30), (23, 59, 55))), None);
    }

    #[test]
    fn a_new_year_begins_once_and_a_set_date_is_none() {
        let last = status((2026, 12, 31), (23, 59));
        assert_eq!(new_year(&last, &status((2027, 1, 1), (0, 0))), Some(2027));
        assert_eq!(new_year(&last, &last), None);
        for (before, now) in
            [((1970, 12, 31), (1971, 1, 1)), ((2026, 12, 30), (2027, 1, 1)), ((2026, 12, 31), (2028, 1, 1))]
        {
            assert_eq!(new_year(&status(before, (0, 0)), &status(now, (0, 0))), None);
        }
    }
}
