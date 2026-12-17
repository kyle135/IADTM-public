# Author: Kyle D. Gilsdorf
#----------------------------------------------------------------------------------------
# Globalism
CURRENT_MAKEFILE   := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY := $(dir $(CURRENT_MAKEFILE))
#----------------------------------------------------------------------------------------
# Localism
SIPEED_DTX2_DIRECTORY     := $(abspath $(MAKEFILE_DIRECTORY)/..)
SIPEED_DTX2_HDL_DIRECTORY := $(abspath $(SIPEED_DTX2_DIRECTORY)/hdl)
SIPEED_DTX2_HVL_DIRECTORY := $(abspath $(SIPEED_DTX2_DIRECTORY)/hvl)
SIPEED_DTX2_INCLUDE       := $(abspath $(SIPEED_DTX2_DIRECTORY)/inc)
#----------------------------------------------------------------------------------------
# Specify Verilog Include Directories
ALL_VERILOG_INCLUDE += \
	$(SIPEED_DTX2_INCLUDE)
#----------------------------------------------------------------------------------------
# Specify Verilog HDL Files
ALL_VERILOG_HDL_FILES += \
	$(SIPEED_DTX2_HDL_DIRECTORY)/dtx2_demo.v \
	$(SIPEED_DTX2_HDL_DIRECTORY)/dtx2_mux.sv \
	$(SIPEED_DTX2_HDL_DIRECTORY)/dtx2_zedboard.sv

ALL_VERILOG_HVL_FILES += \
	$(SIPEED_DTX2_HVL_DIRECTORY)/dtx2_demo_tb.sv
