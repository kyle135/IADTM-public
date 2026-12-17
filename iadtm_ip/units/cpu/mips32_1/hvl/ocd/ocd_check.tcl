# Author: Kyle D. Gilsdorf
# ocd_check.tcl: OpenOCD drives mips32_1 (EJTAG) in the Verilator bench (FEAT-086 11d)
# Run by run_ocd_check.sh after mips32_1.cfg. Prints [PASS]/[FAIL] lines and a summary.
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

mips32_1.cpu configure -work-area-phys 0xa0000300 -work-area-size 0x100 -work-area-backup 0
init

# Halt: EjtagBrk, the debug handler served from dmseg
halt
wait_halt 2000
set pc [regv pc]
check {[mips32_1.cpu curstate] eq "halted"} "halt: the core is in debug mode"
check {$pc >= 0xbfc0000c && $pc <= 0xbfc00018} "halt: pc in the loop ([hex $pc])"
check {[regv r1] == 0xa0000000 && [regv r2] == 0x12345678} "registers: r1 = [hex [regv r1]], r2 = [hex [regv r2]]"

# Memory through dmseg-hosted load/store code
set c0 [rd32 0xa0000100]
check {$c0 > 0} "read: the loop's counter ($c0)"
write_memory 0xa0000104 32 {0x12345678}
check {[rd32 0xa0000104] == 0x12345678} "write word, read back ([hex [rd32 0xa0000104]])"
write_memory 0xa0000109 8 {0xab}
write_memory 0xa000010a 16 {0xbeef}
# little-endian: the byte at +1 is bits 15:8 and the halfword at +2 bits 31:16; big-endian:
# bits 23:16 and 15:0
set want [expr {$_ENDIAN eq "big" ? 0x00abbeef : 0xbeefab00}]
check {[rd32 0xa0000108] == $want} "write byte and halfword ($_ENDIAN: [hex [rd32 0xa0000108]])"
check {[lindex [read_memory 0xa0000109 8 1] 0] == 0xab} "read byte"

# Bulk write: more than 32 words with a work area, and mips_m4k moves them through FASTDATA
set blk {}
for {set i 0} {$i < 64} {incr i} { lappend blk [expr {0x01010101 * $i + 0x10000000}] }
write_memory 0xa0000000 32 $blk
set got [read_memory 0xa0000000 32 64]
set bad 0
for {set i 0} {$i < 64} {incr i} { if {[lindex $got $i] != [lindex $blk $i]} { incr bad } }
check {$bad == 0} "bulk write of 64 words (FASTDATA), read back ($bad wrong)"

# A register written while halted survives resume
reg r5 0xdeadbeef
resume
sleep 20
# Running: no processor access waits (the fetch past DERET was withdrawn) and DM is 0.
# The scan writes the ECR with PrAcc 1, which changes nothing.
irscan mips32_1.cpu 0x0a
set ecr [expr 0x[drscan mips32_1.cpu 32 0x0004c000]]
check {($ecr & 0x00040008) == 0 && ($ecr & 0x0000c000) == 0x0000c000} "running: ECR.PrAcc 0, DM 0, ProbEn and ProbTrap kept ([hex $ecr])"
halt
wait_halt 2000
check {[regv r5] == 0xdeadbeef} "register write survives resume ([hex [regv r5]])"
set c1 [rd32 0xa0000100]
check {$c1 > $c0} "resume: the loop ran ($c0 -> $c1)"

# Single step
reg pc 0xbfc0000c
step
set p1 [regv pc]
step
set p2 [regv pc]
check {$p1 == 0xbfc00010 && $p2 == 0xbfc00014} "step: 0xbfc0000c -> [hex $p1] -> [hex $p2]"

# Hardware instruction breakpoint
bp 0xbfc00014 4 hw
resume
wait_halt 2000
check {[regv pc] == 0xbfc00014} "hardware breakpoint at 0xbfc00014 ([hex [regv pc]])"
rbp 0xbfc00014

# Run code loaded into RAM
write_memory 0xa0000200 32 {0x3c04beef 0x3484cafe 0xac24010c 0x1000ffff 0x00000000}
reg pc 0xa0000200
resume
sleep 20
halt
wait_halt 2000
check {[rd32 0xa000010c] == 0xbeefcafe} "run from RAM: the program stored [hex [rd32 0xa000010c]]"
set pc [regv pc]
check {$pc == 0xa000020c || $pc == 0xa0000210} "...and loops at its end ([hex $pc])"

# reset halt: SRST with EJTAGBOOT, debug mode at the reset vector
reset halt
wait_halt 2000
check {[regv pc] == 0xbfc00000} "reset halt: EJTAGBOOT stops at the reset vector ([hex [regv pc]])"
step
check {[regv pc] == 0xbfc00004} "...and steps from there ([hex [regv pc]])"
resume
sleep 20
halt
wait_halt 2000
check {[regv r1] == 0xa0000000} "...and runs the boot code (r1 = [hex [regv r1]])"

echo "\[ocd_check\] $::pass passed, $::fail failed"
shutdown
