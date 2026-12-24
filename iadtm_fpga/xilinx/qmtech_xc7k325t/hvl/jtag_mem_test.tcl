# Author: Kyle D. Gilsdorf
# tcl/jtag_mem.tcl against hdl/qk7_jtag_mem.sv in simulation (jtag_mem_tb.sv):
#   tclsh jtag_mem_test.tcl <simulation> <directory for its files>
lassign $argv sim dir
source [file join [file dirname [file normalize [info script]]] jtag_pipe.tcl]

proc bytes {n seed} {
    expr {srand($seed)}
    set s ""
    for {set i 0} {$i < $n} {incr i} { append s [binary format c [expr {int(rand() * 256)}]] }
    return $s
}
proc save {name data} { set f [open $name wb]; puts -nonewline $f $data; close $f }
proc peek {adr} { expr "0x[ask P [format %x $adr]]" }

set IADTM_LIB 1
source [file join $here .. tcl jtag_mem.tcl]

# Before calibration it says so
check "not calibrated is an error" [expr {[catch {jm::check} msg] && [string match "*calibrated*" $msg]}]
ask M
ask W 20000
ask R
check "the status reads and the DDR3 is up" [expr {![catch {jm::check}]}]

# A file whole, its bytes where they belong, at the fastest TCK the cables have
ask T 33
set a [bytes 20000 1]
save $dir/a.bin $a
check "a file of 20,000 bytes loads and reads back" \
    [expr {![catch {jm::load $dir/a.bin@0x01200000} msg] ? 1 : [puts $msg] + 0}]
set ok 1
foreach i {0 1 15 16 4095 4096 4097 19999} {
    binary scan [string index $a $i] cu v
    if {[peek [expr {0x01200000 + $i}]] != $v} { set ok 0 }
}
check "byte n of the file is at address + n" $ok

# Odd ends: the neighbours stay
jm::write 0x02000000 [string repeat \xEE 64]
set b [bytes 21 2]
jm::write 0x02000007 $b
check "21 bytes at an odd address, the bytes around them kept" \
    [expr {[jm::read 0x02000000 64] eq "[string repeat \xEE 7]$b[string repeat \xEE 36]"}]
check "3 bytes read from inside a word" [expr {[jm::read 0x02000009 3] eq [string range $b 2 4]}]
jm::write 0x0FFFFFF0 [string range $a 0 15]
check "the last word of the 256 MB" [expr {[jm::read 0x0FFFFFF0 16] eq [string range $a 0 15]}]
check "past the end is refused" [catch {jm::write 0x0FFFFFF8 $b}]
jm::dump 0x01200000 5000 $dir/dump.bin
set f [open $dir/dump.bin rb]; set d [::read $f]; close $f
check "dump writes the file" [expr {$d eq [string range $a 0 4999]}]

# GPIO both ways
jm::gpio_out 0x123456789ABCDEF0
ask W 1000
check "gpio out" [expr {"0x[ask G FEDCBA9876543210]" == 0x123456789ABCDEF0}]
check "gpio in" [expr {[jm::gpio_in] == 0xFEDCBA9876543210}]
check "zeros do nothing" [expr {[jm::scan 256 [string repeat 0 64]] ne "" && [jm::read 0x02000000 7] eq [string repeat \xEE 7]}]
check "no word lost or late" [expr {([lindex [jm::status] 1] & 0x0E) == 0}]

# A TCK no cable has: words are lost, and that shows
ask T 2
check "too fast a TCK is reported" [catch {jm::load $dir/a.bin@0x01300000} msg]
puts "check:   as \"$msg\""

finish jtag_mem_test
