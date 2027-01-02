# Greek: Hardware

What Gates 1 to 3 have. The gates to come will change it: [GREEK_GATES.md](GREEK_GATES.md).

```text
 boot ROM --+
            |            APB             24-bit dots
 SH-2 ---- greek_bus -----+---- sprite_engine ------- greek_video --- RGB, syncs
            |            |        ^  |
            |            |        |  what is behind the sprites
            |            +---- triangle_engine
            |            |           |
            |            +---- sample_engine ----------------------- left, right
            |                        |    (this one and the triangle engine read the DDR only)
            +------- greek_ram ------+
            |                        |
            +------- greek_ddr ------+
             32 bits    |      64 bits, AXI read
                       DDR, AXI3
```

## Clocks

One clock of 100 MHz. The SH-2 has a clock enable every second clock (`CPU_DIV`), so it runs at
50 MHz. Until 2027-01-01 it was every third, 33.3 MHz: a word from the cache could go through the next
instruction's address in the same clock, which took 29.4 ns on the ZedBoard. Greek's SH-2 has
[`FAST`](../../../cpu/hit_sh2/README.md#parameters) set, which leaves that way out, and
lets it fetch its next instructions ahead from the cache: 4.3 to 5.0% fewer clocks a picture in four places of Charon.
It also multiplies without the SH7604's waits, and has two instructions of the SH-3, SHAD and
SHLD ([`DSHIFT`](../../../cpu/hit_sh2/README.md#parameters)): Charon is built with them, and so needs a
bitstream of CHANGELOG 9.79 or later (`make game SHIFTS=0` builds it without them).
It has no DMA controller (`DMAC` = 0): none of the programs here use it.
`greek_bus` has registers on both sides of the SH-2 that change only on enabled clocks, so all paths
from, to and inside it have two clocks; `syn/greek_fit.tcl` tells Vivado so.

## Address map

| Address (A26-A0) | Size | What | SH-2 clocks a word |
| --- | --- | --- | --- |
| H'0000000 | 16 KB | Boot ROM: vectors, code, constants | 3 |
| H'2000000 | 4 KB | The sprite engine's [registers](../../../graphics/sprite_engine/doc/SPRITE_ENGINE_SPEC.md#8-registers) | 3 |
| H'2001000 | 4 KB | The sample engine's [registers](../../../audio/sample_engine/README.md#registers) | 3 |
| H'2002000 | 4 bytes | The game pads, to be read only | 3 |
| H'2002004 | 4 bytes | Player 1's two sticks, to be read only | 3 |
| H'2010000 | 64 KB | The triangle engine's [registers](../../../graphics/triangle_engine/doc/TRIANGLE_ENGINE_SPEC.md#7-registers), corners from H'2018000 on | 3; longer while 16 triangles wait |
| H'3000000 | 128 KB | Work RAM: variables, stack, sprite lists, textures | 3 |
| H'4000000 | 64 MB | DDR, to H'7FFFFFF: textures, sounds, a scene | 10 to 20 |
| H'8000000 | 192 MB | DDR, to H'13FFFFFF, for the sprite engine only: textures. The SH-2 can't reach it | |

The clocks are for reading one word, without the cache.

- **A write to the work RAM or the DDR takes one clock.** The bus takes it and makes it while the SH-2
  goes on. It has room for one; whatever the SH-2 wants next from the bus waits until it is made. So everything
  happens in the SH-2's order, and what it wrote is in the memory before its next write reaches an engine's register.
- **A write of what the triangle engine is to draw takes one clock too:** everything from H'2010030 on, so triangles,
  textures, palette, backdrop, matrices, fog and corners.
- **A write to any other register is waited for,** or an interrupt that the SH-2 has just cleared would still be there.
  Of the triangle engine that is H'2010000 to H'201002F.
- **A line of the cache,** four words, takes four clocks from the work RAM or the ROM: the SH-2 takes 8 bytes at a time
  ([`PAIR`](../../../cpu/hit_sh2/README.md#parameters)). From the DDR it is one burst, so it takes about as long as one word and one clock more.

With H'20000000 added an access goes past the
SH-2's cache; registers need that. Anywhere else reads 0, ignores writes and sets `o_fault`, and so
do a write to the ROM, a register of an engine that isn't there, and a narrow write to the sample engine.

## Byte order

The SH-2 is big-endian and the engine little-endian. A **32-bit word is the same on both sides**, so
descriptors and textures written as whole words need no swapping, and the engine's specification can
be read as it stands. Data made of bytes differs: the byte that the SH-2 writes at address 0 is bits
31:24, which the engine takes as the fourth texel of an 8-bit texture. A tool that makes texture
files for Greek has to write words. This was the simplest choice for Gate 1 and can still change.

## DDR

`greek_ddr` takes the SH-2's words and lines and the engine's bursts to one AXI3 port of 64 bits. The engine sees
the DDR at the same H'4000000 as the SH-2; `DDR_BASE` says where they are on the port. The sprite engine
alone sees 192 MB more behind the SH-2's 64, so a game's pictures have 256 MB; whoever loads the game puts them there. The SH-2's
reads and the engine's have different IDs, so neither waits for the other's answer. A write of the SH-2
is over when the DDR has answered, so the engine reads what was written.

Lists stay in work RAM and textures come from DDR. The engine's bursts to the two are never out
together, since it expects them back in order.

The sample engine reads single beats of 64 bits, with a third ID. It goes first: 32 beats in 2,048 clocks is the most
that it asks for, and a voice at half the output's pitch needs one in eight periods.

The triangle engine reads rows of eight beats for its textures, with a fourth ID, up to eight on their way. The order is sound, sprites, triangles, SH-2. A sound or a texture outside the DDR
sets `o_fault`, LD2 on the ZedBoard.

The work RAM has its own copy of the SH-2's address register, `o_ram_adr` in `greek_bus`, since its block RAMs lie far apart.

## A program in the DDR

If the DDR begins with H'47524B50 ("GRKP"), the boot ROM jumps to the address in the word after it. The program brings its own stack, vectors (it sets VBR) and
variables: `sw/greek_game_crt0.S` and `sw/greek_game.ld`. What the linker script lists in `.fast` is loaded with the program and copied to the bottom of the work RAM at the start: for Charon 22 KB of the code and tables that wait most for the DDR for their size, by measure in 12 places. A line of the cache takes about 5 of the SH-2's clocks from there, and 23 from the DDR. About 10 KB of the work RAM stay free, of which the stack took about 1 KB at most in those places. A listed function that is renamed falls back to the DDR without a word from the linker. `sw/greek_game_bin.py` turns each word round for the little-endian DDR.

A signed division in such a program uses the SH-2's own divider (`___sdivsi3` in `sw/greek_game_crt0.S`), so an interrupt must not divide.

## Sound

One pair of samples every 2,048 clocks: 48,828 a second. `sw/greek_sound.h` runs once a picture and starts what is due.
Voices 0 to 10 play the tune and follow the picture's mood, 11 and 12 the drums, 13 his gun, 14 and 15 all other effects.
`sw/charon/art/charon_sound.py` describes the data.

## Game pads

One word at H'2002000, `PADS` in `sw/greek.h`: player 1 in bits 15:0, player 2 in 31:16, 1 for pressed. From bit 0: Up, Down, Left,
Right, B, A, Y, X, L, R, Select, Start; bit 15 says that the pad is there. The board makes the word from whatever it has and
synchronises it (`i_pads`). A write there sets `o_fault`.

One more at H'2002004, `STICKS`: player 1's two sticks as signed bytes, from bit 0 left X, left Y, right X, right Y; 0 is the middle, and
right and down are more. Bit 14 of `PADS` says that the console has this word; one without it reads 0 there and sets `o_fault`, so a program
looks at the bit first. On the ZedBoard the sticks come from a GameCube-style controller (`zedboard_usb_pad.sv`), whose left stick and cross both
give the four directions, and whose Z is Select. An Xbox-style one gives its buttons only.

`sw/charon/charon.c` is played with pad 1 ([CHARON.md](../sw/charon/doc/CHARON.md#playing-it)). `sw/greek_scene.c` works the recording with it: Start stops it and lets it go on, Left and Right go 10 seconds back and on,
L and R a minute, Select goes to the beginning.

## Memory shared with the engine

`greek_ram` has one port for each side, so neither waits for the other. The SH-2's cache writes
through, so what a program has written is in memory for the engine to read.

The C compiler is another matter: it leaves out writes that the program itself never reads. The demo
lost its whole first list that way. `show_list` in `sw/greek.h` tells the compiler that the engine
reads them; always use it to hand over a list.

## 3D behind the sprites

Switched on (`TE_CTRL`), the triangle engine's picture takes the place of the sprite engine's `BACKDROP`. A sprite is seen where its `PRI` is at least that of the triangle there,
so a triangle with a higher one is in front of it. Switched off, as after a reset, `BACKDROP` is there as before, so programs that don't know the engine need no change.

Both engines take over what is new when a picture ends. To keep them together a program waits for the sprite engine's interrupt, then hands over the next triangles and the next list
within that picture: `sw/pill/pill.c`. Its 542 corners and up to 588 triangles that are kept take it about 1,270,000 of 1,680,000 clocks (*simulation*). `sw/corridor/corridor.c` shows textures: tables and palette written once, shapes cut at the front of the view, and
sprites placed and scaled as if they stood in the picture; at most 519,000 clocks.

The triangle engine follows the display's own lines, also when the sprites have 240 lines, shown twice each.

## Interrupt

The sprite engine's `o_irq` comes at level 8, vector 68, the triangle engine's at level 6, vector 67. No program uses the second yet, and no bench tries it in Greek. A program answers it by clearing the engine's
`IRQ_STATUS`, and reads that register back before it returns.

## Raster

800 x 525 pixels of four clocks: 25.0 MHz where VGA has 25.175, so 59.5 pictures a second. Sync and
back porch come first in a line, which gives the engine 576 clocks from the start of a line to its
first dot. The engine draws a line while the one before it is shown, in 3,200 clocks.

With the engine's `CTRL` bit 1 a program has 240 lines, each shown twice, and the engine 6,400 clocks for
each. `greek` reads the bit as it is written and `greek_video` takes it over with the engine, at the
end of a picture. Dots of double width are the program's own doing, with `A` = H'8000.

`o_underflow` stays 1 once a dot was not there in time; `greek_tb` checks it.
