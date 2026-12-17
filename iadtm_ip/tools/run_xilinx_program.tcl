# Author: Kyle D. Gilsdorf
#----------------------------------------------------------------------------------------
# Load a bitstream into an FPGA over JTAG with the Vivado hardware manager.
#
# vivado -mode batch -source run_xilinx_program.tcl -tclargs \
#     <bitstream> <part> [<hw_server url>]
#
# Programs the first device on the chain whose PART the given part starts with (for
# xc7z020clg484-1, the xc7z020; the chain's ARM DAP and other devices are skipped).
# Vivado starts hw_server on localhost:3121 if none is running. The load is volatile.
#----------------------------------------------------------------------------------------
if {[llength $argv] < 2} {
    error "usage: run_xilinx_program.tcl <bitstream> <part> \[<hw_server url>\]"
}
set bit_file [lindex $argv 0]
set part     [lindex $argv 1]
set hw_url   [expr {[llength $argv] > 2 ? [lindex $argv 2] : "localhost:3121"}]
if {![file isfile $bit_file]} {
    error "\[xilinx_program\] missing bitstream: $bit_file (run make xilinx_bit)"
}

open_hw_manager
connect_hw_server -url $hw_url
open_hw_target

set device ""
foreach candidate [get_hw_devices] {
    set device_part [get_property PART $candidate]
    if {$device_part ne "" && [string match "${device_part}*" $part]} {
        set device $candidate
        break
    }
}
if {$device eq ""} {
    error "\[xilinx_program\] no device for $part on the JTAG chain (found: [get_hw_devices])"
}
current_hw_device $device
refresh_hw_device -update_hw_probes false $device
set_property PROGRAM.FILE $bit_file $device
# A probe file beside the bitstream (debug cores, written by xilinx_bit) is loaded too.
set ltx_file "[file rootname $bit_file].ltx"
if {[file isfile $ltx_file]} {
    set_property PROBES.FILE $ltx_file $device
    set_property FULL_PROBES.FILE $ltx_file $device
} else {
    set_property PROBES.FILE {} $device
    set_property FULL_PROBES.FILE {} $device
}
program_hw_devices $device
refresh_hw_device -update_hw_probes false $device
puts "\[xilinx_program\] programmed $device with $bit_file"

close_hw_target
disconnect_hw_server
close_hw_manager
