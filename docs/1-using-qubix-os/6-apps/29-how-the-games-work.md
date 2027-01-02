# How the Games Work

This page says how each game makes its levels, how its opponents think, where the points come from, and how to play it well. You don't need it to begin: each game has a [guide](25-games.md#in-every-game) for that. The README of each game, in [apps](../../../apps), has all the numbers.

| What You Meet | Where |
| --- | --- |
| It comes from a code, and is the same for everybody. | Trace, Bank Shot |
| It is made by hand, and always the same. | The fields of Snake, the maps of Tank Battle, the tracks of Apex |
| It is new each time. | The food of Snake, the waves, the traffic, the pieces and the tasks of the other games |
| Somebody plays against you. | Tank Battle, Starwave, Apex |

## Trace

**How a board is made.** A program lays chips and contacts at random places, and then looks for the shortest trace. It throws the board away if there is none, or if it is too easy for its difficulty. The code is the only thing that it starts from, so `H-0427` is the same board on every device. Each board can be solved.

**What makes it hard.** On Normal and above it costs you steps to go to the nearest contact each time, or you get stuck. On Expert that is so for nearly every board.

| | Easy | Normal | Hard | Expert |
| --- | --- | --- | --- | --- |
| Contacts | 3 | 4 | 5 | 6 |
| Usual Par | 19 | 26 | 34 | 39 |

**Scoring.** Your steps count, and par is the shortest trace there is. Steps that you took back cost nothing.

**How to solve it:**

1. Look for a contact with only one free side. It has to be the last one.
2. Look for contacts in corners and behind chips. Take them on the way in, before your own line closes the way out.
3. Draw along the edge and along the chips. That leaves the middle open.
4. When you are stuck, take back steps to the last place where you had a choice, and not only one.

## Bank Shot

**How a board is made.** The program chooses the receivers first, and lays the way of a beam backwards from each, with a mirror at each corner. So a beam can come to every receiver. Then it adds walls, and solves the whole board. What the solution doesn't use becomes a wall.

| | Easy | Normal | Hard | Expert |
| --- | --- | --- | --- | --- |
| Receivers | 2 | 3 | 3 | 4 |
| Usual Par | 10 | 20 | 27 | 35 |
| Receivers That Need a Mirror from Everywhere | 0 or More | 1 or More | All | All |

**Scoring.** Each turn, each cell that you drive and each shot is a step. Par is the fewest.

**How to solve it:**

1. Begin at a receiver and not at the rover. Look which of its sides is open.
2. Follow a beam from there backwards, over the mirrors, until it crosses free floor. From any cell on that line you can hit it.
3. Find the lines of the other receivers, and look where two of them cross or lie close together.
4. Every mirror that is left has a use. If you haven't used one, look at it again.
5. The order matters for par: a shot from where you stand already costs only one step.

## Key Lab

Key Lab is no game. It has no levels, no opponent and no points, and nothing in it is random. It shows the number of each key that you press. To learn from it, look at the eight bits: each one is worth twice as much as the one to its right, and the lit ones add up to the number.

## Snake

**What is made how.** The three fields are made by hand, and at least two ways lead from every free tile. The food comes on any free tile, each with the same chance. It can be right before you, or behind your own body.

**How it gets harder.** The snake gets longer, and faster with each meal. The first meals change the speed most, and after about 100 it stays the same. There is no opponent.

**Scoring.** Food gives 10 points. Every fifth meal brings a star. It gives 60 points at once and one less with each step, and goes after 45 steps. Holding the direction costs nothing, as steps count and not time.

**How to play well:**

- **Go along the walls** and fold your body into rows, side by side. Then the free place stays in one piece.
- **Your tail moves away.** You can follow it closely, and it is a way out when you seem locked in.
- **Look at the star first.** At 20 tiles it still gives 40 points, as much as four meals. Farther away, or behind your body, leave it.
- **In a long game** always know how you get out before you go in for the food.

## Tank Battle

