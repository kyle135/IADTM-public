# Trial placement of asic_top: floorplan, 32 macros placed by hand, global placement,
# electrical repair, setup repair, legalization. Ideal clock, no clock tree, no routing.
set P /root/asic/pdk/share/pdk/sky130A
set H $P/libs.ref/sky130_fd_sc_hd
set_thread_count 4
proc stage {s} { puts "=== $s [clock format [clock seconds] -format %H:%M:%S]"; flush stdout }
stage read
define_corners tt ss
read_liberty -corner tt $H/lib/sky130_fd_sc_hd__tt_025C_1v80.lib
read_liberty -corner ss $H/lib/sky130_fd_sc_hd__ss_100C_1v60.lib
foreach l [glob /root/asic/pl/lib/*.lib] { read_liberty -corner tt $l; read_liberty -corner ss $l }
read_lef $H/techlef/sky130_fd_sc_hd__nom.tlef
read_lef $H/lef/sky130_fd_sc_hd.lef
foreach l [glob /root/asic/sramlib/lef/*.lef] { read_lef $l }
read_verilog $::env(NETLIST)
link_design asic_top

# --- constraints: as in sta_sram.tcl
set part {}
foreach l [split [read [open /mnt/project-files/asic-synthesis/sram-macros/sta_sram.tcl]] "\n"] {
    if {[string match "set outs*" $l]} break
    if {[regexp {^(foreach l |read_verilog|link_design)} $l]} continue
    # -through exceptions make every buffer insertion rescan the reset nets, so the reset
    # nets are held at their inactive value instead; same paths leave the timing
    if {[string match "foreach n * set_false_path -through *" $l]} {
        lappend part {foreach n [dict keys $rn] { set d [get_pins -of_objects [get_nets $n] -filter "direction==output"]; puts "reset net $n [llength $d]"; if {[llength $d]} { set_case_analysis 1 $d } }}
        continue
    }
    lappend part $l
}
set ::env(CLK) i_clk; set ::env(RST) i_rst_n
eval [join $part "\n"]
foreach f [split [read [open $P/libs.tech/openlane/sky130_fd_sc_hd/drc_exclude.cells]] "\n"] { if {[string trim $f] ne ""} { catch {set_dont_use [string trim $f]} } }
foreach f {*lpflow* *probe* *__dly* *clkdly*} { catch {set_dont_use $f} }

# --- timing summary at both corners
proc summary {tag} {
    foreach c {tt ss} {
        set rp $::env(OUT)/${tag}_$c
        report_checks -path_delay max -corner $c -fields {fanout cap slew} -digits 2 > ${rp}_all.rpt
        report_checks -path_delay max -corner $c -from $::fpr -fields {fanout cap slew} -digits 2 > ${rp}_fpr.rpt
        foreach k {all fpr} {
            set t [read [open ${rp}_$k.rpt]]
            regexp {Startpoint: (\S+)} $t - s; regexp {Endpoint: (\S+)} $t - e
            set sl [lindex [regexp -inline {(-?[\d.]+)\s+slack} $t] 1]
            set half [string match "*sram*" $s]
            puts [format "RESULT %s %s %s: slack %s period %.2f  %s -> %s" $tag $c $k $sl [expr {10-($half?2:1)*$sl}] [nm [first $s]] [nm [first $e]]]
        }
    }
    puts "RESULT $tag tns [total_negative_slack -max] area [sta::format_area [rsz::design_area] 0]"
    flush stdout
}
proc first {n} { return [lindex [get_pins "[string map {[ \\[ ] \\]} $n]/*"] 0] }
proc nm {pin} { if {$pin eq "" || $pin eq "NULL"} {return "?"}; return "[get_full_name $pin] ([q_net [get_cells -of_objects $pin]])" }
set fpr {}
foreach c [all_registers -cells] { if {[regexp {u_cpu\.ex_cp1_adr\[} [q_net $c]]} { lappend fpr $c } }
puts "fpr address registers [llength $fpr]"
summary $::env(FIRST)
if {[info exists ::env(ONLY)]} exit

stage floorplan
set W 4300
initialize_floorplan -die_area "0 0 $W $W" -core_area "20 20 [expr $W-20] [expr $W-20]" -site unithd
foreach l [split [read [open $P/libs.tech/openlane/sky130_fd_sc_hd/tracks.info]] "\n"] {
    lassign $l lay d off pit
    if {$d eq "X"} { set o($lay) [list $off $pit] } elseif {$d eq "Y"} { make_tracks $lay -x_offset [lindex $o($lay) 0] -x_pitch [lindex $o($lay) 1] -y_offset $off -y_pitch $pit }
}
# Per core, from its corner of the die: D-cache row at the edge, I-cache stacked above it
set S(1k) {479.78 397.5}; set S(2k) {683.1 416.54}
set spots {
    2k 60 60   u_dcache.g_cache.u_data_sram.g_512.g_bank[0].u_sram
    2k 803 60  u_dcache.g_cache.u_data_sram.g_512.g_bank[1].u_sram
    1k 1546 60 u_dcache.g_cache.u_tag_sram.g_256.u_sram
    1k 60 577  u_icache.g_bank[0].u_data_sram.g_256.u_sram
    1k 600 577 u_icache.g_bank[1].u_data_sram.g_256.u_sram
    1k 60 1074 u_icache.g_bank[2].u_data_sram.g_256.u_sram
    1k 600 1074 u_icache.g_bank[3].u_data_sram.g_256.u_sram
    1k 60 1571 u_icache.u_tag_sram.g_256.u_sram
}
set insts [dict create]
foreach i [[ord::get_db_block] getInsts] { if {[[$i getMaster] isBlock]} { dict set insts [string map {\\ {}} [$i getName]] $i } }
puts "blocks [dict size $insts]"
foreach core {0 1 2 3} ori {R0 MY MX R180} {
    foreach {k x y n} $spots {
        lassign $S($k) w h
        if {$core & 1} { set x [expr {$W-$x-$w}] }
        if {$core & 2} { set y [expr {$W-$y-$h}] }
        set key [lsearch -inline -exact [dict keys $insts] "u_cpu.u_mips32_1x4.CPU_CORES\[$core\].$n"]
        if {$key eq ""} { error "no macro for core $core $n: [lindex [dict keys $insts] 0]" }
        set i [dict get $insts $key]
        $i setOrient $ori; $i setLocation [ord::microns_to_dbu $x] [ord::microns_to_dbu $y]; $i setPlacementStatus FIRM
    }
}
cut_rows -halo_width_x 10 -halo_width_y 10
tapcell -distance 13 -tapcell_master sky130_fd_sc_hd__tapvpwrvgnd_1
place_pins -hor_layers met3 -ver_layers met2
set_routing_layers -signal met1-met5 -clock met3-met5
foreach {l a} {met1 0.2 met2 0.2 met3 0.2 met4 0.3 met5 0.3} { set_global_routing_layer_adjustment $l $a }
set_wire_rc -signal -layers {met1 met2 met3 met4}
set_wire_rc -clock -layers {met3 met4 met5}
write_db $::env(OUT)/fp.odb
write_sdc $::env(OUT)/fp.sdc

# Reset nets (7,070 to 11,417 pins each) get their own tree with the clock's, later; timing leaves them out
foreach n [[ord::get_db_block] getNets] {
    if {[$n getSigType] eq "SIGNAL" && [llength [$n getITerms]] > 2000} { puts "left alone: [$n getName] [llength [$n getITerms]]"; $n setDoNotTouch 1 }
}
stage remove_buffers
# Mapping's fan-out buffer chains go; placement-aware repair builds new trees below
# (done on the netlist by unbuf.py: remove_buffers needs many minutes here)
stage global_placement
global_placement -density $::env(DENSITY) -timing_driven -pad_left 1 -pad_right 1
write_db $::env(OUT)/gpl.odb
estimate_parasitics -placement
stage repair_design
repair_design -verbose
estimate_parasitics -placement
summary designrepaired
write_db $::env(OUT)/rd.odb
stage repair_timing
repair_timing -setup -setup_margin 0 -repair_tns 0 -verbose
summary timingrepaired
write_db $::env(OUT)/rt.odb
stage legalize
detailed_placement
check_placement -verbose
estimate_parasitics -placement
summary placed
report_design_area
report_cell_usage
write_db $::env(OUT)/placed.odb
stage DONE
