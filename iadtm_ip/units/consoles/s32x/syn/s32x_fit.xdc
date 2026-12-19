# Author: Kyle D. Gilsdorf
#----------------------------------------------------------------------------------------
# s32x_fit (the 32X's fit trial), out of context on the XC7Z020. The clocks are the Mega Drive
# board build's; its exceptions are md_zedboard.xdc's, and the SH-2s' are those of
# ss_zedboard.xdc, for i_ce on 3 of every 7 master clocks and never on two in a row.
#----------------------------------------------------------------------------------------
create_clock -name clk       -period 18.624 [get_ports i_clk_p]
create_clock -name clk_codec -period 37.248 [get_ports i_clk_codec_p]
create_clock -name clk_100   -period 10.000 [get_ports i_clk_100_p]
set_clock_groups -asynchronous -group {clk clk_codec} -group {clk_100}

# The Mega Drive: 68000 enables at least 3 clocks apart, Z80 MCLK/15
set k_cells [get_cells -hier -filter { NAME =~ u_core/u_md/*u_mot_68000/* && IS_SEQUENTIAL }]
set_multicycle_path 3 -setup -from $k_cells -to $k_cells
set_multicycle_path 2 -hold  -from $k_cells -to $k_cells
set z_cells [get_cells -hier -filter { NAME =~ u_core/u_md/*u_z80/* && IS_SEQUENTIAL }]
set_multicycle_path 2 -setup -from $z_cells -to $z_cells
set_multicycle_path 1 -hold  -from $z_cells -to $z_cells
# Synchronisers: the PS reset and the USB pads' reports (from the USB host's own clock)
set_false_path -to [get_cells -hierarchical -filter { NAME =~ *u_core/r_ps_s_reg[0]* }]
set_false_path -to [get_cells -hierarchical -filter { NAME =~ *u_usb_pad/r_meta_reg* }]
