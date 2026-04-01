#----------------------------------------------------------------------------------------
# Globalism
CURRENT_MAKEFILE               := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY             := $(dir $(CURRENT_MAKEFILE))
IADTM_IP_DIRECTORY             := $(abspath $(MAKEFILE_DIRECTORY)/../../../..)
#----------------------------------------------------------------------------------------
# Localism
BRAMTOFIFO_HDL_DIRECTORY       := $(abspath $(IADTM_IP_DIRECTORY)/units/fifo/bram_to_fifo/hdl)
BRAMTOFIFO_HDL_INCLUDE         := $(abspath $(IADTM_IP_DIRECTORY)/units/fifo/bram_to_fifo/inc)

#----------------------------------------------------------------------------------------
# Specify Verilog Include Directories
export ALL_VERILOG_INCLUDE     += $(BRAMTOFIFO_HDL_INCLUDE)
#----------------------------------------------------------------------------------------
# Specify Verilog Files
export ALL_VERILOG_HDL_FILES   += \
	$(BRAMTOFIFO_HDL_DIRECTORY)/bram_to_fifo.sv
