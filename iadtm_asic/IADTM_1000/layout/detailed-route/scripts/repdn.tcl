# repdn.tcl: replace the power grid of a placed layout (IN): vertical straps 1.6 um wide instead of 4.8, so
# their via stacks block fewer routing tracks. pl5.tcl's rows, placement and clock tree stay
read_db $::env(IN)
set b [ord::get_db_block]
pdngen -ripup
set_voltage_domain -name CORE -power VPWR -ground VGND
define_pdn_grid -name stdcell_grid -starts_with POWER -voltage_domain CORE -pins {met4 met5}
add_pdn_stripe -grid stdcell_grid -layer met4 -width 1.6 -pitch 76.8 -offset 16.32 -spacing 1.7 -starts_with POWER
add_pdn_stripe -grid stdcell_grid -layer met5 -width 8 -pitch 76.59 -offset 16.65 -spacing 1.7 -starts_with POWER
add_pdn_connect -grid stdcell_grid -layers {met4 met5}
add_pdn_stripe -grid stdcell_grid -layer met1 -width 0.48 -followpins
add_pdn_connect -grid stdcell_grid -layers {met1 met4}
define_pdn_grid -macro -default -name macro -starts_with POWER -halo {10 10}
add_pdn_connect -grid macro -layers {met4 met5}
pdngen
foreach n {VPWR VGND} { puts "$n cell and memory pins [llength [[$b findNet $n] getITerms]], chip pins [llength [[$b findNet $n] getBTerms]]"; if {[catch {check_power_grid -net $n} m]} { puts "GRID $n BAD $m" } else { puts "GRID $n connected" } }
write_db $::env(OUT)/pr.odb
