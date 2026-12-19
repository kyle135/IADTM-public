# Author: Kyle D. Gilsdorf
# ml505_ocd_check.tcl: OpenOCD checks mips32_1x1 on the ML505 board (FEAT-086, BUG-090).
#
# The board's version of mips32_1's hvl/ocd/ocd_check.tcl, for the firmware in sw/. With
# the bitstream loaded and the bridge running (host/ejtag_bridge.py --port 44853 --xsdb):
#
#   OCD_PORT=44853 openocd -f ../../../iadtm_ip/units/cpu/mips32_1/hvl/ocd/mips32_1.cfg \
#       -f host/ml505_ocd_check.tcl
#
# It waits for the firmware to reach its main loop, reads the results of the firmware's own
# SRAM and DDR2 tests from the mailboxes, then checks halt, memory, FASTDATA, registers,
# step, a hardware breakpoint and reset. It writes only SRAM 0xA00E0000-0xA00E2FFF, which
# the firmware does not use once its SRAM test is over, and mailbox word 0 (the firmware
# writes it again). The last checks reset the CPU, so the firmware starts over.
# ML505_ROM_HEX names the boot ROM image to compare (default sw/boot_rom.hex: it must be
# the one the bitstream was built with).
# Prints [PASS]/[FAIL] lines and a summary; the exit code is 0 only if every check passes.
set ::pass 0
set ::fail 0
proc check {cond name} {
    if {[uplevel 1 [list expr $cond]]} { incr ::pass; echo "\[PASS\] $name" } else { incr ::fail; echo "\[FAIL\] $name" }
}
proc rd32 {a} { return [lindex [read_memory $a 32 1] 0] }
proc regv {r} {
    set s [capture "reg $r"]
    if {[regexp {0x([0-9a-fA-F]+)} $s -> v]} { return [expr 0x$v] }
    return -1
}
proc hex {v} { return [format 0x%08x $v] }
proc stop {} { halt; wait_halt 5000 }

set HERE  [file dirname [info script]]
set CODE  0xa00e0000            ;# the test loop; its counter is at +0x400
set WORK  0xa00e0800            ;# OpenOCD's FASTDATA handler
set DATA  0xa00e1000
set BULK  0xa00e2000
set MBOX  0xb00000c0
set MBOX2 0xb0000180

# Halt the core once the firmware is in its main loop (mailbox word 1 = 5); leaves it halted
proc wait_firmware {what} {
    for {set i 0} {$i < 120} {incr i} {
        stop
        set m [read_memory $::MBOX 32 2]
        set vec [rd32 [expr {$::MBOX2 + 48}]]
        if {[lindex $m 0] == 0x600dc0de && [lindex $m 1] == 5} break
        if {[lindex $m 0] == 0x600dc0de && ($vec == 0x200 || $vec == 0x380)} {
            set x [read_memory [expr {$::MBOX2 + 52}] 32 3]
            echo "firmware exception: vector [hex $vec], BadVAddr [hex [lindex $x 0]], Cause [hex [lindex $x 1]], EPC [hex [lindex $x 2]]"
            break
        }
        resume
        sleep 1000
    }
    if {[mips32_1.cpu curstate] ne "halted"} { stop }
    check {[lindex $m 0] == 0x600dc0de && [lindex $m 1] == 5} "$what: the firmware is in its main loop (mailbox [hex [lindex $m 0]], stage [lindex $m 1])"
    return [expr {[lindex $m 0] == 0x600dc0de && [lindex $m 1] == 5}]
}

proc firmware_results {what} {
    set e [rd32 [expr {$::MBOX + 8}]]
    check {$e == 0} "$what: the firmware's SRAM test ($e errors)"
    set d [read_memory $::MBOX2 32 5]
    check {[lindex $d 0] == 0xdd220002 && [lindex $d 1] == 0 && [lindex $d 4] == 0} "$what: its DDR2 test, kseg1 and TLB (address lines [hex [lindex $d 1]], [lindex $d 4] errors)"
}

# The soak writes all 256 MB (about 40 s) before it reads any of it back, and counts
# errors after each page it reads: word 9 is the page it is on, bit 31 set while reading
proc soak_result {} {
    set d [read_memory [expr {$::MBOX2 + 28}] 32 3]
    set passes [lindex $d 0]
    set at     [lindex $d 2]
    if {$passes > 0 || ($at & 0x80000000 && ($at & 0x7fffffff) > 0)} {
        check {[lindex $d 1] == 0} "the firmware's DDR2 soak through the TLB pairs ([expr {[lindex $d 1]}] errors, [expr {$passes}] passes)"
    } else {
        echo "the firmware's DDR2 soak has read nothing back yet (it needs about 40 s): not checked"
    }
}

