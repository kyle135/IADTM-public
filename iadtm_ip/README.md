
# iadtm_ip_library


reusable rtl (system_verilog/verilog) ip cores for asic and fpga targets. where ip is specific to an fpga or asic target, the design exists in the corresponding `iadtm_fpga` or `iadtm_asic` folder.


## directory_structure

```
iadtm_ip/
├── doc/            # documentation, language specs, ip_xact references
├── inc/            # shared build infrastructure (tools.mk, verilog headers)
├── units/          # ip core library (18 categories)
├── makefile        # top_level help and unit discovery
└── readme.md
```


## build_system


each ip unit has its own `makefile`. from any unit directory, the following targets are available:

| target              | description                |
|---------------------|----------------------------|
| `clean`             | remove build artifacts     |
| `xilinx_all`        | xilinx vivado simulation   |
| `questa_all`        | questasim simulation       |
| `iverilog_all`      | icarus verilog simulation  |
| `synthesize_design` | yosys synthesis            |


to discover all units with makefiles:


```bash
make list_units
```


shared tool paths and simulator configuration are defined in `inc/tools.mk`.


## run_all_uvm_capable_units


use the helper script to discover and run units that include uvm testbench sources:

```bash
./run_uvm_units.sh --list-only
./run_uvm_units.sh
```


useful options:

- `--target <name>`: force a single target for every unit (for example `verilator_uvm_smoke_stable`)
- `--jobs <n>`: run up to n units in parallel (auto_splits verilator build cores across jobs)
- `--total_cores <n>`: override detected host core count used for auto_splitting
- `--stop_on_error`: stop at the first failing unit
- `--limit <n>`: run only the first n discovered units
- `--log_dir <path>`: write logs to a custom directory


## ip_units


### bus_protocols

| unit | description | sub_modules |
|------|-------------|-------------|
| **apb** | amba advanced peripheral bus | apb_memory, apb_memory_interface |
| **avalon** | intel/altera avalon bus interfaces | avalon_memory_mapped, avalon_memory_mapped_traffic_generator, avalon_stream |
| **axim** | axi4 memory_mapped peripherals | axim_axis_dma, axim_bram, axim_fifo, axim_gpio, axim_i2c, axim_master_bfm, axim_spi, axim_sram, axim_uart |
| **axis** | axi4_stream interfaces | axis_buffer, axis_to_axim_dma, axis_to_fifo |
| **wishbone** | wishbone bus architecture | wishbone_arbiter, wishbone_generic_master |


### logic_primitives

| unit | description | sub_modules |
|------|-------------|-------------|
| **basic_combinational_logic** | combinational logic building blocks | bitwise (gray_code), code, logical, unary |
| **basic_synchronous_logic** | sequential logic building blocks | counter, counters, dff, edge_detect, shift_register, synchronizer, toggle_dff |


### processors

| unit | description | sub_modules |
|------|-------------|-------------|
| **cpu** | processor cores | intel_4004, mcs4, mips32_1 (4_stage pipeline with alu, co_processors, data_memory, instruction_decoder, instruction_memory, program_counter, registers) |


### memory

| unit | description | sub_modules |
|------|-------------|-------------|
| **memory** | memory primitives | simple_memory, simple_dual_port_memory, true_dual_port_memory, bram_to_fifo, cache_controller, ecc_memory |
| **fifo** | fifo buffers | synchronous_fifo, asynchronous_fifo, fifo_read_buffer, fifo_write_buffer, fifo_to_axim, fifo_to_axis, fifo_to_bram |


### math_and_dsp

| unit | description | sub_modules |
|------|-------------|-------------|
| **math** | arithmetic units | cordic, fixed_point, floating_point |
| **dsp** | digital signal processing | dds (direct digital synthesizer) |


### cryptography

| unit | description | sub_modules |
|------|-------------|-------------|
| **crypto** | cryptographic engines | crc, ecc_math_engine, sha256_hmac, common |


### display_and_graphics

| unit | description | sub_modules |
|------|-------------|-------------|
| **display** | display interfaces | display_port, hdmi, seven_segment, vga |
| **graphics** | graphics processing | sprite_engine |


### networking

| unit | description | sub_modules |
|------|-------------|-------------|
| **ethernet** | ethernet mac/phy | *(verification phase)* |


### system

| unit | description | sub_modules |
|------|-------------|-------------|
| **system_controller_unit** | system_level control | clock_generator, performance_counter |


## unit_directory_convention

Each IP unit typically follows this layout:

```
units/<category>/<unit>/
├── hdl/        # rtl source (system_verilog / verilog)
├── hvl/        # verification testbenches
├── inc/        # unit_specific include files and parameters
├── doc/        # unit documentation
├── sw/         # associated software (if applicable)
├── syn/        # synthesis scripts
├── makefile    # build and simulation targets
└── readme.md   # unit description and usage
```


## documentation

- **`doc/languages/`** — language specifications (ieee 1364 verilog, ieee 1800 system_verilog, uvm 1800.2, system_rdl 2.0)
- **`doc/ip_xact/`** — ip_xact 2022 user guide
- **`doc/artifacts/`** — architecture diagrams (static_timing_analysis, super_switch)
- **`inc/verilog_headers/`** — shared system_verilog headers (`my_report_server.svh`)

