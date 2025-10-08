#----------------------------------------------------------------------------------------
# Globalism
CURRENT_MAKEFILE               := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY             := $(dir $(CURRENT_MAKEFILE))
IADTM_IP_DIRECTORY             := $(abspath $(MAKEFILE_DIRECTORY)/../../..)
#----------------------------------------------------------------------------------------
# Localism
COUNTER_HDL_DIRECTORY          := $(abspath $(IADTM_IP_DIRECTORY)/units/Counter/hdl)
COUNTER_HDL_INCLUDE            := $(abspath $(IADTM_IP_DIRECTORY)/units/Counter/inc)
#----------------------------------------------------------------------------------------
# Specify Verilog Include Directories
export ALL_VERILOG_INCLUDE     += $(COUNTER_HDL_INCLUDE)
#----------------------------------------------------------------------------------------
# Specify Verilog Files
export ALL_VERILOG_HDL_FILES   += \
	$(COUNTER_HDL_DIRECTORY)/Counter.sv
