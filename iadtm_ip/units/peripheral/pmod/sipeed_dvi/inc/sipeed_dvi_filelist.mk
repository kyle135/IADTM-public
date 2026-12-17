# Author: Kyle D. Gilsdorf
#----------------------------------------------------------------------------------------
# Globalism
CURRENT_MAKEFILE   := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY := $(dir $(CURRENT_MAKEFILE))
#----------------------------------------------------------------------------------------
# Localism
SIPEED_DVI_DIRECTORY     := $(abspath $(MAKEFILE_DIRECTORY)/..)
SIPEED_DVI_HDL_DIRECTORY := $(abspath $(SIPEED_DVI_DIRECTORY)/hdl)
SIPEED_DVI_INCLUDE       := $(abspath $(SIPEED_DVI_DIRECTORY)/inc)
# dvi_zedboard is built on display/dvi (dvi_tx, its serializer and TMDS encoder),
# which uses display/vga's timing counters; dvi_demo uses the TMDS encoder.
SIPEED_DVI_TMDS_HDL      := $(abspath $(SIPEED_DVI_DIRECTORY)/../../../display/dvi/hdl)
SIPEED_DVI_VGA_HDL       := $(abspath $(SIPEED_DVI_DIRECTORY)/../../../display/vga/hdl)
#----------------------------------------------------------------------------------------
# Specify Verilog Include Directories
ALL_VERILOG_INCLUDE += \
	$(SIPEED_DVI_INCLUDE)
#----------------------------------------------------------------------------------------
# Specify Verilog HDL Files
ALL_VERILOG_HDL_FILES += \
	$(SIPEED_DVI_HDL_DIRECTORY)/dvi_demo.v \
	$(SIPEED_DVI_TMDS_HDL)/tmds_encoder.sv \
	$(SIPEED_DVI_TMDS_HDL)/dvi_serializer.sv \
	$(SIPEED_DVI_TMDS_HDL)/dvi_tx.sv \
	$(SIPEED_DVI_VGA_HDL)/vga_syn_counters.sv \
	$(SIPEED_DVI_HDL_DIRECTORY)/dvi_zedboard.sv
#----------------------------------------------------------------------------------------
# Specify Verilog HVL Files (Spartan-3E primitive models for simulation, then the bench)
ALL_VERILOG_HVL_FILES += \
	$(abspath $(SIPEED_DVI_DIRECTORY)/hvl)/dvi_demo_prims.sv \
	$(abspath $(SIPEED_DVI_DIRECTORY)/hvl)/dvi_demo_tb.sv
