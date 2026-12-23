# SPDX-License-Identifier: CERN-OHL-P-2.0
# Author: Kyle D. Gilsdorf
#----------------------------------------------------------------------------------------
# Globalism
CURRENT_MAKEFILE   := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY := $(dir $(CURRENT_MAKEFILE))
#----------------------------------------------------------------------------------------
# Localism
ICESUGAR_HDMI_DIRECTORY     := $(abspath $(MAKEFILE_DIRECTORY)/..)
ICESUGAR_HDMI_HDL_DIRECTORY := $(abspath $(ICESUGAR_HDMI_DIRECTORY)/hdl)
ICESUGAR_HDMI_HVL_DIRECTORY := $(abspath $(ICESUGAR_HDMI_DIRECTORY)/hvl)
ICESUGAR_HDMI_INCLUDE       := $(abspath $(ICESUGAR_HDMI_DIRECTORY)/inc)
# Raster timing from display/vga; TMDS encoder and serializer from display/dvi.
ICESUGAR_HDMI_TIMING_HDL    := $(abspath $(ICESUGAR_HDMI_DIRECTORY)/../../../display/vga/hdl)
ICESUGAR_HDMI_DVI_HDL      := $(abspath $(ICESUGAR_HDMI_DIRECTORY)/../../../display/dvi/hdl)
#----------------------------------------------------------------------------------------
# Specify Verilog Include Directories
ALL_VERILOG_INCLUDE += \
	$(ICESUGAR_HDMI_INCLUDE)
#----------------------------------------------------------------------------------------
# Specify Verilog HDL Files
ALL_VERILOG_HDL_FILES += \
	$(ICESUGAR_HDMI_TIMING_HDL)/vga_syn_counters.sv \
	$(ICESUGAR_HDMI_DVI_HDL)/tmds_encoder.sv \
	$(ICESUGAR_HDMI_DVI_HDL)/dvi_serializer.sv \
	$(ICESUGAR_HDMI_HDL_DIRECTORY)/hdmi_pmod_pattern.sv \
	$(ICESUGAR_HDMI_HDL_DIRECTORY)/hdmi_pmod_zedboard.sv

ALL_VERILOG_HVL_FILES += \
	$(ICESUGAR_HDMI_HVL_DIRECTORY)/hdmi_pmod_zedboard_tb.sv
