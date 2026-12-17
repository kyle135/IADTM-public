# Author: Kyle D. Gilsdorf
#----------------------------------------------------------------------------------------
# fifo_asynchronous: Vivado constraints for `make xilinx_impl` (default D = 32, N = 1024)
#----------------------------------------------------------------------------------------
# Write and read clocks, unrelated
create_clock -name wclk -period 4.444 [get_ports i_wclk]
create_clock -name rclk -period 5.000 [get_ports i_rclk]

# Clock-domain crossings: only the Gray-coded pointers cross, each into a two-flop
# synchronizer. Bound each crossing to one period of the faster clock, with no clock
# relationship (datapath only), so a pointer bit cannot arrive a cycle late.
set_max_delay -datapath_only -from [get_clocks wclk] -to [get_clocks rclk] 4.444
set_max_delay -datapath_only -from [get_clocks rclk] -to [get_clocks wclk] 4.444

# The registered Gray pointers (r_gwptr, r_grptr) feed the first synchronizer stage.
# Their bits may arrive at most one faster-clock period apart, so the destination
# never sees a mix of two pointer values that differ in more than one bit.
set_bus_skew -from [get_cells -hier -filter {NAME =~ *r_gwptr_reg*}] \
             -to   [get_cells -hier -filter {NAME =~ *u_sync_gwptr_to_rclk/din_r1_reg*}] 4.444
set_bus_skew -from [get_cells -hier -filter {NAME =~ *r_grptr_reg*}] \
             -to   [get_cells -hier -filter {NAME =~ *u_sync_grptr_to_wclk/din_r1_reg*}] 4.444
