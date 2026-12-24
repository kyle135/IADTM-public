#------------------------------------------------------------------------------
# Licensing:    Copyright (c) 2018 Kyle D. Gilsdorf (It's All Digital To Me).
#               SPDX-License-Identifier: CERN-OHL-P-2.0
# Company:      It's All Digital To Me
# Author:       Kyle D. Gilsdorf
# Description:  File list for the Mega Drive / Genesis console unit build.
#------------------------------------------------------------------------------
CURRENT_MAKEFILE   := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY := $(dir $(CURRENT_MAKEFILE))
IADTM_IP_DIRECTORY := $(abspath $(MAKEFILE_DIRECTORY)/../../../..)
MD_DIRECTORY       := $(abspath $(MAKEFILE_DIRECTORY)/..)

# One TOPS entry per hvl/*_tb.sv testbench (base name, tools.mk appends _tb).
MD_TOPS := \
	md \
	md_clkgen \
	md_cpu_map \
	md_gate2 \
	md_gate3 \
	md_gate4 \
	md_gate5 \
	md_gate6 \
	md_gate7 \
	md_gate8 \
	md_gate9 \
	md_cart \
	md_fm \
	md_psg \
	md_snd_mix \
	md_vdp \
	md_vdp_dma \
	md_io \
	md_irq \
	md_ym2612
#------------------------------------------------------------------------------
# Localism
MD_HDL_DIRECTORY := $(abspath $(MD_DIRECTORY)/hdl)
MD_HVL_DIRECTORY := $(abspath $(MD_DIRECTORY)/hvl)
#------------------------------------------------------------------------------
# Cross-unit dependencies
MOT_68000_DIRECTORY := $(IADTM_IP_DIRECTORY)/units/cpu/mot_68000
MEMORY_DIRECTORY    := $(IADTM_IP_DIRECTORY)/units/memory
ZIL_Z80_DIRECTORY   := $(IADTM_IP_DIRECTORY)/units/cpu/zil_z80
NG_HDL_DIRECTORY    := $(IADTM_IP_DIRECTORY)/units/consoles/ng/hdl
#------------------------------------------------------------------------------
# No DPI C-model for the Mega Drive
ALL_C_INCLUDE =
ALL_C_FILES   =
#------------------------------------------------------------------------------
# Specify Verilog Include Directories (hvl holds the benches' md_map_ref.svh;
# ng/hdl holds ng_fm_tables.svh, which md_fm includes)
ALL_VERILOG_INCLUDE += \
	$(MD_HDL_DIRECTORY) \
	$(MD_HVL_DIRECTORY) \
	$(NG_HDL_DIRECTORY)
#------------------------------------------------------------------------------
# Specify Verilog HDL Files (dependency order: leaf blocks first, top last)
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
	$(ZIL_Z80_DIRECTORY)/hdl/z80_pkg.sv \
	$(ZIL_Z80_DIRECTORY)/hdl/z80_alu.sv \
	$(ZIL_Z80_DIRECTORY)/hdl/z80_bus_interface.sv \
	$(ZIL_Z80_DIRECTORY)/hdl/z80_control_unit.sv \
	$(ZIL_Z80_DIRECTORY)/hdl/z80_instruction_decode.sv \
	$(ZIL_Z80_DIRECTORY)/hdl/z80_pc_control.sv \
	$(ZIL_Z80_DIRECTORY)/hdl/z80_register_file.sv \
	$(ZIL_Z80_DIRECTORY)/hdl/z80_writeback_unit.sv \
	$(ZIL_Z80_DIRECTORY)/hdl/z80.sv \
	$(MEMORY_DIRECTORY)/simple_dual_port_memory/hdl/simple_dual_port_memory.sv \
	$(MEMORY_DIRECTORY)/true_dual_port_memory/hdl/true_dual_port_memory.sv \
	$(MD_HDL_DIRECTORY)/md_clkgen.sv \
	$(MD_HDL_DIRECTORY)/md_cpu_map.sv \
	$(MD_HDL_DIRECTORY)/md_io.sv \
	$(MD_HDL_DIRECTORY)/md_irq.sv \
	$(MD_HDL_DIRECTORY)/md_fm.sv \
	$(MD_HDL_DIRECTORY)/md_ym2612.sv \
	$(MD_HDL_DIRECTORY)/md_psg.sv \
	$(MD_HDL_DIRECTORY)/md_snd_mix.sv \
	$(MD_HDL_DIRECTORY)/md_zbus.sv \
	$(MD_HDL_DIRECTORY)/md_vdp.sv \
	$(MD_HDL_DIRECTORY)/md.sv \
	$(MD_HDL_DIRECTORY)/md_cart.sv
#------------------------------------------------------------------------------
# Specify Verilog HVL Files
ALL_VERILOG_HVL_FILES += \
	$(MD_HVL_DIRECTORY)/md_rom_model.sv \
	$(MD_HVL_DIRECTORY)/md_play_top.sv \
	$(MD_HVL_DIRECTORY)/md_cart_tb.sv \
	$(MD_HVL_DIRECTORY)/md_clkgen_tb.sv \
	$(MD_HVL_DIRECTORY)/md_cpu_map_tb.sv \
	$(MD_HVL_DIRECTORY)/md_io_tb.sv \
	$(MD_HVL_DIRECTORY)/md_irq_tb.sv \
	$(MD_HVL_DIRECTORY)/md_ym2612_tb.sv \
	$(MD_HVL_DIRECTORY)/md_fm_tb.sv \
	$(MD_HVL_DIRECTORY)/md_psg_tb.sv \
	$(MD_HVL_DIRECTORY)/md_snd_mix_tb.sv \
	$(MD_HVL_DIRECTORY)/md_vdp_tb.sv \
	$(MD_HVL_DIRECTORY)/md_vdp_dma_tb.sv \
	$(MD_HVL_DIRECTORY)/md_tb.sv \
	$(MD_HVL_DIRECTORY)/md_gate2_tb.sv \
	$(MD_HVL_DIRECTORY)/md_gate3_tb.sv \
	$(MD_HVL_DIRECTORY)/md_gate4_tb.sv \
	$(MD_HVL_DIRECTORY)/md_gate5_tb.sv \
	$(MD_HVL_DIRECTORY)/md_gate6_tb.sv \
	$(MD_HVL_DIRECTORY)/md_gate7_tb.sv \
	$(MD_HVL_DIRECTORY)/md_gate8_tb.sv \
	$(MD_HVL_DIRECTORY)/md_gate9_tb.sv
