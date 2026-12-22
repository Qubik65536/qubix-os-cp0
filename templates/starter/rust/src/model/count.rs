//! The count and its rules. It draws nothing and knows no keys, so its tests need no screen.

pub struct Count {
    pub value: u16,
}

impl Default for Count {
    fn default() -> Self {
        Count { value: 7 }
    }
}

impl Count {
    /// One less, down to 0.
    pub fn less(&mut self) {
        self.value = self.value.saturating_sub(1);
    }

    /// One more, up to 65535, the most that a u16 holds.
    pub fn more(&mut self) {
        self.value = self.value.saturating_add(1);
    }

    pub fn reset(&mut self) {
        self.value = 0;
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_count_starts_at_7_and_goes_up_and_down_by_one() {
        let mut count = Count::default();
        assert_eq!(count.value, 7);
        count.more();
        assert_eq!(count.value, 8);
        count.less();
        assert_eq!(count.value, 7);
    }

    #[test]
    fn a_count_stays_between_0_and_65535() {
        let mut count = Count { value: 0 };
        count.less();
        assert_eq!(count.value, 0);
        count.value = 65535;
        count.more();
        assert_eq!(count.value, 65535);
    }

    #[test]
    fn a_reset_sets_the_count_to_0() {
        let mut count = Count::default();
        count.reset();
        assert_eq!(count.value, 0);
    }
}
