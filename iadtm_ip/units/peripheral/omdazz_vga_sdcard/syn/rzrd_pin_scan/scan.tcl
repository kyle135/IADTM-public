# Author: Kyle D. Gilsdorf
# Drives each drivable pin high, low, high, low through the ISSP instance and prints the
# probe word after each step. Run: quartus_stp -t scan.tcl ["USB-Blaster [3-2.2]"]
# Output lines: "BASE <bits>" with nothing driven, then "DRV <bit> <bits> x4".
# Probe words are MSB first: {i_pin[5:0], t_pin[78:0]}.
if {[llength $argv] > 0} {
    set hw [lindex $argv 0]
} else {
    set hw [lindex [get_hardware_names] 0]
}
set dev [lindex [get_device_names -hardware_name $hw] 0]
puts "HW $hw"
puts "DEV $dev"
start_insystem_source_probe -hardware_name $hw -device_name $dev

proc bin8 {n} {
    set s ""
    for {set b 7} {$b >= 0} {incr b -1} { append s [expr {($n >> $b) & 1}] }
    return $s
}

set f [open "pin_list.txt"]
set lines [split [string trim [read $f]] "\n"]
close $f

for {set k 0} {$k < 4} {incr k} {
    write_source_data -instance_index 0 -value "0000000000"
    puts "BASE [read_probe_data -instance_index 0]"
}
foreach l $lines {
    if {[string index $l 0] eq "#"} continue
    lassign $l i p n d
    if {$d != 1} continue
    set out "DRV $i"
    foreach v {1 0 1 0} {
        write_source_data -instance_index 0 -value "1${v}[bin8 $i]"
        append out " [read_probe_data -instance_index 0]"
    }
    puts $out
}
write_source_data -instance_index 0 -value "0000000000"
end_insystem_source_probe
