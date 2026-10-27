# IADTM IP Library

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../ISSUES.md).

This repository contains reusable RTL and verification components for the IADTM IP library.

## Unit Maturity Summary

Maturity records the highest evidence demonstrated for a unit:

| Level | Required evidence |
|---|---|
| **Stub** | Interface or safe-output placeholder only |
| **Behavioral** | Intended behavior exists, but no passing directed regression is recorded |
| **Simulation Verified** | A repeatable directed or constrained-random regression passes |
| **Synthesized** | The maintained sources complete synthesis for a named target/tool |
| **Timing Closed** | Place-and-route and static timing pass documented constraints |
| **Hardware Verified** | Successful operation is recorded on the named physical target |
| **Unassessed** | Repository evidence has not yet been classified |

Catalog entries with an explicit maturity label use this evidence ladder.
Entries without one are **Unassessed**; the legacy symbols below describe
development planning only and must not be interpreted as verification evidence.

Development markers: ✅ implementation tracked as complete; 🚧 in progress;
🔧 partial; ❌ not started.

## Units

### AHB
- ✅ [ahb](units/ahb/README.md)
  - ✅ [ahb_arbiter](units/ahb/ahb_arbiter/README.md)
  - ✅ [ahb_to_axim](units/ahb/ahb_to_axim/README.md) — AHB-Lite slave to AXI4-Lite master bridge; directed regression now passes with 13/13 checks under Verilator 5.052, including word/byte/halfword writes, reads, and back-to-back transactions
  - ✅ [periph_top](units/ahb/periph_top/README.md)
  - 🔧 [ahb_direct_mapped_cache](units/ahb/ahb_direct_mapped_cache/README.md) (AHB-Lite wrapper around a direct-mapped write-back cache; smoke TB now covers hit, miss, dirty-line eviction, delayed-memory timing, reset recovery, busy-cycle protocol behavior, and follow-on transaction handling)

### APB
- ✅ [apb](units/apb/README.md)
  - ✅ [apb_decoder](units/apb/apb_decoder/README.md) — **Simulation Verified** parameterized one-master, N-slave APB decoder (base/mask windows, board-compatible default map, SLVERR for unmapped addresses)
  - ✅ [apb_memory](units/apb/apb_memory/README.md)
  - ✅ [apb_memory_interface](units/apb/apb_memory_interface/README.md)
  - ✅ [apb_ps2_controller](units/apb/apb_ps2_controller/README.md)
  - ✅ [apb_spi](units/apb/apb_spi/README.md)
  - ✅ [apb_uart](units/apb/apb_uart/README.md)
  - ✅ [apb_vga](units/apb/apb_vga/README.md)
  - ✅ [apb_i2c](units/apb/apb_i2c/README.md) — Register map and interrupt behavior documented; protocol-level WRITE/READ regression against a companion `i2c_slave` model added alongside the APB register smoke test
  - ✅ [apb_sdram](units/apb/apb_sdram/README.md) — Register map, command lifecycle, and `SD_ASYNC` CDC modes documented; protocol-level WRITE/READ regression plus a second `SD_ASYNC=1` instance exercising the toggle-handshake crossing added alongside the APB register smoke test
  - ✅ [apb_sdcard](units/apb/apb_sdcard/README.md) — Protocol-level regression added against an in-testbench SD-card model (real CRC7/CRC16): R48/R136 command responses and CMD17/CMD24 4-bit data blocks; found and fixed a response-CRC7 bit-range bug in `sd_sdio_core`

### Avalon
- ✅ avalon
  - ✅ [avalon_memory_mapped](units/avalon/avalon_memory_mapped/README.md)
  - ✅ [avalon_stream](units/avalon/avalon_stream/README.md)
  - 🔧 [avalon_memory_mapped_traffic_generator](units/avalon/avalon_memory_mapped_traffic_generator/README.md) — **Behavioral**; Avalon-MM read and write bursts of 1-128 beats, performance counters and the `cfg_transaction` encoding are implemented and tested against a bursting slave with back-pressure; no read-back compare yet

