# Author: Kyle D. Gilsdorf
# Read a running Saturn image (../hdl/ss_qk7_top.sv) over the JTAG cable, through the memory
# port's GPIO and DDR3 access (../../tcl/jtag_mem.tcl). Run by make read:
#   vivado -mode batch -source ss_read.tcl -tclargs <hw_server url> [dual|scu|devregs|vdp2|vdp1|pad]
# Prints the CD block's drive status, the master's and the slave's PCs (twice, 100 ms apart: they change while the
# CPUs run), the status, i_ce_sys's rate, and the test's result words in WRAM-H:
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
set IADTM_LIB 1
source [file join [file dirname [file normalize [info script]]] .. .. tcl jtag_mem.tcl]
jm::open_cable $url

# GPIO 1:0 pick the result. Bit 9, "without the card", stays as the image was started with
# (status bit 16), so that SW2 does the same afterwards.
set keep 0x200
proc result {sel} {
    global keep
    jm::gpio_out [expr {$keep | $sel}]
    after 1
    set v [jm::gpio_in]
    return [list [expr {($v >> 32) & 0xFFFFFFFF}] [expr {$v & 0xFFFFFFFF}]]
}
if {(([lindex [result 1] 1] >> 16) & 1) == 0} { set keep 0 }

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
set fab [expr {50.0e6 * 22.75 / 19.875}]
set dclk [expr {($clk1 - $clk0) & 0xFFFFFFFF}]
set dce  [expr {($ce1 - $ce0) & 0xFFFFFFFF}]
puts [format "status %08X: DDR error %d, running %d, master left the vector %d, slave ran %d, 352 mode %d" \
    $st [expr {$st & 1}] [expr {($st >> 1) & 1}] [expr {($st >> 2) & 1}] \
    [expr {($st >> 3) & 1}] [expr {($st >> 4) & 1}]]
puts [format "card: %s; memory port error %d, write error %d" \
    [expr {($st >> 16) & 1 ? "not read, started over JTAG" : ($st >> 15) & 1 ? "being read" : \
           ($st >> 14) & 1 ? "loaded" : ($st >> 12) & 1 ? "for another console" : ($st >> 13) & 1 ? "no image" : \
           "error [expr {($st >> 17) & 7}]"}] [expr {($st >> 9) & 1}] [expr {($st >> 10) & 1}]]
if {($st >> 28) & 1} {
    puts [format "backup RAM: on the card, %d saves written%s%s" [expr {($st >> 20) & 255}] \
        [expr {($st >> 29) & 3 ? ", one under way" : ""}] [expr {($st >> 31) & 1 ? ", the last one failed" : ""}]]
} else { puts "backup RAM: no file on the card, nothing is saved" }
if {$dclk > 0} {
    puts [format "i_ce_sys: %.4f MHz (fabric %.4f MHz measured over the JTAG's second)" \
        [expr {$fab * $dce / $dclk / 1.0e6}] [expr {$dclk / 1.0e6}]]
}
lassign [result 4] cdx cd
array set drive {0 busy 1 pause 2 standby 3 play 4 seek 5 scan 6 open 7 "no disc" 8 retry 9 error}
set cs [expr {$cd >> 24}]
if {$cs == 0xEE} {
    puts [format "CD block: its program stopped, exception %d near %04X" [expr {($cd >> 18) & 0x1F}] [expr {$cd & 0xFFFF}]]
} else {
    puts [format "CD block: %s, FAD %d; card %s, memory error %d" \
        [expr {[info exists drive($cs)] ? $drive($cs) : "status $cs"}] [expr {$cd & 0xFFFFFF}] \
        [expr {$cdx & 1 ? "set up" : "not set up"}] [expr {($cdx >> 1) & 1}]]
}
lassign [result 3] frames crc
puts [format "picture: frame %u, CRC-32 %08X" $frames $crc]
# A longword of WRAM-H: the DDR3 holds the C-bus's longwords big-endian
proc wh {off} {
    binary scan [jm::read [expr {0x02200000 + $off}] 4] Iu v
    return $v
}
array set pictures {
    vdp2  {A3E362F2 C2B50F87 E391BE42 905E4362}
    vdp1  {75E4B15A C00A9069 B30A5D80 4F00505C}
    vdp2b {059CB8AC 2EFA7ED9 BF8FDF65 6BF4226F {F7320B4C 74804CB5} 0D844AD6}
    vdp1b {E6607F65 F0ED5011 B055D5AD FB16928D}
}
if {[info exists pictures($test)]} {
    # H'0220_0110 holds the steady picture's number, 0 while it changes: a CRC counts when
    # the number is the same before and after it is read. An interlaced picture has two, one a field.
    set want $pictures($test)
    set count [llength $want]
    array set got {}
    for {set k 0} {$k < 600 && [array size got] < $count} {incr k} {
        set n [wh 0x110]
        lassign [result 3] frames crc
        if {$n >= 1 && $n <= $count && [wh 0x110] == $n} { set got($n) [format %08X $crc] }
        after 50
    }
    set pass 0
    set n 0
    foreach w $want {
        incr n
        if {[info exists got($n)]} { set g $got($n) } else { set g "not seen" }
        puts "$test test: picture $n CRC-32 $g (pass: [join $w { or }])"
        # -exact: strings, as an expr would read 905E4362 as a number
        if {[lsearch -exact $w $g] >= 0} { incr pass }
    }
    puts [format "%s test: %d of %d pictures right; STAT_M %08X (00000001 once all were shown)" \
        $test $pass $count [wh 0x10C]]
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
jm::close_cable
