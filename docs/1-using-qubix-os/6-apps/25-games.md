# Games and Demos

| Snake | Tank Battle | Road Fighter |
| --- | --- | --- |
| ![The snake goes around six pillars. There is an apple, and a star worth 36 points.](../../pictures/snake.png) | ![Tanks fight on a frozen lake, and the base with its flag is on the left.](../../pictures/tank-battle.png) | ![An orange car overtakes two others in the city at 359 km/h.](../../pictures/road-fighter.png) |
| **Trace** | **Bank Shot** | **Key Lab** |
| ![A trace goes around the chips and has reached two of five contacts.](../../pictures/trace-hard.png) | ![The beam has bounced off a mirror into the first of three receivers.](../../pictures/bank-shot-hard.png) | ![QUBIX is typed, and X is lit with ASCII 88.](../../pictures/key-lab.png) |

There are six games on the page of games, five [arcade games](27-arcade-games.md) on the page after it, and three demos. [How the Games Work](29-how-the-games-work.md) says how each one makes its levels, how the opponents think, and how to play it well.

## In Every Game

| Key | What It Does |
| --- | --- |
| **F X Z C** or **W A S D** | Up, down, left and right, with the left thumb. **W** does what **F** does, **A** what **Z** does, **S** what **X** does, and **D** what **C** does. |
| **Esc** | Pause, or go on. |
| **P** | The same as **Esc**. Trace and Bank Shot have no clock, so there **M** opens the menu instead. |
| **Fn+H** | Show the keys. **Enter** opens the guide from there. In Trace and Bank Shot the guide is in the menu instead. |
| **M** | Turn the sound on or off, in a game that has sounds. |

