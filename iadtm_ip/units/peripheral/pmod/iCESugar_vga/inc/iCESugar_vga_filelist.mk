# SPDX-License-Identifier: CERN-OHL-P-2.0
# Author: Kyle D. Gilsdorf
#----------------------------------------------------------------------------------------
# Globalism
CURRENT_MAKEFILE   := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY := $(dir $(CURRENT_MAKEFILE))
#----------------------------------------------------------------------------------------
# Localism
ICESUGAR_VGA_DIRECTORY     := $(abspath $(MAKEFILE_DIRECTORY)/..)
ICESUGAR_VGA_HDL_DIRECTORY := $(abspath $(ICESUGAR_VGA_DIRECTORY)/hdl)
ICESUGAR_VGA_HVL_DIRECTORY := $(abspath $(ICESUGAR_VGA_DIRECTORY)/hvl)
ICESUGAR_VGA_INCLUDE       := $(abspath $(ICESUGAR_VGA_DIRECTORY)/inc)
# The raster timing is display/vga's vga_syn_counters.
ICESUGAR_VGA_TIMING_HDL    := $(abspath $(ICESUGAR_VGA_DIRECTORY)/../../../display/vga/hdl)
#----------------------------------------------------------------------------------------
# Specify Verilog Include Directories
ALL_VERILOG_INCLUDE += \
	$(ICESUGAR_VGA_INCLUDE)
#----------------------------------------------------------------------------------------
# Specify Verilog HDL Files
ALL_VERILOG_HDL_FILES += \
	$(ICESUGAR_VGA_TIMING_HDL)/vga_syn_counters.sv \
	$(ICESUGAR_VGA_HDL_DIRECTORY)/vga_pmod_pattern.sv \
	$(ICESUGAR_VGA_HDL_DIRECTORY)/vga_pmod_zedboard.sv

ALL_VERILOG_HVL_FILES += \
	$(ICESUGAR_VGA_HVL_DIRECTORY)/vga_pmod_zedboard_tb.sv
