# Overclock

In Overclock you are the scheduler of a computer with two cores. You decide which task runs where, and for how long. The game is written in Rust.
[How to Play](../../docs/1-using-qubix-os/6-apps/25-games.md#overclock) · [Design](../../docs/3-changing-qubix-os/4-apps/23-games.md#overclock)

## Parts

| File | What It Does |
| --- | --- |
| [lib.rs](src/lib.rs) | It has the keys, the choices, the texts and the sounds. |
| [task.rs](src/task.rs) | It has the kinds of tasks, and the four orders of the queue. |
| [rules.rs](src/rules.rs) | It has the cores, the queue, the zombies, the clock and the heat. |
| [scene.rs](src/scene.rs) | It draws the cores, the queue, the table and the timeline. |
| [build.zig](build.zig) | It names the game and the keys of its test run. The steps are in [arcade](../arcade). |

## How It Works

| Task | What It Is | Work | Points |
| --- | --- | --- | --- |
| RT | It has a deadline. | 1 to 2 s | 40 |
| IO | It works, waits for a device, and comes back once or twice. | 0.6 to 1.2 s each Time | 25 |
| CPU | It computes for long. | 2.4 to 4.6 s | 30 |

**A context switch** takes 0.6 s at every clock. It comes when you send a task to a busy core. The task that ran there goes back into the queue with the work that is left. An idle core begins at once.

**A cold cache** adds 0.9 s of work when a task begins to run. A task has a warm cache on the core where it ran last, and the queue shows that core. One that is sent away during the switch hasn't run, so nothing changes for it.

| Policy | What Comes First |
| --- | --- |
| FIFO | The task that came first. |
| SJF | The task with the least work left. |
| EDF | The task with the nearest deadline. |
| RR | The task that came first. Each runs for 2 s at every clock, and then goes back to the end if others wait. |

The policy only orders the queue. You send every task yourself.

**The SLA** is the promise to those who wait. It begins at 100%, and the game ends at 0%.

| What Happens | SLA |
| --- | --- |
| A task is done. | 1.2% more |
| A deadline is missed. | 8% less |
| A task has waited for 16 s. | 6% less |
| A new task finds no free PID. | 6% less |

**Zombies.** One of four tasks that are done keeps its place in the table of 12 PIDs until you reap it, and in late waves it is one of two. From the second wave on a CPU task may hang. It blocks its core, which takes no other task until a reap ends the hung one.

**The clock** at 2x does twice the work, and the machine gets 11° warmer each second. At 100° it is held at 0.5x until it has cooled down to 55°. At 0.5x it cools by 16° a second, and at 1x by 5°.

**The timeline** shows the last 29 s of both cores. It is a ring of a fixed size.

**The waves** are 30 s long. Each brings tasks more quickly, with less time until their deadlines. Six tasks without a complaint raise the multiplier, up to x5.

## Files and Settings

`~/.config/qubix/overclock.conf` keeps `wave`, `sound`, and the best score for each first wave: `best-1`, `best-4` and `best-8`.

## Run and Test

`./qubix run overclock` starts it, and `./qubix test overclock` runs its tests. They check the switch, the cache, the four policies, the deadlines, the zombies, the heat and the timeline. A simple player runs whole games.
Then random keys go through every page, and each picture is drawn in both themes.
