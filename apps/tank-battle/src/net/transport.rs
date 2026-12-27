//! What the ways to connect have in common, for duo.rs, which plays over any of them.

/// What a connection tells. It is asked often, and never waits.
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum News {
    /// Packets can be sent.
    Open,
    Heard(Vec<u8>),
    /// The oldest packet that was sent has arrived. Only a connection that `Pace::Answered` names tells this, or `Lost`.
    Delivered,
    /// It hasn't, after every try.
    Lost(Loss),
    /// The other side sent something, but the clocks differ by too much, so nobody can tell it from an old packet.
    WrongClock,
    /// It is over, with a sentence for the screen.
    Closed(String),
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Loss {
    NoAnswer,
    /// The radio may not send any more in this hour.
    NoAirtime,
}

/// How a connection is best used.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Pace {
    /// Fast enough for a battle that runs all the time.
    Live,
    /// Rounds, and the connection says what became of each packet.
    Answered,
    /// Rounds, and nobody says anything about a lost packet.
    Repeated,
}

pub trait Transport {
    fn pace(&self) -> Pace;

    /// False when too many packets wait already. Then this one is gone, and no news comes about it.
    fn send(&mut self, bytes: &[u8]) -> bool;

    fn next(&mut self) -> Option<News>;

    /// Hands over the last packet, before the connection is dropped. It goes out if the rules allow that soon, and
    /// nobody waits for it here.
    fn leave(&mut self, last: &[u8]) {
        self.send(last);
    }

    /// How long the packets wait before the radio may send again, in milliseconds.
    fn wait_ms(&self) -> u32 {
        0
    }

    /// Changes what a host answers to those who look for one. Only the network has such a list.
    fn relist(&mut self, _here: &[u8]) {}

    /// For the screen: what is used, such as the region and the power.
    fn about(&self) -> String {
        String::new()
    }
}
