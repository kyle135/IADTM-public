#------------------------------------------------------------------------------
# Licensing:    Copyright (c) 2026 Kyle D. Gilsdorf (It's All Digital To Me).
#               SPDX-License-Identifier: CERN-OHL-P-2.0
# Company:      It's All Digital To Me
# Author:       Kyle D. Gilsdorf
# Description:  File list for the Sega Saturn console unit build.
#------------------------------------------------------------------------------
CURRENT_MAKEFILE   := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY := $(dir $(CURRENT_MAKEFILE))
IADTM_IP_DIRECTORY := $(abspath $(MAKEFILE_DIRECTORY)/../../../..)
SS_DIRECTORY       := $(abspath $(MAKEFILE_DIRECTORY)/..)

# One TOPS entry per hvl/*_tb.sv testbench (base name, tools.mk appends _tb).
SS_TOPS := \
	ss \
	ss_b16 \
	ss_backup \
	ss_cart \
	ss_cbus \
	ss_cdblock \
	ss_ddr \
	ss_ddr_arb \
	ss_divu \
	ss_sh2cache \
	ss_smem_axi \
	ss_map \
	ss_scu \
	ss_scu_dma \
	ss_scu_timer \
	ss_vdp2_mem \
	ss_smpc
#------------------------------------------------------------------------------
# Localism
SS_HDL_DIRECTORY := $(abspath $(SS_DIRECTORY)/hdl)
SS_HVL_DIRECTORY := $(abspath $(SS_DIRECTORY)/hvl)
#------------------------------------------------------------------------------
# Cross-unit dependencies
MOT_68000_DIRECTORY := $(IADTM_IP_DIRECTORY)/units/cpu/mot_68000
HIT_SH2_DIRECTORY   := $(IADTM_IP_DIRECTORY)/units/cpu/hit_sh2
# hit_sh2: the SH7604 (core, on-chip modules); the top, hit_sh2.sv, last
HIT_SH2_SOURCES     := $(HIT_SH2_DIRECTORY)/hdl/hit_sh2_core.sv \
                       $(HIT_SH2_DIRECTORY)/hdl/hit_sh2_intc.sv \
                       $(HIT_SH2_DIRECTORY)/hdl/hit_sh2_divu.sv \
                       $(HIT_SH2_DIRECTORY)/hdl/hit_sh2_frt.sv \
                       $(HIT_SH2_DIRECTORY)/hdl/hit_sh2_wdt.sv \
                       $(HIT_SH2_DIRECTORY)/hdl/hit_sh2_bsc.sv \
                       $(HIT_SH2_DIRECTORY)/hdl/hit_sh2_stubs.sv \
                       $(HIT_SH2_DIRECTORY)/hdl/hit_sh2_cache.sv \
                       $(HIT_SH2_DIRECTORY)/hdl/hit_sh2_dmac.sv \
                       $(HIT_SH2_DIRECTORY)/hdl/hit_sh2_sci.sv \
                       $(HIT_SH2_DIRECTORY)/hdl/hit_sh2.sv
#------------------------------------------------------------------------------
ALL_C_INCLUDE =
ALL_C_FILES   =
#------------------------------------------------------------------------------
# Verilog include directories (hdl: ss_defs.svh; hvl: ss_map_ref.svh)
ALL_VERILOG_INCLUDE += \
	$(SS_HDL_DIRECTORY) \
	$(SS_HVL_DIRECTORY)
