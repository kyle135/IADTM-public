# Author: Kyle D. Gilsdorf
# ---------------------------------------------------------------------------
# Platform Designer system for the A-E4GX PCIe endpoint (Quartus 18.0).
# Build: qsys-script --script=gx75_pcie.tcl ; qsys-generate gx75_pcie.qsys --synthesis=VERILOG
#
# IP_Compiler for PCI Express (Avalon-MM, Cyclone IV GX hard IP), Gen1 x4,
# completer-only. BAR0 (64 KiB) and BAR2 (256 MiB, the DDR2 window), both
# 32-bit non-prefetchable, reach the RTL through exported Avalon-MM bridges
# (64-bit data, byte addresses, span = BAR size). The host's bridge window for
# the slot is 257 MiB, so BAR2 cannot be larger. AER is on so the host can
# read which correctable errors the link reports (HW-030).
# Based on Altera's c4gx_gen1x4 example design.
# ---------------------------------------------------------------------------
package require -exact qsys 18.0
create_system gx75_pcie
set_project_property DEVICE_FAMILY "Cyclone IV GX"
set_project_property DEVICE EP4CGX75CF23I7

add_instance pcie altera_pcie_hard_ip
foreach {k v} {
    INTENDED_DEVICE_FAMILY "Cyclone IV GX"
    max_link_width 4
    p_pcie_txrx_clock "100 MHz"
    p_pcie_test_out_width "9bits"
    p_pcie_version 2.0
    NUM_PREFETCH_MASTERS 1
    vendor_id 4466
    device_id 57461
    revision_id 1
    class_code 16711680
    subsystem_vendor_id 4466
    subsystem_device_id 57461
    max_payload_size 0
    p_pcie_target_performance_preset High
    CB_PCIE_MODE 1
    CG_IMPL_CRA_AV_SLAVE_PORT 0
    CG_ENABLE_A2P_INTERRUPT 0
    RXM_DATA_WIDTH 64
    RXM_BEN_WIDTH 8
    my_advanced_errors true
} { set_instance_parameter_value pcie $k $v }
set_instance_parameter_value pcie "BAR Type" {{32 bit Non-Prefetchable} {Not used} {32 bit Non-Prefetchable} {Not used} {Not used} {Not used}}

add_instance bar0 altera_avalon_mm_bridge
set_instance_parameter_value bar0 DATA_WIDTH 64
set_instance_parameter_value bar0 ADDRESS_WIDTH 16
set_instance_parameter_value bar0 ADDRESS_UNITS SYMBOLS
set_instance_parameter_value bar0 MAX_BURST_SIZE 1
set_instance_parameter_value bar0 MAX_PENDING_RESPONSES 4

add_connection pcie.pcie_core_clk   bar0.clk
add_connection pcie.pcie_core_reset bar0.reset
add_connection pcie.bar0 bar0.s0
set_connection_parameter_value pcie.bar0/bar0.s0 baseAddress 0x0

add_interface bar0_m avalon master
set_interface_property bar0_m EXPORT_OF bar0.m0

add_instance bar2 altera_avalon_mm_bridge
set_instance_parameter_value bar2 DATA_WIDTH 64
set_instance_parameter_value bar2 ADDRESS_WIDTH 28
set_instance_parameter_value bar2 ADDRESS_UNITS SYMBOLS
set_instance_parameter_value bar2 MAX_BURST_SIZE 1
set_instance_parameter_value bar2 MAX_PENDING_RESPONSES 8
add_connection pcie.pcie_core_clk   bar2.clk
add_connection pcie.pcie_core_reset bar2.reset
add_connection pcie.bar2 bar2.s0
set_connection_parameter_value pcie.bar2/bar2.s0 baseAddress 0x0
add_interface bar2_m avalon master
set_interface_property bar2_m EXPORT_OF bar2.m0

# The core clock and reset also leave the system for the RTL behind bar0_m. An
# interface cannot be both connected and exported, so they go out through
# bridges that are fed from the same source.
add_instance core_clk altera_clock_bridge
set_instance_parameter_value core_clk EXPLICIT_CLOCK_RATE 125000000
add_connection pcie.pcie_core_clk core_clk.in_clk
add_interface core_clk clock start
set_interface_property core_clk EXPORT_OF core_clk.out_clk
add_instance core_reset altera_reset_bridge
set_instance_parameter_value core_reset ACTIVE_LOW_RESET 1
set_instance_parameter_value core_reset SYNCHRONOUS_EDGES deassert
add_connection pcie.pcie_core_clk   core_reset.clk
add_connection pcie.pcie_core_reset core_reset.in_reset
add_interface core_reset reset start
set_interface_property core_reset EXPORT_OF core_reset.out_reset

foreach {ifc type dir} {
    refclk conduit end   test_in conduit end   pcie_rstn conduit end   clocks_sim conduit end
    reconfig_busy conduit end   pipe_ext conduit end   test_out conduit end
    rx_in conduit end   tx_out conduit end   reconfig_togxb conduit end
    reconfig_fromgxb_0 conduit end   powerdown conduit end
    reconfig_gxbclk clock end   fixedclk clock end   cal_blk_clk clock end
} {
    add_interface pcie_$ifc $type $dir
    set_interface_property pcie_$ifc EXPORT_OF pcie.$ifc
}
save_system gx75_pcie.qsys
