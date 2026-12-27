# SPDX-License-Identifier: CERN-OHL-P-2.0
# Author: Kyle D. Gilsdorf
# The Saturn (hdl/ss_qk7_top.sv), besides the constraints every console image has (console.xdc,
# console_scaler.xdc, ddr3_port.xdc). Its 57.23 MHz and the board's 25 MHz meet in the line
# scaler and in these synchronisers.
set_false_path -to [get_cells -hierarchical -filter { NAME =~ *r_in_s_reg[0]* || NAME =~ *r_port_err_s_reg[0]* }]

## D7 (SS_SCOPE.md): every register and memory inside a hit_sh2 moves only on i_ce_sys,
## which never comes on two clocks in a row (hdl/ss_qk7_core.sv), so a path that starts
## and ends inside the same SH-2 has two clocks. So does a path into an SH-2 from the
## registers that stage its inputs on i_ce_sys clocks: ss_cbus's r_m_ready and r_m_rdat
## (the bus's answer) and ss's r_m_rst_n, r_s_rst_n, r_nmi_n, r_fti_m, r_fti_s, r_irl,
## r_ivec_ready and r_ivec. Every other path (the clock enables, ss_cbus's own state, the
## devices, the SH-2s' outputs) keeps one clock. XDC has no foreach: one block per CPU.
## (get_cells -regexp found none of these: globs in a -hier filter, as for the SH-2s.)
set in_cells [get_cells -hier -filter { IS_SEQUENTIAL && (NAME =~ u_core/u_ss/r_m_rst_n_reg* || NAME =~ u_core/u_ss/r_s_rst_n_reg* || NAME =~ u_core/u_ss/r_nmi_n_reg* || NAME =~ u_core/u_ss/r_fti_m_reg* || NAME =~ u_core/u_ss/r_fti_s_reg* || NAME =~ u_core/u_ss/r_irl_reg* || NAME =~ u_core/u_ss/r_ivec_ready_reg* || NAME =~ u_core/u_ss/r_ivec_reg* || NAME =~ u_core/u_ss/u_cbus/r_m_ready_reg* || NAME =~ u_core/u_ss/u_cbus/r_m_rdat_reg*) }]
set m_cells [get_cells -hier -filter { NAME =~ u_core/u_ss/u_sh2_master/* && IS_SEQUENTIAL }]
set_multicycle_path 2 -setup -from $m_cells  -to $m_cells
set_multicycle_path 2 -setup -from $in_cells -to $m_cells
set_multicycle_path 1 -hold  -from $m_cells  -to $m_cells
set_multicycle_path 1 -hold  -from $in_cells -to $m_cells
set s_cells [get_cells -hier -filter { NAME =~ u_core/u_ss/u_sh2_slave/* && IS_SEQUENTIAL }]
set_multicycle_path 2 -setup -from $s_cells  -to $s_cells
set_multicycle_path 2 -setup -from $in_cells -to $s_cells
set_multicycle_path 1 -hold  -from $s_cells  -to $s_cells
set_multicycle_path 1 -hold  -from $in_cells -to $s_cells

## Gate 7 step 1: the 68000 (mot_68000 in ss_scsp) moves only on i_ce_68k, which is
## i_ce_scsp (22.5792 MHz). It comes 512 times in 1298 clocks, evenly, never on two in a row, so the enable is 2 or 3 clocks apart: a path that
## starts and ends inside the 68000 has two clocks. As a single-cycle design it missed by
## about 7.6 ns (the read-ahead address, as in the mot_68000 README). The paths into it
## from ss_scsp's bus bridge (r_c_done, r_c_rdat), which change on any clock, keep one.
set k_cells [get_cells -hier -filter { NAME =~ u_core/u_ss/u_scsp/u_mot_68000/* && IS_SEQUENTIAL }]
set_multicycle_path 2 -setup -from $k_cells -to $k_cells
set_multicycle_path 1 -hold  -from $k_cells -to $k_cells

## Out of an SH-2: its bus outputs change only on i_ce_sys clocks and hold until the
## answer, and ss_cbus registers the grant (o_req comes from its registers only), so a
## device acts on an SH-2's address, data and enables two fabric clocks after they
## change at the earliest. So paths from an SH-2 to the devices (u_ss but the SH-2s and
## ss_cbus) and to ss_ddr have two clocks. ss_cbus's grant (r_busy, r_owner and
## r_last_slave, which read the requests directly) and the board top (the PCs) keep one
## clock. The
## master's vector fetch (o_iack, o_iack_lvl) reaches the SCU through registers that
## load on i_ce_sys only (ss.sv), so the SCU never acts on it in its first clock.
## ss_ddr_arb (u_arb) is like ss_ddr: it acts on the C-bus port only while ss_cbus's
## registered request is up, and the SH-2 holds its outputs through the cycle.
## ss_smem_axi (u_smem, sound RAM on HP2, Gate 7 step 6) is the same: an SH-2 reaches it
## through ss_cbus's registered request and the SCSP's arbiter, and it loads the address
## and data into its request register only while that request is up.
set dev_cells [get_cells -hier -filter { IS_SEQUENTIAL && ((NAME =~ u_core/u_ss/* && NAME !~ u_core/u_ss/u_sh2_* && NAME !~ u_core/u_ss/u_cbus/*) || NAME =~ u_core/u_ddr/* || NAME =~ u_core/u_arb/* || NAME =~ u_core/u_smem/*) }]
set_multicycle_path 2 -setup -from $m_cells -to $dev_cells
set_multicycle_path 1 -hold  -from $m_cells -to $dev_cells
set_multicycle_path 2 -setup -from $s_cells -to $dev_cells
set_multicycle_path 1 -hold  -from $s_cells -to $dev_cells
## ss_cbus's r_rdat loads a device's read data only with the device's ready, which comes
## after the registered grant, so it is two clocks from an SH-2's address too. So are
## r_done, r_lock and r_beats, which take the same ready and read an SH-2 only while
## r_busy is up; a check in ss_cbus stops the simulation if an SH-2 moves during a cycle.
set rdat_cells [get_cells -hier -filter { IS_SEQUENTIAL && (NAME =~ u_core/u_ss/u_cbus/r_rdat_reg* || NAME =~ u_core/u_ss/u_cbus/r_done_reg* || NAME =~ u_core/u_ss/u_cbus/r_lock_reg* || NAME =~ u_core/u_ss/u_cbus/r_beats_reg*) }]
set_multicycle_path 2 -setup -from $m_cells -to $rdat_cells
set_multicycle_path 1 -hold  -from $m_cells -to $rdat_cells
set_multicycle_path 2 -setup -from $s_cells -to $rdat_cells
set_multicycle_path 1 -hold  -from $s_cells -to $rdat_cells
## The SH-2s' resets gate their bus outputs, so they reach the same cells the same way.
## ss_cbus has taken the bus from an SH-2 (i_m_off, from ss's r_m_on and r_s_on) at least
## a clock before its reset changes, so no device acts on the change: two clocks.
set rst_cells [get_cells -hier -filter { IS_SEQUENTIAL && (NAME =~ u_core/u_ss/r_m_rst_n_reg* || NAME =~ u_core/u_ss/r_s_rst_n_reg*) }]
set_multicycle_path 2 -setup -from $rst_cells -to $dev_cells
set_multicycle_path 1 -hold  -from $rst_cells -to $dev_cells
set_multicycle_path 2 -setup -from $rst_cells -to $rdat_cells
set_multicycle_path 1 -hold  -from $rst_cells -to $rdat_cells