### AXI / AXI-Stream
- ✅ axim
  - ✅ [axim_axis_dma](units/axim/axim_axis_dma/README.md)
  - ✅ [axim_bram](units/axim/axim_bram/README.md)
  - ✅ [axim_fifo](units/axim/axim_fifo/README.md)
  - ✅ [axim_gpio](units/axim/axim_gpio/README.md)
  - ✅ [axim_i2c](units/axim/axim_i2c/README.md)
  - ✅ [axim_spi](units/axim/axim_spi/README.md)
  - 🔧 [axim_sram](units/axim/axim_sram/README.md) — **Simulation Verified** AXI4-Lite slave (D = 16/32/64, byte strobes, SLVERR outside the window) for a 16-bit external SRAM, on the `sram_controller` strobe core with wait-state insertion; still 🔧 pending hardware/ASIC bring-up
  - 🔧 [axim_uart](units/axim/axim_uart/README.md) — **Simulation Verified (untested in this environment)** working AXI4 slave register file (new; was fully undriven before) driving TX/RX via shared `peripheral/uart` IP; RX fixed 9600 8N1 by design, parity/5-8 bit widths on TX still open
  - ✅ [axim_vga](units/axim/axim_vga/README.md)
  - ✅ [axim_master_bfm](units/axim/axim_master_bfm/README.md)
- ✅ axis
  - ✅ [axis_buffer](units/axis/axis_buffer/README.md)
  - ✅ [axis_to_axim_dma](units/axis/axis_to_axim_dma/README.md)
  - ✅ [axis_to_fifo](units/axis/axis_to_fifo/README.md)

### Basic Logic
- ✅ [basic_combinational_logic](units/basic_combinational_logic/README.md)
  - ✅ [bit_wise](units/basic_combinational_logic/bit_wise/README.md)
  - ✅ [gray_code](units/basic_combinational_logic/code/gray_code/README.md)
  - ✅ [decoder](units/basic_combinational_logic/decoder/README.md)
  - ✅ [encoder](units/basic_combinational_logic/encoder/README.md)
  - ✅ [logical](units/basic_combinational_logic/logical/README.md)
  - ✅ [parallel_in_serial_out](units/basic_combinational_logic/parallel_in_serial_out/README.md)
  - ✅ [serial_in_parallel_out](units/basic_combinational_logic/serial_in_parallel_out/README.md)
  - ✅ [unary](units/basic_combinational_logic/unary/README.md)
- ✅ basic_synchronous_logic
  - ✅ [clock_divider](units/basic_synchronous_logic/clock_divider/README.md)
  - ✅ [counter](units/basic_synchronous_logic/counter/README.md)
  - ✅ [dff](units/basic_synchronous_logic/dff/README.md)
  - ✅ [edge_detect](units/basic_synchronous_logic/edge_detect/README.md)
  - ✅ [even_counter](units/basic_synchronous_logic/even_counter/README.md)
  - ✅ [odd_counter](units/basic_synchronous_logic/odd_counter/README.md)
  - ✅ [ring_counter](units/basic_synchronous_logic/ring_counter/README.md)
  - ✅ [shift_register](units/basic_synchronous_logic/shift_register/README.md)
  - ✅ synchronizer
    - ✅ [hand_shake_synchronizer](units/basic_synchronous_logic/synchronizer/hand_shake_synchronizer/README.md)
    - ✅ [two_stage_synchronizer](units/basic_synchronous_logic/synchronizer/two_stage_synchronizer/README.md)
  - ✅ [toggle_dff](units/basic_synchronous_logic/toggle_dff/README.md)

### Cache / CPU / Crypto
- ✅ [cache](units/cache/README.md)
  - ✅ [direct_mapped_cache_controller](units/cache/direct_mapped_cache_controller/README.md)
