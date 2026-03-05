#----------------------------------------------------------------------------------------
# Globalism
CURRENT_MAKEFILE               := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY             := $(dir $(CURRENT_MAKEFILE))
#----------------------------------------------------------------------------------------
# Localism
COUNTER_HDL_DIRECTORY          := $(abspath $(MAKEFILE_DIRECTORY)/../hdl)
COUNTER_HDL_INCLUDE            := $(abspath $(MAKEFILE_DIRECTORY))
#----------------------------------------------------------------------------------------
# Specify Verilog Include Directories
export ALL_VERILOG_INCLUDE     += $(COUNTER_HDL_INCLUDE)
#----------------------------------------------------------------------------------------
# Specify Verilog Files
export ALL_VERILOG_HDL_FILES   += \
	$(COUNTER_HDL_DIRECTORY)/Counter.sv
