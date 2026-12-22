//! Opens the Counter screen first. To open a menu instead, register another root here.

mod model;
mod screens;

use screens::counter::Counter;

qubix::app!(Counter);
