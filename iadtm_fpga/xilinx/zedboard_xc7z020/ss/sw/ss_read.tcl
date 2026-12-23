# Author: Kyle D. Gilsdorf
# Read the Saturn on the ZedBoard (hdl/ss_zedboard_top.sv, Saturn Gate 3 step 4) over the
# ZedBoard's USB-JTAG: the PS GPIO's EMIO pins (EMIO 1:0 from the PS pick what EMIO 63:0
# show) and, through the A9, the DDR. Run after make program.
#   xsdb ss_read.tcl [<hw_server url> [dual|scu|devregs|vdp2|vdp1|pad]]
# Prints the master's and the slave's PCs (twice, 100 ms apart: they change while the
# CPUs run), the status LEDs, i_ce_sys's rate, and the test's result words in WRAM-H:
# the dual test's at H'0220_0114 (SDONE, STAT_M, STAT_S; pass = 2, 1, 0), or scu.S's
# (Saturn Gate 4) at H'0220_010C (STAT_M, pass = 1, else H'100 + the check; the step
# reached) and H'0220_0140 (its counts of vectors H'49-H'4C and H'45), or devregs.S's, in
# the same two words, or vdp2.S's (Gate 5 step 6): the CRC-32 of each of its four pictures
# against the reference model's (make vdp2_frames prints them), or vdp1.S's likewise (Gate 6
# step 7, make vdp1_frames), or pad.S's (Gate 9 step 3): each port's status byte and two
# data bytes as INTBACK gave them (H'0220_0150 and H'0154), the reads so far (H'0158),
# and the Saturn buttons held, by name.
set url [expr {[llength $argv] > 0 ? [lindex $argv 0] : "localhost:3121"}]
set test [expr {[llength $argv] > 1 ? [lindex $argv 1] : "dual"}]
if {[catch {connect -url tcp:$url}]} { connect }
targets -set -nocase -filter {name =~ "*Cortex-A9*#0"}

set GPIO 0xE000A000
proc rd {a} { return [expr {"0x[lindex [mrd -force [format 0x%X $a]] 1]"}] }
proc wr {a v} { mwr -force [format 0x%X $a] [format 0x%X $v] }
# EMIO 1:0 are outputs (bank 2: DIRM 0x284, OEN 0x288, DATA 0x48)
wr [expr {$GPIO + 0x284}] 0x3
wr [expr {$GPIO + 0x288}] 0x3
proc result {sel} {
    global GPIO
    wr [expr {$GPIO + 0x48}] $sel
    after 1
    return [list [rd [expr {$GPIO + 0x6C}]] [rd [expr {$GPIO + 0x68}]]]
}

foreach pass {1 2} {
    lassign [result 0] s m
    puts [format "PC: master %08X slave %08X" $m $s]
    after 100
}
lassign [result 2] clk0 st
lassign [result 1] ce0 st
after 1000
lassign [result 2] clk1 st
lassign [result 1] ce1 st
set fab [expr {100.0e6 * 11.375 / 19.875}]
set dclk [expr {($clk1 - $clk0) & 0xFFFFFFFF}]
set dce  [expr {($ce1 - $ce0) & 0xFFFFFFFF}]
puts [format "status %02X: DDR error %d, running %d, master left the vector %d, slave ran %d, 352 mode %d" \
    $st [expr {$st & 1}] [expr {($st >> 1) & 1}] [expr {($st >> 2) & 1}] \
    [expr {($st >> 3) & 1}] [expr {($st >> 4) & 1}]]
if {$dclk > 0} {
    puts [format "i_ce_sys: %.4f MHz (fabric %.4f MHz measured over the JTAG's second)" \
        [expr {$fab * $dce / $dclk / 1.0e6}] [expr {$dclk / 1.0e6}]]
}
lassign [result 3] frames crc
puts [format "picture: frame %u, CRC-32 %08X" $frames $crc]
# The DDR holds the C-bus's longwords big-endian; the A9 reads them little-endian.
proc swap {v} { return [expr {(($v & 0xFF) << 24) | (($v & 0xFF00) << 8) | (($v >> 8) & 0xFF00) | (($v >> 24) & 0xFF)}] }
proc wh {off} { return [swap [rd [expr {0x02200000 + $off}]]] }
if {$test eq "vdp2" || $test eq "vdp1"} {
    # H'0220_0110 holds the steady picture's number, 0 while it changes: a CRC counts when
    # the number is the same before and after it is read.
    if {$test eq "vdp2"} {
        set want {A3E362F2 C2B50F87 E391BE42 905E4362}
    } else {
        set want {75E4B15A C00A9069 B30A5D80 4F00505C}
    }
    array set got {}
    for {set k 0} {$k < 400 && [array size got] < 4} {incr k} {
        set n [wh 0x110]
        lassign [result 3] frames crc
        if {$n >= 1 && $n <= 4 && [wh 0x110] == $n} { set got($n) [format %08X $crc] }
        after 50
    }
    set pass 0
    foreach n {1 2 3 4} w $want {
        # not expr: it would read 905E4362 as a number
        if {[info exists got($n)]} { set g $got($n) } else { set g "not seen" }
        puts "$test test: picture $n CRC-32 $g (pass: $w)"
        if {[string equal $g $w]} { incr pass }
    }
    puts [format "%s test: %d of 4 pictures right; STAT_M %08X (00000001 once all four were shown)" \
        $test $pass [wh 0x10C]]
} elseif {$test eq "devregs"} {
    puts [format "devregs test: STAT_M %08X at step %d (pass: 00000001 at step 10)" [wh 0x10C] [wh 0x110]]
} elseif {$test eq "pad"} {
    # the SMPC manual's table 3.10: 1st data bits 7-0, then 2nd data bits 7-3; pressed = 0
    set names {Right Left Down Up Start A C B R X Y Z L}
    foreach port {1 2} off {0x150 0x154} {
        set w [wh $off]
        set st [expr {($w >> 16) & 0xFF}]
        set held {}
        if {$st == 0xF1} {
            for {set k 0} {$k < 13} {incr k} {
                if {(($w >> (15 - $k)) & 1) == 0} { lappend held [lindex $names $k] }
            }
            if {[llength $held] == 0} { set held "nothing" }
            puts [format "pad test: port %d %08X: a pad, held: %s" $port $w [join $held " "]]
        } else {
            puts [format "pad test: port %d %08X: no pad (status %02X)" $port $w $st]
        }
    }
    puts [format "pad test: %d INTBACKs read; STAT_M %08X (00000001 once one was read)" \
        [wh 0x158] [wh 0x10C]]
} elseif {$test eq "scu"} {
    puts [format "scu test: STAT_M %08X at step %d (pass: 00000001 at step 9)" [wh 0x10C] [wh 0x110]]
    puts [format "  end interrupts: level 0 %d, level 1 %d, level 2 %d, illegal %d, DSP %d (pass: 4 1 1 1 1)" \
        [wh 0x148] [wh 0x144] [wh 0x140] [wh 0x14C] [wh 0x150]]
} else {
    puts [format "dual test: SDONE %d STAT_M %08X STAT_S %08X (pass: 2, 00000001, 00000000)" \
        [wh 0x114] [wh 0x118] [wh 0x11C]]
}
disconnect
