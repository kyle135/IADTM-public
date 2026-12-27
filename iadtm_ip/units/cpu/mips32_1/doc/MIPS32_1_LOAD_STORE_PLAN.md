# mips32_1: loads and stores that do not hold the pipeline

Status: **step 1 done, step 2's core half built and simulated (2026-12-20); step 2's `ps1_cpu` half and steps 3 to 5 open**. Part of `FEAT-091`
([GitHub #259](https://github.com/kyle135/IADTM-public/issues/259)): the PS1's 3D scenes on the ZedBoard are
limited by the CPU. The change is to the shared core, so every step is behind a parameter that is off by default.

## Why

On ZedBoard PS1 rev 1.25 `Silent Hill`'s first street runs at 19 to 22 frames a second. Every load and store holds EX
for at least three clocks; on the PS1 a scratchpad load or a store that finds room in the write queue takes one.

### Step 1: the game's own code, counted

`consoles/ps1/sw/state` freezes a game running on the board, copies its memory and registers, and the simulator goes on
from there (`ps1_cpu_cycles` gives every clock one cause; they add up to the clocks run in every case). Four
snapshots of `Silent Hill`'s street, two views, rev 1.26's RTL, two whole frames or more each. A frame takes 1.65 million clocks
in view 1 (20.5 a second, as on the board) and 1.55 million in view 2 (21.8; the board 22.0), with no tuning of
the memory model.

| Share of all clocks | View 1 | View 2 |
|---|---|---|
| Instructions, at one clock each | 32% | 30% |
| Loads: the two further clocks every load takes | 14 to 15% | 13% |
| Loads: waiting beyond them (main RAM past the data cache) | 10 to 11% | 11% |
| Stores: the two further clocks | 6.5% | 6.2% |
| Stores: waiting beyond them | 3.5% | 3.5% |
| Fetches past the instruction cache | 22% | 25% |
| Fetches found in it, beyond the line buffers | 3.7% | 4% |
| Taken branches and jumps | 4.3% | 4.2% |
| Divide, and the GTE busy | 2.6% | 2.6% |

An instruction takes 3.1 to 3.3 clocks, not the four estimated below.

| For the design | |
|---|---|
| Loads whose value is first read by the second instruction after (the registered way costs one clock) | 52 to 57% |
| Loads with a memory access in the delay slot | 32 to 34% |
| Stores with a load in EX in the very next clock | 31 to 38% |
| Stores with another store in EX in the very next clock | 18 to 20% |
| Stores that stand alone (no other store within a clock) | 58 to 62%; runs are mostly of 2 to 4, with some of 6 and of 8 or more |

What that allows, as estimates from these counts:

| Change | Clocks saved |
|---|---|
| Posted stores (step 2), if a load may start in the store's last data cycle | about 5%, and part of the 3.5% waiting |
| Load slot (step 4), registered | 7 to 10% |
| Both | 12 to 15%: 23 to 24 frames a second in view 1, 25 in view 2 |

**Larger caches do as much.** With the same snapshots and trial copies of `ps1_cpu` (simulated, not estimated), a frame is
9% shorter with a 16 KB instruction cache, 2% with a 16 KB data cache and 11% with both. The XC7Z020 build has half a block
RAM left, so that needs room first: `ps1_vram_ddr`'s 512 KB cache, which hits 99.2% of the time, is the place to look.

### What was measured first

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

### Posted stores measured (setting 1, 2026-12-20)

On `8c680ab8` with the ZedBoard's caches from rev 1.27 (32 KB each, 128-row VRAM cache), one snapshot of the
street: 1,232,427 clocks a frame at `POSTED_STORES = 0`, 1,191,518 at 1, 3.3% fewer (27.5 to 28.4 frames a second).
Stores to main RAM held in EX fall from 7.4% of the clocks to 0.9%, but loads from main RAM waiting beyond their
two fixed clocks rise from 8.0% to 10.8%: a load waits for the store the bus is still doing, which setting 2's
overlap is for. The demo's fight (4 vblanks a frame) and the title (one) do not change.

### What it can save

| Change | Clocks saved in 100 | Frames a second, from 22.2 |
|---|---|---|
| Stores take one clock | up to 5 | 23.4 |
| ... and loads that hit, with the value usable one clock late | up to 11 | 24.9 |
| ... and loads that hit, with the value forwarded at once (not chosen) | up to 13 | 25.6 |
| ... and, on top of registered loads, two words per fetch in an instruction cache fill (not this plan) | 15 to 17 | 26 to 26.6 |

These are upper estimates: some of the clocks saved will uncover waits for the fetch or the bus, and the game shows a
new frame only on a vblank.

**The fill was done first** (ZedBoard rev 1.26, 2026-12-20): it is in `ps1_cpu` and `ps1_ddr` only and touches no shared code.
It saves 0.75 to 1.2 clocks for each word past the cache, so 4 to 6 clocks in 100, not the 8 to 10 this plan first
assumed: the core takes at best two clocks a word of a refill, whatever the bus gives. By itself that is 23.1 to 23.6
frames a second from 22.2 by estimate; on the board the street gained 4 to 5% (19.1 to 19.9 and 19.6 to about 20.5).

## How a load or store runs today

`data_memory` has three states a transfer passes through, and `memory_stall` holds EX (and everything behind it)
through the first two:

1. `S_IDLE`: the address phase.
2. `S_DATA`: the data phase, until `HREADY`.
3. The holdoff cycle: the instruction leaves EX, and a load's registered value is written and forwarded.

The bus side expects the same shape: `ps1_cpu`'s scratchpad and data cache rely on a free cycle between one transfer's
data phase and the next address phase.

## The design

Both parameters need `R3000A = 1`; anything else is an elaboration error. In MIPS32 mode SYNC, SYNCI, CACHE, LL, SC,
ERET and WAIT would also have to wait for outstanding accesses, and no MIPS32 build needs the speed now.

One rule shapes both halves: **`HREADY` keeps ending in registers.** Whether an instruction may move on is decided
from registered flags, never from the bus in the same clock.

### Stores (parameter `POSTED_STORES`)

A two-entry buffer sits between EX and `data_memory`'s bus states. A store leaves EX when the registered "not full" flag
is set; its address phase comes from the buffer a clock later. The bus side may then overlap one transfer's address
phase with the last data cycle of the one before it, which two entries need to sustain a store a clock.

- **Loads wait for the buffer to empty** at first, so order is kept. 71% of stores are followed at once by a memory access, so
  this wait decides how much of the gain is real; step 1 counts it.
- **A longer queue in `ps1_cpu`,** like the PS1's four entries, only if step 1 shows runs of stores that need it.
- **Stay as they are:** stores of two beats, isolated stores, and stores with an address error (found before the store leaves).

What has to change with it:

| Today | With a posted store |
|---|---|
| `done_c` sets `holdoff_accept_r`, so the next clock's request is ignored without a stall | It would swallow the next load or store. A posted completion must not set the holdoff |
| `memory_stall` means both "EX is held" and "the port is busy"; `cp0_raddr` uses the first meaning | Two signals |
| `ex_store_hits_line` fires as the store leaves EX, when memory already has it | The refetch could read the old word. Fire it when the store reaches memory, or make fetch misses and uncached fetches wait until the buffer and any queue are empty |
| Address outputs, `p_capture` and burst tracking act only in `S_IDLE` | They also act in an overlapped address phase |
| The trace monitor expects a store's acknowledge while the store holds EX | It needs a queue of stores to match |

The core takes data bus errors in the R3000A mode since 2026-12-21 (`d_HRESP`). A posted store's error is dropped.

#### As built (the core's half)

| `POSTED_STORES` | Stores | Needs from the bus |
|---|---|---|
| 0 (default) | Hold EX, as before | |
| 1 | Leave EX into the buffer; one transfer at a time on the bus | Nothing new: `ps1_cpu` runs it as it is |
| 2 | The same, and an address phase may overlap a posted store's data phase | A completer that takes an address phase in the clock its `HREADY` ends a data phase |

- With the buffer empty and the port free, a store's address phase is in the clock it is in EX, not one later. It goes into
  the buffer only if the bus does not take it then. Whether EX moves still depends on the buffer's registers alone.
- Everything else (loads, SC, two-beat stores) waits in EX until the buffer is empty. At setting 2 a load's address phase
  may overlap the last posted store's data phase.
- **MFC0, MTC0, RFE and isolated stores wait in EX** until the last data phase has ended and one clock more. So interrupts are not
  enabled before an earlier store has cleared the one pending. An interrupt that is already enabled does not wait for stores.
- **`o_store_pending`** is high while a store is in the buffer or in its data phase. A fetch that goes to the bus must wait
  while it is; `ps1_cpu` does so, and drops its read-ahead. The line buffers are invalidated both when the store leaves EX
  and when its data phase ends.

The bus at setting 2, for two stores and a load (`S1` finds the port free; no wait states):

```
clock        1      2      3      4
EX           S1     S2     L      L ...
HTRANS       NONSEQ NONSEQ NONSEQ IDLE
HADDR        S1     S2     L
HWDATA/HRDATA       S1     S2     L
```

With `HREADY` low in clock 2, `S2`'s address phase stays as it is until `HREADY` is high, and `S2` has left EX meanwhile.
A load never has an address phase of another access over its data phase.

Simulated on 2026-12-20 (nothing built for the board yet):

| | Off | Setting 1 | Setting 2 |
|---|---|---|---|
| `load_store.S` on `ps1_cpu`, clocks | 25,883 | 22,952 | needs `ps1_cpu`'s half |
| 20 random `mem` programs (interrupts land elsewhere, so the instructions differ a little) | 646,551 | 618,190 | |
| 40,000 random accesses on a pipelined memory (`verilator_posted_smoke`) | 190,152 | 153,853 | 134,507 |

Copies with a fault, to see whether the tests notice:

| Fault | Caught by |
|---|---|
| A posted completion sets the holdoff | every cached program, and the standalone bench |
| A store enters a full buffer | the standalone bench |
| MTC0 and RFE do not wait | `posted_stores.S` |
| Fetches do not wait for `o_store_pending` | **nothing yet**, at 0 to 15 wait states: `ps1_cpu` serves data before fetches, which hides it. The wait stays |

### Loads (parameter `LOAD_SLOT`)

In R3000A mode the instruction after a load may not see its value, so the pipeline can move on while the value arrives.

- The load leaves EX in its address phase and is remembered in a slot: destination, size, byte offset, and registered
  "outstanding" and "valid" flags. The data is registered into the slot, as now.
- **The wait is in RD, not EX.** An instruction is held in RD, and EX gets a bubble, only if it reads the destination while
  the value is outstanding, is an LWL or LWR that merges with it, or needs the slot or the port while they are
  busy. Everything else runs on, past a cache miss too. Such a hold does not exist today (`rd_stall` follows `ex_stall`).
- A hit's value read by the second instruction after the load (60% of loads) costs that instruction one clock.
- **Not chosen: forwarding the bus data straight to RD.** It would save about 2 more clocks in 100, but it feeds the ALU, the
  multiplier, the load and store address adder, branches, JR, store data and CP2 write data, on paths with 1.0 ns to spare.
- **LWC2, SWC2 and two-beat loads** keep the present three clocks at first.

Rules it must keep:

| Rule | Why it is at risk |
|---|---|
| The delay slot is the next *instruction*, not the next clock: the value is neither written nor forwarded until that instruction has read its operands | A fetch miss, or a load in a branch's delay slot, puts bubbles in between |
| Every later write to the register cancels the load, not only the delay slot's, and EX's result wins over the slot in forwarding | The register file has one write port; a value waiting for it could land on top of a newer one |
| An interrupt taken with the load outstanding lets it land, even after the handler has started, and a handler that saves the register gets the loaded value | `exc_int` does not look at `ex_hold`, so holding EX would not prevent this |
| MFC0, MFC2 and CFC2 share the delayed write; LW then MFC2 may need two entries | The present logic reports an error in that case. A second entry, or a hold in RD |
| LWL and LWR merge with the value in flight | With the data still on the bus there is nothing to merge; the usual LWL/LWR pair meets this each time |
| An address error on the load writes nothing | It must be decided before the load leaves EX |
| A DMA write is seen by a later load; a load that clears or reads I/O stays in order | Accesses overlap |

#### As built (2026-12-23)

`LOAD_SLOT = 1` (R3000A mode only; 0 by default, where the core is as before). What changed from the design above:

- **One load in the slot.** A GPR load (LB, LBU, LH, LHU, LW, LWL, LWR) goes out as the slot's when `data_memory` can
  take its address phase from idle and the slot is free, or its value lands in the same clock, or the delay slot cancels
  it. Otherwise it runs as before, holding EX. LWC2 and two-beat loads are unchanged.
- **Interrupts.** `ex_async_ok` already keeps interrupts off a load in EX, so a load that goes out always completes. An
  exception later lets its value land, as on the R3000A.
- **No bus errors.** An error on the slot's read can no longer be taken at the load; the PS1's bus has none
  (`d_HRESP` is 0).
- **Bypass into the operand registers.** The value reaches RD's operand registers (`registers.sv`, below a write from EX)
  as it arrives and while it waits for the write port, not the ALU's forwarding muxes.
- **The RD hold.** An instruction that reads the register (rs or rt) while the value is outstanding waits in RD. The
  instruction RD holds is shown to EX as a bubble: `rd_instruction`, its valid bit and `rd_c_adr` are masked. Without the
  last one the bubble, decoded as SLL, wrote the held instruction's destination with its own value.
- **Cancelling.** Any later write to the register drops the slot. So does a load-class delay slot (a load, MFC0, MFC2 or
  CFC2) to the same register, whether or not its own write lands (a load in its delay slot cancels that one in turn).
  Nothing waits for, or reads, a slot that its delay slot cancels; only an LWL/LWR merge takes its value.
- **LWL/LWR merges** with the value in flight from RD (`rd_merge_dat`), and in EX as it arrives (`sl_ex_merge`, also
  passed straight to `data_memory`'s merge base in that clock).
- **Trace.** In simulation the register-write records go through a queue, so a slot load's record, filled as its value
  arrives, keeps its place in program order.

Faults found by the trace suites on the way (`cpu_trace` 57 of 92 at first):

| Program | Case | Fix |
|---|---|---|
| `random_1` | LWL, then LWR to the same register in its delay slot, then a store of it | The store waited for and read the cancelled LWL's value: a cancelled slot holds nothing and bypasses nothing |
| `posted_stores` | Extra register write in the trace | The bubble's destination (above) |
| `mem_7` | LWR, LWL, LWR to one register, each in the one before's delay slot | The second went out the old way and its own write was cancelled, so nothing wrote the register and the first landed later: a load-class delay slot drops the slot as it leaves EX |
| `random_10` | LWL, then MFC2 to the same register in its delay slot | As `mem_7` |
| `mem_7` | The same, with RD empty as the second load went out | The bypass also looks at the delay slot leaving RD |
| `mem_11` | A load that misses the data cache, then a store, two instructions on, to another address on the same line | `ps1_cpu`'s data cache, below |

**`ps1_cpu`'s data cache** read a line's tag and data in the clock before they were written. A store whose address
phase came in the clock of a fill compared with the line's old tag. If that was the store's own address, the store
"hit" and wrote itself into the line just filled for another address. Before the load slot no access came that soon after a fill. A
write in the clock of a read now passes straight to the read.

Results (2026-12-23), with `POSTED_STORES = 1`:

- With `LOAD_SLOT = 1`: `cpu_trace` 93 of 93 (with the new `load_slot.S`), `system_trace` 71 of 71, `ddr_trace` 61 of 61,
  `ddr_trace_big` 51 of 51.
- With the default parameters: the same four suites pass.
- Snapshots (`ps1_cpu_cycles`, 128 VRAM rows, 32 KB caches, three frames):

| Snapshot | Posted stores | And the load slot | Change |
|---|---|---|---|
| `v2` (Silent Hill, street) | 28.81 fps | 32.13 fps | +11.5% |
| `b7` (Silent Hill, street) | 24.91 fps | 27.88 fps | +11.9% |

Not done yet: a ZedBoard build (timing and space), and the board.

### `ps1_cpu`

Overlapped transfers break the assumption of a free cycle. The scratchpad and the data cache each need the write in
the data phase bypassed to a read of the same word in the same clock (their block RAMs return the old word), and a fill
must not collide with a store's update.

## Risks

- **Timing.** The core's slowest path on rev 1.25 has 1.0 ns to spare of 29.5: from `I_STAT` through the exception logic
  and the forwarding muxes into the multiplier, 28.3 ns. The RD hold starts from registers, but it compares the slot's
  register number with both operands and then stops the fetch, and the slot is one more input to the forwarding muxes.
- **Space.** All 13,300 slices hold something and 93% of the LUTs are used. The slot and the buffer are about 200 flip-flops
  and a few hundred LUTs (an estimate).
- **The other users of the core.** With both parameters 0 the `mips32_1` benches must pass and synthesis must give the same
  cell counts as before.

## Tests to add

- Random programs with random wait states on both ports and forced fetch bubbles, against the reference model.
- A store, then a load or a store at once, at every wait count (the swallowed access).
- A store to the line fetched next, with the buffer full.
- An interrupt on every clock of a slow load, with a handler that saves the loaded register.
- A store that clears an interrupt as the last instruction before the return.
- LW then MFC2, and LW then LWL or LWR, with and without bubbles.
- A load followed by one to four writes to its register while the write port is busy.

## Steps

Each ends with its tests passing and is committed on its own. Step 1 does not touch the core. Steps 2 to 4 change it and need
the user's go-ahead; the R3000A session, which looks after the core, reviewed this plan on 2026-12-20 and its findings are in it.

1. **Counts in simulation (done).** A bench counter for instructions, EX holds by cause and empty EX cycles, on the CPU benchmark
   and one traced program, with what follows each store. It checks the tables above, above all the four clocks an instruction.
   *Done when* the causes add up to the clocks run.
2. **Posted stores.** The buffer, the overlapped address phases, and the bypasses in `ps1_cpu`. *Done when* a run of cached
   stores takes one clock each until the buffer is full, all PS1 suites and the `mips32_1` benches pass, and copies with
   the holdoff fix and the bypass removed fail.
3. **Timing trial for loads.** Only the RD hold and the slot's forwarding input, built for the ZedBoard. *Done when* the
   build says whether they fit.
4. **The load slot.** *Done when* a load that hits takes one clock if its value is not read at once, and every suite passes
   with random wait states.
5. **The board.** Build, timing met, then the same places as
   [revs 1.24 to 1.26](../../../../../iadtm_fpga/xilinx/qmtech_xc7k325t/ps1/doc/PS1_ZEDBOARD.md#revs-124-to-126-the-3d-scenes) were
   measured. *Done when* the frame rates are in that table.

Step 2 can go to the board by itself. If step 3 finds no room, the plan ends there, with the stores' gain.
