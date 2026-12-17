# Author: Kyle D. Gilsdorf
#----------------------------------------------------------------------------------------
# Globalism
CURRENT_MAKEFILE   := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY := $(dir $(CURRENT_MAKEFILE))
#----------------------------------------------------------------------------------------
# Localism
ICESUGAR_LED8_DIRECTORY     := $(abspath $(MAKEFILE_DIRECTORY)/..)
ICESUGAR_LED8_HDL_DIRECTORY := $(abspath $(ICESUGAR_LED8_DIRECTORY)/hdl)
ICESUGAR_LED8_HVL_DIRECTORY := $(abspath $(ICESUGAR_LED8_DIRECTORY)/hvl)
ICESUGAR_LED8_INCLUDE       := $(abspath $(ICESUGAR_LED8_DIRECTORY)/inc)
#----------------------------------------------------------------------------------------
# Specify Verilog Include Directories
ALL_VERILOG_INCLUDE += \
	$(ICESUGAR_LED8_INCLUDE)
#----------------------------------------------------------------------------------------
# Specify Verilog HDL Files
ALL_VERILOG_HDL_FILES += \
	$(ICESUGAR_LED8_HDL_DIRECTORY)/led8_demo.v

ALL_VERILOG_HVL_FILES += \
	$(ICESUGAR_LED8_HVL_DIRECTORY)/led8_demo_tb.sv
