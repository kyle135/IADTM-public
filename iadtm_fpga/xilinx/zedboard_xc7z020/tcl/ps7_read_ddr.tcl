# Author: Kyle D. Gilsdorf
# Read words of the ZedBoard's PS DDR into a file while the PL runs, over the USB-JTAG (J17), after
# ps7_program.tcl. Nothing is reset or changed: the A9 has been stopped since then, with its caches off.
#   xsdb ps7_read_ddr.tcl <file> <hexaddr> <words> [<hw_server url>]
lassign $argv file addr words hw_url
if {$hw_url eq ""} { set hw_url "localhost:3121" }
if {[catch {connect -url tcp:$hw_url}]} { connect }
targets -set -nocase -filter {name =~ "*Cortex-A9*#0"}
mrd -bin -file $file $addr $words
puts "IADTM: read $words words from $addr to $file"
disconnect
