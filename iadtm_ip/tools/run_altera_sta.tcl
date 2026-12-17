# Author: Kyle D. Gilsdorf
#----------------------------------------------------------------------------------------
# Static timing analysis of a project fitted by run_altera_impl.tcl (quartus_sta), at
# every operating condition of the device.
#
# quartus_sta -t run_altera_sta.tcl <top>
#
# Reports written to the current directory:
#   <top>_sta.rpt          per corner: Fmax summary, setup and hold slack per clock
#                          transfer, clock transfers, max skew and net delay checks
#   <top>_metastability.rpt  synchronizer chains and their MTBF
#   <top>_impl_summary.txt worst setup and hold slack per clock pair and corner, and
#                          Fmax per clock
#----------------------------------------------------------------------------------------
package require ::quartus::sta
package require ::quartus::project

if {[llength $argv] < 1} {
    error "usage: run_altera_sta.tcl <top>"
}
set top [lindex $argv 0]

project_open $top -revision $top
create_timing_netlist
read_sdc
update_timing_netlist

set rpt     ${top}_sta.rpt
set summary [open ${top}_impl_summary.txt w]
puts $summary "top $top  device [get_global_assignment -name DEVICE]"
file delete -force $rpt

foreach condition [get_available_operating_conditions] {
    set_operating_conditions $condition
    update_timing_netlist
    puts $summary "corner $condition"

    report_clock_fmax_summary -file $rpt -append
    report_clock_transfers    -file $rpt -append
    report_max_skew           -file $rpt -append -detail full_path
    report_net_delay          -file $rpt -append

    foreach_in_collection clk [get_clocks] {
        set name [get_clock_info -name $clk]
        foreach info [get_clock_fmax_info] {
            lassign $info fname fmax restricted
            if {$fname eq $name} {
                puts $summary [format "  %-8s Fmax %s MHz (restricted %s MHz)" $name $fmax $restricted]
            }
        }
    }
    foreach_in_collection from [get_clocks] {
        foreach_in_collection to [get_clocks] {
            set f [get_clock_info -name $from]
            set t [get_clock_info -name $to]
            set s [report_timing -setup -from_clock $f -to_clock $t -npaths 1 -detail full_path \
                       -file $rpt -append -panel_name "Setup $f -> $t"]
            set h [report_timing -hold  -from_clock $f -to_clock $t -npaths 1 -detail full_path \
                       -file $rpt -append -panel_name "Hold $f -> $t"]
            if {[lindex $s 0] > 0} {
                puts $summary [format "  %-8s -> %-8s setup slack %8.3f ns  hold slack %8.3f ns" \
                                   $f $t [lindex $s 1] [lindex $h 1]]
            }
        }
    }
}

report_metastability -file ${top}_metastability.rpt
close $summary
delete_timing_netlist
project_close

set handle [open ${top}_impl_summary.txt]
foreach line [split [read $handle] "\n"] {
    if {$line ne ""} {
        puts "\[altera_impl\] $line"
    }
}
close $handle
