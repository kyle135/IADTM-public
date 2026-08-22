#------------------------------------------------------------------------------
# Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed
#               under Creative Commons Attribution 4.0 International.
# Company:      It's All Digital To Me
# Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
# Description:  File list for the standalone NES console unit build.
#------------------------------------------------------------------------------
CURRENT_MAKEFILE   := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY := $(dir $(CURRENT_MAKEFILE))
IADTM_IP_DIRECTORY := $(abspath $(MAKEFILE_DIRECTORY)/../../../..)
NES_DIRECTORY       := $(abspath $(MAKEFILE_DIRECTORY)/..)

# One TOPS entry per hvl/*_tb.sv testbench that compiles directly against raw
# hdl/*.sv (base name, tools.mk appends _tb). nes_apu/nes_dmc_dma/nes_interrupt/
# nes_oam_dma/nes_fpga_rom are NOT included here: their DUT pulls in
# nes_cpu_map.sv -> nes_prg_rom.sv, whose `include`d nes_prg_rom_data.svh has a
# large NES_PRG_ROM_CASE_ITEMS macro that overflows Verilator's preprocessor
# token limit unless first flattened by sw/nes_tools/prepare_nes_verilator_sources.py
# (see the Makefile's nes_sim/nes_rom/nes_*_check targets, which do that step).
NES_TOPS := \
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
	$(NES_HDL_DIRECTORY)/nes_joypad.sv \
	$(NES_HDL_DIRECTORY)/nes_ppu_regs.sv \
	$(NES_HDL_DIRECTORY)/nes_vga_bg_test.sv
#------------------------------------------------------------------------------
# Specify Verilog HVL Files
ALL_VERILOG_HVL_FILES += \
	$(NES_HVL_DIRECTORY)/nes_joypad_tb.sv \
	$(NES_HVL_DIRECTORY)/nes_oam_tb.sv \
	$(NES_HVL_DIRECTORY)/nes_ppu_regs_tb.sv \
	$(NES_HVL_DIRECTORY)/nes_ppu_timing_tb.sv \
	$(NES_HVL_DIRECTORY)/nes_sprite_tb.sv
