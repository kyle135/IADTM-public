# Author: Kyle D. Gilsdorf
#----------------------------------------------------------------------------------------
# Globalism
CURRENT_MAKEFILE   := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY := $(dir $(CURRENT_MAKEFILE))
#----------------------------------------------------------------------------------------
# Localism
SIPEED_BTN4_DIRECTORY     := $(abspath $(MAKEFILE_DIRECTORY)/..)
SIPEED_BTN4_HDL_DIRECTORY := $(abspath $(SIPEED_BTN4_DIRECTORY)/hdl)
SIPEED_BTN4_INCLUDE       := $(abspath $(SIPEED_BTN4_DIRECTORY)/inc)
# The display is a Sipeed PMOD-DTx2, driven by sipeed_dtx2's dtx2_mux.
SIPEED_BTN4_DTX2_HDL      := $(abspath $(SIPEED_BTN4_DIRECTORY)/../sipeed_dtx2/hdl)
#----------------------------------------------------------------------------------------
# Specify Verilog Include Directories
ALL_VERILOG_INCLUDE += \
	$(SIPEED_BTN4_INCLUDE)
#----------------------------------------------------------------------------------------
# Specify Verilog HDL Files
ALL_VERILOG_HDL_FILES += \
	$(SIPEED_BTN4_DTX2_HDL)/dtx2_mux.sv \
	$(SIPEED_BTN4_HDL_DIRECTORY)/btn4_zedboard.sv
#----------------------------------------------------------------------------------------
# Specify Verilog HVL Files
ALL_VERILOG_HVL_FILES += \
	$(abspath $(SIPEED_BTN4_DIRECTORY)/hvl)/btn4_zedboard_tb.sv
