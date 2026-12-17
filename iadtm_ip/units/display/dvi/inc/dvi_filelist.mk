# Author: Kyle D. Gilsdorf
#----------------------------------------------------------------------------------------
# Globalism
CURRENT_MAKEFILE   := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY := $(dir $(CURRENT_MAKEFILE))
IADTM_IP_DIRECTORY := $(abspath $(MAKEFILE_DIRECTORY)/../../../..)
#----------------------------------------------------------------------------------------
# Localism
DVI_DIRECTORY     := $(abspath $(MAKEFILE_DIRECTORY)/..)
DVI_HDL_DIRECTORY := $(abspath $(DVI_DIRECTORY)/hdl)
DVI_HVL_DIRECTORY := $(abspath $(DVI_DIRECTORY)/hvl)
DVI_INCLUDE       := $(abspath $(DVI_DIRECTORY)/inc)
#----------------------------------------------------------------------------------------
# Cross-unit dependencies. dvi_tx instantiates vga_syn_counters from
# display/vga; pull in vga's filelist so its HDL ships transparently.
include $(IADTM_IP_DIRECTORY)/units/display/vga/inc/vga_filelist.mk
#----------------------------------------------------------------------------------------
# Specify Verilog Include Directories
ALL_VERILOG_INCLUDE += $(DVI_INCLUDE)
#----------------------------------------------------------------------------------------
# Specify Verilog HDL Files
ALL_VERILOG_HDL_FILES += \
	$(DVI_HDL_DIRECTORY)/tmds_encoder.sv \
	$(DVI_HDL_DIRECTORY)/dvi_serializer.sv \
	$(DVI_HDL_DIRECTORY)/dvi_tx.sv
#----------------------------------------------------------------------------------------
# Specify Verilog HVL Files
ALL_VERILOG_HVL_FILES += \
	$(DVI_HVL_DIRECTORY)/tmds_encoder_tb.sv \
	$(DVI_HVL_DIRECTORY)/dvi_serializer_tb.sv \
	$(DVI_HVL_DIRECTORY)/dvi_tx_tb.sv
