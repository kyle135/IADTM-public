# PlayStation (PS1)

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../ISSUES.md).

PlayStation core, top module `ps1`: the CPU ([`mips32_1`](../../cpu/mips32_1/README.md) in
its R3000A mode, with the PS1's instruction cache and scratchpad), the GTE, 2 MB main RAM, the BIOS slot, the GPU with 1 MB VRAM and a
VGA scan-out, the SPU with 24 voices and reverb, the CD-ROM drive, the DMA controller, root
counters, the controller ports and the interrupt controller. The memories can live in a board's DDR.

**How it works:** [doc/PS1_HARDWARE.md](doc/PS1_HARDWARE.md) describes the RTL block by
block, rule by rule. **Gates:** [doc/PS1_GATES.md](doc/PS1_GATES.md) gives each gate's
exit criteria and the checks that prove them.

## Status

| | |
| --- | --- |
| **Maturity** | Hardware Verified on the ZedBoard, with picture, sound and a USB controller. The CD-ROM drive is Hardware Verified (2026-12-16: the CD demo's picture and audio track from an SD card). The user's SCPH-5501 BIOS boots on the ZedBoard (2026-12-16): its logos, chime, shell and disc check, and `Silent Hill` from an SD card plays its opening film through the MDEC (2026-12-16: in colour, silent; at its full 15 frames a second since 2026-12-17) and goes on to its 3D scenes, clean since rev 1.23 (2026-12-19); the start of its first street runs at 27 frames a second on rev 1.30 (2026-12-24) |
| **Works** | CPU, COP0, exceptions and interrupts; all 22 GTE commands; every GP0 drawing command, display timing and VGA scan-out; 24 SPU voices with reverb; the MDEC; DMA channels 0, 1, 2, 3, 4 and 6 with chopping and linked lists; root counters; digital pads; the CD-ROM drive (data sectors and CD audio from a disc image); memories in external DDR |
| **Missing** | GTE and other conformance ROMs, SIO1, and a memory card on the board (Gate 7: one is in the XC7K325T image and keeps its saves on the SD card, in simulation), XA-ADPCM audio on the board (Gate 8: done in simulation) |
| **Boards** | ZedBoard: the whole PS1 at 33.854 MHz with memories in the PS DDR (VRAM too, all 512 rows, on the board since rev 1.23: [plan](doc/PS1_VRAM_512_PLAN.md)); it also starts from the board's own SD slot, with no PC (2026-12-27) |
| **Open issues** | `FEAT-040`, `FEAT-091` (speed in 3D scenes, and board checks left) |

## Quick Start

Needs Verilator 5.052, MIPS binutils (`mips-linux-gnu-`) and Python 3. From this
directory:

```bash
make sim             # every check below
make cpu_trace       # CPU programs against the reference interpreter
make system_trace    # the same programs on the whole ps1 top level
make ddr_trace       # the same through ps1_ddr and a random-latency AXI memory
```

## Layout

| Path | Contents |
| --- | --- |
| `hdl/` | RTL (see Modules); `ps1_spu_gauss.hex`, the SPU's Gaussian table |
| `hvl/` | Trace benches (`ps1_cpu_trace_tb`, `ps1_trace_tb`), the trace monitor, smoke benches, the AXI memory model |
| `sw/cpu/` | Directed test programs (MIPS assembly), one per area |
| `sw/tools/` | `ps1_cd_image.py` (a disc image from CUE/BIN), `ps1_memcard.py` (makes an empty memory card, lists a card's saves), `ps1_mips_ref.py` (reference interpreter with timers, GPU, SPU and DMA models), `ps1_cpu_random.py` (random programs), `run_cpu_trace.py` (suite runner), `ps1_mdec_ref.py` and `ps1_mdec_enc.py` (the MDEC's reference model and test-stream encoder), `ps1_xa_ref.py` (the CD-ROM drive's XA-ADPCM decoder model), `r3010_ref.py` and `r3000_tlb_ref.py` (FPA and TLB references) |
| `doc/` | Hardware description, gates, and the MDEC, film-speed and 512-VRAM-row plans |

## Modules

| Module | Role |
| --- | --- |
| `ps1` | Top level: bus, address decode, open-bus responder |
| `ps1_cpu` | `mips32_1` in R3000A mode; 4 KB instruction cache, cache-control register, scratchpad; bridge to the bus |
| `ps1_cpu_coprocessor_2` | GTE: registers and the 22 commands |
| `ps1_ram`, `ps1_bios` | 2 MB main RAM; 512 KB BIOS image |
| `ps1_irq` | I_STAT, I_MASK |
| `ps1_timers` | Root counters 0-2 |
| `ps1_dma` | DMA channels 0-6, DPCR, DICR |
| `ps1_gpu`, `ps1_vram`, `ps1_gpu_scanout` | GPU commands, drawing and video timing; 1 MB VRAM; 640 x 480 VGA output |
| `ps1_spu`, `ps1_spu_ram` | SPU voices, reverb, capture; 512 KB sound RAM |
| `ps1_cdrom` | CD-ROM drive: commands, sector data, CD audio, from a disc image the board supplies |
| `ps1_mdec` | MDEC: the motion decoder for films, fed and drained by DMA0 and DMA1 |
| `ps1_io`, `ps1_digital_pad` | Controller ports (SIO1 a stub); the pad's end of one |
| `ps1_memory_card` | A memory card for a controller port: 128 KB in block RAM, with a second port for the board. Outside `ps1`; in the [XC7K325T image](../../../../iadtm_fpga/xilinx/qmtech_xc7k325t/ps1/README.md#the-memory-card), port 1 |
| `ps1_ddr` | Main RAM, BIOS and sound RAM over one AXI3 master, with a write buffer and a read cache |
| `ps1_vram_ddr` | VRAM in DDR for `ps1` with `EXT_VRAM = 1`: a cache (`CACHE_ROWS`: 256 rows, 512 KB; the ZedBoard from rev 1.27 128, 256 KB), a write buffer, and the scan-out's line buffer read ahead, over a second AXI3 master (`FEAT-091`) |
| `ps1_perf` | Performance counters a board reads over its PS GPIO |

## Memory Map and Clocking

| Physical address | Slave |
| --- | --- |
| `0x0000_0000-0x007F_FFFF` | Main RAM, mirrored |
| `0x1F80_0000-0x1F80_03FF` | Scratchpad (inside the CPU) |
| `0x1F80_1040-0x1F80_105F` | Controller ports |
| `0x1F80_1070`, `0x1F80_1074` | I_STAT, I_MASK |
| `0x1F80_1080-0x1F80_10FF` | DMA |
| `0x1F80_1100-0x1F80_112F` | Root counters |
| `0x1F80_1800-0x1F80_1803` | CD-ROM |
| `0x1F80_1810`, `0x1F80_1814` | GPU |
| `0x1F80_1820`, `0x1F80_1824` | MDEC |
| `0x1F80_1C00-0x1F80_1FFF` | SPU |
| `0x1FC0_0000-0x1FC7_FFFF` | BIOS |

Everything runs on one clock (33.8688 MHz for the real rates); the GPU's video timing and
the SPU's 44.1 kHz frames are counted from it, and the VGA scan-out has its own pixel clock.

## Verification

| Command | What it checks |
| --- | --- |
| `make top_lint` | Lint of the whole top; any undriven signal is an error |
| `make cpu_smoke`, `make memory_smoke` | Directed boot, arithmetic and memory checks |
| `make io_smoke` | The controller ports with digital pads |
| `make card_smoke` | A memory card and a pad on each controller port: every answer and `/ACK`, against a reference memory, three seeds |
| `make cdrom_smoke` | The CD-ROM drive alone against a rule-made disc: commands (GetQ included), errors, sector data, audio, reports, the door; XA-ADPCM in every coding, each output checked by `sw/tools/ps1_xa_ref.py` |
| `make cdrom_system` | The whole console reads sectors through IRQ2 and DMA channel 3 and plays an audio track, at the drive's real timing |
| `make gpu_wait_smoke` | Random GPU streams on VRAM that makes the GPU wait (a random model, and `ps1_vram_ddr` on the AXI model), against VRAM on chip: VRAM, GPUREAD and GPUSTAT must match |
| `make vram_ddr_smoke` | `ps1_vram_ddr`'s cache and write buffer on the AXI model against a reference memory: every read, and the DDR at the end |
| `make scanout_smoke` | The GPU's scan-out in 24-bit and 15-bit colour; then through `ps1_vram_ddr`'s line buffer in every mode, no line late while the GPU port is busy |
| `make mdec_model` | The MDEC reference model and its test-stream encoder check themselves |
| `make mdec_smoke` | `ps1_mdec` against the model's vectors, three seeds |
| `make mdec_system` | The MDEC in the console through DMA0, DMA1 and DMA2 |
| `make cpu_cycles_build` | A build of the system bench that says where the CPU's clocks go (`hvl/ps1_cpu_cycles.sv`); `sw/state/ps1_state_run.py` runs a game on from a snapshot taken on the board with `sw/state/ps1_freeze.tcl`. Not part of `make sim` |
| `make ddr_smoke` | `ps1_ddr`'s write buffer and read cache against a reference memory, with random AXI delays |
| `make perf_smoke` | The performance counters |
| `make cpu_trace_fpa`, `make cpu_trace_tlb` | The CPU trace suite with the R3010 FPA and with the TLB |
| `make cpu_trace` | Directed, random and GTE programs on `ps1_cpu`, with random wait states, against the reference interpreter. The `mem` programs run from the instruction cache and are dense in loads and stores. `VERILATOR="... +define+PS1_POSTED_STORES=1"` builds any bench with the core's [posted stores](../../cpu/mips32_1/doc/MIPS32_1_LOAD_STORE_PLAN.md#as-built-the-cores-half) |
| `make system_trace` | The directed and random programs on `ps1`, with the GPU, SPU, DMA and timers |
| `make ddr_trace` | The same through `ps1_ddr` |

**Synthesis.** `make xilinx_synth` and `make altera_synth` build `ps1` with main RAM, the
BIOS, sound RAM and VRAM outside it, as the ZedBoard build does (`EXT_MEM = 1`,
`EXT_VRAM = 1`), so they need a board's DDR behind `ps1_ddr` and `ps1_vram_ddr`, which are
not in the result. Vivado targets the ZedBoard's `xc7z020clg484-1`. `SYNTH_EXT_MEM=0` puts
the memories on chip and targets the `xcu50`, since they take about 1,000 RAMB36. The RTL's
own defaults are on chip, as the benches use them.

## Board Builds

| Board | Directory | State |
| --- | --- | --- |
| QMTECH XC7K325T | [`iadtm_fpga/xilinx/qmtech_xc7k325t/ps1`](../../../../iadtm_fpga/xilinx/qmtech_xc7k325t/ps1/README.md) | Simulation Verified (moved here 2026-12-27): the whole image, the memory port, DVI and I2S included; not run on the board yet |
| ZedBoard, until 2026-12-27 | [its record](../../../../iadtm_fpga/xilinx/qmtech_xc7k325t/ps1/doc/PS1_ZEDBOARD.md) | Hardware Verified (rev 1.30, 2026-12-24): the whole PS1, memories in the PS DDR, all 512 VRAM rows included; the SCPH-5501 BIOS starts `Silent Hill`, which plays its opening film and its 3D scenes. The cube and CD demos ran on earlier revisions (2026-12-16); the CD demo and the BIOS's own screens are still to be checked again with 512 rows |

## Gates

Full definitions and checks: [doc/PS1_GATES.md](doc/PS1_GATES.md).

| Gate | Goal | Status |
| --- | --- | --- |
| 0 | Structural sketch | Done |
| 1 | CPU instruction correctness | Done |
| 2 | System bus and memory-mapped boot | Done (2026-12-16: the SCPH-5501 BIOS boots on the ZedBoard) |
| 3 | COP0 exceptions and interrupts | Done |
| 4 | GTE bit-exact | Open: needs a GTE conformance ROM |
| 5 | First pixel out | Open: GPUSTAT busy timing; the BIOS logo not yet checked whole on the board since VRAM's 512 rows (rev 1.23) |
| 6 | First sound out | Open: external audio and voices running while off (`FEAT-040`); the BIOS startup chime heard on the ZedBoard (2026-12-16) |
| 7 | Controller I/O | Digital pads done; a memory card kept on the SD card in simulation, not on the board; SIO1 not started |
| 8 | CD-ROM via SD card | On the board, with the BIOS's disc check; XA-ADPCM in simulation, not yet on the board |
| 9 | DMA controller | Done |
| 10 | Boots to the BIOS shell or a disc's title screen | In progress: the BIOS shell, and `Silent Hill` through its opening film (MDEC, full speed) to a clean title screen and 3D scenes on the board (rev 1.23, all 512 VRAM rows, `FEAT-091`); needs XA-ADPCM on the board, and the BIOS's own screens checked again whole |
| 11 | Conformance test suites | Not started |
| 12 | Commercial compatibility and cycle accuracy | Not started |

## References

- [`doc/PS1_HARDWARE.md`](doc/PS1_HARDWARE.md): how the RTL works
- [`doc/PS1_GATES.md`](doc/PS1_GATES.md): gates and checks
- [`mips32_1`](../../cpu/mips32_1/README.md) and its
  [R3000A map](../../cpu/mips32_1/doc/MIPS32_1_4KEC_R3000A_MAP.md): the CPU core and its R3000A mode
- psx-spx (the primary reference) and DuckStation's source (where psx-spx is silent)
- [Psy-Q SDK documentation](https://psx.arthus.net/sdk/Psy-Q/DOCS/)
- [Console status](../CATEGORY.md#console-status)
