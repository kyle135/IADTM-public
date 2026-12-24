#------------------------------------------------------------------------------
# Licensing:    Copyright (c) 2018 Kyle D. Gilsdorf (It's All Digital To Me).
#               SPDX-License-Identifier: CERN-OHL-P-2.0
# Company:      It's All Digital To Me
# Author:       Kyle D. Gilsdorf
# Description:  File list for the Neo Geo console unit build.
#------------------------------------------------------------------------------
CURRENT_MAKEFILE   := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY := $(dir $(CURRENT_MAKEFILE))
IADTM_IP_DIRECTORY := $(abspath $(MAKEFILE_DIRECTORY)/../../../..)
NG_DIRECTORY       := $(abspath $(MAKEFILE_DIRECTORY)/..)

# One TOPS entry per hvl/*_tb.sv testbench (base name, tools.mk appends _tb).
NG_TOPS := \
	ng \
	ng_adpcma \
	ng_adpcmb \
	ng_clkgen \
	ng_cpu_map \
	ng_fix_bank \
	ng_fm \
	ng_gate2 \
	ng_gate3 \
	ng_gate4 \
	ng_gate5 \
	ng_gate6 \
	ng_gate7 \
	ng_io \
	ng_irq \
	ng_lspc \
	ng_palette \
	ng_sma \
	ng_snd_mix \
	ng_sprite \
	ng_ssg \
	ng_watchdog \
	ng_ym2610 \
	ng_zmc
#------------------------------------------------------------------------------
# Localism
NG_HDL_DIRECTORY := $(abspath $(NG_DIRECTORY)/hdl)
NG_HVL_DIRECTORY := $(abspath $(NG_DIRECTORY)/hvl)
#------------------------------------------------------------------------------
# Cross-unit dependencies
MOT_68000_DIRECTORY := $(IADTM_IP_DIRECTORY)/units/cpu/mot_68000
MEMORY_DIRECTORY    := $(IADTM_IP_DIRECTORY)/units/memory
ZIL_Z80_DIRECTORY   := $(IADTM_IP_DIRECTORY)/units/cpu/zil_z80
#------------------------------------------------------------------------------
# No DPI C-model for the Neo Geo
ALL_C_INCLUDE =
ALL_C_FILES   =
#------------------------------------------------------------------------------
# Specify Verilog Include Directories (hvl holds the benches' ng_map_ref.svh)
ALL_VERILOG_INCLUDE += $(NG_HDL_DIRECTORY) $(NG_HVL_DIRECTORY)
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
	$(NG_HDL_DIRECTORY)/ng_clkgen.sv \
	$(NG_HDL_DIRECTORY)/ng_cpu_map.sv \
	$(NG_HDL_DIRECTORY)/ng_cart.sv \
	$(NG_HDL_DIRECTORY)/ng_io.sv \
	$(NG_HDL_DIRECTORY)/ng_irq.sv \
	$(NG_HDL_DIRECTORY)/ng_lspc.sv \
	$(NG_HDL_DIRECTORY)/ng_palette.sv \
	$(NG_HDL_DIRECTORY)/ng_fix.sv \
	$(NG_HDL_DIRECTORY)/ng_fix_bank.sv \
	$(NG_HDL_DIRECTORY)/ng_sprite.sv \
	$(NG_HDL_DIRECTORY)/ng_vout.sv \
	$(NG_HDL_DIRECTORY)/ng_watchdog.sv \
	$(NG_HDL_DIRECTORY)/ng_ssg.sv \
	$(NG_HDL_DIRECTORY)/ng_adpcma.sv \
	$(NG_HDL_DIRECTORY)/ng_adpcmb.sv \
	$(NG_HDL_DIRECTORY)/ng_fm.sv \
	$(NG_HDL_DIRECTORY)/ng_ym2610.sv \
	$(NG_HDL_DIRECTORY)/ng_zmc.sv \
	$(NG_HDL_DIRECTORY)/ng_snd_mix.sv \
	$(NG_HDL_DIRECTORY)/ng.sv
#------------------------------------------------------------------------------
# Specify Verilog HVL Files
ALL_VERILOG_HVL_FILES += \
	$(NG_HVL_DIRECTORY)/ng_rom_model.sv \
	$(NG_HVL_DIRECTORY)/ng_clkgen_tb.sv \
	$(NG_HVL_DIRECTORY)/ng_cpu_map_tb.sv \
	$(NG_HVL_DIRECTORY)/ng_io_tb.sv \
	$(NG_HVL_DIRECTORY)/ng_irq_tb.sv \
	$(NG_HVL_DIRECTORY)/ng_watchdog_tb.sv \
	$(NG_HVL_DIRECTORY)/ng_gate2_tb.sv \
	$(NG_HVL_DIRECTORY)/ng_gate3_tb.sv \
	$(NG_HVL_DIRECTORY)/ng_gate4_tb.sv \
	$(NG_HVL_DIRECTORY)/ng_gate5_tb.sv \
	$(NG_HVL_DIRECTORY)/ng_gate6_tb.sv \
	$(NG_HVL_DIRECTORY)/ng_gate7_tb.sv \
	$(NG_HVL_DIRECTORY)/ng_lspc_tb.sv \
	$(NG_HVL_DIRECTORY)/ng_fix_bank_tb.sv \
	$(NG_HVL_DIRECTORY)/ng_sma_tb.sv \
	$(NG_HVL_DIRECTORY)/ng_palette_tb.sv \
	$(NG_HVL_DIRECTORY)/ng_sprite_tb.sv \
	$(NG_HVL_DIRECTORY)/ng_ssg_tb.sv \
	$(NG_HVL_DIRECTORY)/ng_adpcma_tb.sv \
	$(NG_HVL_DIRECTORY)/ng_adpcmb_tb.sv \
	$(NG_HVL_DIRECTORY)/ng_fm_tb.sv \
	$(NG_HVL_DIRECTORY)/ng_snd_mix_tb.sv \
	$(NG_HVL_DIRECTORY)/ng_ym2610_tb.sv \
	$(NG_HVL_DIRECTORY)/ng_zmc_tb.sv \
	$(NG_HVL_DIRECTORY)/ng_tb.sv
