# Author: Kyle D. Gilsdorf
#----------------------------------------------------------------------------------------
# Globalism
CURRENT_MAKEFILE   := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY := $(dir $(CURRENT_MAKEFILE))
IADTM_IP_DIRECTORY := $(abspath $(MAKEFILE_DIRECTORY)/../../../..)
#----------------------------------------------------------------------------------------
# Localism
HDMI_DIRECTORY     := $(abspath $(MAKEFILE_DIRECTORY)/..)
HDMI_HDL_DIRECTORY := $(abspath $(HDMI_DIRECTORY)/hdl)
HDMI_HVL_DIRECTORY := $(abspath $(HDMI_DIRECTORY)/hvl)
HDMI_INCLUDE       := $(abspath $(HDMI_DIRECTORY)/inc)
#----------------------------------------------------------------------------------------
# Cross-unit dependencies. hdmi instantiates vga_syn_counters from
# display/vga; pull in vga's filelist so its HDL ships transparently.
include $(IADTM_IP_DIRECTORY)/units/display/vga/inc/vga_filelist.mk
# The TMDS channel encoder is display/dvi's tmds_encoder.sv (listed with the HDL files below).
#----------------------------------------------------------------------------------------
# Specify Verilog Include Directories
ALL_VERILOG_INCLUDE += $(HDMI_INCLUDE)
#----------------------------------------------------------------------------------------
# Specify Verilog HDL Files
ALL_VERILOG_HDL_FILES += \
	$(IADTM_IP_DIRECTORY)/units/display/dvi/hdl/tmds_encoder.sv \
	$(HDMI_HDL_DIRECTORY)/hdmi.sv
#----------------------------------------------------------------------------------------
# Specify Verilog HVL Files
ALL_VERILOG_HVL_FILES += \
	$(HDMI_HVL_DIRECTORY)/hdmi_tb.sv
