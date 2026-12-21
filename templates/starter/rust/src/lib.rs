//! Opens the counter as the root screen. To open a menu instead, register another root here.

mod counter;

use counter::Counter;

qubix::app!(Counter);
