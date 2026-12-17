# Author: Kyle D. Gilsdorf
#------------------------------------------------------------------------------
# Locate our top-level paths
#------------------------------------------------------------------------------
CURRENT_MAKEFILE := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY := $(dir $(CURRENT_MAKEFILE))

#------------------------------------------------------------------------------
# Local directories
#------------------------------------------------------------------------------
SNES_DIRECTORY := $(abspath $(MAKEFILE_DIRECTORY)/..)
SNES_HDL_DIRECTORY := $(abspath $(SNES_DIRECTORY)/hdl)
SNES_HVL_DIRECTORY := $(abspath $(SNES_DIRECTORY)/hvl)
SNES_INCLUDE := $(abspath $(SNES_DIRECTORY)/inc)

#------------------------------------------------------------------------------
# Verilog include directories
#------------------------------------------------------------------------------
ALL_VERILOG_INCLUDE += \
	$(SNES_INCLUDE)

#------------------------------------------------------------------------------
# Verilog HDL files
#------------------------------------------------------------------------------
ALL_VERILOG_HDL_FILES += \
	$(SNES_HDL_DIRECTORY)/snes.sv \
	$(SNES_HDL_DIRECTORY)/snes_apu.sv \
	$(SNES_HDL_DIRECTORY)/snes_dsp.sv \
	$(SNES_HDL_DIRECTORY)/snes_dsp_rate.sv \
	$(SNES_HDL_DIRECTORY)/snes_bbus.sv \
	$(SNES_HDL_DIRECTORY)/snes_cart_map.sv \
	$(SNES_HDL_DIRECTORY)/snes_clkdiv.sv \
	$(SNES_HDL_DIRECTORY)/snes_cpu_io.sv \
	$(SNES_HDL_DIRECTORY)/snes_dma.sv \
	$(SNES_HDL_DIRECTORY)/snes_joypad.sv \
	$(SNES_HDL_DIRECTORY)/snes_joy_pins.sv \
	$(SNES_HDL_DIRECTORY)/snes_muldiv.sv \
	$(SNES_HDL_DIRECTORY)/snes_ppu.sv \
	$(SNES_HDL_DIRECTORY)/snes_ppu_linebuf.sv \
	$(SNES_HDL_DIRECTORY)/snes_ppu_render.sv \
	$(SNES_HDL_DIRECTORY)/snes_vga_out.sv \
	$(SNES_HDL_DIRECTORY)/snes_audio_sdm.sv \
	$(SNES_HDL_DIRECTORY)/snes_timing.sv

#------------------------------------------------------------------------------
# Verilog HVL files
#------------------------------------------------------------------------------
ALL_VERILOG_HVL_FILES += \
	$(SNES_HVL_DIRECTORY)/snes_tb.sv \
	$(SNES_HVL_DIRECTORY)/snes_apu_tb.sv \
	$(SNES_HVL_DIRECTORY)/snes_bbus_tb.sv \
	$(SNES_HVL_DIRECTORY)/snes_cart_map_tb.sv \
	$(SNES_HVL_DIRECTORY)/snes_clkdiv_tb.sv \
	$(SNES_HVL_DIRECTORY)/snes_cpu_io_tb.sv \
	$(SNES_HVL_DIRECTORY)/snes_dma_tb.sv \
	$(SNES_HVL_DIRECTORY)/snes_dsp_ref_tb.sv \
	$(SNES_HVL_DIRECTORY)/snes_dsp_tb.sv \
	$(SNES_HVL_DIRECTORY)/snes_hdma_tb.sv \
	$(SNES_HVL_DIRECTORY)/snes_joypad_tb.sv \
	$(SNES_HVL_DIRECTORY)/snes_muldiv_tb.sv \
	$(SNES_HVL_DIRECTORY)/snes_output_tb.sv \
	$(SNES_HVL_DIRECTORY)/snes_ppu_render_tb.sv \
	$(SNES_HVL_DIRECTORY)/snes_ppu_sys_tb.sv \
	$(SNES_HVL_DIRECTORY)/snes_ppu_tb.sv \
	$(SNES_HVL_DIRECTORY)/snes_rom_tb.sv \
	$(SNES_HVL_DIRECTORY)/snes_timing_tb.sv
