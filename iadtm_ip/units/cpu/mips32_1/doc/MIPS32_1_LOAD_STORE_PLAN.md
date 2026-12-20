# mips32_1: loads and stores that do not hold the pipeline

Status: **planned, nothing built** (2026-12-20). Part of `FEAT-091`
([GitHub #259](https://github.com/kyle135/IADTM-public/issues/259)): the PS1's 3D scenes on the ZedBoard are
limited by the CPU. The change is to the shared core, so every step is behind a parameter that is off by default.

## Why

On ZedBoard PS1 rev 1.25 `Silent Hill`'s first street runs at 19 to 22 frames a second. Every load and store holds EX
for at least three clocks; on the PS1 a scratchpad load or a store that finds room in the write queue takes one.

### What was measured

Open street, player standing, 22.2 frames a second, 33.85 MHz. From the PS1's bus counters (`ps1_perf`) and an
interrupt-driven sampler (timer 0, about 1,085 samples a second, 59,000 samples):

| In every 100 CPU clocks | Count | Where it comes from |
|---|---|---|
| Main RAM loads | 3.8 | bus reads a frame on rev 1.24, where every load reached the bus |
| ... that miss the data cache | 1.1 | bus reads on rev 1.25 |
| Scratchpad loads | about 1.4 | RAM loads, times the sampled share of the two |
| Main RAM stores | 1.8 | bus writes |
| Scratchpad stores | about 0.7 | as for the loads |
| Instruction words fetched past the instruction cache | 5.2 | bus fetches |
| Instructions | about 22 to 25 | the counts above, over loads' and stores' share of the instructions sampled |

So an instruction takes about four clocks on average. 51% of the samples follow a load, but that is not the loads' own
cost: the sampler cannot stop at a load, so the next instruction's clocks, and any wait for its fetch, count there too.

How the game uses them (static pairs, weighted by samples):

| | Share |
|---|---|
| Loads whose value is read by the second instruction after | 60% |
| ... by the third | 19% |
| Loads whose delay slot is another memory access | 34% |
| Loads whose delay slot writes a register (other loads included) | 66% |
| Stores followed at once by another memory access | 71% |

### What it can save

| Change | Clocks saved in 100 | Frames a second, from 22.2 |
|---|---|---|
| Stores take one clock | up to 5 | 23.4 |
| ... and loads that hit, with the value usable one clock late | up to 11 | 24.9 |
| ... and loads that hit, with the value forwarded at once | up to 13 | 25.6 |
| ... and two words per fetch in an instruction cache fill (not this plan) | 18 to 24 | 27 to 29 |

These are upper estimates: some of the clocks saved will uncover waits for the fetch or the bus, and the game shows a
new frame only on a vblank.

**Do the fill first.** The last row's change is in `ps1_cpu` and `ps1_ddr` only, touches no shared code, and is worth
about as much as this whole plan. `ps1_ddr`'s cache is 64 bits wide, so a hit can give two words of the line at once.

## How a load or store runs today

`data_memory` has three states a transfer passes through, and `memory_stall` holds EX (and everything behind it)
through the first two:

1. `S_IDLE`: the address phase.
2. `S_DATA`: the data phase, until `HREADY`.
3. The holdoff cycle: the instruction leaves EX, and a load's registered value is written and forwarded.

The bus side expects the same shape: `ps1_cpu`'s scratchpad and data cache rely on a free cycle between one transfer's
data phase and the next address phase.

## The design

### Stores (parameter `POSTED_STORES`)

A single-beat store leaves EX in its address phase if the port is free. `data_memory` already registers its data,
strobes and address, so the data phase finishes behind the pipeline. Only a memory access that finds the port still
busy waits.

- **Stay as they are:** SC, stores of two beats, isolated stores, and stores with an address error or a TLB fault (they are
  found in EX's first cycle, before the store would leave).
- **Back to back.** 71% of stores are followed by a memory access, so the port must take an address phase in the last
  data cycle of the transfer before it. Without that a store saves one clock of the two.
- **A write queue in `ps1_cpu`,** four entries like the PS1's. A store takes about three clocks on the bus, so a run of
  them fills a single slot. A data cache or scratchpad hit may pass the queue (the cache is written as the store is
  taken); every other read waits for it to empty, so I/O stays in order.

### Loads (parameter `LOAD_SLOT`, R3000A mode only)

In R3000A mode the instruction after a load may not see its value, so the pipeline can move on while the value arrives.

- The load leaves EX in its address phase and is remembered in a one-entry slot (destination, size, byte offset).
- Its data phase overlaps the delay slot's time in EX.
- The value goes to the second instruction after it, which is in RD at that time, by one of two ways:
  - **registered**: that instruction waits one clock if it reads the value (60% of loads);
  - **direct**: the aligned read data joins RD's forwarding mux, and nothing waits.
- **The register file has one write port,** and the delay slot often needs it in the same clock. The value then stays in
  the slot, as `r3k_pend_*` does today, and is forwarded from there until a clock without a write. If the next load's
  value arrives first, EX waits one clock.
- **If the data is late** (a cache miss), EX is held until it comes, as today. Nothing runs past a missing load.
- **LWC2, SWC2, two-beat loads and LL** keep the present three clocks at first.

Rules that must still hold, each with a program or bench that covers it today:

| Rule | Covered by |
|---|---|
| The delay slot reads the old value; a write to the same register by the delay slot cancels the load | `load_delay`, the random programs |
| LWL and LWR in the slot merge with the value still in flight | `load_delay`, `memory` |
| An exception or interrupt at the delay slot lets the load land | `exceptions`, `interrupts`; needs a new case with a slow load |
| An address error on the load itself writes nothing | `exceptions` |
| A store into the line being fetched is seen by the fetch | `icache` |
| A DMA write is seen by a later load | `dcache`, `dma` |
| A store that clears an interrupt, then RFE | `irq_controller`; needs a new case with the store as the last instruction before the return |

### `ps1_cpu`

Overlapped transfers break the assumption of a free cycle. The scratchpad and the data cache each need the write in
the data phase bypassed to a read of the same word in the same clock (their block RAMs return the old word), and a fill
must not collide with a store's update.

## Risks

- **Timing.** The core's slowest path on rev 1.25 has 1.0 ns to spare of 29.5: from `I_STAT` through the exception logic
  and the forwarding muxes into the multiplier, 28.3 ns. The direct way adds the cache's tag compare and the byte
  alignment ahead of the same muxes. Harder still, a late load's `HREADY` would hold EX in the same cycle; today it ends in
  registers. Step 3's trial build answers this before the rest is written.
- **Space.** All 13,300 slices hold something and 93% of the LUTs are used. The slot and the queue are about 200 flip-flops
  and a few hundred LUTs (an estimate).
- **The other users of the core.** With both parameters 0 the netlist must not change in behavior: the MIPS32 benches
  and the other consoles' and boards' builds run as before.

## Steps

Each ends with its tests passing and is committed on its own. Steps 2 to 4 need `mips32_1`'s owner (the R3000A session)
to agree.

1. **Counts in simulation.** A bench counter for instructions, EX holds by cause and empty EX cycles, on the CPU benchmark
   and one traced program. It checks the table above, above all the four clocks an instruction. *Done when* the
   causes add up to the clocks run.
2. **Posted stores.** `POSTED_STORES` in `data_memory`, overlapped address phases, the write queue and the scratchpad and
   cache bypasses in `ps1_cpu`. *Done when* a run of cached stores takes one clock each until the queue is full, all PS1
   suites and the `mips32_1` benches pass, and a copy with the bypass removed fails.
3. **Timing trial for loads.** Only the direct forwarding path and the late `HREADY` hold, built for the ZedBoard. *Done when*
   the build says which way to take: direct, registered, or neither.
4. **The load slot.** `LOAD_SLOT` the way step 3 chose, with the new exception and interrupt cases. *Done when* a load that hits
   takes one clock if its value is not read at once, and every suite passes with random wait states.
5. **The board.** Build, timing met, then the same places as
   [revs 1.24 and 1.25](../../../../../iadtm_fpga/xilinx/zedboard_xc7z020/ps1/README.md#revs-124-and-125-the-3d-scenes) were
   measured. *Done when* the frame rates are in that table.

Step 2 can go to the board by itself. If step 3 finds no room, the plan ends there, with the stores' gain.
