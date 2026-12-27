# Author: Kyle D. Gilsdorf
# The memory port (hdl/qk7_ddr3_hp.sv): for every image that has one, wherever it is in the
# design, besides qmtech_xc7k325t.xdc. The DDR3 pins, their I/O standards, the internal VREF
# and the controller's own timing come with the generated controller (mig/ddr3_mig.prj).
#
# The console's clock and the controller's 100 MHz come from the same oscillator, so Vivado
# times the paths between them unless told otherwise. Only the paths named here may cross;
# another one would fail timing and show itself.

## The five FIFOs of each port (qk7_async_fifo). A pointer's bits must arrive within one
## 10 ns clock of each other, or the far side could see two steps at once; a word must be
## through its RAM before its pointer is through two flip-flops. The top bit of a Gray
## pointer is the binary one's, so synthesis may take either flip-flop.
set_max_delay -datapath_only 10.000 \
    -from [get_cells -hierarchical -filter {NAME =~ *u_hp?/u_*_fifo/r_wgray_reg* || NAME =~ *u_hp?/u_*_fifo/r_wbin_reg*}] \
    -to   [get_cells -hierarchical -filter {NAME =~ *u_hp?/u_*_fifo/*r_wgray_meta_reg*}]
set_max_delay -datapath_only 10.000 \
    -from [get_cells -hierarchical -filter {NAME =~ *u_hp?/u_*_fifo/r_rgray_reg* || NAME =~ *u_hp?/u_*_fifo/r_rbin_reg*}] \
    -to   [get_cells -hierarchical -filter {NAME =~ *u_hp?/u_*_fifo/r_rgray_meta_reg*}]
# The words' RAM cells: by type, as the LUTs of their write enables carry the same name and
# are no start points (one of those and Vivado drops the whole line), and without u_bridge/,
# which Vivado leaves out of the names of the RAMs it infers.
set_max_delay -datapath_only 10.000 \
    -from [get_cells -hierarchical -filter {NAME =~ *u_hp?/u_*_fifo/r_mem_reg* && REF_NAME =~ RAM*}]
# On the way back (u_r_fifo, u_b_fifo) the console's logic is behind the RAM. Its flip-flops use
# a word one and a half of its clocks after the write or later (EARLY in qk7_async_fifo): 25 ns
# at 60 MHz, the fastest console clock. This line, being later, counts for them.
set_max_delay -datapath_only 20.000 \
    -from [get_cells -hierarchical -filter {(NAME =~ *u_hp?/u_r_fifo/r_mem_reg* || NAME =~ *u_hp?/u_b_fifo/r_mem_reg*) && REF_NAME =~ RAM*}]

## The console side's reset: a reset synchroniser
set_false_path -to [get_pins -hierarchical -filter {NAME =~ *r_arst_sync_reg*/CLR}]

## The JTAG loader (qk7_jtag_mem). Its clock (up to 30 MHz) meets the other two only in
## toggles into synchronisers and in values that stand still when they are used.
create_clock -period 33.333 -name jtag_mem_drck [get_pins -hierarchical -filter {NAME =~ *u_jtag_mem/u_bscan/DRCK}]
set_clock_groups -asynchronous -group [get_clocks { jtag_mem_drck }]
