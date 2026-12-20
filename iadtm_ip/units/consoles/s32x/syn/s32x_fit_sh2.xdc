
# The SH-2s run on i_ce, 3 of every 7 master clocks and never two in a row (decision D4),
# so these paths have two clocks:
#   inside each SH-2;
#   into an SH-2, from the registers that change on i_ce only (reset, interrupt levels,
#     DREQ, s32x_bus's ready and data) and from r_owner, which changes while ready is low;
#   out of an SH-2 into the devices (s32x_sh2's word port, s32x_sdram, s32x_sys, s32x_cart,
#     s32x_vdp)
#     and s32x_bus's longwords: they take nothing before s32x_bus's r_dev, which is set a
#     clock after the SH-2's outputs change, and the SH-2 holds those while it is set.
# s32x_bus's own registers see a request in its first clock, so they get one clock.
set sh2 u_core/u_md/u_s32x/u_sh2
set in_cells [get_cells -hier -filter "IS_SEQUENTIAL && (NAME =~ $sh2/r_rst_n_reg* || NAME =~ $sh2/r_irl_reg* || NAME =~ $sh2/r_dreq_reg* || NAME =~ $sh2/u_bus/r_ready_reg* || NAME =~ $sh2/u_bus/o_m_rdat_reg* || NAME =~ $sh2/u_bus/r_owner_reg*)"]
set m_cells [get_cells -hier -filter "IS_SEQUENTIAL && NAME =~ $sh2/u_master/*"]
set s_cells [get_cells -hier -filter "IS_SEQUENTIAL && NAME =~ $sh2/u_slave/*"]
set d_cells [get_cells -hier -filter "IS_SEQUENTIAL && (NAME =~ u_core/u_md/u_s32x/u_sdram/* || NAME =~ u_core/u_md/u_s32x/u_sys/* || NAME =~ u_core/u_md/u_s32x/u_cart/* || NAME =~ u_core/u_md/u_s32x/u_vdp/* || (NAME =~ $sh2/* && NAME !~ $sh2/u_master/* && NAME !~ $sh2/u_slave/* && (NAME !~ $sh2/u_bus/* || NAME =~ $sh2/u_bus/r_buf_reg*)))"]
set_multicycle_path 2 -setup -from $m_cells  -to $m_cells
set_multicycle_path 1 -hold  -from $m_cells  -to $m_cells
set_multicycle_path 2 -setup -from $s_cells  -to $s_cells
set_multicycle_path 1 -hold  -from $s_cells  -to $s_cells
set_multicycle_path 2 -setup -from $in_cells -to $m_cells
set_multicycle_path 1 -hold  -from $in_cells -to $m_cells
set_multicycle_path 2 -setup -from $in_cells -to $s_cells
set_multicycle_path 1 -hold  -from $in_cells -to $s_cells
set_multicycle_path 2 -setup -from $m_cells  -to $d_cells
set_multicycle_path 1 -hold  -from $m_cells  -to $d_cells
set_multicycle_path 2 -setup -from $s_cells  -to $d_cells
set_multicycle_path 1 -hold  -from $s_cells  -to $d_cells
