# grid.tcl: check that every rail, strap and memory pin of the grid in IN is connected, and that the placement is legal
read_db $::env(IN)
foreach n {VPWR VGND} { if {[catch {check_power_grid -net $n} m]} { puts "GRID $n BAD $m" } else { puts "GRID $n connected" } }
check_placement -verbose
puts GRIDDONE
