# aor3000 - aoR3000 MIPS I Core

This unit packages the upstream aoR3000 core as an IADTM CPU IP block. The
imported RTL under `hdl/` is upstream apart from declaration order (see
[ASIC Preparation](#asic-preparation)), seven options whose defaults keep the
upstream behavior (see [PS1 Options](#ps1-options)), and four COP0 corrections that
make it follow the R3000 (see [COP0 Fixes](#cop0-fixes)); its original BSD license is
preserved in [LICENSE](LICENSE).

## Current Status

The complete upstream RTL hierarchy is integrated and lint-clean under
Verilator. The initial Avalon regression proves reset initiates a four-word
instruction fetch from the MIPS reset vector. Instruction retirement, data
loads/stores, interrupt delivery, TLB behavior, and cache/burst corner cases
remain outside the current verified baseline for the upstream configuration. The
PS1 configuration (all seven options on) is checked instruction by instruction, COP0,
exceptions, interrupts, instruction-cache flushes and COP2 transfers included, by the
PS1 unit's `make cpu_trace`
([PS1 Gate 1](../../consoles/ps1/doc/PS1_GATES.md#gate-1-cpu-instruction-correctness)).

## Interface

The top module is `aoR3000`. It accepts `clk`, active-low `rst_n`, and a
6-bit interrupt vector. Instruction and data transactions share an Avalon
Memory-Mapped master interface:

- Outputs: `avm_address`, `avm_writedata`, `avm_byteenable`, `avm_burstcount`,
  `avm_write`, `avm_read`
- Inputs: `avm_waitrequest`, `avm_readdatavalid`, `avm_readdata`

A `cache_control` output (added 2026-11-14) carries the PS1 cache-control register
when `CACHE_CONTROL` is set, and reads 0 otherwise. A COP2 port (added 2026-11-14:
`cop2_reg_adr`, `cop2_cn`, `cop2_wr`, `cop2_rd`, `cop2_wdat` and `cop2_rdat` for register
transfers, `cop2_cmd` and `cop2_cmd_valid` for commands, `cop2_busy`) carries COP2
traffic when `COP2_ENABLE` is set; tie `cop2_rdat` and `cop2_busy` to 0 otherwise.

## PS1 Options

Seven parameters on `aoR3000`, added on 2026-11-14, turn the R3000 into the PS1's CPU
(LSI CW33300, an R3000A without TLB or data cache) as DuckStation models it. The
defaults are the upstream behavior; `ps1_cpu` sets all seven.

| Parameter | Default | PS1 | Effect when set to the PS1 value | Files |
|---|---|---|---|---|
| `TLB_ENABLE` | 1 | 0 | No address translation: kuseg, kseg0 and kseg1 map to `vaddr & 0x1FFFFFFF`, kseg2 passes through untranslated, and no access takes a TLB exception. The TLB RAM and TLB instructions remain. | `pipeline_if.v`, `pipeline_mem.v` |
| `DATA_CACHE_ENABLE` | 1 | 0 | Every data load and store goes to memory. The isolated-cache (`SR.IsC`) paths are unchanged: isolated stores still never reach the bus. | `pipeline_mem.v` |
| `LOAD_DELAY_SLOT` | 0 | 1 | The instruction after a load or an MFC0 reads the target's value from before it (the load's own `rt` operand); an LWL/LWR merging into that register takes the pending load. A load in another load's delay slot cancels the first, as in DuckStation. Loads still stall the pipeline until their data arrives. | `pipeline_rf.v` |
| `MULDIV_REPLACE` | 0 | 1 | A MULT/MULTU/DIV/DIVU replaces a multiply or divide still running, and MTHI/MTLO keep it from writing their half, so the later write wins. Upstream, a running DIV writes HI/LO when it finishes, over anything written since. | `block_muldiv.v` |
| `PRID` | `0x00000230` | `0x00000002` | The value MFC0 reads from COP0 register 15. | `block_cp0.v` |
| `COP2_ENABLE` | 0 | 1 | With `SR.CU2` set, MFC2/CFC2 (delayed like loads under `LOAD_DELAY_SLOT`), MTC2/CTC2, LWC2/SWC2 and COP2 commands reach the COP2 port instead of raising Coprocessor Unusable; the CU2 check is made when the instruction leaves register fetch, so the second instruction after an MTC0 to SR is the first to see a new CU2. Reads come straight from `cop2_rdat` in the memory stage, MTC2/CTC2 write as they pass it, SWC2 stores `cop2_rdat`, and LWC2 writes the loaded word when it arrives. A COP2 instruction waits in register fetch while `cop2_busy` is set, or while a command is leaving execute that cycle. Other COP2 forms (BC2) still raise Coprocessor Unusable. | `pipeline_rf.v`, `pipeline_exe.v`, `pipeline_mem.v` |
| `CACHE_CONTROL` | 0 | 1 | The PS1 cache-control register (`0xFFFE0130`) lives in the core: a store to it takes effect as it executes, `SR.IsC` or not, and the `cache_control` output lets the system read it back. Bit 11 enables the instruction cache (clear at reset: every fetch is uncached). With `SR.IsC` set and bit 2 (tag test) set, a store invalidates the instruction-cache line its address selects: the four one-word entries at index `addr[10:4]`, through 512 valid bits kept in registers beside the cache RAM. Isolated stores still never reach the bus, and with bit 2 clear they change nothing. | `pipeline_if.v`, `pipeline_mem.v` |

## COP0 Fixes

The PS1 unit's Gate 3 programs (2026-11-14) found four places where upstream aoR3000's
COP0 does not follow the R3000. They are fixed for every configuration, since they are
departures from the architecture the core implements, not PS1 options:

- **BadVAddr on address errors.** It was loaded only by TLB exceptions. AdEL and AdES
  now load it: with the data address for a misaligned or user-mode load or store
  (`pipeline_exe.v` carries it in `exe_badvpn`), and with the PC for a misaligned or
  user-mode fetch. EntryHi and Context are still loaded only by TLB exceptions.
- **Cause write mask.** MTC0 wrote Cause.BD, CE and ExcCode; only IP[1:0] are writable.
- **Software interrupts survive exceptions.** Exception entry cleared Cause.IP[1:0];
  only MTC0 changes them.
- **Cause.BD and EPC in every delay slot.** BD and EPC = the branch were set only after
  a taken branch. A new `exe_slot`/`mem_slot` pair tracks every branch and jump, taken
  or not, so an exception in a not-taken branch's delay slot, and an interrupt taken
  at one, report BD and the branch.

Still as upstream: Cause.ExcCode resets to 31, COP0 has the TLB registers and not the
R3000A debug registers (r3, r5-r7, r9, r11), and COP1 and COP3 instructions always
raise Coprocessor Unusable (COP2 too, unless `COP2_ENABLE` is set).

## Verification

Run `make verilator_lint` to lint the complete upstream RTL hierarchy. Run
`make verilator_avalon_smoke` to verify that reset causes a four-word Avalon
read burst from physical address `32'h1FC0_0000`; the testbench responds with
MIPS NOPs through an always-ready memory model.

The next regression should use an Avalon responder that models returned-burst
timing precisely enough to prove instruction retirement and a data-store
transaction, before adding interrupt and MMU coverage. The Avalon smoke builds the
default (upstream) configuration and still passes with the PS1 options in place.

## ASIC Preparation

`make librelane_prepare` elaborates `aoR3000` with yosys-slang. The upstream RTL
reads signals before it declares them, so the Makefile sets
`LIBRELANE_SLANG_OPTS := --allow-use-before-declare`. That option does not cover
parameters, so six files were reordered on 2026-11-01 (VER-018), with no change in
behavior: `pipeline/pipeline_if.v` and `pipeline/pipeline_mem.v` declare their
state-encoding `localparam`s after the port list instead of after first use, and the
four `model/model_*.v` files (two RAMs, the FIFO and the multiplier) take their
`parameter`s in a `#( ... )` header instead of the module body. The Avalon smoke still passes.
