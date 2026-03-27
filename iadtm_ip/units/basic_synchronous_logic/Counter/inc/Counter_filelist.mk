#----------------------------------------------------------------------------------------
# Globalism
CURRENT_MAKEFILE               := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY             := $(dir $(CURRENT_MAKEFILE))
#----------------------------------------------------------------------------------------
# Localism
counter_hdl_directory          := $(abspath $(MAKEFILE_DIRECTORY)/../hdl)
counter_hdl_include            := $(abspath $(MAKEFILE_DIRECTORY))
#----------------------------------------------------------------------------------------
# Specify Verilog Include Directories
export all_verilog_include     += $(counter_hdl_include)
#----------------------------------------------------------------------------------------
# Specify Verilog Files
export ALL_VERILOG_HDL_FILES   += \
	$(counter_hdl_directory)/counter.sv
