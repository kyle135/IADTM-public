# Greek's first game: a draft

A top-down shooter after the end of the world. The makers of medicine ended it: their drugs made the
ghouls, and their employees are still at work. It has no name yet. All numbers here are a **proposal**, except
that the laboratory is the big prize; they are in `sw/art/greek_scene.py` and `greek_drops.py`, which play by these rules.

## The makers

All are invented, with names from Greek. Their marks are on barrels, crates and vehicles. A look on the web (2026-12-30)
found real companies called Styx and Pyros, and Nyx is a brand of make-up, so those names were dropped; it is no
trademark search.

| Name | Greek for | Mark | Where |
| --- | --- | --- | --- |
| Ate | Ruin | A fire | Red barrels, which explode |
| Ker | Violent death | A skull | Yellow barrels |
| Ara | A curse | An eye | Brown barrels |
| Lethe | Forgetting | A capsule, red and cream | Crates, the laboratory on wheels, employees in red |
| Lyssa | Rage, rabies | A mad dog | Crates, employees in teal |

## Points

| Who | Points | Shots | |
| --- | ---: | ---: | --- |
| Ghoul | 100 | 5 | Claws |
| Hound | 150 | 4 | Leaps |
| Scrapper | 200 | 7 | A pipe |
| Employee | 250 | 6 | White hazmat suit; shoots syringes, two at a time |
| Burner | 300 | 12 | Flame thrower; explodes |
| Brute | 2,000 | 52 | Smashes the ground |
| Rat | 25 | 1 | Comes in packs, out of a manhole |
| Hydra | 3,000 | 66 | Stays in its manhole; three heads that strike and spit, one less after each third |
| Government car, truck | 1,000, 1,500 | 34, 48 | |
| Ambulance | 500 | 30 | The recording leaves it alone |
| **Laboratory** | **10,000** | 110 | The big prize. At about half, four employees come out to save it |
| Crate | 25 | 3 | Its maker's drug is inside |
| A red barrel | 50 | 3 | And whoever stands beside it, at full points each |

- **Multiplier.** Kills that follow one another within 2.5 seconds are a chain. Every third kill of a chain raises
  the multiplier by one, up to x5; the bar below the score is the time that is left. It counts for the kill that raises it.
- **A hit ends the chain.** The survivor then blinks for a second and can't be hit.

## Weapons and upgrades

They fly out of whoever had them, lie there for 15 seconds, and blink before they go. A new weapon replaces the
one in hand; when it is empty, the rifle is back.

| Weapon | Shots | A shot each | Harm | Reach | From |
| --- | ---: | ---: | ---: | ---: | --- |
| Rifle | No end | 8 pictures | 1 | 190 dots | At the start |
| Scatter | 20 | 22 | 5 x 1 | 130 | Scrapper, 3 in 4 |
| Repeater | 110 | 4 | 1 | 190 | Employee, 1 in 3; government car |
| Flamer | 90 | 4 | 0.8, to all it goes through | 84 | Burner |
| Rocket | 8 | 42 | 10, and an explosion | 190 | Brute, government truck, laboratory |

The upgrades are the makers' own drugs, and what each does is what its name says:

| Upgrade | Lasts | What it does | From |
| --- | --- | --- | --- |
| Lyssa (rage) | 8 seconds | Shoots twice as fast | A Lyssa crate, the laboratory |
| Lethe (forgetting) | 6 seconds | Foes forget what they were at: slow, and no new attacks | A Lethe crate |
| Armour | One hit | Takes it, and the chain goes on | Ambulance, laboratory |

## Waves, sewers and the view

- **Waves.** Seven, and then the laboratory. The next begins when all of the one before are gone.
- **Sewers.** Two manholes: one for ghouls and rats, one for the Hydra. A cover rattles in green steam, flies off, and what is
  below climbs out.
- **The view goes closer when all foes that live are close**, to 1.25 or 1.5 times, and back out when all are gone or one is
  far away. The score doesn't zoom.

## Vehicles

An ambulance with the staff of Asclepius, a government car, a government truck, and the laboratory. The car
and the truck drive in and employees get out. All can be shot to wrecks.

## Open

Lives and health, extra lives, a bonus for a wave, high scores, whether vehicles can be driven, whether a drug has
a price, sound, the name.
