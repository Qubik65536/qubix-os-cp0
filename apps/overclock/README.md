# Overclock

In Overclock you are the scheduler of a computer with two cores. You decide which task runs where, and for how long. The game is written in Rust.
[How to Play](../../docs/1-using-qubix-os/6-apps/27-arcade-games.md#overclock) · [Design](../../docs/3-changing-qubix-os/4-apps/23-games.md#overclock)

## Parts

| File | What It Does |
| --- | --- |
| [lib.rs](src/lib.rs) | It has the keys, the choices, the texts and the sounds. |
| [task.rs](src/task.rs) | It has the kinds of tasks, when one is urgent, and the four orders of the queue. |
| [rules.rs](src/rules.rs) | It has the cores, the cache, the queue, the zombies, the clock, the heat and the combo. |
| [scene.rs](src/scene.rs) | It draws the cores, the queue, the table and the timeline. |
| [build.zig](build.zig) | It names the game and the keys of its test run. The steps are in [arcade](../arcade). |

## How It Works

| Task | What It Is | Work | Points |
| --- | --- | --- | --- |
| RT | It has a deadline. | 1 to 2 s | 40 |
| IO | It works, waits for a device, and comes back once or twice. | 0.6 to 1.2 s each Time | 25 |
| CPU | It computes for long. | 2.4 to 4.6 s | 30 |

**A context switch** takes 0.6 s at every clock. It comes when you send a task to a busy core. The task that ran there goes back into the queue with the work that is left. An idle core begins at once.

**The cache.** The queue shows the core where a task ran last, as that one still has its data.

| Where You Send It | What It Does |
| --- | --- |
| Back to That Core | The cache is warm. The task works 1.5 times as fast until it leaves the core, and it counts more for the combo. |
| To the Other Core | The cache is cold. The task has 0.9 s more work. |

A task that is sent away during the switch hasn't run, so nothing changes for it. It has still waited as long as before. And the task that it interrupted gets no warm cache for coming back: as long as no other one has worked on that core, it goes on at the speed that it had. The same holds after a time slice.

| Policy | What Comes First |
| --- | --- |
| FIFO | The task that came first. |
| SJF | The task with the least work left. |
| EDF | The task with the nearest deadline. |
| RR | The task that came first. Each runs for 2 s at every clock, and then goes back to the end if others wait. The core stays empty until you send the next one. |

The policy only orders the queue. You send every task yourself. A game begins with EDF.

**The SLA** is the promise to those who wait. It begins at 100%, and the game ends at 0%.

| What Happens | SLA |
| --- | --- |
| A task is done. | 1.2% more |
| Three deadlines in a row are met. | 6% more |
| A deadline is missed. | 8% less |
| A task has waited for 16 s. | 6% less |
| A new task finds no free PID. | 6% less |

**A task is urgent** when an RT task has to begin within 2.5 s to be done in time, or when any task starves within 4 s. Then a stripe blinks beside it, and a message such as `Hurry: RT 123` comes once. The seconds of an RT task that runs blink when only a faster clock can still meet its deadline. The switch and a cold cache count there from the start.

**The combo** raises the multiplier by one for each six steps, up to x5. A line under the policy shows the steps. Whatever costs some of the SLA halves the combo.

| What Is Done | Steps |
| --- | --- |
| A Task | 1 |
| A Task with a Warm Cache | 2 |
| An IO Task That Goes to Its Device, with a Warm Cache | 1 |

**Points** are those of the task times the multiplier. Each wave adds a tenth, up to the thirtieth. At 2x they are worth half as much again. A core shows them for 0.9 s if no other task comes.

**A clean burst** is three deadlines met in a row. It takes 25° of heat, and gives 6% of the SLA and 50 points times the multiplier. The three squares beside `SLA` count them, and a missed deadline empties them. After a clean burst all three stay lit for 0.9 s.

**Zombies** come from the second wave on. About one of four tasks that are done keeps its place in the table of 12 PIDs until you reap it, and in late waves it is one of two. A reap takes all of them, for five points times their number squared: 5 for one, 45 for three and 180 for six.

**A hung task** comes from the third wave on, from one of eleven CPU tasks. It blocks its core, which takes no other task until a reap ends the hung one. That reap leaves the zombies where they are.

**The clock** at 2x does twice the work, and the machine gets 11° warmer each second. At 80° the bar and its frame blink, and a message warns once. At 100° it is held at 0.5x until it has cooled down to 55°. At 0.5x it cools by 16° a second, and at 1x by 5°.

**The timeline** shows the last 29 s of both cores. Work with a warm cache has a light line above it. It is a ring of a fixed size.

**The waves** are 30 s long. Each brings tasks more quickly, with less time until their deadlines. In the first wave a task comes about every 2.6 s, and in late ones up to every 0.6 s. Every third wave begins with a load spike of two tasks at once. A message comes 5 s before, and names the PIDs if the table has too little room at that moment. Two arrows between the table and its number blink until then, also when the table is full. The first wave has three tasks at its start instead of four, 3 s more until each deadline, no zombies and no hung tasks.

**The messages** of a new wave and of a load spike stay for their 1.4 s. Another one waits until then, and one about the SLA goes first.

## Files and Settings

`~/.config/qubix/overclock.conf` keeps `wave`, `sound`, `guide-seen`, and the best score for each first wave: `best-1`, `best-4` and `best-8`.

## Run and Test

`./qubix run overclock` starts it, and `./qubix test overclock` runs its tests. They check the switch, the cache, the combo, the clean burst, the load spike, the four policies, the deadlines, the zombies, the heat and the timeline. Simple players run whole games. These are the averages of 100 games each (Dec 29, 2026):

| Player | What It Does | How Long It Lasts |
| --- | --- | --- |
| Nobody | No key is pressed. | 36 s |
| A New One | It presses a key every 1.2 s, and uses neither the clock nor the cache. | 3 min 14 s |
| A Quick One | It looks at everything each 0.4 s, and uses the clock too. | 7 min |
| A Quick One That Uses the Cache | It also sends tasks back to their core. | 8 min 34 s |

Then random keys go through every page, and each picture is drawn in both themes.
