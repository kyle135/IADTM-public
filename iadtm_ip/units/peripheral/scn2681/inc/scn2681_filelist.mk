# Author: Kyle D. Gilsdorf
#----------------------------------------------------------------------------------------
# Globalism
CURRENT_MAKEFILE   := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY := $(dir $(CURRENT_MAKEFILE))
#----------------------------------------------------------------------------------------
# Localism
SCN2681_DIRECTORY     := $(abspath $(MAKEFILE_DIRECTORY)/..)
#----------------------------------------------------------------------------------------
# Specify Verilog Include Directories
ALL_VERILOG_INCLUDE += \
	$(SCN2681_DIRECTORY)/inc
#----------------------------------------------------------------------------------------
# Specify Verilog HDL Files
ALL_VERILOG_HDL_FILES += \
	$(SCN2681_DIRECTORY)/hdl/scn2681_clock_select.sv \
	$(SCN2681_DIRECTORY)/hdl/scn2681_channel.sv \
	$(SCN2681_DIRECTORY)/hdl/scn2681.sv