proc board_checks {} {
    global CODE DATA BULK MBOX HERE

    # Halt
    stop
    set pc [regv pc]
    check {[mips32_1.cpu curstate] eq "halted"} "halt: the core is in debug mode"
    check {$pc >= 0xbfc00000 && $pc < 0xbfc04000} "halt: pc in the boot ROM ([hex $pc])"

    # The boot ROM is the image the bitstream was built with
    set name [file join $HERE ../sw/boot_rom.hex]
    if {[info exists ::env(ML505_ROM_HEX)]} { set name $::env(ML505_ROM_HEX) }
    set f [open $name r]; set want [lrange [split [read $f] "\n"] 0 63]; close $f
    set got [read_memory 0xbfc00000 32 64]
    set bad 0
    foreach w $want g $got { if {[expr 0x$w] != $g} { incr bad } }
    check {$bad == 0} "boot ROM: its first 64 words match $name ($bad wrong)"

    # Nothing below writes SRAM before the firmware's SRAM test is over
    if {![wait_firmware "start"]} { error "the firmware is not in its main loop: the SRAM may be in use" }
    firmware_results "start"

    # The firmware's registers, put back at the end
    set ::saved {}
    foreach r {r1 r2 r3 r5 pc} { lappend ::saved $r [regv $r] }

    # SRAM: word, byte and halfword
    write_memory $DATA 32 {0x12345678 0}
    check {[rd32 $DATA] == 0x12345678} "SRAM: write word, read back ([hex [rd32 $DATA]])"
    write_memory [expr {$DATA + 5}] 8 {0xab}
    write_memory [expr {$DATA + 6}] 16 {0xbeef}
    set v [rd32 [expr {$DATA + 4}]]
    check {$v == 0xbeefab00} "SRAM: write byte and halfword ([hex $v])"
    check {[lindex [read_memory [expr {$DATA + 5}] 8 1] 0] == 0xab} "SRAM: read byte"

    # Bulk write: more than 32 words with a work area go through FASTDATA
    set blk {}
    for {set i 0} {$i < 256} {incr i} { lappend blk [expr {(0x01010101 * ($i & 127)) ^ (0x10000 * $i) ^ 0x10000000}] }
    set t0 [clock milliseconds]
    write_memory $BULK 32 $blk
    set t1 [clock milliseconds]
    set got [read_memory $BULK 32 256]
    set bad 0
    foreach w $blk g $got { if {$w != $g} { incr bad } }
    check {$bad == 0} "bulk write of 256 words (FASTDATA), read back ($bad wrong; written in [expr {$t1 - $t0}] ms)"

    # A loop in SRAM that counts the word at +0x400 up
    #   lui $1,0xa00e; lui $2,0x1234; ori $2,$2,0x5678; loop: lw $3,0x400($1);
    #   addiu $3,$3,1; sw $3,0x400($1); b loop; nop
    write_memory $CODE 32 {0x3c01a00e 0x3c021234 0x34425678 0x8c230400 0x24630001 0xac230400 0x1000fffc 0}
    write_memory [expr {$CODE + 0x400}] 32 {0}
    reg r5 0xdeadbeef
    reg pc $CODE
    resume
    sleep 50
    stop
    set pc [regv pc]
    check {$pc >= $CODE + 0xc && $pc <= $CODE + 0x1c} "run from SRAM: pc in the loop ([hex $pc])"
    check {[regv r1] == 0xa00e0000 && [regv r2] == 0x12345678} "registers: r1 = [hex [regv r1]], r2 = [hex [regv r2]]"
    check {[regv r5] == 0xdeadbeef} "register write survives resume ([hex [regv r5]])"
    set c0 [rd32 [expr {$CODE + 0x400}]]
    resume
    sleep 50
    stop
    set c1 [rd32 [expr {$CODE + 0x400}]]
    check {$c0 > 0 && $c1 > $c0} "resume: the loop ran ($c0 -> $c1)"

    # Single step, hardware breakpoint
    reg pc [expr {$CODE + 0xc}]
    step
    set p1 [regv pc]
    step
    set p2 [regv pc]
    check {$p1 == $CODE + 0x10 && $p2 == $CODE + 0x14} "step: [hex [expr {$CODE + 0xc}]] -> [hex $p1] -> [hex $p2]"
    set b [expr {$CODE + 0x10}]
    bp $b 4 hw
    resume
    wait_halt 5000
    check {[regv pc] == $b} "hardware breakpoint at [hex $b] ([hex [regv pc]])"
    rbp $b

    # Back to the firmware where it was halted
    restore_firmware
    set n0 [rd32 [expr {$MBOX + 16}]]
    resume
    sleep 1000
    stop
    set n1 [rd32 [expr {$MBOX + 16}]]
    check {$n1 != $n0} "the firmware goes on from where it was halted (main loop count $n0 -> $n1)"
    soak_result

    # reset halt: SRST with EJTAGBOOT, debug mode at the reset vector. Mailbox word 0 is
    # not reset with the CPU, so clear it: only a fresh run of main writes it again.
    reset halt
    wait_halt 5000
    check {[regv pc] == 0xbfc00000} "reset halt: EJTAGBOOT stops at the reset vector ([hex [regv pc]])"
    write_memory $MBOX 32 {0}
    step
    check {[regv pc] == 0xbfc00004} "...and steps from there ([hex [regv pc]])"
    resume
    if {[wait_firmware "after reset"]} { firmware_results "after reset" }
}

proc restore_firmware {} {
    foreach {r v} $::saved { reg $r $v }
    set ::saved {}
}

set ::saved {}
mips32_1.cpu configure -work-area-phys $WORK -work-area-size 0x100 -work-area-backup 0
init
if {[catch { board_checks } msg]} {
    incr ::fail
    echo "\[FAIL\] stopped: $msg"
}
# Leave the firmware running, whatever happened
catch {
    if {[mips32_1.cpu curstate] ne "halted"} { stop }
    catch { rbp all }
    restore_firmware
    resume
}
echo "\[ml505_ocd_check\] $::pass passed, $::fail failed"
if {$::fail} { shutdown error } else { shutdown }
