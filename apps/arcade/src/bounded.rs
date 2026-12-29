//! Lists with a fixed size, so that a game that goes on for hours needs no new memory. One says no when it is full, and the
//! other forgets what is oldest.

use std::ops::{Deref, DerefMut};

/// A list of at most `N` things, in order.
#[derive(Clone, Copy, Debug)]
pub struct Bounded<T: Copy + Default, const N: usize> {
    items: [T; N],
    count: usize,
}

impl<T: Copy + Default, const N: usize> Default for Bounded<T, N> {
    fn default() -> Self {
        Bounded { items: [T::default(); N], count: 0 }
    }
}

impl<T: Copy + Default, const N: usize> Bounded<T, N> {
    pub fn is_full(&self) -> bool {
        self.count == N
    }

    /// Adds a thing at the end. False when there is no room, and then nothing changes.
    pub fn push(&mut self, item: T) -> bool {
        if self.is_full() {
            return false;
        }
        self.items[self.count] = item;
        self.count += 1;
        true
    }

    /// Takes one out, and the later ones move up.
    pub fn remove(&mut self, index: usize) -> T {
        let item = self[index];
        self.items.copy_within(index + 1..self.count, index);
        self.count -= 1;
        item
    }

    pub fn take_first(&mut self) -> Option<T> {
        (self.count > 0).then(|| self.remove(0))
    }

    /// Keeps those for which `wanted` is true, in their order.
    pub fn retain(&mut self, mut wanted: impl FnMut(&T) -> bool) {
        let mut kept = 0;
        for index in 0..self.count {
            if wanted(&self.items[index]) {
                self.items[kept] = self.items[index];
                kept += 1;
            }
        }
        self.count = kept;
    }

    pub fn clear(&mut self) {
        self.count = 0;
    }
}

impl<T: Copy + Default, const N: usize> Deref for Bounded<T, N> {
    type Target = [T];

    fn deref(&self) -> &[T] {
        &self.items[..self.count]
    }
}

impl<T: Copy + Default, const N: usize> DerefMut for Bounded<T, N> {
    fn deref_mut(&mut self) -> &mut [T] {
        &mut self.items[..self.count]
    }
}

/// A ring buffer: the last `N` things. A new one takes the place of the oldest.
#[derive(Clone, Copy, Debug)]
pub struct Ring<T: Copy + Default, const N: usize> {
    items: [T; N],
    next: usize,
    count: usize,
}

impl<T: Copy + Default, const N: usize> Default for Ring<T, N> {
    fn default() -> Self {
        Ring { items: [T::default(); N], next: 0, count: 0 }
    }
}

impl<T: Copy + Default, const N: usize> Ring<T, N> {
    pub fn push(&mut self, item: T) {
        self.items[self.next] = item;
        self.next = (self.next + 1) % N;
        self.count = (self.count + 1).min(N);
    }

    pub fn len(&self) -> usize {
        self.count
    }

    pub fn is_empty(&self) -> bool {
        self.count == 0
    }

    pub fn clear(&mut self) {
        self.count = 0;
    }

    /// The newest one is 0 back.
    pub fn back(&self, steps: usize) -> Option<T> {
        (steps < self.count).then(|| self.items[(self.next + N - 1 - steps) % N])
    }

    /// The oldest one first.
    pub fn iter(&self) -> impl Iterator<Item = T> + '_ {
        (0..self.count).rev().filter_map(|steps| self.back(steps))
    }
}

#[cfg(test)]
mod tests {
    use super::{Bounded, Ring};

    #[test]
    fn a_full_list_takes_nothing_more_and_keeps_its_order() {
        let mut list = Bounded::<u8, 3>::default();
        assert!(list.push(1) && list.push(2) && list.push(3) && !list.push(4));
        assert_eq!((list.remove(1), &list[..]), (2, &[1, 3][..]));
        list.push(5);
        list.retain(|item| *item != 3);
        assert_eq!((list.take_first(), list.take_first(), list.take_first()), (Some(1), Some(5), None));
    }

    #[test]
    fn a_ring_forgets_the_oldest() {
        let mut ring = Ring::<u8, 3>::default();
        assert!(ring.is_empty() && ring.back(0).is_none());
        (1..=5).for_each(|item| ring.push(item));
        assert_eq!((ring.len(), ring.back(0), ring.back(2), ring.back(3)), (3, Some(5), Some(3), None));
        assert!(ring.iter().eq([3, 4, 5]));
        ring.clear();
        assert_eq!(ring.iter().count(), 0);
    }
}
