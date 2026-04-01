# =============================================================================
# create_pcie_7x_0.tcl
#
# Creates the 7 Series Integrated Block for PCI Express (pcie_7x_0) IP
# configured for the XCK70T board:
#   - Gen2 x4, GTX Quad 116 (lanes A4/B2/D2/F2 TX, B6/C4/E4/G4 RX)
#   - 100 MHz reference clock
#   - 64-bit AXI Stream user interface
#   - BAR0: 128 MB
#
# USAGE: Open XCK70T.xpr in Vivado, then in the Tcl Console run:
#   source [get_property DIRECTORY [current_project]]/../tcl/create_pcie_7x_0.tcl
# =============================================================================

set proj_dir [get_property DIRECTORY [current_project]]
set ip_dir   [file join $proj_dir ip pcie]

file mkdir $ip_dir

create_ip \
    -name        pcie_7x \
    -vendor      xilinx.com \
    -library     ip \
    -module_name pcie_7x_0 \
    -dir         $ip_dir

set_property -dict [list \
    CONFIG.Max_Link_Width   {X4}         \
    CONFIG.Link_Speed       {5.0_GT/s}   \
    CONFIG.axi_data_width   {64_bit}     \
    CONFIG.Select_GT_Quad   {GTX_Quad_116} \
    CONFIG.Ref_Clk_Freq     {100_MHz}    \
    CONFIG.Bar0_Scale       {Megabytes}  \
    CONFIG.Bar0_Size        {128}        \
    CONFIG.User_Design_Flow {Basic}      \
] [get_ips pcie_7x_0]

generate_target all [get_ips pcie_7x_0]

puts "pcie_7x_0 created at: [get_property IP_DIR [get_ips pcie_7x_0]]"
