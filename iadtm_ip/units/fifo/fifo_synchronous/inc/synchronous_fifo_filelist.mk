#----------------------------------------------------------------------------------------
# Globalism
CURRENT_MAKEFILE               := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY             := $(dir $(CURRENT_MAKEFILE))
IADTM_IP_DIRECTORY               := $(abspath $(MAKEFILE_DIRECTORY)/../../../..)
#----------------------------------------------------------------------------------------
# Localism
SYNCHRONOUS_FIFO_HDL_DIRECTORY       := $(abspath $(IADTM_IP_DIRECTORY)/units/fifo/fifo_synchronous/hdl)
SYNCHRONOUS_FIFO_HDL_INCLUDE         := $(abspath $(IADTM_IP_DIRECTORY)/units/fifo/fifo_synchronous/inc)

#----------------------------------------------------------------------------------------
# Specify Verilog Include Directories
export ALL_VERILOG_INCLUDE     += $(SYNCHRONOUS_FIFO_HDL_INCLUDE)
#----------------------------------------------------------------------------------------
# Specify Verilog Files
export ALL_VERILOG_HDL_FILES   += \
	$(SYNCHRONOUS_FIFO_HDL_DIRECTORY)/fifo_synchronous.sv
