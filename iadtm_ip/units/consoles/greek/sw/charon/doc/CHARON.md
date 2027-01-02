# Charon: Greek's first game, a draft

A top-down shooter after the end of the world. The makers of medicine ended it: their drugs made the
ghouls, and their employees are still at work. Its name is **Charon** (the author, 2026-12-31), after the ferryman who takes nobody across without pay, like the
hospital with its bill. No search for others who use the name has been made. The story, with its end, is in [STORY.md](STORY.md). All numbers here are a **proposal**, except
that the laboratory is the big prize; they are in `sw/charon/art/charon_scene.py` and `charon_drops.py`, which play by these rules.

## The makers

All are invented, with names from Greek. Their marks are on barrels, crates and vehicles. A look on the web (2026-12-30)
found real companies called Styx and Pyros, and Nyx is a brand of make-up, so those names were dropped; it is no
trademark search.

| Name | Greek for | Mark | Where |
| --- | --- | --- | --- |
| Ate | Ruin | A fire | Red barrels, which explode; employees in orange suits |
| Ker | Violent death | A skull | Yellow barrels; employees in yellow suits |
| Ara | A curse | An eye | Brown barrels; employees in brown suits |
| Lethe | Forgetting | A capsule, red and cream | Crates, the laboratory on wheels, employees in white and red |
| Lyssa | Rage, rabies | A mad dog | Crates, employees in white and teal |

Each maker's people wear on their heads what the firm sells. In the game each does one thing to him:

| Of | What he looks like | What he does | How to live with him |
|---|---|---|---|
| Lethe | A capsule on his head, two bottles of gas on his back | Comes close and holds a mask to his face, very calmly. For three seconds it is dim and his feet drift | He has to come close |
| Lyssa | A dog's head. On his leash is a patient, on hands and knees | Lets go when he is near enough, and the patient jumps and bites | Shoot the man first: then the patient bites everybody else |
| Ate | He burns inside, and it shows through the cracks | Has no weapon. Comes slowly with his arms open; whoever he holds burns, 2 and then 2 more | He is slow |
| Ker | A skull under a hood | Blows cold out of a horn: he can't move or shoot for a second. Not again within four | Others freeze too, and break at the first hit |
| Ara | One large eye | Stands quite still while he looks at him, and is fast when he doesn't. The scalpel is behind his back | Look at him, and shoot |

## Points

| Who | Points | Shots | |
| --- | ---: | ---: | --- |
| Ghoul | 100 | 5 | Claws |
| Hound | 150 | 4 | Leaps |
| Rat | 25 | 1 | Fast, in packs; leaps at his ankles. In the kitchen, morgue, showers, burner room and cells |
| Scrapper | 200 | 7 | A pipe |
| Employee | 250 | 6 | Hazmat suit in the maker's colours; shoots syringes, two at a time |
| Burner | 300 | 12 | Flame thrower; explodes |
| Brute | 2,000 | 52 | Smashes the ground |
| Nurse | 150 | 5 | Turned like the ghouls, and faster; stabs with a syringe. Three women and a man |
| Patient | 100 | 5 | Turned as well, but slower: one has an arm in plaster, one a bedpan, and one is in plaster all over and shuffles |
| Doctor | 200 | 7 | The same, in a white coat: a woman with a dart gun that she uses from close by, and an old man with a reflex hammer that is too heavy for him |
| The Head Surgeon | 2,000 | 52 | The brute of level 1, with a round saw for a hand |
| Cook | 200 | 7 | One chops with a cleaver, the other hits with a ladle; round the soup |
| Suit | 250 | 6 | Marketing and the board of directors: a manager with a golf club, a woman with a laptop, a trainee with the sales chart |
| The Director | 2,000 | 52 | Level 1. A businessman the size of a wall, with the long blade of a paper cutter |
| Man in black | 500 | 9 | Black suit, sunglasses; in no hurry. The long one has a pistol, two shots at a time. The wide one hits with his briefcase and the woman stabs with her umbrella, so they have to come close |
| **The Head Nurse** | 5,000 | 120 | Grows to 3.4 times her size and stamps |
| Rat | 25 | 1 | Comes in packs, out of a manhole |
| Hydra | 3,000 | 66 | Stays in its manhole; three heads that strike and spit, one less after each third |
| Government car, truck | 1,000, 1,500 | 34, 48 | |
| Ambulance | 500 | 30 | The recording leaves it alone |
| **Laboratory** | **10,000** | 110 | The big prize. At about half, four employees come out to save it |
| Crate | 25 | 3 | Its maker's drug is inside |
| A red barrel | 50 | 3 | And whoever stands beside it, at full points each |

- **Multiplier.** Kills that follow one another within 2.5 seconds are a chain. Every third kill of a chain raises
  the multiplier by one, up to x5; the bar below the score is the time that is left. It counts for the kill that raises it.
- **A hit ends the chain.** The survivor then blinks for a moment and can't be hit.
- **Whoever is killed by another foe** brings nothing.

## Three hits