#------------------------------------------------------------------------------
# Verilog HDL files (dependency order: leaf blocks first, top last)
ALL_VERILOG_HDL_FILES += \
	$(MOT_68000_DIRECTORY)/hdl/mot_68000_register_file.sv \
	$(MOT_68000_DIRECTORY)/hdl/mot_68000_program_counter.sv \
	$(MOT_68000_DIRECTORY)/hdl/mot_68000_status_register.sv \
	$(MOT_68000_DIRECTORY)/hdl/mot_68000_instruction_register.sv \
	$(MOT_68000_DIRECTORY)/hdl/mot_68000_decoder.sv \
	$(MOT_68000_DIRECTORY)/hdl/mot_68000_ea_unit.sv \
	$(MOT_68000_DIRECTORY)/hdl/mot_68000_movem_unit.sv \
	$(MOT_68000_DIRECTORY)/hdl/mot_68000_move_unit.sv \
	$(MOT_68000_DIRECTORY)/hdl/mot_68000_alu.sv \
	$(MOT_68000_DIRECTORY)/hdl/mot_68000_shift_unit.sv \
	$(MOT_68000_DIRECTORY)/hdl/mot_68000_bit_unit.sv \
	$(MOT_68000_DIRECTORY)/hdl/mot_68000_condition_unit.sv \
	$(MOT_68000_DIRECTORY)/hdl/mot_68000_branch_unit.sv \
	$(MOT_68000_DIRECTORY)/hdl/mot_68000_bus_cycle_unit.sv \
	$(MOT_68000_DIRECTORY)/hdl/mot_68000_bus_grant.sv \
	$(MOT_68000_DIRECTORY)/hdl/mot_68000_bus_arbiter.sv \
	$(MOT_68000_DIRECTORY)/hdl/mot_68000_stack_unit.sv \
	$(MOT_68000_DIRECTORY)/hdl/mot_68000_operand_unit.sv \
	$(MOT_68000_DIRECTORY)/hdl/mot_68000_muldiv.sv \
	$(MOT_68000_DIRECTORY)/hdl/mot_68000_cycle_table.sv \
	$(MOT_68000_DIRECTORY)/hdl/mot_68000_bcd.sv \
	$(MOT_68000_DIRECTORY)/hdl/mot_68000_fetch_sequencer.sv \
	$(MOT_68000_DIRECTORY)/hdl/mot_68000_prefetch.sv \
	$(MOT_68000_DIRECTORY)/hdl/mot_68000_prefetch_queue.sv \
	$(MOT_68000_DIRECTORY)/hdl/mot_68000_bus_schedule.sv \
	$(MOT_68000_DIRECTORY)/hdl/mot_68000_control_length_unit.sv \
	$(MOT_68000_DIRECTORY)/hdl/mot_68000_fetch_controller.sv \
	$(MOT_68000_DIRECTORY)/hdl/mot_68000_instruction_prefix.sv \
	$(MOT_68000_DIRECTORY)/hdl/mot_68000.sv \
	$(HIT_SH2_SOURCES) \
	$(SS_HDL_DIRECTORY)/ss_map.sv \
	$(SS_HDL_DIRECTORY)/ss_cbus.sv \
	$(SS_HDL_DIRECTORY)/ss_regfile.sv \
	$(SS_HDL_DIRECTORY)/ss_b16.sv \
	$(SS_HDL_DIRECTORY)/ss_ddr.sv \
	$(SS_HDL_DIRECTORY)/ss_backup.sv \
	$(SS_HDL_DIRECTORY)/ss_cart.sv \
	$(SS_HDL_DIRECTORY)/ss_ddr_arb.sv \
	$(SS_HDL_DIRECTORY)/ss_scu_dsp.sv \
	$(SS_HDL_DIRECTORY)/ss_scu.sv \
	$(SS_HDL_DIRECTORY)/ss_smpc.sv \
	$(SS_HDL_DIRECTORY)/ss_cdblock.sv \
	$(SS_HDL_DIRECTORY)/ss_arb.sv \
	$(SS_HDL_DIRECTORY)/ss_scsp_ctl.sv \
	$(SS_HDL_DIRECTORY)/ss_scsp_slot.sv \
	$(SS_HDL_DIRECTORY)/ss_scsp_dsp.sv \
	$(SS_HDL_DIRECTORY)/ss_scsp.sv \
	$(SS_HDL_DIRECTORY)/ss_v1_axi.sv \
	$(SS_HDL_DIRECTORY)/ss_smem_axi.sv \
	$(SS_HDL_DIRECTORY)/ss_vdp1_mem.sv \
	$(SS_HDL_DIRECTORY)/ss_vdp1_fbram.sv \
	$(SS_HDL_DIRECTORY)/ss_vdp1_erase.sv \
	$(SS_HDL_DIRECTORY)/ss_vdp1_disp.sv \
	$(SS_HDL_DIRECTORY)/ss_vdp1_cmd.sv \
	$(SS_HDL_DIRECTORY)/ss_vdp1_line.sv \
	$(SS_HDL_DIRECTORY)/ss_vdp1_plot.sv \
	$(SS_HDL_DIRECTORY)/ss_vdp1_pick.sv \
	$(SS_HDL_DIRECTORY)/ss_vdp1_ramp.sv \
	$(SS_HDL_DIRECTORY)/ss_vdp1_tex.sv \
	$(SS_HDL_DIRECTORY)/ss_vdp1_draw.sv \
	$(SS_HDL_DIRECTORY)/ss_vdp1.sv \
	$(SS_HDL_DIRECTORY)/ss_vdp2_pkg.sv \
	$(SS_HDL_DIRECTORY)/ss_vdp2_mem.sv \
	$(SS_HDL_DIRECTORY)/ss_vdp2_rdot.sv \
	$(SS_HDL_DIRECTORY)/ss_vdp2_rot.sv \
	$(SS_HDL_DIRECTORY)/ss_vdp2_scroll.sv \
	$(SS_HDL_DIRECTORY)/ss_vdp2.sv \
	$(SS_HDL_DIRECTORY)/ss.sv
#------------------------------------------------------------------------------
# Verilog HVL files
ALL_VERILOG_HVL_FILES += \
	$(SS_HVL_DIRECTORY)/ss_map_tb.sv \
	$(SS_HVL_DIRECTORY)/ss_divu_tb.sv \
	$(SS_HVL_DIRECTORY)/ss_sh2cache_tb.sv \
	$(SS_HVL_DIRECTORY)/ss_cbus_tb.sv \
	$(SS_HVL_DIRECTORY)/ss_b16_tb.sv \
	$(SS_HVL_DIRECTORY)/ss_backup_tb.sv \
	$(SS_HVL_DIRECTORY)/ss_cart_tb.sv \
	$(SS_HVL_DIRECTORY)/ss_cdblock_tb.sv \
	$(SS_HVL_DIRECTORY)/ss_axi_ddr_model.sv \
	$(SS_HVL_DIRECTORY)/ss_v1mem_model.sv \
	$(SS_HVL_DIRECTORY)/ss_axi_hp_model.sv \
	$(SS_HVL_DIRECTORY)/ss_ddr_tb.sv \
	$(SS_HVL_DIRECTORY)/ss_ddr_arb_tb.sv \
	$(SS_HVL_DIRECTORY)/ss_smem_axi_tb.sv \
	$(SS_HVL_DIRECTORY)/ss_scu_tb.sv \
	$(SS_HVL_DIRECTORY)/ss_scu_dma_tb.sv \
	$(SS_HVL_DIRECTORY)/ss_scu_timer_tb.sv \
	$(SS_HVL_DIRECTORY)/ss_vdp2_mem_tb.sv \
	$(SS_HVL_DIRECTORY)/ss_smpc_tb.sv \
	$(SS_HVL_DIRECTORY)/ss_tb.sv
