# Author: Kyle D. Gilsdorf
# Synthesis, no project on disk. Run from build/<image>/ by "make synth".
#   vivado -mode batch -source synth.tcl -tclargs <sources.tcl> <part> <top> <mig prj or ->
# sources.tcl sets SOURCES (RTL), XDCS (constraints) DEFINES (Verilog
# macros) and INCLUDES (directories).
lassign $argv sources_file part top mig_prj

create_project -in_memory -part $part
source $sources_file
if {$mig_prj ne "-"} {
    source [file join [file dirname [info script]] ddr3_mig.tcl]
    ddr3_mig_generate $mig_prj [file join [pwd] ip]
    synth_ip [get_ips ddr3_mig]
}
read_verilog -sv $SOURCES
read_xdc $XDCS
set defines [list -verilog_define XILINX_VIVADO]
foreach d $DEFINES { lappend defines -verilog_define $d }
if {[llength $INCLUDES]} { lappend defines -include_dirs $INCLUDES }
synth_design -top $top -part $part {*}$defines
write_checkpoint -force post_synth.dcp
report_utilization -file post_synth_util.rpt