- ✅ cpu
  - ✅ [mips32_1](units/cpu/mips32_1/README.md)
    - ✅ [alu](units/cpu/mips32_1/alu/README.md)
    - ✅ [coprocessor_0](units/cpu/mips32_1/coprocessor_0/README.md)
    - ✅ [coprocessor_1](units/cpu/mips32_1/coprocessor_1/README.md)
    - ✅ [data_memory](units/cpu/mips32_1/data_memory/README.md)
    - ✅ [instruction_decoder](units/cpu/mips32_1/instruction_decoder/README.md)
    - ✅ [instruction_memory](units/cpu/mips32_1/instruction_memory/README.md)
    - ✅ [memory_management_unit](units/cpu/mips32_1/memory_management_unit/README.md)
    - ✅ [program_counter](units/cpu/mips32_1/program_counter/README.md)
    - ✅ [registers](units/cpu/mips32_1/registers/README.md)
    - ✅ [sw](units/cpu/mips32_1/sw/README.md)
  - 🔧 [mips32_1x1](units/cpu/mips32_1x1/README.md)
  - 🚧 [mips32_1x2](units/cpu/mips32_1x2/README.md)
  - 🚧 [mips32_1x4](units/cpu/mips32_1x4/README.md)
  - ✅ [mos_6502](units/cpu/mos_6502/README.md)
    - ✅ [sw](units/cpu/mos_6502/sw/README.md)
  - ✅ [zil_z80](units/cpu/zil_z80/README.md)
  - 🔧 [mot_68000](units/cpu/mot_68000/README.md) — **Timing Closed** on the ML505's XC5VLX50T-1 (ISE 14.7) at a 16.67 MHz CPU clock; Gates 0-11 complete, passing under Icarus and Verilator. Every 68000 instruction executes in every addressing mode, checked by a vasm-assembled self-checking suite (`make regression`) and by the third-party MCL68 opcode test (23 documented EASy68K errata). The core includes the full exception and interrupt model (Gate 8: vector-table reset, long bus/address-error frames, 7-level interrupts with IACK/autovector/spurious, trace, user/supervisor) and bus fidelity at half-clock resolution (Gate 9: S0-S7 cycles with wait states and byte lanes, /BERR+/HALT rerun, M6800 E/VMA, /BR-/BG-/BGACK arbitration, double bus fault). Gate 11: zero-warning Verilator lint; OSU018 standard cells meet timing pre-layout, and the gate-level netlist passes the software regression. Next: Gate 12 system bring-up; see the unit README's Remaining Work.
  - 🚧 [ricoh_5a22](units/cpu/ricoh_5a22/README.md) — **Simulation Verified** 65C816-based SNES CPU core; Gates 0-6 and 7A complete (register file, 256-opcode decoder, ALU, emulation-mode and native-mode execution with 8/16-bit M/X widths, all 65816 addressing modes, relocatable direct page, long jumps, block moves, the full 65816 instruction set, and /NMI, /IRQ, /ABORT, BRK, COP, and WAI with emulation and native frames). Passes a 283-check directed regression and the Klaus Dormann 6502 functional test; cycle-exact timing (Gate 7B) and verification, synthesis, and SNES integration (Gates 8-12, through DMA/HDMA) remain (`FEAT-035`).
  - ✅ [huc_6280](units/cpu/huc_6280/README.md) (core complete; board-level PC Engine integration pending)
- ✅ crypto
  - akw1 (NIST AES Key Wrap/Unwrap)
  - ✅ [crc](units/crypto/crc/README.md)
  - FIPS 46 (DES)
  - FIPS 46-3 (Triple DES)
  - FIPS 180‑4 (Secure Hash Standard) specifies seven SHA‑2 algorithms
    - SHA‑224 (224‑bit digest)
    - SHA‑256 (256‑bit digest)
    - SHA‑384 (384‑bit digest)
    - SHA‑512 (512‑bit digest)
    - SHA‑512/224 (224‑bit digest from SHA‑512)
    - SHA‑512/256 (256‑bit digest from SHA‑512)
  - FIPS 202 (SHA-3 Standard)
    - SHA3‑224
    - SHA3‑256
    - SHA3‑384
    - SHA3‑512
  - ✅ [sha_256_hmac](units/crypto/sha256_hmac/README.md)
  - ✅ [common](units/crypto/common/README.md)
  - ❌ ecc_math_engine
  - ❌ aes_gcm1
  - ❌ aes_gcm2
  - ❌ aes_gcm3

### Display / DSP / Ethernet
- ✅ display
  - ✅ [seven_segment](units/display/seven_segment/README.md)
  - ✅ [vga](units/display/vga/README.md)
  - 🔧 [hdmi](units/display/hdmi/README.md) — **Behavioral** video/TMDS prototype (DVI mode, persistent DC-balance via the `dvi` TMDS encoder, self-checking bench); pseudo-serial output and no data islands
  - 🔧 [display_port](units/display/display_port/README.md) — **Behavioral** link prototype with standard 8b/10b lane encoding and a self-checking bench; AUX, scrambling, and physical link training remain incomplete
  - ✅ [dvi](units/display/dvi/README.md) — **Synthesized**; real TMDS encoder (DC-balance/running-disparity) plus a 10:1 serializer, passing simulation regression and clean under XST. Not the right unit for boards (e.g. ml505) whose DVI connector is fed by a Chrontel CH7301C rather than raw TMDS - that driver is board-local (chip-specific, not reusable IP): see `iadtm_fpga/xilinx/ml505_xc5vlx50t/ip/ch7301c`
