# Author: Kyle D. Gilsdorf
# Loads Greek's DDR test (consoles/greek/sw/ddrtest) over Ethernet again and again while it runs, so that each load resets Greek in the
# middle of its writes, and looks over the USB-JTAG (J17) whether it says each time that every word is where it belongs. The
# loader runs already, with the bitstream (make loader).
#   xsdb ps7_net_resets.tcl <ddrtest.bin> <times> [<board> [<hw_server url> [<bitstream>]]]
# With a bitstream: that too each time, before the program
lassign $argv program times board hw_url bit
if {$board eq ""} { set board 192.168.77.2 }
if {$hw_url eq ""} { set hw_url "localhost:3121" }
set tool [file join [file dirname [file normalize [info script]]] .. net ps7_net.py]
# What the last run has said is wiped first: if Greek doesn't start, that mustn't look like an answer
set empty $program.empty
set f [open $empty wb]; puts -nonewline $f [string repeat "\0" 64]; close $f
if {[catch {connect -url tcp:$hw_url}]} { connect }
targets -set -nocase -filter {name =~ "*Cortex-A9*#0"}
set bad 0
set least 0
for {set n 0} {$n <= $times} {incr n} {
    exec python3 $tool --board $board send {*}$bit $empty@10080000 $program@10000000
    after [expr {100 + int(rand() * 100)}]
    stop
    set said [mrd -value 0x10080000 7]
    con
    lassign $said alive rounds wrong at want is sum
    # The sum may still be that of the round before, if this was read while the program wrote it
    if {$alive == 0x44445254 && $rounds > 0 && $wrong == 0 && $sum in [list [expr {~$rounds & 0xFFFFFFFF}] [expr {~($rounds - 1) & 0xFFFFFFFF}]]} {
        if {!$least || $rounds < $least} { set least $rounds }
    } else {
        incr bad
        puts [format "IADTM: after %d resets: %s" $n [lmap w $said {format %08X $w}]]
        if {$bad == 5} { break }
    }
    if {$n && $n % 50 == 0} { puts "IADTM: $n resets, $bad times wrong"; flush stdout }
}
file delete $empty
disconnect
if {$bad} { puts "FAIL: $bad times not right; the board needs a new start (make loader)"; exit 1 }
puts "PASS: $times [expr {$bit eq "" ? "resets" : "bitstreams"}] in the middle of writes, every word right; at least $least rounds of 64 words each time"
exit 0
