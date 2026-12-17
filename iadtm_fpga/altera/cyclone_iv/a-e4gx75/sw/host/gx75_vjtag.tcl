# Author: Kyle D. Gilsdorf
# usage: quartus_stp -t gx75_vjtag.tcl <width> <count> <interval_ms> [write_hex]
set W [lindex $argv 0]; set N [lindex $argv 1]; set T [lindex $argv 2]; set WR [lindex $argv 3]
set hw [lindex [get_hardware_names] 0]
set dev [lindex [get_device_names -hardware_name $hw] 0]
open_device -hardware_name $hw -device_name $dev
for {set i 0} {$i < $N} {incr i} {
  device_lock -timeout 10000
  device_virtual_ir_shift -instance_index 0 -ir_value 1 -no_captured_ir_value
  if {$WR ne "" && $i == 0} {
    set v [device_virtual_dr_shift -instance_index 0 -length $W -dr_value [format %0*s [expr {$W/4}] $WR] -value_in_hex]
  } else {
    set v [device_virtual_dr_shift -instance_index 0 -length $W -value_in_hex]
  }
  device_unlock
  puts "DR [clock milliseconds] $v"
  if {$i < $N-1} { after $T }
}
close_device
