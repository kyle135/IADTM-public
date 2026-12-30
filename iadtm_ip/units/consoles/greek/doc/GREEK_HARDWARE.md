# Greek: Hardware

What Gate 1 has. The gates to come will change it: [GREEK_GATES.md](GREEK_GATES.md).

```text
 boot ROM --+
            |            APB             24-bit dots
 SH-2 ---- greek_bus ---------- sprite_engine ------- greek_video --- RGB, syncs
            |                        |
            +------- greek_ram ------+
             32 bits           64 bits, AXI read
```

## Clocks

One clock of 100 MHz. The SH-2 has a clock enable every third clock (`CPU_DIV`), so it runs at
33.3 MHz; with its cache it needs about 27 ns a clock in the XC7Z020, so 50 MHz is out of reach.
`greek_bus` has registers on both sides of the SH-2 that change only on enabled clocks, so all paths
from, to and inside it have three clocks; `syn/greek_fit.tcl` tells Vivado so.

## Address map

| Address (A26-A0) | Size | What | SH-2 clocks a word |
| --- | --- | --- | --- |
| H'0000000 | 16 KB | Boot ROM: vectors, code, constants | 3 |
| H'2000000 | 4 KB | The sprite engine's [registers](../../../graphics/sprite_engine/doc/SPRITE_ENGINE_SPEC.md#8-registers) | 3 |
| H'6000000 | 128 KB | Work RAM: variables, stack, sprite lists, textures | 3 |

The clocks are the bus's own, without the cache. With H'20000000 added an access goes past the
SH-2's cache; registers need that. Anywhere else reads 0, ignores writes and sets `o_fault`, and so
do a write to the ROM and an engine register past 0x70.

## Byte order

The SH-2 is big-endian and the engine little-endian. A **32-bit word is the same on both sides**, so
descriptors and textures written as whole words need no swapping, and the engine's specification can
be read as it stands. Data made of bytes differs: the byte that the SH-2 writes at address 0 is bits
31:24, which the engine takes as the fourth texel of an 8-bit texture. A tool that makes texture
files for Greek has to write words. This was the simplest choice for Gate 1 and can still change.

## Memory shared with the engine

`greek_ram` has one port for each side, so neither waits for the other. The SH-2's cache writes
through, so what a program has written is in memory for the engine to read.

The C compiler is another matter: it leaves out writes that the program itself never reads. The demo
lost its whole first list that way. `show_list` in `sw/greek.h` tells the compiler that the engine
reads them; always use it to hand over a list.

## Interrupt

The engine's `o_irq` comes at level 8, vector 68. A program answers it by clearing the engine's
`IRQ_STATUS`, and reads that register back before it returns.

## Raster

800 x 525 pixels of four clocks: 25.0 MHz where VGA has 25.175, so 59.5 pictures a second. Sync and
back porch come first in a line, which gives the engine 576 clocks from the start of a line to its
first dot. The engine draws a line while the one before it is shown, in 3,200 clocks.

`o_underflow` stays 1 once a dot was not there in time; `greek_tb` checks it.
