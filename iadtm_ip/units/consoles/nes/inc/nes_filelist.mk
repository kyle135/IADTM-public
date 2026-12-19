#------------------------------------------------------------------------------
# Licensing:    Copyright (c) 2018 Kyle D. Gilsdorf (It's All Digital To Me).
#               SPDX-License-Identifier: CERN-OHL-P-2.0
# Company:      It's All Digital To Me
# Author:       Kyle D. Gilsdorf
# Description:  File list for the standalone NES console unit build.
#------------------------------------------------------------------------------
CURRENT_MAKEFILE   := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY := $(dir $(CURRENT_MAKEFILE))
IADTM_IP_DIRECTORY := $(abspath $(MAKEFILE_DIRECTORY)/../../../..)
NES_DIRECTORY       := $(abspath $(MAKEFILE_DIRECTORY)/..)

# One TOPS entry per hvl/*_tb.sv testbench that compiles directly against raw
# hdl/*.sv (base name, tools.mk appends _tb). nes_apu/nes_dmc_dma/nes_interrupt/
# nes_oam_dma/nes_fpga_rom are NOT included here: their DUT pulls in
# nes_cpu_map.sv -> nes_cart.sv, which needs a generated hdl/nes_cart_data.svh
# and hdl/nes_prg_data.hex (produced by `make nes_rom` from a board target's
# Makefile, e.g. iadtm_fpga/altera/cyclone_iv/qmtech_ep4cgx150/nes) before it will elaborate.
NES_TOPS := \
	nes_2c02_timing \
	nes_2c02_framebuffer \
	nes_2c02_background \
	nes_2c02_reference \
	nes_mapper1 \
	nes_mapper3 \
	nes_mapper4 \
	nes_mapper4_chr \
	nes_mapper7 \
	nes_mapper9 \
	nes_mapper9_chr \
	nes_chr_write_policy \
	nes_joypad \
	nes_oam \
	nes_ppu_regs \
	nes_ppu_timing \
	nes_sprite
#------------------------------------------------------------------------------
# Localism
NES_HDL_DIRECTORY := $(abspath $(NES_DIRECTORY)/hdl)
NES_HVL_DIRECTORY := $(abspath $(NES_DIRECTORY)/hvl)
#------------------------------------------------------------------------------
# No DPI C-model for NES
ALL_C_INCLUDE =
ALL_C_FILES   =
#------------------------------------------------------------------------------
# Specify Verilog Include Directories
ALL_VERILOG_INCLUDE += $(NES_HDL_DIRECTORY)
#------------------------------------------------------------------------------
# Specify Verilog HDL Files — deliberately excludes nes_prg_rom.sv/nes_cpu_map.sv/
# nes.sv (see NES_TOPS note above); those are exercised via the board Makefile's
# ROM-embedding targets instead.
ALL_VERILOG_HDL_FILES += \
	$(NES_HDL_DIRECTORY)/nes_2c02_timing.sv \
	$(NES_HDL_DIRECTORY)/nes_2c02_framebuffer.sv \
	$(NES_HDL_DIRECTORY)/nes_2c02_background.sv \
	$(NES_HDL_DIRECTORY)/nes_2c02_sprite_eval.sv \
	$(NES_HDL_DIRECTORY)/nes_2c02_reference.sv \
	$(NES_HDL_DIRECTORY)/nes_mapper1.sv \
	$(NES_HDL_DIRECTORY)/nes_mapper3.sv \
	$(NES_HDL_DIRECTORY)/nes_mapper4.sv \
	$(NES_HDL_DIRECTORY)/nes_mapper7.sv \
	$(NES_HDL_DIRECTORY)/nes_mapper9.sv \
	$(NES_HDL_DIRECTORY)/nes_prg_banks.sv \
	$(NES_HDL_DIRECTORY)/nes_joypad.sv \
	$(NES_HDL_DIRECTORY)/nes_ppu_regs.sv \
	$(NES_HDL_DIRECTORY)/nes_vga_bg_test.sv
#------------------------------------------------------------------------------
# Specify Verilog HVL Files
ALL_VERILOG_HVL_FILES += \
	$(NES_HVL_DIRECTORY)/nes_2c02_timing_tb.sv \
	$(NES_HVL_DIRECTORY)/nes_2c02_framebuffer_tb.sv \
	$(NES_HVL_DIRECTORY)/nes_2c02_background_tb.sv \
	$(NES_HVL_DIRECTORY)/nes_2c02_reference_tb.sv \
	$(NES_HVL_DIRECTORY)/nes_mapper1_tb.sv \
	$(NES_HVL_DIRECTORY)/nes_mapper3_tb.sv \
	$(NES_HVL_DIRECTORY)/nes_mapper4_tb.sv \
	$(NES_HVL_DIRECTORY)/nes_mapper4_chr_tb.sv \
	$(NES_HVL_DIRECTORY)/nes_mapper7_tb.sv \
	$(NES_HVL_DIRECTORY)/nes_mapper9_tb.sv \
	$(NES_HVL_DIRECTORY)/nes_mapper9_chr_tb.sv \
	$(NES_HVL_DIRECTORY)/nes_joypad_tb.sv \
	$(NES_HVL_DIRECTORY)/nes_chr_write_policy_tb.sv \
	$(NES_HVL_DIRECTORY)/nes_oam_tb.sv \
	$(NES_HVL_DIRECTORY)/nes_ppu_regs_tb.sv \
	$(NES_HVL_DIRECTORY)/nes_ppu_timing_tb.sv \
	$(NES_HVL_DIRECTORY)/nes_sprite_tb.sv
