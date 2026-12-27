# Author: Kyle D. Gilsdorf
# ml505_eeprom_check.tcl: OpenOCD reads the ML505's IIC EEPROM through apb_i2c (HW-029).
#
# Read-only: the only byte ever sent after a device address is the EEPROM's address pointer,
# and xfer refuses to send more, so nothing in the EEPROM changes. The first half holds the
# board's identification from the factory; do not write it.
#
# Run it as host/ml505_ocd_check.tcl, with the bitstream loaded and the bridge running:
#
#   OCD_PORT=44853 openocd -f ../../../iadtm_ip/units/cpu/mips32_1/hvl/ocd/mips32_1.cfg \
#       -f host/ml505_eeprom_check.tcl
#
# The CPU is halted for the check, then the firmware goes on where it was. With
# ML505_EEPROM_DUMP=1 it also prints the contents, which include the board's serial number.
# Prints [PASS]/[FAIL] lines and a summary; the exit code is 0 only if every check passes.
set ::pass 0
set ::fail 0
proc check {cond name} {
    if {[uplevel 1 [list expr $cond]]} { incr ::pass; echo "\[PASS\] $name" } else { incr ::fail; echo "\[FAIL\] $name" }
}
set IIC 0xb0000080
proc wr {o v} { write_memory [expr {$::IIC + $o}] 32 $v }
proc rd {o} { return [expr {[lindex [read_memory [expr {$::IIC + $o}] 32 1] 0]}] }
proc hex {v} { return [format 0x%x $v] }

# One transaction: tx is empty or the pointer byte, then n bytes are read (at most 16, the
# FIFO's depth). Returns the status and the bytes.
proc xfer {dev tx n} {
    if {[llength $tx] > 1} { error "refused: more than a pointer byte would write the EEPROM" }
    wr 0x0c 2                                       ;# CTRL: clear the FIFOs
    wr 0x00 $dev
    if {[llength $tx]} { wr 0x04 $tx }
    wr 0x18 [expr {[llength $tx] | ($n << 8)}]      ;# LEN
    wr 0x0c 1                                       ;# CTRL: start
    for {set i 0} {$i < 200} {incr i} {
        set st [rd 0x10]
        if {!($st & 1) && !([rd 0x0c] & 1)} break
    }
    if {$i == 200} { error "a transaction to [hex $dev] did not finish (status [hex $st])" }
    set st [rd 0x10]
    set d {}
    for {set i 0} {$i < (($st >> 24) & 31)} {incr i} { lappend d [rd 0x08] }
    return [list $st $d]
}
# STATUS: address NACK [1], bus error [3], arbitration lost [8]. Bit 2 (data NACK) is 1 after
# every good read, the master's own NACK of the last byte; if the EEPROM refuses the pointer
# byte, nothing is read and the count is wrong.
proc good {st d n} { return [expr {!($st & 0x10a) && [llength $d] == $n}] }

# All 1024 bytes, 16 at a time; adds the transactions that failed to ::bad
proc read_all {} {
    set all {}
    foreach dev {0x50 0x51 0x52 0x53} {
        for {set p 0} {$p < 256} {incr p 16} {
            lassign [xfer $dev $p 16] st d
            if {![good $st $d 16]} { incr ::bad }
            foreach b $d { lappend all $b }
        }
    }
    return $all
}

proc eeprom_checks {} {
    wr 0x1c 0                                       ;# 7-bit addresses
    set st [rd 0x10]
    check {!($st & 1)} "the IIC controller is idle (status [hex $st])"
    set yes {}
    foreach a {0x50 0x51 0x52 0x53 0x54 0x55 0x56 0x57} {
        lassign [xfer $a {} 1] st d
        if {[good $st $d 1]} { lappend yes $a }
    }
    check {$yes eq {0x50 0x51 0x52 0x53}} "an 8 Kbit EEPROM answers at 0x50-0x53 only (answered: $yes)"

    set ::bad 0
    set one [read_all]
    check {$::bad == 0 && [llength $one] == 1024} "read all 1024 bytes ([llength $one] read, $::bad failed transactions)"
    set ::bad 0
    set two [read_all]
    set diff 0
    foreach a $one b $two { if {$a ne $b} { incr diff } }
    check {$::bad == 0 && $diff == 0} "a second read is the same ($diff bytes differ, $::bad failed transactions)"

    lassign [xfer 0x50 0x35 11] st d
    check {[good $st $d 11] && $d eq [lrange $one 0x35 0x3f]} "a read from 0x35 returns the bytes at 0x35"

    set text ""
    foreach b $one { append text [expr {$b >= 32 && $b < 127 ? [format %c $b] : "."}] }
    check {[string first "HW-V5-ML505" $text] >= 0} "the contents name the board (HW-V5-ML505)"

    if {[info exists ::env(ML505_EEPROM_DUMP)] && $::env(ML505_EEPROM_DUMP) eq "1"} {
        for {set i 0} {$i < [llength $one]} {incr i 16} {
            set h {}
            foreach b [lrange $one $i [expr {$i + 15}]] { lappend h [format %02x $b] }
            echo "[format %03x $i]  $h  [string range $text $i [expr {$i + 15}]]"
        }
    }
}

init
halt
wait_halt 5000
if {[catch { eeprom_checks } msg]} {
    incr ::fail
    echo "\[FAIL\] stopped: $msg"
}
# Leave the FIFOs empty and the firmware running, whatever happened
catch { wr 0x0c 2 }
catch { resume }
echo "\[ml505_eeprom_check\] $::pass passed, $::fail failed"
if {$::fail} { shutdown error } else { shutdown }
