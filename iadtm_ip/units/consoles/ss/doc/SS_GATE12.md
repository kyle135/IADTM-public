# Saturn Gate 12: compatibility

The gate is described in [SS_GATES.md](SS_GATES.md#gate-12): the cartridge port and the user's discs. What can be done before
the XC7K325T board arrives is done first, in simulation.

| Part | State |
| --- | --- |
| Expansion RAM cartridges, 1 MB and 4 MB | In simulation; not run on a board or with a game |
| The console's area (Japan, Asia NTSC, North America) | Likewise |
| Backup memory cartridge | Open: none of Sega's documents at hand gives its addresses |
| ROM (data) cartridges | Not planned; Sega's bulletin STN-46 describes them |
| The discs | Needs the board |

## The expansion RAM cartridges

`hdl/ss_cart.sv` is the cartridge. Its source is Sega's technical bulletin STN-47, "Expansion Ram Cartridge Manual Ver1.02"
(1996-10-01), on [infochunk.com](https://www.infochunk.com/saturn/segahtml_en/info/hon/stn47.htm):

| Address | |
| --- | --- |
| `2240_0000`-`2247_FFFF`, `2260_0000`-`2267_FFFF` | The 8 Mbit cartridge's two DRAMs, 512 KB each |
| `2240_0000`-`227F_FFFF` | The 32 Mbit cartridge |
| `257E_FFFE` | Write the word 1 before using the RAM |
| `24FF_FFFF` | The ID: `5A` for 8 Mbit, `5C` for 32 Mbit |

The RAM is 4 MB of the DDR3, 6 MB above the BIOS. A cartridge cycle occupies the C-bus, so its memory cycle takes the C-bus's
turn at the DDR3 and needs no port of its own. Both SH-2s, their DMA controllers and the SCU's DMA can read it; the SCU's DMA can't
write to the A-bus (Gate 4, decision G), as the bulletin says too.

**Choosing it.** The card image says which cartridge is in the slot: `make sd_card CART=1M` or `CART=4M` (the board's
`ss/Makefile`), else none. A console started over JTAG takes bits 13:12 of the control word, which `make load CART=` sets.

**Ours, where the bulletin is silent** (VERIFY):

- Before the word 1 is written, or after another word is, the RAM reads FFh and drops writes; what it holds stays.
- The 8 Mbit cartridge's gaps read FFh. A real one may show its DRAMs there again.
- A change of the system clock leaves the contents alone; the bulletin says they aren't guaranteed.
- The bulletin gives an access as about four times WRAM-L's. Ours takes what the DDR3 takes; Gate 13 is for timing.

**Found on the way:** `ss_map` gave no address inside the A-bus's dummy space (`2500_0000`-`257F_FFFF`), so the start-up write
could not be told from any other. It does now.

| Command | Result |
| --- | --- |
| `ss_cart_tb` (in `make verilator_all`) | 193,191 checks: 30,000 random cycles for each of the three slots against a model that decodes whole addresses, and the reset. 16 planted faults are all caught |
| `ss_ddr_tb`, `ss_map_tb` (likewise) | The DDR's four new regions and the dummy space's address, with the old ones |
| `make sim SS_TEST=cart CART=1M`, `CART=4M`, none (the board's `ss/Makefile`) | The SH-2 program `sw/cpu/cart.S` does what the bulletin says: ID, start-up write, every address line, bytes, words and a cache line fill, the gaps, the SCU's DMA and the SH-2's. The bytes are where they are due in the DDR. The 4 MB one also with memory jitter |
| `make top_sim` | The same program in the whole image: the cartridge and the area chosen by the card, then over JTAG |

## The console's area

A disc names the areas it is for, and a console starts only those of its own. The SMPC tells the program its area code in
INTBACK's OREG9 (the SMPC manual, 2.4): 1 Japan, 2 Asia NTSC, 4 North America, C Europe (PAL). It was fixed at 4; it is an
input of `ss` now. `make sd_card AREA=J`, `T` or `U` (the default) puts it on the card beside the cartridge, two bytes at
`0231_0000`; over JTAG it is bits 15:14 of the control word. The BIOS must be that area's too. Europe's can't be chosen, since
the video is NTSC only.
