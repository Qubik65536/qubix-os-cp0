# Games and Demos

There are six games, five [arcade games](#the-arcade-games), two shows for the season and the Catalogue. [How to Use Them](../../1-using-qubix-os/6-apps/25-games.md) · [How to Play the Arcade Games](../../1-using-qubix-os/6-apps/27-arcade-games.md) · [How They Work, for Players](../../1-using-qubix-os/6-apps/29-how-the-games-work.md)

| Snake | Tank Battle | Road Fighter |
| --- | --- | --- |
| ![The snake goes around six pillars. There is an apple, and a star worth 36 points.](../../pictures/snake.png) | ![Tanks fight on a frozen lake, and the base with its flag is on the left.](../../pictures/tank-battle.png) | ![An orange car overtakes two others in the city at 359 km/h.](../../pictures/road-fighter.png) |
| **Trace** | **Bank Shot** | **Key Lab** |
| ![The trace is three moves from the first contact.](../../pictures/trace.png) | ![The first beam bounced into a receiver, one of two.](../../pictures/bank-shot.png) | ![QUBIX is typed, and X is lit with ASCII 88.](../../pictures/key-lab.png) |

The games are on two pages of Home: the first six on one, and the arcade games on the next. The [Catalogue](../3-system/17-app-templates.md) is on [the last page](../3-system/01-home-screen.md#the-last-page), and around New Year
Christmas Tree and Firework are beside it.

**Trace, Bank Shot and Key Lab are in Zig. The others are in Rust**, and each draws its scene pixel by pixel. Snake, Tank Battle, Road Fighter, Firework and the arcade games share [apps/arcade](../../../apps/arcade), which has the picture, the held keys, the notes of the sounds,
the random numbers and the file of settings. They are one Cargo workspace, so the kit and arcade are built once for all nine.

## What All Games Share

![A game stands still behind the menu of the pause, which has Go On, Restart, How to Play and Quit to Menu.](../../pictures/game-pause.png)

### The Keys

The keyboard of the device has straight columns. **F** lies right above **X**, and **Z** and **C** are at its sides. **W** lies above **S**, and **A** and **D** are at its sides. So the left thumb has the same cross twice, one row apart. On a PC keyboard W A S D is what most people know, and F X Z C what Qubix OS has everywhere.

| Choice | Why |
| --- | --- |
| **W is F, A is Z, S is X and D is C,** in every game and its menus. | Nobody has to know which of the two a game takes, and a thumb that rests a row higher still plays. |
| The left thumb gives a direction and the right one acts, with Space, Enter, K and L. | Space lies at the lower right corner and is the largest key, so it has the action that you need most. No action needs two keys of one thumb at once. |
| Brickfall drops the piece with W too. | F is the hard drop, by the owner's choice of Dec 30, 2026. W turned the piece before, so it was the only key of all games that did something else than its partner. K and L turn. |
| In Apex and Road Fighter F and W are the gas only when you drive by hand. | They do nothing else with the gas on Auto, so a slip costs nothing. |
| Key Lab is the exception. | Each key there shows its own number. |

The shared test of the arcade games plays each of them twice with the same random numbers, once with each group of keys, and compares the pictures.

### The Pause

| Choice | Why |
| --- | --- |
| Esc opens the menu of the pause, and Esc closes it again. | Before, a second Esc left the run. Whoever pressed it once too often lost it. |
| Leaving is a row of its own, the last one, and only Enter takes it. | It needs two different keys and a look at the screen. |
| The first row is Go On. Space and P go on from every row. | A thumb that still fires or brakes ends nothing. |
| R starts over only after the end. In a pause it is the row Restart. | R lies beside F. |
| In Trace and Bank Shot the same key opens their menu of boards, and Quit is its last row. | They have no clock, so the menu is their pause. M still opens it, as before. |
| In a game for two Esc asks, and Enter leaves. | The other player can't be stopped, so there is no pause. |

### The Guide

![The first card of the guide of Snake says what to do, with the field of the practice game behind it.](../../pictures/game-guide.png)

| Choice | Why |
| --- | --- |
| It opens by itself the first time, and never again by itself. The file of the game keeps `guide-seen on`. | Nobody reads a page that they have to look for. Whoever skips it has decided. |
| It has a card, then a try in the running game, and then the next card. | You remember what your thumbs did. |
| It runs in a game of its own, which never touches the scores or the run behind it. | You can open it in the middle of a good run. |
| Enter goes on, Z and C turn the pages, and Esc leaves. After 20 s the bar names the key that goes on without the task. | Nobody gets stuck in a lesson. |
| The task stands in the bar of the key hints. | The game stays free. |
| Its last card is the same in all games: Esc, Quit to Menu and Fn+H. | These keys are the same in all games. |
| Key Lab has two lines of text in place of a guide. They are there until the first key. | It has no run, no goal and one thing to do. |

The guide of the games in Rust is [guide.rs](../../../apps/arcade/src/guide.rs), and that of Trace and Bank Shot is `guide.zig` in both folders. Tests go through every guide without doing anything and with random keys, and check that each line fits.

### The Pace

The five arcade games have steps of 16 ms and a picture each 32 ms, which is always two steps. Before, a picture came each 33 ms, so every sixteenth one was three steps after the last. Whatever moved fast jerked twice a second, and in Apex it was easy to see. A game begins with half a step of time in hand, so a picture that comes some milliseconds early or late changes nothing. The other games keep their 33 ms, which fits the steps that they have.

Copying the finished picture was the largest part of the work of Apex. [Canvas](../../../kit/canvas.zig) now copies a picture of the same size as the screen in one loop, with a table for the colours. The old Apex needed 1.9 s of the processor for 10 s before and 1.6 s after (Jan 1, 2027, on the device).

## The Games

### Trace

[Source](../../../apps/trace). You draw one line through all contacts of a circuit board. It can't cross a chip, the edge or
itself. A board has 15 by 7 cells. Classic was made by hand, and a generator makes 9999 boards for each of four tiers: Easy, Normal, Hard and Expert,
with 3 to 6 contacts.
[Its README](../../../apps/trace/README.md) explains the code, the generator and what it measures.

| Choice | Why |
| --- | --- |
| On Normal and above, going straight to the nearest contact costs more steps or gets stuck. | Looking ahead is the game. |
| Par is the length of the finished trace, without the steps that were taken back. | Trying things out costs nothing. |

### Bank Shot

[Source](../../../apps/bank-shot). You turn and drive a rover, and bounce its beam off mirrors into all receivers. Each mirror
turns the beam by a right angle. The title counts the receivers that were hit. A board has 15 by 7 cells. Classic was made by hand, and a
generator makes 9999 boards for each of four tiers: Easy, Normal, Hard and Expert, with 2 to 4 receivers.
[Its README](../../../apps/bank-shot/README.md) explains the code, the generator and what it measures.

| Choice | Why |
| --- | --- |
| On Hard and Expert no place can hit a receiver without a mirror. | The mirrors are the game. |
| Mirrors that the shortest solution doesn't touch become walls. | Every mirror has a job. |
| Each turn, each cell driven and each shot counts as a step. | A held key would otherwise make driving free. |

### The Boards of Trace and Bank Shot

| Choice | Why |
| --- | --- |
| Classic, the board made by hand, opens first. Enter leads from it to Easy. | It is small enough to learn the game without a text. |
| A program makes the others, and solves each one before you see it. | There is always a new one, and none is impossible. |
| The difficulty is measured on the solution. | Boards with many obstacles can still be easy. |
| A board has a short code, such as `H-0427`. | You can tell it to someone or come back to it. The same code gives the same board on every computer. |
| Enter goes on when the board is done, and starts over before that. | One key is enough to keep playing. |
| The menu is behind Esc and M, and the key bar shows Esc. | Esc means the same as in the other games, and no longer leaves at once. |
| At the end the bar shows your steps and the fewest that are possible, called par. | It gives a reason to try once more. |
| The work for one board is counted, not timed. | A slow device stops at the same place as a fast computer, so a code means the same board on both. |
| The work for one board has a limit. After it, one of 16 good ones takes its place. | On the device a board of the tier Expert takes about 0.05 s, and the slowest one of 60 took 0.2 s. |
| After a finished board, the next one opens the next time. | You don't have to play one again to go on. |

**A board counts as solvable only when a solver has found its shortest solution** under the rules of the game itself. The tests play that solution, key by key, with the code of the game, for boards of every tier. They also check that
no tier lets a trivial board through, and that the tiers get harder.

### Key Lab

[Source](../../../apps/key-lab). It lights the key that you type and shows its ASCII code as a number and as eight bits: `X` is
88, or `01011000`. A letter counts as the capital that is printed on its key, with Shift or without, so that each key has one
number. Space replays the last eight keys. It shows only keys that are typed in Key Lab itself. It is no game: it has no levels, no opponent and nothing random.
[Its README](../../../apps/key-lab/README.md) explains the code.

### Snake

[Source](../../../apps/snake). You steer a growing snake over a field of 26 by 11 tiles. There is no computer player, and only the food and the stars are random. It is written in Rust, and draws every pixel of the field itself.
[Its README](../../../apps/snake/README.md) explains the code, the fields, the speeds and the settings file.

| Choice | Why |
| --- | --- |
| A tile has 12 pixels. | The head has eyes and a mouth that you can see at arm's length, and the field still fills the room between the bars. |
| The snake slides from tile to tile, and its pattern moves along with it. | Steps of a whole tile look rough at the slow speed. |
| The eyes look to the next turn. | You see that your key counted before the snake turns. |
| Two turns can wait. A third one, or one straight back, is ignored. | A quick turn around works within one step, and turning straight back by mistake never ends the game. |
| The snake waits 0.45 s before it goes, and a turn ends the wait. | You see where it starts, and who is ready isn't held up. |
| After a full field the snake starts small again, and the points go on. | A good game has no end that you didn't cause. The field stays, as the best score is for it. |
| The three fields are made by hand, and at least two ways lead from every free tile. | Food in a dead end would be a trap. |
| A star stays for 45 steps. | From one corner of the open field to the other it takes 35. |
| The snake stops for 80 ms before a crash. | A turn that comes a moment late still counts. |
| Holding the direction hurries. | A long way to the food isn't boring. Space stays for the pause. |
| The star loses a point with each step, not with time. | It is as fair at Slow as at Fast, and a hurry costs nothing. |
| Points don't depend on the speed. Each mix of speed, edge and field has its own best score. | You compare only games that were equally hard. |
| The best score is saved in a pause too, not only at the end. | A game that is left or stopped by the system loses nothing. |
| The panel of a pause or of the end takes the half of the field where the head isn't. | You see what happened, and where you go on. |
| The colours are those of the theme, and mixes of them. | The game follows the theme, as every screen does. |
| Nothing ticks in the menu, in a pause and after the end. | The processor sleeps. |

### Road Fighter

[Source](../../../apps/road-fighter). You race up a road that runs from top to bottom between the instruments, through traffic, and catch fuel cars before the tank is empty. It is written in Rust. There are six stages, City, Coast, Forest, Desert,
Snow and Night. After them the road goes on without an end, made from these lands and random numbers. There are three levels of difficulty. [Its README](../../../apps/road-fighter/README.md) explains [how the traffic drives](../../../apps/road-fighter/README.md#how-the-traffic-drives),
[how the road and the stages are made](../../../apps/road-fighter/README.md#how-the-road-and-the-stages-are-made) and [how it gets harder](../../../apps/road-fighter/README.md#how-it-gets-harder), with all numbers.

| Choice | Why |
| --- | --- |
| There are two ways to drive. With Auto Gas, the default, the car accelerates by itself and Space brakes. With Thumb Gas, Space is the gas and Enter the brake. | Two thumbs hold the device. The left one steers, so the right one has the speed, and nobody holds three keys with one hand. |
| A key that goes down and up between two steps counts for one step, in the order of the keys. | A quick tap always steers. |
| A key that starts a race or ends a pause doesn't drive until it is pressed again. After the end, Enter does nothing for 0.6 s. | A thumb that is still down must not brake or start the next race. |
| The road runs from top to bottom in the middle, and the instruments are at its sides. | The screen is wide and low, so the sides are free, and the eyes stay on the road. |
| Signs at the top show what comes in each lane. | At 400 km/h only half a second of road is in the picture. |
| A group of cars and hazards blocks two lanes at most, and the road has three or more. | Every race is fair: a crash is never forced. The rule is checked before each move of a car. |
| A car blinks for 0.8 s before it changes lanes, and never moves into the player. | You can see it and react. |
| Only one kind of car changes lanes without a reason. The others do it when their lane ends or is blocked, and never to overtake. | One number for each stage says how restless its traffic is. |
| New cars come by how much faster you are than the traffic, not with time. | The space between two cars is the same at any speed. |
| A push makes the car slide, and steering against it catches it. | A mistake costs something, and skill saves you. |
| Fuel is the only clock. Speed costs fuel, but it brings you to the next fuel car sooner. | To drive fast is fun and pays off, and a careful driver also gets far. |
| The stages get harder for five rounds, up to limits. The thirst has a ceiling too, and the fuel cars come closer together, from 1800 pixels apart to 900. | A good driver can go on for ever, and a bad one still runs dry. |
| The first six stages are made by hand. The order of the lands and the stages of later rounds come from the random numbers of the race. | Everybody learns the lands in one order, each at least as dense as the last. The same six again would be dull. |
| With an empty tank the car rolls on, and fuel still saves it. | The last seconds are exciting, and the end is never sudden. |
| The snow has half the grip. | Each stage plays differently, and doesn't only look different. |
| All colours are mixes of the theme. Sand takes its warmer strong colour, and water the cooler one. | The game follows the theme, and a desert looks warm in each. |
| There is no hum of the engine. | Short notes can't make a good one, and it would soon be a nuisance. |
| The race pauses when it leaves the front, and waits until you go on. | Nobody loses a race to a message. |

The best score of each level, the level, the way to drive and the sound are kept in `~/.config/qubix/road-fighter.conf`.

**Tested:** The tests search for a way through all traffic in every stage at every level, also in the later ones, and a simple driver gets through more than six stages at Easy for each of twelve seeds, with the gas always on too.
From stage 31 on, where the limits are reached, it drove 300 stages more at each level, for each of three seeds (Dec 27, 2026). A driver who catches no fuel car runs dry within three stages at every level. The game was run without a screen in both themes.

### Tank Battle

[Source](../../../apps/tank-battle). You drive a tank over a field seen from above, and hold a base against waves of the computer. Two devices can also play against the waves together, or a duel to five points: see [Tank Battle for Two](24-tank-battle-for-two.md).
[Its README](../../../apps/tank-battle/README.md) explains the code, and how to add a map or a screen. It also has all numbers of [the enemies](../../../apps/tank-battle/README.md#how-the-enemies-think), [the waves](../../../apps/tank-battle/README.md#how-the-waves-are-made) and
[the pickups](../../../apps/tank-battle/README.md#how-the-pickups-appear).

| Choice | Why |
| --- | --- |
| The rules are a simulation in whole numbers with random numbers from a seed. | Two devices see the same battle when they exchange only their orders, which are four bits. |
| F X Z C drive, and so do W A S D. Space, Enter, L and K fire. In the planner of a game over the radio Enter sends the plan, so there it doesn't fire. | Two thumbs hold the device: the left one drives and the right one fires, wherever it lies. |
| There are 30 steps a second, whatever the screen does. | The speed is the same everywhere, and it is enough for movement that looks smooth. |
| A step reports events, and only the drawing and the sounds take them. | Something that is only for show can't make two devices differ. |
| The field has 34 x 16 cells of 8 pixels, and a panel stands beside it. | Tanks of 16 pixels can be told apart at arm's length, and the title keeps its place for the score. |
| Each map is written as its left half. The other half is a mirror image or turned. | Both sides of a duel are equal, whatever somebody draws. |
| A tank slides into the line of the cells when it drives. | It never hangs at a corner, although a gap is just as wide as a tank. |
| A tank takes two hits, and shells pass tanks of their own side. | One mistake isn't the end, and nobody has to watch for friends. |
| In a duel a tank comes back at the place farthest from the other, with a shield. | Nobody can wait at a start for easy points. |
| Pickups of a duel appear on the middle line. | They are as far from one player as from the other. |
| Each kind of enemy has a fixed target: the base, a player, or what is nearer. | Whoever knows the kinds knows which one to stop first. |
| Enemies stroll at first, and hunt more often with each wave. A hunt finds its way over the field, and shoots through bricks. | The first waves leave time to learn, and the later ones are hard without another setting. |
| An enemy fires three seconds after it arrives at the earliest. | You can see it before it is dangerous. |
| The waves have no end, and stop getting harder at wave 12. | A good player can go on, and the best score tells how far. |
| The waves come from chance, and the maps are made by hand. | No two games are the same, but the tests can check that each map is fair and has a way to every place that matters. |
| A draw at five points goes on. | Both tanks can fall in the same step, and the next hit decides. |
| The two players differ in brightness and shape: a round turret with one gun, and a square one with two. | They can be told apart without seeing the difference in colour. |
| All colours are mixed from the roles of the theme. | The game looks right in both themes. In the orange one the water is orange. |
| The best score counts for each map. | The maps aren't equally hard. |

### The Arcade Games

Starwave, Brickfall, Apex, Gridlock and Overclock have a page of Home of their own, after the other games. They share their pages and their look, which are in [apps/arcade](../../../apps/arcade).

![The page has the tiles Starwave, Brickfall, Apex, Gridlock and Overclock.](../../pictures/home-arcade.png)

| Choice | Why |
| --- | --- |
| The left thumb has F X Z C or W A S D, and the right thumb has Space, Enter, K and L. | Both thumbs stay where they are. No game needs Fn, Shift or two keys of one thumb at once. |
| Space is always the main action, and Esc and P pause. | Whoever knows one game knows the others. |
| After the end, Space does nothing, and Enter and R wait for a moment. The hint for Enter comes when it works. | A thumb that still fires must not skip the score, and a hint must not promise what a key doesn't do. |
| A key that was held counts no more after a pause, the list of keys or a change of the app. | Otherwise the car would go on steering by itself. What a key asked for and hasn't happened yet is forgotten too, such as a drop that waits for the next piece. |
| After a pause the game waits for a moment, and says `Ready`. | You need the time to find the keys again. |
| `Ready`, `Sound On` and `Not Saved` take the place of the key hints for a moment. `Ready` goes first, and turning the sound on or off in the list of keys or in the menu takes an older message about it away. | Nothing covers the game, where something may need you just then. A message about the sound that is no longer true is worse than none. |
| A best score that has no room is shortened, such as `4.294B`. It is never rounded up, and the card has all digits. | A score that stops at 999,999 would be wrong, and one that runs into its name can't be read. |
| A tap between two steps still counts. | The rules run every 16 ms, and a quick tap can be shorter. |
| The rules know nothing of keys, pictures and sounds. They have a fixed step and their own random numbers. | The tests play whole games in a moment, and the same keys give the same game. |
| Everything on the field has a fixed number of places. | A long game takes no more memory than a short one. |
| All colours are roles of the theme. Whatever matters also has its own shape, pattern or text. | The games look like the rest of Qubix OS, and nobody has to tell colours apart. |
| The help of the most important keys is on the screen, as key hints. | The keys differ in their meaning, so nobody should have to remember them. |

### Starwave

[Source](../../../apps/starwave). A formation of ships comes down, and you stop it with one ship. [Its README](../../../apps/starwave/README.md) explains the waves, the dives and the points.

![Starwave has a formation with gaps, a saucer above it, three shields, two of which are damaged, and your ship, which fires two shots at once.](../../pictures/starwave.png)

| Choice | Why |
| --- | --- |
| Holding Space fires on and on, and Auto fires without a key. | Pressing a key hundreds of times hurts the thumb. |
| Enter fires and slows the ship at once. | Aiming then needs one key of the right thumb, not a second one of the left. |
| K slows the ship without firing, and so do X and S. | X and S lie under the thumb that steers, so it can't hold them meanwhile. |
| Only the middle of your ship can be hit, and your shots reach a bit further than they look. | Whatever looks like a near miss is one. |
| A ship that dives has an arrow over it. | You see the danger without the colour. |
| What you got and the number of a wave stand in the bar of the key hints. | Over the field they could hide a shot that comes at you. |
| The hint for slow steering names K, and the list of keys has Enter too. | Enter also fires, and a hint has no room to say both. |

### Brickfall

[Source](../../../apps/brickfall). Pieces fall into a well, and full lines go away. [Its README](../../../apps/brickfall/README.md) explains the turns, the waits and the points.

![Brickfall has a well with pieces in seven patterns, the outline of where the piece will land, and the next three pieces at the right.](../../pictures/brickfall.png)

| Choice | Why |
| --- | --- |
| K turns to the left and L to the right. | They lie in this order on the keyboard. |
| Hold is on E, at the other side of the keyboard from Space. | A drop can't be taken back, so the neighbours of Space must be harmless. Beside W it can be hit by mistake, but the piece comes back with the next Hold. |
| Enter does nothing in the game. | It lies near Space and L, and it starts a game elsewhere. |
| F, W and the upper arrow are the hard drop, as Space is. | The owner asked for F on Dec 30, 2026. The left thumb can now move and drop. W followed, so that it is the same as F [in every game](#the-keys). |
| Each kind of piece has its own pattern. | A theme has too few colours for seven kinds, and not everybody sees them. |

### Apex

[Source](../../../apps/apex). You race in five classes, on eight circuits and six rally stages. [Its README](../../../apps/apex/README.md) explains the tires, the racing line, the rivals and the tracks. The owner asked for this game on Jan 1, 2027. It took the place of a rally seen from above, which had wide roads, no rivals and a clock.

| A Race in the City | A Rally Stage |
| --- | --- |
| ![A Formula car follows a rival to a right corner in the city. The player has place 5 of 8 and drives 214 km/h.](../../pictures/apex.png) | ![A rally car slides through a left corner on gravel. The sign is lit, and boards with arrows stand on the outside.](../../pictures/apex-rally.png) |

| Choice | Why |
| --- | --- |
| The view is from behind the car. | The screen is wide and low. From above only a third of a second of road fits at 300 km/h, and from behind it is 300 m. |
| The road of a circuit is 9 to 12 m wide, and that of a stage 6 to 7 m. A car is 2 m wide. | On the old road, where you drove didn't matter. Now the way through a corner decides. |
| The car follows the road by itself, as long as its tires hold. | The two keys for steering are on or off. So they choose the place on the road, and the player thinks about the line and the speed, not about staying on. |
| The speed for a corner comes from one formula for everybody, with the numbers of the class. | F1 with its wings drives in another way than GT3, and not only faster. |
| A pedal goes down in 0.2 s. | A key has no halfway. With this a short tap brakes a little. |
| The gas is on Auto at first, and then Space and Enter brake. By Hand Space is the gas and Enter the brake, as in Road Fighter. | The key that you need most is the largest one. |
| Circuits and stages are two kinds of tracks, and a class belongs to one of them. | A rally car on a circuit and a Formula car on snow would both be dull. |
| Six circuits and four stages have the character of real ones, and names of their own. The rest is made up. | You recognize the corners. The names and shapes of the real ones belong to others. |
| The tracks are fixed, and a best time counts for one class on one track. | You can learn them, and a time means something. |
| Rivals follow the racing line with the same car as yours, and get no help. | You can learn from them. A rival that waits for you makes a win worth nothing. |
| Who the rivals are, how good a day each has and the grid come from chance. | Two races on one track are different, and the track is the same. |
| In a rally the rivals are outlines that start with you. | On a real stage the cars start one by one, so you would never see one. |
| The one who wins the qualifying of a rally starts last. | The first ones sweep the loose stones away, as in real rallies. |
| Walls and grass take speed and end nothing. A lap beside the road doesn't count as the best one. | A mistake costs places, and cutting a corner brings nothing. |
| The score is a time, and not points. | It is what races are about. The best ones of the old game stay in the file and do nothing. |
| The racing line is on the road in the practice, in the guide and with Easy. | It teaches where to brake, and a better driver wants to find out alone. |
| There is no hum of the engine, as in Road Fighter. | Short notes can't make a good one. |

### Gridlock

[Source](../../../apps/gridlock). You have the traffic lights of a crossing. [Its README](../../../apps/gridlock/README.md) explains the lights, the vehicles and the strikes.

![In Gridlock the lights change to the left turn of north and south. A car with a mark has broken down in the east. In the north an ambulance is still out of sight, and its cross stands beside the bar of its lane. Rush, Tow and Siren have a frame.](../../pictures/gridlock.png)

| Choice | Why |
| --- | --- |
| North is up. F, the upper key, is north and south, and C, a key at the side, is east and west. | The key lies where the road is. X and Z, the keys across from them, have the turns to the left of the same road. The box in the corner has all four in the places of the keyboard. |
| Space goes to the other direction, straight on. | Most changes are this one, so one thumb can play the first shifts. |
| No key skips amber and red. | The lights are safe, so vehicles never hit each other, and the queues are the game. |
| Rush, Tow and Siren have a frame when they can be used. Rush and Siren are filled while they go on. | The boxes of the lights on the same screen say it in the same way, and nobody needs the colour. |
| Tow and Siren aren't used up when they have nothing to do. | A slip costs nothing. |
| A cross or a mark stands beside the bar of a lane for as long as an ambulance or a vehicle that broke down is in it. | Two thirds of the way from north and south are outside the picture. Nobody should get a strike for an ambulance that they couldn't see. |
| Each lane has a bar at the edge, and a strike comes only after 5 s. The time starts anew when the lane had room. | You see it coming, and can still do something. |
| A vehicle decides once, when the light turns amber, whether it stops. | It keeps to it, so you can tell who still drives through. |

### Overclock

[Source](../../../apps/overclock). You are the scheduler of a computer with two cores. [Its README](../../../apps/overclock/README.md) explains the tasks, the policies, the combo and the heat.

![In Overclock core C0 has just earned 114 points, C1 runs a task with a warm cache, tasks wait in the queue, all three squares beside SLA are lit, and a message says Clean Burst: Cooler Now.](../../pictures/overclock.png)

| Choice | Why |
| --- | --- |
| Z sends a task to C0 at the left, and C to C1 at the right. | The key lies on the side of its core. |
| The terms are the real ones, such as FIFO, EDF and zombie. | Whoever plays learns how a scheduler works. |
| The policy only orders the queue, and you send every task. | A policy that sends them itself would play the game for you. |
| Enter ends a hung task first. Without one it clears all zombies, and many at once give far more points. | One key is enough, and a hung core is the more urgent one. A key for each zombie was only work. Now you decide how long you dare to wait. |
| A core with a hung task takes no other one, and a message names the key. | Otherwise sending a task there would do the work of a reap. |
| A task that goes back to its own core works faster, and not only without a penalty. | The cache is then something to aim for. The core, a sound and the timeline show it. |
| A task that comes back before another one has worked gets no warm cache for it. | Two quick keys would otherwise make every task faster, and double its combo. |
| The two tasks of every third wave are announced 5 s before, by a message and by two arrows beside the table. | There is time to clear the zombies, so a full table is your choice. The arrows need no free place, as they matter most when there is none. |
| When the heat rises, the frame of its bar blinks too. | In the orange theme the two colours of the bar are close to each other. |
| Nothing replaces the message of a new wave. Another one waits, and one about the SLA goes first. | It says what is new, and that is the moment when most things happen. |
| A mistake halves the combo, and doesn't end it. | One slip shouldn't take away what a minute has built. A full combo still loses two steps of the multiplier. |
| Three deadlines met in a row cool the cores. | The fast clock meets deadlines and heats the cores, so good play pays for the next burst of speed. |
| Points are worth more at 2x. | The heat is a risk that somebody should want to take. |
| Whatever will cost some of the SLA is announced once, a few seconds before: by a stripe, a message and a sound. | You lose to a choice, and not to something that you didn't see. |
| A game begins with EDF. | Then the two keys of the cores are enough for the first wave. |
| Wave 1 has no zombies, Wave 2 brings them, and tasks hang from Wave 3 on. | There is one new thing to learn at a time. |
| A message has a plate of its own over the timeline. | Nobody could read it over a full one. |
| The clock changes only how fast tasks work. A slice and a switch take the same time at 0.5x and 2x. | A second of the timer is a second, as on a real computer, and the numbers in the guide always hold. |
| Each kind of task has its own pattern, also in the timeline. In the table a task that runs has a hole. | It is readable without the colours. |
| The chosen task has a frame, and a dark edge around its bar. | The bar stays readable on the row, whatever colours the theme has. |

### Christmas Tree

[Source](../../../apps/christmas-tree). It shows a turning tree of glowing particles, with lights, snow and shooting stars.
[Its README](../../../apps/christmas-tree/README.md) explains the code, which is written in Rust, how the scene is made, and the settings file.

| Key | What It Does |
| --- | --- |
| Enter · 1 to 7 | Show the next colours, or choose them: Slate-Orange, Lavender-White, Gold-White, Blue-White, Pink-White, Mint-White or Theme. |
| Z C · Space | Spin the tree, or pause. |
| F X | Loosen or tighten the tree. |
| S · L | Change how much snow falls, or turn the lights on or off. |
| Fn+H | Show every key with its value. Esc closes the list. |

| Choice | Why |
| --- | --- |
| Its colours are its own, not the theme's. Only **Theme** and the text over the scene follow the theme. | The scene is artwork, like a photo. |
| A palette has the names of the two colours that you see most, such as Slate-Orange for `#56728B` and `#FF7E30`. A tree of one colour has the white of the snow for its second one. | The same colours were called Dusk here and Qubix in Firework, and Dusk was something else there. Now one name means the same in both, and says what you will see. |
| Holding a key goes on only for Z, C, F and X. | A held Enter would run through all colours and write the file each time, and a held Space would pause and go on in turn. |
| Nothing moves behind the list of keys. | Nobody sees the tree there, and the processor can sleep. |
| Its random numbers begin with the same one each time. | The tree looks the same whenever you open it. |
| Home shows it only where its program was built, and from Dec 10 to Jan 5. | A build without Rust leaves it out. Out of season it would take a place on Home for nothing. |
| The year is the current one, but until Jan 5 it is the one before. | On Jan 2 the tree still stands for the last Christmas. Without a date there is no year, as a wrong one is worse than none. |

What you choose is kept for the next time, except a pause. When it can't be saved, the notice about the change says `Not Saved`, and so does the title of the list of keys for as long as that is so.

### Firework

[Source](../../../apps/firework). It shows fireworks over a city by the water, as an automatic show and from a boat that you
steer. [Its README](../../../apps/firework/README.md) explains the code, which is written in Rust, how the show is made, the settings file, and how fast
it is.

| Key | What It Does |
| --- | --- |
| Space or Enter · 1 to 9 and 0 | Launch any pattern, or a certain one: Peony, Chrysanthemum, Willow, Ring, Palm, Crossette, Crackle, Strobe, Heart or Two Stages. |
| Z C · F X | Move the boat, or make the show livelier or calmer. |
| A · S | Turn the automatic show on or off, or pause. |
| P · M | Show the next colours, or turn the sound on or off. The colours are Slate-Orange, Red-Gold, Orange-Blue, Gold-White, Blue-White, Pink-White, Mint-White and Theme. |
| Fn+H | Show every key with its value, then the patterns. Esc closes the list. |

| Choice | Why |
| --- | --- |
| F and X, Fn+H and Esc work as in Christmas Tree, and Z and C move left and right. | Whoever knows one of the two knows the other. F gives more, and X gives less. |
| Space, Enter and the digits launch. In Christmas Tree they pause and change the colours. | To launch is what people come for, so it has the largest keys. The colours went to P, and the pause to S. |
| Its colours are its own, not the theme's. Only **Theme** and the texts over the scene, except the greeting, follow the theme. | The scene is artwork, like a photo. |
| The palettes are named after their two main colours, as in [Christmas Tree](#christmas-tree). A choice that was saved under an old name still counts. | Whoever knows the names of one app knows those of the other. |
| The palette Slate-Orange is the default. Of 100 rockets 75 are slate blue `#56728B`, orange `#FF7E30`, both in one, or stars of one with trails of the other. The rocket itself, the first flash and the last sparks have the colour too. Yours are the same. | These are the two colours of Qubix OS, in every theme. The others stay varied, so the sky doesn't get dull. |
| In Red-Gold 75 of 100 rockets are red, or red and gold. | The name says what you will see. The four other colours are far from these two, and with the same chance for all, less than half of the light in the sky was red or gold. |
| It is 75 and not just over half. | A row of five has one colour, and still most rockets of every few minutes must have the two colours. |
| Light that is too bright for the screen keeps its colour. | It used to end in white. With 65 of 100 rockets in the two colours, fewer than half of the lit pixels had one of them, and slate blue looked silver. |
| A fan has only small bursts. | Five large ones would look like one. |
| The stars of slate blue are a brighter step of the same hue, and their trails are the colour itself. | The blue alone is too dark for a star at night. |
| The boat with its lantern marks the launch place. | A mark that belongs to the picture needs no explanation. |
| The greeting names the coming year only in December. | In any other month people would think that the date is wrong. |
| The countdown shows only when the clock agrees with the status about the minute. | A wrong countdown is worse than none. |
| The grand finale comes at midnight even with the automatic show off. If the app was paused or behind another one, it comes later. | It happens once a year, and nobody should miss it because of a setting. |
| The sound is off at first, and soft. | The show starts by itself, so nobody has asked for a sound yet. |
| A launch ends a pause and closes the list of keys, but only with a new press. | Otherwise the rocket would rise unseen. A key that is still held must not undo the pause that you have just made. |
| A pause, the list of keys and another app in front stop all ticks. An empty sky has ten frames a second instead of thirty. | The processor can sleep. |

What you choose is kept for the next time, except a pause and the place of the boat. When it can't be saved, the notice about the
change says `Not Saved`, and so does the title of the list of keys for as long as that is so.

## Tested

- **Headless,** without a screen, all of them are tested: whole games by simple players, thousands of random keys, saved files, and in Road Fighter a way through all traffic. The Catalogue's tests are in [its template](../3-system/17-app-templates.md).
- **The arcade games** ran on the device without its screen and without sound, with a fixed row of keys for 20 seconds each (Dec 29, 2026). They used nothing in a pause, and their memory stayed at about 3.5 MB. Snake used 27% in the same run, as more keys were pressed than in the table below. The tests of their rules passed there on the same day. Nobody has played them there or heard their sounds yet. All five have got new rules since then. The tests of these passed on the device too, and each program ran there for some seconds with a few keys. After the changes to what the arcade games, Christmas Tree and Firework show and to how they read files, their tests and short runs passed there once more. With the list of keys open, Christmas Tree used no time of the processor for 3 seconds. The numbers of the arcade games are from before:

| App | One Core | App | One Core |
| --- | --- | --- | --- |
| Apex, the Rally of Then | 29% | Gridlock | 33% |
| Brickfall | 17% | Overclock | 33% |
| Starwave | 27% | | |

- **The new Apex** ran there the same way for 10 seconds at a time (Jan 1, 2027). It takes 26% of one core on Royal Park and 27% in the city with eight F1 cars, which is about 8 ms for a picture. On the computer a driver with two keys finishes every track in every class, and the rivals get faster with each skill. Nobody has driven it with their thumbs yet.
- **The guides, the menu of the pause and the keys** (Jan 1, 2027) were tested headless, in both themes: with no key at all, with the right ones, and with random ones. They didn't run on the device's screen.

- **On the device** Snake, Tank Battle, Road Fighter, Christmas Tree and Firework ran without its screen and without sound (Dec 27, 2026). These games draw every 33 ms, and Christmas Tree every 16 ms. What a key does was in the frame buffer after 9 to 17 ms. The way to the
  display comes on top, and nobody has measured that. A game takes up to a quarter of one of the four processor cores, and nothing in a pause:

| App | One Core | App | One Core |
| --- | --- | --- | --- |
| Firework | 24% | Road Fighter | 22% |
| Snake | 15% | Tank Battle | 15% |
| Christmas Tree | 41% | | |

- **The sounds** were measured on the device through an output without a speaker (Dec 27, 2026). From the key to the first sample there it takes about 60 ms, also right after another sound and with three busy processor cores.
  The first sound after a long silence takes about 170 ms, as the player starts then. While the player waits it takes about 1% of a core. The way to the speaker comes on top.
- **Not tried yet:** Nobody has judged by ear whether the sounds fit the picture after this. Christmas Tree was opened there on Dec 21, 2026.

**Next:** [Tank Battle for Two](24-tank-battle-for-two.md) · **Back:** [The Design of the Apps](README.md)