- ✅ dsp
  - ✅ [dds](units/dsp/dds/README.md)
  - ✅ [phase_generator](units/dsp/phase_generator/README.md)
  - ✅ [sat_res](units/dsp/sat_res/README.md) — **Simulation Verified** signed resize with saturation and an overflow flag, as a module and as includable functions
- ✅ [ethernet](units/ethernet/README.md)

### FIFO / Graphics / Math / Memory
- ✅ fifo
  - ✅ [fifo_asynchronous](units/fifo/fifo_asynchronous/README.md)
  - ✅ [fifo_synchronous](units/fifo/fifo_synchronous/README.md)
  - ✅ [fifo_to_axim](units/fifo/fifo_to_axim/README.md)
  - ✅ [fifo_to_axis](units/fifo/fifo_to_axis/README.md)
  - ✅ [fifo_to_bram](units/fifo/fifo_to_bram/README.md)
- ❌ graphics
  - ❌ [sprite_engine](units/graphics/sprite_engine/README.md) — **Stub**
- ✅ math
  - ✅ [fixed_point](units/math/fixed_point/readme.md)
    - ✅ [add](units/math/fixed_point/add/readme.md)
    - ✅ [compare](units/math/fixed_point/compare/readme.md)
    - ✅ [cordic](units/math/fixed_point/cordic/README.md)
      - ✅ `cordic_stage` - Single-Stage rotation
      - ✅ `cordic_rotate` - Multi-Stage rotation
    - ✅ [count_leading](units/math/fixed_point/count_leading/readme.md)
    - ✅ [divide](units/math/fixed_point/divide/readme.md)
    - ✅ [exponentiate](units/math/fixed_point/exponentiate/readme.md)
    - ✅ [fused_multiply_add](units/math/fixed_point/fused_multiply_add/README.md)
    - ✅ [multiply](units/math/fixed_point/multiply/readme.md)
    - ✅ [shift_rotate](units/math/fixed_point/shift_rotate/readme.md)
    - ✅ [square_root](units/math/fixed_point/square_root/README.md)
    - ✅ [trigonometric](units/math/fixed_point/trigonometric/README.md)
      - ✅ `sine`
      - ✅ `cosine`
      - ✅ `tangent`
      - ✅ `cosecant`
      - ✅ `secant`
      - ✅ `cotangent`
      - ✅ `angle_reduction`
      - ✅ `undefined_detector`
      - ✅ [cos_wave](units/math/fixed_point/trigonometric/cos_wave/README.md)
      - ✅ [sin_wave](units/math/fixed_point/trigonometric/sin_wave/README.md)
  - ✅ [floating_point](units/math/floating_point/README.md)
    - ✅ [add_subtract](units/math/floating_point/add_subtract/README.md)
    - ✅ [compare](units/math/floating_point/compare/README.md)
    - ✅ [divide](units/math/floating_point/divide/README.md)
    - ✅ [multiply](units/math/floating_point/multiply/README.md)
  - ✅ vector
    - ✅ [vector_rotation](units/math/vector/vector_rotation/README.md)
    - ✅ [vectoring](units/math/vector/vectoring/README.md)
- ✅ memory
  - 🧪 [ddr_arb](units/memory/ddr_arb/README.md) — **Simulation Verified** by a 21-test directed regression
  - ✅ [bram_to_fifo](units/memory/bram_to_fifo/README.md)
  - ✅ [ecc_memory](units/memory/ecc_memory/README.md)
  - ✅ [simple_dual_port_memory](units/memory/simple_dual_port_memory/README.md)
  - ✅ [true_dual_port_memory](units/memory/true_dual_port_memory/README.md)

### Peripheral / Wishbone
- ✅ peripheral
  - ❌ [can] Not started
  - ✅ [i2c](units/peripheral/i2c/README.md)
  - ✅ [sdram](units/peripheral/sdram/README.md)
  - ✅ [spi](units/peripheral/spi/README.md)
  - ✅ [uart](units/peripheral/uart/README.md)
- ✅ [wishbone](units/wishbone/README.md)
  - ✅ [wishbone_arbiter](units/wishbone/wishbone_arbiter/README.md)
  - ✅ [wishbone_generic_master](units/wishbone/wishbone_generic_master/README.md)
