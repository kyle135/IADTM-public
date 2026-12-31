# sample_engine

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../ISSUES.md). This unit has no row there yet.

Plays up to 16 sounds at once from memory and mixes them to stereo. A sound is a row of signed 16-bit
samples: once or in a loop, at any pitch, with a volume for each side that slides, so changes don't click.
Made for our console [Greek](../../consoles/greek/README.md), as the sound's counterpart of the
[sprite engine](../../graphics/sprite_engine/README.md).

| Field | Value |
| --- | --- |
| Status | **Hardware Verified** inside Greek: heard by the author on the ZedBoard (2026-12-30), LD1 and LD2 off |
| Top level | [`hdl/sample_engine.sv`](hdl/sample_engine.sv) |
| Bench | [`hvl/sample_engine_tb.sv`](hvl/sample_engine_tb.sv) |
| Size | 1,516 LUTs, 696 registers, 3 DSPs, no block RAM; alone in an XC7Z020-1 it meets 100 MHz by 2.07 ns (Vivado 2024.2) |

## How it works

A pair of samples comes out every `PERIOD` clocks: 2,048 at 100 MHz make 48,828 a second. In each period the
engine goes through the voices twice. First it asks the memory for each word that a voice will need and doesn't
hold yet, at most two a voice, without waiting. When all are there it takes each voice's two samples beside its
position, draws a straight line between them, multiplies with the volumes and adds up. The pair goes out when
the period ends, so slow memory doesn't move it; if a period is too short, the last pair stays and `STATUS` says so.

## Registers

APB, whole words only. A narrower write or another address gives an error.

| Address | Name | | What |
| --- | --- | --- | --- |
| 0x000 | ID | RO | "SMPL" |
| 0x004 | CAP | RO | 31:16 `PERIOD`, 7:0 `VOICES` |
| 0x020 | CTRL | RW | 0: on |
| 0x024 | SLIDE | RW | 15:0: how far a volume moves in a period, at most; 64 after reset |
| 0x028 | KEY_ON | WO | A 1 starts that voice at its first sample |
| 0x02C | KEY_OFF | WO | A 1 lets that voice slide to silence, then stop |
| 0x030 | PLAYING | RO | The voices that play or are about to |
| 0x034 | STATUS | W1C | 0: a period was too short; 1: the memory answered with an error |
| 0x038 | COUNT | RO | Pairs so far |

Voice n has its own at 0x100 + 0x20 n:

| Offset | Name | What |
| --- | --- | --- |
| +0x00 | START | Address of the first sample, even |
| +0x04 | LENGTH | 23:0: samples |
| +0x08 | LOOP | 31: goes on at sample 23:0 after the last one; 30: begins at silence and slides up |
| +0x0C | STEP | 19:0: samples a period, 16 bits after the point; H'10000 plays 48.8 kHz as recorded |
| +0x10 | VOLUME | 31:16 left, 15:0 right; H'8000 is as recorded |

STEP and VOLUME may change while a voice plays. A loop must be longer than 16 samples. Starting a voice that is
still loud cuts it off, which can click. A word of memory has the earlier sample in its bits 15:0.

## Checks

The bench holds every pair of samples against a model that knows nothing of words or rounds: cases by hand
(pitch, loop, slides, limits, keys, late memory, errors), then 6,000 periods of random voices that change as they play.
138,147 checks in Questa 2021.1 and 134,114 in Verilator 5.052, 0 failures (2026-12-30).
Six more random seeds pass in Verilator. Five faults put into the engine on purpose are all found.

```bash
make questa_all      # under a minute
make verilator_all   # half a minute
```

Not there: filters, echo, compressed samples, an interrupt.
