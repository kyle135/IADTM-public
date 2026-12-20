# Author: Kyle D. Gilsdorf
#----------------------------------------------------------------------------------------
# The game memories of a finished NES ZedBoard design: every PRG and CHR plane block
# RAM's INIT_00..INIT_7F, one line each, for patch_game.py.
#
#   vivado -mode batch -source game_inits.tcl -tclargs <design.dcp> <out.txt>
#----------------------------------------------------------------------------------------
open_checkpoint [lindex $argv 0]
set f [open [lindex $argv 1] w]
foreach c [get_cells -hierarchical -regexp {.*(r_prg|r_chr_lo|r_chr_hi)_reg.*} -filter {PRIMITIVE_TYPE =~ BMEM.*.*}] {
    set v {}
    for {set i 0} {$i < 128} {incr i} { lappend v [get_property [format INIT_%02X $i] $c] }
    puts $f "$c [get_property READ_WIDTH_A $c] [get_property RAM_EXTENSION_A $c] [join $v ,]"
}
close $f
