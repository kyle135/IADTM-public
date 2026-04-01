#----------------------------------------------------------------------------------------
# Globalism
CURRENT_MAKEFILE               := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY             := $(dir $(CURRENT_MAKEFILE))
IADTM_IP_DIRECTORY             := $(abspath $(MAKEFILE_DIRECTORY)/../../../..)
#----------------------------------------------------------------------------------------
# Localism
FIFO_TO_AXIS_HDL_DIRECTORY       := $(abspath $(IADTM_IP_DIRECTORY)/units/fifo/fifo_to_axis/hdl)
FIFO_TO_AXIS_HDL_INCLUDE         := $(abspath $(IADTM_IP_DIRECTORY)/units/fifo/fifo_to_axis/inc)

#----------------------------------------------------------------------------------------
# Specify Verilog Include Directories
export ALL_VERILOG_INCLUDE     += $(FIFO_TO_AXIS_HDL_INCLUDE)
#----------------------------------------------------------------------------------------
# Specify Verilog Files
export ALL_VERILOG_HDL_FILES   += \
	$(FIFO_TO_AXIS_HDL_DIRECTORY)/fifo_to_axis.sv
