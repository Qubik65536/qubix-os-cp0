//! The day for what follows the calendar, such as a greeting. It is the day of the device, or a stand-in from the
//! environment: QUBIX_SEASONAL_DATE=2026-12-26, for tests and to look at a season at any time. Home reads the same one.

/// The apps are from this year. A device that says an earlier one doesn't know the date.
const FIRST_YEAR: u16 = 2026;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Date {
    pub year: u16,
    pub month: u8,
    pub day: u8,
}

impl Date {
    /// Reads a date such as 2026-12-26. None for a day that no calendar has.
    fn parse(text: &str) -> Option<Date> {
        let number = |part: &str| part.bytes().all(|byte| byte.is_ascii_digit()).then(|| part.parse::<u16>().ok())?;
        let mut parts = text.split('-').map(number);
        let (year, month, day) = (parts.next()??, parts.next()??, parts.next()??);
        let is_leap = year % 4 == 0 && (year % 100 != 0 || year % 400 == 0);
        let days = match month {
            2 if is_leap => 29,
            2 => 28,
            4 | 6 | 9 | 11 => 30,
            1..=12 => 31,
            _ => return None,
        };
        let is_date = (1970..=9999).contains(&year) && (1..=days).contains(&day) && parts.next().is_none();
        is_date.then_some(Date { year, month: month as u8, day: day as u8 })
    }
}

/// The date that stands in for the one of the device. A text that is no date counts as missing, and the log says so.
pub fn stand_in() -> Option<Date> {
    let text = std::env::var("QUBIX_SEASONAL_DATE").ok()?;
    let date = Date::parse(&text);
    if date.is_none() {
        eprintln!("QUBIX_SEASONAL_DATE is a date such as 2026-12-26, not {text}");
    }
    date
}

/// The day that counts now, or None while the device doesn't know it.
pub fn today(stand_in: Option<Date>, device: Date) -> Option<Date> {
    stand_in.or((device.year >= FIRST_YEAR).then_some(device))
}

#[cfg(test)]
mod tests {
    use super::{today, Date};

    #[test]
    fn only_a_day_of_the_calendar_is_a_date() {
        let date = |year, month, day| Some(Date { year, month, day });
        for (text, expected) in [
            ("2026-12-26", date(2026, 12, 26)),
            ("2028-02-29", date(2028, 2, 29)),
            ("1970-01-01", date(1970, 1, 1)),
            ("9999-12-31", date(9999, 12, 31)),
        ] {
            assert_eq!(Date::parse(text), expected, "{text}");
        }
        for text in [
            "",
            "Christmas",
            "2026",
            "2026-12",
            "2026-12-",
            "2026-12-26-1",
            "2026-13-01",
            "2026-00-10",
            "2026-02-29",
            "2100-02-29",
            "2026-04-31",
            "2026-12-00",
            "1969-12-31",
            "10000-01-01",
            "+2026-12-26",
            " 2026-12-26",
            "2026-12-300",
            "2026-12-99999",
        ] {
            assert_eq!(Date::parse(text), None, "{text}");
        }
    }

    #[test]
    fn a_stand_in_comes_first_and_a_clock_that_was_never_set_is_no_date() {
        let (device, other) = (Date { year: 2027, month: 1, day: 6 }, Date { year: 2024, month: 12, day: 24 });
        assert_eq!(today(None, device), Some(device));
        assert_eq!(today(Some(other), device), Some(other));
        let unset = Date { year: 1970, month: 1, day: 1 };
        assert_eq!((today(None, unset), today(Some(other), unset)), (None, Some(other)));
    }
}
