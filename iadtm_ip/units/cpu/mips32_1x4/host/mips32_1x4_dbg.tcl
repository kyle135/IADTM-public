# Author: Kyle D. Gilsdorf
# mips32_1x4 JTAG debug (HW-017): scan server for mips32_1x4_dbg.py.
#
# usage: quartus_stp -t mips32_1x4_dbg.tcl <width> [hardware match] [device match] [instance]
#
# Opens the first JTAG cable whose name contains <hardware match> and the first device on
# it whose name contains <device match> (empty: the first of each), locks it, selects
# virtual JTAG node <instance> (default 0), prints "READY <cable> | <device>", then reads
# commands from stdin, one per line:
#   S <hex>   shift <width> bits (exactly <width>/4 hex digits, MSB first) through the
#             node's DR; prints "R <hex>", the bits captured
#   Q         unlock, close and exit
# Errors print "ERR <message>".
set W        [lindex $argv 0]
set HW_MATCH [lindex $argv 1]
set DV_MATCH [lindex $argv 2]
set INST     [lindex $argv 3]
if {$INST eq ""} { set INST 0 }
fconfigure stdout -buffering line

if {[catch {get_hardware_names} cables]} { puts "ERR no JTAG cable: $cables"; exit 1 }
set hw ""
foreach h $cables {
  if {$HW_MATCH eq "" || [string first $HW_MATCH $h] >= 0} { set hw $h; break }
}
if {$hw eq ""} { puts "ERR no JTAG cable matches '$HW_MATCH' ($cables)"; exit 1 }

if {[catch {get_device_names -hardware_name $hw} devices]} { puts "ERR no device on $hw: $devices"; exit 1 }
set dev ""
foreach d $devices {
  if {$DV_MATCH eq "" || [string first $DV_MATCH $d] >= 0} { set dev $d; break }
}
if {$dev eq ""} { puts "ERR no device matches '$DV_MATCH' on $hw"; exit 1 }

if {[catch {
  open_device -hardware_name $hw -device_name $dev
  device_lock -timeout 10000
  device_virtual_ir_shift -instance_index $INST -ir_value 1 -no_captured_ir_value
} msg]} { puts "ERR $msg"; exit 1 }
puts "READY $hw | $dev"

while {[gets stdin line] >= 0} {
  set op [lindex $line 0]
  if {$op eq "S"} {
    if {[catch {
      set v [device_virtual_dr_shift -instance_index $INST -length $W -dr_value [lindex $line 1] -value_in_hex]
    } msg]} {
      puts "ERR $msg"
    } else {
      puts "R $v"
    }
  } elseif {$op eq "Q"} {
    break
  }
}
catch { device_unlock }
catch { close_device }
