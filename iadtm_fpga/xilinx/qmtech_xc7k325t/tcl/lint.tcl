# Author: Kyle D. Gilsdorf
# RTL elaboration only (no constraints, no netlist): catches syntax, width and hierarchy
# errors in the Vivado front end. Run from build/<image>/ by "make verilog".
#   vivado -mode batch -source lint.tcl -tclargs <sources.tcl> <part> <top> <mig prj or ->
lassign $argv sources_file part top mig_prj

create_project -in_memory -part $part
source $sources_file
if {$mig_prj ne "-"} {
    source [file join [file dirname [info script]] ddr3_mig.tcl]
    ddr3_mig_generate $mig_prj [file join [pwd] ip]
}
read_verilog -sv $SOURCES
set defines [list -verilog_define XILINX_VIVADO]
foreach d $DEFINES { lappend defines -verilog_define $d }
if {[llength $INCLUDES]} { lappend defines -include_dirs $INCLUDES }
synth_design -top $top -part $part {*}$defines -rtl
