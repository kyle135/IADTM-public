# Author: Kyle D. Gilsdorf
# SPDX-License-Identifier: CERN-OHL-P-2.0
# ps1_freeze.tcl - a snapshot of the game running on the ZedBoard's PS1 (xsdb)
#   xsdb ps1_freeze.tcl <hook.bin> <out.ram> [hw_server] [out.vram]
# Freezes the PS1 at its next interrupt with ps1_freeze.S for about 4 seconds, copies the 2 MB of
# main RAM (the registers are in it) to <out.ram>, and the 1 MB of VRAM to <out.vram> if named, and
# lets the game go on. The files hold the game's data: never commit it.
lassign $argv hook out server vram
if {$server eq ""} { set server localhost:3121 }
connect -url tcp:$server
targets -set -nocase -filter {name =~ "*Cortex-A9*#0"}
if {[mrd -force -value 0x01000084] != 0x275a0c80} { puts "the exception vector is not the kernel's"; exit 1 }
# The hook's memory holds nothing, or what an earlier run left (its first word, sw k1)
if {[mrd -force -value 0x01007600] != 0xac1b7e00} {
  foreach {a n} {0x01007600 640 0x0100a000 384} {
    foreach w [mrd -force -value $a $n] { if {$w != 0} { puts "kernel RAM at $a is in use"; exit 1 } }
  }
}
mwr -force 0x01007f04 0
mwr -force 0x01007f00 0
dow -force -data $hook 0x01007600
after 50
mwr -force 0x01000084 0x275a7600
set ok 0
for {set i 0} {$i < 40 && !$ok} {incr i} { after 50; set ok [expr {[mrd -force -value 0x01007f00] == 1}] }
if {$ok} { after 100; mrd -force -bin -file $out 0x01000000 524288
          if {$vram ne ""} { mrd -force -bin -file $vram 0x01800000 262144 } }
mwr -force 0x01000084 0x275a0c80
mwr -force 0x01007f04 1
after 200
puts [expr {$ok ? "wrote $out; the game goes on (state [mrd -force -value 0x01007f00])" : "no interrupt came"}]
exit [expr {!$ok}]
