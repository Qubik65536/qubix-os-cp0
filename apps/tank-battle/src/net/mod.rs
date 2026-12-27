//! Two devices in one battle. packet.rs has what they say, live.rs and rounds.rs the two ways to play, and the other files
//! the ways to connect. duo.rs puts them together for the screens in two.rs.

pub mod airtime;
pub mod bluetooth;
pub mod duo;
pub mod ip;
pub mod live;
pub mod packet;
pub mod relay;
pub mod rounds;
pub mod transport;
