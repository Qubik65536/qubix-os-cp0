//! A number made of the whole state of a battle. Two devices compare it to see that they still agree.

#[derive(Clone, Copy, Debug)]
pub struct Checksum {
    value: u32,
}

impl Checksum {
    pub fn new() -> Checksum {
        Checksum { value: 0x811C_9DC5 }
    }

    pub fn add(&mut self, value: u32) {
        // The step of the hash FNV-1a, and a turn, so that the high bits of a value count too.
        self.value = (self.value ^ value).wrapping_mul(0x0100_0193).rotate_left(13);
    }

    pub fn value(self) -> u32 {
        self.value ^ self.value >> 15
    }
}
