# Author: Kyle D. Gilsdorf
#----------------------------------------------------------------------------------------
# Globalism
CURRENT_MAKEFILE               := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY             := $(dir $(CURRENT_MAKEFILE))
IADTM_IP_DIRECTORY             := $(abspath $(MAKEFILE_DIRECTORY)/../../../..)
#----------------------------------------------------------------------------------------
# Localism
BRAMTOFIFO_DIRECTORY           := $(abspath $(IADTM_IP_DIRECTORY)/units/memory/bram_to_fifo)
BRAMTOFIFO_HDL_DIRECTORY       := $(abspath $(BRAMTOFIFO_DIRECTORY)/hdl)
BRAMTOFIFO_HVL_DIRECTORY       := $(abspath $(BRAMTOFIFO_DIRECTORY)/hvl)
BRAMTOFIFO_HDL_INCLUDE         := $(abspath $(BRAMTOFIFO_DIRECTORY)/inc)

#----------------------------------------------------------------------------------------
# Specify Verilog Include Directories
export ALL_VERILOG_INCLUDE     += $(BRAMTOFIFO_HDL_INCLUDE)
#----------------------------------------------------------------------------------------
# Specify Verilog HDL Files
export ALL_VERILOG_HDL_FILES   += \
	$(BRAMTOFIFO_HDL_DIRECTORY)/bram_to_fifo.sv
#----------------------------------------------------------------------------------------
# Specify Verilog HVL Files
export ALL_VERILOG_HVL_FILES   += \
	$(BRAMTOFIFO_HVL_DIRECTORY)/bram_to_fifo_tb.sv