**Esc never ends a game.** It opens the menu of the pause, and the next press goes on. To leave, choose **Quit to Menu** there with **X** and press **Enter**. In Trace and Bank Shot the row is called **Quit**. In the start menu of a game **Esc** leaves it. In [a game for two](26-tank-battle-for-two.md#leave-a-game) it asks first, as the other player can't be stopped.

![A game stands still behind the menu of the pause, which has Go On, Restart, How to Play and Quit to Menu.](../../pictures/game-pause.png)

**A guide opens the first time.** It explains one thing at a time, and then you try it in a practice game where nothing counts. **Z** and **C** turn its pages, and **Esc** skips it. It comes only once. **How to Play** in the menu of the pause opens it again.

![The first card of the guide of Snake says what to do, with the field of the practice game behind it.](../../pictures/game-guide.png)

Key Lab is no game, so it has no pause. Its guide is the text that you see until you press a key.

## What There Is

| Page of Home | What Is on It |
| --- | --- |
| Games | Trace, Bank Shot, Key Lab, Snake, Tank Battle and Road Fighter |
| Arcade Games | [Starwave](27-arcade-games.md#starwave), [Brickfall](27-arcade-games.md#brickfall), [Apex](28-apex.md), [Gridlock](27-arcade-games.md#gridlock) and [Overclock](27-arcade-games.md#overclock) |
| [The Last Page](../3-home-screen.md#the-last-page) | [Catalogue](#catalogue), and around New Year [Christmas Tree](#christmas-tree) and [Firework](#firework). [All Apps](../3-home-screen.md#all-apps) and Search have them all year. |

If a game says `Not Saved`, your choice or your score lasts only until you leave: the disk may be full, or the file of the game can't be read. A file that can't be read stays as it is, so older scores in it aren't lost. If one of Snake, Tank Battle, Road
Fighter, the arcade games, Christmas Tree and Firework is missing also in All Apps, your copy of Qubix OS was made without it.

## Trace

Draw one line through all round contacts. It can't cross itself or the chips.

| Key | What It Does |
| --- | --- |
| **F X Z C** or **W A S D** | Draw the line. |
| **Space** | Take back a step. |
| **Enter** | Start over, or go to the next board when this one is done. |
| **Esc** or **M** | Open [the menu](#more-boards), or close it. |

The title counts the contacts, such as `1/3`. Steps that you took back don't count at the end.

## Bank Shot

Hit all round receivers with a beam. The mirrors turn the beam, and the walls stop it.

| Key | What It Does |
| --- | --- |
| **Z C** or **A D** | Turn left or right. |
| **F X** or **W S** | Drive forward or back. |
| **Space** | Fire the beam. |
| **Enter** | Start over, or go to the next board when this one is done. |
| **Esc** or **M** | Open [the menu](#more-boards), or close it. |

The title counts the receivers, such as `1/2`. Each turn, each cell that you drive and each shot is a step.

## More Boards

![The menu begins with New Board, Start Over, Classic, Easy, Normal, Hard and Expert.](../../pictures/trace-menu.png)

Trace and Bank Shot start with a board called Classic. After it, **Enter** brings one new board after the other, and all of them can be solved. At the end
`Done in 40. Par 31.` says how many steps you took, and how few are enough. **Esc** or **M** opens the menu:

| Choice | What It Does |
| --- | --- |
| **New Board** | It opens the next one of the same difficulty, also when you haven't finished this one. |
| **Start Over** | It begins this one again. Beside it are par and your best. |
| **Classic**, **Easy**, **Normal**, **Hard**, **Expert** | They change the difficulty. Beside them is how many you have done. |
| **Enter a Code** | It opens the board with this code. |
| **How to Play** | It opens the guide again. Your board stays as it is. |
| **Quit** | It leaves the game. The board is still there the next time, but your line or your shots aren't. |

| Difficulty | Trace | Bank Shot |
| --- | --- | --- |
| Easy | There are three contacts. It works to go to the nearest one each time. | There are two receivers. |
| Normal | There are four contacts. Going to the nearest one costs you steps, or you get stuck. | There are three receivers, and at least one of them can only be hit over a mirror. |
| Hard | There are five contacts, and longer ways around your own line. | There are three receivers, and each one can only be hit over a mirror. |
| Expert | There are six contacts, and the ways are the longest. | There are four receivers, and each one can only be hit over a mirror. |

Each board has a code in the title, such as `H-0427`. The letter is the difficulty: `E`, `N`, `H`, or `X` for Expert. The number goes from 1 to 9999, and higher ones aren't harder. After the last board comes the first again. Give the code to a friend, who gets the same board. You can type `h427` too. The game remembers the board, your
counts and your best. If the menu says `Not Saved` as soon as the game starts, the file with them is there but can't be read. The game leaves it alone and keeps nothing this time.

## Key Lab

Computers keep each letter as a number, the **ASCII** code. Press a letter or a digit to see its number.
For a letter it is the number of the capital that is printed on the key, such as 65 for `A`. A small letter has another one, 32
higher: `a` is 97. Key Lab doesn't show that one. It is no game, so it has no levels and no points.

| Key | What It Does |
| --- | --- |
| Letters, Digits | Show the code. |
| **Space** | Play your last eight keys again. |
| **Esc** | Clear them. Press it again to leave. |

## Snake

Steer the snake to its food. It grows with each meal, and must hit neither a wall nor itself.

| Key | What It Does |
| --- | --- |
| **F X Z C** or **W A S D** | Steer. Hold the direction in which the snake goes, and it hurries. |
| **Space**, **P** or **Esc** | Pause, or go on. |
| **Enter** | Start, or start again after the end. |
| **M** | Turn the sound on or off. |
| **Fn+H** | Show all keys. |

In the menu, **F** and **X** choose a row, and **Z** and **C** change it:

| Row | What You Can Choose |
| --- | --- |
| Speed | Slow, Normal or Fast. The snake gets a little faster with each meal, up to a limit. |
| Edge | With Walls, the edge ends the game. With Wrap, the snake leaves on one side and comes back on the other. |
| Field | Open is empty. Pillars has six blocks to go around, and Rooms has three rooms with wide doors. |
| Sound | On or Off. |

- **Food** gives 10 points. Every fifth meal brings a **star**. It is worth 60 points at first, and one less with each step of the snake. After 45 steps it goes. The title counts down, such as `Bonus 43`, and the line
  around the star gets shorter. The star doesn't make the snake longer.
- **Two quick turns** both count, one after the other. A turn straight back does nothing. The snake waits for a moment before it goes, and your first turn ends the wait.
- **Each mix** of speed, edge and field has its own best score. The menu shows it. A score counts even if you leave the game early.
- **A full field** is not the end. The next round begins on the same field with a short snake, and your points and your speed go on. From then on the title shows the round, such as `Round 2`. The rounds have no end.
- **Food and stars** can come on any free tile, and each game is a new one.
- The game pauses by itself when you go to another app.

## Tank Battle

Drive your tank over a field of bricks and steel, and keep your base safe from waves of other tanks.

| Key | What It Does |
| --- | --- |
| **F X Z C** or **W A S D** | Drive while you hold the key, with the left thumb. In the menu, **F X** choose the game, and **Z C** the map. |
| **Space** or **Enter** | Fire, with the right thumb. Hold it to fire again and again. **L** and **K** fire too. |
| **Enter** | In the menu, start the game. |
| **Esc** or **P** | Pause, or go on. |
| **M** | Turn the sound on or off. |
| **Fn+H** | Show the keys, the pickups and the tanks. |

The game ends when your base takes three hits, or when you have no tank left. You start with three tanks, and each takes two hits. The bars at the right show the hits that your tank and your base still
take. Your own shells don't hurt the base. Every third wave gives you one more tank, up to five.

**The other tanks** come from the right, and there are four kinds:

| Tank | From Wave | Points | What It Does |
| --- | --- | --- | --- |
| Patrol | 1 | 100 | It goes for you or for the base, whichever is nearer. |
| Scout | 1 | 200 | It is fast, and goes for the base. |
| Heavy | 2 | 400 | It is slow, goes for the base, and takes three hits. |
| Sharpshooter | 3 | 300 | It goes for you. When you are in line, it stops, aims for a moment and fires a fast shell. |

At first most of them only wander about. With each wave more of them come, and they hunt and fire more often and drive a little faster. They shoot their way through bricks. From wave 12 on it gets no harder, and the waves have no end.
Chance decides which tanks come and where, so each game is different.

**The field:** Bricks break. Steel stops shells, and water stops only tanks. Bushes hide you from shots from afar when your whole tank is in them, but a tank that hunts you still comes. On ice you slide on.

| Pickup | What It Does |
| --- | --- |
| Shield | No shell hurts you for ten seconds. |
| Shells | Your shells fly faster. The second one lets you fire two at a time, and the third one breaks steel. You lose this with your tank. |
| Repair | Your tank takes three hits, one more than at first, and your base and its wall are whole again. |
| Freeze | The other tanks stand still for six seconds. |
| Bomb | It hits every other tank on the field twice. |

When you destroy a blinking tank, a pickup appears somewhere on the field. It stays for 14 seconds. There are eight maps, the same for everybody, and the game keeps the best score of each.

**With a friend:** Choose **Two Devices** in the menu. [Tank Battle for Two](26-tank-battle-for-two.md) explains it.

## Road Fighter

Race up the road through the traffic, and catch the fuel cars before your tank is empty.

| Key | What It Does |
| --- | --- |
| **Z C** or **A D** | Steer while you hold it. At the start they choose Easy, Normal or Hard. |
| **F X** or **W S** | At the start they choose how you drive. In a race they accelerate and brake. |
| **Enter** | Start a race. |
| **Esc** or **P** | Pause, or go on. |
| **M** | Turn the sound on or off. |
| **Fn+H** | Show all keys. |

**There are two ways to drive.** In both, the left thumb steers and the right thumb has the speed. The bar below the race shows the keys. The game remembers your choice, and the best scores are the same for both.

| Driving | What the Right Thumb Does |
| --- | --- |
| **Auto Gas** | The car accelerates by itself. Hold **Space** to brake. |
| **Thumb Gas** | Hold **Space** to accelerate, and **Enter** to brake. |

**The road** goes through City, Coast, Forest, Desert, Snow and Night. Each stage is a bit harder, and in the snow the car slides. A checkpoint gives fuel.

**After Night the road goes on without an end.** The lands come in another order each time, with other bends and traffic. For five rounds of six stages there is more traffic and a higher top speed, and at Easy and Normal the car also gets thirstier. Then it gets no harder, so who catches the
fuel cars can go on as long as they like. In these later stages the fuel cars come closer together.

**Fuel** falls all the time, and faster at high speed. A car that blinks and carries a can is a fuel car: drive into it. Each one that you catch without missing one is worth more points, up to five in a row. When the gauge says `Low Fuel`,
look for the next one. With an empty tank the car still rolls a little, and a fuel car or a checkpoint saves it.

**Signs at the top of the road** show what comes next:

| Sign | What Comes |
| --- | --- |
| A Small Arrow | A car is in this lane. |
| A Drop | A fuel car is in this lane. |
| A Triangle | Oil, a rock or road works are in this lane. |

**The other cars** keep their lane until it ends, or until a rock or road works lie in it. Some change lanes without a reason, and more of them do in the later stages. A car whose lamps blink, with an arrow beside it, will change lanes. Trucks are the slowest, and a fuel car
is faster than all of them, so on a free road you have to drive faster than 205 km/h to catch it. No car drives into you from behind, and there is always a way through.

**Easy, Normal and Hard** differ in the space between the cars, in what a fuel car and a checkpoint give, and in what a crash costs. Hard has the least space and fuel. Each race is made anew, and the game has no code to drive the same one again.

**If the car slides,** steer against it at once. Then you catch it and get points. If you don't, it spins and loses fuel. A rock, road works or a truck in front of you stop the car, and so does the rail when the car slides into it. Grass
slows it down.

**Points** come from the distance, from each car that you pass, and more from one that you pass close by. Normal and Hard give more for the same. The best score of each level is kept, also when you leave a race.

The race pauses by itself when you go to another app.

## Arcade Games

[Arcade Games](27-arcade-games.md) says how to play Starwave, Brickfall, Apex, Gridlock and Overclock, with a first minute for each. [Apex](28-apex.md) has a page of its own.

## Christmas Tree

A tree of lights turns in the snow, beside the words Merry Christmas and the year. Until Jan 5 that is still the year before. If there is no year, the device doesn't know the date. The tree itself is the same each time, and it remembers what you choose. Home shows it from Dec 10 to Jan 5.

| Key | What It Does |
| --- | --- |
| **Enter**, or **1** to **7** | Change the [colours](#colours). |
| **Z C** | Turn it slower or the other way, or turn it faster. |
| **Space** | Stop turning, or go on. |
| **F X** | Make the cloud of lights looser or tighter. |
| **S** · **L** | Change the snow, or turn the fairy lights on or off. |
| **Fn+H** | Show all keys. The tree stands still meanwhile. |

### Colours

Christmas Tree and Firework name their colours in the same way: the one that you see most, and then the second one.

| Name | What You See | Where |
| --- | --- | --- |
| Slate-Orange | The slate blue and the orange of Qubix OS. | Both |
| Gold-White, Blue-White, Pink-White, Mint-White | One colour with white. | Both |
| Lavender-White | A lavender tree in white snow. | Christmas Tree |
| Red-Gold | Mostly red, then gold, and now and then another colour. | Firework |
| Orange-Blue | Orange with lighter blues. | Firework |
| Theme | The colours of the theme in Settings. | Both |

They had other names up to 0.1.1, such as Dusk and Qubix. What you chose then stays.

## Firework

![Rockets burst over a city by the water in slate blue and orange, one of them as a heart, under the words Happy New Year 2027.](../../pictures/firework.png)

Fireworks burst over a city by the water and wish you a happy new year. The show runs by itself and is never the same twice, with a finale about every 80 seconds. Launch your own rockets from the small boat, at any time of the year. Firework remembers what you choose, but not where the
boat was. Home shows it from Dec 20 to Jan 20.

| Key | What It Does |
| --- | --- |
| **Space** or **Enter** | Launch a rocket with any pattern. Hold it for more. |
| **1** to **9**, **0** | Launch a certain pattern. **Fn+H** twice shows which is which. |
| **Z C** | Move the boat left or right. |
| **F X** | Make the show livelier or calmer. |
| **A** | Turn the automatic show off or on. With it off, only you launch. |
| **P** | Change the [colours](#colours). At first they are Slate-Orange, the colours of Qubix OS. |
| **M** | Turn the sound on or off. It is off at first. |
| **S** | Pause, or go on. A rocket also ends a pause, if you press its key anew. |
| **Fn+H** | Show all keys, and then the patterns. |
| **Esc** | Close the list of keys, or leave. |

| Key | Pattern | Key | Pattern |
| --- | --- | --- | --- |
| **1** | Peony | **6** | Crossette, Whose Stars Split Again |
| **2** | Chrysanthemum, with Long Trails | **7** | Crackle |
| **3** | Willow, Which Hangs and Falls | **8** | Strobe |
| **4** | Ring | **9** | Heart |
| **5** | Palm | **0** | Two Stages, the Second in Another Colour |

**On Dec 31** open Firework before midnight. It counts down the last ten seconds, and a grand finale of about half a minute writes the new year into
the sky. In December the greeting names the coming year, and else the current one. If it names no year, the device doesn't know the date.

## Catalogue

This is for people who make apps. It has 72 small demos of the parts that screens are made of, in twelve groups.

| Key | What It Does |
| --- | --- |
| **F X Z C** · **Enter** | Choose a demo, or open it. |
| **Space** | Search the demos. |
| **Fn+H** | Explain the demo. |
| **Esc** | Go back. |

**Next:** [Tank Battle for Two](26-tank-battle-for-two.md) · **Back:** [The Apps](README.md)