**The maps** are made by hand. **The waves** come from chance: Wave 1 has 5 tanks, each next one has two more, up to 20. At first most are Patrols. Heavies come from Wave 2 on and Sharpshooters from Wave 3 on. From Wave 12 on nothing gets harder.

**How the enemies think.** Each tank is strolling or hunting. In a stroll it drives about by chance. In a hunt it looks for the shortest way to its target. Steel and water block that way, and a brick wall counts as a detour, so it sometimes shoots a hole through one. In Wave 1 a tank starts a hunt with a chance of 10%, and from Wave 12 on with 85%.

| Tank | It Hunts | What to Do |
| --- | --- | --- |
| Patrol | You or the base, whichever is nearer | Meet it far from the base. |
| Scout | The base | Stop it first. One hit is enough. |
| Heavy | The base | Begin early, as it takes three hits. Shoot it from the side, where it doesn't aim. |
| Sharpshooter | You | It stops and aims before it fires. Leave its line in that moment, and come back from the side. |

They fire when you or the base are straight ahead. In bushes they see you only from within five cells. They take no pickups, and don't shoot each other.

**Scoring.** A tank gives 100 to 400 points, and a cleared wave 100 times its number.

**How to play well:**

- **Stay between the base and the gates** at the right edge. A tank that comes needs three seconds until its first shot. Use them.
- **Shoot shells down.** Two shells that meet both go.
- **Keep the bricks around your base.** Your own shells break them too.
- **Blinking tanks carry a pickup.** Take Repair when the wall of the base is open, and save Freeze for a full field if you can.

[Tank Battle for Two](26-tank-battle-for-two.md) has the duel, where the other one is a person.

## Road Fighter

**How the road is made.** Each race is new. The road is a row of random pieces, with more or fewer lanes and soft curves. The first six lands are made by hand, and after them they come in another order each round.

**How the traffic drives.** The other cars don't race you. They keep their lane, follow each other, and blink for 0.8 seconds before they change. Before each move the game checks that a way through stays open for you. So a crash is never forced.

**How it gets harder.** For five rounds of six stages the cars come closer together and change lanes more often. After that it stays the same.

**Scoring.** You get points for the distance, for each car that you pass, and more for a close one. Each fuel car that you catch in a row is worth more. Normal gives one and a half times the points, and Hard twice.

**How to play well:**

- **Look at the signs at the top,** and not at your car. At full speed the picture shows only half a second of road.
- **Fuel cars drive 205 km/h.** You have to be faster to catch one. Go to its lane as soon as you see the drop.
- **Speed pays.** It uses more fuel, but the next fuel car comes sooner.
- **Brake behind a truck** rather than squeeze past it. To hit one from behind is a crash.
- **If the car slides,** steer against it within a second. You get points for that too.

## Starwave

**How the waves are made.** Each one is a formation of 4 rows with 8 ships. It starts lower up to Wave 5. Chance decides who dives and when, and it is more often in later waves. The top row takes two hits from Wave 3 on, and the second row from Wave 8 on.

**How the enemies move.** The formation marches to an edge, comes lower and turns around. The fewer ships are left, the faster it is. A ship that dives flies a curve, drops up to two shots, and three from Wave 5 on. Then it goes back to its place from above.

**Scoring.** The three kinds of rows give 30, 20 and 10 points, and later waves a bit more. A ship that dives gives three times as much, a saucer 100 to 300, and the last ship 100 times the number of the wave.

**How to play well:**

- **Clear whole columns at one edge.** The way to that edge gets longer, so the formation comes down less often.
- **Wait for the dives.** Three times the points for one shot is the best trade in the game.
- **Don't shoot through your own shields.** Fire through one gap, and hide behind the next shield.
- **Keep the last ships high.** They are the fastest.

## Brickfall

**How the pieces come.** All seven kinds lie in a bag. You get each of them once, in a random order, and then the bag is filled again. So at most twelve other pieces come between two of one kind. There is no opponent, and the game doesn't look at your well.

