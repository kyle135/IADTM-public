# Charon

Author: Kyle D. Gilsdorf

The first game for [Greek](../../README.md): an absurd top-down shooter after the end of the world. The makers of medicine ended it, and he wakes up in
their hospital. It is a draft. Level 1, Asclepius Hospital, the river after it and level 2, the road, can be played on the ZedBoard with a USB controller.

**The design,** with its characters, points, rules and what is open: [doc/CHARON.md](doc/CHARON.md). **The story:** [doc/STORY.md](doc/STORY.md); it gives away the end.

All commands are run in Greek's folder, `iadtm_ip/units/consoles/greek`.

| File | What it is |
| --- | --- |
| `charon.c` | The game |
| `charon_ride.h` | The rides in the lift, in 3D |
| `charon_ferry.h` | The crossings of the Styx, in the morning: he rows |
| `charon_styx.h` | The tunnel that the second crossing was, in 3D; no longer part of the game |
| `charon_waders.h` | Who and what is in the river, and shooting from the boat |
| `charon_road.h` | Level 2, the road: who comes, bystanders, houses, bridge and rain |
| `charon_measure.h`, `charon_measure.py` | The measuring version, `make measure`: a tour through six of the fullest places, and along the road's houses, that writes down what both engines count and how long the SH-2 works for a picture, with the 3D and without it, with the SH-2 at work and at rest; and what it says. After the tour it is the game, and goes on counting |
| `charon_backdrop.h` | What is behind the road, in 3D: the first house, the gap beside it, the train, the city |
| `salesman.c` | The hero on show, from all sides |
| `../greek_pill.h` | The pills on the title, in 3D; `sw/pill` shows them too |
| `charon_host.c` | The same on a PC: its rules checked, long runs, and what `greek_game_tb` compares with |
| `charon_sound_host.c` | The recordings' sound on a PC |
| `art/charon_finds.py`, `art/pictures/finds` | The drugs, the weapons and the apron of lead that lie about, drawn with the furniture's tools |
| `art/charon_furniture.py`, `charon_signs.py`, `art/pictures` | The hospital's furniture and signs: how they are drawn, and the pictures, which the build only reads. `art/pictures/labs` is for a later level |
| `art/charon_game_image.py`, `charon_game_show.py` | Everything drawn in advance, and the map; a list of sprites as a picture |
| `art/charon_voice.py`, `art/voice` | What the loudspeakers say: the words, the recordings, and how they are made |
| `art/charon_metal.py` | The title's music |
| `art/charon_hospital.py`, `charon_scene.py` | Level 1, and the fight in the street with the rules of both |
| `art/charon_ride.py` | The rides: the hospital's front, the burning city, the lift, as textures and tables of flat shapes |
| `art/charon_road.py`, `charon_street.py` | The road: its layout, and the materials it is made of |
| `art/charon_backdrop.py` | What is behind the road: its textures, and its shapes as a table |
| `art/charon_dawn.py`, `art/charon_river2.py` | What stands in the water on the first two crossings, for the triangle engine |
| `art/charon_river_image.py`, `art/pictures/river/` | The crossings' pictures, in the 255 colours they share |
| `art/charon_styx.py` | The river: its tunnel, water and pipes as a table, and pictures of it on a PC |
| `art/charon_people.py`, `charon_cars.py`, `charon_drops.py`, `charon_art.py` | Characters, vehicles, weapons and upgrades, scenery |
| `art/charon_salesman.py`, `charon_salesman_image.py` | The hero: drawn for the game, a sheet and a film of him, and what `salesman.c` needs |
| `art/charon_sound.py` | Instruments, the tune, effects and voices |
| `art/charon_scene_image.py` | Packs a recording for the DDR |

## Playing it

`make game` makes both levels to be **played**: `sw/charon/charon.c`, a program that runs from the DDR. The boot ROM (`greek_scene.c`) starts it when
it finds one there instead of a recording. `sw/charon/art/charon_game_image.py` draws every pose of everyone in advance and writes down the
map. The same C runs on a PC (`sw/charon/charon_host.c`), where `make game_soak` tries the rules and plays for a long time; `greek_game_tb` checks that the SH-2
makes the same pictures and the same sound, dot for dot. [CHARON.md](doc/CHARON.md#playing-it) says which rules are in it.

## The salesman on show

`make salesman` makes `build/salesman/salesman.bin`, a program of its own for the DDR: the hero that the author approved, large, and beside that as the game's
camera sees him. It begins with a show of all he does in each of his clothes. Any button ends that; Start, or 20 seconds without the pad, begins it again.

| Button | |
| --- | --- |
| Left, Right | Turn him; held, he goes on turning |
| Up, Down | Closer, and back |
| B, A, X | He stands, walks, runs |
| Y | Finger guns, and "ASK YOUR DOCTOR"; left standing for five seconds he does it by himself |
| L, R | He reads his bill; he is armed |
| Select | His shirt, the torn shirt, the gown |

All 1,392 moments are drawn in advance for both cameras, 46.7 MB. The closer view is the same picture with each dot twice as wide and high.

## Smooth sprites

The sprite engine smooths what it enlarges or turns: bits 22 and 23 of an image's third word say how (`look()` in `art/charon_game_image.py`, `SPR_LOOK` in `sw/greek.h`).

- People, furniture and effects are smooth, with a soft edge.
- Floors, walls and what else meets others of its kind are smooth and repeat their edge, so that no gap shows between them.
- Lettering stays sharp, as do things that carry it (`LETTERS` and `LETTERED`), rain and darkness. A new picture with letters has to be added there.

What is drawn at its own size looks the same either way.

To compare: Start holds the game, then Z (Select) changes between smooth and sharp. It begins smooth.

## The art and the recordings

16-colour pixel art, all of it our own. Before the game could be played, Greek showed it as recordings (`sw/greek_scene.c`):
a fight in the street, and all of level 1.

```bash
python3 sw/charon/art/charon_scene.py build/scene     # a fight that plays by itself: open scene.html
python3 sw/charon/art/charon_people.py build/people   # every character's movements, as GIFs
```

`charon_people.py`
poses eight characters as figures of rods and balls and draws them for eight directions; `charon_cars.py`
has the vehicles, `charon_drops.py` the weapons and upgrades; `charon_art.py` the scenery, fire and ground. The scene is a list of sprites for each
picture, of kinds that the sprite engine has: up to 152 at once, and a zoom of 1 to 1.5 for each picture,
which the engine does with its steps `A` and `D`. `charon_scene_image.py` packs it for the DDR, at 8 bits a texel:
3.1 MB with the recording. `make scene640` makes the same fight at 640 x 480 (7.6 MB): figures drawn anew at twice the size,
the rest doubled and smoothed. A line then has 3,200 clocks instead of 6,400, so some smoke and glow is left out where it is busiest. They need Python 3 with NumPy and Pillow.

`make level1` makes the first level, a hospital where the survivor wakes up: `charon_hospital.py` has its map and story, and the rules are
those of the street. It is a recording too: 33,740 pictures at 640 x 480, at most 200 sprites at once, in 41.9 million of the 67.1 million
bytes of Greek's DDR. The recording says where each sprite is in the world, and the SH-2 works out the zoom, the slant and what the screen's
edge leaves of it, as a game would. The packer stores each image once, an image and its mirror image once, and a run of sprites that was
there before only as a pointer to it. On a busy line it cuts away the lines of the floor that are all behind walls and doors, which changes no dot of the picture.

`charon_sound.py` makes all instruments and effects from arithmetic (2.8 MB as samples) and has the tune. Each picture says how much the
music is bent; the SH-2 plays the notes itself, once a picture.
