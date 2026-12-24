# Author: Kyle D. Gilsdorf
# Load a bitstream over a JTAG cable on J1 (the board has no USB-JTAG of its own). Run from
# build/<image>/ by "make program".
#   vivado -mode batch -source program.tcl -tclargs <bitstream> [<hw_server url>]
# The FPGA is the only device on the chain. The image is volatile: SW1 or a power cycle
# loads whatever the SPI flash holds.
set bit_file [lindex $argv 0]
set hw_url   [expr {[llength $argv] > 1 ? [lindex $argv 1] : "localhost:3121"}]

open_hw_manager
connect_hw_server -url $hw_url
open_hw_target

set devices [get_hw_devices xc7k325t*]
if {[llength $devices] == 0} {
    error "IADTM: no xc7k325t on the JTAG chain (found: [get_hw_devices])"
}
set device [lindex $devices 0]
current_hw_device $device
refresh_hw_device -update_hw_probes false $device
set_property PROGRAM.FILE $bit_file $device
program_hw_devices $device
refresh_hw_device -update_hw_probes false $device
puts "IADTM: programmed $device with $bit_file"

close_hw_target
disconnect_hw_server
close_hw_manager
