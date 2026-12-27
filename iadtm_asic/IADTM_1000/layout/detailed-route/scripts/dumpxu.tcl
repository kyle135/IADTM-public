source /root/asic/pl/hdr.tcl
set o [open xu/cells.txt w]
foreach i [[ord::get_db_block] getInsts] {
    set m [$i getMaster]; if {[string match "*tap*" [$m getName]]} continue
    set b [$i getBBox]; set k -
    if {[regexp {^(clkbuf|clkload|delaybuf)_} [$i getName]]} { set k clk }
    if {[string match srambuf_* [$i getName]]} { set k buf }
    if {[$m isBlock]} { set k M[string index [lindex [split [$i getName] "\["] 1] 0]; } else {
      foreach t [$i getITerms] { if {[[$t getMTerm] getName] eq "Q"} { set k soc; if {[$t getNet] ne "NULL" && [regexp {CPU_CORES\\?\[(\d)} [[$t getNet] getName] - c]} { set k $c } } } }
    puts $o "[$b xMin] [$b yMin] [$b xMax] [$b yMax] $k"
}
close $o