**How it gets harder.** Every ten lines the level goes up, and the pieces fall 16% faster.

**Scoring.** Four lines at once give 800 points times the level, and one line only 100. Each piece in a row that clears a line adds 50 more. A hard drop gives 2 points for each row.

**How to play well:**

- **Keep the top of the pile flat.** A step of one is fine, and one of two or more waits for a certain piece.
- **Never cover a hole** if another place will do.
- **Leave one column at the edge open,** and build the others up by four rows. Then the long piece clears four at once.
- **Use Hold for the long piece,** so it is there when you need it.
- **Look at Next.** You know four pieces at any time.
- **When the pile is high,** forget the four lines, and clear one at a time until there is room again.

## Apex

**The tracks** are made by hand, as a list of corners with their radii. So they never change, and your best lap is fair. Chance only decides who your rivals are, who starts where, and how good a day each of them has.

**How the rivals drive.** The game works out the best way around each track, and the speed that the tires allow on it. Each rival follows that way with the same car as yours.

| Skill | Their Speed in Corners | How Often They Brake Too Late |
| --- | --- | --- |
| Easy | 74% of What Is Possible | In 7 of 100 Corners |
| Normal | 81% | In 5 |
| Hard | 87.5% | In 3 |
| Ace | 93.5% | In 2 |

A rival behind a slower car moves to the side with more room and passes there. If there is none, it stays behind and waits. They don't slow down for you, and get no help either. In a rally nobody can touch anybody, and only the clock counts.

[Apex](28-apex.md#how-to-drive-well) says how to drive well, and what counts.

## Gridlock

**How the traffic is made.** Chance decides in which lane the next vehicle comes, and what it is. Each shift of 45 seconds brings more of them, and more trucks and buses. In each shift one of the two roads has more traffic than the other, and chance decides which. Every third shift is rainy. From Shift 4 on two ambulances can come at once, and from Shift 9 on three.

**How the drivers think.** Each one drives as fast as it can still stop behind the vehicle ahead, or at the line. When the light turns amber, it decides once: stop, or go through if it is too late to stop. They never hit each other.

**Scoring.** A car gives 10 points, a truck 15, a bus 25 and an ambulance 60. Vehicles that follow each other within 2.5 seconds are a chain. Each eight of them multiply the points by one more, up to x5.

**How to play well:**

- **Change as seldom as you can.** Each change costs two seconds in which nobody starts.
- **Watch the bars, and not the cars.** The bar that fills fastest comes next, not always the longest one.
- **Keep the chain.** Change just when the last one of a group crosses the line.
- **The lanes to the left are easy to forget.** Give them green before they are full, as a short green is enough then.
- **Save Rush for two full lanes at once,** and stop it as soon as they are empty.

## Overclock

**How the tasks are made.** Chance decides which kind comes next and how long its work is. In the first wave a task comes about every 2.6 seconds, and much later up to every 0.6 seconds. The time until a deadline gets shorter. Every third wave begins with two tasks at once. There is no opponent: the order of the queue is only a help, and you send every task.

**Scoring.** A task gives 25 to 40 points times the multiplier. Six steps of the combo raise it by one, up to x5. Work that is done with the fast clock gives half as much more. Many zombies at once give far more than one by one: one gives 5 points, three give 45, and six give 180.

**How to play well:**

- **Never leave a core idle.** Nearly everything else costs less.
- **Send a task back to its own core.** It works half as fast again there, and counts twice for the combo.
- **Interrupt only for a deadline,** and then a CPU task. The switch takes 0.6 seconds.
- **Use the fast clock in bursts.** It warms the machine by 11 degrees a second, and at 100 degrees everything gets slow.
- **Collect zombies,** but keep two or three free places in the table, and more before a load spike.

## Christmas Tree and Firework

They are shows and not games, so they have no levels, no points and no opponent. Chance decides which rocket of Firework comes next. What you launch yourself is up to you.

**Next:** [Troubleshooting](../7-troubleshooting.md) · **Back:** [Apex](28-apex.md)
