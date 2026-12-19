
# The SH-2s: two clocks inside each, into each from the registers that stage its inputs,
# and out to the devices and ss_cbus's read data
set in_cells [get_cells -hier -filter { IS_SEQUENTIAL && (NAME =~ u_sh2/r_m_rst_n_reg* || NAME =~ u_sh2/r_s_rst_n_reg* || NAME =~ u_sh2/r_irl_m_reg* || NAME =~ u_sh2/r_irl_s_reg* || NAME =~ u_sh2/r_dreq_reg* || NAME =~ u_sh2/u_cbus/r_m_ready_reg* || NAME =~ u_sh2/u_cbus/r_m_rdat_reg*) }]
set m_cells [get_cells -hier -filter { NAME =~ u_sh2/u_sh2_master/* && IS_SEQUENTIAL }]
set s_cells [get_cells -hier -filter { NAME =~ u_sh2/u_sh2_slave/* && IS_SEQUENTIAL }]
set d_cells [get_cells -hier -filter { IS_SEQUENTIAL && NAME =~ u_sh2/* && NAME !~ u_sh2/u_sh2_* && (NAME !~ u_sh2/u_cbus/* || NAME =~ u_sh2/u_cbus/r_rdat_reg*) }]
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
