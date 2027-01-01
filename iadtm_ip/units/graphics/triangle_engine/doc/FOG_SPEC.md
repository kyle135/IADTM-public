# Triangle engine: fog

Author: Kyle D. Gilsdorf. **Status (2027-01-01): in the C++ model and in RTL, which agree; the author has agreed to F1 to F6. Not in a bitstream yet.**

An addition to the [triangle engine](TRIANGLE_ENGINE_SPEC.md) (`FEAT-103`): what is far off fades to one colour, for a city in smoke and rain. Switched off, as it is after reset, it changes no picture.

## 1. Decisions

| | Question | Proposed | Why |
| --- | --- | --- | --- |
| **F1** | What the fog goes by | The dot's `W`, straight: it grows evenly as `W` falls | `W` is 1 over the distance and is there already. So fog gets thicker quickly at first and then ever more slowly, much as real fog does, without a table or a division |
| **F2** | How many colours | One for the picture | The backdrop has a colour for each line already, and the program can lead it into the fog's |
| **F3** | The most it may hide | A limit, 0 to 255 of 255 | Smoke hides the far end; haze must leave the towers to be seen |
| **F4** | Things that shine | A bit for each triangle, `THROUGH`: fog doesn't cover it | Lit windows, fires and signs are seen farther than walls. The bit is free in `TRI_B` |
| **F5** | Light (`ADD`) | Grows weaker in fog and adds none of its colour | Otherwise each flame in the distance would be a patch of fog |
| **F6** | When it changes | With the set that is shown next | So a picture never has the camera of one moment and the fog of another |

## 2. What the program writes

| Offset | Name | | Meaning |
| --- | --- | --- | --- |
| 0x0094 | `FOG_COLOR` | RW | 31:24 the most, 23:0 RGB |
| 0x0098 | `FOG_FROM` | RW | 15:0 `W` at which it begins; 0, as after reset: no fog |
| 0x009C | `FOG_STEP` | RW | 15:0 how fast it grows |
| `TRI_B` 22 | `THROUGH` | | Fog doesn't cover this triangle |

To begin at distance a and be full at b, with *nearest* as for the corners: `FOG_FROM = 65,535 x nearest / a`, and `FOG_STEP = 255 x 65,536 / (FOG_FROM - 65,535 x nearest / b)`.

## 3. What it does to a dot

After step 3 of [section 6](TRIANGLE_ENGINE_SPEC.md#6-depth-texture-and-colour), with `w` the dot's 20 bits of depth:

```text
d = 16 FOG_FROM - w              no fog if this isn't above 0, or with THROUGH
f = the least of the most and (d x FOG_STEP) >> 20
g = f + (f >> 7)                 0 to 256
colour = (colour (256 - g) + fog's colour x g + 128) >> 8        with ADD the fog's colour is 0 here
```

Glass is covered by the fog in front of it, and then lets through what is behind it, which has its own already.

## 4. What it costs

- **Clocks:** none for a dot. Three more at a line's end, since each dot takes three clocks longer to get there.
- **The SH-2:** three writes when the fog changes.
- **The chip**, the whole engine alone in Vivado 2024.2 for the ZedBoard's xc7z020-1 at 100 MHz:

| | LUTs | Registers | Block RAMs | DSPs | To spare |
| --- | --- | --- | --- | --- | --- |
| Without fog | 6,960 | 6,001 | 58.5 | 17 | 0.450 ns |
| **With fog** | 7,139 | 6,458 | 58.5 | 21 | 0.492 ns |

[`triangle_engine_fog`](../hdl/triangle_engine_fog.sv) works out `f` while the texel is looked up, and the mix has three clocks of its own, so the slowest path is still where it was: in the line, where a dot is weighed with what is there. What is left in Greek, with everything else, has to be seen.

## 5. Pictures

Of the [geometry unit's road](GEOMETRY_UNIT_SPEC.md), *model*: without fog; haze, `FOG_FROM` 2,200 and at most 180; smoke, `FOG_FROM` 5,000 and at most 245. No steps are to be seen in either.

## 6. Verification

- **Model by hand**, done: the first and the last `W` with fog, the limit, `THROUGH`, light, glass, and that `FOG_FROM` 0 changes nothing.
- **RTL against model:** every dot shown. The random bench gives the sets fog of every kind, and changes it while the last set is still shown, also with a picture that ends before the new set is handed over. Verilator: 220,241,054 checks, and 18,419,906 with the scenes, which have no fog. Questa: 255,770,079 checks, and 18,419,906 with the scenes.
- **Clocks:** a line on which no dot waits takes at most 37 clocks more than the model counts; 48 are allowed.
- **Planted faults:** the random bench finds all 20. At first it missed one, fog taken over at every picture instead of with its set, until it let pictures end in between.
- **In Greek:** 72 of 72 game and pill cases pass in Verilator with it, none of which uses fog: no picture changes.
- **Alone in Vivado** at 100 MHz: done, section 4.

## 7. Open

- Greek's bitstream with it, and the ZedBoard.
- A program that uses it: the city behind Charon's walkway is to be the first.
