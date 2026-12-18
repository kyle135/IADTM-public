#------------------------------------------------------------------------------
# Licensing:    Copyright (c) 2018 Kyle D. Gilsdorf (It's All Digital To Me).
#               SPDX-License-Identifier: CERN-OHL-P-2.0
# Company:      It's All Digital To Me
# Author:       Kyle D. Gilsdorf
# Description:  File list for the standalone SMS console unit build.
#------------------------------------------------------------------------------
CURRENT_MAKEFILE   := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY := $(dir $(CURRENT_MAKEFILE))
IADTM_IP_DIRECTORY := $(abspath $(MAKEFILE_DIRECTORY)/../../../..)
SMS_DIRECTORY       := $(abspath $(MAKEFILE_DIRECTORY)/..)

# One TOPS entry per hvl/*_tb.sv testbench (base name, tools.mk appends _tb).
SMS_TOPS := \
	sms_cpu_map \
	sms_fpga_top \
	sms_joypad
#------------------------------------------------------------------------------
# Localism
SMS_HDL_DIRECTORY := $(abspath $(SMS_DIRECTORY)/hdl)
SMS_HVL_DIRECTORY := $(abspath $(SMS_DIRECTORY)/hvl)
#------------------------------------------------------------------------------
# Cross-unit dependencies
ZIL_Z80_DIRECTORY := $(IADTM_IP_DIRECTORY)/units/cpu/zil_z80
MEMORY_DIRECTORY   := $(IADTM_IP_DIRECTORY)/units/memory
VGA_DIRECTORY       := $(IADTM_IP_DIRECTORY)/units/display/vga
#------------------------------------------------------------------------------
# No DPI C-model for SMS
ALL_C_INCLUDE =
ALL_C_FILES   =
#------------------------------------------------------------------------------
# Specify Verilog Include Directories
ALL_VERILOG_INCLUDE += $(SMS_HDL_DIRECTORY)
#------------------------------------------------------------------------------
# Specify Verilog HDL Files (dependency order: leaf blocks first, top last)
ALL_VERILOG_HDL_FILES += \
	$(ZIL_Z80_DIRECTORY)/hdl/z80_pkg.sv \
	$(ZIL_Z80_DIRECTORY)/hdl/z80_alu.sv \
	$(ZIL_Z80_DIRECTORY)/hdl/z80_bus_interface.sv \
	$(ZIL_Z80_DIRECTORY)/hdl/z80_control_unit.sv \
	$(ZIL_Z80_DIRECTORY)/hdl/z80_instruction_decode.sv \
	$(ZIL_Z80_DIRECTORY)/hdl/z80_pc_control.sv \
	$(ZIL_Z80_DIRECTORY)/hdl/z80_register_file.sv \
	$(ZIL_Z80_DIRECTORY)/hdl/z80_writeback_unit.sv \
	$(ZIL_Z80_DIRECTORY)/hdl/z80.sv \
	$(VGA_DIRECTORY)/hdl/vga_syn_counters.sv \
	$(MEMORY_DIRECTORY)/true_dual_port_memory/hdl/true_dual_port_memory.sv \
	$(SMS_HDL_DIRECTORY)/sms_ram_dp.sv \
	$(SMS_HDL_DIRECTORY)/sms_wram.sv \
	$(SMS_HDL_DIRECTORY)/sms_vram.sv \
	$(SMS_HDL_DIRECTORY)/sms_vdp_regs.sv \
	$(SMS_HDL_DIRECTORY)/sms_vdp_render.sv \
	$(SMS_HDL_DIRECTORY)/sms_psg.sv \
	$(SMS_HDL_DIRECTORY)/sms_cpu_map.sv \
	$(SMS_HDL_DIRECTORY)/sms_joypad.sv \
	$(SMS_HDL_DIRECTORY)/sms.sv
#------------------------------------------------------------------------------
# Specify Verilog HVL Files
ALL_VERILOG_HVL_FILES += \
	$(SMS_HVL_DIRECTORY)/sms_cpu_map_tb.sv \
	$(SMS_HVL_DIRECTORY)/sms_fpga_top_tb.sv \
	$(SMS_HVL_DIRECTORY)/sms_joypad_tb.sv
