# drt.tcl: detailed routing of the repaired layout (IN, GUIDE) up to iteration ITER, saved as OUT/drt_$ITER.odb.
# Run again on that database it goes on from the wires it finds, so a stopped machine costs one stage only
set_thread_count 4
read_db $::env(IN)
if {[info exists ::env(FIRST)]} { source /root/asic/pl/power.tcl }
set b [ord::get_db_block]
foreach n {one_ zero_} { set x [$b findNet $n]; if {$x ne "NULL"} { puts "$n pins [llength [$x getITerms]]"; if {![llength [$x getITerms]]} { odb::dbNet_destroy $x } } }
set_routing_layers -signal met1-met5 -clock met3-met5
if {[info exists ::env(GUIDE)]} { read_guides $::env(GUIDE) }
puts "START [clock format [clock seconds] -format %T]"; flush stdout
detailed_route -droute_end_iter $::env(ITER) -or_seed 42 -verbose 1 -output_drc $::env(OUT)/drc_$::env(ITER).rpt -drc_report_iter_step 5
write_db $::env(OUT)/part.odb
file rename -force $::env(OUT)/part.odb $::env(OUT)/drt_$::env(ITER).odb
puts "DRTDONE [clock format [clock seconds] -format %T]"