The first tears his coat, the second leaves him in a hospital gown, the third kills him. A new coat from a locker makes him whole.
That is the recording. In the game he is [the salesman](STORY.md#how-he-looks-approved-by-the-author-2026-12-31), and what tears is his Hawaiian shirt.
With each hit he falls apart into large pixels, which become small again within half a second.

## They fight each other

The men in black are here to clean up, the makers' people (in hazmat suits and business suits) to sell. Where they meet they shoot at each other,
and their shots hit whoever is in the way, red barrels too. Level 1 has four such meetings, where he lets them: "AFTER YOU".

## Dying: the hospital bill

There are no lives to count. When the survivor dies, the screen goes black, the waiting room music plays on, and Asclepius
types out a bill for what he really did:

| Item | Price |
|---|---|
| Resurrection, basic | 5,000, and twice as much each time after that |
| Bullets removed | 200 each |
| Bed, used | 750 |
| Waiting room music | 300 |
| Heads, popped | 50 each |
| Side effects, yours | 300 each |
| Lethe (you asked for it) | 400 each time he took it |

**The score is his money.** If he can pay, it goes down by the total and he wakes up in a bed near by, in a hospital gown, and
has to fetch his things. "Thank you for dying with us." In the recording this happens twice: in the basement, in a fight, and on floor three, when his gun jams.

If he can't pay, his insurance has been declined and the game is over. Agreed, and not built yet: an insurance card,
which is rare and covers one death, less a deductible.

## Weapons and upgrades

They fly out of whoever had them, lie there for 15 seconds, and blink before they go. A new weapon replaces the
one in hand; when it is empty, the rifle is back.

| Weapon | Shots | A shot each | Harm | Reach | From |
| --- | ---: | ---: | ---: | ---: | --- |
| Rifle | No end | 8 pictures | 1 | 190 dots | At the start |
| IV stand | No end | 30 | 2.5, to all in front | 26 | Level 1, beside his bed |
| Scatter | 20 | 22 | 5 x 1 | 130 | Scrapper, 3 in 4; man in black, 1 in 2 |
| Repeater | 110 | 4 | 1 | 190 | Employee, 1 in 3; government car |
| Flamer | 90 | 4 | 0.8, to all it goes through | 84 | Burner |
| **Second Opinion** | 24 | 14 | The head swells and bursts, and so do those near by | 150 | Doctor, 3 in 10; the pharmacy |
| Rocket | 8 | 42 | 10, and an explosion | 190 | Brute, government truck, laboratory |

The upgrades are the makers' own drugs, and what each does is what its name says:

| Upgrade | Lasts | What it does | From |
| --- | --- | --- | --- |
| Lyssa (rage) | 8 seconds | Shoots twice as fast, and in the game each shot counts twice; but his hands shake | A Lyssa crate, the laboratory |
| Lethe (forgetting) | 6 seconds | Foes forget what they were at: slow, and no new attacks. In the game also 4 of health; but he walks a third slower | A Lethe crate |
| Armour | One hit | Takes it, and the chain goes on | Ambulance, laboratory |

### Side effects

A drug helps, and when it has worn off it leaves one problem. The small print says so as he takes it. Each time that he has
taken that drug before makes it worse: 5 seconds at first, 80 pictures more each time, 9 seconds at most. Another dose takes it away, for now.

| Drug | Side effects may include | And so |
| --- | --- | --- |
| Lethe | Forgetting what a gun is | He holds a duck and says QUACK; the second time a boot, BANG; from the third on a bedpan, PEW PEW. Nothing comes out |
| Lyssa | A tail | It wags, and he runs up to whoever he sees. It is longer each time, up to the third |

What he suffers from is on the right above the drugs, with a red bar for the time that is left.

## Between two levels: the discharge

At the end of a level the hospital lets him go, with a form. **He keeps** his score, his debt (what the next death costs: it doubles
with each, and does not go back) and one weapon, the one in his hand, with the shots that are left in it. **The hospital keeps** all
else: the coat, so he begins the next level in the gown, armour, drugs and their side effects, and one kidney. The form is in the recording;
there is no second level yet that could take it over.

## Playing it

`make game`, `sw/charon/charon.c`. The cross walks. Y, B, A and X shoot to the left, down, right and up, two together at a slant, so he can walk one
way and shoot another. On a controller with two sticks the left one walks and the right one shoots to where it points, eight ways; it does
nothing on the title. Start holds the game, pays the bill and begins again.
**The title:** CHARON, with a coin for its O, "NOBODY CROSSES FOR FREE", and the salesman stands large in his canoe, smokes, and shoots with his fingers while a pill half of glass turns behind him, in 3D (`art/charon_title.py`: 72 pictures in their own colours, 3 ticks each). Under the boat it offers five places to begin:
THE HOSPITAL, THE RIVER STYX, THE ROAD, THE RIVER AGAIN and ONE OVERHEAD WAY. The cross moves the choice (left and right step through all five, so the board's BTNL and BTNR do too), and Start or any other button begins there. It
remembers what was played last. After 15 seconds without a button the game plays itself for a minute, as a demonstration, and then the title comes again, with the hospital chosen; a button in the demonstration
brings the title back at once. The title has music of its own, metal that is out of tune with two screams in it (`art/charon_metal.py`, a first version): a loop of 33 seconds on two voices, and the hospital's begins when it is left. Start can be held down for as long as one likes: the game doesn't go on hold by it. After 30 seconds without a button in the game the title comes back.

**The hospital bill** is the full one from above, typed line by line, for what happened since the last one. Start types all of it at once; Start again pays. In the game Lyssa counts as a side effect. If he can't pay,
the bill still comes, and his insurance is declined at its end. He wakes beside the nearest bed on that floor, in a room he has been in; if there is none, where he fell. A boss outlives the bill: before, one that
stood close by was gone, and the doors to the street would never have opened.

**The Ker:** with both bosses beaten, one lies in the doorway to the street. He has to take it: ONE PILL A LIFETIME, it gets dark, and he is on the river. *THE RIVER STYX on the title goes straight there, and so does Select.*

**The first crossing:** dawn, still water, lilies, and a ferry with a taxi's sign, OFF DUTY, which blinks on two posts over its front: three wheelchairs, a take-a-number post and one oar. Hold right, and he rows; let go, and he ends the stroke and the boat glides to a stop. Nothing attacks him, and nothing hurts
him. It takes about 35 seconds if he keeps at it. The river is beautiful the first time only: each later crossing finds it worse. Its pictures are seen by one camera, 2.45 m above the water and 10 m from the boat, so what is further off goes by more slowly (`charon_ferry.h`).

**What stands in the water there is in space,** drawn by the triangle engine at 640 x 480: round temples with a dome, gates of two columns and a beam, single columns, and near the end a rusty pipe that drips green, the first sign of what comes later (`art/charon_dawn.py` has the shapes, `charon_dawn.h` hands them over).
The largest temple is 26.5 m away and turns as he rows by. Haze and reflections are in the colours of the corners, since the camera only moves sideways. While it gets light and dark, `dawn_sky()` changes the engine's background lines and palette in step with the sprites' tint.
`greek_game_host <art.bin> dawn` looks at 225 pictures of it: nothing has to be cut, at most 1,017 triangles are handed over, and a line takes at most 2,366 of 3,200 clocks by the model. Played on the ZedBoard (reported by the author, 2027-01-01).

**The second crossing, after the road,** is the same river, and it is just starting to go wrong. ONE PILL A LIFETIME, says the Ker at the end of the road; THIS IS YOUR SECOND. *THE RIVER AGAIN on the title goes straight to it, and so does L.* He rows it himself, as the first time, and nothing attacks him.
The morning's light is a little stale. One pipe runs, in a thin green thread, and the water round it glows: a pool as flat as the river, which breathes, and rings run outward in it. A second pipe drives a small wheel, the temple has two cracks, and between the white columns stands the stump of the first one of brick in its scaffold.
One flower in five has wilted. `art/charon_river2.py` has the shapes, `art/charon_river_image.py` draws the glow and the wilted flowers, and the same code rows both rides. At most 824 triangles are handed over.

**Six crossings** lead from the pristine river to its end, each a small step worse, and the music goes from angelic to the title's (the author, 2027-01-01): 1 pristine; 2 one pipe and glowing water; 3 stale light, a broken dome, the first of the drowned; 4 half white columns, half brick, the first creatures; 5 the dark hall of brick; 6 the hall on fire. The first two are in the game.

**The tunnel,** no longer part of the game: until CHANGELOG 9.72 the crossing after the road went down a tunnel into the screen, in 3D, past what the five makers pour into the water. Its code and its checks are still there for what the later crossings can use (people who wade to the boat, barrels, fires on the water); only an option of the bench reaches it. What follows describes it.

| Button | On the river |
| --- | --- |
| Left, right | Steer |
| X (up) | Shoot ahead; with Y or A at a slant. It helps to aim, up to 15 m |
| Y, A | Shoot to the left and right: at who holds on to the boat |
| Start | Hold the game |

| In the water | What it does | Hits | Points |
| --- | --- | --- | --- |
| Nurse, patient | Wades to the boat, holds on, and strikes once for 2 | 3 | 150, 100 |
| Doctor | The same, and throws a needle for 1 at where the boat is going to be: steer | 4 | 200 |
| Crate | Takes 1 from who runs into it. Shot, two of three leave Lethe (health 4), a scatter gun or a repeater, to be steered over | 3 | 50 |

They come faster the further he is, and after 40 seconds sometimes three in a row. The Second Opinion works here too. If he dies, the hospital bill comes; paid, he is back in the boat where he fell.

**The fare:** 2,000 from his score, on a receipt: ONE CROSSING, LANTERN, SHARED, and LIFE JACKET, SOLD OUT. Without the money he crosses all the same, and it is on his next bill. The second crossing costs twice as much.

**The tunnel on fire.** THE STYX IS ON FIRE: the water glows,
fires burn on both banks, and between the makers' posters hangs the address where all five deliver, ONE OVERHEAD WAY. It takes 100 seconds. Those in the water are from the road:

| In the water | What it does | Hits | Points |
| --- | --- | --- | --- |
| Burning water | Takes 1 from who goes through it. Nothing puts it out: steer. Most of it lies where he was going | | |
| Barrel of Ate | Explodes when shot, or when it drifts into a fire, takes those within 2.5 m with it, and the water burns there for 7 seconds. Who runs into one pays 1, who is beside one that explodes 2 | 2 | 100 |
| Crate | As on the first crossing. One drifts along with each barrel | 3 | 50 |
| Scrapper | Quick; holds on and strikes once for 2 | 4 | 200 |
| Soldier | Shoots two bullets, 1 each, to where the boat is going to be | 4 | 250 |
| Tainted | Waits under the water, where nothing hits it, and comes up 11 m before the camera | 3 | 100 |
| Burner | Slow. Where he goes under, the water burns | 6 | 500 |

After 42 seconds THE LANTERN IS NEEDED ELSEWHERE, for 13 seconds: then only what burns gives light. The Second Opinion does nothing special here, for it is only for the hospital's staff. Played by a program that aims and
steers, 24 crossings cost 2 to 14 of his 12 health (Lethe gives some back); in 60 it fell in 2; one that does nothing falls twice and can't pay.

**The second fare:** 4,000: ONE CROSSING, RETURN CUSTOMER FEE, LANTERN, PART TIME, and LIFE JACKET, FLAMMABLE. After it comes LEVEL 2 CLEAR, and then ONE OVERHEAD WAY.

**The loudspeakers** say how the end of the world is coming along: [STORY.md](STORY.md#the-loudspeakers).


**What he carries** is shown by small pictures: at the bottom right the drugs that work and the apron of lead, at the top right what opens something: the Head Surgeon's card (the bridge), the Director's permit (the exit) and the Ker (the river). A new one blinks for a moment.

**Health:** the bar at the top left, 12 points; it replaces the recording's three hits. A blow takes 2, a bullet or needle 1, a boss 5, an explosion 4. His clothes show it once he has his suit: whole, torn from 8 down, the
hospital gown from 4 down. The other rules are those on this page. All four floors are open.

**The salesman** has something to say. When he has stood for five seconds with nobody near he turns to us and shoots finger guns, right, left and both: "ASK YOUR
DOCTOR". He also says it with every twelfth whom he kills. 
**His clothes** tell how far he has come. He wakes up in the hospital's gown and keeps it on through the hospital. The Director on the third floor has his leisure suit: beaten, he leaves it on its hanger, and it stays there until it is taken.
It gives back all of his health ("MY SUIT"). From then on hits tear it. Who begins on the Styx, the road or level 3 has it on.

He is drawn anew like the staff below, with the title's figure (`art/charon_hero.py`): 16 directions, legs and upper body apart, so that he can walk one way and shoot another, and each of the five weapons in his hands. His yellow shirt and shorts can
be drawn too (`WEAR`), and no level uses them yet.

## The dark basement

A new game begins in an old patient's room in the basement, tidy, because nothing has found it yet. An empty bed stands in front of the door. It has wheels: he walks against it and it rolls aside, to where he walks, or, pushed
from behind, away from him. Until then the door stays shut, so nobody comes in.

There is almost no light down there. All of the basement is only seen in a pool of light round him, 480 dots wide, and nothing beyond it is drawn at all, which makes these the cheapest pictures of the hospital. What gives
light shines through the dark: shots, and the eyes of those who are awake. Fewer wait in the rooms than upstairs, and in the corridor there is never more than one or two. From there the lift goes up to the first floor.
The demonstration begins in another place each time: the basement, the first floor, the walkway, the first crossing, the road, the second crossing, level 3, and then from the basement again. Each lasts a minute, or less if it gets to the end of its level.

**Lifts only go up, stairs only go down,** one floor at a time:

| Floor | Lift | Stairs |
| --- | --- | --- |
| Three, in the other building | Out of order | Closed: DISCHARGE: WHERE YOU CAME IN. Once the Director is beaten, he goes back over the walkway to the second floor, and its stairs lead to the reception then |
| Two | Out of order: it brings him here and breaks | Down to one |
| One | Up to two | Down to the basement |
| Basement | Up to one | Out of order |

He walks into a lift and its doors close over the whole screen. Then we see it **from outside, in 3D**: a small glass lift on the hospital's front, with him in it as he is, his coat and his weapon, and
beyond the corner the burning city. The basement's lift starts in a pit in the street, so the city only comes into view as he rises out of it. "THIS RIDE IS BROUGHT TO YOU BY": Lethe on the pit's wall
(FORGET IT), and on boards in the city Ker (NO REFUNDS) and Lyssa (GOOD BOY). It takes five seconds, or two with a fire button held. Nobody else moves meanwhile, his drugs don't run out, and the music is loudest here.
The door on the next floor opens, he goes in, and in the hospital he walks out of the lift by himself. Neither lift nor stairs take him on before he has walked away from them.

**Bathrooms,** in the game but not in the recording: Number One and Number Two by the reception, Not Soup beside the canteen, the Throne beside the donors' room,
and toilets in the showers in the basement, where there is no singing. Something flushes when he first comes in.

Whoever waits in a
room comes when its door opens, and the corridors don't stay quiet for long. When the Head Surgeon and the Director are beaten, the doors to the street open, in the reception.

**The Second Opinion** is in it, with the bursting heads: one lies in the pharmacy on floor one until he takes it, and a doctor leaves one behind 3 times in 10. It works on
everyone but the hounds, the rats and the two bosses, who only take 2 from it. In a big crowd the heads swell less, so that the sprite engine can still draw every line in time.

**The X-ray room** on floor three works while he is in it, 66 pictures of 110: whoever is there is bones. **Explosions** throw things at the screen.

**Light and shadows.** Shots, explosions, the burning truck on the road and whoever burns light the floor, and tint who and what stands near. It is one soft picture, `E_GLOW`, drawn as added light in
any size and colour; six such lights at most (`glows_are()`). Shadows have soft edges, and near a light they get longer and fall away from it. These pictures have no palette but 256 steps of opacity
(`even()` in `charon_game_image.py`). Large soft sprites take much of a line's time, so the light on the floor comes last and gets smaller where a line is full (`LIGHT_MOST`).
After an explosion a **wave** goes up and down the picture from it for 24 pictures: lines go up to seven dots to the side, by the same line table that sways the building on Lethe. What is written on the
screen stays still, and so do the houses behind the road, which are the triangle engine's.

**Voices.** Whoever is near is heard: patients and nurses moan, those in hazmat suits talk through a mask, suits mumble, men in black have a radio, hounds growl, rats squeak, the bosses roar.
Most cry out when they are hit or killed. Two effects at a time at most, besides his guns; idle talk never cuts anything off.

**Not in it yet,** only in the recording: waking up and fetching his things, the pole, the flamer, side effects,
the stretching of the drug trips (there are their colours, and Lethe's swaying), large pixels when he is hit, the Head Nurse,
the insurance card, and the discharge form.

## How the figures are drawn

The author's words of 2026-12-31: a darker tone for all characters, since everyone was too shiny. So all of them, him included, have
the same darker colours (`tone()` in `art/charon_people.py`): each loses a little of its colour, and the lighter a shade is, the more it
loses. The light on them is matte: no gleam on skin, hardly any on metal, hardly any bright edge (`LIT`, `SHINE` and `RIM`). What
shines by itself, eyes, needles, visors and fire, keeps nearly all of its light. Rooms and vehicles are as they were.

The staff of the hospital are drawn as finely as he and those of the road: faces, hands, folds, collars and badges, blood on the
clothes, the Surgeon's saw and stitches, the hound's ribs.

**The staff, the patients, the cooks and the men in black are drawn anew,** in the way of the salesman on the title: fourteen people, each a body of smooth
shapes that a small program (`art/charon_figure.c`) looks at from all sides. They turn through 16 directions, and a step or a blow has 24 pictures, twice as many as before in both.
9 directions are drawn, the other 7 are those turned round. The rules still go by eight directions; where he looks (`face`) is for the pictures only, and turns by at most 5 of 256 a picture.

Each has three deaths of 40 pictures, 2.6 seconds: one to be afraid of, a silly one, which comes one time in five, and one without his head, after the Second Opinion.
The first two are drawn in 8 directions, the third from the front.

| File in `art/` | What it has |
| --- | --- |
| `charon_staff.py` | Their bodies, clothes and weapons |
| `charon_hero.py` | The salesman in the game: legs, upper bodies with each weapon, finger guns, and how he falls |
| `charon_goods.py` | What can be shot: the carton of Lethe, the case of Lyssa, the drum of Ate |
| `charon_vehicles.py` | What stands on the road: ambulance, van, army truck, taxi, and the burnt one |
| `charon_title.py` | The salesman on the title, his canoe and his smoke |
| `charon_staff_moves.py` | How they stand, walk and strike |
| `charon_staff_dies.py` | How they die: a few poses each, and when they are reached |
| `charon_cast.py` | Which pictures the game gets; when a blow lands; how long a stride is |

Drawing them takes some minutes, once, and is kept in `build/game/cast.pickle` until something changes that they are drawn with.
Their pictures are above H'8000000, where only the sprite engine reads, so the bitstream needs FEAT-118 (CHANGELOG 9.42).
The hound and the rats have two deaths each, for they have no head that swells (`art/charon_beasts.py`).
The two bosses have two deaths each as well. Only the people of the road are still the older drawings.

## Level 2: the road

From the far bank he comes out on a street in the rain (`charon_road.h`). *THE ROAD on the title goes straight there, and so does R.* It is the beginning of the end: some places are
open and lit, some are shut, one house burns. Behind the roofs trains pass, some with fire in their windows. A bridge crosses the street, and is seen through
while somebody is under it. He keeps his score, his debt and the gun in his hand. Level 2 is clear when he is at the far end and nobody is left; after
that come the second crossing and level 3.

**What is behind him is in space** (`charon_backdrop.h`, shapes from `art/charon_backdrop.py`), drawn by the triangle engine at 640 x 480 while the fight stays 2D: the six houses with
their roofs and sides, the gaps between them, the yard under the bridge and the bridge's way to the railway, and along the whole street the train and the city. The roof of the house on fire has
fallen in, and flames stand in it. The camera goes along with the 2D one. At the depth of the fronts a dot of the triangle engine is a dot of the sprites, so a front stands on the pavement as its
picture did, and what is farther moves less. Lightning and the drugs tint the palette. On Lethe the houses sway as the pavement does where they stand on it, all lines by the same number of dots.
The SH-2 hands over only what can be seen from where the camera is, at most 498 of 998 triangles: `BEHIND_SEEN` and `BEHIND_RUN`, made with the shapes, list it for every 32 dots of the street.
`greek_game_host art.bin behind` looks at it from 3,150 places of the camera: nothing has to be cut, no triangle that is seen is missing, and a line takes at most 2,516 of 3,200 clocks (*model*).
In the engine's RTL the 30 dearest of 10,000 views take at most 1,911 clocks a line if the memory answers after 30 clocks, and 2,310 after 60 (*measured* in simulation). Hidden dots still cost something, so the nearest row of the city is cut into layers, and those that the railway hides are left out.

| Who | What he does | Points |
| --- | --- | --- |
| A soldier, some in gas masks | Shoots, with the men in black's rules: "CURFEW" | 250 |
| A scrapper, with a pipe | Strikes: "MINE" | 200 |
| A burner | Flames for all in front of him, also for bystanders. Shot, he explodes | 500 |
| One of the tainted | As an inmate, but green inside | 100 |
| Lethe's, Lyssa's, Ker's and Ara's people | As in the hospital. Ate's aren't there | 250 |
| A bystander | Runs from everybody, crouches, or is on fire already. Everybody else attacks them too | 0 |

Each side fights the others. If **he** kills a bystander it says "NOT COVERED", his row of kills is over, and the bill has a line more: BYSTANDERS, YOURS, 500 each.
They come in twelve waves, from the right, the left or both, the further he goes; if he stays where he is, the next one comes after seven seconds of quiet.

**The boss: the laboratory on wheels** (`charon_lab.h`, drawn by `art/charon_lab.py`). When the last wave is gone it drives in from the right, over whoever is there:
THE LAB MAKES HOUSE CALLS. It is an old truck with a plough, three tanks of glass, and a container for their people; a solid body like the other vehicles. FREE SAMPLES is written on it,
and, small, the makers' one address. In its tanks float somebody, somebody who isn't from here, and a suit with nobody in it; when it is nearly done, the one in the middle opens its eyes wide. Its bar is at the top right. It takes 170 hits:

1. It stands, and the gun on its roof follows him and shoots three needles at a time.
2. THIS VEHICLE IS REVERSING: it beeps, goes back, and into his lane. Then it sounds its horn, its headlights flash, and it rams as far as he is. That takes 5; it throws
   him aside, so one charge hits him once. Scrappers, soldiers and crates in its way are gone. Two charges, then it stands again.
3. Below 115 it smokes, and shoots five and two. Below 55 its back door opens, SAVE THE SAMPLES: one employee each of Lyssa, Lethe, Ker and Ara comes out. It shoots five and four, and its horn is shorter.
4. It blows up, 5,000 points, and leaves a rocket launcher, armour and a Lyssa. Its business plan is read out: THE OUTBREAK IS ON SCHEDULE. AND UNDER BUDGET. PAGE 9: THE OTHER PLANETS.

A barrel that explodes beside it takes 18. When it is gone, and everybody else, a Ker lies at the end of the road. `greek_game_host art.bin boss 24` has the demonstration fight it 24 times: 23 won, about half a minute each.

## Level 3: One Overhead Way

The address where all five makers deliver (`charon_works.h`, drawn by `art/charon_works.py`): one building for all of them. *ONE OVERHEAD WAY on the title goes straight there.* So far there is its ground floor, in one
long hall. He keeps his gun and its shots, his score and his debt.

**The dock.** The boat leaves him where the trucks unload. Business people, men in black and the staff of Lethe and Lyssa come in seven shifts, as the road's waves do. With the fourth comes STOP THE LINE.

**The line.** Five machines stand along the wall, one for each maker, in the order of the loop in [STORY.md](STORY.md): what one puts into people is the next one's illness. Two belts run past them. The upper one goes to the right
with the bottles, the lower one to the left with deliveries, and whatever stands or lies on a belt goes along: he, they, the dead and what they drop. Deliveries that were shot come again.

- A machine that runs sends out people of its maker when he is near. Ara's makes none: she has others watch.
- A machine stops after 26 hits of a rifle, 500 points. Lights at the top right show which ones still run. Out of Lethe's and Ker's comes one of the inmates.
- With all five stopped the belts slow down and stand still, THE LINE HAS STOPPED, and a last shift comes: four business people and a man in black.
- When nobody is left THE LIFT IS HERE. He gets in: FLOORS ONE AND TWO CLEAR, 5,000 points, THE OWNERS ARE ON SIX, and for now the game begins again. The floors above, with marketing first, aren't there yet.

`greek_game_host art.bin works 12` lets the demonstration play it twelve times, each on one life. It got through in 2 of 12, and in most of the others it stopped three or four machines.
How hard it is for a person is open.

## Level 1: Asclepius Hospital

The survivor wakes up in a hospital that has turned. It has four floors with 41 rooms (45 in the game, with its bathrooms), corridors, lifts and stairs, each floor larger than the screen, with walls that
hide what is behind them and doors that open. `sw/charon/art/charon_hospital.py` has the map and the story. So far it is a **recording** of 9
minutes 22 seconds, like the street; what can be played is above.

Who is where: scrappers belong to the levels outside, and the ghouls are kept for later, so neither is in the hospital.

**Floor one**

1. **The ward.** He sleeps, looks about, sits up, swings his legs over the edge and holds his head. The city burns outside the window. Then he takes the IV stand as a weapon. A patient and a nurse come at him.
2. **The staff's lockers.** His coat and his rifle are there. Then the alarm goes off.
3. **The corridor.** Nurses and doctors stream out of the lift, more of them down the stairs, then out of the lounge and the morgue.
4. **The pharmacy.** A Lethe and a Lyssa crate, and rats. Get a Second Opinion.
5. **The operating theatre.** The Head Surgeon comes out, with staff behind him; he drops the rocket launcher.
6. **Reception.** The exit is locked down because of the outbreak. He needs a key card.

**The basement,** by lift; Lethe brings him the ride

7. The makers try their medicines here: hounds out of the kennel, patients out of the trial ward and the showers,
   burners, the laboratory with its oxygen and its refrigerators of blood, somebody asleep on a table, employees out of the store, who meet the men in black ("Whose basement is this"), the board of directors.
8. **The vault.** Patient Zero is two Head Surgeons. Behind them is the key card. It is valid on floor three only.
9. The lift is out of order now. He takes the stairs.

**Floor two**

10. An audit: the men in black again. **Billing.** Your bill is ready. **The waiting room.** Now serving everybody.
11. **The nursery.** Please do not wake them. Eight cribs, made up and empty, and a mobile of pills that turns above each. Nobody. Nothing jumps out.
    **The canteen.** Soup of the day is you: the cooks, round a pot that so far has only soup in it. Then rats. This lift works, to his surprise; Lyssa brings him the ride.

**Floor three**

12. **Quiet rooms,** which aren't. **The X-ray room:** hold your breath. While the X-ray is on, whoever is in the room is bones. In
    him is a duck, so that is where it went; in a man in black is a smaller man in black. **Marketing,** where the men in black attempt a hostile takeover. **The donors' lounge,** with refrigerators full of what they gave.
13. **The Director** has the best view of the burning city. Something large goes up there. The key card is
    good for the exit now: parking validated.
14. This lift is out of order as well. Five men in black step out of it all the same: this never happened. His rifle jams,
    and they kill him. Nothing to see here.
15. **The bill,** and then a bed in the quiet rooms. "Again?" He finds his things in the locker, and the men in black find him.
    This never happened either. He takes the stairs, all the way down.

**Floor one again**

16. Reception. Visiting hours are over; then the Head Nurse is on duty.
17. **Out.** The discharge form, and then outside in the gown. Breezy. An ambulance waits there.

A room is dark until he comes in or something comes out of it.

## Sound

The hospital has waiting room music, "Someone Will Be With You Shortly", a bossa nova that begins again every minute and
doesn't care what goes on. It is loudest in the lift. From the alarm on it falls apart, a little more on each floor: notes
are out of tune or missing. On Lethe it sags and wobbles, on Lyssa it is faster and higher and the drums take over.

Effects: his weapons, explosions, syringes and pistols, groans, hounds, the Head Surgeon's and the Head Nurse's feet, a swelling head and its POP,
PFFT, the voices of his enemies (in the game), a find, a hit, the lift's ding, and the clank of one that is out of order. All are made from arithmetic, like the instruments; no recordings.

## Windows

Rooms at the back of the first, second and third floor have windows. The wall's image has holes there; behind it is one strip of
burning city, 512 units wide, that moves by half as much as the wall does, so it looks far away. Its fires flicker with added light, and the same light
lies on the floor below each window. `WINDOWS` in `charon_hospital.py` says where they are, `city()` draws the strip.

## Heads and the Head Nurse

- **Heads.** Only the Second Opinion does this, a pump on an oxygen bottle: the head swells for about a second, wobbles and goes POP, and the heads
  of those beside it swell as well. Then the rest falls. It scores like any other.
- **The Head Nurse** comes as an ordinary nurse, "TIME FOR YOUR SHOT", and grows in seven jerks that shake the view. She says HOLD STILL,
  SMALL PINCH, NEXT PATIENT and ALL BETTER. When she is done for, the air goes out of her: PFFT, round the room, until she is tiny. OW.

The sprite engine does this too: each sprite can have steps `A` and `D` of its own, so one small image is shown at any size.

## Things that fly at the screen

Explosions throw things towards the glass: a boot, a duck, a syringe, a capsule, a bedpan, a head. They tumble and grow until they hit it, leave a crack,
and slide down.

In the game the sprite engine also turns them, a little in each picture, between the eight poses that are drawn. A crate's splinters and the rags of his coat turn as well.
What is turned is stored in blocks (`TURNS` in `charon_game_image.py`), since the engine would wait too long for texels in rows.

## Furniture and signs

In the game all furniture of the hospital and all its signs are pictures of their own, in `art/pictures`, as large as the drawings of the recording and in the same places. `art/charon_furniture.py` makes them: solid things with rounded
edges, lit from the upper left, out of materials that are worn: rust where the paint has chipped, folds, cracks, grime, blood. `art/charon_signs.py` prints the signs, each maker in a style of its own, and ages them.
Most are made of more colours than a set of the palette has, so they have none: 32,768 colours, two bytes a texel. The palette's first set is then for floors, walls and effects alone.

A hospital has nobody in vats. Those who were there, and the pot with what is left of several people, are kept in `art/pictures/labs` for a level in a laboratory. In the hospital people lie on operating tables.

**The basement and the first floor are clean:** nothing has found them yet. The same scripts draw each thing there without rust, cracks and blood (`..._clean.png`), and on the walls are only the makers' advertisements and the
hospital's own advice: DRINK WATER (WE CHECKED IT ONCE), WALK MORE (RUN IF ASKED), SLEEP IS FREE (UNTIL NOON), ASK YOUR DOCTOR (THEN ASK ANOTHER). Warnings of the outbreak begin above. Only the reception, which
stands for the way out, is worn.

## The walkway

The hospital has two buildings. From the second floor a lit door, THE BRIDGE, leads out onto a walkway high above the street; the Head Surgeon has its key. At its other end is the third floor, and that building's stairs are closed: DISCHARGE: WHERE YOU CAME IN.
When the Director is beaten, the door he came in by leads back over the walkway (the author, 2027-01-01), and then the second floor's stairs go down to the reception and the street, which can't be reached from the first floor any more.

It is 1,600 dots long, about ten seconds. Nobody is on it, nothing is said and no joke is made: it is there to show how large the damage is. Glass and roof are whole where he comes out and mostly gone where he goes in. Clouds, rain, and a wind that blows against him, and with him on the way back; the
muzak is silent. On the way back a bell strikes once as the clock in the city reaches twelve. By then nearly all of the glass is gone, and there are two more holes in the floor and two more gaps in the railing. `charon_walkway.h` has its rules, `art/charon_walkway.py` makes its pictures, which have a set of the palette of their own in place of Ara's people.

**The city behind it is in space,** drawn by the triangle engine at 640 x 480 with haze in the distance (`art/charon_city.py` has the shapes, `charon_city.h` hands them over). What stands closest, 51 to 84 m away, turns the most as he walks by: towers at an angle, round ones with an open crown,
a steel frame that has burnt out, a water tank on legs, a clock tower. Few houses burn; in the others there is light in a window here and there. The clock says two minutes to twelve. One and a half seconds after he has come out, an airliner comes down burning right outside the windows, once.
On the way back the plane's wreck hangs in the steel frame, the clock's hands jump to twelve as the bell strikes, and its tower falls past the windows. The city shares the road's place in the work RAM, since the two are never there together.
`greek_game_host <art.bin> city` looks at 542 pictures of both crossings: nothing has to be cut, no dot is missing, and a line takes at most 2,843 of 3,200 clocks by the model. On the ZedBoard the way there runs with LD1 and LD2 off (reported by the author, 2027-01-01).

## To watch

WATCH on the title plays the whole game by itself, from the basement to the end of what there is of level 3, with the demonstration's pilot. He is hit but can't die. Any button leads back to the title. `greek_game_host <art.bin> watch <seed>` does the same on a PC and
says how long each part took.

## Advertising and warnings

The tone is absurd. The makers advertise on the walls, on old televisions in the rooms (never in a corridor), and in the lift; the warnings of
the outbreak are yellow and no help. All words are in `ADS` and `WARN` in `charon_hospital.py`; `hang()` puts them where there is free wall.

| Who | Says |
| --- | --- |
| Lethe | Forget why you came. Forget it: ask your doctor who you are. Lethe Kids, now with less childhood |
| Lyssa | Bite the day. Good boy: now for people. So angry, so productive |
| Ker | One pill a lifetime. No refunds: nobody has ever complained |
| Ate | Feel the burn, it is real. Hot flush: stand back from others |
| Ara | We see you get better. We know: you left the stove on |
| Warnings | New outbreak: please act surprised. Bitten: tell a nurse, then run. Wash hands, all of them. Keep calm, the screaming is routine. Quarantine: you are on the wrong side. Lockdown: thank you for staying forever. No days since the last outbreak |

## Drug trips

A drug changes the picture as long as it lasts, and not the score:

- **Lethe:** the colours drift, and the building sways and stretches like jelly. In the game too: each line of the screen goes up to six dots to the side, by the sprite engine's line table, and all in the building goes with it; it takes most of a second to begin and to stop. He says "I had a hat" and the like.
- **Lyssa:** all is red and beats like a heart. He growls.
- Both at once do both. Level 1 has five crates of each.

The sprite engine does it: a `TINT` for all sprites of a picture, another step for a dot and for a line, and `B`, which slants.

## Waves, sewers and the view

Waves and sewers are those of the street.


- **Waves.** Seven, and then the laboratory. The next begins when all of the one before are gone.
- **Sewers.** Two manholes: one for ghouls and rats, one for the Hydra. A cover rattles in green steam, flies off, and what is
  below climbs out.
- **The view goes closer when all foes that live are close**, to 1.25 or 1.5 times, and back out when all are gone or one is
  far away. The score doesn't zoom.

## Vehicles

On the road stand an ambulance with its doors open, a van of the government's with its aerials, an army truck, a taxi whose sign says OFF DUTY,
and a second ambulance, burnt out and still on fire. They are solid bodies drawn like the characters (`art/charon_vehicles.py`), in the way of
him, of everybody else and of bullets. The laboratory drives; it is the road's boss.

## Open

What comes after the second crossing, a bonus for a wave, high scores, whether vehicles can be driven.
