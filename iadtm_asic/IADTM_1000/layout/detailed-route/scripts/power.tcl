# power.tcl: connect every cell's power pins to the grid's nets and check it
add_global_connection -net VPWR -inst_pattern .* -pin_pattern {^(VPWR|VPB|vccd1)$} -power
add_global_connection -net VGND -inst_pattern .* -pin_pattern {^(VGND|VNB|vssd1)$} -ground
global_connect
foreach n {VPWR VGND} { puts "$n pins [llength [[[ord::get_db_block] findNet $n] getITerms]]"; if {[catch {check_power_grid -net $n} m]} { puts "GRID $n BAD $m" } else { puts "GRID $n connected" } }
