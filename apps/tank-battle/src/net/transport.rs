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

    fn send(&mut self, bytes: &[u8]);

    fn next(&mut self) -> Option<News>;

    /// How long the packets wait before the radio may send again, in milliseconds.
    fn wait_ms(&self) -> u32 {
        0
    }

    /// For the screen: what is used, such as the region and the power.
    fn about(&self) -> String {
        String::new()
    }
}
