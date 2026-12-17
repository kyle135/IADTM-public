# Author: Kyle D. Gilsdorf
#----------------------------------------------------------------------------------------
# ILA on usbhost_zedboard's r_dbg_* taps (sourced by run_xilinx_impl.tcl after synthesis
# when XILINX_IMPL_DEBUG_TCL points here): 16384 samples at 48 MHz, stored
# only on r_dbg_chg (storage qualification) with the time in r_dbg_t.
#----------------------------------------------------------------------------------------
create_debug_core u_ila_0 ila
set_property C_DATA_DEPTH        16384 [get_debug_cores u_ila_0]
set_property C_EN_STRG_QUAL      true  [get_debug_cores u_ila_0]
set_property C_ADV_TRIGGER       false [get_debug_cores u_ila_0]
set_property C_TRIGIN_EN         false [get_debug_cores u_ila_0]
set_property C_TRIGOUT_EN        false [get_debug_cores u_ila_0]
set_property C_INPUT_PIPE_STAGES 0     [get_debug_cores u_ila_0]
set_property ALL_PROBE_SAME_MU     true [get_debug_cores u_ila_0]
set_property ALL_PROBE_SAME_MU_CNT 2    [get_debug_cores u_ila_0]

set_property port_width 1 [get_debug_ports u_ila_0/clk]
connect_debug_port u_ila_0/clk [get_nets w_clk]

set first 1
foreach name {r_dbg_line r_dbg_oe r_dbg_ls r_dbg_state1 r_dbg_state2 r_dbg_errs
              r_dbg_chg r_dbg_t r_dbg_rpt1 r_dbg_rpt2} {
    set nets [get_nets -quiet "${name}\[*\]"]
    if {![llength $nets]} {
        set nets [get_nets $name]
    }
    set nets [lsort -dictionary $nets]
    if {$first} {
        set port u_ila_0/probe0
        set first 0
    } else {
        set port [create_debug_port u_ila_0 probe]
    }
    set_property port_width [llength $nets] [get_debug_ports $port]
    connect_debug_port $port $nets
}
